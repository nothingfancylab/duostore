import DuostoreCore
import Foundation

/// One day's reference rates against the euro: units of each currency per 1 EUR.
public struct CurrencyRates: Equatable, Codable, Sendable {
    public static let base = "EUR"
    /// The currencies the European Central Bank publishes, besides the euro. The dropdown and the default
    /// use this list, so they work before any rates are fetched.
    public static let publishedCodes = [
        "AUD", "BRL", "CAD", "CHF", "CNY", "CZK", "DKK", "GBP", "HKD", "HUF", "IDR", "ILS", "INR", "ISK", "JPY",
        "KRW", "MXN", "MYR", "NOK", "NZD", "PHP", "PLN", "RON", "SEK", "SGD", "THB", "TRY", "USD", "ZAR"
    ]

    /// The UTC start of the day the rates are for.
    public let date: Date
    /// Per 1 EUR; the euro itself is not an entry.
    public let rates: [String: Decimal]

    public init(date: Date, rates: [String: Decimal]) {
        self.date = date
        self.rates = rates
    }

    /// `money` in `code`; nil when either currency is not listed. The same currency comes back unchanged.
    public func convert(_ money: Money, to code: String) -> Money? {
        guard money.currencyCode != code else { return money }
        guard let from = rate(money.currencyCode), let target = rate(code) else { return nil }
        // Multiplying first keeps the most digits.
        return Money(amount: money.amount * target / from, currencyCode: code)
    }

    /// True when amounts in `code` can be converted.
    public func lists(_ code: String) -> Bool {
        rate(code) != nil
    }

    private func rate(_ code: String) -> Decimal? {
        code == Self.base ? 1 : rates[code]
    }

    /// "Dec 4, 2026".
    public var dateText: String {
        Self.dayText(date)
    }

    /// A UTC day as "Dec 4, 2026".
    public static func dayText(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        style.locale = Locale(identifier: "en_US")
        style.timeZone = .gmt
        style.calendar = UTCDays.calendar
        return date.formatted(style)
    }
}
