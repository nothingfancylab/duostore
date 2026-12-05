import CryptoKit
import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// Analytics in the App Store Connect sync, and the one action that creates report requests.
struct ASCConnectorAnalyticsTests {
    private static let fixedNow = Date(timeIntervalSince1970: 1_796_119_200) // 2026-12-01T10:00:00Z
    private static let app = ASCFixtures.plumeroot
    private static let id = AppID(rawValue: app.id)

    private static func day(_ text: String) -> Date {
        ASCAnalyticsFile.isoDay(text) ?? .distantPast
    }

    private func connector(_ transport: ScriptedTransport) throws -> ASCConnector {
        let secret = try ASCConnector.secret(from: [
            "issuerID": "00000000-0000-0000-0000-000000000000", "keyID": "DEMOKEY01",
            "privateKey": P256.Signing.PrivateKey().pemRepresentation
        ])
        return try ASCConnector(secret: secret, transport: transport, now: { Self.fixedNow })
    }

    /// The app with no versions and no reviews; the analytics part is left to the test.
    private func scriptApp(_ transport: ScriptedTransport) {
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage([Self.app]))
        transport.enqueue(path: "/v1/apps/\(Self.app.id)/appStoreVersions", body: ASCFixtures.versionsPage([]))
        transport.enqueue(path: "/v1/apps/\(Self.app.id)/customerReviews", body: ASCFixtures.reviewsPage(0 ..< 0))
    }

    private func line(_ date: String, _ event: String, _ source: String, _ counts: String) -> AnalyticsFixtures.Line {
        AnalyticsFixtures.Line(date: date, event: event, source: source, counts: counts)
    }

    @Test func withoutARequestTheAppIsNotRequestedAndNothingIsCreated() async throws {
        let transport = ScriptedTransport()
        scriptApp(transport)
        AnalyticsFixtures.scriptNone(transport, [Self.app.id])
        let snapshot = try await connector(transport).fetch { _ in }
        #expect(snapshot.analytics[Self.id] == AppAnalytics(state: .notRequested))
        #expect(transport.requests.allSatisfy { $0.httpMethod == "GET" })
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aRequestWithoutReportsIsWaiting() async throws {
        let transport = ScriptedTransport()
        scriptApp(transport)
        transport.enqueue(
            path: AnalyticsFixtures.requestsPath(Self.app.id),
            body: AnalyticsFixtures.requests([("r1", false)])
        )
        transport.enqueue(path: AnalyticsFixtures.reportsPath("r1"), body: AnalyticsFixtures.reports([]))
        let snapshot = try await connector(transport).fetch { _ in }
        #expect(snapshot.analytics[Self.id]?.state == .waiting(requested: nil))
    }

    @Test func onlyAStoppedRequestIsStopped() async throws {
        let transport = ScriptedTransport()
        scriptApp(transport)
        transport.enqueue(
            path: AnalyticsFixtures.requestsPath(Self.app.id),
            body: AnalyticsFixtures.requests([("r1", true)])
        )
        let snapshot = try await connector(transport).fetch { _ in }
        #expect(snapshot.analytics[Self.id]?.state == .stopped)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func filesAreReadAndTheNewestFileWinsForADay() async throws {
        let transport = ScriptedTransport()
        scriptApp(transport)
        AnalyticsFixtures.scriptLoaded(transport, appID: Self.app.id, files: [
            ("2026-11-29", [line("2026-11-28", "Page view", "App Store search", "10"),
                            line("2026-11-27", "Page view", "App Store search", "5")]),
            // Restates Nov 28 in full: 12, not 10 + 12.
            ("2026-11-30", [line("2026-11-28", "Page view", "App Store search", "12"),
                            line("2026-11-29", "PAGE VIEW", "Web referrer", "3"),
                            line("2026-11-29", "Impression", "App Store browse", "90"),
                            line("2026-11-29", "Tap", "App Store browse", "9")])
        ])
        let snapshot = try await connector(transport).fetch { _ in }
        let analytics = try #require(snapshot.analytics[Self.id])
        #expect(analytics.state == .loaded(through: Self.day("2026-11-29")))
        #expect(analytics.firstDay == Self.day("2026-11-27"))
        let views = analytics.entries.filter { $0.event == .pageView }
        #expect(views.reduce(0) { $0 + $1.counts } == 20)
        #expect(analytics.entries.filter { $0.event == .impression }.map(\.counts) == [90])
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aQuietLastDayStillCountsAsCovered() async throws {
        let transport = ScriptedTransport()
        scriptApp(transport)
        AnalyticsFixtures.scriptLoaded(transport, appID: Self.app.id, files: [
            ("2026-11-30", [line("2026-11-28", "Page view", "App Store search", "4")])
        ])
        let snapshot = try await connector(transport).fetch { _ in }
        #expect(snapshot.analytics[Self.id]?.state == .loaded(through: Self.day("2026-11-29")))
    }

    @Test func aFileReadOnceIsNotDownloadedAgain() async throws {
        let transport = ScriptedTransport()
        let connector = try connector(transport)
        scriptApp(transport)
        AnalyticsFixtures.scriptLoaded(transport, appID: Self.app.id, files: [
            ("2026-11-30", [line("2026-11-29", "Page view", "App Store search", "4")])
        ])
        _ = try await connector.fetch { _ in }
        scriptApp(transport)
        transport.enqueue(path: AnalyticsFixtures.requestsPath(Self.app.id),
                          body: AnalyticsFixtures.requests([("req-\(Self.app.id)", false)]))
        transport.enqueue(path: AnalyticsFixtures.reportsPath("req-\(Self.app.id)"),
                          body: AnalyticsFixtures.reports([("rep-\(Self.app.id)", AnalyticsFixtures.standardName)]))
        // Apple no longer lists the file: what was read stays.
        transport.enqueue(
            path: AnalyticsFixtures.instancesPath("rep-\(Self.app.id)"),
            body: AnalyticsFixtures.instances([])
        )
        let second = try await connector.fetch { _ in }
        #expect(second.analytics[Self.id]?.entries.map(\.counts) == [4])
        #expect(transport.requests.count { $0.url?.host == "reports.example.invalid" } == 1)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aForbiddenReadMarksEveryAppNotAllowedAndTheSyncSucceeds() async throws {
        let transport = ScriptedTransport()
        scriptApp(transport)
        transport.enqueue(path: AnalyticsFixtures.requestsPath(Self.app.id), status: 403,
                          body: ASCFixtures.errorBody(status: "403", code: "FORBIDDEN_ERROR"))
        let snapshot = try await connector(transport).fetch { _ in }
        #expect(snapshot.analytics[Self.id]?.state == .notAllowed)
        #expect(snapshot.apps.count == 1)
    }

    @Test func aFileThatDoesNotReadMakesTheAppUnreadableNotTheSyncFail() async throws {
        let transport = ScriptedTransport()
        scriptApp(transport)
        transport.enqueue(
            path: AnalyticsFixtures.requestsPath(Self.app.id),
            body: AnalyticsFixtures.requests([("r1", false)])
        )
        transport.enqueue(path: AnalyticsFixtures.reportsPath("r1"),
                          body: AnalyticsFixtures.reports([("p1", AnalyticsFixtures.standardName)]))
        transport.enqueue(
            path: AnalyticsFixtures.instancesPath("p1"),
            body: AnalyticsFixtures.instances([("i1", "2026-11-30")])
        )
        transport.enqueue(path: AnalyticsFixtures.segmentsPath("i1"), body: AnalyticsFixtures.segments("i1"))
        transport.enqueue(path: AnalyticsFixtures.segmentPath("i1"), body: Data(ASCFixtures.errorDetail.utf8))
        let snapshot = try await connector(transport).fetch { _ in }
        #expect(snapshot.analytics[Self.id]?.state == .unreadable)
    }

    @Test func beingRateLimitedStillFailsTheSync() async throws {
        let transport = ScriptedTransport()
        scriptApp(transport)
        transport.enqueue(path: AnalyticsFixtures.requestsPath(Self.app.id), status: 429,
                          body: ASCFixtures.errorBody(status: "429", code: "RATE_LIMIT_EXCEEDED"))
        await #expect(throws: SourceError.rateLimited(retryAfter: nil)) {
            try await connector(transport).fetch { _ in }
        }
    }

    @Test func theStandardReportIsPickedByItsNameNotTheDetailedOne() {
        let detailed = ASCAnalyticsReport(id: "d", name: "App Store Discovery and Engagement Detailed")
        let standard = ASCAnalyticsReport(id: "s", name: "App Store Discovery and Engagement Standard")
        let plain = ASCAnalyticsReport(id: "p", name: "App Store Discovery and Engagement")
        #expect(ASCConnector.standardReport([detailed, standard]) == standard)
        #expect(ASCConnector.standardReport([detailed, plain]) == plain)
        #expect(ASCConnector.standardReport([detailed]) == nil)
    }

    // MARK: Turning analytics on

    @Test func requestingCreatesOnlyForAppsWithoutARunningRequest() async throws {
        let transport = ScriptedTransport()
        let other = ASCFixtures.nimblefig
        let third = ASCFixtures.kilnTimer
        transport.enqueue(path: AnalyticsFixtures.requestsPath(Self.app.id), body: AnalyticsFixtures.requests([]))
        transport.enqueue(
            path: AnalyticsFixtures.requestsPath(other.id),
            body: AnalyticsFixtures.requests([("r", false)])
        )
        transport.enqueue(
            path: AnalyticsFixtures.requestsPath(third.id),
            body: AnalyticsFixtures.requests([("s", true)])
        )
        transport.enqueue(path: AnalyticsFixtures.createPath, status: 201, body: Data("{}".utf8))
        transport.enqueue(path: AnalyticsFixtures.createPath, status: 409, body: Data("{}".utf8))
        let connector = try connector(transport)
        let created = try await connector.requestAnalytics(apps: [
            Self.id,
            AppID(rawValue: other.id),
            AppID(rawValue: third.id)
        ])
        // The 409 (already there) sends nothing more and is not counted.
        #expect(created == [Self.id])
        let posts = transport.requests.filter { $0.httpMethod == "POST" }
        #expect(posts.count == 2)
        #expect(transport.unscriptedRequests.isEmpty)
        // The next sync knows the day it was asked for.
        scriptApp(transport)
        transport.enqueue(
            path: AnalyticsFixtures.requestsPath(Self.app.id),
            body: AnalyticsFixtures.requests([("n", false)])
        )
        transport.enqueue(path: AnalyticsFixtures.reportsPath("n"), body: AnalyticsFixtures.reports([]))
        let snapshot = try await connector.fetch { _ in }
        #expect(snapshot.analytics[Self.id]?.state == .waiting(requested: Self.day("2026-12-01")))
    }

    @Test func aKeyWithoutAdminGetsTheFixedSentence() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: AnalyticsFixtures.requestsPath(Self.app.id), body: AnalyticsFixtures.requests([]))
        transport.enqueue(path: AnalyticsFixtures.createPath, status: 403,
                          body: ASCFixtures.errorBody(status: "403", code: ASCFixtures.errorDetail))
        await #expect(throws: SourceFailure("This key cannot turn on analytics reports. It needs the Admin role.")) {
            try await connector(transport).requestAnalytics(apps: [Self.id])
        }
        #expect(transport.requests.filter { $0.httpMethod == "POST" }.count == 1)
    }
}
