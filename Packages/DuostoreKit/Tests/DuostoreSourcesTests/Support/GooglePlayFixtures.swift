@testable import DuostoreSources
import Foundation
import Security

/// Invented Google Play values. The RSA key is made in memory when the tests run and never written.
enum GooglePlayFixtures {
    static let email = "reader@example-project.iam.gserviceaccount.com"
    static let tokenURI = "https://oauth2.googleapis.com/token"
    static let tokenPath = "/token"
    static let accessToken = "demo-access-token"

    /// The key's PKCS#1 bytes. One key for the whole run: making a 2048-bit key takes a moment.
    static let pkcs1: Data = {
        let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048]
        // swiftlint:disable:next force_unwrapping
        let key = SecKeyCreateRandomKey(attributes as CFDictionary, nil)!
        // swiftlint:disable:next force_unwrapping
        return SecKeyCopyExternalRepresentation(key, nil)! as Data
    }()

    static var publicKey: SecKey {
        // swiftlint:disable:next force_try force_unwrapping
        SecKeyCopyPublicKey(try! GooglePlayKey.secKey(pkcs1))!
    }

    /// The key as the PKCS#8 PEM block a service-account key file holds.
    static var pem: String {
        pem(der: pkcs8(pkcs1))
    }

    static func pem(der: Data, label: String = "PRIVATE " + "KEY") -> String {
        let lines = der.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
        return "-----BEGIN \(label)-----\n\(lines)\n-----END \(label)-----\n"
    }

    /// `PrivateKeyInfo` around a PKCS#1 key, with the given algorithm OID.
    static func pkcs8(
        _ pkcs1: Data, oid: [UInt8] = [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01]
    ) -> Data {
        let algorithm = element(0x30, element(0x06, oid) + [0x05, 0x00])
        return Data(element(0x30, [0x02, 0x01, 0x00] + algorithm + element(0x04, [UInt8](pkcs1))))
    }

    static func element(_ tag: UInt8, _ value: [UInt8]) -> [UInt8] {
        let count = value.count
        let length: [UInt8] = switch count {
        case ..<0x80: [UInt8(count)]
        case ..<0x100: [0x81, UInt8(count)]
        default: [0x82, UInt8(count >> 8), UInt8(count & 0xFF)]
        }
        return [tag] + length + value
    }

    /// A service-account key file's text. Fields the app does not read are left out.
    static func keyFile(
        email: String = email, pem: String = pem, tokenURI: String? = tokenURI, kind: String = "service_account"
    ) -> String {
        var object: [String: String] = ["type": kind, "client_email": email, "private_key": pem]
        object["token_uri"] = tokenURI
        return String(bytes: data(object), encoding: .utf8) ?? ""
    }

    static func fields(packages: String = "com.example.app", keyFile: String = keyFile()) -> [String: String] {
        ["serviceAccountKey": keyFile, "packageNames": packages]
    }

    static func secret(packages: String = "com.example.app") throws -> Data {
        try GooglePlayConnector.secret(from: fields(packages: packages))
    }

    static func data(_ object: Any) -> Data {
        // swiftlint:disable:next force_try
        try! JSONSerialization.data(withJSONObject: object)
    }

    static func tokenBody(expiresIn: Int = 3599) -> Data {
        data(["access_token": accessToken, "expires_in": expiresIn, "token_type": "Bearer"])
    }

    static func reviewsPath(_ package: String) -> String {
        "/androidpublisher/v3/applications/\(package)/reviews"
    }

    struct Comment {
        var stars = 4
        var text = "Works well offline."
        var seconds: Any = "1796032800" // 2026-11-30T10:00:00Z
        var language: String? = "en"
        var version: String? = "2.1.0"
        var reply: String?
    }

    static func review(_ id: String, _ comment: Comment = Comment()) -> [String: Any] {
        let author = "Sample Reviewer"
        var user: [String: Any] = ["text": comment.text, "starRating": comment.stars,
                                   "lastModified": ["seconds": comment.seconds, "nanos": 0]]
        user["reviewerLanguage"] = comment.language
        user["appVersionName"] = comment.version
        var comments: [[String: Any]] = [["userComment": user]]
        if let reply = comment.reply {
            comments.append(["developerComment": ["text": reply, "lastModified": ["seconds": "1796036400"]]])
        }
        return ["reviewId": id, "authorName": author, "comments": comments]
    }

    static func page(_ reviews: [[String: Any]], next: String? = nil) -> Data {
        var object: [String: Any] = ["reviews": reviews]
        if let next {
            object["tokenPagination"] = ["nextPageToken": next]
        }
        return data(object)
    }

    /// One whole sync of `packages`: a token, one page of reviews each, then the token for the crash and ANR
    /// rates, with none for any app. To give an app rates, script them before this.
    static func scriptSync(_ transport: ScriptedTransport, _ packages: [String: [[String: Any]]]) {
        transport.enqueue(path: tokenPath, body: tokenBody())
        for (package, reviews) in packages {
            transport.enqueue(path: reviewsPath(package), body: page(reviews))
        }
        transport.enqueue(path: tokenPath, body: tokenBody())
        for package in packages.keys {
            PlayVitalsFixtures.scriptNoVitals(transport, package: package)
        }
    }
}
