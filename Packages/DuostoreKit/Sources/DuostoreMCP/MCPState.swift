import DuostoreCore
import Foundation

/// A registered client as stored: the token's hash, never the token.
public struct StoredClient: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var tokenHash: String
    public var created: Date
    public var lastUsed: Date?

    public init(id: String, name: String, tokenHash: String, created: Date, lastUsed: Date? = nil) {
        self.id = id
        self.name = name
        self.tokenHash = tokenHash
        self.created = created
        self.lastUsed = lastUsed
    }
}

extension StoredClient: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "StoredClient(id: \(id), name: \(name))"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: ["id": id, "name": name], displayStyle: .struct)
    }
}

/// Everything the server keeps between launches. Holds hashes only.
public struct MCPState: Codable, Equatable, Sendable {
    public var isServerOn: Bool
    public var port: Int?
    public var toolSwitches: [String: Bool]
    public var clients: [StoredClient]
    /// Clients that signed in by themselves after the person allowed them.
    public var signIns: [StoredSignIn] = []
    /// Clients dropped while decoding; the file store reads it once at load and resets it.
    var droppedClientCount = 0

    public init(isServerOn: Bool, port: Int?, toolSwitches: [String: Bool], clients: [StoredClient]) {
        self.isServerOn = isServerOn
        self.port = port
        self.toolSwitches = toolSwitches
        self.clients = clients
    }

    /// Server off, every switchable tool at its catalogue default, no clients.
    public static var defaults: MCPState {
        MCPState(isServerOn: false, port: nil, toolSwitches: defaultSwitches, clients: [])
    }

    static var defaultSwitches: [String: Bool] {
        Dictionary(uniqueKeysWithValues: ToolCatalog.all
            .filter { $0.name != ToolCatalog.alwaysOn }
            .map { ($0.name, $0.defaultOn) })
    }

    /// Version 2: a tool that writes can reach a real store. A switch saved before that was turned
    /// on for sample data only, so it does not carry over.
    public static let currentVersion = 2

    private enum CodingKeys: String, CodingKey {
        case version, isServerOn, port, toolSwitches, clients, signIns
    }

    /// Fails closed. A missing version reads as 1; a higher one throws `unsupportedVersion`. Missing
    /// fields take their defaults, unknown tool names are dropped, a tool added later takes its
    /// default and a port outside 1...65535 is ignored. Client names are cleaned (an empty one drops the
    /// client), a hash that is not 64 lowercase hex characters drops the client, and duplicate ids or
    /// duplicate hashes make the file corrupt. Sign-ins follow the same rules (ids and hashes are unique
    /// across both lists); a file without them, from an earlier version, has none.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        guard version <= Self.currentVersion else { throw MCPStateIssue.Failure.unsupportedVersion }
        isServerOn = try container.decodeIfPresent(Bool.self, forKey: .isServerOn) ?? false
        let decodedPort = try container.decodeIfPresent(Int.self, forKey: .port)
        port = decodedPort.flatMap { (1 ... 65535).contains($0) ? $0 : nil }
        let saved = try container.decodeIfPresent([String: Bool].self, forKey: .toolSwitches) ?? [:]
        var switches = Self.defaultSwitches
        let writers = Set(ToolCatalog.all.filter(\.writes).map(\.name))
        for (name, value) in saved where switches[name] != nil {
            // Fails closed: an older file never leaves a writing tool on.
            switches[name] = version < 2 && writers.contains(name) ? false : value
        }
        toolSwitches = switches
        let decoded = try container.decodeIfPresent([StoredClient].self, forKey: .clients) ?? []
        let decodedSignIns = try container.decodeIfPresent([StoredSignIn].self, forKey: .signIns) ?? []
        let ids = decoded.map(\.id) + decodedSignIns.map(\.id)
        guard Set(ids).count == ids.count else { throw MCPStateIssue.Failure.duplicate }
        var seenHashes: Set<String> = []
        var kept: [StoredClient] = []
        for var client in decoded {
            guard Self.isHash(client.tokenHash), let name = ClientName.clean(client.name) else { continue }
            guard seenHashes.insert(client.tokenHash).inserted else { throw MCPStateIssue.Failure.duplicate }
            client.name = name
            kept.append(client)
        }
        clients = kept
        signIns = try Self.validated(decodedSignIns, seenHashes: &seenHashes)
        droppedClientCount = decoded.count - kept.count + decodedSignIns.count - signIns.count
    }

    /// Drops a sign-in with an empty name, a bad hash, an access hash without an expiry or no loopback
    /// redirect address; a hash seen before makes the file corrupt.
    private static func validated(
        _ decoded: [StoredSignIn], seenHashes: inout Set<String>
    ) throws -> [StoredSignIn] {
        var kept: [StoredSignIn] = []
        for var signIn in decoded {
            guard isHash(signIn.refreshHash), let name = ClientName.clean(signIn.name),
                  signIn.accessHash.map(isHash) ?? true, (signIn.accessHash == nil) == (signIn.accessExpiry == nil)
            else { continue }
            let redirects = signIn.redirectURIs.filter { LoopbackRedirect($0) != nil }
            guard !redirects.isEmpty else { continue }
            for hash in [signIn.refreshHash] + (signIn.accessHash.map { [$0] } ?? []) {
                guard seenHashes.insert(hash).inserted else { throw MCPStateIssue.Failure.duplicate }
            }
            signIn.name = name
            signIn.redirectURIs = redirects
            kept.append(signIn)
        }
        return kept
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.currentVersion, forKey: .version)
        try container.encode(isServerOn, forKey: .isServerOn)
        try container.encodeIfPresent(port, forKey: .port)
        try container.encode(toolSwitches, forKey: .toolSwitches)
        try container.encode(clients, forKey: .clients)
        try container.encode(signIns, forKey: .signIns)
    }

    static func isHash(_ text: String) -> Bool {
        text.utf8.count == 64 && text.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }
    }
}

extension MCPState: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "MCPState(isServerOn: \(isServerOn), port: \(port.map(String.init) ?? "nil"), clients: \(clients.count), "
            + "signIns: \(signIns.count))"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: [
            "isServerOn": isServerOn, "port": port as Any, "toolSwitches": toolSwitches, "clientCount": clients.count,
            "signInCount": signIns.count
        ], displayStyle: .struct)
    }
}

/// Why the saved state was not used. The app shows `message`; the server stays off with no clients.
public struct MCPStateIssue: Error, Equatable, Sendable, CustomStringConvertible {
    public enum Kind: Equatable, Sendable {
        case corrupt
        case unreadable
        case unsupportedVersion
        /// Not fatal: some clients were invalid and have been removed from the saved file.
        case clientsDropped
    }

    /// What decoding throws for a file that is well-formed JSON but cannot be trusted.
    enum Failure: Error {
        case unsupportedVersion
        case duplicate
    }

    public let kind: Kind
    public let message: String

    public var description: String {
        message
    }

    static let corrupt = MCPStateIssue(
        kind: .corrupt,
        message: "The saved MCP settings could not be read. They were set aside, so the server is off "
            + "and has no clients. Turn it on and create a token again."
    )
    static let unsupportedVersion = MCPStateIssue(
        kind: .unsupportedVersion,
        message: "The saved MCP settings come from a newer version of the app. They were set aside, so the "
            + "server is off and has no clients."
    )
    /// Count only: no names and no hashes.
    static func clientsDropped(_ count: Int) -> MCPStateIssue {
        MCPStateIssue(
            kind: .clientsDropped,
            message: "\(count) saved \(count == 1 ? "client was" : "clients were") invalid and removed."
                + " Create a token again if an assistant can no longer connect."
        )
    }

    static let unreadable = MCPStateIssue(
        kind: .unreadable,
        message: "The saved MCP settings could not be opened. The server is off with no clients. Turn it on and create a token again."
    )
}

/// How a state step reaches the disk.
public enum MCPPersistence: Equatable, Sendable {
    /// Memory only (a retry of an earlier failed save may still happen).
    case none
    /// Saved at once. When the save fails: with `failClosed` the change still takes effect in memory
    /// (a revoke, a tool or the server switched off) and the error is thrown; without it the change is
    /// not applied (anything that widens access) and the error is thrown.
    case required(failClosed: Bool)
    /// Saved at once when possible; a failed save throws but the change stays in memory.
    case opportunistic
}

/// The result of one state step: what the caller gets back, and how the change reaches the disk.
public struct MCPStateStep<Value: Sendable>: Sendable {
    public let value: Value
    public let persistence: MCPPersistence

    public init(_ value: Value, persistence: MCPPersistence = .required(failClosed: false)) {
        self.value = value
        self.persistence = persistence
    }
}

public typealias MCPStateChange<Value: Sendable> = @Sendable (inout MCPState) throws -> MCPStateStep<Value>

public protocol MCPStateStore: Sendable {
    func load() async throws -> MCPState
    /// Loads, applies `body` and saves as the step says, all as one step, so no other change can land in
    /// between. Every store implements this itself; there is no load-then-save default.
    func transact<Value: Sendable>(_ body: MCPStateChange<Value>) async throws -> Value
    /// Set when the last load had to discard or repair the saved file.
    func loadIssue() async -> MCPStateIssue?
}

public extension MCPStateStore {
    /// One step that is saved at once. Pass `failClosed: true` for a change that only narrows access.
    func update<Value: Sendable>(
        failClosed: Bool = false,
        _ body: @Sendable (inout MCPState) throws -> Value
    ) async throws -> Value {
        try await transact { state in
            try MCPStateStep(body(&state), persistence: .required(failClosed: failClosed))
        }
    }

    func loadIssue() async -> MCPStateIssue? {
        nil
    }
}
