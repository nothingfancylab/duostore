import Foundation

/// An ad source's estimated earnings and impressions over a range of days. Earnings are estimates: the ad
/// network can still change them for a few days, and they are never added into net revenue.
public struct AdRevenue: Equatable, Sendable {
    /// In the display currency; waiting while it cannot be converted yet.
    public let earnings: Availability<Money>
    public let impressions: Double

    public init(earnings: Availability<Money>, impressions: Double) {
        self.earnings = earnings
        self.impressions = impressions
    }

    /// "+ $1,234 estimated by AdMob, 56,789 impressions (Last 7 days); beside net revenue, not in it".
    public func estimateText(range: String) -> String {
        let impressions = "\(Format.count(impressions)) impressions (\(range))"
        switch earnings {
        case let .value(money):
            return "+ \(Format.money(money)) estimated by AdMob, \(impressions); beside net revenue, not in it"
        case let .waiting(note):
            return "\(note); \(impressions)"
        default:
            return "AdMob’s currency is not in the exchange rates; \(impressions)"
        }
    }
}

/// One app of the ad account and what it earned.
public struct AdAppRevenue: Equatable, Sendable {
    /// The ad network's own app id, such as "ca-app-pub-1234567890123456~1234567890".
    public let adAppID: String
    public let name: String
    /// "IOS" or "ANDROID", as the ad network names it.
    public let platform: String
    /// The connected app it is matched to by App Store id or package name; nil for none.
    public let app: AppID?
    public let revenue: AdRevenue

    public init(adAppID: String, name: String, platform: String, app: AppID?, revenue: AdRevenue) {
        self.adAppID = adAppID
        self.name = name
        self.platform = platform
        self.app = app
        self.revenue = revenue
    }
}

/// What an ad source (AdMob) gave for the date range and store filter.
public struct AdRevenueOverview: Equatable, Sendable {
    public let source: SourceKind
    /// Every shown app together, matched or not.
    public let total: AdRevenue
    public let apps: [AdAppRevenue]
    /// The first and last day of the range, in the ad account's reporting time zone.
    public let firstDay: Date?
    public let lastDay: Date?

    public init(source: SourceKind, total: AdRevenue, apps: [AdAppRevenue], firstDay: Date?, lastDay: Date?) {
        self.source = source
        self.total = total
        self.apps = apps
        self.firstDay = firstDay
        self.lastDay = lastDay
    }

    /// Shown apps no connected app is matched to: they count only for the whole account.
    public var unmatchedCount: Int {
        apps.count { $0.app == nil }
    }
}
