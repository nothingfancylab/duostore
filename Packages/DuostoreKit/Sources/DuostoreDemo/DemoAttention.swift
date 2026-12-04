import DuostoreCore
import Foundation

extension DemoWorld {
    /// "Needs your attention": release problems, reviews to answer, low-star spikes, stale sources.
    func attention(_ query: MetricQuery) -> [AttentionItem] {
        releaseItems(query.store) + replyItems(query.store) + spikeItems(query.store) + sourceItems(query.now)
    }

    private func releaseItems(_ filter: StoreFilter) -> [AttentionItem] {
        let ordered: [ReleaseStatus] = [.rejected, .waitingForReview, .inReview]
        return ordered.flatMap { status in
            apps.flatMap { app in
                app.summary.listings
                    .filter { $0.status == status && filter.includes($0.store) }
                    .map { releaseItem(app, $0) }
            }
        }
    }

    private func releaseItem(_ app: DemoApp, _ listing: StoreListing) -> AttentionItem {
        let name = app.summary.name
        let store = listing.store.displayName
        let submitted = switch app.submittedDaysAgo {
        case nil: "submitted recently"
        case 0: "submitted today"
        case 1: "submitted yesterday"
        case let .some(days): "submitted \(days) days ago"
        }
        let (title, detail, action) = switch listing.status {
        case .rejected:
            ("\(name) \(listing.version) was rejected", "\(store) · read the message from App Review", "Read")
        case .inReview:
            ("\(name) \(listing.version) is in review", "\(store) · \(submitted)", "Open")
        default:
            ("\(name) \(listing.version) is waiting for review", "\(store) · \(submitted)", "Open")
        }
        return AttentionItem(
            id: "release-\(app.summary.id.rawValue)-\(listing.store.rawValue)-\(listing.version)",
            level: listing.status.level,
            title: title,
            detail: detail,
            action: action,
            target: .product(app.summary.id)
        )
    }

    private func replyItems(_ filter: StoreFilter) -> [AttentionItem] {
        let waiting = reviews.filter { $0.state == .needsReply && filter.includes($0.store) }
        guard !waiting.isEmpty else { return [] }
        let low = waiting.count { $0.stars <= 2 }
        let title = waiting.count == 1 ? "1 review needs a reply" : "\(Format.count(Double(waiting.count))) reviews need a reply"
        let detail = switch low {
        case 0: "None of them are 1 or 2 stars"
        case 1: "1 of them is 1 or 2 stars"
        default: "\(Format.count(Double(low))) of them are 1 or 2 stars"
        }
        return [AttentionItem(id: "reviews-reply", level: .warning, title: title, detail: detail,
                              action: "Reply", target: .reviews)]
    }

    /// An app and store whose 1 and 2 star reviews in the last 7 days at least doubled against the 7 before.
    private func spikeItems(_ filter: StoreFilter) -> [AttentionItem] {
        let week = 7 * 86400.0
        return apps.flatMap { app in
            Store.allCases.filter(filter.includes).compactMap { store -> AttentionItem? in
                let low = reviews.filter { $0.app == app.summary.id && $0.store == store && $0.stars <= 2 }
                let recent = low.count { now.timeIntervalSince($0.date) < week }
                let before = low.count { (week ..< 2 * week).contains(now.timeIntervalSince($0.date)) }
                guard recent >= 2, recent >= 2 * before else { return nil }
                return AttentionItem(
                    id: "spike-\(app.summary.id.rawValue)-\(store.rawValue)",
                    level: .problem,
                    title: "1 and 2 star reviews doubled on \(app.summary.name)",
                    detail: "\(store.displayName) · \(Format.count(Double(recent))) in the last 7 days, "
                        + "\(Format.count(Double(before))) the week before",
                    action: "Look",
                    target: .reviews
                )
            }
        }
    }

    private func sourceItems(_ now: Date) -> [AttentionItem] {
        sources.filter { $0.state == .cached || $0.state == .needsAction }.map { source in
            let age = source.lastSync.map { Format.age(of: $0, now: now) } ?? "not synced yet"
            let title = source.state == .cached
                ? "\(source.kind.displayName) is showing cached data"
                : "\(source.kind.displayName) needs action"
            return AttentionItem(
                id: "source-\(source.kind.rawValue)",
                level: source.state == .cached ? .inactive : .warning,
                title: title,
                detail: "Last sync \(age)",
                action: "Fix",
                target: .sources
            )
        }
    }
}
