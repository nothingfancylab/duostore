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

    @Test func aBreakdownIsWrittenWithItsRowsAndTotal() {
        let figure = ReportFigure(
            id: "crashFreeUsers", title: "Crash-free users", unit: .fraction, value: .value(0.98765)
        )
        let rows = (0 ..< 120).map { BreakdownRow(key: "k\($0)", label: "Label \($0)", figures: [figure]) }
        let data = Encode.sourceReport(
            report(.adMob, asOf: nil, breakdown: BreakdownTable(.country, sorted: rows)), daily: false
        )
        let breakdown = data["breakdown"]
        #expect(breakdown?["by"] == "country")
        #expect(breakdown?["totalRows"] == 120)
        #expect(breakdown?["truncated"] == true)
        #expect(breakdown?["rows"]?.arrayValue?.count == 50)
        let first = breakdown?["rows"]?.arrayValue?.first
        #expect(first?["key"] == "k0")
        #expect(first?["label"] == "Label 0")
        let written = first?["figures"]?.arrayValue?.first
        #expect(written?["id"] == "crashFreeUsers")
        #expect(written?["unit"] == "fraction")
        #expect(written?["value"] == ["value": 0.98765])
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
