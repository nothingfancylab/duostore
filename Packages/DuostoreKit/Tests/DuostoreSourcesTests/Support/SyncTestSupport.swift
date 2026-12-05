import CryptoKit
import DuostoreCore
@testable import DuostoreSources
import Foundation

/// A clock the test moves by hand.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_796_119_200) // 2026-12-01T10:00:00Z

    var now: Date {
        lock.withLock { current }
    }

    func advance(minutes: Double) {
        lock.withLock { current = current.addingTimeInterval(minutes * 60) }
    }
}

/// Wraps a scripted transport and holds every request for one path until `release()`.
final class HoldingTransport: HTTPTransport, @unchecked Sendable {
    let inner = ScriptedTransport()
    private let lock = NSLock()
    private var heldPath: String?
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func hold(path: String) {
        lock.withLock { heldPath = path }
    }

    /// True once a request for the held path is waiting.
    var isHolding: Bool {
        lock.withLock { !waiting.isEmpty }
    }

    func release() {
        let waiters = lock.withLock {
            heldPath = nil
            defer { waiting = [] }
            return waiting
        }
        waiters.forEach { $0.resume() }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let held = lock.withLock {
                guard heldPath != nil, request.url?.path == heldPath else { return false }
                waiting.append(continuation)
                return true
            }
            if !held {
                continuation.resume()
            }
        }
        return try await inner.send(request)
    }
}

/// A `sleep` the test ends one tick at a time.
final class TickSleep: @unchecked Sendable {
    private let lock = NSLock()
    private var sleepers: [CheckedContinuation<Void, Never>] = []

    var isSleeping: Bool {
        lock.withLock { !sleepers.isEmpty }
    }

    func tick() {
        let woken = lock.withLock {
            defer { sleepers = [] }
            return sleepers
        }
        woken.forEach { $0.resume() }
    }

    func sleep(_: Duration) async throws {
        await withCheckedContinuation { continuation in
            lock.withLock { sleepers.append(continuation) }
        }
        try Task.checkCancellation()
    }
}

/// A secret store whose writes or deletes fail.
final class FailingSecretStore: SecretStore, @unchecked Sendable {
    struct Refused: Error {}

    let inner = InMemorySecretStore()
    var failsSave = false
    var failsDelete = false

    func save(_ data: Data, account: String) throws {
        if failsSave {
            throw Refused()
        }
        try inner.save(data, account: account)
    }

    func read(account: String) throws -> Data? {
        try inner.read(account: account)
    }

    func delete(account: String) throws {
        if failsDelete {
            throw Refused()
        }
        try inner.delete(account: account)
    }
}

enum SyncTestSupport {
    static let account = SourceKind.appStoreConnect.rawValue

    static func fields(key: String = P256.Signing.PrivateKey().pemRepresentation) -> [String: String] {
        ["issuerID": "00000000-0000-0000-0000-000000000000", "keyID": "DEMOKEY01", "privateKey": key]
    }

    static func secret() throws -> Data {
        try ASCConnector.secret(from: fields())
    }

    static func apps(_ count: Int) -> [ASCFixtures.App] {
        (1 ... max(count, 1)).prefix(count).map {
            ASCFixtures.App(id: "640000020\($0)", name: "App \($0)", bundleID: "example.app\($0)")
        }
    }

    static func versions(_ app: ASCFixtures.App) -> String {
        "/v1/apps/\(app.id)/appStoreVersions"
    }

    static func reviews(_ app: ASCFixtures.App) -> String {
        "/v1/apps/\(app.id)/customerReviews"
    }

    /// Scripts one whole sync: every app live at 1.0, with `reviewsPerApp` reviews each and no analytics request.
    static func scriptSync(_ transport: ScriptedTransport, _ apps: [ASCFixtures.App], reviewsPerApp: Int = 2) {
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage(apps))
        for app in apps {
            transport.enqueue(path: versions(app), body: ASCFixtures.versionsPage([
                .init(id: "v-\(app.id)", versionString: "1.0", state: "READY_FOR_DISTRIBUTION",
                      createdDate: "2026-10-01T10:00:00Z")
            ]))
            transport.enqueue(path: reviews(app), body: ASCFixtures.reviewsPage(0 ..< reviewsPerApp))
        }
        AnalyticsFixtures.scriptNone(transport, apps.map(\.id))
    }

    /// Polls until `condition` holds; false after about two seconds.
    static func eventually(_ condition: @Sendable () async -> Bool) async -> Bool {
        for _ in 0 ..< 400 {
            if await condition() {
                return true
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return false
    }

    static func row(_ sync: SourceSync) async -> SourceStatus? {
        try? await sync.sources().first { $0.kind == .appStoreConnect }
    }

    static func count(_ transport: ScriptedTransport, path: String) -> Int {
        transport.requests.count { $0.url?.path == path }
    }
}
