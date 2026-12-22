import DuostoreCore
@testable import DuostoreMCP
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = RevenueCatFixtures
private typealias Support = SyncTestSupport

/// RevenueCat through `SourceSync` and the store: connecting, the Sources row, the overview tile, MCP,
/// storage and editing.
struct RevenueCatSyncTests {
    private let clock = TestClock()
    private let secrets = InMemorySecretStore()

    private var query: MetricQuery {
        MetricQuery(store: .all, range: .last30Days, now: clock.now)
    }

    private func row(_ sync: SourceSync) async throws -> SourceStatus? {
        try await sync.sources().first { $0.kind == .revenueCat }
    }

    /// RevenueCat connected and synced once; App Store Connect too when `withAppStore`.
    private func synced(
        _ transport: ScriptedTransport, withAppStore: Bool = false,
        snapshots: any SnapshotStore = InMemorySnapshotStore()
    ) async throws -> SourceSync {
        try secrets.save(Fixtures.secret(), account: SourceKind.revenueCat.rawValue)
        if withAppStore {
            try secrets.save(Support.secret(), account: Support.account)
            Support.scriptSync(transport, Support.apps(1))
        }
        Fixtures.scriptSync(transport)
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

    @Test func revenueCatIsOfferedAndConnects() async throws {
        let transport = ScriptedTransport()
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        #expect(sync.descriptor(for: .revenueCat) == RevenueCatConnector.descriptor)
        Fixtures.scriptSync(transport)
        Fixtures.scriptSync(transport)
        try await sync.connect(.revenueCat, fields: Fixtures.fields())

        #expect(try secrets.read(account: "revenueCat") != nil)
        #expect(await Support.eventually { await (try? row(sync))??.lastSync != nil })
        let row = try #require(try await row(sync))
        #expect(row.state == .synced)
        #expect(row.account == "Secret API key")
        #expect(row.detail == "Last pull finished without errors. "
            + "RevenueCat gives these figures for the whole project, not per app or store.")
        #expect(row.apps.isEmpty)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    /// The daily charts need a permission of their own; without it everything else syncs.
    @Test(arguments: [
        ("actives", 403, "To read daily charts, give the RevenueCat key the permission charts_metrics:charts:read."),
        ("trials", 500, "Some of RevenueCat's daily charts could not be read this time. Duostore tries again at the "
            + "next sync.")
    ])
    func chartsThatCannotBeReadKeepTheSourceSynced(chart: String, status: Int, sentence: String) async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(transport, failingCharts: [chart: status])
        try secrets.save(Fixtures.secret(), account: SourceKind.revenueCat.rawValue)
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        await sync.start()
        await sync.stop()
        let row = try #require(try await row(sync))
        #expect(row.state == .synced)
        #expect(row.detail == "Last pull finished without errors. "
            + "RevenueCat gives these figures for the whole project, not per app or store. " + sentence)
        let overview = try await sync.store.overview(query)
        #expect(overview.kpis[1].value == .value("340"))
        #expect(overview.attention.isEmpty)
    }

    @Test func connectingIsRefusedWithRevenueCatSentences() async throws {
        let cases: [(Int, String)] = [
            (401, SourceError.unauthorized.sentence(for: .revenueCat)),
            (403, SourceError.forbidden.sentence(for: .revenueCat)),
            (500, "RevenueCat is not answering. Try again later.")
        ]
        for (status, sentence) in cases {
            let transport = ScriptedTransport()
            let secrets = InMemorySecretStore()
            let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
            transport.enqueue(path: Fixtures.projectsPath, status: status, body: Data())
            await #expect(throws: SourceFailure(sentence)) {
                try await sync.connect(.revenueCat, fields: Fixtures.fields())
            }
            #expect(try secrets.read(account: "revenueCat") == nil)
        }
    }

    @Test func theTileShowsSubscribersTrialsAndMRR() async throws {
        let sync = try await synced(ScriptedTransport())
        let overview = try await sync.store.overview(query)
        let tile = try #require(overview.kpis.first { $0.title == "Active subscribers" })
        let mrr = Format.money(Money(amount: 1250, currencyCode: "USD"))
        #expect(tile.value == .value("340"))
        #expect(tile.delta == nil)
        #expect(tile.spark.isEmpty)
        #expect(tile.sub == "12 active trials · MRR \(mrr)")
        let rows = Dictionary(tile.provenance.rows.map { ($0.label, $0.text) }, uniquingKeysWith: { first, _ in first })
        #expect(rows["Source"] == "RevenueCat overview metrics, as of the last sync")
        #expect(rows["Project"] == Fixtures.projectName)
        #expect(rows["Scope"]?.hasPrefix("RevenueCat gives these for the whole project") == true)
        #expect(rows["Revenue"] == Format.money(Money(amount: 4000, currencyCode: "USD"))
            + ", gross revenue of the last 28 days, before store fees and taxes")
        #expect(rows["Updated"] == "RevenueCat computed these on Dec 1, 2026, 09:30 UTC")
        // The store tiles still ask for a store.
        #expect(overview.kpis.filter { $0.title != "Active subscribers" }.allSatisfy {
            $0.value == .notConnected(.appStoreConnect)
        })
        #expect(overview.pulse.isEmpty)
    }

    @Test func aStoreWithoutRevenueCatAsksForRevenueCat() async throws {
        let transport = ScriptedTransport()
        try secrets.save(Support.secret(), account: Support.account)
        Support.scriptSync(transport, Support.apps(1))
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        await sync.start()
        await sync.stop()
        let tile = try #require(try await sync.store.overview(query).kpis.first { $0.title == "Active subscribers" })
        #expect(tile.value == .notConnected(.revenueCat))
        #expect(tile.sub == "Needs RevenueCat")
        #expect(try await sync.store.overview(query).subscriptions == nil)
    }

    @Test func amountsUseTheDisplayCurrencyAndItsRates() async throws {
        let store = LiveStore(displayCurrency: "GBP")
        let transport = ScriptedTransport()
        Fixtures.scriptSync(transport)
        let connector = try RevenueCatConnector(
            secret: Fixtures.secret(),
            transport: transport,
            now: { [clock] in clock.now }
        )
        try await store.replace(.revenueCat, with: connector.fetch { _ in })
        let waiting = try await store.overview(query)
        #expect(waiting.kpis[1].sub == "12 active trials")
        #expect(waiting.kpis[1].provenance.rows.contains(ProvenanceRow(
            label: "Currency",
            text: "Waiting for exchange rates"
        )))
        #expect(waiting.subscriptions?.figures.first { $0.id == "mrr" }?
            .value == .waiting("Waiting for exchange rates"))

        await store.setRates(CurrencyRates(date: UTCDays.start(of: clock.now), rates: ["USD": 1.25, "GBP": 0.8]))
        let converted = try await store.overview(query)
        #expect(converted.kpis[1]
            .sub == "12 active trials · MRR \(Format.money(Money(amount: 800, currencyCode: "GBP")))")
        let figures = try #require(converted.subscriptions?.figures)
        #expect(figures.map(\.id) == ["active_subscriptions", "active_trials", "mrr", "revenue"])
        #expect(figures.map(\.value) == [.value(340), .value(12), .value(800), .value(2560)])
        #expect(figures.map(\.currency) == [nil, nil, "GBP", "GBP"])
        #expect(figures.map(\.periodDays) == [0, 0, 0, 28])
    }

    @Test func aMissingFigureIsNotAvailableNotZero() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(transport, [Fixtures.metrics[0]])
        try secrets.save(Fixtures.secret(), account: SourceKind.revenueCat.rawValue)
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        await sync.start()
        await sync.stop()
        let overview = try await sync.store.overview(query)
        #expect(overview.kpis[1].value == .notAvailable(from: .revenueCat))
        #expect(overview.kpis[1].sub == "12 active trials")
        #expect(overview.subscriptions?.figures.first { $0.id == "mrr" }?.value == .notAvailable(from: .revenueCat))
    }

    @Test func theFunnelSaysRevenueCatGivesTrialsForTheWholeProject() async throws {
        let sync = try await synced(ScriptedTransport(), withAppStore: true)
        let app = try #require(try await sync.store.apps().first)
        let product = try await sync.store.product(app.id, query)
        #expect(product.funnel.suffix(2).map(\.value) == [
            .notAvailable(from: .revenueCat),
            .notAvailable(from: .revenueCat)
        ])
        #expect(product.provenance["funnel"]?.rows.last == LiveStore.subscriptionFunnelRow)
    }

    @Test func getOverviewCarriesTheFigures() async throws {
        let sync = try await synced(ScriptedTransport())
        let docs = DocRegistry()
        let router = ToolRouter(
            repositories: sync.repositories(mcp: NoMCPRepository()), docs: docs, settings: InMemoryToolSettings(),
            activity: ActivityLog(now: { [clock] in clock.now }), isSampleData: false, now: { [clock] in clock.now }
        )
        let outcome = await router.call(
            "get_overview", arguments: ["docHash": .string(docs.document(for: "get_overview")?.hash ?? "")],
            client: "Test"
        )
        #expect(!outcome.isError, "\(outcome.text)")
        let body = try JSONDecoder().decode(JSONValue.self, from: Data(outcome.text.utf8))
        let subscriptions = try #require(body["data"]?["subscriptions"])
        #expect(subscriptions["source"] == "revenueCat")
        #expect(subscriptions["project"] == .string(Fixtures.projectName))
        #expect(subscriptions["scope"] == "project")
        let figures = try #require(subscriptions["figures"]?.arrayValue)
        #expect(figures.first == [
            "id": "active_subscriptions", "title": "Active Subscriptions", "value": ["value": 340],
            "currency": .null, "periodDays": 0
        ])
        #expect(figures.last?["currency"] == "USD")
        #expect(figures.last?["periodDays"] == 28)
        #expect(!outcome.text.contains(Fixtures.key))
    }

    @Test func theSnapshotIsStoredWithoutTheKeyAndOldFilesStillRead() async throws {
        let snapshots = InMemorySnapshotStore()
        _ = try await synced(ScriptedTransport(), snapshots: snapshots)
        let stored = try #require(snapshots.load(.revenueCat))
        #expect(stored.snapshot.subscriptions?.metrics.count == Fixtures.metrics.count)
        let file = try JSONEncoder().encode(stored)
        #expect(String(bytes: file, encoding: .utf8)?.contains(Fixtures.key) == false)

        // A snapshot written before RevenueCat existed has no "subscriptions" key.
        let old = try JSONEncoder().encode(SourceSnapshot())
        var object = try #require(try JSONSerialization.jsonObject(with: old) as? [String: Any])
        object["subscriptions"] = nil
        let decoded = try JSONDecoder().decode(
            SourceSnapshot.self,
            from: JSONSerialization.data(withJSONObject: object)
        )
        #expect(decoded.subscriptions == nil)
    }

    @Test func theDailyChartsAreStoredAndASnapshotWithoutThemStillReads() async throws {
        let snapshots = InMemorySnapshotStore()
        _ = try await synced(ScriptedTransport(), snapshots: snapshots)
        let metrics = try #require(snapshots.load(.revenueCat)?.snapshot.subscriptions)
        #expect(metrics.charts?.charts.map(\.id) == ["active_subscriptions", "active_trials", "mrr", "revenue"])
        #expect(metrics.charts?.charts.allSatisfy { $0.state == .loaded && $0.days.count == 2 } == true)
        let file = try JSONEncoder().encode(metrics)
        #expect(try JSONDecoder().decode(RevenueCatMetrics.self, from: file) == metrics)

        var older = try #require(try JSONSerialization.jsonObject(with: file) as? [String: Any])
        #expect(older.removeValue(forKey: "charts") != nil)
        let decoded = try JSONDecoder().decode(
            RevenueCatMetrics.self, from: JSONSerialization.data(withJSONObject: older)
        )
        #expect(decoded.charts == nil)
        #expect(decoded.metrics == metrics.metrics)
    }

    @Test func editingChangesTheProjectAndKeepsTheKey() async throws {
        let transport = ScriptedTransport()
        let sync = try await synced(transport)
        #expect(try await sync.currentValues(.revenueCat).isEmpty)
        transport.enqueue(path: Fixtures.overviewPath("proj5e6f7g8h"), body: Fixtures.overview())
        transport.enqueue(path: Fixtures.overviewPath("proj5e6f7g8h"), body: Fixtures.overview())
        Fixtures.scriptCharts(transport, "proj5e6f7g8h")
        try await sync.update(.revenueCat, fields: ["projectID": "proj5e6f7g8h", "apiKey": "sk_OTHERKEY0001"])
        #expect(try await sync.currentValues(.revenueCat) == ["projectID": "proj5e6f7g8h"])
        let stored = try #require(try secrets.read(account: "revenueCat"))
        #expect(try JSONDecoder().decode(RevenueCatCredentials.self, from: stored).apiKey == Fixtures.key)
        #expect(try await row(sync)?.account == "Secret API key · proj5e6f7g8h")

        try await sync.disconnect(.revenueCat)
        #expect(try secrets.read(account: "revenueCat") == nil)
        #expect(try await sync.store.overview(query).kpis[1].value == .notConnected(.revenueCat))
    }
}
