import DuostoreCore
import DuostoreDemo
@testable import DuostoreMCP
import Foundation
import Testing

struct SyncNowToolTests {
    @Test func syncNowReturnsDoneWithSources() async throws {
        let harness = Harness()
        let outcome = await harness.call("sync_now")
        #expect(!outcome.isError, "\(outcome.text)")
        let data = try #require(json(outcome)["data"])
        #expect(data["state"]?.stringValue == "done")
        let sources = try #require(data["sources"]?.arrayValue)
        #expect(!sources.isEmpty)
        let listed = try #require(try await json(harness.call("list_sources"))["data"]?["sources"])
        #expect(data["sources"] == listed)
        #expect(data["message"] == nil)
    }

    @Test func syncNowTimesOutAsRunningWithoutCancelling() async throws {
        let held = HeldSources()
        let rig = Rig(sources: held, syncTimeout: .milliseconds(50))
        let outcome = await rig.call()
        #expect(!outcome.isError, "\(outcome.text)")
        #expect(try json(outcome)["data"] == ["state": "running"])
        #expect(await held.completed == false)
        await held.release()
        #expect(await held.waitUntilCompleted())
        #expect(await held.calls == 1)
        #expect(await held.wasCancelled == false)
        let entry = try #require(await rig.activity.entries().first)
        #expect(entry.summary == "Sync still running")
    }

    @Test func syncNowWithoutDocHashIsRefused() async {
        let held = HeldSources()
        let rig = Rig(sources: held)
        let outcome = await rig.router.call("sync_now", arguments: .object([:]), client: nil)
        #expect(outcome.isError)
        #expect(outcome.text == "Read the doc first: read_doc(topic: \"sync_now\")")
        #expect(await held.calls == 0)
    }

    @Test func syncNowReportsAFailure() async throws {
        let failing = HeldSources(failure: SourceFailure("Google Play could not be read."))
        await failing.release()
        let rig = Rig(sources: failing)
        let outcome = await rig.call()
        #expect(!outcome.isError, "\(outcome.text)")
        let data = try #require(json(outcome)["data"])
        #expect(data["state"]?.stringValue == "doneWithErrors")
        #expect(data["message"]?.stringValue == "Google Play could not be read.")
        #expect(data["sources"]?.arrayValue?.isEmpty == false)
        let entry = try #require(await rig.activity.entries().first)
        #expect(entry.summary == "Sync done with errors")
    }

    @Test func anOtherErrorIsDoneWithErrorsWithoutItsText() async throws {
        let failing = HeldSources(failure: Secret())
        await failing.release()
        let outcome = await Rig(sources: failing).call()
        let data = try #require(json(outcome)["data"])
        #expect(data["state"]?.stringValue == "doneWithErrors")
        #expect(data["message"]?.stringValue == "Duostore could not read that right now.")
    }

    @Test func syncNowRefusesAnyParameter() async {
        let held = HeldSources()
        let outcome = await Rig(sources: held).call(["force": true])
        #expect(outcome.isError)
        #expect(outcome.text == "Parameter `force` is not used by sync_now. It takes no parameters.")
        #expect(await held.calls == 0)
    }

    @Test func syncNowIsGatedReadOnlyAndOnByDefault() throws {
        let tool = try #require(ToolCatalog.all.first { $0.name == "sync_now" })
        #expect(!tool.writes)
        #expect(tool.defaultOn)
        #expect(tool.inputSchema["required"] == ["docHash"])
        #expect(tool.inputSchema["properties"] == [
            "docHash": ["type": "string", "description": "The docHash from read_doc(topic: \"sync_now\")."]
        ])
    }

    @Test func docSaysWhenToUseAndTheLimit() throws {
        let text = try #require(DocRegistry().document(for: "sync_now")).text
        #expect(text.contains(
            "When to use: before reading, when the data must be fresh; it fetches every connected source and "
                + "changes nothing in any account."
        ))
        #expect(text.contains("45 seconds"))
        #expect(text.contains(
            "Duostore already syncs every 15 minutes; check `lastSync` in list_sources first and call sync_now only "
                + "when the data must be newer."
        ))
        let index = DocRegistry().index()
        #expect(index.contains("Returns \"running\" if it takes longer than 45 seconds."))
    }

    /// Common MCP clients give up on a request after 60 seconds, so `running` must come before that.
    @Test func theAppWaitsAtMost45Seconds() {
        let base = Demo.repositories(.sample, now: fixedNow)
        let router = ToolRouter(repositories: base, docs: DocRegistry(), settings: InMemoryToolSettings(),
                                activity: ActivityLog(now: { fixedNow }), isSampleData: true, now: { fixedNow })
        #expect(router.syncTimeout == .seconds(45))
    }

    /// The app's server gives up on a request later than `sync_now` answers, so "running" gets out.
    @Test func theServerWaitsLongerThanSyncNow() async {
        let router = Rig(sources: HeldSources()).router
        let tokens = TokenStore(store: InMemoryMCPStateStore(), now: { fixedNow })
        let server = MCPHTTPServer(router: router, tokens: tokens, version: "1")
        let deadline = await server.requestDeadline
        #expect(deadline > router.syncTimeout)
        #expect(deadline < .seconds(60))
    }
}

/// A router over the sample data with `sources` swapped in.
private struct Rig {
    let router: ToolRouter
    let activity = ActivityLog(now: { fixedNow })
    let docs = DocRegistry()

    init(sources: any SourcesRepository, syncTimeout: Duration = .seconds(45)) {
        let base = Demo.repositories(.sample, now: fixedNow)
        let repositories = Repositories(
            apps: base.apps, metrics: base.metrics, reviews: base.reviews, sources: sources, mcp: base.mcp
        )
        router = ToolRouter(
            repositories: repositories, docs: docs, settings: InMemoryToolSettings(), activity: activity,
            isLive: { false }, now: { fixedNow }, syncTimeout: syncTimeout
        )
    }

    func call(_ arguments: [String: JSONValue] = [:]) async -> ToolOutcome {
        var all = arguments
        all["docHash"] = .string(docs.document(for: "sync_now")?.hash ?? "")
        return await router.call("sync_now", arguments: .object(all), client: "Test")
    }
}

private struct Secret: Error {}

/// Sample sources whose `refresh()` waits until `release()`, then throws `failure` if one is set.
private actor HeldSources: SourcesRepository {
    private let inner = Demo.repositories(.sample, now: fixedNow).sources
    private let failure: (any Error)?
    private var released = false
    private var waiter: CheckedContinuation<Void, Never>?
    private(set) var calls = 0
    private(set) var completed = false
    private(set) var wasCancelled = false

    init(failure: (any Error)? = nil) {
        self.failure = failure
    }

    func release() {
        released = true
        waiter?.resume()
        waiter = nil
    }

    /// Polls for up to two seconds, since the router keeps no handle on the sync it started.
    func waitUntilCompleted() async -> Bool {
        for _ in 0 ..< 200 where !completed {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return completed
    }

    func sources() async throws -> [SourceStatus] {
        try await inner.sources()
    }

    func summary(now: Date) async throws -> SyncSummary {
        try await inner.summary(now: now)
    }

    func refresh() async throws {
        calls += 1
        if !released {
            await withCheckedContinuation { waiter = $0 }
        }
        wasCancelled = Task.isCancelled
        completed = true
        if let failure {
            throw failure
        }
    }
}
