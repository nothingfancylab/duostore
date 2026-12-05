import Foundation

/// An exclusive claim on the MCP state directory, held for as long as the object lives (or the process).
///
/// Two copies of the app share one state file, and each keeps the whole state in memory, so the second
/// would undo the first's changes. Only the copy that holds the lock runs the server and changes tokens.
/// The system drops the claim when the process ends, however it ends.
public final class StateLock: Sendable {
    public static let fileName = "mcp-state.lock"

    private let descriptor: Int32

    /// Takes the lock on `directory` (created with mode 0700 when missing), or returns nil when another
    /// holder has it or the lock file cannot be opened. Never waits.
    public init?(directory: URL) {
        let manager = FileManager.default
        guard (try? manager.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )) != nil else { return nil }
        let path = directory.appendingPathComponent(Self.fileName).path
        let descriptor = open(path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return nil }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            return nil
        }
        self.descriptor = descriptor
    }

    deinit {
        close(descriptor)
    }
}
