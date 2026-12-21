import DuostoreCore
import Foundation
import os

/// Owns the connections: the Keychain items, the connectors built from them and the sync that fills
/// `store`. One sync runs at a time; a failed one keeps the last good data and shows its sentence.
public actor SourceSync {
    public static let interval: Duration = .seconds(15 * 60)
    /// The sources this version can connect.
    public static var defaultConnectors: [any SourceConnector.Type] {
        [
            ASCConnector.self, GooglePlayConnector.self, RevenueCatConnector.self, AdMobConnector.self,
            FirebaseAnalyticsConnector.self
        ]
    }

    static let keychainDelete = "Duostore could not remove the key from the Keychain."

    public nonisolated let store: LiveStore

    struct Failure {
        let sentence: String
        let needsAction: Bool
    }

    /// One connected source. `generation` tells its results from those of an earlier connection.
    struct Connection {
        let connector: any SourceConnector
        let generation: Int
        var lastSync: Date?
        var failure: Failure?
        /// After a rate limit with a retry time: no request before this moment.
        var retryNotBefore: Date?
        /// 0...1 while the first sync runs.
        var progress: Double?
        var apps: [AppID] = []
        /// From the connector after a good sync: what it could not bring and how to fix it.
        var notes: [String] = []
        /// Apple's analytics reports over the apps, after a good sync; nil for a source without them.
        var analytics: AnalyticsState?
        /// Showing what an earlier launch stored, until this launch's first good sync.
        var restored = false
    }

    let secrets: any SecretStore
    private let transport: any HTTPTransport
    let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    nonisolated let connectorTypes: [SourceKind: any SourceConnector.Type]
    let log = Logger(subsystem: "com.nothingfancylab.duostore", category: "sync")

    var connections: [SourceKind: Connection] = [:]
    /// Sources whose Keychain item exists but could not be used, with the sentence to show.
    var broken: [SourceKind: String] = [:]
    private var generation = 0
    private var running: (id: Int, task: Task<String?, Never>)?
    private var syncCounter = 0
    private var timer: Task<Void, Never>?
    /// Set by `stop()`: a caller whose sync it cancelled does not start another.
    private(set) var isStopped = false
    private var listeners: [Int: AsyncStream<Void>.Continuation] = [:]
    private var listenerCounter = 0
    /// Reviews with a reply on its way, so the same review is never answered twice at once.
    var sendingReplies: Set<ReviewID> = []
    /// Nil in tests that do not convert money: no rates request is made.
    let exchangeRates: ExchangeRates?
    let displayCurrencies: any DisplayCurrencyStore
    /// Nil in tests that do not read ratings: no lookup request is made.
    let appRatings: AppRatings?
    /// What each connected source gave, kept between launches.
    let snapshotStore: any SnapshotStore
    /// Opens the browser for a source that signs in there; nil where nothing may open one (tests, scripted runs).
    private let browser: BrowserSignIn?
    /// Nil in tests that do not name Google Play apps: no store page is asked for.
    let playTitles: PlayStoreTitles?

    public init(
        secrets: any SecretStore,
        transport: any HTTPTransport,
        now: @escaping @Sendable () -> Date,
        connectors: [any SourceConnector.Type] = SourceSync.defaultConnectors,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        exchangeRates: ExchangeRates? = nil,
        displayCurrencies: any DisplayCurrencyStore = InMemoryDisplayCurrencyStore("USD"),
        appRatings: AppRatings? = nil,
        snapshots: any SnapshotStore = InMemorySnapshotStore(),
        browser: BrowserSignIn? = nil,
        playTitles: PlayStoreTitles? = nil
    ) {
        self.browser = browser
        self.playTitles = playTitles
        snapshotStore = snapshots
        self.exchangeRates = exchangeRates
        self.appRatings = appRatings
        self.displayCurrencies = displayCurrencies
        store = LiveStore(displayCurrency: displayCurrencies.load())
        self.secrets = secrets
        self.transport = transport
        self.now = now
        self.sleep = sleep
        connectorTypes = Dictionary(
            connectors.map { ($0.descriptor.kind, $0) }, uniquingKeysWith: { first, _ in first }
        )
    }

    public nonisolated func repositories(mcp: any MCPRepository) -> Repositories {
        Repositories(apps: store, metrics: store, reviews: LiveReviews(sync: self), sources: self, mcp: mcp)
    }

    // MARK: - Lifecycle

    /// Reads each Keychain item and shows what each connected source stored at its last sync, then syncs
    /// the connected sources once, then every `interval`. Stored data of a source with no Keychain item is
    /// deleted.
    public func start() async {
        guard timer == nil else { return }
        isStopped = false
        for kind in SourceKind.allCases {
            guard let type = connectorTypes[kind] else { continue }
            do {
                guard let secret = try secrets.read(account: kind.rawValue) else {
                    snapshotStore.delete(kind)
                    continue
                }
                try install(kind, type.init(secret: secret, transport: transport, now: now))
            } catch {
                broken[kind] = SourceSentence.keychainRead
                log.error("\(kind.rawValue, privacy: .public): stored key could not be used")
                continue
            }
            await restore(kind)
        }
        emit()
        timer = Task { [weak self, sleep] in
            while !Task.isCancelled {
                do {
                    try await sleep(Self.interval)
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                await self?.sync()
            }
        }
        await sync()
    }

    /// Cancels the timer and any sync. Data and connections stay as they are.
    public func stop() {
        isStopped = true
        timer?.cancel()
        timer = nil
        running?.task.cancel()
        running = nil
    }

    /// One element after every change of state or data.
    public func updates() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        listenerCounter += 1
        let id = listenerCounter
        listeners[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeListener(id) }
        }
        return stream
    }

    private func removeListener(_ id: Int) {
        listeners[id] = nil
    }

    func emit() {
        for listener in listeners.values {
            listener.yield()
        }
    }

    // MARK: - Connections

    func install(_ kind: SourceKind, _ connector: any SourceConnector) {
        generation += 1
        broken[kind] = nil
        connections[kind] = Connection(connector: connector, generation: generation)
    }

    /// Forgets the connection and any running sync in one step, and returns the generation that
    /// the store must refuse from now on.
    func drop(_ kind: SourceKind) -> Int {
        connections[kind] = nil
        broken[kind] = nil
        running?.task.cancel()
        running = nil
        generation += 1
        return generation
    }

    func isCurrent(_ kind: SourceKind, _ generation: Int) -> Bool {
        connections[kind]?.generation == generation
    }

    // MARK: - Sync

    /// How a sync ended.
    struct SyncEnd {
        /// The first failure's sentence; nil when there was none.
        let failure: String?
        /// Dropped before its end, by a changed connection or `stop()`: it may have read nothing.
        let isCancelled: Bool
    }

    /// Joins the running sync or starts one.
    @discardableResult
    func sync() async -> SyncEnd {
        if let running {
            let failure = await running.task.value
            return SyncEnd(failure: failure, isCancelled: running.task.isCancelled)
        }
        syncCounter += 1
        let id = syncCounter
        let task = Task { await self.syncAll() }
        running = (id, task)
        let result = await task.value
        // A disconnect may have dropped this sync and a newer one may own the handle.
        if running?.id == id {
            running = nil
        }
        return SyncEnd(failure: result, isCancelled: task.isCancelled)
    }

    private func syncAll() async -> String? {
        var first: String?
        for kind in SourceKind.allCases {
            if let sentence = broken[kind] {
                first = first ?? sentence
            } else if let connection = connections[kind] {
                let failure = await syncOne(kind, connection)
                first = first ?? failure
            }
        }
        // After the sources, so a slow public host never holds up the store's own data.
        await refreshRates()
        await refreshRatings()
        await refreshPlayTitles()
        return first
    }

    private func syncOne(_ kind: SourceKind, _ connection: Connection) async -> String? {
        let generation = connection.generation
        if let until = connection.retryNotBefore, now() < until {
            return connection.failure?.sentence
        }
        let isFirst = connection.lastSync == nil
        let (progress, input) = AsyncStream<Double>.makeStream(bufferingPolicy: .bufferingNewest(1))
        // One reader, so progress lands in order; it ends when the fetch does.
        let reader = Task {
            guard isFirst else { return }
            await self.setProgress(kind, generation, 0)
            for await value in progress {
                await self.setProgress(kind, generation, value)
            }
        }
        let result: Result<SourceSnapshot, any Error>
        do {
            result = try await .success(connection.connector.fetch { input.yield($0) })
        } catch {
            result = .failure(error)
        }
        input.finish()
        await reader.value
        return await finish(kind, generation, result)
    }

    private func setProgress(_ kind: SourceKind, _ generation: Int, _ value: Double) async {
        guard isCurrent(kind, generation) else { return }
        connections[kind]?.progress = value
        await store.setFirstSync(kind, fraction: value, generation: generation)
        emit()
    }

    /// Applies one fetch result. A cancelled sync, or one whose connection is gone, changes nothing.
    private func finish(
        _ kind: SourceKind, _ generation: Int, _ result: Result<SourceSnapshot, any Error>
    ) async -> String? {
        guard isCurrent(kind, generation) else { return nil }
        connections[kind]?.progress = nil
        await store.setFirstSync(kind, fraction: nil, generation: generation)
        defer { emit() }
        switch result {
        case let .success(snapshot):
            guard !Task.isCancelled else { return nil }
            let keeping = connectorTypes[kind]?.reviewsKeptPerApp
            await store.replace(kind, with: snapshot, generation: generation, keepingReviews: keeping)
            guard isCurrent(kind, generation) else { return nil }
            connections[kind]?.lastSync = now()
            connections[kind]?.restored = false
            connections[kind]?.failure = nil
            connections[kind]?.retryNotBefore = nil
            connections[kind]?.apps = snapshot.apps.map(\.id)
            connections[kind]?.notes = connectorTypes[kind]?.notes(for: snapshot) ?? []
            connections[kind]?.analytics = AnalyticsState.combined(snapshot.analytics.values.map(\.state))
            log.info("\(kind.rawValue, privacy: .public): synced")
            // Saved at once, so a quit or a slow public host after it loses nothing just read.
            await persist(kind)
            return nil
        case let .failure(error):
            guard !Task.isCancelled, !(error is CancellationError) else { return nil }
            let failure = Self.failure(for: error, kind)
            connections[kind]?.failure = failure
            connections[kind]?.retryNotBefore = Self.retryAfter(error).map { now().addingTimeInterval($0) }
            log.error("\(kind.rawValue, privacy: .public): \(Self.caseName(error), privacy: .public)")
            return failure.sentence
        }
    }
}

/// The connectors and the Keychain items behind the connections.
extension SourceSync {
    func connectorType(_ kind: SourceKind) -> (any SourceConnector.Type)? {
        connectorTypes[kind]
    }

    func makeConnector(_ type: any SourceConnector.Type, secret: Data) throws -> any SourceConnector {
        try type.init(secret: secret, transport: transport, now: now)
    }

    /// The source's browser sign-in, when it has one; `secret` as it is otherwise.
    func signIn(_ type: any SourceConnector.Type, secret: Data) async throws -> Data {
        try await type.signIn(secret, browser: browser, transport: transport)
    }

    func saveSecret(_ secret: Data, _ kind: SourceKind) throws {
        try secrets.save(secret, account: kind.rawValue)
    }

    func deleteSecret(_ kind: SourceKind) throws {
        try secrets.delete(account: kind.rawValue)
    }
}

/// How a failed fetch is shown and logged.
extension SourceSync {
    private static func failure(for error: any Error, _ kind: SourceKind) -> Failure {
        let needsAction = switch error as? SourceError {
        case .unauthorized, .forbidden, .invalidKey: true
        default: false
        }
        return Failure(sentence: SourceSentence.sentence(for: error, kind: kind), needsAction: needsAction)
    }

    private static func retryAfter(_ error: any Error) -> TimeInterval? {
        guard case let .rateLimited(retryAfter)? = error as? SourceError else { return nil }
        return retryAfter
    }

    /// The error's case name only: no status, code or associated text reaches the log.
    private static func caseName(_ error: any Error) -> String {
        switch error as? SourceError {
        case .invalidKey: "invalidKey"
        case .unauthorized: "unauthorized"
        case .forbidden: "forbidden"
        case .rateLimited: "rateLimited"
        case .http: "http"
        case .offline: "offline"
        case .badResponse: "badResponse"
        case .transport: "transport"
        case nil: "other"
        }
    }
}
