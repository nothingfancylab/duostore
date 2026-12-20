import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = GooglePlayFixtures
private typealias Rows = PlayReportRowsTests
private typealias Connector = GooglePlayConnector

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

    private func scriptListings(_ transport: ScriptedTransport, earnings: [String], sales: [String]) {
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

    @Test func withoutAReportsAddressNoReportIsAskedFor() async throws {
        let transport = ScriptedTransport()
        scriptReviews(transport)
        let snapshot = try await connector(transport, address: "").fetch { _ in }
        #expect(snapshot.googlePlaySales == nil)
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

    @Test func theTestNamesAMissingPermissionAndAnUnknownBucket() async throws {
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
}
