import DuostoreCore
import Foundation

/// Shared helpers for turning the world's series into snapshot values.
extension DemoWorld {
    static let waitingNote = "Waiting for store sales reports"

    func money(cents: Int) -> Money {
        Money(amount: Decimal(cents) / 100, currencyCode: "USD")
    }

    /// "App Store and Google Play", "App Store" or "Google Play".
    func storesText(_ filter: StoreFilter) -> String {
        switch filter {
        case .all: "App Store and Google Play"
        case let .only(store): store.displayName
        }
    }

    func storeKinds(_ filter: StoreFilter) -> [SourceKind] {
        Store.allCases.filter { filter.includes($0) }.map { $0 == .appStore ? .appStoreConnect : .googlePlay }
    }

    /// Age of the oldest last sync among `kinds`, e.g. "2 min ago".
    func lastSyncText(_ kinds: [SourceKind], now: Date) -> String {
        let dates = sources.filter { kinds.contains($0.kind) }.compactMap(\.lastSync)
        guard let oldest = dates.min() else { return "Not synced yet" }
        return Format.age(of: oldest, now: now)
    }

    /// Per-day totals of one series value across `apps`, for the indices in `range`.
    func daily(
        _ apps: [DemoApp],
        _ filter: StoreFilter,
        _ value: KeyPath<DemoSeries, [Int]>,
        _ range: Range<Int>
    ) -> [Int] {
        range.map { index in
            apps.flatMap { $0.series(for: filter) }.reduce(0) { $0 + $1[keyPath: value][index] }
        }
    }

    func total(
        _ apps: [DemoApp],
        _ filter: StoreFilter,
        _ value: KeyPath<DemoSeries, [Int]>,
        _ range: Range<Int>
    ) -> Int {
        daily(apps, filter, value, range).reduce(0, +)
    }

    func spark(_ values: [Int], _ range: Range<Int>, scale: Double = 1) -> [DayValue] {
        zip(range, values).map { DayValue(day: days[$0], value: Double($1) / scale) }
    }

    /// An app's rating at a day, in hundredths: the mean of its listings in the filter.
    func ratingHundredths(_ app: DemoApp, _ filter: StoreFilter, at index: Int) -> Int? {
        let values = app.series(for: filter).map { $0.ratingHundredths[index] }
        guard !values.isEmpty else { return nil }
        return Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
    }

    /// Reviews newest first, ties broken by id.
    func sortedReviews(_ include: (Review) -> Bool) -> [Review] {
        reviews.filter(include).sorted { lhs, rhs in
            lhs.date != rhs.date ? lhs.date > rhs.date : lhs.id.rawValue < rhs.id.rawValue
        }
    }

    func needsReplyCount(_ filter: StoreFilter, app: AppID? = nil) -> Int {
        reviews.count { review in
            review.state == .needsReply && filter.includes(review.store) && (app == nil || review.app == app)
        }
    }
}
