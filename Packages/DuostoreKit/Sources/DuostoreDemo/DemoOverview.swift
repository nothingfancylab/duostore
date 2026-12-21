import DuostoreCore
import Foundation

extension DemoWorld {
    func overview(_ query: MetricQuery) -> OverviewSnapshot {
        guard !apps.isEmpty else {
            return OverviewSnapshot(kpis: notConnectedKPIs(query), attention: [], pulse: [], waitingReviews: [],
                                    firstSync: nil)
        }
        let shown = apps.filter { $0.isOn(query.store) }
        let window = DayWindow(query.range, days: days)
        let waiting = sortedReviews { $0.state == .needsReply && query.store.includes($0.store) }
        return OverviewSnapshot(
            kpis: [
                revenueKPI(shown, query, window),
                subscribersKPI(shown, query, window),
                downloadsKPI(shown, query, window),
                ratingKPI(shown, query, window)
            ],
            attention: attention(query),
            pulse: shown.map { pulseRow($0, query, window) },
            waitingReviews: Array(waiting.prefix(3)),
            firstSync: firstSync
        )
    }

    private func rangeLabel(_ query: MetricQuery) -> String {
        days.last.map { DemoCalendar.label(of: query.range, lastDay: $0) } ?? ""
    }

    private func revenueProvenance(_ query: MetricQuery) -> Provenance {
        Provenance(rows: [
            ProvenanceRow(label: "Source", text: "\(storesText(query.store)) sales and earnings reports, RevenueCat"),
            ProvenanceRow(label: "Range", text: rangeLabel(query)),
            ProvenanceRow(label: "Time zone", text: "App Store: Pacific Time · Google Play: report day"),
            ProvenanceRow(label: "Last sync",
                          text: lastSyncText(storeKinds(query.store) + [.revenueCat], now: query.now))
        ])
    }

    private func subscribersProvenance(_ query: MetricQuery) -> Provenance {
        Provenance(rows: [
            ProvenanceRow(label: "Source", text: "RevenueCat, active subscriptions"),
            ProvenanceRow(label: "Stores", text: query.store.topBarLabel),
            ProvenanceRow(label: "Range", text: "Today, compared with " + rangeLabel(query).lowercased()),
            ProvenanceRow(label: "Time zone", text: "UTC"),
            ProvenanceRow(label: "Last sync", text: lastSyncText([.revenueCat], now: query.now))
        ])
    }

    private func downloadsProvenance(_ query: MetricQuery) -> Provenance {
        Provenance(rows: [
            ProvenanceRow(label: "Source", text: "\(storesText(query.store)) install reports"),
            ProvenanceRow(label: "Range", text: rangeLabel(query)),
            ProvenanceRow(label: "Time zone", text: "Each store’s own report day"),
            ProvenanceRow(label: "Last sync", text: lastSyncText(storeKinds(query.store), now: query.now))
        ])
    }

    private func ratingProvenance(_ query: MetricQuery) -> Provenance {
        Provenance(rows: [
            ProvenanceRow(label: "Source", text: "\(storesText(query.store)) ratings"),
            ProvenanceRow(label: "Calculation", text: "Mean of each app’s current rating"),
            ProvenanceRow(label: "Range", text: "Current rating, change over " + rangeLabel(query).lowercased()),
            ProvenanceRow(label: "Last sync", text: lastSyncText(storeKinds(query.store), now: query.now))
        ])
    }

    private func notConnectedKPIs(_ query: MetricQuery) -> [KPI] {
        [
            KPI(title: "Net revenue", value: .notConnected(.appStoreConnect), delta: nil,
                sub: "Needs App Store Connect or Google Play", spark: [], provenance: revenueProvenance(query)),
            KPI(title: "Active subscribers", value: .notConnected(.revenueCat), delta: nil,
                sub: "Needs RevenueCat", spark: [], provenance: subscribersProvenance(query)),
            KPI(title: "Downloads", value: .notConnected(.appStoreConnect), delta: nil,
                sub: "Needs App Store Connect or Google Play", spark: [], provenance: downloadsProvenance(query)),
            KPI(title: "Average rating", value: .notConnected(.appStoreConnect), delta: nil,
                sub: "Needs App Store Connect or Google Play", spark: [], provenance: ratingProvenance(query))
        ]
    }

    private func revenueKPI(_ shown: [DemoApp], _ query: MetricQuery, _ window: DayWindow) -> KPI {
        guard !storeDataWaiting else {
            return KPI(title: "Net revenue", value: .waiting(Self.waitingNote), delta: nil,
                       sub: Self.waitingNote, spark: [], provenance: revenueProvenance(query))
        }
        let daily = daily(shown, query.store, \.revenueCents, window.current)
        let current = daily.reduce(0, +)
        let previous = total(shown, query.store, \.revenueCents, window.previous)
        return KPI(
            title: "Net revenue",
            value: .value(Format.money(money(cents: current))),
            delta: Delta(current: Double(current), previous: Double(previous)),
            sub: "After store fees",
            spark: spark(daily, window.current, scale: 100),
            provenance: revenueProvenance(query),
            covers: storeCoverage(shown, query.store)
        )
    }

    /// The stores whose series a tile adds, in `Store.allCases` order: those the filter includes and a shown app
    /// is on.
    private func shownStores(_ shown: [DemoApp], _ filter: StoreFilter) -> [Store] {
        Store.allCases.filter { store in
            filter.includes(store) && shown.contains { $0.isOn(.only(store)) }
        }
    }

    /// The shown stores and their sources: what the revenue and downloads tiles add up. AdMob is never in them.
    private func storeCoverage(_ shown: [DemoApp], _ filter: StoreFilter) -> Coverage {
        let stores = shownStores(shown, filter)
        return Coverage(stores: stores, sources: stores.map { $0 == .appStore ? .appStoreConnect : .googlePlay })
    }

    private func subscribersKPI(_ shown: [DemoApp], _ query: MetricQuery, _ window: DayWindow) -> KPI {
        let daily = daily(shown, query.store, \.subscribers, window.current)
        let today = daily.last ?? 0
        let before = window.current.lowerBound > 0
            ? total(shown, query.store, \.subscribers, (window.current.lowerBound - 1) ..< window.current.lowerBound)
            : nil
        let trials = total(shown, query.store, \.trials, window.current)
        let paid = total(shown, query.store, \.paid, window.current)
        let rate = trials > 0 ? Format.count(Double(paid) / Double(trials) * 100) + "%" : "—"
        return KPI(
            title: "Active subscribers",
            value: .value(Format.count(Double(today))),
            delta: before.map { Delta(current: Double(today), previous: Double($0)) },
            sub: storeDataWaiting ? "From RevenueCat" : "Trial to paid \(rate)",
            spark: spark(daily, window.current),
            provenance: subscribersProvenance(query),
            covers: Coverage(stores: [], sources: [.revenueCat])
        )
    }

    private func downloadsKPI(_ shown: [DemoApp], _ query: MetricQuery, _ window: DayWindow) -> KPI {
        guard !storeDataWaiting else {
            return KPI(title: "Downloads", value: .waiting(Self.waitingNote), delta: nil,
                       sub: "Waiting for store install reports", spark: [], provenance: downloadsProvenance(query))
        }
        let daily = daily(shown, query.store, \.downloads, window.current)
        let current = daily.reduce(0, +)
        let previous = total(shown, query.store, \.downloads, window.previous)
        return KPI(
            title: "Downloads",
            value: .value(Format.count(Double(current))),
            delta: Delta(current: Double(current), previous: Double(previous)),
            sub: "First-time installs",
            spark: spark(daily, window.current),
            provenance: downloadsProvenance(query),
            covers: storeCoverage(shown, query.store)
        )
    }

    private func meanRating(_ shown: [DemoApp], _ filter: StoreFilter, at index: Int) -> Double? {
        let values = shown.compactMap { ratingHundredths($0, filter, at: index) }
        guard !values.isEmpty else { return nil }
        return Double(values.reduce(0, +)) / Double(values.count) / 100
    }

    private func ratingKPI(_ shown: [DemoApp], _ query: MetricQuery, _ window: DayWindow) -> KPI {
        guard !storeDataWaiting else {
            return KPI(title: "Average rating", value: .waiting(Self.waitingNote), delta: nil,
                       sub: "Waiting for ratings", spark: [], provenance: ratingProvenance(query))
        }
        let current = meanRating(shown, query.store, at: days.count - 1)
        let previous = window.current.lowerBound > 0
            ? meanRating(shown, query.store, at: window.current.lowerBound - 1)
            : nil
        let spark = window.current.compactMap { index in
            meanRating(shown, query.store, at: index).map { DayValue(day: days[index], value: $0) }
        }
        let delta = current.flatMap { now in previous.map { Delta(current: now, previous: $0) } }
        return KPI(
            title: "Average rating",
            value: .value(current.map { Format.rating($0) + " ★" } ?? "—"),
            delta: delta,
            sub: "Mean of the \(Format.count(Double(shown.count))) apps shown",
            spark: spark,
            provenance: ratingProvenance(query),
            // Ratings come from no connected source, so the rating covers stores only.
            covers: current == nil ? .none : Coverage(stores: shownStores(shown, query.store), sources: [])
        )
    }

    private func pulseRow(_ app: DemoApp, _ query: MetricQuery, _ window: DayWindow) -> PulseRow {
        let toReply = needsReplyCount(query.store, app: app.summary.id)
        guard !storeDataWaiting else {
            return PulseRow(app: app.summary, netRevenue: .waiting(Self.waitingNote),
                            downloads: .waiting(Self.waitingNote), rating: nil, toReply: toReply, trend: [])
        }
        let revenue = daily([app], query.store, \.revenueCents, window.current)
        let downloads = total([app], query.store, \.downloads, window.current)
        let rating = ratingHundredths(app, query.store, at: days.count - 1).map { Double($0) / 100 }
        return PulseRow(
            app: app.summary,
            netRevenue: .value(money(cents: revenue.reduce(0, +))),
            downloads: .value(Double(downloads)),
            rating: rating,
            toReply: toReply,
            trend: spark(revenue, window.current, scale: 100)
        )
    }
}
