import CryptoKit
import DuostoreCore
@testable import DuostoreMCP
@testable import DuostoreSources
import Foundation
import Testing

private typealias Support = SyncTestSupport

/// A snapshot store whose saves always fail.
private final class RefusingSnapshotStore: SnapshotStore, @unchecked Sendable {
    struct Refused: Error {}

    private let lock = NSLock()
    private var tries = 0

    var saveCount: Int {
        lock.withLock { tries }
    }

    func load(_: SourceKind) -> StoredSource? {
        nil
    }

    func save(_: StoredSource) throws {
        lock.withLock { tries += 1 }
        throw Refused()
    }

    func delete(_: SourceKind) {}
}

/// What a launch shows from the stored snapshots, and when they are saved and deleted.
struct SourceSyncPersistenceTests {
    private let clock = TestClock()
    private let secrets = InMemorySecretStore()

    private var now: @Sendable () -> Date {
        { [clock] in clock.now }
    }

    private static let keptApp = AppSummary(
        id: AppID(rawValue: "6400000201"), name: "Kept name", tint: .lime, listings: [], isPinned: true
    )

    private func kept(lastSync: Date) -> StoredSource {
        StoredSource(kind: .appStoreConnect, lastSync: lastSync, snapshot: SourceSnapshot(apps: [Self.keptApp]))
    }

    @Test func aLaunchShowsTheStoredDataAsCachedThenTheSyncedData() async throws {
        let snapshots = InMemorySnapshotStore()
        let earlier = clock.now.addingTimeInterval(-3600)
        try snapshots.save(kept(lastSync: earlier))
        try secrets.save(Support.secret(), account: Support.account)
        let transport = HoldingTransport()
        Support.scriptSync(transport.inner, Support.apps(1))
        transport.hold(path: "/v1/apps")
        let sync = SourceSync(secrets: secrets, transport: transport, now: now, snapshots: snapshots)
        let started = Task { await sync.start() }
        #expect(await Support.eventually { transport.isHolding })

        let cached = try #require(await Support.row(sync))
        #expect(cached.state == .cached)
        #expect(cached.lastSync == earlier)
        #expect(cached.detail == SourceSync.restoredDetail)
        #expect(cached.apps == [Self.keptApp.id])
        #expect(try await sync.store.apps().map(\.name) == ["Kept name"])

        transport.release()
        await started.value
        await sync.stop()
        let synced = try #require(await Support.row(sync))
        #expect(synced.state == .synced)
        #expect(synced.lastSync == clock.now)
        #expect(try await sync.store.apps().map(\.name) == ["App 1"])
        // The pin the person set before the relaunch stays.
        #expect(try await sync.store.apps().map(\.isPinned) == [true])
        let saved = try #require(snapshots.load(.appStoreConnect))
        #expect(saved.lastSync == clock.now)
        #expect(saved.snapshot.apps.map(\.name) == ["App 1"])
    }

    @Test func overMCPARestoredSourceIsCachedWithItsStoredSyncTime() async throws {
        let snapshots = InMemorySnapshotStore()
        let earlier = clock.now.addingTimeInterval(-3600)
        try snapshots.save(kept(lastSync: earlier))
        try secrets.save(Support.secret(), account: Support.account)
        let transport = HoldingTransport()
        Support.scriptSync(transport.inner, Support.apps(1))
        transport.hold(path: "/v1/apps")
        let sync = SourceSync(secrets: secrets, transport: transport, now: now, snapshots: snapshots)
        let started = Task { await sync.start() }
        #expect(await Support.eventually { transport.isHolding })

        let docs = DocRegistry()
        let router = ToolRouter(
            repositories: sync.repositories(mcp: NoMCPRepository()), docs: docs, settings: InMemoryToolSettings(),
            activity: ActivityLog(now: now), isSampleData: false, now: now
        )
        let outcome = await router.call(
            "list_sources", arguments: .object(["docHash": .string(docs.document(for: "list_sources")?.hash ?? "")]),
            client: "Test"
        )
        #expect(!outcome.isError, "\(outcome.text)")
        let body = try JSONDecoder().decode(JSONValue.self, from: Data(outcome.text.utf8))
        let source = try #require(body["data"]?["sources"]?.arrayValue?.first { $0["kind"] == "appStoreConnect" })
        #expect(source["state"] == "cached")
        #expect(source["lastSync"]?.stringValue != nil)
        #expect(source["lastSync"] == body["freshness"]?["lastSync"])

        transport.release()
        await started.value
        await sync.stop()
    }

    @Test func aFailedFirstSyncKeepsTheStoredDataWithItsTime() async throws {
        let snapshots = InMemorySnapshotStore()
        let earlier = clock.now.addingTimeInterval(-7200)
        try snapshots.save(kept(lastSync: earlier))
        try secrets.save(Support.secret(), account: Support.account)
        let transport = ScriptedTransport()
        transport.enqueue(path: "/v1/apps", status: 500, body: Data())
        let sync = SourceSync(secrets: secrets, transport: transport, now: now, snapshots: snapshots)
        await sync.start()
        await sync.stop()
        let row = try #require(await Support.row(sync))
        #expect(row.state == .cached)
        #expect(row.lastSync == earlier)
        #expect(try await sync.store.apps().map(\.name) == ["Kept name"])
        #expect(snapshots.load(.appStoreConnect)?.lastSync == earlier)
    }

    @Test func storedDataOfASourceWithoutAKeychainItemIsDeleted() async throws {
        let snapshots = InMemorySnapshotStore()
        try snapshots.save(kept(lastSync: clock.now))
        var play = kept(lastSync: clock.now)
        play.kind = .googlePlay
        try snapshots.save(play)
        let transport = ScriptedTransport()
        let sync = SourceSync(secrets: secrets, transport: transport, now: now, snapshots: snapshots)
        await sync.start()
        await sync.stop()
        #expect(snapshots.load(.appStoreConnect) == nil)
        #expect(snapshots.load(.googlePlay) == nil)
        #expect(try await sync.store.apps().isEmpty)
        #expect(try await sync.sources().allSatisfy { $0.state == .notConnected })
        #expect(transport.requests.isEmpty)
    }

    @Test func theStoredFilesHoldNoCredential() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("duostore-secrets-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = FileSnapshotStore(directory: directory)
        let vendor = "86420975"
        var fields = Support.fields()
        fields["vendorNumber"] = vendor
        try secrets.save(ASCConnector.secret(from: fields), account: Support.account)
        try secrets.save(GooglePlayFixtures.secret(), account: SourceKind.googlePlay.rawValue)
        let transport = ScriptedTransport()
        let apps = Support.apps(1)
        Support.scriptSync(transport, apps)
        IncrementalFixtures.scriptSales(transport, days: IncrementalFixtures.salesDays(clock.now), app: apps[0])
        GooglePlayFixtures.scriptSync(transport, ["com.example.app": [GooglePlayFixtures.review("r1")]])
        let sync = SourceSync(secrets: secrets, transport: transport, now: now, snapshots: files)
        await sync.start()
        await sync.stop()
        #expect(transport.unscriptedRequests.isEmpty)

        let appStore = try String(contentsOf: files.fileURL(.appStoreConnect), encoding: .utf8)
        let play = try String(contentsOf: files.fileURL(.googlePlay), encoding: .utf8)
        #expect(appStore.contains("App 1"))
        #expect(play.contains("Works well offline."))
        let pemLines = (fields["privateKey"] ?? "") + "\n" + GooglePlayFixtures.pem
        let needles = pemLines.split(separator: "\n").map(String.init).filter { $0.count >= 16 }
            + [fields["issuerID"] ?? "", fields["keyID"] ?? "", vendor, GooglePlayFixtures.email,
               GooglePlayFixtures.accessToken, "API key", "Service account"]
        #expect(needles.count > 4)
        for needle in needles {
            for text in [appStore, play] {
                #expect(!text.contains(needle))
                #expect(!text.contains(needle.replacingOccurrences(of: "/", with: "\\/")))
            }
        }
    }

    @Test func aFailedSaveNeverFailsTheSync() async throws {
        let snapshots = RefusingSnapshotStore()
        try secrets.save(Support.secret(), account: Support.account)
        let transport = ScriptedTransport()
        Support.scriptSync(transport, Support.apps(1))
        let sync = SourceSync(secrets: secrets, transport: transport, now: now, snapshots: snapshots)
        await sync.start()
        await sync.stop()
        #expect(snapshots.saveCount == 1)
        #expect(await Support.row(sync)?.state == .synced)
        Support.scriptSync(transport, Support.apps(1))
        try await sync.refresh()
        #expect(snapshots.saveCount == 2)
        #expect(await Support.row(sync)?.state == .synced)
    }

    @Test func editingKeepsTheStoredDataAndDisconnectingDeletesIt() async throws {
        let snapshots = InMemorySnapshotStore()
        try secrets.save(Support.secret(), account: Support.account)
        let transport = ScriptedTransport()
        Support.scriptSync(transport, Support.apps(1))
        let sync = SourceSync(secrets: secrets, transport: transport, now: now, snapshots: snapshots)
        await sync.start()
        await sync.stop()
        let saved = try #require(snapshots.load(.appStoreConnect))

        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage(Support.apps(1)))
        try await sync.update(.appStoreConnect, fields: ["vendorNumber": ""])
        #expect(snapshots.load(.appStoreConnect)?.snapshot == saved.snapshot)

        try await sync.disconnect(.appStoreConnect)
        #expect(snapshots.load(.appStoreConnect) == nil)
        #expect(try secrets.read(account: Support.account) == nil)
    }

    @Test func aDisconnectThatCannotRemoveTheKeyKeepsTheStoredData() async throws {
        let snapshots = InMemorySnapshotStore()
        let failing = FailingSecretStore()
        try failing.save(Support.secret(), account: Support.account)
        let transport = ScriptedTransport()
        Support.scriptSync(transport, Support.apps(1))
        let sync = SourceSync(secrets: failing, transport: transport, now: now, snapshots: snapshots)
        await sync.start()
        await sync.stop()
        failing.failsDelete = true
        await #expect(throws: SourceFailure(SourceSync.keychainDelete)) {
            try await sync.disconnect(.appStoreConnect)
        }
        #expect(snapshots.load(.appStoreConnect) != nil)
    }

    @Test func connectingAgainReplacesTheStoredData() async throws {
        let snapshots = InMemorySnapshotStore()
        try secrets.save(Support.secret(), account: Support.account)
        let transport = ScriptedTransport()
        Support.scriptSync(transport, Support.apps(1))
        let sync = SourceSync(secrets: secrets, transport: transport, now: now, snapshots: snapshots)
        await sync.start()
        await sync.stop()
        #expect(snapshots.load(.appStoreConnect) != nil)

        // Only the connection test is scripted, so the sync after it fails and saves nothing.
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage(Support.apps(1)))
        try await sync.connect(.appStoreConnect, fields: Support.fields())
        #expect(snapshots.load(.appStoreConnect) == nil)
        #expect(await Support.eventually { await Support.row(sync)?.state == .cached })
        #expect(snapshots.load(.appStoreConnect) == nil)
    }

    @Test func aSentReplyIsKeptAcrossALaunch() async throws {
        let snapshots = InMemorySnapshotStore()
        try secrets.save(Support.secret(), account: Support.account)
        let transport = ScriptedTransport()
        let apps = Support.apps(1)
        Support.scriptSync(transport, apps)
        let sync = SourceSync(secrets: secrets, transport: transport, now: now, snapshots: snapshots)
        await sync.start()
        await sync.stop()
        let waiting = try #require(try await sync.store.reviews(ReviewQuery(store: .all, view: .all))
            .first { $0.state == .needsReply })
        transport.enqueue(path: "/v1/customerReviewResponses", status: 201,
                          body: ASCFixtures.data(["data": ["id": "response-0"]]))
        _ = try await sync.sendReply("Thank you.", to: waiting.id)
        let saved = try #require(snapshots.load(.appStoreConnect))
        #expect(saved.sentReplies[waiting.id]?.text == "Thank you.")
        #expect(saved.snapshot.reviews.first { $0.id == waiting.id }?.state == .replied)
    }
}
