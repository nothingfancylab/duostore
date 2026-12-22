import DuostoreCore
import Foundation

/// A Google service-account key, the package names of the apps to read and, optionally, the bucket of the
/// account's reports. Printing it never shows the key.
public struct GooglePlayCredentials: Codable, Equatable, Sendable {
    public static let maxPackages = 20

    public private(set) var clientEmail: String
    public private(set) var privateKeyPEM: String
    /// Where the signed assertion is exchanged for an access token: https on a googleapis.com host.
    public private(set) var tokenURI: URL
    public private(set) var packageNames: [String]
    /// The Cloud Storage bucket of the developer account's reports; without it only reviews and crash and
    /// ANR rates are read.
    public private(set) var reportsBucket: String?

    private enum CodingKeys: String, CodingKey {
        case clientEmail, privateKeyPEM, tokenURI, packageNames, reportsBucket
    }

    /// Checks every value: an email, an RSA key in a PKCS#8 block, an https token URI on googleapis.com,
    /// 1 to 20 package names and, when there is one, the reports bucket. A bad key or token URI throws
    /// `SourceError.invalidKey`; bad package names or a bad bucket throw a `SourceFailure` that says what to fix.
    public init(
        clientEmail: String, privateKeyPEM: String, tokenURI: String?, packageNames: [String],
        reportsBucket: String? = nil
    ) throws {
        try self.init(
            account: GoogleServiceAccount(clientEmail: clientEmail, privateKeyPEM: privateKeyPEM, tokenURI: tokenURI),
            packageNames: packageNames, reportsBucket: reportsBucket
        )
    }

    /// Reads a service-account key file (`type`, `client_email`, `private_key`, `token_uri`), the package names
    /// as typed (separated by commas, spaces or new lines) and the reports address as copied, or empty.
    public init(keyFile: String, packageNames: String, reportsAddress: String = "") throws {
        try self.init(
            account: GoogleServiceAccount(keyFile: keyFile), packageNames: Self.split(packageNames),
            reportsBucket: Self.bucket(fromAddress: reportsAddress)
        )
    }

    private init(account: GoogleServiceAccount, packageNames: [String], reportsBucket: String?) throws {
        clientEmail = account.clientEmail
        privateKeyPEM = account.privateKeyPEM
        tokenURI = account.tokenURI
        self.packageNames = try Self.checked(packageNames)
        // Checked as a copied address is, so a stored value cannot reach a request path unchecked.
        self.reportsBucket = try reportsBucket.flatMap { try Self.bucket(fromAddress: $0) }
    }

    /// Decoding goes through the validating initialiser, so a stored item that no longer passes throws.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            clientEmail: container.decode(String.self, forKey: .clientEmail),
            privateKeyPEM: container.decode(String.self, forKey: .privateKeyPEM),
            tokenURI: container.decode(URL.self, forKey: .tokenURI).absoluteString,
            packageNames: container.decode([String].self, forKey: .packageNames),
            reportsBucket: container.decodeIfPresent(String.self, forKey: .reportsBucket)
        )
    }

    /// The service account, for signing in. The values were checked when this was made.
    var serviceAccount: GoogleServiceAccount {
        GoogleServiceAccount(checkedEmail: clientEmail, key: privateKeyPEM, tokenURI: tokenURI)
    }

    // MARK: - Checks

    public static let noPackages = SourceFailure("Enter the package name of at least one app.")
    public static let tooManyPackages = SourceFailure("Enter at most \(maxPackages) package names.")

    static func notAPackage(_ name: String) -> SourceFailure {
        SourceFailure("“\(name.prefix(80))” is not a package name. A package name looks like com.example.app.")
    }

    static func split(_ text: String) -> [String] {
        text.split { $0 == "," || $0.isWhitespace }.map(String.init)
    }

    /// Each name once, in the order typed.
    private static func checked(_ names: [String]) throws -> [String] {
        var unique: [String] = []
        for name in names where !unique.contains(name) {
            guard isPackageName(name) else { throw notAPackage(name) }
            unique.append(name)
        }
        guard !unique.isEmpty else { throw noPackages }
        guard unique.count <= maxPackages else { throw tooManyPackages }
        return unique
    }

    /// An Android application id: two or more parts separated by dots, each an ASCII letter followed by
    /// letters, digits or underscores. Nothing else can reach a request path.
    static func isPackageName(_ name: String) -> Bool {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard name.utf8.count <= 255, parts.count >= 2 else { return false }
        return parts.allSatisfy { part in
            guard let first = part.utf8.first, isLetter(first) else { return false }
            return part.utf8.allSatisfy { isLetter($0) || (0x30 ... 0x39).contains($0) || $0 == 0x5F }
        }
    }

    private static func isLetter(_ byte: UInt8) -> Bool {
        (0x41 ... 0x5A).contains(byte) || (0x61 ... 0x7A).contains(byte)
    }
}

extension GooglePlayCredentials: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "GooglePlayCredentials(clientEmail: \(clientEmail), redacted)"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: ["clientEmail": clientEmail, "privateKeyPEM": "redacted"], displayStyle: .struct)
    }
}
