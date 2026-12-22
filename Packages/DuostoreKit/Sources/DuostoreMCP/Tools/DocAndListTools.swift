import DuostoreCore
import Foundation

extension ToolRouter {
    func readDoc(_ args: Arguments) throws -> ToolResult {
        let topic = try args.string("topic")
        guard let topic, !topic.isEmpty, topic != "index" else {
            return ToolResult(
                data: ["topic": "index", "text": .string(docs.index()), "docHash": .null],
                summary: "Index"
            )
        }
        guard let document = docs.document(for: topic) else {
            throw ToolFailure("Unknown topic. Call read_doc with no topic for the index.", summary: "Unknown topic")
        }
        return ToolResult(
            data: ["topic": .string(topic), "text": .string(document.text), "docHash": .string(document.hash)],
            summary: "Doc: \(topic)"
        )
    }

    func listSources() async throws -> ToolResult {
        let rows = try await sourceRows()
        return ToolResult(data: ["sources": .array(rows)], summary: plural(rows.count, "source"))
    }

    /// One row per source, as list_sources gives them; sync_now returns the same rows.
    func sourceRows() async throws -> [JSONValue] {
        let time = now()
        return try await repositories.sources.sources().map { source -> JSONValue in
            [
                "kind": .string(source.kind.rawValue),
                "name": .string(source.kind.displayName),
                "group": .string(source.kind.group.rawValue),
                "state": .string(Self.stateName(source.state)),
                "stateLabel": .string(source.state.label),
                "lastSync": source.lastSync.map { Encode.date($0) } ?? .null,
                "detail": .optional(source.detail),
                "apps": .array(source.apps.map { .string($0.rawValue) }),
                "analytics": source.analytics.map { Encode.analytics($0, now: time) } ?? .null,
                "offers": Encode.offer(SourceOffer.of(source.kind))
            ]
        }
    }

    private static func stateName(_ state: SyncState) -> String {
        switch state {
        case .synced: "synced"
        case .cached: "cached"
        case .needsAction: "needsAction"
        case .notConnected: "notConnected"
        }
    }

    func listApps() async throws -> ToolResult {
        let apps = try await repositories.apps.apps()
        return ToolResult(data: ["apps": .array(apps.map(Encode.app))], summary: plural(apps.count, "app"))
    }

    func listSavedReplies() async throws -> ToolResult {
        let replies = try await repositories.reviews.savedReplies()
        let rows = replies.map { reply -> JSONValue in
            ["id": .string(reply.id), "title": .string(reply.title), "text": .string(reply.text)]
        }
        return ToolResult(
            data: ["savedReplies": .array(rows)],
            summary: plural(rows.count, "saved reply", "saved replies")
        )
    }
}
