import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// Google Play's crash and ANR rates in its report. The last 7 days on Dec 20 are Dec 13–19; Kiln's rates go
/// through Dec 18.
extension LiveStoreStoreReportTests {
    private static let absent = Availability<Double>.notAvailable(from: .googlePlay)
    private static let rateIDs = ["crashRate", "anrRate"]
    private static let noTotal = "Crash and ANR rates cannot be added up; see each app's row."
    private static let refused = "To read crash and ANR rates, enable the Google Play Developer Reporting API in the "
        + "service account's Google Cloud project, and give the service account “View app information” for the app."
    private static let unread = "Google Play's crash and ANR rates could not be read this time. Duostore tries again "
        + "at the next sync."
    private static let noneForSome = "Google Play gave no crash or ANR rate for some apps; it can leave out an app "
        + "with too few users."
    private static let noneForOne = "Google Play gave no crash or ANR rate for this app; it can leave out an app "
        + "with too few users."

    private static let kilnVitals = PlayVitalsApp(app: kilnPackage, state: .loaded, rows: [
        // Before the range.
        PlayVitalsRow(day: day(12, 10), crashRate: 0.5, crashRate28Day: 0.4, anrRate: 0.3, anrRate28Day: 0.004),
        PlayVitalsRow(day: day(12, 13), crashRate: 0.02, crashRate28Day: 0.011, anrRate: 0),
        PlayVitalsRow(day: day(12, 15), anrRate: 0.003),
        PlayVitalsRow(day: day(12, 17), crashRate: 0.01, crashRate28Day: 0.012),
        PlayVitalsRow(day: day(12, 18), crashRate: 0.03)
    ])
    private static let emberVitals = PlayVitalsApp(app: emberPackage, state: .loaded, rows: [
        PlayVitalsRow(day: day(12, 18), crashRate: 0.2, crashRate28Day: 0.1, anrRate: 0.02, anrRate28Day: 0.01)
    ])

    private func vitalsReport(
        _ vitals: PlayVitals?, app: AppID? = nil, sales: GooglePlaySales? = nil, now: Date = at(12, 20)
    ) async throws -> SourceReport {
        try await playStore(sales: sales, vitals: vitals).sourceReport(query(.googlePlay, now, app: app))
    }

    private func vitals(_ apps: PlayVitalsApp...) -> PlayVitals {
        PlayVitals(apps: apps)
    }

    private func rates(_ figures: [ReportFigure]) -> [Availability<Double>?] {
        Self.rateIDs.map { id in figures.first { $0.id == id }?.value }
    }

    private func vitalsNotes(_ report: SourceReport) -> [String] {
        report.notes
            .filter { [Self.noTotal, Self.refused, Self.unread, Self.noneForSome, Self.noneForOne].contains($0) }
    }

    @Test func oneAppHasItsNewest28DayRatesAndEachDaysOwn() async throws {
        let report = try await vitalsReport(vitals(Self.kilnVitals, Self.emberVitals), app: Self.kiln)
        #expect(report.figures.map(\.id) == SourceOffer.of(.googlePlay).figures)
        #expect(report.daily.map(\.figureID) == SourceOffer.of(.googlePlay).daily)
        let crash = try figure(report, "crashRate"), anr = try figure(report, "anrRate")
        #expect(crash == ReportFigure(
            id: "crashRate",
            title: "Crash rate, 28 days",
            unit: .fraction,
            value: .value(0.012)
        ))
        // The newest one Google gave is before the range.
        #expect(anr == ReportFigure(id: "anrRate", title: "ANR rate, 28 days", unit: .fraction, value: .value(0.004)))
        // A day without a rate is left out, never 0; Google's own 0 stays.
        #expect(try series(report, "crashRate") == [
            DayValue(day: Self.day(12, 13), value: 0.02), DayValue(day: Self.day(12, 17), value: 0.01),
            DayValue(day: Self.day(12, 18), value: 0.03)
        ])
        #expect(try series(report, "anrRate") == [
            DayValue(day: Self.day(12, 13), value: 0), DayValue(day: Self.day(12, 15), value: 0.003)
        ])
        #expect(rates(report.rows[0].figures) == [.value(0.012), .value(0.004)])
        #expect(vitalsNotes(report).isEmpty)
    }

    @Test func theRatesDoNotDependOnTheRangeOrTheReportsAddress() async throws {
        // Dec 23–29: no day of the range has a rate.
        let later = try await vitalsReport(vitals(Self.kilnVitals), app: Self.kiln, now: Self.at(12, 30))
        #expect(rates(later.figures) == [.value(0.012), .value(0.004)])
        #expect(try series(later, "crashRate").isEmpty)
        let withMoney = try await vitalsReport(
            vitals(Self.kilnVitals), app: Self.kiln, sales: GooglePlaySales(state: .notAllowed)
        )
        #expect(rates(withMoney.figures) == [.value(0.012), .value(0.004)])
    }

    @Test func twoAppsHaveNoTotal() async throws {
        let report = try await vitalsReport(vitals(Self.kilnVitals, Self.emberVitals))
        #expect(rates(report.figures) == [Self.absent, Self.absent])
        #expect(try series(report, "crashRate").isEmpty && series(report, "anrRate").isEmpty)
        #expect(rates(report.rows[0].figures) == [.value(0.012), .value(0.004)])
        #expect(rates(report.rows[1].figures) == [.value(0.1), .value(0.01)])
        #expect(vitalsNotes(report) == [Self.noTotal])
    }

    @Test func anAppWithoutRowsIsNotAvailableAndSaysWhy() async throws {
        let empty = PlayVitalsApp(app: Self.emberPackage, state: .loaded)
        let all = try await vitalsReport(vitals(Self.kilnVitals, empty))
        #expect(rates(all.rows[1].figures) == [Self.absent, Self.absent])
        #expect(vitalsNotes(all) == [Self.noneForSome, Self.noTotal])
        let ember = try await vitalsReport(vitals(Self.kilnVitals, empty), app: Self.emberPackage)
        #expect(rates(ember.figures) == [Self.absent, Self.absent])
        #expect(vitalsNotes(ember) == [Self.noneForOne])
        // The app that has rates says nothing about the other.
        let kiln = try await vitalsReport(vitals(Self.kilnVitals, empty), app: Self.kiln)
        #expect(vitalsNotes(kiln).isEmpty)
    }

    @Test func anAppThatWasNotReadSaysWhy() async throws {
        for (state, note) in [(ReadState.notAllowed, Self.refused), (.unreadable, Self.unread)] {
            let one = vitals(Self.kilnVitals, PlayVitalsApp(app: Self.emberPackage, state: state))
            let all = try await vitalsReport(one)
            #expect(rates(all.rows[0].figures) == [.value(0.012), .value(0.004)])
            #expect(rates(all.rows[1].figures) == [Self.absent, Self.absent])
            #expect(vitalsNotes(all) == [note, Self.noTotal])
            #expect(try await vitalsNotes(vitalsReport(one, app: Self.kiln)).isEmpty)

            // Each sentence once, also when both apps have the problem; the Sources row has it too.
            let both = PlayVitals(apps: [Self.kilnPackage, Self.emberPackage]
                .map { PlayVitalsApp(app: $0, state: state) })
            #expect(try await vitalsNotes(vitalsReport(both)) == [note, Self.noTotal])
            #expect(GooglePlayConnector.notes(for: SourceSnapshot(playVitals: both)) == [note])
        }
    }

    @Test func theSourcesRowSaysNothingAboutRatesThatWereRead() {
        let read = vitals(Self.kilnVitals, PlayVitalsApp(app: Self.emberPackage, state: .loaded))
        #expect(GooglePlayConnector.notes(for: SourceSnapshot(playVitals: read)).isEmpty)
    }

    @Test func aSnapshotWithoutRatesWaitsForTheNextSync() async throws {
        let waiting = Availability<Double>.waiting("Waiting for the next sync")
        for sales in [nil, GooglePlaySales(state: .loaded)] {
            for app in [nil, Self.kiln] {
                let report = try await vitalsReport(nil, app: app, sales: sales)
                #expect(rates(report.figures) == [waiting, waiting])
                #expect(rates(report.rows[0].figures) == [waiting, waiting])
                #expect(vitalsNotes(report).isEmpty)
            }
        }
        // An app Google Play does not have waits for nothing.
        let loom = try await vitalsReport(vitals(Self.kilnVitals), app: AppID(rawValue: "6400000102"))
        #expect(rates(loom.figures) == [Self.absent, Self.absent])
        #expect(vitalsNotes(loom).isEmpty)
    }

    @Test func aSnapshotStoredBeforeTheRatesStillReads() throws {
        let snapshot = SourceSnapshot(playVitals: vitals(Self.kilnVitals))
        let data = try JSONEncoder().encode(snapshot)
        #expect(try JSONDecoder().decode(SourceSnapshot.self, from: data) == snapshot)
        var stored = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(stored.removeValue(forKey: "playVitals") != nil)
        let old = try JSONDecoder().decode(
            SourceSnapshot.self, from: JSONSerialization.data(withJSONObject: stored)
        )
        #expect(old.playVitals == nil)
    }
}
