import DuostoreCore
import Foundation

/// The RevenueCat report, for the whole project. Its first four figures are RevenueCat's current ones, whatever the
/// range; the daily series and the revenue in the range come from the daily charts. Of the days only revenue is added
/// up: subscriptions, trials and MRR are levels, not amounts per day.
extension LiveStore {
    static let revenueCatChartsNotAllowed = "To read daily charts, give the RevenueCat key the permission "
        + "charts_metrics:charts:read."
    static let revenueCatChartsUnreadable = "Some of RevenueCat's daily charts could not be read this time. Duostore "
        + "tries again at the next sync."
    static let revenueCatRangeNote = "The range applies to the daily series and to “Revenue in the range”; the other "
        + "figures are RevenueCat's current ones."
    static let revenueCatNoRevenue = "Duostore has no revenue from RevenueCat for the days of this range."

    /// Why some of the charts have no days, each reason once; empty when all were read or none was asked for yet.
    static func revenueCatChartNotes(_ charts: RevenueCatCharts?) -> [String] {
        let states = Set((charts?.charts ?? []).map(\.state))
        return (states.contains(.notAllowed) ? [revenueCatChartsNotAllowed] : [])
            + (states.contains(.unreadable) ? [revenueCatChartsUnreadable] : [])
    }

    /// The figures of `subscriptionOverview()`, with the amounts in RevenueCat's currency beside them, then those of
    /// the daily charts.
    func revenueCatReport(_ metrics: RevenueCatMetrics, _ query: SourceReportQuery) -> SourceReport {
        let days = DayRanges(query.effectiveRange, now: query.now).current
        let revenue = Self.revenueDays(metrics.charts, days)
        let total = revenueInRange(revenue)
        let figures = currentFigures(metrics) + [total]
        let period = metrics.metric("revenue")?.periodDays.flatMap { days in
            days > 0 ? "Revenue is gross revenue over the last \(days) days." : nil
        }
        let unlisted = Set(figures.compactMap(\.original?.currencyCode)).filter { !self.unlisted($0).isEmpty }
        return SourceReport(
            source: .revenueCat, query: query, scope: .project,
            asOf: metrics.metrics.compactMap(\.updatedAt).max(),
            figures: figures, daily: chartSeries(metrics.charts, days), rows: [],
            notes: [Self.wholeProject, period, Self.unlistedNote(unlisted)].compactMap(\.self)
                + Self.dayNotes(metrics.charts, days, revenue, total.value)
        )
    }

    private func currentFigures(_ metrics: RevenueCatMetrics) -> [ReportFigure] {
        Self.shownMetrics.map { id, isMoney in
            let metric = metrics.metric(id)
            let title = metric?.name ?? id
            let unit: FigureUnit = isMoney ? .money : .count
            let currency = isMoney ? displayCurrency : nil
            guard let metric else {
                return ReportFigure(id: id, title: title, unit: unit, value: .notAvailable(from: .revenueCat),
                                    currency: currency)
            }
            guard isMoney else { return ReportFigure(id: id, title: title, unit: unit, value: .value(metric.value)) }
            let (value, original) = reportMoney(Decimal(metric.value), metrics.currency, from: .revenueCat)
            return ReportFigure(id: id, title: title, unit: unit, value: value, currency: currency, original: original)
        }
    }

    // MARK: - Days

    /// The range's days with revenue, at least one; otherwise why there is none.
    private static func revenueDays(_ charts: RevenueCatCharts?, _ range: [Date]) -> Availability<[DayValue]> {
        guard let charts else { return .waiting(waitingForNextSync) }
        guard let chart = charts.chart("revenue"), chart.state == .loaded else {
            return .notAvailable(from: .revenueCat)
        }
        guard !range.isEmpty else { return .waiting(noDayYet) }
        let days = chart.days.filter { range.contains($0.day) }
        return days.isEmpty ? .notAvailable(from: .revenueCat) : .value(days)
    }

    private func revenueInRange(_ days: Availability<[DayValue]>) -> ReportFigure {
        var original: Money?
        let value = days.flatMap { days in
            let sum = days.reduce(Decimal(0)) { $0 + Decimal($1.value) }
            let (value, amount) = reportMoney(sum, RevenueCatClient.currency, from: .revenueCat)
            original = amount
            return value
        }
        return ReportFigure(id: "revenueInRange", title: "Revenue in the range", unit: .money, value: value,
                            currency: displayCurrency, original: original)
    }

    /// Each chart's days in the range. An amount is converted on its own; without a rate no day has one.
    private func chartSeries(_ charts: RevenueCatCharts?, _ range: [Date]) -> [ReportSeries] {
        Self.shownMetrics.map { id, isMoney in
            let days = (charts?.chart(id)?.days ?? []).filter { range.contains($0.day) }
            guard isMoney else { return ReportSeries(figureID: id, days: days) }
            return ReportSeries(figureID: id, days: days.compactMap { day in
                let money = displayMoney(Decimal(day.value), RevenueCatClient.currency, from: .revenueCat)
                guard case let .value(amount) = money else { return nil }
                return DayValue(day: day.day, value: Self.double(amount.amount))
            })
        }
    }

    /// What the range changes, which days its revenue covers, which can still change, and why charts are missing.
    /// `total` is the revenue in the range as shown.
    private static func dayNotes(
        _ charts: RevenueCatCharts?, _ range: [Date], _ revenue: Availability<[DayValue]>,
        _ total: Availability<Double>
    ) -> [String] {
        let loaded = (charts?.charts ?? []).filter { $0.state == .loaded }
        var notes = loaded.isEmpty ? [] : [revenueCatRangeNote]
        if case let .value(days) = revenue, case .value = total, let newest = days.last?.day {
            notes.append("Revenue in the range adds up RevenueCat's days through \(CurrencyRates.dayText(newest)), "
                + "less refunds and before taxes and store fees"
                + (days.count < range.count { $0 <= newest } ? "; days without a value are not in it." : "."))
        } else if case .notAvailable = revenue, loaded.contains(where: { $0.id == "revenue" }) {
            notes.append(revenueCatNoRevenue)
        }
        if let first = loaded.flatMap(\.incomplete).filter(range.contains).min() {
            notes.append("RevenueCat has not finished the days from \(CurrencyRates.dayText(first)); their values can "
                + "still change.")
        }
        return notes + revenueCatChartNotes(charts)
    }
}
