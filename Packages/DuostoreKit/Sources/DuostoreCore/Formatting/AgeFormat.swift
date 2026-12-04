import Foundation

public extension Format {
    /// "just now" (under a minute or in the future), "2 min ago", "3 h ago", "2 d ago".
    static func age(of date: Date, now: Date) -> String {
        let seconds = now.timeIntervalSince(date)
        guard seconds >= 60 else { return "just now" }
        let total = Int(min(seconds, 1e12))
        if total < 3600 {
            return "\(total / 60) min ago"
        }
        if total < 86400 {
            return "\(total / 3600) h ago"
        }
        return "\(total / 86400) d ago"
    }
}
