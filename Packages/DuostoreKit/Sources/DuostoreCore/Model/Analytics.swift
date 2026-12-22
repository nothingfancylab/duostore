import Foundation

/// Where Apple's analytics reports (page views, impressions, traffic sources) stand for one App Store app.
/// Duostore reads them only when a report request already exists; it creates one only when the person
/// asks for it.
public enum AnalyticsState: Hashable, Codable, Sendable {
    /// No report request exists for the app.
    case notRequested
    /// A request exists and Apple has not delivered data yet. `requested` is the UTC day the request was
    /// made from this Mac, nil when it was made elsewhere or before the app started (Apple does not say when).
    case waiting(requested: Date?)
    /// Data is in hand through this UTC day.
    case loaded(through: Date)
    /// Apple stopped the request because its reports were not read for a long time.
    case stopped
    /// The key's role may not read analytics reports.
    case notAllowed
    /// The reports could not be read this time; what was read before stays.
    case unreadable

    /// True when "Turn On Analytics Reports…" applies: no request, or a stopped one.
    public var canRequest: Bool {
        self == .notRequested || self == .stopped
    }

    /// The name used over MCP.
    public var argumentName: String {
        switch self {
        case .notRequested: "notRequested"
        case .waiting: "waiting"
        case .loaded: "loaded"
        case .stopped: "stopped"
        case .notAllowed: "notAllowed"
        case .unreadable: "unreadable"
        }
    }

    /// One plain sentence about the state at `now`, shown in the app and given over MCP.
    public func sentence(now: Date) -> String {
        switch self {
        case .notRequested:
            Self.explanation
        case let .waiting(requested?) where Self.isOverdue(requested, now: now):
            "Requested on \(Self.day(requested)). Apple has sent no data yet; an app with very few visits may get none."
        case let .waiting(requested?):
            "Requested on \(Self.day(requested)). Apple delivers the first data in 1–2 days."
        case .waiting(nil):
            "Requested. Apple delivers the first data 1–2 days after the request; an app with very few visits may "
                + "get none."
        case let .loaded(through):
            "Page views through \(Self.day(through))."
        case .stopped:
            "Apple stopped the analytics reports for this app because they were not read for a long time. "
                + "Turning them on again creates a new report request; the first data arrives 1–2 days later."
        case .notAllowed:
            "This key cannot read analytics reports. Keys with the Admin, Finance or Sales role can. "
                + "To use another key, disconnect and connect again."
        case .unreadable:
            "Apple’s analytics reports could not be read this time. Duostore tries again at the next sync."
        }
    }

    /// Why page views and traffic sources need a step, and what that step writes.
    public static let explanation =
        "Page views and traffic sources come from Apple’s analytics reports. Turning them on creates a report "
            + "request in your App Store Connect account; the first data arrives in 1–2 days. It needs a key with "
            + "the Admin role."

    /// The confirmation shown before anything is written to the account.
    public static let confirmTitle = "Turn on analytics reports?"
    public static let confirmMessage =
        "Duostore will create one ongoing analytics report request in your App Store Connect account for each app "
            + "that has none. Apple then prepares page views, impressions and traffic sources every day; the first "
            + "data arrives in 1–2 days. Nothing else is changed. You can see the requests in App Store Connect."
    public static let buttonTitle = "Turn On Analytics Reports…"
    /// What a key without the Admin role gets when it tries.
    public static let needsAdmin = "This key cannot turn on analytics reports. It needs the Admin role."

    /// The states of several apps as one, for a source row: the one that needs the person first, then
    /// loaded as soon as one app has data. Waiting only when no app has any, since the oldest known request
    /// day. The order of `states` does not matter.
    public static func combined(_ states: [AnalyticsState]) -> AnalyticsState? {
        guard !states.isEmpty else { return nil }
        let blockers: [AnalyticsState] = [.notAllowed, .notRequested, .stopped, .unreadable]
        if let blocker = blockers.first(where: states.contains) {
            return blocker
        }
        // The oldest last day of the loaded apps, so nothing is claimed for an app that is behind.
        let days = states.compactMap { state -> Date? in
            if case let .loaded(through) = state {
                through
            } else {
                nil
            }
        }
        if let oldest = days.min() {
            return .loaded(through: oldest)
        }
        // Without a loaded app, every state left is waiting.
        let requests = states.compactMap { state -> Date? in
            if case let .waiting(requested) = state {
                requested
            } else {
                nil
            }
        }
        return .waiting(requested: requests.min())
    }

    /// True when a request made on the UTC day `requested` is more than 3 UTC days old.
    private static func isOverdue(_ requested: Date, now: Date) -> Bool {
        let days = UTCDays.calendar.dateComponents([.day], from: requested, to: UTCDays.start(of: now)).day
        return (days ?? 0) > 3
    }

    /// "Dec 5, 2026", a UTC report day.
    private static func day(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .omitted).month(.abbreviated).day().year()
        style.locale = Locale(identifier: "en_US")
        style.calendar = UTCDays.calendar
        style.timeZone = UTCDays.calendar.timeZone
        return date.formatted(style)
    }
}
