import Foundation

/// The server's own addresses for signing in, and the two metadata documents. The origin follows the
/// `Host` a client used (`127.0.0.1` or `localhost`, the two the server accepts), so a client added as
/// either finds addresses that match what it was given; any other `Host` gets `127.0.0.1`.
enum OAuthAddresses {
    static let resourceMetadataPath = "/.well-known/oauth-protected-resource/mcp"
    static let resourceMetadataRootPath = "/.well-known/oauth-protected-resource"
    static let serverMetadataPath = "/.well-known/oauth-authorization-server"

    /// `http://127.0.0.1:<port>` or `http://localhost:<port>`, never anything taken from the request as is.
    static func origin(_ authority: String?, port: Int) -> String {
        let isLocalhost = authority
            .map { RequestAdapter.isAllowedHost($0, port: port) && $0.lowercased().hasPrefix("localhost:") }
        return isLocalhost == true ? "http://localhost:\(port)" : "http://127.0.0.1:\(port)"
    }

    /// The MCP endpoint, as a `resource` a client may name.
    static func resources(port: Int) -> Set<String> {
        ["http://127.0.0.1:\(port)/mcp", "http://localhost:\(port)/mcp"]
    }

    static func protectedResource(origin: String) -> JSONValue {
        ["resource": .string(origin + "/mcp"), "authorization_servers": [.string(origin)]]
    }

    /// No `client_id_metadata_document_supported`: clients register at `/register`.
    static func authorizationServer(origin: String) -> JSONValue {
        [
            "issuer": .string(origin),
            "authorization_endpoint": .string(origin + "/authorize"),
            "token_endpoint": .string(origin + "/token"),
            "registration_endpoint": .string(origin + "/register"),
            "response_types_supported": ["code"],
            "grant_types_supported": ["authorization_code", "refresh_token"],
            "code_challenge_methods_supported": ["S256"],
            "token_endpoint_auth_methods_supported": ["none"],
            "authorization_response_iss_parameter_supported": true
        ]
    }
}
