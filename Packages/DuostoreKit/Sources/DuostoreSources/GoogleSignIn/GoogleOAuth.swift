import DuostoreCore
import Foundation

/// Google's token endpoint for an installed app's OAuth client: the code exchange after the browser sign-in
/// and the refresh of an access token. Only the `error` code of a refused request is read, never the rest
/// of its body; no token reaches an error or a log.
struct GoogleOAuthClient: Sendable {
    struct Tokens: Sendable {
        let accessToken: String
        let expiresIn: Int
        let refreshToken: String?
    }

    /// The exchange or refresh was refused because the code or the refresh token is no longer good.
    static let signInFailed = SourceFailure("Google did not accept the sign-in. Choose Sign In with Google… to try "
        + "again.")
    static let noRefreshToken = SourceFailure("Google did not let Duostore stay signed in. Remove Duostore at "
        + "myaccount.google.com/permissions, then choose Sign In with Google… again.")

    let clientID: String
    let clientSecret: String
    let transport: any HTTPTransport
    var tokenURL = GoogleAuthorization.tokenURL

    /// Exchanges the authorization code for tokens; a refused code is `signInFailed`.
    func exchange(code: String, verifier: String, redirectURI: String) async throws -> Tokens {
        do {
            return try await post([
                ("grant_type", "authorization_code"), ("code", code), ("code_verifier", verifier),
                ("client_id", clientID), ("client_secret", clientSecret), ("redirect_uri", redirectURI)
            ])
        } catch SourceError.unauthorized {
            throw Self.signInFailed
        }
    }

    /// A new access token. A refresh token Google no longer accepts (`invalid_grant`: revoked, expired, or
    /// the consent screen is in Testing and 7 days passed) is `SourceError.unauthorized`.
    func refresh(_ refreshToken: String) async throws -> Tokens {
        try await post([
            ("grant_type", "refresh_token"), ("refresh_token", refreshToken),
            ("client_id", clientID), ("client_secret", clientSecret)
        ])
    }

    private func post(_ fields: [(String, String)]) async throws -> Tokens {
        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = Data(fields.map { "\($0.0)=\(GooglePlayTokenSource.formEncoded($0.1))" }
            .joined(separator: "&").utf8)
        let (data, response) = try await transport.send(request)
        guard (200 ..< 300).contains(response.statusCode) else {
            throw Self.error(status: response.statusCode, data, response)
        }
        guard let body = try? JSONDecoder().decode(TokenBody.self, from: data),
              let access = body.access_token, !access.isEmpty, let expires = body.expires_in, expires > 0
        else { throw SourceError.badResponse }
        return Tokens(accessToken: access, expiresIn: expires, refreshToken: body.refresh_token)
    }

    /// `invalid_grant` is a sign-in Google no longer accepts; `invalid_client` a wrong client ID or secret.
    static func error(status: Int, _ data: Data, _ response: HTTPURLResponse) -> SourceError {
        let code = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error
        switch (status, code) {
        case (_, "invalid_grant"): return .unauthorized
        case (_, "invalid_client"), (_, "unauthorized_client"), (401, _): return .invalidKey
        case (403, _): return .forbidden
        case (429, _): return .rateLimited(retryAfter: ASCClient.retryAfter(response))
        default: return .http(status: status, code: nil)
        }
    }

    // swiftlint:disable identifier_name
    private struct TokenBody: Decodable {
        let access_token: String?
        let expires_in: Int?
        let refresh_token: String?
    }

    // swiftlint:enable identifier_name

    private struct ErrorBody: Decodable {
        let error: String?
    }
}

/// The access tokens of one sign-in, in memory only, refreshed with the stored refresh token and reused
/// until 60 s before they expire.
actor GoogleOAuthTokens: CustomReflectable {
    private static let refreshMargin: TimeInterval = 60

    private let client: GoogleOAuthClient
    private let refreshToken: String
    private let now: @Sendable () -> Date
    private var cached: (token: String, expiry: Date)?

    init(client: GoogleOAuthClient, refreshToken: String, now: @escaping @Sendable () -> Date) {
        self.client = client
        self.refreshToken = refreshToken
        self.now = now
    }

    nonisolated var customMirror: Mirror {
        Mirror(self, children: ["state": "redacted"], displayStyle: .class)
    }

    func token() async throws -> String {
        let current = now()
        if let cached, current <= cached.expiry.addingTimeInterval(-Self.refreshMargin) {
            return cached.token
        }
        let tokens = try await client.refresh(refreshToken)
        cached = (tokens.accessToken, current.addingTimeInterval(TimeInterval(min(tokens.expiresIn, 3600))))
        return tokens.accessToken
    }

    /// Forgets the access token after the API refused it, so the next `token()` refreshes.
    func invalidate() {
        cached = nil
    }
}

/// What a browser sign-in needs from the app: how to open a page in the person's browser. The app gives one
/// that opens the default browser; the package never opens one itself.
public struct BrowserSignIn: Sendable {
    let open: @Sendable (URL) async -> Void
    let receiver: @Sendable (_ state: String) async throws -> any RedirectReceiver

    public init(open: @escaping @Sendable (URL) async -> Void) {
        self.init(open: open) { try await LoopbackReceiver.start(state: $0) }
    }

    init(
        open: @escaping @Sendable (URL) async -> Void,
        receiver: @escaping @Sendable (_ state: String) async throws -> any RedirectReceiver
    ) {
        self.open = open
        self.receiver = receiver
    }

    static let unavailable = SourceFailure("Signing in in the browser is not available here.")

    /// One sign-in: listens on the loopback address, opens Google's consent page, waits for the redirect and
    /// exchanges its code (with the PKCE verifier) for tokens. Returns the refresh token.
    func refreshToken(client: GoogleOAuthClient, scope: String) async throws -> String {
        let pkce = try PKCE.random()
        let state = try PKCE.state()
        let receiver = try await receiver(state)
        defer { receiver.stop() }
        guard let url = GoogleAuthorization.url(
            clientID: client.clientID, redirectURI: receiver.redirectURI, scope: scope, state: state,
            challenge: pkce.challenge
        ) else { throw RedirectRequest.notFinished }
        await open(url)
        let code = try await receiver.code()
        try Task.checkCancellation()
        let tokens = try await client.exchange(code: code, verifier: pkce.verifier, redirectURI: receiver.redirectURI)
        guard let refresh = tokens.refreshToken, !refresh.isEmpty else { throw GoogleOAuthClient.noRefreshToken }
        return refresh
    }
}
