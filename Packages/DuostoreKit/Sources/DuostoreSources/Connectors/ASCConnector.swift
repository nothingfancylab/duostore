import DuostoreCore
import Foundation

/// App Store Connect: apps, their version status per platform, customer reviews with replies to them, and,
/// with a vendor number, units from the daily sales reports.
public struct ASCConnector: SourceConnector {
    /// The newest reviews kept per app.
    public static let reviewsPerApp = 500
    /// A `.p8` file is a few hundred bytes; anything larger is not one.
    static let maxKeyBytes = 16 * 1024

    private static let keyPlace = "App Store Connect › Users and Access › Integrations › App Store Connect API"

    public static let descriptor = SourceDescriptor(
        kind: .appStoreConnect,
        fields: [
            SourceField(
                id: "issuerID", label: "Issuer ID",
                help: "Above the list of keys. It is the same for every key of your team.",
                kind: .text, placeholder: "00000000-0000-0000-0000-000000000000"
            ),
            SourceField(
                id: "keyID", label: "Key ID", help: "In the row of the key you created.",
                kind: .text, placeholder: "ABCDE12345"
            ),
            SourceField(
                id: "privateKey", label: "Private key",
                help: "The .p8 file Apple gave you when you created the key. It is kept in this Mac’s Keychain.",
                kind: .keyFile(extensions: ["p8"])
            ),
            SourceField(
                id: "vendorNumber", label: "Vendor number",
                help: "The number of your account in Apple’s sales reports; downloads and revenue come from "
                    + "them. It is at the top left of Payments and Financial Reports.",
                kind: .text, placeholder: "80000000",
                link: link("Open Payments and Financial Reports", "itc/payments_and_financial_reports")
            )
        ],
        invalidKeyMessage: SourceError.invalidKey.sentence,
        steps: [
            "Open \(keyPlace).",
            "Create a team key. The Admin role covers everything Duostore reads; "
                + "Finance or Sales is enough for sales reports.",
            "Copy the Issuer ID and the Key ID, and download the key file. Apple lets you download it once."
        ],
        stepsLink: link("Open API keys in App Store Connect", "access/integrations/api"),
        guideLink: URL(
            string: "https://developer.apple.com/documentation/appstoreconnectapi/creating-api-keys-for-app-store-connect-api"
        ).map { SourceLink(title: "Apple’s guide to API keys", url: $0) }
    )

    private static func link(_ title: String, _ path: String) -> SourceLink? {
        URL(string: "https://appstoreconnect.apple.com/\(path)").map { SourceLink(title: title, url: $0) }
    }

    public static func secret(from fields: [String: String]) throws -> Data {
        func value(_ id: String) -> String? {
            let text = fields[id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return text.isEmpty ? nil : text
        }
        guard let issuerID = value("issuerID"), let keyID = value("keyID"),
              let key = fields["privateKey"], key.utf8.count <= maxKeyBytes
        else { throw SourceError.invalidKey }
        let credentials = try ASCCredentials(
            issuerID: issuerID, keyID: keyID, privateKeyPEM: key, vendorNumber: value("vendorNumber")
        )
        guard let data = try? JSONEncoder().encode(credentials) else { throw SourceError.invalidKey }
        return data
    }

    public let account: String
    let client: ASCClient
    let vendorNumber: String?
    let now: @Sendable () -> Date
    /// Report days already read, kept for the life of this connection.
    let salesDays = SalesDayCache()

    public init(secret: Data, transport: any HTTPTransport, now: @escaping @Sendable () -> Date) throws {
        guard let credentials = try? JSONDecoder().decode(ASCCredentials.self, from: secret) else {
            throw SourceError.invalidKey
        }
        account = "API key · \(credentials.keyID)"
        vendorNumber = credentials.vendorNumber
        self.now = now
        client = ASCClient(signer: ASCTokenSigner(credentials: credentials, now: now), transport: transport)
    }

    public func test() async throws {
        _ = try await client.apps()
    }

    /// Apps one at a time (no parallel requests), each with its versions and newest reviews; then, with a
    /// vendor number, the sales report days not read yet. Apps take the first half of the progress then.
    public func fetch(progress: @escaping @Sendable (Double) -> Void) async throws -> SourceSnapshot {
        let apps = try await client.apps()
        let share = vendorNumber == nil ? 1.0 : 0.5
        var snapshot = SourceSnapshot()
        for (index, app) in apps.enumerated() {
            try Task.checkCancellation()
            let id = AppID(rawValue: app.id)
            let versions = try await Self.listings(client.versions(appID: app.id))
            snapshot.apps.append(AppSummary(
                id: id, name: app.name, tint: AppTint.allCases[index % AppTint.allCases.count],
                listings: versions.listings, isPinned: index < 5
            ))
            snapshot.previousVersions[id] = versions.previous
            let reviews = try await client.reviews(appID: app.id, max: Self.reviewsPerApp)
            snapshot.reviews += reviews.map { Self.review($0, app: id) }
            progress(share * Double(index + 1) / Double(apps.count))
        }
        if apps.isEmpty {
            progress(share)
        }
        if let vendorNumber {
            let sales = try await sales(vendorNumber: vendorNumber, apps: apps) { progress(share + share * $0) }
            snapshot.sales = sales.entries
            snapshot.salesState = sales.state
        }
        return snapshot
    }

    public func reply(_ text: String, toReview id: String) async throws {
        try await client.respond(toReview: id, text: text)
    }

    // MARK: - Mapping

    /// Per platform, in order of first appearance: the live version, then the newest version with a
    /// status when it is newer than the live one (a draft, one in review, a rejected one). So a version
    /// in preparation never hides the one on the store, and an unknown state never hides the app.
    /// `previous` is the next-older version string after the first listing, on its platform.
    static func listings(_ versions: [ASCVersion]) -> (listings: [StoreListing], previous: String?) {
        var order: [String] = []
        var byPlatform: [String: [ASCVersion]] = [:]
        for version in versions {
            if byPlatform[version.platform] == nil {
                order.append(version.platform)
            }
            byPlatform[version.platform, default: []].append(version)
        }
        var listings: [StoreListing] = []
        var previous: String?
        for platform in order {
            let newestFirst = (byPlatform[platform] ?? []).sorted { $0.createdDate > $1.createdDate }
            let statuses = newestFirst.map { ASCMapping.releaseStatus(forState: $0.state) }
            guard let newest = statuses.firstIndex(where: { $0 != nil }) else { continue }
            let live = statuses.firstIndex(of: .live)
            // The live version first; the newer one after it.
            let shown = live.map { $0 == newest ? [$0] : [$0, newest] } ?? [newest]
            if listings.isEmpty, newestFirst.indices.contains(shown[0] + 1) {
                previous = newestFirst[shown[0] + 1].versionString
            }
            for index in shown {
                guard let status = statuses[index] else { continue }
                listings.append(StoreListing(
                    store: .appStore,
                    version: newestFirst[index].versionString,
                    status: status
                ))
            }
        }
        return (listings, previous)
    }

    /// App Store Connect gives no app version, language or translation for a review.
    static func review(_ review: ASCReview, app: AppID) -> Review {
        let reply = review.response.map { ReviewReply(text: $0.body, date: $0.lastModified, viaMCP: false) }
        return Review(
            id: ReviewID(rawValue: review.id), app: app, store: .appStore, version: nil,
            country: ASCMapping.countryName(forTerritory: review.territory), language: nil,
            stars: review.rating, author: review.nickname, date: review.createdDate,
            title: review.title, body: review.body, translation: nil,
            reply: reply, state: reply == nil ? .needsReply : .replied
        )
    }
}

extension ASCConnector: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "ASCConnector(\(account))"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: ["account": account], displayStyle: .struct)
    }
}
