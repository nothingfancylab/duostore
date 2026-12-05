import Foundation

/// The users of one data stream of an analytics source (Firebase Analytics) over a range of days.
public struct StreamUsage: Equatable, Sendable {
    public let streamID: String
    /// The stream's name; empty when the source did not give stream details.
    public let name: String
    /// As the source names it: "iOS", "Android" or "web".
    public let platform: String
    /// The connected app the stream measures, matched by bundle ID or package name; nil for none.
    public let app: AppID?
    /// Distinct active users of each day. Days are not added up: a person active on two days counts on both.
    public let activeUsers: [DayValue]
    /// Users who opened the app for the first time in the range.
    public let newUsers: Double
    public let sessions: Double

    public init(
        streamID: String, name: String, platform: String, app: AppID?, activeUsers: [DayValue], newUsers: Double,
        sessions: Double
    ) {
        self.streamID = streamID
        self.name = name
        self.platform = platform
        self.app = app
        self.activeUsers = activeUsers
        self.newUsers = newUsers
        self.sessions = sessions
    }

    /// The mean of the daily active users; nil without days.
    public var averageActiveUsers: Double? {
        activeUsers.isEmpty ? nil : activeUsers.map(\.value).reduce(0, +) / Double(activeUsers.count)
    }
}

/// What an analytics source gave for the date range, per data stream.
public struct UsageOverview: Equatable, Sendable {
    public let source: SourceKind
    /// False when the source could not say which app each stream measures: no stream is matched to an app.
    public let streamsMatched: Bool
    public let streams: [StreamUsage]

    public init(source: SourceKind, streamsMatched: Bool, streams: [StreamUsage]) {
        self.source = source
        self.streamsMatched = streamsMatched
        self.streams = streams
    }
}
