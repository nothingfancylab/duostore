import DuostoreCore
@testable import DuostoreDemo
import Foundation
import Testing

/// The `stress` scenario's first pinned app has long product tables and real ad spend, so the
/// "Show all" toggles, ROAS colours and region-code country names can be seen.
struct StressProductTests {
    private let fixedNow = Date(timeIntervalSince1970: 1_780_000_000)
    private let plumeroot = AppID(rawValue: "plumeroot")

    private func product(_ scenario: DemoScenario, _ id: AppID? = nil) async throws -> ProductSnapshot {
        let repos = Demo.repositories(scenario, now: fixedNow)
        let query = MetricQuery(store: .all, range: .last30Days, now: fixedNow)
        return try await repos.metrics.product(id ?? plumeroot, query)
    }

    @Test func firstPinnedStressAppIsPlumeroot() async throws {
        let apps = try await Demo.repositories(.stress, now: fixedNow).apps.apps()
        #expect(apps.first { $0.isPinned }?.id == plumeroot)
    }

    @Test func stressHasLongTables() async throws {
        let snapshot = try await product(.stress)
        #expect(snapshot.countries.count >= 12)
        #expect(snapshot.traffic.count >= 10)
        // Some countries are given as region codes, as a real report would.
        let codes = snapshot.countries.filter { $0.country.count == 2 && $0.country == $0.country.uppercased() }
        #expect(codes.count >= 3)
        #expect(Set(snapshot.countries.map(\.id)).count == snapshot.countries.count)
        #expect(Set(snapshot.traffic.map(\.id)).count == snapshot.traffic.count)
        let shares = snapshot.traffic.map(\.share).reduce(0, +)
        #expect(abs(shares - 1) < 0.0001)
    }

    @Test func stressHasRoasAboveBelowAndAtOne() async throws {
        let snapshot = try await product(.stress)
        let values = snapshot.traffic.compactMap { row -> Double? in
            if case let .value(roas)? = row.roas {
                return roas
            }
            return nil
        }
        #expect(values.contains { $0 > 1 })
        #expect(values.contains { $0 < 1 })
        #expect(values.contains(1.0))
        for row in snapshot.traffic {
            if case .value? = row.roas {
                guard case let .value(spend) = row.adSpend else {
                    Issue.record("\(row.source) has a ROAS but no ad spend")
                    continue
                }
                #expect(spend.amount > 0)
            }
        }
    }

    @Test func stressTablesFollowTheStoreFilter() async throws {
        let repos = Demo.repositories(.stress, now: fixedNow)
        let play = try await repos.metrics.product(
            plumeroot, MetricQuery(store: .only(.googlePlay), range: .last30Days, now: fixedNow)
        )
        #expect(!play.traffic.contains { $0.source.contains("App Store") || $0.source.contains("Apple") })
        #expect(abs(play.traffic.map(\.share).reduce(0, +) - 1) < 0.0001)
    }

    @Test func otherScenariosAndAppsKeepTheShortTables() async throws {
        let sample = try await product(.sample)
        #expect(sample.countries.count == 7)
        #expect(sample.traffic.count == 4)
        #expect(sample.traffic.allSatisfy { row in
            if case .value? = row.roas {
                return false
            }
            return true
        })
        let otherStressApp = try await product(.stress, AppID(rawValue: "nimblefig"))
        #expect(otherStressApp.countries.count == 7)
        #expect(otherStressApp.traffic.count == 4)
    }
}
