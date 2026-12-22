import DuostoreCore
@testable import DuostoreMCP
@testable import DuostoreSources
import Foundation
import Testing

/// `request_analytics_reports` and the analytics state over MCP, on a synced App Store Connect account.
struct AnalyticsToolTests {
    private let clock = TestClock()
    private let docs = DocRegistry()

    private struct Rig {
        let router: ToolRouter
        let settings: InMemoryToolSettings
        let transport: ScriptedTransport
        let activity: ActivityLog
        let sync: SourceSync
    }

    private func synced() async throws -> Rig {
        let secrets = InMemorySecretStore()
        try secrets.save(SyncTestSupport.secret(), account: SyncTestSupport.account)
        let transport = ScriptedTransport()
        SyncTestSupport.scriptSync(transport, SyncTestSupport.apps(1))
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        await sync.start()
        await sync.stop()
        let settings = InMemoryToolSettings()
        let activity = ActivityLog(now: { [clock] in clock.now })
        let router = ToolRouter(
            repositories: sync.repositories(mcp: NoMCPRepository()), docs: docs, settings: settings,
            activity: activity, isSampleData: false, now: { [clock] in clock.now }
        )
        return Rig(router: router, settings: settings, transport: transport, activity: activity, sync: sync)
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

    @Test func theStateIsInListSourcesAndGetAppMetrics() async throws {
        let rig = try await synced()
        let sources = try await body(call(rig.router, "list_sources"))
        let store = sources["data"]?["sources"]?.arrayValue?.first { $0["kind"]?.stringValue == "appStoreConnect" }
        #expect(store?["analytics"]?["state"]?.stringValue == "notRequested")
        #expect(store?["analytics"]?["canRequest"] == .bool(true))
        let metrics = try await body(call(rig.router, "get_app_metrics", ["appId": "6400000201"]))
        #expect(metrics["data"]?["analytics"]?["sentence"]?.stringValue == AnalyticsState.explanation)
        #expect(metrics["data"]?["analytics"]?["impressions"] == .null)
        #expect(metrics["data"]?["analytics"]?["pageTypes"] == .null)
    }

    @Test func theToolIsOffUntilTurnedOnThenDoesWhatTheButtonDoes() async throws {
        let rig = try await synced()
        #expect(await !rig.router.visibleTools().contains { $0.name == "request_analytics_reports" })
        let refused = await call(rig.router, "request_analytics_reports")
        #expect(refused.isError)
        #expect(rig.transport.requests.allSatisfy { $0.httpMethod == "GET" })

        try await rig.settings.setOn("request_analytics_reports", true)
        rig.transport.enqueue(path: AnalyticsFixtures.requestsPath("6400000201"), body: AnalyticsFixtures.requests([]))
        rig.transport.enqueue(path: AnalyticsFixtures.createPath, status: 201, body: Data("{}".utf8))
        let result = try await body(call(rig.router, "request_analytics_reports"))
        #expect(result["data"]?["created"]?.intValue == 1)
        #expect(rig.transport.requests.count { $0.httpMethod == "POST" } == 1)
        let entry = await rig.activity.entries().first
        #expect(entry?.tool == "request_analytics_reports")
        #expect(entry?.wrote == true)
        // The app shows as waiting at once, without another sync.
        let sources = try await body(call(rig.router, "list_sources"))
        let store = sources["data"]?["sources"]?.arrayValue?.first { $0["kind"]?.stringValue == "appStoreConnect" }
        #expect(store?["analytics"]?["state"]?.stringValue == "waiting")
        #expect(store?["analytics"]?["canRequest"] == .bool(false))
    }

    @Test func onSampleDataNothingIsSent() async throws {
        let rig = try await synced()
        try await rig.settings.setOn("request_analytics_reports", true)
        let router = ToolRouter(
            repositories: rig.sync.repositories(mcp: NoMCPRepository()), docs: docs, settings: rig.settings,
            activity: rig.activity, isSampleData: true, now: { [clock] in clock.now }
        )
        let outcome = await call(router, "request_analytics_reports")
        #expect(outcome.isError)
        #expect(outcome.text == ToolRouter.analyticsUnavailable)
        #expect(rig.transport.requests.allSatisfy { $0.httpMethod == "GET" })
    }
}
