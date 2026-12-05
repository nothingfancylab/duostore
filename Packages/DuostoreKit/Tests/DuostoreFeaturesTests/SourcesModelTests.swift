import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Testing

private let fixedNow = Date(timeIntervalSince1970: 1_780_000_000)

@MainActor
private func loadedSources(_ scenario: DemoScenario) async -> (AppModel, SourcesModel) {
    let app = AppModel(scenario: scenario, clock: { fixedNow })
    await app.reload()
    let sources = SourcesModel(app: app)
    await sources.load()
    return (app, sources)
}

private func status(_ kind: SourceKind, _ state: SyncState, lastSync: Date? = nil) -> SourceStatus {
    SourceStatus(kind: kind, state: state, account: nil, lastSync: lastSync, detail: nil, apps: [])
}

/// Waits at the gate before every `sources()` call.
private struct GatedSources: SourcesRepository {
    let inner: any SourcesRepository
    let gate: Gate

    func sources() async throws -> [SourceStatus] {
        await gate.wait()
        return try await inner.sources()
    }

    func summary(now: Date) async throws -> SyncSummary {
        try await inner.summary(now: now)
    }

    func refresh() async throws {
        try await inner.refresh()
    }
}

@MainActor
private func replacingSources(_ app: AppModel, _ make: (any SourcesRepository) -> any SourcesRepository) {
    let base = app.repositories
    app.repositories = Repositories(
        apps: base.apps, metrics: base.metrics, reviews: base.reviews, sources: make(base.sources), mcp: base.mcp
    )
}

@MainActor
struct SourcesModelTests {
    @Test func sampleGivesThreeGroupsInOrder() async {
        let (_, sources) = await loadedSources(.sample)
        guard case let .loaded(groups) = sources.groups else {
            Issue.record("groups are not loaded")
            return
        }
        #expect(groups.map(\.title) == ["Stores", "Revenue and ads", "Analytics and crashes"])
        #expect(groups.map(\.rows.count) == [2, 4, 2])
        #expect(groups[0].rows.map(\.kind) == [.appStoreConnect, .googlePlay])
        #expect(!sources.isEmpty)
        #expect(sources.hasLoaded)
    }

    @Test func rowActions() async {
        let (_, sources) = await loadedSources(.sample)
        #expect(sources.rowAction(status(.revenueCat, .notConnected)) == "Connect")
        #expect(sources.rowAction(status(.googlePlay, .needsAction)) == "Fix")
        #expect(sources.rowAction(status(.adMob, .cached)) == "Retry")
        #expect(sources.rowAction(status(.appStoreConnect, .synced)) == nil)
        // A source outside the first release offers nothing.
        #expect(sources.rowAction(status(.googleAds, .notConnected)) == nil)
    }

    @Test func actionsAreTyped() async {
        let (_, sources) = await loadedSources(.sample)
        #expect(sources.action(status(.revenueCat, .notConnected)) == .connect)
        #expect(sources.action(status(.googlePlay, .needsAction)) == .fix)
        #expect(sources.action(status(.adMob, .cached)) == .retry)
        #expect(sources.action(status(.appStoreConnect, .synced)) == nil)
        #expect(SourceAction.allCases.map(\.title) == ["Connect", "Fix", "Retry"])
    }

    @Test func chipsShowFourThenMore() {
        func names(_ count: Int) -> [String] {
            (0 ..< count).map { "App \($0)" }
        }
        let none = SourcesModel.chips(names(0))
        #expect(none.shown.isEmpty && none.hiddenCount == 0 && none.allNames.isEmpty)
        let four = SourcesModel.chips(names(4))
        #expect(four.shown == names(4) && four.hiddenCount == 0)
        let five = SourcesModel.chips(names(5))
        #expect(five.shown == names(4) && five.hiddenCount == 1 && five.moreTitle == "+1 more")
        let thirty = SourcesModel.chips(names(30))
        #expect(thirty.shown.count == 4 && thirty.hiddenCount == 26 && thirty.moreTitle == "+26 more")
        #expect(thirty.allNames == names(30).joined(separator: ", "))
        #expect(four.moreTitle == nil)
    }

    @Test func stressChipsOverflow() async {
        let (_, sources) = await loadedSources(.stress)
        guard case let .loaded(groups) = sources.groups, let store = groups.first?.rows.first else {
            Issue.record("groups are not loaded")
            return
        }
        let chips = sources.chips(for: store)
        #expect(chips.shown.count == 4)
        #expect(chips.hiddenCount > 0)
    }

    @Test func availability() async {
        let (_, sources) = await loadedSources(.sample)
        #expect(sources.isAvailable(.googleAds) == false)
        #expect(sources.isAvailable(.appleSearchAds) == false)
        #expect(sources.isAvailable(.crashlytics) == false)
        #expect(sources.isAvailable(.appStoreConnect))
        #expect(sources.isAvailable(.firebaseAnalytics))
    }

    @Test func withOwnDataASourceWithoutAFormSaysWhy() async {
        let app = AppModel(ownData: Demo.repositories(.empty, now: fixedNow), clock: { fixedNow })
        app.connections = FakeConnections()
        await app.reload()
        let sources = SourcesModel(app: app)
        await sources.load()
        let admob = SourceStatus(kind: .adMob, state: .notConnected, account: nil, lastSync: nil, detail: nil, apps: [])
        #expect(sources.isAvailable(.adMob) == false)
        #expect(sources.action(admob) == nil)
        #expect(sources.syncText(admob) == "Not in this version yet")
        #expect(sources.summary(admob).hasPrefix("AdMob lets an app read reports only after you sign in with Google"))
        let crash = SourceStatus(kind: .crashlytics, state: .notConnected, account: nil, lastSync: nil, detail: nil,
                                 apps: [])
        #expect(sources.summary(crash) == "Crash data has no public API. It is not available in this version.")
        #expect(sources.setupText(.adMob) == SourceKind.adMob.unavailableReason)
        #expect(sources.setupText(.appStoreConnect) == SourcesModel.setupSummary(.appStoreConnect))
        // The form this fake offers.
        #expect(sources.isAvailable(.appStoreConnect))
    }

    @Test func emptyScenarioIsEmpty() async {
        let (_, sources) = await loadedSources(.empty)
        #expect(sources.isEmpty)
        #expect(sources.hasLoaded)
    }

    @Test func notEmptyBeforeLoading() {
        let app = AppModel(scenario: .empty, clock: { fixedNow })
        let sources = SourcesModel(app: app)
        // Nothing is known yet: the empty state must not flash before the first load.
        #expect(!sources.isEmpty)
        #expect(!sources.hasLoaded)
    }

    @Test func syncTexts() async {
        let (_, sources) = await loadedSources(.sample)
        let twoMinutes = fixedNow.addingTimeInterval(-120)
        let oneHour = fixedNow.addingTimeInterval(-3600)
        #expect(sources.syncText(status(.appStoreConnect, .synced, lastSync: twoMinutes)) == "Synced 2 min ago")
        #expect(sources.syncText(status(.adMob, .cached, lastSync: oneHour)) == "Cached · 1 h old")
        #expect(sources.syncText(status(.googlePlay, .needsAction)) == "Needs action")
        #expect(sources.syncText(status(.revenueCat, .notConnected)) == "Not connected")
        #expect(sources.syncText(status(.googleAds, .notConnected)) == "Not in this version yet")
        let firstSync = SourceStatus(kind: .googlePlay, state: .synced, account: nil, lastSync: nil,
                                     detail: "First sync in progress · 35%", apps: [])
        #expect(sources.syncText(firstSync) == "First sync in progress · 35%")
    }

    @Test func statusLevels() async {
        let (_, sources) = await loadedSources(.sample)
        #expect(sources.statusLevel(status(.appStoreConnect, .synced)) == .ok)
        #expect(sources.statusLevel(status(.adMob, .cached)) == .warning)
        #expect(sources.statusLevel(status(.googlePlay, .needsAction)) == .problem)
        #expect(sources.statusLevel(status(.revenueCat, .notConnected)) == .inactive)
    }

    @Test func appNamesFollowTheSource() async {
        let (_, sources) = await loadedSources(.sample)
        guard case let .loaded(groups) = sources.groups, let admob = groups[1].rows.first(where: {
            $0.kind == .adMob
        }) else {
            Issue.record("groups are not loaded")
            return
        }
        #expect(sources.appNames(admob) == ["Kiln Timer", "Mapwren"])
    }

    @Test func retryRefreshesAndReloads() async {
        let (app, sources) = await loadedSources(.sample)
        let revision = app.dataRevision
        await sources.retry()
        #expect(app.dataRevision == revision + 1)
        #expect(app.lastRefreshError == nil)
    }
}

@MainActor
extension SourcesModelTests {
    @Test func staleLoadIsNotApplied() async {
        let (app, sources) = await loadedSources(.sample)
        let gate = Gate()
        sources.loadWillApply = {
            sources.loadWillApply = nil
            await gate.wait()
        }
        // The old load has read the sample sources; a newer load over the empty scenario must win.
        let old = Task { await sources.load() }
        await gate.untilEntered()
        app.repositories = Demo.repositories(.empty, now: fixedNow)
        let fresh = Task { await sources.load() }
        await fresh.value
        gate.open()
        await old.value
        #expect(sources.isEmpty)
    }

    @Test func cancelledLoadKeepsPreviousState() async {
        let (app, sources) = await loadedSources(.sample)
        let before = sources.groups
        let gate = Gate()
        replacingSources(app) { _ in GatedSources(inner: Demo.repositories(.empty, now: fixedNow).sources, gate: gate) }
        let task = Task { await sources.load() }
        await gate.untilEntered()
        task.cancel()
        gate.open()
        await task.value
        #expect(sources.groups == before)
        #expect(!sources.isEmpty)
    }

    @Test func disconnectIsOfferedOnlyForAConnectedSourceOnOwnData() async {
        let (sampleApp, sample) = await loadedSources(.sample)
        sampleApp.connections = FakeConnections()
        #expect(!sample.canDisconnect(status(.appStoreConnect, .synced)))

        let own = AppModel(ownData: Demo.repositories(.sample, now: fixedNow), clock: { fixedNow })
        let sources = SourcesModel(app: own)
        #expect(!sources.canDisconnect(status(.appStoreConnect, .synced)), "no connections repository")
        own.connections = FakeConnections()
        #expect(sources.canDisconnect(status(.appStoreConnect, .synced)))
        #expect(sources.canDisconnect(status(.appStoreConnect, .needsAction)))
        #expect(sources.canDisconnect(status(.appStoreConnect, .cached)))
        #expect(!sources.canDisconnect(status(.appStoreConnect, .notConnected)))
    }

    @Test func disconnectAsksOnceAndKeepsAFailure() async {
        let own = AppModel(ownData: Demo.repositories(.sample, now: fixedNow), clock: { fixedNow })
        let fake = FakeConnections()
        own.connections = fake
        let sources = SourcesModel(app: own)
        let revision = own.dataRevision
        await sources.disconnect(.appStoreConnect)
        #expect(fake.disconnects == [.appStoreConnect])
        #expect(sources.disconnectError == nil)
        #expect(own.dataRevision == revision + 1)

        fake.fail(with: SourceFailure("Duostore could not remove the key from the Keychain."))
        await sources.disconnect(.appStoreConnect)
        #expect(sources.disconnectError == "Duostore could not remove the key from the Keychain.")
        fake.fail(with: FakeConnections.Other())
        await sources.disconnect(.appStoreConnect)
        #expect(sources.disconnectError == SourcesModel.disconnectFailure)
        fake.fail(with: nil)
        await sources.disconnect(.appStoreConnect)
        #expect(sources.disconnectError == nil)
    }

    @Test func connectOpensTheFormOnlyForASourceThatHasOne() async {
        let (app, sources) = await loadedSources(.empty)
        app.connections = FakeConnections()
        sources.openConnect(.appStoreConnect)
        #expect(app.isConnectSheetPresented)
        #expect(app.connectSheetSource == .appStoreConnect)
        sources.openConnect(.googlePlay)
        #expect(app.connectSheetSource == nil)
    }
}
