import DuostoreCore
import Foundation

public extension ASCClient {
    /// The daily Summary Sales report for one UTC calendar day; nil when Apple has no report for that day
    /// (404: not out yet, or nothing sold). A key whose role cannot read reports throws `.forbidden`.
    func salesReport(vendorNumber: String, day: Date) async throws -> [ASCSalesRow]? {
        guard ASCCredentials.isVendorNumber(vendorNumber),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        else { throw SourceError.badResponse }
        components.path = "/v1/salesReports"
        components.queryItems = [
            URLQueryItem(name: "filter[frequency]", value: "DAILY"),
            URLQueryItem(name: "filter[reportType]", value: "SALES"),
            URLQueryItem(name: "filter[reportSubType]", value: "SUMMARY"),
            URLQueryItem(name: "filter[version]", value: "1_0"),
            URLQueryItem(name: "filter[vendorNumber]", value: vendorNumber),
            URLQueryItem(name: "filter[reportDate]", value: Self.reportDate(day))
        ]
        guard let url = components.url else { throw SourceError.badResponse }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/a-gzip", forHTTPHeaderField: "Accept")
        let data: Data
        do {
            data = try await send(request)
        } catch SourceError.http(status: 404, code: _) {
            return nil
        }
        return try ASCSalesReport.rows(gzip: data)
    }

    /// "YYYY-MM-DD" of the UTC day containing `day`.
    internal static func reportDate(_ day: Date) -> String {
        let parts = UTCDays.calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
