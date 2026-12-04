import DuostoreCore
import Foundation

/// 90 daily values for one app on one store, oldest first.
struct DemoSeries: Equatable, Sendable {
    let store: Store
    var revenueCents: [Int] = []
    var downloads: [Int] = []
    var pageViews: [Int] = []
    var trials: [Int] = []
    var paid: [Int] = []
    var subscribers: [Int] = []
    /// Rating in hundredths, e.g. 462 for 4.62.
    var ratingHundredths: [Int] = []
    var previousVersionRatingHundredths = 0
    var adoption = 0
    var previousAdoption = 0
}

struct DemoApp: Equatable, Sendable {
    var summary: AppSummary
    let liveVersion: String
    let previousVersion: String
    let submittedDaysAgo: Int?
    /// One series per store the app is on, in `Store.allCases` order.
    let series: [DemoSeries]

    func series(for filter: StoreFilter) -> [DemoSeries] {
        series.filter { filter.includes($0.store) }
    }

    func isOn(_ filter: StoreFilter) -> Bool {
        summary.listings.contains { filter.includes($0.store) }
    }
}

/// Everything the in-memory repositories serve. Generated once from `(scenario, now, seed)`.
struct DemoWorld: Equatable, Sendable {
    let scenario: DemoScenario
    let now: Date
    let days: [Date]
    var apps: [DemoApp]
    var reviews: [Review]
    let savedReplies: [SavedReply]
    var sources: [SourceStatus]
    var isServerOn: Bool
    var tools: [MCPTool]
    let clients: [MCPClient]
    let activity: [MCPActivity]
    /// True while store-derived values are still waiting for their first sync.
    let storeDataWaiting: Bool
    let firstSync: FirstSyncProgress?

    static func make(_ scenario: DemoScenario, now: Date, seed: UInt64) -> DemoWorld {
        var generator = SeededGenerator(seed: seed)
        let days = DemoCalendar.days(endingAt: now)
        let profiles: [AppProfile] = switch scenario {
        case .empty: []
        case .firstSync, .sample: DemoApps.profiles
        case .stress: DemoApps.profiles + DemoApps.stressFillers + [DemoApps.stressProfile]
        }
        let apps = profiles.enumerated().map { index, profile in
            makeApp(profile, index: index, days: days, generator: &generator)
        }
        let reviews: [Review] = switch scenario {
        case .empty, .firstSync: []
        case .sample: DemoReviews.sample(now: now, apps: apps, generator: &generator)
        case .stress: DemoReviews.sample(now: now, apps: apps, generator: &generator)
            + DemoReviews.stressExtras(now: now, apps: apps)
            + DemoReviews.stressBulk(now: now, apps: apps, count: 1000)
        }
        return DemoWorld(
            scenario: scenario,
            now: now,
            days: days,
            apps: apps,
            reviews: reviews,
            savedReplies: scenario == .empty ? [] : DemoSources.savedReplies,
            sources: DemoSources.sources(scenario, now: now, apps: apps.map(\.summary)),
            isServerOn: false,
            tools: DemoSources.tools,
            clients: scenario == .empty ? [] : DemoSources.clients(scenario, now: now),
            activity: scenario == .empty ? [] : DemoSources.activity(scenario, now: now),
            storeDataWaiting: scenario == .firstSync,
            firstSync: scenario == .firstSync ? DemoSources.firstSyncProgress : nil
        )
    }

    private static func makeApp(
        _ profile: AppProfile, index: Int, days: [Date], generator: inout SeededGenerator
    ) -> DemoApp {
        let summary = AppSummary(
            id: AppID(rawValue: profile.id),
            name: profile.name,
            tint: AppTint.allCases[index % AppTint.allCases.count],
            listings: profile.listings,
            isPinned: index < DemoApps.pinnedCount || profile.id == DemoApps.stressProfile.id
        )
        let series = profile.stores.map { makeSeries($0, days: days, generator: &generator) }
        return DemoApp(
            summary: summary,
            liveVersion: profile.liveVersion,
            previousVersion: profile.previousVersion,
            submittedDaysAgo: profile.submittedDaysAgo,
            series: series
        )
    }

    private static func makeSeries(
        _ profile: StoreProfile, days: [Date], generator: inout SeededGenerator
    ) -> DemoSeries {
        var series = DemoSeries(store: profile.store)
        let last = Double(max(days.count - 1, 1))
        let ratingDrift = generator.between(-0.06, 0.06)
        // About 17% monthly churn; start a little below the balance with new paid users, so counts grow slowly.
        let churn = 0.006
        let expectedPaid = profile.downloads * profile.trialRate * profile.paidRate
        var subscribers = (expectedPaid / churn * 0.95).rounded()
        for (index, day) in days.enumerated() {
            let progress = Double(index) / last
            let growth = 1 + profile.growth * (progress - 0.5)
            let weekend = DemoCalendar.isWeekend(day) ? 1.12 : 1.0
            let downloads = Int((profile.downloads * growth * weekend * generator.between(0.85, 1.15)).rounded())
            let pageViews = Int((Double(downloads) * generator.between(9, 13)).rounded())
            let trials = min(downloads, Int((Double(downloads) * profile.trialRate
                    * generator.between(0.85, 1.15)).rounded()))
            let paid = min(trials, Int((Double(trials) * profile.paidRate * generator.between(0.85, 1.15)).rounded()))
            let revenue = profile.fixedRevenue
                ? Int(profile.revenueCents)
                : Int((profile.revenueCents * growth * weekend * generator.between(0.85, 1.15)).rounded())
            subscribers = max(0, subscribers + Double(paid) - subscribers * churn)
            let rating = profile.rating - ratingDrift * (1 - progress) + generator.between(-0.01, 0.01)
            series.downloads.append(downloads)
            series.pageViews.append(pageViews)
            series.trials.append(trials)
            series.paid.append(paid)
            series.revenueCents.append(revenue)
            series.subscribers.append(Int(subscribers.rounded()))
            series.ratingHundredths.append(Int((min(5, rating) * 100).rounded()))
        }
        if let lastIndex = series.ratingHundredths.indices.last {
            series.ratingHundredths[lastIndex] = Int((profile.rating * 100).rounded())
        }
        series.previousVersionRatingHundredths = Int((profile.previousRating * 100).rounded())
        series.adoption = profile.adoption
        series.previousAdoption = profile.previousAdoption
        return series
    }
}
