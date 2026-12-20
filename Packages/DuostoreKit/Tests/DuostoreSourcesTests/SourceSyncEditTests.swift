import DuostoreCore
@testable import DuostoreMCP
@testable import DuostoreSources
import Foundation
import Testing

private typealias Support = SyncTestSupport

/// Editing a connected source through `SourceSync`, and what is said while the vendor number is missing.
struct SourceSyncEditTests {
    private static let vendorNote = "Add your vendor number in Sources › App Store Connect › Edit…"

    private let asc = SourceKind.appStoreConnect
    private let clock = TestClock()
    private let query = MetricQuery(store: .all, range: .last7Days, now: Date(timeIntervalSince1970: 1_796_119_200))

    /// App Store Connect connected without a vendor number and synced once with one app.
    private func synced(
        _ transport: ScriptedTransport, secrets: any SecretStore = InMemorySecretStore()
    ) async throws -> SourceSync {
        try secrets.save(Support.secret(), account: Support.account)
        Support.scriptSync(transport, Support.apps(1))
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        await sync.start()
        await sync.stop()
        return sync
    }

    @Test func withoutAVendorNumberTheRowAndTheOverviewSayWhatToDo() async throws {
        let sync = try await synced(ScriptedTransport())
        let row = try #require(await Support.row(sync))
        #expect(row.detail == "Last pull finished without errors. \(Self.vendorNote)")

        let overview = try await sync.store.overview(query)
        let item = try #require(overview.attention.first { $0.id == "sales-vendor-number" })
        #expect(item.title == "Add your vendor number to see downloads and revenue")
        #expect(item.detail == "Sources › App Store Connect › Edit…")
        #expect(item.target == .sources)
        #expect(item.editsSource == .appStoreConnect)
        // Only when the App Store is in the filter.
        let play = MetricQuery(store: .only(.googlePlay), range: .last7Days, now: query.now)
        #expect(try await sync.store.overview(play).attention.allSatisfy { $0.id != "sales-vendor-number" })
    }

    @Test func listSourcesCarriesTheSameNote() async throws {
        let sync = try await synced(ScriptedTransport())
        let docs = DocRegistry()
        let router = ToolRouter(
            repositories: sync.repositories(mcp: NoMCPRepository()), docs: docs, settings: InMemoryToolSettings(),
            activity: ActivityLog(now: { [clock] in clock.now }), isSampleData: false, now: { [clock] in clock.now }
        )
        let arguments = JSONValue.object(["docHash": .string(docs.document(for: "list_sources")?.hash ?? "")])
        let outcome = await router.call("list_sources", arguments: arguments, client: "Test")
        #expect(!outcome.isError)
        let body = try JSONDecoder().decode(JSONValue.self, from: Data(outcome.text.utf8))
        let row = try #require(body["data"]?["sources"]?.arrayValue?.first { $0["kind"] == "appStoreConnect" })
        #expect(row["detail"]?.stringValue?.contains(Self.vendorNote) == true)
        #expect(docs.document(for: "list_sources")?.text.contains("vendor number") == true)
    }

    @Test func theFormShowsTheStoredIdsAndNoKey() async throws {
        let sync = try await synced(ScriptedTransport())
        let values = try await sync.currentValues(asc)
        #expect(values == ["issuerID": "00000000-0000-0000-0000-000000000000", "keyID": "DEMOKEY01"])
        await #expect(throws: SourceFailure("Google Play is not connected.")) {
            _ = try await sync.currentValues(.googlePlay)
        }
    }

    @Test func savingReplacesTheKeychainItemAndSyncsWithTheNewValue() async throws {
        let transport = ScriptedTransport()
        let secrets = InMemorySecretStore()
        let sync = try await synced(transport, secrets: secrets)
        let before = try #require(await Support.row(sync))
        // The test read, then the sync: apps, then the first sales report, which this key may not read.
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage(Support.apps(1)))
        Support.scriptSync(transport, Support.apps(1))
        transport.enqueue(path: SalesFixtures.path, status: 403, body: Data())

        try await sync.update(asc, fields: ["vendorNumber": "80000001", "keyID": "OTHERKEY1"])

        let stored = try #require(try secrets.read(account: Support.account))
        let credentials = try JSONDecoder().decode(ASCCredentials.self, from: stored)
        #expect(credentials.vendorNumber == "80000001")
        #expect(credentials.keyID == "DEMOKEY01", "only editable fields change")
        // The data and the last sync stay while the new connection syncs: no first-sync progress.
        #expect(try await sync.store.overview(query).firstSync == nil)
        #expect(await Support.row(sync)?.apps == before.apps)
        #expect(await Support
            .eventually { await Support.row(sync)?.detail?.contains("Admin, Finance or Sales") == true })
        #expect(Support.count(transport, path: SalesFixtures.path) == 1)
        let overview = try await sync.store.overview(query)
        #expect(overview.attention.contains { $0.id == "sales-not-allowed" })
        #expect(!overview.attention.contains { $0.id == "sales-vendor-number" })
    }

    @Test(arguments: [
        (["vendorNumber": "8000-0001"], 0, "The vendor number has digits only."),
        (["vendorNumber": "80000001"], 401, SourceError.unauthorized.sentence)
    ])
    func aFailureLeavesTheOldConnectionUntouched(fields: [String: String], status: Int, sentence: String) async throws {
        let transport = ScriptedTransport()
        let secrets = InMemorySecretStore()
        let sync = try await synced(transport, secrets: secrets)
        let stored = try secrets.read(account: Support.account)
        let before = try #require(await Support.row(sync))
        let requests = transport.requests.count
        if status != 0 {
            transport.enqueue(path: "/v1/apps", status: status, body: Data())
        }

        await #expect(throws: SourceFailure(sentence)) { try await sync.update(asc, fields: fields) }

        #expect(try secrets.read(account: Support.account) == stored)
        #expect(await Support.row(sync) == before)
        #expect(transport.requests.count == requests + (status == 0 ? 0 : 1))
        #expect(try await sync.store.apps().count == 1)
    }

    @Test func aKeychainThatRefusesTheSaveKeepsTheOldItem() async throws {
        let transport = ScriptedTransport()
        let secrets = FailingSecretStore()
        let sync = try await synced(transport, secrets: secrets)
        let stored = try secrets.read(account: Support.account)
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage(Support.apps(1)))
        secrets.failsSave = true

        await #expect(throws: SourceFailure(SourceSentence.keychainSave)) {
            try await sync.update(asc, fields: ["vendorNumber": "80000001"])
        }
        #expect(try secrets.read(account: Support.account) == stored)
        #expect(await Support.row(sync)?.detail == "Last pull finished without errors. \(Self.vendorNote)")
    }

    @Test func aSourceThatIsNotConnectedCannotBeEdited() async throws {
        let sync = SourceSync(
            secrets: InMemorySecretStore(),
            transport: ScriptedTransport(),
            now: { [clock] in clock.now }
        )
        await #expect(throws: SourceFailure("App Store Connect is not connected.")) {
            try await sync.update(asc, fields: ["vendorNumber": "80000001"])
        }
    }

    @Test func aGooglePlayPackageTheAccountCannotSeeIsRefusedByName() async throws {
        let transport = ScriptedTransport()
        let secrets = InMemorySecretStore()
        try secrets.save(GooglePlayFixtures.secret(), account: SourceKind.googlePlay.rawValue)
        GooglePlayFixtures.scriptSync(transport, ["com.example.app": [GooglePlayFixtures.review("r1")]])
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        await sync.start()
        await sync.stop()
        let stored = try secrets.read(account: SourceKind.googlePlay.rawValue)
        #expect(try await sync.currentValues(.googlePlay) == ["packageNames": "com.example.app", "reportsAddress": ""])
        transport.enqueue(path: GooglePlayFixtures.tokenPath, body: GooglePlayFixtures.tokenBody())
        transport.enqueue(path: GooglePlayFixtures.reviewsPath("com.example.app"), body: GooglePlayFixtures.page([]))
        transport.enqueue(path: GooglePlayFixtures.reviewsPath("com.example.other"), status: 404, body: Data())

        await #expect(throws: GooglePlayConnector.unknownPackage("com.example.other")) {
            try await sync.update(.googlePlay, fields: ["packageNames": "com.example.app com.example.other"])
        }
        #expect(try secrets.read(account: SourceKind.googlePlay.rawValue) == stored)
    }
}
