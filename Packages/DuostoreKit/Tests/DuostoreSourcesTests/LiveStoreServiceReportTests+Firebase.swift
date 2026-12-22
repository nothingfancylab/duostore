import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// The Firebase Analytics source report: one row per data stream, active users a daily mean.
extension LiveStoreServiceReportTests {
    @Test func onTheFirstOfTheMonthActiveUsersWaitInsteadOfBeingZero() async throws {
        let store = try await firebaseStore()
        let report = try await store.sourceReport(query(.firebaseAnalytics, Self.day(12, 1), .thisMonth))
        #expect(try figure(report.figures, "activeUsers").value == .waiting(LiveStore.noDayYet))
        #expect(!report.rows.isEmpty)
        for row in report.rows {
            #expect(try figure(row.figures, "activeUsers").value == .waiting(LiveStore.noDayYet))
        }
    }

    /// "This month" on Dec 4 is Dec 1 – 3.
    private func firebaseStore(streamsRead: Bool = true) async throws -> LiveStore {
        let store = try await store()
        let row = { (day: Int, stream: String, platform: String, active: Double, new: Double, sessions: Double) in
            AnalyticsUsersRow(day: Self.day(12, day), streamID: stream, platform: platform, activeUsers: active,
                              newUsers: new, sessions: sessions)
        }
        await store.replace(.firebaseAnalytics, with: SourceSnapshot(firebase: FirebaseAnalyticsData(
            streams: streamsRead ? [
                AnalyticsStream(id: "1001", name: "Kiln iOS", platform: "iOS", appID: "com.example.kiln.ios"),
                AnalyticsStream(id: "1002", name: "Ember Android", platform: "Android", appID: "com.example.ember"),
                AnalyticsStream(id: "1003", name: "Website", platform: "web", appID: nil)
            ] : nil,
            days: [
                row(1, "1001", "iOS", 10, 1, 10), row(2, "1001", "iOS", 20, 2, 20), row(3, "1001", "iOS", 30, 3, 30),
                row(1, "1002", "Android", 4, 1, 5), row(2, "1002", "Android", 4, 1, 5),
                row(3, "1002", "Android", 4, 1, 5),
                row(1, "1003", "web", 6, 0, 6),
                // Last month.
                row(-29, "1001", "iOS", 900, 900, 900)
            ],
            versions: []
        )))
        return store
    }

    @Test func firebaseActiveUsersAreADailyMeanNotASum() async throws {
        let store = try await firebaseStore()
        let now = Self.day(12, 4)
        let kiln = try await store.sourceReport(query(.firebaseAnalytics, now, .thisMonth, app: Self.kiln))
        #expect(try figure(kiln.figures, "activeUsers").value == .value(20))
        #expect(try figure(kiln.figures, "newUsers").value == .value(6))
        #expect(try figure(kiln.figures, "sessions").value == .value(60))

        let report = try await store.sourceReport(query(.firebaseAnalytics, now, .thisMonth))
        expectOffer(report)
        // Each stream's daily mean, added together: 20 + 4 + 2.
        #expect(try figure(report.figures, "activeUsers").value == .value(26))
        #expect(try figure(report.figures, "newUsers").value == .value(9))
        #expect(try figure(report.figures, "sessions").value == .value(81))
        #expect(try series(report, "activeUsers") == [20, 24, 34])
        #expect(try series(report, "newUsers") == [2, 3, 4])
        #expect(try series(report, "sessions") == [21, 25, 35])
        #expect(report.notes == ["Active users are a daily average per stream; streams are added together.",
                                 LiveStore.revenueOverlaps])
        #expect(report.asOf == Self.day(12, 3))
        #expect(report.figures.prefix(3).allSatisfy { $0.unit == .count && !$0.estimated })

        let usage = try #require(await store.usageOverview(MetricQuery(store: .all, range: .thisMonth, now: now)))
        #expect(report.rows.map(\.sourceID) == usage.streams.map(\.streamID))
        #expect(try report.rows.map { try figure($0.figures, "activeUsers").value }
            == usage.streams.map { try .value(#require($0.averageActiveUsers)) })
    }

    @Test func firebaseAppFilterKeepsMatchedStreamsOnly() async throws {
        let store = try await firebaseStore()
        let now = Self.day(12, 4)
        let all = try await store.sourceReport(query(.firebaseAnalytics, now, .thisMonth))
        #expect(all.rows.map(\.app) == [Self.kiln, Self.ember, nil])
        #expect(all.rows.map(\.store) == [.appStore, .googlePlay, nil])
        #expect(all.rows.map(\.name) == ["Kiln iOS", "Ember Android", "Website"])

        let ember = try await store.sourceReport(query(.firebaseAnalytics, now, .thisMonth, app: Self.ember))
        #expect(ember.rows.map(\.sourceID) == ["1002"])
        #expect(try figure(ember.figures, "activeUsers").value == .value(4))
        #expect(try figure(ember.figures, "newUsers").value == .value(3))
        #expect(try figure(ember.figures, "sessions").value == .value(15))

        // The store filter leaves out the web stream.
        let apple = try await store.sourceReport(query(.firebaseAnalytics, now, .thisMonth, store: .appStore))
        #expect(apple.rows.map(\.sourceID) == ["1001"])
        #expect(try figure(apple.figures, "activeUsers").value == .value(20))
    }

    @Test func firebaseStoreFilterThatKeepsNoStreamIsNotAvailableNotZero() async throws {
        let store = try await store()
        await store.replace(.firebaseAnalytics, with: SourceSnapshot(firebase: FirebaseAnalyticsData(
            streams: [AnalyticsStream(id: "1002", name: "Ember Android", platform: "Android",
                                      appID: "com.example.ember")],
            days: [AnalyticsUsersRow(day: Self.day(12, 1), streamID: "1002", platform: "Android", activeUsers: 4,
                                     newUsers: 1, sessions: 5)],
            versions: []
        )))
        let report = try await store.sourceReport(query(.firebaseAnalytics, Self.day(12, 4), .thisMonth,
                                                        store: .appStore))
        #expect(report.rows.isEmpty)
        #expect(report.figures.allSatisfy { $0.value == .notAvailable(from: .firebaseAnalytics) })
    }

    @Test func firebaseWithoutStreamsMatchesNoAppAndSaysWhy() async throws {
        let store = try await firebaseStore(streamsRead: false)
        let now = Self.day(12, 4)
        let all = try await store.sourceReport(query(.firebaseAnalytics, now, .thisMonth))
        #expect(all.rows.map(\.sourceID) == ["1001", "1002", "1003"])
        #expect(all.rows.allSatisfy { $0.app == nil })
        #expect(try figure(all.figures, "activeUsers").value == .value(26))
        #expect(all.notes.contains(LiveStore.streamsNotRead))

        let kiln = try await store.sourceReport(query(.firebaseAnalytics, now, .thisMonth, app: Self.kiln))
        #expect(kiln.rows.isEmpty)
        #expect(kiln.figures.allSatisfy { $0.value == .notAvailable(from: .firebaseAnalytics) })
    }
}
