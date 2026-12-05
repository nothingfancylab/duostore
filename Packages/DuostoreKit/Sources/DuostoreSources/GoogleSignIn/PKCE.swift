import CryptoKit
import DuostoreCore
import Foundation
import Security

/// Proof Key for Code Exchange (RFC 7636) with the S256 method: a random verifier kept on this Mac and its
/// SHA-256 challenge sent with the authorization request. Printing it never shows the verifier.
struct PKCE: Equatable, Sendable {
    /// 43 characters from 32 random octets, base64url without padding: only unreserved characters.
    let verifier: String
    let challenge: String

    /// From `octets`, as RFC 7636 appendix B builds its example.
    init(octets: Data) {
        verifier = GooglePlayTokenSource.base64URL(octets)
        challenge = GooglePlayTokenSource.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    /// A new verifier from the system's secure random generator.
    static func random() throws -> PKCE {
        try PKCE(octets: randomOctets(32))
    }

    /// The `state` of one sign-in: 16 random octets, base64url.
    static func state() throws -> String {
        try GooglePlayTokenSource.base64URL(randomOctets(16))
    }

    static let noRandom = SourceFailure("Duostore could not start the sign-in on this Mac. Try again.")

    private static func randomOctets(_ count: Int) throws -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        guard SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess else { throw noRandom }
        return Data(bytes)
    }
}

extension PKCE: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var description: String {
        "PKCE(redacted)"
    }

    var debugDescription: String {
        description
    }

    var customMirror: Mirror {
        Mirror(self, children: ["verifier": "redacted"], displayStyle: .struct)
    }
}

/// Google's OAuth 2.0 endpoints for an installed app.
enum GoogleAuthorization {
    // swiftlint:disable:next force_unwrapping
    static let endpoint = URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!
    // swiftlint:disable:next force_unwrapping
    static let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!

    /// The page the browser opens: the authorization code flow with PKCE (S256), a refresh token
    /// (`access_type=offline`) and the consent screen every time (`prompt=consent`), so connecting again
    /// always brings a new refresh token.
    static func url(clientID: String, redirectURI: String, scope: String, state: String, challenge: String) -> URL? {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        let items: [(String, String)] = [
            ("response_type", "code"), ("client_id", clientID), ("redirect_uri", redirectURI), ("scope", scope),
            ("state", state), ("code_challenge", challenge), ("code_challenge_method", "S256"),
            ("access_type", "offline"), ("prompt", "consent")
        ]
        components?.percentEncodedQueryItems = items.map {
            URLQueryItem(name: $0.0, value: GooglePlayTokenSource.formEncoded($0.1))
        }
        return components?.url
    }
}
