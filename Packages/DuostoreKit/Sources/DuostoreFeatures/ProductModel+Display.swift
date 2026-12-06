import DuostoreCore
import Foundation

/// Text and scale for the Product detail cards. Pure functions, so the rules that sample data
/// never reaches (a ROAS value, more than eight rows, a region code) are still tested.
public extension ProductModel {
    /// Rows a table shows before "Show all N".
    nonisolated static let rowLimit = 8
    /// "To paid" below this fraction is flagged amber with a warning glyph.
    nonisolated static let lowPaidThreshold = 0.05

    private nonisolated static let locale = Locale(identifier: "en_US")

    /// Under the Ad revenue card's figures.
    nonisolated static let usageNote = "Active a day is the average of each day’s distinct active users. "
        + "Streams are not added up: a person can use both. Google Analytics can still change the last 3 days."

    nonisolated static let adsNote = "Estimated by AdMob; it can still change them for a few days. "
        + "They show beside net revenue, never added to it."

    // MARK: Funnel

    /// "31% of previous" (one decimal when it is not zero, as in "7.5%"); "—" when a later step has
    /// no fraction; nil under the first step.
    nonisolated static func ofPreviousText(_ step: FunnelStep, isFirst: Bool) -> String? {
        guard !isFirst else { return nil }
        guard let fraction = step.ofPrevious, fraction.isFinite else { return "—" }
        return "\(percentTenths(fraction)) of previous"
    }

    /// "Downloads: 12,480, 31% of previous".
    nonisolated static func funnelLabel(_ step: FunnelStep, isFirst: Bool) -> String {
        var parts = ["\(step.title): \(availabilityText(step.value))"]
        if case .value = step.value, let rate = ofPreviousText(step, isFirst: isFirst) {
            parts.append(rate == "—" ? "no share of previous" : rate)
        }
        return parts.joined(separator: ", ")
    }

    /// A funnel value: "12,480", "Not connected", "Not available from App Store Connect", or the waiting note.
    nonisolated static func availabilityText(_ value: Availability<Double>) -> String {
        switch value {
        case let .value(number): wholeNumber(number)
        case .notConnected: "Not connected"
        case let .notAvailable(source): "Not available from \(source.displayName)"
        case let .waiting(note): note
        }
    }

    /// The bar height as a fraction of the well, scaled to the first step by square root (as in the
    /// mock-up, so the last step stays visible). A positive value keeps at least 4%; zero draws nothing.
    nonisolated static func barFraction(_ value: Double, first: Double) -> Double {
        guard value.isFinite, first.isFinite, first > 0, value > 0 else { return 0 }
        return min(1, max(0.04, (value / first).squareRoot()))
    }

    // MARK: Traffic

    /// "2.31×", "Not connected", or "organic" when the source has no ad spend.
    nonisolated static func roasText(_ roas: Availability<Double>?) -> String {
        guard let roas else { return "organic" }
        switch roas {
        case let .value(value): return value.formatted(.number.precision(.fractionLength(2)).locale(locale)) + "×"
        case .notConnected: return "Not connected"
        case let .notAvailable(source): return "Not available from \(source.displayName)"
        case let .waiting(note): return note
        }
    }

    /// True at a return of 1 or more.
    nonisolated static func isAboveBreakEven(_ roas: Double) -> Bool {
        roas >= 1
    }

    /// "above 1" or "below 1".
    nonisolated static func roasAccessibilityValue(_ roas: Double) -> String {
        isAboveBreakEven(roas) ? "above 1" : "below 1"
    }

    /// "28%".
    nonisolated static func shareText(_ share: Double) -> String {
        guard share.isFinite else { return "—" }
        return "\(Int((share * 100).rounded()))%"
    }

    /// True when the traffic rows count page views (from Apple's analytics reports) instead of downloads.
    nonisolated static func trafficCountsPageViews(_ rows: [TrafficRow]) -> Bool {
        rows.contains { $0.pageViews != nil }
    }

    /// The analytics state a card explains in place of its numbers; nil when there is nothing to explain
    /// (no analytics for this app, or data is in hand).
    nonisolated static func analyticsNotice(_ snapshot: ProductSnapshot) -> AnalyticsState? {
        guard let state = snapshot.analytics else { return nil }
        if case .loaded = state {
            return nil
        }
        return state
    }

    /// One sentence for a traffic row's accessibility value:
    /// "2,131 downloads, net revenue $1,056, ad spend $528, ROAS 2.00×, above 1, 20% of downloads".
    nonisolated static func trafficSentence(_ row: TrafficRow) -> String {
        if let pageViews = row.pageViews {
            // A row from Apple's analytics reports: page views only, no money.
            return "\(wholeNumber(pageViews)) page views, \(shareText(row.share)) of page views"
        }
        var roas = "ROAS \(roasText(row.roas).lowercased())"
        if case let .value(value)? = row.roas {
            roas = "ROAS \(roasText(row.roas)), \(roasAccessibilityValue(value))"
        }
        return [
            "\(wholeNumber(row.downloads)) downloads",
            "net revenue \(spokenMoney(row.netRevenue))",
            "ad spend \(spokenMoney(row.adSpend))",
            roas,
            "\(shareText(row.share)) of downloads"
        ].joined(separator: ", ")
    }

    private nonisolated static func spokenMoney(_ value: Availability<Money>) -> String {
        switch value {
        case let .value(money): Format.money(money)
        case .notConnected: "not connected"
        case let .notAvailable(source): "not available from \(source.displayName)"
        case let .waiting(note): note.lowercased()
        }
    }

    // MARK: Countries

    /// "11.2%"; "—" when the source does not say.
    nonisolated static func toPaidText(_ fraction: Double?) -> String {
        guard let fraction, fraction.isFinite else { return "—" }
        return (fraction * 100).formatted(.number.precision(.fractionLength(1)).locale(locale)) + "%"
    }

    /// True below 5% as shown (rounded to tenths of a percent), so "5.0%" is never flagged. A missing
    /// value is never flagged.
    nonisolated static func isLowPaid(_ fraction: Double?) -> Bool {
        guard let fraction, fraction.isFinite else { return false }
        return (fraction * 1000).rounded() < lowPaidThreshold * 1000
    }

    /// The "Yellow: many downloads, few paid." footnote only means something when a row has a value.
    nonisolated static func hasPaidRates(_ rows: [CountryRow]) -> Bool {
        rows.contains { $0.toPaid != nil }
    }

    /// The English name of a two-letter region code ("DE" -> "Germany"); anything else as given.
    nonisolated static func countryName(_ value: String) -> String {
        guard value.count == 2, value.allSatisfy(\.isASCII), value.allSatisfy(\.isLetter) else { return value }
        return locale.localizedString(forRegionCode: value.uppercased()) ?? value
    }

    // MARK: Tables

    /// The rows by downloads, most first; the top `rowLimit` unless `showAll`.
    nonisolated static func topRows<Row>(_ rows: [Row], showAll: Bool, downloads: KeyPath<Row, Double>) -> [Row] {
        let sorted = rows.enumerated().sorted { lhs, rhs in
            let left = lhs.element[keyPath: downloads]
            let right = rhs.element[keyPath: downloads]
            return left != right ? left > right : lhs.offset < rhs.offset
        }.map(\.element)
        return showAll ? sorted : Array(sorted.prefix(rowLimit))
    }

    nonisolated static func needsToggle(total: Int) -> Bool {
        total > rowLimit
    }

    /// "Show all 12" or "Show fewer".
    nonisolated static func toggleTitle(total: Int, showsAll: Bool) -> String {
        showsAll ? "Show fewer" : "Show all \(Format.count(Double(total)))"
    }

    // MARK: Numbers

    /// A whole number with grouping: "12,480".
    nonisolated static func wholeNumber(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        return value.rounded().formatted(.number.precision(.fractionLength(0)).grouping(.automatic).locale(locale))
    }

    /// True when the app is listed on more than one store.
    nonisolated static func hasSeveralStores(_ app: AppSummary) -> Bool {
        app.stores.count > 1
    }

    /// "31%", "7.5%": a percentage rounded to tenths, without a trailing ".0".
    private nonisolated static func percentTenths(_ fraction: Double) -> String {
        let tenths = Int((fraction * 1000).rounded())
        let whole = tenths / 10
        let rest = tenths % 10
        return rest == 0 ? "\(whole)%" : "\(whole).\(rest)%"
    }
}
