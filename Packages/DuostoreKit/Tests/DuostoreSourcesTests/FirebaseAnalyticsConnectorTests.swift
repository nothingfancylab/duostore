import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = FirebaseAnalyticsFixtures
private typealias Connector = FirebaseAnalyticsConnector

/// The Firebase Analytics connector on its own: the form's values, the requests and what a fetch brings.
struct FirebaseAnalyticsConnectorTests {
    private let clock = TestClock()

    private func connector(_ transport: ScriptedTransport, property: String = Fixtures.property) throws -> Connector {
        try Connector(
            secret: Fixtures.secret(property: property), transport: transport, now: { [clock] in clock.now }
        )
    }

    @Test func thePropertyIDIsANumber() throws {
        #expect(throws: FirebaseAnalyticsCredentials.measurementID) {
            try Fixtures.secret(property: "G-ABC123XYZ")
        }
        #expect(throws: FirebaseAnalyticsCredentials.noProperty) {
            try Fixtures.secret(property: "  ")
        }
        #expect(throws: FirebaseAnalyticsCredentials.notAProperty("12/34")) {
            try Fixtures.secret(property: "12/34")
        }
        let secret = try Fixtures.secret(property: "properties/42")
        #expect(try FirebaseAnalyticsConnector.currentValues(from: secret) == ["propertyID": "42"])
        #expect(throws: SourceError.invalidKey) {
            try FirebaseAnalyticsConnector.secret(from: ["serviceAccountKey": "{}", "propertyID": "42"])
        }
    }

    @Test func theKeyIsNeverPrinted() throws {
        let connector = try connector(ScriptedTransport())
        #expect(connector.account == "Property \(Fixtures.property) · \(GooglePlayFixtures.email)")
        let credentials = try JSONDecoder().decode(FirebaseAnalyticsCredentials.self, from: Fixtures.secret())
        for text in [String(describing: credentials), String(reflecting: credentials), String(describing: connector)] {
            #expect(!text.contains(GooglePlayFixtures.pem))
        }
    }

    @Test func asksForYesterdaysTotalWithTheAnalyticsScope() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: GooglePlayFixtures.tokenPath, body: GooglePlayFixtures.tokenBody())
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.testReport())
        try await connector(transport).test()
        let request = try #require(transport.requests.last)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.host == "analyticsdata.googleapis.com")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(GooglePlayFixtures.accessToken)")
        let body = Fixtures.body(request)
        #expect(body["limit"] as? String == "1")
        #expect((body["metrics"] as? [[String: String]]) == [["name": "activeUsers"]])
        #expect(Fixtures.startDate(request) == "yesterday")
        let assertion = try #require(transport.requests.first?.httpBody.flatMap { String(bytes: $0, encoding: .utf8) })
        let claims = try #require(assertion.split(separator: ".").dropFirst().first)
        var base64 = claims.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        let decoded = try #require(Data(base64Encoded: base64).flatMap { String(bytes: $0, encoding: .utf8) })
        #expect(decoded.contains("analytics.readonly"))
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func refusalsSayWhatToFix() async {
        for (status, expected) in [(403, SourceError.forbidden), (401, SourceError.unauthorized)] {
            let transport = ScriptedTransport()
            transport.enqueue(path: GooglePlayFixtures.tokenPath, body: GooglePlayFixtures.tokenBody())
            transport.enqueue(path: Fixtures.reportPath, status: status, body: Data())
            await #expect(throws: expected) { try await connector(transport).test() }
        }
        #expect(SourceError.forbidden.sentence(for: .firebaseAnalytics).contains("Access Management"))
        let transport = ScriptedTransport()
        transport.enqueue(path: GooglePlayFixtures.tokenPath, body: GooglePlayFixtures.tokenBody())
        transport.enqueue(path: Fixtures.reportPath, status: 400, body: Data("secret detail".utf8))
        await #expect(throws: FirebaseAnalyticsConnector.unknownProperty(Fixtures.property)) {
            try await connector(transport).test()
        }
    }

    @Test func aFetchReadsStreamsDaysAndVersions() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(transport)
        let snapshot = try await connector(transport).fetch { _ in }
        #expect(snapshot.apps.isEmpty)
        let data = try #require(snapshot.firebase)
        #expect(data.streams?.map(\.platform) == ["iOS", "Android", "web"])
        #expect(data.streams?.map(\.appID) == ["example.app1", "com.example.app", nil])
        #expect(data.days.count == 62 * 3)
        #expect(data.days.first?.day == UTCDays.start(of: clock.now).addingTimeInterval(-62 * 86400))
        #expect(data.versions.count == 4)
        #expect(snapshot.settledThrough == UTCDays.start(of: clock.now).addingTimeInterval(-4 * 86400))
        let reports = transport.requests.filter { $0.url?.path == Fixtures.reportPath }
        #expect(reports.prefix(2).map(Fixtures.startDate) == ["2026-09-30", "7daysAgo"])
        #expect(Fixtures.body(reports[0])["dimensions"] as? [[String: String]]
            == [["name": "date"], ["name": "streamId"], ["name": "platform"]])
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func withoutTheAdminAPITheNumbersStayPerProperty() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(transport, streams: nil)
        let snapshot = try await connector(transport).fetch { _ in }
        #expect(snapshot.firebase?.streams == nil)
        #expect(snapshot.firebase?.days.isEmpty == false)
        #expect(FirebaseAnalyticsConnector.notes(for: snapshot).first?.contains("Google Analytics Admin API") == true)
    }

    @Test func aReportWhoseHeadersDoNotMatchIsRefused() async {
        let transport = ScriptedTransport()
        transport.enqueue(path: GooglePlayFixtures.tokenPath, body: GooglePlayFixtures.tokenBody())
        transport.enqueue(path: Fixtures.streamsPath, body: Fixtures.streams())
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report(["date"], ["activeUsers"], rows: []))
        await #expect(throws: SourceError.badResponse) { try await connector(transport).fetch { _ in } }
    }

    @Test func aLaterSyncAsksOnlyForTheDaysThatCanStillChange() async throws {
        let transport = ScriptedTransport()
        let connector = try connector(transport)
        Fixtures.scriptSync(transport)
        _ = try await connector.fetch { _ in }
        transport.enqueue(path: Fixtures.streamsPath, body: Fixtures.streams())
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.dayReport(Fixtures.dayTexts(3), active: 500))
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.versionReport())
        Fixtures.scriptDetail(transport)
        let before = transport.requests.count
        let snapshot = try await connector.fetch { _ in }
        let reports = transport.requests.dropFirst(before).filter { $0.url?.path == Fixtures.reportPath }
        #expect(reports.compactMap(Fixtures.startDate).prefix(2) == ["2026-11-28", "7daysAgo"])
        let newest = try #require(snapshot.firebase?.days.last)
        #expect(newest.activeUsers == 500)
        #expect(snapshot.firebase?.days.count == 62 * 3)
        #expect(transport.unscriptedRequests.isEmpty)

        // The kept days carry to a connection of the same property only.
        let cache = try #require(await connector.cache())
        #expect(cache.usersDays?.count == 59)
        let same = try self.connector(ScriptedTransport())
        await same.adopt(connector)
        #expect(await same.cache()?.usersDays?.count == 59)
        let other = try self.connector(ScriptedTransport(), property: "987654321")
        await other.adopt(connector)
        #expect(await other.cache()?.usersDays?.isEmpty == true)
    }

    @Test func dayTextsRoundTrip() {
        let day = FirebaseAnalyticsConnector.day("20261130")
        #expect(day.map(FirebaseAnalyticsConnector.dayText) == "2026-11-30")
        #expect(FirebaseAnalyticsConnector.day("20261340") == nil)
        #expect(FirebaseAnalyticsConnector.day("(other)") == nil)
    }
}
