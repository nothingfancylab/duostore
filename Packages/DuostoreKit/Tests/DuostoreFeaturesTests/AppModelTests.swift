import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Testing

private let fixedNow = Date(timeIntervalSince1970: 1_780_000_000)

@MainActor
private func makeModel(_ scenario: DemoScenario) -> AppModel {
    AppModel(scenario: scenario, clock: { fixedNow })
}

@MainActor
struct AppModelTests {
    @Test func defaults() {
        let model = makeModel(.sample)
        #expect(model.route == .overview)
        #expect(model.storeFilter == .all)
        #expect(model.range == .last30Days)
        #expect(model.isSampleData)
    }

    @Test func overridePill() {
        let model = makeModel(.sample)
        model.setOverride(.only(.appStore), for: .pulse)
        #expect(model.overridePill(for: .pulse) == "Only App Store · differs from top filter")
        #expect(model.overridePill(for: .traffic) == nil)
        model.storeFilter = .only(.googlePlay)
        model.setOverride(.all, for: .funnel)
        #expect(model.overridePill(for: .funnel) == "All platforms · differs from top filter")
        model.setOverride(.only(.googlePlay), for: .traffic)
        #expect(model.overridePill(for: .traffic) == nil)
    }

    @Test func topFilterClearsOverrides() {
        let model = makeModel(.sample)
        model.setOverride(.only(.appStore), for: .pulse)
        model.storeFilter = .only(.googlePlay)
        #expect(model.cardOverrides.isEmpty)
    }

    @Test func overrideEqualToTopFilterIsNotStored() {
        let model = makeModel(.sample)
        model.setOverride(.all, for: .pulse)
        #expect(model.cardOverrides.isEmpty)
        model.setOverride(.only(.appStore), for: .pulse)
        model.setOverride(.all, for: .pulse)
        #expect(model.cardOverrides.isEmpty)
    }

    @Test func queryUsesEffectiveFilterAndClock() {
        let model = makeModel(.sample)
        model.setOverride(.only(.appStore), for: .pulse)
        #expect(model.query(for: .pulse) == MetricQuery(store: .only(.appStore), range: .last30Days, now: fixedNow))
        #expect(model.query(for: .traffic).store == .all)
    }

    @Test func sampleReload() async {
        let model = makeModel(.sample)
        #expect(model.pinnedApps.isEmpty)
        await model.reload()
        #expect(model.pinnedApps.count == 5)
        #expect(model.reviewsBadge == 12)
        #expect(!model.isMCPOn)
        #expect(model.filtersEnabled)
        #expect(model.syncLabel.hasPrefix("Cached · "))
        #expect(model.dataRevision == 1)
    }

    @Test func emptyReload() async {
        let model = makeModel(.empty)
        await model.reload()
        #expect(model.reviewsBadge == nil)
        #expect(model.syncLabel == "Nothing to sync")
        #expect(!model.filtersEnabled)
    }

    @Test func firstSyncLabel() async {
        let model = makeModel(.firstSync)
        await model.reload()
        #expect(model.syncLabel == "First sync · 48%")
    }

    @Test func badgeFollowsStoreFilter() async throws {
        let model = makeModel(.sample)
        await model.reload()
        let all = model.reviewsBadge
        model.storeFilter = .only(.googlePlay)
        await model.reload()
        let play = try await model.repositories.reviews.needsReplyCount(.only(.googlePlay))
        #expect(model.reviewsBadge == (play > 0 ? play : nil))
        #expect(model.reviewsBadge != all)
    }

    @Test func useSwapsScenario() async {
        let model = makeModel(.empty)
        model.route = .reviews
        model.storeFilter = .only(.appStore)
        #expect(!model.isSampleData)
        let reload = model.use(.sample)
        #expect(model.isSampleData)
        #expect(model.route == .overview)
        #expect(model.storeFilter == .all)
        await reload.value
        #expect(model.pinnedApps.count == 5)
    }
}

private struct GatedApps: AppsRepository {
    let inner: any AppsRepository
    let gate: Gate

    func apps() async throws -> [AppSummary] {
        await gate.wait()
        try Task.checkCancellation()
        return try await inner.apps()
    }

    func setPinned(_ ids: [AppID]) async throws {
        try await inner.setPinned(ids)
    }
}

private struct RefreshFailure: Error, Equatable {}

private struct FailingRefreshSources: SourcesRepository {
    let inner: any SourcesRepository
    let fails: Bool

    func sources() async throws -> [SourceStatus] {
        try await inner.sources()
    }

    func summary(now: Date) async throws -> SyncSummary {
        try await inner.summary(now: now)
    }

    func refresh() async throws {
        if fails {
            throw RefreshFailure()
        }
        try await inner.refresh()
    }
}

private struct CancellableRefreshSources: SourcesRepository {
    let inner: any SourcesRepository
    let gate: Gate

    func sources() async throws -> [SourceStatus] {
        try await inner.sources()
    }

    func summary(now: Date) async throws -> SyncSummary {
        try await inner.summary(now: now)
    }

    func refresh() async throws {
        await gate.wait()
        try Task.checkCancellation()
        try await inner.refresh()
    }
}

@MainActor
private func gatedModel(_ scenario: DemoScenario, gate: Gate) -> AppModel {
    let model = makeModel(scenario)
    let base = model.repositories
    model.repositories = Repositories(
        apps: GatedApps(inner: base.apps, gate: gate),
        metrics: base.metrics,
        reviews: base.reviews,
        sources: base.sources,
        mcp: base.mcp
    )
    return model
}

@MainActor
extension AppModelTests {
    @Test func useSupersedesInFlightReloadsSynchronously() async {
        let model = makeModel(.sample)
        let before = model.reloadGeneration
        let fresh = model.use(.empty)
        // Nothing has suspended yet: an old reload resuming now must already count as stale.
        #expect(model.reloadGeneration > before)
        await fresh.value
    }

    @Test func staleReloadIsNotAppliedAfterUse() async {
        let model = makeModel(.sample)
        let gate = Gate()
        // Pause the old reload after its loads finished and before it applies: the exact window
        // in which a scenario change must supersede it. No timing is involved.
        model.reloadWillApply = {
            model.reloadWillApply = nil
            await gate.wait()
        }
        let old = Task { await model.reload() }
        await gate.untilEntered()
        // Resume the old reload first so it is queued ahead of the reload `use` starts.
        gate.open()
        let fresh = model.use(.empty)
        await old.value
        await fresh.value
        #expect(model.apps == .loaded([]))
        #expect(model.reviewsBadge == nil)
        #expect(model.syncLabel == "Nothing to sync")
        #expect(model.dataRevision == 1)
    }

    @Test func cancelledReloadKeepsPreviousState() async {
        let model = makeModel(.sample)
        await model.reload()
        let before = model.pinnedApps.count
        let revision = model.dataRevision
        let gate = Gate()
        let base = model.repositories
        model.repositories = Repositories(
            apps: GatedApps(inner: base.apps, gate: gate),
            metrics: base.metrics,
            reviews: base.reviews,
            sources: base.sources,
            mcp: base.mcp
        )
        let task = Task { await model.reload() }
        await gate.untilEntered()
        task.cancel()
        gate.open()
        await task.value
        #expect(model.pinnedApps.count == before)
        #expect(model.filtersEnabled)
        #expect(model.reviewsBadge == 12)
        #expect(model.dataRevision == revision)
        if case .failed = model.apps {
            Issue.record("cancellation must not become a failed state")
        }
    }

    @Test func aRepositoryThatCannotChangeLeavesThePreviewButKeepsTheControlsOff() {
        let model = makeModel(.sample)
        #expect(model.isMCPPreview)
        model.useServerRepository(model.repositories.mcp, canChange: false)
        #expect(!model.isMCPPreview)
        #expect(!model.isMCPServerAvailable)
    }

    @Test func useResetsDerivedState() async {
        let model = makeModel(.sample)
        model.isMCPServerAvailable = true
        try? await model.repositories.mcp.setServerOn(true)
        await model.reload()
        #expect(model.filtersEnabled)
        #expect(model.isMCPOn)
        let task = model.use(.empty)
        #expect(!model.filtersEnabled)
        #expect(model.syncLabel == "Nothing to sync")
        #expect(model.syncTooltip.isEmpty)
        #expect(!model.isMCPOn)
        await task.value
    }

    @Test func cancelledRefreshDoesNotRecordAnError() async {
        let model = makeModel(.sample)
        let gate = Gate()
        let base = model.repositories
        model.repositories = Repositories(
            apps: base.apps, metrics: base.metrics, reviews: base.reviews,
            sources: CancellableRefreshSources(inner: base.sources, gate: gate), mcp: base.mcp
        )
        let task = Task { await model.refresh() }
        await gate.untilEntered()
        task.cancel()
        gate.open()
        await task.value
        #expect(model.lastRefreshError == nil)
    }

    @Test func refreshFailureIsSurfacedAndClearedOnSuccess() async {
        let model = makeModel(.sample)
        let base = model.repositories
        func with(fails: Bool) -> Repositories {
            Repositories(
                apps: base.apps, metrics: base.metrics, reviews: base.reviews,
                sources: FailingRefreshSources(inner: base.sources, fails: fails), mcp: base.mcp
            )
        }
        model.repositories = with(fails: true)
        await model.refresh()
        #expect(model.lastRefreshError != nil)
        #expect(model.apps != .loading)
        model.repositories = with(fails: false)
        await model.refresh()
        #expect(model.lastRefreshError == nil)
    }

    @Test func ownDataIsKeptWhileSampleDataShows() async {
        let own = Demo.repositories(.empty, now: fixedNow)
        let model = AppModel(ownData: own, clock: { fixedNow })
        #expect(!model.isSampleData)
        #expect(model.isShowingOwnData)
        #expect(!model.canEditReplies)
        #expect(!model.canShowOwnData)
        let server = Demo.repositories(.empty, now: fixedNow).mcp
        model.useServerRepository(server)

        model.route = .sources
        await model.use(.sample).value
        #expect(model.isSampleData)
        #expect(!model.isShowingOwnData)
        #expect(model.canShowOwnData)
        #expect(model.canEditReplies)
        #expect((model.repositories.mcp as AnyObject) === (server as AnyObject))
        #expect((model.repositories.apps as AnyObject) !== (own.apps as AnyObject))
        #expect(model.pinnedApps.count == 5)

        model.route = .reviews
        model.storeFilter = .only(.appStore)
        await model.useOwnData().value
        #expect(!model.isSampleData)
        #expect(model.isShowingOwnData)
        #expect(!model.canShowOwnData)
        #expect(!model.canEditReplies)
        #expect((model.repositories.apps as AnyObject) === (own.apps as AnyObject))
        #expect((model.repositories.mcp as AnyObject) === (server as AnyObject))
        #expect(model.route == .overview)
        #expect(model.storeFilter == .all)
        #expect(model.pinnedApps.isEmpty)
    }

    @Test func withoutOwnDataThereIsNothingToGoBackTo() async {
        let model = makeModel(.sample)
        #expect(!model.canShowOwnData)
        #expect(model.canEditReplies)
        model.route = .sources
        await model.useOwnData().value
        #expect(model.isSampleData)
        #expect(model.route == .sources)
    }
}
