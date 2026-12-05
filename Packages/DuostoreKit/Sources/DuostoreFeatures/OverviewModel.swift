import DuostoreCore
import Foundation
import Observation

/// The Overview screen: four KPI tiles, "Needs your attention", "Product pulse" and
/// "Reviews waiting for a reply", each loaded with its own effective store filter.
@MainActor
@Observable
public final class OverviewModel {
    public enum Mode: Hashable, Sendable {
        /// Nothing is connected.
        case empty
        /// A first sync is running.
        case firstSync
        case normal
    }

    /// The KPI cards, in the order of `OverviewSnapshot.kpis`.
    public static let kpiCards: [CardID] = [.kpiRevenue, .kpiSubscribers, .kpiDownloads, .kpiRating]
    /// Every card this screen loads.
    public static let cards: [CardID] = kpiCards + [.attention, .pulse, .waitingReviews]
    /// Shown inside a card whose load failed, above "Try again".
    public static let failureMessage = "This card could not be loaded."

    public let app: AppModel
    public private(set) var kpis: [CardID: Loadable<KPI>]
    public private(set) var attention: Loadable<[AttentionItem]> = .loading
    public private(set) var pulse: Loadable<[PulseRow]> = .loading
    public private(set) var waiting: Loadable<[Review]> = .loading
    public private(set) var firstSync: FirstSyncProgress?
    /// The ad source's estimate over the pulse card's range and store filter; nil until it has synced.
    public private(set) var ads: AdRevenueOverview?
    /// False until the first load has applied; the screen shows no mode before that.
    public private(set) var hasLoaded = false
    private var isConnected = true

    @ObservationIgnored private var generation = 0
    /// Test seam: runs after a load's calls finish and before it decides whether to apply them.
    @ObservationIgnored var loadWillApply: (@MainActor () async -> Void)?

    public init(app: AppModel) {
        self.app = app
        kpis = Dictionary(uniqueKeysWithValues: Self.kpiCards.map { ($0, .loading) })
    }

    public var mode: Mode {
        if !isConnected {
            return .empty
        }
        return firstSync == nil ? .normal : .firstSync
    }

    /// Loads every card, with one `overview(_:)` call per distinct effective filter.
    /// A newer load supersedes this one; a cancelled load leaves the previous state.
    public func load() async {
        generation += 1
        let mine = generation
        let repos = app.repositories
        var queries: [StoreFilter: MetricQuery] = [:]
        var filters: [CardID: StoreFilter] = [:]
        for card in Self.cards {
            let filter = app.effectiveFilter(for: card)
            filters[card] = filter
            if queries[filter] == nil {
                queries[filter] = app.query(for: card)
            }
        }
        let now = queries.values.first?.now ?? Date()

        async let summaryResult = Self.attempt { try await repos.sources.summary(now: now) }
        let snapshots = await withTaskGroup(of: (StoreFilter, Result<OverviewSnapshot, Error>).self) { group in
            for (filter, query) in queries {
                group.addTask {
                    await (filter, Self.attempt { try await repos.metrics.overview(query) })
                }
            }
            var results: [StoreFilter: Result<OverviewSnapshot, Error>] = [:]
            for await (filter, result) in group {
                results[filter] = result
            }
            return results
        }
        let summary = await summaryResult

        await loadWillApply?()
        guard !Task.isCancelled, mine == generation else { return }
        apply(snapshots, filters: filters, summary: try? summary.get())
    }

    private func apply(
        _ snapshots: [StoreFilter: Result<OverviewSnapshot, Error>],
        filters: [CardID: StoreFilter],
        summary: SyncSummary?
    ) {
        func snapshot(for card: CardID) -> Result<OverviewSnapshot, Error> {
            filters[card].flatMap { snapshots[$0] } ?? .failure(CancellationError())
        }
        for (index, card) in Self.kpiCards.enumerated() {
            kpis[card] = Self.loadable(snapshot(for: card)) { snapshot in
                index < snapshot.kpis.count ? snapshot.kpis[index] : nil
            }
        }
        attention = Self.loadable(snapshot(for: .attention)) { $0.attention }
        pulse = Self.loadable(snapshot(for: .pulse)) { $0.pulse }
        ads = try? snapshot(for: .pulse).get().ads
        waiting = Self.loadable(snapshot(for: .waitingReviews)) { $0.waitingReviews }
        let loaded = Self.cards.compactMap { try? snapshot(for: $0).get() }
        if let any = loaded.first {
            firstSync = any.firstSync
        }
        if let summary {
            isConnected = summary.anyConnected
        } else if let any = loaded.first {
            isConnected = !any.pulse.isEmpty
        }
        hasLoaded = true
    }

    /// The pulse card's "Ad revenue" line for its "Data source" popover; nil unless the estimate is a value.
    public func adRevenueRow(range: String) -> ProvenanceRow? {
        guard let total = ads?.total, case .value = total.earnings else { return nil }
        return ProvenanceRow(label: "Ad revenue", text: total.estimateText(range: range))
    }

    /// Opens the place an attention item points to, and the source's edit form when it names one.
    public func open(_ item: AttentionItem) {
        app.route = item.target
        if let kind = item.editsSource {
            app.openConnectionEdit(kind)
        }
    }

    /// Takes a review that was just answered off the waiting list, then reloads the shared state
    /// (sidebar badge, data revision), which reloads this screen.
    public func didSend(_ review: Review) async {
        if case let .loaded(reviews) = waiting {
            waiting = .loaded(reviews.filter { $0.id != review.id })
        }
        await app.reload()
    }

    // MARK: Helpers

    private static func loadable<T: Sendable>(
        _ result: Result<OverviewSnapshot, Error>,
        _ extract: (OverviewSnapshot) -> T?
    ) -> Loadable<T> {
        guard case let .success(snapshot) = result, let value = extract(snapshot) else {
            return .failed(failureMessage)
        }
        return .loaded(value)
    }

    private nonisolated static func attempt<T: Sendable>(
        _ work: @Sendable () async throws -> T
    ) async -> Result<T, Error> {
        do { return try await .success(work()) } catch { return .failure(error) }
    }
}
