import DuostoreCore
import Foundation

/// The MCP screen's repository is not read by the data tools.
struct NoMCPRepository: MCPRepository {
    func isServerOn() async throws -> Bool {
        false
    }

    func setServerOn(_: Bool) async throws {}
    func tools() async throws -> [MCPTool] {
        []
    }

    func setTool(_: String, on _: Bool) async throws {}
    func clients() async throws -> [MCPClient] {
        []
    }

    func activity() async throws -> [MCPActivity] {
        []
    }

    func address() async throws -> String {
        ""
    }

    func createClient(named _: String) async throws -> String {
        ""
    }

    func revokeClient(_: String) async throws {}
}
