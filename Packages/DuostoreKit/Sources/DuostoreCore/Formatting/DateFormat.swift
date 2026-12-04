import Foundation

public extension Format {
    /// "Nov 28" in the year of `now`, "Nov 28, 2025" in any other year: an older review is not
    /// mistaken for a recent one. Fixed `en_US` locale and Gregorian calendar in `timeZone`.
    static func shortDate(_ date: Date, now: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var style = Date.FormatStyle(date: .omitted, time: .omitted).month(.abbreviated).day()
        if calendar.component(.year, from: date) != calendar.component(.year, from: now) {
            style = style.year()
        }
        style.locale = Locale(identifier: "en_US")
        style.calendar = calendar
        style.timeZone = timeZone
        return date.formatted(style)
    }
}
