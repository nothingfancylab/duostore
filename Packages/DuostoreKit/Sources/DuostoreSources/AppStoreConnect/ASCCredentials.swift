import CryptoKit
import Foundation

/// An App Store Connect API key. Printing it never shows the key.
public struct ASCCredentials: Codable, Equatable, Sendable {
    public static let account = "appStoreConnect"

    public private(set) var issuerID: String
    public private(set) var keyID: String
    public private(set) var privateKeyPEM: String

    private enum CodingKeys: String, CodingKey {
        case issuerID, keyID, privateKeyPEM
    }

    /// Trims the values, normalises line endings and checks the text is a P-256 private key.
    public init(issuerID: String, keyID: String, privateKeyPEM: String) throws {
        let normalised = privateKeyPEM
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
        guard (try? P256.Signing.PrivateKey(pemRepresentation: normalised)) != nil else {
            throw SourceError.invalidKey
        }
        self.issuerID = issuerID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.keyID = keyID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.privateKeyPEM = normalised
    }

    /// Decoding goes through the validating initialiser, so stored text that is not a valid key throws.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            issuerID: container.decode(String.self, forKey: .issuerID),
            keyID: container.decode(String.self, forKey: .keyID),
            privateKeyPEM: container.decode(String.self, forKey: .privateKeyPEM)
        )
    }

    /// The parsed key. Throws `SourceError.invalidKey` if the stored text no longer parses.
    func signingIdentity() throws -> P256.Signing.PrivateKey {
        do {
            return try .init(pemRepresentation: privateKeyPEM)
        } catch {
            throw SourceError.invalidKey
        }
    }
}

extension ASCCredentials: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "ASCCredentials(keyID: \(keyID), redacted)"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: ["keyID": keyID, "privateKeyPEM": "redacted"], displayStyle: .struct)
    }
}
