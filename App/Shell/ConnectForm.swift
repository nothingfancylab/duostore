import AppKit
import DuostoreCore
import DuostoreFeatures
import SwiftUI
import UniformTypeIdentifiers

/// The connect form for one source, built from its descriptor: text fields and one key, a file or a secret.
/// A key file comes from "Choose File…" or the system Paste button and is never shown; the form only
/// says whether one is loaded. A secret is typed or pasted in a secure field. "Test and Connect" makes one read, then
/// saves the key in the Keychain. A source that signs in in the browser says "Sign In with Google…" instead and,
/// while the browser is open, "Finish signing in in your browser…"; Cancel stops waiting.
/// The edit form of a connected source shows only the editable fields, the others read-only, and no key.
struct ConnectForm: View {
    @Bindable var model: ConnectModel
    let scenarios: ScenarioController

    @Environment(\.dismiss) private var dismiss
    @State private var isChoosingFile = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.section) {
            Text(model.title)
                .font(Theme.Font.cardTitleLarge)
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)

            // The steps and fields scroll when the form is taller than the display; the error and the
            // buttons below stay in view.
            ScrollView {
                fields
                    .padding(.horizontal, Self.focusRingInset)
            }
            .padding(.horizontal, -Self.focusRingInset)

            if let error = model.error {
                InlineProblem(message: error, identifier: "connect.error")
            }

            if let waiting = model.waitingText {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(waiting)
                        .font(Theme.Font.body)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("connect.waiting")
            }

            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button("Cancel") {
                    model.cancel()
                    dismiss()
                }
                .buttonStyle(.duostore(.secondary, size: .regular))
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("connect.cancel")
                Button(model.submitTitle, action: connect)
                    .buttonStyle(.duostore(.primary, size: .regular))
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.isConnecting)
                    .accessibilityIdentifier("connect.submit")
            }
        }
        .frame(maxHeight: Self.maxHeight)
        .interactiveDismissDisabled(model.isConnecting)
        .task { await model.loadCurrentValues() }
        .onDisappear { model.cancel() }
    }

    /// Room for a text field's focus ring, which the scroll view would cut off at its edge.
    private static let focusRingInset: CGFloat = 4

    /// The tallest the form may be so that the sheet, which hangs from the main window's title bar, ends above
    /// the bottom of the display (and the Dock).
    private static var maxHeight: CGFloat {
        let window = NSApp.mainWindow
        guard let screen = window?.screen ?? NSScreen.main else { return 640 }
        let visible = screen.visibleFrame
        let top = min(window?.frame.maxY ?? visible.maxY, visible.maxY)
        // The title bar above the sheet, the sheet's own padding and a margin at the bottom.
        let around = 56 + 2 * Theme.Space.page + 16
        return max(320, top - visible.minY - around)
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: Theme.Space.section) {
            if !model.descriptor.note.isEmpty, !model.isEditing {
                help(model.descriptor.note)
                    .accessibilityIdentifier("connect.note")
            }

            if !model.descriptor.steps.isEmpty, !model.isEditing {
                steps
            }

            ForEach(model.readOnlyFields, id: \.id) { field in
                readOnlyField(field)
            }

            if model.keepsKey {
                help(ConnectModel.keyStays)
                    .accessibilityIdentifier("connect.keyStays")
            }

            ForEach(model.inputFields, id: \.id) { field in
                switch field.kind {
                case .text: textField(field)
                case let .keyFile(extensions): keyField(field, extensions: extensions)
                case .secret: secretField(field)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A stored value the edit form shows but does not change, such as the Key ID.
    private func readOnlyField(_ field: SourceField) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            fieldLabel(field.label)
            Text(model.fixedValues[field.id] ?? "")
                .font(Theme.Font.mono)
                .foregroundStyle(Theme.Color.textSecondary)
                .textSelection(.enabled)
                .accessibilityLabel(field.label)
                .accessibilityValue(model.fixedValues[field.id] ?? "")
                .accessibilityIdentifier("connect.readOnly.\(field.id)")
        }
    }

    private func textField(_ field: SourceField) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            fieldLabel(field.label)
            TextField(field.label, text: Binding(
                get: { model.values[field.id] ?? "" },
                set: { model.values[field.id] = $0 }
            ), prompt: field.placeholder.isEmpty ? nil : Text(field.placeholder))
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .disabled(model.isConnecting)
                .accessibilityLabel(field.label)
                .accessibilityIdentifier("connect.field.\(field.id)")
            help(field.help)
            if let link = field.link {
                pageLink(link, identifier: "connect.field.\(field.id).link")
            }
        }
    }

    /// A key typed or pasted as text, in a secure field: its characters are never shown.
    private func secretField(_ field: SourceField) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            fieldLabel(field.label)
            SecureField(field.label, text: $model.secretText,
                        prompt: field.placeholder.isEmpty ? nil : Text(field.placeholder))
                .textFieldStyle(.roundedBorder)
                .disabled(model.isConnecting)
                .accessibilityLabel(field.label)
                .accessibilityIdentifier("connect.secret.\(field.id)")
            help(field.help)
        }
    }

    /// What to do in the source's console first, numbered, then a link to each page the steps mention.
    private var steps: some View {
        VStack(alignment: .leading, spacing: 6) {
            fieldLabel("Before you start")
            ForEach(Array(model.descriptor.steps.enumerated()), id: \.offset) { index, step in
                Text("\(index + 1). \(step)")
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            FlowLayout(spacing: 16) {
                ForEach(Array(model.descriptor.links.enumerated()), id: \.offset) { index, link in
                    pageLink(link, identifier: Self.linkIdentifier(index, of: model.descriptor.links.count))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Before you start")
    }

    /// The first link keeps "connect.steps.link" and the last (the source's guide) "connect.steps.guide";
    /// the pages between them are numbered.
    private static func linkIdentifier(_ index: Int, of count: Int) -> String {
        if index == 0 {
            return "connect.steps.link"
        }
        return index == count - 1 ? "connect.steps.guide" : "connect.steps.link.\(index)"
    }

    private func pageLink(_ link: SourceLink, identifier: String) -> some View {
        Link(link.title, destination: link.url)
            .font(Theme.Font.sub)
            .accessibilityIdentifier(identifier)
    }

    private func keyField(_ field: SourceField, extensions: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            fieldLabel(field.label)
            HStack(spacing: 8) {
                Text(model.hasKey ? "\(field.label) loaded" : "No \(field.label.lowercased()) yet")
                    .font(Theme.Font.body)
                    .foregroundStyle(model.hasKey ? Theme.Color.textPrimary : Theme.Color.textMuted)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isStaticText)
                    .accessibilityLabel(field.label)
                    .accessibilityValue(model.hasKey ? "Loaded" : "Not loaded")
                    .accessibilityIdentifier("connect.key.status")
                Spacer(minLength: 8)
                Button("Choose File…") { isChoosingFile = true }
                    .buttonStyle(.duostore(.secondary))
                    .accessibilityLabel("Choose the \(field.label.lowercased()) file")
                    .accessibilityIdentifier("connect.key.choose")
                PasteButton(payloadType: String.self) { strings in
                    Task { @MainActor in model.useKeyText(strings.first ?? "") }
                }
                .accessibilityLabel("Paste the \(field.label.lowercased())")
                .accessibilityIdentifier("connect.key.paste")
                if model.hasKey {
                    Button("Remove") { model.removeKey() }
                        .buttonStyle(.duostore(.secondary))
                        .accessibilityLabel("Remove the \(field.label.lowercased())")
                        .accessibilityIdentifier("connect.key.remove")
                }
            }
            .disabled(model.isConnecting)
            help(field.help)
        }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: Self.types(extensions)) { result in
            if case let .success(url) = result {
                model.loadKey(from: url)
            }
        }
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(Theme.Font.bodyEmphasis)
            .foregroundStyle(Theme.Color.textPrimary)
            .accessibilityHidden(true)
    }

    private func help(_ text: String) -> some View {
        Text(text)
            .font(Theme.Font.sub)
            .foregroundStyle(Theme.Color.textMuted)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The file types for the key's extensions; any file when the system knows none of them.
    private static func types(_ extensions: [String]) -> [UTType] {
        let types = extensions.compactMap { UTType(filenameExtension: $0) }
        return types.isEmpty ? [.data] : types
    }

    private func connect() {
        Task {
            guard await model.connect() else { return }
            // Through the controller, so the MCP server reads the person's data too.
            if scenarios.model.canShowOwnData {
                scenarios.useOwnData()
            } else {
                await scenarios.model.reload()
            }
            dismiss()
        }
    }
}
