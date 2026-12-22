import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = RevenueCatFixtures

/// RevenueCat's daily charts: what is asked for, how the values are read, and what becomes of a chart that is refused
/// or cannot be read. Now is 2026-12-01T10:00:00Z, so yesterday is Nov 30 and the first day asked for is Oct 31.
struct RevenueCatChartsTests {
    private static let money = ["mrr", "revenue"]

    /// A whole read with one chart's body replaced.
    private func read(_ name: String, _ body: Data) async throws -> RevenueCatChart {
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.chartPath(name), body: body)
        Fixtures.scriptSync(transport)
        let charts = try await fetch(transport)
        let index = try #require(Fixtures.chartNames.firstIndex(of: name))
        return charts[index]
    }

    private func fetch(_ transport: ScriptedTransport) async throws -> [RevenueCatChart] {
        let connector = try RevenueCatConnector(
            secret: Fixtures.secret(), transport: transport, now: { Date(timeIntervalSince1970: 1_796_119_200) }
        )
        let metrics = try #require(try await connector.fetch { _ in }.subscriptions)
        // Whatever the charts do, the overview's figures stay.
        #expect(metrics.metrics.map(\.id) == Fixtures.metrics.map(\.id))
        return try #require(metrics.charts).charts
    }

    private static func day(_ day: Int, _ value: Double) -> DayValue {
        DayValue(day: Fixtures.day(day), value: value)
    }

    private static func measures(_ names: [Any]) -> [[String: Any]] {
        names.map { ["display_name": $0, "unit": "#"] }
    }

    // MARK: - Requests

    @Test func aSyncAsksForTheDaysOfTheFourCharts() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(transport)
        let charts = try await fetch(transport)

        let requests = transport.requests.dropFirst(2)
        #expect(requests.map { $0.url?.path } == Fixtures.chartNames.map { Fixtures.chartPath($0) })
        for request in requests {
            #expect(request.httpMethod == "GET")
            #expect(request.url?.host() == "api.revenuecat.com")
            let url = try #require(request.url)
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            #expect(Dictionary(items.map { ($0.name, $0.value) }, uniquingKeysWith: { first, _ in first }) == [
                "start_date": "2026-10-31", "end_date": "2026-12-01", "resolution": "0", "currency": "USD"
            ])
        }
        #expect(transport.unscriptedRequests.isEmpty)
        #expect(charts == [
            RevenueCatChart(id: "active_subscriptions", state: .loaded, days: [Self.day(29, 338), Self.day(30, 340)]),
            RevenueCatChart(id: "active_trials", state: .loaded, days: [Self.day(29, 11), Self.day(30, 12)]),
            RevenueCatChart(id: "mrr", state: .loaded, days: [Self.day(29, 1240), Self.day(30, 1250)]),
            RevenueCatChart(id: "revenue", state: .loaded, days: [Self.day(29, 100), Self.day(30, 150.5)])
        ])
    }

    // MARK: - Values

    @Test func bothLayoutsAreReadInAnyOrderAndAtAnyTimeOfTheDay() async throws {
        let expected = [Self.day(28, 7), Self.day(29, 0), Self.day(30, 9.5)]
        let arrays = try await read("actives", Fixtures.chart([
            [Fixtures.seconds(30, hour: 23), 9.5, 1], [Fixtures.seconds(28, hour: 5), 7, 1], [
                Fixtures.seconds(29),
                0,
                1
            ]
        ]))
        #expect(arrays.state == .loaded)
        #expect(arrays.days == expected)
        let objects = try await read("actives", Fixtures.chart([
            ["cohort": Fixtures.seconds(30, hour: 23), "value": 9.5],
            Fixtures.point(28, 7), Fixtures.point(28, 1, measure: 1), Fixtures.point(29, 0)
        ]))
        #expect(objects.state == .loaded)
        #expect(objects.days == expected)
        #expect(objects.incomplete.isEmpty)
    }

    /// The answer is the same whether RevenueCat counts the end date in or not, and days before the start are left out.
    @Test func onlyTheDaysFromTheStartToYesterdayAreKept() async throws {
        let first = Fixtures.point(0, 3)
        let exclusive = try await read("actives", Fixtures.chart([first, Fixtures.point(30, 5)]))
        let inclusive = try await read("actives", Fixtures.chart([
            Fixtures.point(-1, 2), first, Fixtures.point(30, 5), Fixtures.point(31, 6, incomplete: true)
        ]))
        #expect(exclusive.days == [Self.day(0, 3), Self.day(30, 5)])
        #expect(inclusive == exclusive)
    }

    @Test func aNullValueLeavesTheDayOut() async throws {
        let objects = try await read("actives", Fixtures.chart([Fixtures.point(29, NSNull()), Fixtures.point(30, 5)]))
        #expect(objects.state == .loaded)
        #expect(objects.days == [Self.day(30, 5)])
        let arrays = try await read(
            "actives",
            Fixtures.chart([[Fixtures.seconds(29), NSNull()], [Fixtures.seconds(30), 5]])
        )
        #expect(arrays.state == .loaded)
        #expect(arrays.days == [Self.day(30, 5)])
    }

    @Test func anEmptyChartIsLoadedWithoutDays() async throws {
        let chart = try await read("actives", Fixtures.chart([]))
        #expect(chart == RevenueCatChart(id: "active_subscriptions", state: .loaded))
    }

    /// Such an answer has the figure and days Duostore asked for, so it was read.
    @Test func anAnswerWithOnlyNullsOrOnlyTodayIsLoadedWithoutDays() async throws {
        for values in [[Fixtures.point(29, NSNull()), Fixtures.point(30, NSNull())], [Fixtures.point(31, 5)]] {
            let chart = try await read("actives", Fixtures.chart(values))
            #expect(chart == RevenueCatChart(id: "active_subscriptions", state: .loaded))
        }
    }

    @Test func anIncompleteDayKeepsItsValueAndIsNamed() async throws {
        let chart = try await read("actives", Fixtures.chart([
            Fixtures.point(28, 7), Fixtures.point(28, 1, measure: 1, incomplete: true),
            Fixtures.point(30, 5, incomplete: true)
        ]))
        #expect(chart.days == [Self.day(28, 7), Self.day(30, 5)])
        #expect(chart.incomplete == [Fixtures.day(30)])
    }

    @Test func anAnswerOfAnotherShapeIsUnreadable() async throws {
        let good = Fixtures.point(30, 5)
        let bodies: [(String, Data)] = [
            ("not JSON", Data("secret detail".utf8)),
            ("no values", Fixtures.data(["resolution": "day"])),
            ("a week", Fixtures.chart([good], resolution: "week")),
            ("text", Fixtures.chart([good, "5"])),
            ("a number", Fixtures.chart([good, 5])),
            ("an empty array", Fixtures.chart([good, [Any]()])),
            ("only a time", Fixtures.chart([good, [Fixtures.seconds(29)]])),
            ("no time", Fixtures.chart([good, [NSNull(), 5]])),
            ("a value as text", Fixtures.chart([good, [Fixtures.seconds(29), "5"]])),
            ("a value as a Boolean", Fixtures.chart([good, [Fixtures.seconds(29), true]])),
            ("an object without a time", Fixtures.chart([good, ["measure": 0, "value": 5]])),
            ("an object without a value", Fixtures.chart([good, ["cohort": Fixtures.seconds(29), "measure": 0]])),
            ("an object's value as text", Fixtures.chart([good, Fixtures.point(29, "5")])),
            ("a day twice", Fixtures.chart([good, ["cohort": Fixtures.seconds(30, hour: 1), "value": 6]])),
            ("a day twice, once null", Fixtures.chart([good, Fixtures.point(30, NSNull())])),
            ("a day twice in arrays", Fixtures.chart([[Fixtures.seconds(29), 1], [Fixtures.seconds(29), 1]])),
            ("a day twice before the first day", Fixtures.chart([good, Fixtures.point(-1, 1), Fixtures.point(-1, 2)])),
            ("today twice", Fixtures.chart([good, Fixtures.point(31, 1), Fixtures.point(31, 2)])),
            (
                "only another measure",
                Fixtures.chart([Fixtures.point(29, 5, measure: 1), Fixtures.point(30, 5, measure: 1)])
            ),
            (
                "times in milliseconds",
                Fixtures.chart([29, 30].map { ["cohort": Fixtures.seconds($0) * 1000, "value": 5] })
            ),
            ("milliseconds in arrays", Fixtures.chart([29, 30].map { [Fixtures.seconds($0) * 1000, 5] })),
            ("only days before the first", Fixtures.chart([Fixtures.point(-2, 5), Fixtures.point(-1, 5)])),
            ("a value past any number", Data("""
            {"resolution": "day", "values": [[\(Fixtures.seconds(29)), 1e999]]}
            """.utf8))
        ]
        for (name, body) in bodies {
            #expect(
                try await read("actives", body) == RevenueCatChart(id: "active_subscriptions", state: .unreadable),
                "\(name)"
            )
        }
    }

    @Test func amountsInAnotherCurrencyAreUnreadable() async throws {
        for name in Self.money {
            #expect(try await read(name, Fixtures.chart([Fixtures.point(30, 5)], currency: "EUR")).state == .unreadable)
            #expect(try await read(name, Fixtures.chart([Fixtures.point(30, 5)])).state == .loaded)
        }
        #expect(try await read("trials", Fixtures.chart([Fixtures.point(30, 5)], currency: "EUR")).state == .loaded)
    }

    // MARK: - The measure

    /// A count of transactions is never shown as money.
    @Test func revenueIsTheMeasureNamedRevenue() async throws {
        let measures = Self.measures(["Transactions", "revenue"])
        let objects = try await read("revenue", Fixtures.chart(
            [Fixtures.point(30, 12, measure: 0), Fixtures.point(30, 150.5, measure: 1)], measures: measures
        ))
        #expect(objects.days == [Self.day(30, 150.5)])
        let arrays = try await read("revenue", Fixtures.chart([[Fixtures.seconds(30), 12, 150.5]], measures: measures))
        #expect(arrays.days == [Self.day(30, 150.5)])
        // The measure is named, but the values do not have it.
        let short = try await read("revenue", Fixtures.chart([[Fixtures.seconds(30), 12]], measures: measures))
        #expect(short.state == .unreadable)
        for values in [[Fixtures.point(30, 12)], [["cohort": Fixtures.seconds(30), "value": 12]]] {
            let other = try await read("revenue", Fixtures.chart(values, measures: measures))
            #expect(other == RevenueCatChart(id: "revenue", state: .unreadable))
        }
        // The other charts have the figure first, whatever the names.
        let trials = try await read("trials", Fixtures.chart([[Fixtures.seconds(30), 12, 3]], measures: measures))
        #expect(trials.days == [Self.day(30, 12)])
    }

    @Test func revenueWithoutOneMeasureOfThatNameIsUnreadable() async throws {
        let values = [[Fixtures.seconds(30), 12, 150.5]]
        for names in [["Transactions", "Amount"], ["Revenue", "Revenue"], ["Transactions", NSNull()]] as [[Any]] {
            let chart = try await read("revenue", Fixtures.chart(values, measures: Self.measures(names)))
            #expect(chart == RevenueCatChart(id: "revenue", state: .unreadable), "\(names)")
        }
    }

    /// Without names nothing tells the money from the count, so several measures are not guessed at.
    @Test func revenueWithSeveralUnnamedMeasuresIsUnreadable() async throws {
        let one: [Any] = [[Fixtures.seconds(30), 12]]
        let array: [Any] = [[Fixtures.seconds(30), 12, 150.5]]
        let objects: [Any] = [Fixtures.point(30, 12), Fixtures.point(30, 150.5, measure: 1)]
        let several: [Any] = [[["id": "a"], ["id": "b"]], Self.measures([1, NSNull()])]
        let bodies = several.map { Fixtures.chart(one, measures: $0) }
            + [NSNull(), [Any](), [["id": "a"]]].flatMap { (measures: Any) in
                [Fixtures.chart(array, measures: measures), Fixtures.chart(objects, measures: measures)]
            }
        for (index, body) in bodies.enumerated() {
            #expect(try await read("revenue", body) == RevenueCatChart(id: "revenue", state: .unreadable), "\(index)")
        }
        // The other charts have the figure first.
        for values in [array, objects] {
            #expect(try await read("mrr", Fixtures.chart(values)).days == [Self.day(30, 12)])
        }
    }

    @Test func revenueWithOneUnnamedMeasureIsTaken() async throws {
        for measures in [NSNull(), [Any](), [["id": "a"]]] as [Any] {
            for value in [[Fixtures.seconds(30), 150.5], Fixtures.point(30, 150.5)] as [Any] {
                let chart = try await read("revenue", Fixtures.chart([value], measures: measures))
                #expect(chart.days == [Self.day(30, 150.5)], "\(measures)")
            }
        }
    }

    // MARK: - Refused and unreadable

    @Test func oneRefusalStandsForAllCharts() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(transport, failingCharts: ["actives": 403])
        let charts = try await fetch(transport)
        #expect(transport.requests.count == 3)
        #expect(charts == ["active_subscriptions", "active_trials", "mrr", "revenue"].map {
            RevenueCatChart(id: $0, state: .notAllowed)
        })
    }

    @Test(arguments: [400, 404, 423, 500, 503])
    func oneUnreadableChartKeepsTheOthers(status: Int) async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(transport, failingCharts: ["trials": status])
        let charts = try await fetch(transport)
        #expect(charts.map(\.state) == [.loaded, .unreadable, .loaded, .loaded])
        #expect(charts.map(\.days.count) == [2, 0, 2, 2])
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aRateLimitOrARefusedKeyStopsTheSync() async {
        for (status, error) in [(429, SourceError.rateLimited(retryAfter: nil)), (401, .unauthorized)] {
            let transport = ScriptedTransport()
            Fixtures.scriptSync(transport, failingCharts: ["mrr": status])
            await #expect(throws: error) { try await fetch(transport) }
        }
    }
}
