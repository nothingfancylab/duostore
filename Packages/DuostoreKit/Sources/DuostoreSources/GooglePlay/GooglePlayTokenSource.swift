import Foundation

/// Exchanges an RS256-signed assertion for a Google access token (the service-account JWT bearer flow)
/// and reuses the token until 60 s before it expires. Neither the assertion nor the token is logged.
/// Google Play, its crash and ANR rates and Firebase Analytics use it, each with its own scope.
public actor GooglePlayTokenSource: CustomReflectable {
    /// Google Play's API, and read access to the developer's report bucket in Cloud Storage.
    static let scope = "https://www.googleapis.com/auth/androidpublisher "
        + "https://www.googleapis.com/auth/devstorage.read_only"
    static let grantType = "urn:ietf:params:oauth:grant-type:jwt-bearer"
    /// Google accepts an assertion that expires at most one hour after it was issued.
    private static let lifetime: TimeInterval = 3600
    private static let refreshMargin: TimeInterval = 60

    private let credentials: GoogleServiceAccount
    private let scope: String
    private let transport: any HTTPTransport
    private let now: @Sendable () -> Date
    private var cached: (token: String, expiry: Date)?

    public init(credentials: GooglePlayCredentials, transport: any HTTPTransport, now: @escaping @Sendable () -> Date) {
        self.init(account: credentials.serviceAccount, scope: Self.scope, transport: transport, now: now)
    }

    public init(
        account: GoogleServiceAccount, scope: String, transport: any HTTPTransport,
        now: @escaping @Sendable () -> Date
    ) {
        credentials = account
        self.scope = scope
        self.transport = transport
        self.now = now
    }

    public nonisolated var customMirror: Mirror {
        Mirror(self, children: ["state": "redacted"], displayStyle: .class)
    }

    public func token() async throws -> String {
        let current = now()
        if let cached, current <= cached.expiry.addingTimeInterval(-Self.refreshMargin) {
            return cached.token
        }
        let assertion = try sign(issuedAt: current)
        var request = URLRequest(url: credentials.tokenURI)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = Data("grant_type=\(Self.formEncoded(Self.grantType))&assertion=\(assertion)".utf8)
        let (data, response) = try await transport.send(request)
        switch response.statusCode {
        case 200 ..< 300:
            break
        // `invalid_grant` and `invalid_client` (a deleted key, a wrong account) come back as 400 or 401.
        case 400, 401:
            throw SourceError.unauthorized
        case 403:
            throw SourceError.forbidden
        case 429:
            throw SourceError.rateLimited(retryAfter: ASCClient.retryAfter(response))
        default:
            throw SourceError.http(status: response.statusCode, code: nil)
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let body = try? decoder.decode(TokenResponse.self, from: data),
              !body.accessToken.isEmpty, body.expiresIn > 0
        else { throw SourceError.badResponse }
        let expiry = current.addingTimeInterval(min(TimeInterval(body.expiresIn), Self.lifetime))
        cached = (body.accessToken, expiry)
        return body.accessToken
    }

    private func sign(issuedAt: Date) throws -> String {
        let issued = Int(issuedAt.timeIntervalSince1970)
        let header = try Self.encode(Header(alg: "RS256", typ: "JWT"))
        let claims = try Self.encode(Claims(
            iss: credentials.clientEmail, scope: scope, aud: credentials.tokenURI.absoluteString,
            iat: issued, exp: issued + Int(Self.lifetime)
        ))
        let signingInput = "\(header).\(claims)"
        let signature = try GooglePlayKey.sign(Data(signingInput.utf8), pkcs1: credentials.pkcs1())
        return "\(signingInput).\(Self.base64URL(signature))"
    }

    private struct Header: Encodable {
        let alg: String
        let typ: String
    }

    private struct Claims: Encodable {
        let iss: String
        let scope: String
        let aud: String
        let iat: Int
        let exp: Int
    }

    /// `access_token` and `expires_in`, read with snake-case conversion.
    private struct TokenResponse: Decodable {
        let accessToken: String
        let expiresIn: Int
    }

    private static func encode(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try base64URL(encoder.encode(value))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Percent-encodes everything but unreserved characters.
    static func formEncoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    static let unreserved =
        CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
}
