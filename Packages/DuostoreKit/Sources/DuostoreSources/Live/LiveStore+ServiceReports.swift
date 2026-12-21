import DuostoreCore
import Foundation

/// The RevenueCat, AdMob and Firebase Analytics reports. RevenueCat's figures are for the whole project; AdMob's
/// are per AdMob app and Firebase Analytics' per data stream, each row matched to a connected app when it can
/// be. A row matched to no app counts in the totals unless an app filter is set. An app or store filter that keeps
/// no row gives figures "not available from" the source, never zero.
extension LiveStore {
    static let streamsNotRead = "Firebase Analytics could not read the property’s data streams, so no stream is "
        + "matched to an app"
    static let noDayYet = "No day of this range is over yet"
    static let streamsAddedUp = "Active users are a daily average per stream; streams are added together."

    /// A report's figures and their daily series.
    private struct Figures {
        var figures: [ReportFigure]
        var daily: [ReportSeries]
    }

    /// The store of an AdMob app's or a Firebase stream's platform; nil for any other platform (web).
    private static func reportStore(ofPlatform platform: String) -> Store? {
        switch platform.lowercased() {
        case "ios": .appStore
        case "android": .googlePlay
        default: nil
        }
    }

    /// Whether the query's filters keep no row: then the totals are not available, never zero.
    private static func keepsNothing(_ query: SourceReportQuery, rowCount: Int) -> Bool {
        rowCount == 0 && (query.app != nil || query.store != nil)
    }

    /// Whether a row of `store` matched to `app` is kept by the query's store and app filters.
    private static func keeps(_ query: SourceReportQuery, store: Store?, app: AppID?) -> Bool {
        (query.store.map { $0 == store } ?? true) && (query.app.map { $0 == app } ?? true)
    }

    // MARK: - RevenueCat

    /// The figures of `subscriptionOverview()`, with the amounts in RevenueCat's currency beside them.
    func revenueCatReport(_ metrics: RevenueCatMetrics, _ query: SourceReportQuery) -> SourceReport {
        let figures = Self.shownMetrics.map { id, isMoney in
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
        let period = metrics.metric("revenue")?.periodDays.flatMap { days in
            days > 0 ? "Revenue is gross revenue over the last \(days) days." : nil
        }
        let hasMoney = figures.contains { $0.original != nil }
        let unlistedNote = hasMoney ? Self.unlistedNote(unlisted(metrics.currency)) : nil
        return SourceReport(
            source: .revenueCat, query: query, scope: .project,
            asOf: metrics.metrics.compactMap(\.updatedAt).max(),
            figures: figures, daily: [], rows: [], notes: [Self.wholeProject, period, unlistedNote].compactMap(\.self)
        )
    }

    // MARK: - AdMob

    /// One row per AdMob app over the range's days; the totals are those of the kept rows, as `adsOverview`
    /// gives them. Every figure is AdMob's estimate.
    func adMobReport(_ data: AdMobData, _ snapshot: SourceSnapshot, _ query: SourceReportQuery) -> SourceReport {
        let days = DayRanges(query.effectiveRange, now: query.now).current
        let rows = data.apps.compactMap { app -> DuostoreCore.ReportRow? in
            let store = Self.reportStore(ofPlatform: app.platform), matched = matchedApp(app)
            guard Self.keeps(query, store: store, app: matched) else { return nil }
            return DuostoreCore.ReportRow(app: matched, sourceID: app.appID, name: app.name, store: store,
                                          figures: adMobFigures(data, apps: [app.appID], days).figures)
        }
        let total = adMobFigures(data, apps: Self.keepsNothing(query, rowCount: rows.count)
            ? nil : Set(rows.map(\.sourceID)), days)
        return SourceReport(
            source: .adMob, query: query, scope: .perApp, asOf: Self.lastDay(data.days.map(\.day), snapshot),
            figures: total.figures, daily: total.daily, rows: rows,
            notes: rows.isEmpty ? [] : Self.unlistedNote(unlisted(data.currency)).map { [$0] } ?? []
        )
    }

    /// The estimates of the AdMob apps `apps`; not available when `apps` is nil (filters that keep no app).
    private func adMobFigures(_ data: AdMobData, apps: Set<String>?, _ days: [Date]) -> Figures {
        var earnings = (value: Availability<Double>.notAvailable(from: .adMob), original: Money?.none)
        var impressions = Availability<Double>.notAvailable(from: .adMob)
        var series = (earnings: [DayValue](), impressions: [DayValue]())
        if let apps {
            let shown = Set(days)
            let rows = data.days.filter { apps.contains($0.appID) && shown.contains($0.day) }
            let byDay = Dictionary(grouping: rows, by: \.day)
            let amount = { (rows: [AdMobDayRow]) in
                rows.reduce(Decimal(0)) { $0 + Decimal($1.earningsMicros) } / 1_000_000
            }
            let (value, original) = reportMoney(amount(rows), data.currency, from: .adMob)
            earnings = (value, original)
            impressions = .value(rows.reduce(0) { $0 + $1.impressions })
            series.impressions = days.map { day in
                DayValue(day: day, value: (byDay[day] ?? []).reduce(0) { $0 + $1.impressions })
            }
            if case .value = value {
                series.earnings = days.compactMap { day in
                    guard case let .value(money) = displayMoney(amount(byDay[day] ?? []), data.currency, from: .adMob)
                    else { return nil }
                    return DayValue(day: day, value: Self.double(money.amount))
                }
            }
        }
        return Figures(
            figures: [
                ReportFigure(id: "earnings", title: "Estimated earnings", unit: .money, value: earnings.value,
                             currency: displayCurrency, original: earnings.original, estimated: true),
                ReportFigure(id: "impressions", title: "Impressions", unit: .count, value: impressions,
                             estimated: true)
            ],
            daily: [ReportSeries(figureID: "earnings", days: series.earnings),
                    ReportSeries(figureID: "impressions", days: series.impressions)]
        )
    }

    // MARK: - Firebase Analytics

    /// One row per data stream over the range's days. A stream's active users are the mean of its daily active
    /// users; the total adds the streams' means together, and the daily series adds the streams' days.
    func firebaseReport(
        _ data: FirebaseAnalyticsData, _ snapshot: SourceSnapshot, _ query: SourceReportQuery
    ) -> SourceReport {
        let days = DayRanges(query.effectiveRange, now: query.now).current
        let kept = (data.streams ?? Self.streamsFromRows(data.days)).map { usage($0, data, days: days) }.filter {
            Self.keeps(query, store: Self.reportStore(ofPlatform: $0.platform), app: $0.app)
        }
        let total = usageFigures(Self.keepsNothing(query, rowCount: kept.count) ? nil : kept, data.days, days)
        return SourceReport(
            source: .firebaseAnalytics, query: query, scope: .perStream,
            asOf: Self.lastDay(data.days.map(\.day), snapshot),
            figures: total.figures, daily: total.daily,
            rows: kept.map { usage in
                DuostoreCore.ReportRow(app: usage.app, sourceID: usage.streamID, name: usage.name,
                                       store: Self.reportStore(ofPlatform: usage.platform),
                                       figures: usageFigures([usage], data.days, days).figures)
            },
            notes: [Self.streamsAddedUp] + (data.streams == nil ? [Self.streamsNotRead] : [])
        )
    }

    /// The users of `streams`; not available when `streams` is nil (filters that keep no stream).
    private func usageFigures(_ streams: [StreamUsage]?, _ rows: [AnalyticsUsersRow], _ days: [Date]) -> Figures {
        let absent = Availability<Double>.notAvailable(from: .firebaseAnalytics)
        var values = (active: absent, new: absent, sessions: absent)
        var series = (active: [DayValue](), new: [DayValue](), sessions: [DayValue]())
        if let streams {
            let ids = Set(streams.map(\.streamID)), shown = Set(days)
            let byDay = Dictionary(grouping: rows.filter { ids.contains($0.streamID) && shown.contains($0.day) },
                                   by: \.day)
            let daily = { (value: (AnalyticsUsersRow) -> Double) in
                days.map { day in DayValue(day: day, value: (byDay[day] ?? []).reduce(0) { $0 + value($1) }) }
            }
            // On the 1st "this month" has no day yet: a mean of no days is not zero users.
            values = (days.isEmpty ? .waiting(Self.noDayYet)
                : .value(streams.reduce(0) { $0 + ($1.averageActiveUsers ?? 0) }),
                .value(streams.reduce(0) { $0 + $1.newUsers }),
                .value(streams.reduce(0) { $0 + $1.sessions }))
            series = (daily(\.activeUsers), daily(\.newUsers), daily(\.sessions))
        }
        return Figures(
            figures: [
                ReportFigure(id: "activeUsers", title: "Active users", unit: .count, value: values.active),
                ReportFigure(id: "newUsers", title: "New users", unit: .count, value: values.new),
                ReportFigure(id: "sessions", title: "Sessions", unit: .count, value: values.sessions)
            ],
            daily: [ReportSeries(figureID: "activeUsers", days: series.active),
                    ReportSeries(figureID: "newUsers", days: series.new),
                    ReportSeries(figureID: "sessions", days: series.sessions)]
        )
    }
}
