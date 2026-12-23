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
    /// A nil metric value is one Google left without a number.
    static func report(
        _ dimensions: [String], _ metrics: [String], rows: [([String], [String?])], metadata: [String: Any] = [:]
    ) -> Data {
        GooglePlayFixtures.data([
            "metadata": metadata,
            "dimensionHeaders": dimensions.map { ["name": $0] },
            "metricHeaders": metrics.map { ["name": $0, "type": "TYPE_INTEGER"] },
            "rows": rows.map { row in
                [
                    "dimensionValues": row.0.map { ["value": $0] },
                    "metricValues": row.1.map { $0.map { ["value": $0] } ?? [:] }
                ]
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

    /// A sync up to and including the version report, without the detail.
    static func scriptUsers(_ transport: ScriptedTransport, days: [String] = dayTexts(62), streams: Data? = streams()) {
        transport.enqueue(path: GooglePlayFixtures.tokenPath, body: GooglePlayFixtures.tokenBody())
        if let streams {
            transport.enqueue(path: streamsPath, body: streams)
        } else {
            transport.enqueue(path: streamsPath, status: 403, body: Data())
        }
        transport.enqueue(path: reportPath, body: dayReport(days))
        transport.enqueue(path: reportPath, body: versionReport())
    }

    /// One whole sync: a token, the streams, the day report, the version report and the detail.
    static func scriptSync(_ transport: ScriptedTransport, days: [String] = dayTexts(62), streams: Data? = streams()) {
        scriptUsers(transport, days: days, streams: streams)
        scriptDetail(transport)
    }

    // MARK: - The detail

    static let windowMetrics = ["activeUsers", "crashAffectedUsers", "crashFreeUsersRate"]
    static let revenueMetrics = ["totalRevenue", "purchaseRevenue", "totalAdRevenue"]
    static let cohortDimensions = ["cohort", "cohortNthDay"]

    /// By stream: iOS 5 users with one crash, Android 4 without any. The property: 7 users.
    static func windowReport(byStream: Bool) -> Data {
        report(byStream ? ["streamId"] : [], windowMetrics, rows: byStream ? [
            ([iosStream], ["5", "1", "0.8"]), ([androidStream], ["4", "0", "1"])
        ] : [([], ["7", "1", "0.875"])])
    }

    /// The 28 days, by stream: iOS 9 users, Android 8. The property: 14.
    static func monthReport(byStream: Bool) -> Data {
        report(byStream ? ["streamId"] : [], windowMetrics, rows: byStream ? [
            ([iosStream], ["9", "1", "0.9"]), ([androidStream], ["8", "0", "1"])
        ] : [([], ["14", "1", "0.93"])])
    }

    static func revenueReport(metadata: [String: Any] = ["currencyCode": "USD"]) -> Data {
        report(["date", "streamId"], revenueMetrics, rows: [
            (["20261130", iosStream], ["3.5", "2.25", "1.25"])
        ], metadata: metadata)
    }

    static func eventReport() -> Data {
        report(["streamId", "eventName"], ["eventCount", "activeUsers"], rows: [
            ([iosStream, "screen_view"], ["90", "5"]), ([androidStream, "screen_view"], ["40", "4"])
        ])
    }

    /// `days`: the users per `cohortNthDay`, for the iOS stream when `byStream`. `thresholded` is what Google says
    /// about withheld small groups; nil leaves it out.
    static func cohortReport(byStream: Bool, _ days: [(String, String)], thresholded: Bool? = nil) -> Data {
        report(cohortDimensions + (byStream ? ["streamId"] : []), ["cohortActiveUsers"], rows: days.map { day in
            (["first_sessions", day.0] + (byStream ? [iosStream] : []), [day.1])
        }, metadata: thresholded.map { ["subjectToThresholding": $0] } ?? [:])
    }

    /// The ranges, then the 28 days.
    static func scriptWindows(_ transport: ScriptedTransport, ranges: Int = 2) {
        for _ in 0 ..< ranges {
            transport.enqueue(path: reportPath, body: windowReport(byStream: true))
            transport.enqueue(path: reportPath, body: windowReport(byStream: false))
        }
        transport.enqueue(path: reportPath, body: monthReport(byStream: true))
        transport.enqueue(path: reportPath, body: monthReport(byStream: false))
    }

    static func scriptEvents(_ transport: ScriptedTransport, ranges: Int = 2) {
        for _ in 0 ..< ranges {
            transport.enqueue(path: reportPath, body: eventReport())
        }
    }

    static func scriptRetention(_ transport: ScriptedTransport) {
        transport.enqueue(path: reportPath, body: cohortReport(byStream: true, [("0000", "40"), ("0001", "10"),
                                                                                ("0007", "4")]))
        transport.enqueue(path: reportPath, body: cohortReport(byStream: false, [("0000", "50"), ("0001", "20"),
                                                                                 ("0007", "5")]))
    }

    /// The windows, the revenue, the events and the retention. `ranges` is 2 on the 1st, when "this month" has no
    /// day yet, and 3 on any other day.
    static func scriptDetail(_ transport: ScriptedTransport, ranges: Int = 2) {
        scriptWindows(transport, ranges: ranges)
        transport.enqueue(path: reportPath, body: revenueReport())
        scriptEvents(transport, ranges: ranges)
        scriptRetention(transport)
    }

    /// The bodies of the reports asked for, in order.
    static func reportBodies(_ transport: ScriptedTransport) -> [[String: Any]] {
        transport.requests.filter { $0.url?.path == reportPath }.map(body)
    }

    static func names(_ body: [String: Any], _ field: String) -> [String] {
        (body[field] as? [[String: String]] ?? []).compactMap { $0["name"] }
    }

    /// "2026-11-24…2026-11-30"; nil without `dateRanges`.
    static func dates(_ body: [String: Any]) -> String? {
        (body["dateRanges"] as? [[String: String]])?.first.map { "\($0["startDate"] ?? "")…\($0["endDate"] ?? "")" }
    }

    /// The JSON body of a request.
    static func body(_ request: URLRequest) -> [String: Any] {
        request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
    }

    static func startDate(_ request: URLRequest) -> String? {
        ((body(request)["dateRanges"] as? [[String: String]])?.first)?["startDate"]
    }
}
