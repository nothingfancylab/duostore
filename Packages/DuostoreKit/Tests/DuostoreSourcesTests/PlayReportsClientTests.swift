@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = GooglePlayFixtures

/// Listing and downloading Google Play's report files in the developer's Cloud Storage bucket.
struct PlayReportsClientTests {
    private static let bucket = "pubsite_prod_0123456789"
    private static let listPath = "/storage/v1/b/\(bucket)/o"

    private func client(_ transport: ScriptedTransport) throws -> PlayReportsClient {
        let credentials = try GooglePlayCredentials(keyFile: Fixtures.keyFile(), packageNames: "com.example.app")
        let tokens = GooglePlayTokenSource(credentials: credentials, transport: transport, now: { Date() })
        return PlayReportsClient(tokens: tokens, transport: transport, bucket: Self.bucket)
    }

    private static func listing(_ items: [(String, String)], next: String? = nil) -> Data {
        var object: [String: Any] = ["items": items.map { ["name": $0.0, "size": $0.1] }]
        object["nextPageToken"] = next
        return Fixtures.data(object)
    }

    @Test func objectsAreListedByPrefixAcrossPages() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(path: Self.listPath, query: ["prefix": "sales/salesreport_2026"],
                          body: Self.listing([("sales/salesreport_202601.zip", "120")], next: "page-2"))
        transport.enqueue(path: Self.listPath, query: ["pageToken": "page-2"],
                          body: Self.listing([("sales/salesreport_202602.zip", "130")]))

        let objects = try await client(transport).objects(prefix: "sales/salesreport_2026")

        #expect(objects == [
            PlayReportObject(name: "sales/salesreport_202601.zip", size: 120),
            PlayReportObject(name: "sales/salesreport_202602.zip", size: 130)
        ])
        let list = try #require(transport.requests.last)
        #expect(list.value(forHTTPHeaderField: "Authorization") == "Bearer \(Fixtures.accessToken)")
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func anObjectCarriesItsGenerationWhenGoogleGivesOne() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(path: Self.listPath, body: PlayStatsFixtures.listing([("stats/a.csv", "1700000000000001")]))
        #expect(try await client(transport).objects(prefix: "stats/") == [
            PlayReportObject(name: "stats/a.csv", size: 100, generation: "1700000000000001")
        ])
    }

    @Test func anEmptyBucketPrefixListsNothing() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(path: Self.listPath, body: Fixtures.data(["kind": "storage#objects"]))
        #expect(try await client(transport).objects(prefix: "earnings/").isEmpty)
    }

    @Test func anObjectIsDownloadedWithItsNamePercentEncoded() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        // The transport matches the decoded path; the URL itself is checked below.
        transport.enqueue(path: Self.listPath + "/earnings/earnings_202601.zip", query: ["alt": "media"],
                          body: Data("zip bytes".utf8))

        let data = try await client(transport).download(
            PlayReportObject(name: "earnings/earnings_202601.zip", size: 9), maxBytes: 1024
        )

        #expect(data == Data("zip bytes".utf8))
        let request = try #require(transport.requests.last)
        #expect(request.url?.absoluteString.contains("/o/earnings%2Fearnings_202601.zip?alt=media") == true)
    }

    @Test func anObjectLargerThanTheLimitIsNotDownloaded() async {
        let transport = ScriptedTransport()
        await #expect(throws: SourceError.badResponse) {
            try await client(transport).download(PlayReportObject(name: "sales/a.zip", size: 4096), maxBytes: 1024)
        }
        #expect(transport.requests.isEmpty)
    }

    @Test func aRefusedOrMissingBucketIsTold() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(path: Self.listPath, status: 403, body: Data())
        transport.enqueue(path: Self.listPath, status: 404, body: Data())
        let client = try client(transport)
        await #expect(throws: SourceError.forbidden) { try await client.objects(prefix: "earnings/") }
        await #expect(throws: SourceError.http(status: 404, code: nil)) { try await client.objects(prefix: "x") }
    }
}
