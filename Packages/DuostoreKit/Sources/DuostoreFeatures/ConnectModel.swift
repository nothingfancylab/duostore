import DuostoreCore
import Foundation
import Observation

/// The connect form for one source, or the edit form of a connected one. The key is never shown: when
/// connecting it is held here only until "Test and Connect" or "Cancel" ends, then dropped. Afterwards it
/// exists only in the Keychain. The edit form never takes or holds a key.
@MainActor
@Observable
public final class ConnectModel: CustomReflectable {
    /// A key file is a few hundred bytes; nothing larger is read.
    public static let maxKeyBytes = 16 * 1024
    public static let notAvailable = "Connecting is not available here."
    public static let failure = "The connection could not be made. Try again."
    public static let updateFailure = "The connection could not be changed. Try again."
    /// Shown on the edit form in place of the key.
    public static let keyStays = "The key stays as it is. To use another key, disconnect and connect again."

    public let descriptor: SourceDescriptor
    /// True for the edit form of a connected source.
    public let isEditing: Bool
    /// The text fields' values, by field id.
    public var values: [String: String] = [:]
    /// On the edit form, the stored values of the text fields that cannot change, by field id.
    public private(set) var fixedValues: [String: String] = [:]
    public private(set) var hasKey = false
    public private(set) var isConnecting = false
    public private(set) var error: String?

    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private var key: String?
    /// The connect or save that runs; `cancel()` cancels it, which stops a browser sign-in's listener.
    @ObservationIgnored private var running: Task<Void, any Error>?

    public init(app: AppModel, descriptor: SourceDescriptor, editing: Bool = false) {
        self.app = app
        self.descriptor = descriptor
        isEditing = editing
    }

    /// Never the values or the key.
    public nonisolated var customMirror: Mirror {
        Mirror(self, children: ["source": descriptor.kind.rawValue], displayStyle: .class)
    }

    public var title: String {
        "\(isEditing ? "Edit" : "Connect") \(descriptor.kind.displayName)"
    }

    public var submitTitle: String {
        if case let .browser(provider) = descriptor.signIn, !isEditing {
            return isConnecting ? "Signing In…" : "Sign In with \(provider)…"
        }
        if isConnecting {
            return "Testing…"
        }
        return isEditing ? "Test and Save" : "Test and Connect"
    }

    /// The fields the form asks for: all of them when connecting, the editable ones when editing.
    public var inputFields: [SourceField] {
        isEditing ? descriptor.fields.filter(\.isEditable) : descriptor.fields
    }

    /// On the edit form, the text fields shown read-only with their stored value, in descriptor order.
    public var readOnlyFields: [SourceField] {
        guard isEditing else { return [] }
        return descriptor.fields.filter { field in
            !field.isEditable && field.kind == .text && fixedValues[field.id] != nil
        }
    }

    /// While a browser sign-in runs, what the form says; nil otherwise.
    public var waitingText: String? {
        guard isConnecting, !isEditing, case .browser = descriptor.signIn else { return nil }
        return Self.finishInBrowser
    }

    public static let finishInBrowser = "Finish signing in in your browser…"

    /// On the edit form, true when the source has a key: the form says it stays.
    public var keepsKey: Bool {
        isEditing && descriptor.fields.contains { $0.kind != .text }
    }

    /// The text of a `.secret` field while it is typed, for the secure field only. Held with the key and
    /// dropped with it; never shown, never logged.
    public var secretText: String {
        // Reads `hasKey` so the field follows it, and empties when the key is dropped.
        get { hasKey ? key ?? "" : "" }
        set {
            guard !isEditing else { return }
            key = newValue.isEmpty ? nil : newValue
            hasKey = key != nil
        }
    }

    /// Fills the edit form from the stored connection: the editable values to change and the others to show.
    public func loadCurrentValues() async {
        guard isEditing else { return }
        guard let connections = app.connections else {
            error = Self.notAvailable
            return
        }
        do {
            let current = try await connections.currentValues(descriptor.kind)
            let editable = Set(inputFields.map(\.id))
            values = current.filter { editable.contains($0.key) }
            fixedValues = current.filter { !editable.contains($0.key) }
            error = nil
        } catch let failure as SourceFailure {
            error = failure.message
        } catch {
            self.error = Self.updateFailure
        }
    }

    /// Takes pasted key text. Empty or oversized text is refused with the source's sentence. The edit form
    /// takes no key.
    public func useKeyText(_ text: String) {
        guard !isEditing else { return }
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
        guard !isEditing else { return }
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

    /// Checks that every required field the form asks for has a value, then tests and connects (or saves
    /// the edit). The key is dropped whatever the outcome; the text values stay after a failure so only the
    /// key has to be chosen again.
    public func connect() async -> Bool {
        guard !isConnecting, let fields = checkedFields() else { return false }
        guard let connections = app.connections else {
            error = Self.notAvailable
            return false
        }
        isConnecting = true
        error = nil
        removeKey()
        let (kind, editing) = (descriptor.kind, isEditing)
        let task = Task {
            try await editing ? connections.update(kind, fields: fields) : connections.connect(kind, fields: fields)
        }
        running = task
        defer {
            isConnecting = false
            running = nil
        }
        do {
            try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
            values = [:]
            error = nil
            return true
        } catch is CancellationError {
            error = nil
        } catch let failure as SourceFailure {
            error = failure.message
        } catch {
            self.error = isEditing ? Self.updateFailure : Self.failure
        }
        return false
    }

    /// The trimmed values by field id, or nil with `error` naming the first missing one.
    private func checkedFields() -> [String: String]? {
        var fields: [String: String] = [:]
        for field in inputFields {
            switch field.kind {
            case .text:
                let text = (values[field.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty, field.isOptional {
                    continue
                }
                guard !text.isEmpty else {
                    error = "Enter the \(field.label)."
                    return nil
                }
                fields[field.id] = text
            case .keyFile:
                guard let key else {
                    error = "Choose the \(field.label.lowercased()) file."
                    return nil
                }
                fields[field.id] = key
            case .secret:
                let text = (key ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else {
                    error = "Enter the \(field.label)."
                    return nil
                }
                fields[field.id] = text
            }
        }
        return fields
    }

    /// Stops a connect that runs (a browser sign-in stops waiting), then drops the values and the key.
    public func cancel() {
        running?.cancel()
        values = [:]
        fixedValues = [:]
        removeKey()
        error = nil
    }
}

public extension AppModel {
    /// Opens the connect sheet on the edit form of a connected source. Does nothing when the source
    /// cannot be edited here (no connections, or no editable field).
    func openConnectionEdit(_ kind: SourceKind) {
        guard connections?.descriptor(for: kind)?.canEdit == true else { return }
        connectSheetSource = kind
        connectSheetEdits = true
        isConnectSheetPresented = true
    }
}
