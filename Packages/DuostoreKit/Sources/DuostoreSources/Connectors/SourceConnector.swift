import DuostoreCore
import Foundation

/// One source the app can connect. App Store Connect implements it; Google Play comes next.
public protocol SourceConnector: Sendable {
    static var descriptor: SourceDescriptor { get }
    /// Validates the form values without a request; returns what the Keychain item holds.
    /// Throws `SourceError.invalidKey`.
    static func secret(from fields: [String: String]) throws -> Data
    /// Throws `SourceError.invalidKey` when `secret` is not what `secret(from:)` returns.
    init(secret: Data, transport: any HTTPTransport, now: @escaping @Sendable () -> Date) throws
    /// Shown on the Sources row, e.g. "API key · ABCDE12345". Never secret.
    var account: String { get }
    /// One light read that proves the credentials.
    func test() async throws
    /// Everything the source gives, built in full before it is returned. `progress` gets 0...1.
    func fetch(progress: @escaping @Sendable (Double) -> Void) async throws -> SourceSnapshot
}

/// What one sync of one source brought. It replaces the previous snapshot as a whole.
public struct SourceSnapshot: Equatable, Sendable {
    public var apps: [AppSummary]
    /// The version before the current one, for apps that have one.
    public var previousVersions: [AppID: String]
    public var reviews: [Review]

    public init(apps: [AppSummary] = [], previousVersions: [AppID: String] = [:], reviews: [Review] = []) {
        self.apps = apps
        self.previousVersions = previousVersions
        self.reviews = reviews
    }
}
