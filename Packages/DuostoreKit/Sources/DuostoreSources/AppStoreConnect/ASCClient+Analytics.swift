import DuostoreCore
import Foundation

/// An ongoing analytics report request of one app.
public struct ASCAnalyticsRequest: Equatable, Sendable {
    public let id: String
    /// Apple stopped it because its reports were not read for a long time.
    public let isStopped: Bool
}

/// One report of a request, such as "App Store Discovery and Engagement Standard".
public struct ASCAnalyticsReport: Equatable, Sendable {
    public let id: String
    public let name: String
}

/// One daily instance of a report: the data Apple processed on `processingDate`.
public struct ASCAnalyticsInstance: Equatable, Sendable {
    public let id: String
    /// The UTC start of the processing day.
    public let processingDate: Date
}

/// One file of an instance, at a short-lived address Apple signs.
public struct ASCAnalyticsSegment: Equatable, Sendable {
    public let url: URL
    public let sizeInBytes: Int?
}

public extension ASCClient {
    /// Apple's category for the App Store discovery and engagement reports.
    static let engagementCategory = "APP_STORE_ENGAGEMENT"

    /// The app's ongoing analytics report requests (none when analytics was never turned on).
    func analyticsRequests(appID: String) async throws -> [ASCAnalyticsRequest] {
        try Self.validate(appID: appID)
        var result: [ASCAnalyticsRequest] = []
        let url = try listURL(
            "/v1/apps/\(appID)/analyticsReportRequests",
            extra: [URLQueryItem(name: "filter[accessType]", value: "ONGOING")]
        )
        try await forEachPage(AnalyticsRequestAttributes.self, from: url) { page in
            for item in page.data {
                try Self.validate(resourceID: item.id)
                result.append(ASCAnalyticsRequest(
                    id: item.id,
                    isStopped: item.attributes?.stoppedDueToInactivity ?? false
                ))
            }
            return true
        }
        return result
    }

    /// Creates one ongoing analytics report request for the app. Writes to the account: called only on the
    /// person's action, sent once and never retried. A 409 means a request is already there, which is what
    /// was asked for.
    @discardableResult
    func createAnalyticsRequest(appID: String) async throws -> Bool {
        try Self.validate(appID: appID)
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw SourceError.badResponse
        }
        components.path = "/v1/analyticsReportRequests"
        guard let url = components.url,
              let body = try? JSONEncoder().encode(ASCAnalyticsRequestCreate(appID: appID))
        else { throw SourceError.badResponse }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        do {
            _ = try await send(request)
            return true
        } catch SourceError.http(status: 409, code: _) {
            return false
        }
    }

    /// The request's App Store engagement reports. Apple lists a report once it has prepared its first data.
    func engagementReports(requestID: String) async throws -> [ASCAnalyticsReport] {
        try Self.validate(resourceID: requestID)
        var result: [ASCAnalyticsReport] = []
        let url = try listURL(
            "/v1/analyticsReportRequests/\(requestID)/reports",
            extra: [URLQueryItem(name: "filter[category]", value: Self.engagementCategory)]
        )
        try await forEachPage(AnalyticsReportAttributes.self, from: url) { page in
            for item in page.data {
                try Self.validate(resourceID: item.id)
                guard let name = item.attributes?.name else { throw SourceError.badResponse }
                result.append(ASCAnalyticsReport(id: item.id, name: name))
            }
            return true
        }
        return result
    }

    /// The report's daily instances Apple still keeps (about 35 days).
    func dailyInstances(reportID: String) async throws -> [ASCAnalyticsInstance] {
        try Self.validate(resourceID: reportID)
        var result: [ASCAnalyticsInstance] = []
        let url = try listURL(
            "/v1/analyticsReports/\(reportID)/instances",
            extra: [URLQueryItem(name: "filter[granularity]", value: "DAILY")]
        )
        try await forEachPage(AnalyticsInstanceAttributes.self, from: url) { page in
            for item in page.data {
                try Self.validate(resourceID: item.id)
                guard let text = item.attributes?.processingDate, let day = ASCAnalyticsFile.isoDay(text) else {
                    throw SourceError.badResponse
                }
                result.append(ASCAnalyticsInstance(id: item.id, processingDate: day))
            }
            return true
        }
        return result
    }

    /// The files of one instance.
    func segments(instanceID: String) async throws -> [ASCAnalyticsSegment] {
        try Self.validate(resourceID: instanceID)
        var result: [ASCAnalyticsSegment] = []
        let url = try listURL("/v1/analyticsReportInstances/\(instanceID)/segments")
        try await forEachPage(AnalyticsSegmentAttributes.self, from: url) { page in
            for item in page.data {
                guard let text = item.attributes?.url, let address = URL(string: text) else {
                    throw SourceError.badResponse
                }
                result.append(ASCAnalyticsSegment(url: address, sizeInBytes: item.attributes?.sizeInBytes))
            }
            return true
        }
        return result
    }

    /// Downloads one file from the address Apple returned. The address is signed by Apple, so the request
    /// carries no token of this key; it must be https. Any answer other than 2xx, or a file past the size
    /// cap, is `.badResponse`: an expired address is not a key problem.
    func download(_ segment: ASCAnalyticsSegment) async throws -> Data {
        guard segment.url.scheme?.lowercased() == "https", segment.url.host?.isEmpty == false else {
            throw SourceError.badResponse
        }
        if let size = segment.sizeInBytes, size < 0 || size > ASCAnalyticsFile.maxBytes {
            throw SourceError.badResponse
        }
        var request = URLRequest(url: segment.url)
        request.httpMethod = "GET"
        let (data, response) = try await transport.send(request)
        guard (200 ..< 300).contains(response.statusCode), data.count <= ASCAnalyticsFile.maxBytes else {
            throw SourceError.badResponse
        }
        return data
    }

    /// Report, request and instance ids are opaque. Only letters, digits, "-" and "_" may go into a path.
    internal static func validate(resourceID id: String) throws {
        let allowed = id.utf8.allSatisfy { byte in
            (0x30 ... 0x39).contains(byte) || (0x41 ... 0x5A).contains(byte) || (0x61 ... 0x7A).contains(byte)
                || byte == 0x2D || byte == 0x5F
        }
        guard !id.isEmpty, id.utf8.count <= 128, allowed else { throw SourceError.badResponse }
    }
}

// MARK: - Wire format

struct AnalyticsRequestAttributes: Decodable, Sendable {
    let accessType: String?
    let stoppedDueToInactivity: Bool?
}

struct AnalyticsReportAttributes: Decodable, Sendable {
    let name: String?
    let category: String?
}

struct AnalyticsInstanceAttributes: Decodable, Sendable {
    let granularity: String?
    let processingDate: String?
}

struct AnalyticsSegmentAttributes: Decodable, Sendable {
    let checksum: String?
    let sizeInBytes: Int?
    let url: String?
}

/// The body that creates an ongoing analytics report request for one app.
struct ASCAnalyticsRequestCreate: Encodable, Sendable {
    struct Payload: Encodable, Sendable {
        let type = "analyticsReportRequests"
        let attributes = Attributes()
        let relationships: Relationships
    }

    struct Attributes: Encodable, Sendable {
        let accessType = "ONGOING"
    }

    struct Relationships: Encodable, Sendable {
        let app: AppLink
    }

    struct AppLink: Encodable, Sendable {
        let data: AppReference
    }

    struct AppReference: Encodable, Sendable {
        let type = "apps"
        let id: String
    }

    let data: Payload

    init(appID: String) {
        data = Payload(relationships: Relationships(app: AppLink(data: AppReference(id: appID))))
    }
}
