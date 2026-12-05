import DuostoreCore
@testable import DuostoreMCP
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = GooglePlayFixtures

/// The MCP tools over a synced Google Play connection: the same apps, reviews and replies as the app.
struct GooglePlayToolTests {
    private let clock = TestClock()
    private let docs = DocRegistry()
    private let settings = InMemoryToolSettings()
    private let transport = ScriptedTransport()

    private func synced() async throws -> ToolRouter {
        let secrets = InMemorySecretStore()
        try secrets.save(Fixtures.secret(), account: SourceKind.googlePlay.rawValue)
        Fixtures.scriptSync(transport, ["com.example.app": [Fixtures.review("r1", .init(language: "de"))]])
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        await sync.start()
        await sync.stop()
        return ToolRouter(
            repositories: sync.repositories(mcp: NoMCPRepository()), docs: docs, settings: settings,
            activity: ActivityLog(now: { [clock] in clock.now }), isSampleData: false, now: { [clock] in clock.now }
        )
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

    @Test func sourcesAppsAndReviewsComeFromGooglePlay() async throws {
        let router = try await synced()
        let sources = try await body(call(router, "list_sources"))
        let play = try #require(sources["data"]?["sources"]?.arrayValue?.first { $0["kind"] == "googlePlay" })
        #expect(play["state"] == "synced")
        #expect(play["detail"]?.stringValue?.contains("last week") == true)

        let apps = try await body(call(router, "list_apps"))
        let app = try #require(apps["data"]?["apps"]?.arrayValue?.first)
        #expect(app["id"] == "com.example.app")
        #expect(app["stores"] == ["googlePlay"])
        #expect(app["listings"] == [])
        #expect(app["status"]?["sentence"] == "on Google Play, release status not read")

        let reviews = try await body(call(router, "list_reviews", ["store": "googlePlay"]))
        let review = try #require(reviews["data"]?["reviews"]?.arrayValue?.first)
        #expect(review["id"] == "com.example.app/r1")
        #expect(review["store"] == "googlePlay")
        #expect(review["language"] == "German")
        #expect(review["version"] == "2.1.0")
        #expect(review["country"] == "")
    }

    @Test func aReplyGoesToGooglePlayAndTheLimitHolds() async throws {
        let router = try await synced()
        try await settings.setOn("reply_to_review", true)
        let path = Fixtures.reviewsPath("com.example.app") + "/r1:reply"

        let long = await call(router, "reply_to_review", [
            "reviewId": "com.example.app/r1", "text": .string(String(repeating: "a", count: 351))
        ])
        #expect(long.isError)
        #expect(SyncTestSupport.count(transport, path: path) == 0)

        transport.enqueue(path: path, body: Data("{}".utf8))
        let result = try await body(call(
            router,
            "reply_to_review",
            ["reviewId": "com.example.app/r1", "text": "Danke"]
        ))
        #expect(result["data"]?["review"]?["state"] == "replied")
        #expect(SyncTestSupport.count(transport, path: path) == 1)
    }
}
