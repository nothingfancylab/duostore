@testable import DuostoreSources
import Foundation
import Testing

struct ASCSalesReportTests {
    private static let day = Date(timeIntervalSince1970: 1_796_083_200) // 2026-12-01T00:00:00Z
    private static let vendor = "80000001"
    private static let seventyCents = Decimal(70) / 100

    private static let lines = [
        SalesFixtures.Line(sku: "sku-6400000001", productType: "1F", units: "12", date: "12/01/2026",
                           appleID: "6400000001"),
        SalesFixtures.Line(sku: "sku-6400000001", productType: "1F", units: "-2", proceeds: "0.70",
                           date: "12/01/2026", country: "DE", currency: "EUR", appleID: "6400000001"),
        SalesFixtures.Line(sku: "gems.small", productType: "IA1", units: "3", proceeds: "1.39", date: "12/01/2026",
                           appleID: "6500000009", parent: "sku-6400000001")
    ]

    private func query(_ request: URLRequest) -> [String: String] {
        let items = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
    }

    private func fetch(status: Int = 200, body: Data) async throws -> ([ASCSalesRow]?, ScriptedTransport) {
        let transport = ScriptedTransport()
        transport.enqueue(path: SalesFixtures.path, status: status, body: body)
        let rows = try await ASCTestSupport.makeClient(transport).salesReport(vendorNumber: Self.vendor, day: Self.day)
        return (rows, transport)
    }

    @Test func asksForOneDailySummaryReportAsGzip() async throws {
        let (_, transport) = try await fetch(body: SalesFixtures.report(Self.lines))
        let request = try #require(transport.requests.first)
        #expect(transport.requests.count == 1)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path == "/v1/salesReports")
        #expect(query(request) == [
            "filter[frequency]": "DAILY", "filter[reportType]": "SALES", "filter[reportSubType]": "SUMMARY",
            "filter[version]": "1_0", "filter[vendorNumber]": Self.vendor, "filter[reportDate]": "2026-12-01"
        ])
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/a-gzip")
        #expect(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer ") == true)
    }

    @Test func otherRequestsStillAskForJSON() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage([]))
        _ = try await ASCTestSupport.makeClient(transport).apps()
        #expect(transport.requests.first?.value(forHTTPHeaderField: "Accept") == "application/json")
    }

    @Test func anAppWithoutASKUStillDecodesAndOwnsNoParentlessLine() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.page(data: [[
            "type": "apps", "id": "6400000001", "attributes": ["name": "Plumeroot", "bundleId": "example.plumeroot"]
        ]]))
        let apps = try await ASCTestSupport.makeClient(transport).apps()
        #expect(apps == [ASCApp(id: "6400000001", name: "Plumeroot", bundleID: "example.plumeroot", sku: nil)])
        // An empty parent never matches an app without a SKU.
        let orphan = ASCSalesRow(productType: "IA1", units: 1, proceedsPerUnit: 1, day: Self.day, countryCode: "US",
                                 currency: "USD", appleID: "6500000009", sku: "gems", parentID: "")
        #expect(SalesEntry.entries([orphan], apps: apps).isEmpty)
    }

    @Test func linesAreReadByHeaderNameInAnyColumnOrder() async throws {
        let shuffled = SalesFixtures.header.reversed().map(\.self)
        let (rows, _) = try await fetch(body: SalesFixtures.report(Self.lines, columns: shuffled))
        #expect(rows == [
            ASCSalesRow(productType: "1F", units: 12, proceedsPerUnit: 0, day: Self.day, countryCode: "US",
                        currency: "USD", appleID: "6400000001", sku: "sku-6400000001", parentID: ""),
            ASCSalesRow(productType: "1F", units: -2, proceedsPerUnit: Self.seventyCents, day: Self.day,
                        countryCode: "DE", currency: "EUR", appleID: "6400000001", sku: "sku-6400000001",
                        parentID: ""),
            ASCSalesRow(productType: "IA1", units: 3, proceedsPerUnit: Decimal(139) / 100, day: Self.day,
                        countryCode: "US", currency: "USD", appleID: "6500000009", sku: "gems.small",
                        parentID: "sku-6400000001")
        ])
    }

    @Test func windowsLineEndingsAndAnotherProceedsWordingAreRead() throws {
        let text = SalesFixtures.text(
            Self.lines, renamed: ["Developer Proceeds": "Developer Proceeds (per unit)"], lineEnd: "\r\n"
        )
        let rows = try ASCSalesReport.rows(text: text)
        #expect(rows.count == 3)
        #expect(rows[1].proceedsPerUnit == Self.seventyCents)
        #expect(rows[2].parentID == "sku-6400000001")
        #expect(rows[2].currency == "USD")
    }

    @Test func aMissingColumnIsABadResponse() {
        for missing in ["Units", "Apple Identifier", "Parent Identifier", "Developer Proceeds", "Begin Date"] {
            let columns = SalesFixtures.header.filter { $0 != missing }
            #expect(throws: SourceError.badResponse) {
                _ = try ASCSalesReport.rows(text: SalesFixtures.text(Self.lines, columns: columns))
            }
        }
    }

    @Test func aLineThatDoesNotReadIsABadResponse() {
        var broken = Self.lines
        broken[0].units = "many"
        var badDate = Self.lines
        badDate[0].date = "2026-12-01"
        for lines in [broken, badDate] {
            #expect(throws: SourceError.badResponse) {
                _ = try ASCSalesReport.rows(text: SalesFixtures.text(lines))
            }
        }
        #expect(throws: SourceError.badResponse) {
            _ = try ASCSalesReport.rows(text: "")
        }
    }

    @Test func aHeaderWithoutLinesIsAnEmptyReport() throws {
        #expect(try ASCSalesReport.rows(text: SalesFixtures.text([])).isEmpty)
    }

    @Test func noReportForTheDayIsNil() async throws {
        let (rows, _) = try await fetch(status: 404, body: ASCFixtures.errorBody(status: "404", code: "NOT_FOUND"))
        #expect(rows == nil)
    }

    @Test func aKeyThatMayNotReadReportsIsForbidden() async {
        await #expect(throws: SourceError.forbidden) {
            _ = try await fetch(status: 403, body: ASCFixtures.errorBody(status: "403", code: "FORBIDDEN_ERROR"))
        }
    }

    @Test func corruptOrTruncatedGzipIsABadResponse() async {
        let whole = SalesFixtures.report(Self.lines)
        let plain = Data(SalesFixtures.text(Self.lines).utf8)
        let bodies = [Data("not gzip at all".utf8), whole.prefix(whole.count / 2), Data(), plain]
        for body in bodies {
            await #expect(throws: SourceError.badResponse) {
                _ = try await fetch(body: body)
            }
        }
    }

    @Test func inflatingPastTheCapIsABadResponse() throws {
        let big = SalesFixtures.gzip(Data(repeating: 0x41, count: 200_000))
        #expect(throws: SourceError.badResponse) {
            _ = try Gzip.decompress(big, maxBytes: 100_000)
        }
        #expect(try Gzip.decompress(big, maxBytes: 200_000).count == 200_000)
    }

    @Test func aVendorNumberThatIsNotDigitsIsNeverSent() async throws {
        let transport = ScriptedTransport()
        let client = try ASCTestSupport.makeClient(transport)
        for vendor in ["", "8000 0001", "80000001&filter[x]=y", "８０００"] {
            await #expect(throws: SourceError.badResponse) {
                _ = try await client.salesReport(vendorNumber: vendor, day: Self.day)
            }
        }
        #expect(transport.requests.isEmpty)
    }
}
