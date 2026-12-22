import DuostoreCore
import Foundation

/// What the day rows and the detail rows both give.
private protocol AdEarningRow {
    var earningsMicros: Int64 { get }
    var impressions: Double { get }
}

extension AdMobDayRow: AdEarningRow {}
extension AdMobDetailRow: AdEarningRow {}

/// The AdMob report. Earnings and impressions come from the day rows, as `adsOverview` gives them; clicks and
/// requests from the detail per country, so they need a detail that could be read. A breakdown's rows come from
/// the detail alone. Every figure is AdMob's estimate.
extension LiveStore {
    static let waitingForNextSync = "Waiting for the next sync"
    static let adDetailNotAllowed = "AdMob did not let Duostore read clicks, requests and breakdowns."
    static let adDetailUnreadable = "AdMob's clicks, requests and breakdowns could not be read this time. "
        + "Duostore tries again at the next sync."
    static let unknownLabel = "Unknown"

    /// Summed earnings, in millionths of AdMob's currency, and impressions.
    private struct AdEarned {
        var micros = Decimal(0)
        var impressions = 0.0

        init(_ rows: [some AdEarningRow]) {
            for row in rows {
                micros += Decimal(row.earningsMicros)
                impressions += row.impressions
            }
        }
    }

    /// Summed clicks and requests.
    private struct AdCounts {
        var clicks = 0.0
        var requests = 0.0
        var matched = 0.0

        init(_ rows: [AdMobDetailRow]) {
            for row in rows {
                clicks += row.clicks
                requests += row.requests
                matched += row.matched
            }
        }
    }

    /// One row per AdMob app over the range's days; the totals are those of the kept rows.
    func adMobReport(_ data: AdMobData, _ snapshot: SourceSnapshot, _ query: SourceReportQuery) -> SourceReport {
        let days = DayRanges(query.effectiveRange, now: query.now).current, shown = Set(days)
        let detail = Self.readDetail(data)
        let earned = Dictionary(grouping: data.days.filter { shown.contains($0.day) }, by: \.appID)
        let countries = detail.map { detail in
            Dictionary(grouping: detail.countries.filter { shown.contains($0.day) }, by: \.appID)
        }
        let rows = data.apps.compactMap { app -> DuostoreCore.ReportRow? in
            let store = Self.reportStore(ofPlatform: app.platform), matched = matchedApp(app)
            guard Self.keeps(query, store: store, app: matched) else { return nil }
            return DuostoreCore.ReportRow(
                app: matched, sourceID: app.appID, name: app.name, store: store,
                figures: adMobFigures(AdEarned(earned[app.appID] ?? []),
                                      countries.map { AdCounts($0[app.appID] ?? []) }, data.currency)
            )
        }
        let apps = Set(rows.map(\.sourceID))
        let asOf = Self.lastDay(data.days.map(\.day), snapshot)
        // A later day has not been read, which is not the same as a day without earnings.
        let readDays = days.filter { day in asOf.map { day <= $0 } ?? false }
        let isEmpty = Self.keepsNothing(query, rowCount: rows.count)
        let total = isEmpty
            ? adMobTotal(nil, .notAvailable(from: .adMob), readDays, data.currency)
            : adMobTotal(apps.flatMap { earned[$0] ?? [] },
                         countries.map { byApp in apps.flatMap { byApp[$0] ?? [] } }, readDays, data.currency)
        let unlistedNote = rows.isEmpty ? nil : Self.unlistedNote(unlisted(data.currency))
        return SourceReport(
            source: .adMob, query: query, scope: .perApp, asOf: asOf,
            figures: total.figures, daily: total.daily, rows: rows,
            notes: [unlistedNote, Self.detailNote(data, query)].compactMap(\.self),
            breakdown: query.breakdown.map { breakdown in
                adMobBreakdown(breakdown, isEmpty ? .notAvailable(from: .adMob) : detail, data.currency) {
                    apps.contains($0.appID) && shown.contains($0.day)
                }
            }
        )
    }

    // MARK: - The detail

    /// The detail when it was read; waiting when the data was stored before Duostore read it.
    private static func readDetail(_ data: AdMobData) -> Availability<AdMobDetail> {
        guard let detail = data.detail else { return .waiting(waitingForNextSync) }
        return detail.state == .loaded ? .value(detail) : .notAvailable(from: .adMob)
    }

    /// Why the figures that need the detail have no value. Waiting is in the figures themselves, so it is a note
    /// only beside a breakdown, which is then empty.
    private static func detailNote(_ data: AdMobData, _ query: SourceReportQuery) -> String? {
        switch data.detail?.state {
        case .loaded: nil
        case .notAllowed: adDetailNotAllowed
        case .unreadable: adDetailUnreadable
        case nil: query.breakdown == nil ? nil : waitingForNextSync
        }
    }

    // MARK: - Figures

    /// The totals of the kept rows, with their series over `days` (the range's days that were read); not available
    /// when `earned` is nil (filters that keep no app).
    private func adMobTotal(
        _ earned: [AdMobDayRow]?, _ countries: Availability<[AdMobDetailRow]>, _ days: [Date], _ currency: String
    ) -> Figures {
        let figures = adMobFigures(earned.map(AdEarned.init), countries.map(AdCounts.init), currency)
        let earnedByDay = Dictionary(grouping: earned ?? [], by: \.day)
        let earnedDays = earned == nil ? [] : days.map { (day: $0, earned: AdEarned(earnedByDay[$0] ?? [])) }
        var countDays: [(day: Date, counts: AdCounts)] = []
        if case let .value(rows) = countries {
            let byDay = Dictionary(grouping: rows, by: \.day)
            countDays = days.map { (day: $0, counts: AdCounts(byDay[$0] ?? [])) }
        }
        return Figures(figures: figures, daily: [
            // Without a rate no day has a value.
            ReportSeries(figureID: "earnings", days: earnedDays.compactMap { entry in
                let money = displayMoney(entry.earned.micros / 1_000_000, currency, from: .adMob)
                guard case let .value(amount) = money else { return nil }
                return DayValue(day: entry.day, value: Self.double(amount.amount))
            }),
            ReportSeries(figureID: "impressions", days: earnedDays.map {
                DayValue(day: $0.day, value: $0.earned.impressions)
            }),
            ReportSeries(figureID: "clicks", days: countDays.map { DayValue(day: $0.day, value: $0.counts.clicks) }),
            ReportSeries(figureID: "adRequests", days: countDays.map {
                DayValue(day: $0.day, value: $0.counts.requests)
            })
        ])
    }

    /// The seven figures in the offer's order. Each ratio is worked out from the sums, never from other ratios.
    private func adMobFigures(
        _ earned: AdEarned?, _ counts: Availability<AdCounts>, _ currency: String
    ) -> [ReportFigure] {
        let impressions = earned?.impressions ?? 0
        let money = { (id: String, title: String, amount: Decimal?) in
            let (value, original) = amount.map { self.reportMoney($0, currency, from: .adMob) }
                ?? (.notAvailable(from: .adMob), nil)
            return ReportFigure(id: id, title: title, unit: .money, value: value, currency: self.displayCurrency,
                                original: original, estimated: true)
        }
        let figure = { (id: String, title: String, unit: FigureUnit, value: Availability<Double>) in
            ReportFigure(id: id, title: title, unit: unit, value: value, estimated: true)
        }
        return [
            money("earnings", "Estimated earnings", earned.map { $0.micros / 1_000_000 }),
            figure("impressions", "Impressions", .count, earned.map { .value($0.impressions) }
                ?? .notAvailable(from: .adMob)),
            figure("clicks", "Clicks", .count, counts.map(\.clicks)),
            figure("adRequests", "Ad requests", .count, counts.map(\.requests)),
            figure("matchRate", "Match rate", .fraction, counts.flatMap { Self.ratio($0.matched, of: $0.requests) }),
            figure("clickRate", "Click rate", .fraction, counts.flatMap { Self.ratio($0.clicks, of: impressions) }),
            money("rpm", "Earnings per 1,000 impressions", earned.flatMap { earned in
                impressions > 0 ? earned.micros / 1000 / Decimal(impressions) : nil
            })
        ]
    }

    private static func ratio(_ part: Double, of whole: Double) -> Availability<Double> {
        whole > 0 ? .value(part / whole) : .notAvailable(from: .adMob)
    }

    // MARK: - Breakdowns

    /// The detail rows `isKept` keeps, added up per country, ad unit or format; without a detail, why there is
    /// none. The order is by the amounts in AdMob's own currency, so it does not depend on a rate.
    private func adMobBreakdown(
        _ breakdown: ReportBreakdown, _ detail: Availability<AdMobDetail>, _ currency: String,
        isKept: (AdMobDetailRow) -> Bool
    ) -> BreakdownTable {
        guard case let .value(detail) = detail else {
            return BreakdownTable(breakdown, unread: detail.map { _ in 0 })
        }
        let rows = (breakdown == .country ? detail.countries : detail.units).filter(isKept)
        let groups = Dictionary(grouping: rows) { breakdown == .format ? $0.format ?? "" : $0.key }
            .map { (key: $0.key, earned: AdEarned($0.value), counts: AdCounts($0.value)) }
            .sorted { lhs, rhs in
                if lhs.earned.micros != rhs.earned.micros { return lhs.earned.micros > rhs.earned.micros }
                if lhs.earned.impressions != rhs.earned.impressions {
                    return lhs.earned.impressions > rhs.earned.impressions
                }
                return lhs.key < rhs.key
            }
        let unitNames = Dictionary(detail.unitNames.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        return BreakdownTable(breakdown, sorted: groups.map { group in
            BreakdownRow(key: group.key, label: Self.label(group.key, breakdown, unitNames: unitNames),
                         figures: adMobFigures(group.earned, .value(group.counts), currency))
        })
    }

    private static func label(_ key: String, _ breakdown: ReportBreakdown, unitNames: [String: String]) -> String {
        if key.isEmpty { return unknownLabel }
        switch breakdown {
        case .country:
            // ZZ is the region code for an unknown country.
            return key == "ZZ" ? unknownLabel : countryName(key)
        case .adUnit:
            return unitNames[key].flatMap { $0.isEmpty ? nil : $0 } ?? key
        case .format, .event, .version:
            return key
        }
    }
}
