import DuostoreCore
import Foundation

/// The App Store Connect and Google Play reports, over the range's days up to yesterday (UTC), one row per app of
/// the source. An app the source has no rows for gives figures "not available from" the source, never zero.
extension LiveStore {
    /// A report's figures, their daily series and the notes about them.
    private struct StoreFigures {
        var figures: [ReportFigure]
        var daily: [ReportSeries]
        var notes: [String] = []
    }

    // MARK: - App Store Connect

    /// Net revenue and downloads are worked out as the overview's tiles work them out under an App Store filter,
    /// so the numbers are the same; the rating is the App Store lookup's. Net revenue has no original amount:
    /// the proceeds are in many currencies.
    func appStoreConnectReport(_ snapshot: SourceSnapshot, _ query: SourceReportQuery) -> SourceReport {
        let days = DayRanges(query.effectiveRange, now: query.now).current
        let apps = snapshot.apps.filter { app in query.app.map { shownID(app.id) == $0 } ?? true }
        let total = appStoreFigures(snapshot, ids: query.app != nil && apps.isEmpty ? nil : apps.map(\.id), days)
        return SourceReport(
            source: .appStoreConnect, query: query, scope: .perApp,
            asOf: snapshot.salesState == .loaded ? Self.lastDay(snapshot.sales.map(\.day), snapshot) : nil,
            figures: total.figures, daily: total.daily,
            rows: apps.map { app in
                DuostoreCore.ReportRow(
                    app: shownID(app.id),
                    sourceID: app.id.rawValue,
                    name: app.name,
                    store: .appStore,
                    figures: appStoreFigures(snapshot, ids: [app.id], days).figures
                )
            },
            notes: total.notes
        )
    }

    /// The figures of `ids`; not available when `ids` is nil (an app App Store Connect does not have).
    private func appStoreFigures(_ snapshot: SourceSnapshot, ids: [AppID]?, _ days: [Date]) -> StoreFigures {
        let absent = Availability<Double>.notAvailable(from: .appStoreConnect)
        var revenue = (value: absent, days: [DayValue]())
        var downloads = (value: absent, days: [DayValue]())
        var rating = absent
        var notes: [String] = []
        if let ids {
            let set = Set(ids)
            switch revenueBasis(snapshot) {
            case let .missing(sentence):
                notes.append(sentence)
            case let .waiting(note):
                revenue.value = .waiting(note)
            case let .ready(rates, code):
                let result = Self.dailyRevenue(snapshot.sales, apps: set, days: days, rates: rates, to: code)
                revenue = (.value(Self.double(Self.rounded(result.total))),
                           zip(days, result.daily).map { DayValue(day: $0, value: Self.double($1)) })
                notes += Self.unlistedNote(result.unlisted).map { [$0] } ?? []
            }
            if snapshot.salesState == .loaded {
                let daily = Self.downloads(snapshot.sales, apps: set, days: days)
                downloads = (.value(daily.reduce(0, +)), zip(days, daily).map { DayValue(day: $0, value: $1) })
            }
            let mean = appStoreRating(ids)
            rating = mean.value
            notes += mean.note.map { [$0] } ?? []
        }
        return StoreFigures(
            figures: [
                ReportFigure(id: "netRevenue", title: "Net revenue", unit: .money, value: revenue.value,
                             currency: displayCurrency),
                ReportFigure(id: "downloads", title: "Downloads", unit: .count, value: downloads.value),
                ReportFigure(id: "rating", title: "Average rating", unit: .rating, value: rating)
            ],
            daily: [ReportSeries(figureID: "netRevenue", days: revenue.days),
                    ReportSeries(figureID: "downloads", days: downloads.days)],
            notes: notes
        )
    }

    /// The apps' mean rating weighted by count, as the Average rating tile has it; not available, with a note,
    /// when none of them has a rating.
    private func appStoreRating(_ ids: [AppID]) -> (value: Availability<Double>, note: String?) {
        guard let ratings else { return (.waiting(Self.waitingForRatings), nil) }
        guard let mean = Self.weightedMean(ids.compactMap { ratings.apps[$0] }) else {
            return (.notAvailable(from: .appStoreConnect), Self.noRatings + ".")
        }
        return (.value(mean), nil)
    }

    // MARK: - Google Play

    /// Earnings for the days the monthly earnings reports cover; estimated sales for the days after, never in
    /// the earnings. Installs, ratings and crash counts come from `PlayStatsFigures`, crash and ANR rates from
    /// `PlayVitalsFigures`. A joined package's row is shown as its App Store app.
    func googlePlayReport(_ snapshot: SourceSnapshot, _ query: SourceReportQuery) -> SourceReport {
        let days = DayRanges(query.effectiveRange, now: query.now).current
        let packages = snapshot.apps.filter { app in query.app.map { shownID(app.id) == $0 } ?? true }
        let sales = snapshot.googlePlaySales
        let ids = packages.map(\.id)
        let total = playFigures(sales, ids: query.app != nil && packages.isEmpty ? nil : ids, days)
        let stats = PlayStatsFigures(snapshot, days)
        let vitals = PlayVitalsFigures(snapshot, days)
        let names = Dictionary(allApps.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let note = switch sales?.state {
        case .loaded: Self.playEarningsCover(sales?.earningsThrough)
        case .notAllowed: Self.playNotAllowed
        case .unreadable: Self.playUnreadable
        case nil: Self.playNoReportsAddress
        }
        return SourceReport(
            source: .googlePlay, query: query, scope: .perApp,
            asOf: Self.playAsOf(sales) ?? stats.installsThrough(ids),
            figures: total.figures + stats.figures(ids) + vitals.figures(ids),
            daily: total.daily + stats.daily(ids) + vitals.daily(ids),
            rows: packages.map { app in
                let shown = shownID(app.id)
                return DuostoreCore.ReportRow(
                    app: shown,
                    sourceID: app.id.rawValue,
                    name: names[shown] ?? app.name,
                    store: .googlePlay,
                    figures: playFigures(sales, ids: [app.id], days).figures + stats.figures([app.id])
                        + vitals.figures([app.id])
                )
            },
            notes: [note] + total.notes + stats.notes(ids, query.breakdown) + vitals.notes(ids),
            breakdown: query.breakdown.map { stats.breakdown($0, ids) }
        )
    }

    /// The last day the money files give: of the earnings reports or of the estimate.
    private static func playAsOf(_ sales: GooglePlaySales?) -> Date? {
        guard let sales, sales.state == .loaded else { return nil }
        return ((sales.earnings + sales.estimate).map(\.day) + [sales.earningsThrough].compactMap(\.self)).max()
    }

    /// The money of the packages `ids`; not available when `ids` is nil (an app Google Play does not have) or
    /// the report files are not read.
    private func playFigures(_ sales: GooglePlaySales?, ids: [AppID]?, _ days: [Date]) -> StoreFigures {
        let absent = ReportAmount(value: .notAvailable(from: .googlePlay))
        var earnings = absent, estimate = absent
        var series = (earnings: [DayValue](), estimate: [DayValue]())
        if let sales, sales.state == .loaded, let ids {
            let set = Set(ids)
            let covered = Set(days.filter { day in sales.earningsThrough.map { day <= $0 } ?? false })
            let after = Set(days).subtracting(covered)
            let earned = sales.earnings.filter { set.contains($0.app) && covered.contains($0.day) }
            let estimated = sales.estimate.filter { set.contains($0.app) && after.contains($0.day) }
            earnings = covered.isEmpty ? ReportAmount(value: .waiting(Self.waitingForEarnings))
                : reportAmount(earned, from: .googlePlay)
            estimate = reportAmount(estimated, from: .googlePlay)
            if case .value = earnings.value {
                series.earnings = dailyAmounts(earned, days: days)
            }
            if case .value = estimate.value {
                series.estimate = dailyAmounts(estimated, days: days)
            }
        }
        let code = displayCurrency
        return StoreFigures(
            figures: [
                ReportFigure(id: "earnings", title: "Earnings", unit: .money, value: earnings.value, currency: code,
                             original: earnings.original),
                ReportFigure(id: "estimatedSales", title: "Estimated sales", unit: .money, value: estimate.value,
                             currency: code, original: estimate.original, estimated: true)
            ],
            daily: [ReportSeries(figureID: "earnings", days: series.earnings),
                    ReportSeries(figureID: "estimatedSales", days: series.estimate)],
            notes: Self.unlistedNote(earnings.unlisted.union(estimate.unlisted)).map { [$0] } ?? []
        )
    }
}
