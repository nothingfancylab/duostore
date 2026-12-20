import Foundation

/// The direction of a change, as its shown text reads it.
public enum Trend: Equatable, Sendable {
    // swiftlint:disable:next identifier_name
    case up, down, flat
}

public extension Format {
    /// nil when the change is undefined; flat when `delta(_:)` shows "0%"; otherwise up or down by sign.
    static func trend(_ delta: Delta?) -> Trend? {
        guard let fraction = delta?.fraction else { return nil }
        if Format.delta(delta) == "0%" { return .flat }
        return fraction > 0 ? .up : .down
    }

    /// The arrow shown before a change: "↗ " up, "↘ " down, "→ " flat or undefined.
    static func trendArrow(_ trend: Trend?) -> String {
        switch trend {
        case .up: "↗ "
        case .down: "↘ "
        case .flat, nil: "→ "
        }
    }

    /// How a change is spoken: "up 12.4% vs previous period", "down 3.1% vs previous period" or
    /// "no change vs previous period"; nil when the change is undefined.
    static func trendPhrase(_ delta: Delta?) -> String? {
        guard let trend = trend(delta) else { return nil }
        let magnitude = Format.delta(delta).trimmingCharacters(in: CharacterSet(charactersIn: "+\u{2212}"))
        switch trend {
        case .up: return "up \(magnitude) vs previous period"
        case .down: return "down \(magnitude) vs previous period"
        case .flat: return "no change vs previous period"
        }
    }

    /// "+12.4%", "−3.1%" (U+2212), "0%"; nil or undefined gives "—".
    static func delta(_ delta: Delta?) -> String {
        guard let fraction = delta?.fraction else { return "—" }
        let tenths = Int(min((abs(fraction) * 1000).rounded(.toNearestOrAwayFromZero), 1e15))
        if tenths == 0 {
            return "0%"
        }
        return (fraction < 0 ? "\u{2212}" : "+") + formatTenths(tenths) + "%"
    }

    /// One decimal, e.g. "4.6"; non-finite gives "—".
    static func rating(_ rating: Double) -> String {
        guard rating.isFinite else { return "—" }
        let tenths = Int(min((abs(rating) * 10).rounded(.toNearestOrAwayFromZero), 1e15))
        let text = "\(tenths / 10).\(tenths % 10)"
        return rating < 0 && tenths != 0 ? "\u{2212}" + text : text
    }
}
