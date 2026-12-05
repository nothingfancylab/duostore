import CryptoKit
import DuostoreCore
import Foundation
import Synchronization

/// Hashing and comparing tokens. Only the hash is ever stored.
enum TokenHasher {
    /// Lowercase hex SHA-256 of the token's UTF-8 bytes.
    static func hash(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Compares every byte of two inputs of the same length whatever the result; other lengths are unequal.
    static func constantTimeEqual(_ lhs: [UInt8], _ rhs: [UInt8]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var difference: UInt8 = 0
        for index in 0 ..< lhs.count {
            difference |= lhs[index] ^ rhs[index]
        }
        return difference == 0
    }

    /// "dsk_" and 32 random bytes as unpadded base64url: 47 bytes in all.
    static func makeToken() -> String {
        let encoded = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return prefix + encoded
    }

    static let prefix = "dsk_"
    static let tokenLength = 47

    /// A token that cannot be ours is turned away before it is hashed.
    static func hasTokenShape(_ token: String) -> Bool {
        token.utf8.count == tokenLength && token.hasPrefix(prefix)
    }
}

/// Shared by the store and the closures it hands to the state store.
final class SavedTimes: Sendable {
    let box = Mutex<[String: Date]>([:])
}

/// Issues, checks and revokes access tokens, and keeps the tool switches in the same state.
/// Tokens are returned once and never stored; the state holds hashes.
public actor TokenStore: ToolSettings, CustomReflectable {
    /// How much older the saved `lastUsed` may be before an authentication saves a new one.
    static let lastUsedSaveInterval: TimeInterval = 60

    private let store: any MCPStateStore
    private let now: @Sendable () -> Date
    /// The `lastUsed` each client has on disk, so busy use does not write on every request.
    private let saved = SavedTimes()

    public init(store: any MCPStateStore, now: @escaping @Sendable () -> Date) {
        self.store = store
        self.now = now
    }

    public nonisolated var customMirror: Mirror {
        Mirror(self, children: [], displayStyle: .class)
    }

    /// Registers a client and returns its token. The name is cleaned; empty throws `MCPError.invalidName`;
    /// a name already in use gets " 2", " 3" and so on. Saved at once.
    public func create(named name: String) async throws -> String {
        guard let base = ClientName.clean(name) else { throw MCPError.invalidName }
        let token = TokenHasher.makeToken()
        let hash = TokenHasher.hash(token)
        let created = now()
        let id = UUID().uuidString.lowercased()
        try await store.update { state in
            let unique = ClientName.unique(base, among: state.clients.map(\.name))
            state.clients.append(StoredClient(id: id, name: unique, tokenHash: hash, created: created))
        }
        return token
    }

    /// The client that owns `token`, with `lastUsed` set to now; nil for anything else.
    /// Matching, setting `lastUsed` and answering are one step of the store, so a client revoked before
    /// the step is never returned. `lastUsed` is kept in memory and saved only when the saved one is
    /// missing or more than a minute old; a failed save never turns a valid token away.
    public func client(for token: String) async -> MCPClient? {
        guard TokenHasher.hasTokenShape(token) else { return nil }
        let presented = Array(TokenHasher.hash(token).utf8)
        let used = now()
        if let found = try? await authenticate(presented, used: used, mayPersist: true) {
            return found.client
        }
        return try? await authenticate(presented, used: used, mayPersist: false).client
    }

    private struct Authentication: Sendable {
        let client: MCPClient?
        /// Set when the step asked for a save and it succeeded.
        let saveRequested: Bool
    }

    private func authenticate(_ presented: [UInt8], used: Date, mayPersist: Bool) async throws -> Authentication {
        let saved = saved
        let interval = Self.lastUsedSaveInterval
        let result = try await store.transact { state in
            var matched: Int?
            for index in state.clients.indices {
                let stored = Array(state.clients[index].tokenHash.utf8)
                if TokenHasher.constantTimeEqual(presented, stored) {
                    matched = index
                }
            }
            guard let index = matched else {
                return MCPStateStep(Authentication(client: nil, saveRequested: false), persistence: .none)
            }
            let id = state.clients[index].id
            let onDisk = saved.box.withLock { $0[id] } ?? state.clients[index].lastUsed
            state.clients[index].lastUsed = used
            let due = onDisk.map { used.timeIntervalSince($0) > interval } ?? true
            let persist = mayPersist && due
            let client = MCPClient(id: id, name: state.clients[index].name, lastUsed: used)
            return MCPStateStep(
                Authentication(client: client, saveRequested: persist),
                persistence: persist ? .opportunistic : .none
            )
        }
        if result.saveRequested, let id = result.client?.id {
            // Only a save that went through counts; a failed one is tried again at the next step.
            saved.box.withLock { $0[id] = used }
        }
        return result
    }

    /// Removes the client; its token stops working. An unknown id is ignored. Saved at once.
    public func revoke(_ id: String) async throws {
        try await store.update(failClosed: true) { state in
            state.clients.removeAll { $0.id == id }
        }
        saved.box.withLock { _ = $0.removeValue(forKey: id) }
    }

    public func clients() async -> [MCPClient] {
        guard let state = try? await store.load() else { return [] }
        return state.clients.map { MCPClient(id: $0.id, name: $0.name, lastUsed: $0.lastUsed) }
    }

    // MARK: ToolSettings

    public func isOn(_ tool: String) async -> Bool {
        if tool == ToolCatalog.alwaysOn {
            return true
        }
        guard let descriptor = ToolCatalog.all.first(where: { $0.name == tool }),
              let state = try? await store.load() else { return false }
        return state.toolSwitches[tool] ?? descriptor.defaultOn
    }

    public func setOn(_ tool: String, _ isOn: Bool) async throws {
        guard tool != ToolCatalog.alwaysOn, ToolCatalog.all.contains(where: { $0.name == tool }) else { return }
        try await store.update(failClosed: !isOn) { $0.toolSwitches[tool] = isOn }
    }
}
