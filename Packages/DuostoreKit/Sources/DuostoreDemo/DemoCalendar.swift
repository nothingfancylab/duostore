import DuostoreCore
import Foundation

/// Day arithmetic on a fixed Gregorian UTC calendar, so results never depend on the machine's time zone.
enum DemoCalendar {
    static let dayCount = 90

    static let calendar = UTCDays.calendar

    /// `dayCount` UTC day starts, oldest first; the last one is the day containing `now`.
    static func days(endingAt now: Date) -> [Date] {
        UTCDays.days(dayCount, endingAt: now)
    }

    /// Number of days in the range, ending on `lastDay`.
    static func length(of range: DateRangePreset, lastDay: Date) -> Int {
        range.dayCount(lastDay: lastDay)
    }

    /// "Last 7 days", "Last 30 days", "This month (Dec 1–3)".
    static func label(of range: DateRangePreset, lastDay: Date) -> String {
        range.title(lastDay: lastDay)
    }

    static func isWeekend(_ day: Date) -> Bool {
        calendar.isDateInWeekend(day)
    }
}

/// Index windows into a 90-day series for a range and the period before it.
struct DayWindow: Equatable {
    let current: Range<Int>
    let previous: Range<Int>

    init(_ range: DateRangePreset, days: [Date]) {
        let count = days.count
        let length = days.last.map { DemoCalendar.length(of: range, lastDay: $0) } ?? 0
        current = max(0, count - length) ..< count
        previous = max(0, count - 2 * length) ..< max(0, count - length)
    }
}
