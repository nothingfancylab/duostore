import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Testing

private let fixedNow = Date(timeIntervalSince1970: 1_780_000_000)

/// Gives every overview the same ad estimate, as a synced ad source would.
private struct AdsMetrics: MetricsRepository {
    let inner: any MetricsRepository
    let earnings: Availability<Money>

    func overview(_ query: MetricQuery) async throws -> OverviewSnapshot {
        let base = try await inner.overview(query)
        let total = AdRevenue(earnings: earnings, impressions: 56789)
        return OverviewSnapshot(
            kpis: base.kpis, attention: base.attention, pulse: base.pulse, waitingReviews: base.waitingReviews,
            firstSync: base.firstSync,
            ads: AdRevenueOverview(source: .adMob, total: total, apps: [], firstDay: nil, lastDay: nil)
        )
    }

    func currency() async throws -> CurrencyInfo {
        try await inner.currency()
    }

    func product(_ id: AppID, _ query: MetricQuery) async throws -> ProductSnapshot {
        try await inner.product(id, query)
    }
}

@MainActor
private func loaded(_ earnings: Availability<Money>?) async -> OverviewModel {
    let app = AppModel(scenario: .sample, clock: { fixedNow })
    await app.reload()
    if let earnings {
        let base = app.repositories
        app.repositories = Repositories(
            apps: base.apps, metrics: AdsMetrics(inner: base.metrics, earnings: earnings),
            reviews: base.reviews, sources: base.sources, mcp: base.mcp
        )
    }
    let overview = OverviewModel(app: app)
    await overview.load()
    return overview
}

@MainActor
struct OverviewAdsTests {
    @Test func pulseHasAdRevenueLineWhenEstimateIsAValue() async {
        let overview = await loaded(.value(Money(amount: 1234, currencyCode: "USD")))
        let row = overview.adRevenueRow(range: "Last 7 days")
        #expect(row?.label == "Ad revenue")
        #expect(row?.text.contains("estimated by AdMob") == true)
        #expect(row?.text.contains(" impressions (Last 7 days)") == true)
    }

    @Test func pulseHasNoAdRevenueLineWithoutAnEstimate() async {
        #expect(await loaded(nil).adRevenueRow(range: "Last 7 days") == nil)
    }

    @Test func pulseHasNoAdRevenueLineWhileRatesAreWaiting() async {
        let overview = await loaded(.waiting("Waiting for exchange rates"))
        #expect(overview.adRevenueRow(range: "Last 7 days") == nil)
    }
}
