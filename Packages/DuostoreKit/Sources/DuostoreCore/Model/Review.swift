import Foundation

public enum ReviewState: Hashable, Codable, Sendable {
    case needsReply
    case replied
}

public struct ReviewID: Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

public struct ReviewReply: Hashable, Codable, Sendable {
    public let text: String
    public let date: Date
    public let viaMCP: Bool
    /// The MCP client that sent it, when known.
    public let mcpClient: String?

    public init(text: String, date: Date, viaMCP: Bool, mcpClient: String? = nil) {
        self.text = text
        self.date = date
        self.viaMCP = viaMCP
        self.mcpClient = mcpClient
    }

    /// "Your reply", "Sent over MCP" or "Sent over MCP by <client>".
    public var senderText: String {
        guard viaMCP else { return "Your reply" }
        guard let mcpClient, !mcpClient.isEmpty else { return "Sent over MCP" }
        return "Sent over MCP by \(mcpClient)"
    }
}

public struct Review: Identifiable, Hashable, Codable, Sendable {
    public let id: ReviewID
    public let app: AppID
    public let store: Store
    public let version: String?
    public let country: String
    public let language: String?
    public let stars: Int
    public let author: String
    public let date: Date
    public let title: String?
    public let body: String
    public let translation: String?
    public var reply: ReviewReply?
    public var state: ReviewState

    public init(
        id: ReviewID,
        app: AppID,
        store: Store,
        version: String?,
        country: String,
        language: String?,
        stars: Int,
        author: String,
        date: Date,
        title: String?,
        body: String,
        translation: String?,
        reply: ReviewReply?,
        state: ReviewState
    ) {
        self.id = id
        self.app = app
        self.store = store
        self.version = version
        self.country = country
        self.language = language
        self.stars = stars
        self.author = author
        self.date = date
        self.title = title
        self.body = body
        self.translation = translation
        self.reply = reply
        self.state = state
    }
}

public struct SavedReply: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let text: String

    public init(id: String, title: String, text: String) {
        self.id = id
        self.title = title
        self.text = text
    }
}
