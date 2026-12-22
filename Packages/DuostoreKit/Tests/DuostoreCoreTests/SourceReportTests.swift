import DuostoreCore
import Foundation
import Testing

struct SourceReportTests {
    @Test func offersMatchTheTable() {
        let revenueCat = SourceOffer.of(.revenueCat)
        #expect(revenueCat.filters == [.range])
        #expect(revenueCat.scope == .project)
        #expect(revenueCat.figures == ["active_subscriptions", "active_trials", "mrr", "revenue", "revenueInRange"])
        #expect(revenueCat.daily == ["active_subscriptions", "active_trials", "mrr", "revenue"])
        #expect(revenueCat.estimated.isEmpty && revenueCat.breakdowns.isEmpty)
        let adMob = SourceOffer.of(.adMob)
        #expect(adMob.filters == [.range, .app, .store])
        #expect(adMob.figures
            == ["earnings", "impressions", "clicks", "adRequests", "matchRate", "clickRate", "rpm"])
        #expect(adMob.estimated == adMob.figures)
        #expect(adMob.daily == ["earnings", "impressions", "clicks", "adRequests"])
        #expect(adMob.breakdowns == [.country, .adUnit, .format])
        #expect(ReportFilter.allCases.map(\.rawValue) == ["range", "appId", "store"])
        #expect(SourceOffer.of(.appStoreConnect).figures == ["netRevenue", "downloads", "rating"])
        let googlePlay = SourceOffer.of(.googlePlay)
        #expect(googlePlay.figures == ["earnings", "estimatedSales", "installs", "uninstalls", "userInstalls",
                                       "activeDevices", "rating", "crashes", "anrs", "crashRate", "anrRate"])
        #expect(googlePlay.estimated == ["estimatedSales"])
        #expect(googlePlay.daily == googlePlay.figures.filter { $0 != "rating" })
        #expect(googlePlay.breakdowns == [.country, .version])
        let firebase = SourceOffer.of(.firebaseAnalytics)
        #expect(firebase.scope == .perStream)
        #expect(firebase.figures == [
            "activeUsers", "newUsers", "sessions", "users", "users7Day", "users28Day", "crashFreeUsers",
            "crashAffectedUsers", "retentionDay1", "retentionDay7", "revenue", "purchaseRevenue", "adRevenue"
        ])
        #expect(firebase.estimated.isEmpty)
        #expect(firebase.daily == ["activeUsers", "newUsers", "sessions", "revenue", "purchaseRevenue", "adRevenue"])
        #expect(firebase.breakdowns == [.event])
        #expect(DateRangePreset.allCases.map(\.argumentName) == ["7D", "30D", "thisMonth"])
        #expect(SourceKind.allCases.allSatisfy { SourceOffer.of($0).source == $0 })
    }

    @Test func unsupportedFilterIsRefusedWithTheSupportedList() throws {
        let now = Date(timeIntervalSince1970: 0)
        let query = SourceReportQuery(source: .revenueCat, range: nil, app: nil, store: .googlePlay, now: now)
        #expect(throws: SourceReportError.unsupportedFilter(source: .revenueCat, filter: .store, supported: [.range])) {
            try query.validated()
        }
        #expect(SourceReportError.unsupportedFilter(source: .revenueCat, filter: .store, supported: [.range]).message
            == "RevenueCat does not support the `store` filter. Supported: range.")
        let range = SourceReportQuery(source: .revenueCat, range: .last7Days, app: nil, store: nil, now: now)
        #expect(try range.validated() == range)
        let app = SourceReportQuery(source: .revenueCat, range: nil, app: AppID(rawValue: "a"), store: nil, now: now)
        #expect(throws: SourceReportError.unsupportedFilter(source: .revenueCat, filter: .app, supported: [.range])) {
            try app.validated()
        }
    }

    @Test func supportedFiltersPassAndRangeDefaultsTo30Days() throws {
        let query = SourceReportQuery(source: .adMob, range: nil, app: AppID(rawValue: "a"), store: .appStore,
                                      now: Date(timeIntervalSince1970: 0))
        #expect(try query.validated() == query)
        #expect(query.effectiveRange == .last30Days)
    }

    @Test func aBreakdownTheSourceLacksIsRefusedByName() {
        let query = SourceReportQuery(
            source: .revenueCat, range: nil, app: nil, store: nil, breakdown: .country,
            now: Date(timeIntervalSince1970: 0)
        )
        #expect(throws: SourceReportError.unsupportedBreakdown(
            source: .revenueCat, breakdown: .country, supported: []
        )) {
            try query.validated()
        }
        #expect(SourceReportError.unsupportedBreakdown(source: .revenueCat, breakdown: .country, supported: []).message
            == "RevenueCat has no `country` breakdown. Supported: none.")
        #expect(SourceReportError.unsupportedBreakdown(
            source: .adMob, breakdown: .event, supported: [.country, .adUnit]
        ).message == "AdMob has no `event` breakdown. Supported: country, adUnit.")
    }

    @Test func anUnsupportedFilterIsReportedBeforeAnUnsupportedBreakdown() {
        let query = SourceReportQuery(
            source: .revenueCat, range: nil, app: nil, store: .appStore, breakdown: .country,
            now: Date(timeIntervalSince1970: 0)
        )
        #expect(throws: SourceReportError.unsupportedFilter(source: .revenueCat, filter: .store, supported: [.range])) {
            try query.validated()
        }
    }

    @Test func aLongBreakdownKeepsTheFirstFiftyAndSaysSo() {
        let rows = (0 ..< 120).map { BreakdownRow(key: "\($0)", label: "\($0)", figures: []) }
        let table = BreakdownTable(.event, sorted: rows)
        #expect(table.rows.count == 50 && table.rows.first?.key == "0")
        #expect(table.totalRows == .value(120) && table.truncated)
    }

    @Test func aBreakdownThatFitsIsNotTruncated() {
        let rows = (0 ..< 50).map { BreakdownRow(key: "\($0)", label: "\($0)", figures: []) }
        let table = BreakdownTable(.country, sorted: rows)
        #expect(table.rows == rows && table.totalRows == .value(50) && !table.truncated)
    }

    @Test func aBreakdownThatWasNotReadIsNotAnEmptyOne() {
        let empty = BreakdownTable(.country, sorted: [])
        #expect(empty.totalRows == .value(0) && !empty.truncated)
        for reason in [Availability<Int>.waiting("Waiting for the next sync"), .notAvailable(from: .adMob)] {
            let unread = BreakdownTable(.country, unread: reason)
            #expect(unread.breakdown == .country && unread.rows.isEmpty && !unread.truncated)
            #expect(unread.totalRows == reason && unread != empty)
        }
    }

    @Test func otherMessagesAreExact() {
        #expect(SourceReportError.noData(.adMob).message
            == "No data from AdMob yet. Connect it in Duostore's Sources screen, or wait for its first sync.")
        #expect(SourceReportError.unavailable.message == "Source reports are not available here.")
        #expect(SourceReportError.unsupportedFilter(source: .adMob, filter: .range, supported: [.app, .store]).message
            == "AdMob does not support the `range` filter. Supported: appId, store.")
    }

    @Test func kpiCoverageDefaultsToNone() {
        let kpi = KPI(title: "T", value: .value("1"), delta: nil, sub: "", spark: [], provenance: Provenance(rows: []))
        #expect(kpi.covers == .none)
        #expect(Coverage.none == Coverage(stores: [], sources: []))
    }
}
