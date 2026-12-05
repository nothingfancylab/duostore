import Foundation

/// A Google service account from its JSON key file: the email, the RSA key and where tokens are asked for.
/// Google Play and Firebase Analytics both sign in with one. Printing it never shows the key.
public struct GoogleServiceAccount: Equatable, Sendable {
    static let defaultTokenURI = "https://oauth2.googleapis.com/token"

    public let clientEmail: String
    public let privateKeyPEM: String
    /// Where the signed assertion is exchanged for an access token: https on a googleapis.com host.
    public let tokenURI: URL

    /// Checks every value: an email, an RSA key in a PKCS#8 block and an https token URI on googleapis.com.
    /// Anything else throws `SourceError.invalidKey`.
    public init(clientEmail: String, privateKeyPEM: String, tokenURI: String?) throws {
        let email = clientEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard email.contains("@"), email.utf8.count <= 320, !email.contains(where: \.isWhitespace),
              let uri = Self.tokenURI(tokenURI)
        else { throw SourceError.invalidKey }
        _ = try GooglePlayKey.pkcs1(fromPEM: privateKeyPEM)
        self.clientEmail = email
        self.privateKeyPEM = privateKeyPEM
        self.tokenURI = uri
    }

    /// Values another validating initialiser already checked.
    init(checkedEmail: String, key: String, tokenURI: URL) {
        clientEmail = checkedEmail
        privateKeyPEM = key
        self.tokenURI = tokenURI
    }

    /// Reads a service-account key file (`type`, `client_email`, `private_key`, `token_uri`).
    public init(keyFile: String) throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let file = try? decoder.decode(KeyFile.self, from: Data(keyFile.utf8)),
              file.type == nil || file.type == "service_account",
              let email = file.clientEmail, let key = file.privateKey
        else { throw SourceError.invalidKey }
        try self.init(clientEmail: email, privateKeyPEM: key, tokenURI: file.tokenUri)
    }

    /// The PKCS#1 bytes of the key.
    func pkcs1() throws -> Data {
        try GooglePlayKey.pkcs1(fromPEM: privateKeyPEM)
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

extension GoogleServiceAccount: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "GoogleServiceAccount(clientEmail: \(clientEmail), redacted)"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: ["clientEmail": clientEmail, "privateKeyPEM": "redacted"], displayStyle: .struct)
    }
}
