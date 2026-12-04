import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Testing

@MainActor
struct ReviewsModelPagingTests {
    // MARK: Call counts

    @Test func aViewChangeMakesOneFacetsAndOnePageCall() async {
        let (app, model) = await loadedReviewsModel(.sample)
        let (reviews, apps) = counting(app)
        model.view = .all
        await model.loadIfNeeded()
        #expect(reviews.counts == .init(pages: 1, facets: 1, saved: 0))
        #expect(apps.count == 0)
    }

    @Test func aDataRevisionRefetchesAppsAndSavedReplies() async {
        let (app, model) = await loadedReviewsModel(.sample)
        let (reviews, apps) = counting(app)
        await app.reload()
        reviews.reset()
        let appsBefore = apps.count
        await model.loadIfNeeded()
        #expect(reviews.counts == .init(pages: 1, facets: 1, saved: 1))
        #expect(apps.count == appsBefore + 1)
    }

    @Test func aSendLoadsOnePage() async throws {
        let (app, model) = await loadedReviewsModel(.sample)
        let (reviews, _) = counting(app)
        let first = try #require(loadedList(model).first)
        let draft = model.draft(for: first)
        draft.text = "Thanks."
        let sent = try #require(await draft.send())
        reviews.reset()
        await model.didSend(sent)
        #expect(reviews.counts.pages == 1)
        #expect(reviews.counts.facets == 1)
        // The screen's reload on the new data revision is a no-op.
        #expect(!model.needsLoad)
        await model.loadIfNeeded()
        #expect(reviews.counts.pages == 1)
    }

    @Test func sendUpdatesTheSubtitleBeforeReloading() async throws {
        let (app, model) = await loadedReviewsModel(.sample)
        let gate = Gate()
        let first = try #require(loadedList(model).first)
        let draft = model.draft(for: first)
        draft.text = "Thanks."
        let sent = try #require(await draft.send())
        _ = counting(app, gate: gate)
        let task = Task { await model.didSend(sent) }
        await gate.untilEntered()
        #expect(model.subtitle == "11 need a reply · All platforms")
        #expect(!loadedList(model).contains { $0.id == sent.id })
        gate.open()
        await task.value
        #expect(model.subtitle == "11 need a reply · All platforms")
    }

    // MARK: Paging

    @Test func stressPagesFiftyAtATime() async {
        let (_, model) = await loadedReviewsModel(.stress)
        model.view = .all
        await model.load()
        #expect(loadedList(model).count == ReviewsModel.pageSize)
        #expect(model.hasMore)
        #expect(model.total >= 1000)
        #expect(model.counts[.all] == model.total)
        await model.loadMore()
        let list = loadedList(model)
        #expect(list.count == 100)
        #expect(Set(list.map(\.id)).count == 100)
        #expect(model.visibleAppCounts.count <= ReviewsModel.maxVisibleApps)
        #expect(model.appCounts.map(\.count).reduce(0, +) == model.total)
    }

    @Test func loadMoreToTheEndStops() async {
        let (_, model) = await loadedReviewsModel(.stress)
        model.view = .all
        await model.load()
        var rounds = 0
        while model.hasMore, rounds < 100 {
            await model.loadMore()
            rounds += 1
        }
        #expect(loadedList(model).count == model.total)
        #expect(!model.hasMore)
        await model.loadMore()
        #expect(loadedList(model).count == model.total)
    }

    @Test func filterChangeResetsToPageOne() async {
        let (_, model) = await loadedReviewsModel(.stress)
        model.view = .all
        await model.load()
        await model.loadMore()
        model.view = .needsReply
        await model.load()
        #expect(loadedList(model).count == ReviewsModel.pageSize)
    }

    @Test func loadMoreIsDroppedWhenAFilterChangesMidway() async {
        let (app, model) = await loadedReviewsModel(.stress)
        model.view = .all
        await model.load()
        let gate = Gate()
        _ = counting(app, gate: gate)
        let more = Task { await model.loadMore() }
        await gate.untilEntered()
        #expect(model.isLoadingMore)
        // A concurrent call is ignored while one is running.
        await model.loadMore()
        model.view = .needsReply
        gate.open()
        await more.value
        await model.load()
        #expect(loadedList(model).count == ReviewsModel.pageSize)
        #expect(loadedList(model).allSatisfy { $0.state == .needsReply })
        #expect(!model.isLoadingMore)
    }

    @Test func cancelledLoadMoreAppendsNothing() async {
        let (app, model) = await loadedReviewsModel(.stress)
        model.view = .all
        await model.load()
        let gate = Gate()
        _ = counting(app, gate: gate)
        let more = Task { await model.loadMore() }
        await gate.untilEntered()
        more.cancel()
        gate.open()
        await more.value
        #expect(loadedList(model).count == ReviewsModel.pageSize)
        #expect(!model.isLoadingMore)
    }

    @Test func aReloadAfterASendKeepsTheLoadedPages() async throws {
        let (_, model) = await loadedReviewsModel(.stress)
        model.view = .all
        await model.load()
        await model.loadMore()
        let target = try #require(loadedList(model).last)
        let draft = model.draft(for: target)
        draft.text = "Thanks."
        let sent = try #require(await draft.send())
        await model.didSend(sent)
        #expect(loadedList(model).count == 100)
    }

    // MARK: App chips

    @Test func appChipsAreCappedAndOrdered() {
        let apps = (0 ..< 30).map { index in
            AppSummary(
                id: AppID(rawValue: "app-\(index)"), name: "App \(index)", tint: .lime,
                listings: [StoreListing(store: .appStore, version: "1.0", status: .live)], isPinned: index >= 28
            )
        }
        // App i has i reviews, so app-0 has none.
        let counts = apps.enumerated().map { AppCount(app: $1, count: $0) }
        let (visible, overflow) = ReviewsModel.splitAppCounts(counts, selected: nil)
        #expect(visible.count == 6)
        // Pinned first (28, 29), then by count descending.
        #expect(visible.map(\.app.id.rawValue) == ["app-28", "app-29", "app-27", "app-26", "app-25", "app-24"])
        #expect(overflow.count == 23)
        #expect(overflow.first?.app.id.rawValue == "app-23")
        #expect(!overflow.contains { $0.count == 0 })

        let selected = AppID(rawValue: "app-3")
        let (withSelected, rest) = ReviewsModel.splitAppCounts(counts, selected: selected)
        #expect(withSelected.count == 6)
        #expect(withSelected.contains { $0.app.id == selected })
        #expect(!rest.contains { $0.app.id == selected })

        let (zeroSelected, _) = ReviewsModel.splitAppCounts(counts, selected: AppID(rawValue: "app-0"))
        #expect(zeroSelected.contains { $0.app.id.rawValue == "app-0" })
    }

    @Test func modelExposesVisibleAndOverflowChips() async {
        let (_, model) = await loadedReviewsModel(.stress)
        model.view = .all
        await model.load()
        #expect(model.visibleAppCounts.count == ReviewsModel.maxVisibleApps)
        #expect(!model.overflowAppCounts.isEmpty)
        let shown = Set(model.visibleAppCounts.map(\.id)).union(model.overflowAppCounts.map(\.id))
        #expect(shown == Set(model.appCounts.filter { $0.count > 0 }.map(\.id)))
    }

    // MARK: Stale filters

    @Test func appFilterOffTheStoresIsCleared() async {
        let (app, model) = await loadedReviewsModel(.sample)
        // Mapwren is only on Google Play.
        model.appFilter = AppID(rawValue: "mapwren")
        await model.load()
        app.storeFilter = .only(.appStore)
        await model.load()
        #expect(model.appFilter == nil)
        // Clearing the filter changed the key; the screen's next task loads it.
        #expect(model.needsLoad)
        await model.loadIfNeeded()
        #expect(loadedList(model).count == 5)
        #expect(!model.needsLoad)
    }

    @Test func languageOffTheStoresIsCleared() async {
        let (_, model) = await loadedReviewsModel(.sample)
        model.language = "Klingon"
        await model.load()
        #expect(model.language == nil)
        await model.loadIfNeeded()
        #expect(loadedList(model).count == 12)
    }

    // MARK: Long text

    @Test func expandedTogglesPerReview() async throws {
        let (_, model) = await loadedReviewsModel(.sample)
        let first = try #require(loadedList(model).first)
        model.toggleExpanded(first.id)
        #expect(model.expanded.contains(first.id))
        model.toggleExpanded(first.id)
        #expect(!model.expanded.contains(first.id))
    }
}
