import DuostoreCore

/// Says which store a headline figure counts when it leaves out another store the person's apps are on.
public enum CoverageTag {
    /// "App Store only", or nil when nothing is left out: the figure counts every store the apps are on, the
    /// filter already names one store, or the figure has no value or belongs to no store (subscribers).
    public static func text(for kpi: KPI, filter: StoreFilter, apps: [AppSummary]) -> String? {
        badge(for: kpi, filter: filter, apps: apps).map { $0 + " only" }
    }

    /// The store's name alone, "App Store", for the badge beside a tile's title; nil when `text` is.
    public static func badge(for kpi: KPI, filter: StoreFilter, apps: [AppSummary]) -> String? {
        guard case .value = kpi.value, !kpi.covers.stores.isEmpty else { return nil }
        let used = Set(apps.flatMap(\.stores)).filter { filter.includes($0) }
        guard !used.isSubset(of: kpi.covers.stores) else { return nil }
        return kpi.covers.stores.map(\.displayName).joined(separator: " and ")
    }
}

public extension AppModel {
    /// The coverage of a loaded figure at `filter`, by the apps that are loaded now.
    func coverageText(for kpi: KPI, filter: StoreFilter) -> String? {
        guard case let .loaded(all) = apps else { return nil }
        return CoverageTag.text(for: kpi, filter: filter, apps: all)
    }

    /// The badge of a loaded figure at `filter`, by the apps that are loaded now.
    func coverageBadge(for kpi: KPI, filter: StoreFilter) -> String? {
        guard case let .loaded(all) = apps else { return nil }
        return CoverageTag.badge(for: kpi, filter: filter, apps: all)
    }
}
