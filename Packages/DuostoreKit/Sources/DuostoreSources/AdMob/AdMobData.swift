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

/// One app's estimates on one reporting day for one country, or for one ad unit and format.
public struct AdMobDetailRow: Equatable, Codable, Sendable {
    /// The UTC start of the account's reporting day.
    public let day: Date
    public let appID: String
    /// The two-letter country code or the ad unit id; empty when AdMob gave none.
    public let key: String
    /// The ad format, such as "banner"; nil in the rows per country.
    public let format: String?
    /// Estimated earnings in millionths of the account's currency.
    public let earningsMicros: Int64
    public let impressions: Double
    public let clicks: Double
    public let requests: Double
    /// The requests that got an ad.
    public let matched: Double

    public init(
        day: Date, appID: String, key: String, format: String?, earningsMicros: Int64, impressions: Double,
        clicks: Double, requests: Double, matched: Double
    ) {
        self.day = day
        self.appID = appID
        self.key = key
        self.format = format
        self.earningsMicros = earningsMicros
        self.impressions = impressions
        self.clicks = clicks
        self.requests = requests
        self.matched = matched
    }
}

/// One ad unit of the AdMob account.
public struct AdMobUnit: Equatable, Codable, Sendable {
    /// AdMob's ad unit id, such as "ca-app-pub-1234567890123456/1234567890"; the report's AD_UNIT dimension.
    public let id: String
    public let appID: String
    public let name: String
    public let format: String

    public init(id: String, appID: String, name: String, format: String) {
        self.id = id
        self.appID = appID
        self.name = name
        self.format = format
    }
}

/// The estimates per country and per ad unit, with clicks and requests. All lists are empty unless `state` is
/// `.loaded`.
public struct AdMobDetail: Equatable, Codable, Sendable {
    public var state: ReadState
    public var countries: [AdMobDetailRow]
    public var units: [AdMobDetailRow]
    /// Also empty when only the ad units' names could not be read.
    public var unitNames: [AdMobUnit]

    public init(state: ReadState, countries: [AdMobDetailRow], units: [AdMobDetailRow], unitNames: [AdMobUnit]) {
        self.state = state
        self.countries = countries
        self.units = units
        self.unitNames = unitNames
    }
}

/// What AdMob gave at its last sync: the account's apps, their estimated earnings and impressions per reporting
/// day, and the same per country and per ad unit with clicks and requests. Never the client id, the client
/// secret, a token or anything else from the Keychain item; the AdMob app and ad unit ids it holds do contain
/// the publisher number.
public struct AdMobData: Equatable, Codable, Sendable {
    /// The ISO 4217 code earnings are in.
    public var currency: String
    /// The account's reporting time zone, as AdMob names it (a CLDR id such as "America/Los_Angeles").
    public var timeZone: String
    public var apps: [AdMobApp]
    public var days: [AdMobDayRow]
    /// Nil in data stored before the detail was read.
    public var detail: AdMobDetail?

    public init(
        currency: String, timeZone: String, apps: [AdMobApp], days: [AdMobDayRow], detail: AdMobDetail? = nil
    ) {
        self.currency = currency
        self.timeZone = timeZone
        self.apps = apps
        self.days = days
        self.detail = detail
    }
}
