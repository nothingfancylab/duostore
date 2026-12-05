import DuostoreCore
import Foundation

extension ToolRouter {
    static let analyticsUnavailable =
        "Analytics reports can be turned on only with App Store Connect connected. Nothing was requested."

    /// The same action as the app's "Turn On Analytics Reports…" button: one ongoing report request per App
    /// Store app that has none. Refused on sample data; a source sentence comes back as is.
    func requestAnalyticsReports() async throws -> ToolResult {
        guard isLive(), let connections = repositories.sources as? any ConnectionsRepository else {
            throw ToolFailure(
                Self.analyticsUnavailable, refused: true, summary: "No App Store Connect: nothing requested"
            )
        }
        let created: Int
        do {
            created = try await connections.requestAnalytics()
        } catch let failure as SourceFailure {
            // A fixed sentence from the source; never a response detail.
            throw ToolFailure(failure.message)
        }
        let note = created == 0
            ? "Every App Store app already has a report request. Nothing was created."
            : "Apple delivers the first data in 1–2 days. Call get_app_metrics after that."
        return ToolResult(
            data: ["created": .int(created), "note": .string(note)],
            summary: created == 0 ? "Nothing to request" : "Created \(plural(created, "report request"))",
            wrote: created > 0
        )
    }
}
