import DuostoreCore
import Foundation

/// Firebase Analytics: the users of the Google Analytics property a Firebase project is linked to, read with a
/// service account through the Google Analytics Data API, and the property's data streams through the Admin
/// API, so a stream can be matched to a connected app by bundle ID or package name. Retention, crashes, revenue
/// and events are in FirebaseAnalyticsConnector+Detail. Read-only.
public struct FirebaseAnalyticsConnector: SourceConnector {
    /// Days of users kept: the longest range shown (30 days or a month) and the one before it.
    static let dayCount = 62
    /// Google Analytics may still change this many of the newest days; they are read again at every sync.
    static let lateDays = 3
    /// The window over which adoption (active users per app version) is read.
    public static let adoptionDays = 7
    /// A service-account key file is about 2.4 KB; anything larger is not one.
    static let maxKeyBytes = 16 * 1024

    static let dayDimensions = ["date", "streamId", "platform"]
    static let dayMetrics = ["activeUsers", "newUsers", "sessions"]
    static let versionDimensions = ["streamId", "appVersion"]

    public static let syncNote: String? = "Google Analytics can still change the last \(lateDays) days; Duostore "
        + "reads them again at every sync."

    public static let descriptor = SourceDescriptor(
        kind: .firebaseAnalytics,
        fields: [
            SourceField(
                id: "serviceAccountKey", label: "Service account key",
                help: "The JSON key file of the service account you added to the property. The one you use for "
                    +
                    "Google Play works when it is added there too. It is kept in this Mac’s Keychain and never shown.",
                kind: .keyFile(extensions: ["json"])
            ),
            SourceField(
                id: "propertyID", label: "Property ID",
                help: "The number in Google Analytics › Admin › Property settings. It is not the measurement ID "
                    + "that starts with G-.",
                kind: .text, placeholder: "123456789",
                link: link("Open Google Analytics", "https://analytics.google.com"), isEditable: true
            )
        ],
        invalidKeyMessage: SourceError.invalidKey.sentence(for: .firebaseAnalytics),
        note: "Reads the active users, new users and sessions of the Google Analytics property your Firebase "
            + "project sends its data to, per app stream, and which app versions the last \(adoptionDays) days’ "
            + "users had. Also retention, crash-free users, revenue and events, which show over MCP. It only reads; "
            + "nothing is written to Google.",
        steps: [
            "In Google Cloud, choose a service account of a project of yours (IAM & Admin › Service accounts), "
                + "or create one. The one you made for Google Play works too.",
            "In the same project, enable the Google Analytics Data API and the Google Analytics Admin API.",
            "In Firebase, open Project settings › Integrations › Google Analytics to see which property the "
                + "project is linked to.",
            "In Google Analytics, open Admin › Access Management under Property, add the service "
                + "account’s email (it ends in iam.gserviceaccount.com) and give it the Viewer role.",
            "Copy the Property ID from Admin › Property settings. It is a number such as 123456789.",
            "If you have no JSON key for the service account yet, add one in Google Cloud on its Keys tab and "
                + "download it."
        ],
        links: [
            link("Open service accounts in Google Cloud", "https://console.cloud.google.com/iam-admin/serviceaccounts"),
            link(
                "Open the Google Analytics Data API",
                "https://console.cloud.google.com/apis/library/analyticsdata.googleapis.com"
            ),
            link(
                "Open the Google Analytics Admin API",
                "https://console.cloud.google.com/apis/library/analyticsadmin.googleapis.com"
            ),
            link("Open the Firebase console", "https://console.firebase.google.com"),
            link("Open Google Analytics", "https://analytics.google.com"),
            link("Google’s guide to the Property ID",
                 "https://developers.google.com/analytics/devguides/reporting/data/v1/property-id")
        ].compactMap(\.self)
    )

    private static func link(_ title: String, _ address: String) -> SourceLink? {
        URL(string: address).map { SourceLink(title: title, url: $0) }
    }

    public static func secret(from fields: [String: String]) throws -> Data {
        guard let key = fields["serviceAccountKey"], key.utf8.count <= maxKeyBytes else {
            throw SourceError.invalidKey
        }
        let credentials = try FirebaseAnalyticsCredentials(
            account: GoogleServiceAccount(keyFile: key), propertyID: fields["propertyID"] ?? ""
        )
        guard let data = try? JSONEncoder().encode(credentials) else { throw SourceError.invalidKey }
        return data
    }

    public let account: String
    let client: GoogleAnalyticsClient
    let propertyID: String
    let now: @Sendable () -> Date
    /// Days of users already read and final; seeded from the stored snapshot at launch.
    let usersDays = DayCache<AnalyticsUsersRow>()

    public init(secret: Data, transport: any HTTPTransport, now: @escaping @Sendable () -> Date) throws {
        let credentials = try Self.credentials(secret)
        account = "Property \(credentials.propertyID) · \(credentials.clientEmail)"
        propertyID = credentials.propertyID
        self.now = now
        client = GoogleAnalyticsClient(
            tokens: GooglePlayTokenSource(
                account: credentials.serviceAccount, scope: GoogleAnalyticsClient.scope, transport: transport, now: now
            ),
            transport: transport
        )
    }

    /// One small report of yesterday, so a key without access to the property is refused now.
    public func test() async throws {
        _ = try await report(start: "yesterday", end: "yesterday", dimensions: [], metrics: ["activeUsers"], limit: 1)
    }

    /// The streams (none when the Admin API cannot be read), the days not read yet, the versions, then the detail.
    public func fetch(progress: @escaping @Sendable (Double) -> Void) async throws -> SourceSnapshot {
        let streams: [AnalyticsStream]?
        do {
            streams = try await client.streams(property: propertyID)
        } catch SourceError.forbidden {
            // The Admin API is not enabled, or the account may not list streams: the numbers stay per property.
            streams = nil
        }
        progress(0.2)
        let days = try await dayRows()
        progress(0.5)
        let versions = try await report(
            start: "\(Self.adoptionDays)daysAgo", end: "yesterday",
            dimensions: Self.versionDimensions, metrics: ["activeUsers"]
        ).map { AnalyticsVersionRow(streamID: $0.dimensions[0], version: $0.dimensions[1], activeUsers: $0.metrics[0]) }
        progress(0.6)
        let detail = try await detail()
        progress(1)
        return SourceSnapshot(
            firebase: FirebaseAnalyticsData(streams: streams, days: days, versions: versions, detail: detail),
            settledThrough: UTCDays.settled(now(), lateDays: Self.lateDays)
        )
    }

    /// The last `dayCount` days ending yesterday: one report from the oldest day not read yet. The newest
    /// `lateDays` are never kept as final, so they are always asked for again.
    func dayRows() async throws -> [AnalyticsUsersRow] {
        let days = UTCDays.days(Self.dayCount, endingAt: UTCDays.start(of: now()).addingTimeInterval(-86400))
        var known: [Date: [AnalyticsUsersRow]] = [:]
        for day in days {
            known[day] = await usersDays.rows(for: day)
        }
        guard let first = days.first(where: { known[$0] == nil }), let last = days.last else {
            return days.flatMap { known[$0] ?? [] }
        }
        let rows = try await report(
            start: Self.dayText(first), end: Self.dayText(last), dimensions: Self.dayDimensions,
            metrics: Self.dayMetrics
        )
        let read = Dictionary(grouping: rows.compactMap(Self.usersRow), by: \.day)
        for (index, day) in days.enumerated() where day >= first {
            known[day] = read[day] ?? []
            if index < days.count - Self.lateDays {
                await usersDays.store(read[day] ?? [], for: day)
            }
        }
        return days.flatMap { known[$0] ?? [] }
    }

    private func report(
        start: String, end: String, dimensions: [String], metrics: [String], limit: Int = GoogleAnalyticsClient.pageSize
    ) async throws -> [GoogleAnalyticsClient.Row] {
        do {
            return try await client.report(
                property: propertyID, start: start, end: end, dimensions: dimensions, metrics: metrics, limit: limit
            ).rows
        } catch SourceError.http(status: 400, _), SourceError.http(status: 404, _) {
            throw Self.unknownProperty(propertyID)
        }
    }

    static func unknownProperty(_ id: String) -> SourceFailure {
        SourceFailure("Google Analytics has no property \(id) for this service account. Check the Property ID in "
            + "Google Analytics › Admin › Property settings.")
    }

    // MARK: - Mapping

    static func usersRow(_ row: GoogleAnalyticsClient.Row) -> AnalyticsUsersRow? {
        guard let day = day(row.dimensions[0]) else { return nil }
        return AnalyticsUsersRow(
            day: day, streamID: row.dimensions[1], platform: row.dimensions[2],
            activeUsers: row.metrics[0], newUsers: row.metrics[1], sessions: row.metrics[2]
        )
    }

    /// "20261130" as the UTC start of that day.
    static func day(_ text: String) -> Date? {
        guard text.count == 8, let number = Int(text) else { return nil }
        let parts = DateComponents(year: number / 10000, month: number / 100 % 100, day: number % 100)
        guard parts.isValidDate(in: UTCDays.calendar) else { return nil }
        return UTCDays.calendar.date(from: parts)
    }

    /// "2026-11-30".
    static func dayText(_ day: Date) -> String {
        let parts = UTCDays.calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    fileprivate static func credentials(_ secret: Data) throws -> FirebaseAnalyticsCredentials {
        guard let credentials = try? JSONDecoder().decode(FirebaseAnalyticsCredentials.self, from: secret) else {
            throw SourceError.invalidKey
        }
        return credentials
    }
}

// MARK: - Editing and the kept days

public extension FirebaseAnalyticsConnector {
    /// The property id. Never the key.
    static func currentValues(from secret: Data) throws -> [String: String] {
        try ["propertyID": credentials(secret).propertyID]
    }

    /// The same key with the property id from `fields`, checked as when connecting.
    static func secret(updating secret: Data, with fields: [String: String]) throws -> Data {
        let old = try credentials(secret)
        let updated = try FirebaseAnalyticsCredentials(
            account: old.serviceAccount,
            propertyID: fields["propertyID"] ?? ""
        )
        guard let data = try? JSONEncoder().encode(updated) else { throw SourceError.invalidKey }
        return data
    }

    /// Why no stream shows on an app after a good sync, and what to do.
    static func notes(for snapshot: SourceSnapshot) -> [String] {
        guard let data = snapshot.firebase, data.streams == nil else { return [] }
        return ["Duostore could not read the property’s data streams, so the numbers stay for the whole property "
            + "and no app shows its adoption. Enable the Google Analytics Admin API in the service account’s "
            + "Google Cloud project."]
    }

    func cache() async -> ConnectorCache? {
        let horizon = ConnectorCache.horizon(now())
        await usersDays.prune(before: horizon)
        return await ConnectorCache(usersDays: usersDays.all())
    }

    func seed(_ cache: ConnectorCache) async {
        let horizon = ConnectorCache.horizon(now())
        await usersDays.seed((cache.usersDays ?? [:]).filter { $0.key >= horizon })
    }

    /// The days carry over only when the property did not change: another property has other users.
    func adopt(_ previous: any SourceConnector) async {
        guard let previous = previous as? Self, previous.propertyID == propertyID,
              let cache = await previous.cache()
        else { return }
        await seed(cache)
    }
}

extension FirebaseAnalyticsConnector: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "FirebaseAnalyticsConnector(\(account))"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: ["account": account], displayStyle: .struct)
    }
}
