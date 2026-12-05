import Foundation

/// Keeps the state in `mcp-state.json` inside `directory`: the directory is 0700, the file 0600 and
/// written atomically (temporary file, full sync, rename, directory sync).
///
/// Exactly one instance may exist per state file. The state is read from disk once, at the first use,
/// and kept in memory; later reads never touch the disk and an outside edit is not noticed.
/// A file that cannot be read, decoded or trusted is kept beside it as `mcp-state.corrupt.json` (with a
/// timestamp when that name is taken); the state is then the defaults and `loadIssue()` says why.
/// Until the bad file has been kept, saving throws, so it is never overwritten.
public actor FileMCPStateStore: MCPStateStore, CustomReflectable {
    public static let fileName = "mcp-state.json"
    public static let corruptFileName = "mcp-state.corrupt.json"

    private let directory: URL
    private let now: @Sendable () -> Date
    private let move: @Sendable (URL, URL) throws -> Void
    private var cache: MCPState?
    private var issue: MCPStateIssue?
    private var badFileWaiting = false
    /// The memory holds a change the file does not yet have.
    private var dirty = false
    private var writesFail = false
    private(set) var writeCount = 0

    public init(directory: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.init(directory: directory, now: now, move: { try FileManager.default.moveItem(at: $0, to: $1) })
    }

    init(directory: URL, now: @escaping @Sendable () -> Date, move: @escaping @Sendable (URL, URL) throws -> Void) {
        self.directory = directory
        self.now = now
        self.move = move
    }

    private var fileURL: URL {
        directory.appendingPathComponent(Self.fileName)
    }

    public func load() async throws -> MCPState {
        current()
    }

    public func transact<Value: Sendable>(_ body: MCPStateChange<Value>) async throws -> Value {
        var state = current()
        let step = try body(&state)
        switch step.persistence {
        case .none:
            cache = state
            if dirty {
                // Retry an earlier failed save; this step does not depend on it.
                try? flush()
            }
        case .opportunistic, .required(failClosed: true):
            // The change counts even if it cannot be saved; the next step tries again.
            cache = state
            dirty = true
            try flush()
        case .required(failClosed: false):
            // A change that widens access counts only once it is saved.
            try write(state)
            cache = state
            dirty = false
        }
        return step.value
    }

    private func flush() throws {
        guard let cache else { return }
        try write(cache)
        dirty = false
    }

    /// Test hook: makes every write fail until switched off.
    func failWrites(_ fails: Bool) {
        writesFail = fails
    }

    public func loadIssue() async -> MCPStateIssue? {
        issue
    }

    public nonisolated var customMirror: Mirror {
        Mirror(self, children: [], displayStyle: .class)
    }

    // MARK: Reading

    private func current() -> MCPState {
        if let cache {
            return cache
        }
        var state = readFromDisk()
        let dropped = state.droppedClientCount
        state.droppedClientCount = 0
        cache = state
        if dropped > 0 {
            issue = .clientsDropped(dropped)
            dirty = true
            try? flush()
        }
        return state
    }

    private func readFromDisk() -> MCPState {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return .defaults }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            reject(.unreadable)
            return .defaults
        }
        do {
            return try Self.decoder.decode(MCPState.self, from: data)
        } catch MCPStateIssue.Failure.unsupportedVersion {
            reject(.unsupportedVersion)
        } catch {
            reject(.corrupt)
        }
        return .defaults
    }

    private func reject(_ reason: MCPStateIssue) {
        issue = reason
        badFileWaiting = true
        keepBadFile()
    }

    /// Moves the bad file to a name that is free; never replaces an earlier kept file.
    private func keepBadFile() {
        let manager = FileManager.default
        guard manager.fileExists(atPath: fileURL.path) else {
            badFileWaiting = false
            return
        }
        var target = directory.appendingPathComponent(Self.corruptFileName)
        if manager.fileExists(atPath: target.path) {
            let stamp = Self.stamp(now())
            var name = "mcp-state.corrupt-\(stamp).json"
            var counter = 1
            while manager.fileExists(atPath: directory.appendingPathComponent(name).path) {
                counter += 1
                name = "mcp-state.corrupt-\(stamp)-\(counter).json"
            }
            target = directory.appendingPathComponent(name)
        }
        do {
            try move(fileURL, target)
            badFileWaiting = false
        } catch {
            badFileWaiting = true
        }
    }

    private static func stamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withYear, .withMonth, .withDay, .withTime, .withTimeZone]
        return formatter.string(from: date)
    }

    // MARK: Writing

    private func write(_ state: MCPState) throws {
        if writesFail {
            throw CocoaError(.fileWriteUnknown)
        }
        if badFileWaiting {
            keepBadFile()
            if badFileWaiting {
                throw CocoaError(.fileWriteFileExists)
            }
        }
        let manager = FileManager.default
        try manager.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let data = try Self.encoder.encode(state)
        let temporary = directory.appendingPathComponent(".mcp-state.\(UUID().uuidString).tmp")
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        var succeeded = false
        defer {
            if !succeeded {
                unlink(temporary.path)
            }
        }
        let written = data.withUnsafeBytes { buffer -> Bool in
            var offset = 0
            while offset < buffer.count {
                let count = Darwin.write(descriptor, buffer.baseAddress! + offset, buffer.count - offset)
                if count <= 0 {
                    return false
                }
                offset += count
            }
            return true
        }
        let synced = written && Self.fullSync(descriptor)
        let closed = close(descriptor) == 0
        guard synced, closed, rename(temporary.path, fileURL.path) == 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
        succeeded = true
        let directoryDescriptor = open(directory.path, O_RDONLY)
        if directoryDescriptor >= 0 {
            _ = Self.fullSync(directoryDescriptor)
            close(directoryDescriptor)
        }
        writeCount += 1
    }

    /// Flushes to the disk itself where the system can, otherwise as far as `fsync` goes.
    private static func fullSync(_ descriptor: Int32) -> Bool {
        fcntl(descriptor, F_FULLFSYNC) != -1 || fsync(descriptor) == 0
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
