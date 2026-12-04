import DuostoreCore

/// The shape of one app on one store; daily values are generated around these.
struct StoreProfile: Sendable {
    let store: Store
    /// Mean downloads per day.
    let downloads: Double
    /// Mean net revenue per day, in cents.
    let revenueCents: Double
    let rating: Double
    let previousRating: Double
    let trialRate: Double
    let paidRate: Double
    /// Relative change from the first to the last day.
    let growth: Double
    let adoption: Int
    let previousAdoption: Int
    /// When true, every day has exactly `revenueCents` (used for the stress figure).
    var fixedRevenue = false
}

struct AppProfile: Sendable {
    let id: String
    let name: String
    let listings: [StoreListing]
    let liveVersion: String
    let previousVersion: String
    /// Days since the pending version was submitted, if one is waiting or in review.
    let submittedDaysAgo: Int?
    let stores: [StoreProfile]
}

// swiftlint:disable function_parameter_count
private func profile(
    _ store: Store, downloads: Double, revenue: Double, rating: Double, previousRating: Double,
    growth: Double
) -> StoreProfile {
    StoreProfile(
        store: store,
        downloads: downloads,
        revenueCents: revenue * 100,
        rating: rating,
        previousRating: previousRating,
        trialRate: store == .appStore ? 0.26 : 0.18,
        paidRate: store == .appStore ? 0.4 : 0.33,
        growth: growth,
        adoption: store == .appStore ? 74 : 58,
        previousAdoption: store == .appStore ? 21 : 33
    )
}

// swiftlint:enable function_parameter_count

private func live(_ version: String, _ stores: [Store]) -> [StoreListing] {
    stores.map { StoreListing(store: $0, version: version, status: .live) }
}

enum DemoApps {
    /// The seven invented apps, in sidebar order. The first five are pinned.
    static let profiles: [AppProfile] = [
        AppProfile(
            id: "plumeroot", name: "Plumeroot",
            listings: live("2.4", [.appStore, .googlePlay])
                + [StoreListing(store: .appStore, version: "2.4.1", status: .waitingForReview)],
            liveVersion: "2.4", previousVersion: "2.3", submittedDaysAgo: 2,
            stores: [
                profile(.appStore, downloads: 230, revenue: 118, rating: 4.62, previousRating: 4.71, growth: 0.18),
                profile(.googlePlay, downloads: 95, revenue: 41, rating: 4.48, previousRating: 4.55, growth: 0.12)
            ]
        ),
        AppProfile(
            id: "nimblefig", name: "Nimblefig",
            listings: live("1.8", [.appStore, .googlePlay])
                + [StoreListing(store: .appStore, version: "1.9", status: .rejected)],
            liveVersion: "1.8", previousVersion: "1.7", submittedDaysAgo: nil,
            stores: [
                profile(.appStore, downloads: 62, revenue: 57, rating: 4.51, previousRating: 4.49, growth: -0.08),
                profile(.googlePlay, downloads: 26, revenue: 17, rating: 4.32, previousRating: 4.36, growth: -0.04)
            ]
        ),
        AppProfile(
            id: "kiln-timer", name: "Kiln Timer",
            listings: live("1.3.2", [.appStore, .googlePlay]),
            liveVersion: "1.3.2", previousVersion: "1.3.1", submittedDaysAgo: nil,
            stores: [
                profile(.appStore, downloads: 310, revenue: 14, rating: 4.34, previousRating: 4.3, growth: 0.1),
                profile(.googlePlay, downloads: 420, revenue: 9, rating: 4.21, previousRating: 4.25, growth: 0.16)
            ]
        ),
        AppProfile(
            id: "oddfern", name: "Oddfern",
            listings: live("3.0", [.appStore, .googlePlay]),
            liveVersion: "3.0", previousVersion: "2.9", submittedDaysAgo: nil,
            stores: [
                profile(.appStore, downloads: 118, revenue: 31, rating: 4.12, previousRating: 4.08, growth: 0.02),
                profile(.googlePlay, downloads: 74, revenue: 15, rating: 4.03, previousRating: 4.01, growth: 0.04)
            ]
        ),
        AppProfile(
            id: "mapwren", name: "Mapwren",
            listings: live("2.2", [.googlePlay]),
            liveVersion: "2.2", previousVersion: "2.1", submittedDaysAgo: nil,
            stores: [
                profile(.googlePlay, downloads: 105, revenue: 8, rating: 3.82, previousRating: 3.94, growth: -0.12)
            ]
        ),
        AppProfile(
            id: "quillbird", name: "Quillbird",
            listings: live("1.1", [.appStore, .googlePlay]),
            liveVersion: "1.1", previousVersion: "1.0", submittedDaysAgo: nil,
            stores: [
                profile(.appStore, downloads: 31, revenue: 11, rating: 4.63, previousRating: 4.6, growth: 0.22),
                profile(.googlePlay, downloads: 21, revenue: 4, rating: 4.38, previousRating: 4.52, growth: 0.06)
            ]
        ),
        AppProfile(
            id: "marrow-fit", name: "Marrow Fit",
            listings: live("1.0.2", [.appStore, .googlePlay]),
            liveVersion: "1.0.2", previousVersion: "1.0.1", submittedDaysAgo: nil,
            stores: [
                profile(.appStore, downloads: 24, revenue: 6, rating: 4.02, previousRating: 3.97, growth: 0.08),
                profile(.googlePlay, downloads: 19, revenue: 4, rating: 3.91, previousRating: 3.88, growth: 0.05)
            ]
        )
    ]

    static let pinnedCount = 5

    /// 22 more invented apps for the `stress` scenario, so it has 30 in all. Not pinned.
    static let stressFillers: [AppProfile] = {
        let first = [
            "Amber",
            "Birch",
            "Cobalt",
            "Dune",
            "Ember",
            "Flint",
            "Glade",
            "Harbor",
            "Ivy",
            "Juniper",
            "Kestrel"
        ]
        let second = ["Notes", "Steps"]
        return second.flatMap { suffix in first.map { "\($0) \(suffix)" } }.enumerated().map { index, name in
            let onAppStore = index % 3 != 2
            let onPlay = index % 3 != 0
            let stores = (onAppStore ? [Store.appStore] : []) + (onPlay ? [Store.googlePlay] : [])
            return AppProfile(
                id: name.lowercased().replacingOccurrences(of: " ", with: "-"),
                name: name,
                listings: live("1.\(index % 5)", stores),
                liveVersion: "1.\(index % 5)", previousVersion: "1.0", submittedDaysAgo: nil,
                stores: stores.map { store in
                    profile(
                        store, downloads: Double(20 + index * 3), revenue: Double(2 + index % 7),
                        rating: 3.6 + Double(index % 10) / 10, previousRating: 4.0, growth: 0.05
                    )
                }
            )
        }
    }()

    /// The `stress` app: an 80-character name and a 30-day net revenue of exactly $1,234,567,890.
    static let stressProfile: AppProfile = {
        // 30 days × $41,152,263 = $1,234,567,890.
        var store = profile(
            .appStore,
            downloads: 1800,
            revenue: 41_152_263,
            rating: 4.4,
            previousRating: 4.3,
            growth: 0
        )
        store.fixedRevenue = true
        return AppProfile(
            id: "long-name",
            name: "Quillbird Companion Edition With A Remarkably Long Name That Keeps Going Further",
            listings: live("1.0", [.appStore]),
            liveVersion: "1.0", previousVersion: "0.9", submittedDaysAgo: nil,
            stores: [store]
        )
    }()
}
