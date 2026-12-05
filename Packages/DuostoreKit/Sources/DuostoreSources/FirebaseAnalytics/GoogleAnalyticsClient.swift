import Foundation

/// Client for the Google Analytics Data API's `runReport` and the Admin API's list of data streams. Both only
/// read. It maps HTTP statuses and decoding failures to `SourceError`; no response body reaches an error or a log.
public struct GoogleAnalyticsClient: Sendable {
    static let scope = "https://www.googleapis.com/auth/analytics.readonly"
    /// Rows asked for per page; the Data API's default, well under its 250,000 maximum.
    static let pageSize = 10000
    /// Following pages past this many is a failure, so a looping server cannot hold a sync.
    private static let maxPages = 20

    /// One row of a report: the dimension values and the metric values, in the order asked for.
    struct Row: Equatable {
        let dimensions: [String]
        let metrics: [Double]
    }

    private let tokens: GooglePlayTokenSource
    private let transport: any HTTPTransport
    let dataURL: URL
    let adminURL: URL

    public init(
        tokens: GooglePlayTokenSource,
        transport: any HTTPTransport,
        // swiftlint:disable:next force_unwrapping
        dataURL: URL = URL(string: "https://analyticsdata.googleapis.com")!,
        // swiftlint:disable:next force_unwrapping
        adminURL: URL = URL(string: "https://analyticsadmin.googleapis.com")!
    ) {
        self.tokens = tokens
        self.transport = transport
        self.dataURL = dataURL
        self.adminURL = adminURL
    }

    /// Every row of one report over `start`...`end` ("YYYY-MM-DD", "yesterday" or "NdaysAgo", in the
    /// property's time zone), page by page. A row whose values do not match the headers fails the report.
    func report(
        property: String, start: String, end: String, dimensions: [String], metrics: [String], limit: Int = pageSize
    ) async throws -> [Row] {
        var rows: [Row] = []
        for page in 0 ..< Self.maxPages {
            let body = GARunReportRequest(
                dateRanges: [.init(startDate: start, endDate: end)],
                dimensions: dimensions.map { .init(name: $0) }, metrics: metrics.map { .init(name: $0) },
                limit: String(limit), offset: String(page * limit)
            )
            var request = try URLRequest(url: url(dataURL, "/v1beta/properties/\(property):runReport", property))
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONEncoder().encode(body)
            let data = try await send(request)
            guard let response = try? JSONDecoder().decode(GARunReportResponse.self, from: data),
                  (response.dimensionHeaders ?? []).map(\.name) == dimensions,
                  (response.metricHeaders ?? []).map(\.name) == metrics
            else { throw SourceError.badResponse }
            let pageRows = response.rows ?? []
            for row in pageRows {
                try rows.append(Self.row(row, dimensions: dimensions.count, metrics: metrics.count))
            }
            guard limit == Self.pageSize, pageRows.count == limit, rows.count < response.rowCount ?? 0 else {
                return rows
            }
        }
        throw SourceError.badResponse
    }

    /// The property's data streams with what each measures.
    func streams(property: String) async throws -> [AnalyticsStream] {
        var streams: [AnalyticsStream] = []
        var token: String?
        var seen: Set<String> = []
        for _ in 0 ..< Self.maxPages {
            var components = try URLComponents(
                url: url(adminURL, "/v1beta/properties/\(property)/dataStreams", property),
                resolvingAgainstBaseURL: false
            )
            components?.queryItems = [URLQueryItem(name: "pageSize", value: "200")]
                + (token.map { [URLQueryItem(name: "pageToken", value: $0)] } ?? [])
            guard let url = components?.url else { throw SourceError.badResponse }
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            let data = try await send(request)
            guard let page = try? JSONDecoder().decode(GADataStreamsPage.self, from: data) else {
                throw SourceError.badResponse
            }
            streams += (page.dataStreams ?? []).compactMap(\.stream)
            guard let next = page.nextPageToken, !next.isEmpty else { return streams }
            guard seen.insert(next).inserted else { throw SourceError.badResponse }
            token = next
        }
        throw SourceError.badResponse
    }

    // MARK: - Requests

    /// The property id is checked to be digits only, so it cannot change the path.
    private func url(_ base: URL, _ path: String, _ property: String) throws -> URL {
        guard FirebaseAnalyticsCredentials.isPropertyID(property),
              var components = URLComponents(url: base, resolvingAgainstBaseURL: false)
        else { throw SourceError.badResponse }
        components.percentEncodedPath = path
        guard let url = components.url else { throw SourceError.badResponse }
        return url
    }

    /// Authorises and sends one request; a status outside 200...299 becomes a `SourceError`.
    private func send(_ request: URLRequest) async throws -> Data {
        var request = request
        try await request.setValue("Bearer \(tokens.token())", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await transport.send(request)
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

    private static func row(_ row: GARow, dimensions: Int, metrics: Int) throws -> Row {
        let names = (row.dimensionValues ?? []).map { $0.value ?? "" }
        let values = (row.metricValues ?? []).map { $0.value.flatMap(Double.init) }
        guard names.count == dimensions, values.count == metrics else { throw SourceError.badResponse }
        let numbers = values.compactMap(\.self).filter(\.isFinite)
        guard numbers.count == metrics else { throw SourceError.badResponse }
        return Row(dimensions: names, metrics: numbers)
    }
}

// MARK: - Wire format

struct GARunReportRequest: Encodable {
    struct DateRange: Encodable {
        let startDate: String
        let endDate: String
    }

    struct Name: Encodable {
        let name: String
    }

    let dateRanges: [DateRange]
    let dimensions: [Name]
    let metrics: [Name]
    /// int64 values are strings in Google's JSON.
    let limit: String
    let offset: String
}

struct GARunReportResponse: Decodable {
    struct Header: Decodable {
        let name: String
    }

    let dimensionHeaders: [Header]?
    let metricHeaders: [Header]?
    let rows: [GARow]?
    let rowCount: Int?
}

struct GARow: Decodable {
    struct Value: Decodable {
        let value: String?
    }

    let dimensionValues: [Value]?
    let metricValues: [Value]?
}

struct GADataStreamsPage: Decodable {
    let dataStreams: [GADataStream]?
    let nextPageToken: String?
}

struct GADataStream: Decodable {
    struct IOS: Decodable {
        let bundleId: String?
    }

    struct Android: Decodable {
        let packageName: String?
    }

    /// "properties/{property}/dataStreams/{stream}".
    let name: String?
    let type: String?
    let displayName: String?
    let iosAppStreamData: IOS?
    let androidAppStreamData: Android?

    /// The stream with the platform named as the Data API names it; nil without an id.
    var stream: AnalyticsStream? {
        guard let id = name?.split(separator: "/").last.map(String.init), !id.isEmpty else { return nil }
        let (platform, appID): (String, String?) = switch type {
        case "IOS_APP_DATA_STREAM": ("iOS", iosAppStreamData?.bundleId)
        case "ANDROID_APP_DATA_STREAM": ("Android", androidAppStreamData?.packageName)
        default: ("web", nil)
        }
        return AnalyticsStream(id: id, name: displayName ?? "", platform: platform, appID: appID)
    }
}
