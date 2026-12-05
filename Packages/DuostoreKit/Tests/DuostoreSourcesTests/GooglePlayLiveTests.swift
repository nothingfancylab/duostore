import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// One read of a real Google Play account. It runs only with `DUOSTORE_LIVE=1`, never in CI.
///
/// The owner adds two generic-password items to the Keychain service below, with the accounts
/// `googlePlayKey` (the service-account key file's text) and `googlePlayPackages` (package names separated
/// by spaces). The test writes no file and prints only counts: no name, id, review or response body.
/// See `docs/development/real-accounts.md`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["DUOSTORE_LIVE"] == "1"))
struct GooglePlayLiveTests {
    private static let service = "com.nothingfancylab.duostore.live-test"

    private func item(_ account: String) throws -> String {
        let data = try #require(
            try KeychainSecretStore(service: Self.service).read(account: account),
            "no Keychain item for this field"
        )
        return try #require(String(data: data, encoding: .utf8))
    }

    @Test func aRealAccountSyncs() async throws {
        let secret = try GooglePlayConnector.secret(from: [
            "serviceAccountKey": item("googlePlayKey"), "packageNames": item("googlePlayPackages")
        ])
        let connector = try GooglePlayConnector(secret: secret, transport: URLSessionTransport(), now: { Date() })
        try await connector.test()
        let snapshot = try await connector.fetch { _ in }
        #expect(snapshot.reviews.allSatisfy { (1 ... 5).contains($0.stars) && $0.store == .googlePlay })

        let replied = snapshot.reviews.count { $0.state == .replied }
        let withLanguage = snapshot.reviews.count { $0.language != nil }
        print("live: \(snapshot.apps.count) apps, \(snapshot.reviews.count) reviews, \(replied) replied, "
            + "\(withLanguage) with a language")
    }
}
