import CryptoKit
@testable import DuostoreMCP
import Foundation
import Testing

/// A loopback server with a broker on a clock the test moves, a short approval timeout and a hold well
/// under `raw`'s five-second receive timeout.
struct SignInFixture {
    static let redirect = "http://localhost:4567/callback"

    let server: MCPHTTPServer
    let tokens: TokenStore
    let broker: SignInBroker
    let clock: TestClock
    let harness: Harness
    let port: Int

    static func start(
        _ range: ClosedRange<Int>, approvalTimeout: Duration = .seconds(10), hold: Duration = .seconds(3)
    ) async throws -> SignInFixture {
        let clock = TestClock()
        let harness = Harness()
        let tokens = TokenStore(store: InMemoryMCPStateStore(), now: { clock.now })
        let broker = SignInBroker(tokens: tokens, now: { clock.now }, approvalTimeout: approvalTimeout)
        let server = MCPHTTPServer(
            router: harness.router, tokens: tokens, broker: broker, portRange: range, serverName: "duostore",
            version: "1", requestDeadline: .seconds(30), holdDuration: hold
        )
        let port = try await server.start()
        return SignInFixture(server: server, tokens: tokens, broker: broker, clock: clock, harness: harness, port: port)
    }

    var origin: String {
        "http://127.0.0.1:\(port)"
    }

    var resource: String {
        "\(origin)/mcp"
    }

    func get(_ target: String, host: String? = nil) async throws -> RawReply {
        try await raw(port: port, lines: ["GET \(target) HTTP/1.1", "Host: \(host ?? "127.0.0.1:\(port)")"])
    }

    func post(_ path: String, body: String, type: String, extra: [String] = []) async throws -> RawReply {
        try await raw(
            port: port,
            lines: ["POST \(path) HTTP/1.1", "Host: 127.0.0.1:\(port)", "Content-Type: \(type)"] + extra,
            body: body
        )
    }

    func form(_ fields: [(String, String)], extra: [String] = []) async throws -> RawReply {
        let body = fields.map { "\($0.0)=\(Self.encode($0.1))" }.joined(separator: "&")
        return try await post("/token", body: body, type: "application/x-www-form-urlencoded", extra: extra)
    }

    /// Registers a client and returns its id.
    func register(_ redirect: String = SignInFixture.redirect, name: String = "Claude Code") async throws -> String {
        let reply = try await post(
            "/register",
            body: #"{"client_name":"\#(name)","redirect_uris":["\#(redirect)"],"token_endpoint_auth_method":"none"}"#,
            type: "application/json"
        )
        try #require(reply.status == 201, "\(reply.status) \(reply.body)")
        return try #require(json(reply)["client_id"]?.stringValue)
    }

    /// `/authorize` with the usual parameters, `overrides` replacing or (with nil) removing some.
    func authorize(
        _ clientID: String, verifier: String, state: String = "s-1", overrides: [String: String?] = [:]
    ) async throws -> RawReply {
        var fields: [String: String?] = [
            "response_type": "code", "client_id": clientID, "redirect_uri": Self.redirect,
            "code_challenge": Self.challenge(verifier), "code_challenge_method": "S256", "state": state,
            "resource": resource
        ]
        fields.merge(overrides) { $1 }
        let query = fields.compactMap { key, value in value.map { "\(key)=\(Self.encode($0))" } }
            .sorted().joined(separator: "&")
        return try await get("/authorize?\(query)")
    }

    /// Registers, authorizes, allows through the package API and returns the code from the redirect.
    func signInCode(verifier: String, state: String = "s-1") async throws -> (clientID: String, code: String) {
        let clientID = try await register()
        let page = try await authorize(clientID, verifier: verifier, state: state)
        try #require(page.status == 200)
        let id = try #require(await broker.pendingRequest()?.id)
        await broker.decide(id, allow: true)
        let location = try #require(try await get("\(OAuthPages.waitPath)?request=\(id)").header("Location"))
        let code = try #require(Self.query(location)["code"])
        return (clientID, code)
    }

    func exchange(_ code: String, clientID: String, verifier: String) async throws -> RawReply {
        try await form([
            ("grant_type", "authorization_code"), ("code", code), ("redirect_uri", Self.redirect),
            ("client_id", clientID), ("code_verifier", verifier), ("resource", resource)
        ])
    }

    func refresh(_ token: String, clientID: String) async throws -> RawReply {
        try await form([("grant_type", "refresh_token"), ("refresh_token", token), ("client_id", clientID)])
    }

    /// `tools/list` on `/mcp` with `token`.
    func listTools(_ token: String) async throws -> RawReply {
        try await raw(
            port: port,
            lines: ["POST /mcp HTTP/1.1", "Host: 127.0.0.1:\(port)", "Content-Type: application/json",
                    "Accept: application/json, text/event-stream", "Authorization: Bearer \(token)"],
            body: #"{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}"#
        )
    }

    /// A verifier of 43 unreserved characters, made at run time.
    static func makeVerifier(_ seed: String) -> String {
        String((seed + String(repeating: "v", count: 64)).prefix(50))
    }

    static func challenge(_ verifier: String) -> String {
        TokenHasher.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func query(_ url: String) -> [String: String] {
        let items = URLComponents(string: url)?.queryItems ?? []
        return Dictionary(items.compactMap { item in item.value.map { (item.name, $0) } }) { first, _ in first }
    }

    static func encode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    }
}

func json(_ reply: RawReply) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: Data(reply.body.utf8))
}

extension RawReply {
    /// A header's value, the name compared without case.
    func header(_ name: String) -> String? {
        for line in headers.components(separatedBy: "\r\n") {
            let parts = line.split(separator: ":", maxSplits: 1)
            if parts.count == 2, parts[0].lowercased() == name.lowercased() {
                return parts[1].trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }
}
