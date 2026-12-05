/// Accent colour slot for an app; hex values live in the theme.
public enum AppTint: Int, CaseIterable, Hashable, Codable, Sendable {
    case lime, cyan, amber, violet, rose, blue, fuchsia
}

/// A level paired with the sentence that explains it.
public struct StatusSentence: Hashable, Sendable {
    public let level: StatusLevel
    public let sentence: String

    public init(level: StatusLevel, sentence: String) {
        self.level = level
        self.sentence = sentence
    }
}

public struct AppSummary: Identifiable, Hashable, Codable, Sendable {
    public let id: AppID
    public var name: String
    public var tint: AppTint
    public var listings: [StoreListing]
    public var isPinned: Bool
    /// Stores the app is on without a listing, because its version status there is not read
    /// (Google Play in this version).
    public var unlistedStores: [Store]

    public init(
        id: AppID, name: String, tint: AppTint, listings: [StoreListing], isPinned: Bool, unlistedStores: [Store] = []
    ) {
        self.id = id
        self.name = name
        self.tint = tint
        self.listings = listings
        self.isPinned = isPinned
        self.unlistedStores = unlistedStores
    }

    /// Every store the app is on, once each: those of its listings in listing order, then the unlisted ones.
    public var stores: [Store] {
        var seen: [Store] = []
        for store in listings.map(\.store) + unlistedStores where !seen.contains(store) {
            seen.append(store)
        }
        return seen
    }

    /// The most severe listing status, e.g. "App Store 2.4.1 is waiting for review".
    /// Ties go to the earlier listing. When the worst level is `.ok`, the sentence
    /// describes where the app is live. An app on a store whose status is not read says only that.
    public var worstStatus: StatusSentence {
        guard let first = listings.first else {
            if let store = unlistedStores.first {
                return StatusSentence(level: .inactive, sentence: "on \(store.displayName), release status not read")
            }
            return StatusSentence(level: .inactive, sentence: "not on any store yet")
        }
        let worst = listings.dropFirst().reduce(first) { current, next in
            next.status.level.severity > current.status.level.severity ? next : current
        }
        guard worst.status.level == .ok else {
            return StatusSentence(
                level: worst.status.level,
                sentence: "\(worst.store.displayName) \(worst.version) \(worst.status.phrase)"
            )
        }
        var liveStores: [Store] = []
        for listing in listings where listing.status == .live && !liveStores.contains(listing.store) {
            liveStores.append(listing.store)
        }
        let sentence = liveStores.count > 1 ? "live on both stores" : "live on \(worst.store.displayName)"
        return StatusSentence(level: .ok, sentence: sentence)
    }
}
