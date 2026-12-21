import DuostoreCore
import Foundation

/// The report days a connection has read, per UTC day. For sales, a day is final once it returned a report,
/// or once it is older than `ASCConnector.lateReportDays` and still has none (nothing was sold); a newer
/// day without one (404) is asked for again on the next sync. Firebase Analytics keeps its days here too.
actor DayCache<Row: Sendable> {
    private var reports: [Date: [Row]] = [:]

    func rows(for day: Date) -> [Row]? {
        reports[day]
    }

    func store(_ rows: [Row], for day: Date) {
        reports[day] = rows
    }

    func all() -> [Date: [Row]] {
        reports
    }

    /// Adds days read at an earlier launch; a day read by this connection stays as it is.
    func seed(_ days: [Date: [Row]]) {
        reports.merge(days) { current, _ in current }
    }

    func prune(before day: Date) {
        reports = reports.filter { $0.key >= day }
    }
}

typealias SalesDayCache = DayCache<ASCSalesRow>

/// The sales a fetch brings, and why they may be missing.
struct ASCSales {
    let entries: [SalesEntry]
    let state: SalesState
}

extension UTCDays {
    /// The newest day whose data can no longer come late: `lateDays` before yesterday.
    static func settled(_ now: Date, lateDays: Int) -> Date {
        start(of: now).addingTimeInterval(-86400 * Double(lateDays + 1))
    }
}

extension ASCConnector {
    /// Days of sales kept: the longest range shown (30 days or a month) and the one before it.
    static let salesDayCount = 62
    /// A report that has not come this many days after its day is not coming.
    static let lateReportDays = 3

    /// The last `salesDayCount` UTC days ending yesterday (today has no report yet), one request per day
    /// not read yet, one at a time. A 403 means the key's role may not read reports: the sync still
    /// succeeds without sales. Any other failure fails the sync. `progress` gets 0...1.
    func sales(
        vendorNumber: String,
        apps: [ASCApp],
        progress: @Sendable (Double) -> Void
    ) async throws -> ASCSales {
        let days = UTCDays.days(Self.salesDayCount, endingAt: UTCDays.start(of: now()).addingTimeInterval(-86400))
        var rows: [ASCSalesRow] = []
        for (index, day) in days.enumerated() {
            try Task.checkCancellation()
            if let known = await salesDays.rows(for: day) {
                rows += known
            } else {
                do {
                    if let report = try await client.salesReport(vendorNumber: vendorNumber, day: day) {
                        await salesDays.store(report, for: day)
                        rows += report
                    } else if index < days.count - Self.lateReportDays {
                        await salesDays.store([], for: day)
                    }
                } catch SourceError.forbidden {
                    progress(1)
                    return ASCSales(entries: [], state: .notAllowed)
                }
            }
            progress(Double(index + 1) / Double(days.count))
        }
        return ASCSales(entries: SalesEntry.entries(rows, apps: apps), state: .loaded)
    }
}
