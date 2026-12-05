import DuostoreCore
import Foundation

/// Net revenue from App Store Connect sales reports: the proceeds of every line (paid downloads,
/// purchases, refunds as negative amounts), summed per currency and converted to the display currency
/// with the latest European Central Bank rates. Every day uses those latest rates. Same day range as
/// downloads: up to yesterday.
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

    /// The Net revenue tile; nil when the App Store is not in the filter or has not synced.
    func revenueKPI(_ query: MetricQuery, apps: [AppSummary]) -> KPI? {
        guard let snapshot = appStoreSales(query.store) else { return nil }
        let title = "Net revenue"
        switch revenueBasis(snapshot) {
        case let .missing(sentence):
            return KPI(title: title, value: .notAvailable(from: .appStoreConnect), delta: nil, sub: sentence,
                       spark: [], provenance: Provenance(rows: [ProvenanceRow(label: "Source", text: sentence)]))
        case let .waiting(note):
            return KPI(title: title, value: .waiting(note), delta: nil, sub: note, spark: [], provenance: Provenance(
                rows: [ProvenanceRow(label: "Source", text: Self.salesSource),
                       ProvenanceRow(label: "Currency", text: note)]
            ))
        case let .ready(rates, code):
            let ranges = DayRanges(query.range, now: query.now)
            let ids = Set(apps.map(\.id))
            let current = Self.dailyRevenue(snapshot.sales, apps: ids, days: ranges.current, rates: rates, to: code)
            let previous = Self.dailyRevenue(snapshot.sales, apps: ids, days: ranges.previous, rates: rates, to: code)
            return KPI(
                title: title,
                value: .value(Format.money(Money(amount: current.total, currencyCode: code))),
                delta: Delta(current: Self.double(current.total), previous: Self.double(previous.total)),
                sub: Self.unlistedNote(current.unlisted) ?? Self.revenueSub,
                spark: zip(ranges.current, current.daily).map { DayValue(day: $0, value: Self.double($1)) },
                provenance: Self.revenueProvenance(query, rates: rates, code: code, unlisted: current.unlisted)
            )
        }
    }

    /// One app's net revenue and its trend per day; nil when the App Store is not in the filter or has
    /// not synced.
    func pulseRevenue(of app: AppID, _ query: MetricQuery) -> (value: Availability<Money>, trend: [DayValue])? {
        guard let snapshot = appStoreSales(query.store) else { return nil }
        switch revenueBasis(snapshot) {
        case .missing:
            return (.notAvailable(from: .appStoreConnect), [])
        case let .waiting(note):
            return (.waiting(note), [])
        case let .ready(rates, code):
            let days = DayRanges(query.range, now: query.now).current
            let revenue = Self.dailyRevenue(snapshot.sales, apps: [app], days: days, rates: rates, to: code)
            let trend = zip(days, revenue.daily).map { DayValue(day: $0, value: Self.double($1)) }
            return (.value(Money(amount: Self.rounded(revenue.total), currencyCode: code)), trend)
        }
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
        _ query: MetricQuery, rates: CurrencyRates, code: String, unlisted: Set<String>
    ) -> Provenance {
        Provenance(rows: [
            ProvenanceRow(label: "Source", text: salesSource),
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
