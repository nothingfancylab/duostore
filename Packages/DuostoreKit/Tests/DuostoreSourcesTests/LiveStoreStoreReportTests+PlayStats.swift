import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// Google Play's installs, ratings and crash counts in its report. The last 7 days on Dec 20 are Dec 13–19; both
/// apps' installs go through Dec 16 and Kiln's crashes through Dec 15.
extension LiveStoreStoreReportTests {
    private static let absent = Availability<Double>.notAvailable(from: .googlePlay)
    private static let notPosted = Availability<Double>.waiting("Google Play has not posted these days yet")
    private static let statsIDs = ["installs", "uninstalls", "userInstalls", "activeDevices", "rating", "crashes",
                                   "anrs"]

    /// `counts`: installs, uninstalls, active devices, user installs.
    private static func installs(_ app: AppID, _ day: Date, _ key: String, _ counts: [Double?]) -> PlayStatsRow {
        PlayStatsRow(day: day, app: app, key: key, installs: counts[0] ?? 0, uninstalls: counts[1],
                     activeDevices: counts[2], userInstalls: counts[3])
    }

    private static func rating(_ app: AppID, _ day: Date, _ key: String, _ total: Double?) -> PlayRatingRow {
        PlayRatingRow(day: day, app: app, key: key, total: total)
    }

    private static let countryInstalls = [
        // Before the range.
        installs(kilnPackage, day(12, 10), "DE", [100, 100, 39, 100]),
        installs(kilnPackage, day(12, 13), "DE", [5, 1, 40, 4]),
        installs(kilnPackage, day(12, 13), "US", [2, 0, 10, 2]),
        installs(kilnPackage, day(12, 14), "DE", [0, 0, 41, 0]),
        installs(kilnPackage, day(12, 16), "DE", [3, 2, 42, 3]),
        installs(kilnPackage, day(12, 16), "", [1, 0, 11, 1]),
        installs(emberPackage, day(12, 13), "DE", [0, 0, 19, 0]),
        installs(emberPackage, day(12, 14), "DE", [4, 1, 20, 4]),
        installs(emberPackage, day(12, 16), "DE", [1, 0, 21, 1])
    ]

    private static func stats() -> PlayStats {
        PlayStats(
            installs: PlayStatsTable(apps: [emberPackage, kilnPackage], rows: countryInstalls),
            versionInstalls: PlayStatsTable(apps: [emberPackage, kilnPackage], rows: [
                installs(kilnPackage, day(12, 13), "211", [5, 1, 50, 4]),
                installs(kilnPackage, day(12, 16), "212", [6, 2, 53, 6]),
                installs(emberPackage, day(12, 16), "9", [5, 1, 21, 5])
            ]),
            ratings: PlayStatsTable(apps: [kilnPackage], rows: [rating(kilnPackage, day(12, 15), "", 4.4)]),
            countryRatings: PlayStatsTable(apps: [emberPackage, kilnPackage], rows: [
                rating(emberPackage, day(12, 15), "DE", 2), rating(kilnPackage, day(12, 15), "DE", 4.7)
            ]),
            crashes: PlayStatsTable(apps: [kilnPackage], rows: [
                PlayCrashRow(day: day(12, 10), app: kilnPackage, version: "212", crashes: 50, anrs: 50),
                PlayCrashRow(day: day(12, 14), app: kilnPackage, version: "212", crashes: 3, anrs: 1),
                PlayCrashRow(day: day(12, 15), app: kilnPackage, version: "210", crashes: 1, anrs: 0)
            ])
        )
    }

    /// Ember's installs go only through Dec 14, Kiln's through Dec 16.
    private static func emberBehind() -> PlayStats {
        var stats = stats()
        stats.installs.rows.removeAll { $0.app == emberPackage && $0.day > day(12, 14) }
        return stats
    }

    /// `day` is nil when an app's file has no row at all.
    private static func behindNote(_ day: String?) -> String {
        "Google Play has posted some apps' installs only through an earlier day\(day.map { " (\($0))" } ?? ""), so "
            + "totals and the newest days are lower than they will be."
    }

    private static func isBehind(_ report: SourceReport) -> Bool {
        report.notes.contains { $0.hasPrefix("Google Play has posted some apps") }
    }

    private func statsReport(
        _ stats: PlayStats? = stats(), app: AppID? = nil, breakdown: ReportBreakdown? = nil,
        range: DateRangePreset = .last7Days, now: Date = at(12, 20)
    ) async throws -> SourceReport {
        try await playStore(stats: stats).sourceReport(SourceReportQuery(
            source: .googlePlay, range: range, app: app, store: nil, breakdown: breakdown, now: now
        ))
    }

    private func values(_ figures: [ReportFigure], _ ids: [String]) -> [Availability<Double>?] {
        ids.map { id in figures.first { $0.id == id }?.value }
    }

    // MARK: - Figures

    @Test func playInstallsAreAddedUpOverTheDaysGoogleHasPosted() async throws {
        let report = try await statsReport()
        #expect(report.figures.map(\.id) == SourceOffer.of(.googlePlay).figures)
        #expect(report.daily.map(\.figureID) == SourceOffer.of(.googlePlay).daily)
        #expect(values(report.figures, ["installs", "uninstalls", "userInstalls"])
            == [.value(16), .value(4), .value(15)])
        // The last posted day's, never a sum of days.
        #expect(try figure(report, "activeDevices").value == .value(74))
        #expect(values(report.figures, ["crashes", "anrs"]) == [.value(4), .value(1)])

        #expect(try series(report, "installs") == [
            DayValue(day: Self.day(12, 13), value: 7), DayValue(day: Self.day(12, 14), value: 4),
            DayValue(day: Self.day(12, 15), value: 0), DayValue(day: Self.day(12, 16), value: 5)
        ])
        // No device count for Dec 15, so none is shown.
        #expect(try series(report, "activeDevices") == [
            DayValue(day: Self.day(12, 13), value: 69), DayValue(day: Self.day(12, 14), value: 61),
            DayValue(day: Self.day(12, 16), value: 74)
        ])
        #expect(try series(report, "crashes") == [
            DayValue(day: Self.day(12, 13), value: 0), DayValue(day: Self.day(12, 14), value: 3),
            DayValue(day: Self.day(12, 15), value: 1)
        ])

        #expect(report.rows.map(\.sourceID) == [Self.kilnPackage.rawValue, Self.emberPackage.rawValue])
        #expect(values(report.rows[0].figures, Self.statsIDs)
            == [.value(11), .value(3), .value(10), .value(53), .value(4.4), .value(4), .value(1)])
        // Ember has no overview file and no crash file.
        #expect(values(report.rows[1].figures, Self.statsIDs)
            == [.value(5), .value(1), .value(5), .value(21), Self.absent, Self.absent, Self.absent])
        #expect(report.notes.contains("Installs are read through Dec 16, 2026; Google posts them 3 to 7 days late."))
    }

    @Test func playInstallsLeaveTheMoneyAsItIs() async throws {
        let with = try await statsReport(), without = try await statsReport(nil)
        #expect(with.figures.prefix(2) == without.figures.prefix(2))
        #expect(with.daily.prefix(2) == without.daily.prefix(2))
        #expect(with.asOf == without.asOf)
        #expect(with.asOf == Self.day(12, 5))
    }

    @Test func playAsOfIsTheInstallsLastDayWithoutMoney() async throws {
        let report = try await playStore(sales: GooglePlaySales(state: .notAllowed), stats: Self.stats())
            .sourceReport(query(.googlePlay, Self.at(12, 20)))
        #expect(report.asOf == Self.day(12, 16))
        #expect(try figure(report, "installs").value == .value(16))
        #expect(report.notes.first == LiveStore.playNotAllowed)
    }

    @Test func aRangeAfterTheLastPostedDayWaits() async throws {
        // Dec 17–23 on Dec 24.
        let report = try await statsReport(now: Self.at(12, 24))
        #expect(values(report.figures, ["installs", "uninstalls", "userInstalls", "activeDevices", "crashes", "anrs"])
            .allSatisfy { $0 == Self.notPosted })
        #expect(try series(report, "installs").isEmpty)
        // The rating is Google's newest, whatever the range.
        #expect(try await figure(statsReport(app: Self.kiln, now: Self.at(12, 24)), "rating").value == .value(4.4))
        let table = try await statsReport(breakdown: .country, now: Self.at(12, 24)).breakdown
        #expect(table == BreakdownTable(.country, unread: .waiting("Google Play has not posted these days yet")))
        // On the 1st "this month" has no day.
        let first = try await statsReport(range: .thisMonth, now: Self.at(12, 1))
        #expect(try figure(first, "installs").value == .waiting(LiveStore.noDayYet))
    }

    @Test func aSnapshotWithoutStatisticsWaitsForTheNextSync() async throws {
        let report = try await statsReport(nil, app: Self.kiln, breakdown: .version)
        #expect(values(report.figures, Self.statsIDs).allSatisfy { $0 == .waiting("Waiting for the next sync") })
        #expect(report.breakdown == BreakdownTable(.version, unread: .waiting("Waiting for the next sync")))
    }

    @Test func aKindThatWasNotReadLeavesTheOthersAndSaysWhy() async throws {
        var stats = Self.stats()
        (stats.installs, stats.versionInstalls, stats.installsState) = (.init(), .init(), .notAllowed)
        let refused = try await statsReport(stats, app: Self.kiln, breakdown: .country)
        #expect(values(refused.figures, Self.statsIDs) == [
            Self.absent, Self.absent, Self.absent, Self.absent, .value(4.4), .value(4), .value(1)
        ])
        #expect(refused.notes.contains(LiveStore.playStatsNotAllowed))
        #expect(!refused.notes.contains { $0.hasPrefix("Installs are read through") })
        #expect(refused.breakdown == BreakdownTable(.country, unread: .notAvailable(from: .googlePlay)))

        stats = Self.stats()
        (stats.crashes, stats.crashesState) = (.init(), .unreadable)
        let unreadable = try await statsReport(stats)
        #expect(values(unreadable.figures, ["installs", "crashes", "anrs"]) == [.value(16), Self.absent, Self.absent])
        #expect(unreadable.notes.contains { $0.hasPrefix("Duostore could not read Google Play’s crash files") })
    }

    // MARK: - Missing files and columns

    @Test func appsWithoutAFileAreLeftOutOfTheTotalAndANoteSaysSo() async throws {
        let crashNote = "Google Play has no crash file for some apps, so the totals leave them out."
        let installsNote = "Google Play has no installs file for some apps, so the totals leave them out."
        let some = try await statsReport()
        #expect(some.notes.filter { $0 == crashNote }.count == 1)
        #expect(!some.notes.contains(installsNote))
        // One app: with a file nothing is left out, and without one there is no total.
        #expect(try await !statsReport(app: Self.kiln).notes.contains(crashNote))
        #expect(try await !statsReport(app: Self.emberPackage).notes.contains(crashNote))

        var stats = Self.stats()
        stats.installs.apps = [Self.kilnPackage]
        stats.installs.rows.removeAll { $0.app == Self.emberPackage }
        let report = try await statsReport(stats)
        #expect(try figure(report, "installs").value == .value(11))
        #expect(values(report.rows[1].figures, ["installs", "activeDevices"]) == [Self.absent, Self.absent])
        #expect(report.notes.contains(installsNote))

        // No app has a file: not available, never zero, and nothing is left out.
        let none = try await statsReport(PlayStats(), breakdown: .country)
        #expect(values(none.figures, Self.statsIDs).allSatisfy { $0 == Self.absent })
        #expect(none.breakdown == BreakdownTable(.country, unread: .notAvailable(from: .googlePlay)))
        #expect(!none.notes.contains(installsNote) && !none.notes.contains(crashNote))
    }

    @Test func noInstallsFileAtAllSaysWhatToCheck() async throws {
        let several = "Google Play has no installs file for these apps. If they have installs, check that the service "
            + "account has “View app information” for all apps."
        let one = "Google Play has no installs file for this app. If it has installs, check that the service account "
            + "has “View app information” for all apps."
        #expect(try await statsReport(PlayStats()).notes.filter { $0 == several }.count == 1)
        #expect(try await statsReport(PlayStats(), app: Self.kiln).notes.contains(one))
        let hint = { (report: SourceReport) in report.notes.contains { $0.contains("no installs file for th") } }
        #expect(try await !hint(statsReport()))
        // Files that were not read have their own sentence.
        for state in [ReadState.notAllowed, .unreadable] {
            #expect(try await !hint(statsReport(PlayStats(installsState: state))))
        }
    }

    // MARK: - Apps posted through different days

    @Test func eachAppGoesThroughItsOwnLastPostedDay() async throws {
        let report = try await statsReport(Self.emberBehind())
        let ids = ["installs", "uninstalls", "userInstalls", "activeDevices"]
        #expect(values(report.rows[0].figures, ids) == [.value(11), .value(3), .value(10), .value(53)])
        #expect(values(report.rows[1].figures, ids) == [.value(4), .value(1), .value(4), .value(20)])
        // The active devices of Kiln on Dec 16 and of Ember on Dec 14.
        #expect(values(report.figures, ids) == [.value(15), .value(4), .value(14), .value(73)])
        #expect(try series(report, "installs") == [
            DayValue(day: Self.day(12, 13), value: 7), DayValue(day: Self.day(12, 14), value: 4),
            DayValue(day: Self.day(12, 15), value: 0), DayValue(day: Self.day(12, 16), value: 4)
        ])
        #expect(try series(report, "activeDevices").last == DayValue(day: Self.day(12, 16), value: 53))
        #expect(report.notes.contains("Installs are read through Dec 16, 2026; Google posts them 3 to 7 days late."))
        #expect(report.notes.filter { $0 == Self.behindNote("Dec 14, 2026") }.count == 1)
        #expect(try await !Self.isBehind(statsReport()))

        let countries = try #require(try await statsReport(Self.emberBehind(), breakdown: .country).breakdown)
        #expect(values(countries.rows[0].figures, ids) == [.value(12), .value(4), .value(11), .value(62)])
    }

    @Test func anAppThatIsBehindEndsOnItsOwnDay() async throws {
        let report = try await statsReport(Self.emberBehind(), app: Self.emberPackage, breakdown: .country)
        #expect(try figure(report, "installs").value == .value(4))
        #expect(try figure(report, "activeDevices").value == .value(20))
        #expect(try series(report, "installs") == [
            DayValue(day: Self.day(12, 13), value: 0), DayValue(day: Self.day(12, 14), value: 4)
        ])
        #expect(try #require(report.breakdown).rows[0].figures.prefix(4).map(\.value)
            == [.value(4), .value(1), .value(4), .value(20)])
        #expect(report.notes.contains("Installs are read through Dec 14, 2026; Google posts them 3 to 7 days late."))
        #expect(!Self.isBehind(report))
        let noMoney = try await playStore(sales: GooglePlaySales(state: .notAllowed), stats: Self.emberBehind())
            .sourceReport(SourceReportQuery(source: .googlePlay, range: .last7Days, app: Self.emberPackage,
                                            store: nil, breakdown: nil, now: Self.at(12, 20)))
        #expect(noMoney.asOf == Self.day(12, 14))
    }

    @Test func anAppWhoseDaysOfTheRangeAreNotPostedWaits() async throws {
        // Dec 15–21 on Dec 22: Ember's last day is before it.
        let report = try await statsReport(Self.emberBehind(), now: Self.at(12, 22))
        #expect(values(report.rows[1].figures, ["installs", "uninstalls", "activeDevices"])
            .allSatisfy { $0 == Self.notPosted })
        #expect(values(report.figures, ["installs", "activeDevices"]) == [.value(4), .value(53)])

        // A file without any row.
        var stats = Self.stats()
        stats.installs.rows.removeAll { $0.app == Self.emberPackage }
        let all = try await statsReport(stats)
        #expect(values(all.rows[1].figures, ["installs", "uninstalls", "userInstalls", "activeDevices"])
            .allSatisfy { $0 == Self.notPosted })
        #expect(try figure(all, "installs").value == .value(11))
        // Ember is behind too, but has no last day to name.
        #expect(all.notes.filter { $0 == Self.behindNote(nil) }.count == 1)
        let ember = try await statsReport(stats, app: Self.emberPackage, breakdown: .country)
        #expect(try figure(ember, "installs").value == Self.notPosted)
        #expect(try series(ember, "installs").isEmpty)
        #expect(ember.breakdown == BreakdownTable(.country, unread: .waiting(LiveStore.playDaysNotPosted)))
        #expect(!ember.notes.contains { $0.hasPrefix("Installs are read through") })
        #expect(!Self.isBehind(ember))
        // No app has a row: none is behind another.
        stats.installs.rows = []
        #expect(try await !Self.isBehind(statsReport(stats)))
    }

    @Test func crashesGoThroughEachAppsOwnDayToo() async throws {
        var stats = Self.stats()
        stats.crashes.apps.append(Self.emberPackage)
        stats.crashes.rows.append(
            PlayCrashRow(day: Self.day(12, 13), app: Self.emberPackage, version: "9", crashes: 2, anrs: 0)
        )
        let report = try await statsReport(stats)
        #expect(try figure(report, "crashes").value == .value(6))
        // A crash file can have rows only for days with crashes, so an earlier end does not mean it is behind.
        #expect(!Self.isBehind(report))
        let ember = try await statsReport(stats, app: Self.emberPackage)
        #expect(try series(ember, "crashes") == [DayValue(day: Self.day(12, 13), value: 2)])
    }

    @Test func aMissingColumnTakesOnlyItsOwnFigure() async throws {
        var stats = Self.stats()
        stats.installs.rows.append(Self.installs(Self.kilnPackage, Self.day(12, 14), "FR", [1, nil, 5, 1]))
        let report = try await statsReport(stats)
        #expect(values(report.figures, ["installs", "uninstalls", "userInstalls", "activeDevices"])
            == [.value(17), Self.absent, .value(16), .value(74)])
        // Ember's rows all have it.
        #expect(values(report.rows[1].figures, ["uninstalls"]) == [.value(1)])
    }

    // MARK: - Rating

    @Test func playRatingIsTheOverviewFilesForOneApp() async throws {
        let note = "Google Play's files give no overall rating here; the country breakdown has each country's."
        let kiln = try await statsReport(app: Self.kiln)
        #expect(try figure(kiln, "rating").value == .value(4.4))
        #expect(!kiln.notes.contains(note))
        let ember = try await statsReport(app: Self.emberPackage)
        #expect(try figure(ember, "rating").value == Self.absent)
        #expect(ember.notes.contains(note))
        // Ratings of several apps cannot be averaged.
        let all = try await statsReport()
        #expect(try figure(all, "rating").value == Self.absent)
        #expect(!all.notes.contains(note))
    }

    // MARK: - Breakdowns

    @Test func playCountriesAreSortedByInstalls() async throws {
        let ids = ["installs", "uninstalls", "userInstalls", "activeDevices", "rating"]
        let all = try #require(try await statsReport(breakdown: .country).breakdown)
        #expect(all.rows.map(\.label) == ["Germany", "United States", "Unknown"])
        #expect(all.rows.allSatisfy { $0.figures.map(\.id) == ids })
        #expect(all.rows[0].figures.map(\.value)
            == [.value(13), .value(4), .value(12), .value(63), Self.absent])
        // No row on the last posted day: no device count, not zero.
        #expect(all.rows[1].figures.map(\.value) == [.value(2), .value(0), .value(2), Self.absent, Self.absent])

        let kiln = try #require(try await statsReport(app: Self.kiln, breakdown: .country).breakdown)
        #expect(kiln.rows.map { $0.figures.last?.value } == [.value(4.7), Self.absent, Self.absent])
    }

    @Test func playVersionsHaveInstallsAndCrashes() async throws {
        let table = try #require(try await statsReport(app: Self.kiln, breakdown: .version).breakdown)
        #expect(table.rows.map(\.key) == ["212", "211", "210"])
        #expect(table.rows.map(\.label) == ["212", "211", "210"])
        let ids = ["installs", "uninstalls", "userInstalls", "activeDevices", "crashes", "anrs"]
        #expect(table.rows.allSatisfy { $0.figures.map(\.id) == ids })
        #expect(table.rows[0].figures.map(\.value)
            == [.value(6), .value(2), .value(6), .value(53), .value(3), .value(1)])
        // 211 is only in the installs file, 210 only in the crash file.
        #expect(table.rows[1].figures.map(\.value)
            == [.value(5), .value(1), .value(4), Self.absent, Self.absent, Self.absent])
        #expect(table.rows[2].figures.map(\.value)
            == [Self.absent, Self.absent, Self.absent, Self.absent, .value(1), .value(0)])
    }

    @Test func playVersionsAreForOneApp() async throws {
        let note = "Version codes belong to one app; choose one with appId for the version breakdown."
        let all = try await statsReport(breakdown: .version)
        #expect(all.breakdown == BreakdownTable(.version, unread: .notAvailable(from: .googlePlay)))
        #expect(all.notes.filter { $0 == note }.count == 1)
        #expect(try await !statsReport(app: Self.kiln, breakdown: .version).notes.contains(note))
        #expect(try await !statsReport(breakdown: .country).notes.contains(note))
    }
}
