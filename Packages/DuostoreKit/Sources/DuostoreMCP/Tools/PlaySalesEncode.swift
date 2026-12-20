import DuostoreCore
import Foundation

/// Google Play's earnings and estimated sales, for get_overview. Read-only figures.
extension Encode {
    /// Null without a reports address or when the store filter hides Google Play.
    static func playSales(_ overview: PlaySalesOverview?) -> JSONValue {
        guard let overview else { return .null }
        return [
            "source": .string(SourceKind.googlePlay.rawValue),
            "state": .string(overview.state.rawValue),
            "earningsThrough": overview.earningsThrough.map(day) ?? .null,
            "earnings": availability(overview.earnings, money),
            "estimate": availability(overview.estimate, money)
        ]
    }
}
