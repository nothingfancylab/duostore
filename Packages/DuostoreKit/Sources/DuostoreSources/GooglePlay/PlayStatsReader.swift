import DuostoreCore
import Foundation

/// Reads Google Play's statistics files, `stats/<kind>/<kind>_<package>_<yyyyMM>_<dimension>.csv`, of the months
/// the last 31 days touch. A file already read is downloaded again only when Google has changed it.
struct PlayStatsReader: Sendable {
    /// The longest range is 30 days and ends yesterday.
    static let dayCount = 31

    private enum Dimension: String {
        case overview, country
        case version = "app_version"
    }

    /// A listed file that is needed.
    private struct File {
        let object: PlayReportObject
        let app: AppID
        let dimension: Dimension
    }

    let client: PlayReportsClient
    let packages: Set<String>
    private let installFiles = PlayStatsCache<PlayStatsRow>()
    private let ratingFiles = PlayStatsCache<PlayRatingRow>()
    private let crashFiles = PlayStatsCache<PlayCrashRow>()

    /// The three kinds one after the other. A refused or unreadable one becomes its state and leaves the others.
    func read(now: Date) async throws -> PlayStats {
        let days = UTCDays.days(Self.dayCount, endingAt: now), since = days[0]
        let months = Set(days.map(PlayReportsReader.month(of:))).sorted()
        var stats = PlayStats()

        let (installsState, installs) = try await softRead {
            let files = try await files("installs", [.country, .version], months)
            await installFiles.keep(only: files.map(\.object))
            return try await (
                table(files, .country, installFiles, since: since, PlayStatsRows.installs),
                table(files, .version, installFiles, since: since, PlayStatsRows.installs)
            )
        }
        stats.installsState = installsState
        if let installs { (stats.installs, stats.versionInstalls) = installs }

        let (ratingsState, ratings) = try await softRead {
            let files = try await files("ratings", [.overview, .country], months)
            await ratingFiles.keep(only: files.map(\.object))
            return try await (
                Self.newest(table(files, .overview, ratingFiles, since: since) {
                    try PlayStatsRows.ratings($0, app: $1, perCountry: false)
                }),
                Self.newest(table(files, .country, ratingFiles, since: since) {
                    try PlayStatsRows.ratings($0, app: $1, perCountry: true)
                })
            )
        }
        stats.ratingsState = ratingsState
        if let ratings { (stats.ratings, stats.countryRatings) = ratings }

        let (crashesState, crashes) = try await softRead {
            let files = try await files("crashes", [.version], months)
            await crashFiles.keep(only: files.map(\.object))
            return try await table(files, .version, crashFiles, since: since, PlayStatsRows.crashes)
        }
        stats.crashesState = crashesState
        if let crashes { stats.crashes = crashes }
        return stats
    }

    /// Only the newest rating of each app and country; days without one do not count.
    private static func newest(_ table: PlayStatsTable<PlayRatingRow>) -> PlayStatsTable<PlayRatingRow> {
        let rated = table.rows.filter { $0.total != nil }
        let newest = Dictionary(grouping: rated) { [$0.app.rawValue, $0.key] }
            .compactMapValues { rows in rows.max { $0.day < $1.day } }
        let rows = newest.sorted { $0.key.lexicographicallyPrecedes($1.key) }.map(\.value)
        return PlayStatsTable(apps: table.apps, rows: rows)
    }

    /// The listed files of a kind, by package and month. Google lists by prefix, so another package's files can be
    /// among them; only a whole name counts.
    private func files(_ kind: String, _ dimensions: [Dimension], _ months: [Int]) async throws -> [File] {
        var files: [File] = []
        for package in packages.sorted() {
            try Task.checkCancellation()
            let prefix = "stats/\(kind)/\(kind)_\(package)_"
            let listed = try await client.objects(prefix: prefix)
            for month in months {
                for dimension in dimensions {
                    let name = "\(prefix)\(month)_\(dimension.rawValue).csv"
                    guard let object = listed.first(where: { $0.name == name }) else { continue }
                    files.append(File(object: object, app: AppID(rawValue: package), dimension: dimension))
                }
            }
        }
        return files
    }

    /// The rows from `since` on of one dimension's files.
    private func table<Row: PlayStatsDayRow>(
        _ files: [File], _ dimension: Dimension, _ cache: PlayStatsCache<Row>, since: Date,
        _ parse: (PlayReportTable, AppID) throws -> [Row]
    ) async throws -> PlayStatsTable<Row> {
        var table = PlayStatsTable<Row>()
        for file in files where file.dimension == dimension {
            try Task.checkCancellation()
            if table.apps.last != file.app { table.apps.append(file.app) }
            var rows = await cache.rows(of: file.object)
            if rows == nil {
                let data = try await client.download(file.object, maxBytes: PlayReportsReader.maxBytes)
                rows = try parse(PlayReportTable(data), file.app)
                await cache.store(rows, of: file.object)
            }
            table.rows += (rows ?? []).filter { $0.day >= since }
        }
        return table
    }
}

/// The rows of the files read since the connection was opened, in memory only. Google gives a file a new
/// generation when it changes; a file without one is never kept.
private actor PlayStatsCache<Row: Sendable> {
    private var files: [String: (generation: String, rows: [Row])] = [:]

    func rows(of object: PlayReportObject) -> [Row]? {
        guard let file = files[object.name], file.generation == object.generation else { return nil }
        return file.rows
    }

    func store(_ rows: [Row]?, of object: PlayReportObject) {
        guard let rows, let generation = object.generation else { return }
        files[object.name] = (generation, rows)
    }

    func keep(only objects: [PlayReportObject]) {
        let names = Set(objects.map(\.name))
        files = files.filter { names.contains($0.key) }
    }
}
