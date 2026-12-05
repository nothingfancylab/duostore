import DuostoreCore
import Foundation

/// What the connected sources gave, kept in memory and rebuilt by a sync. Serves the apps, metrics
/// and reviews repositories; everything a source does not give reads as "not available".
///
/// Writes carry the connection's generation. After `clear(_:through:)` any write from that
/// generation or an older one is ignored, so a result that arrives after a disconnect cannot
/// bring data back, in whatever order the calls land.
public actor LiveStore {
    var snapshots: [SourceKind: SourceSnapshot] = [:]
    var firstSyncFractions: [SourceKind: Double] = [:]
    private var floors: [SourceKind: Int] = [:]

    public init() {}

    private func accepts(_ kind: SourceKind, _ generation: Int) -> Bool {
        generation > floors[kind, default: -1]
    }

    /// Replaces the source's data as a whole. Apps that were there before keep the person's pin.
    func replace(_ kind: SourceKind, with snapshot: SourceSnapshot, generation: Int = 0) {
        guard accepts(kind, generation) else { return }
        var next = snapshot
        if let old = snapshots[kind] {
            let pins = Dictionary(old.apps.map { ($0.id, $0.isPinned) }, uniquingKeysWith: { first, _ in first })
            for index in next.apps.indices {
                next.apps[index].isPinned = pins[next.apps[index].id] ?? next.apps[index].isPinned
            }
        }
        snapshots[kind] = next
    }

    /// Removes the source's data and first-sync row. With `through`, later writes from that
    /// generation or an older one are ignored.
    func clear(_ kind: SourceKind, through generation: Int? = nil) {
        snapshots[kind] = nil
        firstSyncFractions[kind] = nil
        if let generation {
            floors[kind] = max(generation, floors[kind, default: -1])
        }
    }

    /// The source's first-sync progress, 0...1; nil once it is over.
    func setFirstSync(_ kind: SourceKind, fraction: Double?, generation: Int = 0) {
        guard accepts(kind, generation) else { return }
        firstSyncFractions[kind] = fraction.map { min(max($0, 0), 1) }
    }

    func appIDs(for kind: SourceKind) -> [AppID] {
        snapshots[kind]?.apps.map(\.id) ?? []
    }

    /// Sources that have synced at least once, in the fixed source order.
    var syncedKinds: [SourceKind] {
        SourceKind.allCases.filter { snapshots[$0] != nil }
    }

    var allApps: [AppSummary] {
        syncedKinds.flatMap { snapshots[$0]?.apps ?? [] }
    }

    var allReviews: [Review] {
        syncedKinds.flatMap { snapshots[$0]?.reviews ?? [] }
    }
}

extension LiveStore: AppsRepository {
    public func apps() async throws -> [AppSummary] {
        allApps
    }

    public func setPinned(_ ids: [AppID]) async throws {
        for kind in syncedKinds {
            for index in snapshots[kind]?.apps.indices ?? 0 ..< 0 {
                if let id = snapshots[kind]?.apps[index].id {
                    snapshots[kind]?.apps[index].isPinned = ids.contains(id)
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

    /// Nothing is written to a store in this version.
    public func sendReply(_: String, to _: ReviewID) async throws -> Review {
        throw ReplyError.readOnly
    }

    /// Saved replies have no storage yet on live data.
    public func savedReplies() async throws -> [SavedReply] {
        []
    }
}
