import DuostoreCore
@testable import DuostoreDemo
import Foundation
import Testing

private let fixedNow = Date(timeIntervalSince1970: 1_796_119_200) // 2026-12-01T10:00:00Z
private let inventedNames = [
    "Plumeroot", "Nimblefig", "Kiln Timer", "Oddfern", "Mapwren", "Quillbird", "Marrow Fit"
]

private func repos(_ scenario: DemoScenario) -> Repositories {
    Demo.repositories(scenario, now: fixedNow)
}

private func query(_ store: StoreFilter = .all, range: DateRangePreset = .last30Days) -> MetricQuery {
    MetricQuery(store: store, range: range, now: fixedNow)
}

private func firstReview(_ repositories: Repositories, store: Store) async throws -> Review {
    let list = try await repositories.reviews.reviews(
        ReviewQuery(store: .only(store), view: .needsReply, app: nil, language: nil)
    )
    return try #require(list.first)
}

struct DemoDeterminismTests {
    @Test func sameInputsGiveEqualOverview() async throws {
        let first = try await repos(.sample).metrics.overview(query())
        let second = try await repos(.sample).metrics.overview(query())
        #expect(first == second)
    }

    @Test func sameInputsGiveEqualProduct() async throws {
        let id = AppID(rawValue: "plumeroot")
        let first = try await repos(.sample).metrics.product(id, query())
        let second = try await repos(.sample).metrics.product(id, query())
        #expect(first == second)
    }

    @Test func sameInputsGiveEqualWorld() {
        #expect(DemoWorld.make(.stress, now: fixedNow, seed: 7) == DemoWorld.make(.stress, now: fixedNow, seed: 7))
    }
}

struct SampleScenarioTests {
    @Test func hasSevenAppsFivePinnedInOrder() async throws {
        let apps = try await repos(.sample).apps.apps()
        #expect(apps.map(\.name) == inventedNames)
        #expect(apps.count(where: \.isPinned) == 5)
        #expect(apps.prefix(5).allSatisfy { $0.isPinned })
        #expect(apps.map(\.tint) == AppTint.allCases)
    }

    @Test func listingStatuses() async throws {
        let apps = try await repos(.sample).apps.apps()
        let plume = try #require(apps.first { $0.name == "Plumeroot" })
        #expect(plume.listings.contains { $0.store == .appStore && $0.status == .waitingForReview })
        let fig = try #require(apps.first { $0.name == "Nimblefig" })
        #expect(fig.listings.contains { $0.store == .appStore && $0.status == .rejected })
        let wren = try #require(apps.first { $0.name == "Mapwren" })
        #expect(wren.listings.allSatisfy { $0.store == .googlePlay })
    }

    @Test func needsReplyCountsSplitAcrossStores() async throws {
        let reviews = try await repos(.sample).reviews
        #expect(try await reviews.needsReplyCount(.all) == 12)
        let appStore = try await reviews.needsReplyCount(.only(.appStore))
        let play = try await reviews.needsReplyCount(.only(.googlePlay))
        #expect(appStore + play == 12)
        #expect(appStore > 0 && play > 0)
    }

    @Test func fortyReviewsInFourLanguages() async throws {
        let all = try await repos(.sample).reviews.reviews(
            ReviewQuery(store: .all, view: .all, app: nil, language: nil)
        )
        #expect(all.count == 40)
        #expect(Set(all.map(\.language)) == ["English", "Turkish", "German", "Japanese"])
        #expect(all.contains { $0.translation != nil })
        #expect(all.allSatisfy { $0.language != "English" || $0.translation == nil })
        let lowStars = try await repos(.sample).reviews.reviews(
            ReviewQuery(store: .all, view: .lowStars, app: nil, language: nil)
        )
        #expect(!lowStars.isEmpty && lowStars.allSatisfy { $0.stars <= 2 })
    }

    @Test func googlePlayFilterNarrowsPulse() async throws {
        let overview = try await repos(.sample).metrics.overview(query(.only(.googlePlay)))
        #expect(overview.pulse.contains { $0.app.name == "Mapwren" })
        #expect(overview.pulse.allSatisfy { row in row.app.listings.contains { $0.store == .googlePlay } })
        let rating = try #require(overview.kpis.first { $0.title == "Average rating" })
        #expect(rating.sub == "Mean of the \(overview.pulse.count) apps shown")
        let appStore = try await repos(.sample).metrics.overview(query(.only(.appStore)))
        #expect(!appStore.pulse.contains { $0.app.name == "Mapwren" })
        #expect(appStore.pulse.count == 6)
    }

    @Test func kpisHaveDesignTitlesAndSubLines() async throws {
        let overview = try await repos(.sample).metrics.overview(query())
        #expect(overview.kpis.map(\.title) == ["Net revenue", "Active subscribers", "Downloads", "Average rating"])
        #expect(overview.kpis[0].sub == "After store fees · Ad spend Not connected · Profit Not connected")
        #expect(overview.kpis[1].sub.hasPrefix("Trial to paid "))
        #expect(overview.kpis[1].sub.hasSuffix("%"))
        #expect(overview.kpis[2].sub == "First-time installs")
        #expect(overview.kpis[3].sub == "Mean of the 7 apps shown")
        #expect(overview.firstSync == nil)
        #expect(overview.pulse.count == 7)
    }

    @Test func noTrafficRowHasAdSpendValue() async throws {
        let metrics = try await repos(.sample).metrics
        for name in inventedNames {
            let id = AppID(rawValue: name.lowercased().replacingOccurrences(of: " ", with: "-"))
            let product = try await metrics.product(id, query())
            for row in product.traffic {
                if case .value = row.adSpend {
                    Issue.record("\(name) \(row.source) has an ad spend value")
                }
            }
        }
    }

    @Test func productShapes() async throws {
        let product = try await repos(.sample).metrics.product(AppID(rawValue: "plumeroot"), query())
        #expect(product.funnel.map(\.title) == ["Store page views", "Downloads", "Trial starts", "Paid"])
        #expect(product.funnel[0].ofPrevious == nil)
        #expect(product.funnel.dropFirst().allSatisfy { ($0.ofPrevious ?? -1) >= 0 && ($0.ofPrevious ?? 2) <= 1 })
        #expect(Set(product.provenance.keys) == ["funnel", "health", "traffic", "countries", "productReviews"])
        let crash = product.health.rows.filter { $0.title.hasPrefix("Crash") }
        #expect(crash.count == 2)
        #expect(crash.allSatisfy { $0.current == .notConnected(.crashlytics) })
        let ads = product.traffic.filter { $0.source == "Apple Search Ads" || $0.source == "Google Ads" }
        #expect(ads.count == 2)
        #expect(ads.allSatisfy { $0.roas != nil })
        let organic = product.traffic.filter { $0.source.hasSuffix("search") }
        #expect(organic.count == 2 && organic.allSatisfy { $0.roas == nil })
    }

    @Test func playOnlyProductHasNoAppStoreRows() async throws {
        let product = try await repos(.sample).metrics.product(AppID(rawValue: "mapwren"), query())
        #expect(!product.traffic.isEmpty)
        #expect(product.traffic.allSatisfy { !$0.source.contains("App Store") && !$0.source.contains("Apple") })
        let excluded = try await repos(.sample).metrics.product(
            AppID(rawValue: "mapwren"), query(.only(.appStore))
        )
        #expect(excluded.funnel.dropFirst().allSatisfy { $0.ofPrevious == nil })
    }

    @Test func unknownProductThrows() async {
        await #expect(throws: RepositoryError.unknownApp(AppID(rawValue: "nope"))) {
            try await repos(.sample).metrics.product(AppID(rawValue: "nope"), query())
        }
    }

    @Test func sourcesAndSummary() async throws {
        let sources = try await repos(.sample).sources
        let list = try await sources.sources()
        #expect(list.map(\.kind) == SourceKind.allCases)
        #expect(list.first { $0.kind == .adMob }?.state == .cached)
        for kind in [SourceKind.appleSearchAds, .googleAds, .crashlytics] {
            #expect(list.first { $0.kind == kind }?.state == .notConnected)
        }
        let summary = try await sources.summary(now: fixedNow)
        #expect(summary.anyConnected && summary.anyCached)
        #expect(summary.oldestSync != nil)
    }

    @Test func mcpDefaults() async throws {
        let mcp = try await repos(.sample).mcp
        #expect(try await mcp.isServerOn() == false)
        let tools = try await mcp.tools()
        #expect(tools.map(\.name) == [
            "list_apps", "get_overview", "get_app_metrics", "list_reviews", "list_saved_replies", "reply_to_review"
        ])
        #expect(tools.prefix(5).allSatisfy { $0.isOn && !$0.writes })
        #expect(tools.last?.isOn == false && tools.last?.writes == true)
        #expect(try await mcp.address() == "http://127.0.0.1:8765/mcp")
        try await mcp.setTool("reply_to_review", on: true)
        #expect(try await mcp.tools().last?.isOn == true)
        try await mcp.setServerOn(true)
        #expect(try await mcp.isServerOn())
    }

    @Test func setPinnedMutates() async throws {
        let apps = try await repos(.sample).apps
        try await apps.setPinned([AppID(rawValue: "quillbird")])
        let pinned = try await apps.apps().filter(\.isPinned).map(\.name)
        #expect(pinned == ["Quillbird"])
    }

    @Test func refreshMovesLastSyncToClock() async throws {
        let later = fixedNow.addingTimeInterval(3600)
        let sources = Demo.repositories(.sample, now: fixedNow, clock: { later }).sources
        try await sources.refresh()
        let list = try await sources.sources()
        #expect(list.filter { $0.state != .notConnected }.allSatisfy { $0.lastSync == later })
    }
}

struct ReplyTests {
    @Test func whitespaceReplyThrowsEmpty() async throws {
        let repositories = repos(.sample)
        let review = try await firstReview(repositories, store: .googlePlay)
        await #expect(throws: ReplyError.empty) {
            try await repositories.reviews.sendReply("  ", to: review.id)
        }
    }

    @Test func playLimitIs350() async throws {
        let repositories = repos(.sample)
        let review = try await firstReview(repositories, store: .googlePlay)
        await #expect(throws: ReplyError.tooLong(limit: 350)) {
            try await repositories.reviews.sendReply(String(repeating: "a", count: 351), to: review.id)
        }
        let updated = try await repositories.reviews.sendReply(String(repeating: "a", count: 350), to: review.id)
        #expect(updated.state == .replied)
        #expect(updated.reply?.text.count == 350)
        #expect(try await repositories.reviews.needsReplyCount(.all) == 11)
    }

    @Test func appStoreAcceptsLongReplyAndTrims() async throws {
        let repositories = repos(.sample)
        let review = try await firstReview(repositories, store: .appStore)
        let text = String(repeating: "b", count: 351)
        let updated = try await repositories.reviews.sendReply("  \(text)\n", to: review.id)
        #expect(updated.state == .replied)
        #expect(updated.reply?.text == text)
        #expect(try await repositories.reviews.needsReplyCount(.all) == 11)
        let overview = try await repositories.metrics.overview(query())
        #expect(overview.pulse.map(\.toReply).reduce(0, +) == 11)
    }

    @Test func unknownReviewThrows() async {
        await #expect(throws: ReplyError.unknownReview) {
            try await repos(.sample).reviews.sendReply("Thanks", to: ReviewID(rawValue: "missing"))
        }
    }
}

struct OtherScenarioTests {
    @Test func emptyScenario() async throws {
        let repositories = repos(.empty)
        #expect(try await repositories.apps.apps().isEmpty)
        let overview = try await repositories.metrics.overview(query())
        #expect(overview.kpis.count == 4)
        for kpi in overview.kpis {
            guard case .notConnected = kpi.value else {
                Issue.record("\(kpi.title) is not .notConnected")
                continue
            }
        }
        #expect(try await repositories.sources.summary(now: fixedNow).anyConnected == false)
        #expect(try await repositories.mcp.isServerOn() == false)
        let replyTool = try await repositories.mcp.tools().first { $0.name == "reply_to_review" }
        #expect(replyTool?.isOn == false)
        #expect(try await repositories.reviews.needsReplyCount(.all) == 0)
    }

    @Test func firstSyncScenario() async throws {
        let repositories = repos(.firstSync)
        #expect(try await repositories.apps.apps().map(\.name) == inventedNames)
        let overview = try await repositories.metrics.overview(query())
        #expect(overview.firstSync?.percent == 48)
        let subscribers = try #require(overview.kpis.first { $0.title == "Active subscribers" })
        guard case .value = subscribers.value else {
            Issue.record("Active subscribers is not a value")
            return
        }
        let revenue = try #require(overview.kpis.first { $0.title == "Net revenue" })
        #expect(revenue.value == .waiting("Waiting for store sales reports"))
        let tooltip = try await repositories.sources.summary(now: fixedNow).tooltip
        #expect(tooltip.contains("App Store Connect: First sync in progress · 60%"))
        #expect(!tooltip.contains("not synced yet"))
        #expect(try await repositories.mcp.isServerOn() == false)
    }

    @Test func stressScenario() async throws {
        let repositories = repos(.stress)
        let apps = try await repositories.apps.apps()
        #expect(apps.count == 30)
        #expect(Array(apps.prefix(7).map(\.name)) == inventedNames)
        let long = try #require(apps.last)
        #expect(long.name.count == 80)
        #expect(long.isPinned)
        let all = try await repositories.reviews.reviews(ReviewQuery(store: .all, view: .all, app: nil, language: nil))
        #expect(all.contains { $0.body.count == 4000 && $0.state == .needsReply })
        #expect(all.contains { $0.language == "Arabic" })
        let overview = try await repositories.metrics.overview(query())
        let row = try #require(overview.pulse.first { $0.app.id == long.id })
        guard case let .value(money) = row.netRevenue else {
            Issue.record("No revenue value")
            return
        }
        #expect(Format.money(money) == "$1,234,567,890")
        #expect(try await repositories.mcp.isServerOn() == false)
    }
}

struct StoreFilterArithmeticTests {
    private func revenue(_ overview: OverviewSnapshot, _ name: String) -> Decimal {
        guard case let .value(money)? = overview.pulse.first(where: { $0.app.name == name })?.netRevenue else {
            return 0
        }
        return money.amount
    }

    @Test func allEqualsAppStorePlusGooglePlay() async throws {
        let metrics = repos(.sample).metrics
        let all = try await metrics.overview(query(.all))
        let appStore = try await metrics.overview(query(.only(.appStore)))
        let play = try await metrics.overview(query(.only(.googlePlay)))
        for name in inventedNames {
            #expect(revenue(all, name) == revenue(appStore, name) + revenue(play, name))
        }
        #expect(appStore.attention.allSatisfy { !$0.detail.hasPrefix("Google Play") })
        #expect(play.attention.allSatisfy { !$0.detail.hasPrefix("App Store") })
        #expect(play.waitingReviews.allSatisfy { $0.store == .googlePlay })
    }

    @Test func rangesHaveMatchingSparkLengths() async throws {
        let metrics = repos(.sample).metrics
        #expect(try await metrics.overview(query(range: .last7Days)).kpis[0].spark.count == 7)
        #expect(try await metrics.overview(query(range: .last30Days)).kpis[0].spark.count == 30)
        // fixedNow is December 1.
        #expect(try await metrics.overview(query(range: .thisMonth)).kpis[0].spark.count == 1)
    }
}
