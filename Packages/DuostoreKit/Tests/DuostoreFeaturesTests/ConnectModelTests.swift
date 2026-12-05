import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Testing

private let invalidKey = "This is not a key file."

private let formDescriptor = SourceDescriptor(kind: .appStoreConnect, fields: [
    SourceField(id: "issuerID", label: "Issuer ID", help: "", kind: .text),
    SourceField(id: "keyID", label: "Key ID", help: "", kind: .text),
    SourceField(id: "privateKey", label: "Private key", help: "", kind: .keyFile(extensions: ["txt"]))
], invalidKeyMessage: invalidKey)

/// Records what it is asked and fails when told to.
final class FakeConnections: ConnectionsRepository, @unchecked Sendable {
    struct Other: Error {}

    private let lock = NSLock()
    private var connectCalls: [[String: String]] = []
    private var disconnectCalls: [SourceKind] = []
    private var updateCalls: [[String: String]] = []
    private var failure: (any Error)?
    /// What `currentValues(_:)` returns: the stored values of the connection being edited.
    private var stored: [String: String] = [:]

    var updates: [[String: String]] {
        lock.withLock { updateCalls }
    }

    func store(_ values: [String: String]) {
        lock.withLock { stored = values }
    }

    var connects: [[String: String]] {
        lock.withLock { connectCalls }
    }

    var disconnects: [SourceKind] {
        lock.withLock { disconnectCalls }
    }

    func fail(with error: (any Error)?) {
        lock.withLock { failure = error }
    }

    private var offered: SourceDescriptor?

    /// Makes `descriptor(for:)` return `descriptor` for its kind instead of the plain form.
    func offer(_ descriptor: SourceDescriptor) {
        lock.withLock { offered = descriptor }
    }

    func descriptor(for kind: SourceKind) -> SourceDescriptor? {
        if let offered = lock.withLock({ offered }), offered.kind == kind {
            return offered
        }
        return kind == .appStoreConnect ? formDescriptor : nil
    }

    func connect(_: SourceKind, fields: [String: String]) async throws {
        let error = lock.withLock {
            connectCalls.append(fields)
            return failure
        }
        if let error {
            throw error
        }
    }

    func disconnect(_ kind: SourceKind) async throws {
        let error = lock.withLock {
            disconnectCalls.append(kind)
            return failure
        }
        if let error {
            throw error
        }
    }

    func currentValues(_: SourceKind) async throws -> [String: String] {
        let (values, error) = lock.withLock { (stored, failure) }
        if let error {
            throw error
        }
        return values
    }

    /// Fails like `connect`; on success the new values become the stored ones.
    func update(_: SourceKind, fields: [String: String]) async throws {
        let error = lock.withLock {
            updateCalls.append(fields)
            if failure == nil {
                stored.merge(fields) { _, new in new }
            }
            return failure
        }
        if let error {
            throw error
        }
    }
}

@MainActor
struct ConnectModelTests {
    private static let keyText = "invented key text 7c1e"

    private func make() -> (ConnectModel, FakeConnections) {
        let app = AppModel(scenario: .empty, clock: { Date(timeIntervalSince1970: 1_780_000_000) })
        let fake = FakeConnections()
        app.connections = fake
        return (ConnectModel(app: app, descriptor: formDescriptor), fake)
    }

    private func filled() -> (ConnectModel, FakeConnections) {
        let (model, fake) = make()
        model.values = ["issuerID": " issuer-1 ", "keyID": "KEY1"]
        model.useKeyText(Self.keyText)
        return (model, fake)
    }

    private func temporaryFile(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("connect-\(UUID().uuidString).txt")
        try data.write(to: url)
        return url
    }

    @Test func emptyFieldsAreNamedInOrderAndNothingIsAsked() async {
        let (model, fake) = make()
        #expect(model.title == "Connect App Store Connect")
        #expect(await model.connect() == false)
        #expect(model.error == "Enter the Issuer ID.")
        model.values["issuerID"] = "issuer-1"
        #expect(await model.connect() == false)
        #expect(model.error == "Enter the Key ID.")
        model.values["keyID"] = "  "
        #expect(await model.connect() == false)
        #expect(model.error == "Enter the Key ID.")
        model.values["keyID"] = "KEY1"
        #expect(await model.connect() == false)
        #expect(model.error == "Choose the private key file.")
        #expect(fake.connects.isEmpty)
    }

    @Test func aFileThatCannotBeAKeyIsRefused() throws {
        let (model, _) = make()
        let large = try temporaryFile(Data(repeating: 0x41, count: ConnectModel.maxKeyBytes + 1))
        let binary = try temporaryFile(Data([0xFF, 0xFE, 0xFD]))
        let empty = try temporaryFile(Data())
        defer { [large, binary, empty].forEach { try? FileManager.default.removeItem(at: $0) } }
        for url in [large, binary, empty, URL(fileURLWithPath: "/nonexistent/chosen-file")] {
            model.useKeyText(Self.keyText)
            model.loadKey(from: url)
            #expect(!model.hasKey)
            #expect(model.error == invalidKey)
        }
        model.useKeyText(String(repeating: "A", count: ConnectModel.maxKeyBytes + 1))
        #expect(!model.hasKey)
        #expect(model.error == invalidKey)
    }

    @Test func aTextFileIsLoadedAndClearsTheError() throws {
        let (model, _) = make()
        model.useKeyText("")
        #expect(model.error == invalidKey)
        let file = try temporaryFile(Data(Self.keyText.utf8))
        defer { try? FileManager.default.removeItem(at: file) }
        model.loadKey(from: file)
        #expect(model.hasKey)
        #expect(model.error == nil)
        model.removeKey()
        #expect(!model.hasKey)
    }

    @Test func connectPassesTheValuesAndDropsTheKey() async {
        let (model, fake) = filled()
        #expect(await model.connect())
        #expect(fake.connects == [["issuerID": "issuer-1", "keyID": "KEY1", "privateKey": Self.keyText]])
        #expect(!model.hasKey)
        #expect(model.values.isEmpty)
        #expect(model.error == nil)
        #expect(!model.isConnecting)
    }

    @Test func aFailureShowsItsSentenceAndStillDropsTheKey() async {
        let (model, fake) = filled()
        fake.fail(with: SourceFailure("Can't reach App Store Connect."))
        #expect(await model.connect() == false)
        #expect(model.error == "Can't reach App Store Connect.")
        #expect(!model.hasKey)
        #expect(model.values["keyID"] == "KEY1")
        // The key has to be chosen again before another try.
        #expect(await model.connect() == false)
        #expect(model.error == "Choose the private key file.")
        #expect(fake.connects.count == 1)

        model.useKeyText(Self.keyText)
        fake.fail(with: FakeConnections.Other())
        #expect(await model.connect() == false)
        #expect(model.error == ConnectModel.failure)
    }

    @Test func cancelDropsEverything() {
        let (model, _) = filled()
        model.cancel()
        #expect(model.values.isEmpty)
        #expect(!model.hasKey)
        #expect(model.error == nil)
    }

    @Test func printingTheModelNeverShowsTheKeyOrTheValues() {
        let (model, _) = filled()
        var dumped = ""
        dump(model, to: &dumped)
        for text in [String(describing: model), String(reflecting: model), dumped] {
            #expect(!text.contains(Self.keyText))
            #expect(!text.contains("issuer-1"))
        }
    }

    @Test func withoutAConnectionsRepositoryItSaysSo() async {
        let app = AppModel(scenario: .empty)
        let model = ConnectModel(app: app, descriptor: formDescriptor)
        model.values = ["issuerID": "a", "keyID": "b"]
        model.useKeyText(Self.keyText)
        #expect(await model.connect() == false)
        #expect(model.error == ConnectModel.notAvailable)
    }

    @Test func anOptionalFieldMayStayEmptyAndIsPassedWhenFilled() async {
        let app = AppModel(scenario: .empty, clock: { Date(timeIntervalSince1970: 1_780_000_000) })
        let fake = FakeConnections()
        app.connections = fake
        let descriptor = SourceDescriptor(kind: .appStoreConnect, fields: [
            SourceField(id: "issuerID", label: "Issuer ID", help: "", kind: .text),
            SourceField(id: "vendorNumber", label: "Vendor number", help: "", kind: .text, isOptional: true),
            SourceField(id: "privateKey", label: "Private key", help: "", kind: .keyFile(extensions: ["txt"]))
        ], invalidKeyMessage: invalidKey)
        let model = ConnectModel(app: app, descriptor: descriptor)
        model.values = ["issuerID": "issuer-1", "vendorNumber": "   "]
        model.useKeyText(Self.keyText)
        #expect(await model.connect())
        #expect(fake.connects.last == ["issuerID": "issuer-1", "privateKey": Self.keyText])

        // A required field is still asked for; the optional one never is.
        model.values = ["vendorNumber": "80000001"]
        model.useKeyText(Self.keyText)
        #expect(await model.connect() == false)
        #expect(model.error == "Enter the Issuer ID.")
        model.values["issuerID"] = "issuer-1"
        #expect(await model.connect())
        #expect(fake.connects.last == ["issuerID": "issuer-1", "vendorNumber": "80000001", "privateKey": Self.keyText])
    }

    @Test func aSecretIsAskedForPassedTrimmedAndDroppedLikeAKey() async {
        let app = AppModel(scenario: .empty, clock: { Date(timeIntervalSince1970: 1_780_000_000) })
        let fake = FakeConnections()
        app.connections = fake
        let descriptor = SourceDescriptor(kind: .revenueCat, fields: [
            SourceField(id: "apiKey", label: "Secret API key", help: "", kind: .secret),
            SourceField(id: "projectID", label: "Project ID", help: "", kind: .text, isOptional: true, isEditable: true)
        ], invalidKeyMessage: invalidKey)
        let model = ConnectModel(app: app, descriptor: descriptor)
        #expect(await model.connect() == false)
        #expect(model.error == "Enter the Secret API key.")

        model.secretText = " \(Self.keyText) "
        #expect(model.hasKey)
        #expect(model.values.isEmpty)
        var dumped = ""
        dump(model, to: &dumped)
        #expect(!dumped.contains(Self.keyText))
        fake.fail(with: SourceFailure("RevenueCat did not accept this key."))
        #expect(await model.connect() == false)
        #expect(fake.connects == [["apiKey": Self.keyText]])
        // Dropped after the try, so it has to be entered again.
        #expect(model.secretText.isEmpty)
        #expect(!model.hasKey)

        let editing = ConnectModel(app: app, descriptor: descriptor, editing: true)
        #expect(editing.inputFields.map(\.id) == ["projectID"])
        #expect(editing.keepsKey)
        editing.secretText = Self.keyText
        #expect(!editing.hasKey)
    }
}
