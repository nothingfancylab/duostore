import DuostoreCore
import Foundation

/// One day of one app's crash and ANR ("app not responding") rates, each a share of its users from 0 to 1. Nil is a
/// rate Google did not give, never zero. Rates cannot be added up or averaged.
public struct PlayVitalsRow: Equatable, Codable, Sendable {
    /// The day in Los Angeles, the only time zone Google has for daily rates, as the UTC start of its date.
    public let day: Date
    /// The day's own rate.
    public var crashRate: Double?
    /// Google's rate over the 28 days that end on this one, weighted by each day's users.
    public var crashRate28Day: Double?
    public var anrRate: Double?
    public var anrRate28Day: Double?

    public init(
        day: Date, crashRate: Double? = nil, crashRate28Day: Double? = nil, anrRate: Double? = nil,
        anrRate28Day: Double? = nil
    ) {
        self.day = day
        self.crashRate = crashRate
        self.crashRate28Day = crashRate28Day
        self.anrRate = anrRate
        self.anrRate28Day = anrRate28Day
    }
}

/// One app's rates. The permission for them can be given per app, so every app has its own state.
public struct PlayVitalsApp: Equatable, Codable, Sendable {
    public let app: AppID
    public let state: ReadState
    /// Oldest first; empty unless `state` is `loaded`, and when Google gives the app no rate.
    public let rows: [PlayVitalsRow]

    public init(app: AppID, state: ReadState, rows: [PlayVitalsRow] = []) {
        self.app = app
        self.state = state
        self.rows = rows
    }
}

/// Google Play's crash and ANR rates of the last 31 days it has, from the Google Play Developer Reporting API.
public struct PlayVitals: Equatable, Codable, Sendable {
    public var apps: [PlayVitalsApp]

    public init(apps: [PlayVitalsApp] = []) {
        self.apps = apps
    }
}
