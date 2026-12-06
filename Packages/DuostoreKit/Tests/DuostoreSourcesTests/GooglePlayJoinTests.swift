import DuostoreCore
@testable import DuostoreMCP
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = GooglePlayFixtures
private typealias Support = SyncTestSupport

/// A Google Play app whose package name is an App Store app's bundle ID shows as that one app on both stores.
struct GooglePlayJoinTests {
    /// App Store Connect's "App 1" has the bundle ID "example.app1".
    private static let appStoreID = AppID(rawValue: "6400000201")

    private let clock = TestClock()
    private let secrets = InMemorySecretStore()
    private let transport = ScriptedTransport()

    /// Both stores connected and synced once; Google Play with `package` and its review r1 waiting.
    private func synced(package: String = "example.app1") async throws -> SourceSync {
        try secrets.save(Support.secret(), account: Support.account)
        Support.scriptSync(transport, Support.apps(1))
        try secrets.save(Fixtures.secret(packages: package), account: SourceKind.googlePlay.rawValue)
        Fixtures.scriptSync(transport, [package: [Fixtures.review("r1")]])
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        await sync.start()
        await sync.stop()
        return sync
    }

    @Test func theJoinedAppIsListedOnceOnBothStoresWithTheAppStoreName() async throws {
        let sync = try await synced()
        let apps = try await sync.store.apps()
        #expect(apps.map(\.id) == [Self.appStoreID])
        #expect(apps.first?.name == "App 1")
        #expect(apps.first?.stores == [.appStore, .googlePlay])

        let overview = try await sync.store.overview(MetricQuery(store: .all, range: .last30Days, now: clock.now))
        #expect(overview.pulse.map(\.app.id) == [Self.appStoreID])
        let onlyPlay = try await sync.store.overview(
            MetricQuery(store: .only(.googlePlay), range: .last30Days, now: clock.now)
        )
        #expect(onlyPlay.pulse.map(\.app.id) == [Self.appStoreID])
        #expect(onlyPlay.pulse.first?.downloads == .notAvailable(from: .googlePlay))
        #expect(onlyPlay.pulse.first?.toReply == 1)

        let rows = try await sync.sources()
        #expect(rows.first { $0.kind == .googlePlay }?.apps == [Self.appStoreID])
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func googlePlayReviewsAreListedUnderTheJoinedAppAndFilteredByStore() async throws {
        let sync = try await synced()
        let all = try await sync.store.reviews(ReviewQuery(store: .all, view: .all, app: Self.appStoreID))
        #expect(all.count == 3)
        #expect(Set(all.map(\.app)) == [Self.appStoreID])
        let play = try await sync.store.reviews(ReviewQuery(store: .only(.googlePlay), view: .all))
        #expect(play.map(\.id.rawValue) == ["example.app1/r1"])
        #expect(play.first?.app == Self.appStoreID)
        let appStore = try await sync.store.reviews(ReviewQuery(store: .only(.appStore), view: .all))
        #expect(appStore.count == 2)
        #expect(appStore.allSatisfy { $0.store == .appStore })

        let product = try await sync.store.product(
            AppID(rawValue: "example.app1"), MetricQuery(store: .all, range: .last30Days, now: clock.now)
        )
        #expect(product.app.id == Self.appStoreID)
        #expect(product.provenance["productReviews"] == LiveStore.joinedReviewsProvenance)
    }

    @Test func aReplyToAJoinedGooglePlayReviewGoesToGooglePlay() async throws {
        let sync = try await synced()
        let path = Fixtures.reviewsPath("example.app1") + "/r1:reply"
        transport.enqueue(path: path, body: Fixtures.data(["result": ["replyText": "Thanks."]]))
        let sent = try await sync.sendReply("Thanks.", to: ReviewID(rawValue: "example.app1/r1"))
        #expect(sent.state == .replied)
        #expect(sent.app == Self.appStoreID)
        #expect(sent.store == .googlePlay)
        #expect(transport.requests.count { $0.url?.path == path } == 1)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func thePackageNameIsMatchedWithoutRegardToCase() async throws {
        let sync = try await synced(package: "Example.App1")
        let apps = try await sync.store.apps()
        #expect(apps.map(\.id) == [Self.appStoreID])
        #expect(apps.first?.stores == [.appStore, .googlePlay])
    }

    @Test func disconnectingAppStoreConnectLeavesTheGooglePlayAppOnItsOwn() async throws {
        let sync = try await synced()
        try await sync.store.setPinned([Self.appStoreID])
        try await sync.disconnect(.appStoreConnect)
        let apps = try await sync.store.apps()
        #expect(apps.map(\.id.rawValue) == ["example.app1"])
        #expect(apps.first?.stores == [.googlePlay])
        #expect(apps.first?.isPinned == true)
        let reviews = try await sync.store.reviews(ReviewQuery(store: .all, view: .all))
        #expect(reviews.map(\.app.rawValue) == ["example.app1"])
        #expect(try await sync.sources().first { $0.kind == .googlePlay }?.apps == [AppID(rawValue: "example.app1")])
    }

    @Test func listAppsShowsTheJoinedAppOnce() async throws {
        let sync = try await synced()
        let docs = DocRegistry()
        let router = ToolRouter(
            repositories: sync.repositories(mcp: NoMCPRepository()), docs: docs, settings: InMemoryToolSettings(),
            activity: ActivityLog(now: { [clock] in clock.now }), isSampleData: false, now: { [clock] in clock.now }
        )
        let outcome = await router.call(
            "list_apps", arguments: .object(["docHash": .string(docs.document(for: "list_apps")?.hash ?? "")]),
            client: "Test"
        )
        #expect(!outcome.isError, "\(outcome.text)")
        let body = try JSONDecoder().decode(JSONValue.self, from: Data(outcome.text.utf8))
        let apps = try #require(body["data"]?["apps"]?.arrayValue)
        #expect(apps.count == 1)
        #expect(apps.first?["id"] == "6400000201")
        #expect(apps.first?["name"] == "App 1")
        #expect(apps.first?["stores"] == ["appStore", "googlePlay"])
    }
}
