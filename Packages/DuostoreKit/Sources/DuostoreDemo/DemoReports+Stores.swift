import DuostoreCore
import Foundation

/// The App Store Connect and Google Play reports: one row per app on the store, over the range's window, which
/// is the one the overview tiles use.
extension DemoWorld {
    private struct StoreFigures {
        var figures: [ReportFigure]
        var daily: [ReportSeries]
    }

    /// The last day of the month before `now`, the last day Google Play's earnings reports cover.
    static func playEarningsThrough(now: Date) -> Date {
        let monthStart = UTCDays.calendar.dateInterval(of: .month, for: now)?.start ?? UTCDays.start(of: now)
        return monthStart.addingTimeInterval(-86400)
    }

    /// The apps on `store` that the query's app filter keeps.
    private func storeApps(_ store: Store, _ query: SourceReportQuery) -> [DemoApp] {
        apps.filter { app in
            app.isOn(.only(store)) && (query.app.map { $0 == app.summary.id } ?? true)
        }
    }

    // MARK: - App Store Connect

    func appStoreReport(_ query: SourceReportQuery, _ window: DayWindow) -> SourceReport {
        let kept = storeApps(.appStore, query)
        let total = appStoreFigures(query.app != nil && kept.isEmpty ? nil : kept, window)
        return SourceReport(
            source: .appStoreConnect, query: query, scope: .perApp, asOf: storeDataWaiting ? nil : days.last,
            figures: total.figures, daily: total.daily,
            rows: kept.map { app in
                ReportRow(app: app.summary.id, sourceID: "demo-asc-\(app.summary.id.rawValue)",
                          name: app.summary.name, store: .appStore, figures: appStoreFigures([app], window).figures)
            },
            notes: []
        )
    }

    /// Net revenue and downloads as the App Store tiles add them, and the mean of the apps' current ratings;
    /// not available when `kept` is nil. Net revenue has no original amount: App Store proceeds mix currencies.
    private func appStoreFigures(_ kept: [DemoApp]?, _ window: DayWindow) -> StoreFigures {
        let filter = StoreFilter.only(.appStore)
        let absent = Availability<Double>.notAvailable(from: .appStoreConnect)
        var revenue = absent, downloads = absent, rating = absent
        var series: [ReportSeries] = []
        if kept != nil, storeDataWaiting {
            let waiting = Availability<Double>.waiting(Self.reportWaitingNote)
            (revenue, downloads, rating) = (waiting, waiting, waiting)
        } else if let kept {
            let sales = daily(kept, filter, \.revenueCents, window.current)
            let installs = daily(kept, filter, \.downloads, window.current)
            revenue = .value(Double(sales.reduce(0, +)) / 100)
            downloads = .value(Double(installs.reduce(0, +)))
            let ratings = kept.compactMap { ratingHundredths($0, filter, at: days.count - 1) }
            if !ratings.isEmpty { rating = .value(Double(ratings.reduce(0, +)) / Double(ratings.count) / 100) }
            series = [ReportSeries(figureID: "netRevenue", days: spark(sales, window.current, scale: 100)),
                      ReportSeries(figureID: "downloads", days: spark(installs, window.current))]
        }
        return StoreFigures(
            figures: [
                ReportFigure(id: "netRevenue", title: "Net revenue", unit: .money, value: revenue,
                             currency: Self.currencyCode),
                countFigure("downloads", "Downloads", downloads),
                ReportFigure(id: "rating", title: "Average rating", unit: .rating, value: rating)
            ],
            daily: series
        )
    }

    // MARK: - Google Play

    /// Earnings for the days up to the end of last month, estimated sales for the days after; installs, ratings and
    /// crash counts from `playStats`, crash and ANR rates from `playVitals`.
    func googlePlayReport(_ query: SourceReportQuery, _ window: DayWindow) -> SourceReport {
        let kept = storeApps(.googlePlay, query)
        let shown = query.app != nil && kept.isEmpty ? nil : kept
        let through = Self.playEarningsThrough(now: query.now)
        let total = playFigures(shown, window, through: through)
        let stats = playStats(shown, window, query.breakdown)
        let vitals = playVitals(shown, window)
        return SourceReport(
            source: .googlePlay, query: query, scope: .perApp, asOf: storeDataWaiting ? nil : days.last,
            figures: total.figures + stats.figures + vitals.figures,
            daily: total.daily + stats.daily + vitals.daily,
            rows: kept.map { app in
                ReportRow(app: app.summary.id, sourceID: "com.demo.\(app.summary.id.rawValue)",
                          name: app.summary.name, store: .googlePlay,
                          figures: playFigures([app], window, through: through).figures
                              + playStats([app], window).figures + playVitals([app], window).figures)
            },
            notes: ["Earnings cover the months with a finished earnings report; later days show estimated sales."]
                + stats.notes + vitals.notes,
            breakdown: stats.breakdown
        )
    }

    private func playFigures(_ kept: [DemoApp]?, _ window: DayWindow, through: Date) -> StoreFigures {
        var earnings = Availability<Double>.notAvailable(from: .googlePlay)
        var estimate = earnings
        var series: [ReportSeries] = []
        if kept != nil, storeDataWaiting {
            earnings = .waiting(Self.reportWaitingNote)
            estimate = earnings
        } else if let kept {
            let sales = daily(kept, .only(.googlePlay), \.revenueCents, window.current)
            let covered = window.current.map { days[$0] <= through }
            let earned = zip(sales, covered).map { $1 ? $0 : 0 }
            let estimated = zip(sales, covered).map { $1 ? 0 : $0 }
            earnings = covered.contains(true)
                ? .value(Double(earned.reduce(0, +)) / 100) : .waiting("Waiting for Google Play's earnings reports")
            estimate = .value(Double(estimated.reduce(0, +)) / 100)
            series = [ReportSeries(figureID: "earnings", days: spark(earned, window.current, scale: 100)),
                      ReportSeries(figureID: "estimatedSales", days: spark(estimated, window.current, scale: 100))]
        }
        return StoreFigures(
            figures: [moneyFigure("earnings", "Earnings", earnings),
                      moneyFigure("estimatedSales", "Estimated sales", estimate, estimated: true)],
            daily: series
        )
    }
}
