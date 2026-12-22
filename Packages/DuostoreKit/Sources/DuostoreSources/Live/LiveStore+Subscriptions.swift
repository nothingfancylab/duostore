import DuostoreCore
import Foundation

/// RevenueCat's overview metrics on the overview: the Active subscribers tile, with active trials, MRR and the
/// last 28 days' revenue beside it, and the same figures for MCP. RevenueCat's overview endpoint gives them for
/// the whole project, as of its last computation. Its daily charts are only in the RevenueCat report
/// (LiveStore+RevenueCatReport), so the tile has no change and no trend, and the store and date filters do not apply.
/// Amounts are converted to the
/// display currency with the same rates as revenue.
extension LiveStore {
    static let subscribersTitle = "Active subscribers"
    static let subscriptionsSource = "RevenueCat overview metrics, as of the last sync"
    static let wholeProject = "RevenueCat gives these for the whole project, not per app or store"
    static let subscriptionFunnelRow = ProvenanceRow(label: "Trial starts, paid", text: wholeProject)

    /// RevenueCat's ids of the figures Duostore shows, with whether each is an amount.
    static let shownMetrics: [(id: String, isMoney: Bool)] = [
        ("active_subscriptions", false), ("active_trials", false), ("mrr", true), ("revenue", true)
    ]

    /// The Active subscribers tile: "Needs RevenueCat" until RevenueCat has synced.
    func subscribersKPI() -> KPI {
        let title = Self.subscribersTitle
        guard let metrics = snapshots[.revenueCat]?.subscriptions else {
            if firstSyncFractions[.revenueCat] != nil {
                let note = "Waiting for the first RevenueCat sync"
                return KPI(title: title, value: .waiting(note), delta: nil, sub: note, spark: [],
                           provenance: Provenance(rows: [ProvenanceRow(label: "Source", text: note)]))
            }
            return KPI(title: title, value: .notConnected(.revenueCat), delta: nil, sub: "Needs RevenueCat", spark: [],
                       provenance: Provenance(rows: [ProvenanceRow(label: "Source", text: "Not connected")]))
        }
        let active = metrics.metric("active_subscriptions")
        let trials = metrics.metric("active_trials").map { "\(Format.count($0.value)) active trials" }
            ?? "Active trials not available from RevenueCat"
        let mrr = moneyText(metrics, "mrr").map { " · MRR \($0)" } ?? ""
        return KPI(
            title: title,
            value: active.map { .value(Format.count($0.value)) } ?? .notAvailable(from: .revenueCat),
            delta: nil, sub: trials + mrr, spark: [],
            provenance: subscriptionProvenance(metrics),
            covers: active == nil ? .none : Coverage(stores: [], sources: [.revenueCat])
        )
    }

    /// The figures for MCP; nil until RevenueCat has synced.
    func subscriptionOverview() -> SubscriptionOverview? {
        guard let metrics = snapshots[.revenueCat]?.subscriptions else { return nil }
        let figures = Self.shownMetrics.map { id, isMoney in
            let metric = metrics.metric(id)
            let title = metric?.name ?? id
            let days = metric?.periodDays ?? (id == "revenue" ? 28 : 0)
            guard let metric else {
                return SubscriptionFigure(id: id, title: title, value: .notAvailable(from: .revenueCat),
                                          currency: isMoney ? displayCurrency : nil, periodDays: days)
            }
            guard isMoney else {
                return SubscriptionFigure(id: id, title: title, value: .value(metric.value), currency: nil,
                                          periodDays: days)
            }
            let value: Availability<Double> = switch money(metrics, metric) {
            case let .value(money): .value(Self.double(money.amount))
            case let .waiting(note): .waiting(note)
            default: .notAvailable(from: .revenueCat)
            }
            return SubscriptionFigure(id: id, title: title, value: value, currency: displayCurrency, periodDays: days)
        }
        return SubscriptionOverview(
            source: .revenueCat, project: metrics.projectName ?? metrics.projectID,
            updatedAt: metrics.metrics.compactMap(\.updatedAt).max(), figures: figures
        )
    }

    /// The funnel's "Trial starts" and "Paid" once RevenueCat has synced: still no value, since RevenueCat's
    /// figures are for the whole project, but named as RevenueCat's.
    func subscriptionFunnel(_ steps: [FunnelStep]) -> [FunnelStep] {
        guard snapshots[.revenueCat]?.subscriptions != nil else { return steps }
        return steps.map { step in
            guard ["Trial starts", "Paid"].contains(step.title) else { return step }
            return FunnelStep(title: step.title, value: .notAvailable(from: .revenueCat), ofPrevious: nil)
        }
    }

    // MARK: - Parts

    /// An amount in the display currency; waiting until rates are in hand.
    private func money(_ metrics: RevenueCatMetrics, _ metric: RevenueCatMetric) -> Availability<Money> {
        let amount = Money(amount: Decimal(metric.value), currencyCode: metrics.currency)
        guard let rates, rates.lists(displayCurrency) else {
            return metrics.currency == displayCurrency ? .value(amount) : .waiting(Self.waitingForRates)
        }
        guard let converted = rates.convert(amount, to: displayCurrency)
        else { return .notAvailable(from: .revenueCat) }
        return .value(Money(amount: Self.rounded(converted.amount), currencyCode: displayCurrency))
    }

    private func moneyText(_ metrics: RevenueCatMetrics, _ id: String) -> String? {
        guard let metric = metrics.metric(id), case let .value(money) = money(metrics, metric) else { return nil }
        return Format.money(money)
    }

    private func subscriptionProvenance(_ metrics: RevenueCatMetrics) -> Provenance {
        let row = ProvenanceRow.init(label:text:)
        let absent = "Not available from RevenueCat"
        var rows = [
            row("Source", Self.subscriptionsSource),
            row("Project", metrics.projectName ?? metrics.projectID),
            row("Scope", Self.wholeProject + "; the store filter and the date range do not apply"),
            row("Trials", metrics.metric("active_trials") == nil ? absent : "Active free trials now"),
            row("MRR", moneyText(metrics, "mrr").map { "\($0), monthly recurring revenue of active paid subscriptions" }
                ?? absent),
            row("Revenue", moneyText(metrics, "revenue").map {
                "\($0), gross revenue of the last \(metrics.metric("revenue")?.periodDays ?? 28) days, "
                    + "before store fees and taxes"
            } ?? absent)
        ]
        if metrics.currency != displayCurrency {
            if let rates, rates.lists(displayCurrency) {
                rows += Self.conversionRows(rates: rates, code: displayCurrency, unlisted: [])
            } else {
                rows.append(row("Currency", Self.waitingForRates))
            }
        }
        if let updated = metrics.metrics.compactMap(\.updatedAt).max() {
            rows.append(row("Updated", "RevenueCat computed these on \(Self.timeText(updated))"))
        }
        return Provenance(rows: rows)
    }

    /// "Dec 1, 2026, 10:00 UTC".
    static func timeText(_ date: Date) -> String {
        var time = Date.FormatStyle().hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
        time.locale = Locale(identifier: "en_GB")
        time.timeZone = .gmt
        return "\(CurrencyRates.dayText(date)), \(date.formatted(time)) UTC"
    }
}
