import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = AdMobFixtures

/// The AdMob connector's second read: the country and the ad unit reports, the ad units' names, and what a
/// refused or cut answer leaves.
struct AdMobDetailTests {
    private let clock = TestClock()
    private static let countryDimensions = ["DATE", "APP", "COUNTRY"]
    private static let unitDimensions = ["DATE", "AD_UNIT", "FORMAT"]
    /// The 62 days ending Nov 30, in ranges of at most 7.
    private static let weeks = [
        "20260930-20261006", "20261007-20261013", "20261014-20261020", "20261021-20261027", "20261028-20261103",
        "20261104-20261110", "20261111-20261117", "20261118-20261124", "20261125-20261130"
    ]

    private func connector(_ transport: ScriptedTransport) throws -> AdMobConnector {
        try AdMobConnector(secret: Fixtures.secret(), transport: transport) { [clock] in clock.now }
    }

    private func day(_ text: String) throws -> Date {
        try #require(FirebaseAnalyticsConnector.day(text))
    }

    private func country(_ day: String, micros: Int = 1_000_000) -> Any {
        Fixtures.detailRow(day, Fixtures.iosAdApp, ["COUNTRY": "DE"], micros: micros)
    }

    /// The day ranges of the reports with `dimensions`, in the order asked for.
    private func ranges(_ transport: ScriptedTransport, _ dimensions: [String]) -> [String] {
        Fixtures.reportSpecs(transport).filter { $0.dimensions == dimensions }.map(\.days)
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

    // MARK: - What is read

    @Test func theDetailComesFromTwoReportsAndTheUnitList() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(
            transport, countries: [country("20261130")],
            units: [Fixtures.detailRow("20261130", Fixtures.iosAdApp,
                                       ["AD_UNIT": Fixtures.bannerUnit, "FORMAT": "banner"], micros: 700_000)]
        )
        let detail = try #require(try await connector(transport).fetch { _ in }.adMob?.detail)

        // A first read asks for a week at a time, oldest first, one report after the other.
        let specs = Fixtures.reportSpecs(transport)
        #expect(specs.map(\.dimensions) == [["DATE", "APP"]]
            + Self.weeks.map { _ in Self.countryDimensions } + Self.weeks.map { _ in Self.unitDimensions })
        #expect(ranges(transport, Self.countryDimensions) == Self.weeks)
        #expect(ranges(transport, Self.unitDimensions) == Self.weeks)
        let metrics = ["ESTIMATED_EARNINGS", "IMPRESSIONS", "CLICKS", "AD_REQUESTS", "MATCHED_REQUESTS"]
        #expect(specs.dropFirst().allSatisfy { $0.metrics == metrics })
        #expect(specs.allSatisfy { $0.maxReportRows == 100_000 })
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
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report(
            [country("20261001"), country("20261002")], footer: ["matchingRowCount": "3"]
        ))
        let data = try #require(try await connector(transport).fetch { _ in }.adMob)
        #expect(data.detail == AdMobDetail(state: .unreadable, countries: [], units: [], unitNames: []))
        #expect(data.days.map(\.earningsMicros) == [2_500_000])
    }

    @Test func aCutLaterRangeKeepsTheEarlierOnesAndTheNextSyncGoesOnThere() async throws {
        let transport = ScriptedTransport()
        scriptDays(transport)
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report([country("20261001", micros: 3_000_000)]))
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report([]))
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report(
            [country("20261014")], footer: ["matchingRowCount": "2"]
        ))
        let connector = try connector(transport)
        let first = try #require(try await connector.fetch { _ in }.adMob?.detail)
        #expect(first == AdMobDetail(state: .unreadable, countries: [], units: [], unitNames: []))
        #expect(ranges(transport, Self.countryDimensions) == Array(Self.weeks.prefix(3)))
        let kept = try #require(await connector.cache()?.adCountryDays)
        #expect(kept.count == 14)
        #expect(try kept.keys.max() == day("20261013"))

        transport.enqueue(path: Fixtures.accountsPath, body: Fixtures.accounts())
        transport.enqueue(path: Fixtures.appsPath, body: Fixtures.apps())
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report([]))
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report([country("20261014")]))
        Fixtures.scriptEmptyRanges(transport, 6 + Fixtures.firstReadRanges)
        transport.enqueue(path: Fixtures.adUnitsPath, body: Fixtures.adUnits())
        let second = try #require(try await connector.fetch { _ in }.adMob?.detail)
        #expect(ranges(transport, Self.countryDimensions).dropFirst(3) == Self.weeks.dropFirst(2))
        #expect(second.state == .loaded)
        #expect(second.countries.map(\.earningsMicros) == [3_000_000, 1_000_000])
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aFooterWithoutACountIsNotACut() async throws {
        let transport = ScriptedTransport()
        scriptDays(transport)
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report([country("20261001")], footer: [:]))
        Fixtures.scriptEmptyRanges(transport, 2 * Fixtures.firstReadRanges - 1)
        transport.enqueue(path: Fixtures.adUnitsPath, body: Fixtures.adUnits())
        let detail = try #require(try await connector(transport).fetch { _ in }.adMob?.detail)
        #expect(detail.state == .loaded && detail.countries.count == 1)
    }

    @Test func aRefusedUnitReportLeavesNoHalfDetailButKeepsTheCountryDays() async throws {
        let transport = ScriptedTransport()
        scriptDays(transport)
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report([country("20261001")]))
        Fixtures.scriptEmptyRanges(transport, Fixtures.firstReadRanges - 1)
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
        Fixtures.scriptEmptyRanges(transport, 2 * Fixtures.firstReadRanges - 1)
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

    @Test func finalDetailDaysAreKeptAndTheLateOnesAskedAgainInOneRequest() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(transport, countries: [
            country("20261126", micros: 2_000_000), country("20261130")
        ])
        let first = try connector(transport)
        _ = try await first.fetch { _ in }
        let cache = try #require(await first.cache())
        #expect(cache.adCountryDays?.count == 59)
        #expect(cache.adUnitDays?.count == 59)

        // A new launch, seeded from the stored file.
        let next = ScriptedTransport()
        scriptDays(next)
        Fixtures.scriptDetail(next, countries: [country("20261130", micros: 1_100_000)], ranges: 1)
        let second = try connector(next)
        let stored = try JSONDecoder().decode(ConnectorCache.self, from: JSONEncoder().encode(cache))
        await second.seed(stored)
        let detail = try #require(try await second.fetch { _ in }.adMob?.detail)
        #expect(detail.countries.map(\.earningsMicros) == [2_000_000, 1_100_000])
        #expect(ranges(next, Self.countryDimensions) == ["20261128-20261130"])
        #expect(ranges(next, Self.unitDimensions) == ["20261128-20261130"])
        #expect(next.unscriptedRequests.isEmpty)
    }

    /// The detail is large, so days no sync reads any more are not stored; the day rows stay as before.
    @Test func detailDaysOlderThanTheWindowAreDropped() async throws {
        let connector = try connector(ScriptedTransport())
        let old = try day("20260920"), first = try day("20260930"), newest = try day("20261127")
        let days: [Date: [AdMobDetailRow]] = [old: [], first: [], newest: []]
        await connector.seed(ConnectorCache(adDays: [old: [], first: []], adCountryDays: days, adUnitDays: days))
        #expect(await connector.adCountryDays.rows(for: old) == nil)
        #expect(await connector.adUnitDays.rows(for: old) == nil)
        let cache = try #require(await connector.cache())
        #expect(cache.adCountryDays.map { Set($0.keys) } == [first, newest])
        #expect(cache.adUnitDays.map { Set($0.keys) } == [first, newest])
        #expect(cache.adDays.map { Set($0.keys) } == [old, first])

        // Ten days later the first day has left the window too.
        clock.advance(minutes: 10 * 24 * 60)
        let later = try #require(await connector.cache())
        #expect(later.adCountryDays.map { Set($0.keys) } == [newest])
        #expect(later.adUnitDays.map { Set($0.keys) } == [newest])
        #expect(later.adDays.map { Set($0.keys) } == [old, first])
    }

    @Test func aCacheStoredBeforeTheDetailStillReads() throws {
        let encoded = try JSONEncoder().encode(ConnectorCache(adDays: [:]))
        let object = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(object["adCountryDays"] == nil && object["adUnitDays"] == nil)
        let old = try JSONDecoder().decode(ConnectorCache.self, from: encoded)
        #expect(old.adDays == [:] && old.adCountryDays == nil && old.adUnitDays == nil)
    }
}
