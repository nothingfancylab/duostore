import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = GooglePlayFixtures

/// A Google Play app's title from its public store page. The pages here are written by hand.
struct PlayStoreTitlesTests {
    private static let package = "example.pebblemoss"
    private static let pagePath = "/store/apps/details"

    /// A store page cut down to what is read.
    private static func page(_ content: String) -> Data {
        Data(("<!doctype html><html><head><meta name=\"viewport\" content=\"width=device-width\">"
                + "<meta property=\"og:title\" content=\"\(content)\"><title>\(content)</title></head>"
                + "<body>Sample</body></html>").utf8)
    }

    private let clock = TestClock()
    private let transport = ScriptedTransport()

    @Test func theTitleIsTheOpenGraphTitleWithoutTheStoreSuffix() {
        #expect(PlayStoreTitles
            .title(fromPage: Self.page("Pebble &amp; Moss - Apps on Google Play")) == "Pebble & Moss")
        #expect(PlayStoreTitles.title(fromPage: Self.page("Moss&#39;s &#x2014; Notes - Apps on Google Play"))
            == "Moss's \u{2014} Notes")
        #expect(PlayStoreTitles.title(fromPage: Self.page("A &bogus; name - Apps on Google Play")) == "A &bogus; name")
        // Cut to the limit, then without the space the cut ends on.
        let long = String(repeating: "Moss ", count: 40)
        let cut = PlayStoreTitles.title(fromPage: Self.page(long + "- Apps on Google Play"))
        #expect(cut == String(long.prefix(PlayStoreTitles.maxTitleLength - 1)))
    }

    @Test func aPageWithoutAnAppTitleGivesNothing() {
        #expect(PlayStoreTitles.title(fromPage: Self.page("Sign in to continue")) == nil)
        #expect(PlayStoreTitles.title(fromPage: Self.page("  - Apps on Google Play")) == nil)
        #expect(PlayStoreTitles.title(fromPage: Data("<html><head><title>Not found</title></head></html>".utf8)) == nil)
        #expect(PlayStoreTitles.title(fromPage: Data([0xFF, 0xFE, 0x00])) == nil)
    }

    @Test func theRequestCarriesOnlyThePackageName() async throws {
        transport.enqueue(path: Self.pagePath, query: ["id": Self.package],
                          body: Self.page("Pebble Moss - Apps on Google Play"))
        #expect(await PlayStoreTitles(transport: transport).title(of: Self.package) == "Pebble Moss")
        let request = try #require(transport.requests.first)
        #expect(request.url?.absoluteString
            == "https://play.google.com/store/apps/details?id=example.pebblemoss&hl=en")
        #expect(request.httpMethod == "GET")
        #expect(request.allHTTPHeaderFields == ["Accept": "text/html"])
        #expect(await PlayStoreTitles(transport: transport).title(of: "not a package") == nil)
        #expect(transport.requests.count == 1)
    }

    /// Google Play connected with `playTitles` and synced once, with the store page answering `status`.
    private func synced(pageStatus status: Int) async throws -> SourceSync {
        let secrets = InMemorySecretStore()
        try secrets.save(Fixtures.secret(packages: Self.package), account: SourceKind.googlePlay.rawValue)
        Fixtures.scriptSync(transport, [Self.package: [Fixtures.review("r1")]])
        transport.enqueue(path: Self.pagePath, query: ["id": Self.package], status: status,
                          body: Self.page("Pebble Moss - Apps on Google Play"))
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now },
                              playTitles: PlayStoreTitles(transport: transport))
        await sync.start()
        await sync.stop()
        return sync
    }

    private func pageRequests() -> Int {
        transport.requests.count { $0.url?.path == Self.pagePath }
    }

    @Test func aFoundTitleNamesTheAppAndIsNotAskedForAgain() async throws {
        let sync = try await synced(pageStatus: 200)
        #expect(try await sync.store.apps().map(\.name) == ["Pebble Moss"])
        #expect(try await sync.store.apps().map(\.id.rawValue) == [Self.package])
        #expect(pageRequests() == 1)

        Fixtures.scriptSync(transport, [Self.package: []])
        try await sync.refresh()
        #expect(try await sync.store.apps().map(\.name) == ["Pebble Moss"])
        #expect(pageRequests() == 1)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aFailedTitleFetchKeepsThePackageNameAndTheSyncSucceeds() async throws {
        let sync = try await synced(pageStatus: 404)
        #expect(try await sync.store.apps().map(\.name) == [Self.package])
        let row = try #require(try await sync.sources().first { $0.kind == .googlePlay })
        #expect(row.state == .synced)
        #expect(row.lastSync != nil)

        // Unscripted this time: the transport answers 599. Asked once per sync, never a failure.
        Fixtures.scriptSync(transport, [Self.package: []])
        try await sync.refresh()
        #expect(try await sync.store.apps().map(\.name) == [Self.package])
        #expect(pageRequests() == 2)
    }

    /// App Store Connect's "App 1" (bundle ID "example.app1") and Google Play with `packages`, synced once.
    private func syncedWithAppStore(_ packages: [String]) async throws -> SourceSync {
        let secrets = InMemorySecretStore()
        try secrets.save(SyncTestSupport.secret(), account: SyncTestSupport.account)
        SyncTestSupport.scriptSync(transport, SyncTestSupport.apps(1))
        try secrets.save(Fixtures.secret(packages: packages.joined(separator: ",")),
                         account: SourceKind.googlePlay.rawValue)
        Fixtures.scriptSync(transport, Dictionary(uniqueKeysWithValues: packages.map { ($0, []) }))
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now },
                              playTitles: PlayStoreTitles(transport: transport))
        await sync.start()
        await sync.stop()
        return sync
    }

    @Test func aJoinedAppIsNotLookedUp() async throws {
        let sync = try await syncedWithAppStore(["example.app1"])
        #expect(try await sync.store.apps().map(\.name) == ["App 1"])
        #expect(pageRequests() == 0)
    }

    @Test func anAppWithoutAnAppStoreMatchStaysSeparateWithItsTitle() async throws {
        transport.enqueue(path: Self.pagePath, query: ["id": Self.package],
                          body: Self.page("Pebble Moss - Apps on Google Play"))
        let sync = try await syncedWithAppStore([Self.package])
        let apps = try await sync.store.apps()
        #expect(apps.map(\.name) == ["App 1", "Pebble Moss"])
        #expect(apps.map(\.stores) == [[.appStore], [.googlePlay]])
        #expect(pageRequests() == 1)
        #expect(transport.unscriptedRequests.isEmpty)
    }
}
