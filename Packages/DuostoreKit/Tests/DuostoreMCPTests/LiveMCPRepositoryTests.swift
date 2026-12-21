import DuostoreCore
@testable import DuostoreMCP
import Foundation
import Testing

struct LiveMCPRepositoryTests {
    struct StartFailure: Error {}

    struct Rig {
        let repository: LiveMCPRepository
        let server = RecordingServer()
        let state = InMemoryMCPStateStore()
        let activity = ActivityLog(now: { fixedNow })

        init() {
            repository = LiveMCPRepository(
                tokens: TokenStore(store: state, now: { fixedNow }), state: state, activity: activity, server: server
            )
        }
    }

    @Test func turningOnStartsTheServerAndPersists() async throws {
        let rig = Rig()
        let repository = rig.repository
        let server = rig.server
        let state = rig.state
        await server.use(port: 8767)
        #expect(try await !repository.isServerOn())
        try await repository.setServerOn(true)
        #expect(try await repository.isServerOn())
        #expect(await server.startCount == 1)
        let saved = try await state.load()
        #expect(saved.isServerOn)
        #expect(saved.port == 8767)
        try await repository.setServerOn(false)
        #expect(try await !repository.isServerOn())
        #expect(await server.stopCount == 1)
        #expect(try await state.load().isServerOn == false)
    }

    @Test func aStartFailureLeavesItOffAndThrows() async throws {
        let rig = Rig()
        let repository = rig.repository
        let server = rig.server
        let state = rig.state
        await server.fail(with: StartFailure())
        await #expect(throws: StartFailure.self) { try await repository.setServerOn(true) }
        #expect(try await !repository.isServerOn())
        #expect(try await state.load().isServerOn == false)
    }

    @Test func theAddressUsesTheBoundPortOrTheDefault() async throws {
        let rig = Rig()
        let repository = rig.repository
        let server = rig.server
        #expect(try await repository.address() == "http://127.0.0.1:8765/mcp")
        await server.use(port: 8769)
        try await repository.setServerOn(true)
        #expect(try await repository.address() == "http://127.0.0.1:8769/mcp")
    }

    @Test func theAddressFallsBackToTheSavedPortThenTheDefault() async throws {
        let rig = Rig()
        try await rig.state.update { $0.port = 8771 }
        #expect(try await rig.repository.address() == "http://127.0.0.1:8771/mcp")
        await rig.server.use(port: 8772)
        try await rig.repository.setServerOn(true)
        #expect(try await rig.repository.address() == "http://127.0.0.1:8772/mcp")
        try await rig.repository.setServerOn(false)
        #expect(try await rig.repository.address() == "http://127.0.0.1:8772/mcp")
    }

    @Test func theSwitchableToolsCarryTheirState() async throws {
        let rig = Rig()
        let repository = rig.repository
        let state = rig.state
        let tools = try await repository.tools()
        #expect(tools.count == 10)
        #expect(tools.first { $0.name == "request_analytics_reports" }?.isOn == false)
        #expect(tools.first { $0.name == "request_analytics_reports" }?.writes == true)
        #expect(!tools.contains { $0.name == "read_doc" })
        #expect(tools.first { $0.name == "reply_to_review" }?.isOn == false)
        #expect(tools.first { $0.name == "reply_to_review" }?.writes == true)
        #expect(tools.first { $0.name == "list_apps" }?.isOn == true)
        try await repository.setTool("reply_to_review", on: true)
        try await repository.setTool("list_apps", on: false)
        let changed = try await repository.tools()
        #expect(changed.first { $0.name == "reply_to_review" }?.isOn == true)
        #expect(changed.first { $0.name == "list_apps" }?.isOn == false)
        #expect(try await state.load().toolSwitches["list_apps"] == false)
    }

    @Test func clientsAndActivityComeFromTheirStores() async throws {
        let rig = Rig()
        let repository = rig.repository
        let activity = rig.activity
        let token = try await repository.createClient(named: " Claude ")
        #expect(token.hasPrefix("dsk_"))
        let clients = try await repository.clients()
        #expect(clients.map(\.name) == ["Claude"])
        await activity.record(tool: "list_apps", client: "Claude", summary: "7 apps", wrote: false, refused: false)
        #expect(try await repository.activity().map(\.tool) == ["list_apps"])
        try await repository.revokeClient(clients[0].id)
        #expect(try await repository.clients().isEmpty)
        await #expect(throws: MCPError.invalidName) { try await repository.createClient(named: "  ") }
    }

    @Test func aDiscardedStateFileIsReportedByTheRepository() async throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("garbage".utf8).write(to: directory.appendingPathComponent("mcp-state.json"))
        let store = FileMCPStateStore(directory: directory)
        let repository = LiveMCPRepository(
            tokens: TokenStore(store: store, now: { fixedNow }), state: store,
            activity: ActivityLog(now: { fixedNow }), server: RecordingServer()
        )
        #expect(try await repository.clients().isEmpty)
        #expect(try await !repository.isServerOn())
        #expect(await repository.stateIssue()?.kind == .corrupt)
    }
}
