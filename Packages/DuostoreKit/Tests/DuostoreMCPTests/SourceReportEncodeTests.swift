import DuostoreCore
@testable import DuostoreMCP
import Foundation
import Testing

/// How a source report's dates and averages are written for get_source_report.
struct SourceReportEncodeTests {
    private static let dec1 = Date(timeIntervalSince1970: 1_796_083_200) // 2026-12-01T00:00:00Z
    private static let now = Date(timeIntervalSince1970: 1_796_119_200) // 2026-12-01T10:00:00Z

    private func report(
        _ source: SourceKind, asOf: Date?, figures: [ReportFigure] = [], rows: [ReportRow] = [],
        breakdown: BreakdownTable? = nil
    ) -> SourceReport {
        SourceReport(
            source: source, query: SourceReportQuery(source: source, range: nil, app: nil, store: nil, now: Self.now),
            scope: SourceOffer.of(source).scope, asOf: asOf, figures: figures, daily: [], rows: rows, notes: [],
            breakdown: breakdown
        )
    }

    @Test func aBreakdownDescribesItsFiguresOnce() {
        let earnings = ReportFigure(
            id: "earnings", title: "Estimated earnings", unit: .money, value: .value(12.5), currency: "USD",
            original: Money(amount: 10, currencyCode: "EUR"), estimated: true
        )
        let share = ReportFigure(id: "crashFreeUsers", title: "Crash-free users", unit: .fraction,
                                 value: .notAvailable(from: .adMob))
        let rows = (0 ..< 120).map { BreakdownRow(key: "k\($0)", label: "Label \($0)", figures: [earnings, share]) }
        let data = Encode.sourceReport(
            report(.adMob, asOf: nil, breakdown: BreakdownTable(.country, sorted: rows)), daily: false
        )
        let breakdown = data["breakdown"]
        #expect(breakdown?["by"] == "country")
        #expect(breakdown?["totalRows"] == 120)
        #expect(breakdown?["truncated"] == true)
        #expect(breakdown?["rows"]?.arrayValue?.count == 50)
        #expect(breakdown?["figures"] == [
            ["id": "earnings", "title": "Estimated earnings", "unit": "money", "currency": "USD", "estimated": true],
            ["id": "crashFreeUsers", "title": "Crash-free users", "unit": "fraction", "currency": .null,
             "estimated": false]
        ])
        #expect(breakdown?["rows"]?.arrayValue?.first == [
            "key": "k0", "label": "Label 0",
            "values": [
                "earnings": 12.5,
                "crashFreeUsers": ["value": .null, "reason": "not_available_from_source", "source": "adMob"]
            ]
        ])
    }

    @Test func aBreakdownWithoutRowsSaysWhetherItWasRead() {
        let written = { (table: BreakdownTable) in
            Encode.sourceReport(report(.adMob, asOf: nil, breakdown: table), daily: false)["breakdown"]
        }
        #expect(written(BreakdownTable(.format, sorted: []))
            == ["by": "format", "figures": [], "rows": [], "totalRows": 0, "truncated": false])
        #expect(written(BreakdownTable(.format, unread: .waiting("Waiting for the next sync"))) == [
            "by": "format", "figures": [], "rows": [],
            "totalRows": ["value": .null, "reason": "waiting", "note": "Waiting for the next sync"],
            "truncated": false
        ])
    }

    @Test func aReportWithoutABreakdownWritesNull() {
        #expect(Encode.sourceReport(report(.adMob, asOf: nil), daily: false)["breakdown"] == .null)
    }

    @Test func dayValuedSourcesGiveAsOfAsADay() {
        for source in [SourceKind.appStoreConnect, .googlePlay, .adMob, .firebaseAnalytics] {
            let data = Encode.sourceReport(report(source, asOf: Self.dec1), daily: false)
            #expect(data["asOf"] == "2026-12-01", "\(source)")
        }
    }

    @Test func revenueCatGivesAsOfAsATime() {
        let data = Encode.sourceReport(report(.revenueCat, asOf: Self.now), daily: false)
        #expect(data["asOf"] == "2026-12-01T10:00:00Z")
        #expect(Encode.sourceReport(report(.revenueCat, asOf: nil), daily: false)["asOf"] == .null)
    }

    @Test func firebaseActiveUsersAreRoundedToOneDecimalAsInGetOverview() {
        let active = ReportFigure(id: "activeUsers", title: "Active users", unit: .count, value: .value(80.0 / 3))
        let sessions = ReportFigure(id: "sessions", title: "Sessions", unit: .count, value: .value(81))
        let row = ReportRow(app: nil, sourceID: "1001", name: "Kiln iOS", store: .appStore, figures: [active])
        let data = Encode.sourceReport(
            report(.firebaseAnalytics, asOf: Self.dec1, figures: [active, sessions], rows: [row]), daily: false
        )
        let figures = data["figures"]?.arrayValue
        #expect(figures?.first?["value"] == ["value": 26.7])
        #expect(figures?.last?["value"] == ["value": 81])
        #expect(data["rows"]?.arrayValue?.first?["figures"]?.arrayValue?.first?["value"] == ["value": 26.7])
    }

    @Test func otherSourcesKeepTheirNumbers() {
        let figure = ReportFigure(id: "activeUsers", title: "Unrounded", unit: .count, value: .value(80.0 / 3))
        let data = Encode.sourceReport(report(.adMob, asOf: nil, figures: [figure]), daily: false)
        #expect(data["figures"]?.arrayValue?.first?["value"] == ["value": .number(finite: 80.0 / 3)])
    }
}
