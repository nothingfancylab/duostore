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

/// Distinct users and crashes over one range ending on `lastDay`. None of these can be added up, so the figures of
/// the whole property are a row of their own.
public struct AnalyticsWindow: Equatable, Codable, Sendable {
    /// `DateRangePreset.argumentName`.
    public let range: String
    public let lastDay: Date
    /// Nil for Google's own figures of the whole property.
    public let streamID: String?
    /// 0 when nobody was active; nil when Google withheld it, as it does for very small groups. So for the others.
    public let users: Double?
    /// The distinct users of the 7 and the 28 days ending on `lastDay`, whatever the range.
    public let users7Day: Double?
    public let users28Day: Double?
    public let crashAffected: Double?
    /// The share of users without a crash (0.98 is 98%); nil when Google gave no number, as without users.
    public let crashFree: Double?
}

/// What one stream's app logged to Firebase as revenue on one day, in `FirebaseDetail.currency`.
public struct AnalyticsRevenueRow: Equatable, Codable, Sendable {
    public let day: Date
    public let streamID: String
    public let total: Double
    public let purchases: Double
    public let ads: Double
}

/// One event of one stream over one range ending on `lastDay`.
public struct AnalyticsEventRow: Equatable, Codable, Sendable {
    /// `DateRangePreset.argumentName`.
    public let range: String
    public let lastDay: Date
    public let streamID: String
    public let name: String
    public let count: Double
    /// Distinct users, so never added up across streams.
    public let users: Double
}

/// How many of the users whose first session was on `firstDay`...`lastDay` were active 1 and 7 days after it.
public struct AnalyticsRetention: Equatable, Codable, Sendable {
    /// Nil for Google's own figures of the whole property.
    public let streamID: String?
    public let newUsers: Double
    /// Nil when Google withheld the day, as it does for very small groups; 0 when nobody came back.
    public let day1: Double?
    public let day7: Double?
    public let firstDay: Date
    public let lastDay: Date
}

/// The second read of Firebase Analytics. Each section has its own state and is empty unless it was loaded.
public struct FirebaseDetail: Equatable, Codable, Sendable {
    /// The last day the windows and the events were asked for, so a range without rows still reads as read.
    public var lastDay: Date
    public var windows: [AnalyticsWindow] = []
    public var windowsState = ReadState.loaded
    public var revenue: [AnalyticsRevenueRow] = []
    public var revenueState = ReadState.loaded
    /// The currency of `revenue`; nil when it was not read.
    public var currency: String?
    public var events: [AnalyticsEventRow] = []
    public var eventsState = ReadState.loaded
    public var retention: [AnalyticsRetention] = []
    public var retentionState = ReadState.loaded
}

/// What Firebase Analytics gave at its last sync: the Google Analytics property's users per stream and day,
/// per app version over the last `FirebaseAnalyticsConnector.adoptionDays` days, and the detail. Never the
/// property id or anything else from the Keychain item.
public struct FirebaseAnalyticsData: Equatable, Codable, Sendable {
    /// The property's data streams; nil when the Admin API could not be read, so no stream is matched to an app.
    public var streams: [AnalyticsStream]?
    public var days: [AnalyticsUsersRow]
    public var versions: [AnalyticsVersionRow]
    /// Nil in data stored before Duostore read it.
    public var detail: FirebaseDetail?

    public init(
        streams: [AnalyticsStream]?, days: [AnalyticsUsersRow], versions: [AnalyticsVersionRow],
        detail: FirebaseDetail? = nil
    ) {
        self.streams = streams
        self.days = days
        self.versions = versions
        self.detail = detail
    }
}
