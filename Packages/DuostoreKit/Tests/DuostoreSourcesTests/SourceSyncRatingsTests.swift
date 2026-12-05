import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Support = SyncTestSupport

/// Ratings are asked for after the store sync, only while App Store Connect is connected, and are
/// cleared by a disconnect.
struct SourceSyncRatingsTests {
    private let clock = TestClock()
    private let secrets = InMemorySecretStore()

    private func make(_ transport: ScriptedTransport) -> SourceSync {
        let now: @Sendable () -> Date = { [clock] in clock.now }
        return SourceSync(secrets: secrets, transport: transport, now: now,
                          appRatings: AppRatings(transport: transport, now: now, region: "US"))
    }

    @Test func ratingsAreAskedForOnlyWhileAppStoreConnectIsConnected() async throws {
        let transport = ScriptedTransport()
        let idle = make(transport)
        await idle.start()
        await idle.stop()
        #expect(transport.requests.isEmpty)

        try secrets.save(Support.secret(), account: Support.account)
        let apps = Support.apps(2)
        Support.scriptSync(transport, apps)
        transport.enqueue(path: RatingsFixtures.path, query: ["id": "6400000201,6400000202", "country": "us"],
                          body: RatingsFixtures.lookup([.init(id: 6_400_000_201, average: 4.5, count: 8)]))
        let sync = make(transport)
        await sync.start()
        await sync.stop()
        #expect(Support.count(transport, path: RatingsFixtures.path) == 1)
        #expect(transport.unscriptedRequests.isEmpty)
        let query = MetricQuery(store: .all, range: .last7Days, now: clock.now)
        let overview = try await sync.store.overview(query)
        #expect(overview.pulse.map(\.rating) == [4.5, nil])
        #expect(overview.kpis.last?.value == .value("4.5 ★"))

        try await sync.disconnect(.appStoreConnect)
        #expect(await sync.store.ratings == nil)
    }

    @Test func aLookupThatEndsAfterADisconnectChangesNothing() async throws {
        try secrets.save(Support.secret(), account: Support.account)
        let transport = HoldingTransport()
        Support.scriptSync(transport.inner, Support.apps(1))
        transport.inner.enqueue(path: RatingsFixtures.path, body: RatingsFixtures.lookup([
            .init(id: 6_400_000_201, average: 4.5, count: 8)
        ]))
        transport.hold(path: RatingsFixtures.path)
        let now: @Sendable () -> Date = { [clock] in clock.now }
        let held = SourceSync(secrets: secrets, transport: transport, now: now,
                              appRatings: AppRatings(transport: transport, now: now, region: "US"))
        let started = Task { await held.start() }
        #expect(await Support.eventually { transport.isHolding })
        try await held.disconnect(.appStoreConnect)
        transport.release()
        await started.value
        await held.stop()
        #expect(await held.store.ratings == nil)
        #expect(try await held.store.apps().isEmpty)
    }
}
