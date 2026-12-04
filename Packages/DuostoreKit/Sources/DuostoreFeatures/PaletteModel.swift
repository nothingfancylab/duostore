import DuostoreCore
import Foundation
import Observation

/// What a palette row does when it is activated.
enum PaletteAction: Equatable, Sendable {
    case openApp(AppID)
    case openReview(ReviewID, AppID)
    case setStore(StoreFilter)
    case cycleRange
    case refresh
    case openMCP
    case openSources
    case retryReviews
}

/// The small square at the start of a palette row.
public enum PaletteIcon: Equatable, Sendable {
    /// The app's tint with its initial.
    case app(AppTint, initial: String)
    /// A review waiting for a reply.
    case review
    /// A glyph on a neutral tile; `isAccent` draws it in the accent colour.
    case action(glyph: String, isAccent: Bool)
}

/// One row of the command palette.
public struct PaletteItem: Identifiable, Equatable, Sendable {
    public enum Group: String, Equatable, Sendable {
        case apps = "Apps"
        case reviews = "Reviews waiting for a reply"
        case actions = "Actions"
    }

    public let id: String
    public let group: Group
    public let title: String
    public let subtitle: String?
    /// The key hint shown at the end of the row, e.g. "⌘R".
    public let shortcut: String?
    public let icon: PaletteIcon
    /// The review's stars (1–5); nil for other rows.
    public let stars: Int?
    let action: PaletteAction
}

/// A titled group of palette rows.
public struct PaletteSection: Identifiable, Equatable, Sendable {
    public let group: PaletteItem.Group
    public let items: [PaletteItem]

    public var id: PaletteItem.Group {
        group
    }
}

/// The ⌘K command palette: apps, reviews waiting for a reply and actions, filtered by `query`.
///
/// `load()` reads a bounded candidate set once (the newest `reviewCandidates` reviews waiting for a
/// reply); typing filters it in memory, so results never lag the query. Real full-text search belongs
/// to the database sub-project.
@MainActor
@Observable
public final class PaletteModel {
    public static let emptyMessage = "No match. Try an app name or a word from a review."
    /// Apps shown at most, with a query, or without one unless `listsAllApps`.
    public nonisolated static let maxApps = 8
    /// Reviews shown with an empty query.
    public nonisolated static let maxEmptyReviews = 5
    /// Reviews shown at most for a query.
    public nonisolated static let maxReviews = 8
    /// Newest reviews waiting for a reply that the palette searches.
    public nonisolated static let reviewCandidates = 200

    public let app: AppModel
    public var query = "" {
        didSet {
            if query != oldValue {
                rebuild()
            }
        }
    }

    public private(set) var groups: [PaletteSection] = []
    /// Opened from "All apps · N": an empty query lists every app (the list scrolls), not the first 8.
    public let listsAllApps: Bool
    /// True when the last `load()` failed; a "Couldn't load reviews" row offers to try again.
    public private(set) var reviewsFailed = false
    /// False until the first `load()` has applied; the view announces results from then on.
    public private(set) var hasLoaded = false
    public var selection: PaletteItem.ID?

    /// The no-match sentence when nothing matches the query; nil otherwise.
    public var emptyText: String? {
        groups.isEmpty ? Self.emptyMessage : nil
    }

    /// Every row in display order, across groups.
    public var flatItems: [PaletteItem] {
        groups.flatMap(\.items)
    }

    /// A review candidate with its folded search text, computed once per load.
    private struct Candidate {
        let review: Review
        let haystack: String
    }

    @ObservationIgnored private var candidates: [Candidate] = []
    @ObservationIgnored private var generation = 0

    public init(app: AppModel, listsAllApps: Bool = false) {
        self.app = app
        self.listsAllApps = listsAllApps
        rebuild()
    }

    /// Reads the review candidates. A newer load supersedes this one, and a result that arrives late
    /// is filtered with the query as it is now.
    public func load() async {
        generation += 1
        let mine = generation
        let repos = app.repositories
        let query = ReviewQuery(store: app.storeFilter, view: .needsReply, limit: Self.reviewCandidates)
        let result: Result<[Review], any Error>
        do {
            result = try await .success(repos.reviews.reviews(query))
        } catch {
            result = .failure(error)
        }
        guard mine == generation, !Task.isCancelled else { return }
        let reviews: [Review]
        switch result {
        case let .success(value):
            reviews = value
            reviewsFailed = false
        case let .failure(error):
            _ = FailureText.sentence(for: error, while: .paletteReviews)
            reviews = []
            reviewsFailed = true
        }
        candidates = reviews.map { review in
            Candidate(
                review: review,
                // Folded one by one, then joined with a newline: a folded query never holds one, so a
                // match cannot run across author, title and body.
                haystack: [review.author, review.title ?? "", review.body].map(\.searchFolded).joined(separator: "\n")
            )
        }
        hasLoaded = true
        rebuild()
    }

    // MARK: Selection

    /// Moves the selection by `delta` rows across groups, wrapping at both ends.
    public func moveSelection(_ delta: Int) {
        let ids = flatItems.map(\.id)
        guard !ids.isEmpty else {
            selection = nil
            return
        }
        guard let current = selection, let index = ids.firstIndex(of: current) else {
            selection = ids.first
            return
        }
        let next = ((index + delta) % ids.count + ids.count) % ids.count
        selection = ids[next]
    }

    /// Performs the selected row and closes the palette. The returned task finishes when any reload
    /// the action started has finished; callers may ignore it.
    @discardableResult
    public func activate() -> Task<Void, Never>? {
        guard let selection else { return nil }
        return activate(selection)
    }

    /// Performs the row with `id` (a click) and closes the palette.
    @discardableResult
    public func activate(_ id: PaletteItem.ID) -> Task<Void, Never>? {
        guard let item = flatItems.first(where: { $0.id == id }) else { return nil }
        if item.action == .retryReviews {
            // Stays open: the rows come back when the load does.
            return Task { await load() }
        }
        app.isPalettePresented = false
        switch item.action {
        case let .openApp(appID):
            app.route = .product(appID)
            return nil
        case let .openReview(_, appID):
            app.openReviews(for: appID, showingWaiting: true)
            return nil
        case let .setStore(filter):
            return app.applyStoreFilter(filter)
        case .cycleRange:
            return app.cycleRange()
        case .refresh:
            return app.refreshInBackground()
        case .openMCP:
            app.route = .mcp
            return nil
        case .openSources:
            app.route = .sources
            return nil
        case .retryReviews:
            return nil
        }
    }

    // MARK: Building

    private func rebuild() {
        let previous = flatItems.map(\.id)
        let folded = query.searchFolded
        var sections: [PaletteSection] = []
        let apps = appItems(folded)
        if !apps.isEmpty {
            sections.append(PaletteSection(group: .apps, items: apps))
        }
        let reviews = reviewItems(folded)
        if !reviews.isEmpty {
            sections.append(PaletteSection(group: .reviews, items: reviews))
        }
        let actions = actionItems.filter { folded.isEmpty || $0.title.searchFolded.contains(folded) }
        if !actions.isEmpty {
            sections.append(PaletteSection(group: .actions, items: actions))
        }
        groups = sections
        let ids = sections.flatMap(\.items).map(\.id)
        if ids != previous || selection.map({ !ids.contains($0) }) ?? true {
            selection = ids.first
        }
    }

    private var allApps: [AppSummary] {
        guard case let .loaded(apps) = app.apps else { return [] }
        return apps
    }

    private func appItems(_ folded: String) -> [PaletteItem] {
        let ordered = allApps.filter(\.isPinned) + allApps.filter { !$0.isPinned }
        let matches: [AppSummary]
        if folded.isEmpty {
            matches = ordered
        } else {
            let named = ordered.map { ($0, $0.name.searchFolded) }.filter { $0.1.contains(folded) }
            matches = named.filter { $0.1.hasPrefix(folded) }.map(\.0) + named.filter { !$0.1.hasPrefix(folded) }
                .map(\.0)
        }
        let cap = folded.isEmpty && listsAllApps ? matches.count : Self.maxApps
        return matches.prefix(cap).map { summary in
            PaletteItem(
                id: "app.\(summary.id.rawValue)",
                group: .apps,
                title: summary.name,
                subtitle: Self.capitalizingFirst(summary.worstStatus.sentence),
                shortcut: "↵",
                icon: .app(summary.tint, initial: String(summary.name.prefix(1)).uppercased()),
                stars: nil,
                action: .openApp(summary.id)
            )
        }
    }

    private func reviewItems(_ folded: String) -> [PaletteItem] {
        if reviewsFailed {
            return [PaletteItem(
                id: "review.retry", group: .reviews, title: FailureText.sentence(for: .paletteReviews),
                subtitle: "Try again", shortcut: "↵", icon: .action(glyph: "↻", isAccent: false),
                stars: nil, action: .retryReviews
            )]
        }
        let names = Dictionary(allApps.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let matches = folded.isEmpty
            ? Array(candidates.prefix(Self.maxEmptyReviews))
            : Array(candidates.lazy.filter { $0.haystack.contains(folded) }.prefix(Self.maxReviews))
        return matches.map { candidate in
            let review = candidate.review
            let appName = names[review.app] ?? review.app.rawValue
            return PaletteItem(
                id: "review.\(review.id.rawValue)",
                group: .reviews,
                title: Self.firstLine(of: review.body),
                subtitle: "\(appName) · \(review.store.displayName)",
                shortcut: "↵",
                icon: .review,
                stars: review.stars,
                action: .openReview(review.id, review.app)
            )
        }
    }

    /// One action row's content; its id is "action." plus `name`.
    private struct ActionSpec {
        let name: String
        let title: String
        let subtitle: String
        var shortcut: String?
        let glyph: String
        var isAccent = false
        let action: PaletteAction
    }

    private var actionItems: [PaletteItem] {
        let filterHint = "Store filter for every screen"
        var specs: [ActionSpec] = []
        // The top bar turns the filters and refresh off until there is data; so does the palette.
        if app.filtersEnabled {
            specs += [
                ActionSpec(name: "appStore", title: "Show App Store only", subtitle: filterHint, shortcut: "⇧A",
                           glyph: "◐", action: .setStore(.only(.appStore))),
                ActionSpec(name: "googlePlay", title: "Show Google Play only", subtitle: filterHint, shortcut: "⇧G",
                           glyph: "◑", action: .setStore(.only(.googlePlay))),
                ActionSpec(name: "allPlatforms", title: "Show all platforms", subtitle: filterHint,
                           glyph: "◎", action: .setStore(.all)),
                ActionSpec(name: "range", title: "Change time range", subtitle: "7D, 30D, This month", shortcut: "D",
                           glyph: "◷", action: .cycleRange),
                ActionSpec(name: "refresh", title: "Refresh all sources", subtitle: "Every connected platform",
                           shortcut: "⌘R", glyph: "↻", action: .refresh)
            ]
        }
        specs += [
            ActionSpec(
                name: "mcp",
                title: "MCP settings",
                subtitle: "Which tools an MCP client can use",
                shortcut: "⇧⌘M",
                glyph: "⌁",
                isAccent: true,
                action: .openMCP
            ),
            ActionSpec(name: "openSources", title: "Open Sources", subtitle: "Connected platforms and sync status",
                       glyph: "⇄", action: .openSources)
        ]
        return specs.map { spec in
            PaletteItem(
                id: "action.\(spec.name)", group: .actions, title: spec.title, subtitle: spec.subtitle,
                shortcut: spec.shortcut, icon: .action(glyph: spec.glyph, isAccent: spec.isAccent), stars: nil,
                action: spec.action
            )
        }
    }

    private static func firstLine(of text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        return line.trimmingCharacters(in: .whitespaces)
    }

    private static func capitalizingFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }
}

// MARK: Shared actions

/// Used by the palette and the menu shortcuts, so both behave the same.
public extension AppModel {
    /// Sets the top-bar store filter and reloads, as the top bar does. Does nothing without data.
    @discardableResult
    func applyStoreFilter(_ filter: StoreFilter) -> Task<Void, Never>? {
        guard filtersEnabled, filter != storeFilter else { return nil }
        storeFilter = filter
        return Task { await reload() }
    }

    /// Cycles the range 7D → 30D → This month → 7D and reloads. Does nothing without data.
    @discardableResult
    func cycleRange() -> Task<Void, Never>? {
        guard filtersEnabled else { return nil }
        let all = DateRangePreset.allCases
        let index = all.firstIndex(of: range) ?? 0
        range = all[(index + 1) % all.count]
        return Task { await reload() }
    }

    /// Starts `refresh()` unless one is running or nothing is connected.
    @discardableResult
    func refreshInBackground() -> Task<Void, Never>? {
        guard filtersEnabled, !isRefreshing else { return nil }
        return Task { await refresh() }
    }
}
