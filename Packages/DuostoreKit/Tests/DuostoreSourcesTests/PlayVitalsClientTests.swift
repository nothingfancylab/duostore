import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = PlayVitalsFixtures
private typealias Play = GooglePlayFixtures

/// The Google Play Developer Reporting API's crash and ANR rates: the days asked for, the values, and what becomes
/// of an app whose rates are refused or cannot be read.
struct PlayVitalsClientTests {
    private static let package = "com.example.app"
    private static let other = "com.example.other"

    private func client(_ transport: any HTTPTransport) throws -> PlayVitalsClient {
        let credentials = try JSONDecoder().decode(GooglePlayCredentials.self, from: Play.secret())
        return PlayVitalsClient(credentials: credentials, transport: transport, now: { Date() })
    }

    private func scripted() -> ScriptedTransport {
        let transport = ScriptedTransport()
        transport.enqueue(path: Play.tokenPath, body: Play.tokenBody())
        return transport
    }

    private static func day(_ text: String) throws -> Date {
        try #require(ASCAnalyticsFile.isoDay(text))
    }

    private func body(_ request: URLRequest) throws -> NSDictionary {
        let data = try #require(request.httpBody)
        return try #require(JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }

    // MARK: - Requests

    @Test func theFreshnessSetsTheQuerysExclusiveEnd() async throws {
        let transport = scripted()
        Fixtures.script(transport, Fixtures.crashSet, [])
        Fixtures.script(transport, Fixtures.anrSet, [])
        #expect(try await client(transport).rows(package: Self.package).isEmpty)

        #expect(transport.unscriptedRequests.isEmpty)
        let requests = transport.requests.dropFirst()
        #expect(requests.map(\.url?.absoluteString) == [
            "https://playdeveloperreporting.googleapis.com/v1beta1/apps/com.example.app/crashRateMetricSet",
            "https://playdeveloperreporting.googleapis.com/v1beta1/apps/com.example.app/crashRateMetricSet:query",
            "https://playdeveloperreporting.googleapis.com/v1beta1/apps/com.example.app/anrRateMetricSet",
            "https://playdeveloperreporting.googleapis.com/v1beta1/apps/com.example.app/anrRateMetricSet:query"
        ])
        #expect(requests.map(\.httpMethod) == ["GET", "POST", "GET", "POST"])
        #expect(requests.allSatisfy {
            $0.value(forHTTPHeaderField: "Authorization") == "Bearer \(Play.accessToken)"
        })
        let queries = try requests.filter { $0.httpMethod == "POST" }.map(body)
        // 31 days: Nov 18 to Dec 18. Hours are left out, as Google asks for days.
        let timeline: [String: Any] = [
            "aggregationPeriod": "DAILY", "startTime": Fixtures.date(11, 18), "endTime": Fixtures.date(12, 19)
        ]
        #expect(queries == [
            ["timelineSpec": timeline, "metrics": [Fixtures.crashRate, Fixtures.crashRate28Day]],
            ["timelineSpec": timeline, "metrics": [Fixtures.anrRate, Fixtures.anrRate28Day]]
        ] as [NSDictionary])
    }

    @Test func theTokenHasOnlyTheReportingScope() async throws {
        let transport = scripted()
        Fixtures.scriptNoVitals(transport)
        _ = try await client(transport).rows(package: Self.package)
        let form = try #require(transport.requests.first?.httpBody.flatMap { String(bytes: $0, encoding: .utf8) })
        var claims = try #require(form.components(separatedBy: "assertion=").last?.split(separator: ".")[1])
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        claims += String(repeating: "=", count: (4 - claims.count % 4) % 4)
        let json = try JSONSerialization.jsonObject(with: #require(Data(base64Encoded: claims))) as? [String: Any]
        #expect(json?["scope"] as? String == "https://www.googleapis.com/auth/playdeveloperreporting")
    }

    @Test func withoutADailyEndNothingIsQueried() async throws {
        let transport = scripted()
        Fixtures.scriptNoVitals(transport)
        #expect(try await client(transport).rows(package: Self.package).isEmpty)
        #expect(transport.requests.count == 3)
        #expect(transport.unscriptedRequests.isEmpty)

        let bare = scripted()
        for set in [Fixtures.crashSet, Fixtures.anrSet] {
            bare.enqueue(path: Fixtures.path(set), body: Play.data(["name": "invented"]))
        }
        #expect(try await client(bare).rows(package: Self.package).isEmpty)
        #expect(bare.unscriptedRequests.isEmpty)
    }

    @Test func everyPageIsReadAndALoopFails() async throws {
        let rows = [17, 18].map { Fixtures.row(Fixtures.date(12, $0), [Fixtures.crashRate: "0.01"]) }
        let transport = scripted()
        let query = Fixtures.path(Fixtures.crashSet) + ":query"
        transport.enqueue(
            path: Fixtures.path(Fixtures.crashSet),
            body: Fixtures.freshness(daily: Fixtures.date(12, 19))
        )
        transport.enqueue(path: query, body: Fixtures.page([rows[0]], next: "p2"))
        transport.enqueue(path: query, body: Fixtures.page([rows[1]]))
        Fixtures.scriptNoVitals(transport)
        let read = try await client(transport).rows(package: Self.package)
        #expect(try read.map(\.day) == [Self.day("2026-12-17"), Self.day("2026-12-18")])
        let queries = try transport.requests.filter { $0.url?.path == query }.map(body)
        #expect(queries.map { $0["pageToken"] as? String } == [nil, "p2"])
        #expect(queries.map { $0["metrics"] as? [String] }.allSatisfy { $0?.count == 2 })

        let looping = scripted()
        looping.enqueue(path: Fixtures.path(Fixtures.crashSet), body: Fixtures.freshness(daily: Fixtures.date(12, 19)))
        for _ in 0 ..< 2 {
            looping.enqueue(path: query, body: Fixtures.page([], next: "p2"))
        }
        await #expect(throws: SourceError.badResponse) {
            _ = try await client(looping).rows(package: Self.package)
        }
        #expect(looping.unscriptedRequests.isEmpty)
    }

    // MARK: - Values

    @Test func crashAndANRRatesOfADayAreOneRow() async throws {
        let transport = scripted()
        Fixtures.script(transport, Fixtures.crashSet, [
            Fixtures.row(Fixtures.date(12, 18), [Fixtures.crashRate: "0.0125", Fixtures.crashRate28Day: "1.1E-2"]),
            Fixtures.row(Fixtures.date(12, 17), [Fixtures.crashRate: "", Fixtures.crashRate28Day: nil])
        ])
        Fixtures.script(transport, Fixtures.anrSet, [
            Fixtures.row(Fixtures.date(12, 16), [Fixtures.anrRate: "1"]),
            Fixtures.row(Fixtures.date(12, 18), [Fixtures.anrRate28Day: "0.002"]),
            // A day without any rate is no row.
            Fixtures.row(Fixtures.date(12, 15), ["distinctUsers": "120"])
        ])
        let rows = try await client(transport).rows(package: Self.package)
        #expect(try rows == [
            PlayVitalsRow(day: Self.day("2026-12-16"), anrRate: 1),
            // An empty text is Google's zero, and so is one that is left out.
            PlayVitalsRow(day: Self.day("2026-12-17"), crashRate: 0, crashRate28Day: 0),
            PlayVitalsRow(day: Self.day("2026-12-18"), crashRate: 0.0125, crashRate28Day: 0.011, anrRate28Day: 0.002)
        ])
    }

    @Test(arguments: ["1.2", "-0.1", "nan", "many"])
    func aValueThatIsNoShareIsABadResponse(value: String) async {
        for metric in [Fixtures.crashRate, Fixtures.crashRate28Day] {
            let transport = scripted()
            Fixtures.script(transport, Fixtures.crashSet, [Fixtures.row(Fixtures.date(12, 18), [metric: value])])
            await #expect(throws: SourceError.badResponse) {
                _ = try await client(transport).rows(package: Self.package)
            }
        }
    }

    @Test func aDayThatDoesNotReadIsABadResponse() async {
        for start in [["year": 2026, "month": 12], ["year": 2026, "month": 13, "day": 1]] {
            let row = scripted()
            Fixtures.script(row, Fixtures.crashSet, [Fixtures.row(start, [Fixtures.crashRate: "0.01"])])
            let end = scripted()
            end.enqueue(path: Fixtures.path(Fixtures.crashSet), body: Fixtures.freshness(daily: start))
            for transport in [row, end] {
                await #expect(throws: SourceError.badResponse) {
                    _ = try await client(transport).rows(package: Self.package)
                }
                #expect(transport.unscriptedRequests.isEmpty)
            }
        }
    }

    // MARK: - Each app on its own

    @Test(arguments: [(403, ReadState.notAllowed), (401, .notAllowed), (404, .unreadable), (500, .unreadable)])
    func anAppThatIsNotReadLeavesTheOthers(status: Int, state: ReadState) async throws {
        let transport = scripted()
        transport.enqueue(path: Fixtures.path(Fixtures.crashSet), status: status, body: Data())
        Fixtures.script(transport, Fixtures.crashSet, [
            Fixtures.row(Fixtures.date(12, 18), [Fixtures.crashRate: "0.01"])
        ], package: Self.other)
        Fixtures.script(transport, Fixtures.anrSet, [], package: Self.other)
        let vitals = try await client(transport).read([Self.package, Self.other])
        #expect(try vitals == PlayVitals(apps: [
            PlayVitalsApp(app: AppID(rawValue: Self.package), state: state),
            PlayVitalsApp(app: AppID(rawValue: Self.other), state: .loaded, rows: [
                PlayVitalsRow(day: Self.day("2026-12-18"), crashRate: 0.01)
            ])
        ]))
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func anAppIsNotHalfRead() async throws {
        let transport = scripted()
        Fixtures.script(transport, Fixtures.crashSet, [
            Fixtures.row(Fixtures.date(12, 18), [Fixtures.crashRate: "0.01"])
        ])
        Fixtures.script(transport, Fixtures.anrSet, [Fixtures.row(Fixtures.date(12, 18), [Fixtures.anrRate: "1.2"])])
        let vitals = try await client(transport).read([Self.package])
        #expect(vitals.apps == [PlayVitalsApp(app: AppID(rawValue: Self.package), state: .unreadable)])
    }

    /// Google answers a scope it does not give with 400 or 401; the same key has just read the reviews.
    @Test(arguments: [400, 401, 403])
    func aRefusedTokenIsNotABadKey(status: Int) async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: Play.tokenPath, status: status, body: Data())
        let vitals = try await client(transport).read([Self.package])
        #expect(vitals.apps == [PlayVitalsApp(app: AppID(rawValue: Self.package), state: .notAllowed)])
    }

    @Test func rateLimitsAndBeingOfflineAreThrown() async {
        let transport = scripted()
        transport.enqueue(path: Fixtures.path(Fixtures.crashSet), status: 429, body: Data())
        await #expect(throws: SourceError.rateLimited(retryAfter: nil)) {
            _ = try await client(transport).read([Self.package])
        }
        await #expect(throws: SourceError.offline) {
            _ = try await client(OfflineTransport()).read([Self.package])
        }
    }
}

private struct OfflineTransport: HTTPTransport {
    func send(_: URLRequest) async throws -> (Data, HTTPURLResponse) {
        throw SourceError.offline
    }
}
