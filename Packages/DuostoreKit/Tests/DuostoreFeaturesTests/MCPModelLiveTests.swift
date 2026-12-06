import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import DuostoreMCP
import Foundation
import Testing

private let fixedNow = Date(timeIntervalSince1970: 1_796_119_200)

/// The state in memory only.
private actor MemoryState: MCPStateStore {
    private var state = MCPState.defaults

    func load() async throws -> MCPState {
        state
    }

    func transact<Value: Sendable>(_ body: MCPStateChange<Value>) async throws -> Value {
        var copy = state
        let step = try body(&copy)
        state = copy
        return step.value
    }
}

/// Listens on nothing: answers `start()` with a port, or fails like a full range.
private actor FakeServer: MCPServerControl {
    private var port: Int?
    private let failure: (any Error)?

    init(failure: (any Error)? = nil) {
        self.failure = failure
    }

    func start() async throws -> Int {
        if let failure {
            throw failure
        }
        port = 8768
        return 8768
    }

    func stop() async {
        port = nil
    }

    func boundPort() async -> Int? {
        port
    }
}

@MainActor
private func liveModel(server: FakeServer = FakeServer()) async -> (AppModel, MCPModel) {
    let state = MemoryState()
    let tokens = TokenStore(store: state, now: { fixedNow })
    let live = LiveMCPRepository(
        tokens: tokens, state: state, activity: ActivityLog(now: { fixedNow }), server: server
    )
    let app = AppModel(scenario: .sample, clock: { fixedNow })
    app.useServerRepository(live)
    await app.reload()
    let mcp = MCPModel(app: app, timeZone: .gmt)
    await mcp.load()
    return (app, mcp)
}

@MainActor
struct MCPModelLiveTests {
    @Test func turningOnShowsTheBoundPort() async {
        let (app, mcp) = await liveModel()
        #expect(app.isMCPServerAvailable)
        #expect(mcp.canToggleServer)
        await mcp.toggleServer()
        #expect(mcp.isServerOn)
        #expect(mcp.address == "http://127.0.0.1:8768/mcp")
        #expect(app.isMCPOn)
        await mcp.toggleServer()
        #expect(!mcp.isServerOn)
    }

    /// "On" and the new address arrive together: before the load applies, the model still shows off.
    @Test func onNeverShowsWithTheOldAddress() async {
        let (_, mcp) = await liveModel()
        var seenOnBeforeApply = false
        mcp.loadWillApply = { [mcp] in
            if mcp.isServerOn {
                seenOnBeforeApply = true
            }
        }
        await mcp.toggleServer()
        #expect(!seenOnBeforeApply)
        #expect(mcp.isServerOn)
        #expect(mcp.address == "http://127.0.0.1:8768/mcp")
    }

    @Test func aStartFailureSaysSoAndStaysOff() async {
        let (_, mcp) = await liveModel(server: FakeServer(failure: MCPHTTPServerError.noFreePort))
        await mcp.toggleServer()
        #expect(!mcp.isServerOn)
        #expect(mcp.serverError == MCPError.noFreePortMessage)
        #expect(mcp.serverFailureCount == 1)
    }

    @Test func aNewTokenIsShownOnceAndTheClientListed() async throws {
        let (_, mcp) = await liveModel()
        await mcp.createClient(named: "Desk")
        let token = try #require(mcp.newToken)
        #expect(token.hasPrefix("dsk_"))
        #expect(mcp.clients.map(\.name) == ["Desk"])
        mcp.dismissNewToken()
        #expect(mcp.newToken == nil)
        await mcp.load()
        #expect(mcp.newToken == nil)
    }

    @Test func anEmptyNameAsksForOne() async {
        let (_, mcp) = await liveModel()
        await mcp.createClient(named: "  ")
        #expect(mcp.newToken == nil)
        #expect(mcp.clientError == MCPModel.nameMessage)
    }

    @Test func revokeRemovesTheClient() async throws {
        let (_, mcp) = await liveModel()
        await mcp.createClient(named: "Desk")
        let client = try #require(mcp.clients.first)
        await mcp.revoke(client)
        #expect(mcp.clients.isEmpty)
    }

    @Test func setupLinesHoldTheAddressAndThePlaceholderOnly() async throws {
        let (_, mcp) = await liveModel()
        await mcp.createClient(named: "Desk")
        let token = try #require(mcp.newToken)
        for client in MCPModel.SetupClient.allCases {
            let line = mcp.setupLine(for: client)
            #expect(line.contains(mcp.address))
            #expect(line.contains("<token>"))
            #expect(!line.contains(token))
        }
        #expect(mcp.setupLine(for: .claudeCode)
            == "claude mcp add --transport http duostore http://127.0.0.1:8765/mcp "
            + "--header \"Authorization: Bearer <token>\"")
        #expect(mcp.setupLine(for: .vsCode).hasPrefix("{\"servers\": {\"duostore\": {\"type\": \"http\""))
        #expect(mcp.setupLine(for: .codex).hasSuffix("--bearer-token-env-var DUOSTORE_TOKEN"))
    }

    @Test func addByAddressLinesHoldTheAddressAndNoTokenAndSkipClientsThatCannotSignIn() async {
        let (_, mcp) = await liveModel()
        #expect(MCPModel.SetupClient.signingIn == [.claudeCode, .codex, .claudeDesktop, .other])
        for client in MCPModel.SetupClient.signingIn {
            let line = try? #require(mcp.addByAddressLine(for: client))
            #expect(line?.contains(mcp.address) == true)
            #expect(line?.contains("token") == false && line?.contains("Bearer") == false)
        }
        #expect(mcp.addByAddressLine(for: .vsCode) == nil && mcp.addByAddressLine(for: .cursor) == nil)
        #expect(mcp.addByAddressLine(for: .codex)
            == "codex mcp add duostore --url http://127.0.0.1:8765/mcp\ncodex mcp login duostore")
        #expect(mcp.addByAddressLine(for: .other) == "http://127.0.0.1:8765/mcp")
    }
}
