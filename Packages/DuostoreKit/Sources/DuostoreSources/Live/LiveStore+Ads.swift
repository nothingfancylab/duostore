import DuostoreCore
import Foundation

/// AdMob on the screens: its estimated earnings beside net revenue (the Net revenue tile's note and "Data
/// source" rows, never its value), per app on the product page for an app an AdMob app is linked to by App
/// Store id (App Store) or package name (Google Play), and every AdMob app for MCP. Amounts are converted to
/// the display currency with the same rates as revenue.
extension LiveStore {
    static let netRevenueTitle = "Net revenue"

    private var adMob: AdMobData? {
        snapshots[.adMob]?.adMob
    }

    /// The connected app an AdMob app is linked to; nil for a manual app or when no connected app matches.
    func matchedApp(_ app: AdMobApp) -> AppID? {
        guard let storeID = app.storeID, !storeID.isEmpty else { return nil }
        let kind: SourceKind? = switch app.platform {
        case "IOS": .appStoreConnect
        case "ANDROID": .googlePlay
        default: nil
        }
        return kind.flatMap { snapshots[$0]?.apps.first { $0.id.rawValue == storeID }?.id }
    }

    /// Every AdMob app the store filter shows, over the range: iOS apps with the App Store, Android apps with
    /// Google Play, any other only with all stores. Nil until AdMob has synced.
    func adsOverview(_ query: MetricQuery) -> AdRevenueOverview? {
        guard let data = adMob else { return nil }
        let days = DayRanges(query.range, now: query.now).current
        let apps = data.apps.filter { Self.shows($0.platform, query.store) }.map { app in
            AdAppRevenue(adAppID: app.appID, name: app.name, platform: app.platform, app: matchedApp(app),
                         revenue: revenue(data, apps: [app.appID], days: days))
        }
        return AdRevenueOverview(
            source: .adMob, total: revenue(data, apps: Set(apps.map(\.adAppID)), days: days), apps: apps,
            firstDay: days.first, lastDay: days.last
        )
    }

    /// The estimates of the AdMob apps linked to `app` over the range; nil when none is.
    func ads(of app: AppID, _ query: MetricQuery) -> AdRevenue? {
        guard let data = adMob else { return nil }
        let linked = Set(data.apps.filter { matchedApp($0) == app }.map(\.appID))
        guard !linked.isEmpty else { return nil }
        return revenue(data, apps: linked, days: DayRanges(query.range, now: query.now).current)
    }

    /// The Net revenue tile with AdMob's estimate in its note and "Data source", its value unchanged. Any other
    /// tile, or any tile before AdMob has synced, as it is.
    func addingAds(to kpi: KPI, _ query: MetricQuery) -> KPI {
        guard kpi.title == Self.netRevenueTitle, let overview = adsOverview(query) else { return kpi }
        let range = query.range.title(lastDay: UTCDays.start(of: query.now))
        var rows = [ProvenanceRow(label: "Ad revenue", text: Self.estimateText(overview.total, range: range))]
        if overview.unmatchedCount > 0 {
            let count = overview.unmatchedCount
            rows.append(ProvenanceRow(
                label: "Ad apps",
                text: "\(count) AdMob \(count == 1 ? "app is" : "apps are") not linked to a connected app; "
                    + "\(count == 1 ? "it counts" : "they count") only in this estimate"
            ))
        }
        let sub = Self.amountText(overview.total).map { "\(kpi.sub) · + \($0) ads (estimated)" } ?? kpi.sub
        return KPI(title: kpi.title, value: kpi.value, delta: kpi.delta, sub: sub, spark: kpi.spark,
                   provenance: Provenance(rows: kpi.provenance.rows + rows))
    }

    /// The funnel card's line about the app's ad earnings, once AdMob has synced.
    func adsProvenance(_ app: AppID, _ query: MetricQuery) -> [ProvenanceRow] {
        guard adMob != nil else { return [] }
        guard let revenue = ads(of: app, query) else {
            return [ProvenanceRow(label: "Ad revenue", text: "No AdMob app is linked to this app’s App Store ID "
                    + "or package name")]
        }
        let range = query.range.title(lastDay: UTCDays.start(of: query.now))
        return [ProvenanceRow(label: "Ad revenue", text: Self.estimateText(revenue, range: range))]
    }

    // MARK: - Parts

    private func revenue(_ data: AdMobData, apps: Set<String>, days: [Date]) -> AdRevenue {
        let shown = Set(days)
        let rows = data.days.filter { apps.contains($0.appID) && shown.contains($0.day) }
        let micros = rows.reduce(Decimal(0)) { $0 + Decimal($1.earningsMicros) }
        return AdRevenue(
            earnings: money(micros / 1_000_000, data.currency),
            impressions: rows.reduce(0) { $0 + $1.impressions }
        )
    }

    /// An amount of AdMob's currency in the display currency; waiting until rates are in hand.
    private func money(_ amount: Decimal, _ currency: String) -> Availability<Money> {
        let money = Money(amount: Self.rounded(amount), currencyCode: currency)
        guard let rates, rates.lists(displayCurrency) else {
            return currency == displayCurrency ? .value(money) : .waiting(Self.waitingForRates)
        }
        guard let converted = rates.convert(Money(amount: amount, currencyCode: currency), to: displayCurrency)
        else { return .notAvailable(from: .adMob) }
        return .value(Money(amount: Self.rounded(converted.amount), currencyCode: displayCurrency))
    }

    private static func amountText(_ revenue: AdRevenue) -> String? {
        guard case let .value(money) = revenue.earnings else { return nil }
        return Format.money(money)
    }

    /// "+ $1,234 estimated by AdMob, 56,789 impressions (Last 7 days); beside net revenue, not in it".
    private static func estimateText(_ revenue: AdRevenue, range: String) -> String {
        let impressions = "\(Format.count(revenue.impressions)) impressions (\(range))"
        switch revenue.earnings {
        case let .value(money):
            return "+ \(Format.money(money)) estimated by AdMob, \(impressions); beside net revenue, not in it"
        case let .waiting(note):
            return "\(note); \(impressions)"
        default:
            return "AdMob’s currency is not in the exchange rates; \(impressions)"
        }
    }

    private static func shows(_ platform: String, _ filter: StoreFilter) -> Bool {
        switch platform {
        case "IOS": filter.includes(.appStore)
        case "ANDROID": filter.includes(.googlePlay)
        default: filter == .all
        }
    }
}
