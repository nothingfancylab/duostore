import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// Reading the reference rates file and converting with it.
struct CurrencyRatesTests {
    private static func money(_ amount: Decimal, _ code: String) -> Money {
        Money(amount: amount, currencyCode: code)
    }

    private func parsed() throws -> CurrencyRates {
        try ECBRatesParser.parse(RatesFixtures.file())
    }

    @Test func aGoodFileHasItsDateAndRates() throws {
        let rates = try parsed()
        #expect(rates.date == UTCDays.calendar.date(from: DateComponents(year: 2026, month: 12, day: 1)))
        #expect(rates.rates == ["USD": Decimal(string: "1.25"), "JPY": 160, "GBP": Decimal(string: "0.8"), "TRY": 40])
        #expect(rates.rates["EUR"] == nil)
        #expect(rates.dateText == "Dec 1, 2026")
    }

    @Test func aFileWithoutADateIsRefused() {
        #expect(throws: SourceError.badResponse) { try ECBRatesParser.parse(RatesFixtures.file(time: nil)) }
        #expect(throws: SourceError.badResponse) { try ECBRatesParser.parse(RatesFixtures.file(time: "2026-13-01")) }
    }

    @Test(arguments: ["0", "-1.2", "1.08x", "abc", "", "1..2", "1,25"])
    func aBadRateIsRefused(rate: String) {
        #expect(throws: SourceError.badResponse) {
            try ECBRatesParser.parse(RatesFixtures.file(rates: [("USD", "1.25"), ("GBP", rate)]))
        }
    }

    @Test func aFileWithoutRatesOrNotXMLIsRefused() {
        #expect(throws: SourceError.badResponse) { try ECBRatesParser.parse(RatesFixtures.file(rates: [])) }
        #expect(throws: SourceError.badResponse) { try ECBRatesParser.parse(Data("{\"rates\": {}}".utf8)) }
        #expect(throws: SourceError.badResponse) { try ECBRatesParser.parse(Data()) }
    }

    @Test func aBadCurrencyCodeIsRefused() {
        #expect(throws: SourceError.badResponse) {
            try ECBRatesParser.parse(RatesFixtures.file(rates: [("usd", "1.25")]))
        }
    }

    @Test func conversionsGoThroughTheEuroExactly() throws {
        let rates = try parsed()
        #expect(rates.convert(Self.money(10, "USD"), to: "EUR") == Self.money(8, "EUR"))
        #expect(rates.convert(Self.money(8, "EUR"), to: "USD") == Self.money(10, "USD"))
        #expect(rates.convert(Self.money(10, "USD"), to: "GBP") == Self.money(Decimal(string: "6.4") ?? 0, "GBP"))
        #expect(rates.convert(Self.money(100, "TRY"), to: "USD") == Self.money(Decimal(string: "3.125") ?? 0, "USD"))
        #expect(rates.convert(Self.money(-5, "GBP"), to: "JPY") == Self.money(-1000, "JPY"))
    }

    @Test func theSameCurrencyComesBackUnchanged() throws {
        let rates = try parsed()
        let amount = Self.money(Decimal(string: "12.345") ?? 0, "USD")
        #expect(rates.convert(amount, to: "USD") == amount)
        // Even one the rates do not list.
        #expect(rates.convert(Self.money(3, "RUB"), to: "RUB") == Self.money(3, "RUB"))
        #expect(rates.convert(Self.money(3, "EUR"), to: "EUR") == Self.money(3, "EUR"))
    }

    @Test func anUnknownCurrencyIsNotConverted() throws {
        let rates = try parsed()
        #expect(rates.convert(Self.money(10, "RUB"), to: "USD") == nil)
        #expect(rates.convert(Self.money(10, "USD"), to: "RUB") == nil)
        #expect(rates.lists("EUR"))
        #expect(!rates.lists("RUB"))
    }
}
