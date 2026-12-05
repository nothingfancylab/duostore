import DuostoreCore
import Foundation

/// A Google service-account key and the package names of the apps to read. Printing it never shows the key.
public struct GooglePlayCredentials: Codable, Equatable, Sendable {
    public static let maxPackages = 20
    static let defaultTokenURI = "https://oauth2.googleapis.com/token"

    public private(set) var clientEmail: String
    public private(set) var privateKeyPEM: String
    /// Where the signed assertion is exchanged for an access token: https on a googleapis.com host.
    public private(set) var tokenURI: URL
    public private(set) var packageNames: [String]

    private enum CodingKeys: String, CodingKey {
        case clientEmail, privateKeyPEM, tokenURI, packageNames
    }

    /// Checks every value: an email, an RSA key in a PKCS#8 block, an https token URI on googleapis.com, and
    /// 1 to 20 package names. A bad key or token URI throws `SourceError.invalidKey`; bad package names throw
    /// a `SourceFailure` that says what to fix.
    public init(clientEmail: String, privateKeyPEM: String, tokenURI: String?, packageNames: [String]) throws {
        let email = clientEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard email.contains("@"), email.utf8.count <= 320, !email.contains(where: \.isWhitespace),
              let uri = Self.tokenURI(tokenURI)
        else { throw SourceError.invalidKey }
        _ = try GooglePlayKey.pkcs1(fromPEM: privateKeyPEM)
        self.clientEmail = email
        self.privateKeyPEM = privateKeyPEM
        self.tokenURI = uri
        self.packageNames = try Self.checked(packageNames)
    }

    /// Reads a service-account key file (`type`, `client_email`, `private_key`, `token_uri`) and the
    /// package names as typed: separated by commas, spaces or new lines.
    public init(keyFile: String, packageNames: String) throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let file = try? decoder.decode(KeyFile.self, from: Data(keyFile.utf8)),
              file.type == nil || file.type == "service_account",
              let email = file.clientEmail, let key = file.privateKey
        else { throw SourceError.invalidKey }
        try self.init(
            clientEmail: email, privateKeyPEM: key, tokenURI: file.tokenUri,
            packageNames: Self.split(packageNames)
        )
    }

    /// Decoding goes through the validating initialiser, so a stored item that no longer passes throws.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            clientEmail: container.decode(String.self, forKey: .clientEmail),
            privateKeyPEM: container.decode(String.self, forKey: .privateKeyPEM),
            tokenURI: container.decode(URL.self, forKey: .tokenURI).absoluteString,
            packageNames: container.decode([String].self, forKey: .packageNames)
        )
    }

    /// The PKCS#1 bytes of the key.
    func pkcs1() throws -> Data {
        try GooglePlayKey.pkcs1(fromPEM: privateKeyPEM)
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

    /// The key file's `token_uri` when it is https on googleapis.com or a subdomain of it; the documented
    /// endpoint when the file has none. Any other place is refused, so the signed assertion goes nowhere else.
    static func tokenURI(_ text: String?) -> URL? {
        let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? defaultTokenURI
        guard let url = URL(string: text), url.scheme?.lowercased() == "https", url.user == nil,
              url.password == nil, url.port == nil, url.query == nil, url.fragment == nil,
              let host = url.host?.lowercased(), host == "googleapis.com" || host.hasSuffix(".googleapis.com")
        else { return nil }
        return url
    }

    /// `type`, `client_email`, `private_key` and `token_uri`, read with snake-case conversion.
    private struct KeyFile: Decodable {
        let type: String?
        let clientEmail: String?
        let privateKey: String?
        let tokenUri: String?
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
