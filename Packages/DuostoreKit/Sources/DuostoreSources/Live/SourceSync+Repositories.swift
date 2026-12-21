import DuostoreCore
import Foundation

extension SourceSync: SourcesRepository {
    static let restoredDetail = "Showing the data stored at the last sync until this sync finishes."

    public func sources() async throws -> [SourceStatus] {
        await statuses()
    }

    public func summary(now: Date) async throws -> SyncSummary {
        SourceKind.allCases.map { status($0, apps: []) }.summary(now: now)
    }

    /// Every source's row, its apps named as they are shown (a joined Google Play app by its App Store app's id).
    private func statuses() async -> [SourceStatus] {
        var rows: [SourceStatus] = []
        for kind in SourceKind.allCases {
            let apps = await store.shownIDs(connections[kind]?.apps ?? [])
            rows.append(status(kind, apps: apps))
        }
        return rows
    }

    /// Syncs every connected source, joining a sync that is already running. When a changed connection drops
    /// that sync, the one after it is joined, so a return means the sources were read. Throws `SourceFailure`
    /// with the first failure's sentence; the last good data stays.
    public func refresh() async throws {
        while !connections.isEmpty || !broken.isEmpty {
            let end = await sync()
            if !end.isCancelled {
                if let sentence = end.failure { throw SourceFailure(sentence) }
                return
            }
            guard !isStopped else { throw CancellationError() }
        }
    }

    private func status(_ kind: SourceKind, apps: [AppID]) -> SourceStatus {
        if let sentence = broken[kind] {
            return SourceStatus(kind: kind, state: .needsAction, account: nil, lastSync: nil, detail: sentence,
                                apps: [])
        }
        guard let connection = connections[kind] else {
            return SourceStatus(kind: kind, state: .notConnected, account: nil, lastSync: nil,
                                detail: "Not connected.", apps: [])
        }
        let state: SyncState
        let detail: String
        if let progress = connection.progress {
            state = .synced
            detail = "First sync in progress · \(Int((progress * 100).rounded()))%"
        } else if let failure = connection.failure {
            state = failure.needsAction ? .needsAction : .cached
            detail = failure.sentence
        } else if connection.restored {
            state = .cached
            detail = Self.restoredDetail
        } else if connection.lastSync == nil {
            state = .synced
            detail = "First sync queued."
        } else {
            state = .synced
            detail = (["Last pull finished without errors.", connectorTypes[kind]?.syncNote].compactMap(\.self)
                + connection.notes).joined(separator: " ")
        }
        return SourceStatus(kind: kind, state: state, account: connection.connector.account,
                            lastSync: connection.lastSync, detail: detail, apps: apps,
                            analytics: connection.analytics)
    }
}

extension SourceSync: ConnectionsRepository {
    public nonisolated func descriptor(for kind: SourceKind) -> SourceDescriptor? {
        connectorTypes[kind]?.descriptor
    }

    /// Checks the values, signs in in the browser for a source that does, makes one read, saves the Keychain
    /// item, then syncs in the background. A cancelled task throws `CancellationError` and saves nothing.
    public func connect(_ kind: SourceKind, fields: [String: String]) async throws {
        guard let type = connectorType(kind) else {
            throw SourceFailure("\(kind.displayName) cannot be connected in this version.")
        }
        let secret: Data
        let connector: any SourceConnector
        do {
            secret = try await signIn(type, secret: type.secret(from: fields))
            connector = try makeConnector(type, secret: secret)
            try await connector.test()
            // A sign-in cancelled while its read ran saves nothing.
            try Task.checkCancellation()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw SourceFailure(SourceSentence.sentence(for: error, kind: kind))
        }
        do {
            try saveSecret(secret, kind)
        } catch {
            throw SourceFailure(SourceSentence.keychainSave)
        }
        // A connection that was there before is replaced as a whole, with its data.
        let stale = drop(kind)
        install(kind, connector)
        snapshotStore.delete(kind)
        await store.clear(kind, through: stale)
        emit()
        Task { await self.sync() }
    }

    /// Deletes the Keychain item first: if that fails nothing else changes. Then the connection and
    /// any running sync are dropped in one step, so a result that still arrives is ignored, and the
    /// source's stored data is deleted (a file that could not be is deleted at the next launch, since the
    /// Keychain item is gone).
    public func disconnect(_ kind: SourceKind) async throws {
        do {
            try deleteSecret(kind)
        } catch {
            throw SourceFailure(Self.keychainDelete)
        }
        let stale = drop(kind)
        snapshotStore.delete(kind)
        await store.clear(kind, through: stale)
        emit()
    }
}
