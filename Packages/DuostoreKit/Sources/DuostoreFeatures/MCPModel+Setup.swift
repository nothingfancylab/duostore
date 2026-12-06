import Foundation

/// The text that connects each kind of client to this server: by address alone, for a client that signs in in
/// the browser, and with a token. A line holds the address and the placeholder `<token>`, never a token.
public extension MCPModel {
    enum SetupClient: Sendable, CaseIterable {
        case claudeCode
        case codex
        case claudeDesktop
        case vsCode
        case cursor
        case other

        public var title: String {
            switch self {
            case .claudeCode: "Claude Code"
            case .codex: "Codex"
            case .claudeDesktop: "Claude Desktop"
            case .vsCode: "VS Code"
            case .cursor: "Cursor"
            case .other: "Other"
            }
        }

        /// False for a client whose sign-in returns to an address that is not on this Mac: Duostore refuses
        /// that, so the client connects with a token.
        public var signsInByAddress: Bool {
            self != .vsCode && self != .cursor
        }

        /// The clients "Add by address" offers.
        public static let signingIn = allCases.filter(\.signsInByAddress)

        /// Where the line goes.
        public var placement: String {
            switch self {
            case .claudeCode: "Run it in Terminal."
            case .codex: "Run both lines in Terminal."
            case .claudeDesktop:
                "Put it in claude_desktop_config.json (Claude › Settings › Developer › Edit Config), then quit and "
                    + "open Claude again. It needs Node.js."
            case .vsCode: "Put it in your user mcp.json (Command Palette › MCP: Open User Configuration)."
            case .cursor: "Put it in ~/.cursor/mcp.json (Cursor Settings › MCP)."
            case .other: "Use this address and header in your client’s MCP settings."
            }
        }
    }

    /// What connects `client` with a token.
    func setupLine(for client: SetupClient) -> String {
        let bearer = "Bearer <token>"
        switch client {
        case .claudeCode:
            return "claude mcp add --transport http duostore \(address) --header \"Authorization: \(bearer)\""
        case .codex:
            return "export DUOSTORE_TOKEN=<token>\n"
                + "codex mcp add duostore --url \(address) --bearer-token-env-var DUOSTORE_TOKEN"
        case .claudeDesktop:
            // The header goes through the environment: a space inside an argument is not passed on reliably.
            return "{\"mcpServers\": {\"duostore\": {\"command\": \"npx\", \"args\": [\"-y\", \"mcp-remote\", "
                + "\"\(address)\", \"--allow-http\", \"--header\", \"Authorization:${DUOSTORE_AUTH}\"], "
                + "\"env\": {\"DUOSTORE_AUTH\": \"\(bearer)\"}}}}"
        case .vsCode:
            return "{\"servers\": {\"duostore\": {\"type\": \"http\", \"url\": \"\(address)\", "
                + "\"headers\": {\"Authorization\": \"\(bearer)\"}}}}"
        case .cursor:
            return "{\"mcpServers\": {\"duostore\": {\"url\": \"\(address)\", "
                + "\"headers\": {\"Authorization\": \"\(bearer)\"}}}}"
        case .other:
            return "\(address)\nAuthorization: \(bearer)"
        }
    }

    /// What adds this server to `client` by its address alone: the client then signs in by itself, after the
    /// person allows it in the app. Nil for a client that cannot sign in this way.
    func addByAddressLine(for client: SetupClient) -> String? {
        switch client {
        case .claudeCode: "claude mcp add --transport http duostore \(address)"
        case .codex: "codex mcp add duostore --url \(address)\ncodex mcp login duostore"
        case .claudeDesktop:
            "{\"mcpServers\": {\"duostore\": {\"command\": \"npx\", \"args\": [\"-y\", \"mcp-remote\", "
                + "\"\(address)\", \"--allow-http\"]}}}"
        case .other: address
        case .vsCode, .cursor: nil
        }
    }

    /// The Claude Code command, the first one "Add by address" shows.
    var addByAddressLine: String {
        addByAddressLine(for: .claudeCode) ?? ""
    }

    static let tokenOnlyNote = "VS Code and Cursor cannot sign in this way: connect them with a token."
}
