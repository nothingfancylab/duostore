import DuostoreCore
import Foundation

/// One source's own report and offer as JSON.
extension Encode {
    /// `daily` adds `{<figureId>: [{day, value}]}`; without it the key is left out.
    static func sourceReport(_ report: SourceReport, daily: Bool) -> JSONValue {
        let supported = SourceOffer.of(report.source).filters
        let query = report.query
        var fields: [String: JSONValue] = [
            "source": .string(report.source.rawValue),
            "scope": .string(report.scope.rawValue),
            "asOf": report.asOf.map(date) ?? .null,
            "filters": [
                "range": supported.contains(.range) ? .string(query.effectiveRange.argumentName) : .null,
                "appId": .optional(query.app?.rawValue),
                "store": .optional(query.store?.rawValue)
            ],
            "supportedFilters": filters(supported),
            "figures": .array(report.figures.map(figure)),
            "rows": .array(report.rows.map(row)),
            "notes": .array(report.notes.map { .string($0) })
        ]
        if daily {
            fields["daily"] = .object(Dictionary(
                report.daily.map { ($0.figureID, days($0.days)) }, uniquingKeysWith: { first, _ in first }
            ))
        }
        return .object(fields)
    }

    /// `{filters, scope, figures, estimated, daily}`: what get_source_report gives for this source.
    static func offer(_ offer: SourceOffer) -> JSONValue {
        [
            "filters": filters(offer.filters),
            "scope": .string(offer.scope.rawValue),
            "figures": strings(offer.figures),
            "estimated": strings(offer.estimated),
            "daily": strings(offer.daily)
        ]
    }

    /// `{stores: [...], sources: [...]}`: what a combined figure draws on.
    static func coverage(_ coverage: Coverage) -> JSONValue {
        [
            "stores": .array(coverage.stores.map { .string($0.rawValue) }),
            "sources": .array(coverage.sources.map { .string($0.rawValue) })
        ]
    }

    private static func figure(_ figure: ReportFigure) -> JSONValue {
        [
            "id": .string(figure.id),
            "title": .string(figure.title),
            "unit": .string(figure.unit.rawValue),
            "value": availability(figure.value, number),
            "currency": .optional(figure.currency),
            "original": figure.original.map(money) ?? .null,
            "estimated": .bool(figure.estimated)
        ]
    }

    private static func row(_ row: ReportRow) -> JSONValue {
        [
            "appId": .optional(row.app?.rawValue),
            "sourceId": .string(row.sourceID),
            "name": .string(row.name),
            "store": .optional(row.store?.rawValue),
            "figures": .array(row.figures.map(figure))
        ]
    }

    private static func filters(_ filters: [ReportFilter]) -> JSONValue {
        strings(filters.map(\.rawValue))
    }

    private static func strings(_ values: [String]) -> JSONValue {
        .array(values.map { .string($0) })
    }
}
