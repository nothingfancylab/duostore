import DuostoreCore
import Foundation

/// Page views, impressions and traffic sources from Apple's analytics reports, on the same UTC days as sales:
/// the range ends yesterday. Apple keeps a report file 35 days and data starts after the request, so a range
/// can be covered only in part; then only the covered days are counted and the provenance says so.
extension LiveStore {
    static let analyticsSource = "App Store Connect analytics reports (App Store Discovery and Engagement)"
    static let analyticsPrivacy = "Apple leaves out rows from fewer than 5 users and adds a little noise, "
        + "so small numbers are approximate"

    /// One app's figures over the days of a range that the files read cover.
    struct PageViewFigures {
        let pageViews: Double
        let impressions: Double
        /// Page views per source type, most first.
        let sources: [(name: String, views: Double)]
        /// The days of the range that are counted.
        let covered: [Date]
        /// The files read start after the range does: older files are gone or predate the request.
        let startsLate: Bool
        /// The range goes past the newest file read: Apple has not delivered those days yet.
        let endsEarly: Bool

        var isPartial: Bool {
            startsLate || endsEarly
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
        var pageViews = 0.0
        var impressions = 0.0
        var order: [String] = []
        var bySource: [String: (name: String, views: Double)] = [:]
        for entry in analytics.entries where shown.contains(entry.day) {
            switch entry.event {
            case .impression:
                impressions += entry.counts
            case .pageView:
                pageViews += entry.counts
                let key = entry.sourceType.lowercased()
                if bySource[key] == nil {
                    order.append(key)
                }
                bySource[key] = (bySource[key]?.name ?? entry.sourceType, (bySource[key]?.views ?? 0) + entry.counts)
            }
        }
        let sources = order.compactMap { bySource[$0] }.enumerated()
            .sorted {
                $0.element.views != $1.element.views ? $0.element.views > $1.element.views : $0.offset < $1.offset
            }
            .map(\.element)
        return PageViewFigures(
            pageViews: pageViews, impressions: impressions, sources: sources,
            covered: covered,
            startsLate: (days.first ?? first) < (covered.first ?? first),
            endsEarly: (covered.last ?? last) < (days.last ?? last)
        )
    }

    /// The funnel of an App Store Connect app: page views from analytics, downloads from sales, and the share
    /// of page views that became a download, over the covered days only and never above 1.
    func appStoreFunnel(_ id: AppID, downloads: Double?, figures: PageViewFigures?) -> [FunnelStep] {
        let absent = Availability<Double>.notAvailable(from: .appStoreConnect)
        var ofPrevious: Double?
        if let figures, downloads != nil, figures.pageViews > 0, let sales = snapshots[.appStoreConnect]?.sales {
            let converted = Self.downloads(sales, apps: [id], days: figures.covered).reduce(0, +)
            ofPrevious = min(1, converted / figures.pageViews)
        }
        return [
            FunnelStep(
                title: "Store page views",
                value: figures.map { .value($0.pageViews) } ?? absent,
                ofPrevious: nil
            ),
            FunnelStep(title: "Downloads", value: downloads.map { .value($0) } ?? absent, ofPrevious: ofPrevious),
            FunnelStep(title: "Trial starts", value: absent, ofPrevious: nil),
            FunnelStep(title: "Paid", value: absent, ofPrevious: nil)
        ]
    }

    /// Page views per source type, as traffic rows; empty without figures.
    static func trafficRows(_ figures: PageViewFigures?) -> [TrafficRow] {
        guard let figures else { return [] }
        let absent = Availability<Money>.notAvailable(from: .appStoreConnect)
        return figures.sources.map { source in
            TrafficRow(
                id: "analytics-" + source.name.lowercased().replacingOccurrences(of: " ", with: "-"),
                source: source.name, downloads: 0, netRevenue: absent, adSpend: absent,
                roas: .notAvailable(from: .appStoreConnect),
                share: figures.pageViews > 0 ? source.views / figures.pageViews : 0,
                pageViews: source.views
            )
        }
    }

    /// The page view rows of the funnel card's provenance.
    static func funnelAnalyticsRows(_ figures: PageViewFigures?, state: AnalyticsState?) -> [ProvenanceRow] {
        guard let figures else {
            return [ProvenanceRow(label: "Page views", text: state?.sentence ?? "Not available from App Store Connect")]
        }
        return [
            ProvenanceRow(label: "Page views", text: "\(analyticsSource), event Page view"),
            ProvenanceRow(label: "Impressions", text: Format.count(figures.impressions) + " in the counted days"),
            ProvenanceRow(label: "Page views to downloads", text: "Counted over the same days only")
        ] + coverageRows(figures)
    }

    /// The traffic card's provenance for an App Store Connect app.
    static func trafficProvenance(
        _ figures: PageViewFigures?, state: AnalyticsState?, _ query: MetricQuery
    ) -> Provenance {
        guard let figures else {
            return Provenance(rows: [
                ProvenanceRow(label: "Source", text: state?.sentence ?? "Not available from App Store Connect")
            ])
        }
        return Provenance(rows: [
            ProvenanceRow(label: "Source", text: "\(analyticsSource), page views by source type"),
            ProvenanceRow(label: "Impressions", text: Format.count(figures.impressions) + " in the counted days"),
            ProvenanceRow(label: "Range", text: query.range.title(lastDay: UTCDays.start(of: query.now))),
            ProvenanceRow(label: "Revenue, ad spend", text: "Not available from App Store Connect")
        ] + coverageRows(figures) + [ProvenanceRow(label: "Privacy", text: analyticsPrivacy)])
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
