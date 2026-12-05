import DuostoreCore
import Foundation

/// One actor holds the whole demo world and serves all five repositories, so a reply,
/// a pin or a refresh shows up everywhere at once.
public actor InMemoryWorld {
    static let playReplyLimit = Store.googlePlayReplyLimit

    private(set) var world: DemoWorld
    private let clock: @Sendable () -> Date
    /// Only goes up, so a revoked client's id is never given out again.
    private var clientCounter = 0

    init(world: DemoWorld, clock: @escaping @Sendable () -> Date) {
        self.world = world
        self.clock = clock
    }
}

extension InMemoryWorld: AppsRepository {
    public func apps() async throws -> [AppSummary] {
        world.apps.map(\.summary)
    }

    public func setPinned(_ ids: [AppID]) async throws {
        for index in world.apps.indices {
            world.apps[index].summary.isPinned = ids.contains(world.apps[index].summary.id)
        }
    }
}

extension InMemoryWorld: MetricsRepository {
    public func overview(_ query: MetricQuery) async throws -> OverviewSnapshot {
        world.overview(query)
    }

    public func product(_ id: AppID, _ query: MetricQuery) async throws -> ProductSnapshot {
        try world.product(id, query)
    }
}

extension InMemoryWorld: ReviewsRepository {
    public func reviews(_ query: ReviewQuery) async throws -> [Review] {
        world.reviews.matching(query)
    }

    public func reviewFacets(_ query: ReviewQuery) async throws -> ReviewFacets {
        world.reviews.facets(query)
    }

    public func needsReplyCount(_ store: StoreFilter) async throws -> Int {
        world.needsReplyCount(store)
    }

    public func sendReply(_ text: String, to id: ReviewID) async throws -> Review {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ReplyError.empty }
        guard let index = world.reviews.firstIndex(where: { $0.id == id }) else { throw ReplyError.unknownReview }
        if world.reviews[index].store == .googlePlay, trimmed.count > Self.playReplyLimit {
            throw ReplyError.tooLong(limit: Self.playReplyLimit)
        }
        world.reviews[index].reply = ReviewReply(text: trimmed, date: clock(), viaMCP: false)
        world.reviews[index].state = .replied
        return world.reviews[index]
    }

    public func savedReplies() async throws -> [SavedReply] {
        world.savedReplies
    }
}

extension InMemoryWorld: SourcesRepository {
    public func sources() async throws -> [SourceStatus] {
        world.sources
    }

    public func summary(now: Date) async throws -> SyncSummary {
        let connected = world.sources.filter { $0.state != .notConnected }
        guard !connected.isEmpty else {
            return SyncSummary(oldestSync: nil, anyCached: false, anyConnected: false,
                               tooltip: "No sources connected")
        }
        let tooltip = connected.map { source in
            guard let lastSync = source.lastSync else {
                return "\(source.kind.displayName): \(source.detail ?? "not synced yet")"
            }
            let state = source.state == .synced ? "synced" : source.state.label.lowercased()
            return "\(source.kind.displayName): \(state) · \(Format.age(of: lastSync, now: now))"
        }.joined(separator: "\n")
        return SyncSummary(
            oldestSync: connected.compactMap(\.lastSync).min(),
            anyCached: connected.contains { $0.state == .cached },
            anyConnected: true,
            tooltip: tooltip
        )
    }

    public func refresh() async throws {
        let now = clock()
        world.sources = world.sources.map { source in
            guard source.state != .notConnected else { return source }
            return SourceStatus(kind: source.kind, state: source.state, account: source.account, lastSync: now,
                                detail: source.detail, apps: source.apps)
        }
    }
}

extension InMemoryWorld: MCPRepository {
    public func isServerOn() async throws -> Bool {
        world.isServerOn
    }

    public func setServerOn(_ isOn: Bool) async throws {
        world.isServerOn = isOn
    }

    public func tools() async throws -> [MCPTool] {
        world.tools
    }

    public func setTool(_ name: String, on isOn: Bool) async throws {
        guard let index = world.tools.firstIndex(where: { $0.name == name }) else { return }
        world.tools[index].isOn = isOn
    }

    public func clients() async throws -> [MCPClient] {
        world.clients
    }

    public func activity() async throws -> [MCPActivity] {
        world.activity
    }

    public func address() async throws -> String {
        DemoSources.address
    }

    /// Demo only: lists a client and returns a placeholder that no server accepts.
    public func createClient(named name: String) async throws -> String {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !trimmed.isEmpty else { throw MCPError.invalidName }
        clientCounter += 1
        world.clients.append(MCPClient(id: "demo-client-\(clientCounter)", name: trimmed, lastUsed: nil))
        return "dsk_demo-sample-token-not-valid"
    }

    public func revokeClient(_ id: String) async throws {
        world.clients.removeAll { $0.id == id }
    }
}
