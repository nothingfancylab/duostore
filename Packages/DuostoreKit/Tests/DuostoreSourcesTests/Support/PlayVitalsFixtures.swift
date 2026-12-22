@testable import DuostoreSources
import Foundation

/// Invented answers of the Google Play Developer Reporting API.
enum PlayVitalsFixtures {
    static let crashSet = "crashRateMetricSet"
    static let anrSet = "anrRateMetricSet"
    static let crashRate = "userPerceivedCrashRate"
    static let crashRate28Day = "userPerceivedCrashRate28dUserWeighted"
    static let anrRate = "userPerceivedAnrRate"
    static let anrRate28Day = "userPerceivedAnrRate28dUserWeighted"

    static func path(_ set: String, _ package: String = "com.example.app") -> String {
        "/v1beta1/apps/\(package)/\(set)"
    }

    static func date(_ month: Int, _ day: Int) -> [String: Any] {
        ["year": 2026, "month": month, "day": day, "timeZone": ["id": "America/Los_Angeles"]]
    }

    /// The metric set with this DAILY end, and an HOURLY one that must not be used.
    static func freshness(daily end: [String: Any]?) -> Data {
        var list: [[String: Any]] = [["aggregationPeriod": "HOURLY", "latestEndTime": date(12, 24)]]
        if let end { list.append(["aggregationPeriod": "DAILY", "latestEndTime": end]) }
        return GooglePlayFixtures.data(["name": "invented", "freshnessInfo": ["freshnesses": list]])
    }

    /// `values` are the decimals as text; nil is a value Google wrote without its text.
    static func row(_ start: [String: Any], _ values: [String: String?]) -> [String: Any] {
        ["aggregationPeriod": "DAILY", "startTime": start, "metrics": values.map { metric, value in
            ["metric": metric, "decimalValue": value.map { ["value": $0] } ?? [:]] as [String: Any]
        }]
    }

    static func page(_ rows: [[String: Any]], next: String? = nil) -> Data {
        var object: [String: Any] = rows.isEmpty ? [:] : ["rows": rows]
        object["nextPageToken"] = next
        return GooglePlayFixtures.data(object)
    }

    /// One metric set whose newest day is Dec 18, with these rows.
    static func script(
        _ transport: ScriptedTransport, _ set: String, _ rows: [[String: Any]], package: String = "com.example.app"
    ) {
        transport.enqueue(path: path(set, package), body: freshness(daily: date(12, 19)))
        transport.enqueue(path: path(set, package) + ":query", body: page(rows))
    }

    /// No daily figures for `package`, so nothing is queried.
    static func scriptNoVitals(_ transport: ScriptedTransport, package: String = "com.example.app") {
        for set in [crashSet, anrSet] {
            transport.enqueue(path: path(set, package), body: freshness(daily: nil))
        }
    }
}
