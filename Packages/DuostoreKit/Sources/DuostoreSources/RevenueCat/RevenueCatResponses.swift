import Foundation

/// RevenueCat's overview metrics and daily charts for one project, as the last sync read them. Kept in the stored
/// snapshot: only what RevenueCat returned, never the key.
public struct RevenueCatMetrics: Equatable, Codable, Sendable {
    public let projectID: String
    /// Nil when the project id was entered, so the project list was not read.
    public let projectName: String?
    /// The code the amounts of `metrics` are in, as RevenueCat said.
    public let currency: String
    public let metrics: [RevenueCatMetric]
    /// Nil when stored before the charts were read. Optional, so older files still read.
    public var charts: RevenueCatCharts?

    public init(
        projectID: String, projectName: String?, currency: String, metrics: [RevenueCatMetric],
        charts: RevenueCatCharts? = nil
    ) {
        self.charts = charts
        self.projectID = projectID
        self.projectName = projectName
        self.currency = currency
        self.metrics = metrics
    }

    public func metric(_ id: String) -> RevenueCatMetric? {
        metrics.first { $0.id == id }
    }
}

/// One overview metric. `period` is RevenueCat's ISO 8601 duration: "P0D" (now) or "P28D" (last 28 days).
public struct RevenueCatMetric: Equatable, Codable, Sendable {
    public let id: String
    public let name: String
    public let value: Double
    public let period: String
    public let updatedAt: Date?

    public init(id: String, name: String, value: Double, period: String, updatedAt: Date?) {
        self.id = id
        self.name = name
        self.value = value
        self.period = period
        self.updatedAt = updatedAt
    }

    /// The days of the period: 0 for "P0D", 28 for "P28D"; nil for another shape.
    public var periodDays: Int? {
        guard period.hasPrefix("P"), period.hasSuffix("D") else { return nil }
        return Int(period.dropFirst().dropLast())
    }
}

// MARK: - Wire format

struct RCProjectList: Decodable {
    let items: [RCProject]
    let nextPage: String?

    enum CodingKeys: String, CodingKey {
        case items
        case nextPage = "next_page"
    }
}

struct RCProject: Decodable {
    let id: String
    let name: String
}

struct RCOverview: Decodable {
    let metrics: [RCMetric]
    let currency: String?
}

struct RCMetric: Decodable {
    let id: String
    let name: String
    let value: Double
    let period: String
    /// Milliseconds since 1970.
    let lastUpdatedAt: Int64?

    enum CodingKeys: String, CodingKey {
        case id, name, value, period
        case lastUpdatedAt = "last_updated_at"
    }
}
