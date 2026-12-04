import DuostoreCore
import Foundation
import Observation

/// One app chip on the All reviews screen: the app and how many reviews it has in the current view.
public struct AppCount: Identifiable, Equatable, Sendable {
    public let app: AppSummary
    public let count: Int

    public var id: AppID {
        app.id
    }

    public init(app: AppSummary, count: Int) {
        self.app = app
        self.count = count
    }
}

/// The All reviews screen: view chips, app chips, a language filter, the paged review list and replies.
/// The top-bar store filter applies; the top-bar range does not.
///
/// A filter change makes one `reviewFacets` call and one page call. Apps, saved replies and the
/// sources summary are read again only when the app's `dataRevision` changes.
@MainActor
@Observable
public final class ReviewsModel {
    /// Shown in place of the list when it could not be loaded, above "Try again".
    public static let failureMessage = "Reviews could not be loaded."
    /// Reviews per page.
    public nonisolated static let pageSize = 50
    /// App chips shown before the rest go into "More apps".
    public nonisolated static let maxVisibleApps = 6

    public let app: AppModel
    public var view: ReviewView = .needsReply
    public var appFilter: AppID?
    /// A review language value (e.g. "German"); nil means any language.
    public var language: String?
    /// The review whose composer is open; one at a time.
    public var composing: ReviewID?
    public var showingTranslation: Set<ReviewID> = []
    /// Reviews whose long text is shown in full.
    public var expanded: Set<ReviewID> = []

    /// Keeps its previous value while a reload runs, so the list and an open composer stay put.
    public private(set) var reviews: Loadable<[Review]> = .loading
    /// True totals per view, for the current store filter, app filter and language.
    public private(set) var counts: [ReviewView: Int] = [:]
    /// Every app on the filtered stores with its count in the current view (zeros included).
    public private(set) var appCounts: [AppCount] = []
    /// The languages of the reviews on the filtered stores, one per display name.
    public private(set) var languages: [String] = []
    public private(set) var savedReplies: [SavedReply] = []
    /// Matches for the current filters; the list holds the first `reviews.count` of them.
    public private(set) var total = 0
    public private(set) var hasMore = false
    public private(set) var isLoadingMore = false
    /// True after the last "Show more" failed; the loaded reviews stay.
    public private(set) var loadMoreFailed = false
    /// False when no source is connected: the screen shows "No reviews to show".
    public private(set) var isConnected = true
    /// False until the first load has applied.
    public private(set) var hasLoaded = false
    /// Increases on every failed load or page, so the screen can announce each one.
    public private(set) var failureCount = 0
    /// Store-wide count for the subtitle, like the sidebar badge.
    private var needsReplyTotal: Int?
    private var allApps: [AppSummary] = []

    @ObservationIgnored private var drafts: [ReviewID: ReplyDraft] = [:]
    /// The text each draft started from, to tell an untouched draft from an edited one.
    @ObservationIgnored private var draftBaselines: [ReviewID: String] = [:]
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var requestedKey: LoadKey?
    /// Full loads running; "Show more" waits for them.
    @ObservationIgnored private var fullLoads = 0
    @ObservationIgnored private var appliedKey: LoadKey?
    @ObservationIgnored private var sharedRevision: Int?
    /// Test seam: runs after a load's calls finish and before it decides whether to apply them.
    @ObservationIgnored var loadWillApply: (@MainActor () async -> Void)?

    /// Everything that changes what the screen shows; the screen reloads when it changes.
    public struct LoadKey: Hashable, Sendable {
        public let revision: Int
        public let store: StoreFilter
        public let view: ReviewView
        public let app: AppID?
        public let language: String?

        func query(limit: Int, offset: Int = 0) -> ReviewQuery {
            ReviewQuery(store: store, view: view, app: app, language: language, limit: limit, offset: offset)
        }

        /// The same filters, ignoring the data revision.
        func sameFilters(as other: LoadKey?) -> Bool {
            guard let other else { return false }
            return store == other.store && view == other.view && app == other.app && language == other.language
        }
    }

    public init(app: AppModel) {
        self.app = app
    }

    /// "12 need a reply · All platforms"; empty before the first load or when the counts failed.
    public var subtitle: String {
        guard let total = needsReplyTotal else { return "" }
        let verb = total == 1 ? "needs" : "need"
        return "\(Format.count(Double(total))) \(verb) a reply · \(app.storeFilter.topBarLabel)"
    }

    /// The text of an empty list inside a connected account.
    public var emptyMessage: String {
        if app.isFirstSyncRunning {
            return "Reviews appear here when the first sync finishes."
        }
        return view == .needsReply
            ? "Nothing here. Every review in this view has a reply."
            : "No reviews match these filters."
    }

    /// At most `maxVisibleApps` chips: the selected app, then pinned apps, then by count.
    public var visibleAppCounts: [AppCount] {
        Self.splitAppCounts(appCounts, selected: appFilter).visible
    }

    /// The apps with reviews that did not fit, by count, for the "More apps" menu.
    public var overflowAppCounts: [AppCount] {
        Self.splitAppCounts(appCounts, selected: appFilter).overflow
    }

    /// True when the filters or the shared data changed since the last load started.
    public var needsLoad: Bool {
        requestedKey != loadKey
    }

    /// Loads unless a load for the current key has already started.
    public func loadIfNeeded() async {
        guard needsLoad else { return }
        await load()
    }

    /// Loads page one (or, after a data change with the same filters, as many reviews as are showing)
    /// and the facets. A newer load supersedes this one; a cancelled load leaves the previous state.
    /// A selected app or language that is no longer present is cleared, and the list loaded again.
    ///
    /// When the result shows that the app or language filter no longer applies, the filter is cleared
    /// and this returns: the key has changed, so the screen's next `loadIfNeeded()` loads the corrected
    /// list. Loading it here would mark the new key as requested inside a task the screen is about to
    /// cancel.
    public func load() async {
        takeHandOff()
        generation += 1
        let mine = generation
        isLoadingMore = false
        loadMoreFailed = false
        fullLoads += 1
        defer { fullLoads -= 1 }
        let key = loadKey
        requestedKey = key
        var limit = Self.pageSize
        if key.sameFilters(as: appliedKey), case let .loaded(list) = reviews {
            limit = max(limit, list.count)
        }
        let results = await Self.fetch(
            key, limit: limit, shared: sharedRevision != key.revision, from: app.repositories, now: app.now
        )

        await loadWillApply?()
        guard !Task.isCancelled, mine == generation else { return }
        apply(results, key: key)
        clearStaleFilters()
    }

    /// Appends the next page. Does nothing while a page or a load is running or when all are shown;
    /// a filter change or cancellation drops the page.
    public func loadMore() async {
        guard fullLoads == 0, hasMore, !isLoadingMore, case let .loaded(current) = reviews, let key = requestedKey
        else { return }
        let mine = generation
        isLoadingMore = true
        loadMoreFailed = false
        let repos = app.repositories
        let query = key.query(limit: Self.pageSize, offset: current.count)
        let result = await Self.attempt { try await repos.reviews.reviews(query) }
        guard mine == generation else { return }
        isLoadingMore = false
        guard !Task.isCancelled, loadKey.sameFilters(as: key), case let .loaded(latest) = reviews else { return }
        switch result {
        case let .success(page):
            let known = Set(latest.map(\.id))
            let merged = latest + page.filter { !known.contains($0.id) }
            reviews = .loaded(merged)
            hasMore = !page.isEmpty && merged.count < total
        case .failure:
            loadMoreFailed = true
            failureCount += 1
        }
    }

    /// The draft for `review`, kept for the screen's lifetime so typed text survives filter changes.
    /// A replied review's draft starts from its reply ("Edit reply"); an untouched draft follows a
    /// reply that changed since.
    public func draft(for review: Review) -> ReplyDraft {
        let start = review.reply?.text ?? ""
        if let existing = drafts[review.id] {
            let untouched = existing.text == draftBaselines[review.id]
            if !untouched || start == draftBaselines[review.id] {
                return existing
            }
        }
        let draft = ReplyDraft(review: review, reviews: app.repositories.reviews, isSampleData: app.isSampleData)
        draft.text = start
        drafts[review.id] = draft
        draftBaselines[review.id] = start
        return draft
    }

    /// Closes the composer and discards the sent draft, updates the list and the subtitle at once,
    /// then reloads the shared state (sidebar badge, data revision) and, once, this screen.
    public func didSend(_ updated: Review) async {
        drafts[updated.id] = nil
        draftBaselines[updated.id] = nil
        if composing == updated.id {
            composing = nil
        }
        applySentLocally(updated)
        await app.reload()
        await loadIfNeeded()
    }

    public func toggleTranslation(_ id: ReviewID) {
        showingTranslation.formSymmetricDifference([id])
    }

    public func toggleExpanded(_ id: ReviewID) {
        expanded.formSymmetricDifference([id])
    }

    /// Splits app chips into the visible ones and the "More apps" rest. Apps without reviews are
    /// left out, except the selected app, which is always visible.
    public nonisolated static func splitAppCounts(
        _ counts: [AppCount], selected: AppID?, limit: Int = maxVisibleApps
    ) -> (visible: [AppCount], overflow: [AppCount]) {
        let withReviews = counts.filter { $0.count > 0 }
        let pinned = withReviews.filter(\.app.isPinned)
        let byCount = withReviews.filter { !$0.app.isPinned }.sorted { lhs, rhs in
            lhs.count != rhs.count ? lhs.count > rhs.count : lhs.app.name < rhs.app.name
        }
        var visible = Array((pinned + byCount).prefix(limit))
        let chosen = selected.flatMap { id in counts.first { $0.id == id } }
        if let chosen, !visible.contains(where: { $0.id == chosen.id }) {
            visible = Array(visible.prefix(limit - 1)) + [chosen]
        }
        let shown = Set(visible.map(\.id))
        let overflow = withReviews.filter { !shown.contains($0.id) }.sorted { lhs, rhs in
            lhs.count != rhs.count ? lhs.count > rhs.count : lhs.app.name < rhs.app.name
        }
        return (visible, overflow)
    }
}

// MARK: Loading

private extension ReviewsModel {
    /// Everything one load reads; each part fails on its own. Shared parts are nil when not fetched.
    struct Results: Sendable {
        let page: Result<[Review], Error>
        let facets: Result<ReviewFacets, Error>
        let apps: Result<[AppSummary], Error>?
        let saved: Result<[SavedReply], Error>?
        let summary: Result<SyncSummary, Error>?
    }

    nonisolated static func fetch(
        _ key: LoadKey, limit: Int, shared: Bool, from repos: Repositories, now: Date
    ) async -> Results {
        async let page = attempt { try await repos.reviews.reviews(key.query(limit: limit)) }
        async let facets = attempt { try await repos.reviews.reviewFacets(key.query(limit: limit)) }
        guard shared else {
            return await Results(page: page, facets: facets, apps: nil, saved: nil, summary: nil)
        }
        async let apps = attempt { try await repos.apps.apps() }
        async let saved = attempt { try await repos.reviews.savedReplies() }
        async let summary = attempt { try await repos.sources.summary(now: now) }
        return await Results(page: page, facets: facets, apps: apps, saved: saved, summary: summary)
    }

    func apply(_ results: Results, key: LoadKey) {
        applyShared(results, revision: key.revision)
        switch (results.page, results.facets) {
        case let (.success(list), .success(facets)):
            reviews = .loaded(list)
            applyFacets(facets, store: key.store)
            hasMore = list.count < facets.total
        case let (.failure, .success(facets)):
            reviews = .failed(Self.failureMessage)
            applyFacets(facets, store: key.store)
            hasMore = false
            failureCount += 1
        case (_, .failure):
            reviews = .failed(Self.failureMessage)
            counts = [:]
            appCounts = []
            languages = []
            total = 0
            needsReplyTotal = nil
            hasMore = false
            failureCount += 1
        }
        appliedKey = key
        hasLoaded = true
    }

    func applyShared(_ results: Results, revision: Int) {
        if case let .success(value)? = results.apps {
            allApps = value
            sharedRevision = revision
        }
        if case let .success(value)? = results.saved {
            savedReplies = value
        }
        if case let .success(value)? = results.summary {
            isConnected = value.anyConnected
        }
    }

    func applyFacets(_ facets: ReviewFacets, store: StoreFilter) {
        counts = facets.byView
        total = facets.total
        needsReplyTotal = facets.needsReply
        languages = Self.uniqueLanguages(facets.languages)
        appCounts = allApps
            .filter { summary in
                summary.listings.contains { store.includes($0.store) } || facets.byApp[summary.id] != nil
            }
            .map { AppCount(app: $0, count: facets.byApp[$0.id] ?? 0) }
    }

    /// Clears a selected app that is not on the filtered stores, or a language with no reviews there.
    /// Returns true when it cleared something.
    @discardableResult
    func clearStaleFilters() -> Bool {
        guard case .loaded = reviews else { return false }
        var cleared = false
        if let selected = appFilter, !allApps.isEmpty, !appCounts.contains(where: { $0.id == selected }) {
            appFilter = nil
            cleared = true
        }
        let chosenName = language.map(Self.languageName)
        if let chosenName, !languages.contains(where: { Self.languageName($0) == chosenName }) {
            language = nil
            cleared = true
        }
        return cleared
    }

    /// Takes a just-answered review off the waiting counts and updates or removes it in the list.
    func applySentLocally(_ updated: Review) {
        guard case let .loaded(list) = reviews, let index = list.firstIndex(where: { $0.id == updated.id }) else {
            return
        }
        let wasWaiting = list[index].state == .needsReply && updated.state != .needsReply
        var next = list
        if view == .needsReply, updated.state != .needsReply {
            next.remove(at: index)
            total = max(total - 1, 0)
        } else {
            next[index] = updated
        }
        reviews = .loaded(next)
        if wasWaiting {
            needsReplyTotal = needsReplyTotal.map { max($0 - 1, 0) }
            if let waiting = counts[.needsReply] {
                counts[.needsReply] = max(waiting - 1, 0)
            }
        }
    }

    nonisolated static func attempt<T: Sendable>(
        _ work: @Sendable () async throws -> T
    ) async -> Result<T, Error> {
        do { return try await .success(work()) } catch { return .failure(error) }
    }
}
