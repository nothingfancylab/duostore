import DuostoreCore
import Foundation

/// Editing a connected source: only the fields its descriptor marks editable change; the key stays.
public extension SourceSync {
    internal static func notConnected(_ kind: SourceKind) -> SourceFailure {
        SourceFailure("\(kind.displayName) is not connected.")
    }

    /// The stored values the edit form shows. Never a key.
    func currentValues(_ kind: SourceKind) async throws -> [String: String] {
        guard let type = connectorType(kind), connections[kind] != nil else { throw Self.notConnected(kind) }
        do {
            return try type.currentValues(from: storedSecret(kind))
        } catch {
            throw SourceFailure(SourceSentence.keychainRead)
        }
    }

    /// Builds the updated secret from the stored one, makes one read with it, then replaces the Keychain
    /// item and the live connector and syncs. Any failure leaves the old connection as it was. The data,
    /// stored too, stays until the new connection's sync replaces it; the last sync time, apps and the report
    /// days that still apply carry over, so no first-sync progress shows and no read day is asked for again.
    func update(_ kind: SourceKind, fields: [String: String]) async throws {
        guard let type = connectorType(kind), let old = connections[kind] else { throw Self.notConnected(kind) }
        let editable = Set(type.descriptor.fields.filter(\.isEditable).map(\.id))
        let stored: Data
        do {
            stored = try storedSecret(kind)
        } catch {
            throw SourceFailure(SourceSentence.keychainRead)
        }
        let secret: Data
        let connector: any SourceConnector
        do {
            secret = try type.secret(updating: stored, with: fields.filter { editable.contains($0.key) })
            connector = try makeConnector(type, secret: secret)
            try await connector.test()
        } catch {
            throw SourceFailure(SourceSentence.sentence(for: error, kind: kind))
        }
        await connector.adopt(old.connector)
        // Disconnected or connected again while the read ran: that newer state wins.
        guard connections[kind]?.generation == old.generation else { throw Self.notConnected(kind) }
        do {
            try saveSecret(secret, kind)
        } catch {
            throw SourceFailure(SourceSentence.keychainSave)
        }
        let stale = drop(kind)
        install(kind, connector)
        connections[kind]?.lastSync = old.lastSync
        connections[kind]?.restored = old.restored
        connections[kind]?.apps = old.apps
        connections[kind]?.notes = old.notes
        connections[kind]?.analytics = old.analytics
        await store.fence(kind, through: stale)
        await persist(kind)
        emit()
        Task { _ = await self.sync() }
    }

    private func storedSecret(_ kind: SourceKind) throws -> Data {
        guard let secret = try secrets.read(account: kind.rawValue) else { throw SourceError.invalidKey }
        return secret
    }
}
