import DuostoreCore
import Foundation
import Testing

struct SourceReportTests {
    @Test func offersMatchTheTable() {
        #expect(SourceOffer.of(.revenueCat).filters.isEmpty)
        #expect(SourceOffer.of(.adMob).filters == [.range, .app, .store])
        #expect(ReportFilter.allCases.map(\.rawValue) == ["range", "appId", "store"])
        #expect(SourceOffer.of(.appStoreConnect).figures == ["netRevenue", "downloads", "rating"])
        #expect(SourceOffer.of(.googlePlay).estimated == ["estimatedSales"])
        #expect(SourceOffer.of(.firebaseAnalytics).scope == .perStream)
        #expect(SourceKind.allCases.allSatisfy { SourceOffer.of($0).source == $0 })
    }

    @Test func unsupportedFilterIsRefusedWithTheSupportedList() {
        let now = Date(timeIntervalSince1970: 0)
        let query = SourceReportQuery(source: .revenueCat, range: nil, app: nil, store: .googlePlay, now: now)
        #expect(throws: SourceReportError.unsupportedFilter(source: .revenueCat, filter: .store, supported: [])) {
            try query.validated()
        }
        #expect(SourceReportError.unsupportedFilter(source: .revenueCat, filter: .store, supported: []).message
            == "RevenueCat does not support the `store` filter. Supported: none.")
        let range = SourceReportQuery(source: .revenueCat, range: .last7Days, app: nil, store: nil, now: now)
        #expect(throws: SourceReportError.self) { try range.validated() }
    }

    @Test func supportedFiltersPassAndRangeDefaultsTo30Days() throws {
        let query = SourceReportQuery(source: .adMob, range: nil, app: AppID(rawValue: "a"), store: .appStore,
                                      now: Date(timeIntervalSince1970: 0))
        #expect(try query.validated() == query)
        #expect(query.effectiveRange == .last30Days)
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
