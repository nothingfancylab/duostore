import DuostoreCore
@testable import DuostoreDemo
import Foundation
import Testing

/// The sample's RevenueCat report: its figures and its days come from one series.
struct DemoRevenueCatReportTests {
    private let now = Date(timeIntervalSince1970: 1_796_119_200) // 2026-12-01T10:00:00Z

    private func report(_ range: DateRangePreset?) async throws -> SourceReport {
        try await Demo.repositories(.sample, now: now).metrics.sourceReport(
            SourceReportQuery(source: .revenueCat, range: range, app: nil, store: nil, now: now)
        )
    }

    private func number(_ figure: ReportFigure?) throws -> Double {
        guard case let .value(value)? = figure?.value else {
            Issue.record("Expected a value, got \(String(describing: figure))")
            return .nan
        }
        return value
    }

    @Test func demoRevenueCatAddsUpTheSubscriptionSeries() async throws {
        let report = try await report(nil)
        let subscriptions = try number(report.figures.first)
        #expect(subscriptions > 0)
        #expect(try abs(number(report.figures[2]) - subscriptions * 4.99) < 0.01)
        #expect(report.rows.isEmpty)
        #expect(report.figures.map(\.id) == SourceOffer.of(.revenueCat).figures)
        #expect(report.notes == [
            "RevenueCat gives these for the whole project, not per app or store",
            "Revenue is gross revenue over the last 28 days.",
            "The range applies to the daily series and to “Revenue in the range”; the other figures are RevenueCat's "
                + "current ones.",
            "Revenue in the range adds up RevenueCat's days through Dec 1, 2026, less refunds and before taxes and "
                + "store fees."
        ])
    }

    /// The daily series end on the current figures, and the range changes only the days and their revenue.
    @Test func demoRevenueCatDaysAgreeWithTheFigures() async throws {
        let week = try await report(.last7Days)
        let month = try await report(.last30Days)
        #expect(week.figures.dropLast() == month.figures.dropLast())
        for (report, count) in [(week, 7), (month, 30)] {
            #expect(report.daily.map(\.figureID) == SourceOffer.of(.revenueCat).daily)
            #expect(report.daily.allSatisfy { $0.days.count == count })
            for index in 0 ..< 3 {
                let last = try #require(report.daily[index].days.last)
                #expect(try abs(last.value - number(report.figures[index])) < 0.01)
            }
            let days = report.daily[3].days.reduce(0) { $0 + $1.value }
            #expect(try abs(days - number(report.figures.last)) < 0.01)
        }
    }
}
