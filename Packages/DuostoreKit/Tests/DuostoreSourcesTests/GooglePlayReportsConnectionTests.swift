@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = GooglePlayFixtures

/// The reports address on the Google Play form: optional, kept with the key, editable, and absent from items
/// stored before it existed.
struct GooglePlayReportsConnectionTests {
    private static let address = "gs://pubsite_prod_0123456789/sales/"

    private func credentials(_ secret: Data) throws -> GooglePlayCredentials {
        try JSONDecoder().decode(GooglePlayCredentials.self, from: secret)
    }

    @Test func theFormHasAnOptionalEditableReportsAddressAndAStepForTheFinancialPermission() throws {
        let descriptor = GooglePlayConnector.descriptor
        let field = try #require(descriptor.fields.first { $0.id == "reportsAddress" })
        #expect(descriptor.fields.map(\.id) == ["serviceAccountKey", "packageNames", "reportsAddress"])
        #expect(field.isOptional)
        #expect(field.isEditable)
        #expect(field.kind == .text)
        #expect(field.placeholder == "gs://pubsite_prod_0123456789/sales/")
        #expect(field.help.contains("Copy Cloud Storage URI"))
        // Saving the address lists the earnings files, so it needs the permission also for installs only.
        #expect(descriptor.steps.contains { $0.contains("View financial data") && $0.contains("installs only") })
        #expect(descriptor.note.contains("earnings"))
    }

    @Test func theBucketIsKeptWithTheKey() throws {
        var fields = Fixtures.fields()
        fields["reportsAddress"] = Self.address
        let secret = try GooglePlayConnector.secret(from: fields)
        #expect(try credentials(secret).reportsBucket == "pubsite_prod_0123456789")
        #expect(try GooglePlayConnector
            .currentValues(from: secret)["reportsAddress"] == "gs://pubsite_prod_0123456789/")
    }

    @Test func noAddressMeansNoBucket() throws {
        let secret = try GooglePlayConnector.secret(from: Fixtures.fields())
        #expect(try credentials(secret).reportsBucket == nil)
        #expect(try GooglePlayConnector.currentValues(from: secret)["reportsAddress"] == "")
    }

    @Test func aWrongAddressIsRefusedOnConnect() {
        var fields = Fixtures.fields()
        fields["reportsAddress"] = "https://play.google.com/console"
        #expect(throws: GooglePlayCredentials.notAReportsAddress) { try GooglePlayConnector.secret(from: fields) }
    }

    @Test func editingSetsChangesAndClearsTheAddressAndKeepsTheKey() throws {
        let original = try GooglePlayConnector.secret(from: Fixtures.fields())
        let added = try GooglePlayConnector.secret(
            updating: original, with: ["packageNames": "com.example.app", "reportsAddress": Self.address]
        )
        #expect(try credentials(added).reportsBucket == "pubsite_prod_0123456789")
        #expect(try credentials(added).privateKeyPEM == credentials(original).privateKeyPEM)
        let cleared = try GooglePlayConnector.secret(
            updating: added, with: ["packageNames": "com.example.app", "reportsAddress": ""]
        )
        #expect(try credentials(cleared).reportsBucket == nil)
    }

    @Test func anItemStoredBeforeTheAddressExistedStillReads() throws {
        let old = Fixtures.data([
            "clientEmail": Fixtures.email, "privateKeyPEM": Fixtures.pem, "tokenURI": Fixtures.tokenURI,
            "packageNames": ["com.example.app"]
        ])
        let credentials = try credentials(old)
        #expect(credentials.reportsBucket == nil)
        #expect(credentials.packageNames == ["com.example.app"])
    }
}
