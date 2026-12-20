import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Testing

private let fixedNow = Date(timeIntervalSince1970: 1_780_000_000)

@MainActor
private func makeApp(_ scenario: DemoScenario) async -> AppModel {
    let app = AppModel(scenario: scenario, clock: { fixedNow })
    await app.reload()
    return app
}

/// The Overview's value text for a KPI card, as the Overview screen would show it.
@MainActor
private func overviewValue(_ overview: OverviewModel, _ card: CardID) -> String? {
    guard case let .loaded(kpi) = overview.kpis[card], case let .value(text) = kpi.value else { return nil }
    return text
}

/// Polls until `condition` holds, for at most two seconds.
@MainActor
private func eventually(_ condition: @MainActor () -> Bool) async -> Bool {
    for _ in 0 ..< 200 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

@MainActor
private func value(_ model: MenuBarModel, _ id: String) -> String? {
    model.figures.first { $0.id == id }?.value
}

@MainActor
struct MenuBarModelTests {
    @Test func startsWithFourPlaceholderFigures() {
        let model = MenuBarModel(app: AppModel(scenario: .sample, clock: { fixedNow }))
        #expect(model.figures.map(\.id) == ["revenue", "downloads", "rating", "reviews"])
        #expect(model.figures.map(\.title) == ["Net revenue", "Downloads", "Average rating", "Reviews to reply"])
        #expect(model.figures.map(\.target) == [.overview, .overview, .overview, .reviews])
        #expect(model.figures.allSatisfy { $0.value == "\u{2014}" })
        #expect(model.figures.allSatisfy { !$0.isValue })
    }

    @Test func showsTheSameNumbersAsTheOverview() async {
        let app = await makeApp(.sample)
        let overview = OverviewModel(app: app)
        await overview.load()
        let model = MenuBarModel(app: app)
        await model.load()
        #expect(value(model, "revenue") == overviewValue(overview, .kpiRevenue))
        #expect(value(model, "downloads") == overviewValue(overview, .kpiDownloads))
        #expect(value(model, "rating") == overviewValue(overview, .kpiRating))
        #expect(value(model, "revenue") != nil)
        #expect(value(model, "revenue") != "\u{2014}")
        #expect(model.figures.allSatisfy { $0.isValue })
    }

    @Test func figureTextsForStatesWithoutAValue() async {
        let app = await makeApp(.empty)
        let model = MenuBarModel(app: app)
        await model.load()
        #expect(value(model, "revenue") == "Not connected")
        #expect(value(model, "downloads") == "Not connected")
        #expect(value(model, "rating") == "Not connected")
        #expect(value(model, "reviews") == "0")
        #expect(model.figures.map(\.isValue) == [false, false, false, true])
        #expect(!model.isConnected)
    }

    @Test func aFailedLoadShowsDashes() async {
        let app = await makeApp(.sample)
        let base = app.repositories
        app.repositories = Repositories(
            apps: base.apps, metrics: FailingMetrics(inner: base.metrics), reviews: base.reviews,
            sources: base.sources, mcp: base.mcp
        )
        let model = MenuBarModel(app: app)
        await model.load()
        #expect(value(model, "revenue") == "\u{2014}")
        #expect(value(model, "downloads") == "\u{2014}")
        #expect(value(model, "rating") == "\u{2014}")
        #expect(model.figures.prefix(3).allSatisfy { !$0.isValue })
        #expect(model.firstAttentionItem == nil)
    }

    @Test func reviewsToReplyCountsTheWaitingReviews() async {
        let app = await makeApp(.sample)
        let model = MenuBarModel(app: app)
        await model.load()
        #expect(app.reviewsBadge != nil)
        #expect(value(model, "reviews") == String(app.reviewsBadge ?? 0))
    }

    @Test(arguments: [DemoScenario.sample, .stress])
    func keepsTheAttentionCountAndTheFirstItem(_ scenario: DemoScenario) async throws {
        let app = await makeApp(scenario)
        let full = try await app.repositories.metrics.overview(
            MetricQuery(store: app.storeFilter, range: app.range, now: app.now)
        ).attention
        let model = MenuBarModel(app: app)
        await model.load()
        #expect(model.attentionCount == full.count)
        #expect(model.firstAttentionItem == full.first)
        #expect(model.hasAttention == !full.isEmpty)
    }

    @Test func figuresCarryTheOverviewsDeltaAndSpark() async {
        let app = await makeApp(.sample)
        let overview = OverviewModel(app: app)
        await overview.load()
        let model = MenuBarModel(app: app)
        await model.load()
        for (id, card) in [("revenue", CardID.kpiRevenue), ("downloads", .kpiDownloads), ("rating", .kpiRating)] {
            guard case let .loaded(kpi) = overview.kpis[card] else {
                Issue.record("\(id) not loaded")
                continue
            }
            let figure = model.figures.first { $0.id == id }
            #expect(figure?.delta == kpi.delta)
            #expect(figure?.spark == kpi.spark)
        }
        #expect(model.figures.first { $0.id == "revenue" }?.spark.isEmpty == false)
    }

    @Test func reviewsFigureHasNoTrend() async {
        let app = await makeApp(.sample)
        let model = MenuBarModel(app: app)
        await model.load()
        let reviews = model.figures.first { $0.id == "reviews" }
        #expect(reviews?.delta == nil)
        #expect(reviews?.spark.isEmpty == true)
        #expect(reviews?.trend == nil)
        #expect(reviews?.deltaText == nil)
    }

    @Test func waitingFigureHasNoTrend() async {
        let app = await makeApp(.firstSync)
        let model = MenuBarModel(app: app)
        await model.load()
        let revenue = model.figures.first { $0.id == "revenue" }
        #expect(revenue?.value == "Waiting")
        #expect(revenue?.isValue == false)
        #expect(revenue?.spark.isEmpty == true)
        #expect(revenue?.trend == nil)
    }

    @Test func attentionLevelIsTheMostSevere() async throws {
        let app = await makeApp(.sample)
        let full = try await app.repositories.metrics.overview(
            MetricQuery(store: app.storeFilter, range: app.range, now: app.now)
        ).attention
        let model = MenuBarModel(app: app)
        await model.load()
        let expected: StatusLevel? = if full.contains(where: { $0.level == .problem }) {
            .problem
        } else if full.contains(where: { $0.level == .warning }) {
            .warning
        } else {
            full.first?.level
        }
        #expect(expected != nil)
        #expect(model.attentionLevel == expected)

        let emptyApp = await makeApp(.empty)
        let empty = MenuBarModel(app: emptyApp)
        await empty.load()
        #expect(empty.attentionLevel == nil)
    }

    @Test func ignoresPerCardOverrides() async {
        let plain = await makeApp(.sample)
        let plainModel = MenuBarModel(app: plain)
        await plainModel.load()
        let app = await makeApp(.sample)
        app.setOverride(.only(.googlePlay), for: .kpiRevenue)
        let model = MenuBarModel(app: app)
        await model.load()
        let overridden = OverviewModel(app: app)
        await overridden.load()
        #expect(value(model, "revenue") == value(plainModel, "revenue"))
        #expect(value(model, "revenue") != overviewValue(overridden, .kpiRevenue))
    }

    @Test func mcpTextFollowsTheServer() async throws {
        let app = await makeApp(.sample)
        let model = MenuBarModel(app: app)
        await model.load()
        #expect(model.mcpText == nil)

        app.isMCPServerAvailable = true
        await app.reload()
        await model.load()
        #expect(model.mcpText == "MCP off")

        try await app.repositories.mcp.setServerOn(true)
        await app.reload()
        await model.load()
        let count = try await app.repositories.mcp.clients().count
        #expect(count > 1)
        #expect(model.mcpText == "MCP on \u{00B7} \(count) clients")

        for client in try await app.repositories.mcp.clients().dropFirst() {
            try await app.repositories.mcp.revokeClient(client.id)
        }
        await model.load()
        #expect(model.mcpText == "MCP on \u{00B7} 1 client")
    }

    @Test func headerNamesTheFilterAndRange() {
        let app = AppModel(scenario: .empty, clock: { fixedNow })
        let model = MenuBarModel(app: app)
        #expect(model.headerText == "All platforms \u{00B7} Last 30 days")
        app.storeFilter = .only(.appStore)
        app.range = .last7Days
        #expect(model.headerText == "App Store \u{00B7} Last 7 days")
        app.range = .thisMonth
        #expect(model.headerText == "App Store \u{00B7} This month")
    }

    @Test func headerMarksSampleData() async {
        let app = AppModel(scenario: .sample, clock: { fixedNow })
        let model = MenuBarModel(app: app)
        #expect(model.headerText == "All platforms \u{00B7} Last 30 days \u{00B7} Sample data")
        await app.use(.empty).value
        #expect(model.headerText == "All platforms \u{00B7} Last 30 days")
    }

    @Test func aWaitingFigureKeepsItsNote() async {
        let app = await makeApp(.firstSync)
        let model = MenuBarModel(app: app)
        await model.load()
        let revenue = model.figures.first { $0.id == "revenue" }
        #expect(revenue?.value == "Waiting")
        #expect(revenue?.note == "Waiting for store sales reports")
        #expect(model.figures.first { $0.id == "reviews" }?.note == nil)
    }

    @Test func openingRoutes() async throws {
        let app = await makeApp(.sample)
        let model = MenuBarModel(app: app)
        await model.load()
        app.route = .sources
        model.open(model.figures[0])
        #expect(app.route == .overview)
        model.open(model.figures[3])
        #expect(app.route == .reviews)
        let item = try #require(model.firstAttentionItem)
        app.route = .overview
        model.open(item)
        #expect(app.route == item.target)
    }

    @Test func followsAppReloadsWithoutAManualLoad() async {
        let app = await makeApp(.empty)
        let model = MenuBarModel(app: app)
        let task = Task { await model.run() }
        #expect(await eventually { value(model, "revenue") == "Not connected" })

        await app.use(.sample).value
        let overview = OverviewModel(app: app)
        await overview.load()
        let expected = overviewValue(overview, .kpiRevenue)
        #expect(expected != nil)
        #expect(await eventually { value(model, "revenue") == expected })
        task.cancel()
    }

    @Test func followsTheTopFilter() async {
        let app = await makeApp(.sample)
        let model = MenuBarModel(app: app)
        let task = Task { await model.run() }
        #expect(await eventually { value(model, "revenue") != "\u{2014}" })

        app.storeFilter = .only(.appStore)
        let overview = OverviewModel(app: app)
        await overview.load()
        let expected = overviewValue(overview, .kpiRevenue)
        #expect(await eventually {
            model.headerText.hasPrefix("App Store") && value(model, "revenue") == expected
        })
        task.cancel()
    }

    @Test func aNewerLoadSupersedesAnOlderOne() async {
        let app = await makeApp(.sample)
        let model = MenuBarModel(app: app)
        let gate = Gate()
        model.loadWillApply = { await gate.wait() }

        let older = Task { await model.load() }
        await gate.untilEntered()
        // The older load now holds the stale (All platforms) result; change the filter and load again.
        app.storeFilter = .only(.appStore)
        model.loadWillApply = nil
        await model.load()
        let expected = value(model, "revenue")
        gate.open()
        await older.value
        #expect(value(model, "revenue") == expected)
        #expect(expected != "\u{2014}")
    }
}

private struct MetricsFailure: Error {}

private struct FailingMetrics: MetricsRepository {
    let inner: any MetricsRepository

    func overview(_: MetricQuery) async throws -> OverviewSnapshot {
        throw MetricsFailure()
    }

    func currency() async throws -> CurrencyInfo {
        try await inner.currency()
    }

    func product(_ id: AppID, _ query: MetricQuery) async throws -> ProductSnapshot {
        try await inner.product(id, query)
    }
}

struct MenuBarFigureTests {
    @Test func accessibilityValueAddsTheDirectionOfAChange() {
        func figure(_ delta: Delta?) -> MenuBarFigure {
            MenuBarFigure(id: "revenue", title: "Net revenue", value: "$1,204", target: .overview, delta: delta)
        }
        #expect(figure(Delta(current: 112.4, previous: 100)).accessibilityValue
            == "$1,204, up 12.4% vs previous period")
        #expect(figure(Delta(current: 96.9, previous: 100)).accessibilityValue
            == "$1,204, down 3.1% vs previous period")
        #expect(figure(Delta(current: 100.01, previous: 100)).accessibilityValue
            == "$1,204, no change vs previous period")
        #expect(figure(Delta(current: 5, previous: 0)).accessibilityValue == "$1,204")
        #expect(figure(nil).accessibilityValue == "$1,204")
    }
}
