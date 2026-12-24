import DuostoreCore
import Foundation

/// Page views, impressions and traffic sources from Apple's analytics reports, on the same UTC days as sales:
/// the range ends yesterday. Apple keeps a report file 35 days and data starts after the request, so a range
/// can be covered only in part; then only the covered days are counted and the provenance says so.
extension LiveStore {
    static let analyticsSource = "App Store Connect analytics reports (App Store Discovery and Engagement)"
    static let analyticsPrivacy = "Apple leaves out rows from fewer than 5 users and adds a little noise, "
        + "so small numbers are approximate"

    /// The page types that are the app's product page: in the App Store, and as the sheet another app opens. Apple's
    /// own "Product Page Views" counts both. The others ("Media view", "Developer page") say nothing about how many
    /// people saw the page they can download from.
    private static let productPageTypes: Set<String> = ["product page", "store sheet"]

    /// One app's figures over the days of a range that the files read cover.
    struct PageViewFigures {
        /// Views of the product page; nil when none is known and some page views lack their page type.
        let productPageViews: Double?
        /// Page views without a page type, any of which can be of the product page.
        let untypedViews: Double
        let impressions: Double
        /// Product page views per source type, most first.
        let sources: [(name: String, views: Double)]
        /// All page views per page type, most first.
        let pageTypes: [PageTypeViews]
        /// The days of the range that are counted.
        let covered: [Date]
        /// The files read start after the range does: older files are gone or predate the request.
        let startsLate: Bool
        /// The range goes past the newest file read: Apple has not delivered those days yet.
        let endsEarly: Bool

        var isPartial: Bool {
            startsLate || endsEarly
        }

        /// The first and last counted day of a range that is covered only in part.
        var partialDays: ClosedRange<Date>? {
            guard isPartial, let first = covered.first, let last = covered.last else { return nil }
            return first ... last
        }

        /// The product page views a download share can be counted on; nil without any, and while some page views
        /// lack their page type.
        var shareBase: Double? {
            untypedViews == 0 ? productPageViews.flatMap { $0 > 0 ? $0 : nil } : nil
        }
    }

    func analytics(of id: AppID) -> AppAnalytics? {
        snapshots[.appStoreConnect]?.analytics[id]
    }

    /// Nil when nothing was read for the app, or the files read cover no day of the range.
    func pageViewFigures(of id: AppID, _ query: MetricQuery) -> PageViewFigures? {
        guard let analytics = analytics(of: id), let first = analytics.firstDay, let last = analytics.lastDay
        else { return nil }
        let days = DayRanges(query.range, now: query.now).current
        let covered = days.filter { $0 >= first && $0 <= last }
        guard !covered.isEmpty else { return nil }
        let shown = Set(covered)
        let entries = analytics.entries.filter { shown.contains($0.day) }
        let views = entries.filter { $0.event == .pageView }
        let impressions = entries.filter { $0.event == .impression }.reduce(0) { $0 + $1.counts }
        let product = views.filter { Self.productPageTypes.contains($0.pageType?.lowercased() ?? "") }
        let untyped = views.filter { ($0.pageType ?? "").isEmpty }.reduce(0) { $0 + $1.counts }
        let productViews = product.reduce(0) { $0 + $1.counts }
        return PageViewFigures(
            productPageViews: productViews == 0 && untyped > 0 ? nil : productViews, untypedViews: untyped,
            impressions: impressions, sources: Self.ranked(product, by: \.sourceType).map { ($0.name, $0.views) },
            pageTypes: Self.pageTypeViews(views), covered: covered,
            startsLate: (days.first ?? first) < (covered.first ?? first),
            endsEarly: (covered.last ?? last) < (days.last ?? last)
        )
    }

    /// The entries of one name, and their sum.
    private struct ViewGroup {
        let name: String
        var views = 0.0
        var entries: [AnalyticsEntry] = []
    }

    /// Entries grouped by a name whatever its case, shown as first written: most views first, ties in the
    /// order met.
    private static func ranked(_ entries: [AnalyticsEntry], by name: (AnalyticsEntry) -> String) -> [ViewGroup] {
        var order: [String] = []
        var groups: [String: ViewGroup] = [:]
        for entry in entries {
            let key = name(entry).lowercased()
            if groups[key] == nil {
                order.append(key)
            }
            groups[key, default: ViewGroup(name: name(entry))].views += entry.counts
            groups[key]?.entries.append(entry)
        }
        return order.compactMap { groups[$0] }.enumerated()
            .sorted {
                $0.element.views != $1.element.views ? $0.element.views > $1.element.views : $0.offset < $1.offset
            }
            .map(\.element)
    }

    private static func pageTypeViews(_ views: [AnalyticsEntry]) -> [PageTypeViews] {
        let types = ranked(views) { entry in
            entry.pageType.flatMap { $0.isEmpty ? nil : $0 } ?? "Not given"
        }
        return types.map { type in
            PageTypeViews(
                pageType: type.name, pageViews: type.views,
                sources: ranked(type.entries, by: \.sourceType).map { .init(source: $0.name, pageViews: $0.views) }
            )
        }
    }

    /// The funnel of an App Store Connect app: product page views from analytics, downloads from sales, and the
    /// share of those views that became a download, over the covered days only and never above 1. There is no share
    /// while some page views lack their page type.
    func appStoreFunnel(_ id: AppID, downloads: Double?, figures: PageViewFigures?) -> [FunnelStep] {
        let absent = Availability<Double>.notAvailable(from: .appStoreConnect)
        var ofPrevious: Double?
        let sales = snapshots[.appStoreConnect]?.sales
        if downloads != nil, let sales, let figures, let views = figures.shareBase {
            let converted = Self.downloads(sales, apps: [id], days: figures.covered).reduce(0, +)
            ofPrevious = min(1, converted / views)
        }
        return [
            FunnelStep(
                title: "Product page views",
                value: figures?.productPageViews.map { .value($0) } ?? absent,
                ofPrevious: nil
            ),
            FunnelStep(title: "Downloads", value: downloads.map { .value($0) } ?? absent, ofPrevious: ofPrevious),
            FunnelStep(title: "Trial starts", value: absent, ofPrevious: nil),
            FunnelStep(title: "Paid", value: absent, ofPrevious: nil)
        ]
    }

    /// Product page views per source type, as traffic rows; empty without figures.
    static func trafficRows(_ figures: PageViewFigures?) -> [TrafficRow] {
        guard let figures, let views = figures.productPageViews else { return [] }
        return figures.sources.map { source in
            TrafficRow(
                id: "analytics-" + source.name.lowercased().replacingOccurrences(of: " ", with: "-"),
                source: source.name, downloads: 0, netRevenue: .notAvailable(from: .appStoreConnect),
                share: views > 0 ? source.views / views : 0,
                pageViews: source.views
            )
        }
    }

    /// The page view rows of the funnel card's provenance.
    static func funnelAnalyticsRows(
        _ figures: PageViewFigures?, state: AnalyticsState?, now: Date
    ) -> [ProvenanceRow] {
        guard let figures else {
            let text = state?.sentence(now: now) ?? "Not available from App Store Connect"
            return [ProvenanceRow(label: "Page views", text: text)]
        }
        return [
            ProvenanceRow(label: "Page views", text: "\(analyticsSource), event Page view, \(countedPages)"),
            ProvenanceRow(label: "Impressions", text: Format.count(figures.impressions) + " in the counted days"),
            ProvenanceRow(label: "Page views to downloads", text: figures.untypedViews > 0
                ? "No share while some page views have no page type" : "Counted over the same days only")
        ] + untypedRows(figures) + coverageRows(figures)
    }

    /// The traffic card's provenance for an App Store Connect app.
    static func trafficProvenance(
        _ figures: PageViewFigures?, state: AnalyticsState?, _ query: MetricQuery
    ) -> Provenance {
        guard let figures else {
            let text = state?.sentence(now: query.now) ?? "Not available from App Store Connect"
            return Provenance(rows: [ProvenanceRow(label: "Source", text: text)])
        }
        return Provenance(rows: [
            ProvenanceRow(label: "Source", text: "\(analyticsSource), \(countedPages) by source type"),
            ProvenanceRow(label: "Impressions", text: Format.count(figures.impressions) + " in the counted days"),
            ProvenanceRow(label: "Range", text: query.range.title(lastDay: UTCDays.start(of: query.now))),
            ProvenanceRow(label: "Revenue", text: "Not available from App Store Connect")
        ] + untypedRows(figures) + coverageRows(figures) + [ProvenanceRow(label: "Privacy", text: analyticsPrivacy)])
    }

    private static let countedPages = "product pages and store sheets only"

    private static func untypedRows(_ figures: PageViewFigures) -> [ProvenanceRow] {
        guard figures.untypedViews > 0 else { return [] }
        let views = Format.count(figures.untypedViews)
        return [ProvenanceRow(label: "Not counted", text: "\(views) page views without a page type")]
    }

    private static func coverageRows(_ figures: PageViewFigures) -> [ProvenanceRow] {
        guard figures.isPartial, let first = figures.covered.first, let last = figures.covered.last else { return [] }
        let older = "Apple keeps report files 35 days and has data only from the request on"
        let newer = "Apple has not delivered a report for the later days yet"
        let text = switch (figures.startsLate, figures.endsEarly) {
        case (true, true): "Only \(day(first))–\(day(last)) of the range: \(older); \(newer)"
        case (true, false): "From \(day(first)) on only: \(older)"
        default: "Through \(day(last)) only: \(newer)"
        }
        return [ProvenanceRow(label: "Coverage", text: text)]
    }

    /// Marks `apps` as waiting for their first analytics data after report requests were created for them.
    /// Returns every app's state, or nil when the data is from an older connection.
    func markAnalyticsWaiting(_ apps: [AppID], since day: Date, generation: Int) -> [AnalyticsState]? {
        guard accepts(.appStoreConnect, generation), snapshots[.appStoreConnect] != nil else { return nil }
        for app in apps {
            snapshots[.appStoreConnect]?.analytics[app] = AppAnalytics(state: .waiting(requested: day))
        }
        return snapshots[.appStoreConnect]?.analytics.values.map(\.state)
    }

    /// One "Needs your attention" row, for all apps at once, when an App Store app has no running analytics.
    func analyticsItems(_ filter: StoreFilter) -> [AttentionItem] {
        guard let snapshot = appStoreSales(filter),
              snapshot.analytics.values.contains(where: \.state.canRequest)
        else { return [] }
        return [AttentionItem(
            id: "analytics-off", level: .warning, title: "Turn on analytics reports to see page views and traffic",
            detail: "Sources › App Store Connect › \(AnalyticsState.buttonTitle)", action: "Open", target: .sources
        )]
    }

    /// "Nov 3", a UTC report day.
    private static func day(_ date: Date) -> String {
        Format.shortDate(date, now: date, timeZone: .gmt)
    }
}
