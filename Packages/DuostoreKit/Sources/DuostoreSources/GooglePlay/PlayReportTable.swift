import Foundation

/// One Google Play report file as rows of fields, with its columns found by name, never by position: Google
/// asks not to rely on the number of columns. Google writes some report files in UTF-16, so the encoding comes
/// from a byte order mark (UTF-16 either way, or UTF-8), or from a zero second byte (UTF-16 little-endian
/// without a mark); anything else is read as UTF-8. Names are compared trimmed and case-insensitively.
struct PlayReportTable {
    /// The header's column names as the file writes them, trimmed.
    let names: [String]
    let rows: [[String]]
    private let columns: [String: Int]

    init(_ data: Data) throws {
        let lines = try Self.lines(Self.text(data))
        guard let header = lines.first else { throw SourceError.badResponse }
        names = ASCAnalyticsFile.fields(header, ",").map { $0.trimmingCharacters(in: .whitespaces) }
        var columns: [String: Int] = [:]
        for (index, name) in names.enumerated() {
            let key = Self.key(name)
            if columns[key] == nil {
                columns[key] = index
            }
        }
        self.columns = columns
        rows = lines.dropFirst().map { ASCAnalyticsFile.fields($0, ",") }
    }

    func has(_ column: String) -> Bool {
        columns[Self.key(column)] != nil
    }

    /// The trimmed field of `row` in `column`; nil when the file has no such column or the line is short.
    func value(_ column: String, in row: [String]) -> String? {
        guard let index = columns[Self.key(column)], row.indices.contains(index) else { return nil }
        return row[index].trimmingCharacters(in: .whitespaces)
    }

    private static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespaces).lowercased()
    }

    private static func lines(_ text: String) -> [Substring] {
        text.split(whereSeparator: \.isNewline).filter { !$0.allSatisfy(\.isWhitespace) }
    }

    static func text(_ data: Data) throws -> String {
        let bytes = [UInt8](data.prefix(3))
        let text: String? = if bytes.starts(with: [0xFF, 0xFE]) {
            String(data: data.dropFirst(2), encoding: .utf16LittleEndian)
        } else if bytes.starts(with: [0xFE, 0xFF]) {
            String(data: data.dropFirst(2), encoding: .utf16BigEndian)
        } else if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
            String(data: data.dropFirst(3), encoding: .utf8)
        } else if bytes.count >= 2, bytes[1] == 0 {
            String(data: data, encoding: .utf16LittleEndian)
        } else {
            String(data: data, encoding: .utf8)
        }
        guard let text, !text.isEmpty else { throw SourceError.badResponse }
        return text
    }
}
