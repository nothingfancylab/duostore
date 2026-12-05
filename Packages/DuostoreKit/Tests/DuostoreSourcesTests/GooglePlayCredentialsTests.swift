import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = GooglePlayFixtures

/// The key file and package names: checked before anything is stored, never printed.
struct GooglePlayCredentialsTests {
    @Test func aKeyFileAndPackageNamesAreRead() throws {
        let credentials = try GooglePlayCredentials(
            keyFile: Fixtures.keyFile(), packageNames: " com.example.app,com.example.other \n com.example.app "
        )
        #expect(credentials.clientEmail == Fixtures.email)
        #expect(credentials.tokenURI.absoluteString == Fixtures.tokenURI)
        #expect(credentials.packageNames == ["com.example.app", "com.example.other"])
        let decoded = try JSONDecoder().decode(GooglePlayCredentials.self, from: JSONEncoder().encode(credentials))
        #expect(decoded == credentials)
    }

    @Test func aKeyFileWithoutTokenURIUsesGooglesEndpoint() throws {
        let credentials = try GooglePlayCredentials(keyFile: Fixtures.keyFile(tokenURI: nil), packageNames: "a.b")
        #expect(credentials.tokenURI.absoluteString == "https://oauth2.googleapis.com/token")
    }

    @Test func printingNeverShowsTheKey() throws {
        let credentials = try GooglePlayCredentials(keyFile: Fixtures.keyFile(), packageNames: "com.example.app")
        let body = String(Fixtures.pem.split(separator: "\n")[1])
        let mirror = String(describing: Mirror(reflecting: credentials).children.map(\.value))
        for text in [String(describing: credentials), String(reflecting: credentials), "\(credentials)", mirror] {
            #expect(!text.contains(body))
            #expect(!text.contains("KEY-----"))
        }
    }

    @Test func aFileThatIsNotAServiceAccountKeyIsRefused() {
        let refused = [
            "", "{}", "not json", Fixtures.keyFile(kind: "authorized_user"), Fixtures.keyFile(email: ""),
            Fixtures.keyFile(email: "no at sign"), Fixtures.keyFile(pem: "not a key"),
            Fixtures.keyFile(tokenURI: "http://oauth2.googleapis.com/token"),
            Fixtures.keyFile(tokenURI: "https://oauth2.googleapis.com.example.net/token"),
            Fixtures.keyFile(tokenURI: "https://example.net/token"),
            Fixtures.keyFile(tokenURI: "https://evilgoogleapis.com/token"),
            Fixtures.keyFile(tokenURI: "https://user@oauth2.googleapis.com/token")
        ]
        for file in refused {
            #expect(throws: SourceError.invalidKey) {
                _ = try GooglePlayCredentials(keyFile: file, packageNames: "com.example.app")
            }
        }
    }

    @Test func packageNamesAreCheckedWithASentence() throws {
        let file = Fixtures.keyFile()
        #expect(throws: GooglePlayCredentials.noPackages) {
            _ = try GooglePlayCredentials(keyFile: file, packageNames: " , ")
        }
        let many = (1 ... 21).map { "com.example.app\($0)" }.joined(separator: " ")
        #expect(throws: GooglePlayCredentials.tooManyPackages) {
            _ = try GooglePlayCredentials(keyFile: file, packageNames: many)
        }
        let bad = ["example", "com..example", "com.1example", "com.example/../x", "com.exämple.app", ".com.app"]
        for bad in bad + ["com.example.app?x=1"] {
            #expect(throws: GooglePlayCredentials.notAPackage(bad)) {
                _ = try GooglePlayCredentials(keyFile: file, packageNames: "com.example.app \(bad)")
            }
        }
        let twenty = (1 ... 20).map { "com.example.app_\($0)" }.joined(separator: ",")
        #expect(try GooglePlayCredentials(keyFile: file, packageNames: twenty).packageNames.count == 20)
    }

    @Test func aStoredItemThatNoLongerPassesIsRefused() throws {
        let stored: [String: Any] = [
            "clientEmail": Fixtures.email, "privateKeyPEM": Fixtures.pem,
            "tokenURI": "https://example.net/token", "packageNames": ["com.example.app"]
        ]
        #expect(throws: SourceError.invalidKey) {
            _ = try JSONDecoder().decode(GooglePlayCredentials.self, from: Fixtures.data(stored))
        }
    }
}
