import DuostoreCore
import Foundation

/// AdMob's estimated earnings, for get_overview and get_app_metrics. Read-only figures; nothing here signs
/// in or touches a credential.
extension Encode {
    /// Null until AdMob has synced.
    static func ads(_ overview: AdRevenueOverview?) -> JSONValue {
        guard let overview, case var .object(fields) = adRevenue(overview.total) else { return .null }
        fields["source"] = .string(overview.source.rawValue)
        fields["from"] = overview.firstDay.map(day) ?? .null
        fields["to"] = overview.lastDay.map(day) ?? .null
        fields["unmatchedApps"] = .int(overview.unmatchedCount)
        fields["apps"] = .array(overview.apps.map { app in
            guard case var .object(appFields) = adRevenue(app.revenue) else { return .null }
            appFields["adMobAppId"] = .string(app.adAppID)
            appFields["name"] = .string(app.name)
            appFields["platform"] = .string(app.platform)
            appFields["appId"] = .optional(app.app?.rawValue)
            return .object(appFields)
        })
        return .object(fields)
    }

    /// Earnings ({"amount", "currency"} in the display currency, or an availability reason), impressions and
    /// `estimated: true`, since AdMob can still change them.
    static func adRevenue(_ revenue: AdRevenue) -> JSONValue {
        [
            "earnings": availability(revenue.earnings, money),
            "impressions": number(revenue.impressions),
            "estimated": .bool(true)
        ]
    }
}
