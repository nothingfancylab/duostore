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

    /// `prefix` and 32 random bytes as unpadded base64url: 47 bytes in all.
    static func makeToken(prefix: String = prefix) -> String {
        prefix + randomString()
    }

    /// 32 random bytes as unpadded base64url (43 characters).
    static func randomString() -> String {
        base64URL(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// A token created on the MCP screen.
    static let prefix = "dsk_"
    /// An access token a signed-in client got; it expires.
    static let accessPrefix = "dsa_"
    /// A refresh token a signed-in client got; it is replaced at every use.
    static let refreshPrefix = "dsr_"
    static let tokenLength = 47

    /// A token that cannot be ours is turned away before it is hashed.
    static func hasTokenShape(_ token: String, prefix: String = prefix) -> Bool {
        token.utf8.count == tokenLength && token.hasPrefix(prefix)
    }

    /// The index of the one stored hash that equals `presented`; every hash is compared.
    static func match(_ presented: [UInt8], in hashes: [String?]) -> Int? {
        var matched: Int?
        for (index, hash) in hashes.enumerated() {
            if let hash, constantTimeEqual(presented, Array(hash.utf8)) {
                matched = index
            }
        }
        return matched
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

    let store: any MCPStateStore
    let now: @Sendable () -> Date
    /// The `lastUsed` each client has on disk, so busy use does not write on every request.
    let saved = SavedTimes()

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
            let unique = ClientName.unique(base, among: state.clients.map(\.name) + state.signIns.map(\.name))
            state.clients.append(StoredClient(id: id, name: unique, tokenHash: hash, created: created))
        }
        return token
    }

    /// The client that owns `token`, with `lastUsed` set to now; nil for anything else.
    /// A token from the MCP screen, or a signed-in client's access token that has not expired.
    /// Matching, setting `lastUsed` and answering are one step of the store, so a client revoked before
    /// the step is never returned. `lastUsed` is kept in memory and saved only when the saved one is
    /// missing or more than a minute old; a failed save never turns a valid token away.
    public func client(for token: String) async -> MCPClient? {
        let signIn: Bool
        if TokenHasher.hasTokenShape(token) {
            signIn = false
        } else if TokenHasher.hasTokenShape(token, prefix: TokenHasher.accessPrefix) {
            signIn = true
        } else {
            return nil
        }
        let presented = Array(TokenHasher.hash(token).utf8)
        let used = now()
        if let found = try? await authenticate(presented, signIn: signIn, used: used, mayPersist: true) {
            return found.client
        }
        return try? await authenticate(presented, signIn: signIn, used: used, mayPersist: false).client
    }

    private struct Authentication: Sendable {
        let client: MCPClient?
        /// Set when the step asked for a save and it succeeded.
        let saveRequested: Bool
    }

    private func authenticate(
        _ presented: [UInt8], signIn: Bool, used: Date, mayPersist: Bool
    ) async throws -> Authentication {
        let saved = saved
        let interval = Self.lastUsedSaveInterval
        let result = try await store.transact { state in
            // The matched client with the `lastUsed` it had before this step.
            let found: MCPClient
            if signIn {
                let hashes = state.signIns.map { $0.validAccessHash(at: used) }
                guard let index = TokenHasher.match(presented, in: hashes) else {
                    return MCPStateStep(Authentication(client: nil, saveRequested: false), persistence: .none)
                }
                let entry = state.signIns[index]
                found = MCPClient(id: entry.id, name: entry.name, lastUsed: entry.lastUsed, access: .signIn)
                state.signIns[index].lastUsed = used
            } else {
                guard let index = TokenHasher.match(presented, in: state.clients.map(\.tokenHash)) else {
                    return MCPStateStep(Authentication(client: nil, saveRequested: false), persistence: .none)
                }
                let entry = state.clients[index]
                found = MCPClient(id: entry.id, name: entry.name, lastUsed: entry.lastUsed)
                state.clients[index].lastUsed = used
            }
            let onDisk = saved.box.withLock { $0[found.id] } ?? found.lastUsed
            let due = onDisk.map { used.timeIntervalSince($0) > interval } ?? true
            let persist = mayPersist && due
            let client = MCPClient(id: found.id, name: found.name, lastUsed: used, access: found.access)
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

    /// Removes the client, whether it has a token or signed in; its tokens stop working. An unknown id is
    /// ignored. Saved at once.
    public func revoke(_ id: String) async throws {
        try await store.update(failClosed: true) { state in
            state.clients.removeAll { $0.id == id }
            state.signIns.removeAll { $0.id == id }
        }
        saved.box.withLock { _ = $0.removeValue(forKey: id) }
    }

    public func clients() async -> [MCPClient] {
        guard let state = try? await store.load() else { return [] }
        return state.clients.map { MCPClient(id: $0.id, name: $0.name, lastUsed: $0.lastUsed) }
            + state.signIns.map { MCPClient(id: $0.id, name: $0.name, lastUsed: $0.lastUsed, access: .signIn) }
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
