import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Testing

private let browserForm = SourceDescriptor(kind: .adMob, fields: [
    SourceField(id: "clientID", label: "Client ID", help: "", kind: .text),
    SourceField(id: "clientSecret", label: "Client secret", help: "", kind: .secret),
    SourceField(id: "publisherID", label: "Publisher ID", help: "", kind: .text, isOptional: true, isEditable: true)
], invalidKeyMessage: "Not a client.", signIn: .browser(provider: "Google"))

/// Connects only after the test lets it, as a browser sign-in waits for the person; cancelling ends it.
final class SignInConnections: ConnectionsRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [[String: String]] = []
    private var cancelled = false
    private let gate = Gate()

    var connects: [[String: String]] {
        lock.withLock { calls }
    }

    var wasCancelled: Bool {
        lock.withLock { cancelled }
    }

    func untilWaiting() async {
        await gate.untilEntered()
    }

    func descriptor(for kind: SourceKind) -> SourceDescriptor? {
        kind == .adMob ? browserForm : nil
    }

    func connect(_: SourceKind, fields: [String: String]) async throws {
        lock.withLock { calls.append(fields) }
        Task { await gate.wait() }
        do {
            try await Task.sleep(for: .seconds(600))
        } catch {
            lock.withLock { cancelled = true }
            throw CancellationError()
        }
    }

    func disconnect(_: SourceKind) async throws {}

    func currentValues(_: SourceKind) async throws -> [String: String] {
        [:]
    }

    func update(_: SourceKind, fields _: [String: String]) async throws {}
}

@MainActor
struct ConnectModelSignInTests {
    private func make() -> (ConnectModel, SignInConnections) {
        let app = AppModel(scenario: .empty, clock: { Date(timeIntervalSince1970: 1_780_000_000) })
        let fake = SignInConnections()
        app.connections = fake
        return (ConnectModel(app: app, descriptor: browserForm), fake)
    }

    @Test func theButtonSignsInWithGoogle() {
        let (model, _) = make()
        #expect(model.submitTitle == "Sign In with Google…")
        #expect(model.waitingText == nil)
        let editing = ConnectModel(app: AppModel(scenario: .empty, clock: { Date() }), descriptor: browserForm,
                                   editing: true)
        #expect(editing.submitTitle == "Test and Save")
    }

    @Test func whileTheBrowserIsOpenTheFormWaitsAndCancelStopsIt() async {
        let (model, fake) = make()
        model.values = ["clientID": " client.apps.googleusercontent.com "]
        model.secretText = "invented-secret"
        let connecting = Task { await model.connect() }
        await fake.untilWaiting()
        #expect(model.isConnecting)
        #expect(model.submitTitle == "Signing In…")
        #expect(model.waitingText == ConnectModel.finishInBrowser)
        #expect(ConnectModel.finishInBrowser == "Finish signing in in your browser…")
        #expect(fake.connects == [["clientID": "client.apps.googleusercontent.com", "clientSecret": "invented-secret"]])
        // The secret is dropped as soon as the sign-in starts.
        #expect(model.secretText.isEmpty)

        model.cancel()
        #expect(await connecting.value == false)
        #expect(fake.wasCancelled)
        #expect(model.error == nil)
        #expect(!model.isConnecting)
        #expect(model.waitingText == nil)
    }
}
