import CryptoKit
import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// Collects progress values from a `@Sendable` closure.
private final class Progress: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [Double] = []

    var values: [Double] {
        lock.withLock { seen }
    }

    func add(_ value: Double) {
        lock.withLock { seen.append(value) }
    }
}

struct ASCConnectorSalesTests {
    private static let fixedNow = Date(timeIntervalSince1970: 1_796_119_200) // 2026-12-01T10:00:00Z
    private static let yesterday = Date(timeIntervalSince1970: 1_795_996_800) // 2026-11-30T00:00:00Z
    private static let vendor = "80000001"
    private static let first = ASCFixtures.plumeroot
    private static let second = ASCFixtures.nimblefig

    private static func fields(vendor: String?) -> [String: String] {
        var fields = [
            "issuerID": "00000000-0000-0000-0000-000000000000", "keyID": "DEMOKEY01",
            "privateKey": P256.Signing.PrivateKey().pemRepresentation
        ]
        fields["vendorNumber"] = vendor
        return fields
    }

    private func connector(_ transport: ScriptedTransport, vendor: String? = vendor) throws -> ASCConnector {
        let secret = try ASCConnector.secret(from: Self.fields(vendor: vendor))
        return try ASCConnector(secret: secret, transport: transport, now: { Self.fixedNow })
    }

    /// The 62 report days, oldest first: 2026-09-30 to 2026-11-30.
    private static var days: [Date] {
        UTCDays.days(ASCConnector.salesDayCount, endingAt: yesterday)
    }

    /// Both apps with no versions and no reviews but one, then a report for each day in `reports`
    /// and `status` (404 by default) for every other day.
    private func scripted(
        reports: [Date: [SalesFixtures.Line]] = [:], status: Int = 404, days: [Date] = days
    ) -> ScriptedTransport {
        let transport = ScriptedTransport()
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage([Self.first, Self.second]))
        for app in [Self.first, Self.second] {
            transport.enqueue(path: "/v1/apps/\(app.id)/appStoreVersions", body: ASCFixtures.versionsPage([]))
            transport.enqueue(path: "/v1/apps/\(app.id)/customerReviews",
                              body: ASCFixtures.reviewsPage(app.id == Self.first.id ? 0 ..< 1 : 0 ..< 0))
        }
        scriptSales(transport, reports: reports, status: status, days: days)
        AnalyticsFixtures.scriptNone(transport, [Self.first.id, Self.second.id])
        return transport
    }

    private func scriptSales(
        _ transport: ScriptedTransport, reports: [Date: [SalesFixtures.Line]], status: Int = 404, days: [Date]
    ) {
        for day in days {
            let query = ["filter[reportDate]": ASCClient.reportDate(day)]
            if let lines = reports[day] {
                transport.enqueue(path: SalesFixtures.path, query: query, body: SalesFixtures.report(lines))
            } else {
                transport.enqueue(path: SalesFixtures.path, query: query, status: status,
                                  body: ASCFixtures.errorBody(status: "\(status)", code: "NOT_FOUND"))
            }
        }
    }

    private static func line(
        _ app: ASCFixtures.App, _ type: String, _ units: String, country: String = "US", proceeds: String = "0",
        appleID: String? = nil, parent: String = ""
    ) -> SalesFixtures.Line {
        SalesFixtures.Line(sku: "sku-\(app.id)", productType: type, units: units, proceeds: proceeds,
                           date: "11/30/2026", country: country, appleID: appleID ?? app.id, parent: parent)
    }

    private func salesRequests(_ transport: ScriptedTransport) -> Int {
        transport.requests.count { $0.url?.path == SalesFixtures.path }
    }

    @Test func rowsGoToTheAppByIdOrByParentSKUAndAreSummedPerKind() async throws {
        let lines = [
            Self.line(Self.first, "1F", "5"),
            Self.line(Self.first, "1", "2"),
            Self.line(Self.first, "1F", "-1", country: "DE"),
            Self.line(Self.first, "3F", "4"),
            Self.line(Self.first, "7", "9"),
            Self.line(Self.first, "IA3", "1"),
            // An in-app purchase of the second app: its own id, the app's SKU as parent.
            Self.line(Self.second, "IA1", "2", proceeds: "0.70", appleID: "6500000009", parent: "sku-6400000002"),
            // Neither id nor parent matches an app.
            Self.line(Self.second, "1F", "8", appleID: "6999999999", parent: "sku-unknown"),
            Self.line(Self.second, "1F", "8", appleID: "6999999998")
        ]
        let transport = scripted(reports: [Self.yesterday: lines])
        let snapshot = try await connector(transport).fetch { _ in }
        let one = AppID(rawValue: Self.first.id)
        let two = AppID(rawValue: Self.second.id)
        func entry(_ app: AppID, _ kind: SalesKind, _ units: Decimal, _ country: String = "US") -> SalesEntry {
            SalesEntry(day: Self.yesterday, app: app, country: country, kind: kind, units: units, proceeds: 0,
                       currency: "USD")
        }
        let purchase = SalesEntry(day: Self.yesterday, app: two, country: "US", kind: .purchase, units: 2,
                                  proceeds: Decimal(140) / 100, currency: "USD")
        #expect(snapshot.salesState == .loaded)
        #expect(snapshot.sales == [
            entry(one, .download, 7), entry(one, .download, -1, "DE"), entry(one, .redownload, 4),
            entry(one, .update, 9), entry(one, .other, 1), purchase
        ])
        #expect(snapshot.apps.count == 2)
        #expect(snapshot.reviews.count == 1)
        #expect(salesRequests(transport) == ASCConnector.salesDayCount)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test(arguments: [
        ("1", SalesKind.download), ("1F", .download), ("1T", .download), ("F1", .download), ("1E", .download),
        ("1EP", .download), ("1EU", .download), ("1-B", .download), ("F1-B", .download), ("3", .redownload),
        ("3F", .redownload), ("7", .update), ("7F", .update), ("7T", .update), ("F7", .update),
        ("FI1", .purchase), ("IA1", .purchase), ("IA1-M", .purchase), ("IA9", .purchase), ("IA9-M", .purchase),
        ("IAY", .purchase), ("IAY-M", .purchase), ("IA3", .other), ("", .other), ("1f", .other)
    ])
    func productTypesMapToKinds(type: String, kind: SalesKind) {
        #expect(SalesKind(productType: type) == kind)
    }

    @Test func aKeyThatMayNotReadReportsStillSyncsAppsAndReviews() async throws {
        let transport = scripted(status: 403)
        let progress = Progress()
        let snapshot = try await connector(transport).fetch { progress.add($0) }
        #expect(snapshot.salesState == .notAllowed)
        #expect(snapshot.sales.isEmpty)
        #expect(snapshot.apps.map(\.name) == ["Plumeroot", "Nimblefig"])
        #expect(snapshot.reviews.count == 1)
        // The first 403 ends the reading: one report request.
        #expect(salesRequests(transport) == 1)
        #expect(progress.values.last == 1)
    }

    @Test func anotherReportFailureFailsTheSync() async {
        let transport = scripted(status: 500)
        await #expect(throws: SourceError.http(status: 500, code: "NOT_FOUND")) {
            _ = try await connector(transport).fetch { _ in }
        }
    }

    @Test func theNextFetchAsksOnlyForDaysWithoutAReport() async throws {
        let older = Self.days[0 ..< 60]
        let missing = Array(Self.days[60...])
        var reports: [Date: [SalesFixtures.Line]] = [:]
        for day in older {
            reports[day] = []
        }
        let transport = scripted(reports: reports)
        let connector = try connector(transport)
        let first = try await connector.fetch { _ in }
        #expect(first.salesState == .loaded)
        #expect(first.settledThrough == Self.yesterday.addingTimeInterval(-3 * 86400))
        #expect(salesRequests(transport) == 62)

        // The two days that had no report are asked again; the yesterday one now has a report.
        SyncTestSupport.scriptSync(transport, [Self.first, Self.second], reviewsPerApp: 0)
        scriptSales(transport, reports: [Self.yesterday: [Self.line(Self.first, "1F", "3")]], days: missing)
        let second = try await connector.fetch { _ in }
        #expect(salesRequests(transport) == 64)
        let asked = transport.requests.filter { $0.url?.path == SalesFixtures.path }.suffix(2).compactMap { request in
            request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?
                .queryItems?.first { $0.name == "filter[reportDate]" }?.value
        }
        #expect(asked == ["2026-11-29", "2026-11-30"])
        #expect(second.sales.map(\.units) == [3])
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func withoutAVendorNumberNoReportIsAskedFor() async throws {
        let transport = scripted(days: [])
        let progress = Progress()
        let snapshot = try await connector(transport, vendor: nil).fetch { progress.add($0) }
        #expect(snapshot.salesState == .noVendorNumber)
        #expect(snapshot.sales.isEmpty)
        #expect(salesRequests(transport) == 0)
        #expect(progress.values == [0.5, 1])
    }

    @Test func progressRisesToOneThroughTheReports() async throws {
        let progress = Progress()
        _ = try await connector(scripted()).fetch { progress.add($0) }
        let values = progress.values
        #expect(values.first == 0.25)
        #expect(values.last == 1)
        #expect(zip(values, values.dropFirst()).allSatisfy { $0 <= $1 })
    }
}
