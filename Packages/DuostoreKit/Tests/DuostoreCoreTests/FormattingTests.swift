@testable import DuostoreCore
import Foundation
import Testing

struct FormattingTests {
    private func usd(_ value: Decimal) -> Money {
        Money(amount: value, currencyCode: "USD")
    }

    private func dec(_ text: String) -> Decimal {
        Decimal(string: text) ?? 0
    }

    @Test func trendOfRiseIsUp() { #expect(Format.trend(Delta(current: 112, previous: 100)) == .up) }
    @Test func trendOfFallIsDown() { #expect(Format.trend(Delta(current: 90, previous: 100)) == .down) }
    @Test func trendOfTinyChangeIsFlat() { #expect(Format.trend(Delta(current: 100.04, previous: 100)) == .flat) }
    @Test func trendOfMissingDeltaIsNil() {
        #expect(Format.trend(nil) == nil)
        #expect(Format.trend(Delta(current: 5, previous: 0)) == nil)
    }

    @Test func trendArrows() {
        #expect(Format.trendArrow(.up) == "↗ ")
        #expect(Format.trendArrow(.down) == "↘ ")
        #expect(Format.trendArrow(.flat) == "→ ")
        #expect(Format.trendArrow(nil) == "→ ")
    }

    @Test func trendPhrases() {
        #expect(Format.trendPhrase(Delta(current: 112.4, previous: 100)) == "up 12.4% vs previous period")
        #expect(Format.trendPhrase(Delta(current: 96.9, previous: 100)) == "down 3.1% vs previous period")
        #expect(Format.trendPhrase(Delta(current: 100.01, previous: 100)) == "no change vs previous period")
        #expect(Format.trendPhrase(Delta(current: 5, previous: 0)) == nil)
        #expect(Format.trendPhrase(nil) == nil)
    }

    @Test func moneyFormatting() {
        #expect(Format.money(usd(12480)) == "$12,480")
        #expect(Format.money(usd(dec("9.99"))) == "$9.99")
        #expect(Format.money(usd(-40)) == "−$40")
        #expect(Format.money(usd(100)) == "$100")
        #expect(Format.money(usd(0)) == "$0")
        #expect(Format.money(usd(dec("-0.001"))) == "$0")
        #expect(Format.money(usd(dec("-250.4"))) == "−$250")
        #expect(Format.money(Money(amount: 5, currencyCode: "EUR")) == "€5")
        #expect(Format.money(Money(amount: dec("5.5"), currencyCode: "EUR")) == "€5.50")
    }

    @Test func countFormatting() {
        #expect(Format.average(1.34) == "1.3")
        #expect(Format.average(0) == "0" && Format.average(3) == "3")
        #expect(Format.average(99.96) == "100" && Format.average(1234.5) == "1,235")
        #expect(Format.average(.nan) == "—")
        #expect(Format.count(0) == "0")
        #expect(Format.count(-0.0) == "0")
        #expect(Format.count(1234) == "1,234")
        #expect(Format.count(9999.4) == "9,999")
        #expect(Format.count(9999.5) == "10K")
        #expect(Format.count(10000) == "10K")
        #expect(Format.count(12400) == "12.4K")
        #expect(Format.count(999_949) == "999.9K")
        #expect(Format.count(999_950) == "1M")
        #expect(Format.count(1_200_000) == "1.2M")
        #expect(Format.count(-12400) == "−12.4K")
        #expect(Format.count(.nan) == "—")
        #expect(Format.count(.infinity) == "—")
    }

    @Test func deltaFormatting() {
        #expect(Format.delta(Delta(current: 112.4, previous: 100)) == "+12.4%")
        #expect(Format.delta(Delta(current: 96.9, previous: 100)) == "−3.1%")
        #expect(Format.delta(Delta(current: 5, previous: 5)) == "0%")
        #expect(Format.delta(Delta(current: 112, previous: 100)) == "+12%")
        #expect(Format.delta(Delta(current: 100.01, previous: 100)) == "0%")
        #expect(Format.delta(Delta(current: 5, previous: 0)) == "—")
        #expect(Format.delta(Delta(current: .nan, previous: 3)) == "—")
        #expect(Format.delta(Delta(current: 3, previous: .infinity)) == "—")
        #expect(Format.delta(nil) == "—")
    }

    @Test func deltaFraction() {
        #expect(Delta(current: 5, previous: 0).fraction == nil)
        #expect(Delta(current: 150, previous: 100).fraction == 0.5)
    }

    @Test func ratingFormatting() {
        #expect(Format.rating(4.56) == "4.6")
        #expect(Format.rating(5) == "5.0")
        #expect(Format.rating(.nan) == "—")
    }

    @Test func ageFormatting() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(Format.age(of: now.addingTimeInterval(-30), now: now) == "just now")
        #expect(Format.age(of: now.addingTimeInterval(-120), now: now) == "2 min ago")
        #expect(Format.age(of: now.addingTimeInterval(-3 * 3600), now: now) == "3 h ago")
        #expect(Format.age(of: now.addingTimeInterval(-2 * 86400), now: now) == "2 d ago")
        #expect(Format.age(of: now.addingTimeInterval(500), now: now) == "just now")
    }
}
