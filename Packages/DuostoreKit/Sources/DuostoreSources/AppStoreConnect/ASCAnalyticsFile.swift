import DuostoreCore
import Foundation

/// One line of an App Store Discovery and Engagement report, reduced to the columns this app reads.
public struct ASCAnalyticsRow: Equatable, Codable, Sendable {
    /// The UTC start of the line's day ("Date").
    public let day: Date
    /// "App Apple Identifier".
    public let appleID: String
    /// "Impression", "Page view", "Tap", as Apple writes it.
    public let event: String
    /// "App Store search", "Web referrer" and so on.
    public let sourceType: String
    public let counts: Double
    /// "Product page", "Store sheet", "No page" and so on; "" when the file has no "Page Type" column. Nil only
    /// in a row stored before page types were kept.
    public let pageType: String?

    public init(
        day: Date, appleID: String, event: String, sourceType: String, counts: Double, pageType: String? = nil
    ) {
        self.day = day
        self.appleID = appleID
        self.event = event
        self.sourceType = sourceType
        self.counts = counts
        self.pageType = pageType
    }
}

/// Reads one file of an analytics report. Apple documents neither the compression nor the delimiter, so a
/// gzip body is recognised by its first bytes and the delimiter by the header line (tab, else comma).
/// Columns are found by name, never by position, as Apple asks; names and values are not case sensitive.
enum ASCAnalyticsFile {
    /// Past this a file is refused, packed or unpacked.
    static let maxBytes = 32 * 1024 * 1024

    static func rows(_ data: Data) throws -> [ASCAnalyticsRow] {
        let isGzip = data.count >= 2 && data[data.startIndex] == 0x1F && data[data.startIndex + 1] == 0x8B
        let plain = isGzip ? try Gzip.decompress(data, maxBytes: maxBytes) : data
        guard plain.count <= maxBytes, let text = String(data: plain, encoding: .utf8) else {
            throw SourceError.badResponse
        }
        return try rows(text: text)
    }

    static func rows(text: String) throws -> [ASCAnalyticsRow] {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).filter { !$0.isEmpty }
        guard let header = lines.first else { throw SourceError.badResponse }
        let delimiter: Character = header.contains("\t") ? "\t" : ","
        let columns = try Columns(header: fields(header, delimiter))
        return try lines.dropFirst().map { try columns.row(fields($0, delimiter)) }
    }

    /// Splits one line; a field in double quotes may hold the delimiter, and `""` inside it is one quote.
    static func fields(_ line: Substring, _ delimiter: Character) -> [String] {
        var result: [String] = []
        var field = ""
        var quoted = false
        var index = line.startIndex
        while index < line.endIndex {
            let character = line[index]
            let next = line.index(after: index)
            if quoted, character == "\"" {
                if next < line.endIndex, line[next] == "\"" {
                    field.append("\"")
                    index = line.index(after: next)
                    continue
                }
                quoted = false
            } else if character == "\"", field.isEmpty {
                quoted = true
            } else if character == delimiter, !quoted {
                result.append(field)
                field = ""
            } else {
                field.append(character)
            }
            index = next
        }
        result.append(field)
        return result
    }

    /// "YYYY-MM-DD" to the start of that day in UTC.
    static func isoDay(_ text: String) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard let date = UTCDays.calendar.date(from: components),
              UTCDays.calendar.dateComponents([.year, .month, .day], from: date) == components
        else { return nil }
        return date
    }

    /// The index of each column read.
    private struct Columns {
        let date: Int
        let app: Int
        let event: Int
        let source: Int
        let counts: Int
        /// Nil when the file has no such column; the rest of the line still counts.
        let pageType: Int?

        init(header: [String]) throws {
            let names = header.map { $0.trimmingCharacters(in: .whitespaces.union(["\u{FEFF}"])).lowercased() }
            func index(_ name: String) throws -> Int {
                guard let found = names.firstIndex(of: name) else { throw SourceError.badResponse }
                return found
            }
            date = try index("date")
            app = try index("app apple identifier")
            event = try index("event")
            source = try index("source type")
            counts = try index("counts")
            pageType = names.firstIndex(of: "page type")
        }

        func row(_ fields: [String]) throws -> ASCAnalyticsRow {
            func field(_ index: Int) throws -> String {
                guard fields.indices.contains(index) else { throw SourceError.badResponse }
                return fields[index].trimmingCharacters(in: .whitespaces)
            }
            let dayText = try field(date)
            guard let day = ASCAnalyticsFile.isoDay(dayText) ?? ASCSalesReport.day(dayText),
                  let count = try Double(field(counts)), count.isFinite
            else { throw SourceError.badResponse }
            return try ASCAnalyticsRow(
                day: day, appleID: field(app), event: field(event), sourceType: field(source), counts: count,
                pageType: pageType.map(field) ?? ""
            )
        }
    }
}
