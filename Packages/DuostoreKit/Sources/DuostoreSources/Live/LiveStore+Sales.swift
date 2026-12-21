import DuostoreCore
import Foundation

/// Downloads from App Store Connect sales reports. A day's report arrives the next day, so the range ends
/// yesterday (UTC) and the previous range is the same number of days just before it. "This month" is the
/// month's days up to yesterday: empty on the 1st.
extension LiveStore {
    static let salesSource = "App Store Connect daily sales reports"
    static let noVendorNumber = "Add your vendor number in Sources › App Store Connect › Edit…"
    static let salesNotAllowed = "This key cannot read sales reports. Keys with the Admin, Finance or Sales role "
        + "can. To use another key, disconnect and connect again."

    struct DayRanges {
        let current: [Date]
        let previous: [Date]

        init(_ range: DateRangePreset, now: Date) {
            let today = UTCDays.start(of: now)
            let lastDay = today.addingTimeInterval(-86400)
            let length = range == .thisMonth
                ? UTCDays.calendar.component(.day, from: today) - 1
                : range.dayCount(lastDay: lastDay)
            let all = UTCDays.days(2 * length, endingAt: lastDay)
            current = Array(all.suffix(length))
            previous = Array(all.prefix(length))
        }
    }

    /// The App Store Connect data when the filter shows the App Store.
    func appStoreSales(_ filter: StoreFilter) -> SourceSnapshot? {
        filter.includes(.appStore) ? snapshots[.appStoreConnect] : nil
    }

    /// Why downloads are missing; nil when they are loaded.
    static func missingSales(_ state: SalesState) -> String? {
        switch state {
        case .loaded: nil
        case .noVendorNumber: noVendorNumber
        case .notAllowed: salesNotAllowed
        }
    }

    /// A "Needs your attention" row when the App Store is in the filter and its sales are missing. Only the
    /// App Store Connect snapshot is read; Google Play's report files have their own rows.
    func salesItems(_ filter: StoreFilter) -> [AttentionItem] {
        switch appStoreSales(filter)?.salesState {
        case .noVendorNumber:
            [AttentionItem(
                id: "sales-vendor-number", level: .warning,
                title: "Add your vendor number to see downloads and revenue",
                detail: "Sources › App Store Connect › Edit…", action: "Add", target: .sources,
                editsSource: .appStoreConnect
            )]
        case .notAllowed:
            [AttentionItem(
                id: "sales-not-allowed", level: .warning, title: "This key cannot read sales reports",
                detail: "Keys with the Admin, Finance or Sales role can. To use another key, disconnect and "
                    + "connect again.",
                action: "Open", target: .sources
            )]
        case .loaded, nil:
            []
        }
    }

    /// First-time downloads of `apps`, one value per day of `days`.
    static func downloads(_ sales: [SalesEntry], apps: Set<AppID>, days: [Date]) -> [Double] {
        var byDay: [Date: Decimal] = [:]
        for entry in sales where entry.kind == .download && apps.contains(entry.app) {
            byDay[entry.day, default: 0] += entry.units
        }
        return days.map { NSDecimalNumber(decimal: byDay[$0] ?? 0).doubleValue }
    }

    /// The Downloads tile; nil when the App Store is not in the filter or has not synced.
    func downloadsKPI(_ query: MetricQuery, apps: [AppSummary]) -> KPI? {
        guard let snapshot = appStoreSales(query.store) else { return nil }
        if let missing = Self.missingSales(snapshot.salesState) {
            return KPI(title: "Downloads", value: .notAvailable(from: .appStoreConnect), delta: nil, sub: missing,
                       spark: [], provenance: Provenance(rows: [ProvenanceRow(label: "Source", text: missing)]))
        }
        let ranges = DayRanges(query.range, now: query.now)
        let ids = Set(apps.map(\.id))
        let daily = Self.downloads(snapshot.sales, apps: ids, days: ranges.current)
        let current = daily.reduce(0, +)
        let previous = Self.downloads(snapshot.sales, apps: ids, days: ranges.previous).reduce(0, +)
        return KPI(
            title: "Downloads",
            value: .value(Format.count(current)),
            delta: Delta(current: current, previous: previous),
            sub: "First-time downloads",
            spark: zip(ranges.current, daily).map { DayValue(day: $0, value: $1) },
            provenance: Self.downloadsProvenance(query),
            covers: Coverage(stores: [.appStore], sources: [.appStoreConnect])
        )
    }

    /// One app's first-time downloads in the range; nil when sales are not loaded.
    func downloads(of app: AppID, _ query: MetricQuery) -> Double? {
        guard let snapshot = appStoreSales(query.store), snapshot.salesState == .loaded else { return nil }
        let days = DayRanges(query.range, now: query.now).current
        return Self.downloads(snapshot.sales, apps: [app], days: days).reduce(0, +)
    }

    static func downloadsProvenance(_ query: MetricQuery) -> Provenance {
        Provenance(rows: [
            ProvenanceRow(label: "Source", text: salesSource),
            ProvenanceRow(label: "Counts", text: "First-time downloads; re-downloads and updates are left out"),
            ProvenanceRow(label: "Range", text: query.range.title(lastDay: UTCDays.start(of: query.now))),
            ProvenanceRow(
                label: "Time zone",
                text: "The store’s own report day, up to yesterday; a day’s report arrives the next day"
            )
        ])
    }

    /// The funnel card's provenance for an App Store Connect app.
    static func funnelProvenance(_ state: SalesState, _ query: MetricQuery) -> Provenance {
        let others = ProvenanceRow(label: "Other steps", text: "Not available from App Store Connect")
        guard let missing = missingSales(state) else {
            return Provenance(rows: [
                ProvenanceRow(label: "Downloads", text: "\(salesSource), first-time downloads"),
                ProvenanceRow(label: "Range", text: query.range.title(lastDay: UTCDays.start(of: query.now))),
                others
            ])
        }
        return Provenance(rows: [ProvenanceRow(label: "Downloads", text: missing), others])
    }
}
