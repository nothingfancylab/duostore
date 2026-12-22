import DuostoreCore
@testable import DuostoreMCP
@testable import DuostoreSources
import Foundation
import Testing

/// The MCP tools over a synced App Store Connect account: live freshness, real values, and
/// "not available" for everything the source does not give.
struct LiveDataToolTests {
    private let clock = TestClock()
    private let docs = DocRegistry()

    private func synced(_ scripted: ScriptedTransport? = nil) async throws -> (ToolRouter, InMemoryToolSettings) {
        let secrets = InMemorySecretStore()
        try secrets.save(SyncTestSupport.secret(), account: SyncTestSupport.account)
        let transport = scripted ?? ScriptedTransport()
        if scripted == nil {
            SyncTestSupport.scriptSync(transport, SyncTestSupport.apps(2))
        }
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        await sync.start()
        await sync.stop()
        let settings = InMemoryToolSettings()
        let router = ToolRouter(
            repositories: sync.repositories(mcp: NoMCPRepository()), docs: docs, settings: settings,
            activity: ActivityLog(now: { [clock] in clock.now }), isSampleData: false, now: { [clock] in clock.now }
        )
        return (router, settings)
    }

    private func call(
        _ router: ToolRouter, _ tool: String, _ arguments: [String: JSONValue] = [:]
    ) async -> ToolOutcome {
        var all = arguments
        all["docHash"] = .string(docs.document(for: tool)?.hash ?? "")
        return await router.call(tool, arguments: .object(all), client: "Test")
    }

    private func body(_ outcome: ToolOutcome) throws -> JSONValue {
        #expect(!outcome.isError, "\(outcome.text)")
        return try JSONDecoder().decode(JSONValue.self, from: Data(outcome.text.utf8))
    }

    @Test func sourcesAndFreshnessAreLive() async throws {
        let (router, _) = try await synced()
        let result = try await body(call(router, "list_sources"))
        let syncTime = Encode.date(clock.now)
        #expect(result["freshness"] == ["mode": "live", "lastSync": syncTime])
        let sources = try #require(result["data"]?["sources"]?.arrayValue)
        #expect(sources.count == SourceKind.allCases.count)
        let connected = try #require(sources.first { $0["kind"]?.stringValue == "appStoreConnect" })
        #expect(connected["state"]?.stringValue == "synced")
        #expect(connected["lastSync"] == syncTime)
        for other in sources where other["kind"]?.stringValue != "appStoreConnect" {
            #expect(other["state"]?.stringValue == "notConnected")
        }
    }

    @Test func appsAndReviewsComeFromTheAccount() async throws {
        let (router, _) = try await synced()
        let apps = try await body(call(router, "list_apps"))
        #expect(apps["data"]?["apps"]?.arrayValue?.compactMap { $0["name"]?.stringValue } == ["App 1", "App 2"])
        let reviews = try await body(call(router, "list_reviews"))
        #expect(reviews["freshness"]?["mode"]?.stringValue == "live")
        let list = try #require(reviews["data"]?["reviews"]?.arrayValue)
        #expect(list.count == 4)
        for review in list {
            #expect(review["version"] == .null)
            #expect(review["language"] == .null)
            #expect(review["store"]?.stringValue == "appStore")
        }
        #expect(try await body(call(router, "list_saved_replies"))["data"]?["savedReplies"]?.arrayValue?
            .isEmpty == true)
    }

    @Test func metricsTheSourceDoesNotGiveSaySo() async throws {
        let (router, _) = try await synced()
        let absent: JSONValue = ["value": .null, "reason": "not_available_from_source", "source": "appStoreConnect"]
        let overview = try await body(call(router, "get_overview"))
        let kpis = try #require(overview["data"]?["kpis"]?.arrayValue)
        #expect(kpis.count == 4)
        #expect(kpis[0]["value"] == absent)
        #expect(kpis[1]["value"] == ["value": .null, "reason": "not_connected", "source": "revenueCat"])
        #expect(kpis[2]["value"] == absent)
        #expect(overview["data"]?["subscriptions"] == .null)
        // No ratings reader in this sync: the rating tile waits.
        #expect(kpis.last?["value"] == ["value": .null, "reason": "waiting", "note": "Waiting for ratings"])
        #expect(kpis.last?["deltaFraction"] == .null)
        #expect(overview["data"]?["currency"] == ["display": "USD", "ratesDate": .null])
        let pulse = try #require(overview["data"]?["pulse"]?.arrayValue)
        #expect(pulse.count == 2)
        for row in pulse {
            #expect(row["netRevenue"] == absent)
            #expect(row["downloads"] == absent)
            #expect(row["rating"] == .null)
            #expect(row["reviewsToReply"]?.intValue == 2)
        }
        let appID = SyncTestSupport.apps(1)[0].id
        let metrics = try await body(call(router, "get_app_metrics", ["appId": .string(appID)]))
        let data = try #require(metrics["data"])
        #expect(data["health"]?["current"]?.stringValue == "1.0")
        #expect(data["health"]?["previous"] == .null)
        #expect(data["funnel"]?.arrayValue?.allSatisfy { $0["value"] == absent } == true)
        #expect(data["traffic"]?.arrayValue?.isEmpty == true)
        #expect(data["countries"]?.arrayValue?.isEmpty == true)
        #expect(data["reviewsWaiting"]?.intValue == 2)
    }

    @Test func appMetricsSayWhichPagesWereViewed() async throws {
        let app = SyncTestSupport.apps(1)[0]
        func line(_ type: String, _ counts: String) -> AnalyticsFixtures.Line {
            AnalyticsFixtures.Line(date: "2026-11-29", event: "Page view", source: "App Store search",
                                   counts: counts, appID: app.id, pageType: type)
        }
        let transport = ScriptedTransport()
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage([app]))
        transport.enqueue(path: SyncTestSupport.versions(app), body: ASCFixtures.versionsPage([]))
        transport.enqueue(path: SyncTestSupport.reviews(app), body: ASCFixtures.reviewsPage(0 ..< 0))
        AnalyticsFixtures.scriptLoaded(transport, appID: app.id, files: [
            ("2026-11-30", [line("Store sheet", "3"), line("Product page", "8")])
        ])
        let (router, _) = try await synced(transport)
        let result = try await body(call(router, "get_app_metrics", ["appId": .string(app.id)]))
        #expect(result["data"]?["analytics"]?["pageTypes"] == [
            ["pageType": "Product page", "pageViews": 8, "sources": [["source": "App Store search", "pageViews": 8]]],
            ["pageType": "Store sheet", "pageViews": 3, "sources": [["source": "App Store search", "pageViews": 3]]]
        ])
    }

    @Test func aReplyIsPostedToTheSourceAndComesBackAsReplied() async throws {
        let secrets = InMemorySecretStore()
        try secrets.save(SyncTestSupport.secret(), account: SyncTestSupport.account)
        let transport = ScriptedTransport()
        SyncTestSupport.scriptSync(transport, SyncTestSupport.apps(1))
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        await sync.start()
        await sync.stop()
        let settings = InMemoryToolSettings()
        let router = ToolRouter(
            repositories: sync.repositories(mcp: NoMCPRepository()), docs: docs, settings: settings,
            activity: ActivityLog(now: { [clock] in clock.now }), isSampleData: false, now: { [clock] in clock.now }
        )
        let arguments: [String: JSONValue] = ["reviewId": "review-0", "text": "Thank you"]
        // Off until the owner turns it on: nothing is sent.
        #expect(await call(router, "reply_to_review", arguments).isError)
        #expect(SyncTestSupport.count(transport, path: "/v1/customerReviewResponses") == 0)

        try await settings.setOn("reply_to_review", true)
        transport.enqueue(path: "/v1/customerReviewResponses", status: 201, body: Data("{}".utf8))
        let result = try await body(call(router, "reply_to_review", arguments))
        #expect(result["data"]?["review"]?["state"]?.stringValue == "replied")
        #expect(result["data"]?["review"]?["reply"]?["text"]?.stringValue == "Thank you")
        #expect(SyncTestSupport.count(transport, path: "/v1/customerReviewResponses") == 1)

        // A second reply to the same review is refused with the source's sentence and sends nothing.
        let again = await call(router, "reply_to_review", arguments)
        #expect(again.isError)
        #expect(again.text == SourceSync.alreadyReplied)
        #expect(SyncTestSupport.count(transport, path: "/v1/customerReviewResponses") == 1)
    }

    @Test func revenueAndCountriesAreInTheDisplayCurrency() async throws {
        let app = AppID(rawValue: "6400000001")
        let day = try #require(UTCDays.calendar.date(from: DateComponents(year: 2026, month: 11, day: 30)))
        let store = LiveStore(displayCurrency: "GBP")
        await store.replace(.appStoreConnect, with: SourceSnapshot(
            apps: [AppSummary(id: app, name: "Plumeroot", tint: .lime, listings: [], isPinned: true)],
            sales: [SalesEntry(day: day, app: app, country: "US", kind: .download, units: 2, proceeds: 10,
                               currency: "USD")],
            salesState: .loaded
        ))
        try await store.setRates(ECBRatesParser.parse(RatesFixtures.file()))
        let router = ToolRouter(
            repositories: Repositories(
                apps: store, metrics: store, reviews: store, sources: NoSources(), mcp: NoMCPRepository()
            ),
            docs: docs, settings: InMemoryToolSettings(), activity: ActivityLog(now: { [clock] in clock.now }),
            isSampleData: false, now: { [clock] in clock.now }
        )
        let overview = try await body(call(router, "get_overview"))
        let kpi = try #require(overview["data"]?["kpis"]?.arrayValue?.first)
        #expect(kpi["value"] == ["value": "£6.40"])
        #expect(overview["data"]?["currency"] == ["display": "GBP", "ratesDate": "2026-12-01"])
        #expect(overview["data"]?["pulse"]?.arrayValue?.first?["netRevenue"] == [
            "value": ["amount": 6.4, "currency": "GBP"]
        ])
        let metrics = try await body(call(router, "get_app_metrics", ["appId": .string(app.rawValue)]))
        #expect(metrics["data"]?["countries"] == [[
            "country": "United States", "downloads": 2, "netRevenue": ["amount": 6.4, "currency": "GBP"],
            "toPaid": .null
        ]])
    }

    @Test func ratingsReachTheOverviewAndTheReleaseHealth() async throws {
        let first = AppID(rawValue: "6400000001")
        let second = AppID(rawValue: "6400000002")
        let store = LiveStore()
        await store.replace(.appStoreConnect, with: SourceSnapshot(apps: [
            AppSummary(id: first, name: "Plumeroot", tint: .lime, listings: [], isPinned: true),
            AppSummary(id: second, name: "Nimblefig", tint: .cyan, listings: [], isPinned: true)
        ]))
        await store.setRatings(StoreRatings(storefronts: ["US", "TR"], apps: [
            first: AppRating(average: 4.0, count: 100, storefronts: ["US"]),
            second: AppRating(average: 5.0, count: 300, storefronts: ["US", "TR"])
        ]))
        let router = ToolRouter(
            repositories: Repositories(
                apps: store, metrics: store, reviews: store, sources: NoSources(), mcp: NoMCPRepository()
            ),
            docs: docs, settings: InMemoryToolSettings(), activity: ActivityLog(now: { [clock] in clock.now }),
            isSampleData: false, now: { [clock] in clock.now }
        )
        let overview = try await body(call(router, "get_overview"))
        let kpi = try #require(overview["data"]?["kpis"]?.arrayValue?.last)
        #expect(kpi["value"] == ["value": "4.8 ★"])
        #expect(kpi["note"] == "400 ratings in 2 storefronts")
        #expect(kpi["deltaFraction"] == .null)
        #expect(kpi["spark"] == [])
        #expect(overview["data"]?["pulse"]?.arrayValue?.map { $0["rating"] } == [4, 5])
        let metrics = try await body(call(router, "get_app_metrics", ["appId": .string(second.rawValue)]))
        #expect(metrics["data"]?["health"]?["rows"]?.arrayValue?.first?["current"] == ["value": "5.0"])
    }

    @Test func aSourceThatCannotReplySaysSo() async throws {
        let (live, settings) = try await synced()
        _ = live
        try await settings.setOn("reply_to_review", true)
        let store = LiveStore()
        let router = ToolRouter(
            repositories: Repositories(
                apps: store, metrics: store, reviews: store, sources: NoSources(), mcp: NoMCPRepository()
            ),
            docs: docs, settings: settings, activity: ActivityLog(now: { [clock] in clock.now }),
            isSampleData: false, now: { [clock] in clock.now }
        )
        let outcome = await call(router, "reply_to_review", ["reviewId": "review-0", "text": "Thank you"])
        #expect(outcome.isError)
        #expect(outcome.text == "Duostore cannot reply on this store yet.")
    }
}

private struct NoSources: SourcesRepository {
    func sources() async throws -> [SourceStatus] {
        []
    }

    func summary(now _: Date) async throws -> SyncSummary {
        [SourceStatus]().summary(now: Date())
    }

    func refresh() async throws {}
}
