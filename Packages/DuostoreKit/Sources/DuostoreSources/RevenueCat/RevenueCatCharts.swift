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

    /// The days from `start` up to, not including, `end`. An answer that is not per day, amounts in another currency
    /// than the one asked for, or a day given twice is a `badResponse`.
    func days(_ name: RCChartName, from start: Date, until end: Date) throws -> RevenueCatChart {
        guard resolution == "day", !name.isMoney || currency == nil || currency == RevenueCatClient.currency else {
            throw SourceError.badResponse
        }
        let measure = try measure(name)
        var days: [DayValue] = [], incomplete: [Date] = [], seen: Set<Date> = []
        for value in try values.compactMap({ try $0.point(measure) }) where value.time >= start && value.time < end {
            let day = UTCDays.start(of: value.time)
            guard seen.insert(day).inserted else { throw SourceError.badResponse }
            if let number = value.number { days.append(DayValue(day: day, value: number)) }
            if value.isIncomplete { incomplete.append(day) }
        }
        return RevenueCatChart(
            id: name.figureID, state: .loaded, days: days.sorted { $0.day < $1.day }, incomplete: incomplete.sorted()
        )
    }

    /// Which of the chart's measures is the figure. The revenue chart also counts transactions, and RevenueCat does
    /// not document the order, so when the measures have names the one named "Revenue" is taken.
    private func measure(_ name: RCChartName) throws -> Int {
        let names = (measures ?? []).map { $0.name?.lowercased() }
        guard name == .revenue, names.contains(where: { $0 != nil }) else { return 0 }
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
        let time: Date
        /// Nil when RevenueCat gave null.
        let number: Double?
        let isIncomplete: Bool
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
            time: Date(timeIntervalSince1970: object.decode(Double.self, forKey: .cohort)),
            number: object.decodeIfPresent(Double.self, forKey: .value),
            isIncomplete: object.decodeIfPresent(Bool.self, forKey: .incomplete) ?? false
        ))
    }

    /// The entry's value of `measure`; nil for an object of another one.
    func point(_ measure: Int) throws -> Point? {
        switch self {
        case let .array(numbers):
            guard numbers.count > measure + 1, let seconds = numbers[0] else { throw SourceError.badResponse }
            return Point(time: Date(timeIntervalSince1970: seconds), number: numbers[measure + 1], isIncomplete: false)
        case let .object(own, point):
            return own == measure ? point : nil
        }
    }
}
