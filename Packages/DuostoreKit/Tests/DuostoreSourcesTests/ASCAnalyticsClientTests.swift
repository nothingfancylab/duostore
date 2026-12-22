import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// The analytics report calls: list, create, reports, instances, segments, and the unsigned file download.
struct ASCAnalyticsClientTests {
    private static let app = "6400000001"

    private func query(_ request: URLRequest?) -> [String: String] {
        let items = request?.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
    }

    @Test func listsOngoingRequestsWithTheirStoppedFlag() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: AnalyticsFixtures.requestsPath(Self.app),
                          body: AnalyticsFixtures.requests([("req-1", true), ("req-2", false)]))
        let requests = try await ASCTestSupport.makeClient(transport).analyticsRequests(appID: Self.app)
        #expect(requests == [ASCAnalyticsRequest(id: "req-1", isStopped: true),
                             ASCAnalyticsRequest(id: "req-2", isStopped: false)])
        #expect(query(transport.requests.first)["filter[accessType]"] == "ONGOING")
        #expect(transport.requests.first?.httpMethod == "GET")
    }

    @Test func createPostsOneOngoingRequestForTheApp() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: AnalyticsFixtures.createPath, status: 201, body: Data("{}".utf8))
        try await ASCTestSupport.makeClient(transport).createAnalyticsRequest(appID: Self.app)
        let request = try #require(transport.requests.first)
        #expect(transport.requests.count == 1)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer ") == true)
        let body = try #require(request.httpBody)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let data = try #require(json["data"] as? [String: Any])
        #expect(data["type"] as? String == "analyticsReportRequests")
        #expect((data["attributes"] as? [String: Any])?["accessType"] as? String == "ONGOING")
        let app = (data["relationships"] as? [String: Any])?["app"] as? [String: Any]
        let reference = app?["data"] as? [String: Any]
        #expect(reference?["type"] as? String == "apps")
        #expect(reference?["id"] as? String == Self.app)
    }

    @Test func aConflictMeansARequestIsAlreadyThere() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: AnalyticsFixtures.createPath, status: 409,
                          body: ASCFixtures.errorBody(status: "409", code: "ENTITY_ERROR"))
        try await ASCTestSupport.makeClient(transport).createAnalyticsRequest(appID: Self.app)
        #expect(transport.requests.count == 1)
    }

    @Test func aForbiddenCreateIsForbidden() async {
        let transport = ScriptedTransport()
        transport.enqueue(path: AnalyticsFixtures.createPath, status: 403,
                          body: ASCFixtures.errorBody(status: "403", code: "FORBIDDEN_ERROR"))
        await #expect(throws: SourceError.forbidden) {
            try await ASCTestSupport.makeClient(transport).createAnalyticsRequest(appID: Self.app)
        }
        #expect(transport.requests.count == 1)
    }

    @Test func reportsInstancesAndSegmentsAreRead() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: AnalyticsFixtures.reportsPath("req-1"),
                          body: AnalyticsFixtures.reports([("rep-1", AnalyticsFixtures.standardName)]))
        transport.enqueue(path: AnalyticsFixtures.instancesPath("rep-1"),
                          body: AnalyticsFixtures.instances([("ins-1", "2026-11-29")]))
        transport.enqueue(path: AnalyticsFixtures.segmentsPath("ins-1"), body: AnalyticsFixtures.segments("ins-1"))
        let client = try ASCTestSupport.makeClient(transport)
        #expect(try await client.engagementReports(requestID: "req-1").map(\.name) == [AnalyticsFixtures.standardName])
        let instances = try await client.dailyInstances(reportID: "rep-1")
        #expect(instances.map(\.processingDate) == [ASCAnalyticsFile.isoDay("2026-11-29")])
        let segments = try await client.segments(instanceID: "ins-1")
        #expect(segments.first?.sizeInBytes == 512)
        #expect(query(transport.requests[0])["filter[category]"] == "APP_STORE_ENGAGEMENT")
        #expect(query(transport.requests[1])["filter[granularity]"] == "DAILY")
    }

    @Test func anIdThatCouldChangeThePathIsRefusedBeforeAnyRequest() async throws {
        let transport = ScriptedTransport()
        let client = try ASCTestSupport.makeClient(transport)
        for id in ["", "../apps", "a/b", "a?b", String(repeating: "a", count: 129)] {
            await #expect(throws: SourceError.badResponse) { try await client.engagementReports(requestID: id) }
        }
        await #expect(throws: SourceError.badResponse) { try await client.createAnalyticsRequest(appID: "12/3") }
        #expect(transport.requests.isEmpty)
    }

    @Test func theFileIsDownloadedWithoutTheKeysToken() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: AnalyticsFixtures.segmentPath("ins-1"), body: Data("x".utf8))
        let segment = try ASCAnalyticsSegment(
            url: #require(URL(string: "https://reports.example.invalid/files/ins-1/0.csv.gz")),
            sizeInBytes: 1
        )
        let data = try await ASCTestSupport.makeClient(transport).download(segment)
        #expect(data == Data("x".utf8))
        #expect(transport.requests.first?.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func aFileOverHTTPOrTooLargeIsNotRequested() async throws {
        let transport = ScriptedTransport()
        let client = try ASCTestSupport.makeClient(transport)
        let plain = try ASCAnalyticsSegment(
            url: #require(URL(string: "http://reports.example.invalid/f")),
            sizeInBytes: 1
        )
        let huge = try ASCAnalyticsSegment(url: #require(URL(string: "https://reports.example.invalid/f")),
                                           sizeInBytes: ASCAnalyticsFile.maxBytes + 1)
        await #expect(throws: SourceError.badResponse) { try await client.download(plain) }
        await #expect(throws: SourceError.badResponse) { try await client.download(huge) }
        #expect(transport.requests.isEmpty)
    }

    @Test func anExpiredAddressIsABadResponseNotAKeyProblem() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: "/f", status: 403, body: Data(ASCFixtures.errorDetail.utf8))
        let segment = try ASCAnalyticsSegment(url: #require(URL(string: "https://reports.example.invalid/f")),
                                              sizeInBytes: nil)
        await #expect(throws: SourceError.badResponse) {
            try await ASCTestSupport.makeClient(transport).download(segment)
        }
    }
}

/// Reading one analytics file: columns by name, tab or comma, gzip or plain, quoted fields.
struct ASCAnalyticsFileTests {
    private static let lines = [
        AnalyticsFixtures.Line(date: "2026-11-29", event: "Page view", source: "App Store search", counts: "40"),
        AnalyticsFixtures.Line(date: "2026-11-29", event: "Impression", source: "App Store browse", counts: "300")
    ]

    @Test func gzipCommaFileWithAQuotedAppName() throws {
        let rows = try ASCAnalyticsFile.rows(AnalyticsFixtures.file(Self.lines))
        #expect(rows.count == 2)
        #expect(try rows[0] == ASCAnalyticsRow(
            day: #require(ASCAnalyticsFile.isoDay("2026-11-29")), appleID: "6400000001", event: "Page view",
            sourceType: "App Store search", counts: 40, pageType: "Product page"
        ))
        #expect(rows[1].counts == 300)
    }

    @Test func plainTabFile() throws {
        let text = AnalyticsFixtures.text(Self.lines, delimiter: "\t").replacingOccurrences(of: "\"", with: "")
        let rows = try ASCAnalyticsFile.rows(Data(text.utf8))
        #expect(rows.map(\.sourceType) == ["App Store search", "App Store browse"])
    }

    @Test func columnsAreFoundByNameWhateverTheirCase() throws {
        let text = "COUNTS,source type,Event,App Apple Identifier,date\n7,Web referrer,Page view,6400000001,2026-11-28\n"
        let rows = try ASCAnalyticsFile.rows(Data(text.utf8))
        #expect(rows.first?.counts == 7)
        #expect(rows.first?.sourceType == "Web referrer")
    }

    @Test func aFileWithoutAPageTypeColumnGivesRowsWithAnEmptyPageType() throws {
        let text = AnalyticsFixtures.text(Self.lines, pageTypeColumn: false)
        let rows = try ASCAnalyticsFile.rows(Data(text.utf8))
        #expect(rows.map(\.pageType) == ["", ""])
        #expect(rows.map(\.counts) == [40, 300])
    }

    @Test func aMissingColumnOrABadValueIsABadResponse() {
        #expect(throws: SourceError.badResponse) { try ASCAnalyticsFile.rows(text: "Date,Event\n2026-11-28,Tap\n") }
        let header = AnalyticsFixtures.header.joined(separator: ",")
        #expect(throws: SourceError.badResponse) {
            try ASCAnalyticsFile.rows(text: header + "\nnot-a-day,a,6400000001,Page view,p,s,,d,v,US,1,1\n")
        }
        #expect(throws: SourceError.badResponse) { try ASCAnalyticsFile.rows(Data([0x1F, 0x8B, 0x00])) }
    }

    @Test func quotedFieldsKeepTheDelimiterAndDoubledQuotes() {
        #expect(ASCAnalyticsFile.fields("a,\"b, c\",\"say \"\"hi\"\"\",", ",") == ["a", "b, c", "say \"hi\"", ""])
    }
}
