import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// The RevenueCat report: the current figures, the daily series, the revenue added up, and what the notes say. Rates:
/// 1 EUR = 1.25 USD = 0.8 GBP, so 1 USD = 0.64 GBP.
/// Dec 2 makes Nov 25 – Dec 1 the last 7 days.
struct LiveStoreRevenueCatReportTests {
    private let base = LiveStoreServiceReportTests()
    private static let rangeNote = "The range applies to the daily series and to “Revenue in the range”; the other "
        + "figures are RevenueCat's current ones."
    private static let noRevenueNote = "Duostore has no revenue from RevenueCat for the days of this range."
    private static let notAllowedNote = "To read daily charts, give the RevenueCat key the permission "
        + "charts_metrics:charts:read."
    private static let unreadableNote = "Some of RevenueCat's daily charts could not be read this time. Duostore tries "
        + "again at the next sync."
    private static let ids = ["active_subscriptions", "active_trials", "mrr", "revenue"]

    private static func sumNote(_ day: String, gaps: Bool = true) -> String {
        "Revenue in the range adds up RevenueCat's days through \(day), less refunds and before taxes and store fees"
            + (gaps ? "; days without a value are not in it." : ".")
    }

    private static func incompleteNote(_ day: String) -> String {
        "RevenueCat has not finished the days from \(day); their values can still change."
    }

    private static func day(_ month: Int, _ day: Int) -> Date {
        LiveStoreServiceReportTests.day(month, day)
    }

    /// Values of some days of November; day 31 is December 1.
    private static func chart(_ id: String, _ days: [(Int, Double)], incomplete: [Int] = []) -> RevenueCatChart {
        RevenueCatChart(id: id, state: .loaded, days: days.map {
            DayValue(day: day(11, $0.0), value: $0.1)
        }, incomplete: incomplete.map { day(11, $0) })
    }

    /// Nov 24 is before the last 7 days; Nov 28 is missing everywhere.
    private static func charts(incomplete: [Int] = [], replacing other: RevenueCatChart? = nil) -> RevenueCatCharts {
        let all = [
            chart("active_subscriptions", [(24, 90), (30, 100), (31, 101)]),
            chart("active_trials", [(24, 9), (30, 10), (31, 11)], incomplete: incomplete),
            chart("mrr", [(24, 400), (30, 500), (31, 600)]),
            chart("revenue", [(24, 1000), (25, 100), (29, -20), (30, 12.5)])
        ]
        return RevenueCatCharts(charts: all.map { $0.id == other?.id ? other ?? $0 : $0 })
    }

    private func report(
        _ charts: RevenueCatCharts?, _ range: DateRangePreset? = .last7Days, now: Date = day(12, 2),
        currency: String = "USD", rates: Bool = true
    ) async throws -> SourceReport {
        let store = LiveStore(displayCurrency: currency)
        if rates { try await store.setRates(ECBRatesParser.parse(RatesFixtures.file())) }
        await store.replace(.revenueCat, with: SourceSnapshot(subscriptions: RevenueCatMetrics(
            projectID: "proj0001", projectName: "Sample project", currency: "USD",
            metrics: [
                RevenueCatMetric(id: "active_subscriptions", name: "Active Subscriptions", value: 120, period: "P0D",
                                 updatedAt: Self.day(12, 2)),
                RevenueCatMetric(id: "revenue", name: "Revenue", value: 1000, period: "P28D", updatedAt: nil)
            ],
            charts: charts
        )))
        return try await store.sourceReport(SourceReportQuery(
            source: .revenueCat, range: range, app: nil, store: nil, now: now
        ))
    }

    private func revenueInRange(_ report: SourceReport) throws -> ReportFigure {
        try #require(report.figures.last { $0.id == "revenueInRange" })
    }

    private func days(_ report: SourceReport, _ id: String) throws -> [DayValue] {
        try #require(report.daily.first { $0.figureID == id }).days
    }

    /// The notes after those of the overview's figures.
    private func chartNotes(_ report: SourceReport) -> [String] {
        #expect(Array(report.notes.prefix(2)) == [
            LiveStore.wholeProject, "Revenue is gross revenue over the last 28 days."
        ])
        return Array(report.notes.dropFirst(2))
    }

    // MARK: - Days

    @Test func theRangeGivesItsDaysAndTheirRevenue() async throws {
        let report = try await report(Self.charts())
        base.expectOffer(report)
        let figure = try revenueInRange(report)
        #expect(figure.title == "Revenue in the range")
        #expect(figure.unit == .money)
        #expect(figure.value == .value(92.5))
        #expect(figure.currency == "USD")
        #expect(figure.original == Money(amount: 92.5, currencyCode: "USD"))
        #expect(!figure.estimated)
        #expect(try days(report, "active_subscriptions")
            == [DayValue(day: Self.day(11, 30), value: 100), DayValue(day: Self.day(12, 1), value: 101)])
        #expect(try days(report, "active_trials").map(\.value) == [10, 11])
        #expect(try days(report, "mrr").map(\.value) == [500, 600])
        #expect(try days(report, "revenue").map(\.day) == [25, 29, 30].map { Self.day(11, $0) })
        #expect(try days(report, "revenue").map(\.value) == [100, -20, 12.5])
        #expect(report.rows.isEmpty)
        // The newest day with revenue, not the newest day of the range.
        #expect(chartNotes(report) == [Self.rangeNote, Self.sumNote("Nov 30, 2026")])
        #expect(report.asOf == Self.day(12, 2))
    }

    @Test func theRangeLeavesTheCurrentFiguresAsTheyAre() async throws {
        let week = try await report(Self.charts())
        let month = try await report(Self.charts(), nil)
        #expect(week.figures.dropLast() == month.figures.dropLast())
        #expect(try revenueInRange(month).value == .value(1092.5))
        #expect(try days(month, "mrr").map(\.value) == [400, 500, 600])
    }

    @Test func moneyIsConvertedPerDayAndInTheSum() async throws {
        let report = try await report(Self.charts(), currency: "GBP")
        let figure = try revenueInRange(report)
        #expect(figure.value == .value(59.2))
        #expect(figure.currency == "GBP")
        #expect(figure.original == Money(amount: 92.5, currencyCode: "USD"))
        #expect(try days(report, "revenue").map(\.value) == [64, -12.8, 8])
        #expect(try days(report, "mrr").map(\.value) == [320, 384])
        #expect(try days(report, "active_trials").map(\.value) == [10, 11])
    }

    @Test func withoutRatesTheMoneyWaitsAndTheCountsStay() async throws {
        let report = try await report(Self.charts(), currency: "GBP", rates: false)
        let figure = try revenueInRange(report)
        #expect(figure.value == .waiting(LiveStore.waitingForRates))
        #expect(figure.original == Money(amount: 92.5, currencyCode: "USD"))
        #expect(try days(report, "revenue").isEmpty && days(report, "mrr").isEmpty)
        #expect(try days(report, "active_subscriptions").count == 2)
        #expect(chartNotes(report) == [Self.rangeNote])
    }

    // MARK: - Missing

    @Test func aSnapshotWithoutChartsWaitsForTheNextSync() async throws {
        let report = try await report(nil)
        #expect(try revenueInRange(report).value == .waiting("Waiting for the next sync"))
        #expect(report.figures.first?.value == .value(120))
        #expect(report.daily.map(\.figureID) == Self.ids)
        #expect(report.daily.allSatisfy { $0.days.isEmpty })
        #expect(chartNotes(report).isEmpty)
    }

    @Test func refusedChartsSayWhichPermissionIsMissing() async throws {
        let report = try await report(RevenueCatCharts(charts: Self.ids.map {
            RevenueCatChart(id: $0, state: .notAllowed)
        }))
        #expect(try revenueInRange(report).value == .notAvailable(from: .revenueCat))
        #expect(report.figures.first?.value == .value(120))
        #expect(report.daily.allSatisfy { $0.days.isEmpty })
        #expect(chartNotes(report) == [Self.notAllowedNote])
    }

    @Test func anUnreadableChartLeavesTheOthers() async throws {
        let revenue = try await report(Self.charts(replacing: RevenueCatChart(id: "revenue", state: .unreadable)))
        #expect(try revenueInRange(revenue).value == .notAvailable(from: .revenueCat))
        #expect(try revenueInRange(revenue).original == nil)
        #expect(try days(revenue, "revenue").isEmpty)
        #expect(try days(revenue, "mrr").count == 2)
        #expect(chartNotes(revenue) == [Self.rangeNote, Self.unreadableNote])

        let trials = try await report(Self.charts(replacing: RevenueCatChart(id: "active_trials", state: .unreadable)))
        #expect(try revenueInRange(trials).value == .value(92.5))
        #expect(chartNotes(trials) == [Self.rangeNote, Self.sumNote("Nov 30, 2026"), Self.unreadableNote])
    }

    /// A day after the newest one is not in the sum either, but "through" says that.
    @Test func theSumSaysWhenADayInItHasNoValue() async throws {
        let cases: [([Int], Bool)] = [
            (Array(25 ... 31), false), (Array(25 ... 30), false), ([25, 26, 27, 29, 30], true),
            (Array(26 ... 30), true)
        ]
        for (days, gaps) in cases {
            let report = try await report(Self.charts(replacing: Self.chart("revenue", days.map { ($0, 1) })))
            #expect(try revenueInRange(report).value == .value(Double(days.count)))
            let last = days.last == 31 ? "Dec 1, 2026" : "Nov 30, 2026"
            #expect(chartNotes(report) == [Self.rangeNote, Self.sumNote(last, gaps: gaps)], "\(days)")
        }
    }

    @Test func aRangeWithoutARevenueDayIsNotAvailableNotZero() async throws {
        let report = try await report(Self.charts(replacing: Self.chart("revenue", [(24, 1000)])))
        #expect(try revenueInRange(report).value == .notAvailable(from: .revenueCat))
        #expect(try days(report, "revenue").isEmpty)
        #expect(chartNotes(report) == [Self.rangeNote, Self.noRevenueNote])
        // A day of zero is a day.
        let zero = try await self.report(Self.charts(replacing: Self.chart("revenue", [(30, 0)])))
        #expect(try revenueInRange(zero).value == .value(0))
    }

    /// On the 1st this month has no day yet, so nothing is missing from RevenueCat.
    @Test func thisMonthOnTheFirstWaitsForADay() async throws {
        let report = try await report(Self.charts(), .thisMonth, now: Self.day(12, 1))
        #expect(try revenueInRange(report).value == .waiting(LiveStore.noDayYet))
        #expect(report.daily.allSatisfy { $0.days.isEmpty })
        #expect(chartNotes(report) == [Self.rangeNote])
    }

    // MARK: - Incomplete days

    @Test func incompleteDaysOfTheRangeAreNamedOnce() async throws {
        let some = try await report(Self.charts(
            incomplete: [31, 24, 30], replacing: Self.chart("mrr", [(31, 600)], incomplete: [31])
        ))
        #expect(chartNotes(some) == [
            Self.rangeNote, Self.sumNote("Nov 30, 2026"), Self.incompleteNote("Nov 30, 2026")
        ])
        let before = try await report(Self.charts(incomplete: [24]))
        #expect(chartNotes(before) == [Self.rangeNote, Self.sumNote("Nov 30, 2026")])
    }

    // MARK: - The current figures

    private func revenueCatStore() async throws -> LiveStore {
        let store = try await base.store()
        let earlier = Self.day(12, 1).addingTimeInterval(3600)
        let later = Self.day(12, 1).addingTimeInterval(7200)
        await store.replace(.revenueCat, with: SourceSnapshot(subscriptions: RevenueCatMetrics(
            projectID: "proj0001", projectName: "Sample project", currency: "EUR",
            metrics: [
                RevenueCatMetric(id: "active_subscriptions", name: "Active Subscriptions", value: 120, period: "P0D",
                                 updatedAt: earlier),
                RevenueCatMetric(id: "active_trials", name: "Active Trials", value: 8, period: "P0D",
                                 updatedAt: later),
                RevenueCatMetric(id: "mrr", name: "MRR", value: 400, period: "P0D", updatedAt: earlier),
                RevenueCatMetric(id: "revenue", name: "Revenue", value: 1000, period: "P28D", updatedAt: earlier)
            ]
        )))
        return store
    }

    @Test func revenueCatReportEqualsSubscriptionOverview() async throws {
        let store = try await revenueCatStore()
        let overview = try #require(await store.subscriptionOverview())
        let report = try await store.sourceReport(base.query(.revenueCat, Self.day(12, 2), nil))

        base.expectOffer(report)
        let current = report.figures.prefix(4)
        #expect(current.map(\.id) == overview.figures.map(\.id))
        #expect(current.map(\.title) == overview.figures.map(\.title))
        #expect(current.map(\.value) == overview.figures.map(\.value))
        #expect(current.map(\.currency) == overview.figures.map(\.currency))
        // 400 EUR and 1,000 EUR at 1.25.
        #expect(current.map(\.value) == [.value(120), .value(8), .value(500), .value(1250)])
        #expect(report.figures.map(\.unit) == [.count, .count, .money, .money, .money])
        #expect(try base.figure(report.figures, "mrr").original == Money(amount: 400, currencyCode: "EUR"))
        #expect(try base.figure(report.figures, "active_trials").original == nil)
        #expect(report.figures.allSatisfy { !$0.estimated })
        #expect(report.rows.isEmpty)
        #expect(report.daily.allSatisfy { $0.days.isEmpty })
        #expect(report.notes == [LiveStore.wholeProject, "Revenue is gross revenue over the last 28 days."])
        #expect(report.asOf == overview.updatedAt)
        #expect(report.asOf == Self.day(12, 1).addingTimeInterval(7200))
    }

    @Test func revenueCatReportWithoutARevenuePeriodHasNoPeriodNote() async throws {
        let store = try await base.store()
        await store.replace(.revenueCat, with: SourceSnapshot(subscriptions: RevenueCatMetrics(
            projectID: "proj0001", projectName: "Sample project", currency: "USD",
            metrics: [RevenueCatMetric(id: "active_subscriptions", name: "Active Subscriptions", value: 120,
                                       period: "P0D", updatedAt: nil)]
        )))
        let report = try await store.sourceReport(base.query(.revenueCat, Self.day(12, 2), nil))
        #expect(report.notes == [LiveStore.wholeProject])
    }

    @Test func revenueInAnUnlistedCurrencySaysWhyItHasNoValue() async throws {
        let store = try await base.store()
        await store.replace(.revenueCat, with: SourceSnapshot(subscriptions: RevenueCatMetrics(
            projectID: "proj0001", projectName: "Sample project", currency: "XTS",
            metrics: [RevenueCatMetric(id: "mrr", name: "MRR", value: 40, period: "P0D", updatedAt: nil)]
        )))
        let report = try await store.sourceReport(base.query(.revenueCat, Self.day(12, 2), nil))
        #expect(try base.figure(report.figures, "mrr").value == .notAvailable(from: .revenueCat))
        #expect(try report.notes == [LiveStore.wholeProject, #require(LiveStore.unlistedNote(["XTS"]))])
    }

    @Test func revenueCatReportRefusesAStoreFilter() async throws {
        let store = try await revenueCatStore()
        await #expect(throws: SourceReportError.unsupportedFilter(
            source: .revenueCat,
            filter: .store,
            supported: [.range]
        )) {
            try await store.sourceReport(base.query(.revenueCat, Self.day(12, 2), nil, store: .appStore))
        }
    }
}
