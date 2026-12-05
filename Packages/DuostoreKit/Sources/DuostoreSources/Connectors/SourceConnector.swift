import DuostoreCore
import Foundation

/// One source the app can connect: App Store Connect and Google Play implement it.
public protocol SourceConnector: Sendable {
    static var descriptor: SourceDescriptor { get }
    /// A limit of what the source gives, added to its Sources row after a good sync. Nil when there is none.
    static var syncNote: String? { get }
    /// Validates the form values without a request; returns what the Keychain item holds.
    /// Throws `SourceError.invalidKey`, or a `SourceFailure` with the sentence for another bad value.
    static func secret(from fields: [String: String]) throws -> Data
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
}

public extension SourceConnector {
    static var syncNote: String? {
        nil
    }

    func reply(_: String, toReview _: String) async throws {
        throw ReplyError.readOnly
    }
}

/// What one sync of one source brought. It replaces the previous snapshot as a whole.
public struct SourceSnapshot: Equatable, Sendable {
    public var apps: [AppSummary]
    /// The version before the current one, for apps that have one.
    public var previousVersions: [AppID: String]
    public var reviews: [Review]
    /// Units and proceeds from the store's sales reports, when `salesState` is `.loaded`.
    public var sales: [SalesEntry]
    public var salesState: SalesState

    public init(
        apps: [AppSummary] = [], previousVersions: [AppID: String] = [:], reviews: [Review] = [],
        sales: [SalesEntry] = [], salesState: SalesState = .noVendorNumber
    ) {
        self.apps = apps
        self.previousVersions = previousVersions
        self.reviews = reviews
        self.sales = sales
        self.salesState = salesState
    }
}
