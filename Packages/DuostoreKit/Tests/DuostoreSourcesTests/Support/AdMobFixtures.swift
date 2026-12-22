import DuostoreCore
@testable import DuostoreSources
import Foundation

/// Hand-written AdMob API and Google token answers with invented values. Token- and secret-like strings are
/// put together at run time.
enum AdMobFixtures {
    static let clientID = "1234567890-abc123.apps.googleusercontent.com"
    static let clientSecret = ["invented", "client", "secret"].joined(separator: "-")
    static let refreshToken = ["invented", "refresh", "token"].joined(separator: "-")
    static let accessToken = ["invented", "access", "token"].joined(separator: "-")
    static let publisher = "pub-1234567890123456"
    static let iosAdApp = "ca-app-pub-1234567890123456~1111111111"
    static let androidAdApp = "ca-app-pub-1234567890123456~2222222222"
    static let manualAdApp = "ca-app-pub-1234567890123456~3333333333"
    static let tokenPath = "/token"
    static let accountsPath = "/v1/accounts"
    static let appsPath = "/v1/accounts/\(publisher)/apps"
    static let reportPath = "/v1/accounts/\(publisher)/networkReport:generate"
    static let adUnitsPath = "/v1/accounts/\(publisher)/adUnits"
    static let bannerUnit = "ca-app-pub-1234567890123456/1111111111"

    static func fields(publisherID: String? = nil) -> [String: String] {
        var fields = ["clientID": clientID, "clientSecret": clientSecret]
        fields["publisherID"] = publisherID
        return fields
    }

    /// The Keychain item after a sign-in.
    static func secret(publisherID: String? = nil) throws -> Data {
        try JSONEncoder().encode(AdMobCredentials(
            clientID: clientID, clientSecret: clientSecret, refreshToken: refreshToken, publisherID: publisherID
        ))
    }

    static func data(_ value: Any) -> Data {
        (try? JSONSerialization.data(withJSONObject: value)) ?? Data()
    }

    static func tokenBody(refresh: Bool = false) -> Data {
        var body: [String: Any] = ["access_token": accessToken, "expires_in": 3599, "token_type": "Bearer"]
        body["refresh_token"] = refresh ? refreshToken : nil
        return data(body)
    }

    static func errorBody(_ code: String) -> Data {
        data(["error": code, "error_description": "Invented description that must not be shown."])
    }

    static func accounts(_ ids: [String] = [publisher], timeZone: String = "America/Los_Angeles") -> Data {
        data(["account": ids.map {
            ["name": "accounts/\($0)", "publisherId": $0, "currencyCode": "EUR", "reportingTimeZone": timeZone]
        }])
    }

    /// An iOS app linked to App Store id `iosStoreID`, an Android app linked to `package` and a manual app.
    static func apps(iosStoreID: String = "6400000201", package: String = "com.example.play") -> Data {
        data(["apps": [
            ["name": "accounts/\(publisher)/apps/1", "appId": iosAdApp, "platform": "IOS",
             "linkedAppInfo": ["appStoreId": iosStoreID, "displayName": "Invented iOS"]],
            ["name": "accounts/\(publisher)/apps/2", "appId": androidAdApp, "platform": "ANDROID",
             "linkedAppInfo": ["appStoreId": package, "displayName": "Invented Android"]],
            ["name": "accounts/\(publisher)/apps/3", "appId": manualAdApp, "platform": "ANDROID",
             "manualAppInfo": ["displayName": "Invented manual"]]
        ]])
    }

    /// One row: micros as a string when `stringMicros`, as a number otherwise; impressions as a string.
    static func row(_ day: String, _ app: String, micros: Int, impressions: Int, stringMicros: Bool = true) -> Any {
        [
            "row": [
                "dimensionValues": ["DATE": ["value": day], "APP": ["value": app, "displayLabel": "Invented"]],
                "metricValues": [
                    "ESTIMATED_EARNINGS": ["microsValue": stringMicros ? String(micros) as Any : micros as Any],
                    "IMPRESSIONS": ["integerValue": String(impressions)]
                ]
            ]
        ]
    }

    /// One row of a detail report: `dimensions` beside DATE and APP, with every metric; counts as strings.
    static func detailRow(
        _ day: String, _ app: String, _ dimensions: [String: String], micros: Int = 1_000_000,
        counts: [String: Int] = ["IMPRESSIONS": 1000, "CLICKS": 20, "AD_REQUESTS": 1600, "MATCHED_REQUESTS": 1200]
    ) -> Any {
        var metrics: [String: Any] = counts.mapValues { ["integerValue": String($0)] }
        metrics["ESTIMATED_EARNINGS"] = ["microsValue": String(micros)]
        let all = dimensions.merging(["DATE": day, "APP": app]) { current, _ in current }
        return ["row": ["dimensionValues": all.mapValues { ["value": $0] }, "metricValues": metrics]]
    }

    /// One banner unit with a name.
    static func adUnits() -> Data {
        data(["adUnits": [
            ["name": "accounts/\(publisher)/adUnits/1", "adUnitId": bannerUnit, "appId": iosAdApp,
             "displayName": "Invented banner", "adFormat": "BANNER", "adTypes": ["RICH_MEDIA"]]
        ]])
    }

    /// A report stream: header, `rows`, footer. The footer's count is that of `rows` unless `footer` is given.
    static func report(_ rows: [Any], footer: [String: String]? = nil) -> Data {
        let header: Any = ["header": [
            "dateRange": ["startDate": ["year": 2026, "month": 10, "day": 1],
                          "endDate": ["year": 2026, "month": 11, "day": 30]],
            "localizationSettings": ["currencyCode": "EUR"], "reportingTimeZone": "America/Los_Angeles"
        ]]
        let end: Any = ["footer": footer ?? ["matchingRowCount": String(rows.count)]]
        return data([header] + rows + [end])
    }

    /// One whole sync: a token, the accounts, the apps, the day report, then the detail.
    static func scriptSync(
        _ transport: ScriptedTransport, report rows: [Any] = [], countries: [Any] = [], units: [Any] = [],
        apps: Data = apps()
    ) {
        transport.enqueue(path: tokenPath, body: tokenBody())
        transport.enqueue(path: accountsPath, body: accounts())
        transport.enqueue(path: appsPath, body: apps)
        transport.enqueue(path: reportPath, body: report(rows))
        scriptDetail(transport, countries: countries, units: units)
    }

    /// The weekly ranges of a first read of 62 days.
    static let firstReadRanges = 9

    /// The country reports, the ad unit reports and the ad units' names. Each report is asked for in `ranges`
    /// ranges; the rows are in the newest one.
    static func scriptDetail(
        _ transport: ScriptedTransport, countries: [Any] = [], units: [Any] = [], ranges: Int = firstReadRanges
    ) {
        for rows in [countries, units] {
            scriptEmptyRanges(transport, ranges - 1)
            transport.enqueue(path: reportPath, body: report(rows))
        }
        transport.enqueue(path: adUnitsPath, body: adUnits())
    }

    static func scriptEmptyRanges(_ transport: ScriptedTransport, _ count: Int) {
        for _ in 0 ..< count {
            transport.enqueue(path: reportPath, body: report([]))
        }
    }

    /// The `reportSpec` of each network report asked for, in order.
    static func reportSpecs(_ transport: ScriptedTransport) -> [AdMobReportSpec] {
        transport.requests.filter { $0.url?.path == reportPath }.compactMap { request in
            try? JSONDecoder().decode([String: AdMobReportSpec].self, from: request.httpBody ?? Data())["reportSpec"]
        }
    }

    /// The form-encoded fields of a request body.
    static func form(_ request: URLRequest) -> [String: String] {
        let text = String(bytes: request.httpBody ?? Data(), encoding: .utf8) ?? ""
        var fields: [String: String] = [:]
        for pair in text.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            fields[parts[0]] = parts.count > 1 ? parts[1].removingPercentEncoding : ""
        }
        return fields
    }
}

/// What a network report request asks for.
struct AdMobReportSpec: Decodable {
    struct Range: Decodable {
        let startDate: [String: Int]
        let endDate: [String: Int]
    }

    let dateRange: Range
    let dimensions: [String]
    let metrics: [String]
    let maxReportRows: Int

    /// "20261001-20261007".
    var days: String {
        [dateRange.startDate, dateRange.endDate].map { day in
            String(format: "%04d%02d%02d", day["year"] ?? 0, day["month"] ?? 0, day["day"] ?? 0)
        }.joined(separator: "-")
    }
}

/// A receiver that answers at once, never opening a socket.
final class ScriptedReceiver: RedirectReceiver, @unchecked Sendable {
    let redirectURI = "http://127.0.0.1:50123"
    let state: String
    private let answer: Result<String, any Error>
    private let lock = NSLock()
    private var stopped = false

    init(state: String, answer: Result<String, any Error>) {
        self.state = state
        self.answer = answer
    }

    var isStopped: Bool {
        lock.withLock { stopped }
    }

    func code() async throws -> String {
        try answer.get()
    }

    func stop() {
        lock.withLock { stopped = true }
    }
}

/// A browser sign-in that records the page it would open and answers through a `ScriptedReceiver`.
final class ScriptedBrowser: @unchecked Sendable {
    private let lock = NSLock()
    private var opened: [URL] = []
    private var receivers: [ScriptedReceiver] = []
    let answer: Result<String, any Error>

    init(answer: Result<String, any Error> = .success("invented-code")) {
        self.answer = answer
    }

    var pages: [URL] {
        lock.withLock { opened }
    }

    var lastReceiver: ScriptedReceiver? {
        lock.withLock { receivers.last }
    }

    var signIn: BrowserSignIn {
        BrowserSignIn(
            open: { [self] url in lock.withLock { opened.append(url) } },
            receiver: { [self] state in
                let receiver = ScriptedReceiver(state: state, answer: answer)
                lock.withLock { receivers.append(receiver) }
                return receiver
            }
        )
    }
}
