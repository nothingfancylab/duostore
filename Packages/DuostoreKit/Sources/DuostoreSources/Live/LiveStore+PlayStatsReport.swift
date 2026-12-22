import DuostoreCore
import Foundation

/// The installs, ratings and crash counts of the Google Play report, from the statistics files.
extension LiveStore {
    static let playStatsNotAllowed = "Google Play did not let Duostore read installs, ratings and crash counts. In "
        + "Play Console › Users and permissions, give the service account “View app information” for all apps."
    static let playDaysNotPosted = "Google Play has not posted these days yet"
    static let playNoOverallRating = "Google Play's files give no overall rating here; the country breakdown has each "
        + "country's."
    static let playVersionsOfOneApp = "Version codes belong to one app; choose one with appId for the version "
        + "breakdown."

    /// Why a kind of statistics file has no figures, each reason once; empty when all were read or none was yet.
    static func playStatsNotes(_ stats: PlayStats?) -> [String] {
        guard let stats else { return [] }
        let kinds = [("installs", stats.installsState), ("ratings", stats.ratingsState), ("crash", stats.crashesState)]
        let unreadable = kinds.filter { $0.1 == .unreadable }.map(\.0)
        var notes = kinds.contains { $0.1 == .notAllowed } ? [playStatsNotAllowed] : []
        if !unreadable.isEmpty {
            let list = unreadable.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
            notes.append("Duostore could not read Google Play’s \(list) files this time. It tries again at the next "
                + "sync.")
        }
        return notes
    }
}

/// The statistics figures of one report's range. Only counts are added up, over days, countries or apps:
/// active devices are each app's on its last posted day, and a rating is Google's own for one app. Google posts
/// each app on its own, so every app goes through its own last day.
struct PlayStatsFigures: Sendable {
    /// One kind's rows of one app.
    private struct AppRows<Row: PlayStatsDayRow>: Sendable {
        /// The newest day Google has posted, also outside the range; nil when the files have no row.
        let through: Date?
        /// Those of the range.
        let rows: [Row]
    }

    private struct Posted<Row: PlayStatsDayRow>: Sendable {
        /// Every app with a file.
        let byApp: [AppID: AppRows<Row>]

        init(_ table: PlayStatsTable<Row>, _ range: [Date]) {
            let shown = Set(range), rows = Dictionary(grouping: table.rows, by: \.app)
            byApp = Dictionary(table.apps.map { app in
                let rows = rows[app] ?? []
                return (app, AppRows(through: rows.map(\.day).max(), rows: rows.filter { shown.contains($0.day) }))
            }, uniquingKeysWith: { first, _ in first })
        }
    }

    /// The rows of the apps a set of figures is for.
    private struct Kept<Row: PlayStatsDayRow>: Sendable {
        /// The range's days through the newest one posted for any of the apps.
        let days: [Date]
        private(set) var rows: [Row]
        /// Each app's newest day in the range.
        let newest: [AppID: Date]

        init(days: [Date], rows: [Row]) {
            self.days = days
            self.rows = rows
            newest = Dictionary(rows.map { ($0.app, $0.day) }, uniquingKeysWith: max)
        }

        /// Some of the rows, on the same days.
        func only(_ rows: [Row]) -> Kept {
            var some = self
            some.rows = rows
            return some
        }
    }

    private static let absent = Availability<Double>.notAvailable(from: .googlePlay)

    private let range: [Date]
    private let stateNotes: [String]
    private let installs: Availability<Posted<PlayStatsRow>>
    private let versionInstalls: Availability<Posted<PlayStatsRow>>
    private let crashes: Availability<Posted<PlayCrashRow>>
    private let ratings: Availability<[PlayRatingRow]>
    private let countryRatings: Availability<[PlayRatingRow]>

    init(_ snapshot: SourceSnapshot, _ range: [Date]) {
        // A snapshot has money, even refused, only with a reports address; one stored before the statistics
        // were read has nothing else.
        let read = { (state: KeyPath<PlayStats, ReadState>) -> Availability<PlayStats> in
            guard snapshot.googlePlaySales != nil else { return .notAvailable(from: .googlePlay) }
            guard let stats = snapshot.playStats else { return .waiting(LiveStore.waitingForNextSync) }
            return stats[keyPath: state] == .loaded ? .value(stats) : .notAvailable(from: .googlePlay)
        }
        self.range = range
        installs = read(\.installsState).map { Posted($0.installs, range) }
        versionInstalls = read(\.installsState).map { Posted($0.versionInstalls, range) }
        crashes = read(\.crashesState).map { Posted($0.crashes, range) }
        ratings = read(\.ratingsState).map(\.ratings.rows)
        countryRatings = read(\.ratingsState).map(\.countryRatings.rows)
        stateNotes = LiveStore.playStatsNotes(snapshot.playStats)
    }

    /// The rows of `apps`: not available when none of them has a file, waiting when no day of the range is
    /// posted for any.
    private func kept<Row>(_ posted: Availability<Posted<Row>>, _ apps: [AppID]) -> Availability<Kept<Row>> {
        guard !apps.isEmpty else { return .notAvailable(from: .googlePlay) }
        return posted.flatMap { posted in
            let files = apps.compactMap { posted.byApp[$0] }
            guard !files.isEmpty else { return .notAvailable(from: .googlePlay) }
            let days = LiveStore.readDays(range, through: files.compactMap(\.through).max())
            guard !days.isEmpty else {
                return .waiting(range.isEmpty ? LiveStore.noDayYet : LiveStore.playDaysNotPosted)
            }
            return .value(Kept(days: days, rows: files.flatMap(\.rows)))
        }
    }

    // MARK: - Figures

    /// The figures of `apps`, in the offer's order; not available when it is empty.
    func figures(_ apps: [AppID]) -> [ReportFigure] {
        let rating = apps.isEmpty ? Self.absent : ratings.flatMap { rows in
            apps.count == 1 ? Self.rating(rows.first { $0.app == apps[0] }) : Self.absent
        }
        return Self.installFigures(kept(installs, apps)) + [Self.ratingFigure(rating)]
            + Self.crashFigures(kept(crashes, apps))
    }

    func daily(_ apps: [AppID]) -> [ReportSeries] {
        let installs = kept(installs, apps), crashes = kept(crashes, apps)
        return [
            Self.series("installs", installs) { Self.sum($0, \.installs) },
            Self.series("uninstalls", installs) { Self.sum($0, \.uninstalls) },
            Self.series("userInstalls", installs) { Self.sum($0, \.userInstalls) },
            Self.series("activeDevices", installs, Self.devices),
            Self.series("crashes", crashes) { Self.sum($0, \.crashes) },
            Self.series("anrs", crashes) { Self.sum($0, \.anrs) }
        ]
    }

    private static func installFigures(_ kept: Availability<Kept<PlayStatsRow>>) -> [ReportFigure] {
        [
            count("installs", "Installs", kept.flatMap { sum($0.rows, \.installs) }),
            count("uninstalls", "Uninstalls", kept.flatMap { sum($0.rows, \.uninstalls) }),
            count("userInstalls", "User installs", kept.flatMap { sum($0.rows, \.userInstalls) }),
            count("activeDevices", "Active devices", kept.flatMap { kept in
                devices(kept.rows.filter { $0.day == kept.newest[$0.app] })
            })
        ]
    }

    private static func crashFigures(_ kept: Availability<Kept<PlayCrashRow>>) -> [ReportFigure] {
        [count("crashes", "Crashes", kept.flatMap { sum($0.rows, \.crashes) }),
         count("anrs", "ANRs", kept.flatMap { sum($0.rows, \.anrs) })]
    }

    private static func ratingFigure(_ value: Availability<Double>) -> ReportFigure {
        ReportFigure(id: "rating", title: "Average rating", unit: .rating, value: value)
    }

    private static func count(_ id: String, _ title: String, _ value: Availability<Double>) -> ReportFigure {
        ReportFigure(id: id, title: title, unit: .count, value: value)
    }

    /// No rows are none counted; a row without the value makes the sum unknown.
    private static func sum<Row>(_ rows: [Row], _ value: (Row) -> Double?) -> Availability<Double> {
        let values = rows.compactMap(value)
        return values.count == rows.count ? .value(values.reduce(0, +)) : absent
    }

    /// The active devices of one day's rows of each app; without rows there is no count, not zero.
    private static func devices(_ rows: [PlayStatsRow]) -> Availability<Double> {
        rows.isEmpty ? absent : sum(rows, \.activeDevices)
    }

    private static func rating(_ row: PlayRatingRow?) -> Availability<Double> {
        row?.total.map { .value($0) } ?? absent
    }

    /// A day whose value is unknown is left out.
    private static func series<Row: PlayStatsDayRow>(
        _ id: String, _ kept: Availability<Kept<Row>>, _ value: ([Row]) -> Availability<Double>
    ) -> ReportSeries {
        guard case let .value(kept) = kept else { return ReportSeries(figureID: id, days: []) }
        let byDay = Dictionary(grouping: kept.rows, by: \.day)
        return ReportSeries(figureID: id, days: kept.days.compactMap { day in
            guard case let .value(amount) = value(byDay[day] ?? []) else { return nil }
            return DayValue(day: day, value: amount)
        })
    }

    // MARK: - Breakdowns

    /// The installs of `apps` per country, with the rating of a single app, or of a single app per version, with
    /// the crashes. Most installs first.
    func breakdown(_ breakdown: ReportBreakdown, _ apps: [AppID]) -> BreakdownTable {
        if breakdown == .version, apps.count > 1 {
            return BreakdownTable(breakdown, unread: .notAvailable(from: .googlePlay))
        }
        let kept = kept(breakdown == .version ? versionInstalls : installs, apps)
        guard case let .value(installed) = kept else {
            return BreakdownTable(breakdown, unread: kept.map { _ in 0 })
        }
        let byKey = Dictionary(grouping: installed.rows, by: \.key)
        let extra = breakdown == .version ? versionCrashes(apps) : countryRating(apps)
        let entries = Set(byKey.keys).union(extra.keys).map { key in
            let rows = byKey[key].map { Availability.value(installed.only($0)) }
            let label = breakdown == .country ? LiveStore.countryLabel(key) : key
            return (
                installs: byKey[key]?.reduce(0) { $0 + $1.installs },
                row: BreakdownRow(key: key, label: label.isEmpty ? LiveStore.unknownLabel : label,
                                  figures: Self.installFigures(rows ?? .notAvailable(from: .googlePlay))
                                      + extra.figures(key))
            )
        }
        // A version without installs of its own comes last.
        let sorted = entries.sorted { lhs, rhs in
            let (left, right) = (lhs.installs ?? -1, rhs.installs ?? -1)
            return left != right ? left > right : lhs.row.key < rhs.row.key
        }
        return BreakdownTable(breakdown, sorted: sorted.map(\.row))
    }

    /// What a breakdown has beside the installs: the figures of a key, and the keys that need a row even
    /// without installs.
    private struct Extra {
        var keys: Set<String> = []
        let figures: (String) -> [ReportFigure]
    }

    private func countryRating(_ apps: [AppID]) -> Extra {
        let ratings = countryRatings.map { rows in
            Dictionary(grouping: apps.count == 1 ? rows.filter { $0.app == apps[0] } : [], by: \.key)
        }
        return Extra { key in [Self.ratingFigure(ratings.flatMap { Self.rating($0[key]?.first) })] }
    }

    private func versionCrashes(_ apps: [AppID]) -> Extra {
        let crashes = kept(crashes, apps).map { kept in
            (all: kept, byVersion: Dictionary(grouping: kept.rows, by: \.version))
        }
        var keys: Set<String> = []
        if case let .value(crashes) = crashes { keys = Set(crashes.byVersion.keys) }
        return Extra(keys: keys) { version in
            Self.crashFigures(crashes.flatMap { crashes in
                crashes.byVersion[version].map { .value(crashes.all.only($0)) }
                    ?? .notAvailable(from: .googlePlay)
            })
        }
    }
}

// MARK: - Notes

extension PlayStatsFigures {
    /// The newest day of the installs files of `apps`; nil when they were not read or have no row.
    func installsThrough(_ apps: [AppID]) -> Date? {
        installsLastDays(apps).compactMap(\.self).max()
    }

    /// How far the installs go, what the totals of `apps` leave out, why a kind was not read, and why there is no
    /// `breakdown`.
    func notes(_ apps: [AppID], _ breakdown: ReportBreakdown?) -> [String] {
        guard !apps.isEmpty else { return [] }
        var notes: [String] = []
        if let day = installsThrough(apps) {
            notes.append("Installs are read through \(CurrencyRates.dayText(day)); Google posts them 3 to 7 days "
                + "late.")
        }
        if let note = behindNote(apps) { notes.append(note) }
        if case let .value(posted) = installs, apps.allSatisfy({ posted.byApp[$0] == nil }) {
            notes.append(apps.count == 1
                ? "Google Play has no installs file for this app. If it has installs, " + Self.checkPermission
                : "Google Play has no installs file for these apps. If they have installs, " + Self.checkPermission)
        }
        if Self.leavesOut(installs, apps) { notes.append(Self.leftOut("installs")) }
        if Self.leavesOut(crashes, apps) { notes.append(Self.leftOut("crash")) }
        if hasOnlyCountryRatings(apps) { notes.append(LiveStore.playNoOverallRating) }
        if breakdown == .version, apps.count > 1 { notes.append(LiveStore.playVersionsOfOneApp) }
        return notes + stateNotes
    }

    private static let checkPermission = "check that the service account has “View app information” for all apps."

    /// The last posted day of each of `apps` with an installs file; nil for a file without a row.
    private func installsLastDays(_ apps: [AppID]) -> [Date?] {
        guard case let .value(posted) = installs else { return [] }
        return apps.compactMap { posted.byApp[$0] }.map(\.through)
    }

    /// Says that the installs of some of `apps` end before those of others, with the oldest last day when each has
    /// one. The crash files say nothing here: they can have rows only for days with crashes.
    private func behindNote(_ apps: [AppID]) -> String? {
        let days = Set(installsLastDays(apps))
        guard days.count > 1 else { return nil }
        let oldest = days.contains(nil) ? nil : days.compactMap(\.self).min()
        let day = oldest.map { " (\(CurrencyRates.dayText($0)))" } ?? ""
        return "Google Play has posted some apps' installs only through an earlier day\(day), so totals and the "
            + "newest days are lower than they will be."
    }

    /// Whether some of `apps` have a file and others none.
    private static func leavesOut(_ posted: Availability<Posted<some Any>>, _ apps: [AppID]) -> Bool {
        guard case let .value(posted) = posted else { return false }
        return Set(apps.map { posted.byApp[$0] == nil }).count == 2
    }

    private static func leftOut(_ kind: String) -> String {
        "Google Play has no \(kind) file for some apps, so the totals leave them out."
    }

    /// Whether one app has no overall rating but the country breakdown, whose rows are the installs', has some.
    private func hasOnlyCountryRatings(_ apps: [AppID]) -> Bool {
        guard apps.count == 1, case let .value(overall) = ratings, case let .value(countries) = countryRatings,
              case .value = kept(installs, apps) else { return false }
        return !overall.contains { $0.app == apps[0] } && countries.contains { $0.app == apps[0] }
    }
}
