import DuostoreCore
import Foundation

/// The parts of the store that the snapshot store keeps between launches.
extension LiveStore {
    /// The source's data and the replies sent from this Mac that its data does not show yet; nil before a
    /// sync or a restore.
    func stored(_ kind: SourceKind) -> (snapshot: SourceSnapshot, sentReplies: [ReviewID: ReviewReply])? {
        snapshots[kind].map { ($0, sentReplies[kind] ?? [:]) }
    }

    /// Shows what an earlier launch kept, until the first sync replaces it. Ignored from a dropped connection.
    func restore(_ kind: SourceKind, _ stored: StoredSource, generation: Int) {
        guard accepts(kind, generation) else { return }
        snapshots[kind] = stored.snapshot
        sentReplies[kind] = stored.sentReplies
        if kind == .appStoreConnect, let ratings = stored.ratings {
            self.ratings = ratings.ratings
        }
        if let kept = stored.rates?.rates, kept.date > rates?.date ?? .distantPast {
            rates = kept
        }
    }

    /// The new snapshot's reviews, then the earlier reviews it does not have, of the apps it still has; the
    /// newest `perApp` of each app. A review that comes again replaces the earlier copy.
    static func mergedReviews(_ snapshot: SourceSnapshot, _ earlier: [Review], perApp: Int) -> [Review] {
        let apps = Set(snapshot.apps.map(\.id))
        let fresh = Set(snapshot.reviews.map(\.id))
        let kept = earlier.filter { apps.contains($0.app) && !fresh.contains($0.id) }
        var counts: [AppID: Int] = [:]
        return (snapshot.reviews + kept)
            .sorted { $0.date > $1.date }
            .filter { review in
                counts[review.app, default: 0] += 1
                return counts[review.app, default: 0] <= perApp
            }
    }
}
