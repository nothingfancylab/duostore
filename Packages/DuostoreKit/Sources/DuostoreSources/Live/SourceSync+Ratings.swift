import DuostoreCore
import Foundation

/// App Store ratings are asked for only while App Store Connect is connected and has synced; a failed
/// fetch is not a source failure and keeps the last good ratings. Disconnecting clears them.
extension SourceSync {
    func refreshRatings() async {
        guard let appRatings, let generation = connections[.appStoreConnect]?.generation,
              await store.syncedKinds.contains(.appStoreConnect) else { return }
        let apps = await store.appIDs(for: .appStoreConnect)
        let sales = await store.sales(for: .appStoreConnect)
        // A disconnect or a new connection while the lookup ran makes the result stale.
        guard let ratings = await appRatings.current(apps: apps, sales: sales),
              connections[.appStoreConnect]?.generation == generation,
              await store.ratings != ratings else { return }
        await store.setRatings(ratings, generation: generation)
        emit()
        await persist(.appStoreConnect)
    }
}
