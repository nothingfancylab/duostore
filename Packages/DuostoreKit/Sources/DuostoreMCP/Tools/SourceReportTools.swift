import DuostoreCore
import Foundation

extension ToolRouter {
    /// One source's own figures, never combined with another source's.
    func getSourceReport(_ args: Arguments) async throws -> ToolResult {
        try args.onlyKeys(["source", "range", "appId", "store", "daily"], tool: "get_source_report")
        _ = try args.requiredString("source")
        guard let source = try SourceKind(rawValue: args.choice("source", SourceKind.allCases.map(\.rawValue))) else {
            throw ToolFailure(Message.cannotRead)
        }
        let app = try args.string("appId").map { AppID(rawValue: $0) }
        let query = try SourceReportQuery(
            source: source, range: args.optionalRange(), app: app, store: args.optionalStore(), now: now()
        )
        let daily = try args.bool("daily", default: false)
        let report: SourceReport
        do {
            report = try await repositories.metrics.sourceReport(query.validated())
        } catch let error as SourceReportError {
            throw ToolFailure(error.message)
        } catch RepositoryError.unknownApp {
            throw ToolFailure(Message.unknownApp)
        }
        return ToolResult(data: Encode.sourceReport(report, daily: daily), summary: Self.summary(query))
    }

    /// Built from the parameters only, never from the caller's text.
    private static func summary(_ query: SourceReportQuery) -> String {
        var parts = [query.source.displayName]
        if SourceOffer.of(query.source).filters.contains(.range) {
            parts.append(query.effectiveRange.summaryLabel)
        }
        if let store = query.store {
            parts.append(store.displayName)
        }
        if query.app != nil {
            parts.append("one app")
        }
        return parts.joined(separator: " · ")
    }
}
