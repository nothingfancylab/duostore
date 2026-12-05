import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Testing

private let fixedNow = Date(timeIntervalSince1970: 1_780_000_000)

/// Like App Store Connect: two ids shown read-only, a key, and an editable vendor number.
private let editable = SourceDescriptor(kind: .appStoreConnect, fields: [
    SourceField(id: "issuerID", label: "Issuer ID", help: "", kind: .text),
    SourceField(id: "keyID", label: "Key ID", help: "", kind: .text),
    SourceField(id: "privateKey", label: "Private key", help: "", kind: .keyFile(extensions: ["txt"])),
    SourceField(id: "vendorNumber", label: "Vendor number", help: "", kind: .text, isEditable: true)
], invalidKeyMessage: "This is not a key file.")

/// The edit form of a connected source ("Edit…"), and the ways to open it.
@MainActor
struct ConnectionEditTests {
    private static let stored = ["issuerID": "issuer-1", "keyID": "KEY1"]

    private struct Setup {
        let model: ConnectModel
        let fake: FakeConnections
        let app: AppModel
    }

    private func setup(stored: [String: String] = Self.stored) -> Setup {
        let app = AppModel(ownData: Demo.repositories(.sample, now: fixedNow), clock: { fixedNow })
        let fake = FakeConnections()
        fake.offer(editable)
        fake.store(stored)
        app.connections = fake
        return Setup(model: ConnectModel(app: app, descriptor: editable, editing: true), fake: fake, app: app)
    }

    private func make(stored: [String: String] = Self.stored) -> (ConnectModel, FakeConnections) {
        let made = setup(stored: stored)
        return (made.model, made.fake)
    }

    @Test func theFormAsksOnlyForTheEditableFieldsAndSaysTheKeyStays() async {
        let (model, _) = make(stored: Self.stored.merging(["vendorNumber": "80000001"]) { $1 })
        #expect(model.title == "Edit App Store Connect")
        #expect(model.submitTitle == "Test and Save")
        #expect(model.inputFields.map(\.id) == ["vendorNumber"])
        #expect(model.keepsKey)
        #expect(ConnectModel.keyStays == "The key stays as it is. To use another key, disconnect and connect again.")

        await model.loadCurrentValues()
        #expect(model.values == ["vendorNumber": "80000001"])
        #expect(model.readOnlyFields.map(\.id) == ["issuerID", "keyID"])
        #expect(model.fixedValues == Self.stored)
        #expect(model.error == nil)
    }

    @Test func anOldConnectionWithoutAVendorNumberOpensWithTheFieldEmpty() async {
        let (model, _) = make()
        await model.loadCurrentValues()
        #expect(model.values.isEmpty)
        #expect(model.readOnlyFields.map(\.id) == ["issuerID", "keyID"])
    }

    @Test func anEmptyRequiredValueIsNamedAndNothingIsAsked() async {
        let (model, fake) = make()
        await model.loadCurrentValues()
        model.values["vendorNumber"] = "  "
        #expect(await model.connect() == false)
        #expect(model.error == "Enter the Vendor number.")
        #expect(fake.updates.isEmpty)
    }

    @Test func savingSendsOnlyTheEditableValuesAndNoKey() async {
        let (model, fake) = make()
        await model.loadCurrentValues()
        model.values["vendorNumber"] = " 80000001 "
        #expect(await model.connect())
        #expect(fake.updates == [["vendorNumber": "80000001"]])
        #expect(model.values.isEmpty)
        #expect(model.error == nil)
    }

    @Test func aFailureShowsItsSentenceAndKeepsTheValues() async {
        let (model, fake) = make()
        await model.loadCurrentValues()
        model.values["vendorNumber"] = "80000001"
        fake.fail(with: SourceFailure("The vendor number has digits only."))
        #expect(await model.connect() == false)
        #expect(model.error == "The vendor number has digits only.")
        #expect(model.values["vendorNumber"] == "80000001")

        fake.fail(with: FakeConnections.Other())
        #expect(await model.connect() == false)
        #expect(model.error == ConnectModel.updateFailure)
    }

    @Test func aConnectionThatCannotBeReadSaysSo() async {
        let (model, fake) = make()
        fake.fail(with: SourceFailure("Duostore could not read the key from the Keychain. Connect again."))
        await model.loadCurrentValues()
        #expect(model.error == "Duostore could not read the key from the Keychain. Connect again.")
        #expect(model.values.isEmpty)
    }

    @Test func theEditFormTakesNoKey() throws {
        let (model, _) = make()
        model.useKeyText("invented key text 7c1e")
        #expect(!model.hasKey)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("edit-\(UUID().uuidString).txt")
        try Data("invented key text 7c1e".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        model.loadKey(from: file)
        #expect(!model.hasKey)
        var dumped = ""
        dump(model, to: &dumped)
        #expect(!dumped.contains("invented key"))
    }

    @Test func sourcesRowOffersEditForAConnectedEditableSource() {
        let made = setup()
        let (fake, app) = (made.fake, made.app)
        let sources = SourcesModel(app: app)
        func status(_ state: SyncState, account: String?) -> SourceStatus {
            SourceStatus(kind: .appStoreConnect, state: state, account: account, lastSync: nil, detail: nil, apps: [])
        }
        #expect(sources.canEdit(status(.synced, account: "API key · KEY1")))
        #expect(sources.canEdit(status(.cached, account: "API key · KEY1")))
        #expect(!sources.canEdit(status(.needsAction, account: nil)), "the key could not be read")
        #expect(!sources.canEdit(status(.notConnected, account: nil)))
        fake.offer(SourceDescriptor(kind: .appStoreConnect, fields: [], invalidKeyMessage: ""))
        #expect(!sources.canEdit(status(.synced, account: "API key · KEY1")), "nothing to edit")

        fake.offer(editable)
        sources.openEdit(.appStoreConnect)
        #expect(app.isConnectSheetPresented)
        #expect(app.connectSheetSource == .appStoreConnect)
        #expect(app.connectSheetEdits)
        sources.openConnect(.appStoreConnect)
        #expect(!app.connectSheetEdits)
    }

    @Test func theVendorNumberAttentionRowOpensTheEditForm() {
        let app = setup().app
        let overview = OverviewModel(app: app)
        overview.open(AttentionItem(
            id: "sales-vendor-number", level: .warning, title: "Add your vendor number to see downloads and revenue",
            detail: "Sources › App Store Connect › Edit…", action: "Add", target: .sources,
            editsSource: .appStoreConnect
        ))
        #expect(app.route == .sources)
        #expect(app.isConnectSheetPresented)
        #expect(app.connectSheetSource == .appStoreConnect)
        #expect(app.connectSheetEdits)
    }

    @Test func withoutConnectionsTheRowOnlyNavigates() {
        let app = AppModel(scenario: .sample, clock: { fixedNow })
        OverviewModel(app: app).open(AttentionItem(
            id: "x", level: .warning, title: "", detail: "", action: "Add", target: .sources,
            editsSource: .appStoreConnect
        ))
        #expect(app.route == .sources)
        #expect(!app.isConnectSheetPresented)
    }
}
