import Foundation

public protocol AppsRepository: Sendable {
    func apps() async throws -> [AppSummary]
    func setPinned(_ ids: [AppID]) async throws
}

public protocol MetricsRepository: Sendable {
    func overview(_ query: MetricQuery) async throws -> OverviewSnapshot
    /// Throws `RepositoryError.unknownApp` for an id that is not in the account.
    func product(_ id: AppID, _ query: MetricQuery) async throws -> ProductSnapshot
    /// The currency money is shown in and the day of the rates used.
    func currency() async throws -> CurrencyInfo
    /// One source's own figures; throws `SourceReportError`.
    func sourceReport(_ query: SourceReportQuery) async throws -> SourceReport
}

public extension MetricsRepository {
    func sourceReport(_: SourceReportQuery) async throws -> SourceReport {
        throw SourceReportError.unavailable
    }
}

public protocol ReviewsRepository: Sendable {
    /// Matches newest first (date descending, then id ascending), paged by `limit` and `offset`.
    func reviews(_ query: ReviewQuery) async throws -> [Review]
    /// Counts for the query's filters; see `ReviewFacets`.
    func reviewFacets(_ query: ReviewQuery) async throws -> ReviewFacets
    func needsReplyCount(_ store: StoreFilter) async throws -> Int
    /// Trims the text; throws `ReplyError`.
    func sendReply(_ text: String, to id: ReviewID) async throws -> Review
    func savedReplies() async throws -> [SavedReply]
}

public protocol SourcesRepository: Sendable {
    func sources() async throws -> [SourceStatus]
    func summary(now: Date) async throws -> SyncSummary
    func refresh() async throws
}

public protocol ConnectionsRepository: Sendable {
    /// nil when the kind cannot be connected in this version. Synchronous (an actor implements it `nonisolated`).
    func descriptor(for kind: SourceKind) -> SourceDescriptor?
    /// Checks the values, makes one read, then saves. Throws `SourceFailure`; nothing is saved on failure.
    func connect(_ kind: SourceKind, fields: [String: String]) async throws
    /// Cancels any sync, deletes the Keychain item, clears the source's data. Throws `SourceFailure`.
    func disconnect(_ kind: SourceKind) async throws
    /// The stored values of a connected source's text fields that may be shown, by field id: the editable
    /// ones and those shown read-only. Never a key. Throws `SourceFailure`.
    func currentValues(_ kind: SourceKind) async throws -> [String: String]
    /// Changes the editable fields of a connected source, keeping its key: checks the values, makes one
    /// read, then replaces the Keychain item and syncs. Throws `SourceFailure`; nothing changes on failure.
    func update(_ kind: SourceKind, fields: [String: String]) async throws
    /// Creates one ongoing analytics report request in App Store Connect for each app that has none (or
    /// only a stopped one), then syncs. Only ever called on the person's own action. Returns how many
    /// requests were created. Throws `SourceFailure`.
    func requestAnalytics() async throws -> Int
}

public extension ConnectionsRepository {
    func requestAnalytics() async throws -> Int {
        throw SourceFailure("Analytics reports cannot be turned on here.")
    }
}

/// A source could not be reached, connected or disconnected. `message` is the sentence shown as is.
public struct SourceFailure: Error, Equatable, Sendable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }
}

public protocol MCPRepository: Sendable {
    func isServerOn() async throws -> Bool
    func setServerOn(_ isOn: Bool) async throws
    func tools() async throws -> [MCPTool]
    func setTool(_ name: String, on isOn: Bool) async throws
    func clients() async throws -> [MCPClient]
    func activity() async throws -> [MCPActivity]
    func address() async throws -> String
    /// Registers a client and returns its access token. The token is shown once and never stored.
    /// Throws `MCPError.invalidName` when the name is empty after cleaning.
    func createClient(named name: String) async throws -> String
    /// Removes a client; its token stops working. An unknown id is ignored.
    func revokeClient(_ id: String) async throws
    /// One plain sentence about saved settings that could not be used, or nil.
    func notice() async -> String?
    /// Answers a sign-in request the app showed. An unknown or already answered id is ignored.
    /// Only the app calls this; no request to the server can.
    func decideSignIn(_ id: String, allow: Bool) async
}

public extension MCPRepository {
    func notice() async -> String? {
        nil
    }

    func decideSignIn(_: String, allow _: Bool) async {}
}

public enum MCPError: Error, Equatable, Sendable {
    /// The client name is empty once control and invisible characters are removed.
    case invalidName
    /// Every port the server may use is taken, so it could not start.
    case noFreePort
    /// Another running copy of the app owns the MCP state, so this one changes nothing.
    case managedElsewhere

    /// What the person is told when `noFreePort` stops the server.
    public static let noFreePortMessage =
        "The server could not start because ports 8765 to 8775 are all in use. Close the program that uses them and try again."

    /// The one sentence shown while another copy of the app owns the server.
    public static let managedElsewhereMessage =
        "Duostore is already running in another window or copy. The MCP server is managed there."
}

public enum ReplyError: Error, Equatable, Sendable {
    case empty
    case tooLong(limit: Int)
    case unknownReview
    /// Replies are not sent from this data (a live source in this version).
    case readOnly
}

public enum RepositoryError: Error, Equatable, Sendable {
    case unknownApp(AppID)
}

/// Everything a screen reads through. Views never touch storage directly.
public struct Repositories: Sendable {
    public let apps: any AppsRepository
    public let metrics: any MetricsRepository
    public let reviews: any ReviewsRepository
    public let sources: any SourcesRepository
    public let mcp: any MCPRepository

    public init(
        apps: any AppsRepository,
        metrics: any MetricsRepository,
        reviews: any ReviewsRepository,
        sources: any SourcesRepository,
        mcp: any MCPRepository
    ) {
        self.apps = apps
        self.metrics = metrics
        self.reviews = reviews
        self.sources = sources
        self.mcp = mcp
    }
}
