import DuostoreCore
import Foundation
import Observation

/// The connect form for one source. The key is never shown: it is held here only until
/// "Test and Connect" or "Cancel" ends, then dropped. Afterwards it exists only in the Keychain.
@MainActor
@Observable
public final class ConnectModel: CustomReflectable {
    /// A key file is a few hundred bytes; nothing larger is read.
    public static let maxKeyBytes = 16 * 1024
    public static let notAvailable = "Connecting is not available here."
    public static let failure = "The connection could not be made. Try again."

    public let descriptor: SourceDescriptor
    /// The text fields' values, by field id.
    public var values: [String: String] = [:]
    public private(set) var hasKey = false
    public private(set) var isConnecting = false
    public private(set) var error: String?

    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private var key: String?

    public init(app: AppModel, descriptor: SourceDescriptor) {
        self.app = app
        self.descriptor = descriptor
    }

    /// Never the values or the key.
    public nonisolated var customMirror: Mirror {
        Mirror(self, children: ["source": descriptor.kind.rawValue], displayStyle: .class)
    }

    public var title: String {
        "Connect \(descriptor.kind.displayName)"
    }

    /// Takes pasted key text. Empty or oversized text is refused with the source's sentence.
    public func useKeyText(_ text: String) {
        guard !text.isEmpty, text.utf8.count <= Self.maxKeyBytes else {
            refuseKey()
            return
        }
        key = text
        hasKey = true
        error = nil
    }

    /// Reads a chosen key file: at most `maxKeyBytes`, UTF-8. No bookmark is kept.
    public func loadKey(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            refuseKey()
            return
        }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: Self.maxKeyBytes + 1)) ?? Data()
        guard data.count <= Self.maxKeyBytes, let text = String(data: data, encoding: .utf8) else {
            refuseKey()
            return
        }
        useKeyText(text)
    }

    public func removeKey() {
        key = nil
        hasKey = false
    }

    private func refuseKey() {
        removeKey()
        error = descriptor.invalidKeyMessage
    }

    /// Checks that every required field has a value, then tests and connects. The key is dropped whatever
    /// the outcome; the text values stay after a failure so only the key has to be chosen again.
    public func connect() async -> Bool {
        guard !isConnecting else { return false }
        var fields: [String: String] = [:]
        for field in descriptor.fields {
            switch field.kind {
            case .text:
                let text = (values[field.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty, field.isOptional {
                    continue
                }
                guard !text.isEmpty else {
                    error = "Enter the \(field.label)."
                    return false
                }
                fields[field.id] = text
            case .keyFile:
                guard let key else {
                    error = "Choose the \(field.label.lowercased()) file."
                    return false
                }
                fields[field.id] = key
            }
        }
        guard let connections = app.connections else {
            error = Self.notAvailable
            return false
        }
        isConnecting = true
        defer { isConnecting = false }
        removeKey()
        do {
            try await connections.connect(descriptor.kind, fields: fields)
            values = [:]
            error = nil
            return true
        } catch let failure as SourceFailure {
            error = failure.message
        } catch {
            self.error = Self.failure
        }
        return false
    }

    /// Drops the values and the key.
    public func cancel() {
        values = [:]
        removeKey()
        error = nil
    }
}
