import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// Fetching the reference rates: a plain request, at most every 12 hours, the last good rates kept.
struct ExchangeRatesTests {
    private let clock = TestClock()

    private func make(_ transport: ScriptedTransport) -> ExchangeRates {
        ExchangeRates(transport: transport, now: { [clock] in clock.now })
    }

    @Test func theRequestIsAPlainGetWithNothingAboutTheAccount() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: RatesFixtures.path, body: RatesFixtures.file())
        let rates = await make(transport).current()
        #expect(rates?.rates["USD"] == Decimal(string: "1.25"))
        let request = try #require(transport.requests.first)
        #expect(request.url?.absoluteString == "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml")
        #expect(request.httpMethod == "GET")
        #expect(request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.allHTTPHeaderFields == ["Accept": "application/xml"])
    }

    @Test func ratesAreFetchedAtMostEveryTwelveHours() async {
        let transport = ScriptedTransport()
        transport.enqueue(path: RatesFixtures.path, body: RatesFixtures.file())
        transport.enqueue(path: RatesFixtures.path, body: RatesFixtures.file(time: "2026-12-02"))
        let fetcher = make(transport)
        let first = await fetcher.current()
        clock.advance(minutes: 11 * 60 + 59)
        #expect(await fetcher.current() == first)
        #expect(transport.requests.count == 1)
        clock.advance(minutes: 1)
        let next = await fetcher.current()
        #expect(transport.requests.count == 2)
        #expect(next?.dateText == "Dec 2, 2026")
    }

    @Test func aFailedFetchKeepsTheLastGoodRatesAndTriesAgainNextTime() async {
        let transport = ScriptedTransport()
        transport.enqueue(path: RatesFixtures.path, body: RatesFixtures.file())
        transport.enqueue(path: RatesFixtures.path, status: 503, body: Data())
        transport.enqueue(path: RatesFixtures.path, body: Data("not rates".utf8))
        let fetcher = make(transport)
        let good = await fetcher.current()
        #expect(good != nil)
        clock.advance(minutes: 12 * 60)
        #expect(await fetcher.current() == good)
        #expect(await fetcher.current() == good)
        #expect(transport.requests.count == 3)
    }

    @Test func noRatesUntilAFetchSucceeds() async {
        let transport = ScriptedTransport()
        transport.enqueue(path: RatesFixtures.path, status: 500, body: Data())
        #expect(await make(transport).current() == nil)
    }
}
