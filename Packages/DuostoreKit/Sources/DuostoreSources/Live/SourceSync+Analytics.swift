import DuostoreCore
import Foundation

public extension SourceSync {
    internal static let analyticsNoApps =
        "Duostore has no App Store apps yet. Wait for the sync to finish, then try again."

    /// Turns on Apple's analytics reports: one ongoing report request per App Store app that has none. Only
    /// the person's action calls it (a button that says so, or an MCP tool they switched on). Each request is
    /// sent once and never retried; pressing again sends nothing for an app that has one. The apps it was
    /// created for show as waiting at once, before the next sync reads the requests back.
    func requestAnalytics() async throws -> Int {
        let kind = SourceKind.appStoreConnect
        guard let connection = connections[kind] else { throw Self.notConnected(kind) }
        guard !connection.apps.isEmpty else { throw SourceFailure(Self.analyticsNoApps) }
        let created: [AppID]
        do {
            created = try await connection.connector.requestAnalytics(apps: connection.apps)
        } catch {
            throw SourceFailure(SourceSentence.sentence(for: error, kind: kind))
        }
        let today = UTCDays.start(of: now())
        let states = await store.markAnalyticsWaiting(created, since: today, generation: connection.generation)
        guard let states, connections[kind]?.generation == connection.generation else { return created.count }
        connections[kind]?.analytics = AnalyticsState.combined(states)
        emit()
        await persist(kind)
        return created.count
    }
}
