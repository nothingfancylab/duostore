import DuostoreCore
import DuostoreDemo
@testable import DuostoreMCP
import Foundation
import Testing

private actor FailingServer: MCPServerControl {
    func start() async throws -> Int {
        throw MCPHTTPServerError.noFreePort
    }

    func stop() async {}
    func boundPort() async -> Int? {
        nil
    }
}

private actor PreferenceRecordingServer: MCPServerControl {
    private(set) var preferred: Int?

    func prefer(port: Int?) async {
        preferred = port
    }

    func start() async throws -> Int {
        preferred ?? 8765
    }

    func stop() async {}
    func boundPort() async -> Int? {
        nil
    }
}

struct LaunchStartTests {
    /// A start that fails at launch keeps the saved "on", says why, and reports the server off.
    @Test func aFailedStartAtLaunchKeepsTheSavedFlagAndShowsANotice() async throws {
        let state = InMemoryMCPStateStore()
        try await state.update { $0.isServerOn = true; $0.port = 8765 }
        let repository = LiveMCPRepository(
            tokens: TokenStore(store: state, now: { fixedNow }), state: state,
            activity: ActivityLog(now: { fixedNow }), server: FailingServer()
        )
        await repository.startAtLaunch()
        #expect(try await state.load().isServerOn)
        #expect(await repository.notice() == MCPError.noFreePortMessage)
        #expect(try await repository.isServerOn() == false)
        // Turning it on or off by hand clears the notice.
        try await repository.setServerOn(false)
        #expect(await repository.notice() == nil)
    }

    /// The saved port is handed to the server before it starts, so the address clients know stays the same.
    @Test func theSavedPortIsPreferredWhenStartingAtLaunch() async throws {
        let state = InMemoryMCPStateStore()
        try await state.update { $0.isServerOn = true; $0.port = 8770 }
        let server = PreferenceRecordingServer()
        let repository = LiveMCPRepository(
            tokens: TokenStore(store: state, now: { fixedNow }), state: state,
            activity: ActivityLog(now: { fixedNow }), server: server
        )
        await repository.startAtLaunch()
        #expect(await server.preferred == 8770)
    }

    @Test func nothingStartsWhenTheSavedStateIsOff() async {
        let state = InMemoryMCPStateStore()
        let repository = LiveMCPRepository(
            tokens: TokenStore(store: state, now: { fixedNow }), state: state,
            activity: ActivityLog(now: { fixedNow }), server: FailingServer()
        )
        await repository.startAtLaunch()
        #expect(await repository.notice() == nil)
    }

    /// Data not known to be sample data is live: replies are refused and the envelope says live.
    @Test func dataThatIsNotSampleIsLive() async throws {
        let repositories = Demo.repositories(.sample, now: fixedNow)
        let settings = InMemoryToolSettings()
        try await settings.setOn("reply_to_review", true)
        let docs = DocRegistry()
        let router = ToolRouter(
            repositories: repositories, docs: docs, settings: settings, activity: ActivityLog(now: { fixedNow }),
            isSampleData: false, now: { fixedNow }
        )
        func call(_ tool: String, _ arguments: [String: JSONValue]) async -> ToolOutcome {
            var all = arguments
            all["docHash"] = .string(docs.document(for: tool)?.hash ?? "")
            return await router.call(tool, arguments: .object(all), client: "Test")
        }
        // Live data no longer refuses a reply by itself: the repository decides.
        let reply = await call("reply_to_review", ["reviewId": "x", "text": "hi"])
        #expect(reply.isError)
        #expect(reply.text == "Unknown review.")
        let apps = await call("list_apps", [:])
        #expect(apps.text.contains("\"mode\":\"live\"") || apps.text.contains("\"mode\" : \"live\""))
    }
}
