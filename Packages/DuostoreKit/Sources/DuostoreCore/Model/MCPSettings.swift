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
    public let id: String
    public let name: String
    public let lastUsed: Date?

    public init(id: String, name: String, lastUsed: Date?) {
        self.id = id
        self.name = name
        self.lastUsed = lastUsed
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
