import DuostoreCore
import Foundation

/// The Firebase Analytics report, and the rows it shares with the AdMob report (DemoReports+AdMob). Their numbers are
/// invented but fixed: each app's and store's days come from a generator seeded by the app id and the store, so the
/// same world always gives the same report.
extension DemoWorld {
    static let streamsAddedUp = "Active users are a daily average per stream; streams are added together."

    /// One AdMob app or Firebase stream: the app it matches (nil for none), the store, and a value per world day.
    struct AdRow {
        let app: AppID?
        let name: String
        let sourceID: String
        let store: Store
        let impressions: [Double]
        let earnings: [Double]
        let clicks: [Double]
        let adRequests: [Double]
        let matchedRequests: [Double]
        let activeUsers: [Double]
        let newUsers: [Double]
        let sessions: [Double]
    }

    /// FNV-1a, so the seed does not depend on Swift's per-run string hashing.
    private static func seed(_ text: String) -> UInt64 {
        text.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01B3 }
    }

    func adRow(_ app: AppID?, name: String, store: Store, key: String) -> AdRow {
        var generator = SeededGenerator(seed: Self.seed(key))
        let impressionBase = generator.between(800, 6000)
        let revenuePerThousand = generator.between(0.8, 4.5)
        let activeBase = generator.between(200, 2500)
        let newShare = generator.between(0.1, 0.25)
        let sessionsPerUser = generator.between(1.6, 2.4)
        // A generator of its own, so the other figures do not depend on these.
        var requestGenerator = SeededGenerator(seed: Self.seed("\(key)-requests"))
        let clickShare = requestGenerator.between(0.008, 0.03)
        let matchShare = requestGenerator.between(0.85, 0.98)
        let shownShare = requestGenerator.between(0.75, 0.95)
        var row = (impressions: [Double](), earnings: [Double](), active: [Double](), new: [Double](),
                   sessions: [Double]())
        for day in days {
            let weekend = DemoCalendar.isWeekend(day) ? 1.1 : 1.0
            let impressions = (impressionBase * weekend * generator.between(0.85, 1.15)).rounded()
            let active = (activeBase * weekend * generator.between(0.9, 1.1)).rounded()
            row.impressions.append(impressions)
            row.earnings.append((impressions * revenuePerThousand / 10).rounded() / 100)
            row.active.append(active)
            row.new.append((active * newShare).rounded())
            row.sessions.append((active * sessionsPerUser).rounded())
        }
        let matched = row.impressions.map { ($0 / shownShare).rounded() }
        return AdRow(app: app, name: name, sourceID: "demo-\(key)", store: store, impressions: row.impressions,
                     earnings: row.earnings, clicks: row.impressions.map { ($0 * clickShare).rounded() },
                     adRequests: matched.map { ($0 / matchShare).rounded() }, matchedRequests: matched,
                     activeUsers: row.active, newUsers: row.new, sessions: row.sessions)
    }

    private func platform(_ store: Store) -> String {
        store == .appStore ? "ios" : "android"
    }

    /// Every app on every store it is on, in app order.
    func adRows(prefix: String) -> [AdRow] {
        apps.flatMap { app in
            app.series.map { series in
                adRow(app.summary.id, name: app.summary.name, store: series.store,
                      key: "\(prefix)-\(app.summary.id.rawValue)-\(platform(series.store))")
            }
        }
    }

    /// Whether the query's app or store filter keeps no row: then the totals are not available, never zero.
    func keepsNothing(_ rows: [AdRow], _ query: SourceReportQuery) -> Bool {
        rows.isEmpty && (query.app != nil || query.store != nil)
    }

    /// The rows the query's store and app filters keep.
    func kept(_ rows: [AdRow], _ query: SourceReportQuery) -> [AdRow] {
        rows.filter { row in
            (query.store.map { $0 == row.store } ?? true) && (query.app.map { $0 == row.app } ?? true)
        }
    }

    func total(_ rows: [AdRow], _ value: KeyPath<AdRow, [Double]>, _ range: Range<Int>) -> [Double] {
        range.map { index in rows.reduce(0) { $0 + $1[keyPath: value][index] } }
    }

    func series(_ id: String, _ values: [Double], _ range: Range<Int>) -> ReportSeries {
        ReportSeries(figureID: id, days: zip(range, values).map { DayValue(day: days[$0], value: $1) })
    }

    // MARK: - Firebase Analytics

    /// One row per data stream over the range; active users are the mean of a stream's days, streams are added.
    func firebaseReport(_ query: SourceReportQuery, _ window: DayWindow) -> SourceReport {
        let rows = kept(adRows(prefix: "firebase"), query)
        let range = window.current
        let figures = { (rows: [AdRow]?) -> (figures: [ReportFigure], daily: [ReportSeries]) in
            guard let rows, !storeDataWaiting else {
                let value = rows == nil
                    ? Availability<Double>.notAvailable(from: .firebaseAnalytics)
                    : .waiting(Self.reportWaitingNote)
                return ([countFigure("activeUsers", "Active users", value),
                         countFigure("newUsers", "New users", value),
                         countFigure("sessions", "Sessions", value)], [])
            }
            let mean = { (row: AdRow) in
                let values = range.map { row.activeUsers[$0] }
                return values.reduce(0, +) / Double(max(values.count, 1))
            }
            let active = total(rows, \.activeUsers, range), new = total(rows, \.newUsers, range)
            let sessions = total(rows, \.sessions, range)
            return ([countFigure("activeUsers", "Active users", .value(rows.reduce(0) { $0 + mean($1) })),
                     countFigure("newUsers", "New users", .value(new.reduce(0, +))),
                     countFigure("sessions", "Sessions", .value(sessions.reduce(0, +)))],
                    [series("activeUsers", active, range), series("newUsers", new, range),
                     series("sessions", sessions, range)])
        }
        let all = figures(keepsNothing(rows, query) ? nil : rows)
        return SourceReport(
            source: .firebaseAnalytics, query: query, scope: .perStream,
            asOf: storeDataWaiting ? nil : days.last, figures: all.figures, daily: all.daily,
            rows: rows.map { row in
                ReportRow(app: row.app, sourceID: row.sourceID, name: row.name, store: row.store,
                          figures: figures([row]).figures)
            },
            notes: [Self.streamsAddedUp]
        )
    }
}
