import DuostoreCore
import Foundation

/// Invented country mix: share of App Store downloads, of Google Play downloads, and of net revenue.
struct CountryMix {
    let name: String
    let appStore: Double
    let googlePlay: Double
    let revenue: Double

    init(_ name: String, _ appStore: Double, _ googlePlay: Double, _ revenue: Double) {
        self.name = name
        self.appStore = appStore
        self.googlePlay = googlePlay
        self.revenue = revenue
    }
}

let baseCountryMix = [
    CountryMix("United States", 0.34, 0.2, 0.42),
    CountryMix("Germany", 0.12, 0.1, 0.15),
    CountryMix("Japan", 0.14, 0.08, 0.16),
    CountryMix("Türkiye", 0.1, 0.18, 0.04),
    CountryMix("United Kingdom", 0.1, 0.07, 0.12),
    CountryMix("Brazil", 0.08, 0.15, 0.03),
    CountryMix("India", 0.06, 0.16, 0.02)
]

/// One traffic source, with its share of a store's downloads and revenue.
struct TrafficMix {
    /// nil: on both stores, with `share` of each.
    let store: Store?
    let source: String
    let share: Double
    let ads: SourceKind
    let paid: Bool
    /// A known return on ad spend (stress only); nil leaves a paid source's spend not connected.
    var roas: Double?
}

/// Traffic rows per store: organic search and the paid ad source, with their share of downloads.
private let baseTrafficMix = [
    TrafficMix(store: .appStore, source: "App Store search", share: 0.72, ads: .appleSearchAds, paid: false),
    TrafficMix(store: .appStore, source: "Apple Search Ads", share: 0.28, ads: .appleSearchAds, paid: true),
    TrafficMix(store: .googlePlay, source: "Google Play search", share: 0.7, ads: .googleAds, paid: false),
    TrafficMix(store: .googlePlay, source: "Google Ads", share: 0.3, ads: .googleAds, paid: true)
]

private struct FunnelSource {
    let title: String
    let value: KeyPath<DemoSeries, [Int]>
    let fromStore: Bool
}

extension DemoWorld {
    func product(_ id: AppID, _ query: MetricQuery) throws -> ProductSnapshot {
        guard let app = apps.first(where: { $0.summary.id == id }) else {
            throw RepositoryError.unknownApp(id)
        }
        let window = DayWindow(query.range, days: days)
        return ProductSnapshot(
            app: app.summary,
            funnel: funnel(app, query.store, window.current),
            health: health(app, query.store),
            traffic: traffic(app, query.store, window.current),
            countries: countries(app, query.store, window.current),
            reviewsWaiting: needsReplyCount(query.store, app: id),
            provenance: productProvenance(query)
        )
    }

    private func funnel(_ app: DemoApp, _ filter: StoreFilter, _ range: Range<Int>) -> [FunnelStep] {
        let steps = [
            FunnelSource(title: "Store page views", value: \.pageViews, fromStore: true),
            FunnelSource(title: "Downloads", value: \.downloads, fromStore: true),
            FunnelSource(title: "Trial starts", value: \.trials, fromStore: false),
            FunnelSource(title: "Paid", value: \.paid, fromStore: false)
        ]
        var previous: Int?
        return steps.map { step in
            let title = step.title
            guard !(step.fromStore && storeDataWaiting) else {
                previous = nil
                return FunnelStep(title: title, value: .waiting(Self.waitingNote), ofPrevious: nil)
            }
            let current = total([app], filter, step.value, range)
            let ofPrevious = previous.flatMap { $0 > 0 ? min(1, Double(current) / Double($0)) : nil }
            previous = current
            return FunnelStep(title: title, value: .value(Double(current)), ofPrevious: ofPrevious)
        }
    }

    private func health(_ app: DemoApp, _ filter: StoreFilter) -> ReleaseHealth {
        let series = app.series(for: filter)
        func mean(_ values: [Int]) -> Int? {
            values.isEmpty ? nil : Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
        }
        func show(_ value: Int?, _ text: (Int) -> String) -> Availability<String> {
            if storeDataWaiting {
                return .waiting(Self.waitingNote)
            }
            return .value(value.map(text) ?? "—")
        }
        let rating: (Int) -> String = { Format.rating(Double($0) / 100) }
        let percent: (Int) -> String = { Format.count(Double($0)) + "%" }
        let rows = [
            HealthRow(title: "Average rating",
                      current: show(mean(series.compactMap(\.ratingHundredths.last)), rating),
                      previous: show(mean(series.map(\.previousVersionRatingHundredths)), rating)),
            HealthRow(title: "Adoption",
                      current: show(mean(series.map(\.adoption)), percent),
                      previous: show(mean(series.map(\.previousAdoption)), percent)),
            HealthRow(title: "Crash-free users", current: .notConnected(.crashlytics),
                      previous: .notConnected(.crashlytics)),
            HealthRow(title: "Crash reports", current: .notConnected(.crashlytics),
                      previous: .notConnected(.crashlytics))
        ]
        return ReleaseHealth(current: app.liveVersion, previous: app.previousVersion, rows: rows)
    }

    private func traffic(_ app: DemoApp, _ filter: StoreFilter, _ range: Range<Int>) -> [TrafficRow] {
        let mixes = isStressShowcase(app) ? DemoProductStress.traffic : baseTrafficMix
        let parts = mixes.compactMap { mix -> (TrafficRow, Double)? in
            let stores = (mix.store.map { [$0] } ?? Store.allCases).filter { store in
                filter.includes(store) && app.series.contains { $0.store == store }
            }
            guard !stores.isEmpty else { return nil }
            let rawDownloads = stores.reduce(0.0) { sum, store in
                sum + Double(total([app], .only(store), \.downloads, range)) * mix.share
            }
            let downloads = storeDataWaiting ? 0 : rawDownloads.rounded()
            let cents = Int(stores.reduce(0.0) { sum, store in
                sum + Double(total([app], .only(store), \.revenueCents, range)) * mix.share
            }.rounded())
            let row = TrafficRow(
                id: mix.source.lowercased().replacingOccurrences(of: " ", with: "-"),
                source: mix.source,
                downloads: downloads,
                netRevenue: storeDataWaiting ? .waiting(Self.waitingNote) : .value(money(cents: cents)),
                adSpend: adSpend(mix, revenueCents: cents),
                roas: roas(mix, revenueCents: cents),
                share: 0
            )
            return (row, downloads)
        }
        let sum = parts.reduce(0) { $0 + $1.1 }
        return parts.map { row, downloads in
            TrafficRow(id: row.id, source: row.source, downloads: row.downloads, netRevenue: row.netRevenue,
                       adSpend: row.adSpend, roas: row.roas, share: sum > 0 ? downloads / sum : 0)
        }
    }

    /// The stress scenario's first pinned app gets the long tables.
    private func isStressShowcase(_ app: DemoApp) -> Bool {
        scenario == .stress && app.summary.id == DemoProductStress.appID
    }

    /// Spend for a known ROAS: revenue divided by it, at least one cent.
    private func spendCents(_ roas: Double, revenueCents: Int) -> Int {
        max(1, Int((Double(revenueCents) / roas).rounded()))
    }

    private func adSpend(_ mix: TrafficMix, revenueCents: Int) -> Availability<Money> {
        guard let roas = mix.roas, !storeDataWaiting else { return .notConnected(mix.ads) }
        return .value(money(cents: spendCents(roas, revenueCents: revenueCents)))
    }

    private func roas(_ mix: TrafficMix, revenueCents: Int) -> Availability<Double>? {
        guard mix.paid else { return nil }
        guard let roas = mix.roas else { return .notConnected(mix.ads) }
        if storeDataWaiting {
            return .waiting(Self.waitingNote)
        }
        return .value(Double(revenueCents) / Double(spendCents(roas, revenueCents: revenueCents)))
    }

    private func countries(_ app: DemoApp, _ filter: StoreFilter, _ range: Range<Int>) -> [CountryRow] {
        let series = app.series(for: filter)
        guard !storeDataWaiting, !series.isEmpty else { return [] }
        let downloads = total([app], filter, \.downloads, range)
        let paid = total([app], filter, \.paid, range)
        let revenue = total([app], filter, \.revenueCents, range)
        let paidRate = downloads > 0 ? Double(paid) / Double(downloads) : 0
        let mixes = isStressShowcase(app) ? DemoProductStress.countries : baseCountryMix
        return mixes.map { mix in
            let countryDownloads = series.reduce(0.0) { sum, item in
                let share = item.store == .appStore ? mix.appStore : mix.googlePlay
                return sum + Double(item.downloads[range].reduce(0, +)) * share
            }.rounded()
            let downloadShare = downloads > 0 ? countryDownloads / Double(downloads) : 0
            let toPaid = downloadShare > 0 ? min(1, paidRate * mix.revenue / downloadShare) : 0
            return CountryRow(
                id: mix.name.lowercased().replacingOccurrences(of: " ", with: "-"),
                country: mix.name,
                downloads: countryDownloads,
                netRevenue: money(cents: Int((Double(revenue) * mix.revenue).rounded())),
                toPaid: (toPaid * 1000).rounded() / 1000
            )
        }
    }

    private func productProvenance(_ query: MetricQuery) -> [String: Provenance] {
        let stores = storesText(query.store)
        let range = days.last.map { DemoCalendar.label(of: query.range, lastDay: $0) } ?? ""
        let storeSync = lastSyncText(storeKinds(query.store), now: query.now)
        let row = ProvenanceRow.init(label:text:)
        return [
            "funnel": Provenance(rows: [
                row("Page views", "\(stores) store listing reports"),
                row("Downloads", "\(stores) install reports"),
                row("Trials, paid", "RevenueCat"),
                row("Range", range),
                row("Last sync", storeSync)
            ]),
            "health": Provenance(rows: [
                row("Versions", "\(stores) version and release status"),
                row("Rating", "\(stores) ratings by version"),
                row("Crashes", "Firebase Crashlytics has no public API; not available in this version"),
                row("Stores", query.store.topBarLabel),
                row("Last sync", storeSync)
            ]),
            "traffic": Provenance(rows: [
                row("Store search", "\(stores) acquisition reports"),
                row("Ads", "Apple Search Ads, Google Ads: not connected"),
                row("Revenue", "RevenueCat, after store fees"),
                row("Range", range)
            ]),
            "countries": Provenance(rows: [
                row("Downloads", "\(stores) install reports by country"),
                row("Revenue", "RevenueCat by country, after store fees"),
                row("Stores", query.store.topBarLabel),
                row("Range", range),
                row("Last sync", storeSync)
            ]),
            "productReviews": Provenance(rows: [
                row("Source", "\(stores) reviews"),
                row("Stores", query.store.topBarLabel),
                row("Note", "Google Play only returns the last 7 days. Older ones will come from this Mac’s archive."),
                row("Last sync", storeSync)
            ])
        ]
    }
}
