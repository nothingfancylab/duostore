import DuostoreCore
import Foundation

/// The last calls the server answered, newest first, in memory only.
/// Entries hold a tool name, a client name and a short summary built from parameters and counts;
/// never review text and never a token.
public actor ActivityLog {
    private let capacity: Int
    private let now: @Sendable () -> Date
    private var stored: [MCPActivity] = []
    private var counter = 0

    public init(capacity: Int = 500, now: @escaping @Sendable () -> Date) {
        self.capacity = max(1, capacity)
        self.now = now
    }

    /// A refused call is flagged with `refused` and its summary also starts with `Refused · `, so it reads as
    /// refused wherever only the summary is shown.
    public func record(tool: String, client: String?, summary: String, wrote: Bool, refused: Bool) {
        counter += 1
        stored.append(MCPActivity(
            id: "activity-\(counter)",
            date: now(),
            tool: tool,
            summary: refused ? "Refused · \(summary)" : summary,
            wrote: wrote,
            client: ClientName.clean(client),
            refused: refused
        ))
        if stored.count > capacity {
            stored.removeFirst(stored.count - capacity)
        }
    }

    public func entries() -> [MCPActivity] {
        stored.reversed()
    }
}
