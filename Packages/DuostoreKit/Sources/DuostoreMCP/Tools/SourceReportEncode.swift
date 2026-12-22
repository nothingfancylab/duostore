import DuostoreCore
import Foundation

/// One source's own report and offer as JSON.
extension Encode {
    /// `daily` adds `{<figureId>: [{day, value}]}`; without it the key is left out. `asOf` is a day
    /// ("2026-12-01") for the sources whose data is per day, and a time for RevenueCat, which gives one.
    static func sourceReport(_ report: SourceReport, daily: Bool) -> JSONValue {
        let supported = SourceOffer.of(report.source).filters
        let query = report.query
        let figure = { (figure: ReportFigure) in Self.figure(figure, of: report.source) }
        var fields: [String: JSONValue] = [
            "source": .string(report.source.rawValue),
            "scope": .string(report.scope.rawValue),
            "asOf": report.asOf.map(report.source == .revenueCat ? date : day) ?? .null,
            "filters": [
                "range": supported.contains(.range) ? .string(query.effectiveRange.argumentName) : .null,
                "appId": .optional(query.app?.rawValue),
                "store": .optional(query.store?.rawValue)
            ],
            "supportedFilters": filters(supported),
            "figures": .array(report.figures.map(figure)),
            "rows": .array(report.rows.map { row($0, figure) }),
            "breakdown": report.breakdown.map { table($0, figure) } ?? .null,
            "notes": .array(report.notes.map { .string($0) })
        ]
        if daily {
            fields["daily"] = .object(Dictionary(
                report.daily.map { ($0.figureID, days($0.days)) }, uniquingKeysWith: { first, _ in first }
            ))
        }
        return .object(fields)
    }

    /// `{filters, scope, figures, estimated, daily, breakdowns}`: what get_source_report gives for this source.
    static func offer(_ offer: SourceOffer) -> JSONValue {
        [
            "filters": filters(offer.filters),
            "scope": .string(offer.scope.rawValue),
            "figures": strings(offer.figures),
            "estimated": strings(offer.estimated),
            "daily": strings(offer.daily),
            "breakdowns": strings(offer.breakdowns.map(\.rawValue))
        ]
    }

    /// `{stores: [...], sources: [...]}`: what a combined figure draws on.
    static func coverage(_ coverage: Coverage) -> JSONValue {
        [
            "stores": .array(coverage.stores.map { .string($0.rawValue) }),
            "sources": .array(coverage.sources.map { .string($0.rawValue) })
        ]
    }

    /// Firebase Analytics' active users, a daily average, are rounded to one decimal as get_overview has them.
    private static func figure(_ figure: ReportFigure, of source: SourceKind) -> JSONValue {
        let isAverage = source == .firebaseAnalytics && figure.id == "activeUsers"
        return [
            "id": .string(figure.id),
            "title": .string(figure.title),
            "unit": .string(figure.unit.rawValue),
            "value": availability(figure.value, isAverage ? oneDecimal : number),
            "currency": .optional(figure.currency),
            "original": figure.original.map(money) ?? .null,
            "estimated": .bool(figure.estimated)
        ]
    }

    private static func row(_ row: ReportRow, _ figure: (ReportFigure) -> JSONValue) -> JSONValue {
        [
            "appId": .optional(row.app?.rawValue),
            "sourceId": .string(row.sourceID),
            "name": .string(row.name),
            "store": .optional(row.store?.rawValue),
            "figures": .array(row.figures.map(figure))
        ]
    }

    private static func table(_ table: BreakdownTable, _ figure: (ReportFigure) -> JSONValue) -> JSONValue {
        let rows: [JSONValue] = table.rows.map { entry in
            [
                "key": .string(entry.key),
                "label": .string(entry.label),
                "figures": .array(entry.figures.map(figure))
            ]
        }
        return [
            "by": .string(table.breakdown.rawValue),
            "rows": .array(rows),
            "totalRows": .number(Double(table.totalRows)),
            "truncated": .bool(table.truncated)
        ]
    }

    private static func filters(_ filters: [ReportFilter]) -> JSONValue {
        strings(filters.map(\.rawValue))
    }

    private static func strings(_ values: [String]) -> JSONValue {
        .array(values.map { .string($0) })
    }
}
