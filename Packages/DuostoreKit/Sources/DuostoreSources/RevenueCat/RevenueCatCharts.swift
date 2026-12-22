import DuostoreCore
import Foundation

/// RevenueCat's daily charts, as the last sync read them. The amounts are in `RevenueCatClient.currency`, the one they
/// were asked for in.
public struct RevenueCatCharts: Equatable, Codable, Sendable {
    public var charts: [RevenueCatChart]

    public init(charts: [RevenueCatChart]) {
        self.charts = charts
    }

    public func chart(_ id: String) -> RevenueCatChart? {
        charts.first { $0.id == id }
    }
}

/// One chart's days, oldest first. Each chart is read on its own, so each has its own state.
public struct RevenueCatChart: Equatable, Codable, Sendable {
    /// The report's id of the figure ("active_subscriptions"), not RevenueCat's name of the chart ("actives").
    public let id: String
    public let state: ReadState
    /// A day RevenueCat gave no value for is not here.
    public let days: [DayValue]
    /// The days RevenueCat marked as not finished.
    public let incomplete: [Date]

    public init(id: String, state: ReadState, days: [DayValue] = [], incomplete: [Date] = []) {
        self.id = id
        self.state = state
        self.days = days
        self.incomplete = incomplete
    }
}

// MARK: - Wire format

/// The charts Duostore reads, in reading order; the raw value is RevenueCat's name.
enum RCChartName: String, CaseIterable {
    case actives, trials, mrr, revenue

    var figureID: String {
        switch self {
        case .actives: "active_subscriptions"
        case .trials: "active_trials"
        case .mrr: "mrr"
        case .revenue: "revenue"
        }
    }

    var isMoney: Bool {
        self == .mrr || self == .revenue
    }
}

struct RCChart: Decodable {
    let resolution: String
    let currency: String?
    let measures: [RCMeasure]?
    let values: [RCChartValue]

    enum CodingKeys: String, CodingKey {
        case resolution, measures, values
        case currency = "yaxis_currency"
    }

    /// The days from `start` up to, not including, `end`, which is today. An answer that is not per day, amounts in
    /// another currency than the one asked for, or a day given twice is a `badResponse`. So is one that has values, but
    /// none of the figure from `start` to today: they are of another measure, or their times are not seconds.
    func days(_ name: RCChartName, from start: Date, until end: Date) throws -> RevenueCatChart {
        guard resolution == "day", !name.isMoney || currency == nil || currency == RevenueCatClient.currency else {
            throw SourceError.badResponse
        }
        let measure = try measure(name)
        let points = try values.compactMap { try $0.point(measure) }
        guard values.isEmpty || points.contains(where: { $0.day >= start && $0.day <= end }),
              Set(points.map(\.day)).count == points.count
        else { throw SourceError.badResponse }
        var days: [DayValue] = [], incomplete: [Date] = []
        for point in points where point.day >= start && point.day < end {
            if let number = point.number { days.append(DayValue(day: point.day, value: number)) }
            if point.isIncomplete { incomplete.append(point.day) }
        }
        return RevenueCatChart(
            id: name.figureID, state: .loaded, days: days.sorted { $0.day < $1.day }, incomplete: incomplete.sorted()
        )
    }

    /// Which of the chart's measures is the figure: the first one, except for revenue. That chart also counts
    /// transactions, and RevenueCat does not document the order, so the measure named "Revenue" is taken. Without names
    /// only a single measure is; of several, a count could be shown as money.
    private func measure(_ name: RCChartName) throws -> Int {
        guard name == .revenue else { return 0 }
        let names = (measures ?? []).map { $0.name?.lowercased() }
        guard names.contains(where: { $0 != nil }) else {
            guard names.count <= 1, Set(values.flatMap(\.measures)).count <= 1 else { throw SourceError.badResponse }
            return 0
        }
        let matches = names.indices.filter { names[$0] == "revenue" }
        guard matches.count == 1 else { throw SourceError.badResponse }
        return matches[0]
    }
}

/// One of a chart's measures. Its fields are not documented, so an entry without a text name has none.
struct RCMeasure: Decodable {
    let name: String?

    enum CodingKeys: String, CodingKey {
        case name = "display_name"
    }

    init(from decoder: any Decoder) throws {
        name = try? decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .name)
    }
}

/// One entry of a chart's `values`, in either of the two layouts in use: `[seconds, measure 0, measure 1, …]`, or an
/// object for one measure. Any other shape does not decode.
enum RCChartValue: Decodable {
    struct Point {
        /// The start of the UTC day of the entry's time.
        let day: Date
        /// Nil when RevenueCat gave null.
        let number: Double?
        let isIncomplete: Bool

        init(seconds: Double, number: Double?, isIncomplete: Bool) {
            // Plain arithmetic, so a time far from any calendar day is safe too.
            day = Date(timeIntervalSince1970: (seconds / 86400).rounded(.down) * 86400)
            self.number = number
            self.isIncomplete = isIncomplete
        }
    }

    case array([Double?])
    case object(measure: Int, Point)

    enum CodingKeys: String, CodingKey {
        case cohort, measure, value, incomplete
    }

    init(from decoder: any Decoder) throws {
        if let numbers = try? decoder.singleValueContainer().decode([Double?].self) {
            self = .array(numbers)
            return
        }
        let object = try decoder.container(keyedBy: CodingKeys.self)
        guard object.contains(.value) else { throw SourceError.badResponse }
        self = try .object(measure: object.decodeIfPresent(Int.self, forKey: .measure) ?? 0, Point(
            seconds: object.decode(Double.self, forKey: .cohort),
            number: object.decodeIfPresent(Double.self, forKey: .value),
            isIncomplete: object.decodeIfPresent(Bool.self, forKey: .incomplete) ?? false
        ))
    }

    /// The measures the entry has a value or a null of.
    var measures: [Int] {
        switch self {
        case let .array(numbers): Array(numbers.indices.dropLast())
        case let .object(measure, _): [measure]
        }
    }

    /// The entry's value of `measure`; nil for an object of another one.
    func point(_ measure: Int) throws -> Point? {
        switch self {
        case let .array(numbers):
            guard numbers.count > measure + 1, let seconds = numbers[0] else { throw SourceError.badResponse }
            return Point(seconds: seconds, number: numbers[measure + 1], isIncomplete: false)
        case let .object(own, point):
            return own == measure ? point : nil
        }
    }
}
