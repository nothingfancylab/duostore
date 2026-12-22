import DuostoreCore
import Foundation

/// Client for the Google Play Developer Reporting API's crash and ANR rates per day. It only reads. It is an API of
/// its own, with its own scope, and signs in on its own, so that a project without it keeps everything else. No
/// response body reaches an error or a log.
struct PlayVitalsClient: Sendable {
    static let scope = "https://www.googleapis.com/auth/playdeveloperreporting"
    /// The longest range, so a daily series goes back as far as the range does.
    static let dayCount = 31
    /// Following `nextPageToken` past this many pages is a failure, so a looping server cannot hold a sync.
    private static let maxPages = 20
    private static let daily = "DAILY"

    /// One of Google's metric sets: its name, the day's own rate and the rate over 28 days.
    private struct MetricSet {
        let name: String
        let rate: String
        let rate28Day: String
    }

    private static let crashes = MetricSet(
        name: "crashRateMetricSet", rate: "userPerceivedCrashRate", rate28Day: "userPerceivedCrashRate28dUserWeighted"
    )
    private static let anrs = MetricSet(
        name: "anrRateMetricSet", rate: "userPerceivedAnrRate", rate28Day: "userPerceivedAnrRate28dUserWeighted"
    )

    private let tokens: GooglePlayTokenSource
    private let transport: any HTTPTransport
    private let baseURL: URL

    init(
        credentials: GooglePlayCredentials, transport: any HTTPTransport, now: @escaping @Sendable () -> Date,
        // swiftlint:disable:next force_unwrapping
        baseURL: URL = URL(string: "https://playdeveloperreporting.googleapis.com")!
    ) {
        tokens = GooglePlayTokenSource(
            account: credentials.serviceAccount, scope: Self.scope, transport: transport, now: now
        )
        self.transport = transport
        self.baseURL = baseURL
    }

    /// The rates of each package, one after the other. A refused or unreadable app becomes its state and leaves the
    /// others.
    func read(_ packages: [String]) async throws -> PlayVitals {
        var vitals = PlayVitals()
        for package in packages {
            try Task.checkCancellation()
            let (state, rows) = try await softRead {
                do {
                    return try await self.rows(package: package)
                } catch SourceError.unauthorized {
                    // The same key has just read the reviews, so it is this scope that Google refuses.
                    throw SourceError.forbidden
                }
            }
            vitals.apps.append(PlayVitalsApp(app: AppID(rawValue: package), state: state, rows: rows ?? []))
        }
        return vitals
    }

    /// The days with a rate, oldest first.
    func rows(package: String) async throws -> [PlayVitalsRow] {
        var byDay: [Date: PlayVitalsRow] = [:]
        for (day, values) in try await values(Self.crashes, package) {
            byDay[day, default: PlayVitalsRow(day: day)].crashRate = values[Self.crashes.rate]
            byDay[day]?.crashRate28Day = values[Self.crashes.rate28Day]
        }
        for (day, values) in try await values(Self.anrs, package) {
            byDay[day, default: PlayVitalsRow(day: day)].anrRate = values[Self.anrs.rate]
            byDay[day]?.anrRate28Day = values[Self.anrs.rate28Day]
        }
        return byDay.values.sorted { $0.day < $1.day }
    }

    /// The values of one metric set by day and metric, for the 31 days before the end Google names. Nothing when it
    /// names none, and no day without a value.
    private func values(_ set: MetricSet, _ package: String) async throws -> [Date: [String: Double]] {
        let info: PVMetricSet = try await send("GET", set.name, package)
        let newest = info.freshnessInfo?.freshnesses?.first { $0.aggregationPeriod == Self.daily }
        guard let end = try newest?.latestEndTime?.date() else { return [:] }
        let start = end.addingTimeInterval(-Double(Self.dayCount) * 86400)
        var query = PVQuery(
            timelineSpec: .init(aggregationPeriod: Self.daily, startTime: PVDateTime(start), endTime: PVDateTime(end)),
            metrics: [set.rate, set.rate28Day]
        )
        var result: [Date: [String: Double]] = [:]
        for _ in 0 ..< Self.maxPages {
            let page: PVPage = try await send("POST", set.name + ":query", package, body: query)
            for row in page.rows ?? [] {
                let values = try row.values(of: query.metrics)
                if !values.isEmpty { try result[row.startTime.date()] = values }
            }
            guard let next = page.nextPageToken, !next.isEmpty else { return result }
            guard next != query.pageToken else { throw SourceError.badResponse }
            query.pageToken = next
        }
        throw SourceError.badResponse
    }

    /// The package name is checked so it cannot change the path.
    private func send<Response: Decodable>(
        _ method: String, _ path: String, _ package: String, body: PVQuery? = nil
    ) async throws -> Response {
        guard GooglePlayCredentials.isPackageName(package),
              let url = URL(string: "/v1beta1/apps/\(package)/\(path)", relativeTo: baseURL)?.absoluteURL
        else { throw SourceError.badResponse }
        var request = URLRequest(url: url)
        request.httpMethod = method
        try await request.setValue("Bearer \(tokens.token())", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONEncoder().encode(body)
        }
        let (data, response) = try await transport.send(request)
        let checked = try GooglePlayClient.checked(data, response)
        guard let decoded = try? JSONDecoder().decode(Response.self, from: checked) else {
            throw SourceError.badResponse
        }
        return decoded
    }
}
