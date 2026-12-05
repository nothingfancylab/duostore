import DuostoreCore
import Foundation

/// The MCP screen's repository while another running copy owns the state (see `StateLock`): it shows the
/// defaults, says who manages the server and refuses every change.
public struct ManagedElsewhereRepository: MCPRepository {
    public init() {}

    public func isServerOn() async throws -> Bool {
        false
    }

    public func setServerOn(_: Bool) async throws {
        throw MCPError.managedElsewhere
    }

    public func tools() async throws -> [MCPTool] {
        ToolCatalog.all.filter { $0.name != ToolCatalog.alwaysOn }.map {
            MCPTool(name: $0.name, summary: $0.summary, writes: $0.writes, isOn: $0.defaultOn)
        }
    }

    public func setTool(_: String, on _: Bool) async throws {
        throw MCPError.managedElsewhere
    }

    public func clients() async throws -> [MCPClient] {
        []
    }

    public func activity() async throws -> [MCPActivity] {
        []
    }

    public func address() async throws -> String {
        "http://127.0.0.1:\(LiveMCPRepository.defaultPort)/mcp"
    }

    public func createClient(named _: String) async throws -> String {
        throw MCPError.managedElsewhere
    }

    public func revokeClient(_: String) async throws {
        throw MCPError.managedElsewhere
    }

    public func notice() async -> String? {
        MCPError.managedElsewhereMessage
    }
}
