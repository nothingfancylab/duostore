import DuostoreCore
import Foundation
import Synchronization

/// The HTTP host, as the repository sees it.
public protocol MCPServerControl: Sendable {
    /// Starts listening and returns the bound port.
    func start() async throws -> Int
    func stop() async
    func boundPort() async -> Int?
    /// The port `start()` tries first, so the address clients know stays the same.
    func prefer(port: Int?) async
}

public extension MCPServerControl {
    func prefer(port _: Int?) async {}
}

/// Why the server did not start at launch, kept for `notice()` until the person turns it on or off.
final class LaunchFailure: Sendable {
    let sentence = Mutex<String?>(nil)
}

/// The MCP screen's repository over the real state: tokens, tool switches, the activity log and the server.
public struct LiveMCPRepository: MCPRepository {
    public static let defaultPort = 8765

    private let tokens: TokenStore
    private let state: any MCPStateStore
    private let activityLog: ActivityLog
    private let server: any MCPServerControl
    private let signIns: SignInBroker?
    private let launchFailure = LaunchFailure()

    public init(
        tokens: TokenStore, state: any MCPStateStore, activity: ActivityLog, server: any MCPServerControl,
        signIns: SignInBroker? = nil
    ) {
        self.tokens = tokens
        self.state = state
        activityLog = activity
        self.server = server
        self.signIns = signIns
    }

    /// True while the server is listening.
    public func isServerOn() async throws -> Bool {
        await server.boundPort() != nil
    }

    /// At launch: starts the server when the saved state says on and could be trusted. The saved "on" is
    /// left alone, so a start that fails (every port busy) shows `notice()` and the next launch tries again.
    public func startAtLaunch() async {
        guard let saved = try? await state.load() else { return }
        await server.prefer(port: saved.port)
        guard saved.isServerOn else { return }
        if let issue = await state.loadIssue(), issue.kind != .clientsDropped {
            return
        }
        do {
            let port = try await server.start()
            if saved.port != port {
                try? await state.update { $0.port = port }
            }
        } catch {
            launchFailure.sentence.withLock { $0 = MCPError.noFreePortMessage }
        }
    }

    /// Turning on starts the server, then saves "on" and the port. A failed start leaves it off and throws.
    public func setServerOn(_ isOn: Bool) async throws {
        launchFailure.sentence.withLock { $0 = nil }
        if isOn {
            let port: Int
            if let running = await server.boundPort() {
                port = running
            } else {
                do {
                    port = try await server.start()
                } catch {
                    try? await state.update(failClosed: true) { $0.isServerOn = false }
                    throw error is MCPHTTPServerError ? MCPError.noFreePort : error
                }
            }
            do {
                try await state.update {
                    $0.isServerOn = true
                    $0.port = port
                }
            } catch {
                await server.stop()
                throw error
            }
        } else {
            await server.stop()
            try await state.update(failClosed: true) { $0.isServerOn = false }
        }
    }

    /// The seven tools that can be switched, with their state.
    public func tools() async throws -> [MCPTool] {
        var result: [MCPTool] = []
        for descriptor in ToolCatalog.all where descriptor.name != ToolCatalog.alwaysOn {
            await result.append(MCPTool(
                name: descriptor.name, summary: descriptor.summary, writes: descriptor.writes,
                isOn: tokens.isOn(descriptor.name)
            ))
        }
        return result
    }

    public func setTool(_ name: String, on isOn: Bool) async throws {
        try await tokens.setOn(name, isOn)
    }

    public func clients() async throws -> [MCPClient] {
        await tokens.clients()
    }

    public func activity() async throws -> [MCPActivity] {
        await activityLog.entries()
    }

    /// `http://127.0.0.1:<port>/mcp` with the bound port, or the saved port, or the default port.
    public func address() async throws -> String {
        let bound = await server.boundPort()
        let saved = try await state.load().port
        let port = bound ?? saved ?? Self.defaultPort
        return "http://127.0.0.1:\(port)/mcp"
    }

    public func createClient(named name: String) async throws -> String {
        try await tokens.create(named: name)
    }

    public func revokeClient(_ id: String) async throws {
        try await tokens.revoke(id)
    }

    /// The person's answer to a sign-in the app showed.
    public func decideSignIn(_ id: String, allow: Bool) async {
        await signIns?.decide(id, allow: allow)
    }

    /// Set when the saved state had to be set aside at load; the app shows it.
    public func stateIssue() async -> MCPStateIssue? {
        await state.loadIssue()
    }

    public func notice() async -> String? {
        await stateIssue()?.message ?? launchFailure.sentence.withLock { $0 }
    }
}
