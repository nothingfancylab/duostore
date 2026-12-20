import CryptoKit
import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Support = SyncTestSupport
private typealias Fixtures = GooglePlayFixtures

/// The connectors' edit hooks: what the edit form may show, and the secret it saves.
struct ConnectorEditTests {
    /// A Keychain item as saved before the vendor number existed: no `vendorNumber` key at all.
    private static func oldASCSecret(_ pem: String) -> Data {
        ASCFixtures.data([
            "issuerID": "00000000-0000-0000-0000-000000000000", "keyID": "DEMOKEY01", "privateKeyPEM": pem
        ])
    }

    @Test func anOldAppStoreItemGainsTheVendorNumberAndKeepsItsKey() throws {
        let pem = P256.Signing.PrivateKey().pemRepresentation
        let old = Self.oldASCSecret(pem)
        let shown = try ASCConnector.currentValues(from: old)
        #expect(shown == ["issuerID": "00000000-0000-0000-0000-000000000000", "keyID": "DEMOKEY01"])

        let updated = try ASCConnector.secret(updating: old, with: ["vendorNumber": " 80000001 "])
        let credentials = try JSONDecoder().decode(ASCCredentials.self, from: updated)
        #expect(credentials.vendorNumber == "80000001")
        #expect(credentials.keyID == "DEMOKEY01")
        #expect(credentials.issuerID == "00000000-0000-0000-0000-000000000000")
        #expect(credentials.privateKeyPEM == pem.trimmingCharacters(in: .whitespacesAndNewlines) + "\n")
        #expect(try ASCConnector.currentValues(from: updated)["vendorNumber"] == "80000001")

        // An empty value removes it again.
        let cleared = try ASCConnector.secret(updating: updated, with: [:])
        #expect(try JSONDecoder().decode(ASCCredentials.self, from: cleared).vendorNumber == nil)
    }

    @Test func theAppStoreValuesNeverHoldTheKey() throws {
        let pem = P256.Signing.PrivateKey().pemRepresentation
        let values = try ASCConnector.currentValues(from: Self.oldASCSecret(pem))
        let body = String(pem.split(separator: "\n")[1])
        #expect(values.values.allSatisfy { !$0.contains(body) && !$0.contains("PRIVATE") })
    }

    @Test func aVendorNumberIsCheckedAsWhenConnecting() throws {
        let old = try Support.secret()
        #expect(throws: ASCCredentials.invalidVendorNumber) {
            _ = try ASCConnector.secret(updating: old, with: ["vendorNumber": "8000-0001"])
        }
        #expect(throws: SourceError.invalidKey) {
            _ = try ASCConnector.secret(updating: Data("not a secret".utf8), with: ["vendorNumber": "1"])
        }
    }

    @Test func googlePlayPackageNamesAreShownAndReplaced() throws {
        let old = try Fixtures.secret(packages: "com.example.app")
        #expect(try GooglePlayConnector.currentValues(from: old)["packageNames"] == "com.example.app")

        let updated = try GooglePlayConnector.secret(
            updating: old, with: ["packageNames": "com.example.app, com.example.other"]
        )
        let credentials = try JSONDecoder().decode(GooglePlayCredentials.self, from: updated)
        #expect(credentials.packageNames == ["com.example.app", "com.example.other"])
        #expect(credentials.clientEmail == Fixtures.email)
        #expect(try GooglePlayConnector.currentValues(from: updated)
            == ["packageNames": "com.example.app, com.example.other", "reportsAddress": ""])
    }

    @Test func googlePlayPackageNamesAreCheckedAsWhenConnecting() throws {
        let old = try Fixtures.secret()
        #expect(throws: GooglePlayCredentials.noPackages) {
            _ = try GooglePlayConnector.secret(updating: old, with: ["packageNames": " "])
        }
        #expect(throws: GooglePlayCredentials.notAPackage("not-a-package")) {
            _ = try GooglePlayConnector.secret(updating: old, with: ["packageNames": "not-a-package"])
        }
    }

    @Test func onlyTheVendorNumberThePackageNamesAndTheReportsAddressAreEditable() {
        #expect(ASCConnector.descriptor.fields.filter(\.isEditable).map(\.id) == ["vendorNumber"])
        #expect(GooglePlayConnector.descriptor.fields.filter(\.isEditable).map(\.id) == [
            "packageNames",
            "reportsAddress"
        ])
        #expect(ASCConnector.descriptor.canEdit && GooglePlayConnector.descriptor.canEdit)
    }

    @Test func onlyAppStoreSalesLeaveANote() {
        #expect(ASCConnector.notes(for: SourceSnapshot(salesState: .noVendorNumber))
            == ["Add your vendor number in Sources › App Store Connect › Edit…"])
        #expect(ASCConnector.notes(for: SourceSnapshot(salesState: .notAllowed)) == [LiveStore.salesNotAllowed])
        #expect(ASCConnector.notes(for: SourceSnapshot(salesState: .loaded)).isEmpty)
        // A Google Play snapshot carries the default sales state, but Google Play has no sales.
        #expect(GooglePlayConnector.notes(for: SourceSnapshot()).isEmpty)
    }
}
