import DuostoreCore
import Foundation

/// Google Play in net revenue. Its earnings reports are monthly and exact, so they are in the value for the days
/// they cover; for the days after, its estimated sales (before tax and Google's fee) are beside the value, never
/// in it. A joined Google Play app's money counts under the App Store app it is shown as.
extension LiveStore {
    static let storesRevenueSub = "Proceeds after store fees"
    static let waitingForEarnings = "Waiting for Google Play’s monthly earnings report"
    static let playEarningsSource = "Google Play earnings reports"
    static let playNotAllowed = "Google Play’s report files cannot be read yet. Give the service account "
        + "“View financial data, orders, and cancellation survey responses” in Play Console › Users and "
        + "permissions; Google can take up to a day to apply it."
    static let playNoReportsAddress = "Earnings, estimated sales, installs, ratings and crash counts need the reports "
        + "address: add it in Sources › Google Play › Edit…"
    static let playUnreadable = "Duostore could not read Google Play’s report files: their columns are not the "
        + "ones it knows. Reviews still sync."

    /// What a revenue figure is built from: each shown store's exact proceeds, Google Play's estimate after its
    /// earnings, and why a store's part is missing.
    struct RevenueParts {
        /// App Store sales; nil when the App Store is not shown or its sales are missing.
        var appStore: [SalesEntry]?
        /// Google Play earnings under the ids apps are shown as; nil when Google Play is not shown or its
        /// reports cannot be read.
        var play: [SalesEntry]?
        var estimate: [SalesEntry] = []
        /// The last day Google Play's earnings reports cover.
        var through: Date?
        var missing: [(kind: SourceKind, sentence: String)] = []

        var hasExact: Bool {
            appStore != nil || play != nil
        }

        var exact: [SalesEntry] {
            (appStore ?? []) + (play ?? [])
        }

        /// Google Play alone, with no day of `days` in its earnings reports: there is no exact number yet.
        func waitsForEarnings(_ days: [Date]) -> Bool {
            appStore == nil && play != nil && !(through.map { last in days.contains { $0 <= last } } ?? false)
        }

        /// The stores whose exact proceeds are in a value over `days`: Google Play only when its earnings reports
        /// cover one of the days.
        func coverage(_ days: [Date]) -> Coverage {
            var coverage: [(Store, SourceKind)] = []
            if appStore != nil {
                coverage.append((.appStore, .appStoreConnect))
            }
            if play != nil, let through, days.contains(where: { $0 <= through }) {
                coverage.append((.googlePlay, .googlePlay))
            }
            return Coverage(stores: coverage.map(\.0), sources: coverage.map(\.1))
        }

        /// What the value is, and through which day it has Google Play when `days` run past its earnings.
        func sub(_ days: [Date]) -> String {
            guard play != nil else { return LiveStore.revenueSub }
            guard let through, passesEarnings(days), coverage(days).stores.contains(.googlePlay) else {
                return LiveStore.storesRevenueSub
            }
            return "\(LiveStore.storesRevenueSub), Google Play through \(CurrencyRates.dayText(through))"
        }

        /// Whether `days` run past Google Play's earnings reports.
        func passesEarnings(_ days: [Date]) -> Bool {
            guard play != nil, let last = days.last else { return false }
            return through.map { last > $0 } ?? true
        }
    }

    func playSales(_ filter: StoreFilter) -> GooglePlaySales? {
        filter.includes(.googlePlay) ? snapshots[.googlePlay]?.googlePlaySales : nil
    }

    /// Every store the filter shows when `app` is nil; otherwise only those the app is on. Nil when none is.
    func revenueParts(_ filter: StoreFilter, app: AppID? = nil) -> RevenueParts? {
        var parts = RevenueParts()
        var included = false
        if let snapshot = appStoreSales(filter), app.map({ sourceKind(of: $0) == .appStoreConnect }) ?? true {
            included = true
            if let sentence = Self.missingSales(snapshot.salesState) {
                parts.missing.append((.appStoreConnect, sentence))
            } else {
                parts.appStore = snapshot.sales
            }
        }
        let ids = joinedIDs
        let onPlay = app.map { sourceKind(of: $0) == .googlePlay || ids.values.contains($0) } ?? true
        if let sales = playSales(filter), onPlay {
            included = true
            switch sales.state {
            case .loaded:
                parts.play = sales.earnings.map { $0.shown(as: ids[$0.app]) }
                parts.estimate = sales.estimate.map { $0.shown(as: ids[$0.app]) }
                parts.through = sales.earningsThrough
            case .notAllowed:
                parts.missing.append((.googlePlay, Self.playNotAllowed))
            case .unreadable:
                parts.missing.append((.googlePlay, Self.playUnreadable))
            }
        }
        return included ? parts : nil
    }

    /// The Data source line for the stores whose exact proceeds are in the value.
    static func revenueSource(_ parts: RevenueParts) -> String {
        switch (parts.appStore != nil, parts.play != nil) {
        case (true, true): "\(salesSource) and \(playEarningsSource)"
        case (false, true): playEarningsSource
        default: salesSource
        }
    }

    /// How far Google Play's earnings reports go.
    static func playEarningsCover(_ through: Date?) -> String {
        through.map { "Exact, through \(CurrencyRates.dayText($0)), from Google’s monthly earnings reports" }
            ?? "No monthly earnings report yet; Google publishes one early in the next month"
    }

    /// The rows about Google Play's part: what its earnings cover, its estimate, and a store left out.
    static func playRows(_ parts: RevenueParts, estimate: String?) -> [ProvenanceRow] {
        var rows: [ProvenanceRow] = []
        if parts.play != nil {
            rows.append(ProvenanceRow(label: "Google Play earnings", text: playEarningsCover(parts.through)))
        }
        if let estimate {
            let after = parts.through.map { " after \(CurrencyRates.dayText($0))" } ?? ""
            rows.append(ProvenanceRow(
                label: "Google Play estimate",
                text: "\(estimate) of orders charged\(after), before tax and Google’s fee; not in the value. "
                    + "Google’s monthly earnings report gives the exact amount after the month ends"
            ))
        }
        for part in parts.missing {
            rows.append(ProvenanceRow(label: part.kind == .googlePlay ? "Google Play" : "App Store",
                                      text: part.sentence))
        }
        return rows
    }

    /// Google Play's exact earnings and its estimate over the range, for MCP; nil without a reports address or
    /// when the filter hides Google Play.
    func playSalesOverview(_ query: MetricQuery, apps: [AppSummary]) -> PlaySalesOverview? {
        guard let sales = playSales(query.store) else { return nil }
        let state: PlaySalesOverview.State = switch sales.state {
        case .loaded: .loaded
        case .notAllowed: .notAllowed
        case .unreadable: .unreadable
        }
        guard state == .loaded, let parts = revenueParts(query.store), let play = parts.play else {
            return PlaySalesOverview(state: state, earningsThrough: nil, earnings: .notAvailable(from: .googlePlay),
                                     estimate: .notAvailable(from: .googlePlay))
        }
        guard let rates, rates.lists(displayCurrency) else {
            return PlaySalesOverview(state: state, earningsThrough: parts.through,
                                     earnings: .waiting(Self.waitingForRates), estimate: .waiting(Self.waitingForRates))
        }
        let ids = Set(apps.map(\.id))
        let days = Set(DayRanges(query.range, now: query.now).current)
        let money = { (entries: [SalesEntry]) -> Availability<Money> in
            let converted = Self.converted(entries.filter { ids.contains($0.app) && days.contains($0.day) },
                                           rates: rates, to: self.displayCurrency)
            return .value(Money(amount: Self.rounded(converted.amount), currencyCode: self.displayCurrency))
        }
        return PlaySalesOverview(state: state, earningsThrough: parts.through, earnings: money(play),
                                 estimate: money(parts.estimate))
    }

    /// A "Needs your attention" row when Google Play is in the filter and its report files cannot be read.
    func playSalesItems(_ filter: StoreFilter) -> [AttentionItem] {
        switch playSales(filter)?.state {
        case .notAllowed:
            [AttentionItem(
                id: "play-reports-not-allowed", level: .warning, title: "Google Play’s report files cannot be read yet",
                detail: "Give the service account “View financial data, orders, and cancellation survey responses” "
                    + "in Play Console › Users and permissions. Google can take up to a day to apply it.",
                action: "Open", target: .sources
            )]
        case .unreadable:
            [AttentionItem(
                id: "play-reports-unreadable", level: .warning,
                title: "Duostore could not read Google Play’s report files",
                detail: "Their columns are not the ones Duostore knows. Reviews still sync.",
                action: "Open", target: .sources
            )]
        case .loaded, nil:
            []
        }
    }
}

private extension SalesEntry {
    /// The same entry under the App Store app a Google Play app is joined to, when it is.
    func shown(as target: AppID?) -> SalesEntry {
        guard let target else { return self }
        return SalesEntry(day: day, app: target, country: country, kind: kind, units: units, proceeds: proceeds,
                          currency: currency)
    }
}
