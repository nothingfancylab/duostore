import DuostoreCore
import Foundation

/// The tokens a signed-in client gets. Returned once, to the client; only their hashes are stored.
struct IssuedTokens: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let access: String
    let refresh: String
    let expiresIn: Int

    var description: String {
        "IssuedTokens(expiresIn: \(expiresIn))"
    }

    var debugDescription: String {
        description
    }

    var customMirror: Mirror {
        Mirror(self, children: ["expiresIn": expiresIn], displayStyle: .struct)
    }
}

/// What a refresh came to.
enum RefreshOutcome: Sendable {
    case issued(IssuedTokens)
    /// No signed-in client has this id (never had, or the person removed it).
    case unknownClient
    /// The client is known, the refresh token is not its current one.
    case invalidGrant
}

/// A client the person allowed earlier, as `/authorize` needs it.
struct KnownSignIn: Sendable {
    let name: String
    let redirectURIs: [String]
}

extension TokenStore {
    /// How long an access token works.
    static let accessLifetime: TimeInterval = 3600

    /// Saves the client the person allowed and returns its first tokens. A client id that signed in before
    /// keeps its entry and name and gets new tokens; the old ones stop working. Saved before it returns.
    func signIn(clientID: String, name: String, redirectURIs: [String]) async throws -> IssuedTokens {
        let tokens = Self.newTokens()
        let issued = now()
        let refreshHash = TokenHasher.hash(tokens.refresh)
        let accessHash = TokenHasher.hash(tokens.access)
        let expiry = issued.addingTimeInterval(Self.accessLifetime)
        try await store.update { state in
            if let index = state.signIns.firstIndex(where: { $0.id == clientID }) {
                state.signIns[index].refreshHash = refreshHash
                state.signIns[index].accessHash = accessHash
                state.signIns[index].accessExpiry = expiry
                state.signIns[index].redirectURIs = redirectURIs
                return
            }
            let base = ClientName.clean(name) ?? SignInBroker.unnamedClient
            let unique = ClientName.unique(base, among: state.clients.map(\.name) + state.signIns.map(\.name))
            state.signIns.append(StoredSignIn(
                id: clientID, name: unique, redirectURIs: redirectURIs, created: issued,
                refreshHash: refreshHash, accessHash: accessHash, accessExpiry: expiry
            ))
        }
        return tokens
    }

    /// Replaces the client's tokens when `refreshToken` is its current one; the old refresh token stops
    /// working. Saved before it returns, so a failed save leaves the old tokens in place.
    func refresh(clientID: String, refreshToken: String) async throws -> RefreshOutcome {
        let presented = TokenHasher.hasTokenShape(refreshToken, prefix: TokenHasher.refreshPrefix)
            ? Array(TokenHasher.hash(refreshToken).utf8) : []
        let tokens = Self.newTokens()
        let expiry = now().addingTimeInterval(Self.accessLifetime)
        return try await store.transact { state in
            guard let index = state.signIns.firstIndex(where: { $0.id == clientID }) else {
                return MCPStateStep(.unknownClient, persistence: .none)
            }
            guard TokenHasher.match(presented, in: [state.signIns[index].refreshHash]) != nil else {
                return MCPStateStep(.invalidGrant, persistence: .none)
            }
            state.signIns[index].refreshHash = TokenHasher.hash(tokens.refresh)
            state.signIns[index].accessHash = TokenHasher.hash(tokens.access)
            state.signIns[index].accessExpiry = expiry
            return MCPStateStep(.issued(tokens))
        }
    }

    /// The signed-in client with this id, if the person has not removed it.
    func knownSignIn(_ clientID: String) async -> KnownSignIn? {
        guard let state = try? await store.load(),
              let found = state.signIns.first(where: { $0.id == clientID }) else { return nil }
        return KnownSignIn(name: found.name, redirectURIs: found.redirectURIs)
    }

    private static func newTokens() -> IssuedTokens {
        IssuedTokens(
            access: TokenHasher.makeToken(prefix: TokenHasher.accessPrefix),
            refresh: TokenHasher.makeToken(prefix: TokenHasher.refreshPrefix),
            expiresIn: Int(accessLifetime)
        )
    }
}
