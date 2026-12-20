import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// Earnings and estimated sales report lines mapped to sales entries: columns by name, only the apps entered,
/// summed per day, app, country and currency. Every value here is invented.
struct PlayReportRowsTests {
    private static let packages: Set<String> = ["com.example.app"]

    private static func day(_ text: String) throws -> Date {
        try #require(ASCAnalyticsFile.isoDay(text))
    }

    private static func table(_ lines: [String]) throws -> PlayReportTable {
        try PlayReportTable(Data(lines.joined(separator: "\n").utf8))
    }

    static let earningsHeader = "Description,Transaction Date,Transaction Time,Tax Type,Transaction Type,"
        + "Refund Type,Product Title,Product id,Product Type,Sku Id,Hardware,Buyer Country,Buyer State,"
        + "Buyer Postal Code,Buyer Currency,Amount (Buyer Currency),Currency Conversion Rate,Merchant Currency,"
        + "Amount (Merchant Currency)"

    static func earningsLine(
        date: String, type: String, package: String = "com.example.app", country: String = "DE",
        amount: String, currency: String = "EUR"
    ) -> String {
        "GPA.0000-0000-0000-00001,\"\(date)\",10:15:00 AM PST,,\(type),,Example,\(package),inapp,coins,,"
            + "\(country),,,USD,1.00,1.0,\(currency),\(amount)"
    }

    @Test func earningsAreEveryLineOfTheDaySummedChargesLessFeesAndRefunds() throws {
        let table = try Self.table([
            Self.earningsHeader,
            Self.earningsLine(date: "Nov 3, 2026", type: "Charge", amount: "4.00"),
            Self.earningsLine(date: "Nov 3, 2026", type: "Google fee", amount: "-1.20"),
            Self.earningsLine(date: "Nov 3, 2026", type: "Charge", amount: "4.00"),
            Self.earningsLine(date: "Nov 3, 2026", type: "Google fee", amount: "-1.20"),
            Self.earningsLine(date: "Nov 3, 2026", type: "Tax", amount: "-0.40"),
            Self.earningsLine(date: "Nov 20, 2026", type: "Charge refund", amount: "-4.00"),
            Self.earningsLine(date: "Nov 20, 2026", type: "Google fee refund", amount: "1.20"),
            Self.earningsLine(date: "Nov 3, 2026", type: "Charge", package: "com.example.other", amount: "9.00")
        ])
        let entries = try PlayReportRows.earnings(table, packages: Self.packages)
        #expect(try entries == [
            SalesEntry(day: Self.day("2026-11-03"), app: AppID(rawValue: "com.example.app"), country: "DE",
                       kind: .purchase, units: 2, proceeds: #require(Decimal(string: "5.20")), currency: "EUR"),
            SalesEntry(day: Self.day("2026-11-20"), app: AppID(rawValue: "com.example.app"), country: "DE",
                       kind: .purchase, units: -1, proceeds: #require(Decimal(string: "-2.80")), currency: "EUR")
        ])
    }

    @Test func aMonthNameDateAnIsoDateAndThousandsSeparatorsRead() throws {
        for text in ["Nov 3, 2026", "Nov 03, 2026", "2026-11-03", "November 3, 2026"] {
            #expect(try PlayReportRows.day(text) == Self.day("2026-11-03"), "\(text)")
        }
        #expect(PlayReportRows.day("3/11/2026") == nil)
        #expect(PlayReportRows.amount("1,234.50") == Decimal(string: "1234.50"))
        #expect(PlayReportRows.amount("-0.30") == Decimal(string: "-0.30"))
        #expect(PlayReportRows.amount("") == nil)
        #expect(PlayReportRows.amount("n/a") == nil)
    }

    @Test func aFileWithoutTheColumnsItNeedsIsUnreadable() throws {
        let table = try Self.table(["Description,Amount", "x,1.00"])
        #expect(throws: PlayReportRows.unreadable) { try PlayReportRows.earnings(table, packages: Self.packages) }
        #expect(throws: PlayReportRows.unreadable) {
            try PlayReportRows.estimate(table, packages: Self.packages, after: nil)
        }
    }

    @Test func aLineWithAnUnreadableDateOrAmountIsSkipped() throws {
        let table = try Self.table([
            Self.earningsHeader,
            Self.earningsLine(date: "soon", type: "Charge", amount: "4.00"),
            Self.earningsLine(date: "Nov 3, 2026", type: "Charge", amount: "four"),
            Self.earningsLine(date: "Nov 3, 2026", type: "Charge", amount: "4.00")
        ])
        let entries = try PlayReportRows.earnings(table, packages: Self.packages)
        #expect(entries.map(\.proceeds) == [4])
    }

    @Test func linesOfTheAppsWhereNoDateOrAmountReadsAreUnreadableNotZero() throws {
        let earnings = try Self.table([
            Self.earningsHeader,
            Self.earningsLine(date: "03.11.2026", type: "Charge", amount: "4.00"),
            Self.earningsLine(date: "soon", type: "Charge", package: "com.example.other", amount: "4.00")
        ])
        #expect(throws: PlayReportRows.unreadable) { try PlayReportRows.earnings(earnings, packages: Self.packages) }
        let sales = try Self.table([Self.salesHeader, Self.salesLine(date: "2026-12-02", price: "4.99 EUR")])
        #expect(throws: PlayReportRows.unreadable) {
            try PlayReportRows.estimate(sales, packages: Self.packages, after: nil)
        }
        // A file with no line for the apps is simply empty.
        let other = try Self.table([
            Self.salesHeader,
            Self.salesLine(date: "x", package: "com.example.other", price: "1")
        ])
        #expect(try PlayReportRows.estimate(other, packages: Self.packages, after: nil).isEmpty)
    }

    static let salesHeader = "Order Number,Order Charged Date,Order Charged Timestamp,Financial Status,"
        + "Device Model,Product Title,Product ID,Product Type,SKU ID,Currency of Sale,Item Price,Taxes Collected,"
        + "Charged Amount,City of Buyer,State of Buyer,Postal Code of Buyer,Country of Buyer"

    static func salesLine(
        date: String, status: String = "Charged", package: String = "com.example.app", price: String,
        currency: String = "EUR", country: String = "DE"
    ) -> String {
        "GPA.0000-0000-0000-00002,\(date),1796000000,\(status),phone,Example,\(package),inapp,coins,"
            + "\(currency),\(price),0.40,\(price),,,,\(country)"
    }

    @Test func theEstimateIsTheItemPriceOfChargedOrdersAfterTheEarnings() throws {
        let table = try Self.table([
            Self.salesHeader,
            Self.salesLine(date: "2026-11-30", price: "9.00"),
            Self.salesLine(date: "2026-12-02", price: "1.99"),
            Self.salesLine(date: "2026-12-02", price: "1.99"),
            Self.salesLine(date: "2026-12-02", status: "Refund", price: "1.99"),
            Self.salesLine(date: "2026-12-04", price: "2.50", currency: "USD", country: "US"),
            Self.salesLine(date: "2026-12-04", package: "com.example.other", price: "7.00")
        ])
        let after = try Self.day("2026-11-30")
        let entries = try PlayReportRows.estimate(table, packages: Self.packages, after: after)
        #expect(try entries == [
            SalesEntry(day: Self.day("2026-12-02"), app: AppID(rawValue: "com.example.app"), country: "DE",
                       kind: .purchase, units: 2, proceeds: #require(Decimal(string: "3.98")), currency: "EUR"),
            SalesEntry(day: Self.day("2026-12-04"), app: AppID(rawValue: "com.example.app"), country: "US",
                       kind: .purchase, units: 1, proceeds: #require(Decimal(string: "2.50")), currency: "USD")
        ])
    }

    @Test func withoutEarningsTheEstimateHasEveryChargedOrder() throws {
        let table = try Self.table([Self.salesHeader, Self.salesLine(date: "2026-11-30", price: "9.00")])
        let entries = try PlayReportRows.estimate(table, packages: Self.packages, after: nil)
        #expect(entries.map(\.proceeds) == [9])
    }
}
