import Foundation
import HTTPTypes
import Hummingbird

/// Signing in (MCP authorization, OAuth 2.1 with PKCE and dynamic client registration), next to tokens
/// created on the MCP screen. Every endpoint follows the `/mcp` rules for `Host` and `Origin`.
extension MCPHTTPServer {
    /// Bodies of `/register` and `/token` are small; anything larger is refused unread.
    static let maxSignInBodyBytes = 16384

    nonisolated func handleSignIn(_ request: Request, port: Int) async -> Response {
        let path = request.uri.path
        let routes: [String: HTTPRequest.Method] = [
            OAuthAddresses.resourceMetadataPath: .get, OAuthAddresses.resourceMetadataRootPath: .get,
            OAuthAddresses.serverMetadataPath: .get, "/register": .post, "/authorize": .get,
            OAuthPages.waitPath: .get, "/token": .post
        ]
        guard let method = routes[path] else { return RequestAdapter.plain(404) }
        guard request.method == method else { return RequestAdapter.plain(405, [.allow: method.rawValue]) }
        guard RequestAdapter.isAllowedHost(request.head.authority, port: port) else {
            return RequestAdapter.plain(421)
        }
        guard RequestAdapter.isAllowedOrigin(request.headers[.origin], port: port) else {
            return RequestAdapter.plain(403)
        }
        let origin = OAuthAddresses.origin(request.head.authority, port: port)
        switch path {
        case OAuthAddresses.resourceMetadataPath, OAuthAddresses.resourceMetadataRootPath:
            return RequestAdapter.json(200, OAuthAddresses.protectedResource(origin: origin))
        case OAuthAddresses.serverMetadataPath:
            return RequestAdapter.json(200, OAuthAddresses.authorizationServer(origin: origin))
        case "/register":
            return await register(request)
        case "/authorize":
            return await authorize(request, origin: origin, port: port)
        case OAuthPages.waitPath:
            return await waitForDecision(request)
        default:
            return await token(request, port: port)
        }
    }

    // MARK: Registration

    /// RFC 7591 for public clients: loopback redirect addresses only, no secret. Kept in memory.
    private nonisolated func register(_ request: Request) async -> Response {
        guard let body = await smallBody(request),
              let metadata = try? JSONDecoder().decode(JSONValue.self, from: body),
              case .object = metadata
        else {
            return RequestAdapter.json(400, ["error": "invalid_client_metadata"])
        }
        let uris = metadata["redirect_uris"]?.arrayValue?.compactMap(\.stringValue) ?? []
        guard (1 ... 10).contains(uris.count), uris.count == metadata["redirect_uris"]?.arrayValue?.count,
              uris.allSatisfy({ LoopbackRedirect($0) != nil })
        else {
            return RequestAdapter.json(400, ["error": "invalid_redirect_uri"])
        }
        let method = metadata["token_endpoint_auth_method"]?.stringValue ?? "none"
        let grants = metadata["grant_types"]?.arrayValue?.compactMap(\.stringValue)
            ?? ["authorization_code", "refresh_token"]
        let responses = metadata["response_types"]?.arrayValue?.compactMap(\.stringValue) ?? ["code"]
        guard method == "none", Set(grants).isSubset(of: ["authorization_code", "refresh_token"]),
              Set(responses).isSubset(of: ["code"])
        else {
            return RequestAdapter.json(400, ["error": "invalid_client_metadata"])
        }
        let registration = await broker.register(name: metadata["client_name"]?.stringValue, redirectURIs: uris)
        var answer: [String: JSONValue] = [
            "client_id": .string(registration.clientID),
            "client_id_issued_at": .number(registration.created.timeIntervalSince1970.rounded(.down)),
            "client_name": .string(registration.name),
            "redirect_uris": .array(uris.map(JSONValue.string)),
            "grant_types": .array(grants.map(JSONValue.string)),
            "response_types": .array(responses.map(JSONValue.string)),
            "token_endpoint_auth_method": "none"
        ]
        if let type = metadata["application_type"]?.stringValue, ["native", "web"].contains(type) {
            answer["application_type"] = .string(type)
        }
        return RequestAdapter.json(201, .object(answer), noStore: true)
    }

    // MARK: Authorization

    /// Checks the request and starts a sign-in the person answers in the app. Every refusal is a page here;
    /// the browser is only ever sent to a redirect address the client registered.
    private nonisolated func authorize(_ request: Request, origin: String, port: Int) async -> Response {
        guard let query = RequestAdapter.formFields(request.uri.query ?? ""),
              query["response_type"] == "code", let clientID = query["client_id"],
              let redirectURI = query["redirect_uri"],
              let challenge = query["code_challenge"], SignInBroker.isChallenge(challenge),
              query["code_challenge_method"] == "S256",
              let resource = query["resource"], OAuthAddresses.resources(port: port).contains(resource),
              (query["state"]?.utf8.count ?? 0) <= 1024
        else {
            return OAuthPages.refused(OAuthPages.badRequest)
        }
        let parameters = AuthorizeParameters(
            clientID: clientID, redirectURI: redirectURI, challenge: challenge, state: query["state"], issuer: origin
        )
        do throws(AuthorizeRefusal) {
            return try await OAuthPages.waiting(broker.begin(parameters))
        } catch {
            switch error {
            case .unknownClient: return OAuthPages.refused(OAuthPages.unknownClient)
            case .redirectMismatch: return OAuthPages.refused(OAuthPages.redirectMismatch)
            case .busy: return OAuthPages.refused(OAuthPages.busy, status: 409)
            }
        }
    }

    /// Holds the browser until the person answers, then sends it to the client with the code or
    /// `access_denied`. After `holdDuration` the waiting page is sent again, so no request stays open long.
    private nonisolated func waitForDecision(_ request: Request) async -> Response {
        guard let id = RequestAdapter.formFields(request.uri.query ?? "")?["request"] else {
            return OAuthPages.refused(OAuthPages.unknownWait, status: 404)
        }
        let clock = ContinuousClock()
        let deadline = clock.now + holdDuration
        while true {
            switch await broker.wait(id) {
            case .unknown:
                return OAuthPages.refused(OAuthPages.unknownWait, status: 404)
            case let .done(location):
                return RequestAdapter.plain(302, [.location: location, .cacheControl: "no-store"])
            case .pending:
                guard clock.now < deadline, !Task.isCancelled else { return OAuthPages.waiting(id) }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    // MARK: Tokens

    private nonisolated func token(_ request: Request, port: Int) async -> Response {
        guard let body = await smallBody(request), let text = String(data: body, encoding: .utf8),
              let form = RequestAdapter.formFields(text), let clientID = form["client_id"]
        else {
            return Self.tokenError("invalid_request")
        }
        if let resource = form["resource"], !OAuthAddresses.resources(port: port).contains(resource) {
            return Self.tokenError("invalid_target")
        }
        do {
            switch form["grant_type"] {
            case "authorization_code": return try await exchangeCode(form, clientID: clientID)
            case "refresh_token": return try await refreshTokens(form, clientID: clientID)
            default: return Self.tokenError("unsupported_grant_type")
            }
        } catch {
            // The tokens could not be saved, so none were handed out.
            return Self.tokenError("server_error", status: 500)
        }
    }

    private nonisolated func exchangeCode(_ form: [String: String], clientID: String) async throws -> Response {
        guard let code = form["code"], let redirectURI = form["redirect_uri"], let verifier = form["code_verifier"]
        else { return Self.tokenError("invalid_request") }
        let outcome = try await broker.exchange(
            code: code, clientID: clientID, redirectURI: redirectURI, verifier: verifier
        )
        guard case let .issued(tokens) = outcome else { return Self.tokenError("invalid_grant") }
        return Self.issued(tokens)
    }

    /// An unknown client gets `invalid_client`, so it registers again; a stale refresh token `invalid_grant`.
    private nonisolated func refreshTokens(_ form: [String: String], clientID: String) async throws -> Response {
        guard let refresh = form["refresh_token"] else { return Self.tokenError("invalid_request") }
        switch try await tokens.refresh(clientID: clientID, refreshToken: refresh) {
        case let .issued(tokens): return Self.issued(tokens)
        case .unknownClient: return Self.tokenError("invalid_client", status: 401)
        case .invalidGrant: return Self.tokenError("invalid_grant")
        }
    }

    private static func issued(_ tokens: IssuedTokens) -> Response {
        RequestAdapter.json(200, [
            "access_token": .string(tokens.access),
            "token_type": "Bearer",
            "expires_in": .number(Double(tokens.expiresIn)),
            "refresh_token": .string(tokens.refresh)
        ], noStore: true)
    }

    private static func tokenError(_ code: String, status: Int = 400) -> Response {
        RequestAdapter.json(status, ["error": .string(code)], noStore: true)
    }

    /// The body, or nil when it is larger than `maxSignInBodyBytes` or cannot be read.
    private nonisolated func smallBody(_ request: Request) async -> Data? {
        let declared = request.headers[.contentLength].flatMap { Int($0) } ?? 0
        guard declared <= Self.maxSignInBodyBytes else { return nil }
        var request = request
        guard let buffer = try? await request.collectBody(upTo: Self.maxSignInBodyBytes) else { return nil }
        return Data(buffer: buffer)
    }
}
