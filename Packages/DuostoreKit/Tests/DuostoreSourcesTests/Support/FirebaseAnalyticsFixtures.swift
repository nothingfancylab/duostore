import DuostoreCore
@testable import DuostoreSources
import Foundation

/// Invented Firebase Analytics values: a property with an iOS, an Android and a web stream.
enum FirebaseAnalyticsFixtures {
    static let property = "123456789"
    static let reportPath = "/v1beta/properties/\(property):runReport"
    static let streamsPath = "/v1beta/properties/\(property)/dataStreams"
    static let iosStream = "1001"
    static let androidStream = "1002"
    static let webStream = "1003"

    static func fields(property: String = property) -> [String: String] {
        ["serviceAccountKey": GooglePlayFixtures.keyFile(), "propertyID": property]
    }

    static func secret(property: String = property) throws -> Data {
        try FirebaseAnalyticsConnector.secret(from: fields(property: property))
    }

    static func streams(bundleID: String = "example.app1", package: String = "com.example.app") -> Data {
        let base = "properties/\(property)/dataStreams/"
        return GooglePlayFixtures.data(["dataStreams": [
            ["name": base + iosStream, "type": "IOS_APP_DATA_STREAM", "displayName": "Example iOS",
             "iosAppStreamData": ["bundleId": bundleID, "firebaseAppId": "1:1:ios:1"]],
            ["name": base + androidStream, "type": "ANDROID_APP_DATA_STREAM", "displayName": "Example Android",
             "androidAppStreamData": ["packageName": package]],
            ["name": base + webStream, "type": "WEB_DATA_STREAM", "displayName": "Example web"]
        ]])
    }

    /// A report body with the headers of `dimensions` and `metrics`.
    static func report(_ dimensions: [String], _ metrics: [String], rows: [([String], [String])]) -> Data {
        GooglePlayFixtures.data([
            "dimensionHeaders": dimensions.map { ["name": $0] },
            "metricHeaders": metrics.map { ["name": $0, "type": "TYPE_INTEGER"] },
            "rows": rows.map { row in
                ["dimensionValues": row.0.map { ["value": $0] }, "metricValues": row.1.map { ["value": $0] }]
            },
            "rowCount": rows.count
        ])
    }

    /// The day report: the same figures for every stream on each of `days` ("YYYYMMDD").
    static func dayReport(_ days: [String], active: Int = 100) -> Data {
        let streams = [(iosStream, "iOS"), (androidStream, "Android"), (webStream, "web")]
        return report(
            FirebaseAnalyticsConnector.dayDimensions, FirebaseAnalyticsConnector.dayMetrics,
            rows: days.flatMap { day in
                streams.map { ([day, $0.0, $0.1], [String(active), "10", "150"]) }
            }
        )
    }

    /// The version report: on each app stream, 75 users on 1.0 and 25 on 0.9.
    static func versionReport() -> Data {
        report(FirebaseAnalyticsConnector.versionDimensions, ["activeUsers"], rows: [
            ([iosStream, "1.0"], ["75"]), ([iosStream, "0.9"], ["25"]),
            ([androidStream, "1.0"], ["60"]), ([androidStream, "0.9"], ["40"])
        ])
    }

    /// The test report: one total.
    static func testReport() -> Data {
        report([], ["activeUsers"], rows: [([], ["340"])])
    }

    /// "20261130" for each of the last `count` days ending 2026-11-30.
    static func dayTexts(_ count: Int, endingAt last: Date = Date(timeIntervalSince1970: 1_796_032_800)) -> [String] {
        UTCDays.days(count, endingAt: last).map { FirebaseAnalyticsConnector.dayText($0).replacingOccurrences(
            of: "-", with: ""
        ) }
    }

    /// One whole sync: a token, the streams, the day report, the version report.
    static func scriptSync(_ transport: ScriptedTransport, days: [String] = dayTexts(62), streams: Data? = streams()) {
        transport.enqueue(path: GooglePlayFixtures.tokenPath, body: GooglePlayFixtures.tokenBody())
        if let streams {
            transport.enqueue(path: streamsPath, body: streams)
        } else {
            transport.enqueue(path: streamsPath, status: 403, body: Data())
        }
        transport.enqueue(path: reportPath, body: dayReport(days))
        transport.enqueue(path: reportPath, body: versionReport())
    }

    /// The JSON body of a request.
    static func body(_ request: URLRequest) -> [String: Any] {
        request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
    }

    static func startDate(_ request: URLRequest) -> String? {
        ((body(request)["dateRanges"] as? [[String: String]])?.first)?["startDate"]
    }
}
