import DuostoreCore
import Foundation

/// What one connected source gave, kept between launches so the screens show it at once and a sync asks
/// only for what is missing. Only data read from the source and the public hosts: never a key, a token,
/// the account line, a vendor number or anything else from the Keychain item.
public struct StoredSource: Equatable, Codable, Sendable {
    /// Raised when the format changes; a file with another version is removed, not read.
    public static let currentVersion = 1

    public var version: Int
    public var kind: SourceKind
    /// When the source last synced without errors.
    public var lastSync: Date
    public var snapshot: SourceSnapshot
    /// Replies sent from this Mac that the source's own data did not show yet.
    public var sentReplies: [ReviewID: ReviewReply]
    /// The report days read, so they are not asked for again.
    public var cache: ConnectorCache?
    /// The exchange rates in use when this was saved.
    public var rates: StoredRates?
    /// The App Store ratings, for App Store Connect only.
    public var ratings: StoredRatings?

    public init(
        kind: SourceKind, lastSync: Date, snapshot: SourceSnapshot, sentReplies: [ReviewID: ReviewReply] = [:],
        cache: ConnectorCache? = nil, rates: StoredRates? = nil, ratings: StoredRatings? = nil
    ) {
        version = Self.currentVersion
        self.kind = kind
        self.lastSync = lastSync
        self.snapshot = snapshot
        self.sentReplies = sentReplies
        self.cache = cache
        self.rates = rates
        self.ratings = ratings
    }
}

/// Exchange rates with the moment they were fetched, so the 12-hour rule holds across launches.
public struct StoredRates: Equatable, Codable, Sendable {
    public let rates: CurrencyRates
    public let fetchedAt: Date

    public init(rates: CurrencyRates, fetchedAt: Date) {
        self.rates = rates
        self.fetchedAt = fetchedAt
    }
}

/// App Store ratings with the moment they were fetched and the apps they were fetched for.
public struct StoredRatings: Equatable, Codable, Sendable {
    public let ratings: StoreRatings
    public let fetchedAt: Date
    public let apps: Set<AppID>

    public init(ratings: StoreRatings, fetchedAt: Date, apps: Set<AppID>) {
        self.ratings = ratings
        self.fetchedAt = fetchedAt
        self.apps = apps
    }
}

/// Keeps one `StoredSource` per source kind. Reading never throws: what cannot be read is removed and
/// reads as nothing, so a bad file never blocks a launch or a sync.
public protocol SnapshotStore: Sendable {
    func load(_ kind: SourceKind) -> StoredSource?
    func save(_ stored: StoredSource) throws
    /// Removes the kind's data; nothing happens when there is none.
    func delete(_ kind: SourceKind)
}

/// Keeps the snapshots in memory only: tests, and scripted runs that must not touch the person's data.
public final class InMemorySnapshotStore: SnapshotStore, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [SourceKind: StoredSource] = [:]

    public init() {}

    public func load(_ kind: SourceKind) -> StoredSource? {
        lock.withLock { stored[kind] }
    }

    public func save(_ value: StoredSource) throws {
        lock.withLock { stored[value.kind] = value }
    }

    public func delete(_ kind: SourceKind) {
        _ = lock.withLock { stored.removeValue(forKey: kind) }
    }
}
