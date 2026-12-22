import DuostoreCore
@testable import DuostoreDemo
import Foundation
import Testing

private let fixedNow = Date(timeIntervalSince1970: 1_796_119_200) // 2026-12-01T10:00:00Z
private let midMonth = Date(timeIntervalSince1970: 1_797_328_800) // 2026-12-15T10:00:00Z

private func metrics(_ scenario: DemoScenario, now: Date = fixedNow) -> any MetricsRepository {
    Demo.repositories(scenario, now: now).metrics
}

private func query(
    _ source: SourceKind, range: DateRangePreset? = nil, app: String? = nil, store: Store? = nil,
    breakdown: ReportBreakdown? = nil, now: Date = fixedNow
) -> SourceReportQuery {
    SourceReportQuery(source: source, range: range, app: app.map { AppID(rawValue: $0) }, store: store,
                      breakdown: breakdown, now: now)
}

private func number(_ figure: ReportFigure?) throws -> Double {
    guard case let .value(value)? = figure?.value else {
        Issue.record("Expected a value, got \(String(describing: figure))")
        return .nan
    }
    return value
}

struct DemoReportTests {
    @Test func sampleHasAReportForEveryConnectedSource() async throws {
        for kind in SourceKind.allCases {
            let report = try await metrics(.sample).sourceReport(query(kind))
            #expect(report.source == kind)
            #expect(report.figures.map(\.id) == SourceOffer.of(kind).figures)
            #expect(report.scope == SourceOffer.of(kind).scope)
            #expect(report.daily.map(\.figureID) == SourceOffer.of(kind).daily)
            #expect(report.figures.filter(\.estimated).map(\.id) == SourceOffer.of(kind).estimated)
            // Google Play's ratings and rates of several apps cannot be averaged.
            let perApp = kind == .googlePlay ? ["rating", "crashRate", "anrRate"] : []
            for figure in report.figures where !perApp.contains(figure.id) {
                #expect(try number(figure) >= 0)
            }
        }
    }

    @Test func emptyScenarioHasNoData() async {
        for kind in SourceKind.allCases {
            await #expect(throws: SourceReportError.noData(kind)) {
                try await metrics(.empty).sourceReport(query(kind))
            }
        }
    }

    @Test func firstSyncFollowsTheSourceRows() async throws {
        let repository = metrics(.firstSync)
        await #expect(throws: SourceReportError.noData(.adMob)) {
            try await repository.sourceReport(query(.adMob))
        }
        let revenueCat = try await repository.sourceReport(query(.revenueCat))
        #expect(try number(revenueCat.figures.first) > 0)
        for kind in [SourceKind.appStoreConnect, .googlePlay, .firebaseAnalytics] {
            let report = try await repository.sourceReport(query(kind))
            for figure in report.figures {
                #expect(figure.value == .waiting("Waiting for the first sync"))
            }
        }
    }

    @Test func demoAppStoreReportMatchesTheDemoTile() async throws {
        let repository = metrics(.sample)
        let tiles = try await repository.overview(MetricQuery(store: .only(.appStore), range: .last30Days,
                                                              now: fixedNow)).kpis
        let report = try await repository.sourceReport(query(.appStoreConnect, range: .last30Days))
        let revenue = try number(report.figures.first { $0.id == "netRevenue" })
        let cents = Decimal(Int((revenue * 100).rounded())) / 100
        #expect(tiles[0].value == .value(Format.money(Money(amount: cents, currencyCode: "USD"))))
        let downloads = try number(report.figures.first { $0.id == "downloads" })
        #expect(tiles[2].value == .value(Format.count(downloads)))
        let rating = try number(report.figures.first { $0.id == "rating" })
        #expect(tiles[3].value == .value(Format.rating(rating) + " ★"))
        #expect(report.figures.first?.original == nil)
        #expect(report.rows.count == 6)
    }

    @Test func demoRevenueCatAddsUpTheSubscriptionSeries() async throws {
        let report = try await metrics(.sample).sourceReport(query(.revenueCat))
        let subscriptions = try number(report.figures.first)
        #expect(subscriptions > 0)
        #expect(try abs(number(report.figures[2]) - subscriptions * 4.99) < 0.01)
        #expect(report.rows.isEmpty)
        #expect(report.notes == [
            "RevenueCat gives these for the whole project, not per app or store",
            "Revenue is gross revenue over the last 28 days."
        ])
    }

    @Test func demoStoreFilterThatKeepsNoRowIsNotAvailable() throws {
        var world = DemoWorld.make(.sample, now: fixedNow, seed: 1)
        world.apps = world.apps.filter { !$0.isOn(.only(.googlePlay)) }
        let ads = try world.sourceReport(query(.adMob, store: .googlePlay, breakdown: .country))
        #expect(ads.rows.isEmpty)
        #expect(ads.breakdown == BreakdownTable(.country, unread: .notAvailable(from: .adMob)))
        #expect(ads.figures.map(\.value) == Array(repeating: .notAvailable(from: .adMob), count: 7))
        let usage = try world.sourceReport(query(.firebaseAnalytics, store: .googlePlay))
        #expect(usage.rows.isEmpty)
        #expect(usage.figures.map(\.id) == SourceOffer.of(.firebaseAnalytics).figures)
        #expect(usage.figures.allSatisfy { $0.value == .notAvailable(from: .firebaseAnalytics) })
    }

    @Test func demoAdMobHasAnUnmatchedRow() async throws {
        let report = try await metrics(.sample).sourceReport(query(.adMob))
        let unmatched = report.rows.filter { $0.app == nil }
        #expect(unmatched.map(\.name) == ["Old Prototype"])
        #expect(report.rows.count == 13 + 1)
        let filtered = try await metrics(.sample).sourceReport(query(.adMob, app: "mapwren"))
        #expect(filtered.rows.map(\.name) == ["Mapwren"])
        #expect(try number(filtered.figures.first) < number(report.figures.first))
        let none = try await metrics(.sample).sourceReport(query(.adMob, app: "mapwren", store: .appStore))
        #expect(none.figures.first?.value == .notAvailable(from: .adMob))
    }

    @Test func demoAdMobBreakdownsAddUpToTheTotals() async throws {
        for app in [nil, "mapwren"] {
            for breakdown in SourceOffer.of(.adMob).breakdowns {
                let report = try await metrics(.sample)
                    .sourceReport(query(.adMob, range: .last7Days, app: app, breakdown: breakdown))
                let table = try #require(report.breakdown)
                #expect(table.breakdown == breakdown && table.rows.count > 1 && !table.truncated)
                #expect(table.rows.allSatisfy { $0.figures.map(\.id) == SourceOffer.of(.adMob).figures })
                for id in ["earnings", "impressions", "clicks", "adRequests"] {
                    let total = try number(report.figures.first { $0.id == id })
                    let sum = try table.rows.reduce(0) { sum, row in
                        try sum + number(row.figures.first { $0.id == id })
                    }
                    #expect(abs(total - sum) < 0.001, "\(breakdown) \(id)")
                }
                let earnings = try table.rows.map { try number($0.figures.first) }
                #expect(earnings == earnings.sorted(by: >))
            }
        }
    }

    @Test func demoAdMobRatesFollowTheCounts() async throws {
        let report = try await metrics(.sample).sourceReport(query(.adMob))
        let value = { (id: String) in try number(report.figures.first { $0.id == id }) }
        #expect(try abs(value("clickRate") - value("clicks") / value("impressions")) < 0.000001)
        // Rounded to cents, as a live report has it.
        #expect(try value("rpm") == (value("earnings") / value("impressions") * 100_000).rounded() / 100)
        #expect(try value("matchRate") > 0 && value("matchRate") <= 1)
        #expect(try value("adRequests") >= value("impressions"))
        for id in ["clicks", "adRequests"] {
            let days = try #require(report.daily.first { $0.figureID == id }).days
            #expect(try days.reduce(0) { $0 + $1.value } == value(id))
        }
    }

    @Test func demoFirebaseHasOneStreamPerAppAndStore() async throws {
        let report = try await metrics(.sample).sourceReport(query(.firebaseAnalytics))
        #expect(report.rows.count == 13)
        #expect(report.rows.allSatisfy { $0.app != nil })
    }

    @Test func demoFirebaseUsersAreNeverAddedUp() async throws {
        let ids = ["users", "users7Day", "users28Day", "crashFreeUsers", "crashAffectedUsers", "retentionDay1",
                   "retentionDay7"]
        let value = { (figures: [ReportFigure], id: String) in try number(figures.first { $0.id == id }) }
        let all = try await metrics(.sample).sourceReport(query(.firebaseAnalytics))
        for id in ["users", "users7Day", "users28Day"] {
            let rows = try all.rows.map { try value($0.figures, id) }
            #expect(try value(all.figures, id) < rows.reduce(0, +))
            #expect(try value(all.figures, id) >= #require(rows.max()))
        }
        for figures in [all.figures] + all.rows.map(\.figures) {
            #expect(try value(figures, "users7Day") <= value(figures, "users28Day"))
            #expect(try value(figures, "users28Day") <= value(figures, "users"))
            #expect(try value(figures, "retentionDay7") < value(figures, "retentionDay1"))
            let affected = try value(figures, "crashAffectedUsers") / value(figures, "users")
            #expect(try abs(value(figures, "crashFreeUsers") - (1 - affected)) < 0.000001)
        }

        // One stream has its own figures; several have none together.
        let one = try await metrics(.sample).sourceReport(query(.firebaseAnalytics, app: "mapwren"))
        #expect(one.rows.count == 1 && one.figures == one.rows[0].figures)
        let several = try await metrics(.sample).sourceReport(query(.firebaseAnalytics, store: .appStore))
        for id in ids {
            #expect(several.figures.first { $0.id == id }?.value == .notAvailable(from: .firebaseAnalytics), "\(id)")
        }
        let note = "Distinct users of several streams cannot be added up; see each stream's row."
        #expect(several.notes.contains(note) && !all.notes.contains(note) && !one.notes.contains(note))
    }

    @Test func demoFirebaseRevenueAddsUp() async throws {
        let report = try await metrics(.sample).sourceReport(query(.firebaseAnalytics, range: .last7Days))
        let value = { (id: String) in try number(report.figures.first { $0.id == id }) }
        #expect(try abs(value("revenue") - value("purchaseRevenue") - value("adRevenue")) < 0.001)
        for id in ["revenue", "purchaseRevenue", "adRevenue"] {
            let rows = try report.rows.reduce(0) { sum, row in
                try sum + number(row.figures.first { $0.id == id })
            }
            #expect(try value(id) > 0 && abs(value(id) - rows) < 0.001)
            let days = try #require(report.daily.first { $0.figureID == id }).days
            #expect(try abs(value(id) - days.reduce(0) { $0 + $1.value }) < 0.001)
        }
    }

    @Test func demoFirebaseEventsFollowTheFilters() async throws {
        let all = try await metrics(.sample).sourceReport(query(.firebaseAnalytics, breakdown: .event))
        let table = try #require(all.breakdown)
        #expect(table.breakdown == .event && table.rows.count > 1)
        let counts = try table.rows.map { try number($0.figures.first) }
        #expect(counts == counts.sorted(by: >))
        #expect(table.rows.allSatisfy { $0.figures.map(\.id) == ["eventCount", "users"] })
        #expect(table.rows.allSatisfy { $0.figures[1].value == .notAvailable(from: .firebaseAnalytics) })
        let one = try await metrics(.sample)
            .sourceReport(query(.firebaseAnalytics, app: "mapwren", breakdown: .event))
        let users = try number(one.figures.first { $0.id == "users" })
        for row in try #require(one.breakdown).rows {
            #expect(try number(row.figures[1]) <= users)
            #expect(try number(row.figures[1]) <= number(row.figures[0]))
        }
        let waiting = try await metrics(.firstSync).sourceReport(query(.firebaseAnalytics, breakdown: .event))
        #expect(waiting.breakdown == BreakdownTable(.event, unread: .waiting("Waiting for the first sync")))
    }

    @Test func filtersAndAppsAreChecked() async throws {
        await #expect(throws: SourceReportError.self) {
            try await metrics(.sample).sourceReport(query(.revenueCat, range: .last7Days))
        }
        await #expect(throws: RepositoryError.unknownApp(AppID(rawValue: "nope"))) {
            try await metrics(.sample).sourceReport(query(.adMob, app: "nope"))
        }
        let absent = try await metrics(.sample).sourceReport(query(.appStoreConnect, app: "mapwren"))
        #expect(absent.rows.isEmpty)
        #expect(absent.figures.first?.value == .notAvailable(from: .appStoreConnect))
    }

    @Test func demoReportsAreDeterministic() async throws {
        for kind in SourceKind.allCases {
            let range: DateRangePreset? = SourceOffer.of(kind).filters.contains(.range) ? .last7Days : nil
            let first = try await metrics(.sample).sourceReport(query(kind, range: range))
            let second = try await metrics(.sample).sourceReport(query(kind, range: range))
            #expect(first == second)
        }
    }

    @Test func overviewTilesSayWhichSourcesTheyDrawOn() async throws {
        let all = try await metrics(.sample, now: midMonth).overview(
            MetricQuery(store: .all, range: .last30Days, now: midMonth)
        ).kpis
        #expect(all[0].covers == Coverage(stores: [.appStore, .googlePlay], sources: [.appStoreConnect, .googlePlay]))
        #expect(all[1].covers == Coverage(stores: [], sources: [.revenueCat]))
        // The demo tiles add every store's series the filter shows, so they cover every such store.
        #expect(all[2].covers == Coverage(stores: [.appStore, .googlePlay], sources: [.appStoreConnect, .googlePlay]))
        #expect(all[3].covers == Coverage(stores: [.appStore, .googlePlay], sources: []))
        let play = try await metrics(.sample, now: midMonth).overview(
            MetricQuery(store: .only(.googlePlay), range: .last7Days, now: midMonth)
        ).kpis
        let googlePlay = Coverage(stores: [.googlePlay], sources: [.googlePlay])
        #expect(play[0].covers == googlePlay)
        #expect(play[2].covers == googlePlay)
        #expect(play[3].covers == Coverage(stores: [.googlePlay], sources: []))
        let apple = try await metrics(.sample).overview(
            MetricQuery(store: .only(.appStore), range: .last7Days, now: fixedNow)
        ).kpis
        let appStore = Coverage(stores: [.appStore], sources: [.appStoreConnect])
        #expect(apple[0].covers == appStore)
        #expect(apple[2].covers == appStore)
        #expect(apple[3].covers == Coverage(stores: [.appStore], sources: []))
        // No day of this month is in a Google Play earnings report yet, but the demo tile still adds its series.
        let thisMonth = try await metrics(.sample, now: midMonth).overview(
            MetricQuery(store: .all, range: .thisMonth, now: midMonth)
        ).kpis
        #expect(thisMonth[0].covers
            == Coverage(stores: [.appStore, .googlePlay], sources: [.appStoreConnect, .googlePlay]))
        let waiting = try await metrics(.firstSync).overview(
            MetricQuery(store: .all, range: .last30Days, now: fixedNow)
        ).kpis
        #expect(waiting[0].covers == .none)
        #expect(waiting[1].covers == Coverage(stores: [], sources: [.revenueCat]))
    }
}

/// The sample's Google Play report: its money, and the installs, ratings and crash counts.
struct DemoGooglePlayReportTests {
    @Test func demoGooglePlaySplitsAtTheEndOfLastMonth() async throws {
        let report = try await metrics(.sample, now: midMonth)
            .sourceReport(query(.googlePlay, range: .last30Days, now: midMonth))
        let earnings = try number(report.figures.first)
        let estimated = report.figures.first { $0.id == "estimatedSales" }
        #expect(earnings > 0)
        #expect(try number(estimated) > 0)
        #expect(estimated?.estimated == true)
        #expect(report.figures.first?.original?.currencyCode == "USD")
        let days = try #require(report.daily.first { $0.figureID == "earnings" }).days
        let through = DemoWorld.playEarningsThrough(now: midMonth)
        #expect(days.filter { $0.day > through }.allSatisfy { $0.value == 0 })
    }

    @Test func demoGooglePlayInstallsEndSomeDaysBeforeTheMoney() async throws {
        let repository = metrics(.sample, now: midMonth)
        let all = try await repository.sourceReport(query(.googlePlay, range: .last7Days, now: midMonth))
        #expect(all.figures.first { $0.id == "rating" }?.value == .notAvailable(from: .googlePlay))
        let installs = try #require(all.daily.first { $0.figureID == "installs" }).days
        #expect(installs.count == 3)
        #expect(try #require(installs.last).day < #require(all.asOf))
        #expect(all.notes.contains("Installs are read through Dec 11, 2026; Google posts them 3 to 7 days late."))
        for id in ["installs", "uninstalls", "userInstalls", "crashes", "anrs"] {
            let total = try number(all.figures.first { $0.id == id })
            let days = try #require(all.daily.first { $0.figureID == id }).days
            #expect(days.reduce(0) { $0 + $1.value } == total, "\(id)")
            #expect(try all.rows.reduce(0) { sum, row in
                try sum + number(row.figures.first { $0.id == id })
            } == total, "\(id)")
        }
        let devices = try #require(all.daily.first { $0.figureID == "activeDevices" }).days
        #expect(try devices.last?.value == number(all.figures.first { $0.id == "activeDevices" }))

        let early = try await metrics(.sample).sourceReport(query(.googlePlay, range: .thisMonth, breakdown: .country))
        #expect(early.figures.first { $0.id == "installs" }?.value == .waiting(DemoWorld.playDaysNotPosted))
        #expect(early.breakdown == BreakdownTable(.country, unread: .waiting(DemoWorld.playDaysNotPosted)))
    }

    @Test func demoGooglePlayBreakdownsAddUpToTheTotals() async throws {
        let columns: [ReportBreakdown: [String]] = [
            .country: ["installs", "uninstalls", "userInstalls", "activeDevices", "rating"],
            .version: ["installs", "uninstalls", "userInstalls", "activeDevices", "crashes", "anrs"]
        ]
        for app in [nil, "mapwren"] {
            for breakdown in SourceOffer.of(.googlePlay).breakdowns where app != nil || breakdown != .version {
                let report = try await metrics(.sample).sourceReport(query(.googlePlay, app: app, breakdown: breakdown))
                let table = try #require(report.breakdown)
                #expect(table.breakdown == breakdown && table.rows.count > 1)
                #expect(table.rows.allSatisfy { $0.figures.map(\.id) == columns[breakdown] })
                for id in try #require(columns[breakdown]) where id != "rating" {
                    let total = try number(report.figures.first { $0.id == id })
                    let sum = try table.rows.reduce(0) { sum, row in
                        try sum + number(row.figures.first { $0.id == id })
                    }
                    #expect(sum == total, "\(breakdown) \(id)")
                }
                let installs = try table.rows.map { try number($0.figures.first) }
                #expect(installs == installs.sorted(by: >))
                guard breakdown == .country else { continue }
                for row in table.rows {
                    if app == nil {
                        #expect(row.figures.last?.value == .notAvailable(from: .googlePlay))
                    } else {
                        #expect(try (1 ... 5).contains(number(row.figures.last)))
                    }
                }
            }
        }
        let one = try await metrics(.sample).sourceReport(query(.googlePlay, app: "mapwren"))
        #expect(try (1 ... 5).contains(number(one.figures.first { $0.id == "rating" })))
    }

    @Test func demoGooglePlayRatesAreForOneApp() async throws {
        let note = "Crash and ANR rates cannot be added up; see each app's row."
        let through = "Crash and ANR rates are Google's through Nov 29, 2026."
        let ids = ["crashRate", "anrRate"]
        let all = try await metrics(.sample).sourceReport(query(.googlePlay, range: .last7Days))
        #expect(all.notes.filter { $0 == note }.count == 1)
        let one = try await metrics(.sample).sourceReport(query(.googlePlay, range: .last7Days, app: "mapwren"))
        #expect(!one.notes.contains(note))
        #expect(all.notes.contains(through) && one.notes.contains(through))
        for id in ids {
            #expect(all.figures.first { $0.id == id }?.value == .notAvailable(from: .googlePlay))
            #expect(all.daily.first { $0.figureID == id }?.days.isEmpty == true)
            for row in all.rows {
                #expect(try (0.0001 ... 0.03).contains(number(row.figures.first { $0.id == id })), "\(id)")
            }
            let figure = try #require(one.figures.first { $0.id == id })
            #expect(figure.unit == .fraction && figure.title.hasSuffix("rate, 28 days"))
            #expect(figure == one.rows[0].figures.first { $0.id == id })
            let days = try #require(one.daily.first { $0.figureID == id }).days
            #expect(days.count == 5 && days.allSatisfy { (0.0001 ... 0.03).contains($0.value) })
        }
        // On the 1st no day of this month has a rate yet, but the 28-day rate does not follow the range.
        let month = try await metrics(.sample).sourceReport(query(.googlePlay, range: .thisMonth, app: "mapwren"))
        #expect(month.figures.suffix(2) == one.figures.suffix(2))
        #expect(month.daily.first { $0.figureID == "crashRate" }?.days.isEmpty == true)
        // An app that is not on Google Play.
        let world = DemoWorld.make(.sample, now: fixedNow, seed: 1)
        let absent = world.playVitals(nil, DayWindow(.last7Days, days: world.days))
        #expect(absent.figures.allSatisfy { $0.value == .notAvailable(from: .googlePlay) } && absent.notes.isEmpty)
    }

    @Test func demoGooglePlayVersionsAreForOneApp() async throws {
        let note = "Version codes belong to one app; choose one with appId for the version breakdown."
        let all = try await metrics(.sample).sourceReport(query(.googlePlay, breakdown: .version))
        #expect(all.breakdown == BreakdownTable(.version, unread: .notAvailable(from: .googlePlay)))
        #expect(all.notes.filter { $0 == note }.count == 1)
        let one = try await metrics(.sample).sourceReport(query(.googlePlay, app: "mapwren", breakdown: .version))
        #expect(!one.notes.contains(note))
    }
}
