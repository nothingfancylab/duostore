import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// The display currency: its list, its default, where it is kept, and how a change reaches the numbers.
struct DisplayCurrencyTests {
    @Test func theListIsTheEuroAndThePublishedCurrenciesByCode() {
        #expect(DisplayCurrency.codes.count == 30)
        #expect(DisplayCurrency.codes == DisplayCurrency.codes.sorted())
        #expect(DisplayCurrency.codes.contains("EUR"))
        #expect(!DisplayCurrency.codes.contains("RUB"))
        let usd = DisplayCurrency.options.first { $0.code == "USD" }
        #expect(usd?.label == "USD \u{2014} US Dollar")
        #expect(DisplayCurrency.options.first { $0.code == "TRY" }?.label == "TRY \u{2014} Turkish Lira")
    }

    @Test func theFootnoteNamesTheRatesDay() {
        let day = UTCDays.calendar.date(from: DateComponents(year: 2026, month: 12, day: 4))
        #expect(DisplayCurrency.footnote(ratesDate: day)
            == "Converted with the European Central Bank’s reference rates of Dec 4, 2026. For information only.")
        #expect(DisplayCurrency.footnote(ratesDate: nil).hasSuffix("For information only."))
    }

    @Test(arguments: [("en_GB", "GBP"), ("de_DE", "EUR"), ("tr_TR", "TRY"), ("ru_RU", "USD"), ("en_US", "USD")])
    func theDefaultIsTheRegionsCurrencyWhenListed(identifier: String, code: String) {
        #expect(DisplayCurrency.defaultCode(for: Locale(identifier: identifier)) == code)
    }

    @Test func theChoiceIsKeptInPreferences() throws {
        let suite = "DisplayCurrencyTests.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = UserDefaultsDisplayCurrencyStore(suiteName: suite, locale: Locale(identifier: "ja_JP"))
        #expect(store.load() == "JPY")
        store.save("GBP")
        #expect(UserDefaultsDisplayCurrencyStore(suiteName: suite).load() == "GBP")
        // A code outside the list is not saved.
        store.save("RUB")
        #expect(store.load() == "GBP")
        // A value that is no longer in the list reads as the default.
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.set("XXX", forKey: UserDefaultsDisplayCurrencyStore.key)
        #expect(store.load() == "JPY")
    }

    @Test func aChangeIsSavedAndReloadsTheScreens() async {
        let currencies = InMemoryDisplayCurrencyStore("USD")
        let sync = SourceSync(
            secrets: InMemorySecretStore(), transport: ScriptedTransport(), now: { Date(timeIntervalSince1970: 0) },
            displayCurrencies: currencies
        )
        #expect(await sync.displayCurrency() == "USD")
        var updates = await sync.updates().makeAsyncIterator()
        await sync.setDisplayCurrency("GBP")
        #expect(await updates.next() != nil)
        #expect(currencies.load() == "GBP")
        #expect(await sync.displayCurrency() == "GBP")
        #expect(await sync.store.displayCurrency == "GBP")
        await sync.setDisplayCurrency("RUB")
        #expect(await sync.displayCurrency() == "GBP")
    }

    @Test func ratesAreAskedForOnlyWhileAStoreIsConnected() async throws {
        let clock = TestClock()
        let secrets = InMemorySecretStore()
        let transport = ScriptedTransport()
        let rates = ExchangeRates(transport: transport, now: { [clock] in clock.now })
        let make = {
            SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now }, exchangeRates: rates)
        }
        let idle = make()
        await idle.start()
        await idle.stop()
        #expect(transport.requests.isEmpty)
        #expect(await idle.ratesDate() == nil)

        try secrets.save(SyncTestSupport.secret(), account: SyncTestSupport.account)
        SyncTestSupport.scriptSync(transport, SyncTestSupport.apps(1))
        transport.enqueue(path: RatesFixtures.path, body: RatesFixtures.file())
        let connected = make()
        await connected.start()
        await connected.stop()
        #expect(SyncTestSupport.count(transport, path: RatesFixtures.path) == 1)
        let ratesRequest = try #require(transport.requests.first { $0.url?.path == RatesFixtures.path })
        #expect(ratesRequest.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(await connected.ratesDate() == UTCDays.calendar.date(from: DateComponents(
            year: 2026,
            month: 12,
            day: 1
        )))
        #expect(transport.unscriptedRequests.isEmpty)
    }
}
