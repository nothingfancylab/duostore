import DuostoreCore
import Foundation
import os

/// Keeps each source's snapshot in `source-<kind>.json` inside `directory` (the app's own Application Support
/// folder, inside its sandbox container). The directory is 0700; each file is 0600, excluded from backups and
/// written atomically (temporary file, full sync, rename). A file that cannot be read, does not decode, has
/// another version or names another source is removed and reads as nothing. Nothing about a file's content
/// reaches the log.
public struct FileSnapshotStore: SnapshotStore {
    private let directory: URL
    private let log = Logger(subsystem: "com.nothingfancylab.duostore", category: "snapshots")

    public init(directory: URL) {
        self.directory = directory
    }

    func fileURL(_ kind: SourceKind) -> URL {
        directory.appendingPathComponent("source-\(kind.rawValue).json")
    }

    private struct Header: Decodable {
        let version: Int
    }

    public func load(_ kind: SourceKind) -> StoredSource? {
        let url = fileURL(kind)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let data = try? Data(contentsOf: url),
              let header = try? JSONDecoder().decode(Header.self, from: data),
              header.version == StoredSource.currentVersion,
              let stored = try? JSONDecoder().decode(StoredSource.self, from: data),
              stored.kind == kind
        else {
            log.error("\(kind.rawValue, privacy: .public): stored snapshot not usable, removed")
            delete(kind)
            return nil
        }
        return stored
    }

    public func save(_ stored: StoredSource) throws {
        let manager = FileManager.default
        try manager.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let data = try JSONEncoder().encode(stored)
        var target = fileURL(stored.kind)
        let temporary = directory.appendingPathComponent(".source-\(stored.kind.rawValue).\(UUID().uuidString).tmp")
        try Self.write(data, to: temporary)
        guard rename(temporary.path, target.path) == 0 else {
            unlink(temporary.path)
            throw CocoaError(.fileWriteUnknown)
        }
        let directoryDescriptor = open(directory.path, O_RDONLY)
        if directoryDescriptor >= 0 {
            _ = Self.fullSync(directoryDescriptor)
            close(directoryDescriptor)
        }
        // The rename replaced the file, so its backup exclusion is set again each time.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try target.setResourceValues(values)
    }

    public func delete(_ kind: SourceKind) {
        let url = fileURL(kind)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            log.error("\(kind.rawValue, privacy: .public): stored snapshot could not be removed")
        }
    }

    /// Writes a new 0600 file, never following a link, and flushes it to the disk.
    private static func write(_ data: Data, to url: URL) throws {
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        let written = data.withUnsafeBytes { buffer -> Bool in
            guard let base = buffer.baseAddress else { return true }
            var offset = 0
            while offset < buffer.count {
                let count = Darwin.write(descriptor, base + offset, buffer.count - offset)
                if count <= 0 {
                    return false
                }
                offset += count
            }
            return true
        }
        let synced = written && fullSync(descriptor)
        let closed = close(descriptor) == 0
        guard synced, closed else {
            unlink(url.path)
            throw CocoaError(.fileWriteUnknown)
        }
    }

    /// Flushes to the disk itself where the system can, otherwise as far as `fsync` goes.
    private static func fullSync(_ descriptor: Int32) -> Bool {
        fcntl(descriptor, F_FULLFSYNC) != -1 || fsync(descriptor) == 0
    }
}
