import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Support = SyncTestSupport

/// The sync itself: one at a time, cancelled by a disconnect, backing off, on a timer.
struct SourceSyncFlowTests {
    private let asc = SourceKind.appStoreConnect
    private let clock = TestClock()
    private let secrets = InMemorySecretStore()
    private let query = MetricQuery(store: .all, range: .last7Days, now: Date(timeIntervalSince1970: 1_796_119_200))

    private func make(
        _ transport: any HTTPTransport,
        sleep: (@Sendable (Duration) async throws -> Void)? = nil
    ) -> SourceSync {
        let now: @Sendable () -> Date = { [clock] in clock.now }
        guard let sleep else { return SourceSync(secrets: secrets, transport: transport, now: now) }
        return SourceSync(secrets: secrets, transport: transport, now: now, sleep: sleep)
    }

    /// Review focus 1. Held on the first app the cancelled fetch stops early (4 requests); held on the
    /// last app it finishes and its result arrives late (6 requests). Either way nothing comes back.
    @Test(arguments: [(0, 4), (1, 6)])
    func disconnectDuringASyncDropsItsResult(heldApp: Int, requests: Int) async throws {
        let transport = HoldingTransport()
        let apps = Support.apps(2)
        transport.inner.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage(apps))
        Support.scriptSync(transport.inner, apps)
        transport.hold(path: Support.reviews(apps[heldApp]))
        let sync = make(transport)
        try await sync.connect(asc, fields: Support.fields())
        #expect(await Support.eventually { transport.isHolding })

        try await sync.disconnect(asc)
        #expect(try secrets.read(account: Support.account) == nil)
        #expect(await Support.row(sync)?.state == .notConnected)

        transport.release()
        #expect(await Support.eventually { transport.inner.requests.count == requests })
        try await Task.sleep(for: .milliseconds(50))
        let row = try #require(await Support.row(sync))
        #expect(row.state == .notConnected)
        #expect(row.lastSync == nil)
        #expect(row.apps.isEmpty)
        #expect(try await sync.store.apps().isEmpty)
        #expect(try await sync.store.reviews(ReviewQuery(store: .all, view: .all)).isEmpty)
        #expect(try await sync.store.overview(query).firstSync == nil)
        #expect(try secrets.read(account: Support.account) == nil)
        #expect(transport.inner.unscriptedRequests.isEmpty)
    }

    /// A changed connection drops the running sync; whoever waits for it gets the end of the next one, never
    /// "done" for a sync that read nothing.
    @Test func aRefreshOutlivesASyncDroppedByAChangedConnection() async throws {
        try secrets.save(Support.secret(), account: Support.account)
        let transport = HoldingTransport()
        let apps = Support.apps(1)
        transport.hold(path: "/v1/apps")
        let sync = make(transport)
        let starting = Task { await sync.start() }
        #expect(await Support.eventually { transport.isHolding })
        let refresh = Task { try await sync.refresh() }
        try await Task.sleep(for: .milliseconds(50))

        // Another source is disconnected: the held sync is dropped, and a new one asks for the apps again.
        try await sync.disconnect(.googlePlay)
        Support.scriptSync(transport.inner, apps)
        Support.scriptSync(transport.inner, apps)
        transport.release()
        try await refresh.value
        await starting.value
        #expect(await Support.row(sync)?.state == .synced)
        #expect(try await sync.store.apps().count == 1)
        await sync.stop()
    }

    @Test func aRefreshEndedByStopIsNotDone() async throws {
        try secrets.save(Support.secret(), account: Support.account)
        let transport = HoldingTransport()
        transport.hold(path: "/v1/apps")
        let sync = make(transport)
        let starting = Task { await sync.start() }
        #expect(await Support.eventually { transport.isHolding })
        let refresh = Task { try await sync.refresh() }
        try await Task.sleep(for: .milliseconds(50))
        await sync.stop()
        transport.release()
        await #expect(throws: CancellationError.self) { try await refresh.value }
        await starting.value
    }

    /// Review focus 2.
    @Test func aRateLimitKeepsTheLastGoodDataAndWaits() async throws {
        try secrets.save(Support.secret(), account: Support.account)
        let transport = ScriptedTransport()
        let apps = Support.apps(7)
        Support.scriptSync(transport, apps)
        let sync = make(transport)
        await sync.start()
        let synced = clock.now
        let appsBefore = try await sync.store.apps()
        let reviewsBefore = try await sync.store.reviews(ReviewQuery(store: .all, view: .all))
        #expect(appsBefore.count == 7)

        clock.advance(minutes: 1)
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage(apps))
        for app in apps.prefix(2) {
            transport.enqueue(path: Support.versions(app), body: ASCFixtures.versionsPage([]))
            transport.enqueue(path: Support.reviews(app), body: ASCFixtures.reviewsPage(0 ..< 0))
        }
        transport.enqueue(path: Support.versions(apps[2]), status: 429, headers: ["Retry-After": "600"],
                          body: ASCFixtures.errorBody(status: "429", code: "RATE_LIMIT"))
        let sentence = "App Store Connect is limiting requests. Try again in 10 min."
        await #expect(throws: SourceFailure(sentence)) {
            try await sync.refresh()
        }
        #expect(try await sync.store.apps() == appsBefore)
        #expect(try await sync.store.reviews(ReviewQuery(store: .all, view: .all)) == reviewsBefore)
        let row = try #require(await Support.row(sync))
        #expect(row.state == .cached)
        #expect(row.detail == sentence)
        #expect(row.lastSync == synced)
        #expect(try await sync.summary(now: clock.now).anyCached)

        let seen = transport.requests.count
        clock.advance(minutes: 5)
        await #expect(throws: SourceFailure(sentence)) {
            try await sync.refresh()
        }
        #expect(transport.requests.count == seen)

        clock.advance(minutes: 6)
        Support.scriptSync(transport, apps)
        try await sync.refresh()
        #expect(await Support.row(sync)?.state == .synced)
        #expect(await Support.row(sync)?.lastSync == clock.now)
        #expect(transport.unscriptedRequests.isEmpty)
        await sync.stop()
    }

    /// Review focus 3: `fails` picks the outcome both callers must share.
    @Test(arguments: [false, true])
    func concurrentRefreshesShareOneSync(fails: Bool) async throws {
        try secrets.save(Support.secret(), account: Support.account)
        let transport = HoldingTransport()
        if fails {
            transport.inner.enqueue(path: "/v1/apps", status: 500, body: Data())
        } else {
            Support.scriptSync(transport.inner, Support.apps(2))
        }
        transport.hold(path: "/v1/apps")
        let sync = make(transport)
        let starting = Task { await sync.start() }
        #expect(await Support.eventually { transport.isHolding })
        let callers = (0 ..< 2).map { _ in
            Task { () -> String? in
                do {
                    try await sync.refresh()
                    return nil
                } catch {
                    return (error as? SourceFailure)?.message ?? "other"
                }
            }
        }
        try await Task.sleep(for: .milliseconds(50))
        transport.release()
        await starting.value
        let expected = fails ? SourceSentence.notAnswering(.appStoreConnect) : nil
        for caller in callers {
            #expect(await caller.value == expected)
        }
        #expect(Support.count(transport.inner, path: "/v1/apps") == 1)
        #expect(transport.inner.unscriptedRequests.isEmpty)
        #expect(await Support.row(sync)?.state == (fails ? .cached : .synced))
        await sync.stop()
    }

    @Test func theFirstSyncShowsItsProgress() async throws {
        try secrets.save(Support.secret(), account: Support.account)
        let transport = HoldingTransport()
        let apps = Support.apps(2)
        Support.scriptSync(transport.inner, apps)
        transport.hold(path: Support.versions(apps[1]))
        let sync = make(transport)
        let starting = Task { await sync.start() }
        #expect(await Support.eventually {
            await Support.row(sync)?.detail == "First sync in progress · 50%"
        })
        let row = try #require(await Support.row(sync))
        #expect(row.state == .synced)
        #expect(row.lastSync == nil)
        #expect(row.account == "API key · DEMOKEY01")
        #expect(try await sync.store.overview(query).firstSync?.percent == 50)
        transport.release()
        await starting.value
        #expect(await Support.row(sync)?.detail
            == "Last pull finished without errors. Add your vendor number in Sources › App Store Connect › Edit…")
        #expect(try await sync.store.overview(query).firstSync == nil)
        await sync.stop()
    }

    @Test func theTimerSyncsOnEveryTickUntilStopped() async throws {
        try secrets.save(Support.secret(), account: Support.account)
        let transport = ScriptedTransport()
        let apps = Support.apps(1)
        Support.scriptSync(transport, apps)
        let ticks = TickSleep()
        let sync = make(transport, sleep: { try await ticks.sleep($0) })
        await sync.start()
        #expect(Support.count(transport, path: "/v1/apps") == 1)
        #expect(await Support.eventually { ticks.isSleeping })

        clock.advance(minutes: 15)
        Support.scriptSync(transport, apps)
        ticks.tick()
        #expect(await Support.eventually { await Support.row(sync)?.lastSync == clock.now })
        #expect(Support.count(transport, path: "/v1/apps") == 2)

        // A failed tick is shown on the row and does not end the loop.
        #expect(await Support.eventually { ticks.isSleeping })
        transport.enqueue(path: "/v1/apps", status: 500, body: Data())
        ticks.tick()
        #expect(await Support.eventually { await Support.row(sync)?.state == .cached })
        #expect(await Support.eventually { ticks.isSleeping })

        await sync.stop()
        ticks.tick()
        try await Task.sleep(for: .milliseconds(50))
        #expect(!ticks.isSleeping)
        #expect(Support.count(transport, path: "/v1/apps") == 3)
        #expect(transport.unscriptedRequests.isEmpty)
    }
}
