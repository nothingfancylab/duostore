import DuostoreCore
import Foundation

/// Text and scale for the Product detail cards. Pure functions, so the rules that sample data
/// never reaches (more than eight rows, a region code) are still tested.
public extension ProductModel {
    /// Rows a table shows before "Show all N".
    nonisolated static let rowLimit = 8
    /// "To paid" below this fraction is flagged amber with a warning glyph.
    nonisolated static let lowPaidThreshold = 0.05

    private nonisolated static let locale = Locale(identifier: "en_US")

    /// Under the Usage card's rows.
    nonisolated static let usageNote = "Active a day is the average of each day’s distinct active users. "
        + "Streams are not added up: a person can use both. Google Analytics can still change the last 3 days."

    /// Under the Ad revenue card's figures.
    nonisolated static let adsNote = "Estimated by AdMob; it can still change them for a few days. "
        + "They show beside net revenue, never added to it."

    // MARK: Layout

    /// True when the ad revenue or usage card makes the column beside the funnel tall: the traffic card then
    /// goes under the funnel instead of leaving that space empty.
    nonisolated static func trafficGoesUnderFunnel(_ snapshot: ProductSnapshot?) -> Bool {
        guard let snapshot else { return false }
        return snapshot.ads != nil || !snapshot.usageStreams.isEmpty
    }

    // MARK: Funnel

    /// Which days the page views count when that is only part of the range; nil when there is nothing to say.
    nonisolated static func funnelNote(_ snapshot: ProductSnapshot) -> String? {
        guard let days = snapshot.pageViewDays, case .value? = snapshot.funnel.first?.value else { return nil }
        let first = Format.shortDate(days.lowerBound, now: days.upperBound, timeZone: .gmt)
        let last = Format.shortDate(days.upperBound, now: days.upperBound, timeZone: .gmt)
        let hasShare = snapshot.funnel.dropFirst().first?.ofPrevious != nil
        return "\(hasShare ? "Page views and the share of them" : "Page views") cover "
            + "\(first == last ? first : "\(first)–\(last)") only. Downloads cover the whole range."
    }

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

    /// "28%".
    nonisolated static func shareText(_ share: Double) -> String {
        guard share.isFinite else { return "—" }
        return "\(Int((share * 100).rounded()))%"
    }

    /// True when the traffic rows count page views (from Apple's analytics reports) instead of downloads.
    nonisolated static func trafficCountsPageViews(_ rows: [TrafficRow]) -> Bool {
        rows.contains { $0.pageViews != nil }
    }

    /// What the traffic card says without rows. "None" only when that is known.
    nonisolated static func trafficNote(_ snapshot: ProductSnapshot) -> String {
        guard snapshot.analytics != nil else { return "No traffic for this store filter." }
        guard snapshot.pageTypes != nil else { return "Apple’s reports do not cover this range." }
        if case .value = snapshot.funnel.first?.value {
            return "No product page views in this range."
        }
        return "Apple’s reports do not say which page was viewed in this range."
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
    /// "2,131 downloads, net revenue $1,056, 20% of downloads".
    nonisolated static func trafficSentence(_ row: TrafficRow) -> String {
        if let pageViews = row.pageViews {
            // A row from Apple's analytics reports: product page views only, no money.
            return "\(wholeNumber(pageViews)) product page views, \(shareText(row.share)) of them"
        }
        return [
            "\(wholeNumber(row.downloads)) downloads",
            "net revenue \(spokenMoney(row.netRevenue))",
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

    /// What the countries card says without rows: why there are none.
    nonisolated static func countriesNote(_ snapshot: ProductSnapshot) -> String {
        guard let downloads = snapshot.funnel.first(where: { $0.title == "Downloads" })?.value else {
            return "No countries for this store filter."
        }
        guard case let .value(count) = downloads else { return availabilityText(downloads) }
        // The rows carry amounts, so they wait for the rates.
        return count > 0 ? "Waiting for exchange rates." : "No downloads or revenue in this range."
    }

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
