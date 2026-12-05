import DuostoreCore
import Foundation
import Testing

struct ReviewMatchingTests {
    private static let start = Date(timeIntervalSince1970: 1_796_119_200) // 2026-12-01T10:00:00Z

    private static func review(
        _ id: String,
        app: String = "a",
        store: Store = .appStore,
        language: String? = "English",
        stars: Int = 5,
        day: Double = 0,
        state: ReviewState = .needsReply
    ) -> Review {
        Review(
            id: ReviewID(rawValue: id), app: AppID(rawValue: app), store: store, version: nil, country: "Germany",
            language: language, stars: stars, author: "Reader", date: start.addingTimeInterval(day * 86400),
            title: nil, body: "Text", translation: nil, reply: nil, state: state
        )
    }

    private let reviews = [
        review("r1", day: 1),
        review("r3", app: "b", store: .googlePlay, language: "German", stars: 1, day: 3, state: .replied),
        review("r2b", language: nil, stars: 2, day: 2),
        review("r2a", app: "b", store: .googlePlay, language: "de", day: 2)
    ]

    @Test func matchesAreNewestFirstWithTiesById() {
        let all = reviews.matching(ReviewQuery(store: .all, view: .all))
        #expect(all.map(\.id.rawValue) == ["r3", "r2a", "r2b", "r1"])
    }

    @Test func pagesConcatenateToTheFullList() {
        let full = reviews.matching(ReviewQuery(store: .all, view: .all))
        let first = reviews.matching(ReviewQuery(store: .all, view: .all, limit: 3, offset: 0))
        let second = reviews.matching(ReviewQuery(store: .all, view: .all, limit: 3, offset: 3))
        #expect(first.count == 3)
        #expect(first + second == full)
        #expect(reviews.matching(ReviewQuery(store: .all, view: .all, limit: 3, offset: 99)).isEmpty)
        #expect(reviews.matching(ReviewQuery(store: .all, view: .all, limit: -1, offset: -5)).isEmpty)
    }

    @Test func filtersByStoreAppAndView() {
        let play = reviews.matching(ReviewQuery(store: .only(.googlePlay), view: .all))
        #expect(play.map(\.id.rawValue) == ["r3", "r2a"])
        let appA = reviews.matching(ReviewQuery(store: .all, view: .all, app: AppID(rawValue: "a")))
        #expect(appA.map(\.id.rawValue) == ["r2b", "r1"])
        #expect(reviews.matching(ReviewQuery(store: .all, view: .lowStars)).map(\.id.rawValue) == ["r3", "r2b"])
        #expect(reviews.matching(ReviewQuery(store: .all, view: .needsReply)).map(\.id.rawValue) == [
            "r2a",
            "r2b",
            "r1"
        ])
    }

    @Test func aReviewWithoutLanguageMatchesOnlyAQueryWithoutOne() {
        let none = ReviewQuery(store: .all, view: .all)
        let german = ReviewQuery(store: .all, view: .all, language: "German")
        #expect(none.matchesLanguage(nil))
        #expect(!german.matchesLanguage(nil))
        #expect(reviews.matching(none).contains { $0.language == nil })
        #expect(reviews.matching(german).map(\.id.rawValue) == ["r3", "r2a"])
    }

    @Test func facetsCountEachViewAndAppAndSkipMissingLanguages() {
        let facets = reviews.facets(ReviewQuery(store: .all, view: .needsReply, app: AppID(rawValue: "a")))
        #expect(facets.languages == ["English", "German", "de"])
        #expect(facets.byView == [.needsReply: 2, .lowStars: 1, .all: 2])
        #expect(facets.byApp == [AppID(rawValue: "a"): 2, AppID(rawValue: "b"): 1])
        #expect(facets.total == 2)
        #expect(facets.needsReply == 3)
        let appStore = reviews.facets(ReviewQuery(store: .only(.appStore), view: .all))
        #expect(appStore.languages == ["English"])
        #expect(appStore.needsReply == 2)
    }

    @Test func needsReplyCountPerStoreAndApp() {
        #expect(reviews.needsReplyCount(.all) == 3)
        #expect(reviews.needsReplyCount(.only(.googlePlay)) == 1)
        #expect(reviews.needsReplyCount(.all, app: AppID(rawValue: "b")) == 1)
        #expect(reviews.needsReplyCount(.only(.appStore), app: AppID(rawValue: "b")) == 0)
        #expect([Review]().needsReplyCount(.all) == 0)
    }
}
