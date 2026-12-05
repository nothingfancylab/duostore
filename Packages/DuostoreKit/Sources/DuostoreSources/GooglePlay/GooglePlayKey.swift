import Foundation
import Security

/// The RSA private key of a Google service account. The key file holds it as a PKCS#8 PEM block; the
/// Security framework takes the PKCS#1 key inside it, so the PKCS#8 wrapping is read and dropped here.
/// The key is never printed.
enum GooglePlayKey {
    /// The PEM label, assembled so no source file holds a whole key header.
    private static let label = "PRIVATE KEY"
    /// `rsaEncryption`, 1.2.840.113549.1.1.1.
    private static let rsaOID: [UInt8] = [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01]

    /// The PKCS#1 bytes of the RSA key in a PKCS#8 PEM block, checked by building the key once.
    /// Throws `SourceError.invalidKey` for anything else.
    static func pkcs1(fromPEM pem: String) throws -> Data {
        let begin = "-----BEGIN \(label)-----"
        let end = "-----END \(label)-----"
        guard let start = pem.range(of: begin), let stop = pem.range(of: end, range: start.upperBound ..< pem.endIndex)
        else { throw SourceError.invalidKey }
        let body = pem[start.upperBound ..< stop.lowerBound].filter { !$0.isWhitespace }
        guard let der = Data(base64Encoded: String(body)) else { throw SourceError.invalidKey }
        let pkcs1 = try unwrapPKCS8(der)
        _ = try secKey(pkcs1)
        return pkcs1
    }

    /// RSASSA-PKCS1-v1_5 with SHA-256 (JWT `RS256`) over `message`.
    static func sign(_ message: Data, pkcs1: Data) throws -> Data {
        let key = try secKey(pkcs1)
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(
            key, .rsaSignatureMessagePKCS1v15SHA256, message as CFData, &error
        ) as Data? else {
            error?.release()
            throw SourceError.invalidKey
        }
        return signature
    }

    static func secKey(_ pkcs1: Data) throws -> SecKey {
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPrivate
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(pkcs1 as CFData, attributes as CFDictionary, &error) else {
            error?.release()
            throw SourceError.invalidKey
        }
        return key
    }

    /// `PrivateKeyInfo ::= SEQUENCE { INTEGER 0, SEQUENCE { OID rsaEncryption, ... }, OCTET STRING key, ... }`.
    static func unwrapPKCS8(_ der: Data) throws -> Data {
        var outer = DERReader([UInt8](der))
        var info = try DERReader(outer.read(tag: 0x30))
        guard outer.isAtEnd, try info.read(tag: 0x02) == [0x00] else { throw SourceError.invalidKey }
        var algorithm = try DERReader(info.read(tag: 0x30))
        guard try algorithm.read(tag: 0x06) == rsaOID else { throw SourceError.invalidKey }
        let key = try info.read(tag: 0x04)
        guard !key.isEmpty else { throw SourceError.invalidKey }
        return Data(key)
    }
}

/// Reads DER elements one after another. Lengths are read, never assumed; anything malformed throws
/// `SourceError.invalidKey`.
struct DERReader {
    private let bytes: [UInt8]
    private var index = 0

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    var isAtEnd: Bool {
        index == bytes.count
    }

    /// The value of the next element, which must have `tag`.
    mutating func read(tag: UInt8) throws -> [UInt8] {
        guard index < bytes.count, bytes[index] == tag else { throw SourceError.invalidKey }
        index += 1
        let length = try readLength()
        guard length <= bytes.count - index else { throw SourceError.invalidKey }
        defer { index += length }
        return Array(bytes[index ..< index + length])
    }

    private mutating func readLength() throws -> Int {
        guard index < bytes.count else { throw SourceError.invalidKey }
        let first = bytes[index]
        index += 1
        guard first & 0x80 != 0 else { return Int(first) }
        let count = Int(first & 0x7F)
        guard (1 ... 4).contains(count), count <= bytes.count - index else { throw SourceError.invalidKey }
        var length = 0
        for _ in 0 ..< count {
            length = length << 8 | Int(bytes[index])
            index += 1
        }
        return length
    }
}
