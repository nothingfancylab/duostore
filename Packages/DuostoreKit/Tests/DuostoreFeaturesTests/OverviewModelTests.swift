import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Synchronization
import Testing

private let fixedNow = Date(timeIntervalSince1970: 1_780_000_000)

@MainActor
private func loadedModel(_ scenario: DemoScenario) async -> (AppModel, OverviewModel) {
    let app = AppModel(scenario: scenario, clock: { fixedNow })
    await app.reload()
    let overview = OverviewModel(app: app)
    await overview.load()
    return (app, overview)
}

/// Counts `overview(_:)` calls and records each query's store filter.
private final class CountingMetrics: MetricsRepository {
    let inner: any MetricsRepository
    private let stores = Mutex<[StoreFilter]>([])

    init(inner: any MetricsRepository) {
        self.inner = inner
    }

    var calls: [StoreFilter] {
        stores.withLock { $0 }
    }

    func overview(_ query: MetricQuery) async throws -> OverviewSnapshot {
        stores.withLock { $0.append(query.store) }
        return try await inner.overview(query)
    }

    func currency() async throws -> CurrencyInfo {
        try await inner.currency()
    }

    func product(_ id: AppID, _ query: MetricQuery) async throws -> ProductSnapshot {
        try await inner.product(id, query)
    }
}

private struct MetricsFailure: Error {}

/// Fails `overview(_:)` for one store filter only.
private struct FailingMetrics: MetricsRepository {
    let inner: any MetricsRepository
    let failing: StoreFilter

    func overview(_ query: MetricQuery) async throws -> OverviewSnapshot {
        if query.store == failing {
            throw MetricsFailure()
        }
        return try await inner.overview(query)
    }

    func currency() async throws -> CurrencyInfo {
        try await inner.currency()
    }

    func product(_ id: AppID, _ query: MetricQuery) async throws -> ProductSnapshot {
        try await inner.product(id, query)
    }
}

/// Waits at the gate before every `overview(_:)` call.
private struct GatedMetrics: MetricsRepository {
    let inner: any MetricsRepository
    let gate: Gate

    func overview(_ query: MetricQuery) async throws -> OverviewSnapshot {
        await gate.wait()
        return try await inner.overview(query)
    }

    func currency() async throws -> CurrencyInfo {
        try await inner.currency()
    }

    func product(_ id: AppID, _ query: MetricQuery) async throws -> ProductSnapshot {
        try await inner.product(id, query)
    }
}

@MainActor
private func replacingMetrics(_ app: AppModel, _ make: (any MetricsRepository) -> any MetricsRepository) {
    let base = app.repositories
    app.repositories = Repositories(
        apps: base.apps, metrics: make(base.metrics), reviews: base.reviews, sources: base.sources, mcp: base.mcp
    )
}

@MainActor
struct OverviewModelTests {
    @Test func sampleLoadsEveryCard() async {
        let (_, overview) = await loadedModel(.sample)
        let titles = OverviewModel.kpiCards.compactMap { card -> String? in
            guard case let .loaded(kpi) = overview.kpis[card] else { return nil }
            return kpi.title
        }
        #expect(titles == ["Net revenue", "Active subscribers", "Downloads", "Average rating"])
        #expect(overview.mode == .normal)
        guard case let .loaded(rows) = overview.pulse else {
            Issue.record("pulse is not loaded")
            return
        }
        #expect(rows.count == 7)
        guard case let .loaded(waiting) = overview.waiting else {
            Issue.record("waiting reviews are not loaded")
            return
        }
        #expect(waiting.count == 3)
        #expect(overview.firstSync == nil)
    }

    @Test func pulseOverrideLeavesOtherCardsOnTheTopFilter() async throws {
        let (app, overview) = await loadedModel(.sample)
        app.setOverride(.only(.googlePlay), for: .pulse)
        await overview.load()
        guard case let .loaded(rows) = overview.pulse else {
            Issue.record("pulse is not loaded")
            return
        }
        #expect(!rows.isEmpty)
        #expect(rows.allSatisfy { row in row.app.listings.contains { $0.store == .googlePlay } })
        let all = try await app.repositories.metrics.overview(app.query(for: .kpiDownloads))
        #expect(overview.kpis[.kpiDownloads] == .loaded(all.kpis[2]))
        let play = try await app.repositories.metrics.overview(app.query(for: .pulse))
        #expect(all.kpis[2] != play.kpis[2])
    }

    @Test func oneOverviewCallPerDistinctFilter() async {
        let ticks = Mutex(0)
        // A clock that moves on every read: grouping must not depend on equal timestamps.
        let app = AppModel(scenario: .sample, clock: {
            let tick = ticks.withLock { value -> Int in
                value += 1
                return value
            }
            return fixedNow.addingTimeInterval(Double(tick))
        })
        await app.reload()
        let counting = CountingMetrics(inner: app.repositories.metrics)
        replacingMetrics(app) { _ in counting }
        let overview = OverviewModel(app: app)

        await overview.load()
        #expect(counting.calls == [.all])

        app.setOverride(.only(.googlePlay), for: .pulse)
        app.setOverride(.only(.appStore), for: .kpiRevenue)
        app.setOverride(.only(.googlePlay), for: .waitingReviews)
        await overview.load()
        let second = Array(counting.calls.dropFirst())
        #expect(second.count == 3)
        #expect(Set(second) == [.all, .only(.googlePlay), .only(.appStore)])
    }

    @Test func emptyMode() async {
        let (_, overview) = await loadedModel(.empty)
        #expect(overview.hasLoaded)
        #expect(overview.mode == .empty)
    }

    @Test func firstSyncMode() async {
        let (_, overview) = await loadedModel(.firstSync)
        #expect(overview.mode == .firstSync)
        #expect(overview.firstSync?.percent == 48)
    }

    @Test func notLoadedBeforeFirstLoad() {
        let app = AppModel(scenario: .sample, clock: { fixedNow })
        let overview = OverviewModel(app: app)
        #expect(!overview.hasLoaded)
        #expect(overview.pulse == .loading)
    }

    @Test func openAttentionItemSetsRoute() async throws {
        let (app, overview) = await loadedModel(.sample)
        guard case let .loaded(items) = overview.attention else {
            Issue.record("attention is not loaded")
            return
        }
        let item = try #require(items.first { $0.target == .reviews })
        overview.open(item)
        #expect(app.route == .reviews)
    }

    @Test func failedFilterOnlyFailsItsCards() async {
        let (app, overview) = await loadedModel(.sample)
        app.setOverride(.only(.googlePlay), for: .pulse)
        replacingMetrics(app) { FailingMetrics(inner: $0, failing: .only(.googlePlay)) }
        await overview.load()
        guard case .failed = overview.pulse else {
            Issue.record("pulse should have failed")
            return
        }
        guard case .loaded = overview.kpis[.kpiRevenue] else {
            Issue.record("revenue should still be loaded")
            return
        }
        // Try again once the source recovers.
        replacingMetrics(app) { _ in Demo.repositories(.sample, now: fixedNow).metrics }
        await overview.load()
        guard case .loaded = overview.pulse else {
            Issue.record("pulse should load on retry")
            return
        }
    }

    @Test func sentReplyLeavesTheWaitingList() async throws {
        let (app, overview) = await loadedModel(.sample)
        guard case let .loaded(before) = overview.waiting, let first = before.first else {
            Issue.record("waiting reviews are not loaded")
            return
        }
        let sent = try await app.repositories.reviews.sendReply("Thanks for the report.", to: first.id)
        let revision = app.dataRevision
        await overview.didSend(sent)
        #expect(app.dataRevision == revision + 1)
        guard case let .loaded(after) = overview.waiting else {
            Issue.record("waiting reviews are not loaded")
            return
        }
        #expect(!after.contains { $0.id == first.id })
    }
}

@MainActor
extension OverviewModelTests {
    @Test func staleLoadIsNotApplied() async {
        let (app, overview) = await loadedModel(.sample)
        let gate = Gate()
        overview.loadWillApply = {
            overview.loadWillApply = nil
            await gate.wait()
        }
        // The old load has fetched `.all`; a newer load with a pulse override must win.
        let old = Task { await overview.load() }
        await gate.untilEntered()
        app.setOverride(.only(.appStore), for: .pulse)
        let fresh = Task { await overview.load() }
        await fresh.value
        gate.open()
        await old.value
        guard case let .loaded(rows) = overview.pulse else {
            Issue.record("pulse is not loaded")
            return
        }
        // Six of the seven demo apps are on the App Store; the stale `.all` result had seven.
        #expect(rows.count == 6)
        #expect(rows.allSatisfy { row in row.app.listings.contains { $0.store == .appStore } })
    }

    @Test func cancelledLoadKeepsPreviousState() async {
        let (app, overview) = await loadedModel(.sample)
        let before = overview.pulse
        app.setOverride(.only(.googlePlay), for: .pulse)
        let gate = Gate()
        replacingMetrics(app) { GatedMetrics(inner: $0, gate: gate) }
        let task = Task { await overview.load() }
        await gate.untilEntered()
        task.cancel()
        gate.open()
        await task.value
        #expect(overview.pulse == before)
        if case .failed = overview.kpis[.kpiRevenue] {
            Issue.record("cancellation must not become a failed state")
        }
    }
}
