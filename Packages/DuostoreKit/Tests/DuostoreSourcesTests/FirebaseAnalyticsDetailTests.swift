import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = FirebaseAnalyticsFixtures

/// The Firebase Analytics connector's second read: users and crashes per range, revenue, events and retention,
/// and what a refused or broken answer to one of them leaves.
struct FirebaseAnalyticsDetailTests {
    private let clock = TestClock()

    private func connector(_ transport: ScriptedTransport) throws -> FirebaseAnalyticsConnector {
        try FirebaseAnalyticsConnector(secret: Fixtures.secret(), transport: transport) { [clock] in clock.now }
    }

    func detail(_ transport: ScriptedTransport) async throws -> FirebaseDetail {
        try #require(try await connector(transport).fetch { _ in }.firebase?.detail)
    }

    private func day(_ text: String) throws -> Date {
        try #require(FirebaseAnalyticsConnector.day(text))
    }

    func states(_ detail: FirebaseDetail) -> [ReadState] {
        [detail.windowsState, detail.revenueState, detail.eventsState, detail.retentionState]
    }

    func refuse(_ transport: ScriptedTransport, _ status: Int = 403) {
        transport.enqueue(path: Fixtures.reportPath, status: status, body: Data())
    }

    // MARK: - What is asked

    @Test func theDetailIsAskedForWithExplicitDaysOneReportAfterTheOther() async throws {
        clock.advance(minutes: 3 * 24 * 60) // Dec 4
        let transport = ScriptedTransport()
        Fixtures.scriptUsers(transport)
        Fixtures.scriptDetail(transport, ranges: 3)
        let detail = try await detail(transport)
        #expect(states(detail) == [.loaded, .loaded, .loaded, .loaded])
        #expect(try detail.lastDay == day("20261203"))
        #expect(transport.unscriptedRequests.isEmpty)

        let bodies = Array(Fixtures.reportBodies(transport).dropFirst(2))
        #expect(bodies.count == 14)
        let ranges = ["2026-11-27…2026-12-03", "2026-11-04…2026-12-03", "2026-12-01…2026-12-03"]
        let windows = bodies.prefix(8), windowRanges = ranges + ["2026-11-06…2026-12-03"]
        #expect(windows.map(Fixtures.dates) == windowRanges.flatMap { [$0, $0] })
        #expect(windows.map { Fixtures.names($0, "dimensions") } == windowRanges.flatMap { _ in [["streamId"], []] })
        #expect(windows.allSatisfy { Fixtures.names($0, "metrics") == Fixtures.windowMetrics })

        #expect(Fixtures.dates(bodies[8]) == "2026-10-03…2026-12-03")
        #expect(Fixtures.names(bodies[8], "dimensions") == ["date", "streamId"])
        #expect(Fixtures.names(bodies[8], "metrics") == Fixtures.revenueMetrics)
        #expect(bodies[8]["currencyCode"] as? String == "USD")
        #expect(bodies.enumerated().allSatisfy { $0.offset == 8 || $0.element["currencyCode"] == nil })

        let events = bodies[9 ..< 12]
        #expect(events.map(Fixtures.dates) == ranges)
        #expect(events.allSatisfy { Fixtures.names($0, "dimensions") == ["streamId", "eventName"] })
        #expect(events.allSatisfy { Fixtures.names($0, "metrics") == ["eventCount", "activeUsers"] })
        // Not cut: Google gives the rows in no stated order.
        #expect(events.allSatisfy { $0["limit"] as? String == "10000" })
    }

    /// Beside a rolling metric such as `active28DayUsers`, and without `date`, Google works every metric out per day
    /// and adds the days up: distinct users come out many times too high and a crash-free rate above 1.
    @Test func noReportAsksForARollingMetric() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(transport)
        _ = try await detail(transport)
        let metrics = Set(Fixtures.reportBodies(transport).flatMap { Fixtures.names($0, "metrics") })
        #expect(metrics.isDisjoint(with: ["active1DayUsers", "active7DayUsers", "active28DayUsers"]))
    }

    @Test func theCohortHasItsOwnDatesAndNoDateRanges() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(transport)
        _ = try await detail(transport)
        let bodies = Fixtures.reportBodies(transport).suffix(2)
        #expect(bodies.map { Fixtures.names($0, "dimensions") }
            == [["cohort", "cohortNthDay", "streamId"], ["cohort", "cohortNthDay"]])
        for body in bodies {
            #expect(body["dateRanges"] == nil)
            #expect(Fixtures.names(body, "metrics") == ["cohortActiveUsers"])
            let spec = try #require(body["cohortSpec"] as? [String: Any])
            #expect(spec["cohortsRange"] as? NSDictionary
                == ["granularity": "DAILY", "startOffset": 0, "endOffset": 7] as NSDictionary)
            let cohorts = try #require(spec["cohorts"] as? [[String: Any]])
            #expect(cohorts.count == 1)
            #expect(cohorts[0]["dimension"] as? String == "firstSessionDate")
            // 35 and 8 days before Dec 1.
            #expect(cohorts[0]["dateRange"] as? [String: String]
                == ["startDate": "2026-10-27", "endDate": "2026-11-23"])
        }
    }

    // MARK: - What is kept

    @Test func theDetailKeepsTheStreamsRowsAndThePropertysOwn() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(transport)
        let detail = try await detail(transport)
        let last = try day("20261130")
        #expect(detail.windows.map(\.range) == ["7D", "7D", "7D", "30D", "30D", "30D"])
        #expect(Array(detail.windows.prefix(3)) == [
            AnalyticsWindow(range: "7D", lastDay: last, streamID: Fixtures.iosStream, users: 5, users7Day: 5,
                            users28Day: 9, crashAffected: 1, crashFree: 0.8),
            AnalyticsWindow(range: "7D", lastDay: last, streamID: Fixtures.androidStream, users: 4, users7Day: 4,
                            users28Day: 8, crashAffected: 0, crashFree: 1),
            AnalyticsWindow(range: "7D", lastDay: last, streamID: nil, users: 7, users7Day: 7, users28Day: 14,
                            crashAffected: 1, crashFree: 0.875)
        ])
        #expect(detail.revenue == [AnalyticsRevenueRow(day: last, streamID: Fixtures.iosStream, total: 3.5,
                                                       purchases: 2.25, ads: 1.25)])
        #expect(detail.currency == "USD")
        #expect(detail.events.count == 4)
        #expect(detail.events.first == AnalyticsEventRow(range: "7D", lastDay: last, streamID: Fixtures.iosStream,
                                                         name: "screen_view", count: 90, users: 5))
        let first = try day("20261027"), end = try day("20261123")
        #expect(detail.retention == [
            AnalyticsRetention(streamID: Fixtures.iosStream, newUsers: 40, day1: 10, day7: 4, firstDay: first,
                               lastDay: end),
            AnalyticsRetention(streamID: nil, newUsers: 50, day1: 20, day7: 5, firstDay: first, lastDay: end)
        ])
    }

    /// Google gives no row for a stream nobody used in a range, nor for one it withholds. Only the report without the
    /// row says which it is.
    @Test(arguments: [false, true])
    func aStreamWithoutARowHasNoUsersUnlessGoogleWithheldThem(isWithheld: Bool) async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptUsers(transport)
        // The last 7 days: Android has no row, and the property's own is there.
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report(
            ["streamId"], Fixtures.windowMetrics, rows: [([Fixtures.iosStream], ["5", "1", "0.8"])],
            metadata: isWithheld ? ["subjectToThresholding": true] : [:]
        ))
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.windowReport(byStream: false))
        // The 30 days, then the 28, which have no iOS row.
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.windowReport(byStream: true))
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.windowReport(byStream: false))
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report(
            ["streamId"], Fixtures.windowMetrics, rows: [([Fixtures.androidStream], ["8", "0", "1"])],
            metadata: isWithheld ? [:] : ["subjectToThresholding": true]
        ))
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.monthReport(byStream: false))
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.revenueReport())
        Fixtures.scriptEvents(transport)
        Fixtures.scriptRetention(transport)
        let windows = try await detail(transport).windows, last = try day("20261130")
        let missing: Double? = isWithheld ? nil : 0, missingMonth: Double? = isWithheld ? 0 : nil
        let ios = AnalyticsWindow(range: "7D", lastDay: last, streamID: Fixtures.iosStream, users: 5, users7Day: 5,
                                  users28Day: missingMonth, crashAffected: 1, crashFree: 0.8)
        // The range asked for has no row, and the 28 days are given all the same.
        let android = AnalyticsWindow(range: "7D", lastDay: last, streamID: Fixtures.androidStream, users: missing,
                                      users7Day: missing, users28Day: 8, crashAffected: missing, crashFree: nil)
        let property = AnalyticsWindow(range: "7D", lastDay: last, streamID: nil, users: 7, users7Day: 7,
                                       users28Day: 14, crashAffected: 1, crashFree: 0.875)
        #expect(Array(windows.prefix(3)) == [ios, android, property])
        #expect(windows.dropFirst(3).map(\.users7Day) == [5, missing, 7])
    }

    @Test func aRateWithoutANumberIsNoneButAnyOtherMetricMustHaveOne() async throws {
        let cases: [([String?], ReadState)] = [
            (["0", "0", nil], .loaded), (["0", nil, "1"], .unreadable)
        ]
        for (values, state) in cases {
            let transport = ScriptedTransport()
            Fixtures.scriptUsers(transport)
            transport.enqueue(path: Fixtures.reportPath, body: Fixtures.report(
                ["streamId"], Fixtures.windowMetrics, rows: [([Fixtures.iosStream], values)]
            ))
            if state == .loaded {
                transport.enqueue(path: Fixtures.reportPath, body: Fixtures.windowReport(byStream: false))
                Fixtures.scriptWindows(transport, ranges: 1)
            }
            transport.enqueue(path: Fixtures.reportPath, body: Fixtures.revenueReport())
            Fixtures.scriptEvents(transport)
            Fixtures.scriptRetention(transport)
            let detail = try await detail(transport)
            #expect(states(detail) == [state, .loaded, .loaded, .loaded])
            #expect(detail.windows.first?.crashFree == nil)
            #expect(detail.windows.count == (state == .loaded ? 6 : 0))
        }
    }

    // MARK: - What cannot be read

    @Test(arguments: [(403, ReadState.notAllowed), (400, .unreadable), (500, .unreadable)])
    func aRefusedSectionLeavesTheOthersAndTheUsers(_ status: Int, _ state: ReadState) async throws {
        // Each section's first report is refused in turn.
        for section in 0 ..< 3 {
            let transport = ScriptedTransport()
            Fixtures.scriptUsers(transport)
            let scripts: [(ScriptedTransport) -> Void] = [
                { Fixtures.scriptWindows($0) },
                { $0.enqueue(path: Fixtures.reportPath, body: Fixtures.revenueReport()) },
                { Fixtures.scriptEvents($0) }
            ]
            for (index, script) in scripts.enumerated() {
                if index == section { refuse(transport, status) } else { script(transport) }
            }
            Fixtures.scriptRetention(transport)
            let data = try #require(try await connector(transport).fetch { _ in }.firebase)
            let detail = try #require(data.detail)
            #expect(states(detail) == (0 ..< 4).map { $0 == section ? state : .loaded }, "\(section)")
            #expect([detail.windows.isEmpty, detail.revenue.isEmpty, detail.events.isEmpty, detail.retention.isEmpty]
                == (0 ..< 4).map { $0 == section }, "\(section)")
            #expect(data.days.count == 62 * 3)
            #expect(transport.unscriptedRequests.isEmpty)
        }
    }

    @Test func aLaterWindowThatFailsLeavesNoHalfSection() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptUsers(transport)
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.windowReport(byStream: true))
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.windowReport(byStream: false))
        refuse(transport)
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.revenueReport())
        Fixtures.scriptEvents(transport)
        Fixtures.scriptRetention(transport)
        let detail = try await detail(transport)
        #expect(detail.windows.isEmpty)
        #expect(states(detail) == [.notAllowed, .loaded, .loaded, .loaded])
    }

    @Test func aRateLimitedDetailFailsTheSync() async {
        let transport = ScriptedTransport()
        Fixtures.scriptUsers(transport)
        refuse(transport, 429)
        await #expect(throws: SourceError.rateLimited(retryAfter: nil)) {
            try await connector(transport).fetch { _ in }
        }
    }

    /// Google does not say whether a restricted metric comes as zeros, so its values are never used.
    @Test func restrictedRevenueIsNotAllowed() async throws {
        for (metric, state) in [("totalAdRevenue", ReadState.notAllowed), ("advertiserAdCost", .loaded)] {
            let transport = ScriptedTransport()
            Fixtures.scriptUsers(transport)
            Fixtures.scriptWindows(transport)
            transport.enqueue(path: Fixtures.reportPath, body: Fixtures.revenueReport(metadata: [
                "currencyCode": "EUR",
                "schemaRestrictionResponse": ["activeMetricRestrictions": [
                    ["metricName": metric, "restrictedMetricTypes": ["REVENUE_DATA"]]
                ]]
            ]))
            Fixtures.scriptEvents(transport)
            Fixtures.scriptRetention(transport)
            let detail = try await detail(transport)
            #expect(states(detail) == [.loaded, state, .loaded, .loaded])
            #expect(detail.revenue.isEmpty == (state == .notAllowed))
            #expect(detail.currency == (state == .loaded ? "EUR" : nil))
        }
    }

    @Test func dataStoredBeforeTheDetailStillReads() throws {
        let encoded = try JSONEncoder().encode(FirebaseAnalyticsData(streams: [], days: [], versions: []))
        let object = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(object["detail"] == nil)
        #expect(try JSONDecoder().decode(FirebaseAnalyticsData.self, from: encoded).detail == nil)
    }
}
