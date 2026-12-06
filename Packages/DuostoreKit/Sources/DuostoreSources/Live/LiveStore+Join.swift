import DuostoreCore
import Foundation

/// One product on both stores is one app. A Google Play app whose package name is the bundle ID of an App Store
/// Connect app (case ignored) is shown as that App Store app, with its id, name, tint and pin, on both stores; its
/// reviews are listed under it. The join is made when the data is read and never stored, so each source's
/// snapshot stays as the source gave it and connecting or disconnecting either source needs no migration.
extension LiveStore {
    /// Google Play app id → the App Store Connect app id it is joined to. Empty without both sources, or with a
    /// stored App Store Connect snapshot from before bundle IDs were kept.
    var joinedIDs: [AppID: AppID] {
        guard let appStore = snapshots[.appStoreConnect], let bundleIDs = appStore.bundleIDs,
              let play = snapshots[.googlePlay]?.apps, !play.isEmpty
        else { return [:] }
        let listed = Set(appStore.apps.map(\.id))
        var byBundle: [String: AppID] = [:]
        for (id, bundle) in bundleIDs where listed.contains(id) {
            let key = bundle.lowercased()
            // The same lowest id as an iOS analytics stream is matched to, whatever the dictionary order.
            if let earlier = byBundle[key], earlier.rawValue <= id.rawValue {
                continue
            }
            byBundle[key] = id
        }
        var joined: [AppID: AppID] = [:]
        var taken: Set<AppID> = []
        for app in play {
            guard let target = byBundle[app.id.rawValue.lowercased()], taken.insert(target).inserted else { continue }
            joined[app.id] = target
        }
        return joined
    }

    /// The id an app is shown under: the App Store app's for a joined Google Play app, else its own.
    func shownID(_ id: AppID) -> AppID {
        joinedIDs[id] ?? id
    }

    /// The review as it is shown: a joined Google Play app's review carries the App Store app's id. Its id, store
    /// and everything else stay, so a reply still goes to Google Play with the package name in the id.
    func shown(_ review: Review) -> Review {
        shown(review, joinedIDs)
    }

    private func shown(_ review: Review, _ ids: [AppID: AppID]) -> Review {
        guard review.store == .googlePlay, let target = ids[review.app] else { return review }
        return Review(
            id: review.id, app: target, store: review.store, version: review.version, country: review.country,
            language: review.language, stars: review.stars, author: review.author, date: review.date,
            title: review.title, body: review.body, translation: review.translation, reply: review.reply,
            state: review.state
        )
    }

    /// Every app once, in the fixed source order. A joined App Store app is on Google Play too, where its release
    /// status is not read.
    var allApps: [AppSummary] {
        let ids = joinedIDs
        let targets = Set(ids.values)
        return syncedKinds.flatMap { kind in
            (snapshots[kind]?.apps ?? []).compactMap { app -> AppSummary? in
                if kind == .googlePlay, ids[app.id] != nil {
                    return nil
                }
                guard kind == .appStoreConnect, targets.contains(app.id), !app.unlistedStores.contains(.googlePlay)
                else { return app }
                var joined = app
                joined.unlistedStores.append(.googlePlay)
                return joined
            }
        }
    }

    var allReviews: [Review] {
        let ids = joinedIDs
        return syncedKinds.flatMap { snapshots[$0]?.reviews ?? [] }.map { shown($0, ids) }
    }

    /// The app's ids as shown, in the source's order; for the Sources rows and `list_sources`.
    func shownIDs(_ ids: [AppID]) -> [AppID] {
        let joined = joinedIDs
        var seen: Set<AppID> = []
        return ids.map { joined[$0] ?? $0 }.filter { seen.insert($0).inserted }
    }

    /// Whether the app is on Google Play through a joined Google Play app.
    func isJoined(_ app: AppSummary) -> Bool {
        sourceKind(of: app.id) == .appStoreConnect && app.unlistedStores.contains(.googlePlay)
    }

    /// The source that owns the app as shown: App Store Connect for a joined app.
    func sourceKind(of app: AppID) -> SourceKind? {
        syncedKinds.first { snapshots[$0]?.apps.contains { $0.id == app } == true }
    }

    /// The source a missing number of a pulse row is "not available from": Google Play for a joined app while the
    /// filter shows only Google Play.
    func pulseKind(of app: AppSummary, _ filter: StoreFilter) -> SourceKind? {
        if isJoined(app), !filter.includes(.appStore) {
            return .googlePlay
        }
        return sourceKind(of: app.id)
    }

    /// The product page's reviews card for a joined app: both sources.
    static let joinedReviewsProvenance = Provenance(rows: [
        ProvenanceRow(label: "Source", text: "App Store Connect and Google Play customer reviews"),
        ProvenanceRow(
            label: "Note",
            text: "The newest \(ASCConnector.reviewsPerApp) App Store reviews. Google Play gives only reviews written "
                + "or changed in the last week; Duostore keeps them from the first sync on, the newest "
                + "\(GooglePlayConnector.reviewsPerApp)."
        ),
        ProvenanceRow(
            label: "Joined",
            text: "The Google Play app’s package name is this app’s bundle ID, so both stores show as one app"
        )
    ])
}
