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

    /// The shape of the newest earnings and estimated sales files, with a third item `googlePlayReports`
    /// (the address Play Console's "Copy Cloud Storage URI" gives). It prints column names, Google's own status
    /// words, and the shape of dates and amounts with every digit as 9: no amount, id, name or file content.
    @Test func theReportFilesShowTheirShape() async throws {
        let credentials = try GooglePlayCredentials(
            keyFile: item("googlePlayKey"), packageNames: item("googlePlayPackages")
        )
        let bucket = try #require(try GooglePlayCredentials.bucket(fromAddress: item("googlePlayReports")))
        let transport = URLSessionTransport()
        let tokens = GooglePlayTokenSource(credentials: credentials, transport: transport, now: { Date() })
        let client = PlayReportsClient(tokens: tokens, transport: transport, bucket: bucket)
        let limit = 32 * 1024 * 1024
        for prefix in ["earnings/", "sales/"] {
            let objects: [PlayReportObject]
            do {
                objects = try await client.objects(prefix: prefix)
            } catch SourceError.forbidden {
                print("live: \(prefix) refused (403); the permission can take a while to apply")
                continue
            }
            print("live: \(prefix) \(objects.count) files: \(objects.map { Self.shape($0.name) })")
            guard let newest = objects.last else { continue }
            let archive: Data
            do {
                archive = try await client.download(newest, maxBytes: limit)
            } catch SourceError.forbidden {
                print("live: \(Self.shape(newest.name)) download refused (403); listing works, reading does not yet")
                continue
            }
            let csv = try Zip.firstFile(in: archive, extension: "csv", maxBytes: limit)
            let mark = csv.prefix(3).map { String(format: "%02X", $0) }.joined(separator: " ")
            let table = try PlayReportTable(csv)
            print("live: \(Self.shape(newest.name)) first bytes \(mark), \(table.rows.count) rows")
            print("live: columns \(table.names)")
            Self.printShape(table, earnings: prefix == "earnings/", packages: Set(credentials.packageNames))
        }
    }

    /// The rows of the entered apps, what the sync reads, Google's words, and the shapes of dates and amounts.
    private static func printShape(_ table: PlayReportTable, earnings: Bool, packages: Set<String>) {
        for column in ["Package ID", "Product ID", "Product id"] where table.has(column) {
            let ours = table.rows.count { table.value(column, in: $0).map(packages.contains) ?? false }
            print("live: \(ours) rows with an entered package name in \(column)")
        }
        // What the sync makes of the file: a count of entries, or why it cannot read it. No amount.
        do {
            let entries = earnings
                ? try PlayReportRows.earnings(table, packages: packages)
                : try PlayReportRows.estimate(table, packages: packages, after: nil)
            print("live: the sync reads \(entries.count) entries, \(Set(entries.map(\.currency)).count) currencies")
        } catch {
            print("live: the sync finds the file unreadable")
        }
        for column in wordColumns where table.has(column) {
            print("live: \(column) values \(distinct(table, column) { String($0.prefix(40)) })")
        }
        for column in shapeColumns where table.has(column) {
            print("live: \(column) shapes \(distinct(table, column, shape))")
        }
        for column in ["Currency of Sale", "Buyer Currency", "Merchant Currency"] where table.has(column) {
            print("live: \(column) \(Set(table.rows.compactMap { table.value(column, in: $0) }).count) codes")
        }
    }

    /// Columns of Google's own words, printed as they are.
    private static let wordColumns = [
        "Financial Status", "Transaction Type", "Product Type", "Tax Type", "Refund Type", "Fee Description",
        "Sales Channel"
    ]
    /// Columns of dates and amounts, printed only as shapes.
    private static let shapeColumns = [
        "Order Charged Date", "Order Charged Timestamp", "Transaction Date", "Transaction Time", "Item Price",
        "Taxes Collected", "Charged Amount", "Amount (Buyer Currency)", "Amount (Merchant Currency)",
        "Currency Conversion Rate", "Service Fee %"
    ]

    /// Digits become 9, letters a or A; anything else stays.
    private static func shape(_ text: String) -> String {
        String(text.map { character in
            if character.isNumber {
                return "9"
            }
            if character.isLetter {
                return character.isUppercase ? "A" : "a"
            }
            return character
        })
    }

    private static func distinct(_ table: PlayReportTable, _ column: String, _ map: (String) -> String) -> [String] {
        Array(Set(table.rows.compactMap { table.value(column, in: $0) }.map(map))).sorted().prefix(12).map(\.self)
    }
}
