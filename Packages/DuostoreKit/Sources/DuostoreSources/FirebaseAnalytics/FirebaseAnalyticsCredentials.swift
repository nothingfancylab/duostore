import DuostoreCore
import Foundation

/// A Google service-account key and the Google Analytics property to read. Printing it never shows the key.
public struct FirebaseAnalyticsCredentials: Codable, Equatable, Sendable {
    public private(set) var clientEmail: String
    public private(set) var privateKeyPEM: String
    public private(set) var tokenURI: URL
    /// The numeric Google Analytics property id, not the "G-" measurement id.
    public private(set) var propertyID: String

    private enum CodingKeys: String, CodingKey {
        case clientEmail, privateKeyPEM, tokenURI, propertyID
    }

    /// A bad key throws `SourceError.invalidKey`; a bad property id throws a `SourceFailure` that says what to fix.
    public init(account: GoogleServiceAccount, propertyID: String) throws {
        clientEmail = account.clientEmail
        privateKeyPEM = account.privateKeyPEM
        tokenURI = account.tokenURI
        self.propertyID = try Self.checkedProperty(propertyID)
    }

    /// Decoding goes through the validating initialisers, so a stored item that no longer passes throws.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            account: GoogleServiceAccount(
                clientEmail: container.decode(String.self, forKey: .clientEmail),
                privateKeyPEM: container.decode(String.self, forKey: .privateKeyPEM),
                tokenURI: container.decode(URL.self, forKey: .tokenURI).absoluteString
            ),
            propertyID: container.decode(String.self, forKey: .propertyID)
        )
    }

    var serviceAccount: GoogleServiceAccount {
        GoogleServiceAccount(checkedEmail: clientEmail, key: privateKeyPEM, tokenURI: tokenURI)
    }

    // MARK: - Checks

    public static let noProperty = SourceFailure(
        "Enter the Property ID. It is in Google Analytics › Admin › Property settings."
    )

    public static let measurementID = SourceFailure(
        "That is a measurement ID. Enter the Property ID instead: the number in Google Analytics › Admin › "
            + "Property settings, such as 123456789."
    )

    static func notAProperty(_ text: String) -> SourceFailure {
        SourceFailure("“\(text.prefix(40))” is not a Property ID. A Property ID is a number, such as 123456789.")
    }

    /// Digits only, so nothing else can reach a request path.
    static func isPropertyID(_ text: String) -> Bool {
        (1 ... 20).contains(text.utf8.count) && text.utf8.allSatisfy { (0x30 ... 0x39).contains($0) }
    }

    /// "properties/123" is taken as 123, since Google shows the id that way in some places.
    private static func checkedProperty(_ text: String) throws -> String {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasPrefix("properties/") {
            value = String(value.dropFirst("properties/".count))
        }
        guard !value.isEmpty else { throw noProperty }
        guard !value.uppercased().hasPrefix("G-") else { throw measurementID }
        guard isPropertyID(value) else { throw notAProperty(value) }
        return value
    }
}

extension FirebaseAnalyticsCredentials: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "FirebaseAnalyticsCredentials(clientEmail: \(clientEmail), propertyID: \(propertyID), redacted)"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(
            self, children: ["clientEmail": clientEmail, "propertyID": propertyID, "privateKeyPEM": "redacted"],
            displayStyle: .struct
        )
    }
}
