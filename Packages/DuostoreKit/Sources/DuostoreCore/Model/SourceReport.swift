import Foundation

/// A filter a source report may accept. The raw values are the MCP parameter names.
public enum ReportFilter: String, CaseIterable, Sendable {
    case range
    case app = "appId"
    case store
}

/// What a report's rows stand for.
public enum ReportScope: String, Sendable {
    case perApp, perStream, project
}

public enum FigureUnit: String, Sendable {
    case count, money, rating
    /// A share of one: 0.98 is 98%.
    case fraction
}

public struct ReportFigure: Equatable, Sendable {
    public let id: String
    public let title: String
    public let unit: FigureUnit
    /// Money is in the display currency.
    public let value: Availability<Double>
    /// The display currency; money only.
    public let currency: String?
    /// The amount in the source's own currency; nil when the source mixes currencies or the figure is not money.
    public let original: Money?
    public let estimated: Bool

    public init(
        id: String,
        title: String,
        unit: FigureUnit,
        value: Availability<Double>,
        currency: String? = nil,
        original: Money? = nil,
        estimated: Bool = false
    ) {
        self.id = id
        self.title = title
        self.unit = unit
        self.value = value
        self.currency = currency
        self.original = original
        self.estimated = estimated
    }
}

public struct ReportSeries: Equatable, Sendable {
    public let figureID: String
    public let days: [DayValue]

    public init(figureID: String, days: [DayValue]) {
        self.figureID = figureID
        self.days = days
    }
}

public struct ReportRow: Equatable, Sendable {
    /// Nil when the row matches no Duostore app.
    public let app: AppID?
    /// The source's own id: App Store Connect app id, Google Play package, AdMob app id or Firebase stream id.
    public let sourceID: String
    public let name: String
    public let store: Store?
    public let figures: [ReportFigure]

    public init(app: AppID?, sourceID: String, name: String, store: Store?, figures: [ReportFigure]) {
        self.app = app
        self.sourceID = sourceID
        self.name = name
        self.store = store
        self.figures = figures
    }
}

/// What a report's figures can be split by. The raw values are the MCP `breakdown` values.
public enum ReportBreakdown: String, CaseIterable, Sendable {
    case country, adUnit, format, event, version
}

public struct BreakdownRow: Equatable, Sendable {
    public let key: String
    public let label: String
    public let figures: [ReportFigure]

    public init(key: String, label: String, figures: [ReportFigure]) {
        self.key = key
        self.label = label
        self.figures = figures
    }
}

public struct BreakdownTable: Equatable, Sendable {
    public static let maxRows = 50

    public let breakdown: ReportBreakdown
    public let rows: [BreakdownRow]
    /// How many rows there were before the cut to `maxRows`, 0 when the source was read and gave none; or why
    /// the source was not read.
    public let totalRows: Availability<Int>

    public var truncated: Bool {
        guard case let .value(total) = totalRows else { return false }
        return total > rows.count
    }

    /// A breakdown that was read. `rows` must already be sorted, largest first.
    public init(_ breakdown: ReportBreakdown, sorted rows: [BreakdownRow]) {
        self.breakdown = breakdown
        self.rows = Array(rows.prefix(Self.maxRows))
        totalRows = .value(rows.count)
    }

    /// A breakdown that was not read: no rows, and `reason`, which is never a value.
    public init(_ breakdown: ReportBreakdown, unread reason: Availability<Int>) {
        self.breakdown = breakdown
        rows = []
        totalRows = reason
    }
}

public struct SourceReportQuery: Hashable, Sendable {
    public let source: SourceKind
    public let range: DateRangePreset?
    public let app: AppID?
    public let store: Store?
    public let breakdown: ReportBreakdown?
    public let now: Date

    public init(
        source: SourceKind,
        range: DateRangePreset?,
        app: AppID?,
        store: Store?,
        breakdown: ReportBreakdown? = nil,
        now: Date
    ) {
        self.source = source
        self.range = range
        self.app = app
        self.store = store
        self.breakdown = breakdown
        self.now = now
    }

    public var effectiveRange: DateRangePreset {
        range ?? .last30Days
    }

    /// Throws `SourceReportError.unsupportedFilter` for the first filter (range, appId, store) the source lacks,
    /// then `unsupportedBreakdown` for a breakdown it lacks.
    public func validated() throws -> SourceReportQuery {
        let offer = SourceOffer.of(source)
        let supported = offer.filters
        let given: [(ReportFilter, Bool)] = [
            (.range, range != nil), (.app, app != nil), (.store, store != nil)
        ]
        for (filter, isSet) in given where isSet && !supported.contains(filter) {
            throw SourceReportError.unsupportedFilter(source: source, filter: filter, supported: supported)
        }
        if let breakdown, !offer.breakdowns.contains(breakdown) {
            throw SourceReportError.unsupportedBreakdown(
                source: source, breakdown: breakdown, supported: offer.breakdowns
            )
        }
        return self
    }
}

public struct SourceReport: Equatable, Sendable {
    public let source: SourceKind
    public let query: SourceReportQuery
    public let scope: ReportScope
    public let asOf: Date?
    public let figures: [ReportFigure]
    public let daily: [ReportSeries]
    public let rows: [ReportRow]
    public let notes: [String]
    /// Nil when the query asked for no breakdown.
    public let breakdown: BreakdownTable?

    public init(
        source: SourceKind,
        query: SourceReportQuery,
        scope: ReportScope,
        asOf: Date?,
        figures: [ReportFigure],
        daily: [ReportSeries],
        rows: [ReportRow],
        notes: [String],
        breakdown: BreakdownTable? = nil
    ) {
        self.source = source
        self.query = query
        self.scope = scope
        self.asOf = asOf
        self.figures = figures
        self.daily = daily
        self.rows = rows
        self.notes = notes
        self.breakdown = breakdown
    }
}

/// What a source's report offers: its filters, scope, figure ids and breakdowns.
public struct SourceOffer: Equatable, Sendable {
    public let source: SourceKind
    public let filters: [ReportFilter]
    public let scope: ReportScope
    /// In display order.
    public let figures: [String]
    public let estimated: [String]
    /// The figure ids that have a daily series.
    public let daily: [String]
    public let breakdowns: [ReportBreakdown]

    /// Every AdMob figure is an estimate.
    private static let adMobFigures = [
        "earnings", "impressions", "clicks", "adRequests", "matchRate", "clickRate", "rpm"
    ]

    private static let firebaseRevenue = ["revenue", "purchaseRevenue", "adRevenue"]

    public static func of(_ kind: SourceKind) -> SourceOffer {
        switch kind {
        case .appStoreConnect:
            SourceOffer(source: kind, filters: [.range, .app], scope: .perApp,
                        figures: ["netRevenue", "downloads", "rating"], estimated: [],
                        daily: ["netRevenue", "downloads"], breakdowns: [])
        case .googlePlay:
            SourceOffer(source: kind, filters: [.range, .app], scope: .perApp,
                        figures: ["earnings", "estimatedSales", "installs", "uninstalls", "userInstalls",
                                  "activeDevices", "rating", "crashes", "anrs", "crashRate", "anrRate"],
                        estimated: ["estimatedSales"],
                        daily: ["earnings", "estimatedSales", "installs", "uninstalls", "userInstalls",
                                "activeDevices", "crashes", "anrs", "crashRate", "anrRate"],
                        breakdowns: [.country, .version])
        case .revenueCat:
            SourceOffer(source: kind, filters: [.range], scope: .project,
                        figures: ["active_subscriptions", "active_trials", "mrr", "revenue", "revenueInRange"],
                        estimated: [], daily: ["active_subscriptions", "active_trials", "mrr", "revenue"],
                        breakdowns: [])
        case .adMob:
            SourceOffer(source: kind, filters: [.range, .app, .store], scope: .perApp,
                        figures: adMobFigures, estimated: adMobFigures,
                        daily: ["earnings", "impressions", "clicks", "adRequests"],
                        breakdowns: [.country, .adUnit, .format])
        case .firebaseAnalytics:
            SourceOffer(source: kind, filters: [.range, .app, .store], scope: .perStream,
                        figures: ["activeUsers", "newUsers", "sessions", "users", "users7Day", "users28Day",
                                  "crashFreeUsers", "crashAffectedUsers", "retentionDay1", "retentionDay7"]
                            + firebaseRevenue,
                        estimated: [], daily: ["activeUsers", "newUsers", "sessions"] + firebaseRevenue,
                        breakdowns: [.event])
        }
    }
}

public enum SourceReportError: Error, Equatable, Sendable {
    case unsupportedFilter(source: SourceKind, filter: ReportFilter, supported: [ReportFilter])
    case unsupportedBreakdown(source: SourceKind, breakdown: ReportBreakdown, supported: [ReportBreakdown])
    case noData(SourceKind)
    case unavailable

    public var message: String {
        switch self {
        case let .unsupportedFilter(source, filter, supported):
            let list = supported.isEmpty ? "none" : supported.map(\.rawValue).joined(separator: ", ")
            return "\(source.displayName) does not support the `\(filter.rawValue)` filter. Supported: \(list)."
        case let .unsupportedBreakdown(source, breakdown, supported):
            let list = supported.isEmpty ? "none" : supported.map(\.rawValue).joined(separator: ", ")
            return "\(source.displayName) has no `\(breakdown.rawValue)` breakdown. Supported: \(list)."
        case let .noData(kind):
            return "No data from \(kind.displayName) yet. Connect it in Duostore's Sources screen, or wait for its first sync."
        case .unavailable:
            return "Source reports are not available here."
        }
    }
}
