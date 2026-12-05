import CryptoKit
@testable import DuostoreSources
import Foundation
import Testing

private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    init(_ start: Date) {
        current = start
    }

    func now() -> Date {
        lock.withLock { current }
    }

    func advance(_ seconds: TimeInterval) {
        lock.withLock { current = current.addingTimeInterval(seconds) }
    }
}

private struct Fixture {
    let signer: ASCTokenSigner
    let clock: Clock
    let publicKey: P256.Signing.PublicKey
}

struct ASCTokenSignerTests {
    private let issuer = "00000000-0000-0000-0000-000000000000"
    private let keyID = "DEMOKEY01"
    private let start = Date(timeIntervalSince1970: 1_800_000_000.7)

    private func decode(_ part: Substring) throws -> Data {
        var text = part.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while text.count % 4 != 0 {
            text += "="
        }
        return try #require(Data(base64Encoded: text))
    }

    private func object(_ part: Substring) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: decode(part)) as? [String: Any])
    }

    private func fixture() throws -> Fixture {
        let key = P256.Signing.PrivateKey()
        let credentials = try ASCCredentials(issuerID: issuer, keyID: keyID, privateKeyPEM: key.pemRepresentation)
        let clock = Clock(start)
        return Fixture(
            signer: ASCTokenSigner(credentials: credentials, now: { clock.now() }),
            clock: clock,
            publicKey: key.publicKey
        )
    }

    @Test func tokenHasThreeBase64URLParts() async throws {
        let signer = try fixture().signer
        let token = try await signer.token()
        let parts = token.split(separator: ".")
        #expect(parts.count == 3)
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        #expect(parts.allSatisfy { $0.unicodeScalars.allSatisfy(allowed.contains) })
    }

    @Test func headerAndPayloadCarryTheDocumentedClaims() async throws {
        let signer = try fixture().signer
        let parts = try await signer.token().split(separator: ".")
        let header = try object(parts[0])
        #expect(header["alg"] as? String == "ES256")
        #expect(header["kid"] as? String == keyID)
        #expect(header["typ"] as? String == "JWT")
        let payload = try object(parts[1])
        #expect(payload["iss"] as? String == issuer)
        #expect(payload["aud"] as? String == "appstoreconnect-v1")
        let iat = try #require(payload["iat"] as? Double)
        let exp = try #require(payload["exp"] as? Double)
        #expect(exp - iat == 600)
        #expect(iat == 1_800_000_000)
        let text = try #require(String(bytes: decode(parts[1]), encoding: .utf8))
        #expect(!text.contains("."))
    }

    @Test func signatureIsRawRSAndVerifies() async throws {
        let fixture = try fixture()
        let signer = fixture.signer
        let publicKey = fixture.publicKey
        let token = try await signer.token()
        let parts = token.split(separator: ".")
        let signature = try decode(parts[2])
        #expect(signature.count == 64)
        let signed = Data("\(parts[0]).\(parts[1])".utf8)
        let ecdsa = try P256.Signing.ECDSASignature(rawRepresentation: signature)
        #expect(publicKey.isValidSignature(ecdsa, for: signed))
    }

    @Test func tokenIsReusedWithinNineMinutes() async throws {
        let fixture = try fixture()
        let signer = fixture.signer
        let clock = fixture.clock
        let first = try await signer.token()
        clock.advance(9 * 60)
        #expect(try await signer.token() == first)
    }

    @Test func tokenIsRefreshedInTheLastMinute() async throws {
        let fixture = try fixture()
        let signer = fixture.signer
        let clock = fixture.clock
        let first = try await signer.token()
        clock.advance(9 * 60 + 30)
        let second = try await signer.token()
        #expect(second != first)
        let payload = try object(second.split(separator: ".")[1])
        #expect(payload["iat"] as? Double == 1_800_000_570)
    }

    @Test func reflectionDoesNotLeakTheTokenOrKey() async throws {
        let signer = try fixture().signer
        let token = try await signer.token()
        var output = ""
        dump(signer, to: &output)
        #expect(!output.contains(token))
        #expect(!output.contains("PRIVATE KEY"))
        #expect(!output.contains(String(token.split(separator: ".")[2])))
    }
}
