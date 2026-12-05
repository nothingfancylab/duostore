import DuostoreCore
import Foundation

/// The analytics report events Duostore reads.
public enum AnalyticsEvent: String, Sendable, CaseIterable {
    case impression
    case pageView

    /// From Apple's "Event" value, which is not case sensitive; nil for any other event (a tap, for example).
    init?(apple text: String) {
        switch text.lowercased() {
        case "impression": self = .impression
        case "page view": self = .pageView
        default: return nil
        }
    }
}

/// Counts of one app, day, event and source type, from Apple's App Store Discovery and Engagement report.
public struct AnalyticsEntry: Equatable, Sendable {
    /// The UTC start of the report's "Date".
    public let day: Date
    public let event: AnalyticsEvent
    /// Apple's "Source Type", such as "App Store search".
    public let sourceType: String
    public var counts: Double

    public init(day: Date, event: AnalyticsEvent, sourceType: String, counts: Double) {
        self.day = day
        self.event = event
        self.sourceType = sourceType
        self.counts = counts
    }
}

/// One app's analytics: where its report request stands and the counts read so far.
public struct AppAnalytics: Equatable, Sendable {
    public var state: AnalyticsState
    public var entries: [AnalyticsEntry]
    /// The first day the files read cover. Days before it are not counted, not zero.
    public var firstDay: Date?
    /// The last day the files read cover; nil when none was read.
    public var lastDay: Date?

    public init(state: AnalyticsState, entries: [AnalyticsEntry] = [], firstDay: Date? = nil, lastDay: Date? = nil) {
        self.state = state
        self.entries = entries
        self.firstDay = firstDay
        self.lastDay = lastDay
    }
}

/// The analytics files a connection has read, and the requests it made, for the life of the connection.
/// Apple keeps a file 35 days; what was read stays here so the 62 days shown keep their older part.
actor AnalyticsCache {
    /// Rows per app and processing day of the instance they came from.
    private var files: [String: [Date: [ASCAnalyticsRow]]] = [:]
    /// The UTC day a request was made from this Mac, per app.
    private var requested: [String: Date] = [:]
    /// True while requests are being created, so a second press sends nothing.
    private var isRequesting = false

    /// False when requests are already being created; else marks it until `endRequesting()`.
    func beginRequesting() -> Bool {
        guard !isRequesting else { return false }
        isRequesting = true
        return true
    }

    func endRequesting() {
        isRequesting = false
    }

    func has(app: String, processingDate: Date) -> Bool {
        files[app]?[processingDate] != nil
    }

    func store(_ rows: [ASCAnalyticsRow], app: String, processingDate: Date) {
        files[app, default: [:]][processingDate] = rows
    }

    func markRequested(app: String, day: Date) {
        requested[app] = day
    }

    func requestedDay(app: String) -> Date? {
        requested[app]
    }

    /// The app's rows for `days`. Apple restates a day in later files, so a day's rows come from the newest
    /// file that has the day, never from several ("use the latest instance"). Files whose processing day
    /// is before the window are dropped. `firstDay` is the oldest day any kept file covers.
    func rows(app: String, days: [Date]) -> AnalyticsRead {
        guard let start = days.first, let end = days.last else {
            return AnalyticsRead(rows: [], firstDay: nil, lastDay: nil)
        }
        files[app] = files[app]?.filter { $0.key >= start }
        var byDay: [Date: [ASCAnalyticsRow]] = [:]
        var covered: [Date] = []
        for processingDay in (files[app] ?? [:]).keys.sorted() {
            let rows = files[app]?[processingDay] ?? []
            // A file with no rows (every line under Apple's threshold) still covers the day before it.
            covered.append(rows.map(\.day).min() ?? processingDay.addingTimeInterval(-86400))
            let grouped = Dictionary(grouping: rows.filter { $0.appleID == app || $0.appleID.isEmpty }, by: \.day)
            for (day, dayRows) in grouped {
                byDay[day] = dayRows
            }
        }
        let shown = byDay.filter { $0.key >= start && $0.key <= end }
        let rows = shown.keys.sorted().flatMap { shown[$0] ?? [] }
        // A file processed on a day covers through the day before it, even when that day has no rows.
        let newestFile = (files[app]?.keys.max()).map { $0.addingTimeInterval(-86400) }
        let last = [shown.keys.max(), newestFile].compactMap(\.self).max()
        let first = covered.min().map { max($0, start) }
        return AnalyticsRead(rows: rows, firstDay: first, lastDay: last.map { min($0, end) })
    }
}

/// What the cache holds for one app over the window.
struct AnalyticsRead {
    let rows: [ASCAnalyticsRow]
    /// The oldest day a kept file covers; nil when none was read.
    let firstDay: Date?
    /// The day before the newest file's processing day, or a later day with data.
    let lastDay: Date?
}

extension AnalyticsEntry {
    /// Impression and page view rows summed per day, event and source type; other events are left out.
    static func entries(_ rows: [ASCAnalyticsRow]) -> [AnalyticsEntry] {
        var order: [String] = []
        var summed: [String: AnalyticsEntry] = [:]
        for row in rows {
            guard let event = AnalyticsEvent(apple: row.event) else { continue }
            let key = [String(row.day.timeIntervalSince1970), event.rawValue, row.sourceType.lowercased()]
                .joined(separator: "\t")
            if summed[key] == nil {
                order.append(key)
                summed[key] = AnalyticsEntry(day: row.day, event: event, sourceType: row.sourceType, counts: row.counts)
            } else {
                summed[key]?.counts += row.counts
            }
        }
        return order.compactMap { summed[$0] }
    }
}
