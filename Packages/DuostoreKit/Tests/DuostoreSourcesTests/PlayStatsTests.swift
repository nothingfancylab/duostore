import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = PlayStatsFixtures

/// What the columns of Google Play's installs, ratings and crash files give.
struct PlayStatsRowsTests {
    private static let app = AppID(rawValue: "com.example.app")

    private static func day(_ text: String) throws -> Date {
        try #require(ASCAnalyticsFile.isoDay(text))
    }

    private func installs(_ data: Data) throws -> [PlayStatsRow] {
        try PlayStatsRows.installs(PlayReportTable(data), app: Self.app)
    }

    private func ratings(_ lines: [String], perCountry: Bool = false) throws -> [PlayRatingRow] {
        try PlayStatsRows.ratings(PlayReportTable(Fixtures.csv(lines)), app: Self.app, perCountry: perCountry)
    }

    @Test func aUTF16InstallsFileGivesItsDailyColumns() throws {
        let lines = [Fixtures.installsHeader("Country"),
                     Fixtures.installsLine("2026-12-01", "DE", installs: 7, uninstalls: 2, active: 40, users: 5)]
        let expected = try [PlayStatsRow(day: Self.day("2026-12-01"), app: Self.app, key: "DE", installs: 7,
                                         uninstalls: 2, activeDevices: 40, userInstalls: 5)]
        #expect(try installs(Fixtures.utf16(lines)) == expected)
        #expect(try installs(Fixtures.csv(lines)) == expected)
    }

    @Test func theDimensionIsTheFirstColumnAfterTheDateAndThePackageWhateverItsName() throws {
        let rows = try installs(Fixtures.csv([
            "Package Name,Date,Some New Name,Daily Device Installs", "com.example.app,2026-12-01,212,3"
        ]))
        #expect(rows.map(\.key) == ["212"])
        #expect(rows.map(\.installs) == [3])
    }

    @Test func anOptionalInstallsColumnThatIsMissingHasNoValue() throws {
        let rows = try installs(Fixtures.csv([
            "Date,Package Name,Country,Daily Device Installs,Active Device Installs",
            "2026-12-01,com.example.app,DE,3,40"
        ]))
        #expect(rows.map(\.activeDevices) == [40])
        #expect(rows.map(\.uninstalls) == [nil])
        #expect(rows.map(\.userInstalls) == [nil])
    }

    @Test(arguments: ["Date,Package Name,Country,Daily User Installs", "Package Name,Country,Daily Device Installs"])
    func aMissingRequiredInstallsColumnIsABadResponse(_ header: String) {
        #expect(throws: SourceError.badResponse) {
            try installs(Fixtures.csv([header, "2026-12-01,com.example.app,DE,3"]))
        }
    }

    @Test func aLineThatDoesNotReadIsSkippedAndAFileOfThemIsABadResponse() throws {
        let header = "Date,Package Name,Country,Daily Device Installs"
        let good = "2026-12-01,com.example.app,DE,3", noDay = "soon,com.example.app,DE,3"
        let noNumber = "2026-12-01,com.example.app,FR,many"
        #expect(try installs(Fixtures.csv([header, noDay, good, noNumber])).map(\.key) == ["DE"])
        #expect(throws: SourceError.badResponse) { try installs(Fixtures.csv([header, noDay, noNumber])) }
        #expect(try installs(Fixtures.csv([header])).isEmpty)
    }

    @Test func anOverviewRatingsFileHasNoDimensionAndAnEmptyRatingIsNone() throws {
        let rows = try ratings([Fixtures.ratingsHeader(nil), "2026-12-01,com.example.app,4.50,4.21",
                                "2026-12-02,com.example.app,,"])
        #expect(try rows == [
            PlayRatingRow(day: Self.day("2026-12-01"), app: Self.app, key: "", total: 4.21),
            PlayRatingRow(day: Self.day("2026-12-02"), app: Self.app, key: "", total: nil)
        ])
        let countries = try ratings([Fixtures.ratingsHeader("Country"), "2026-12-01,com.example.app,JP,,3.9"],
                                    perCountry: true)
        #expect(countries.map(\.key) == ["JP"])
        #expect(countries.map(\.total) == [3.9])
        #expect(throws: SourceError.badResponse) {
            try ratings(["Date,Package Name,Daily Average Rating", "2026-12-01,com.example.app,4"])
        }
    }

    @Test func aCrashFileNeedsBothItsColumns() throws {
        let crashes = { (lines: [String]) in
            try PlayStatsRows.crashes(PlayReportTable(Fixtures.csv(lines)), app: Self.app)
        }
        #expect(try crashes([Fixtures.crashesHeader("App Version Code"), "2026-12-01,com.example.app,212,3,1"])
            == [PlayCrashRow(day: Self.day("2026-12-01"), app: Self.app, version: "212", crashes: 3, anrs: 1)])
        #expect(throws: SourceError.badResponse) {
            try crashes(["Date,Package Name,App Version Code,Daily Crashes", "2026-12-01,com.example.app,212,3"])
        }
    }
}

/// Which of Google Play's statistics files a sync downloads, and what a missing, refused or unknown one leaves out.
struct PlayStatsReaderTests {
    private static let app = AppID(rawValue: "com.example.app")

    /// Noon UTC on a day.
    private static func noon(_ text: String) throws -> Date {
        try #require(ASCAnalyticsFile.isoDay(text)).addingTimeInterval(43200)
    }

    private func reader(
        _ transport: ScriptedTransport, packages: Set<String> = ["com.example.app"]
    ) throws -> PlayStatsReader {
        transport.enqueue(path: GooglePlayFixtures.tokenPath, body: GooglePlayFixtures.tokenBody())
        let credentials = try GooglePlayCredentials(
            keyFile: GooglePlayFixtures.keyFile(), packageNames: packages.joined(separator: " ")
        )
        // The token's clock: every read here is within its hour.
        let clock = try Self.noon("2026-12-20")
        let tokens = GooglePlayTokenSource(credentials: credentials, transport: transport, now: { clock })
        return PlayStatsReader(
            client: PlayReportsClient(tokens: tokens, transport: transport, bucket: Fixtures.bucket),
            packages: packages
        )
    }

    private static func countryFile(_ days: [String], installs: Int = 1) -> Data {
        Fixtures.csv([Fixtures.installsHeader("Country")] + days.map {
            Fixtures.installsLine($0, "DE", installs: installs)
        })
    }

    @Test func eachKindReadsItsOwnFilesOfTheMonthsTheLast31DaysTouch() async throws {
        let transport = ScriptedTransport(), reader = try reader(transport)
        let november = Fixtures.name("installs", 202_611, "country")
        let december = Fixtures.name("installs", 202_612, "country")
        let versions = Fixtures.name("installs", 202_612, "app_version")
        let overview = Fixtures.name("ratings", 202_612, "overview")
        let ratings = Fixtures.name("ratings", 202_612, "country")
        let crashes = Fixtures.name("crashes", 202_612, "app_version")
        // October, and dimensions that are not read, are listed and never asked for.
        Fixtures.scriptListing(transport, "installs", [
            Fixtures.name("installs", 202_610, "country"), november, december, versions,
            Fixtures.name("installs", 202_612, "device"), Fixtures.name("installs", 202_612, "overview")
        ])
        Fixtures.scriptListing(transport, "ratings", [overview, ratings, Fixtures.name("ratings", 202_612, "device")])
        Fixtures.scriptListing(transport, "crashes", [crashes, Fixtures.name("crashes", 202_612, "overview")])
        // The 31 days that end on Dec 20 start on Nov 20.
        Fixtures.scriptFile(transport, november, Self.countryFile(["2026-11-19", "2026-11-20", "2026-11-30"]))
        Fixtures.scriptFile(transport, december, Self.countryFile(["2026-12-14"], installs: 6))
        Fixtures.scriptFile(transport, versions, Fixtures.csv([
            Fixtures.installsHeader("App Version Code"), Fixtures.installsLine("2026-12-14", "212", installs: 6)
        ]))
        Fixtures.scriptFile(transport, overview, Fixtures.csv([
            Fixtures.ratingsHeader(nil), "2026-12-14,com.example.app,5,4.4"
        ]))
        Fixtures.scriptFile(transport, ratings, Fixtures.csv([
            Fixtures.ratingsHeader("Country"), "2026-12-14,com.example.app,DE,5,4.1"
        ]))
        Fixtures.scriptFile(transport, crashes, Fixtures.csv([
            Fixtures.crashesHeader("App Version Code"), "2026-12-14,com.example.app,212,3,1"
        ]))

        let stats = try await reader.read(now: Self.noon("2026-12-20"))

        #expect(stats.installsState == .loaded && stats.ratingsState == .loaded && stats.crashesState == .loaded)
        #expect(stats.installs.apps == [Self.app])
        #expect(try stats.installs.rows.map(\.day) == ["2026-11-20", "2026-11-30", "2026-12-14"].map {
            try #require(ASCAnalyticsFile.isoDay($0))
        })
        #expect(stats.installs.rows.map(\.installs) == [1, 1, 6])
        #expect(stats.versionInstalls.rows.map(\.key) == ["212"])
        #expect(stats.ratings.rows.map(\.total) == [4.4])
        #expect(stats.countryRatings.rows.map(\.total) == [4.1])
        #expect(stats.crashes.rows.map(\.crashes) == [3])
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func onlyTheNewestRatingOfAnAppAndCountryIsKept() async throws {
        let transport = ScriptedTransport(), reader = try reader(transport)
        let files = [
            (Fixtures.name("ratings", 202_611, "country"), ["2026-11-29,com.example.app,FR,5,3.5",
                                                            "2026-11-30,com.example.app,DE,5,4.9"]),
            (Fixtures.name("ratings", 202_612, "country"), ["2026-12-15,com.example.app,DE,5,4.2",
                                                            "2026-12-14,com.example.app,DE,5,4.1",
                                                            "2026-12-16,com.example.app,DE,,",
                                                            "2026-12-14,com.example.app,JP,,"])
        ]
        let overview = Fixtures.name("ratings", 202_612, "overview")
        Fixtures.scriptListing(transport, "installs")
        Fixtures.scriptListing(transport, "ratings", files.map(\.0) + [overview])
        Fixtures.scriptListing(transport, "crashes")
        for (name, lines) in files {
            Fixtures.scriptFile(transport, name, Fixtures.csv([Fixtures.ratingsHeader("Country")] + lines))
        }
        Fixtures.scriptFile(transport, overview, Fixtures.csv([
            Fixtures.ratingsHeader(nil), "2026-12-14,com.example.app,5,4.4", "2026-12-15,com.example.app,5,4.5",
            "2026-12-16,com.example.app,,"
        ]))
        let stats = try await reader.read(now: Self.noon("2026-12-20"))
        #expect(stats.ratings.rows.map(\.total) == [4.5])
        #expect(stats.countryRatings.rows.map(\.key) == ["DE", "FR"])
        #expect(stats.countryRatings.rows.map(\.total) == [4.2, 3.5])
        #expect(stats.countryRatings.apps == [Self.app])
    }

    @Test func threeMonthsAreReadWhenThe31DaysTouchThree() async throws {
        let transport = ScriptedTransport(), reader = try reader(transport)
        // Jan 31 – Mar 2.
        let names = [202_612, 202_701, 202_702, 202_703].map { Fixtures.name("installs", $0, "country") }
        Fixtures.scriptListing(transport, "installs", names)
        Fixtures.scriptListing(transport, "ratings")
        Fixtures.scriptListing(transport, "crashes")
        for (name, day) in zip(names.dropFirst(), ["2027-01-31", "2027-02-14", "2027-03-01"]) {
            Fixtures.scriptFile(transport, name, Self.countryFile([day]))
        }
        #expect(try await reader.read(now: Self.noon("2027-03-02")).installs.rows.count == 3)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aPackageWithoutAFileIsNotAmongTheApps() async throws {
        let transport = ScriptedTransport()
        let reader = try reader(transport, packages: ["com.example.app", "com.example.other"])
        let name = Fixtures.name("installs", 202_612, "country")
        Fixtures.scriptNoStats(transport, package: "com.example.other")
        Fixtures.scriptListing(transport, "installs", [name])
        Fixtures.scriptListing(transport, "ratings")
        Fixtures.scriptListing(transport, "crashes")
        // A file without a line is still a file.
        Fixtures.scriptFile(transport, name, Self.countryFile([]))
        let stats = try await reader.read(now: Self.noon("2026-12-20"))
        #expect(stats.installsState == .loaded && stats.crashesState == .loaded)
        #expect(stats.installs.apps == [Self.app])
        #expect(stats.installs.rows.isEmpty)
        #expect(stats.crashes.apps.isEmpty)
    }

    @Test func aPackageNameIsMatchedWhole() async throws {
        let transport = ScriptedTransport(), reader = try reader(transport)
        let ours = Fixtures.name("installs", 202_612, "country")
        // Google lists by prefix, so the files of these packages come too.
        let others = ["com.example.app_two", "com.example.app_202612"].map {
            Fixtures.name("installs", 202_612, "country", package: $0)
        }
        Fixtures.scriptListing(transport, "installs", others + [ours])
        Fixtures.scriptListing(transport, "ratings")
        Fixtures.scriptListing(transport, "crashes")
        Fixtures.scriptFile(transport, ours, Self.countryFile(["2026-12-14"]))
        let stats = try await reader.read(now: Self.noon("2026-12-20"))
        #expect(stats.installs.rows.map(\.app) == [Self.app])
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aRefusedOrUnknownKindLeavesTheOthers() async throws {
        let transport = ScriptedTransport(), reader = try reader(transport)
        let ratings = Fixtures.name("ratings", 202_612, "country")
        let crashes = Fixtures.name("crashes", 202_612, "app_version")
        transport.enqueue(path: Fixtures.listPath, query: ["prefix": "stats/installs/installs_com.example.app_"],
                          status: 403, body: Data())
        Fixtures.scriptListing(transport, "ratings", [ratings])
        Fixtures.scriptListing(transport, "crashes", [crashes])
        Fixtures.scriptFile(transport, ratings, Fixtures.csv(["Date,Package Name,Country,Stars", "2026-12-14,a,DE,4"]))
        Fixtures.scriptFile(transport, crashes, Fixtures.csv([
            Fixtures.crashesHeader("App Version Code"), "2026-12-14,com.example.app,212,3,1"
        ]))
        let stats = try await reader.read(now: Self.noon("2026-12-20"))
        #expect(stats.installsState == .notAllowed)
        #expect(stats.ratingsState == .unreadable)
        #expect(stats.crashesState == .loaded)
        #expect(stats.crashes.rows.count == 1)
    }

    @Test func aRateLimitFailsTheRead() async throws {
        let transport = ScriptedTransport(), reader = try reader(transport)
        transport.enqueue(path: Fixtures.listPath, status: 429, body: Data())
        await #expect(throws: SourceError.rateLimited(retryAfter: nil)) {
            try await reader.read(now: Self.noon("2026-12-20"))
        }
    }

    @Test func onlyANewOrChangedFileIsDownloadedAgain() async throws {
        let transport = ScriptedTransport(), reader = try reader(transport)
        let name = Fixtures.name("installs", 202_612, "country")
        let read = { (generation: String, names: [String], now: String) in
            Fixtures.scriptListing(transport, "installs", names, generation: generation)
            Fixtures.scriptListing(transport, "ratings")
            Fixtures.scriptListing(transport, "crashes")
            return try await reader.read(now: Self.noon(now)).installs.rows.map(\.installs)
        }
        let downloads = { transport.requests.count { $0.url?.query?.contains("alt=media") == true } }

        Fixtures.scriptFile(transport, name, Self.countryFile(["2026-12-01", "2026-12-14"], installs: 1))
        #expect(try await read("1", [name], "2026-12-20") == [1, 1])
        #expect(try await read("1", [name], "2026-12-20") == [1, 1])
        #expect(downloads() == 1)
        // The rows kept in memory are cut to the 31 days of each sync.
        #expect(try await read("1", [name], "2027-01-10") == [1])
        #expect(downloads() == 1)

        Fixtures.scriptFile(transport, name, Self.countryFile(["2026-12-14"], installs: 2))
        #expect(try await read("2", [name], "2026-12-20") == [2])
        #expect(downloads() == 2)

        // A file that is gone is forgotten, so it is read again when it comes back.
        #expect(try await read("2", [], "2026-12-20").isEmpty)
        Fixtures.scriptFile(transport, name, Self.countryFile(["2026-12-14"], installs: 3))
        #expect(try await read("2", [name], "2026-12-20") == [3])
        #expect(downloads() == 3)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aFileThatDidNotParseIsReadAgainAtTheNextSync() async throws {
        let transport = ScriptedTransport(), reader = try reader(transport)
        let name = Fixtures.name("installs", 202_612, "country")
        let unknown = Fixtures.csv(["Date,Package Name,Country,Other", "2026-12-14,com.example.app,DE,1"])
        for body in [unknown, Self.countryFile(["2026-12-14"], installs: 4)] {
            // The same generation both times.
            Fixtures.scriptListing(transport, "installs", [name])
            Fixtures.scriptListing(transport, "ratings")
            Fixtures.scriptListing(transport, "crashes")
            Fixtures.scriptFile(transport, name, body)
        }
        #expect(try await reader.read(now: Self.noon("2026-12-20")).installsState == .unreadable)
        let stats = try await reader.read(now: Self.noon("2026-12-20"))
        #expect(stats.installsState == .loaded)
        #expect(stats.installs.rows.map(\.installs) == [4])
    }

    @Test func aFileWithoutAGenerationIsNotTakenFromMemory() async throws {
        let transport = ScriptedTransport(), reader = try reader(transport)
        let name = Fixtures.name("installs", 202_612, "country")
        for installs in [1, 2] {
            Fixtures.scriptListing(transport, "installs", [name], generation: nil)
            Fixtures.scriptListing(transport, "ratings")
            Fixtures.scriptListing(transport, "crashes")
            Fixtures.scriptFile(transport, name, Self.countryFile(["2026-12-14"], installs: installs))
            let stats = try await reader.read(now: Self.noon("2026-12-20"))
            #expect(stats.installs.rows.map(\.installs) == [Double(installs)])
        }
    }
}
