import CryptoKit
import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

struct ASCCredentialsTests {
    private let issuer = "00000000-0000-0000-0000-000000000000"
    private let keyID = "DEMOKEY01"

    private func make(_ text: String) throws -> ASCCredentials {
        try ASCCredentials(issuerID: issuer, keyID: keyID, privateKeyPEM: text)
    }

    private var pem: String {
        P256.Signing.PrivateKey().pemRepresentation
    }

    @Test func parsesCanonicalText() throws {
        let text = pem
        #expect(try make(text).privateKeyPEM.contains("BEGIN PRIVATE KEY"))
    }

    @Test func parsesWindowsLineEndings() throws {
        let text = pem.replacingOccurrences(of: "\n", with: "\r\n")
        let credentials = try make(text)
        #expect(!credentials.privateKeyPEM.contains("\r"))
    }

    @Test func parsesSurroundingWhitespaceAndMissingFinalNewline() throws {
        let text = "  \n\t" + pem.trimmingCharacters(in: .whitespacesAndNewlines) + "  \n\n"
        _ = try make(text)
    }

    @Test func trimsIdentifiers() throws {
        let credentials = try ASCCredentials(issuerID: " \(issuer)\n", keyID: " \(keyID) ", privateKeyPEM: pem)
        #expect(credentials.issuerID == issuer)
        #expect(credentials.keyID == keyID)
    }

    @Test func plainTextIsRefused() {
        #expect(throws: SourceError.invalidKey) { try make("not a key") }
    }

    @Test func emptyTextIsRefused() {
        #expect(throws: SourceError.invalidKey) { try make("   \n") }
    }

    @Test func rsaLookingBlockIsRefused() {
        let body = Data((0 ..< 300).map { _ in UInt8.random(in: 0 ... 255) })
            .base64EncodedString(options: [.lineLength64Characters])
        let dashes = String(repeating: "-", count: 5)
        let text = "\(dashes)BEGIN RSA PRIVATE KEY\(dashes)\n\(body)\n\(dashes)END RSA PRIVATE KEY\(dashes)\n"
        #expect(throws: SourceError.invalidKey) { try make(text) }
    }

    @Test func descriptionsDoNotContainTheKey() throws {
        let text = pem
        let credentials = try make(text)
        let lines = text.split(separator: "\n").dropFirst().dropLast().map(String.init)
        #expect(!lines.isEmpty)
        for printed in [String(describing: credentials), String(reflecting: credentials), "\(credentials)"] {
            for line in lines {
                #expect(!printed.contains(line))
            }
            #expect(!printed.contains("PRIVATE KEY"))
            #expect(printed.contains(keyID))
        }
    }

    @Test func codableRoundTrips() throws {
        let credentials = try make(pem)
        let data = try JSONEncoder().encode(credentials)
        #expect(try JSONDecoder().decode(ASCCredentials.self, from: data) == credentials)
    }

    @Test func accountNameIsStable() {
        #expect(ASCCredentials.account == "appStoreConnect")
    }

    @Test func reflectionDoesNotLeakTheKey() throws {
        let text = pem
        let lines = text.split(separator: "\n").dropFirst().dropLast().map(String.init)
        #expect(!lines.isEmpty)
        var output = ""
        try dump(make(text), to: &output)
        for line in lines {
            #expect(!output.contains(line))
        }
        #expect(!output.contains("PRIVATE KEY"))
        #expect(output.contains(keyID))
    }

    @Test func decodingValidatesTheKey() throws {
        let json = #"{"issuerID":"\#(issuer)","keyID":"\#(keyID)","privateKeyPEM":"nope"}"#
        #expect(throws: SourceError.invalidKey) {
            try JSONDecoder().decode(ASCCredentials.self, from: Data(json.utf8))
        }
    }

    @Test func decodingNormalisesLineEndings() throws {
        let crlf = pem.replacingOccurrences(of: "\n", with: "\r\n")
        let payload = ["issuerID": issuer, "keyID": keyID, "privateKeyPEM": crlf]
        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(ASCCredentials.self, from: data)
        #expect(!decoded.privateKeyPEM.contains("\r"))
    }

    // MARK: vendor number

    @Test func anItemSavedBeforeTheVendorNumberDecodesWithoutOne() throws {
        let payload = ["issuerID": issuer, "keyID": keyID, "privateKeyPEM": pem]
        let decoded = try JSONDecoder().decode(ASCCredentials.self, from: JSONEncoder().encode(payload))
        #expect(decoded.vendorNumber == nil)
        #expect(decoded.keyID == keyID)
    }

    @Test func theVendorNumberIsTrimmedStoredAndRoundTrips() throws {
        let credentials = try ASCCredentials(issuerID: issuer, keyID: keyID, privateKeyPEM: pem,
                                             vendorNumber: " 80000001\n")
        #expect(credentials.vendorNumber == "80000001")
        let data = try JSONEncoder().encode(credentials)
        #expect(try JSONDecoder().decode(ASCCredentials.self, from: data).vendorNumber == "80000001")
        let blank = try ASCCredentials(issuerID: issuer, keyID: keyID, privateKeyPEM: pem, vendorNumber: "  ")
        #expect(blank.vendorNumber == nil)
    }

    @Test(arguments: ["8000-0001", "80000001a", "8000 0001", "８０００", "1234567890123456789012"])
    func aVendorNumberThatIsNotDigitsIsRefusedWithItsSentence(vendor: String) {
        #expect(throws: ASCCredentials.invalidVendorNumber) {
            try ASCCredentials(issuerID: issuer, keyID: keyID, privateKeyPEM: pem, vendorNumber: vendor)
        }
        #expect(ASCCredentials.invalidVendorNumber.message == "The vendor number has digits only.")
        #expect(SourceSentence
            .sentence(for: ASCCredentials.invalidVendorNumber) == "The vendor number has digits only.")
    }

    @Test func theConnectFormRefusesABadVendorNumberBeforeAnyRequest() async throws {
        let secrets = InMemorySecretStore()
        let transport = ScriptedTransport()
        let sync = SourceSync(secrets: secrets, transport: transport, now: { Date(timeIntervalSince1970: 0) })
        var fields = SyncTestSupport.fields()
        fields["vendorNumber"] = "VN-12"
        await #expect(throws: SourceFailure("The vendor number has digits only.")) {
            try await sync.connect(.appStoreConnect, fields: fields)
        }
        #expect(transport.requests.isEmpty)
        #expect(try secrets.read(account: SyncTestSupport.account) == nil)
    }
}
