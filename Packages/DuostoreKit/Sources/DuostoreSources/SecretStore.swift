import Foundation

/// Storage for credentials. The app uses the Keychain; tests use `InMemorySecretStore`.
public protocol SecretStore: Sendable {
    func save(_ data: Data, account: String) throws
    /// Returns nil when nothing is stored for the account.
    func read(account: String) throws -> Data?
    /// Does not throw when nothing is stored for the account.
    func delete(account: String) throws
}

public final class InMemorySecretStore: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]

    public init() {}

    public func save(_ data: Data, account: String) throws {
        lock.withLock { values[account] = data }
    }

    public func read(account: String) throws -> Data? {
        lock.withLock { values[account] }
    }

    public func delete(account: String) throws {
        lock.withLock { values[account] = nil }
    }
}
