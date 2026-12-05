import DuostoreCore
import Foundation

/// One line of a daily Summary Sales report, reduced to the columns this app reads.
public struct ASCSalesRow: Equatable, Codable, Sendable {
    public let productType: String
    /// Negative for a refund.
    public let units: Decimal
    /// Per unit, in `currency`.
    public let proceedsPerUnit: Decimal
    /// The UTC start of the report day ("Begin Date").
    public let day: Date
    /// Two-letter country code.
    public let countryCode: String
    /// "Currency of Proceeds".
    public let currency: String
    public let appleID: String
    public let sku: String
    /// The SKU of the app an in-app purchase belongs to; empty for an app.
    public let parentID: String

    public init(
        productType: String, units: Decimal, proceedsPerUnit: Decimal, day: Date, countryCode: String,
        currency: String, appleID: String, sku: String, parentID: String
    ) {
        self.productType = productType
        self.units = units
        self.proceedsPerUnit = proceedsPerUnit
        self.day = day
        self.countryCode = countryCode
        self.currency = currency
        self.appleID = appleID
        self.sku = sku
        self.parentID = parentID
    }
}

/// Reads a Summary Sales report: gzip of tab-separated text. Columns are found by header name, never
/// by position, because Apple adds columns between report versions.
enum ASCSalesReport {
    /// A day's report for a large account is a few megabytes; anything past this is refused.
    static let maxBytes = 32 * 1024 * 1024

    static func rows(gzip data: Data) throws -> [ASCSalesRow] {
        let inflated = try Gzip.decompress(data, maxBytes: maxBytes)
        guard let text = String(data: inflated, encoding: .utf8) else { throw SourceError.badResponse }
        return try rows(text: text)
    }

    static func rows(text: String) throws -> [ASCSalesRow] {
        // Empty fields matter: Parent Identifier is usually empty, and dropping it shifts the rest.
        // "\r\n" is one Character, so `isNewline` splits both line ends.
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .filter { !$0.isEmpty }
        guard let header = lines.first else { throw SourceError.badResponse }
        let columns = try Columns(header: header.split(separator: "\t", omittingEmptySubsequences: false))
        return try lines.dropFirst().map { line in
            try columns.row(line.split(separator: "\t", omittingEmptySubsequences: false))
        }
    }

    /// The index of each column read.
    private struct Columns {
        let productType: Int
        let units: Int
        let proceeds: Int
        let begin: Int
        let country: Int
        let currency: Int
        let appleID: Int
        let sku: Int
        let parent: Int

        init(header: [Substring]) throws {
            let names = header.map { $0.trimmingCharacters(in: .whitespaces.union(["\u{FEFF}"])) }
            func index(_ name: String) throws -> Int {
                guard let found = names.firstIndex(of: name) else { throw SourceError.badResponse }
                return found
            }
            productType = try index("Product Type Identifier")
            units = try index("Units")
            // The proceeds header has carried more than one wording; it always starts like this.
            guard let proceeds = names.firstIndex(where: { $0.hasPrefix("Developer Proceeds") }) else {
                throw SourceError.badResponse
            }
            self.proceeds = proceeds
            begin = try index("Begin Date")
            country = try index("Country Code")
            currency = try index("Currency of Proceeds")
            appleID = try index("Apple Identifier")
            sku = try index("SKU")
            parent = try index("Parent Identifier")
        }

        func row(_ fields: [Substring]) throws -> ASCSalesRow {
            func field(_ index: Int) throws -> String {
                guard fields.indices.contains(index) else { throw SourceError.badResponse }
                return fields[index].trimmingCharacters(in: .whitespaces)
            }
            guard let count = try ASCSalesReport.decimal(field(units)),
                  let perUnit = try ASCSalesReport.decimal(field(proceeds)),
                  let day = try ASCSalesReport.day(field(begin))
            else { throw SourceError.badResponse }
            return try ASCSalesRow(
                productType: field(productType), units: count, proceedsPerUnit: perUnit, day: day,
                countryCode: field(country), currency: field(currency), appleID: field(appleID),
                sku: field(sku), parentID: field(parent)
            )
        }
    }

    private static let posix = Locale(identifier: "en_US_POSIX")

    private static func decimal(_ text: String) -> Decimal? {
        guard !text.isEmpty else { return nil }
        return Decimal(string: text, locale: posix)
    }

    /// "MM/DD/YYYY" to the start of that day in UTC.
    static func day(_ text: String) -> Date? {
        let parts = text.split(separator: "/").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let components = DateComponents(year: parts[2], month: parts[0], day: parts[1])
        guard let date = UTCDays.calendar.date(from: components),
              UTCDays.calendar.dateComponents([.year, .month, .day], from: date) == components
        else { return nil }
        return date
    }
}
