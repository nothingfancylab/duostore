import DuostoreCore
import Foundation

/// One app of the AdMob account.
public struct AdMobApp: Equatable, Codable, Sendable {
    /// AdMob's app id, such as "ca-app-pub-1234567890123456~1234567890"; the report's APP dimension.
    public let appID: String
    public let name: String
    /// "IOS" or "ANDROID".
    public let platform: String
    /// The App Store id (iOS) or the package name (Android) of a store-linked app; nil for a manual one.
    public let storeID: String?

    public init(appID: String, name: String, platform: String, storeID: String?) {
        self.appID = appID
        self.name = name
        self.platform = platform
        self.storeID = storeID
    }
}

/// One AdMob app's estimates on one reporting day of the account.
public struct AdMobDayRow: Equatable, Codable, Sendable {
    /// The UTC start of the account's reporting day.
    public let day: Date
    public let appID: String
    /// Estimated earnings in millionths of the account's currency.
    public let earningsMicros: Int64
    public let impressions: Double

    public init(day: Date, appID: String, earningsMicros: Int64, impressions: Double) {
        self.day = day
        self.appID = appID
        self.earningsMicros = earningsMicros
        self.impressions = impressions
    }
}

/// What AdMob gave at its last sync: the account's apps and their estimated earnings and impressions per
/// reporting day. Never the client id, the client secret, a token or anything else from the Keychain item; the
/// AdMob app ids it holds do contain the publisher number.
public struct AdMobData: Equatable, Codable, Sendable {
    /// The ISO 4217 code earnings are in.
    public var currency: String
    /// The account's reporting time zone, as AdMob names it (a CLDR id such as "America/Los_Angeles").
    public var timeZone: String
    public var apps: [AdMobApp]
    public var days: [AdMobDayRow]

    public init(currency: String, timeZone: String, apps: [AdMobApp], days: [AdMobDayRow]) {
        self.currency = currency
        self.timeZone = timeZone
        self.apps = apps
        self.days = days
    }
}
