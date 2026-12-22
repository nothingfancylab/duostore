import DuostoreCore
import Foundation

/// One report per source, built from that source's own snapshot only, never combined with another source. The
/// App Store Connect and Google Play reports are in LiveStore+StoreReports, the RevenueCat report in
/// LiveStore+RevenueCatReport, the AdMob report in LiveStore+AdMobReport and the Firebase Analytics report in
/// LiveStore+FirebaseReport.
extension LiveStore {
    /// A money amount of a report: its value in the display currency, the amount in the source's own currency
    /// (nil when the amounts mix currencies), and the currencies the rates do not list.
    struct ReportAmount {
        var value: Availability<Double>
        var original: Money?
        var unlisted: Set<String> = []
    }

    /// Checks the filters first, then that the source has synced, then that the app is one of `apps()`.
    public func sourceReport(_ query: SourceReportQuery) async throws -> SourceReport {
        let query = try query.validated()
        guard let snapshot = snapshots[query.source] else { throw SourceReportError.noData(query.source) }
        if let app = query.app, !allApps.contains(where: { $0.id == app }) {
            throw RepositoryError.unknownApp(app)
        }
        switch query.source {
        case .appStoreConnect:
            return appStoreConnectReport(snapshot, query)
        case .googlePlay:
            return googlePlayReport(snapshot, query)
        case .revenueCat:
            guard let metrics = snapshot.subscriptions else { throw SourceReportError.noData(.revenueCat) }
            return revenueCatReport(metrics, query)
        case .adMob:
            guard let data = snapshot.adMob else { throw SourceReportError.noData(.adMob) }
            return adMobReport(data, snapshot, query)
        case .firebaseAnalytics:
            guard let data = snapshot.firebase else { throw SourceReportError.noData(.firebaseAnalytics) }
            return firebaseReport(data, snapshot, query)
        }
    }

    /// An amount of a source's own currency in the display currency, rounded to two decimals: as it is when it
    /// is in the display currency already, waiting until rates are in hand otherwise, and not available from
    /// `source` when the rates do not list its currency.
    func displayMoney(_ amount: Decimal, _ currency: String, from source: SourceKind) -> Availability<Money> {
        let money = Money(amount: Self.rounded(amount), currencyCode: currency)
        guard let rates, rates.lists(displayCurrency) else {
            return currency == displayCurrency ? .value(money) : .waiting(Self.waitingForRates)
        }
        guard let converted = rates.convert(Money(amount: amount, currencyCode: currency), to: displayCurrency)
        else { return .notAvailable(from: source) }
        return .value(Money(amount: Self.rounded(converted.amount), currencyCode: displayCurrency))
    }

    /// A report's money figure in one currency: its value in the display currency, by the rule of
    /// `displayMoney`, and the amount in the source's own currency, which is there even while rates are missing.
    func reportMoney(_ amount: Decimal, _ currency: String, from source: SourceKind) -> (Availability<Double>, Money) {
        let value = displayMoney(amount, currency, from: source).map { Self.double($0.amount) }
        return (value, Money(amount: Self.rounded(amount), currencyCode: currency))
    }

    /// `currency` when rates are in hand but do not list it, so its amounts have no value; empty otherwise.
    func unlisted(_ currency: String) -> Set<String> {
        if case .notAvailable = displayMoney(1, currency, from: .appStoreConnect) { return [currency] }
        return []
    }

    /// The last day a source's data covers: the newest day with a row, or the newest one that is final
    /// without any, so a quiet week does not read as old data.
    static func lastDay(_ days: [Date], _ snapshot: SourceSnapshot) -> Date? {
        (days + [snapshot.settledThrough].compactMap(\.self)).max()
    }

    /// The proceeds of `entries`. In one currency, as `reportMoney` gives them; in several, converted per
    /// currency as net revenue is, without an original amount.
    func reportAmount(_ entries: [SalesEntry], from source: SourceKind) -> ReportAmount {
        let currencies = Set(entries.filter { $0.proceeds != 0 }.map(\.currency))
        if currencies.count == 1, let currency = currencies.first {
            let (value, original) = reportMoney(entries.reduce(0) { $0 + $1.proceeds }, currency, from: source)
            return ReportAmount(value: value, original: original, unlisted: unlisted(currency))
        }
        guard let rates, rates.lists(displayCurrency) else {
            return ReportAmount(value: currencies.isEmpty ? .value(0) : .waiting(Self.waitingForRates))
        }
        let converted = Self.converted(entries, rates: rates, to: displayCurrency)
        return ReportAmount(value: .value(Self.double(Self.rounded(converted.amount))), unlisted: converted.unlisted)
    }

    /// The proceeds of `entries` on each of `days`, converted as the total is, so a currency the rates do not
    /// list adds nothing. Empty while rates are missing, unless every amount is in the display currency already.
    func dailyAmounts(_ entries: [SalesEntry], days: [Date]) -> [DayValue] {
        let byDay = Dictionary(grouping: entries, by: \.day)
        let code = displayCurrency
        if let rates, rates.lists(code) {
            return days.map { day in
                let converted = Self.converted(byDay[day] ?? [], rates: rates, to: code)
                return DayValue(day: day, value: Self.double(Self.rounded(converted.amount)))
            }
        }
        guard entries.allSatisfy({ $0.proceeds == 0 || $0.currency == code }) else { return [] }
        return days.map { day in
            DayValue(day: day, value: Self.double(Self.rounded((byDay[day] ?? []).reduce(0) { $0 + $1.proceeds })))
        }
    }
}

extension Availability {
    func map<Other>(_ transform: (Value) -> Other) -> Availability<Other> {
        flatMap { .value(transform($0)) }
    }

    func flatMap<Other>(_ transform: (Value) -> Availability<Other>) -> Availability<Other> {
        switch self {
        case let .value(value): transform(value)
        case let .notConnected(kind): .notConnected(kind)
        case let .waiting(note): .waiting(note)
        case let .notAvailable(kind): .notAvailable(from: kind)
        }
    }
}
