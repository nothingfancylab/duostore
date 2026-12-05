import Foundation

public extension ReviewQuery {
    /// True when `review` passes the store, app, language and view filters (paging is ignored).
    func matches(_ review: Review) -> Bool {
        guard store.includes(review.store) else { return false }
        if let app, review.app != app {
            return false
        }
        guard matchesLanguage(review.language) else { return false }
        switch view {
        case .needsReply: return review.state == .needsReply
        case .lowStars: return review.stars <= 2
        case .all: return true
        }
    }
}

public extension [Review] {
    /// The matches newest first (date descending, then id ascending), then `offset` and `limit` applied.
    func matching(_ query: ReviewQuery) -> [Review] {
        let matches = filter { query.matches($0) }.sorted { lhs, rhs in
            lhs.date != rhs.date ? lhs.date > rhs.date : lhs.id.rawValue < rhs.id.rawValue
        }
        let start = Swift.min(Swift.max(query.offset, 0), matches.count)
        let end = query.limit.map { Swift.min(start + Swift.max($0, 0), matches.count) } ?? matches.count
        return Array(matches[start ..< end])
    }

    /// Reviews waiting for a reply in the store filter, for one app or (nil) all of them.
    func needsReplyCount(_ store: StoreFilter, app: AppID? = nil) -> Int {
        count { $0.state == .needsReply && store.includes($0.store) && (app == nil || $0.app == app) }
    }

    /// Counts for the query's filters; reviews without a language add no language.
    func facets(_ query: ReviewQuery) -> ReviewFacets {
        var byView: [ReviewView: Int] = Dictionary(uniqueKeysWithValues: ReviewView.allCases.map { ($0, 0) })
        var byApp: [AppID: Int] = [:]
        var languages: Set<String> = []
        var needsReply = 0
        for review in self where query.store.includes(review.store) {
            if let language = review.language {
                languages.insert(language)
            }
            if review.state == .needsReply {
                needsReply += 1
            }
            var anyApp = query
            anyApp.app = nil
            if anyApp.matches(review) {
                byApp[review.app, default: 0] += 1
            }
            for view in ReviewView.allCases {
                var perView = query
                perView.view = view
                if perView.matches(review) {
                    byView[view, default: 0] += 1
                }
            }
        }
        return ReviewFacets(
            byView: byView, byApp: byApp, languages: languages.sorted(), total: byView[query.view] ?? 0,
            needsReply: needsReply
        )
    }
}
