import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = AdMobFixtures

/// The AdMob connector's second read: the country and the ad unit report, the ad units' names, and what a
/// refused or cut answer leaves.
struct AdMobDetailTests {
    private let clock = TestClock()

    private func connector(_ transport: ScriptedTransport) throws -> AdMobConnector {
        try AdMobConnector(secret: Fixtures.secret(), transport: transport) { [clock] in clock.now }
    }

    private func day(_ text: String) throws -> Date {
        try #require(FirebaseAnalyticsConnector.day(text))
    }

    /// A sync up to and including the day report: one day with 2.5 and 1,000 impressions.
    private func scriptDays(_ transport: ScriptedTransport) {
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(path: Fixtures.accountsPath, body: Fixtures.accounts())
        transport.enqueue(path: Fixtures.appsPath, body: Fixtures.apps())
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report([
            Fixtures.row("20261130", Fixtures.iosAdApp, micros: 2_500_000, impressions: 1000)
        ]))
    }

    /// The `reportSpec` of each network report asked for, in order.
    private func specs(_ transport: ScriptedTransport) throws -> [[String: Any]] {
        try transport.requests.filter { $0.url?.path == Fixtures.reportPath }.map { request in
            let body = try #require(request.httpBody)
            let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
            return try #require(object["reportSpec"] as? [String: Any])
        }
    }

    private func start(_ spec: [String: Any]) -> [String: Int]? {
        (spec["dateRange"] as? [String: [String: Int]])?["startDate"]
    }

    // MARK: - What is read

    @Test func theDetailComesFromTwoReportsAndTheUnitList() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(
            transport,
            countries: [Fixtures.detailRow("20261130", Fixtures.iosAdApp, ["COUNTRY": "DE"])],
            units: [Fixtures.detailRow("20261130", Fixtures.iosAdApp,
                                       ["AD_UNIT": Fixtures.bannerUnit, "FORMAT": "banner"], micros: 700_000)]
        )
        let detail = try #require(try await connector(transport).fetch { _ in }.adMob?.detail)

        let specs = try specs(transport)
        #expect(specs.map { $0["dimensions"] as? [String] }
            == [["DATE", "APP"], ["DATE", "APP", "COUNTRY"], ["DATE", "AD_UNIT", "FORMAT"]])
        let metrics = ["ESTIMATED_EARNINGS", "IMPRESSIONS", "CLICKS", "AD_REQUESTS", "MATCHED_REQUESTS"]
        #expect(specs.dropFirst().allSatisfy { $0["metrics"] as? [String] == metrics })
        #expect(specs.allSatisfy { $0["maxReportRows"] as? Int == 100_000 })
        #expect(specs.allSatisfy { start($0) == ["year": 2026, "month": 9, "day": 30] })
        #expect(transport.requests.last?.url?.path == Fixtures.adUnitsPath)
        #expect(transport.unscriptedRequests.isEmpty)

        #expect(detail.state == .loaded)
        #expect(try detail.countries == [AdMobDetailRow(
            day: day("20261130"), appID: Fixtures.iosAdApp, key: "DE", format: nil, earningsMicros: 1_000_000,
            impressions: 1000, clicks: 20, requests: 1600, matched: 1200
        )])
        #expect(try detail.units == [AdMobDetailRow(
            day: day("20261130"), appID: Fixtures.iosAdApp, key: Fixtures.bannerUnit, format: "banner",
            earningsMicros: 700_000, impressions: 1000, clicks: 20, requests: 1600, matched: 1200
        )])
        #expect(detail.unitNames == [AdMobUnit(
            id: Fixtures.bannerUnit, appID: Fixtures.iosAdApp, name: "Invented banner", format: "BANNER"
        )])
    }

    @Test func aMissingMetricIsNoneAndAMissingCountryIsKept() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(transport, countries: [
            Fixtures.detailRow("20261130", Fixtures.iosAdApp, [:], counts: ["AD_REQUESTS": 5])
        ])
        let row = try #require(try await connector(transport).fetch { _ in }.adMob?.detail?.countries.first)
        #expect(row.key.isEmpty)
        #expect([row.impressions, row.clicks, row.requests, row.matched] == [0, 0, 5, 0])
    }

    // MARK: - What cannot be read

    @Test func aCutReportIsUnreadableAndKeepsTheEarnings() async throws {
        let transport = ScriptedTransport()
        scriptDays(transport)
        let row = Fixtures.detailRow("20261130", Fixtures.iosAdApp, ["COUNTRY": "DE"])
        transport.enqueue(path: Fixtures.reportPath,
                          body: Fixtures.report([row, row], footer: ["matchingRowCount": "3"]))
        let data = try #require(try await connector(transport).fetch { _ in }.adMob)
        #expect(data.detail == AdMobDetail(state: .unreadable, countries: [], units: [], unitNames: []))
        #expect(data.days.map(\.earningsMicros) == [2_500_000])
    }

    @Test func aFooterWithoutACountIsNotACut() async throws {
        let transport = ScriptedTransport()
        scriptDays(transport)
        let row = Fixtures.detailRow("20261130", Fixtures.iosAdApp, ["COUNTRY": "DE"])
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report([row], footer: [:]))
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report([], footer: [:]))
        transport.enqueue(path: Fixtures.adUnitsPath, body: Fixtures.adUnits())
        let detail = try #require(try await connector(transport).fetch { _ in }.adMob?.detail)
        #expect(detail.state == .loaded && detail.countries.count == 1)
    }

    @Test func aRefusedUnitReportLeavesNoHalfDetailButKeepsTheCountryDays() async throws {
        let transport = ScriptedTransport()
        scriptDays(transport)
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report([
            Fixtures.detailRow("20261001", Fixtures.iosAdApp, ["COUNTRY": "DE"])
        ]))
        transport.enqueue(path: Fixtures.reportPath, status: 403, body: Data())
        let connector = try connector(transport)
        let data = try #require(try await connector.fetch { _ in }.adMob)
        #expect(data.detail == AdMobDetail(state: .notAllowed, countries: [], units: [], unitNames: []))
        #expect(data.days.count == 1)
        let cache = try #require(await connector.cache())
        #expect(cache.adCountryDays?.count == 59)
        #expect(cache.adUnitDays?.isEmpty == true)
    }

    @Test func aRateLimitedDetailFailsTheSync() async {
        let transport = ScriptedTransport()
        scriptDays(transport)
        transport.enqueue(path: Fixtures.reportPath, status: 429, body: Data())
        await #expect(throws: SourceError.rateLimited(retryAfter: nil)) {
            try await connector(transport).fetch { _ in }
        }
    }

    @Test func withoutTheUnitNamesTheDetailIsStillLoaded() async throws {
        let transport = ScriptedTransport()
        scriptDays(transport)
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report([]))
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report([
            Fixtures.detailRow("20261130", Fixtures.iosAdApp, ["AD_UNIT": Fixtures.bannerUnit, "FORMAT": "banner"])
        ]))
        transport.enqueue(path: Fixtures.adUnitsPath, status: 403, body: Data())
        let detail = try #require(try await connector(transport).fetch { _ in }.adMob?.detail)
        #expect(detail.state == .loaded)
        #expect(detail.units.count == 1)
        #expect(detail.unitNames.isEmpty)
    }

    // MARK: - The kept days

    @Test func finalDetailDaysAreKeptAndTheLateOnesAskedAgain() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(transport, countries: [
            Fixtures.detailRow("20261130", Fixtures.iosAdApp, ["COUNTRY": "DE"]),
            Fixtures.detailRow("20261001", Fixtures.iosAdApp, ["COUNTRY": "DE"], micros: 2_000_000)
        ])
        let first = try connector(transport)
        _ = try await first.fetch { _ in }
        let cache = try #require(await first.cache())
        #expect(cache.adCountryDays?.count == 59)
        #expect(cache.adUnitDays?.count == 59)

        // A new launch, seeded from the stored file.
        let next = ScriptedTransport()
        Fixtures.scriptSync(next, countries: [
            Fixtures.detailRow("20261130", Fixtures.iosAdApp, ["COUNTRY": "DE"], micros: 1_100_000)
        ])
        let second = try connector(next)
        let stored = try JSONDecoder().decode(ConnectorCache.self, from: JSONEncoder().encode(cache))
        await second.seed(stored)
        let detail = try #require(try await second.fetch { _ in }.adMob?.detail)
        #expect(detail.countries.map(\.earningsMicros) == [2_000_000, 1_100_000])
        #expect(try specs(next).allSatisfy { start($0) == ["year": 2026, "month": 11, "day": 28] })
    }

    @Test func aCacheStoredBeforeTheDetailStillReads() throws {
        let encoded = try JSONEncoder().encode(ConnectorCache(adDays: [:]))
        let object = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(object["adCountryDays"] == nil && object["adUnitDays"] == nil)
        let old = try JSONDecoder().decode(ConnectorCache.self, from: encoded)
        #expect(old.adDays == [:] && old.adCountryDays == nil && old.adUnitDays == nil)
    }
}
