import DuostoreCore
import Foundation

/// Client for RevenueCat's REST API v2: three reads, the key's projects, one project's overview metrics and its daily
/// charts. It never writes. It maps HTTP statuses and decoding failures to `SourceError`; transport failures are
/// already mapped by the transport. No response body reaches an error or a log.
struct RevenueCatClient: Sendable {
    /// The currency the amounts are asked in; the store converts them to the display currency.
    static let currency = "USD"
    /// The longest range, so a daily series goes back as far as the range does.
    static let chartDays = 31

    private let apiKey: String
    private let transport: any HTTPTransport
    let baseURL: URL

    init(
        apiKey: String,
        transport: any HTTPTransport,
        // swiftlint:disable:next force_unwrapping
        baseURL: URL = URL(string: "https://api.revenuecat.com")!
    ) {
        self.apiKey = apiKey
        self.transport = transport
        self.baseURL = baseURL
    }

    /// The first `limit` projects the key can read, and whether there are more. No further page is asked
    /// for: Duostore needs to know only whether there is exactly one.
    func projects(limit: Int) async throws -> (projects: [RCProject], more: Bool) {
        let data = try await get("/v2/projects", query: [URLQueryItem(name: "limit", value: String(limit))])
        guard let list = try? JSONDecoder().decode(RCProjectList.self, from: data),
              list.items.allSatisfy({ RevenueCatCredentials.isProjectID($0.id) })
        else { throw SourceError.badResponse }
        let more = list.nextPage.map { !$0.isEmpty } ?? false
        return (list.items, more)
    }

    /// The project's overview metrics, amounts in `currency`.
    func overview(projectID: String) async throws -> RCOverview {
        guard RevenueCatCredentials.isProjectID(projectID) else { throw SourceError.badResponse }
        let data = try await get(
            "/v2/projects/\(projectID)/metrics/overview",
            query: [URLQueryItem(name: "currency", value: Self.currency)]
        )
        guard let overview = try? JSONDecoder().decode(RCOverview.self, from: data) else {
            throw SourceError.badResponse
        }
        return overview
    }

    /// One daily chart: the 31 days ending yesterday (UTC), amounts in `currency`. RevenueCat does not document
    /// whether the end date is included, so today is asked for and left out.
    func chart(_ name: RCChartName, projectID: String, now: Date) async throws -> RevenueCatChart {
        guard RevenueCatCredentials.isProjectID(projectID) else { throw SourceError.badResponse }
        let today = UTCDays.start(of: now)
        let start = today.addingTimeInterval(-Double(Self.chartDays) * 86400)
        let text = { (day: Date) in day.formatted(.iso8601.year().month().day()) }
        let data = try await get("/v2/projects/\(projectID)/charts/\(name.rawValue)", query: [
            URLQueryItem(name: "start_date", value: text(start)),
            URLQueryItem(name: "end_date", value: text(today)),
            // RevenueCat's id of "day".
            URLQueryItem(name: "resolution", value: "0"),
            URLQueryItem(name: "currency", value: Self.currency)
        ])
        guard let chart = try? JSONDecoder().decode(RCChart.self, from: data) else { throw SourceError.badResponse }
        return try chart.days(name, from: start, until: today)
    }

    /// `path` holds only checked ids, so it is used as it is.
    private func get(_ path: String, query: [URLQueryItem]) async throws -> Data {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw SourceError.badResponse
        }
        components.percentEncodedPath = path
        components.queryItems = query
        guard let url = components.url else { throw SourceError.badResponse }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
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
}
