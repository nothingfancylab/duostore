import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = AdMobFixtures

/// The AdMob connector on its own: the credentials, the token refresh, the account, the report and the kept days.
struct AdMobConnectorTests {
    private let clock = TestClock()

    private func connector(_ transport: ScriptedTransport, publisherID: String? = nil) throws -> AdMobConnector {
        try AdMobConnector(secret: Fixtures.secret(publisherID: publisherID), transport: transport) { [clock] in
            clock.now
        }
    }

    // MARK: - Credentials

    @Test func theFormValuesAreChecked() throws {
        let secret = try AdMobConnector.secret(from: Fixtures.fields(publisherID: " accounts/\(Fixtures.publisher) "))
        let credentials = try JSONDecoder().decode(AdMobCredentials.self, from: secret)
        #expect(credentials.publisherID == Fixtures.publisher)
        #expect(credentials.refreshToken == nil)
        #expect(throws: AdMobCredentials.noClientID) {
            try AdMobConnector.secret(from: ["clientSecret": Fixtures.clientSecret])
        }
        #expect(throws: AdMobCredentials.notClientID("not-a-client")) {
            try AdMobConnector.secret(from: ["clientID": "not-a-client", "clientSecret": Fixtures.clientSecret])
        }
        #expect(throws: SourceError.invalidKey) {
            try AdMobConnector.secret(from: ["clientID": Fixtures.clientID, "clientSecret": "has space"])
        }
        #expect(throws: AdMobCredentials.notPublisherID("pub-12/apps")) {
            try AdMobConnector.secret(from: Fixtures.fields(publisherID: "pub-12/apps"))
        }
        // A connection needs the sign-in's refresh token.
        #expect(throws: SourceError.invalidKey) {
            try AdMobConnector(secret: secret, transport: ScriptedTransport()) { Date() }
        }
    }

    @Test func noSecretOrTokenIsEverPrinted() throws {
        let credentials = try JSONDecoder().decode(AdMobCredentials.self, from: Fixtures.secret())
        let connector = try connector(ScriptedTransport())
        for text in [
            "\(credentials)", String(reflecting: credentials),
            String(describing: Mirror(reflecting: credentials).children.map(\.value)),
            "\(connector)", String(reflecting: connector),
            String(describing: Mirror(reflecting: connector).children.map(\.value)),
            String(reflecting: connector.client.tokens)
        ] {
            #expect(!text.contains(Fixtures.clientSecret))
            #expect(!text.contains(Fixtures.refreshToken))
        }
        #expect(connector.account == "Google sign-in")
        #expect(try self.connector(ScriptedTransport(), publisherID: Fixtures.publisher).account
            == "Google sign-in · \(Fixtures.publisher)")
    }

    @Test func editingChangesOnlyThePublisherID() throws {
        let secret = try Fixtures.secret()
        #expect(try AdMobConnector.currentValues(from: secret) == ["clientID": Fixtures.clientID])
        let updated = try AdMobConnector.secret(updating: secret, with: ["publisherID": Fixtures.publisher])
        let credentials = try JSONDecoder().decode(AdMobCredentials.self, from: updated)
        #expect(credentials.refreshToken == Fixtures.refreshToken)
        #expect(credentials.clientSecret == Fixtures.clientSecret)
        #expect(try AdMobConnector.currentValues(from: updated)
            == ["clientID": Fixtures.clientID, "publisherID": Fixtures.publisher])
        let descriptor = AdMobConnector.descriptor
        #expect(descriptor.fields.filter(\.isEditable).map(\.id) == ["publisherID"])
        #expect(descriptor.signIn == .browser(provider: "Google"))
        #expect(descriptor.fields.first { $0.id == "clientSecret" }?.kind == .secret)
    }

    // MARK: - Tokens and the account

    @Test func a401RefreshesOnceThenSendsAgain() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(path: Fixtures.accountsPath, status: 401, body: Data())
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(path: Fixtures.accountsPath, body: Fixtures.accounts())
        try await connector(transport).test()
        #expect(transport.requests.map { $0.url?.path } == [
            Fixtures.tokenPath, Fixtures.accountsPath, Fixtures.tokenPath, Fixtures.accountsPath
        ])
        #expect(transport.requests[1].value(forHTTPHeaderField: "Authorization") == "Bearer \(Fixtures.accessToken)")

        let refused = ScriptedTransport()
        for _ in 0 ..< 2 {
            refused.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
            refused.enqueue(path: Fixtures.accountsPath, status: 401, body: Data())
        }
        await #expect(throws: SourceError.unauthorized) { try await connector(refused).test() }
        #expect(refused.requests.count == 4)
    }

    @Test func aRefreshTokenGoogleNoLongerAcceptsSignsOut() async {
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.tokenPath, status: 400, body: Fixtures.errorBody("invalid_grant"))
        await #expect(throws: SourceError.unauthorized) { try await connector(transport).test() }
        #expect(SourceError.unauthorized
            .sentence(for: .adMob) == "Google signed Duostore out of AdMob. Connect it again.")
    }

    @Test func severalAccountsAskForThePublisherID() async throws {
        let other = "pub-9999999999999999"
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(path: Fixtures.accountsPath, body: Fixtures.accounts([Fixtures.publisher, other]))
        await #expect(throws: AdMobConnector.severalAccounts) { try await connector(transport).test() }
        #expect(AdMobConnector.severalAccounts.message.contains("Publisher ID"))

        let chosen = ScriptedTransport()
        chosen.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        chosen.enqueue(path: Fixtures.accountsPath, body: Fixtures.accounts([Fixtures.publisher, other]))
        let account = try await connector(chosen, publisherID: other).readableAccount()
        #expect(account.publisherID == other)

        let unknown = ScriptedTransport()
        unknown.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        unknown.enqueue(path: Fixtures.accountsPath, body: Fixtures.accounts([Fixtures.publisher]))
        await #expect(throws: AdMobConnector.unknownPublisher(other)) {
            try await connector(unknown, publisherID: other).test()
        }

        let none = ScriptedTransport()
        none.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        none.enqueue(path: Fixtures.accountsPath, body: Fixtures.accounts([]))
        await #expect(throws: AdMobConnector.noAccount) { try await connector(none).test() }
    }

    // MARK: - The report

    @Test func reportRowsReadStringAndNumberMicros() throws {
        let rows = [
            Fixtures.row("20261130", Fixtures.iosAdApp, micros: 1_500_000, impressions: 300),
            Fixtures.row("20261130", Fixtures.androidAdApp, micros: 2_250_000, impressions: 400, stringMicros: false)
        ]
        let items = try JSONDecoder().decode([ReportItem].self, from: Fixtures.report(rows))
        let read = try items.compactMap(\.row).map(AdMobClient.dayRow)
        #expect(read.map(\.earningsMicros) == [1_500_000, 2_250_000])
        #expect(read.map(\.impressions) == [300, 400])
        #expect(read.first?.day == UTCDays.calendar.date(from: DateComponents(year: 2026, month: 11, day: 30)))
        let empty = try JSONDecoder().decode(ReportRow.self, from: Fixtures.data([
            "dimensionValues": ["DATE": ["value": "20261130"], "APP": ["value": Fixtures.iosAdApp]]
        ]))
        #expect(try AdMobClient.dayRow(empty).earningsMicros == 0)
        let badDay = try JSONDecoder().decode(ReportRow.self, from: Fixtures.data([
            "dimensionValues": ["DATE": ["value": "2026-11-30"], "APP": ["value": Fixtures.iosAdApp]]
        ]))
        #expect(throws: SourceError.badResponse) { try AdMobClient.dayRow(badDay) }
    }

    @Test func yesterdayIsInTheAccountsTimeZone() {
        // 03:00 UTC on Dec 1 is still Nov 30 in Los Angeles.
        let early = Date(timeIntervalSince1970: 1_796_094_000)
        let day = { (month: Int, day: Int) in
            UTCDays.calendar.date(from: DateComponents(year: 2026, month: month, day: day))
        }
        #expect(AdMobConnector.yesterday(early, in: "America/Los_Angeles") == day(11, 29))
        #expect(AdMobConnector.yesterday(early, in: "Etc/UTC") == day(11, 30))
        #expect(AdMobConnector.yesterday(early, in: "Not/AZone") == day(11, 29))
    }

    private func reportRange(_ request: URLRequest?) throws -> (start: [String: Int], end: [String: Int]) {
        let body = try #require(request?.httpBody)
        let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        let spec = try #require(object["reportSpec"] as? [String: Any])
        #expect(spec["dimensions"] as? [String] == ["DATE", "APP"])
        #expect(spec["metrics"] as? [String] == ["ESTIMATED_EARNINGS", "IMPRESSIONS"])
        let range = try #require(spec["dateRange"] as? [String: [String: Int]])
        return try (#require(range["startDate"]), #require(range["endDate"]))
    }

    /// The day report of the newest sync: the first of its three.
    private func dayReport(_ transport: ScriptedTransport) -> URLRequest? {
        transport.requests.filter { $0.url?.path == Fixtures.reportPath }.suffix(3).first
    }

    @Test func aSyncReadsOnlyTheDaysItHasNot() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(transport, report: [
            Fixtures.row("20261130", Fixtures.iosAdApp, micros: 1_000_000, impressions: 10),
            Fixtures.row("20261001", Fixtures.iosAdApp, micros: 2_000_000, impressions: 20)
        ])
        let connector = try connector(transport)
        let first = try await connector.fetch { _ in }
        let data = try #require(first.adMob)
        #expect(data.currency == "EUR")
        #expect(data.apps.map(\.storeID) == ["6400000201", "com.example.play", nil])
        #expect(data.days.count == 2)
        // The newest 3 days can still change; Nov 27 is final even without a row.
        #expect(first.settledThrough == FirebaseAnalyticsConnector.day("20261127"))
        let range = try reportRange(dayReport(transport))
        // 62 days ending yesterday (Nov 30 in Los Angeles at 02:00 there).
        #expect(range.start == ["year": 2026, "month": 9, "day": 30])
        #expect(range.end == ["year": 2026, "month": 11, "day": 30])

        transport.enqueue(path: Fixtures.accountsPath, body: Fixtures.accounts())
        transport.enqueue(path: Fixtures.appsPath, body: Fixtures.apps())
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report([
            Fixtures.row("20261130", Fixtures.iosAdApp, micros: 1_200_000, impressions: 12)
        ]))
        Fixtures.scriptDetail(transport)
        let second = try await connector.fetch { _ in }
        // Only the newest 3 days are asked again; the late estimate replaces the earlier one.
        let again = try reportRange(dayReport(transport))
        #expect(again.start == ["year": 2026, "month": 11, "day": 28])
        #expect(second.adMob?.days.map(\.earningsMicros).sorted() == [1_200_000, 2_000_000])
        #expect(transport.unscriptedRequests.isEmpty)

        // The kept days survive a launch, and a connection to the same account takes them over.
        let cache = try #require(await connector.cache())
        #expect(cache.adDays?.count == 59)
        let next = try self.connector(ScriptedTransport())
        await next.adopt(connector)
        #expect(await next.cache()?.adDays?.count == 59)
        let otherAccount = try self.connector(ScriptedTransport(), publisherID: Fixtures.publisher)
        await otherAccount.adopt(connector)
        #expect(await otherAccount.cache()?.adDays?.isEmpty == true)
    }
}
