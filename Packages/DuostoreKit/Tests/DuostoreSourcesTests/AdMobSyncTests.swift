import DuostoreCore
@testable import DuostoreMCP
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = AdMobFixtures
private typealias Support = SyncTestSupport

/// AdMob through `SourceSync` and the store: the browser sign-in, the Sources row, earnings beside net
/// revenue, the product page, MCP and storage.
struct AdMobSyncTests {
    private let clock = TestClock()
    private let secrets = InMemorySecretStore()

    private var query: MetricQuery {
        MetricQuery(store: .all, range: .last7Days, now: clock.now)
    }

    private func make(
        _ transport: ScriptedTransport, browser: BrowserSignIn? = nil,
        snapshots: any SnapshotStore = InMemorySnapshotStore()
    ) -> SourceSync {
        SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now },
                   displayCurrencies: InMemoryDisplayCurrencyStore("EUR"), snapshots: snapshots, browser: browser)
    }

    private func row(_ sync: SourceSync) async throws -> SourceStatus? {
        try await sync.sources().first { $0.kind == .adMob }
    }

    /// One ASC app (6400000201) and AdMob, synced once: 2 € and 100 impressions a day for the linked iOS app,
    /// 1 € for the Android app no connected app matches, over the last 7 days.
    private func synced(
        _ transport: ScriptedTransport = ScriptedTransport(), snapshots: any SnapshotStore = InMemorySnapshotStore()
    ) async throws -> SourceSync {
        try secrets.save(Support.secret(), account: Support.account)
        try secrets.save(Fixtures.secret(), account: SourceKind.adMob.rawValue)
        Support.scriptSync(transport, Support.apps(1))
        let days = UTCDays.days(7, endingAt: clock.now.addingTimeInterval(-86400)).map { day in
            let parts = UTCDays.calendar.dateComponents([.year, .month, .day], from: day)
            return String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        }
        Fixtures.scriptSync(transport, report: days.flatMap { day in
            [
                Fixtures.row(day, Fixtures.iosAdApp, micros: 2_000_000, impressions: 100),
                Fixtures.row(day, Fixtures.androidAdApp, micros: 1_000_000, impressions: 50, stringMicros: false)
            ]
        })
        let sync = make(transport, snapshots: snapshots)
        await sync.start()
        await sync.stop()
        return sync
    }

    // MARK: - Connecting

    @Test func connectingSignsInInTheBrowserThenSaves() async throws {
        let transport = ScriptedTransport()
        let browser = ScriptedBrowser()
        let sync = make(transport, browser: browser.signIn)
        #expect(sync.descriptor(for: .adMob) == AdMobConnector.descriptor)
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody(refresh: true))
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(path: Fixtures.accountsPath, body: Fixtures.accounts())
        transport.enqueue(path: Fixtures.accountsPath, body: Fixtures.accounts())
        transport.enqueue(path: Fixtures.appsPath, body: Fixtures.apps())
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report([]))
        Fixtures.scriptDetail(transport)
        try await sync.connect(.adMob, fields: Fixtures.fields())
        #expect(browser.pages.count == 1)
        let stored = try #require(try secrets.read(account: SourceKind.adMob.rawValue))
        let credentials = try JSONDecoder().decode(AdMobCredentials.self, from: stored)
        #expect(credentials.refreshToken == Fixtures.refreshToken)
        #expect(await Support.eventually { await (try? row(sync))??.lastSync != nil })
        let row = try #require(try await row(sync))
        #expect(row.state == .synced)
        #expect(row.account == "Google sign-in")
        #expect(row.detail == "Last pull finished without errors. " + (AdMobConnector.syncNote ?? ""))
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func nothingIsSavedWhenTheSignInCannotFinish() async throws {
        // No browser here (tests, scripted runs): refused at once, no request, no socket.
        let quiet = ScriptedTransport()
        await #expect(throws: SourceFailure(BrowserSignIn.unavailable.message)) {
            try await make(quiet).connect(.adMob, fields: Fixtures.fields())
        }
        #expect(quiet.requests.isEmpty)

        // Cancelled in the form: the cancellation comes through, nothing is saved.
        let cancelled = ScriptedBrowser(answer: .failure(CancellationError()))
        await #expect(throws: CancellationError.self) {
            try await make(ScriptedTransport(), browser: cancelled.signIn).connect(.adMob, fields: Fixtures.fields())
        }

        // Several accounts: the test read asks for the publisher id.
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody(refresh: true))
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(path: Fixtures.accountsPath, body: Fixtures.accounts([Fixtures.publisher, "pub-1"]))
        await #expect(throws: SourceFailure(AdMobConnector.severalAccounts.message)) {
            try await make(transport, browser: ScriptedBrowser().signIn).connect(.adMob, fields: Fixtures.fields())
        }
        #expect(try secrets.read(account: SourceKind.adMob.rawValue) == nil)
    }

    @Test func aRefusedDetailStillSyncs() async throws {
        try secrets.save(Fixtures.secret(), account: SourceKind.adMob.rawValue)
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(path: Fixtures.accountsPath, body: Fixtures.accounts())
        transport.enqueue(path: Fixtures.appsPath, body: Fixtures.apps())
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report([]))
        transport.enqueue(path: Fixtures.reportPath, status: 403, body: Data())
        let snapshots = InMemorySnapshotStore()
        let sync = make(transport, snapshots: snapshots)
        await sync.start()
        await sync.stop()
        #expect(try await row(sync)?.state == .synced)
        #expect(snapshots.load(.adMob)?.snapshot.adMob?.detail?.state == .notAllowed)
    }

    @Test func aRevokedSignInNeedsAction() async throws {
        let transport = ScriptedTransport()
        let sync = try await synced(transport)
        transport.enqueue(path: Fixtures.tokenPath, status: 400, body: Fixtures.errorBody("invalid_grant"))
        // The cached access token was refused, so it is refreshed, and Google says the sign-in is gone.
        transport.enqueue(path: Fixtures.accountsPath, status: 401, body: Data())
        Support.scriptSync(transport, Support.apps(1))
        _ = try? await sync.refresh()
        let row = try #require(try await row(sync))
        #expect(row.state == .needsAction)
        #expect(row.detail == "Google signed Duostore out of AdMob. Connect it again.")
        #expect(row.detail?.contains("Invented description") == false)
    }

    // MARK: - On the screens

    @Test func earningsShowBesideNetRevenueNotInIt() async throws {
        let sync = try await synced()
        let overview = try await sync.store.overview(query)
        let ads = try #require(overview.ads)
        #expect(ads.total.earnings == .value(Money(amount: 21, currencyCode: "EUR")))
        #expect(ads.total.impressions == 1050)
        #expect(ads.apps.map(\.app) == [AppID(rawValue: "6400000201"), nil, nil])
        #expect(ads.unmatchedCount == 2)
        let tile = try #require(overview.kpis.first { $0.title == "Net revenue" })
        // The tile's value stays the store's: App Store sales are not read without a vendor number.
        #expect(tile.value == .notAvailable(from: .appStoreConnect))
        let amount = Format.money(Money(amount: 21, currencyCode: "EUR"))
        #expect(tile.extras.map(\.line) == ["+ Ads ≈ \(amount)"])
        #expect(tile.note == "\(tile.sub) · + \(amount) ads (estimated)")
        let rows = tile.provenance.rows
        #expect(rows.contains { $0.label == "Ad revenue" && $0.text.contains("not in it") })
        #expect(rows.contains { $0.label == "Ad apps" && $0.text.hasPrefix("2 AdMob apps are not linked") })

        let appStore = MetricQuery(store: .only(.appStore), range: .last7Days, now: clock.now)
        #expect(try await sync.store.overview(appStore).ads?.apps.map(\.platform) == ["IOS"])

        let product = try await sync.store.product(AppID(rawValue: "6400000201"), query)
        #expect(product.ads?.earnings == .value(Money(amount: 14, currencyCode: "EUR")))
        #expect(product.ads?.impressions == 700)
        #expect(product.provenance["funnel"]?.rows.contains { $0.label == "Ad revenue" } == true)
    }

    @Test func mcpCarriesTheEarnings() async throws {
        let sync = try await synced()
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
        let ads = try #require(body["data"]?["ads"])
        let note = try #require(body["data"]?["kpis"]?.arrayValue?.first?["note"]?.stringValue)
        #expect(note.hasSuffix(" ads (estimated)"), "\(note)")
        #expect(ads["source"] == "adMob")
        #expect(ads["estimated"] == .bool(true))
        #expect(ads["earnings"]?["value"]?["currency"] == "EUR")
        #expect(ads["unmatchedApps"] == 2)
        #expect(ads["apps"]?.arrayValue?.first?["appId"] == "6400000201")

        let app = await router.call("get_app_metrics", arguments: [
            "docHash": .string(docs.document(for: "get_app_metrics")?.hash ?? ""), "appId": "6400000201"
        ], client: "Test")
        #expect(!app.isError, "\(app.text)")
        let appBody = try JSONDecoder().decode(JSONValue.self, from: Data(app.text.utf8))
        #expect(appBody["data"]?["ads"]?["impressions"] == 700)
        for text in [overview.text, app.text] {
            #expect(!text.contains(Fixtures.clientSecret))
            #expect(!text.contains(Fixtures.refreshToken))
            #expect(!text.contains(Fixtures.clientID))
        }
    }

    @Test func theSnapshotIsStoredWithoutTheClientOrTokens() async throws {
        let snapshots = InMemorySnapshotStore()
        _ = try await synced(snapshots: snapshots)
        let stored = try #require(snapshots.load(.adMob))
        #expect(stored.snapshot.adMob?.days.count == 14)
        #expect(stored.cache?.adDays != nil)
        let text = try #require(String(bytes: JSONEncoder().encode(stored), encoding: .utf8))
        for secret in [Fixtures.clientSecret, Fixtures.refreshToken, Fixtures.accessToken, Fixtures.clientID] {
            #expect(!text.contains(secret))
        }
        // A file stored before AdMob existed still reads.
        var object = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(stored.snapshot)) as? [String: Any]
        )
        object["adMob"] = nil
        let old = try JSONDecoder().decode(SourceSnapshot.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(old.adMob == nil)
    }

    @Test func editingChangesThePublisherIDAndKeepsTheSignIn() async throws {
        let transport = ScriptedTransport()
        let sync = try await synced(transport)
        #expect(try await sync.currentValues(.adMob) == ["clientID": Fixtures.clientID])
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(path: Fixtures.accountsPath, body: Fixtures.accounts())
        try await sync.update(.adMob, fields: ["publisherID": Fixtures.publisher, "clientSecret": "ignored"])
        let stored = try JSONDecoder().decode(
            AdMobCredentials.self, from: #require(try secrets.read(account: SourceKind.adMob.rawValue))
        )
        #expect(stored.publisherID == Fixtures.publisher)
        #expect(stored.clientSecret == Fixtures.clientSecret)
        #expect(stored.refreshToken == Fixtures.refreshToken)
        #expect(try await row(sync)?.account == "Google sign-in · \(Fixtures.publisher)")
    }
}
