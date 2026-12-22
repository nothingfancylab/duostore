import DuostoreCore
import Foundation

/// One source the app can connect: App Store Connect, Google Play, RevenueCat, Firebase Analytics and AdMob
/// implement it.
public protocol SourceConnector: Sendable {
    static var descriptor: SourceDescriptor { get }
    /// A limit of what the source gives, added to its Sources row after a good sync. Nil when there is none.
    static var syncNote: String? { get }
    /// Validates the form values without a request; returns what the Keychain item holds.
    /// Throws `SourceError.invalidKey`, or a `SourceFailure` with the sentence for another bad value.
    static func secret(from fields: [String: String]) throws -> Data
    /// For a source that signs in in the browser (`descriptor.signIn`): runs the sign-in with what
    /// `secret(from:)` returned and returns the secret with what it brought. Without `browser` it throws a
    /// `SourceFailure`; cancelling the task stops it. Every other source returns `secret` as it is.
    static func signIn(_ secret: Data, browser: BrowserSignIn?, transport: any HTTPTransport) async throws -> Data
    /// The stored values of the descriptor's text fields that may be shown when editing, by field id. Never
    /// a key. Throws `SourceError.invalidKey` when `secret` is not what `secret(from:)` returns.
    static func currentValues(from secret: Data) throws -> [String: String]
    /// The stored secret with the editable fields replaced by `fields`, checked as `secret(from:)` checks
    /// them; the key and every other value stay. An editable field missing from `fields` is empty.
    static func secret(updating secret: Data, with fields: [String: String]) throws -> Data
    /// Notes about what a good sync could not bring and how to fix it, for the Sources row and MCP.
    static func notes(for snapshot: SourceSnapshot) -> [String]
    /// Throws `SourceError.invalidKey` when `secret` is not what `secret(from:)` returns.
    init(secret: Data, transport: any HTTPTransport, now: @escaping @Sendable () -> Date) throws
    /// Shown on the Sources row, e.g. "API key · ABCDE12345". Never secret.
    var account: String { get }
    /// One light read that proves the credentials.
    func test() async throws
    /// Everything the source gives, built in full before it is returned. `progress` gets 0...1.
    func fetch(progress: @escaping @Sendable (Double) -> Void) async throws -> SourceSnapshot
    /// Posts the reply to one review of this source, replacing a reply that is there. One request,
    /// never retried. A source that cannot reply throws `ReplyError.readOnly`.
    func reply(_ text: String, toReview id: String) async throws
    /// Creates an analytics report request for each of `apps` that has none; returns the apps it was created for.
    /// Writes to the
    /// account, so it runs only on the person's action, once, never retried. A source without analytics
    /// reports throws `SourceFailure`.
    func requestAnalytics(apps: [AppID]) async throws -> [AppID]
    /// The newest reviews kept per app across syncs, when the source gives only recent ones; nil when each
    /// sync's reviews replace the earlier ones as a whole.
    static var reviewsKeptPerApp: Int? { get }
    /// The report days this connection has read, for the stored snapshot; nil for a source that keeps none.
    /// Days older than `ConnectorCache.keptDayCount` are pruned first.
    func cache() async -> ConnectorCache?
    /// Starts from the report days an earlier launch read, so a sync asks only for the missing ones.
    func seed(_ cache: ConnectorCache) async
    /// Takes over what `previous` read when the connection is edited, as far as it still applies.
    func adopt(_ previous: any SourceConnector) async
}

public extension SourceConnector {
    static var syncNote: String? {
        nil
    }

    static func signIn(_ secret: Data, browser _: BrowserSignIn?, transport _: any HTTPTransport) async throws -> Data {
        secret
    }

    /// Nothing can be edited unless the connector says so.
    static func currentValues(from _: Data) throws -> [String: String] {
        [:]
    }

    static func secret(updating _: Data, with _: [String: String]) throws -> Data {
        throw SourceFailure("\(descriptor.kind.displayName) cannot be edited. Disconnect and connect again.")
    }

    static func notes(for _: SourceSnapshot) -> [String] {
        []
    }

    func reply(_: String, toReview _: String) async throws {
        throw ReplyError.readOnly
    }

    func requestAnalytics(apps _: [AppID]) async throws -> [AppID] {
        throw SourceFailure("\(Self.descriptor.kind.displayName) has no analytics reports to turn on.")
    }

    static var reviewsKeptPerApp: Int? {
        nil
    }

    func cache() async -> ConnectorCache? {
        nil
    }

    func seed(_: ConnectorCache) async {}

    func adopt(_: any SourceConnector) async {}
}

/// What one sync of one source brought. It replaces the previous snapshot as a whole.
public struct SourceSnapshot: Equatable, Codable, Sendable {
    public var apps: [AppSummary]
    /// The version before the current one, for apps that have one.
    public var previousVersions: [AppID: String]
    public var reviews: [Review]
    /// Units and proceeds from the store's sales reports, when `salesState` is `.loaded`.
    public var sales: [SalesEntry]
    public var salesState: SalesState
    /// Apple's analytics reports per app; empty for a source without them.
    public var analytics: [AppID: AppAnalytics]
    /// RevenueCat's overview metrics and daily charts for its project; nil for any other source. Optional, so a file
    /// stored
    /// before it existed still reads.
    public var subscriptions: RevenueCatMetrics?
    /// Firebase Analytics' users per stream; nil for any other source. Optional, so older files still read.
    public var firebase: FirebaseAnalyticsData?
    /// App Store bundle IDs by app, so an analytics stream can be matched to an app. Optional, so older files
    /// still read; nil for a source whose app ids are the bundle or package names already.
    public var bundleIDs: [AppID: String]?
    /// AdMob's apps and estimated earnings; nil for any other source. Optional, so older files still read.
    public var adMob: AdMobData?
    /// Google Play's earnings and estimated sales; nil for any other source and for Google Play without a
    /// reports address. Optional, so older files still read.
    public var googlePlaySales: GooglePlaySales?
    /// Google Play's installs, ratings and crash counts; nil for any other source and for Google Play without a
    /// reports address. Optional, so older files still read.
    public var playStats: PlayStats?
    /// Google Play's crash and ANR rates, with or without a reports address; nil for any other source. Optional, so
    /// older files still read.
    public var playVitals: PlayVitals?
    /// The newest day that is final even without a row, so a quiet day counts as read; nil for a source that
    /// cannot tell (Google Play, RevenueCat). Optional, so older files still read.
    public var settledThrough: Date?

    public init(
        apps: [AppSummary] = [], previousVersions: [AppID: String] = [:], reviews: [Review] = [],
        sales: [SalesEntry] = [], salesState: SalesState = .noVendorNumber, analytics: [AppID: AppAnalytics] = [:],
        subscriptions: RevenueCatMetrics? = nil, firebase: FirebaseAnalyticsData? = nil,
        bundleIDs: [AppID: String]? = nil, adMob: AdMobData? = nil, googlePlaySales: GooglePlaySales? = nil,
        playStats: PlayStats? = nil, playVitals: PlayVitals? = nil, settledThrough: Date? = nil
    ) {
        self.settledThrough = settledThrough
        self.adMob = adMob
        self.googlePlaySales = googlePlaySales
        self.playStats = playStats
        self.playVitals = playVitals
        self.firebase = firebase
        self.bundleIDs = bundleIDs
        self.apps = apps
        self.previousVersions = previousVersions
        self.reviews = reviews
        self.sales = sales
        self.salesState = salesState
        self.analytics = analytics
        self.subscriptions = subscriptions
    }
}
