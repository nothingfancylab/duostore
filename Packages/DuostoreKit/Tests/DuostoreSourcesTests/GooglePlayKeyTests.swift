@testable import DuostoreSources
import Foundation
import Security
import Testing

private typealias Fixtures = GooglePlayFixtures

/// The service-account key: PKCS#8 PEM in, an RS256 signature out that the public key verifies.
struct GooglePlayKeyTests {
    @Test func aPKCS8KeySignsWhatItsPublicKeyVerifies() throws {
        let pkcs1 = try GooglePlayKey.pkcs1(fromPEM: Fixtures.pem)
        #expect(pkcs1 == Fixtures.pkcs1)
        let message = Data("header.payload".utf8)
        let signature = try GooglePlayKey.sign(message, pkcs1: pkcs1)
        #expect(signature.count == 256)
        let verified = SecKeyVerifySignature(
            Fixtures.publicKey, .rsaSignatureMessagePKCS1v15SHA256, message as CFData, signature as CFData, nil
        )
        #expect(verified)
    }

    @Test func windowsLineEndingsAndSurroundingTextAreAccepted() throws {
        let pem = Fixtures.pem.replacingOccurrences(of: "\n", with: "\r\n")
        #expect(try GooglePlayKey.pkcs1(fromPEM: "\n" + pem + "\n") == Fixtures.pkcs1)
    }

    @Test func anythingElseIsRefused() {
        let ecOID: [UInt8] = [0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01]
        let pkcs8 = Fixtures.pkcs8(Fixtures.pkcs1)
        let refused = [
            "", "not a key",
            Fixtures.pem(der: Fixtures.pkcs1), // PKCS#1 bytes in a PKCS#8 block
            Fixtures.pem(der: Fixtures.pkcs8(Fixtures.pkcs1, oid: ecOID)),
            Fixtures.pem(der: pkcs8.prefix(pkcs8.count - 10)), // cut short
            Fixtures.pem(der: pkcs8 + Data([0x00])), // trailing byte
            Fixtures.pem(der: Fixtures.pkcs8(Data([0x30, 0x03, 0x02, 0x01, 0x00]))), // not an RSA key
            Fixtures.pem(der: pkcs8, label: "PUBLIC KEY"),
            Fixtures.pem.replacingOccurrences(of: "M", with: "*")
        ]
        for pem in refused {
            #expect(throws: SourceError.invalidKey) { _ = try GooglePlayKey.pkcs1(fromPEM: pem) }
        }
    }

    @Test func derLengthsAreReadNotAssumed() throws {
        var reader = DERReader([0x04, 0x81, 0x02, 0xAA, 0xBB])
        #expect(try reader.read(tag: 0x04) == [0xAA, 0xBB])
        #expect(reader.isAtEnd)
        for bytes: [UInt8] in [[0x04, 0x05, 0x00], [0x04, 0x85, 0, 0, 0, 0, 1], [0x04], [0x02, 0x01, 0x00]] {
            var bad = DERReader(bytes)
            #expect(throws: SourceError.invalidKey) { _ = try bad.read(tag: 0x04) }
        }
    }
}
