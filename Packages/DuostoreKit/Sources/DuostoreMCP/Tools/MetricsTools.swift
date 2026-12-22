import DuostoreCore
import Foundation

extension ToolRouter {
    func getOverview(_ args: Arguments) async throws -> ToolResult {
        let range = try args.range()
        let store = try args.store()
        let snapshot = try await repositories.metrics.overview(MetricQuery(store: store, range: range, now: now()))
        let currency = try await repositories.metrics.currency()
        let data: JSONValue = [
            "range": .string(range.argumentName),
            "store": .string(store.argumentName),
            "kpis": .array(snapshot.kpis.map(Self.kpi)),
            "attention": .array(snapshot.attention.map(Self.attention)),
            "pulse": .array(snapshot.pulse.map(Self.pulse)),
            "firstSync": Self.firstSync(snapshot.firstSync),
            "subscriptions": Self.subscriptions(snapshot.subscriptions),
            "usage": Encode.usage(snapshot.usage),
            "ads": Encode.ads(snapshot.ads),
            "googlePlaySales": Encode.playSales(snapshot.googlePlaySales),
            "currency": [
                "display": .string(currency.display),
                "ratesDate": currency.ratesDate.map(Encode.day) ?? .null
            ]
        ]
        return ToolResult(data: data, summary: "\(range.summaryLabel), \(store.summaryLabel)")
    }

    func getAppMetrics(_ args: Arguments) async throws -> ToolResult {
        let appId = try args.requiredString("appId")
        let range = try args.range()
        let store = try args.store()
        let time = now()
        let snapshot: ProductSnapshot
        do {
            snapshot = try await repositories.metrics.product(
                AppID(rawValue: appId), MetricQuery(store: store, range: range, now: time)
            )
        } catch RepositoryError.unknownApp {
            throw ToolFailure(Message.unknownApp)
        }
        let data: JSONValue = [
            "range": .string(range.argumentName),
            "store": .string(store.argumentName),
            "app": Encode.app(snapshot.app),
            "funnel": .array(snapshot.funnel.map(Self.funnelStep)),
            "health": Self.health(snapshot.health),
            "traffic": .array(snapshot.traffic.map(Self.traffic)),
            "countries": .array(snapshot.countries.map(Self.country)),
            "reviewsWaiting": .int(snapshot.reviewsWaiting),
            "analytics": Self.analytics(snapshot, now: time),
            "usage": snapshot.usage.map(Encode.stream) ?? .null,
            "usageStreams": .array(snapshot.usageStreams.map(Encode.stream)),
            "ads": snapshot.ads.map(Encode.adRevenue) ?? .null
        ]
        return ToolResult(
            data: data, summary: "\(range.summaryLabel), \(store.summaryLabel) · \(snapshot.app.name)"
        )
    }

    // MARK: Mapping

    private static func kpi(_ kpi: KPI) -> JSONValue {
        [
            "title": .string(kpi.title),
            "value": Encode.availability(kpi.value) { .string($0) },
            "deltaFraction": kpi.delta?.fraction.map { Encode.number($0) } ?? .null,
            "note": .string(kpi.note),
            "spark": Encode.days(kpi.spark),
            "covers": Encode.coverage(kpi.covers)
        ]
    }

    private static func attention(_ item: AttentionItem) -> JSONValue {
        [
            "id": .string(item.id),
            "level": Encode.level(item.level),
            "title": .string(item.title),
            "detail": .string(item.detail),
            "action": .string(item.action),
            "target": .string(route(item.target))
        ]
    }

    private static func route(_ route: Route) -> String {
        switch route {
        case .overview: "overview"
        case .reviews: "reviews"
        case let .product(id): "app:\(id.rawValue)"
        case .sources: "sources"
        case .mcp: "mcp"
        }
    }

    private static func pulse(_ row: PulseRow) -> JSONValue {
        [
            "appId": .string(row.app.id.rawValue),
            "name": .string(row.app.name),
            "netRevenue": Encode.availability(row.netRevenue, Encode.money),
            "downloads": Encode.availability(row.downloads, Encode.number),
            "rating": row.rating.map { Encode.number($0) } ?? .null,
            "reviewsToReply": .int(row.toReply),
            "trend": Encode.days(row.trend)
        ]
    }

    private static func firstSync(_ progress: FirstSyncProgress?) -> JSONValue {
        guard let progress else { return .null }
        return [
            "percent": .int(progress.percent),
            "sources": .array(progress.rows.map { row in
                [
                    "source": .string(row.source.rawValue),
                    "fraction": Encode.number(row.fraction),
                    "note": .string(row.note)
                ]
            })
        ]
    }

    /// RevenueCat's figures for its whole project; null until it has synced.
    private static func subscriptions(_ overview: SubscriptionOverview?) -> JSONValue {
        guard let overview else { return .null }
        return [
            "source": .string(overview.source.rawValue),
            "project": .string(overview.project),
            "scope": "project",
            "updatedAt": overview.updatedAt.map(Encode.date) ?? .null,
            "figures": .array(overview.figures.map { figure in
                [
                    "id": .string(figure.id),
                    "title": .string(figure.title),
                    "value": Encode.availability(figure.value, Encode.number),
                    "currency": .optional(figure.currency),
                    "periodDays": .int(figure.periodDays)
                ]
            })
        ]
    }

    private static func funnelStep(_ step: FunnelStep) -> JSONValue {
        [
            "title": .string(step.title),
            "value": Encode.availability(step.value, Encode.number),
            "ofPrevious": step.ofPrevious.map { Encode.number($0) } ?? .null
        ]
    }

    static func health(_ health: ReleaseHealth) -> JSONValue {
        [
            "current": .optional(health.current),
            "previous": .optional(health.previous),
            "rows": .array(health.rows.map { row in
                [
                    "title": .string(row.title),
                    "current": Encode.availability(row.current) { .string($0) },
                    "previous": Encode.availability(row.previous) { .string($0) }
                ]
            })
        ]
    }

    /// The analytics state, the impressions, the page views per page type and, when the range is covered only in
    /// part, the sentence the app shows about it; null for an app without analytics reports (and for sample data).
    private static func analytics(_ snapshot: ProductSnapshot, now: Date) -> JSONValue {
        guard let state = snapshot.analytics, case var .object(fields) = Encode.analytics(state, now: now)
        else { return .null }
        fields["impressions"] = snapshot.impressions.map { Encode.number($0) } ?? .null
        fields["pageTypes"] = snapshot.pageTypes.map { .array($0.map(pageType)) } ?? .null
        let coverage = snapshot.provenance["traffic"]?.rows.first { $0.label == "Coverage" }
        fields["coverage"] = coverage.map { .string($0.text) } ?? .null
        return .object(fields)
    }

    private static func pageType(_ views: PageTypeViews) -> JSONValue {
        [
            "pageType": .string(views.pageType),
            "pageViews": Encode.number(views.pageViews),
            "sources": .array(views.sources.map { source in
                ["source": .string(source.source), "pageViews": Encode.number(source.pageViews)]
            })
        ]
    }

    private static func traffic(_ row: TrafficRow) -> JSONValue {
        [
            "source": .string(row.source),
            // A row from Apple's analytics reports counts page views: it has no downloads, which is not zero.
            "downloads": row.pageViews == nil ? Encode.number(row.downloads) : .null,
            "pageViews": row.pageViews.map { Encode.number($0) } ?? .null,
            "netRevenue": Encode.availability(row.netRevenue, Encode.money),
            "share": Encode.number(row.share)
        ]
    }

    private static func country(_ row: CountryRow) -> JSONValue {
        [
            "country": .string(row.country),
            "downloads": Encode.number(row.downloads),
            // Plain null when part of it is in a currency the exchange rates do not list.
            "netRevenue": row.netRevenue.map(Encode.money) ?? .null,
            // Plain null when the source does not say which downloads became paid.
            "toPaid": row.toPaid.map { Encode.number($0) } ?? .null
        ]
    }
}
