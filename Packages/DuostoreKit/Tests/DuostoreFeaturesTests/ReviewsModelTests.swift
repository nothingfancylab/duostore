import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Testing

@MainActor
struct ReviewsModelTests {
    // MARK: Brief Step 1

    @Test func startsOnNeedsReplyWithTwelveReviews() async {
        let (_, model) = await loadedReviewsModel(.sample)
        #expect(model.view == .needsReply)
        let list = loadedList(model)
        #expect(list.count == 12)
        #expect(list.allSatisfy { $0.state == .needsReply })
        #expect(model.counts[.needsReply] == 12)
        #expect(model.isConnected)
        #expect(model.hasLoaded)
        #expect(!model.hasMore)
    }

    @Test func lowStarsHasOnlyOneAndTwoStars() async {
        let (_, model) = await loadedReviewsModel(.sample)
        model.view = .lowStars
        await model.load()
        let list = loadedList(model)
        #expect(!list.isEmpty)
        #expect(list.allSatisfy { $0.stars <= 2 })
        #expect(model.counts[.lowStars] == list.count)
    }

    @Test func allHasForty() async {
        let (_, model) = await loadedReviewsModel(.sample)
        model.view = .all
        await model.load()
        #expect(loadedList(model).count == 40)
        #expect(model.counts[.all] == 40)
        #expect(model.total == 40)
    }

    @Test func appFilterNarrowsAndAppCountsSumToViewCount() async {
        let (_, model) = await loadedReviewsModel(.sample)
        #expect(model.appCounts.map(\.count).reduce(0, +) == 12)
        let quillbird = AppID(rawValue: "quillbird")
        #expect(model.appCounts.first { $0.app.id == quillbird }?.count == 3)

        model.appFilter = quillbird
        await model.load()
        let list = loadedList(model)
        #expect(list.count == 3)
        #expect(list.allSatisfy { $0.app == quillbird })
        #expect(model.appCounts.map(\.count).reduce(0, +) == 12)
        #expect(model.counts[.needsReply] == 3)
    }

    @Test func languageFilterNarrowsAndKeepsEveryLanguageInTheMenu() async {
        let (_, model) = await loadedReviewsModel(.sample)
        let all = model.languages
        #expect(all.contains("German"))
        model.language = "German"
        await model.load()
        let list = loadedList(model)
        #expect(!list.isEmpty)
        #expect(list.allSatisfy { $0.language == "German" })
        #expect(model.languages == all)
    }

    @Test func languageNamesUseEnglishWithFallback() {
        #expect(ReviewsModel.languageName("de") == "German")
        #expect(ReviewsModel.languageName("German") == "German")
        #expect(ReviewsModel.languageName("xx") == "xx")
    }

    @Test func languagesAreDedupedByDisplayName() {
        #expect(ReviewsModel.uniqueLanguages(["de", "German", "en", "Turkish"]) == ["en", "de", "Turkish"])
    }

    @Test func subtitleCountsWhatNeedsAReply() async {
        let (_, model) = await loadedReviewsModel(.sample)
        #expect(model.subtitle == "12 need a reply · All platforms")
        model.view = .all
        model.appFilter = AppID(rawValue: "quillbird")
        await model.load()
        #expect(model.subtitle == "12 need a reply · All platforms")
    }

    @Test func storeFilterNarrowsTheList() async {
        let (app, model) = await loadedReviewsModel(.sample)
        app.storeFilter = .only(.appStore)
        await model.load()
        let list = loadedList(model)
        #expect(!list.isEmpty)
        #expect(list.allSatisfy { $0.store == .appStore })
        #expect(model.subtitle == "5 need a reply · App Store")
        #expect(model.appCounts.allSatisfy { summary in
            summary.app.listings.contains { $0.store == .appStore }
        })
    }

    @Test func sendingAReplyLeavesElevenAndUpdatesTheBadge() async throws {
        let (app, model) = await loadedReviewsModel(.sample)
        let first = try #require(loadedList(model).first)
        let draft = model.draft(for: first)
        draft.text = "Thanks, a fix is on the way."
        model.composing = first.id
        let sent = try #require(await draft.send(), "send failed: \(draft.error ?? "")")
        await model.didSend(sent)
        #expect(loadedList(model).count == 11)
        #expect(model.counts[.needsReply] == 11)
        #expect(app.reviewsBadge == 11)
        #expect(model.subtitle == "11 need a reply · All platforms")
        #expect(model.composing == nil)
        #expect(model.draft(for: sent) !== draft)
    }

    @Test func draftIsKeptPerReviewAcrossFilterChanges() async throws {
        let (_, model) = await loadedReviewsModel(.sample)
        let first = try #require(loadedList(model).first)
        let draft = model.draft(for: first)
        draft.text = "Half written"
        model.view = .all
        await model.load()
        model.view = .needsReply
        await model.load()
        let again = model.draft(for: first)
        #expect(again === draft)
        #expect(again.text == "Half written")
    }

    @Test func draftForARepliedReviewStartsFromItsReply() async throws {
        let (_, model) = await loadedReviewsModel(.sample)
        model.view = .all
        await model.load()
        let replied = try #require(loadedList(model).first { $0.reply != nil })
        #expect(model.draft(for: replied).text == replied.reply?.text)
    }

    @Test func untouchedDraftFollowsAChangedReply() async throws {
        let (_, model) = await loadedReviewsModel(.sample)
        model.view = .all
        await model.load()
        let replied = try #require(loadedList(model).first { $0.reply != nil })
        let untouched = model.draft(for: replied)
        var changed = replied
        changed.reply = ReviewReply(text: "A newer reply.", date: reviewsFixedNow, viaMCP: true)
        let fresh = model.draft(for: changed)
        #expect(fresh.text == "A newer reply.")
        #expect(fresh !== untouched)

        // A draft the user edited is kept.
        fresh.text = "My own words"
        changed.reply = ReviewReply(text: "Yet another reply.", date: reviewsFixedNow, viaMCP: true)
        #expect(model.draft(for: changed).text == "My own words")
    }

    @Test func savedRepliesAreLoaded() async {
        let (_, model) = await loadedReviewsModel(.sample)
        #expect(!model.savedReplies.isEmpty)
    }

    @Test func emptyScenarioIsLoadedAndEmpty() async {
        let (_, model) = await loadedReviewsModel(.empty)
        #expect(loadedList(model).isEmpty)
        #expect(!model.isConnected)
        #expect(model.hasLoaded)
    }

    // MARK: Empty text

    @Test func emptyMessageDependsOnTheView() async {
        let (_, model) = await loadedReviewsModel(.sample)
        #expect(model.emptyMessage == "Nothing here. Every review in this view has a reply.")
        model.view = .lowStars
        #expect(model.emptyMessage == "No reviews match these filters.")
        let (_, syncing) = await loadedReviewsModel(.firstSync)
        #expect(syncing.emptyMessage == "Reviews appear here when the first sync finishes.")
    }

    // MARK: Failures

    @Test func failedLoadIsSurfacedAndRetryRecovers() async {
        let (app, model) = await loadedReviewsModel(.sample)
        let (reviews, _) = counting(app)
        reviews.setFailing(true)
        let failuresBefore = model.failureCount
        await model.load()
        #expect(model.reviews == .failed(ReviewsModel.failureMessage))
        #expect(model.failureCount == failuresBefore + 1)
        await model.load()
        #expect(model.failureCount == failuresBefore + 2)
        reviews.setFailing(false)
        await model.load()
        #expect(loadedList(model).count == 12)
    }

    @Test func failedFacetsClearTheCounts() async {
        let (app, model) = await loadedReviewsModel(.sample)
        let repos = app.repositories
        app.repositories = Repositories(
            apps: repos.apps, metrics: repos.metrics, reviews: FacetsFailing(inner: repos.reviews),
            sources: repos.sources, mcp: repos.mcp
        )
        await model.load()
        #expect(model.reviews == .failed(ReviewsModel.failureMessage))
        #expect(model.counts.isEmpty)
        #expect(model.appCounts.isEmpty)
        #expect(model.subtitle == "")
    }

    // MARK: Load guard

    @Test func staleLoadIsNotApplied() async {
        let (_, model) = await loadedReviewsModel(.sample)
        let gate = Gate()
        model.loadWillApply = {
            model.loadWillApply = nil
            await gate.wait()
        }
        let old = Task { await model.load() }
        await gate.untilEntered()
        model.view = .all
        let fresh = Task { await model.load() }
        await fresh.value
        gate.open()
        await old.value
        #expect(loadedList(model).count == 40)
    }

    @Test func cancelledLoadKeepsPreviousState() async {
        let (app, model) = await loadedReviewsModel(.sample)
        let before = model.reviews
        model.view = .all
        let gate = Gate()
        _ = counting(app, gate: gate)
        let task = Task { await model.load() }
        await gate.untilEntered()
        task.cancel()
        gate.open()
        await task.value
        #expect(model.reviews == before)
    }

    @Test func loadIfNeededSkipsARepeatedKey() async {
        let (app, model) = await loadedReviewsModel(.sample)
        #expect(!model.needsLoad)
        model.view = .all
        #expect(model.needsLoad)
        await model.loadIfNeeded()
        #expect(!model.needsLoad)
        await app.reload()
        #expect(model.needsLoad)
    }
}
