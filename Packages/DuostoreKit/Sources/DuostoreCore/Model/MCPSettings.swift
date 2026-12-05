import Foundation

public struct MCPTool: Identifiable, Hashable, Sendable {
    public var id: String {
        name
    }

    public let name: String
    public let summary: String
    public let writes: Bool
    public var isOn: Bool

    public init(name: String, summary: String, writes: Bool, isOn: Bool) {
        self.name = name
        self.summary = summary
        self.writes = writes
        self.isOn = isOn
    }
}

public struct MCPClient: Identifiable, Hashable, Sendable {
    /// How a client gets in.
    public enum Access: Hashable, Sendable {
        /// A token the person created on the MCP screen and copied into the client.
        case token
        /// The client signed in by itself, after the person allowed it in the app.
        case signIn
    }

    public let id: String
    public let name: String
    public let lastUsed: Date?
    public let access: Access

    public init(id: String, name: String, lastUsed: Date?, access: Access = .token) {
        self.id = id
        self.name = name
        self.lastUsed = lastUsed
        self.access = access
    }
}

/// A client asking to sign in, waiting for the person to allow it in the app.
public struct MCPSignInRequest: Identifiable, Hashable, Sendable {
    /// Unguessable; only the app uses it to answer.
    public let id: String
    /// What the client calls itself, cleaned; never verified.
    public let clientName: String
    /// The host the browser returns to, such as "localhost".
    public let redirectHost: String

    public init(id: String, clientName: String, redirectHost: String) {
        self.id = id
        self.clientName = clientName
        self.redirectHost = redirectHost
    }
}

public struct MCPActivity: Identifiable, Hashable, Sendable {
    public let id: String
    public let date: Date
    public let tool: String
    public let summary: String
    public let wrote: Bool
    /// The name of the client that made the call, when known.
    public let client: String?
    /// True when the server refused the call (documentation gate, tool off, read-only rule, unknown tool).
    public let refused: Bool

    public init(
        id: String,
        date: Date,
        tool: String,
        summary: String,
        wrote: Bool,
        client: String? = nil,
        refused: Bool = false
    ) {
        self.id = id
        self.date = date
        self.tool = tool
        self.summary = summary
        self.wrote = wrote
        self.client = client
        self.refused = refused
    }
}
