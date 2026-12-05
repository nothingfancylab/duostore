import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// One read of a real App Store Connect account. It runs only with `DUOSTORE_LIVE=1`, never in CI.
///
/// The owner adds three generic-password items to the Keychain service below, with the accounts
/// `issuerID`, `keyID` and `privateKey` (the key file's text). The test writes no file and prints
/// only counts and the raw version states this app does not map: no name, id, review or response body.
/// See `docs/development/real-accounts.md`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["DUOSTORE_LIVE"] == "1"))
struct ASCLiveTests {
    private static let service = "com.nothingfancylab.duostore.live-test"

    private func item(_ account: String) throws -> String {
        let data = try #require(
            try KeychainSecretStore(service: Self.service).read(account: account),
            "no Keychain item for this field"
        )
        return try #require(String(data: data, encoding: .utf8))
    }

    @Test func aRealAccountSyncs() async throws {
        let issuerID = try item("issuerID")
        let keyID = try item("keyID")
        let key = try item("privateKey")
        let transport = URLSessionTransport()
        let secret = try ASCConnector.secret(from: ["issuerID": issuerID, "keyID": keyID, "privateKey": key])
        let connector = try ASCConnector(secret: secret, transport: transport, now: { Date() })

        let snapshot = try await connector.fetch { _ in }
        let starsInRange = snapshot.reviews.allSatisfy { (1 ... 5).contains($0.stars) }
        #expect(starsInRange)

        let credentials = try ASCCredentials(issuerID: issuerID, keyID: keyID, privateKeyPEM: key)
        let client = ASCClient(signer: ASCTokenSigner(credentials: credentials, now: { Date() }), transport: transport)
        var unmapped: Set<String> = []
        var withoutListing = 0
        for app in snapshot.apps {
            let states = try await client.versions(appID: app.id.rawValue).map(\.state)
            unmapped.formUnion(states.filter { ASCMapping.releaseStatus(forState: $0) == nil })
            // An app with versions always shows at least one listing.
            if app.listings.isEmpty, !states.isEmpty {
                withoutListing += 1
            }
        }
        #expect(withoutListing == 0)

        let replied = snapshot.reviews.count { $0.state == .replied }
        print("live: \(snapshot.apps.count) apps, \(snapshot.reviews.count) reviews, \(replied) replied")
        print("live: version states without a status: \(unmapped.sorted())")
    }
}
