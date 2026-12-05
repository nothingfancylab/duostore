import Foundation

/// A client that signed in after the person allowed it, as stored: hashes of its current tokens, never a
/// token. `id` is the client id it registered with, so it can refresh and sign in again under it.
public struct StoredSignIn: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// The loopback addresses it registered; a later sign-in must use one of them.
    public var redirectURIs: [String]
    public var created: Date
    public var lastUsed: Date?
    public var refreshHash: String
    public var accessHash: String?
    public var accessExpiry: Date?

    public init(
        id: String, name: String, redirectURIs: [String], created: Date, lastUsed: Date? = nil,
        refreshHash: String, accessHash: String? = nil, accessExpiry: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.redirectURIs = redirectURIs
        self.created = created
        self.lastUsed = lastUsed
        self.refreshHash = refreshHash
        self.accessHash = accessHash
        self.accessExpiry = accessExpiry
    }

    /// The access token's hash when it is still valid at `date`.
    func validAccessHash(at date: Date) -> String? {
        guard let accessHash, let accessExpiry, date < accessExpiry else { return nil }
        return accessHash
    }
}

extension StoredSignIn: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "StoredSignIn(id: \(id), name: \(name))"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: ["id": id, "name": name], displayStyle: .struct)
    }
}
