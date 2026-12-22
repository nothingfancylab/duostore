import DuostoreCore
import Foundation

/// AdMob: the estimated earnings and impressions of an AdMob account's apps per day, and the same per country and
/// per ad unit with clicks and requests (AdMobConnector+Detail), read with the AdMob API after the person signs in
/// with Google in the browser, through an OAuth client of their own. Read-only (`admob.readonly`). The access
/// token lives in memory only; the Keychain item holds the client, the refresh token and the optional publisher id.
public struct AdMobConnector: SourceConnector {
    /// Days kept: the longest range shown (30 days or a month) and the one before it.
    static let dayCount = 62
    /// AdMob's estimates can still change for this many of the newest days; they are read again at every sync.
    static let lateDays = 3
    /// The detail is asked for in ranges of at most this many days, since AdMob cuts a report with too many rows.
    static let detailRangeDays = 7

    public static let syncNote: String? = "AdMob’s earnings are estimates that can change for a few days; Duostore "
        + "reads the last \(lateDays) again at every sync. They show beside net revenue, never added to it."

    public static let descriptor = SourceDescriptor(
        kind: .adMob,
        fields: [
            SourceField(
                id: "clientID", label: "Client ID",
                help: "The Client ID of the Desktop app client you created on the Clients page in Google "
                    + "Cloud. It ends in .apps.googleusercontent.com.",
                kind: .text, placeholder: "1234567890-abc123.apps.googleusercontent.com",
                link: link("Open the clients in Google Cloud", "https://console.developers.google.com/auth/clients")
            ),
            SourceField(
                id: "clientSecret", label: "Client secret",
                help: "Shown with the Client ID when you open the client. It is kept in this Mac’s Keychain and "
                    + "never shown.",
                kind: .secret, placeholder: "Client secret"
            ),
            SourceField(
                id: "publisherID", label: "Publisher ID",
                help: "Only when your Google account can see more than one AdMob account: the publisher ID of the "
                    + "one to show, from AdMob › Settings › Account. Leave it empty otherwise.",
                kind: .text, isOptional: true, placeholder: "pub-1234567890123456",
                link: link("Open AdMob", "https://admob.google.com"), isEditable: true
            )
        ],
        invalidKeyMessage: SourceError.invalidKey.sentence(for: .adMob),
        note: "Reads the estimated earnings, impressions, clicks and ad requests of your AdMob apps per day, also "
            + "by country, ad unit and format. You sign in with Google in your browser; Duostore asks only to read "
            + "AdMob and never writes to it. Earnings are estimates and show beside net revenue, never added to it.",
        steps: [
            "In Google Cloud, create a project or pick one of yours. The one you use for Google Play or Firebase "
                + "works too.",
            "In that project, enable the AdMob API.",
            "Set up the OAuth consent screen with the user type (audience) External. Either publish it, or keep "
                + "it in Testing and add your own Google account as a test user. In Testing, Google signs Duostore "
                + "out after 7 days and you connect AdMob again.",
            "On the Clients page, choose Create client (Create credentials › OAuth client ID), pick the "
                + "application type “Desktop app”, name it (for example “Duostore”) and create it.",
            "Copy its Client ID and Client secret into the fields below. Then choose Sign In with Google… and "
                + "sign in with the Google account that can see your AdMob account."
        ],
        links: [
            link("Open Google Cloud", "https://console.cloud.google.com"),
            link("Open the AdMob API", "https://console.cloud.google.com/apis/library/admob.googleapis.com"),
            link("Google’s guide to the consent screen", "https://support.google.com/cloud/answer/10311615"),
            link("Open the clients in Google Cloud", "https://console.developers.google.com/auth/clients"),
            link("Google’s guide to the AdMob API", "https://developers.google.com/admob/api/v1/getting-started")
        ].compactMap(\.self),
        signIn: .browser(provider: "Google")
    )

    private static func link(_ title: String, _ address: String) -> SourceLink? {
        URL(string: address).map { SourceLink(title: title, url: $0) }
    }

    /// The client and the publisher id, checked; no refresh token yet.
    public static func secret(from fields: [String: String]) throws -> Data {
        let credentials = try AdMobCredentials(
            clientID: fields["clientID"] ?? "", clientSecret: fields["clientSecret"] ?? "",
            publisherID: fields["publisherID"]
        )
        return try encoded(credentials)
    }

    /// Signs in with Google in the browser and adds the refresh token to the secret.
    public static func signIn(
        _ secret: Data, browser: BrowserSignIn?, transport: any HTTPTransport
    ) async throws -> Data {
        let credentials = try credentials(secret, signedIn: false)
        guard let browser else { throw BrowserSignIn.unavailable }
        let client = GoogleOAuthClient(
            clientID: credentials.clientID, clientSecret: credentials.clientSecret, transport: transport
        )
        let token = try await browser.refreshToken(client: client, scope: AdMobClient.scope)
        return try encoded(credentials.signedIn(token))
    }

    public let account: String
    let client: AdMobClient
    let publisherID: String?
    let now: @Sendable () -> Date
    /// Days of estimates already read and final; seeded from the stored snapshot at launch.
    let adDays = DayCache<AdMobDayRow>()
    /// The same for the detail, per country and per ad unit.
    let adCountryDays = DayCache<AdMobDetailRow>()
    let adUnitDays = DayCache<AdMobDetailRow>()

    public init(secret: Data, transport: any HTTPTransport, now: @escaping @Sendable () -> Date) throws {
        let credentials = try Self.credentials(secret, signedIn: true)
        publisherID = credentials.publisherID
        account = credentials.publisherID.map { "Google sign-in · \($0)" } ?? "Google sign-in"
        self.now = now
        let oauth = GoogleOAuthClient(
            clientID: credentials.clientID, clientSecret: credentials.clientSecret, transport: transport
        )
        client = AdMobClient(
            tokens: GoogleOAuthTokens(client: oauth, refreshToken: credentials.refreshToken ?? "", now: now),
            transport: transport
        )
    }

    /// Finds the account, so a sign-in without AdMob, or with several accounts and no publisher id, is refused now.
    public func test() async throws {
        _ = try await readableAccount()
    }

    /// The account, its apps, the days not read yet, then the detail.
    public func fetch(progress: @escaping @Sendable (Double) -> Void) async throws -> SourceSnapshot {
        let account = try await readableAccount()
        progress(0.2)
        let apps = try await client.apps(publisherID: account.publisherID)
        progress(0.4)
        let days = try await dayRows(account)
        progress(0.6)
        let detail = try await detail(account)
        progress(1)
        return SourceSnapshot(adMob: AdMobData(
            currency: account.currency, timeZone: account.timeZone, apps: apps, days: days, detail: detail
        ), settledThrough: Self.yesterday(now(), in: account.timeZone)
            .addingTimeInterval(-86400 * Double(Self.lateDays)))
    }

    /// The entered account, or the sign-in's only one.
    func readableAccount() async throws -> AdMobClient.Account {
        let accounts = try await client.accounts()
        if let publisherID {
            guard let match = accounts.first(where: { $0.publisherID == publisherID }) else {
                throw Self.unknownPublisher(publisherID)
            }
            return match
        }
        guard let first = accounts.first else { throw Self.noAccount }
        guard accounts.count == 1 else { throw Self.severalAccounts }
        return first
    }

    /// The estimated earnings and impressions per app and day.
    func dayRows(_ account: AdMobClient.Account) async throws -> [AdMobDayRow] {
        try await rows(account, keptIn: adDays, rangeDays: Self.dayCount, day: \.day) { start, end in
            try await client.report(publisherID: account.publisherID, start: start, end: end)
        }
    }

    /// The last `dayCount` days ending yesterday in the account's reporting time zone: a report per `rangeDays`
    /// days, oldest first, from the oldest day not in `cache`. A range's final days are kept as soon as it is
    /// read, so after a failure the next sync goes on there. The newest `lateDays` are never kept as final, so
    /// they are always asked again.
    func rows<Row: Sendable>(
        _ account: AdMobClient.Account, keptIn cache: DayCache<Row>, rangeDays: Int, day rowDay: (Row) -> Date,
        report: (_ start: Date, _ end: Date) async throws -> [Row]
    ) async throws -> [Row] {
        let days = UTCDays.days(Self.dayCount, endingAt: Self.yesterday(now(), in: account.timeZone))
        var known: [Date: [Row]] = [:]
        for day in days {
            known[day] = await cache.rows(for: day)
        }
        let first = days.firstIndex { known[$0] == nil } ?? days.count
        for start in stride(from: first, to: days.count, by: rangeDays) {
            let range = start ..< min(start + rangeDays, days.count)
            let read = try await Dictionary(grouping: report(days[start], days[range.upperBound - 1]), by: rowDay)
            for index in range {
                let day = days[index], rows = read[day] ?? []
                known[day] = rows
                if index < days.count - Self.lateDays {
                    await cache.store(rows, for: day)
                }
            }
        }
        return days.flatMap { known[$0] ?? [] }
    }

    /// Yesterday in `timeZone` (AdMob's reporting time zone), as the UTC start of a day with that date.
    static func yesterday(_ now: Date, in timeZone: String) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZone) ?? TimeZone(identifier: "America/Los_Angeles") ?? .gmt
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        let today = UTCDays.calendar.date(from: parts) ?? UTCDays.start(of: now)
        return today.addingTimeInterval(-86400)
    }

    static let noAccount = SourceFailure("This Google account has no AdMob account. Sign in with the account "
        + "that can see your AdMob apps.")

    static let severalAccounts = SourceFailure("This Google account can see more than one AdMob account. Enter "
        + "the Publisher ID of the one to show; it is in AdMob › Settings › Account.")

    static func unknownPublisher(_ id: String) -> SourceFailure {
        SourceFailure("This Google account cannot see the AdMob account \(id). Check the Publisher ID in AdMob › "
            + "Settings › Account, or leave it empty.")
    }

    fileprivate static func credentials(_ secret: Data, signedIn: Bool) throws -> AdMobCredentials {
        guard let credentials = try? JSONDecoder().decode(AdMobCredentials.self, from: secret),
              !signedIn || credentials.refreshToken != nil
        else { throw SourceError.invalidKey }
        return credentials
    }

    private static func encoded(_ credentials: AdMobCredentials) throws -> Data {
        guard let data = try? JSONEncoder().encode(credentials) else { throw SourceError.invalidKey }
        return data
    }
}

// MARK: - Editing and the kept days

public extension AdMobConnector {
    /// The client id (shown, not changed) and the publisher id. Never the client secret or a token.
    static func currentValues(from secret: Data) throws -> [String: String] {
        let credentials = try credentials(secret, signedIn: true)
        var values = ["clientID": credentials.clientID]
        values["publisherID"] = credentials.publisherID
        return values
    }

    /// The same client and sign-in with the publisher id from `fields`; an empty one uses the only account.
    static func secret(updating secret: Data, with fields: [String: String]) throws -> Data {
        let old = try credentials(secret, signedIn: true)
        return try encoded(AdMobCredentials(
            clientID: old.clientID, clientSecret: old.clientSecret, refreshToken: old.refreshToken,
            publisherID: fields["publisherID"]
        ))
    }

    func cache() async -> ConnectorCache? {
        let horizon = ConnectorCache.horizon(now())
        await adDays.prune(before: horizon)
        let detailHorizon = Self.detailHorizon(now())
        await adCountryDays.prune(before: detailHorizon)
        await adUnitDays.prune(before: detailHorizon)
        return await ConnectorCache(
            adDays: adDays.all(), adCountryDays: adCountryDays.all(), adUnitDays: adUnitDays.all()
        )
    }

    func seed(_ cache: ConnectorCache) async {
        let horizon = ConnectorCache.horizon(now())
        await adDays.seed((cache.adDays ?? [:]).filter { $0.key >= horizon })
        let detailHorizon = Self.detailHorizon(now())
        await adCountryDays.seed((cache.adCountryDays ?? [:]).filter { $0.key >= detailHorizon })
        await adUnitDays.seed((cache.adUnitDays ?? [:]).filter { $0.key >= detailHorizon })
    }

    /// The first day of the detail kept. Its rows are many, so it is kept only for the days a sync reads, not as
    /// long as the others. The account's time zone is not known here: this is the start of the days read where
    /// yesterday is the earliest, so elsewhere a day or two more is kept.
    private static func detailHorizon(_ now: Date) -> Date {
        UTCDays.start(of: now).addingTimeInterval(-86400 * Double(dayCount + 1))
    }

    /// The days carry over only when the publisher id did not change: another account has other apps.
    func adopt(_ previous: any SourceConnector) async {
        guard let previous = previous as? Self, previous.publisherID == publisherID,
              let cache = await previous.cache()
        else { return }
        await seed(cache)
    }
}

extension AdMobConnector: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "AdMobConnector(\(account))"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: ["account": account], displayStyle: .struct)
    }
}
