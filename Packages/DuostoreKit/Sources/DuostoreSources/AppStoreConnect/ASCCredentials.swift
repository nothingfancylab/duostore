import CryptoKit
import DuostoreCore
import Foundation

/// An App Store Connect API key. Printing it never shows the key.
public struct ASCCredentials: Codable, Equatable, Sendable {
    public static let account = "appStoreConnect"

    public private(set) var issuerID: String
    public private(set) var keyID: String
    public private(set) var privateKeyPEM: String
    /// The account's vendor number, for sales reports. Optional: without it there are no downloads.
    public private(set) var vendorNumber: String?

    private enum CodingKeys: String, CodingKey {
        case issuerID, keyID, privateKeyPEM, vendorNumber
    }

    /// Trims the values, normalises line endings and checks the text is a P-256 private key.
    /// An empty vendor number is stored as none; one that is not all digits throws `invalidVendorNumber`.
    public init(issuerID: String, keyID: String, privateKeyPEM: String, vendorNumber: String? = nil) throws {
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
        let vendor = vendorNumber?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard vendor.isEmpty || Self.isVendorNumber(vendor) else { throw Self.invalidVendorNumber }
        self.vendorNumber = vendor.isEmpty ? nil : vendor
    }

    public static let invalidVendorNumber = SourceFailure("The vendor number has digits only.")

    /// ASCII digits only, so the value cannot change the request it goes into.
    static func isVendorNumber(_ text: String) -> Bool {
        !text.isEmpty && text.utf8.count <= 20 && text.utf8.allSatisfy { (0x30 ... 0x39).contains($0) }
    }

    /// Decoding goes through the validating initialiser, so stored text that is not a valid key throws.
    /// An item saved before the vendor number existed has no such key and decodes without one.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            issuerID: container.decode(String.self, forKey: .issuerID),
            keyID: container.decode(String.self, forKey: .keyID),
            privateKeyPEM: container.decode(String.self, forKey: .privateKeyPEM),
            vendorNumber: container.decodeIfPresent(String.self, forKey: .vendorNumber)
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
