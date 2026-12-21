import DuostoreCore
import Foundation

/// Firebase Analytics' users per data stream, for get_overview and get_app_metrics.
extension Encode {
    /// Null until Firebase Analytics has synced.
    static func usage(_ overview: UsageOverview?) -> JSONValue {
        guard let overview else { return .null }
        return [
            "source": .string(overview.source.rawValue),
            "scope": "stream",
            "streamsMatched": .bool(overview.streamsMatched),
            "streams": .array(overview.streams.map(stream))
        ]
    }

    /// One stream: daily active users (never added up across days), and new users and sessions over the range.
    static func stream(_ usage: StreamUsage) -> JSONValue {
        [
            "streamId": .string(usage.streamID),
            "name": .string(usage.name),
            "platform": .string(usage.platform),
            "appId": .optional(usage.app?.rawValue),
            "activeUsersDaily": days(usage.activeUsers),
            "activeUsersAverage": usage.averageActiveUsers.map(oneDecimal) ?? .null,
            "newUsers": number(usage.newUsers),
            "sessions": number(usage.sessions)
        ]
    }

    /// An average rounded to one decimal, such as 26.7.
    static func oneDecimal(_ value: Double) -> JSONValue {
        number((value * 10).rounded() / 10)
    }
}
