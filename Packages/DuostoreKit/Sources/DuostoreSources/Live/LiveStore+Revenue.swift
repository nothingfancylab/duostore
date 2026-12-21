import DuostoreCore
import Foundation

/// Net revenue from App Store Connect sales reports and Google Play earnings reports: the proceeds of every
/// line (paid downloads, purchases, refunds as negative amounts), summed per currency and converted to the
/// display currency with the latest European Central Bank rates. Every day uses those latest rates. Same day
/// range as downloads: up to yesterday. Google Play's part is in LiveStore+PlayRevenue.
extension LiveStore {
    static let waitingForRates = "Waiting for exchange rates"
    static let revenueSub = "Proceeds after Apple’s commission"

    /// What the revenue numbers can be built from.
    enum RevenueBasis {
        /// Sales are missing; the sentence says why.
        case missing(String)
        case waiting(String)
        case ready(CurrencyRates, code: String)
    }

    /// Proceeds converted to one currency, and the currencies that could not be.
    struct Converted {
        var amount: Decimal = 0
        var unlisted: Set<String> = []
    }

    /// One value per day, and the currencies left out on any of them.
    struct DailyRevenue {
        var daily: [Decimal] = []
        var unlisted: Set<String> = []

        var total: Decimal {
            daily.reduce(0, +)
        }
    }

    func revenueBasis(_ snapshot: SourceSnapshot) -> RevenueBasis {
        if let missing = Self.missingSales(snapshot.salesState) {
            return .missing(missing)
        }
        guard let rates, rates.lists(displayCurrency) else { return .waiting(Self.waitingForRates) }
        return .ready(rates, code: displayCurrency)
    }

    /// Proceeds summed per currency first, so each currency is converted once. A currency whose proceeds
    /// add up to zero (free downloads) is never reported as left out.
    static func converted(_ entries: [SalesEntry], rates: CurrencyRates, to code: String) -> Converted {
        var byCurrency: [String: Decimal] = [:]
        for entry in entries where entry.proceeds != 0 {
            byCurrency[entry.currency, default: 0] += entry.proceeds
        }
        var result = Converted()
        for (currency, amount) in byCurrency where amount != 0 {
            if let money = rates.convert(Money(amount: amount, currencyCode: currency), to: code) {
                result.amount += money.amount
            } else {
                result.unlisted.insert(currency)
            }
        }
        return result
    }

    static func dailyRevenue(
        _ sales: [SalesEntry], apps: Set<AppID>, days: [Date], rates: CurrencyRates, to code: String
    ) -> DailyRevenue {
        let shown = Set(days)
        let byDay = Dictionary(grouping: sales.filter { apps.contains($0.app) && shown.contains($0.day) }, by: \.day)
        var result = DailyRevenue()
        for day in days {
            let converted = converted(byDay[day] ?? [], rates: rates, to: code)
            result.daily.append(converted.amount)
            result.unlisted.formUnion(converted.unlisted)
        }
        return result
    }

    /// The Net revenue tile; nil when no store in the filter has synced sales (Google Play has them only with
    /// a reports address).
    func revenueKPI(_ query: MetricQuery, apps: [AppSummary]) -> KPI? {
        guard let parts = revenueParts(query.store) else { return nil }
        let title = "Net revenue"
        guard parts.hasExact else {
            let kind = parts.missing.first?.kind ?? .appStoreConnect
            let sentence = parts.missing.first?.sentence ?? ""
            return KPI(title: title, value: .notAvailable(from: kind), delta: nil, sub: sentence, spark: [],
                       provenance: Provenance(rows: [ProvenanceRow(label: "Source", text: sentence)]))
        }
        guard let rates, rates.lists(displayCurrency) else {
            let note = Self.waitingForRates
            return KPI(title: title, value: .waiting(note), delta: nil, sub: note, spark: [], provenance: Provenance(
                rows: [ProvenanceRow(label: "Source", text: Self.revenueSource(parts)),
                       ProvenanceRow(label: "Currency", text: note)]
            ))
        }
        let code = displayCurrency
        let ranges = DayRanges(query.range, now: query.now)
        let ids = Set(apps.map(\.id))
        let current = Self.dailyRevenue(parts.exact, apps: ids, days: ranges.current, rates: rates, to: code)
        let previous = Self.dailyRevenue(parts.exact, apps: ids, days: ranges.previous, rates: rates, to: code)
        let shown = Set(ranges.current)
        let estimate = Self.converted(parts.estimate.filter { ids.contains($0.app) && shown.contains($0.day) },
                                      rates: rates, to: code)
        let estimateText = estimate.amount == 0 ? nil
            : Format.money(Money(amount: Self.rounded(estimate.amount), currencyCode: code))
        let unlisted = current.unlisted.union(estimate.unlisted)
        let waits = parts.waitsForEarnings(ranges.current)
        var sub = waits ? Self.waitingForEarnings
            : Self.unlistedNote(unlisted) ?? (parts.play == nil ? Self.revenueSub : Self.storesRevenueSub)
        if let estimateText {
            sub += " · + \(estimateText) Google Play sales (estimated)"
        }
        // Google Play earnings in a range that runs past its earnings reports would make the two ranges unlike.
        // The estimate is never in the value, so it does not.
        let compared = Set(ranges.current + ranges.previous)
        let playCounts = (parts.play ?? []).contains {
            $0.proceeds != 0 && ids.contains($0.app) && compared.contains($0.day)
        }
        let unlike = waits || (parts.passesEarnings(ranges.current) && playCounts)
        return KPI(
            title: title,
            value: waits ? .waiting(Self.waitingForEarnings)
                : .value(Format.money(Money(amount: current.total, currencyCode: code))),
            delta: unlike ? nil : Delta(current: Self.double(current.total), previous: Self.double(previous.total)),
            sub: sub,
            spark: zip(ranges.current, current.daily).map { DayValue(day: $0, value: Self.double($1)) },
            provenance: Provenance(rows: Self.revenueProvenance(
                query, rates: rates, code: code, unlisted: unlisted, source: Self.revenueSource(parts)
            ).rows + Self.playRows(parts, estimate: estimateText)),
            covers: waits ? .none : parts.coverage(ranges.current)
        )
    }

    /// One app's net revenue and its trend per day, from the stores it is on; nil when none of them is in the
    /// filter with synced sales.
    func pulseRevenue(of app: AppID, _ query: MetricQuery) -> (value: Availability<Money>, trend: [DayValue])? {
        guard let parts = revenueParts(query.store, app: app) else { return nil }
        guard parts.hasExact else { return (.notAvailable(from: parts.missing.first?.kind ?? .appStoreConnect), []) }
        guard let rates, rates.lists(displayCurrency) else { return (.waiting(Self.waitingForRates), []) }
        let days = DayRanges(query.range, now: query.now).current
        if parts.waitsForEarnings(days) {
            return (.waiting(Self.waitingForEarnings), [])
        }
        let revenue = Self.dailyRevenue(parts.exact, apps: [app], days: days, rates: rates, to: displayCurrency)
        let trend = zip(days, revenue.daily).map { DayValue(day: $0, value: Self.double($1)) }
        return (.value(Money(amount: Self.rounded(revenue.total), currencyCode: displayCurrency)), trend)
    }

    /// "Without 1 currency the rates do not list: RUB"; nil when every amount was converted.
    static func unlistedNote(_ unlisted: Set<String>) -> String? {
        guard !unlisted.isEmpty else { return nil }
        let noun = unlisted.count == 1 ? "currency" : "currencies"
        return "Without \(unlisted.count) \(noun) the rates do not list: \(unlisted.sorted().joined(separator: ", "))"
    }

    static func conversionRows(rates: CurrencyRates, code: String, unlisted: Set<String>) -> [ProvenanceRow] {
        var rows = [
            ProvenanceRow(
                label: "Currency",
                text: "Converted to \(code) with European Central Bank reference rates of \(rates.dateText)"
            ),
            ProvenanceRow(label: "Rates", text: "The latest rates for every day of the range; for information only")
        ]
        if let note = unlistedNote(unlisted) {
            rows.append(ProvenanceRow(label: "Left out", text: note))
        }
        return rows
    }

    static func revenueProvenance(
        _ query: MetricQuery, rates: CurrencyRates, code: String, unlisted: Set<String>, source: String = salesSource
    ) -> Provenance {
        Provenance(rows: [
            ProvenanceRow(label: "Source", text: source),
            ProvenanceRow(label: "Counts", text: "Proceeds of downloads and purchases, less refunds"),
            ProvenanceRow(label: "Range", text: query.range.title(lastDay: UTCDays.start(of: query.now)))
        ] + conversionRows(rates: rates, code: code, unlisted: unlisted) + [
            ProvenanceRow(
                label: "Time zone",
                text: "The store’s own report day, up to yesterday; a day’s report arrives the next day"
            )
        ])
    }

    static func double(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }

    /// Two decimals, where an amount becomes `Money`, so it does not carry a long tail from the division.
    static func rounded(_ value: Decimal) -> Decimal {
        var source = value
        var result = Decimal()
        NSDecimalRound(&result, &source, 2, .plain)
        return result
    }
}
