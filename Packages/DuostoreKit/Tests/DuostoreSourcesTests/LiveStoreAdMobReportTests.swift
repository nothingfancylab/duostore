import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// The AdMob report's detail: clicks, requests, the rates and the breakdowns, and what they say without it.
/// Display currency USD; 1 EUR = 1.25 USD. Dec 2 makes Nov 25 – Dec 1 the last 7 days.
struct LiveStoreAdMobReportTests {
    private typealias Base = LiveStoreServiceReportTests

    private let base = LiveStoreServiceReportTests()
    private let now = LiveStoreServiceReportTests.day(12, 2)
    private static let banner = "ca-app-pub-0000000000000000/0000000001"
    private static let rewarded = "ca-app-pub-0000000000000000/0000000002"
    private static let emberBanner = "ca-app-pub-0000000000000000/0000000003"
    private static let needDetail = ["clicks", "adRequests", "matchRate", "clickRate"]

    /// `counts`: impressions, clicks, requests and matched requests.
    private static func row(
        _ day: Int, _ app: String, _ key: String, format: String? = nil, micros: Int64, _ counts: [Double]
    ) -> AdMobDetailRow {
        AdMobDetailRow(day: Base.day(11, day), appID: app, key: key, format: format, earningsMicros: micros,
                       impressions: counts[0], clicks: counts[1], requests: counts[2], matched: counts[3])
    }

    /// Kiln earns 2.5 on 1,000 impressions (Germany and an unknown country), Ember 4 on 500 (the US).
    private static let detail = AdMobDetail(
        state: .loaded,
        countries: [
            row(30, Base.kilnAd, "DE", micros: 2_000_000, [800, 16, 1200, 1000]),
            row(29, Base.kilnAd, "", micros: 500_000, [200, 4, 400, 200]),
            row(29, Base.emberAd, "US", micros: 4_000_000, [500, 10, 900, 600]),
            // The week before, and an app not in the account's list: neither counts.
            row(20, Base.kilnAd, "DE", micros: 9_000_000, [900, 90, 900, 900]),
            row(30, "ca-app-pub-0000000000000000~0000000009", "FR", micros: 9_000_000, [900, 90, 900, 900])
        ],
        units: [
            row(30, Base.kilnAd, banner, format: "banner", micros: 500_000, [900, 9, 1500, 1100]),
            row(29, Base.kilnAd, rewarded, format: "rewarded", micros: 2_000_000, [100, 11, 100, 100]),
            row(29, Base.emberAd, emberBanner, format: "banner", micros: 4_000_000, [500, 10, 900, 600])
        ],
        unitNames: [
            AdMobUnit(id: banner, appID: Base.kilnAd, name: "Home banner", format: "BANNER"),
            AdMobUnit(id: emberBanner, appID: Base.emberAd, name: "", format: "BANNER")
        ]
    )

    private static func data(_ detail: AdMobDetail?, currency: String = "USD") -> AdMobData {
        AdMobData(
            currency: currency, timeZone: "America/Los_Angeles",
            apps: [
                AdMobApp(appID: Base.kilnAd, name: "Kiln", platform: "IOS", storeID: Base.kiln.rawValue),
                AdMobApp(appID: Base.emberAd, name: "Ember", platform: "ANDROID", storeID: Base.ember.rawValue)
            ],
            days: [
                AdMobDayRow(day: Base.day(11, 30), appID: Base.kilnAd, earningsMicros: 2_000_000, impressions: 800),
                AdMobDayRow(day: Base.day(11, 29), appID: Base.kilnAd, earningsMicros: 500_000, impressions: 200),
                AdMobDayRow(day: Base.day(11, 29), appID: Base.emberAd, earningsMicros: 4_000_000, impressions: 500)
            ],
            detail: detail
        )
    }

    private func report(
        _ data: AdMobData, by breakdown: ReportBreakdown? = nil, app: AppID? = nil, store: Store? = nil,
        rates: Bool = true, settledThrough: Date? = nil
    ) async throws -> SourceReport {
        let live = try await base.store(rates: rates)
        await live.replace(.adMob, with: SourceSnapshot(adMob: data, settledThrough: settledThrough))
        return try await live.sourceReport(SourceReportQuery(
            source: .adMob, range: .last7Days, app: app, store: store, breakdown: breakdown, now: now
        ))
    }

    private func value(_ figures: [ReportFigure], _ id: String) throws -> Availability<Double> {
        try base.figure(figures, id).value
    }

    // MARK: - The figures

    @Test func theDetailGivesClicksRequestsAndTheRates() async throws {
        let report = try await report(Self.data(Self.detail))
        base.expectOffer(report)
        #expect(report.figures.map(\.unit) == [.money, .count, .count, .count, .fraction, .fraction, .money])
        #expect(report.figures.allSatisfy { $0.estimated })
        #expect(try value(report.figures, "clicks") == .value(30))
        #expect(try value(report.figures, "adRequests") == .value(2500))
        #expect(try value(report.figures, "matchRate") == .value(1800.0 / 2500))
        #expect(try value(report.figures, "clickRate") == .value(30.0 / 1500))
        #expect(try value(report.figures, "rpm") == .value(4.33))
        // Nov 25 … Nov 30: Dec 1 has not been read.
        #expect(try base.series(report, "clicks") == [0, 0, 0, 0, 14, 16])
        #expect(try base.series(report, "adRequests") == [0, 0, 0, 0, 1300, 1200])
        #expect(report.notes.isEmpty)
        #expect(report.breakdown == nil)

        let kiln = try #require(report.rows.first)
        #expect(kiln.figures.map(\.id) == report.figures.map(\.id))
        #expect(try value(kiln.figures, "clicks") == .value(20))
        // 2,500,000 micros over 1,000 impressions.
        #expect(try value(kiln.figures, "rpm") == .value(2.5))
        #expect(try base.figure(kiln.figures, "rpm").original == Money(amount: 2.5, currencyCode: "USD"))
    }

    @Test func theSeriesEndOnTheLastDayRead() async throws {
        var data = Self.data(Self.detail)
        let ids = SourceOffer.of(.adMob).daily
        // The last row is of Nov 30, and the range ends on Dec 1.
        let behind = try await report(data)
        #expect(behind.asOf == Base.day(11, 30))
        #expect(behind.daily.map(\.figureID) == ids)
        for series in behind.daily {
            #expect(series.days.map(\.day) == (25 ... 30).map { Base.day(11, $0) }, "\(series.figureID)")
        }

        // Days without a row that were read are 0.
        let quiet = try await report(data, settledThrough: Base.day(12, 1))
        for series in quiet.daily {
            #expect(series.days.count == 7, "\(series.figureID)")
            #expect(series.days.last == DayValue(day: Base.day(12, 1), value: 0), "\(series.figureID)")
        }

        // Nothing read: no days.
        data.days = []
        let unread = try await report(data)
        #expect(unread.asOf == nil)
        #expect(unread.daily == ids.map { ReportSeries(figureID: $0, days: []) })
    }

    @Test func aRatioOverZeroHasNoValue() async throws {
        var data = Self.data(AdMobDetail(state: .loaded, countries: [], units: [], unitNames: []))
        data.days = [AdMobDayRow(day: Base.day(11, 30), appID: Base.kilnAd, earningsMicros: 5, impressions: 0)]
        let report = try await report(data)
        for id in ["matchRate", "clickRate", "rpm"] {
            #expect(try value(report.figures, id) == .notAvailable(from: .adMob), "\(id)")
        }
        #expect(try base.figure(report.figures, "rpm").original == nil)
        #expect(try value(report.figures, "clicks") == .value(0))
    }

    @Test func rpmFollowsTheRulesOfEarningsWithoutARate() async throws {
        let waiting = try await report(Self.data(Self.detail, currency: "EUR"), by: .country, rates: false)
        let first = try #require(waiting.breakdown?.rows.first)
        for figures in [waiting.figures, first.figures] {
            #expect(try value(figures, "earnings") == .waiting(LiveStore.waitingForRates))
            #expect(try value(figures, "rpm") == .waiting(LiveStore.waitingForRates))
            #expect(try base.figure(figures, "rpm").original?.currencyCode == "EUR")
        }
        // The order does not need a rate.
        #expect(waiting.breakdown?.rows.map(\.label) == ["United States", "Germany", "Unknown"])

        let unlisted = try await report(Self.data(Self.detail, currency: "XTS"))
        #expect(try value(unlisted.figures, "rpm") == .notAvailable(from: .adMob))
        #expect(try unlisted.notes == [#require(LiveStore.unlistedNote(["XTS"]))])
    }

    // MARK: - Without the detail

    @Test func dataStoredBeforeTheDetailWaitsForTheNextSync() async throws {
        let encoded = try JSONEncoder().encode(Self.data(nil))
        let object = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(object["detail"] == nil)
        let stored = try JSONDecoder().decode(AdMobData.self, from: encoded)
        let report = try await report(stored, by: .country)
        for id in Self.needDetail {
            #expect(try value(report.figures, id) == .waiting("Waiting for the next sync"), "\(id)")
        }
        #expect(try value(report.figures, "earnings") == .value(6.5))
        #expect(try value(report.figures, "rpm") == .value(4.33))
        #expect(try base.series(report, "clicks").isEmpty)
        #expect(report.breakdown == BreakdownTable(.country, unread: .waiting("Waiting for the next sync")))
        #expect(report.notes == ["Waiting for the next sync"])
    }

    @Test(arguments: [
        (ReadState.notAllowed, "AdMob did not let Duostore read clicks, requests and breakdowns."),
        (ReadState.unreadable, "AdMob's clicks, requests and breakdowns could not be read this time. "
            + "Duostore tries again at the next sync.")
    ])
    func aDetailThatCouldNotBeReadSaysWhy(_ state: ReadState, _ note: String) async throws {
        let data = Self.data(AdMobDetail(state: state, countries: [], units: [], unitNames: []))
        let report = try await report(data, by: .adUnit)
        base.expectOffer(report)
        for figures in [report.figures] + report.rows.map(\.figures) {
            for id in Self.needDetail {
                #expect(try value(figures, id) == .notAvailable(from: .adMob), "\(id)")
            }
        }
        #expect(try value(report.figures, "impressions") == .value(1500))
        #expect(try value(report.figures, "rpm") == .value(4.33))
        #expect(try base.series(report, "adRequests").isEmpty)
        #expect(report.breakdown == BreakdownTable(.adUnit, unread: .notAvailable(from: .adMob)))
        #expect(report.notes == [note])
    }

    // MARK: - The breakdowns

    @Test func theCountriesAddUpToTheTotal() async throws {
        let report = try await report(Self.data(Self.detail), by: .country)
        let table = try #require(report.breakdown)
        #expect(table.rows.map(\.key) == ["US", "DE", ""])
        #expect(table.rows.map(\.label) == ["United States", "Germany", "Unknown"])
        let earnings = try table.rows.map { try value($0.figures, "earnings") }
        #expect(earnings == [.value(4), .value(2), .value(0.5)])
        #expect(try value(report.figures, "earnings") == .value(6.5))

        let germany = table.rows[1].figures
        #expect(germany.map(\.id) == SourceOffer.of(.adMob).figures)
        #expect(germany.allSatisfy { $0.estimated })
        #expect(try value(germany, "matchRate") == .value(1000.0 / 1200))
        #expect(try value(germany, "clickRate") == .value(0.02))
        #expect(try value(germany, "rpm") == .value(2.5))
    }

    @Test func aUnitWithoutANameIsLabelledWithItsID() async throws {
        let table = try #require(try await report(Self.data(Self.detail), by: .adUnit).breakdown)
        #expect(table.rows.map(\.key) == [Self.emberBanner, Self.rewarded, Self.banner])
        #expect(table.rows.map(\.label) == [Self.emberBanner, Self.rewarded, "Home banner"])
    }

    @Test func aFormatAddsUpItsUnits() async throws {
        var detail = Self.detail
        detail.units.append(Self.row(28, Base.kilnAd, Self.banner, micros: 1, [1, 0, 0, 0]))
        let table = try #require(try await report(Self.data(detail), by: .format).breakdown)
        #expect(table.rows.map(\.key) == ["banner", "rewarded", ""])
        #expect(table.rows.map(\.label) == ["banner", "rewarded", "Unknown"])
        #expect(try value(table.rows[0].figures, "earnings") == .value(4.5))
        #expect(try value(table.rows[0].figures, "impressions") == .value(1400))
    }

    @Test func theFiltersApplyToTheBreakdown() async throws {
        let kiln = try await report(Self.data(Self.detail), by: .country, app: Base.kiln)
        #expect(kiln.breakdown?.rows.map(\.key) == ["DE", ""])
        #expect(try value(kiln.figures, "clicks") == .value(20))
        let play = try await report(Self.data(Self.detail), by: .format, store: .googlePlay)
        let formats = try #require(play.breakdown).rows
        #expect(formats.map(\.key) == ["banner"])
        #expect(try value(formats[0].figures, "earnings") == .value(4))
    }

    @Test func aBreakdownWithoutRowsSaysWhetherItWasRead() async throws {
        let nothing = AdMobDetail(state: .loaded, countries: [], units: [], unitNames: [])
        let read = try await report(Self.data(nothing), by: .country)
        #expect(read.breakdown?.totalRows == .value(0))

        // A filter that keeps no app has no figures and no breakdown, whether or not the detail was read.
        for detail in [Self.detail, nil] {
            var data = Self.data(detail)
            data.apps = data.apps.filter { $0.platform == "IOS" }
            let kept = try await report(data, by: .country, store: .googlePlay)
            #expect(kept.rows.isEmpty)
            #expect(kept.breakdown == BreakdownTable(.country, unread: .notAvailable(from: .adMob)))
            #expect(try value(kept.figures, "clicks") == .notAvailable(from: .adMob))
        }

        // An account without apps was read.
        var empty = Self.data(nothing)
        empty.apps = []
        #expect(try await report(empty, by: .country).breakdown == BreakdownTable(.country, sorted: []))
    }

    @Test func equalEarningsAreOrderedByImpressionsThenKey() async throws {
        var detail = Self.detail
        detail.countries = [("FR", 5.0), ("AT", 5.0), ("ZZ", 9.0)].map { country, impressions in
            Self.row(30, Base.kilnAd, country, micros: 10, [impressions, 0, 0, 0])
        }
        let table = try #require(try await report(Self.data(detail), by: .country).breakdown)
        #expect(table.rows.map(\.key) == ["ZZ", "AT", "FR"])
        // ZZ is the code for an unknown country.
        #expect(table.rows.first?.label == "Unknown")
    }
}
