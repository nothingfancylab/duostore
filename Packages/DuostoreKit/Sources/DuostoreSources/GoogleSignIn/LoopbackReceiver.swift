import DuostoreCore
import Foundation
import Network

/// A one-shot HTTP listener on 127.0.0.1 only, on a free port the system picks, for Google's redirect after
/// the person signs in in the browser. Requests that do not decide (another path, a favicon, an empty
/// connection) get a 404 and change nothing; the first that does gets a small fixed page and ends it. It
/// stops after that, after `timeout`, or when the waiting task is cancelled. Nothing it reads is logged.
final class LoopbackReceiver: RedirectReceiver, @unchecked Sendable {
    static let timeout: Duration = .seconds(5 * 60)
    /// A redirect's request head is well under this, with room for cookies other local servers set for
    /// 127.0.0.1; a larger one is dropped.
    static let maxHeadBytes = 64 * 1024

    static let cannotListen = SourceFailure("Duostore could not wait for Google’s answer on this Mac. Try again.")

    let redirectURI: String
    private let port: UInt16
    private let state: String
    private let listener: NWListener
    private let queue: DispatchQueue
    private let result = OneShot()
    private let sleep: @Sendable (Duration) async throws -> Void
    private let lock = NSLock()
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    /// Set by the first request that decides, before its page is sent; any later one is ignored.
    private var claimed = false

    private init(
        listener: NWListener, queue: DispatchQueue, port: UInt16, state: String,
        sleep: @escaping @Sendable (Duration) async throws -> Void
    ) {
        self.listener = listener
        self.queue = queue
        self.port = port
        self.state = state
        self.sleep = sleep
        redirectURI = "http://127.0.0.1:\(port)"
    }

    /// Starts listening for the redirect that carries `state`.
    static func start(
        state: String, sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) async throws -> LoopbackReceiver {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        parameters.acceptLocalOnly = true
        parameters.allowLocalEndpointReuse = false
        let queue = DispatchQueue(label: "com.nothingfancylab.duostore.signin")
        guard let listener = try? NWListener(using: parameters) else { throw cannotListen }
        // The listener needs its connection handler before it starts; connections before the receiver exists
        // are refused.
        let target = Target()
        listener.newConnectionHandler = { connection in
            guard let receiver = target.receiver else { return connection.cancel() }
            receiver.accept(connection)
        }
        let port = try await ready(listener, queue: queue)
        let receiver = LoopbackReceiver(listener: listener, queue: queue, port: port, state: state, sleep: sleep)
        target.receiver = receiver
        return receiver
    }

    /// Where the listener hands connections; weak, so a receiver nobody holds goes away.
    private final class Target: @unchecked Sendable {
        private let lock = NSLock()
        private weak var held: LoopbackReceiver?

        var receiver: LoopbackReceiver? {
            get { lock.withLock { held } }
            set { lock.withLock { held = newValue } }
        }
    }

    /// The port once the listener is ready; a listener that fails is cancelled.
    private static func ready(_ listener: NWListener, queue: DispatchQueue) async throws -> UInt16 {
        let once = OneShot()
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                once.finish(listener.port.map { .success(String($0.rawValue)) } ?? .failure(cannotListen))
            case .failed, .cancelled:
                once.finish(.failure(cannotListen))
            default:
                break
            }
        }
        listener.start(queue: queue)
        do {
            let text = try await once.wait(timeout: .seconds(10)) { try await Task.sleep(for: $0) }
            listener.stateUpdateHandler = nil
            guard let port = UInt16(text), port > 0 else { throw cannotListen }
            return port
        } catch {
            listener.stateUpdateHandler = nil
            listener.cancel()
            throw error is CancellationError ? error : cannotListen
        }
    }

    func code() async throws -> String {
        defer { stop() }
        return try await result.wait(timeout: Self.timeout, sleep: sleep)
    }

    func stop() {
        result.finish(.failure(CancellationError()))
        listener.newConnectionHandler = nil
        listener.cancel()
        let open = lock.withLock {
            defer { connections = [:] }
            return Array(connections.values)
        }
        open.forEach { $0.cancel() }
    }

    // MARK: - Connections

    private func accept(_ connection: NWConnection) {
        guard !result.isFinished else {
            connection.cancel()
            return
        }
        lock.withLock { connections[ObjectIdentifier(connection)] = connection }
        connection.start(queue: queue)
        read(connection, Data())
    }

    /// Reads until the end of the request head, then answers it.
    private func read(_ connection: NWConnection, _ received: Data) {
        connection
            .receive(minimumIncompleteLength: 1, maximumLength: Self.maxHeadBytes) { [weak self] data, _, done, error in
                guard let self else { return connection.cancel() }
                var head = received
                head.append(data ?? Data())
                if head.count > Self.maxHeadBytes || error != nil {
                    return close(connection)
                }
                if let end = head.range(of: Data("\r\n\r\n".utf8)) {
                    return answer(connection, String(bytes: head[..<end.lowerBound], encoding: .utf8) ?? "")
                }
                if done {
                    return close(connection)
                }
                read(connection, head)
            }
    }

    private func answer(_ connection: NWConnection, _ head: String) {
        var outcome = result.isFinished ? .ignore : RedirectRequest.outcome(head, state: state, port: port)
        if outcome != .ignore {
            let first = lock.withLock {
                defer { claimed = true }
                return !claimed
            }
            outcome = first ? outcome : .ignore
        }
        connection.send(
            content: RedirectRequest.response(for: outcome), isComplete: true,
            completion: .contentProcessed { [weak self] _ in
                self?.close(connection)
                switch outcome {
                case .ignore: break
                case let .code(code): self?.result.finish(.success(code))
                case let .failure(failure): self?.result.finish(.failure(failure))
                }
            }
        )
    }

    private func close(_ connection: NWConnection) {
        lock.withLock { connections[ObjectIdentifier(connection)] = nil }
        connection.cancel()
    }
}

extension LoopbackReceiver: CustomReflectable {
    var customMirror: Mirror {
        Mirror(self, children: ["redirectURI": redirectURI], displayStyle: .class)
    }
}
