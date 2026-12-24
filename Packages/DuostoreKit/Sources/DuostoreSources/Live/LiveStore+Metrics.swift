import DuostoreCore
import Foundation

private extension SourceKind {
    /// The store a store source's apps are on.
    var store: Store? {
        switch self {
        case .appStoreConnect: .appStore
        case .googlePlay: .googlePlay
        default: nil
        }
    }
}

extension LiveStore: MetricsRepository {
    public func overview(_ query: MetricQuery) async throws -> OverviewSnapshot {
        let stores = syncedKinds.filter { $0.store != nil }
        guard let first = stores.first else {
            return OverviewSnapshot(
                kpis: Self.notConnectedKPIs.map {
                    $0.title == Self.subscribersTitle ? subscribersKPI() : addingAds(to: $0, query)
                },
                attention: [], pulse: [], waitingReviews: [], firstSync: firstSync,
                subscriptions: subscriptionOverview(), usage: usageOverview(query), ads: adsOverview(query)
            )
        }
        // The store source a missing number is "not available from": the first one the store filter shows.
        let source = stores.first { $0.store.map(query.store.includes) ?? false } ?? first
        let apps = shownApps(query.store)
        let reviews = allReviews
        let tiles: [String: KPI?] = [
            "Downloads": downloadsKPI(query, apps: apps), "Net revenue": revenueKPI(query, apps: apps),
            "Average rating": ratingKPI(query, apps: apps), Self.subscribersTitle: subscribersKPI()
        ]
        return OverviewSnapshot(
            kpis: Self.kpiTitles.map { title in
                if let tile = tiles[title] ?? nil {
                    return tile
                }
                return KPI(title: title, value: .notAvailable(from: source), delta: nil,
                           sub: "Not available from \(source.displayName)", spark: [],
                           provenance: Self.notAvailable(from: source))
            }.map { addingAds(to: $0, query) },
            attention: Self.releaseItems(apps, query.store) + salesItems(query.store) + playSalesItems(query.store)
                + analyticsItems(query.store)
                + Self.replyItems(reviews, query.store),
            pulse: apps.map { app in
                let revenue = pulseRevenue(of: app.id, query)
                let own = pulseKind(of: app, query.store) ?? source
                return PulseRow(
                    app: app, netRevenue: revenue?.value ?? .notAvailable(from: own),
                    downloads: downloads(of: app.id, query).map { .value($0) } ?? .notAvailable(from: own),
                    // The App Store's rating, so not under a Google Play-only filter.
                    rating: query.store.includes(.appStore) ? rating(of: app.id) : nil,
                    toReply: reviews.needsReplyCount(query.store, app: app.id),
                    trend: revenue?.trend ?? []
                )
            },
            waitingReviews: reviews.matching(ReviewQuery(store: query.store, view: .needsReply, limit: 3)),
            firstSync: firstSync,
            subscriptions: subscriptionOverview(), usage: usageOverview(query), ads: adsOverview(query),
            googlePlaySales: playSalesOverview(query, apps: apps)
        )
    }

    /// A joined Google Play app's package name opens the app it is shown as.
    public func product(_ asked: AppID, _ query: MetricQuery) async throws -> ProductSnapshot {
        let id = shownID(asked)
        guard let own = sourceKind(of: id), let snapshot = snapshots[own],
              let app = allApps.first(where: { $0.id == id })
        else { throw RepositoryError.unknownApp(asked) }
        // Under Google Play an App Store app has none of its App Store figures, as on the overview.
        let kind = own == .appStoreConnect && !query.store.includes(.appStore) ? .googlePlay : own
        let absent = Availability<Double>.notAvailable(from: kind)
        let appDownloads = kind == .appStoreConnect ? downloads(of: id, query) : nil
        let countryCard = kind == .appStoreConnect ? countries(of: id, query) : nil
        let figures = kind == .appStoreConnect ? pageViewFigures(of: id, query) : nil
        let analyticsState = kind == .appStoreConnect ? analytics(of: id)?.state : nil
        var provenance = Self.productProvenance(kind, joined: isJoined(app))
        if kind == .appStoreConnect {
            let funnel = Self.funnelProvenance(snapshot.salesState, query)
            provenance["funnel"] = Provenance(
                rows: funnel.rows + Self.funnelAnalyticsRows(figures, state: analyticsState, now: query.now)
            )
            provenance["health"] = ratingHealthProvenance()
            provenance["traffic"] = Self.trafficProvenance(figures, state: analyticsState, query)
        }
        if let countryCard {
            provenance["countries"] = countryCard.provenance
        }
        provenance = addingServices(to: provenance, id, query)
        let funnel = kind == .appStoreConnect
            ? appStoreFunnel(id, downloads: appDownloads, figures: figures)
            : ["Product page views", "Downloads", "Trial starts", "Paid"].map {
                FunnelStep(title: $0, value: absent, ofPrevious: nil)
            }
        // Versions are the store's own: Google Play gives none.
        let current = kind == own ? app.listings.first?.version : nil
        let previous = kind == own ? snapshot.previousVersions[id] : nil
        return ProductSnapshot(
            app: app,
            funnel: subscriptionFunnel(funnel),
            health: ReleaseHealth(
                current: current, previous: previous,
                rows: healthRows(kind, id, query.store, current: current, previous: previous)
            ),
            traffic: Self.trafficRows(figures),
            countries: countryCard?.rows ?? [],
            reviewsWaiting: allReviews.needsReplyCount(query.store, app: id),
            provenance: provenance,
            analytics: analyticsState,
            impressions: figures?.impressions, usage: usage(of: id, query),
            usageStreams: usageStreams(of: id, query), ads: ads(of: id, query), pageTypes: figures?.pageTypes,
            pageViewDays: figures?.partialDays
        )
    }

    /// The display currency, and the day of the rates in use (nil until a fetch succeeded).
    public func currency() async throws -> CurrencyInfo {
        CurrencyInfo(display: displayCurrency, ratesDate: rates?.date)
    }

    // MARK: - Overview parts

    private static let kpiTitles = ["Net revenue", subscribersTitle, "Downloads", "Average rating"]

    /// The overview before any source has synced: the same four tiles the empty sample shows.
    private static var notConnectedKPIs: [KPI] {
        func tile(_ title: String, _ kind: SourceKind) -> KPI {
            let sub = kind == .revenueCat ? "Needs RevenueCat" : "Needs App Store Connect or Google Play"
            return KPI(title: title, value: .notConnected(kind), delta: nil, sub: sub, spark: [],
                       provenance: Provenance(rows: [ProvenanceRow(label: "Source", text: "Not connected")]))
        }
        return [
            tile("Net revenue", .appStoreConnect), tile("Active subscribers", .revenueCat),
            tile("Downloads", .appStoreConnect), tile("Average rating", .appStoreConnect)
        ]
    }

    private static func notAvailable(from kind: SourceKind) -> Provenance {
        Provenance(rows: [ProvenanceRow(label: "Source", text: "Not available from \(kind.displayName)")])
    }

    /// Apps of the sources whose store is in the filter, and joined apps on Google Play under a Google Play
    /// filter. An app without a version is still shown.
    private func shownApps(_ filter: StoreFilter) -> [AppSummary] {
        allApps.filter { app in
            guard let store = sourceKind(of: app.id)?.store else { return true }
            return filter.includes(store) || app.unlistedStores.contains(where: filter.includes)
        }
    }

    private var firstSync: FirstSyncProgress? {
        let rows = SourceKind.allCases.compactMap { kind -> FirstSyncRow? in
            guard let fraction = firstSyncFractions[kind] else { return nil }
            let percent = Int((fraction * 100).rounded())
            let what = switch kind {
            case .revenueCat: "Subscription figures"
            case .firebaseAnalytics: "Active users"
            case .adMob: "Ad earnings"
            default: "Apps and reviews"
            }
            return FirstSyncRow(source: kind, fraction: fraction, note: "\(what) · \(percent)%")
        }
        guard !rows.isEmpty else { return nil }
        let hundredths = rows.map { Int(($0.fraction * 100).rounded()) }.reduce(0, +)
        return FirstSyncProgress(percent: hundredths / rows.count, rows: rows)
    }

    /// Rejected first, then waiting, then in review; worded as the sample words the same kinds.
    /// The listing's position is in the id: two platforms can hold the same version and status.
    private static func releaseItems(_ apps: [AppSummary], _ filter: StoreFilter) -> [AttentionItem] {
        let ordered: [ReleaseStatus] = [.rejected, .waitingForReview, .inReview]
        return ordered.flatMap { status in
            apps.flatMap { app in
                app.listings.enumerated().filter {
                    $0.element.status == status && filter.includes($0.element.store)
                }.map { index, listing in
                    let store = listing.store.displayName
                    let (title, detail, action) = switch status {
                    case .rejected:
                        ("\(app.name) \(listing.version) was rejected",
                         "\(store) · read the message from App Review", "Read")
                    case .inReview:
                        ("\(app.name) \(listing.version) is in review", store, "Open")
                    default:
                        ("\(app.name) \(listing.version) is waiting for review", store, "Open")
                    }
                    return AttentionItem(
                        id: "release-\(app.id.rawValue)-\(listing.store.rawValue)-\(index)-\(listing.version)",
                        level: status.level, title: title, detail: detail, action: action, target: .product(app.id)
                    )
                }
            }
        }
    }

    private static func replyItems(_ reviews: [Review], _ filter: StoreFilter) -> [AttentionItem] {
        let waiting = reviews.filter { $0.state == .needsReply && filter.includes($0.store) }
        guard !waiting.isEmpty else { return [] }
        let low = waiting.count { $0.stars <= 2 }
        let title = waiting.count == 1
            ? "1 review needs a reply"
            : "\(Format.count(Double(waiting.count))) reviews need a reply"
        let detail = switch low {
        case 0: "None of them are 1 or 2 stars"
        case 1: "1 of them is 1 or 2 stars"
        default: "\(Format.count(Double(low))) of them are 1 or 2 stars"
        }
        return [AttentionItem(id: "reviews-reply", level: .warning, title: title, detail: detail,
                              action: "Reply", target: .reviews)]
    }

    // MARK: - Product parts

    /// The average rating comes from the App Store's public lookup and adoption from Firebase Analytics.
    private func healthRows(
        _ kind: SourceKind, _ id: AppID, _ filter: StoreFilter, current: String?, previous: String?
    ) -> [HealthRow] {
        let text = Availability<String>.notAvailable(from: kind)
        let rating = kind == .appStoreConnect
            ? ratingHealthRow(id)
            : HealthRow(title: "Average rating", current: text, previous: text)
        return [rating, adoptionRow(id, filter, current: current, previous: previous)]
    }

    /// The health card's lines about users, and the funnel card's about subscriptions and ad earnings.
    private func addingServices(
        to cards: [String: Provenance], _ id: AppID, _ query: MetricQuery
    ) -> [String: Provenance] {
        let subscriptions = snapshots[.revenueCat]?.subscriptions != nil ? [Self.subscriptionFunnelRow] : []
        let extra = ["health": usageProvenance(id, query), "funnel": subscriptions + adsProvenance(id, query)]
        return cards.merging(extra.mapValues(Provenance.init(rows:))) { Provenance(rows: $0.rows + $1.rows) }
    }

    /// A joined app's reviews card names both stores.
    private static func productProvenance(_ kind: SourceKind, joined: Bool) -> [String: Provenance] {
        let name = kind.displayName
        let row = ProvenanceRow.init(label:text:)
        let absent = notAvailable(from: kind)
        let isPlay = kind == .googlePlay
        let versions = isPlay ? "Not available from \(name)" : "\(name) version and release status"
        let note = isPlay
            ? "Google Play gives only reviews written or changed in the last week; Duostore keeps them from "
            + "the first sync on, the newest \(GooglePlayConnector.reviewsPerApp) per app."
            : "The newest \(ASCConnector.reviewsPerApp) reviews of each app."
        return [
            "funnel": absent,
            "health": Provenance(rows: [
                row("Versions", versions),
                row("Rating", "Not available from \(name)")
            ]),
            "traffic": absent,
            "countries": absent,
            "productReviews": joined ? joinedReviewsProvenance : Provenance(rows: [
                row("Source", "\(name) customer reviews"),
                row("Note", note)
            ])
        ]
    }
}
