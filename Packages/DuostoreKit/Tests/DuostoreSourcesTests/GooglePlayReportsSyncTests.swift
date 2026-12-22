import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = GooglePlayFixtures
private typealias Rows = PlayReportRowsTests
private typealias Connector = GooglePlayConnector
private typealias Stats = PlayStatsFixtures

/// A Google Play sync with a reports address: which report files are read, what the snapshot keeps, and that
/// reviews still sync when the files cannot be read.
struct GooglePlayReportsSyncTests {
    /// 2026-12-20 12:00 UTC.
    private static let now = Date(timeIntervalSince1970: 1_797_768_000)
    private static let bucket = "pubsite_prod_0123456789"
    private static let listPath = "/storage/v1/b/\(bucket)/o"

    private static let address = "gs://\(bucket)/sales/"

    private func connector(_ transport: ScriptedTransport, address: String = address) throws -> Connector {
        var fields = Fixtures.fields()
        fields["reportsAddress"] = address
        return try GooglePlayConnector(
            secret: GooglePlayConnector.secret(from: fields), transport: transport, now: { Self.now }
        )
    }

    private static func day(_ text: String) throws -> Date {
        try #require(ASCAnalyticsFile.isoDay(text))
    }

    private static func listing(_ names: [String]) -> Data {
        Fixtures.data(["items": names.map { ["name": $0, "size": "100"] }])
    }

    private static func zip(_ lines: [String]) -> Data {
        ZipFixtures.archive([ZipFixtures.Entry(name: "report.csv", contents: Data(lines.joined(separator: "\n").utf8))])
    }

    private static func earningsFile(_ date: String, _ amount: String) -> Data {
        zip([Rows.earningsHeader, Rows.earningsLine(date: date, type: "Charge", amount: amount)])
    }

    private static func salesFile(_ date: String, _ price: String) -> Data {
        zip([Rows.salesHeader, Rows.salesLine(date: date, price: price)])
    }

    private func scriptReviews(_ transport: ScriptedTransport) {
        Fixtures.scriptSync(transport, ["com.example.app": [Fixtures.review("r1")]])
    }

    /// The money files' listings, and unless `stats` is false those of the statistics files, all empty.
    private func scriptListings(
        _ transport: ScriptedTransport, earnings: [String], sales: [String], stats: Bool = true
    ) {
        if stats { Stats.scriptNoStats(transport) }
        transport.enqueue(path: Self.listPath, query: ["prefix": "earnings/"], body: Self.listing(earnings))
        transport.enqueue(path: Self.listPath, query: ["prefix": "sales/"], body: Self.listing(sales))
    }

    private func scriptFile(_ transport: ScriptedTransport, _ name: String, status: Int = 200, _ body: Data) {
        transport.enqueue(path: Self.listPath + "/" + name, query: ["alt": "media"], status: status, body: body)
    }

    @Test func beforeTheFirstEarningsReportTheSalesEstimateIsRead() async throws {
        let transport = ScriptedTransport()
        scriptReviews(transport)
        scriptListings(transport, earnings: [], sales: ["sales/salesreport_202612.zip"])
        scriptFile(transport, "sales/salesreport_202612.zip", Self.salesFile("2026-12-18", "1.99"))

        let snapshot = try await connector(transport).fetch { _ in }

        let sales = try #require(snapshot.googlePlaySales)
        #expect(sales.state == .loaded)
        #expect(sales.earnings.isEmpty)
        #expect(sales.earningsThrough == nil)
        #expect(sales.estimate.map(\.proceeds) == [Decimal(string: "1.99")])
        #expect(snapshot.reviews.count == 1)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func recentEarningsMonthsAreReadAndSalesOnlyForTheMonthsAfterThem() async throws {
        let transport = ScriptedTransport()
        scriptReviews(transport)
        scriptListings(transport, earnings: [
            "earnings/earnings_202501_0123456789-0.zip",
            "earnings/earnings_202610_0123456789-0.zip",
            "earnings/earnings_202611_0123456789-0.zip",
            "earnings/earnings_202611_0123456789-1.zip"
        ], sales: ["sales/salesreport_202611.zip", "sales/salesreport_202612.zip"])
        scriptFile(transport, "earnings/earnings_202610_0123456789-0.zip", Self.earningsFile("Oct 9, 2026", "3.00"))
        scriptFile(transport, "earnings/earnings_202611_0123456789-0.zip", Self.earningsFile("Nov 3, 2026", "2.00"))
        scriptFile(transport, "earnings/earnings_202611_0123456789-1.zip", Self.earningsFile("Nov 4, 2026", "1.00"))
        scriptFile(transport, "sales/salesreport_202612.zip", Self.salesFile("2026-12-02", "4.99"))

        let sales = try #require(try await connector(transport).fetch { _ in }.googlePlaySales)

        #expect(sales.state == .loaded)
        #expect(sales.earnings.map(\.proceeds) == [3, 2, 1])
        #expect(try sales.earningsThrough == Self.day("2026-11-30"))
        #expect(sales.estimate.map(\.proceeds) == [Decimal(string: "4.99")])
        // The 2025 earnings and the November sales file were never asked for.
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aRefusedDownloadMarksTheReportsNotAllowedAndReviewsStillSync() async throws {
        let transport = ScriptedTransport()
        scriptReviews(transport)
        scriptListings(transport, earnings: [], sales: ["sales/salesreport_202612.zip"])
        scriptFile(transport, "sales/salesreport_202612.zip", status: 403, Data())

        let snapshot = try await connector(transport).fetch { _ in }

        #expect(snapshot.googlePlaySales?.state == .notAllowed)
        #expect(snapshot.googlePlaySales?.estimate.isEmpty == true)
        #expect(snapshot.reviews.count == 1)
    }

    @Test func aFileWithUnknownColumnsMarksTheReportsUnreadable() async throws {
        let transport = ScriptedTransport()
        scriptReviews(transport)
        scriptListings(transport, earnings: [], sales: ["sales/salesreport_202612.zip"])
        scriptFile(transport, "sales/salesreport_202612.zip", Self.zip(["Order,Amount", "1,2.00"]))

        let snapshot = try await connector(transport).fetch { _ in }

        #expect(snapshot.googlePlaySales?.state == .unreadable)
        #expect(snapshot.reviews.count == 1)
    }

    @Test func theStatisticsFilesAreReadBesideTheMoney() async throws {
        let transport = ScriptedTransport()
        scriptReviews(transport)
        scriptListings(transport, earnings: [], sales: ["sales/salesreport_202612.zip"], stats: false)
        // Refused money files leave the statistics as they are.
        scriptFile(transport, "sales/salesreport_202612.zip", status: 403, Data())
        let name = Stats.name("installs", 202_612, "country")
        Stats.scriptListing(transport, "installs", [name])
        Stats.scriptListing(transport, "ratings")
        Stats.scriptListing(transport, "crashes")
        Stats.scriptFile(transport, name, Stats.csv([
            Stats.installsHeader("Country"), Stats.installsLine("2026-12-14", "DE", installs: 3)
        ]))

        let snapshot = try await connector(transport).fetch { _ in }

        #expect(snapshot.googlePlaySales?.state == .notAllowed)
        #expect(snapshot.playStats?.installsState == .loaded)
        #expect(snapshot.playStats?.installs.rows.map(\.installs) == [3])
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func refusedStatisticsKeepEarningsAndReviewsAndSayWhatToChange() async throws {
        let transport = ScriptedTransport()
        scriptReviews(transport)
        scriptListings(transport, earnings: ["earnings/earnings_202611_0123456789-0.zip"], sales: [], stats: false)
        scriptFile(transport, "earnings/earnings_202611_0123456789-0.zip", Self.earningsFile("Nov 3, 2026", "2.00"))
        for _ in 0 ..< 3 {
            transport.enqueue(path: Self.listPath, status: 403, body: Data())
        }

        let snapshot = try await connector(transport).fetch { _ in }

        #expect(snapshot.reviews.count == 1)
        #expect(snapshot.googlePlaySales?.state == .loaded)
        #expect(snapshot.googlePlaySales?.earnings.map(\.proceeds) == [2])
        let stats = try #require(snapshot.playStats)
        #expect([stats.installsState, stats.ratingsState, stats.crashesState]
            == [.notAllowed, .notAllowed, .notAllowed])
        let notes = GooglePlayConnector.notes(for: snapshot)
        #expect(notes.count == 2)
        #expect(notes.first?.hasPrefix("Earnings read through Nov 30, 2026.") == true)
        #expect(notes.last == "Google Play did not let Duostore read installs, ratings and crash counts. In Play "
            + "Console › Users and permissions, give the service account “View app information” for all apps.")
    }

    @Test func aDisabledReportingAPIKeepsEarningsStatisticsAndReviews() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: PlayVitalsFixtures.path(PlayVitalsFixtures.crashSet), status: 403, body: Data())
        scriptReviews(transport)
        scriptListings(transport, earnings: ["earnings/earnings_202611_0123456789-0.zip"], sales: [])
        scriptFile(transport, "earnings/earnings_202611_0123456789-0.zip", Self.earningsFile("Nov 3, 2026", "2.00"))

        let snapshot = try await connector(transport).fetch { _ in }

        #expect(snapshot.reviews.count == 1)
        #expect(snapshot.googlePlaySales?.earnings.map(\.proceeds) == [2])
        #expect(snapshot.playStats?.installsState == .loaded)
        #expect(snapshot.playVitals?.apps.map(\.state) == [.notAllowed])
        #expect(GooglePlayConnector.notes(for: snapshot).last == LiveStore.playVitalsNotAllowed)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func withoutAReportsAddressOnlyTheRatesAreRead() async throws {
        let transport = ScriptedTransport()
        PlayVitalsFixtures.script(transport, PlayVitalsFixtures.crashSet, [PlayVitalsFixtures.row(
            PlayVitalsFixtures.date(12, 18), [PlayVitalsFixtures.crashRate28Day: "0.01"]
        )])
        scriptReviews(transport)
        let snapshot = try await connector(transport, address: "").fetch { _ in }
        #expect(snapshot.googlePlaySales == nil)
        #expect(snapshot.playStats == nil)
        #expect(snapshot.playVitals?.apps.map { $0.rows.map(\.crashRate28Day) } == [[0.01]])
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func theTestListsTheReportFilesWithoutReadingThem() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(path: Fixtures.reviewsPath("com.example.app"), query: ["maxResults": "1"],
                          body: Fixtures.page([]))
        transport.enqueue(path: Self.listPath, query: ["prefix": "earnings/"], body: Self.listing([]))
        try await connector(transport).test()
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func theTestNamesAMissingPermissionAndAnUnknownBucket() async {
        for (status, failure) in [
            (403, GooglePlayConnector.reportsNotAllowed), (404, GooglePlayConnector.reportsNotFound)
        ] {
            let transport = ScriptedTransport()
            transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
            transport.enqueue(path: Fixtures.reviewsPath("com.example.app"), query: ["maxResults": "1"],
                              body: Fixtures.page([]))
            transport.enqueue(path: Self.listPath, query: ["prefix": "earnings/"], status: status, body: Data())
            await #expect(throws: failure) { try await connector(transport).test() }
        }
        #expect(GooglePlayConnector.reportsNotAllowed.message.contains("View financial data"))
    }
}

/// What the Sources detail says about Google Play's report files.
struct GooglePlayReportsNotesTests {
    private static let through = Date(timeIntervalSince1970: 1_795_996_800) // 2026-11-30

    @Test func theNoteSaysHowFarTheEarningsGoOrWhyTheFilesCannotBeRead() {
        #expect(GooglePlayConnector.notes(for: SourceSnapshot()).isEmpty)
        let loaded = SourceSnapshot(googlePlaySales: GooglePlaySales(state: .loaded, earningsThrough: Self.through))
        #expect(GooglePlayConnector.notes(for: loaded) == [
            "Earnings read through Nov 30, 2026. Sales after that are shown beside net revenue as an estimate."
        ])
        let first = SourceSnapshot(googlePlaySales: GooglePlaySales(state: .loaded))
        #expect(GooglePlayConnector.notes(for: first).first?.contains("No monthly earnings report yet") == true)
        let refused = SourceSnapshot(googlePlaySales: GooglePlaySales(state: .notAllowed))
        #expect(GooglePlayConnector.notes(for: refused) == [LiveStore.playNotAllowed])
        let unknown = SourceSnapshot(googlePlaySales: GooglePlaySales(state: .unreadable))
        #expect(GooglePlayConnector.notes(for: unknown) == [LiveStore.playUnreadable])
    }

    @Test func theStatisticsNotesNameEachProblemOnce() {
        let notes = { (installs: ReadState, ratings: ReadState, crashes: ReadState) in
            GooglePlayConnector.notes(for: SourceSnapshot(
                googlePlaySales: GooglePlaySales(state: .notAllowed),
                playStats: PlayStats(installsState: installs, ratingsState: ratings, crashesState: crashes)
            ))
        }
        #expect(notes(.loaded, .loaded, .loaded) == [LiveStore.playNotAllowed])
        #expect(notes(.notAllowed, .loaded, .notAllowed) == [LiveStore.playNotAllowed, LiveStore.playStatsNotAllowed])
        #expect(notes(.unreadable, .notAllowed, .unreadable) == [
            LiveStore.playNotAllowed, LiveStore.playStatsNotAllowed,
            "Duostore could not read Google Play’s installs and crash files this time. It tries again at the next sync."
        ])
    }

    @Test func aSnapshotStoredBeforeTheStatisticsStillReads() throws {
        let snapshot = SourceSnapshot(
            googlePlaySales: GooglePlaySales(state: .loaded, earningsThrough: Self.through),
            playStats: PlayStats(installs: PlayStatsTable(apps: [AppID(rawValue: "com.example.app")]))
        )
        let data = try JSONEncoder().encode(snapshot)
        #expect(try JSONDecoder().decode(SourceSnapshot.self, from: data) == snapshot)
        var stored = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(stored.removeValue(forKey: "playStats") != nil)
        let old = try JSONDecoder().decode(
            SourceSnapshot.self, from: JSONSerialization.data(withJSONObject: stored)
        )
        #expect(old.playStats == nil)
        #expect(old.googlePlaySales == snapshot.googlePlaySales)
    }
}
