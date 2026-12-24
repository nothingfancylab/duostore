import Foundation

/// Namespace for display formatting. All output uses the fixed `en_US` locale.
public enum Format {}

extension Int {
    var groupedEnUS: String {
        formatted(.number.grouping(.automatic).locale(Locale(identifier: "en_US")))
    }
}

/// Formats a count of tenths (e.g. 124 -> "12.4"), dropping a trailing ".0".
func formatTenths(_ tenths: Int) -> String {
    let whole = (tenths / 10).groupedEnUS
    let fraction = tenths % 10
    return fraction == 0 ? whole : "\(whole).\(fraction)"
}

public extension Format {
    /// Below 10,000 grouped ("1,234"); then "12.4K", "1.2M". Rounds half up; non-finite gives "—".
    static func count(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        let magnitude = min(abs(value).rounded(.toNearestOrAwayFromZero), 1e15)
        let units = Int(magnitude)
        let sign = value < 0 && units != 0 ? "\u{2212}" : ""
        if units < 10000 {
            return sign + units.groupedEnUS
        }
        let thousandsTenths = (units + 50) / 100
        if thousandsTenths < 10000 {
            return sign + formatTenths(thousandsTenths) + "K"
        }
        return sign + formatTenths((units + 50000) / 100_000) + "M"
    }

    /// An average of small counts keeps one decimal ("1.3"; "3" for 3.0); from 100 on it reads as `count`.
    static func average(_ value: Double) -> String {
        let tenths = (value * 10).rounded(.toNearestOrAwayFromZero)
        guard tenths >= 0, tenths < 1000 else { return count(value) }
        return formatTenths(Int(tenths))
    }
}
