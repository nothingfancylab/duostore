import DuostoreCore
import Foundation

/// What the connected sources gave, rebuilt by a sync (and restored at launch from the stored snapshots).
/// Serves the apps, metrics and reviews repositories; everything a source does not give reads as
/// "not available".
///
/// Writes carry the connection's generation. After `clear(_:through:)` any write from that
/// generation or an older one is ignored, so a result that arrives after a disconnect cannot
/// bring data back, in whatever order the calls land.
public actor LiveStore {
    var snapshots: [SourceKind: SourceSnapshot] = [:]
    var firstSyncFractions: [SourceKind: Double] = [:]
    private var floors: [SourceKind: Int] = [:]
    /// Replies sent from this Mac that the source's own data does not show yet. A sync that started
    /// before the reply was sent would otherwise bring the review back as waiting.
    var sentReplies: [SourceKind: [ReviewID: ReviewReply]] = [:]
    /// The latest exchange rates; nil until a fetch succeeded.
    var rates: CurrencyRates?
    /// The code every amount is shown in.
    var displayCurrency: String
    /// The App Store ratings of the connected apps; nil until a fetch succeeded.
    var ratings: StoreRatings?

    public init(displayCurrency: String = "USD") {
        self.displayCurrency = displayCurrency
    }

    func setRates(_ rates: CurrencyRates) {
        self.rates = rates
    }

    func setDisplayCurrency(_ code: String) {
        displayCurrency = code
    }

    /// Ignored from a connection that was dropped meanwhile.
    func setRatings(_ ratings: StoreRatings, generation: Int = 0) {
        guard accepts(.appStoreConnect, generation) else { return }
        self.ratings = ratings
    }

    func accepts(_ kind: SourceKind, _ generation: Int) -> Bool {
        generation > floors[kind, default: -1]
    }

    /// Replaces the source's data as a whole. Apps that were there before keep the person's pin. With
    /// `keepingReviews`, earlier reviews of the snapshot's apps stay too (see `mergedReviews`).
    func replace(_ kind: SourceKind, with snapshot: SourceSnapshot, generation: Int = 0, keepingReviews: Int? = nil) {
        guard accepts(kind, generation) else { return }
        var next = snapshot
        if let old = snapshots[kind] {
            if let keepingReviews {
                next.reviews = Self.mergedReviews(snapshot, old.reviews, perApp: keepingReviews)
            }
            let pins = Dictionary(old.apps.map { ($0.id, $0.isPinned) }, uniquingKeysWith: { first, _ in first })
            let names = Dictionary(old.apps.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            for index in next.apps.indices {
                let id = next.apps[index].id
                next.apps[index].isPinned = pins[id] ?? next.apps[index].isPinned
                // A source that can name an app only by its id (Google Play) keeps the name found earlier.
                if next.apps[index].name == id.rawValue, let name = names[id] {
                    next.apps[index].name = name
                }
            }
        }
        var sent = sentReplies[kind] ?? [:]
        for (id, reply) in sent {
            guard let index = next.reviews.firstIndex(where: { $0.id == id }), next.reviews[index].reply == nil else {
                // The source shows the reply now, or the review is gone.
                sent[id] = nil
                continue
            }
            next.reviews[index].reply = reply
            next.reviews[index].state = .replied
        }
        sentReplies[kind] = sent
        snapshots[kind] = next
    }

    /// The review as it is shown, and the source it came from.
    func located(_ id: ReviewID) -> (kind: SourceKind, review: Review)? {
        for kind in syncedKinds {
            if let review = snapshots[kind]?.reviews.first(where: { $0.id == id }) {
                return (kind, shown(review))
            }
        }
        return nil
    }

    /// Marks the review as replied after the source accepted the reply. Returns the review, or nil
    /// when it is no longer here (the source was disconnected meanwhile).
    func recordReply(_ reply: ReviewReply, to id: ReviewID, kind: SourceKind, generation: Int) -> Review? {
        guard accepts(kind, generation),
              let index = snapshots[kind]?.reviews.firstIndex(where: { $0.id == id })
        else { return nil }
        snapshots[kind]?.reviews[index].reply = reply
        snapshots[kind]?.reviews[index].state = .replied
        sentReplies[kind, default: [:]][id] = reply
        return (snapshots[kind]?.reviews[index]).map { shown($0) }
    }

    /// Removes the source's data and first-sync row. With `through`, later writes from that
    /// generation or an older one are ignored.
    func clear(_ kind: SourceKind, through generation: Int? = nil) {
        snapshots[kind] = nil
        firstSyncFractions[kind] = nil
        sentReplies[kind] = nil
        if kind == .appStoreConnect {
            ratings = nil
        }
        if let generation {
            floors[kind] = max(generation, floors[kind, default: -1])
        }
    }

    /// Keeps the source's data but ignores later writes from `generation` or an older one, as when a
    /// connection is edited: the new connection's next sync replaces the data.
    func fence(_ kind: SourceKind, through generation: Int) {
        floors[kind] = max(generation, floors[kind, default: -1])
    }

    /// The source's first-sync progress, 0...1; nil once it is over.
    func setFirstSync(_ kind: SourceKind, fraction: Double?, generation: Int = 0) {
        guard accepts(kind, generation) else { return }
        firstSyncFractions[kind] = fraction.map { min(max($0, 0), 1) }
    }

    func appIDs(for kind: SourceKind) -> [AppID] {
        snapshots[kind]?.apps.map(\.id) ?? []
    }

    func sales(for kind: SourceKind) -> [SalesEntry] {
        snapshots[kind]?.sales ?? []
    }

    /// Sources that have synced at least once, in the fixed source order.
    var syncedKinds: [SourceKind] {
        SourceKind.allCases.filter { snapshots[$0] != nil }
    }
}

extension LiveStore: AppsRepository {
    public func apps() async throws -> [AppSummary] {
        allApps
    }

    /// A joined Google Play app takes the pin of the app it is shown as, so it keeps it if App Store Connect goes.
    public func setPinned(_ ids: [AppID]) async throws {
        let joined = joinedIDs
        for kind in syncedKinds {
            for index in snapshots[kind]?.apps.indices ?? 0 ..< 0 {
                if let id = snapshots[kind]?.apps[index].id {
                    snapshots[kind]?.apps[index].isPinned = ids.contains(joined[id] ?? id)
                }
            }
        }
    }
}

extension LiveStore: ReviewsRepository {
    public func reviews(_ query: ReviewQuery) async throws -> [Review] {
        allReviews.matching(query)
    }

    public func reviewFacets(_ query: ReviewQuery) async throws -> ReviewFacets {
        allReviews.facets(query)
    }

    public func needsReplyCount(_ store: StoreFilter) async throws -> Int {
        allReviews.needsReplyCount(store)
    }

    /// The store only holds data. A reply goes through `SourceSync`, which has the connection.
    public func sendReply(_: String, to _: ReviewID) async throws -> Review {
        throw ReplyError.readOnly
    }

    /// Saved replies have no storage yet on live data.
    public func savedReplies() async throws -> [SavedReply] {
        []
    }
}
