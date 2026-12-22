import DuostoreCore
import Foundation

/// The AdMob report. Its breakdowns split each ad app's own sums by fixed shares, so they add up to the totals.
extension DemoWorld {
    static let unmatchedAdApp = "Old Prototype"

    /// Summed AdMob counts, with the earnings in cents so that the parts of a breakdown add up exactly.
    private struct AdSums {
        var cents = 0
        var impressions = 0
        var clicks = 0
        var requests = 0
        var matched = 0

        static func + (lhs: AdSums, rhs: AdSums) -> AdSums {
            AdSums(cents: lhs.cents + rhs.cents, impressions: lhs.impressions + rhs.impressions,
                   clicks: lhs.clicks + rhs.clicks, requests: lhs.requests + rhs.requests,
                   matched: lhs.matched + rhs.matched)
        }
    }

    /// One part of every ad app's figures: its share of the counts and of the earnings. The shares of a list add
    /// up to 1.
    private struct AdPart {
        let key: String
        let label: String
        let traffic: Double
        let earnings: Double
    }

    private struct AdEntry {
        let key: String
        let label: String
        let sums: AdSums
    }

    private static let adCountries = [
        AdPart(key: "US", label: "United States", traffic: 0.3, earnings: 0.48),
        AdPart(key: "DE", label: "Germany", traffic: 0.14, earnings: 0.17),
        AdPart(key: "GB", label: "United Kingdom", traffic: 0.12, earnings: 0.14),
        AdPart(key: "JP", label: "Japan", traffic: 0.12, earnings: 0.11),
        AdPart(key: "BR", label: "Brazil", traffic: 0.17, earnings: 0.05),
        AdPart(key: "TR", label: "Türkiye", traffic: 0.15, earnings: 0.05)
    ]

    /// Every ad app has one ad unit per format.
    private static let adFormats = [
        AdPart(key: "banner", label: "banner", traffic: 0.66, earnings: 0.28),
        AdPart(key: "interstitial", label: "interstitial", traffic: 0.24, earnings: 0.42),
        AdPart(key: "rewarded", label: "rewarded", traffic: 0.1, earnings: 0.3)
    ]

    /// One row per ad app over the range, and one that matches no app; every figure is an estimate. The total adds
    /// the kept rows, the unmatched one included unless an app filter is set.
    func adMobReport(_ query: SourceReportQuery, _ window: DayWindow) -> SourceReport {
        let prototype = adRow(nil, name: Self.unmatchedAdApp, store: .appStore, key: "admob-old-prototype")
        let rows = kept(adRows(prefix: "admob") + [prototype], query)
        let range = window.current
        let isEmpty = keepsNothing(rows, query)
        return SourceReport(
            source: .adMob, query: query, scope: .perApp, asOf: days.last,
            figures: adMobFigures(isEmpty ? nil : rows.map { adSums($0, range) }.reduce(AdSums(), +)),
            daily: isEmpty ? [] : [
                series("earnings", total(rows, \.earnings, range), range),
                series("impressions", total(rows, \.impressions, range), range),
                series("clicks", total(rows, \.clicks, range), range),
                series("adRequests", total(rows, \.adRequests, range), range)
            ],
            rows: rows.map { row in
                ReportRow(app: row.app, sourceID: row.sourceID, name: row.name, store: row.store,
                          figures: adMobFigures(adSums(row, range)))
            },
            notes: [], breakdown: query.breakdown.map {
                isEmpty ? BreakdownTable($0, unread: .notAvailable(from: .adMob)) : adMobBreakdown($0, rows, range)
            }
        )
    }

    private func adSums(_ row: AdRow, _ range: Range<Int>) -> AdSums {
        let sum = { (values: [Double]) in Int(range.reduce(0) { $0 + values[$1] }.rounded()) }
        return AdSums(cents: sum(row.earnings.map { $0 * 100 }), impressions: sum(row.impressions),
                      clicks: sum(row.clicks), requests: sum(row.adRequests), matched: sum(row.matchedRequests))
    }

    /// The seven figures; not available when `sums` is nil, and a ratio also when it would divide by zero.
    private func adMobFigures(_ sums: AdSums?) -> [ReportFigure] {
        let absent = Availability<Double>.notAvailable(from: .adMob)
        let count = { (id: String, title: String, value: KeyPath<AdSums, Int>) in
            countFigure(id, title, sums.map { .value(Double($0[keyPath: value])) } ?? absent, estimated: true)
        }
        let ratio = { (part: KeyPath<AdSums, Int>, whole: KeyPath<AdSums, Int>) in
            guard let sums, sums[keyPath: whole] > 0 else { return absent }
            return .value(Double(sums[keyPath: part]) / Double(sums[keyPath: whole]))
        }
        // Rounded to cents, as a live report has it.
        let rpm: Availability<Double> = if let sums, sums.impressions > 0 {
            .value((Double(sums.cents) * 1000 / Double(sums.impressions)).rounded() / 100)
        } else {
            absent
        }
        return [
            moneyFigure("earnings", "Estimated earnings", sums.map { .value(Double($0.cents) / 100) } ?? absent,
                        estimated: true),
            count("impressions", "Impressions", \.impressions),
            count("clicks", "Clicks", \.clicks),
            count("adRequests", "Ad requests", \.requests),
            ReportFigure(id: "matchRate", title: "Match rate", unit: .fraction,
                         value: ratio(\.matched, \.requests), estimated: true),
            ReportFigure(id: "clickRate", title: "Click rate", unit: .fraction,
                         value: ratio(\.clicks, \.impressions), estimated: true),
            moneyFigure("rpm", "Earnings per 1,000 impressions", rpm, estimated: true)
        ]
    }

    // MARK: - Breakdowns

    private func adMobBreakdown(_ breakdown: ReportBreakdown, _ rows: [AdRow], _ range: Range<Int>) -> BreakdownTable {
        let parts = breakdown == .country ? Self.adCountries : Self.adFormats
        let split = rows.map { Self.split(adSums($0, range), by: parts) }
        var entries: [AdEntry] = []
        if breakdown == .adUnit {
            for (row, sums) in zip(rows, split) {
                entries += zip(parts, sums).map { part, sums in
                    AdEntry(key: "\(row.sourceID)-\(part.key)", label: "\(row.name) \(part.label)", sums: sums)
                }
            }
        } else if !rows.isEmpty {
            entries = parts.enumerated().map { index, part in
                AdEntry(key: part.key, label: part.label, sums: split.reduce(AdSums()) { $0 + $1[index] })
            }
        }
        let sorted = entries.sorted { ($0.sums.cents, $0.sums.impressions) > ($1.sums.cents, $1.sums.impressions) }
        return BreakdownTable(breakdown, sorted: sorted.map {
            BreakdownRow(key: $0.key, label: $0.label, figures: adMobFigures($0.sums))
        })
    }

    private static func split(_ sums: AdSums, by parts: [AdPart]) -> [AdSums] {
        let traffic = parts.map(\.traffic)
        let cents = split(sums.cents, by: parts.map(\.earnings)), impressions = split(sums.impressions, by: traffic)
        let clicks = split(sums.clicks, by: traffic), requests = split(sums.requests, by: traffic)
        let matched = split(sums.matched, by: traffic)
        return parts.indices.map {
            AdSums(cents: cents[$0], impressions: impressions[$0], clicks: clicks[$0], requests: requests[$0],
                   matched: matched[$0])
        }
    }

    /// Whole parts of `total` by `shares`: each ends at the rounded running share, so they add up to `total`.
    private static func split(_ total: Int, by shares: [Double]) -> [Int] {
        var share = 0.0, given = 0
        return shares.map { next in
            share += next
            let end = Int((Double(total) * share).rounded())
            defer { given = end }
            return end - given
        }
    }
}
