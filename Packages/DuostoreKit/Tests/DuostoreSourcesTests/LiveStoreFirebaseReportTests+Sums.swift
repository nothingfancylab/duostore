import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// What the Firebase Analytics report does add up: revenue and the events' counts, and where its series end.
extension LiveStoreFirebaseReportTests {
    // MARK: - Revenue

    @Test func revenueIsAddedUpPerStreamAndDay() async throws {
        let report = try await report(Self.data(Self.detail))
        #expect(try Self.revenueFigures.map { try value(report.figures, $0) } == [.value(7.5), .value(6), .value(1.5)])
        #expect(try values(report, "revenue") == [.value(6), .value(1.5), .value(0)])
        #expect(try base.series(report, "revenue") == [4, 0, 3.5])
        #expect(try base.series(report, "purchaseRevenue") == [3, 0, 3])
        #expect(try base.series(report, "adRevenue") == [1, 0, 0.5])
        #expect(try base.figure(report.figures, "revenue").currency == "USD")
        #expect(report.figures.allSatisfy { !$0.estimated })
    }

    @Test func revenueIsConvertedLikeAnyMoney() async throws {
        var detail = Self.detail
        detail.currency = "EUR"
        let converted = try await report(Self.data(detail))
        // 6 EUR and 1.5 EUR at 1.25.
        #expect(try value(converted.figures, "purchaseRevenue") == .value(7.5))
        #expect(try value(converted.rows[0].figures, "revenue") == .value(7.5))
        #expect(try base.figure(converted.figures, "revenue").original == Money(amount: 7.5, currencyCode: "EUR"))
        #expect(try base.series(converted, "purchaseRevenue") == [3.75, 0, 3.75])

        let waiting = try await report(Self.data(detail), rates: false)
        #expect(try value(waiting.figures, "revenue") == .waiting(LiveStore.waitingForRates))
        #expect(try base.figure(waiting.figures, "revenue").original == Money(amount: 7.5, currencyCode: "EUR"))
        #expect(try base.series(waiting, "revenue").isEmpty)

        detail.currency = "XTS"
        let unlisted = try await report(Self.data(detail))
        #expect(try value(unlisted.figures, "revenue") == Self.absent)
        #expect(try unlisted.notes.contains(#require(LiveStore.unlistedNote(["XTS"]))))
    }

    @Test func theSeriesEndOnTheLastDayRead() async throws {
        // The range ends on Dec 4, a day after the last one read.
        let report = try await report(Self.data(Self.detail), on: Base.day(12, 5))
        #expect(report.asOf == Base.day(12, 3))
        #expect(report.daily.map(\.figureID) == SourceOffer.of(.firebaseAnalytics).daily)
        for series in report.daily {
            #expect(series.days.map(\.day) == (1 ... 3).map { Base.day(12, $0) }, "\(series.figureID)")
        }
        // The daily average keeps its meaning: 9 over the range's 4 days.
        #expect(try value(report.figures, "activeUsers") == .value(2.25))
    }

    // MARK: - Events

    @Test func eventsAreSortedByCountAndTheirUsersNeverAddedUp() async throws {
        let note = "An event's distinct users cannot be added up across streams; choose an app and a store to see them."
        let report = try await report(Self.data(Self.detail), by: .event)
        let table = try #require(report.breakdown)
        // Equal counts are in the order of their names.
        #expect(table.rows.map(\.key) == ["click", "purchase", "screen_view"])
        #expect(table.rows.map(\.label) == ["click", "purchase", "screen_view"])
        #expect(table.totalRows == .value(3))
        #expect(table.rows.allSatisfy { $0.figures.map(\.id) == ["eventCount", "users"] })
        #expect(try table.rows.map { try value($0.figures, "eventCount") } == [.value(60), .value(60), .value(50)])
        #expect(try table.rows.map { try value($0.figures, "users") } == [.value(1), .value(2), Self.absent])
        #expect(report.notes.contains(note))

        let kiln = try await self.report(Self.data(Self.detail), by: .event, app: Base.kiln)
        let rows = try #require(kiln.breakdown).rows
        #expect(rows.map(\.key) == ["purchase", "screen_view"])
        #expect(try rows.map { try value($0.figures, "users") } == [.value(2), .value(5)])
        #expect(!kiln.notes.contains(note))
    }

    @Test func eventsThatWereReadAndHadNoneAreZero() async throws {
        var detail = Self.detail
        detail.events = []
        let report = try await report(Self.data(detail), by: .event)
        #expect(report.breakdown == BreakdownTable(.event, sorted: []))
    }
}
