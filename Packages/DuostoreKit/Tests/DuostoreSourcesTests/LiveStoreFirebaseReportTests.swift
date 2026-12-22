import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// The Firebase Analytics report's detail: distinct users, crashes, retention, revenue and events, and what they
/// say without it. Display currency USD; 1 EUR = 1.25 USD. On Dec 4 "this month" is Dec 1 – 3.
struct LiveStoreFirebaseReportTests {
    typealias Base = LiveStoreServiceReportTests

    let base = LiveStoreServiceReportTests()
    static let absent = Availability<Double>.notAvailable(from: .firebaseAnalytics)
    static let waiting = Availability<Double>.waiting("Waiting for the next sync")
    static let windowFigures = ["users", "users7Day", "users28Day", "crashFreeUsers", "crashAffectedUsers"]
    static let retentionFigures = ["retentionDay1", "retentionDay7"]
    static let revenueFigures = ["revenue", "purchaseRevenue", "adRevenue"]
    static let crashNote = "Crash figures count only crashes that Firebase Crashlytics reports to Google "
        + "Analytics; an app without Crashlytics shows none."
    static let smallGroups = "Google Analytics left out some user or retention figures; it does not give very small "
        + "groups."
    static let alwaysNotes = [
        "Active users are a daily average per stream; streams are added together.",
        "Revenue here is what the app logged to Firebase; it overlaps the stores' and AdMob's own figures, so never "
            + "add them."
    ]

    private static func window(
        _ stream: String?, users: Double, crashFree: Double? = 1, crashAffected: Double = 0, range: String = "thisMonth"
    ) -> AnalyticsWindow {
        AnalyticsWindow(range: range, lastDay: Base.day(12, 3), streamID: stream, users: users, users7Day: users + 1,
                        users28Day: users + 2, crashAffected: crashAffected, crashFree: crashFree)
    }

    private static func event(
        _ stream: String, _ name: String, _ count: Double, users: Double, range: String = "thisMonth"
    ) -> AnalyticsEventRow {
        AnalyticsEventRow(range: range, lastDay: Base.day(12, 3), streamID: stream, name: name, count: count,
                          users: users)
    }

    static func retention(
        _ stream: String?, _ new: Double, _ day1: Double?, _ day7: Double?
    ) -> AnalyticsRetention {
        AnalyticsRetention(streamID: stream, newUsers: new, day1: day1, day7: day7, firstDay: Base.day(10, 30),
                           lastDay: Base.day(11, 26))
    }

    private static func revenue(
        _ day: Int, _ stream: String, _ total: Double, _ purchases: Double, _ ads: Double
    ) -> AnalyticsRevenueRow {
        AnalyticsRevenueRow(day: Base.day(12, day), streamID: stream, total: total, purchases: purchases, ads: ads)
    }

    /// 1001 is Kiln on iOS (5 users), 1002 Ember on Android (4) and 1003 the website (2); the property has 7.
    static let detail = FirebaseDetail(
        lastDay: Base.day(12, 3),
        windows: [
            window("1001", users: 5, crashFree: 0.8, crashAffected: 1), window("1002", users: 4),
            window("1003", users: 2), window(nil, users: 7, crashFree: 0.875, crashAffected: 1),
            window(nil, users: 99, range: "7D")
        ],
        revenue: [
            revenue(1, "1001", 4, 3, 1), revenue(3, "1001", 2, 2, 0), revenue(3, "1002", 1.5, 1, 0.5),
            // Last month, and a stream the property no longer has: neither counts.
            revenue(-3, "1001", 50, 50, 0), revenue(3, "1009", 50, 50, 0)
        ],
        currency: "USD",
        events: [
            event("1001", "screen_view", 30, users: 5), event("1002", "screen_view", 20, users: 4),
            event("1001", "purchase", 60, users: 2), event("1003", "click", 60, users: 1),
            event("1001", "screen_view", 900, users: 50, range: "30D"), event("1009", "old", 900, users: 50)
        ],
        retention: [retention("1001", 40, 10, 4), retention("1002", 0, 0, 0), retention(nil, 50, 20, 5)]
    )

    static func data(_ detail: FirebaseDetail?) -> FirebaseAnalyticsData {
        FirebaseAnalyticsData(
            streams: [
                AnalyticsStream(id: "1001", name: "Kiln iOS", platform: "iOS", appID: "com.example.kiln.ios"),
                AnalyticsStream(id: "1002", name: "Ember Android", platform: "Android", appID: "com.example.ember"),
                AnalyticsStream(id: "1003", name: "Website", platform: "web", appID: nil)
            ],
            days: (1 ... 3).map { day in
                AnalyticsUsersRow(
                    day: Base.day(12, day),
                    streamID: "1001",
                    platform: "iOS",
                    activeUsers: 3,
                    newUsers: 1,
                    sessions: 6
                )
            },
            versions: [], detail: detail
        )
    }

    func report(
        _ data: FirebaseAnalyticsData, by breakdown: ReportBreakdown? = nil, app: AppID? = nil, store: Store? = nil,
        on now: Date = Base.day(12, 4), rates: Bool = true
    ) async throws -> SourceReport {
        let live = try await base.store(rates: rates)
        await live.replace(.firebaseAnalytics, with: SourceSnapshot(firebase: data))
        return try await live.sourceReport(SourceReportQuery(
            source: .firebaseAnalytics, range: .thisMonth, app: app, store: store, breakdown: breakdown, now: now
        ))
    }

    func value(_ figures: [ReportFigure], _ id: String) throws -> Availability<Double> {
        try base.figure(figures, id).value
    }

    /// The figure `id` of each row.
    func values(_ report: SourceReport, _ id: String) throws -> [Availability<Double>] {
        try report.rows.map { try value($0.figures, id) }
    }

    func expect(_ figures: [ReportFigure], _ ids: [String], _ expected: Availability<Double>) throws {
        for id in ids {
            #expect(try value(figures, id) == expected, "\(id)")
        }
    }

    // MARK: - Whose figures

    @Test func withoutAFilterTheTotalsAreThePropertysOwn() async throws {
        let report = try await report(Self.data(Self.detail))
        base.expectOffer(report)
        #expect(report.figures.map(\.unit) == [
            .count, .count, .count, .count, .count, .count, .fraction, .count, .fraction, .fraction, .money, .money,
            .money
        ])
        // Not 5 + 4 + 2.
        #expect(try value(report.figures, "users") == .value(7))
        #expect(try value(report.figures, "users7Day") == .value(8))
        #expect(try value(report.figures, "users28Day") == .value(9))
        #expect(try value(report.figures, "crashFreeUsers") == .value(0.875))
        #expect(try value(report.figures, "crashAffectedUsers") == .value(1))
        #expect(try value(report.figures, "retentionDay1") == .value(0.4))
        #expect(try value(report.figures, "retentionDay7") == .value(0.1))
        #expect(report.notes == Self.alwaysNotes + [Self.crashNote])
        #expect(report.breakdown == nil)

        #expect(try values(report, "users") == [.value(5), .value(4), .value(2)])
        // 10 and 4 of 40; nobody was new on 1002, and 1003 has no cohort.
        #expect(try values(report, "retentionDay1") == [.value(0.25), Self.absent, Self.absent])
        #expect(try values(report, "retentionDay7") == [.value(0.1), Self.absent, Self.absent])
        // A website has no crashes to count.
        #expect(try values(report, "crashFreeUsers") == [.value(0.8), .value(1), Self.absent])
        #expect(try values(report, "crashAffectedUsers") == [.value(1), .value(0), Self.absent])
    }

    @Test func aFilterThatKeepsOneStreamTakesItsFigures() async throws {
        let report = try await report(Self.data(Self.detail), app: Base.kiln)
        #expect(try value(report.figures, "users") == .value(5))
        #expect(try value(report.figures, "crashFreeUsers") == .value(0.8))
        #expect(try value(report.figures, "retentionDay1") == .value(0.25))
        #expect(try value(report.figures, "revenue") == .value(6))
        #expect(report.notes == Self.alwaysNotes + [Self.crashNote])
    }

    @Test func aFilterThatKeepsSeveralStreamsHasNoDistinctUsers() async throws {
        var data = Self.data(Self.detail)
        data.streams?[1] = AnalyticsStream(id: "1002", name: "Kiln iPad", platform: "iOS", appID: nil)
        let report = try await report(data, store: .appStore)
        try expect(report.figures, Self.windowFigures + Self.retentionFigures, Self.absent)
        #expect(try values(report, "users") == [.value(5), .value(4)])
        // Money can be added up.
        #expect(try value(report.figures, "revenue") == .value(7.5))
        #expect(report.notes == Self.alwaysNotes + [
            Self.crashNote, "Distinct users of several streams cannot be added up; see each stream's row."
        ])
    }

    @Test func aFilterThatKeepsNoStreamHasNoFiguresAtAll() async throws {
        for detail in [Self.detail, nil] {
            var data = Self.data(detail)
            data.streams?.remove(at: 1)
            let report = try await report(data, by: .event, store: .googlePlay)
            #expect(report.rows.isEmpty)
            #expect(report.figures.map(\.id) == SourceOffer.of(.firebaseAnalytics).figures)
            #expect(report.figures.allSatisfy { $0.value == Self.absent })
            #expect(report.breakdown == BreakdownTable(.event, unread: .notAvailable(from: .firebaseAnalytics)))
            #expect(report.notes == Self.alwaysNotes)
        }
    }

    @Test func withoutTheStreamsTheDayRowsSayWhichIsWhich() async throws {
        var data = Self.data(Self.detail)
        data.streams = nil
        data.days.append(AnalyticsUsersRow(day: Base.day(12, 3), streamID: "1003", platform: "web", activeUsers: 1,
                                           newUsers: 0, sessions: 1))
        let report = try await report(data)
        #expect(try values(report, "users") == [.value(5), .value(2)])
        #expect(try values(report, "crashFreeUsers") == [.value(0.8), Self.absent])
        #expect(report.notes.contains(LiveStore.streamsNotRead))
    }

    // MARK: - What Google left out

    @Test func aMissingWindowRowIsNotAvailableNotZero() async throws {
        let note = Self.smallGroups
        for missing in ["1002", nil] {
            var detail = Self.detail
            detail.windows.removeAll { $0.streamID == missing && $0.range == "thisMonth" }
            let report = try await report(Self.data(detail))
            #expect(try value(report.figures, "users") == (missing == nil ? Self.absent : .value(7)))
            #expect(try values(report, "users")[1] == (missing == nil ? .value(4) : Self.absent))
            #expect(report.notes.filter { $0 == note }.count == 1)
        }
        // Read, but not a single row.
        var detail = Self.detail
        detail.windows = []
        let empty = try await report(Self.data(detail))
        for figures in [empty.figures] + empty.rows.map(\.figures) {
            try expect(figures, Self.windowFigures, Self.absent)
        }
        #expect(empty.notes.filter { $0 == note }.count == 1)
    }

    @Test func aRateWithoutANumberHasNoValue() async throws {
        var detail = Self.detail
        detail.windows = [Self.window(nil, users: 0, crashFree: nil)]
        let report = try await report(Self.data(detail))
        #expect(try value(report.figures, "crashFreeUsers") == Self.absent)
        #expect(try value(report.figures, "users") == .value(0))
    }

    @Test func retentionOfTheWholePropertyOnlySaysSo() async throws {
        let note = "Google Analytics gave retention for the whole property only."
        var detail = Self.detail
        detail.retention = [Self.retention(nil, 50, 20, 5)]
        let all = try await report(Self.data(detail))
        #expect(try value(all.figures, "retentionDay1") == .value(0.4))
        #expect(try values(all, "retentionDay1") == [Self.absent, Self.absent, Self.absent])
        #expect(all.notes == Self.alwaysNotes + [Self.crashNote, note])
        // One stream never gets the property's figure.
        let kiln = try await report(Self.data(detail), app: Base.kiln)
        #expect(try value(kiln.figures, "retentionDay1") == Self.absent)
        #expect(kiln.notes.contains(note))
    }
}
