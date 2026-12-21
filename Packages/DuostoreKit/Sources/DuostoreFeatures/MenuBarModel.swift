import DuostoreCore
import Foundation
import Observation

/// One headline figure in the menu bar panel.
public struct MenuBarFigure: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let value: String
    /// Where a click on the figure goes.
    public let target: Route
    /// Why a waiting figure waits, for example "Waiting for store sales reports".
    public let note: String?
    /// The change against the previous period; nil when there is none.
    public let delta: Delta?
    /// Daily values for a sparkline; empty when the figure has none.
    public let spark: [DayValue]
    /// True when `value` is a number; false for the placeholder and the state texts
    /// ("Not connected", "Waiting", "Not available").
    public let isValue: Bool
    /// "App Store only" when the figure leaves out another store the apps are on; nil otherwise.
    public let coverage: String?

    public var trend: Trend? {
        Format.trend(delta)
    }

    /// "+12.4%" and the like; nil when the change is undefined.
    public var deltaText: String? {
        delta?.fraction == nil ? nil : Format.delta(delta)
    }

    /// The value, with what it covers and the change when there are any: "$1,204, up 12.4% vs previous
    /// period" or "1,204, App Store only, no change vs previous period".
    public var accessibilityValue: String {
        [value, coverage, Format.trendPhrase(delta)].compactMap(\.self).joined(separator: ", ")
    }

    public init(
        id: String, title: String, value: String, target: Route, note: String? = nil,
        delta: Delta? = nil, spark: [DayValue] = [], isValue: Bool = false, coverage: String? = nil
    ) {
        self.id = id
        self.title = title
        self.value = value
        self.target = target
        self.note = note
        self.delta = delta
        self.spark = spark
        self.isValue = isValue
        self.coverage = coverage
    }
}

/// The menu bar panel: four headline figures, the attention count and level and the MCP server's state,
/// all read at the top filter and range (per-card overrides do not apply here).
@MainActor
@Observable
public final class MenuBarModel {
    /// Shown instead of the figures while nothing is connected.
    public static let emptyText = "Connect App Store Connect or Google Play to see your numbers here."
    /// What a figure shows before its first load, and when its load failed.
    public static let placeholder = "\u{2014}"

    public let app: AppModel
    public private(set) var figures: [MenuBarFigure] = MenuBarModel.figures(snapshot: nil, reviews: nil) { _ in nil }
    public private(set) var attentionCount = 0
    /// The first attention item, which the panel's "Needs attention" row opens.
    public private(set) var firstAttentionItem: AttentionItem?
    /// The most severe level among all attention items; nil with none.
    public private(set) var attentionLevel: StatusLevel?
    public private(set) var mcpText: String?

    @ObservationIgnored private var generation = 0
    /// Test seam: runs after a load's calls finish and before it decides whether to apply them.
    @ObservationIgnored var loadWillApply: (@MainActor () async -> Void)?

    public init(app: AppModel) {
        self.app = app
    }

    public var hasAttention: Bool {
        attentionCount > 0
    }

    public var isConnected: Bool {
        app.filtersEnabled
    }

    /// "All platforms · Last 30 days", with " · Sample data" while invented data is showing.
    public var headerText: String {
        let text = "\(app.storeFilter.topBarLabel) \u{00B7} \(Self.rangeText(app.range))"
        return app.isSampleData ? "\(text) \u{00B7} Sample data" : text
    }

    /// Loads the figures with one `overview(_:)` call at the top filter and, when the server can be
    /// switched, one `clients()` call. A newer load supersedes this one; a cancelled load leaves the
    /// previous state.
    public func load() async {
        generation += 1
        let mine = generation
        let repos = app.repositories
        let query = MetricQuery(store: app.storeFilter, range: app.range, now: app.now)
        let isAvailable = app.isMCPServerAvailable
        let isOn = app.isMCPOn
        let reviews = app.reviewsBadge ?? 0

        async let snapshotResult = Self.attempt { try await repos.metrics.overview(query) }
        async let clientsResult = Self.attempt { isAvailable && isOn ? try await repos.mcp.clients() : [] }
        let snapshot = try? await snapshotResult.get()
        let clients = try? await clientsResult.get()

        await loadWillApply?()
        guard !Task.isCancelled, mine == generation else { return }
        figures = Self.figures(snapshot: snapshot, reviews: reviews) { [app] kpi in
            app.coverageText(for: kpi, filter: query.store)
        }
        attentionCount = snapshot?.attention.count ?? 0
        firstAttentionItem = snapshot?.attention.first
        attentionLevel = Self.attentionLevel(snapshot?.attention ?? [])
        mcpText = Self.mcpText(isAvailable: isAvailable, isOn: isOn, clients: clients)
    }

    /// Loads once, then again whenever the shared data, the top filter, the range or the MCP switch
    /// changes, until the calling task is cancelled.
    public func run() async {
        let changes = Observations { [app] in
            _ = (app.dataRevision, app.storeFilter, app.range, app.isMCPOn)
        }
        for await _ in changes {
            if Task.isCancelled { return }
            await load()
        }
    }

    public func open(_ figure: MenuBarFigure) {
        app.route = figure.target
    }

    public func open(_ item: AttentionItem) {
        app.open(item)
    }

    // MARK: Helpers

    private static func figures(
        snapshot: OverviewSnapshot?, reviews: Int?, coverage: (KPI) -> String?
    ) -> [MenuBarFigure] {
        /// The value text and, for a waiting value, its note; `snapshot.kpis` follows `OverviewModel.kpiCards`.
        func figure(_ id: String, _ title: String, _ card: CardID) -> MenuBarFigure {
            guard let snapshot, let index = OverviewModel.kpiCards.firstIndex(of: card),
                  index < snapshot.kpis.count
            else { return MenuBarFigure(id: id, title: title, value: placeholder, target: .overview) }
            switch snapshot.kpis[index].value {
            case let .value(text):
                let kpi = snapshot.kpis[index]
                return MenuBarFigure(
                    id: id, title: title, value: text, target: .overview, delta: kpi.delta, spark: kpi.spark,
                    isValue: true, coverage: coverage(kpi)
                )
            case .notConnected:
                return MenuBarFigure(id: id, title: title, value: "Not connected", target: .overview)
            case let .waiting(note):
                return MenuBarFigure(id: id, title: title, value: "Waiting", target: .overview, note: note)
            case .notAvailable:
                return MenuBarFigure(id: id, title: title, value: "Not available", target: .overview)
            }
        }
        return [
            figure("revenue", "Net revenue", .kpiRevenue),
            figure("downloads", "Downloads", .kpiDownloads),
            figure("rating", "Average rating", .kpiRating),
            MenuBarFigure(
                id: "reviews", title: "Reviews to reply",
                value: reviews.map(String.init) ?? placeholder, target: .reviews, isValue: reviews != nil
            )
        ]
    }

    private static func attentionLevel(_ items: [AttentionItem]) -> StatusLevel? {
        if items.contains(where: { $0.level == .problem }) { return .problem }
        if items.contains(where: { $0.level == .warning }) { return .warning }
        return items.first?.level
    }

    private static func mcpText(isAvailable: Bool, isOn: Bool, clients: [MCPClient]?) -> String? {
        guard isAvailable else { return nil }
        guard isOn else { return "MCP off" }
        guard let clients else { return "MCP on" }
        return "MCP on \u{00B7} \(clients.count) \(clients.count == 1 ? "client" : "clients")"
    }

    private static func rangeText(_ range: DateRangePreset) -> String {
        switch range {
        case .last7Days: "Last 7 days"
        case .last30Days: "Last 30 days"
        case .thisMonth: "This month"
        }
    }

    private nonisolated static func attempt<T: Sendable>(
        _ work: @Sendable () async throws -> T
    ) async -> Result<T, Error> {
        do { return try await .success(work()) } catch { return .failure(error) }
    }
}
