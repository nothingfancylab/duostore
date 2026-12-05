import DuostoreCore
import Foundation

/// An OAuth client of the "Desktop app" type, the refresh token of the person's Google sign-in and, when the
/// sign-in can read more than one AdMob account, the publisher id to show. Printing it shows only the client
/// id and the publisher id.
public struct AdMobCredentials: Codable, Equatable, Sendable {
    public private(set) var clientID: String
    public private(set) var clientSecret: String
    /// Nil until the browser sign-in brought one.
    public private(set) var refreshToken: String?
    /// "pub-…"; nil to use the sign-in's only account.
    public private(set) var publisherID: String?

    private enum CodingKeys: String, CodingKey {
        case clientID, clientSecret, refreshToken, publisherID
    }

    /// A bad client id or publisher id throws a `SourceFailure` that says what to fix; a bad client secret or
    /// refresh token throws `SourceError.invalidKey`.
    public init(clientID: String, clientSecret: String, refreshToken: String? = nil, publisherID: String?) throws {
        self.clientID = try Self.checkedClientID(clientID)
        let secret = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isToken(secret, max: 256) else { throw SourceError.invalidKey }
        self.clientSecret = secret
        if let refreshToken {
            guard Self.isToken(refreshToken, max: 4096) else { throw SourceError.invalidKey }
        }
        self.refreshToken = refreshToken
        self.publisherID = try Self.checkedPublisher(publisherID)
    }

    /// Decoding goes through the validating initialiser, so a stored item that no longer passes throws.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            clientID: container.decode(String.self, forKey: .clientID),
            clientSecret: container.decode(String.self, forKey: .clientSecret),
            refreshToken: container.decodeIfPresent(String.self, forKey: .refreshToken),
            publisherID: container.decodeIfPresent(String.self, forKey: .publisherID)
        )
    }

    /// The same client and publisher id with the refresh token of a new sign-in.
    func signedIn(_ token: String) throws -> AdMobCredentials {
        try AdMobCredentials(clientID: clientID, clientSecret: clientSecret, refreshToken: token,
                             publisherID: publisherID)
    }

    // MARK: - Checks

    static let clientSuffix = ".apps.googleusercontent.com"

    public static let noClientID = SourceFailure(
        "Enter the Client ID of your OAuth client. It ends in .apps.googleusercontent.com."
    )

    static func notClientID(_ text: String) -> SourceFailure {
        SourceFailure("“\(text.prefix(40))” is not an OAuth client ID. Copy the Client ID of your Desktop app "
            + "client on the Clients page in Google Cloud; it ends in .apps.googleusercontent.com.")
    }

    static func notPublisherID(_ text: String) -> SourceFailure {
        SourceFailure("“\(text.prefix(40))” is not a publisher ID. A publisher ID starts with pub- and is in AdMob "
            + "› Settings › Account, such as pub-1234567890123456.")
    }

    /// "pub-" and digits only, so nothing else can reach a request path.
    static func isPublisherID(_ text: String) -> Bool {
        guard text.hasPrefix("pub-") else { return false }
        let digits = text.utf8.dropFirst(4)
        return (1 ... 24).contains(digits.count) && digits.allSatisfy { (0x30 ... 0x39).contains($0) }
    }

    /// Printable ASCII without spaces, as Google's client secrets and tokens are.
    private static func isToken(_ text: String, max: Int) -> Bool {
        (1 ... max).contains(text.utf8.count) && text.utf8.allSatisfy { (0x21 ... 0x7E).contains($0) }
    }

    private static func checkedClientID(_ text: String) throws -> String {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw noClientID }
        let allowed = value.utf8.allSatisfy { byte in
            (0x30 ... 0x39).contains(byte) || (0x41 ... 0x5A).contains(byte) || (0x61 ... 0x7A).contains(byte)
                || byte == 0x2D || byte == 0x2E || byte == 0x5F
        }
        guard allowed, value.utf8.count <= 256, value.hasSuffix(clientSuffix), value.count > clientSuffix.count
        else { throw notClientID(value) }
        return value
    }

    /// Empty is none; "accounts/pub-…" is taken as "pub-…", since the API names accounts that way.
    private static func checkedPublisher(_ text: String?) throws -> String? {
        var value = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if value.hasPrefix("accounts/") {
            value = String(value.dropFirst("accounts/".count))
        }
        guard isPublisherID(value) else { throw notPublisherID(value) }
        return value
    }
}

extension AdMobCredentials: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "AdMobCredentials(clientID: \(clientID), publisherID: \(publisherID ?? "none"), redacted)"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(
            self,
            children: [
                "clientID": clientID, "publisherID": publisherID ?? "none", "clientSecret": "redacted",
                "refreshToken": "redacted"
            ],
            displayStyle: .struct
        )
    }
}
