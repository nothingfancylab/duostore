import DuostoreCore
import Foundation

/// The product page's Countries card from App Store Connect sales: first-time downloads and net revenue
/// per country. Sales reports do not say which downloads became paid, so `toPaid` is nil. A country with
/// an amount in a currency the rates do not list has no revenue rather than a partial one.
extension LiveStore {
    struct CountriesCard {
        let rows: [CountryRow]
        let provenance: Provenance
    }

    /// One App Store app's countries over the range, by revenue then downloads, most first.
    func countries(of app: AppID, _ query: MetricQuery) -> CountriesCard {
        guard let snapshot = snapshots[.appStoreConnect] else {
            return CountriesCard(rows: [], provenance: Provenance(rows: [
                ProvenanceRow(label: "Source", text: "Not available from App Store Connect")
            ]))
        }
        switch revenueBasis(snapshot) {
        case let .missing(sentence):
            return CountriesCard(rows: [], provenance: Provenance(rows: [
                ProvenanceRow(label: "Source", text: sentence)
            ]))
        case let .waiting(note):
            return CountriesCard(rows: [], provenance: Provenance(rows: [
                ProvenanceRow(label: "Source", text: Self.salesSource), ProvenanceRow(label: "Currency", text: note)
            ]))
        case let .ready(rates, code):
            let days = Set(DayRanges(query.range, now: query.now).current)
            let entries = snapshot.sales.filter { $0.app == app && days.contains($0.day) }
            var unlisted: Set<String> = []
            let rows = Dictionary(grouping: entries, by: \.country).compactMap { country, lines -> CountryRow? in
                let downloads = lines.filter { $0.kind == .download }.reduce(Decimal(0)) { $0 + $1.units }
                let revenue = Self.converted(lines, rates: rates, to: code)
                unlisted.formUnion(revenue.unlisted)
                guard downloads != 0 || revenue.amount != 0 || !revenue.unlisted.isEmpty else { return nil }
                let money = Money(amount: Self.rounded(revenue.amount), currencyCode: code)
                return CountryRow(
                    id: country.lowercased(), country: Self.countryName(country), downloads: Self.double(downloads),
                    netRevenue: revenue.unlisted.isEmpty ? money : nil, toPaid: nil
                )
            }
            return CountriesCard(
                rows: rows.sorted(by: Self.isBefore),
                provenance: Provenance(rows: [
                    ProvenanceRow(label: "Source", text: Self.salesSource),
                    ProvenanceRow(label: "Range", text: query.range.title(lastDay: UTCDays.start(of: query.now)))
                ] + Self.conversionRows(rates: rates, code: code, unlisted: unlisted) + [
                    ProvenanceRow(label: "To paid", text: "Not available from App Store Connect")
                ])
            )
        }
    }

    /// Revenue (none counts as zero), then downloads, most first; the id keeps equal rows in a fixed order.
    private static func isBefore(_ lhs: CountryRow, _ rhs: CountryRow) -> Bool {
        let left = lhs.netRevenue?.amount ?? 0
        let right = rhs.netRevenue?.amount ?? 0
        if left != right {
            return left > right
        }
        if lhs.downloads != rhs.downloads {
            return lhs.downloads > rhs.downloads
        }
        return lhs.id < rhs.id
    }

    /// The English name of a two-letter code ("DE" -> "Germany"); the code itself when it has none.
    static func countryName(_ code: String) -> String {
        Locale(identifier: "en_US").localizedString(forRegionCode: code.uppercased()) ?? code
    }

    /// The label of a breakdown's country; ZZ is the region code for an unknown one.
    static func countryLabel(_ code: String) -> String {
        code.isEmpty || code == "ZZ" ? unknownLabel : countryName(code)
    }
}
