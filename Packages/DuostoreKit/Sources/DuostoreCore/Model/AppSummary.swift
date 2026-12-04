/// Accent colour slot for an app; hex values live in the theme.
public enum AppTint: Int, CaseIterable, Hashable, Sendable {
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

public struct AppSummary: Identifiable, Hashable, Sendable {
    public let id: AppID
    public var name: String
    public var tint: AppTint
    public var listings: [StoreListing]
    public var isPinned: Bool

    public init(id: AppID, name: String, tint: AppTint, listings: [StoreListing], isPinned: Bool) {
        self.id = id
        self.name = name
        self.tint = tint
        self.listings = listings
        self.isPinned = isPinned
    }

    /// The most severe listing status, e.g. "App Store 2.4.1 is waiting for review".
    /// Ties go to the earlier listing. When the worst level is `.ok`, the sentence
    /// describes where the app is live.
    public var worstStatus: StatusSentence {
        guard let first = listings.first else {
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
