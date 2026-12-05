import CryptoKit
import DuostoreCore
import Foundation

/// The sign-in a client asked for at `/authorize`, already checked by the server.
struct AuthorizeParameters: Sendable {
    let clientID: String
    let redirectURI: String
    let challenge: String
    let state: String?
    /// `http://127.0.0.1:<port>` or `http://localhost:<port>`, as the client reached the server.
    let issuer: String
}

/// Why `/authorize` was refused. Each case is a plain page in the browser; none redirects.
enum AuthorizeRefusal: Error, Equatable {
    case unknownClient
    case redirectMismatch
    /// Another sign-in is waiting for the person.
    case busy
}

/// Where a sign-in stands, for the browser that waits on it.
enum SignInWait: Equatable {
    case unknown
    case pending
    /// Decided or timed out: the browser goes to this address.
    case done(String)
}

/// What a code exchange came to.
enum ExchangeOutcome: Sendable {
    case issued(IssuedTokens)
    case invalidGrant
}

/// The in-memory half of signing in: client registrations, the one sign-in waiting for the person, and
/// the codes handed out after "Allow". Nothing here is saved; a client is saved once it exchanges its code.
///
/// Only the app answers a waiting sign-in, through `decide(_:allow:)`. No HTTP request can: the browser
/// only waits, and gets the outcome when the person has chosen or the time is up.
public actor SignInBroker: CustomReflectable {
    static let unnamedClient = "Unnamed client"
    static let registrationLimit = 20
    static let registrationLifetime: TimeInterval = 600
    static let codeLifetime: TimeInterval = 60

    struct Registration: Sendable {
        let clientID: String
        let name: String
        let redirectURIs: [String]
        let created: Date
    }

    private struct Approval {
        let request: MCPSignInRequest
        let parameters: AuthorizeParameters
        let redirect: LoopbackRedirect
        let redirectURIs: [String]
        /// Set once decided or timed out.
        var location: String?
    }

    private struct Grant {
        let clientID: String
        let name: String
        let redirectURI: String
        let redirectURIs: [String]
        let challenge: String
        let expiry: Date
    }

    /// The waiting sign-in whenever it changes; nil once it is answered, timed out or cancelled.
    /// Meant for one reader, the app.
    public nonisolated let requests: AsyncStream<MCPSignInRequest?>
    private let updates: AsyncStream<MCPSignInRequest?>.Continuation
    private let tokens: TokenStore
    private let now: @Sendable () -> Date
    private let approvalTimeout: Duration
    private var registrations: [Registration] = []
    private var approval: Approval?
    /// Keyed by the code's hash.
    private var grants: [String: Grant] = [:]

    /// `approvalTimeout`: how long a sign-in waits for the person before it counts as denied.
    public init(tokens: TokenStore, now: @escaping @Sendable () -> Date, approvalTimeout: Duration = .seconds(120)) {
        self.tokens = tokens
        self.now = now
        self.approvalTimeout = approvalTimeout
        (requests, updates) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    /// Holds codes and the redirect that carries one: nothing is shown.
    public nonisolated var customMirror: Mirror {
        Mirror(self, children: [], displayStyle: .class)
    }

    // MARK: Registration

    /// Keeps a new client for ten minutes, the newest twenty at most. `redirectURIs` are already checked.
    func register(name: String?, redirectURIs: [String]) -> Registration {
        let date = now()
        registrations.removeAll { date.timeIntervalSince($0.created) > Self.registrationLifetime }
        let registration = Registration(
            clientID: UUID().uuidString.lowercased(), name: ClientName.clean(name) ?? Self.unnamedClient,
            redirectURIs: redirectURIs, created: date
        )
        registrations.append(registration)
        if registrations.count > Self.registrationLimit {
            registrations.removeFirst(registrations.count - Self.registrationLimit)
        }
        return registration
    }

    // MARK: Approval

    /// Starts a sign-in for the person to answer in the app and returns its id. The client must be known
    /// (registered in the last ten minutes, or allowed earlier and not removed) and the redirect address
    /// one it registered. Only one sign-in waits at a time.
    func begin(_ parameters: AuthorizeParameters) async throws(AuthorizeRefusal) -> String {
        let date = now()
        let fresh = registrations.last {
            $0.clientID == parameters.clientID && date.timeIntervalSince($0.created) <= Self.registrationLifetime
        }
        let known: KnownSignIn? = if let fresh {
            KnownSignIn(name: fresh.name, redirectURIs: fresh.redirectURIs)
        } else {
            await tokens.knownSignIn(parameters.clientID)
        }
        guard let known else { throw .unknownClient }
        guard let redirect = LoopbackRedirect(parameters.redirectURI),
              known.redirectURIs.contains(where: { LoopbackRedirect($0).map(redirect.matches) ?? false })
        else { throw .redirectMismatch }
        // Checked after the await above, so two requests cannot both pass.
        if let approval, approval.location == nil {
            throw .busy
        }
        let request = MCPSignInRequest(
            id: TokenHasher.randomString(), clientName: known.name, redirectHost: redirect.host
        )
        approval = Approval(
            request: request, parameters: parameters, redirect: redirect, redirectURIs: known.redirectURIs
        )
        updates.yield(request)
        let timeout = approvalTimeout
        Task { [weak self] in
            try? await Task.sleep(for: timeout)
            await self?.finish(request.id, allow: false)
        }
        return request.id
    }

    /// The sign-in waiting for the person, if any.
    public func pendingRequest() -> MCPSignInRequest? {
        guard let approval, approval.location == nil else { return nil }
        return approval.request
    }

    /// The person's answer. An id that is not the waiting sign-in, or one already answered, is ignored.
    public func decide(_ id: String, allow: Bool) {
        finish(id, allow: allow)
    }

    /// Denies the waiting sign-in, if any; the server calls it when it stops.
    public func cancelPending() {
        if let id = pendingRequest()?.id {
            finish(id, allow: false)
        }
    }

    /// Where the sign-in `id` stands. Asking again after it ended gives the same address, so a browser
    /// that reloads still gets there.
    func wait(_ id: String) -> SignInWait {
        guard let approval, TokenHasher.constantTimeEqual(Array(approval.request.id.utf8), Array(id.utf8)) else {
            return .unknown
        }
        return approval.location.map(SignInWait.done) ?? .pending
    }

    private func finish(_ id: String, allow: Bool) {
        guard var current = approval, current.request.id == id, current.location == nil else { return }
        let parameters = current.parameters
        var answer: [(String, String)]
        if allow {
            let code = TokenHasher.randomString()
            grants = grants.filter { $0.value.expiry > now() }
            grants[TokenHasher.hash(code)] = Grant(
                clientID: parameters.clientID, name: current.request.clientName,
                redirectURI: parameters.redirectURI, redirectURIs: current.redirectURIs,
                challenge: parameters.challenge, expiry: now().addingTimeInterval(Self.codeLifetime)
            )
            answer = [("code", code)]
        } else {
            answer = [("error", "access_denied")]
        }
        if let state = parameters.state {
            answer.append(("state", state))
        }
        answer.append(("iss", parameters.issuer))
        current.location = current.redirect.url(adding: answer)
        approval = current
        updates.yield(nil)
    }

    // MARK: Codes

    /// Exchanges a code once: it must be current, for this client and redirect address, and `verifier` must
    /// hash to the challenge the sign-in began with. A code is gone after the first try, right or wrong.
    func exchange(
        code: String, clientID: String, redirectURI: String, verifier: String
    ) async throws -> ExchangeOutcome {
        guard let grant = grants.removeValue(forKey: TokenHasher.hash(code)), grant.expiry > now(),
              grant.clientID == clientID, grant.redirectURI == redirectURI,
              Self.verifierMatches(verifier, challenge: grant.challenge) else { return .invalidGrant }
        return try await .issued(tokens.signIn(
            clientID: grant.clientID, name: grant.name, redirectURIs: grant.redirectURIs
        ))
    }

    /// BASE64URL(SHA256(verifier)) against the challenge, in constant time. A verifier is 43 to 128
    /// unreserved characters (RFC 7636).
    static func verifierMatches(_ verifier: String, challenge: String) -> Bool {
        guard (43 ... 128).contains(verifier.utf8.count), verifier.utf8.allSatisfy(isUnreserved) else { return false }
        let computed = TokenHasher.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        return TokenHasher.constantTimeEqual(Array(computed.utf8), Array(challenge.utf8))
    }

    /// A challenge is 43 to 128 unreserved characters; S256 gives exactly 43.
    static func isChallenge(_ text: String) -> Bool {
        (43 ... 128).contains(text.utf8.count) && text.utf8.allSatisfy(isUnreserved)
    }

    private static func isUnreserved(_ byte: UInt8) -> Bool {
        switch byte {
        case 0x30 ... 0x39, 0x41 ... 0x5A, 0x61 ... 0x7A, 0x2D, 0x2E, 0x5F, 0x7E: true
        default: false
        }
    }
}
