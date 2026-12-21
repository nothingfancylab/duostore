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
        case .revenueCat: return revenueCatReport(query)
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

    /// The latest active subscribers and trials over every app, and 28 days of revenue.
    func revenueCatReport(_ query: SourceReportQuery) -> SourceReport {
        let all = apps.flatMap(\.series)
        let latest = days.count - 1
        let subscribers = Double(all.reduce(0) { $0 + $1.subscribers[latest] })
        let trials = Double(all.reduce(0) { $0 + $1.trials[latest] })
        let revenueDays = max(0, days.count - Self.revenuePeriodDays) ..< days.count
        let revenue = Double(all.reduce(0) { total, series in
            total + revenueDays.reduce(0) { $0 + series.revenueCents[$1] }
        })
        return SourceReport(
            source: .revenueCat, query: query, scope: .project, asOf: days.last,
            figures: [
                countFigure("active_subscriptions", "Active subscriptions", .value(subscribers)),
                countFigure("active_trials", "Active trials", .value(trials)),
                moneyFigure("mrr", "Monthly recurring revenue", .value(subscribers * 4.99)),
                moneyFigure("revenue", "Revenue", .value(revenue / 100))
            ],
            daily: [], rows: [], notes: [
                Self.wholeProject, "Revenue is gross revenue over the last \(Self.revenuePeriodDays) days."
            ]
        )
    }
}
