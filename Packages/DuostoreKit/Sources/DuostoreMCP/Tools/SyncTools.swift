import DuostoreCore
import Foundation

extension ToolRouter {
    /// How a sync ended, or that it had not ended when the wait ran out.
    private enum SyncOutcome: Sendable {
        case done
        case failed(String)
        case running
    }

    /// Syncs every connected source and returns the sources, or `running` after `syncTimeout` while the sync goes on.
    func syncNow(_ args: Arguments) async throws -> ToolResult {
        try args.onlyKeys([], tool: "sync_now")
        switch await Self.sync(repositories.sources, waitingAtMost: syncTimeout) {
        case .running:
            return ToolResult(data: ["state": "running"], summary: "Sync still running")
        case .done:
            return try await ToolResult(
                data: ["state": "done", "sources": .array(sourceRows())], summary: "Sync done"
            )
        case let .failed(message):
            return try await ToolResult(
                data: ["state": "doneWithErrors", "message": .string(message), "sources": .array(sourceRows())],
                summary: "Sync done with errors"
            )
        }
    }

    /// Races the refresh against a timer. The refresh runs in its own task, which neither the timer nor a
    /// cancelled caller ever cancels, so a sync that outlasts the wait still finishes and is stored.
    private static func sync(_ sources: any SourcesRepository, waitingAtMost timeout: Duration) async -> SyncOutcome {
        let (outcomes, continuation) = AsyncStream.makeStream(of: SyncOutcome.self)
        Task {
            do {
                try await sources.refresh()
                continuation.yield(.done)
            } catch let failure as SourceFailure {
                continuation.yield(.failed(failure.message))
            } catch {
                // Never the error's own text: it may carry detail from a source.
                continuation.yield(.failed(Message.cannotRead))
            }
        }
        let timer = Task {
            guard await (try? Task.sleep(for: timeout)) != nil else { return }
            continuation.yield(.running)
        }
        var iterator = outcomes.makeAsyncIterator()
        // nil only when the caller is cancelled: the sync goes on, so it is still running.
        let first = await iterator.next() ?? .running
        timer.cancel()
        continuation.finish()
        return first
    }
}
