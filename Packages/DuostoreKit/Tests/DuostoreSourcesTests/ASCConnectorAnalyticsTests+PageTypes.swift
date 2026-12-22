import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// The page type of the rows, and reading again the files stored before it was kept.
extension ASCConnectorAnalyticsTests {
    private static let reportID = "rep-\(app.id)"

    private static func instance(_ day: String) -> String {
        "ins-\(app.id)-\(day)"
    }

    /// A row as an earlier version stored it: without a page type.
    private static func oldRow(_ date: String, _ counts: Double) -> ASCAnalyticsRow {
        ASCAnalyticsRow(day: day(date), appleID: app.id, event: "Page view", sourceType: "Web referrer",
                        counts: counts)
    }

    private typealias Files = [String: [ASCAnalyticsRow]]

    private func connector(_ transport: ScriptedTransport, stored: Files) async throws -> ASCConnector {
        let connector = try connector(transport)
        let files = Dictionary(uniqueKeysWithValues: stored.map { (Self.day($0.key), $0.value) })
        await connector.seed(ConnectorCache(analyticsFiles: [Self.app.id: files]))
        return connector
    }

    private func segmentRequests(_ transport: ScriptedTransport, _ day: String) -> Int {
        transport.requests.count { $0.url?.path == AnalyticsFixtures.segmentsPath(Self.instance(day)) }
    }

    /// The analytics calls up to the list of files, which names the files of `days`.
    private func scriptList(_ transport: ScriptedTransport, days: [String]) {
        scriptApp(transport)
        transport.enqueue(path: AnalyticsFixtures.requestsPath(Self.app.id),
                          body: AnalyticsFixtures.requests([("req-\(Self.app.id)", false)]))
        transport.enqueue(path: AnalyticsFixtures.reportsPath("req-\(Self.app.id)"),
                          body: AnalyticsFixtures.reports([(Self.reportID, AnalyticsFixtures.standardName)]))
        transport.enqueue(path: AnalyticsFixtures.instancesPath(Self.reportID),
                          body: AnalyticsFixtures.instances(days.map { (Self.instance($0), $0) }))
    }

    private func scriptFile(_ transport: ScriptedTransport, _ day: String, _ body: Data) {
        let id = Self.instance(day)
        transport.enqueue(path: AnalyticsFixtures.segmentsPath(id), body: AnalyticsFixtures.segments(id))
        transport.enqueue(path: AnalyticsFixtures.segmentPath(id), body: body)
    }

    @Test func twoPageTypesOfOneSourceStayApart() async throws {
        let transport = ScriptedTransport()
        scriptApp(transport)
        var sheet = line("2026-11-29", "Page view", "App Store search", "3")
        sheet.pageType = "Store sheet"
        var again = line("2026-11-29", "Page view", "App Store search", "2")
        again.pageType = "PRODUCT PAGE"
        AnalyticsFixtures.scriptLoaded(transport, appID: Self.app.id, files: [
            ("2026-11-30", [line("2026-11-29", "Page view", "App Store search", "4"), sheet, again])
        ])
        let snapshot = try await connector(transport).fetch { _ in }
        let entries = try #require(snapshot.analytics[Self.id]?.entries)
        #expect(entries.map(\.pageType) == ["Product page", "Store sheet"])
        #expect(entries.map(\.counts) == [6, 3])
    }

    @Test func aStoredFileWithoutPageTypesIsAskedForAgain() async throws {
        let transport = ScriptedTransport()
        let connector = try await connector(transport, stored: ["2026-11-30": [Self.oldRow("2026-11-29", 4)]])
        scriptList(transport, days: ["2026-11-30"])
        scriptFile(transport, "2026-11-30", AnalyticsFixtures.file([
            line("2026-11-29", "Page view", "App Store search", "7")
        ]))
        let snapshot = try await connector.fetch { _ in }
        #expect(snapshot.analytics[Self.id]?.entries.map(\.counts) == [7])
        #expect(snapshot.analytics[Self.id]?.entries.map(\.pageType) == ["Product page"])
        #expect(segmentRequests(transport, "2026-11-30") == 1)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aStoredFileAppleNoLongerListsIsKept() async throws {
        let transport = ScriptedTransport()
        let connector = try await connector(transport, stored: ["2026-11-30": [Self.oldRow("2026-11-29", 4)]])
        scriptList(transport, days: [])
        let snapshot = try await connector.fetch { _ in }
        #expect(snapshot.analytics[Self.id]?.entries.map(\.counts) == [4])
        #expect(snapshot.analytics[Self.id]?.entries.map(\.pageType) == [nil])
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aFileWithoutTheColumnIsNotAskedForAgain() async throws {
        let transport = ScriptedTransport()
        let connector = try connector(transport)
        let text = AnalyticsFixtures.text([line("2026-11-29", "Page view", "App Store search", "4")],
                                          pageTypeColumn: false)
        scriptList(transport, days: ["2026-11-30"])
        scriptFile(transport, "2026-11-30", Data(text.utf8))
        _ = try await connector.fetch { _ in }
        scriptList(transport, days: ["2026-11-30"])
        let second = try await connector.fetch { _ in }
        #expect(second.analytics[Self.id]?.entries.map(\.counts) == [4])
        #expect(second.analytics[Self.id]?.entries.map(\.pageType) == [""])
        #expect(segmentRequests(transport, "2026-11-30") == 1)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aStoredEmptyFileIsNotAskedForAgain() async throws {
        let transport = ScriptedTransport()
        let connector = try await connector(transport, stored: ["2026-11-30": []])
        scriptList(transport, days: ["2026-11-30"])
        let snapshot = try await connector.fetch { _ in }
        #expect(snapshot.analytics[Self.id]?.state == .loaded(through: Self.day("2026-11-29")))
        #expect(segmentRequests(transport, "2026-11-30") == 0)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    enum FailedReread: CaseIterable {
        case forbidden, notFound, unreadable, noRows
    }

    @Test(arguments: FailedReread.allCases)
    func aFailedRereadKeepsTheStoredRowsAndGoesOn(_ failure: FailedReread) async throws {
        let transport = ScriptedTransport()
        let connector = try await connector(transport, stored: [
            "2026-11-29": [Self.oldRow("2026-11-28", 4)], "2026-11-30": [Self.oldRow("2026-11-29", 5)]
        ])
        scriptList(transport, days: ["2026-11-29", "2026-11-30"])
        let first = Self.instance("2026-11-29")
        switch failure {
        case .forbidden:
            transport.enqueue(path: AnalyticsFixtures.segmentsPath(first), status: 403,
                              body: ASCFixtures.errorBody(status: "403", code: "FORBIDDEN_ERROR"))
        case .notFound:
            transport.enqueue(path: AnalyticsFixtures.segmentsPath(first), status: 404,
                              body: ASCFixtures.errorBody(status: "404", code: "NOT_FOUND"))
        case .unreadable:
            scriptFile(transport, "2026-11-29", Data(ASCFixtures.errorDetail.utf8))
        case .noRows:
            scriptFile(transport, "2026-11-29", AnalyticsFixtures.file([]))
        }
        scriptFile(transport, "2026-11-30", AnalyticsFixtures.file([
            line("2026-11-29", "Page view", "App Store search", "7")
        ]))
        let snapshot = try await connector.fetch { _ in }
        let analytics = try #require(snapshot.analytics[Self.id])
        #expect(analytics.state == .loaded(through: Self.day("2026-11-29")))
        #expect(analytics.entries.map(\.counts) == [4, 7])
        #expect(analytics.entries.map(\.pageType) == [nil, "Product page"])
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aRereadWhoseSecondSegmentFailsKeepsEveryStoredRow() async throws {
        let transport = ScriptedTransport()
        let connector = try await connector(transport, stored: [
            "2026-11-30": [Self.oldRow("2026-11-28", 4), Self.oldRow("2026-11-29", 5)]
        ])
        scriptList(transport, days: ["2026-11-30"])
        let paths = ["/files/first", "/files/second"]
        let segments = ASCFixtures.page(data: paths.map { path in
            [
                "type": "analyticsReportSegments", "id": path,
                "attributes": ["checksum": "0000", "sizeInBytes": 512, "url": AnalyticsFixtures.signedHost + path]
            ]
        })
        transport.enqueue(path: AnalyticsFixtures.segmentsPath(Self.instance("2026-11-30")), body: segments)
        transport.enqueue(path: paths[0], body: AnalyticsFixtures.file([
            line("2026-11-29", "Page view", "App Store search", "7")
        ]))
        transport.enqueue(path: paths[1], body: Data(ASCFixtures.errorDetail.utf8))
        let snapshot = try await connector.fetch { _ in }
        let analytics = try #require(snapshot.analytics[Self.id])
        #expect(analytics.state == .loaded(through: Self.day("2026-11-29")))
        #expect(analytics.entries.map(\.counts) == [4, 5])
        #expect(analytics.entries.map(\.pageType) == [nil, nil])
        #expect(transport.requests.count { paths.contains($0.url?.path ?? "") } == 2)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func beingRateLimitedDuringARereadStillFailsTheSync() async throws {
        let transport = ScriptedTransport()
        let connector = try await connector(transport, stored: ["2026-11-30": [Self.oldRow("2026-11-29", 4)]])
        scriptList(transport, days: ["2026-11-30"])
        transport.enqueue(path: AnalyticsFixtures.segmentsPath(Self.instance("2026-11-30")), status: 429,
                          body: ASCFixtures.errorBody(status: "429", code: "RATE_LIMIT_EXCEEDED"))
        await #expect(throws: SourceError.rateLimited(retryAfter: nil)) {
            try await connector.fetch { _ in }
        }
    }
}
