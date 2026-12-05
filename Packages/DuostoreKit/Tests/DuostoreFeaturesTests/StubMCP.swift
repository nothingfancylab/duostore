import DuostoreCore
import Foundation
import Synchronization

/// A hand-filled MCP repository for list sizes the demo data does not have.
final class StubMCP: MCPRepository {
    let state: Mutex<(on: Bool, tools: [MCPTool])>
    let stubClients: [MCPClient]
    let stubActivity: [MCPActivity]
    let gate: Gate?
    let serverGate: Gate?
    let failsWrites: Bool
    let failsServer: Bool
    let failsLoads: Mutex<Bool>
    let serverCalls = Mutex(0)

    init(
        clients: [MCPClient] = [], activity: [MCPActivity] = [], tools: [MCPTool] = [], gate: Gate? = nil,
        serverGate: Gate? = nil, failsWrites: Bool = false, failsServer: Bool = false
    ) {
        self.failsServer = failsServer
        state = Mutex((on: false, tools: tools))
        stubClients = clients
        stubActivity = activity
        self.gate = gate
        self.serverGate = serverGate
        self.failsWrites = failsWrites
        failsLoads = Mutex(false)
    }

    func createClient(named _: String) async throws -> String {
        "dsk_stub"
    }

    func revokeClient(_: String) async throws {}

    /// Every sign-in answer, in order.
    let decisions = Mutex<[String]>([])

    func decideSignIn(_ id: String, allow: Bool) async {
        decisions.withLock { $0.append("\(id):\(allow)") }
    }

    func isServerOn() async throws -> Bool {
        state.withLock { $0.on }
    }

    func setServerOn(_ isOn: Bool) async throws {
        serverCalls.withLock { $0 += 1 }
        await serverGate?.wait()
        if failsServer {
            throw StubError.failed
        }
        state.withLock { $0.on = isOn }
    }

    func tools() async throws -> [MCPTool] {
        await gate?.wait()
        if failsLoads.withLock({ $0 }) {
            throw StubError.failed
        }
        return state.withLock { $0.tools }
    }

    func setTool(_ name: String, on isOn: Bool) async throws {
        if failsWrites {
            throw StubError.failed
        }
        state.withLock { state in
            if let index = state.tools.firstIndex(where: { $0.name == name }) {
                state.tools[index].isOn = isOn
            }
        }
    }

    func clients() async throws -> [MCPClient] {
        stubClients
    }

    func activity() async throws -> [MCPActivity] {
        stubActivity
    }

    func address() async throws -> String {
        "http://127.0.0.1:1/mcp"
    }
}

enum StubError: Error {
    case failed
}

let stubTools = [
    MCPTool(name: "list_apps", summary: "Apps.", writes: false, isOn: true),
    MCPTool(name: "reply_to_review", summary: "Replies.", writes: true, isOn: false)
]
