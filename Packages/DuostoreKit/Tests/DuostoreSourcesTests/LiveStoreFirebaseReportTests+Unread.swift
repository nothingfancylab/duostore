import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// The Firebase Analytics report without its detail, or without one section of it.
extension LiveStoreFirebaseReportTests {
    @Test func dataStoredBeforeTheDetailWaitsForTheNextSync() async throws {
        let encoded = try JSONEncoder().encode(Self.data(nil))
        let stored = try JSONDecoder().decode(FirebaseAnalyticsData.self, from: encoded)
        let report = try await report(stored, by: .event)
        base.expectOffer(report)
        let ids = Self.windowFigures + Self.retentionFigures + Self.revenueFigures
        try expect(report.figures, ids, Self.waiting)
        try expect(#require(report.rows.first).figures, ids, Self.waiting)
        #expect(try value(report.figures, "sessions") == .value(18))
        #expect(try base.series(report, "revenue").isEmpty)
        #expect(report.breakdown == BreakdownTable(.event, unread: .waiting("Waiting for the next sync")))
        #expect(report.notes == Self.alwaysNotes)
    }

    @Test func aWindowForAnotherLastDayWaitsForTheNextSync() async throws {
        let report = try await report(Self.data(Self.detail), by: .event, on: Base.day(12, 5))
        try expect(report.figures, Self.windowFigures, Self.waiting)
        try expect(report.rows[0].figures, Self.windowFigures, Self.waiting)
        #expect(report.breakdown == BreakdownTable(.event, unread: .waiting("Waiting for the next sync")))
        // Neither depends on the range's last day.
        #expect(try value(report.figures, "retentionDay1") == .value(0.4))
        #expect(try value(report.figures, "revenue") == .value(7.5))
        #expect(report.notes == Self.alwaysNotes)
    }

    @Test func onTheFirstOfTheMonthThisMonthWaits() async throws {
        var detail = Self.detail
        detail.lastDay = Base.day(11, 30)
        let report = try await report(Self.data(detail), by: .event, on: Base.day(12, 1))
        try expect(report.figures, Self.windowFigures, .waiting(LiveStore.noDayYet))
        #expect(report.breakdown == BreakdownTable(.event, unread: .waiting(LiveStore.noDayYet)))
        #expect(try value(report.figures, "retentionDay1") == .value(0.4))
    }

    /// A section with the figures that need it, and how to make it fail.
    private struct Section: Sendable {
        let name: String
        let figures: [String]
        let fail: @Sendable (inout FirebaseDetail, ReadState) -> Void
    }

    private static let sections = [
        Section(name: "user and crash figures", figures: windowFigures) {
            $0.windows = []
            $0.windowsState = $1
        },
        Section(name: "revenue", figures: revenueFigures) {
            $0.revenue = []
            $0.currency = nil
            $0.revenueState = $1
        },
        Section(name: "retention", figures: retentionFigures) {
            $0.retention = []
            $0.retentionState = $1
        },
        Section(name: "events", figures: []) {
            $0.events = []
            $0.eventsState = $1
        }
    ]

    @Test(arguments: [
        (ReadState.notAllowed, "Google Analytics did not let Duostore read ", "."),
        (.unreadable, "Google Analytics' ", " could not be read this time. Duostore tries again at the next sync.")
    ])
    func aSectionThatCouldNotBeReadSaysWhyAndLeavesTheOthers(
        _ state: ReadState, _ start: String, _ end: String
    ) async throws {
        let read = try await report(Self.data(Self.detail), by: .event)
        for section in Self.sections {
            var detail = Self.detail
            section.fail(&detail, state)
            let report = try await report(Self.data(detail), by: .event)
            base.expectOffer(report)
            for figures in [report.figures, report.rows[0].figures] {
                try expect(figures, section.figures, Self.absent)
            }
            let others = { (report: SourceReport) in report.figures.filter { !section.figures.contains($0.id) } }
            #expect(others(report) == others(read), "\(section.name)")
            let note = start + section.name + end
            #expect(report.notes.contains(note), "\(section.name)")
            #expect(report.notes.contains(Self.crashNote) == (section.name != "user and crash figures"))
            if section.name == "events" {
                #expect(report.breakdown == BreakdownTable(.event, unread: .notAvailable(from: .firebaseAnalytics)))
                // Without the breakdown nothing in the report needs the events.
                #expect(try await !self.report(Self.data(detail)).notes.contains(note))
            } else {
                #expect(report.breakdown == read.breakdown)
            }
        }
    }
}
