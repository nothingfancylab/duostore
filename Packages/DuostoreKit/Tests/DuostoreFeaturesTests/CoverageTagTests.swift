import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Testing

struct CoverageTagTests {
    private static func kpi(
        _ stores: [Store], value: Availability<String> = .value("1,204")
    ) -> KPI {
        KPI(title: "Downloads", value: value, delta: nil, sub: "First-time downloads", spark: [],
            provenance: Provenance(rows: []), covers: Coverage(stores: stores, sources: []))
    }

    private static func app(_ stores: [Store]) -> AppSummary {
        AppSummary(id: AppID(rawValue: "kiln"), name: "Kiln", tint: .cyan, listings: [], isPinned: false,
                   unlistedStores: stores)
    }

    private static let onBoth = [app([.appStore, .googlePlay])]

    @Test func namesTheOnlyStoreAFigureCounts() {
        #expect(CoverageTag.text(for: Self.kpi([.appStore]), filter: .all, apps: Self.onBoth) == "App Store only")
        #expect(CoverageTag.text(for: Self.kpi([.googlePlay]), filter: .all, apps: Self.onBoth) == "Google Play only")
    }

    @Test func theBadgeIsTheStoreAlone() {
        #expect(CoverageTag.badge(for: Self.kpi([.appStore]), filter: .all, apps: Self.onBoth) == "App Store")
        #expect(CoverageTag.badge(for: Self.kpi([.appStore]), filter: .only(.appStore), apps: Self.onBoth) == nil)
    }

    @Test func saysNothingWhenNoStoreIsLeftOut() {
        #expect(CoverageTag.text(for: Self.kpi([.appStore, .googlePlay]), filter: .all, apps: Self.onBoth) == nil)
        // Apps on one store only: there is nothing the figure leaves out.
        #expect(CoverageTag.text(for: Self.kpi([.appStore]), filter: .all, apps: [Self.app([.appStore])]) == nil)
        // The filter already says so.
        #expect(CoverageTag.text(for: Self.kpi([.appStore]), filter: .only(.appStore), apps: Self.onBoth) == nil)
    }

    @Test func saysNothingWithoutAStoreFigure() {
        // RevenueCat's subscribers name no store.
        #expect(CoverageTag.text(for: Self.kpi([]), filter: .all, apps: Self.onBoth) == nil)
        let waiting = Self.kpi([.appStore], value: .waiting("Waiting"))
        #expect(CoverageTag.text(for: waiting, filter: .all, apps: Self.onBoth) == nil)
    }

    @Test func theMenuBarFigureReadsItOut() {
        let figure = MenuBarFigure(
            id: "downloads", title: "Downloads", value: "1,204", target: .overview,
            delta: Delta(current: 112.4, previous: 100), coverage: "App Store only"
        )
        #expect(figure.accessibilityValue == "1,204, App Store only, up 12.4% vs previous period")
    }

    @MainActor
    @Test func aFigureThatLeavesOutAStoreSaysSo() async {
        let app = AppModel(scenario: .sample, clock: { Date(timeIntervalSince1970: 1_780_000_000) })
        await app.reload()
        let base = app.repositories
        app.repositories = Repositories(
            apps: base.apps, metrics: AppStoreOnlyDownloads(inner: base.metrics), reviews: base.reviews,
            sources: base.sources, mcp: base.mcp
        )
        let model = MenuBarModel(app: app)
        await model.load()
        #expect(model.figures.map(\.coverage) == [nil, "App Store only", nil, nil])
        app.storeFilter = .only(.appStore)
        await model.load()
        #expect(model.figures.allSatisfy { $0.coverage == nil })
    }
}

/// The live store's rule: downloads count the App Store only, whatever the filter.
private struct AppStoreOnlyDownloads: MetricsRepository {
    let inner: any MetricsRepository

    func overview(_ query: MetricQuery) async throws -> OverviewSnapshot {
        let full = try await inner.overview(query)
        var kpis = full.kpis
        kpis[2] = kpis[2].covering([.appStore])
        return OverviewSnapshot(
            kpis: kpis, attention: full.attention, pulse: full.pulse, waitingReviews: full.waitingReviews,
            firstSync: full.firstSync
        )
    }

    func currency() async throws -> CurrencyInfo {
        try await inner.currency()
    }

    func product(_ id: AppID, _ query: MetricQuery) async throws -> ProductSnapshot {
        try await inner.product(id, query)
    }
}

private extension KPI {
    func covering(_ stores: [Store]) -> KPI {
        KPI(title: title, value: value, delta: delta, sub: sub, spark: spark, provenance: provenance,
            covers: Coverage(stores: stores, sources: covers.sources))
    }
}
