import Foundation

/// Hand-written analytics report responses and files with invented values.
enum AnalyticsFixtures {
    static let createPath = "/v1/analyticsReportRequests"
    static let signedHost = "https://reports.example.invalid"

    static func requestsPath(_ appID: String) -> String {
        "/v1/apps/\(appID)/analyticsReportRequests"
    }

    static func reportsPath(_ requestID: String) -> String {
        "/v1/analyticsReportRequests/\(requestID)/reports"
    }

    static func instancesPath(_ reportID: String) -> String {
        "/v1/analyticsReports/\(reportID)/instances"
    }

    static func segmentsPath(_ instanceID: String) -> String {
        "/v1/analyticsReportInstances/\(instanceID)/segments"
    }

    static func segmentPath(_ instanceID: String) -> String {
        "/files/\(instanceID)/0.csv.gz"
    }

    /// Requests, as `(id, stopped)`.
    static func requests(_ items: [(String, Bool)]) -> Data {
        ASCFixtures.page(data: items.map { id, stopped in
            [
                "type": "analyticsReportRequests", "id": id,
                "attributes": ["accessType": "ONGOING", "stoppedDueToInactivity": stopped]
            ]
        })
    }

    static func reports(_ items: [(id: String, name: String)]) -> Data {
        ASCFixtures.page(data: items.map { item in
            [
                "type": "analyticsReports", "id": item.id,
                "attributes": ["name": item.name, "category": "APP_STORE_ENGAGEMENT"]
            ]
        })
    }

    /// Instances, as `(id, "YYYY-MM-DD")`.
    static func instances(_ items: [(String, String)]) -> Data {
        ASCFixtures.page(data: items.map { id, day in
            [
                "type": "analyticsReportInstances",
                "id": id,
                "attributes": ["granularity": "DAILY", "processingDate": day]
            ]
        })
    }

    static func segments(_ instanceID: String, url: String? = nil, size: Int = 512) -> Data {
        ASCFixtures.page(data: [[
            "type": "analyticsReportSegments", "id": "seg-\(instanceID)",
            "attributes": [
                "checksum": "0000", "sizeInBytes": size,
                "url": url ?? "\(signedHost)\(segmentPath(instanceID))?X-Amz-Expires=300&X-Amz-Signature=invented"
            ]
        ]])
    }

    /// One line of the Standard engagement report: (date, event, source type, counts).
    struct Line {
        var date: String
        var event: String
        var source: String
        var counts: String
        var appID = "6400000001"
        var pageType = "Product page"
    }

    static let header = [
        "Date", "App Name", "App Apple Identifier", "Event", "Page Type", "Source Type", "Engagement Type", "Device",
        "Platform Version", "Territory", "Counts", "Unique Counts"
    ]

    /// A file as text, `delimiter`-separated; the app name holds the delimiter, so it is quoted.
    /// Without `pageTypeColumn` the file has no "Page Type" column at all.
    static func text(_ lines: [Line], delimiter: String = ",", pageTypeColumn: Bool = true) -> String {
        let rows = lines.map { line in
            [
                line.date, "\"Invented, App\"", line.appID, line.event, line.pageType, line.source, "", "iPhone",
                "iOS 18", "US", line.counts, line.counts
            ]
        }
        let table = ([header] + rows).map { fields in
            let kept = zip(header, fields).filter { pageTypeColumn || $0.0 != "Page Type" }
            return kept.map(\.1).joined(separator: delimiter)
        }
        return table.joined(separator: "\n") + "\n"
    }

    static func file(_ lines: [Line], delimiter: String = ",") -> Data {
        SalesFixtures.gzip(Data(text(lines, delimiter: delimiter).utf8))
    }

    static let standardName = "App Store Discovery and Engagement Standard"

    /// Scripts the analytics part of a sync for apps that have no report request.
    static func scriptNone(_ transport: ScriptedTransport, _ appIDs: [String]) {
        for id in appIDs {
            transport.enqueue(path: requestsPath(id), body: requests([]))
        }
    }

    /// Scripts one app with an active request, one Standard report and `files` by processing date.
    static func scriptLoaded(
        _ transport: ScriptedTransport, appID: String, files: [(day: String, lines: [Line])]
    ) {
        transport.enqueue(path: requestsPath(appID), body: requests([("req-\(appID)", false)]))
        transport.enqueue(path: reportsPath("req-\(appID)"), body: reports([
            ("rep-d-\(appID)", "App Store Discovery and Engagement Detailed"), ("rep-\(appID)", standardName)
        ]))
        let instances = files.map { ("ins-\(appID)-\($0.day)", $0.day) }
        transport.enqueue(path: instancesPath("rep-\(appID)"), body: Self.instances(instances))
        for (id, day) in instances {
            transport.enqueue(path: segmentsPath(id), body: segments(id))
            let lines = files.first { $0.day == day }?.lines ?? []
            transport.enqueue(path: segmentPath(id), body: file(lines))
        }
    }
}
