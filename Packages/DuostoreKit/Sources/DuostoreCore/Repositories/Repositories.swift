import Foundation

public protocol AppsRepository: Sendable {
    func apps() async throws -> [AppSummary]
    func setPinned(_ ids: [AppID]) async throws
}

public protocol MetricsRepository: Sendable {
    func overview(_ query: MetricQuery) async throws -> OverviewSnapshot
    /// Throws `RepositoryError.unknownApp` for an id that is not in the account.
    func product(_ id: AppID, _ query: MetricQuery) async throws -> ProductSnapshot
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

public protocol MCPRepository: Sendable {
    func isServerOn() async throws -> Bool
    func setServerOn(_ isOn: Bool) async throws
    func tools() async throws -> [MCPTool]
    func setTool(_ name: String, on isOn: Bool) async throws
    func clients() async throws -> [MCPClient]
    func activity() async throws -> [MCPActivity]
    func address() async throws -> String
}

public enum ReplyError: Error, Equatable, Sendable {
    case empty
    case tooLong(limit: Int)
    case unknownReview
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
