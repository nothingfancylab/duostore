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

    public init(id: String, title: String, value: String, target: Route) {
        self.id = id
        self.title = title
        self.value = value
        self.target = target
    }
}

/// The menu bar panel: four headline figures, the first attention items and the MCP server's state,
/// all read at the top filter and range (per-card overrides do not apply here).
@MainActor
@Observable
public final class MenuBarModel {
    /// Shown instead of the figures while nothing is connected.
    public static let emptyText = "Connect App Store Connect or Google Play to see your numbers here."
    /// What a figure shows before its first load, and when its load failed.
    public static let placeholder = "\u{2014}"
    /// How many attention items the panel lists.
    public static let attentionLimit = 3

    public let app: AppModel
    public private(set) var figures: [MenuBarFigure] = MenuBarModel.figures(snapshot: nil, reviews: nil)
    public private(set) var attentionCount = 0
    public private(set) var attentionItems: [AttentionItem] = []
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

    /// "All platforms · Last 30 days".
    public var headerText: String {
        "\(app.storeFilter.topBarLabel) \u{00B7} \(Self.rangeText(app.range))"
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
        figures = Self.figures(snapshot: snapshot, reviews: reviews)
        attentionCount = snapshot?.attention.count ?? 0
        attentionItems = Array((snapshot?.attention ?? []).prefix(Self.attentionLimit))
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

    private static func figures(snapshot: OverviewSnapshot?, reviews: Int?) -> [MenuBarFigure] {
        func text(_ index: Int) -> String {
            guard let snapshot, index < snapshot.kpis.count else { return placeholder }
            switch snapshot.kpis[index].value {
            case let .value(text): return text
            case .notConnected: return "Not connected"
            case .waiting: return "Waiting"
            case .notAvailable: return "Not available"
            }
        }
        return [
            MenuBarFigure(id: "revenue", title: "Net revenue", value: text(0), target: .overview),
            MenuBarFigure(id: "downloads", title: "Downloads", value: text(2), target: .overview),
            MenuBarFigure(id: "rating", title: "Average rating", value: text(3), target: .overview),
            MenuBarFigure(
                id: "reviews", title: "Reviews to reply",
                value: reviews.map(String.init) ?? placeholder, target: .reviews
            )
        ]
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
