import CryptoKit
import Foundation

/// Signs short-lived ES256 tokens for the App Store Connect API and reuses one until 60 s before it expires.
public actor ASCTokenSigner: CustomReflectable {
    private static let lifetime: TimeInterval = 600
    private static let refreshMargin: TimeInterval = 60

    private let credentials: ASCCredentials
    private let now: @Sendable () -> Date
    private var cached: (token: String, expiry: Date)?

    public init(credentials: ASCCredentials, now: @escaping @Sendable () -> Date = { Date() }) {
        self.credentials = credentials
        self.now = now
    }

    public nonisolated var customMirror: Mirror {
        Mirror(self, children: ["state": "redacted"], displayStyle: .class)
    }

    public func token() throws -> String {
        let current = now()
        if let cached, current <= cached.expiry.addingTimeInterval(-Self.refreshMargin) {
            return cached.token
        }
        let expiry = current.addingTimeInterval(Self.lifetime)
        let token = try sign(issuedAt: current, expiresAt: expiry)
        cached = (token, expiry)
        return token
    }

    private func sign(issuedAt: Date, expiresAt: Date) throws -> String {
        let signer = try credentials.signingIdentity()
        let header = try Self.encode(Header(alg: "ES256", typ: "JWT", kid: credentials.keyID))
        let payload = try Self.encode(Claims(
            iss: credentials.issuerID,
            iat: Int(issuedAt.timeIntervalSince1970),
            exp: Int(expiresAt.timeIntervalSince1970),
            aud: "appstoreconnect-v1"
        ))
        let signingInput = "\(header).\(payload)"
        let signature = try signer.signature(for: Data(signingInput.utf8))
        return "\(signingInput).\(Self.base64URL(signature.rawRepresentation))"
    }

    private struct Header: Encodable {
        let alg: String
        let typ: String
        let kid: String
    }

    private struct Claims: Encodable {
        let iss: String
        let iat: Int
        let exp: Int
        let aud: String
    }

    private static func encode(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try base64URL(encoder.encode(value))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
