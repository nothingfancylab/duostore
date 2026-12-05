import DuostoreCore
import Foundation

/// Keeping each connected source's data between launches. A save happens after a good sync, new rates or
/// ratings, a sent reply, an analytics request and an edit; a failed save is logged without content and
/// changes nothing else.
/// Disconnecting deletes the source's file after its Keychain item.
extension SourceSync {
    /// Shows what the source stored at its last good sync, marked as cached with that sync's time, and hands
    /// the report days it read to the connector.
    func restore(_ kind: SourceKind) async {
        guard let connection = connections[kind], let stored = snapshotStore.load(kind) else { return }
        if let cache = stored.cache {
            await connection.connector.seed(cache)
        }
        if let rates = stored.rates {
            await exchangeRates?.restore(rates)
        }
        if kind == .appStoreConnect, let ratings = stored.ratings {
            await appRatings?.restore(ratings)
        }
        await store.restore(kind, stored, generation: connection.generation)
        guard isCurrent(kind, connection.generation) else { return }
        connections[kind]?.lastSync = stored.lastSync
        connections[kind]?.restored = true
        connections[kind]?.apps = stored.snapshot.apps.map(\.id)
        connections[kind]?.notes = connectorTypes[kind]?.notes(for: stored.snapshot) ?? []
        connections[kind]?.analytics = AnalyticsState.combined(stored.snapshot.analytics.values.map(\.state))
    }

    /// Saves the source's data as the store holds it now. Nothing is saved for a source that has not synced,
    /// or whose connection changed while the parts were gathered.
    func persist(_ kind: SourceKind) async {
        guard let connection = connections[kind], connection.lastSync != nil else { return }
        let cache = await connection.connector.cache()
        let rates = await exchangeRates?.stored()
        let ratings = kind == .appStoreConnect ? await appRatings?.stored() : nil
        // The store's data is read last, so a save that overlaps a newer one never writes older data.
        guard let held = await store.stored(kind) else { return }
        // No suspension from this check to the write, so a disconnect cannot land between them.
        guard isCurrent(kind, connection.generation), let lastSync = connections[kind]?.lastSync else { return }
        let stored = StoredSource(
            kind: kind, lastSync: lastSync, snapshot: held.snapshot, sentReplies: held.sentReplies,
            cache: cache, rates: rates, ratings: ratings
        )
        do {
            try snapshotStore.save(stored)
        } catch {
            log.error("\(kind.rawValue, privacy: .public): snapshot not saved")
        }
    }
}
