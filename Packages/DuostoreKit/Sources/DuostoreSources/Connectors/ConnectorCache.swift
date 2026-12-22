import DuostoreCore
import Foundation

/// The report days a connection has read, kept between launches so a sync asks only for the missing ones.
/// Only what the source returned: never a key, token, vendor number or other credential.
public struct ConnectorCache: Equatable, Codable, Sendable {
    /// Report days kept, counted back from today; older ones are pruned when the cache is stored.
    public static let keptDayCount = 400

    /// Sales report rows per UTC report day; an empty day is final (no report is coming).
    public var salesDays: [Date: [ASCSalesRow]]
    /// Analytics rows per app id and processing day of the file they came from.
    public var analyticsFiles: [String: [Date: [ASCAnalyticsRow]]]
    /// The UTC day an analytics request was made from this Mac, per app id.
    public var analyticsRequested: [String: Date]
    /// Firebase Analytics users per final reporting day. Optional, so a file stored before it existed still reads.
    public var usersDays: [Date: [AnalyticsUsersRow]]?
    /// AdMob estimates per final reporting day. Optional, so a file stored before it existed still reads.
    public var adDays: [Date: [AdMobDayRow]]?
    /// AdMob estimates per country and per ad unit, by final reporting day. Optional for the same reason.
    public var adCountryDays: [Date: [AdMobDetailRow]]?
    public var adUnitDays: [Date: [AdMobDetailRow]]?

    public init(
        salesDays: [Date: [ASCSalesRow]] = [:], analyticsFiles: [String: [Date: [ASCAnalyticsRow]]] = [:],
        analyticsRequested: [String: Date] = [:], usersDays: [Date: [AnalyticsUsersRow]]? = nil,
        adDays: [Date: [AdMobDayRow]]? = nil, adCountryDays: [Date: [AdMobDetailRow]]? = nil,
        adUnitDays: [Date: [AdMobDetailRow]]? = nil
    ) {
        self.adDays = adDays
        self.adCountryDays = adCountryDays
        self.adUnitDays = adUnitDays
        self.salesDays = salesDays
        self.analyticsFiles = analyticsFiles
        self.analyticsRequested = analyticsRequested
        self.usersDays = usersDays
    }

    /// The first UTC day kept when today is the day of `now`.
    static func horizon(_ now: Date) -> Date {
        UTCDays.start(of: now).addingTimeInterval(-Double(keptDayCount) * 86400)
    }
}

public extension ASCConnector {
    func cache() async -> ConnectorCache? {
        let horizon = ConnectorCache.horizon(now())
        await salesDays.prune(before: horizon)
        await analyticsCache.prune(before: horizon)
        return await ConnectorCache(
            salesDays: salesDays.all(), analyticsFiles: analyticsCache.allFiles(),
            analyticsRequested: analyticsCache.allRequested()
        )
    }

    func seed(_ cache: ConnectorCache) async {
        let horizon = ConnectorCache.horizon(now())
        await salesDays.seed(cache.salesDays.filter { $0.key >= horizon })
        await analyticsCache.seed(
            files: cache.analyticsFiles.mapValues { $0.filter { $0.key >= horizon } },
            requested: cache.analyticsRequested
        )
    }

    /// The analytics files always carry over: they belong to the same key's apps. The sales days carry over
    /// only when the vendor number did not change, since another number names another account's reports.
    func adopt(_ previous: any SourceConnector) async {
        guard let previous = previous as? ASCConnector, var cache = await previous.cache() else { return }
        if previous.vendorNumber != vendorNumber {
            cache.salesDays = [:]
        }
        await seed(cache)
    }
}
