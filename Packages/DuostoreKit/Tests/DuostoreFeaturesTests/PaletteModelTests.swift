import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Testing

@MainActor
private func loadedPalette(_ scenario: DemoScenario = .sample) async -> (AppModel, PaletteModel) {
    let app = AppModel(scenario: scenario, clock: { reviewsFixedNow })
    await app.reload()
    app.isPalettePresented = true
    let palette = PaletteModel(app: app)
    await palette.load()
    return (app, palette)
}

@MainActor
private func items(_ palette: PaletteModel, _ group: PaletteItem.Group) -> [PaletteItem] {
    palette.groups.first { $0.group == group }?.items ?? []
}

/// Serves no reviews at all.
private struct NoReviews: ReviewsRepository {
    let inner: any ReviewsRepository

    func reviews(_: ReviewQuery) async throws -> [Review] {
        []
    }

    func reviewFacets(_ query: ReviewQuery) async throws -> ReviewFacets {
        try await inner.reviewFacets(query)
    }

    func needsReplyCount(_ store: StoreFilter) async throws -> Int {
        try await inner.needsReplyCount(store)
    }

    func sendReply(_ text: String, to id: ReviewID) async throws -> Review {
        try await inner.sendReply(text, to: id)
    }

    func savedReplies() async throws -> [SavedReply] {
        try await inner.savedReplies()
    }
}

/// Records every query and serves `served` (or the inner repository when nil).
private final class RecordingReviews: ReviewsRepository, @unchecked Sendable {
    let inner: any ReviewsRepository
    let served: [Review]?
    private let lock = NSLock()
    private var recorded: [ReviewQuery] = []

    init(inner: any ReviewsRepository, served: [Review]? = nil) {
        self.inner = inner
        self.served = served
    }

    var queries: [ReviewQuery] {
        lock.withLock { recorded }
    }

    func reviews(_ query: ReviewQuery) async throws -> [Review] {
        lock.withLock { recorded.append(query) }
        if let served {
            return served
        }
        return try await inner.reviews(query)
    }

    func reviewFacets(_ query: ReviewQuery) async throws -> ReviewFacets {
        try await inner.reviewFacets(query)
    }

    func needsReplyCount(_ store: StoreFilter) async throws -> Int {
        try await inner.needsReplyCount(store)
    }

    func sendReply(_ text: String, to id: ReviewID) async throws -> Review {
        try await inner.sendReply(text, to: id)
    }

    func savedReplies() async throws -> [SavedReply] {
        try await inner.savedReplies()
    }
}

@MainActor
private func recording(_ app: AppModel, served: [Review]? = nil) -> RecordingReviews {
    let repos = app.repositories
    let recorder = RecordingReviews(inner: repos.reviews, served: served)
    app.repositories = Repositories(
        apps: repos.apps, metrics: repos.metrics, reviews: recorder, sources: repos.sources, mcp: repos.mcp
    )
    return recorder
}

@MainActor
struct PaletteModelTests {
    private let oddfern = AppID(rawValue: "oddfern")
    private let actionTitles = [
        "Show App Store only", "Show Google Play only", "Show all platforms", "Change time range",
        "Refresh all sources", "MCP settings", "Open Sources"
    ]

    // MARK: Results

    @Test func emptyQueryListsAppsWaitingReviewsAndActions() async {
        let app = AppModel(scenario: .sample, clock: { reviewsFixedNow })
        await app.reload()
        let palette = PaletteModel(app: app)
        #expect(!palette.hasLoaded)
        await palette.load()
        #expect(palette.hasLoaded)
        #expect(palette.groups.map(\.group) == [.apps, .reviews, .actions])

        let apps = items(palette, .apps)
        #expect(apps.count == 7)
        // Pinned apps first, then the others.
        let pinned = app.pinnedApps.map(\.name)
        #expect(Array(apps.prefix(pinned.count).map(\.title)) == pinned)

        let reviews = items(palette, .reviews)
        #expect(reviews.count == 5)
        #expect(reviews.allSatisfy { $0.stars != nil && $0.subtitle != nil })

        let actions = items(palette, .actions)
        #expect(actions.map(\.title) == actionTitles)
        #expect(actions.map(\.shortcut) == ["⇧A", "⇧G", nil, "D", "⌘R", "⇧⌘M", nil])
        #expect(palette.emptyText == nil)
        #expect(palette.selection == apps.first?.id)
    }

    @Test func appQueryIgnoresCaseAndAccents() async {
        let (_, palette) = await loadedPalette()
        for query in ["fern", "FERN", "Férn", "  fern "] {
            palette.query = query
            #expect(palette.groups.count == 1, "query \(query)")
            #expect(palette.groups.first?.group == .apps)
            #expect(palette.groups.first?.items.map(\.title) == ["Oddfern"], "query \(query)")
        }
    }

    @Test func wordFromAReviewBodyFindsThatReview() async {
        let (_, palette) = await loadedPalette()
        palette.query = "widgets"
        #expect(palette.groups.map(\.group) == [.reviews])
        let found = items(palette, .reviews)
        #expect(found.count == 1)
        #expect(found.first?.title == "Since the update my widgets are blank every morning.")
        #expect(found.first?.subtitle == "Plumeroot · App Store")
        #expect(found.first?.stars == 1)
    }

    @Test func noMatchGivesTheEmptyText() async {
        let (_, palette) = await loadedPalette()
        palette.query = "zzzz"
        #expect(palette.groups.isEmpty)
        #expect(palette.emptyText == "No match. Try an app name or a word from a review.")
        #expect(palette.selection == nil)
        palette.query = ""
        #expect(palette.emptyText == nil)
    }

    @Test func actionsMatchOnTitle() async {
        let (_, palette) = await loadedPalette()
        palette.query = "google play only"
        #expect(palette.groups.map(\.group) == [.actions])
        #expect(items(palette, .actions).map(\.title) == ["Show Google Play only"])
    }

    @Test func prefixMatchesRankFirstAndAppsAreCapped() async {
        let (app, palette) = await loadedPalette(.stress)
        guard case let .loaded(all) = app.apps else {
            Issue.record("apps are not loaded")
            return
        }
        #expect(all.count == 30)
        #expect(items(palette, .apps).count == PaletteModel.maxApps)
        #expect(items(palette, .reviews).count == PaletteModel.maxEmptyReviews)

        // "fern" is a substring of Oddfern; an app whose name starts with the query ranks above it.
        palette.query = "o"
        let titles = items(palette, .apps).map(\.title)
        #expect(titles.count <= PaletteModel.maxApps)
        let prefixed = titles.prefix { $0.searchFolded.hasPrefix("o") }
        #expect(!prefixed.isEmpty)
        #expect(titles.dropFirst(prefixed.count).allSatisfy { !$0.searchFolded.hasPrefix("o") })
        #expect(items(palette, .reviews).count <= PaletteModel.maxReviews)
    }

    @Test func emptyScenarioHasNoFilterActions() async {
        let (_, palette) = await loadedPalette(.empty)
        #expect(palette.groups.map(\.group) == [.actions])
        #expect(items(palette, .actions).map(\.title) == ["MCP settings", "Open Sources"])
    }

    // MARK: Selection

    @Test func moveSelectionWrapsAcrossGroups() async {
        let (_, palette) = await loadedPalette()
        let all = palette.groups.flatMap(\.items)
        #expect(palette.selection == all.first?.id)
        palette.moveSelection(-1)
        #expect(palette.selection == all.last?.id)
        palette.moveSelection(1)
        #expect(palette.selection == all.first?.id)
        palette.moveSelection(7)
        #expect(palette.selection == items(palette, .reviews).first?.id)
    }

    @Test func selectionReturnsToTheFirstItemWhenResultsChange() async {
        let (_, palette) = await loadedPalette()
        palette.moveSelection(3)
        palette.query = "fern"
        #expect(palette.selection == "app.oddfern")
        palette.query = ""
        #expect(palette.selection == palette.groups.first?.items.first?.id)
    }

    // MARK: Activation

    @Test func activatingAnAppOpensItsProductPage() async {
        let (app, palette) = await loadedPalette()
        palette.query = "fern"
        palette.activate()
        #expect(app.route == .product(oddfern))
        #expect(!app.isPalettePresented)
    }

    @Test func activatingAStoreActionSetsTheFilterAndReloads() async {
        let (app, palette) = await loadedPalette()
        palette.query = "google play only"
        await palette.activate()?.value
        #expect(app.storeFilter == .only(.googlePlay))
        #expect(app.reviewsBadge == 7)
        #expect(!app.isPalettePresented)
    }

    @Test func changeTimeRangeCycles() async {
        let (app, palette) = await loadedPalette()
        #expect(app.range == .last30Days)
        palette.query = "time range"
        await palette.activate()?.value
        #expect(app.range == .thisMonth)

        let again = PaletteModel(app: app)
        await again.load()
        again.query = "time range"
        await again.activate()?.value
        #expect(app.range == .last7Days)
        app.cycleRange()
        #expect(app.range == .last30Days)
    }

    @Test func navigationActions() async {
        let (app, palette) = await loadedPalette()
        palette.query = "mcp settings"
        palette.activate()
        #expect(app.route == .mcp)

        palette.query = "open sources"
        palette.activate()
        #expect(app.route == .sources)
    }

    @Test func activatingAReviewOpensAllReviewsForItsApp() async {
        let (app, palette) = await loadedPalette()
        app.route = .reviews
        let handOff = app.reviewsHandOff
        palette.query = "widgets"
        palette.activate()
        #expect(app.route == .reviews)
        // The waiting view with no language filter, so the review is in the list.
        #expect(app.pendingReviews == ReviewsHandOff(app: AppID(rawValue: "plumeroot"), showsWaiting: true))
        // Already on All reviews: the counter changes, so the showing screen takes the hand-off.
        #expect(app.reviewsHandOff == handOff + 1)
        #expect(!app.isPalettePresented)
    }

    @Test func activateByIdUsesThatItem() async {
        let (app, palette) = await loadedPalette()
        palette.activate("action.openSources")
        #expect(app.route == .sources)
        #expect(!app.isPalettePresented)
    }

    // MARK: Loading

    @Test func readsABoundedNewestFirstCandidateSet() async throws {
        let app = AppModel(scenario: .stress, clock: { reviewsFixedNow })
        await app.reload()
        let recorder = recording(app)
        let palette = PaletteModel(app: app)
        await palette.load()

        // One bounded read of the newest reviews waiting for a reply, on the top-bar stores.
        #expect(recorder.queries == [
            ReviewQuery(store: .all, view: .needsReply, limit: PaletteModel.reviewCandidates)
        ])
        #expect(PaletteModel.reviewCandidates == 200)
        palette.query = "a"
        palette.query = "ab"
        #expect(recorder.queries.count == 1)

        // With no query the rows are the newest waiting reviews, newest first.
        palette.query = ""
        let newest = try await app.repositories.reviews.reviews(
            ReviewQuery(store: .all, view: .needsReply, limit: 200)
        )
        #expect(newest.count == 200)
        #expect(zip(newest, newest.dropFirst()).allSatisfy { $0.date >= $1.date })
        #expect(items(palette, .reviews).map(\.id) == newest.prefix(PaletteModel.maxEmptyReviews).map {
            "review.\($0.id.rawValue)"
        })
    }

    @Test func broadQueryIsCappedExactly() async {
        let (_, palette) = await loadedPalette(.stress)
        palette.query = "e"
        #expect(items(palette, .apps).count == PaletteModel.maxApps)
        #expect(items(palette, .reviews).count == PaletteModel.maxReviews)
    }

    @Test func whitespaceOnlyQueryIsAnEmptyQuery() async {
        let (_, palette) = await loadedPalette()
        let empty = palette.groups
        palette.query = "   \t "
        #expect(palette.groups == empty)
        #expect(palette.emptyText == nil)
    }

    @Test func aQueryDoesNotMatchAcrossAuthorTitleAndBody() async {
        let app = AppModel(scenario: .sample, clock: { reviewsFixedNow })
        await app.reload()
        let review = Review(
            id: ReviewID(rawValue: "fixture"), app: AppID(rawValue: "oddfern"), store: .appStore, version: "1.0",
            country: "Canada", language: "English", stars: 3, author: "Pebblewick", date: reviewsFixedNow,
            title: "Lantern", body: "Moss grows here.", translation: nil, reply: nil, state: .needsReply
        )
        _ = recording(app, served: [review])
        let palette = PaletteModel(app: app)
        await palette.load()
        palette.query = "lantern"
        #expect(items(palette, .reviews).count == 1)
        for query in ["pebblewick lantern", "lantern moss", "wick lan"] {
            palette.query = query
            #expect(items(palette, .reviews).isEmpty, "query \(query)")
        }
    }

    @Test func newerLoadWinsAndLateResultsUseTheCurrentQuery() async {
        let app = AppModel(scenario: .sample, clock: { reviewsFixedNow })
        await app.reload()
        let gate = Gate()
        let base = app.repositories
        _ = counting(app, gate: gate)
        let palette = PaletteModel(app: app)

        let older = Task { await palette.load() }
        await gate.untilEntered()
        // The query typed while the first load is still running.
        palette.query = "widgets"

        app.repositories = Repositories(
            apps: base.apps, metrics: base.metrics, reviews: NoReviews(inner: base.reviews),
            sources: base.sources, mcp: base.mcp
        )
        await palette.load()
        #expect(palette.groups.isEmpty)

        gate.open()
        await older.value
        // The older load finished last but must not replace the newer (empty) candidates.
        #expect(palette.groups.isEmpty)
        #expect(palette.emptyText != nil)
    }

    @Test func lateLoadAppliesAgainstTheCurrentQuery() async {
        let app = AppModel(scenario: .sample, clock: { reviewsFixedNow })
        await app.reload()
        let gate = Gate()
        _ = counting(app, gate: gate)
        let palette = PaletteModel(app: app)

        let load = Task { await palette.load() }
        await gate.untilEntered()
        palette.query = "widgets"
        gate.open()
        await load.value
        #expect(palette.groups.map(\.group) == [.reviews])
        #expect(palette.selection == items(palette, .reviews).first?.id)
    }
}
