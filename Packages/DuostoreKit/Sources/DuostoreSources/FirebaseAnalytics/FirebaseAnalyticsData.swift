import DuostoreCore
import Foundation

/// One data stream of the Google Analytics property, from the Admin API.
public struct AnalyticsStream: Equatable, Codable, Sendable {
    /// The numeric stream id, as the Data API's `streamId` dimension gives it.
    public let id: String
    public let name: String
    /// "iOS", "Android" or "web", as the Data API's `platform` dimension names them.
    public let platform: String
    /// The iOS bundle ID or the Android package name the stream measures; nil for a web stream.
    public let appID: String?

    public init(id: String, name: String, platform: String, appID: String?) {
        self.id = id
        self.name = name
        self.platform = platform
        self.appID = appID
    }
}

/// One stream's figures on one reporting day of the property.
public struct AnalyticsUsersRow: Equatable, Codable, Sendable {
    /// The UTC start of the property's reporting day.
    public let day: Date
    public let streamID: String
    public let platform: String
    public let activeUsers: Double
    public let newUsers: Double
    public let sessions: Double

    public init(
        day: Date, streamID: String, platform: String, activeUsers: Double, newUsers: Double, sessions: Double
    ) {
        self.day = day
        self.streamID = streamID
        self.platform = platform
        self.activeUsers = activeUsers
        self.newUsers = newUsers
        self.sessions = sessions
    }
}

/// The distinct active users of one stream on one app version over the adoption window.
public struct AnalyticsVersionRow: Equatable, Codable, Sendable {
    public let streamID: String
    public let version: String
    public let activeUsers: Double

    public init(streamID: String, version: String, activeUsers: Double) {
        self.streamID = streamID
        self.version = version
        self.activeUsers = activeUsers
    }
}

/// What Firebase Analytics gave at its last sync: the Google Analytics property's users per stream and day,
/// and per app version over the last `FirebaseAnalyticsConnector.adoptionDays` days. Never the property id or
/// anything else from the Keychain item.
public struct FirebaseAnalyticsData: Equatable, Codable, Sendable {
    /// The property's data streams; nil when the Admin API could not be read, so no stream is matched to an app.
    public var streams: [AnalyticsStream]?
    public var days: [AnalyticsUsersRow]
    public var versions: [AnalyticsVersionRow]

    public init(streams: [AnalyticsStream]?, days: [AnalyticsUsersRow], versions: [AnalyticsVersionRow]) {
        self.streams = streams
        self.days = days
        self.versions = versions
    }
}
