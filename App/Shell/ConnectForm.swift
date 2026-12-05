import DuostoreCore
import DuostoreFeatures
import SwiftUI
import UniformTypeIdentifiers

/// The connect form for one source, built from its descriptor: text fields and one key file.
/// The key comes from "Choose File…" or the system Paste button and is never shown; the form only
/// says whether one is loaded. "Test and Connect" makes one read, then saves the key in the Keychain.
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

            if !model.descriptor.steps.isEmpty {
                steps
            }

            ForEach(model.descriptor.fields, id: \.id) { field in
                switch field.kind {
                case .text: textField(field)
                case let .keyFile(extensions): keyField(field, extensions: extensions)
                }
            }

            if let error = model.error {
                InlineProblem(message: error, identifier: "connect.error")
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
                Button(model.isConnecting ? "Testing…" : "Test and Connect", action: connect)
                    .buttonStyle(.duostore(.primary, size: .regular))
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.isConnecting)
                    .accessibilityIdentifier("connect.submit")
            }
        }
        .interactiveDismissDisabled(model.isConnecting)
        .onDisappear { model.cancel() }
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

    /// What to do in the source's console first, numbered, with a link to where it starts.
    private var steps: some View {
        VStack(alignment: .leading, spacing: 6) {
            fieldLabel("Before you start")
            ForEach(Array(model.descriptor.steps.enumerated()), id: \.offset) { index, step in
                Text("\(index + 1). \(step)")
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 16) {
                if let link = model.descriptor.stepsLink {
                    pageLink(link, identifier: "connect.steps.link")
                }
                if let link = model.descriptor.guideLink {
                    pageLink(link, identifier: "connect.steps.guide")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Before you start")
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
