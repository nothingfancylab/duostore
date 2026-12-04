import Foundation

/// What a metrics card asks for: which stores, which range, and the moment "now".
public struct MetricQuery: Hashable, Sendable {
    public var store: StoreFilter
    public var range: DateRangePreset
    public var now: Date

    public init(store: StoreFilter, range: DateRangePreset, now: Date) {
        self.store = store
        self.range = range
        self.now = now
    }
}

/// A place in the app a link can open.
public enum Route: Hashable, Sendable {
    case overview
    case reviews
    case product(AppID)
    case sources
    case mcp
}

/// The view chips on the All reviews screen.
public enum ReviewView: String, CaseIterable, Hashable, Sendable {
    case needsReply
    case lowStars
    case all

    public var label: String {
        switch self {
        case .needsReply: "Needs reply"
        case .lowStars: "1 and 2 stars"
        case .all: "All"
        }
    }
}

public struct ReviewQuery: Hashable, Sendable {
    public var store: StoreFilter
    public var view: ReviewView
    public var app: AppID?
    /// An English language name, e.g. "German"; nil means any language.
    public var language: String?
    /// The most reviews to return; nil returns every match.
    public var limit: Int?
    /// How many matches to skip, in the stable newest-first order (date descending, then id ascending).
    public var offset: Int

    public init(
        store: StoreFilter,
        view: ReviewView,
        app: AppID? = nil,
        language: String? = nil,
        limit: Int? = nil,
        offset: Int = 0
    ) {
        self.store = store
        self.view = view
        self.app = app
        self.language = language
        self.limit = limit
        self.offset = offset
    }
}

/// Counts for the All reviews filters, without fetching the reviews themselves.
/// Paging (`limit`, `offset`) in the query is ignored.
public struct ReviewFacets: Equatable, Sendable {
    /// Per view, for the query's store, app and language.
    public var byView: [ReviewView: Int]
    /// Per app with at least one match, for the query's view, store and language; ignores the app filter.
    public var byApp: [AppID: Int]
    /// The distinct review languages on the query's stores, sorted; ignores view, app and language.
    public var languages: [String]
    /// Matches for the query itself.
    public var total: Int
    /// Reviews waiting for a reply on the query's stores; ignores view, app and language (the sidebar badge).
    public var needsReply: Int

    public init(byView: [ReviewView: Int], byApp: [AppID: Int], languages: [String], total: Int, needsReply: Int) {
        self.byView = byView
        self.byApp = byApp
        self.languages = languages
        self.total = total
        self.needsReply = needsReply
    }
}

public extension StoreFilter {
    /// True when the filter includes `store`.
    func includes(_ store: Store) -> Bool {
        switch self {
        case .all: true
        case let .only(only): only == store
        }
    }
}
