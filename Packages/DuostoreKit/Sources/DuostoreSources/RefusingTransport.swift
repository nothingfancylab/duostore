import Foundation

/// A transport for runs that must never touch the network: every request fails as offline.
public struct RefusingTransport: HTTPTransport {
    public init() {}

    public func send(_: URLRequest) async throws -> (Data, HTTPURLResponse) {
        throw SourceError.offline
    }
}
