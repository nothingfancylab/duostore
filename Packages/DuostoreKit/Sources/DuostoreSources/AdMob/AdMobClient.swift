import DuostoreCore
import Foundation

/// Client for the AdMob API v1: the accounts the sign-in can read, an account's apps and ad units, and its
/// network report. Only reads. An access token the API refuses (401) is refreshed once and the request sent again. It
/// maps
/// statuses and decoding failures to `SourceError`; no response body reaches an error or a log.
struct AdMobClient: Sendable {
    static let scope = "https://www.googleapis.com/auth/admob.readonly"
    /// Following pages past this many is a failure, so a looping server cannot hold a sync.
    private static let maxPages = 20

    /// One account the sign-in can read.
    struct Account: Equatable {
        let publisherID: String
        let currency: String
        let timeZone: String
    }

    /// What a detail report is split by; the raw value is the dimension that gives a row its key.
    enum DetailDimension: String {
        case country = "COUNTRY"
        case adUnit = "AD_UNIT"

        /// AD_UNIT adds the APP dimension to the rows by itself.
        var dimensions: [String] {
            switch self {
            case .country: ["DATE", "APP", rawValue]
            case .adUnit: ["DATE", rawValue, "FORMAT"]
            }
        }
    }

    let tokens: GoogleOAuthTokens
    let transport: any HTTPTransport
    // swiftlint:disable:next force_unwrapping
    var baseURL = URL(string: "https://admob.googleapis.com")!

    func accounts() async throws -> [Account] {
        try await pages("/v1/accounts", key: AccountsPage.self).compactMap { account in
            guard let id = account.publisherId, AdMobCredentials.isPublisherID(id) else { return nil }
            return Account(publisherID: id, currency: account.currencyCode ?? "USD",
                           timeZone: account.reportingTimeZone ?? "America/Los_Angeles")
        }
    }

    func apps(publisherID: String) async throws -> [AdMobApp] {
        try await pages("/v1/accounts/\(checked(publisherID))/apps", key: AppsPage.self).compactMap { app in
            guard let id = app.appId, !id.isEmpty else { return nil }
            let name = app.linkedAppInfo?.displayName.flatMap { $0.isEmpty ? nil : $0 }
                ?? app.manualAppInfo?.displayName ?? ""
            return AdMobApp(appID: id, name: name, platform: app.platform ?? "", storeID: app.linkedAppInfo?.appStoreId)
        }
    }

    /// The account's ad units, for their names.
    func adUnits(publisherID: String) async throws -> [AdMobUnit] {
        try await pages("/v1/accounts/\(checked(publisherID))/adUnits", key: AdUnitsPage.self).compactMap { unit in
            guard let id = unit.adUnitId, !id.isEmpty else { return nil }
            return AdMobUnit(id: id, appID: unit.appId ?? "", name: unit.displayName ?? "", format: unit.adFormat ?? "")
        }
    }

    /// Estimated earnings and impressions per day and app from `start` through `end` (UTC starts of the
    /// account's reporting days, both included).
    func report(publisherID: String, start: Date, end: Date) async throws -> [AdMobDayRow] {
        try await networkReport(
            publisherID: publisherID, start: start, end: end, dimensions: ["DATE", "APP"],
            metrics: ["ESTIMATED_EARNINGS", "IMPRESSIONS"]
        ).compactMap(\.row).map(Self.dayRow)
    }

    /// The estimates with clicks and requests per day, app and `dimension`, over the same days as `report`. A
    /// report AdMob cut at its row limit is a bad response: its sums would be too small without saying so.
    func detailReport(
        publisherID: String, _ dimension: DetailDimension, start: Date, end: Date
    ) async throws -> [AdMobDetailRow] {
        let items = try await networkReport(
            publisherID: publisherID, start: start, end: end, dimensions: dimension.dimensions,
            metrics: ["ESTIMATED_EARNINGS", "IMPRESSIONS", "CLICKS", "AD_REQUESTS", "MATCHED_REQUESTS"]
        )
        let rows = items.compactMap(\.row)
        let matching = items.compactMap { $0.footer?.matchingRowCount?.value }.max() ?? 0
        guard Double(rows.count) >= matching else { throw SourceError.badResponse }
        return try rows.map { try Self.detailRow($0, dimension) }
    }

    static func dayRow(_ row: ReportRow) throws -> AdMobDayRow {
        let (day, app) = try dayAndApp(row)
        return try AdMobDayRow(day: day, appID: app, earningsMicros: earningsMicros(row),
                               impressions: count("IMPRESSIONS", row))
    }

    /// A row without its country or ad unit is kept under an empty key, so the sums stay complete.
    static func detailRow(_ row: ReportRow, _ dimension: DetailDimension) throws -> AdMobDetailRow {
        let (day, app) = try dayAndApp(row)
        return try AdMobDetailRow(
            day: day, appID: app, key: row.dimensionValues?[dimension.rawValue]?.value ?? "",
            format: row.dimensionValues?["FORMAT"]?.value, earningsMicros: earningsMicros(row),
            impressions: count("IMPRESSIONS", row), clicks: count("CLICKS", row),
            requests: count("AD_REQUESTS", row), matched: count("MATCHED_REQUESTS", row)
        )
    }

    private static func dayAndApp(_ row: ReportRow) throws -> (Date, String) {
        guard let text = row.dimensionValues?["DATE"]?.value, let day = FirebaseAnalyticsConnector.day(text),
              let app = row.dimensionValues?["APP"]?.value, !app.isEmpty
        else { throw SourceError.badResponse }
        return (day, app)
    }

    /// A metric without a value is left out of the row: none that day.
    private static func earningsMicros(_ row: ReportRow) throws -> Int64 {
        let micros = row.metricValues?["ESTIMATED_EARNINGS"]?.microsValue?.value ?? 0
        guard micros.isFinite, abs(micros) < 9e18 else { throw SourceError.badResponse }
        return Int64(micros)
    }

    /// A metric without a value is left out of the row: none that day.
    private static func count(_ metric: String, _ row: ReportRow) throws -> Double {
        let count = row.metricValues?[metric]?.integerValue?.value ?? 0
        guard count.isFinite else { throw SourceError.badResponse }
        return count
    }

    // MARK: - Requests

    private func networkReport(
        publisherID: String, start: Date, end: Date, dimensions: [String], metrics: [String]
    ) async throws -> [ReportItem] {
        let body = ReportRequest(reportSpec: .init(
            dateRange: .init(startDate: .init(start), endDate: .init(end)),
            dimensions: dimensions, metrics: metrics, maxReportRows: 100_000
        ))
        var request = try URLRequest(url: url("/v1/accounts/\(checked(publisherID))/networkReport:generate"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(body)
        let data = try await send(request)
        guard let items = try? JSONDecoder().decode([ReportItem].self, from: data) else {
            throw SourceError.badResponse
        }
        return items
    }

    /// Every page of a list, following `nextPageToken`.
    private func pages<Page: ListPage>(_ path: String, key _: Page.Type) async throws -> [Page.Item] {
        var items: [Page.Item] = []
        var token: String?
        var seen: Set<String> = []
        for _ in 0 ..< Self.maxPages {
            var components = try URLComponents(url: url(path), resolvingAgainstBaseURL: false)
            components?.queryItems = [URLQueryItem(name: "pageSize", value: "1000")]
                + (token.map { [URLQueryItem(name: "pageToken", value: $0)] } ?? [])
            guard let url = components?.url else { throw SourceError.badResponse }
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            let data = try await send(request)
            guard let page = try? JSONDecoder().decode(Page.self, from: data) else {
                throw SourceError.badResponse
            }
            items += page.items
            guard let next = page.nextPageToken, !next.isEmpty else { return items }
            guard seen.insert(next).inserted else { throw SourceError.badResponse }
            token = next
        }
        throw SourceError.badResponse
    }

    /// The publisher id is checked to be "pub-" and digits, so it cannot change the path.
    private func checked(_ publisherID: String) throws -> String {
        guard AdMobCredentials.isPublisherID(publisherID) else { throw SourceError.badResponse }
        return publisherID
    }

    private func url(_ path: String) throws -> URL {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw SourceError.badResponse
        }
        components.percentEncodedPath = path
        guard let url = components.url else { throw SourceError.badResponse }
        return url
    }

    /// Authorises and sends one request; a 401 refreshes the access token and sends it once more.
    private func send(_ request: URLRequest) async throws -> Data {
        var (data, response) = try await authorised(request)
        if response.statusCode == 401 {
            await tokens.invalidate()
            (data, response) = try await authorised(request)
        }
        switch response.statusCode {
        case 200 ..< 300:
            return data
        case 401:
            throw SourceError.unauthorized
        case 403:
            throw SourceError.forbidden
        case 429:
            throw SourceError.rateLimited(retryAfter: ASCClient.retryAfter(response))
        default:
            throw SourceError.http(status: response.statusCode, code: nil)
        }
    }

    private func authorised(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var request = request
        try await request.setValue("Bearer \(tokens.token())", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await transport.send(request)
    }
}

// MARK: - Wire format

protocol ListPage: Decodable {
    associatedtype Item: Decodable
    var items: [Item] { get }
    var nextPageToken: String? { get }
}

struct AccountsPage: ListPage {
    struct Account: Decodable {
        let publisherId: String?
        let currencyCode: String?
        let reportingTimeZone: String?
    }

    let account: [Account]?
    let nextPageToken: String?

    var items: [Account] {
        account ?? []
    }
}

struct AppsPage: ListPage {
    struct App: Decodable {
        let appId: String?
        let platform: String?
        let linkedAppInfo: LinkedAppInfo?
        let manualAppInfo: ManualAppInfo?
    }

    let apps: [App]?
    let nextPageToken: String?

    var items: [App] {
        apps ?? []
    }
}

struct AdUnitsPage: ListPage {
    struct AdUnit: Decodable {
        let adUnitId: String?
        let appId: String?
        let displayName: String?
        let adFormat: String?
    }

    let adUnits: [AdUnit]?
    let nextPageToken: String?

    var items: [AdUnit] {
        adUnits ?? []
    }
}

/// A store-linked app's App Store id or package name, and its name in the store.
struct LinkedAppInfo: Decodable {
    let appStoreId: String?
    let displayName: String?
}

struct ManualAppInfo: Decodable {
    let displayName: String?
}

struct ReportRequest: Encodable {
    struct Range: Encodable {
        let startDate: Day
        let endDate: Day
    }

    struct Spec: Encodable {
        let dateRange: Range
        let dimensions: [String]
        let metrics: [String]
        let maxReportRows: Int
    }

    /// A day as AdMob's `Date` message: year, month and day.
    struct Day: Encodable {
        let year: Int
        let month: Int
        let day: Int

        init(_ date: Date) {
            let parts = UTCDays.calendar.dateComponents([.year, .month, .day], from: date)
            year = parts.year ?? 0
            month = parts.month ?? 0
            day = parts.day ?? 0
        }
    }

    let reportSpec: Spec
}

/// One element of the report's JSON array: a header, a row or a footer.
struct ReportItem: Decodable {
    struct Footer: Decodable {
        /// How many rows match the request; more than the report holds when it was cut.
        let matchingRowCount: FlexibleNumber?
    }

    let row: ReportRow?
    let footer: Footer?
}

struct ReportRow: Decodable {
    struct Dimension: Decodable {
        let value: String?
    }

    struct Metric: Decodable {
        let microsValue: FlexibleNumber?
        let integerValue: FlexibleNumber?
    }

    let dimensionValues: [String: Dimension]?
    let metricValues: [String: Metric]?
}

/// An int64 that Google's JSON sends as a string, or sometimes as a number.
struct FlexibleNumber: Decodable {
    let value: Double

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Double.self) {
            value = number
        } else if let number = try Double(container.decode(String.self)) {
            value = number
        } else {
            throw SourceError.badResponse
        }
    }
}
