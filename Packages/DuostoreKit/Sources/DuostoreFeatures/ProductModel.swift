import DuostoreCore
import Foundation
import Observation

/// The Product detail screen for one app: header, conversion funnel, release health, traffic,
/// countries and reviews. Each card loads with its own effective store filter; the header uses
/// the top filter.
@MainActor
@Observable
public final class ProductModel {
    /// Every card this screen loads, in screen order.
    public static let cards: [CardID] = [.funnel, .health, .traffic, .countries, .productReviews]
    /// Shown inside a card whose load failed, above "Try again".
    public static let failureMessage = "This card could not be loaded."
    /// Shown in place of the screen when the app is not in the account (any more).
    public static let unavailableMessage = "This app is no longer available."
    /// Reviews waiting for a reply shown on the Reviews card.
    public static let waitingLimit = 3

    public let app: AppModel
    public let id: AppID
    /// The snapshot for the top store filter: the header reads it.
    public private(set) var snapshot: Loadable<ProductSnapshot> = .loading
    /// Each card's snapshot, loaded under that card's effective filter.
    public private(set) var cards: [CardID: Loadable<ProductSnapshot>]
    /// The newest reviews of this app waiting for a reply, on the Reviews card's effective filter.
    public private(set) var waitingReviews: Loadable<[Review]> = .loading
    /// True when the repository does not know this app.
    public private(set) var isUnavailable = false
    /// "Show all N" on the countries and traffic tables.
    public var showsAllCountries = false
    public var showsAllTraffic = false

    @ObservationIgnored private var generation = 0
    /// Test seam: runs after a load's calls finish and before it decides whether to apply them.
    @ObservationIgnored var loadWillApply: (@MainActor () async -> Void)?

    /// Everything that changes what the screen shows; the screen reloads when it changes.
    public struct LoadKey: Hashable, Sendable {
        public let revision: Int
        public let store: StoreFilter
        public let range: DateRangePreset
        public let overrides: [CardID: StoreFilter]
        /// The stores of the app, once known: they decide what a filter shows (`topFilter`).
        public let stores: [Store]?
    }

    public init(app: AppModel, id: AppID) {
        self.app = app
        self.id = id
        cards = Dictionary(uniqueKeysWithValues: Self.cards.map { ($0, .loading) })
    }

    public var loadKey: LoadKey {
        LoadKey(
            revision: app.dataRevision,
            store: app.storeFilter,
            range: app.range,
            overrides: app.cardOverrides.filter { Self.cards.contains($0.key) && $0.key != .productReviews },
            stores: stores
        )
    }

    /// Loads the header and every card, with one `product(_:_:)` call per distinct filter
    /// (the cards' effective filters plus the top filter), and the waiting reviews.
    /// A newer load supersedes this one; a cancelled load leaves the previous state.
    public func load() async {
        generation += 1
        let mine = generation
        let repos = app.repositories
        let id = id
        var queries: [StoreFilter: MetricQuery] = [:]
        var filters: [CardID: StoreFilter] = [:]
        for card in Self.cards {
            let filter = filter(for: card)
            filters[card] = filter
            if queries[filter] == nil {
                var query = app.query(for: card)
                query.store = filter
                queries[filter] = query
            }
        }
        let top = topFilter
        if queries[top] == nil {
            var query = queries.values.first ?? app.query(for: .funnel)
            query.store = top
            queries[top] = query
        }
        let reviewQuery = ReviewQuery(
            store: Self.reviewsFilter(app), view: .needsReply, app: id, limit: Self.waitingLimit
        )

        async let reviewsResult = Self.attempt { try await repos.reviews.reviews(reviewQuery) }
        let snapshots = await withTaskGroup(of: (StoreFilter, Result<ProductSnapshot, Error>).self) { group in
            for (filter, query) in queries {
                group.addTask {
                    await (filter, Self.attempt { try await repos.metrics.product(id, query) })
                }
            }
            var results: [StoreFilter: Result<ProductSnapshot, Error>] = [:]
            for await (filter, result) in group {
                results[filter] = result
            }
            return results
        }
        let reviews = await reviewsResult

        await loadWillApply?()
        guard !Task.isCancelled, mine == generation else { return }
        apply(snapshots, filters: filters, top: top, reviews: reviews)
    }

    /// The Reviews card always follows the top filter, like the All reviews screen it opens, so its
    /// "N waiting" and rows match that screen. It has no store control of its own.
    public static func reviewsFilter(_ app: AppModel) -> StoreFilter {
        app.storeFilter
    }

    /// The stores the app is on; nil while the app is not known.
    private var stores: [Store]? {
        guard case let .loaded(apps) = app.apps else { return nil }
        return apps.first { $0.id == id }?.stores
    }

    /// The store filter of the page: the top filter, unless the app is on none of its stores.
    public var topFilter: StoreFilter {
        Self.pageFilter(app.storeFilter, stores: stores)
    }

    /// Every store for an app that is on none of the filter's: its page shows the store it is on, since its
    /// cards have no store control to change to it. An app can be known without a store (no version yet).
    nonisolated static func pageFilter(_ filter: StoreFilter, stores: [Store]?) -> StoreFilter {
        guard let stores, !stores.contains(where: filter.includes) else { return filter }
        return .all
    }

    /// A card's store filter: the choice made on the card, else the page's. The Reviews card has its own rule
    /// (see `reviewsFilter`).
    func filter(for card: CardID) -> StoreFilter {
        card == .productReviews ? Self.reviewsFilter(app) : app.cardOverrides[card] ?? topFilter
    }

    /// Opens All reviews filtered to this app.
    public func openReviews() {
        app.openReviews(for: id)
    }

    private func apply(
        _ snapshots: [StoreFilter: Result<ProductSnapshot, Error>],
        filters: [CardID: StoreFilter],
        top: StoreFilter,
        reviews: Result<[Review], Error>
    ) {
        let header = snapshots[top] ?? .failure(CancellationError())
        if case let .failure(error) = header, Self.isUnknownApp(error) {
            isUnavailable = true
            snapshot = .failed(Self.unavailableMessage)
        } else {
            isUnavailable = false
            snapshot = Self.loadable(header)
        }
        for card in Self.cards {
            let result = filters[card].flatMap { snapshots[$0] } ?? .failure(CancellationError())
            cards[card] = Self.loadable(result)
        }
        switch reviews {
        case let .success(list): waitingReviews = .loaded(list)
        case .failure: waitingReviews = .failed(Self.failureMessage)
        }
    }

    // MARK: Helpers

    private static func isUnknownApp(_ error: Error) -> Bool {
        if case .unknownApp? = error as? RepositoryError {
            return true
        }
        return false
    }

    private static func loadable(_ result: Result<ProductSnapshot, Error>) -> Loadable<ProductSnapshot> {
        switch result {
        case let .success(snapshot): .loaded(snapshot)
        case .failure: .failed(failureMessage)
        }
    }

    private nonisolated static func attempt<T: Sendable>(
        _ work: @Sendable () async throws -> T
    ) async -> Result<T, Error> {
        do { return try await .success(work()) } catch { return .failure(error) }
    }
}
