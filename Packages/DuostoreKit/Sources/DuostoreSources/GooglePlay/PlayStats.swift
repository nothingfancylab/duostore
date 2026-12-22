import DuostoreCore
import Foundation

/// One day of one app's installs in one country or app version, as Google counts them.
public struct PlayStatsRow: Equatable, Codable, Sendable {
    /// The report day; Google does not say in which time zone.
    public let day: Date
    public let app: AppID
    /// A country code or a version code, as Google writes it; empty when Google gives none.
    public let key: String
    public let installs: Double
    /// These three are nil when the file does not give them.
    public let uninstalls: Double?
    public let activeDevices: Double?
    public let userInstalls: Double?

    public init(
        day: Date, app: AppID, key: String, installs: Double, uninstalls: Double?, activeDevices: Double?,
        userInstalls: Double?
    ) {
        self.day = day
        self.app = app
        self.key = key
        self.installs = installs
        self.uninstalls = uninstalls
        self.activeDevices = activeDevices
        self.userInstalls = userInstalls
    }
}

/// One day of one app's average rating, overall or in one country.
public struct PlayRatingRow: Equatable, Codable, Sendable {
    public let day: Date
    public let app: AppID
    /// A country code; empty in an overview file.
    public let key: String
    public let daily: Double?
    public let total: Double?

    public init(day: Date, app: AppID, key: String, daily: Double?, total: Double?) {
        self.day = day
        self.app = app
        self.key = key
        self.daily = daily
        self.total = total
    }
}

/// One day of one app version's crashes and ANRs ("app not responding").
public struct PlayCrashRow: Equatable, Codable, Sendable {
    public let day: Date
    public let app: AppID
    public let version: String
    public let crashes: Double
    public let anrs: Double

    public init(day: Date, app: AppID, version: String, crashes: Double, anrs: Double) {
        self.day = day
        self.app = app
        self.version = version
        self.crashes = crashes
        self.anrs = anrs
    }
}

/// The rows of one kind of file.
public struct PlayStatsTable<Row: Equatable & Codable & Sendable>: Equatable, Codable, Sendable {
    /// The apps Google has such a file for, so an app without one never reads as zero.
    public var apps: [AppID]
    public var rows: [Row]

    public init(apps: [AppID] = [], rows: [Row] = []) {
        self.apps = apps
        self.rows = rows
    }
}

/// Google Play's installs, ratings and crash counts of the last 31 days, from the statistics files in the
/// developer's bucket. Each of the three is read on its own; its tables are empty unless its state is `loaded`.
public struct PlayStats: Equatable, Codable, Sendable {
    /// Per country; the totals add these up.
    public var installs: PlayStatsTable<PlayStatsRow>
    /// The same installs per app version.
    public var versionInstalls: PlayStatsTable<PlayStatsRow>
    /// The overall rating, for apps with an overview file.
    public var ratings: PlayStatsTable<PlayRatingRow>
    public var countryRatings: PlayStatsTable<PlayRatingRow>
    public var crashes: PlayStatsTable<PlayCrashRow>
    public var installsState: ReadState
    public var ratingsState: ReadState
    public var crashesState: ReadState

    public init(
        installs: PlayStatsTable<PlayStatsRow> = .init(), versionInstalls: PlayStatsTable<PlayStatsRow> = .init(),
        ratings: PlayStatsTable<PlayRatingRow> = .init(), countryRatings: PlayStatsTable<PlayRatingRow> = .init(),
        crashes: PlayStatsTable<PlayCrashRow> = .init(), installsState: ReadState = .loaded,
        ratingsState: ReadState = .loaded, crashesState: ReadState = .loaded
    ) {
        self.installs = installs
        self.versionInstalls = versionInstalls
        self.ratings = ratings
        self.countryRatings = countryRatings
        self.crashes = crashes
        self.installsState = installsState
        self.ratingsState = ratingsState
        self.crashesState = crashesState
    }
}

/// What the rows of every kind have.
protocol PlayStatsDayRow: Equatable, Codable, Sendable {
    var day: Date { get }
    var app: AppID { get }
}

extension PlayStatsRow: PlayStatsDayRow {}
extension PlayRatingRow: PlayStatsDayRow {}
extension PlayCrashRow: PlayStatsDayRow {}

/// Statistics file lines as rows. Columns are found by the names Google documents; a file without a required one,
/// or with lines of which none reads, is a `badResponse`.
enum PlayStatsRows {
    private static let date = "Date"

    static func installs(_ table: PlayReportTable, app: AppID) throws -> [PlayStatsRow] {
        let installs = "Daily Device Installs"
        let active = table.has("Installs on active devices") ? "Installs on active devices" : "Active Device Installs"
        return try rows(table, dimension: dimension(table), required: [installs]) { day, key, line in
            guard let count = number(table, installs, line) else { return nil }
            return PlayStatsRow(
                day: day, app: app, key: key, installs: count,
                uninstalls: number(table, "Daily Device Uninstalls", line), activeDevices: number(table, active, line),
                userInstalls: number(table, "Daily User Installs", line)
            )
        }
    }

    /// An overview file (`perCountry` false) has no column between the package and the ratings.
    static func ratings(_ table: PlayReportTable, app: AppID, perCountry: Bool) throws -> [PlayRatingRow] {
        let total = "Total Average Rating"
        return try rows(table, dimension: perCountry ? dimension(table) : nil, required: [total]) { day, key, line in
            PlayRatingRow(day: day, app: app, key: key, daily: number(table, "Daily Average Rating", line),
                          total: number(table, total, line))
        }
    }

    static func crashes(_ table: PlayReportTable, app: AppID) throws -> [PlayCrashRow] {
        let crashes = "Daily Crashes", anrs = "Daily ANRs"
        return try rows(table, dimension: dimension(table), required: [crashes, anrs]) { day, key, line in
            guard let crashed = number(table, crashes, line), let hung = number(table, anrs, line) else { return nil }
            return PlayCrashRow(day: day, app: app, version: key, crashes: crashed, anrs: hung)
        }
    }

    /// The country's or version's column: Google documents its place, not its name.
    private static func dimension(_ table: PlayReportTable) throws -> String {
        let name = table.names.first { ![date.lowercased(), "package name"].contains($0.lowercased()) }
        guard let name else { throw SourceError.badResponse }
        return name
    }

    private static func rows<Row>(
        _ table: PlayReportTable, dimension: String?, required: [String], _ row: (Date, String, [String]) -> Row?
    ) throws -> [Row] {
        guard ([date] + required).allSatisfy(table.has) else { throw SourceError.badResponse }
        let rows = table.rows.compactMap { line -> Row? in
            guard let day = table.value(date, in: line).flatMap(PlayReportRows.day) else { return nil }
            return row(day, dimension.flatMap { table.value($0, in: line) } ?? "", line)
        }
        guard !rows.isEmpty || table.rows.isEmpty else { throw SourceError.badResponse }
        return rows
    }

    private static func number(_ table: PlayReportTable, _ column: String, _ line: [String]) -> Double? {
        table.value(column, in: line).flatMap(PlayReportRows.amount).map { NSDecimalNumber(decimal: $0).doubleValue }
    }
}
