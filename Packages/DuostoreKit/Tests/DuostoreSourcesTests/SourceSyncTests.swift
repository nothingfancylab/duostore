import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Support = SyncTestSupport

/// Connecting, disconnecting and what the Sources row says.
struct SourceSyncTests {
    private let asc = SourceKind.appStoreConnect
    private let clock = TestClock()
    private let secrets = InMemorySecretStore()

    private func make(_ transport: any HTTPTransport, secrets: (any SecretStore)? = nil) -> SourceSync {
        SourceSync(secrets: secrets ?? self.secrets, transport: transport, now: { [clock] in clock.now })
    }

    @Test func aBadKeyIsRefusedBeforeAnyRequest() async throws {
        let transport = ScriptedTransport()
        let sync = make(transport)
        await #expect(throws: SourceFailure(SourceError.invalidKey.sentence)) {
            try await sync.connect(asc, fields: Support.fields(key: "not a key"))
        }
        #expect(transport.requests.isEmpty)
        #expect(try secrets.read(account: Support.account) == nil)
        #expect(await Support.row(sync)?.state == .notConnected)
    }

    @Test func aKeyTheServerRefusesIsNotSaved() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(
            path: "/v1/apps",
            status: 401,
            body: ASCFixtures.errorBody(status: "401", code: "NOT_AUTHORIZED")
        )
        let sync = make(transport)
        await #expect(throws: SourceFailure(SourceError.unauthorized.sentence)) {
            try await sync.connect(asc, fields: Support.fields())
        }
        #expect(try secrets.read(account: Support.account) == nil)
        #expect(await Support.row(sync)?.state == .notConnected)
        #expect(transport.requests.count == 1)
    }

    @Test func withoutANetworkConnectFailsAsOffline() async throws {
        let sync = make(RefusingTransport())
        await #expect(throws: SourceFailure(SourceError.offline.sentence)) {
            try await sync.connect(asc, fields: Support.fields())
        }
        #expect(try secrets.read(account: Support.account) == nil)
    }

    @Test func onlyKnownSourcesCanBeConnected() async {
        let sync = make(ScriptedTransport())
        #expect(sync.descriptor(for: asc)?.fields.count == 4)
        #expect(sync.descriptor(for: .googlePlay)?.fields.count == 2)
        #expect(sync.descriptor(for: .revenueCat)?.fields.count == 2)
        #expect(sync.descriptor(for: .adMob)?.fields.count == 3)
        #expect(sync.descriptor(for: .appleSearchAds) == nil)
        await #expect(throws: SourceFailure("Apple Search Ads cannot be connected in this version.")) {
            try await sync.connect(.appleSearchAds, fields: [:])
        }
    }

    @Test func connectSavesTheKeyAndSyncs() async throws {
        let transport = ScriptedTransport()
        let apps = Support.apps(2)
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage(apps))
        Support.scriptSync(transport, apps)
        let sync = make(transport)
        var updates = await sync.updates().makeAsyncIterator()
        try await sync.connect(asc, fields: Support.fields())
        #expect(try secrets.read(account: "appStoreConnect") != nil)
        #expect(await updates.next() != nil)
        #expect(await Support.eventually { await Support.row(sync)?.lastSync != nil })
        let row = try #require(await Support.row(sync))
        #expect(row.state == .synced)
        #expect(row.account == "API key · DEMOKEY01")
        #expect(row.apps == apps.map { AppID(rawValue: $0.id) })
        #expect(row.lastSync == clock.now)
        // Connected without a vendor number: the row says where to add it.
        #expect(row.detail
            == "Last pull finished without errors. Add your vendor number in Sources › App Store Connect › Edit…")
        #expect(try await sync.store.apps().count == 2)
        #expect(try await sync.store.needsReplyCount(.all) == 4)
        let summary = try await sync.summary(now: clock.now)
        #expect(summary.anyConnected)
        #expect(summary.oldestSync == clock.now)
        let others = try await sync.sources().filter { $0.kind != asc }
        #expect(others.count == SourceKind.allCases.count - 1)
        #expect(others.allSatisfy { $0.state == .notConnected })
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func connectingAgainReplacesTheConnection() async throws {
        let transport = ScriptedTransport()
        let apps = Support.apps(1)
        for _ in 0 ..< 2 {
            transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage(apps))
            Support.scriptSync(transport, apps)
        }
        let sync = make(transport)
        try await sync.connect(asc, fields: Support.fields())
        #expect(await Support.eventually { await Support.row(sync)?.lastSync != nil })
        var other = Support.fields()
        other["keyID"] = "DEMOKEY02"
        try await sync.connect(asc, fields: other)
        #expect(await Support.eventually {
            let row = await Support.row(sync)
            return row?.account == "API key · DEMOKEY02" && row?.lastSync != nil
        })
        #expect(try await sync.store.apps().count == 1)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aKeychainThatRefusesTheSaveLeavesNothingConnected() async throws {
        let failing = FailingSecretStore()
        failing.failsSave = true
        let transport = ScriptedTransport()
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage([]))
        let sync = make(transport, secrets: failing)
        await #expect(throws: SourceFailure("Duostore could not save the key in the Keychain.")) {
            try await sync.connect(asc, fields: Support.fields())
        }
        #expect(await Support.row(sync)?.state == .notConnected)
        #expect(transport.requests.count == 1)
    }

    @Test func aStoredKeyIsUsedAtStart() async throws {
        try secrets.save(Support.secret(), account: Support.account)
        let transport = ScriptedTransport()
        Support.scriptSync(transport, Support.apps(3))
        let sync = make(transport)
        await sync.start()
        let row = try #require(await Support.row(sync))
        #expect(row.state == .synced)
        #expect(row.lastSync == clock.now)
        #expect(row.apps.count == 3)
        #expect(transport.unscriptedRequests.isEmpty)
        await sync.stop()
    }

    @Test func nothingStoredMeansNothingConnectedAndNoRequest() async throws {
        let transport = ScriptedTransport()
        let sync = make(transport)
        await sync.start()
        #expect(await Support.row(sync)?.state == .notConnected)
        #expect(try await sync.summary(now: clock.now).anyConnected == false)
        try await sync.refresh()
        #expect(transport.requests.isEmpty)
        await sync.stop()
    }

    @Test func aStoredItemThatDoesNotDecodeNeedsAction() async throws {
        try secrets.save(Data("junk".utf8), account: Support.account)
        let transport = ScriptedTransport()
        let sync = make(transport)
        await sync.start()
        let sentence = "Duostore could not read the key from the Keychain. Connect again."
        let row = try #require(await Support.row(sync))
        #expect(row.state == .needsAction)
        #expect(row.detail == sentence)
        #expect(row.account == nil)
        #expect(try await sync.summary(now: clock.now).anyConnected)
        await #expect(throws: SourceFailure(sentence)) {
            try await sync.refresh()
        }
        #expect(transport.requests.isEmpty)
        try await sync.disconnect(asc)
        #expect(await Support.row(sync)?.state == .notConnected)
        #expect(try secrets.read(account: Support.account) == nil)
        await sync.stop()
    }

    @Test func aKeychainThatRefusesTheDeleteKeepsTheConnection() async throws {
        let failing = FailingSecretStore()
        try failing.inner.save(Support.secret(), account: Support.account)
        let transport = ScriptedTransport()
        Support.scriptSync(transport, Support.apps(2))
        let sync = make(transport, secrets: failing)
        await sync.start()
        failing.failsDelete = true
        await #expect(throws: SourceFailure("Duostore could not remove the key from the Keychain.")) {
            try await sync.disconnect(asc)
        }
        #expect(await Support.row(sync)?.state == .synced)
        #expect(try await sync.store.apps().count == 2)
        await sync.stop()
    }

    @Test func aForbiddenKeyNeedsActionAndKeepsTheData() async throws {
        try secrets.save(Support.secret(), account: Support.account)
        let transport = ScriptedTransport()
        Support.scriptSync(transport, Support.apps(2))
        let sync = make(transport)
        await sync.start()
        let synced = clock.now
        clock.advance(minutes: 3)
        transport.enqueue(
            path: "/v1/apps",
            status: 403,
            body: ASCFixtures.errorBody(status: "403", code: "FORBIDDEN_ERROR")
        )
        await #expect(throws: SourceFailure(SourceError.forbidden.sentence)) {
            try await sync.refresh()
        }
        let row = try #require(await Support.row(sync))
        #expect(row.state == .needsAction)
        #expect(row.detail == SourceError.forbidden.sentence)
        #expect(row.lastSync == synced)
        #expect(row.apps.count == 2)
        #expect(try await sync.store.apps().count == 2)
        await sync.stop()
    }
}
