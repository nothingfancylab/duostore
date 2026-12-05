import Foundation

public enum SourceGroup: String, CaseIterable, Hashable, Sendable {
    case stores
    case revenueAndAds
    case analyticsAndCrashes

    public var title: String {
        switch self {
        case .stores: "Stores"
        case .revenueAndAds: "Revenue and ads"
        case .analyticsAndCrashes: "Analytics and crashes"
        }
    }
}

public enum SourceKind: String, CaseIterable, Hashable, Codable, Sendable {
    case appStoreConnect
    case googlePlay
    case revenueCat
    case adMob
    case firebaseAnalytics
    case appleSearchAds
    case googleAds
    case crashlytics

    public var displayName: String {
        switch self {
        case .appStoreConnect: "App Store Connect"
        case .googlePlay: "Google Play"
        case .revenueCat: "RevenueCat"
        case .adMob: "AdMob"
        case .firebaseAnalytics: "Firebase Analytics"
        case .appleSearchAds: "Apple Search Ads"
        case .googleAds: "Google Ads"
        case .crashlytics: "Firebase Crashlytics"
        }
    }

    public var group: SourceGroup {
        switch self {
        case .appStoreConnect, .googlePlay: .stores
        case .revenueCat, .adMob, .appleSearchAds, .googleAds: .revenueAndAds
        case .firebaseAnalytics, .crashlytics: .analyticsAndCrashes
        }
    }

    public var isInFirstRelease: Bool {
        switch self {
        case .appleSearchAds, .googleAds, .crashlytics: false
        default: true
        }
    }

    /// Why a source can never be connected in this version, when the reason is not just time; nil otherwise.
    public var unavailableReason: String? {
        switch self {
        case .crashlytics: "Crash data has no public API. It is not available in this version."
        case .adMob: "AdMob lets an app read reports only after you sign in with Google in the browser, which "
            + "this version cannot do yet. It is not available in this version."
        default: nil
        }
    }
}

public enum SyncState: Hashable, Sendable {
    case synced
    case cached
    case needsAction
    case notConnected

    public var label: String {
        switch self {
        case .synced: "Synced"
        case .cached: "Showing cached data"
        case .needsAction: "Needs action"
        case .notConnected: "Not connected"
        }
    }
}

public struct SourceStatus: Identifiable, Hashable, Sendable {
    public let kind: SourceKind
    public let state: SyncState
    public let account: String?
    public let lastSync: Date?
    public let detail: String?
    public let apps: [AppID]
    /// Apple's analytics reports over the source's apps (`AnalyticsState.combined`); nil for a source
    /// without them or before its first good sync.
    public let analytics: AnalyticsState?

    public var id: SourceKind {
        kind
    }

    public init(
        kind: SourceKind, state: SyncState, account: String?, lastSync: Date?, detail: String?, apps: [AppID],
        analytics: AnalyticsState? = nil
    ) {
        self.kind = kind
        self.state = state
        self.account = account
        self.lastSync = lastSync
        self.detail = detail
        self.apps = apps
        self.analytics = analytics
    }
}

public extension [SourceStatus] {
    /// The top bar's sync summary: the oldest sync among connected sources and one tooltip line each.
    func summary(now: Date) -> SyncSummary {
        let connected = filter { $0.state != .notConnected }
        guard !connected.isEmpty else {
            return SyncSummary(oldestSync: nil, anyCached: false, anyConnected: false,
                               tooltip: "No sources connected")
        }
        let tooltip = connected.map { source in
            guard let lastSync = source.lastSync else {
                return "\(source.kind.displayName): \(source.detail ?? "not synced yet")"
            }
            let state = source.state == .synced ? "synced" : source.state.label.lowercased()
            return "\(source.kind.displayName): \(state) · \(Format.age(of: lastSync, now: now))"
        }.joined(separator: "\n")
        return SyncSummary(
            oldestSync: connected.compactMap(\.lastSync).min(),
            anyCached: connected.contains { $0.state == .cached },
            anyConnected: true,
            tooltip: tooltip
        )
    }
}
