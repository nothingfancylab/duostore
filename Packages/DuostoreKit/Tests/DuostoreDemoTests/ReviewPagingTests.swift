import DuostoreCore
@testable import DuostoreDemo
import Foundation
import Testing

private let fixedNow = Date(timeIntervalSince1970: 1_796_119_200) // 2026-12-01T10:00:00Z

private func reviewsRepository(_ scenario: DemoScenario) -> any ReviewsRepository {
    Demo.repositories(scenario, now: fixedNow).reviews
}

/// The facets a repository should return, computed from full fetches.
private func expectedFacets(_ query: ReviewQuery, _ repo: any ReviewsRepository) async throws -> ReviewFacets {
    var byView: [ReviewView: Int] = [:]
    for view in ReviewView.allCases {
        byView[view] = try await repo.reviews(
            ReviewQuery(store: query.store, view: view, app: query.app, language: query.language)
        ).count
    }
    var byApp: [AppID: Int] = [:]
    for review in try await repo.reviews(ReviewQuery(store: query.store, view: query.view, language: query.language)) {
        byApp[review.app, default: 0] += 1
    }
    let languages = try await Set(repo.reviews(ReviewQuery(store: query.store, view: .all)).compactMap(\.language))
        .sorted()
    let needsReply = try await repo.needsReplyCount(query.store)
    return ReviewFacets(
        byView: byView, byApp: byApp, languages: languages, total: byView[query.view] ?? 0, needsReply: needsReply
    )
}

struct ReviewPagingTests {
    @Test func pagesConcatenateToTheFullListNewestFirst() async throws {
        let repo = reviewsRepository(.stress)
        let full = try await repo.reviews(ReviewQuery(store: .all, view: .all))
        var paged: [Review] = []
        var offset = 0
        var pages = 0
        // At most one page more than the list needs, so a paging bug fails instead of looping.
        let maxPages = full.count / 50 + 3
        while pages < maxPages {
            let page = try await repo.reviews(ReviewQuery(store: .all, view: .all, limit: 50, offset: offset))
            pages += 1
            if page.isEmpty {
                break
            }
            #expect(page.count <= 50)
            paged += page
            offset += page.count
        }
        #expect(pages < maxPages)
        #expect(paged.map(\.id) == full.map(\.id))
        let dates = full.map(\.date)
        #expect(dates == dates.sorted(by: >))
    }

    @Test func pagingIsStable() async throws {
        let repo = reviewsRepository(.stress)
        let query = ReviewQuery(store: .only(.googlePlay), view: .all, limit: 50, offset: 100)
        let first = try await repo.reviews(query)
        let second = try await repo.reviews(query)
        #expect(first.map(\.id) == second.map(\.id))
        #expect(first.count == 50)
    }

    @Test func offsetPastTheEndGivesAnEmptyPage() async throws {
        let repo = reviewsRepository(.sample)
        #expect(try await repo.reviews(ReviewQuery(store: .all, view: .all, limit: 50, offset: 40)).isEmpty)
        #expect(try await repo.reviews(ReviewQuery(store: .all, view: .all, limit: 50, offset: 5000)).isEmpty)
        #expect(try await repo.reviews(ReviewQuery(store: .all, view: .all, limit: 50, offset: 30)).count == 10)
    }

    @Test(arguments: [
        ReviewQuery(store: .all, view: .needsReply),
        ReviewQuery(store: .only(.appStore), view: .lowStars),
        ReviewQuery(store: .all, view: .all, app: AppID(rawValue: "quillbird")),
        ReviewQuery(store: .only(.googlePlay), view: .all, language: "German"),
        ReviewQuery(store: .all, view: .needsReply, app: AppID(rawValue: "kiln-timer"), language: "Turkish")
    ])
    func facetsMatchFullFetches(query: ReviewQuery) async throws {
        for scenario in [DemoScenario.sample, .stress] {
            let repo = reviewsRepository(scenario)
            let facets = try await repo.reviewFacets(query)
            #expect(try await facets == expectedFacets(query, repo))
        }
    }

    @Test func facetsIgnorePaging() async throws {
        let repo = reviewsRepository(.sample)
        let paged = try await repo.reviewFacets(ReviewQuery(store: .all, view: .all, limit: 5, offset: 10))
        #expect(paged.total == 40)
        #expect(paged.byView[.needsReply] == 12)
        #expect(paged.needsReply == 12)
    }

    @Test func emptyScenarioHasEmptyFacets() async throws {
        let facets = try await reviewsRepository(.empty).reviewFacets(ReviewQuery(store: .all, view: .all))
        #expect(facets.total == 0)
        #expect(facets.byApp.isEmpty)
        #expect(facets.languages.isEmpty)
    }

    @Test func stressHasAThousandReviewsAndThirtyApps() async throws {
        let repos = Demo.repositories(.stress, now: fixedNow)
        #expect(try await repos.apps.apps().count >= 30)
        let all = try await repos.reviews.reviews(ReviewQuery(store: .all, view: .all))
        #expect(all.count >= 1000)
        #expect(Set(all.map(\.id)).count == all.count)
        #expect(Set(all.map(\.app)).count >= 30)
    }

    @Test func sampleCountsAreUnchanged() async throws {
        let repo = reviewsRepository(.sample)
        #expect(try await repo.reviews(ReviewQuery(store: .all, view: .all)).count == 40)
        #expect(try await repo.needsReplyCount(.all) == 12)
    }
}
