import Foundation

private let enUS = Locale(identifier: "en_US")

public extension Format {
    /// Whole units when |amount| >= 100 or the amount is a whole number, else two decimals.
    /// Negative values use U+2212 before the symbol.
    static func money(_ money: Money) -> String {
        var absolute = money.amount < 0 ? -money.amount : money.amount
        let digits = absolute >= 100 ? 0 : 2
        var rounded = Decimal()
        NSDecimalRound(&rounded, &absolute, digits, .plain)
        let isWhole = rounded == rounded.rounded0
        let style = Decimal.FormatStyle.Currency(code: money.currencyCode, locale: enUS)
            .precision(.fractionLength(isWhole ? 0 : digits))
        let text = rounded.formatted(style)
        return money.amount < 0 && rounded != 0 ? "\u{2212}" + text : text
    }
}

private extension Decimal {
    var rounded0: Decimal {
        var source = self
        var result = Decimal()
        NSDecimalRound(&result, &source, 0, .plain)
        return result
    }
}
