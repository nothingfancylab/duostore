import DuostoreCore
@testable import DuostoreMCP
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = FirebaseAnalyticsFixtures
private typealias Support = SyncTestSupport

/// Firebase Analytics through `SourceSync` and the store: connecting, the Sources row, adoption on the product
/// page, MCP, storage and editing.
struct FirebaseAnalyticsSyncTests {
    private let clock = TestClock()
    private let secrets = InMemorySecretStore()

    private var query: MetricQuery {
        MetricQuery(store: .all, range: .last7Days, now: clock.now)
    }

    private func row(_ sync: SourceSync) async throws -> SourceStatus? {
        try await sync.sources().first { $0.kind == .firebaseAnalytics }
    }

    /// Firebase Analytics and App Store Connect (one app, bundle id example.app1) connected and synced once.
    private func synced(
        _ transport: ScriptedTransport, streams: Data? = Fixtures.streams(),
        snapshots: any SnapshotStore = InMemorySnapshotStore()
    ) async throws -> SourceSync {
        try secrets.save(Support.secret(), account: Support.account)
        try secrets.save(Fixtures.secret(), account: SourceKind.firebaseAnalytics.rawValue)
        Support.scriptSync(transport, Support.apps(1))
        Fixtures.scriptSync(transport, streams: streams)
        let sync = SourceSync(
            secrets: secrets,
            transport: transport,
            now: { [clock] in clock.now },
            snapshots: snapshots
        )
        await sync.start()
        await sync.stop()
        return sync
    }

    @Test func firebaseIsOfferedAndConnects() async throws {
        let transport = ScriptedTransport()
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        #expect(sync.descriptor(for: .firebaseAnalytics) == FirebaseAnalyticsConnector.descriptor)
        transport.enqueue(path: GooglePlayFixtures.tokenPath, body: GooglePlayFixtures.tokenBody())
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.testReport())
        Fixtures.scriptSync(transport)
        try await sync.connect(.firebaseAnalytics, fields: Fixtures.fields())
        #expect(await Support.eventually { await (try? row(sync))??.lastSync != nil })
        let row = try #require(try await row(sync))
        #expect(row.state == .synced)
        #expect(row.apps.isEmpty)
        #expect(row.detail == "Last pull finished without errors. " + (FirebaseAnalyticsConnector.syncNote ?? ""))
        #expect(try await sync.store.apps().isEmpty)
    }

    @Test func connectingIsRefusedWithFirebaseSentences() async throws {
        let transport = ScriptedTransport()
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        transport.enqueue(path: GooglePlayFixtures.tokenPath, body: GooglePlayFixtures.tokenBody())
        transport.enqueue(path: Fixtures.reportPath, status: 403, body: Data())
        await #expect(throws: SourceFailure(SourceError.forbidden.sentence(for: .firebaseAnalytics))) {
            try await sync.connect(.firebaseAnalytics, fields: Fixtures.fields())
        }
        await #expect(throws: FirebaseAnalyticsCredentials.measurementID) {
            try await sync.connect(.firebaseAnalytics, fields: Fixtures.fields(property: "G-1A2B3C"))
        }
        #expect(try secrets.read(account: "firebaseAnalytics") == nil)
    }

    @Test func adoptionShowsForTheAppWhoseBundleIDMatches() async throws {
        let sync = try await synced(ScriptedTransport())
        let app = try #require(try await sync.store.apps().first)
        let product = try await sync.store.product(app.id, query)
        let adoption = try #require(product.health.rows.first { $0.title == "Adoption" })
        // The app is live at 1.0 with no earlier version: 75 of 100 users.
        #expect(adoption.current == .value("75%"))
        #expect(adoption.previous == .notAvailable(from: .firebaseAnalytics))
        let rows = product.provenance["health"]?.rows ?? []
        #expect(rows.contains { $0.label == "Active users" && $0.text.hasPrefix("Last 7 days: 100 a day on average") })
        let usage = try #require(product.usage)
        #expect(usage.streamID == Fixtures.iosStream)
        #expect(usage.activeUsers.count == 7)
        #expect(usage.newUsers == 70)
        #expect(usage.sessions == 1050)
    }

    @Test func aGooglePlayAppGetsTheStreamWithItsPackageName() async throws {
        let transport = ScriptedTransport()
        try secrets.save(GooglePlayFixtures.secret(), account: SourceKind.googlePlay.rawValue)
        try secrets.save(Fixtures.secret(), account: SourceKind.firebaseAnalytics.rawValue)
        GooglePlayFixtures.scriptSync(transport, ["com.example.app": [GooglePlayFixtures.review("r1")]])
        Fixtures.scriptSync(transport)
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        await sync.start()
        await sync.stop()
        let product = try await sync.store.product(AppID(rawValue: "com.example.app"), query)
        #expect(product.usage?.streamID == Fixtures.androidStream)
        // Google Play gives no current version, so the share cannot be shown.
        #expect(product.health.rows.first { $0.title == "Adoption" }?.current
            == .notAvailable(from: .firebaseAnalytics))
        #expect(product.provenance["health"]?.rows
            .contains { $0.text.contains("Google Play gives no current") } == true)
    }

    @Test func anAppOnBothStoresHasBothStreamsAndTheStoreFilterPicks() async throws {
        let transport = ScriptedTransport()
        try secrets.save(Support.secret(), account: Support.account)
        try secrets.save(GooglePlayFixtures.secret(packages: "example.app1"), account: SourceKind.googlePlay.rawValue)
        try secrets.save(Fixtures.secret(), account: SourceKind.firebaseAnalytics.rawValue)
        Support.scriptSync(transport, Support.apps(1))
        GooglePlayFixtures.scriptSync(transport, ["example.app1": [GooglePlayFixtures.review("r1")]])
        Fixtures.scriptSync(transport, streams: Fixtures.streams(package: "example.app1"))
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        await sync.start()
        await sync.stop()
        let app = try #require(try await sync.store.apps().first)
        #expect(app.stores == [.appStore, .googlePlay])

        let all = try await sync.store.product(app.id, query)
        #expect(all.usageStreams.map(\.streamID) == [Fixtures.iosStream, Fixtures.androidStream])
        #expect(all.usageStreams.map(\.newUsers) == [70, 70])
        // Adoption stays on the iOS stream, whose versions are the App Store's.
        #expect(all.usage?.streamID == Fixtures.iosStream)
        let appStore = MetricQuery(store: .only(.appStore), range: .last7Days, now: clock.now)
        #expect(try await sync.store.product(app.id, appStore).usageStreams.map(\.platform) == ["iOS"])
        let googlePlay = MetricQuery(store: .only(.googlePlay), range: .last7Days, now: clock.now)
        let play = try await sync.store.product(app.id, googlePlay)
        #expect(play.usageStreams.map(\.platform) == ["Android"])
        // Google Play gives no version, so there is no adoption, and "Data source" is about the Android stream.
        #expect(play.usage?.streamID == Fixtures.androidStream)
        #expect(play.health.rows.last?.current == .notAvailable(from: .firebaseAnalytics))
        #expect(play.provenance["health"]?.rows.contains { $0.text.contains("Google Play gives no current") } == true)
    }

    @Test func withoutFirebaseAdoptionAsksForIt() async throws {
        let transport = ScriptedTransport()
        try secrets.save(Support.secret(), account: Support.account)
        Support.scriptSync(transport, Support.apps(1))
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        await sync.start()
        await sync.stop()
        let app = try #require(try await sync.store.apps().first)
        let product = try await sync.store.product(app.id, query)
        let adoption = try #require(product.health.rows.first { $0.title == "Adoption" })
        #expect(adoption.current == .notConnected(.firebaseAnalytics))
        #expect(product.usage == nil)
        #expect(product.usageStreams.isEmpty)
        #expect(try await sync.store.overview(query).usage == nil)
    }

    @Test func withoutStreamsNoAppIsMatchedAndTheOverviewSaysSo() async throws {
        let sync = try await synced(ScriptedTransport(), streams: nil)
        let app = try #require(try await sync.store.apps().first)
        let product = try await sync.store.product(app.id, query)
        #expect(product.health.rows.first { $0.title == "Adoption" }?
            .current == .notAvailable(from: .firebaseAnalytics))
        let usage = try #require(try await sync.store.overview(query).usage)
        #expect(usage.streamsMatched == false)
        #expect(usage.streams.map(\.app) == [nil, nil, nil])
        #expect(try await row(sync)?.detail?.contains("Google Analytics Admin API") == true)
    }

    @Test func theStoreFilterPicksStreamsByPlatform() async throws {
        let sync = try await synced(ScriptedTransport())
        let all = try #require(try await sync.store.overview(query).usage)
        #expect(all.streams.map(\.platform) == ["iOS", "Android", "web"])
        #expect(all.streams.first?.app == AppID(rawValue: Support.apps(1)[0].id))
        // Daily active users are kept per day, never added up.
        #expect(all.streams.first?.activeUsers.allSatisfy { $0.value == 100 } == true)
        let appStore = MetricQuery(store: .only(.appStore), range: .last7Days, now: clock.now)
        #expect(try await sync.store.overview(appStore).usage?.streams.map(\.platform) == ["iOS"])
    }

    @Test func mcpCarriesTheUsage() async throws {
        let sync = try await synced(ScriptedTransport())
        let docs = DocRegistry()
        let router = ToolRouter(
            repositories: sync.repositories(mcp: NoMCPRepository()), docs: docs, settings: InMemoryToolSettings(),
            activity: ActivityLog(now: { [clock] in clock.now }), isSampleData: false, now: { [clock] in clock.now }
        )
        let overview = await router.call(
            "get_overview",
            arguments: ["docHash": .string(docs.document(for: "get_overview")?.hash ?? ""), "range": "7D"],
            client: "Test"
        )
        #expect(!overview.isError, "\(overview.text)")
        let body = try JSONDecoder().decode(JSONValue.self, from: Data(overview.text.utf8))
        let usage = try #require(body["data"]?["usage"])
        #expect(usage["source"] == "firebaseAnalytics")
        #expect(usage["streamsMatched"] == .bool(true))
        let first = try #require(usage["streams"]?.arrayValue?.first)
        #expect(first["appId"] == .string(Support.apps(1)[0].id))
        #expect(first["activeUsersAverage"] == 100)
        #expect(first["newUsers"] == 70)

        let app = await router.call("get_app_metrics", arguments: [
            "docHash": .string(docs.document(for: "get_app_metrics")?.hash ?? ""),
            "appId": .string(Support.apps(1)[0].id)
        ], client: "Test")
        #expect(!app.isError, "\(app.text)")
        let appBody = try JSONDecoder().decode(JSONValue.self, from: Data(app.text.utf8))
        #expect(appBody["data"]?["usage"]?["streamId"] == .string(Fixtures.iosStream))
        let streams = try #require(appBody["data"]?["usageStreams"]?.arrayValue)
        #expect(streams.map { $0["streamId"] } == [.string(Fixtures.iosStream)])
        #expect(streams.first?["activeUsersAverage"] == 100)
        #expect(!app.text.contains(Fixtures.property))
    }

    @Test func theSnapshotIsStoredWithoutTheKeyOrPropertyAndOldFilesStillRead() async throws {
        let snapshots = InMemorySnapshotStore()
        _ = try await synced(ScriptedTransport(), snapshots: snapshots)
        let stored = try #require(snapshots.load(.firebaseAnalytics))
        #expect(stored.snapshot.firebase?.days.count == 62 * 3)
        #expect(stored.cache?.usersDays?.count == 59)
        let text = try #require(String(bytes: JSONEncoder().encode(stored), encoding: .utf8))
        #expect(!text.contains(GooglePlayFixtures.email))
        #expect(!text.contains(Fixtures.property))
        #expect(snapshots.load(.appStoreConnect)?.snapshot.bundleIDs?.values.first == "example.app1")

        // Files written before Firebase Analytics existed have none of the new keys.
        let snapshot = try oldFile(SourceSnapshot(firebase: stored.snapshot.firebase, bundleIDs: [:]),
                                   without: ["firebase", "bundleIDs"])
        let decoded = try JSONDecoder().decode(SourceSnapshot.self, from: snapshot)
        #expect(decoded.firebase == nil)
        #expect(decoded.bundleIDs == nil)
        let cache = try oldFile(ConnectorCache(usersDays: [:]), without: ["usersDays"])
        #expect(try JSONDecoder().decode(ConnectorCache.self, from: cache).usersDays == nil)
    }

    private func oldFile(_ value: some Encodable, without keys: [String]) throws -> Data {
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
        for key in keys {
            #expect(object[key] != nil)
            object[key] = nil
        }
        return try JSONSerialization.data(withJSONObject: object)
    }

    @Test func editingChangesThePropertyAndKeepsTheKey() async throws {
        let transport = ScriptedTransport()
        let sync = try await synced(transport)
        #expect(try await sync.currentValues(.firebaseAnalytics) == ["propertyID": Fixtures.property])
        let other = "987654321"
        transport.enqueue(path: GooglePlayFixtures.tokenPath, body: GooglePlayFixtures.tokenBody())
        transport.enqueue(path: "/v1beta/properties/\(other):runReport", body: Fixtures.testReport())
        try await sync.update(.firebaseAnalytics, fields: ["propertyID": other, "serviceAccountKey": "{}"])
        #expect(try await sync.currentValues(.firebaseAnalytics) == ["propertyID": other])
        let stored = try #require(try secrets.read(account: "firebaseAnalytics"))
        #expect(try JSONDecoder().decode(FirebaseAnalyticsCredentials.self, from: stored).clientEmail
            == GooglePlayFixtures.email)
        #expect(try await row(sync)?.account == "Property \(other) · \(GooglePlayFixtures.email)")

        try await sync.disconnect(.firebaseAnalytics)
        #expect(try secrets.read(account: "firebaseAnalytics") == nil)
        #expect(try await sync.store.overview(query).usage == nil)
    }

    @Test func anUnconnectedSourceSaysSo() async throws {
        let sync = SourceSync(secrets: secrets, transport: ScriptedTransport(), now: { [clock] in clock.now })
        let admob = try #require(try await sync.sources().first { $0.kind == .adMob })
        #expect(admob.detail == "Not connected.")
        #expect(sync.descriptor(for: .adMob) == AdMobConnector.descriptor)
    }
}
