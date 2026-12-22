import DuostoreCore
import Foundation

/// Google Play: the reviews of the apps whose package names were entered, with replies to them, their crash and ANR
/// rates, and with a reports address their earnings, estimated sales, installs, ratings and crash counts from the
/// report files in the developer's bucket. Google has no call that lists a developer account's apps, so each app is
/// its package name. Version status is not read in this version.
public struct GooglePlayConnector: SourceConnector {
    /// The newest reviews kept per app.
    public static let reviewsPerApp = 500
    /// A service-account key file is about 2.4 KB; anything larger is not one.
    static let maxKeyBytes = 16 * 1024

    /// Google gives only the last week's reviews, so each sync adds to the ones kept from earlier syncs.
    public static let reviewsKeptPerApp: Int? = reviewsPerApp

    public static let syncNote: String? = "Google Play gives only reviews written or changed in the last week; "
        + "Duostore keeps the ones it has read since the first sync."

    public static let descriptor = SourceDescriptor(
        kind: .googlePlay,
        fields: [
            SourceField(
                id: "serviceAccountKey", label: "Service account key",
                help: "The JSON key file you downloaded from the service account’s Keys tab in Google Cloud. "
                    + "Duostore signs in to Google Play with it. It is kept in this Mac’s Keychain and never shown.",
                kind: .keyFile(extensions: ["json"])
            ),
            SourceField(
                id: "packageNames", label: "Package names",
                help: "Each app’s package name, as shown under its name in Play Console. Google does not list "
                    + "your apps for a service account, so you type them. Separate them with commas or spaces; "
                    + "up to 20.",
                kind: .text, placeholder: "com.example.app, com.example.other",
                link: link("Open Play Console", "https://play.google.com/console"), isEditable: true
            ),
            SourceField(
                id: "reportsAddress", label: "Reports address",
                help: "To see your Google Play earnings and, over MCP, installs, ratings and crash counts: in Play "
                    + "Console › Download reports › Financial, choose "
                    + "“Copy Cloud Storage URI” next to Estimated sales reports and paste it here. Leave it empty "
                    + "to read reviews and, over MCP, crash and ANR rates only.",
                kind: .text, isOptional: true, placeholder: "gs://pubsite_prod_0123456789/sales/", isEditable: true
            )
        ],
        invalidKeyMessage: SourceError.invalidKey.sentence(for: .googlePlay),
        note: "Reads the reviews of the apps you name and sends your replies, and reads their crash and ANR rates "
            + "for MCP; with the reports address, also their earnings and sales and, over MCP, installs, ratings and "
            + "crash counts. Google gives only reviews written or changed in the last week, so Duostore shows "
            + "those and keeps them from the first sync on; older ones do not appear.",
        steps: [
            "In Google Cloud, create a service account in a project of yours (IAM & Admin › Service accounts).",
            "In the same project, enable the Google Play Android Developer API.",
            "To see crash and ANR rates over MCP, also enable the Google Play Developer Reporting API there. It is "
                + "only for these rates. Without it everything else works.",
            "In Play Console › Users and permissions, invite the service account’s email and give it "
                + "“View app information” for all apps and “Reply to reviews” for your apps.",
            "To use a reports address, also for installs only, open the service account there and, under Account "
                + "permissions, turn on “View financial data, orders, and cancellation survey responses”. Google can "
                + "take up to a day to apply it.",
            "In Google Cloud, add a JSON key to the service account and download it."
        ],
        links: [
            link("Open service accounts in Google Cloud", "https://console.cloud.google.com/iam-admin/serviceaccounts"),
            link(
                "Open the Google Play Android Developer API",
                "https://console.developers.google.com/apis/api/androidpublisher.googleapis.com/"
            ),
            link(
                "Open the Google Play Developer Reporting API",
                "https://console.cloud.google.com/apis/library/playdeveloperreporting.googleapis.com"
            ),
            link("Open Users and permissions in Play Console", "https://play.google.com/console/users-and-permissions"),
            link("Google’s guide to API access", "https://developers.google.com/android-publisher/getting_started")
        ].compactMap(\.self)
    )

    private static func link(_ title: String, _ address: String) -> SourceLink? {
        URL(string: address).map { SourceLink(title: title, url: $0) }
    }

    public static func secret(from fields: [String: String]) throws -> Data {
        guard let key = fields["serviceAccountKey"], key.utf8.count <= maxKeyBytes else {
            throw SourceError.invalidKey
        }
        let credentials = try GooglePlayCredentials(
            keyFile: key, packageNames: fields["packageNames"] ?? "", reportsAddress: fields["reportsAddress"] ?? ""
        )
        guard let data = try? JSONEncoder().encode(credentials) else { throw SourceError.invalidKey }
        return data
    }

    public let account: String
    let client: GooglePlayClient
    let packageNames: [String]
    /// Nil without a reports address.
    let reports: PlayReportsReader?
    /// Nil without a reports address.
    let stats: PlayStatsReader?
    let vitals: PlayVitalsClient
    private let now: @Sendable () -> Date

    public init(secret: Data, transport: any HTTPTransport, now: @escaping @Sendable () -> Date) throws {
        guard let credentials = try? JSONDecoder().decode(GooglePlayCredentials.self, from: secret) else {
            throw SourceError.invalidKey
        }
        account = "Service account · \(credentials.clientEmail)"
        packageNames = credentials.packageNames
        self.now = now
        let tokens = GooglePlayTokenSource(credentials: credentials, transport: transport, now: now)
        client = GooglePlayClient(tokens: tokens, transport: transport)
        vitals = PlayVitalsClient(credentials: credentials, transport: transport, now: now)
        let files = credentials.reportsBucket.map {
            PlayReportsClient(tokens: tokens, transport: transport, bucket: $0)
        }
        let packages = Set(credentials.packageNames)
        reports = files.map { PlayReportsReader(client: $0, packages: packages) }
        stats = files.map { PlayStatsReader(client: $0, packages: packages) }
    }

    /// One short read per app, so a package name the account cannot see is refused by name; with a reports
    /// address, a listing of the earnings reports. No report file is read: Google can take a day to let a
    /// new permission read them, and the sync says so instead.
    public func test() async throws {
        for package in packageNames {
            _ = try await reviews(package, max: 1)
        }
        guard let reports else { return }
        do {
            _ = try await reports.client.objects(prefix: "earnings/")
        } catch SourceError.forbidden {
            throw Self.reportsNotAllowed
        } catch SourceError.http(status: 404, _) {
            throw Self.reportsNotFound
        }
    }

    /// Apps one at a time (no parallel requests), each with its newest reviews, then their crash and ANR
    /// rates and the report files.
    public func fetch(progress: @escaping @Sendable (Double) -> Void) async throws -> SourceSnapshot {
        var snapshot = SourceSnapshot()
        let steps = Double(packageNames.count + (reports == nil ? 0 : 1))
        for (index, package) in packageNames.enumerated() {
            try Task.checkCancellation()
            let id = AppID(rawValue: package)
            snapshot.apps.append(AppSummary(
                id: id, name: package, tint: AppTint.allCases[index % AppTint.allCases.count],
                listings: [], isPinned: index < 5, unlistedStores: [.googlePlay]
            ))
            snapshot.reviews += try await reviews(package, max: Self.reviewsPerApp).map { Self.review($0, app: id) }
            progress(Double(index + 1) / steps)
        }
        snapshot.playVitals = try await vitals.read(packageNames)
        if let reports, let stats {
            snapshot.googlePlaySales = try await reports.read(now: now())
            // Another permission lets these files be read, so they are read whatever became of the money.
            snapshot.playStats = try await stats.read(now: now())
            progress(1)
        }
        return snapshot
    }

    /// How far the earnings reports go, or why they or the statistics files cannot be read, with a reports address;
    /// and why crash and ANR rates cannot be read.
    public static func notes(for snapshot: SourceSnapshot) -> [String] {
        moneyNotes(snapshot) + LiveStore.playStatsNotes(snapshot.playStats)
            + LiveStore.playVitalsNotes(snapshot.playVitals?.apps ?? [])
    }

    private static func moneyNotes(_ snapshot: SourceSnapshot) -> [String] {
        guard let sales = snapshot.googlePlaySales else { return [] }
        switch sales.state {
        case .loaded:
            guard let through = sales.earningsThrough else {
                return ["No monthly earnings report yet; Google publishes one early in the next month. Until then, "
                    + "sales are shown beside net revenue as an estimate."]
            }
            return ["Earnings read through \(CurrencyRates.dayText(through)). Sales after that are shown beside net "
                + "revenue as an estimate."]
        case .notAllowed:
            return [LiveStore.playNotAllowed]
        case .unreadable:
            return [LiveStore.playUnreadable]
        }
    }

    static let reportsNotAllowed = SourceFailure(
        "This service account cannot see the report files. In Play Console › Users and permissions, give it "
            + "“View financial data, orders, and cancellation survey responses”, then try again; Google can take "
            + "up to a day to apply it."
    )

    static let reportsNotFound = SourceFailure(
        "There is no report bucket at this reports address. Copy it again from Play Console › Download reports "
            + "› Financial."
    )

    public func reply(_ text: String, toReview id: String) async throws {
        guard let parts = Self.parts(of: id), packageNames.contains(parts.package) else {
            throw ReplyError.unknownReview
        }
        try await client.reply(packageName: parts.package, reviewID: parts.review, text: text)
    }

    private func reviews(_ package: String, max: Int) async throws -> [GooglePlayReview] {
        do {
            return try await client.reviews(packageName: package, max: max)
        } catch SourceError.http(status: 404, _) {
            throw Self.unknownPackage(package)
        }
    }

    static func unknownPackage(_ package: String) -> SourceFailure {
        SourceFailure(
            "Google Play has no app \(package) for this service account. Check the package name, and that the "
                + "account was invited to the app in Play Console."
        )
    }

    // MARK: - Mapping

    /// A review id carries its app's package name, which the reply needs: "com.example.app/<review id>".
    static func reviewID(package: String, review: String) -> ReviewID {
        ReviewID(rawValue: "\(package)/\(review)")
    }

    static func parts(of id: String) -> (package: String, review: String)? {
        guard let slash = id.firstIndex(of: "/") else { return nil }
        let package = String(id[..<slash])
        let review = String(id[id.index(after: slash)...])
        guard GooglePlayCredentials.isPackageName(package), !review.isEmpty else { return nil }
        return (package, review)
    }

    /// Google Play gives no country. The language is the English name of the reviewer's
    /// device language, which is not always the language of the text.
    static func review(_ review: GooglePlayReview, app: AppID) -> Review {
        let reply = review.reply.map { ReviewReply(text: $0.text, date: $0.date, viaMCP: false) }
        return Review(
            id: reviewID(package: app.rawValue, review: review.id), app: app, store: .googlePlay,
            version: review.version, country: "", language: review.language.map(languageName),
            stars: review.stars, author: review.author, date: review.date, title: review.title, body: review.text,
            translation: nil, reply: reply, state: reply == nil ? .needsReply : .replied
        )
    }

    /// "pt_BR" and "pt-BR" give "Portuguese".
    static func languageName(_ code: String) -> String {
        let base = code.split(whereSeparator: { $0 == "_" || $0 == "-" }).first.map(String.init) ?? code
        return Format.languageName(base)
    }
}

// MARK: - Editing

public extension GooglePlayConnector {
    /// The package names, as one line, and the reports address. Never the key.
    static func currentValues(from secret: Data) throws -> [String: String] {
        let credentials = try credentials(secret)
        return [
            "packageNames": credentials.packageNames.joined(separator: ", "),
            "reportsAddress": credentials.reportsBucket.map { "gs://\($0)/" } ?? ""
        ]
    }

    /// The same key with the package names and reports address from `fields`, checked as when connecting.
    static func secret(updating secret: Data, with fields: [String: String]) throws -> Data {
        let old = try credentials(secret)
        let updated = try GooglePlayCredentials(
            clientEmail: old.clientEmail, privateKeyPEM: old.privateKeyPEM, tokenURI: old.tokenURI.absoluteString,
            packageNames: GooglePlayCredentials.split(fields["packageNames"] ?? ""),
            reportsBucket: GooglePlayCredentials.bucket(fromAddress: fields["reportsAddress"] ?? "")
        )
        guard let data = try? JSONEncoder().encode(updated) else { throw SourceError.invalidKey }
        return data
    }

    private static func credentials(_ secret: Data) throws -> GooglePlayCredentials {
        guard let credentials = try? JSONDecoder().decode(GooglePlayCredentials.self, from: secret) else {
            throw SourceError.invalidKey
        }
        return credentials
    }
}

extension GooglePlayConnector: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "GooglePlayConnector(\(account))"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: ["account": account], displayStyle: .struct)
    }
}
