import Foundation

/// Day arithmetic on a fixed Gregorian UTC calendar, so a range never depends on the machine's time zone.
/// The sample and the live data share it, so "7D" means the same days on both.
public enum UTCDays {
    public static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// The start of the UTC day containing `date`.
    public static func start(of date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    /// `count` UTC day starts, oldest first; the last one is the day containing `date`.
    public static func days(_ count: Int, endingAt date: Date) -> [Date] {
        let last = start(of: date)
        return (0 ..< max(count, 0)).map { index in
            last.addingTimeInterval(-Double(count - 1 - index) * 86400)
        }
    }
}

public extension DateRangePreset {
    /// Number of days in the range when it ends on `lastDay` (that day included).
    func dayCount(lastDay: Date) -> Int {
        switch self {
        case .last7Days: 7
        case .last30Days: 30
        case .thisMonth: UTCDays.calendar.component(.day, from: lastDay)
        }
    }

    /// "Last 7 days", "Last 30 days", "This month (Dec 1–3)".
    func title(lastDay: Date) -> String {
        switch self {
        case .last7Days: return "Last 7 days"
        case .last30Days: return "Last 30 days"
        case .thisMonth:
            let parts = UTCDays.calendar.dateComponents([.month, .day], from: lastDay)
            let month = UTCDays.months[(parts.month ?? 1) - 1]
            let day = parts.day ?? 1
            return day == 1 ? "This month (\(month) 1)" : "This month (\(month) 1\u{2013}\(day))"
        }
    }
}
