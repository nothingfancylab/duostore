import DuostoreCore
import Foundation

/// Google Play's money from the report files in the developer's bucket: exact earnings from the monthly
/// earnings reports, and an estimate from the daily estimated sales reports for the days after them.
public struct GooglePlaySales: Equatable, Codable, Sendable {
    public enum State: String, Codable, Sendable {
        case loaded
        /// The service account may not list or read the report files.
        case notAllowed
        /// A report file's columns are not the ones Duostore knows.
        case unreadable
    }

    public var state: State
    /// What Google pays: charges less its fee, taxes it withholds and refunds, per day, app and country, in
    /// the merchant currency.
    public var earnings: [SalesEntry]
    /// The last day the earnings reports cover (the UTC start of that day); nil before the first report.
    public var earningsThrough: Date?
    /// Item prices before tax and Google's fee, of orders charged after `earningsThrough`, in the buyer's
    /// currency.
    public var estimate: [SalesEntry]

    public init(state: State, earnings: [SalesEntry] = [], earningsThrough: Date? = nil, estimate: [SalesEntry] = []) {
        self.state = state
        self.earnings = earnings
        self.earningsThrough = earningsThrough
        self.estimate = estimate
    }
}

/// Reads the report months a sync needs: the earnings months of the last two ranges, then the estimated sales
/// months after the newest of them. Files are read one at a time.
struct PlayReportsReader: Sendable {
    /// A report file, packed or not, larger than this is refused.
    static let maxBytes = 64 * 1024 * 1024
    /// How far back months are read: the longest range (30 days) and the one before it, with a day to spare.
    static let daysBack = 62

    let client: PlayReportsClient
    let packages: Set<String>

    /// A refused listing or download gives `.notAllowed` and an unknown file `.unreadable`; any other failure
    /// is thrown.
    func read(now: Date) async throws -> GooglePlaySales {
        do {
            return try await sales(now: now)
        } catch SourceError.forbidden {
            return GooglePlaySales(state: .notAllowed)
        } catch let failure as SourceFailure where failure == PlayReportRows.unreadable {
            return GooglePlaySales(state: .unreadable)
        } catch SourceError.badResponse {
            return GooglePlaySales(state: .unreadable)
        }
    }

    private func sales(now: Date) async throws -> GooglePlaySales {
        let first = Self.month(of: UTCDays.start(of: now).addingTimeInterval(-Double(Self.daysBack) * 86400))
        let earningsFiles = try await client.objects(prefix: "earnings/").filter { Self.month($0.name) >= first }
        let salesFiles = try await client.objects(prefix: "sales/")
        var earnings: [SalesEntry] = []
        for object in earningsFiles {
            try Task.checkCancellation()
            earnings += try await PlayReportRows.earnings(table(object), packages: packages)
        }
        let newest = earningsFiles.map { Self.month($0.name) }.max()
        let through = newest.flatMap(Self.lastDay)
        var estimate: [SalesEntry] = []
        for object in salesFiles where Self.month(object.name) >= max(first, (newest ?? 0) + 1) {
            try Task.checkCancellation()
            estimate += try await PlayReportRows.estimate(table(object), packages: packages, after: through)
        }
        return GooglePlaySales(state: .loaded, earnings: earnings, earningsThrough: through, estimate: estimate)
    }

    private func table(_ object: PlayReportObject) async throws -> PlayReportTable {
        let archive = try await client.download(object, maxBytes: Self.maxBytes)
        return try PlayReportTable(Zip.firstFile(in: archive, extension: "csv", maxBytes: Self.maxBytes))
    }

    // MARK: - Months

    /// The report month in a file name as 202611, from the first part after an underscore that starts with six
    /// digits ("earnings_202611_…", "salesreport_202611.zip"); 0 when there is none.
    static func month(_ name: String) -> Int {
        let file = name.split(separator: "/").last ?? Substring(name)
        for part in file.split(separator: "_").dropFirst() {
            let digits = part.prefix(6)
            guard digits.count == 6, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber),
                  let value = Int(digits), (1 ... 12).contains(value % 100) else { continue }
            return value
        }
        return 0
    }

    static func month(of day: Date) -> Int {
        let parts = UTCDays.calendar.dateComponents([.year, .month], from: day)
        return (parts.year ?? 0) * 100 + (parts.month ?? 0)
    }

    /// The UTC start of the last day of a month given as 202611.
    static func lastDay(_ month: Int) -> Date? {
        var next = DateComponents(year: month / 100, month: month % 100 + 1, day: 1)
        next.timeZone = TimeZone(identifier: "UTC")
        return UTCDays.calendar.date(from: next).map { $0.addingTimeInterval(-86400) }
    }
}
