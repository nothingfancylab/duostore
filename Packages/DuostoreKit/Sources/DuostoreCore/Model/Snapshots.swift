import Foundation

/// One row of "Needs your attention". `action` is "Read", "Open", "Reply", "Look", "Fix" or "Add".
public struct AttentionItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let level: StatusLevel
    public let title: String
    public let detail: String
    public let action: String
    public let target: Route
    /// The connected source whose edit form the action opens, on top of `target`; nil for none.
    public let editsSource: SourceKind?

    public init(
        id: String, level: StatusLevel, title: String, detail: String, action: String, target: Route,
        editsSource: SourceKind? = nil
    ) {
        self.id = id
        self.level = level
        self.title = title
        self.detail = detail
        self.action = action
        self.target = target
        self.editsSource = editsSource
    }
}

/// One row of the "Product pulse" table.
public struct PulseRow: Identifiable, Equatable, Sendable {
    public var id: AppID {
        app.id
    }

    public let app: AppSummary
    public let netRevenue: Availability<Money>
    public let downloads: Availability<Double>
    public let rating: Double?
    public let toReply: Int
    /// Net revenue per day over the range.
    public let trend: [DayValue]

    public init(
        app: AppSummary,
        netRevenue: Availability<Money>,
        downloads: Availability<Double>,
        rating: Double?,
        toReply: Int,
        trend: [DayValue]
    ) {
        self.app = app
        self.netRevenue = netRevenue
        self.downloads = downloads
        self.rating = rating
        self.toReply = toReply
        self.trend = trend
    }
}

/// One source's progress during the first sync.
public struct FirstSyncRow: Equatable, Sendable {
    public let source: SourceKind
    /// 0...1
    public let fraction: Double
    public let note: String

    public init(source: SourceKind, fraction: Double, note: String) {
        self.source = source
        self.fraction = fraction
        self.note = note
    }
}

public struct FirstSyncProgress: Equatable, Sendable {
    public let percent: Int
    public let rows: [FirstSyncRow]

    public init(percent: Int, rows: [FirstSyncRow]) {
        self.percent = percent
        self.rows = rows
    }
}

public struct OverviewSnapshot: Equatable, Sendable {
    /// "Net revenue", "Active subscribers", "Downloads", "Average rating", in that order.
    public let kpis: [KPI]
    public let attention: [AttentionItem]
    public let pulse: [PulseRow]
    public let waitingReviews: [Review]
    /// Non-nil while a first sync is running.
    public let firstSync: FirstSyncProgress?
    /// The subscription source's figures, for MCP; nil while none has synced (and for sample data).
    public let subscriptions: SubscriptionOverview?
    /// The analytics source's users per data stream over the range, for MCP; nil while none has synced.
    public let usage: UsageOverview?
    /// The ad source's estimated earnings over the range, for MCP; nil while none has synced.
    public let ads: AdRevenueOverview?
    /// Google Play's money from its report files over the range, for MCP; nil without a reports address or
    /// when the store filter hides Google Play.
    public let googlePlaySales: PlaySalesOverview?

    public init(
        kpis: [KPI],
        attention: [AttentionItem],
        pulse: [PulseRow],
        waitingReviews: [Review],
        firstSync: FirstSyncProgress?,
        subscriptions: SubscriptionOverview? = nil,
        usage: UsageOverview? = nil,
        ads: AdRevenueOverview? = nil,
        googlePlaySales: PlaySalesOverview? = nil
    ) {
        self.ads = ads
        self.googlePlaySales = googlePlaySales
        self.usage = usage
        self.kpis = kpis
        self.attention = attention
        self.pulse = pulse
        self.waitingReviews = waitingReviews
        self.firstSync = firstSync
        self.subscriptions = subscriptions
    }
}

/// Google Play's earnings and estimated sales over a range, as net revenue counts them.
public struct PlaySalesOverview: Equatable, Sendable {
    public enum State: String, Sendable {
        case loaded, notAllowed, unreadable
    }

    public let state: State
    /// The last day Google's monthly earnings reports cover; nil before the first one.
    public let earningsThrough: Date?
    /// Exact earnings (after Google's fee, taxes it withholds and refunds) of the range's days up to
    /// `earningsThrough`, in the display currency.
    public let earnings: Availability<Money>
    /// Item prices before tax and Google's fee of orders charged on the range's days after `earningsThrough`.
    public let estimate: Availability<Money>

    public init(state: State, earningsThrough: Date?, earnings: Availability<Money>, estimate: Availability<Money>) {
        self.state = state
        self.earningsThrough = earningsThrough
        self.earnings = earnings
        self.estimate = estimate
    }
}

public struct FunnelStep: Equatable, Sendable {
    public let title: String
    public let value: Availability<Double>
    /// Fraction of the previous step (0...1); nil for the first step or when the previous step is zero or missing.
    public let ofPrevious: Double?

    public init(title: String, value: Availability<Double>, ofPrevious: Double?) {
        self.title = title
        self.value = value
        self.ofPrevious = ofPrevious
    }
}

/// One metric of "Release health", for the current and the previous version.
public struct HealthRow: Equatable, Sendable {
    public let title: String
    public let current: Availability<String>
    public let previous: Availability<String>

    public init(title: String, current: Availability<String>, previous: Availability<String>) {
        self.title = title
        self.current = current
        self.previous = previous
    }
}

public struct ReleaseHealth: Equatable, Sendable {
    /// Current version, e.g. "2.4".
    public let current: String?
    /// Previous version, e.g. "2.3".
    public let previous: String?
    public let rows: [HealthRow]

    public init(current: String?, previous: String?, rows: [HealthRow]) {
        self.current = current
        self.previous = previous
        self.rows = rows
    }
}

public struct TrafficRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let source: String
    public let downloads: Double
    public let netRevenue: Availability<Money>
    /// Share of the shown rows' downloads, 0...1; of their page views when `pageViews` is set.
    public let share: Double
    /// Product page views from this source. When set, the row counts page views instead of downloads
    /// (Apple's analytics reports give no downloads by source here) and `downloads` is not a value.
    public let pageViews: Double?

    public init(
        id: String,
        source: String,
        downloads: Double,
        netRevenue: Availability<Money>,
        share: Double,
        pageViews: Double? = nil
    ) {
        self.id = id
        self.source = source
        self.downloads = downloads
        self.netRevenue = netRevenue
        self.share = share
        self.pageViews = pageViews
    }

    /// The number the row is sorted and shared by: page views when it has them, else downloads.
    public var measure: Double {
        pageViews ?? downloads
    }
}

public struct CountryRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let country: String
    public let downloads: Double
    /// Nil when part of it could not be counted (an amount in a currency the exchange rates do not list).
    public let netRevenue: Money?
    /// Downloads that became paid, 0...1; nil when the source does not say.
    public let toPaid: Double?

    public init(id: String, country: String, downloads: Double, netRevenue: Money?, toPaid: Double?) {
        self.id = id
        self.country = country
        self.downloads = downloads
        self.netRevenue = netRevenue
        self.toPaid = toPaid
    }
}

/// The views of one kind of App Store page ("Product page", "Store sheet"), and the source types that led there.
public struct PageTypeViews: Equatable, Sendable {
    public struct Source: Equatable, Sendable {
        public let source: String
        public let pageViews: Double

        public init(source: String, pageViews: Double) {
            self.source = source
            self.pageViews = pageViews
        }
    }

    public let pageType: String
    public let pageViews: Double
    /// Most views first.
    public let sources: [Source]

    public init(pageType: String, pageViews: Double, sources: [Source]) {
        self.pageType = pageType
        self.pageViews = pageViews
        self.sources = sources
    }
}

public struct ProductSnapshot: Equatable, Sendable {
    public let app: AppSummary
    public let funnel: [FunnelStep]
    public let health: ReleaseHealth
    public let traffic: [TrafficRow]
    public let countries: [CountryRow]
    public let reviewsWaiting: Int
    /// Keyed by card: "funnel", "health", "traffic", "countries", "productReviews".
    public let provenance: [String: Provenance]
    /// Apple's analytics reports for an App Store Connect app; nil for any other app and for sample data.
    public let analytics: AnalyticsState?
    /// Times the app was shown on the App Store in the days of the range the analytics reports cover;
    /// nil when none were read.
    public let impressions: Double?
    /// The page views of those days per page type, most first; nil when there are no page view figures.
    public let pageTypes: [PageTypeViews]?
    /// The first and last UTC day the page views count, when that is only part of the range; nil when they count
    /// all of it and when there are none. Downloads always count the whole range.
    public let pageViewDays: ClosedRange<Date>?
    /// The users of the analytics stream matched to this app over the range; nil when there is none.
    public let usage: StreamUsage?
    /// Every analytics stream matched to this app that the store filter shows, over the range: an app on both
    /// stores has its iOS and its Android stream. Empty when there is none.
    public let usageStreams: [StreamUsage]
    /// The ad source's estimated earnings of the ad app matched to this app over the range; nil for none.
    public let ads: AdRevenue?

    public init(
        app: AppSummary,
        funnel: [FunnelStep],
        health: ReleaseHealth,
        traffic: [TrafficRow],
        countries: [CountryRow],
        reviewsWaiting: Int,
        provenance: [String: Provenance],
        analytics: AnalyticsState? = nil,
        impressions: Double? = nil,
        usage: StreamUsage? = nil,
        usageStreams: [StreamUsage] = [],
        ads: AdRevenue? = nil,
        pageTypes: [PageTypeViews]? = nil,
        pageViewDays: ClosedRange<Date>? = nil
    ) {
        self.pageTypes = pageTypes
        self.pageViewDays = pageViewDays
        self.ads = ads
        self.usage = usage
        self.usageStreams = usageStreams
        self.impressions = impressions
        self.app = app
        self.funnel = funnel
        self.health = health
        self.traffic = traffic
        self.countries = countries
        self.reviewsWaiting = reviewsWaiting
        self.provenance = provenance
        self.analytics = analytics
    }
}

public struct SyncSummary: Equatable, Sendable {
    /// The oldest last sync among connected sources.
    public let oldestSync: Date?
    public let anyCached: Bool
    public let anyConnected: Bool
    public let tooltip: String

    public init(oldestSync: Date?, anyCached: Bool, anyConnected: Bool, tooltip: String) {
        self.oldestSync = oldestSync
        self.anyCached = anyCached
        self.anyConnected = anyConnected
        self.tooltip = tooltip
    }
}
