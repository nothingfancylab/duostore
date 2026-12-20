import DuostoreCore
import DuostoreDemo
import Foundation
import Observation

/// State shared by every screen: filters, per-card overrides, navigation and the sync label.
@MainActor
@Observable
public final class AppModel {
    public var repositories: Repositories
    public var route: Route = .overview
    public var storeFilter: StoreFilter = .all {
        didSet {
            if storeFilter != oldValue {
                cardOverrides = [:]
            }
        }
    }

    public var range: DateRangePreset = .last30Days
    public private(set) var cardOverrides: [CardID: StoreFilter] = [:]
    public private(set) var apps: Loadable<[AppSummary]> = .loading
    public private(set) var reviewsBadge: Int?
    public private(set) var syncLabel = "Nothing to sync"
    public private(set) var syncTooltip = ""
    /// Never true in the preview (`isMCPServerAvailable` is false), whatever the repository says.
    public private(set) var isMCPOn = false
    /// True when the app runs the MCP server (it was given an `mcp` repository); false in the interface
    /// preview, where the scenario's sample repository stands in and nothing can be turned on.
    public internal(set) var isMCPServerAvailable = false
    /// True until the app has an MCP repository of its own (the interface preview, a scripted run without
    /// an MCP state folder, shows a banner and notes that the server does not run). False when a repository was given,
    /// even one that cannot change anything.
    public internal(set) var isMCPPreview = true
    public private(set) var filtersEnabled = false
    /// True while a first sync is running (the overview snapshot carries its progress).
    public private(set) var isFirstSyncRunning = false
    public var isPalettePresented = false
    /// Set by "All apps · N" just before it opens the palette: the palette then lists every app.
    /// The palette reads and clears it when it appears.
    public var paletteListsAllApps = false
    public var isConnectSheetPresented = false
    /// A client asking to sign in over MCP, waiting for "Allow" or "Don't Allow" (`decideSignIn`).
    public internal(set) var signInRequest: MCPSignInRequest?
    /// True while the MCP screen's "New token" sheet is up; a sign-in waits until it closes.
    public var isTokenSheetPresented = false
    /// The source whose connect form the sheet opens on ("Connect" or "Fix" on a Sources row); nil
    /// opens the list of sources.
    public var connectSheetSource: SourceKind?
    /// With `connectSheetSource`, the sheet opens that connection's edit form instead ("Edit…").
    public var connectSheetEdits = false
    /// One-shot hand-off: the filters the next All reviews screen starts with; it clears it.
    /// Not observed: no view shows it, and the Reviews screen reads it while its parent's body runs.
    @ObservationIgnored public var pendingReviews: ReviewsHandOff?
    /// Increments on every `openReviews(for:)`. A screen that is already showing takes the hand-off
    /// when it changes (`ReviewsModel.takeHandOff()`), so it keeps its drafts.
    public private(set) var reviewsHandOff = 0
    /// Increments on every `R` (`requestReplyToFirstReview()`). The showing All reviews screen opens
    /// the composer on its first review when it changes (`ReviewsModel.composeFirstReview()`).
    public private(set) var replyRequests = 0
    /// True while a `refresh()` runs, from any caller (top-bar button, menu, palette).
    public var isRefreshing: Bool {
        refreshesRunning > 0
    }

    private var refreshesRunning = 0
    /// Increments on every reload; screen models reload when it changes.
    public private(set) var dataRevision = 0
    public private(set) var isSampleData = false
    /// True while the person's own data (from connected sources) is showing, false on demo data.
    public private(set) var isShowingOwnData = false
    /// Connects and disconnects sources. The app sets it once at launch; nil in tests and previews.
    @ObservationIgnored public var connections: (any ConnectionsRepository)?
    /// The failure from the last `refresh()`, or nil when it succeeded.
    public private(set) var lastRefreshError: String?
    /// True while `requestAnalytics()` runs.
    public internal(set) var isRequestingAnalytics = false
    /// The failure from the last `requestAnalytics()`, or nil.
    public internal(set) var analyticsRequestError: String?

    @ObservationIgnored private let clock: @Sendable () -> Date
    /// The repositories over the person's own data, kept while a demo scenario shows.
    @ObservationIgnored private var ownRepositories: Repositories?
    /// The app's own MCP repository, kept when the scenario changes.
    @ObservationIgnored private var serverRepository: (any MCPRepository)?
    /// Identifies the newest reload; internal so tests can check that `use` supersedes in-flight reloads.
    @ObservationIgnored private(set) var reloadGeneration = 0
    /// Test seam: runs after a reload's loads finish and before it decides whether to apply them.
    @ObservationIgnored var reloadWillApply: (@MainActor () async -> Void)?

    public init(repositories: Repositories, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.repositories = repositories
        self.clock = clock
    }

    /// Builds demo repositories for `scenario` and remembers that sample data is showing.
    public convenience init(scenario: DemoScenario, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.init(repositories: Demo.repositories(scenario, now: clock(), clock: clock), clock: clock)
        isSampleData = Self.isSample(scenario)
    }

    /// Shows the person's own data, from repositories over the connected sources.
    public convenience init(ownData: Repositories, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.init(repositories: ownData, clock: clock)
        ownRepositories = ownData
        isShowingOwnData = true
    }

    /// True when the app has own data and a demo scenario is showing instead.
    public var canShowOwnData: Bool {
        ownRepositories != nil && !isShowingOwnData
    }

    /// A reply that is already on a store is changed in the store's own console; only demo data
    /// lets one be edited here.
    public var canEditReplies: Bool {
        !isShowingOwnData
    }

    /// Makes `mcp` the MCP repository, now and after every scenario change, and the MCP server available.
    /// The app calls it once at launch, unless it runs as an interface preview. With `canChange` false the
    /// screen shows `mcp` (and its notice) but every control stays off.
    public func useServerRepository(_ mcp: any MCPRepository, canChange: Bool = true) {
        serverRepository = mcp
        isMCPServerAvailable = canChange
        isMCPPreview = false
        repositories = Self.replacingMCP(in: repositories, with: mcp)
    }

    private static func replacingMCP(in repositories: Repositories, with mcp: any MCPRepository) -> Repositories {
        Repositories(
            apps: repositories.apps, metrics: repositories.metrics, reviews: repositories.reviews,
            sources: repositories.sources, mcp: mcp
        )
    }

    private static func isSample(_ scenario: DemoScenario) -> Bool {
        scenario == .sample || scenario == .stress
    }

    /// The loaded apps that are pinned, in repository order; empty while loading.
    public var pinnedApps: [AppSummary] {
        guard case let .loaded(all) = apps else { return [] }
        return all.filter(\.isPinned)
    }

    // MARK: Overrides

    public func setOverride(_ filter: StoreFilter, for card: CardID) {
        if filter == storeFilter {
            cardOverrides[card] = nil
        } else {
            cardOverrides[card] = filter
        }
    }

    public func effectiveFilter(for card: CardID) -> StoreFilter {
        cardOverrides[card] ?? storeFilter
    }

    public func overridePill(for card: CardID) -> String? {
        guard let filter = cardOverrides[card] else { return nil }
        switch filter {
        case .all: return "All platforms · differs from top filter"
        case let .only(store): return "Only \(store.displayName) · differs from top filter"
        }
    }

    /// The app's clock (frozen in tests and UI tests); use it instead of `Date()`.
    public var now: Date {
        clock()
    }

    public func query(for card: CardID) -> MetricQuery {
        MetricQuery(store: effectiveFilter(for: card), range: range, now: clock())
    }

    // MARK: Loading

    public func reload() async {
        reloadGeneration += 1
        let generation = reloadGeneration
        let repos = repositories
        let now = clock()
        let filter = storeFilter
        let query = MetricQuery(store: filter, range: range, now: now)

        async let appsResult = Self.attempt { try await repos.apps.apps() }
        async let badgeResult = Self.attempt { try await repos.reviews.needsReplyCount(filter) }
        async let summaryResult = Self.attempt { try await repos.sources.summary(now: now) }
        async let mcpStateResult = Self.attempt { try await repos.mcp.isServerOn() }
        async let overviewResult = Self.attempt { try await repos.metrics.overview(query) }
        let (loadedApps, badge, summary, mcpOn, overview) = await (
            appsResult, badgeResult, summaryResult, mcpStateResult, overviewResult
        )

        await reloadWillApply?()

        // A newer reload or a scenario change supersedes this one; a cancelled caller keeps the old state.
        guard !Task.isCancelled, generation == reloadGeneration else { return }

        switch loadedApps {
        case let .success(value): apps = .loaded(value)
        case let .failure(error): apps = .failed(FailureText.sentence(for: error, while: .apps))
        }
        let summaryValue = try? summary.get()
        filtersEnabled = summaryValue?.anyConnected ?? false
        syncTooltip = Self.syncTooltip(summaryValue?.tooltip ?? "", isSampleData: isSampleData)
        isFirstSyncRunning = (try? overview.get())?.firstSync != nil
        if let percent = (try? overview.get())?.firstSync?.percent {
            syncLabel = "First sync · \(percent)%"
        } else {
            syncLabel = Self.syncLabel(for: summaryValue, now: now)
        }
        let count = (try? badge.get()) ?? 0
        reviewsBadge = filtersEnabled && count > 0 ? count : nil
        isMCPOn = isMCPServerAvailable && ((try? mcpOn.get()) ?? false)
        dataRevision += 1
    }

    public func refresh() async {
        refreshesRunning += 1
        defer { refreshesRunning -= 1 }
        let repos = repositories
        do {
            try await repos.sources.refresh()
            lastRefreshError = nil
        } catch where !(error is CancellationError) && !Task.isCancelled {
            lastRefreshError = FailureText.sentence(for: error, while: .refresh)
        } catch {
            // Cancelled by the caller: not a refresh failure.
        }
        await reload()
    }

    /// Opens All reviews filtered to `id`, through the `pendingReviews` hand-off. With
    /// `showingWaiting`, the view is the waiting one and no language filter applies, so a review that
    /// waits for a reply is in the list.
    public func openReviews(for id: AppID, showingWaiting: Bool = false) {
        pendingReviews = ReviewsHandOff(app: id, showsWaiting: showingWaiting)
        reviewsHandOff += 1
        route = .reviews
    }

    /// Asks the All reviews screen to open the composer on its first review.
    public func requestReplyToFirstReview() {
        replyRequests += 1
    }

    /// Swaps in demo repositories for `scenario`, resets route and filters, and reloads.
    /// The returned task finishes when the reload does; callers may ignore it.
    @discardableResult
    public func use(_ scenario: DemoScenario) -> Task<Void, Never> {
        show(Demo.repositories(scenario, now: clock(), clock: clock), isSample: Self.isSample(scenario), isOwn: false)
    }

    /// Goes back to the person's own data, resets route and filters, and reloads. Does nothing
    /// without own data.
    @discardableResult
    public func useOwnData() -> Task<Void, Never> {
        guard let ownRepositories else { return Task {} }
        return show(ownRepositories, isSample: false, isOwn: true)
    }

    private func show(_ next: Repositories, isSample: Bool, isOwn: Bool) -> Task<Void, Never> {
        repositories = serverRepository.map { Self.replacingMCP(in: next, with: $0) } ?? next
        isSampleData = isSample
        isShowingOwnData = isOwn
        route = .overview
        pendingReviews = nil
        range = .last30Days
        storeFilter = .all
        cardOverrides = [:]
        apps = .loading
        reviewsBadge = nil
        filtersEnabled = false
        isFirstSyncRunning = false
        syncLabel = "Nothing to sync"
        syncTooltip = ""
        isMCPOn = false
        lastRefreshError = nil
        // Supersede any reload in flight now, not when the new reload task starts.
        reloadGeneration += 1
        return Task { await reload() }
    }

    // MARK: Helpers

    private nonisolated static func attempt<T: Sendable>(
        _ work: @Sendable () async throws -> T
    ) async -> Result<T, Error> {
        do { return try await .success(work()) } catch { return .failure(error) }
    }

    public static let sampleSyncNote = "Sample data: nothing is synced."

    /// Sample data starts the tooltip with `sampleSyncNote`: its sync times are invented.
    private static func syncTooltip(_ tooltip: String, isSampleData: Bool) -> String {
        guard isSampleData else { return tooltip }
        return tooltip.isEmpty ? sampleSyncNote : "\(sampleSyncNote) \(tooltip)"
    }

    private static func syncLabel(for summary: SyncSummary?, now: Date) -> String {
        guard let summary, summary.anyConnected else { return "Nothing to sync" }
        guard let oldest = summary.oldestSync else { return summary.anyCached ? "Cached" : "Synced" }
        let age = Format.age(of: oldest, now: now)
        return summary.anyCached ? "Cached · \(age)" : "Synced \(age)"
    }
}

public extension AppModel {
    /// Opens the place an attention item points to, and the source's edit form when it names one.
    func open(_ item: AttentionItem) {
        route = item.target
        if let kind = item.editsSource {
            openConnectionEdit(kind)
        }
    }
}

/// The filters an All reviews screen takes from Product detail or the palette.
public struct ReviewsHandOff: Equatable, Sendable {
    public let app: AppID
    /// The waiting view with no language filter.
    public let showsWaiting: Bool

    public init(app: AppID, showsWaiting: Bool) {
        self.app = app
        self.showsWaiting = showsWaiting
    }
}
