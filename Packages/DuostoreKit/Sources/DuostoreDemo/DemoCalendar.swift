import DuostoreCore
import Foundation

/// Day arithmetic on a fixed Gregorian UTC calendar, so results never depend on the machine's time zone.
enum DemoCalendar {
    static let dayCount = 90

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// `dayCount` UTC day starts, oldest first; the last one is the day containing `now`.
    static func days(endingAt now: Date) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return (0 ..< dayCount).map { index in
            today.addingTimeInterval(-Double(dayCount - 1 - index) * 86400)
        }
    }

    /// Number of days in the range, ending on `lastDay`.
    static func length(of range: DateRangePreset, lastDay: Date) -> Int {
        switch range {
        case .last7Days: 7
        case .last30Days: 30
        case .thisMonth: calendar.component(.day, from: lastDay)
        }
    }

    /// "Last 7 days", "Last 30 days", "This month (Dec 1–3)".
    static func label(of range: DateRangePreset, lastDay: Date) -> String {
        switch range {
        case .last7Days: return "Last 7 days"
        case .last30Days: return "Last 30 days"
        case .thisMonth:
            let parts = calendar.dateComponents([.month, .day], from: lastDay)
            let month = months[(parts.month ?? 1) - 1]
            let day = parts.day ?? 1
            return day == 1 ? "This month (\(month) 1)" : "This month (\(month) 1\u{2013}\(day))"
        }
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
