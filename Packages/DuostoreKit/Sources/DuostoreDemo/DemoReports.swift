import DuostoreCore
import Foundation

/// The sample's per-source reports. The store reports come from the same series as the overview tiles, so a
/// store's report and its tile agree; RevenueCat's figures add up the subscription series; AdMob and Firebase
/// Analytics are invented, deterministic numbers. All money is in the demo's display currency (US dollars).
extension DemoWorld {
    static let currencyCode = "USD"
    static let reportWaitingNote = "Waiting for the first sync"
    static let wholeProject = "RevenueCat gives these for the whole project, not per app or store"
    /// The days RevenueCat's "revenue" covers, as its overview gives them ("P28D").
    static let revenuePeriodDays = 28
    /// What each subscriber pays a month, so MRR follows the subscribers.
    private static let monthlyPrice = 4.99

    /// Checks the filters, then that the source is connected in this scenario, then that the app exists.
    func sourceReport(_ query: SourceReportQuery) throws -> SourceReport {
        let query = try query.validated()
        guard let status = sources.first(where: { $0.kind == query.source }), status.state != .notConnected else {
            throw SourceReportError.noData(query.source)
        }
        if let app = query.app, !apps.contains(where: { $0.summary.id == app }) {
            throw RepositoryError.unknownApp(app)
        }
        let window = DayWindow(query.effectiveRange, days: days)
        switch query.source {
        case .appStoreConnect: return appStoreReport(query, window)
        case .googlePlay: return googlePlayReport(query, window)
        case .revenueCat: return revenueCatReport(query, window)
        case .adMob: return adMobReport(query, window)
        case .firebaseAnalytics: return firebaseReport(query, window)
        }
    }

    func reportMoney(_ amount: Double) -> Money {
        Money(amount: Decimal(Int((amount * 100).rounded())) / 100, currencyCode: Self.currencyCode)
    }

    /// A money figure whose amount is also its original: the demo has one currency.
    func moneyFigure(
        _ id: String, _ title: String, _ value: Availability<Double>, estimated: Bool = false
    ) -> ReportFigure {
        var original: Money?
        if case let .value(amount) = value { original = reportMoney(amount) }
        return ReportFigure(id: id, title: title, unit: .money, value: value, currency: Self.currencyCode,
                            original: original, estimated: estimated)
    }

    func countFigure(
        _ id: String, _ title: String, _ value: Availability<Double>, estimated: Bool = false
    ) -> ReportFigure {
        ReportFigure(id: id, title: title, unit: .count, value: value, estimated: estimated)
    }

    // MARK: - RevenueCat

    /// The latest active subscribers and trials over every app, 28 days of revenue, and the days of the range from the
    /// same series.
    func revenueCatReport(_ query: SourceReportQuery, _ window: DayWindow) -> SourceReport {
        let latest = days.count - 1, shown = window.current
        let subscribers = daily(apps, .all, \.subscribers, shown).map(Double.init)
        let trials = daily(apps, .all, \.trials, shown).map(Double.init)
        let revenue = daily(apps, .all, \.revenueCents, shown).map { Double($0) / 100 }
        let subscribersNow = Double(total(apps, .all, \.subscribers, latest ..< days.count))
        let trialsNow = Double(total(apps, .all, \.trials, latest ..< days.count))
        let lastDays = max(0, days.count - Self.revenuePeriodDays) ..< days.count
        return SourceReport(
            source: .revenueCat, query: query, scope: .project, asOf: days.last,
            figures: [
                countFigure("active_subscriptions", "Active subscriptions", .value(subscribersNow)),
                countFigure("active_trials", "Active trials", .value(trialsNow)),
                moneyFigure("mrr", "Monthly recurring revenue", .value(subscribersNow * Self.monthlyPrice)),
                moneyFigure("revenue", "Revenue",
                            .value(Double(total(apps, .all, \.revenueCents, lastDays)) / 100)),
                moneyFigure("revenueInRange", "Revenue in the range",
                            .value(Double(total(apps, .all, \.revenueCents, shown)) / 100))
            ],
            daily: [
                series("active_subscriptions", subscribers, shown),
                series("active_trials", trials, shown),
                series("mrr", subscribers.map { $0 * Self.monthlyPrice }, shown),
                series("revenue", revenue, shown)
            ],
            rows: [], notes: [
                Self.wholeProject, "Revenue is gross revenue over the last \(Self.revenuePeriodDays) days.",
                "The range applies to the daily series and to “Revenue in the range”; the other figures are RevenueCat's "
                    + "current ones.",
                "Revenue in the range adds up RevenueCat's days through \(Self.dayText(days[latest])), less refunds and "
                    + "before taxes and store fees."
            ]
        )
    }
}
