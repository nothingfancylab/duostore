import AppKit
import DuostoreFeatures
import SwiftUI

/// "New token": asks for the client's name, then shows the token once with its set-up line.
/// The token is held by the model until the sheet goes away; it is never written anywhere else,
/// and it reaches the pasteboard only when "Copy" is pressed.
struct NewTokenSheet: View {
    let mcp: MCPModel

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var setup = MCPModel.SetupClient.claudeCode
    @State private var copied = false
    /// True while the request runs: no second create, and no cancel that leaves a client behind.
    @State private var creating = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.section) {
            if let token = mcp.newToken {
                shown(token)
            } else {
                form
            }
        }
        .padding(Theme.Space.page)
        .frame(width: 560)
        .background(Theme.Color.sidebar)
        // An earlier token is never shown again, however the sheet came back.
        .onAppear { mcp.dismissNewToken() }
        .onDisappear { mcp.dismissNewToken() }
        .interactiveDismissDisabled(creating)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("New token")
        .accessibilityIdentifier("sheet.newToken")
    }

    @ViewBuilder
    private var form: some View {
        Text("New token")
            .font(Theme.Font.cardTitleLarge)
            .foregroundStyle(Theme.Color.textPrimary)
            .accessibilityAddTraits(.isHeader)
        Text("Name the assistant or app that will use it. The name shows in the client list and in the activity.")
            .font(Theme.Font.body)
            .lineSpacing(Theme.Font.bodyLineSpacing)
            .foregroundStyle(Theme.Color.textMuted)
            .fixedSize(horizontal: false, vertical: true)
        TextField("Client name", text: $name)
            .textFieldStyle(.roundedBorder)
            .onSubmit(create)
            .accessibilityLabel("Client name")
            .accessibilityIdentifier("mcp.newToken.name")
        if let error = mcp.clientError {
            InlineProblem(message: error, identifier: "mcp.newToken.error")
        }
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            Button("Cancel") { dismiss() }
                .buttonStyle(.duostore(.secondary, size: .regular))
                .keyboardShortcut(.cancelAction)
                .disabled(creating)
                .accessibilityIdentifier("mcp.newToken.cancel")
            Button("Create token", action: create)
                .buttonStyle(.duostore(.primary, size: .regular))
                .keyboardShortcut(.defaultAction)
                .disabled(creating || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("mcp.newToken.create")
        }
    }

    private func shown(_ token: String) -> some View {
        let line = mcp.setupLine(for: setup).replacingOccurrences(of: "<token>", with: token)
        return Group {
            Text("Copy your token now")
                .font(Theme.Font.cardTitleLarge)
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(
                "It is shown once. Duostore keeps only a fingerprint of it, so a lost token cannot be shown again: "
                    + "create another."
            )
            .font(Theme.Font.body)
            .lineSpacing(Theme.Font.bodyLineSpacing)
            .foregroundStyle(Theme.Color.textMuted)
            .fixedSize(horizontal: false, vertical: true)
            secret(token, label: "Access token. Hidden from assistive technology; use Copy.", id: "mcp.newToken.value")
            // Two plain buttons rather than a segmented control, whose segments the audit reports as undescribed.
            HStack(spacing: 8) {
                ForEach(MCPModel.SetupClient.allCases, id: \.self) { client in
                    Button(client.title) { setup = client }
                        .buttonStyle(.duostore(setup == client ? .primary : .secondary, size: .regular))
                        .accessibilityLabel("Set-up line for \(client.title)")
                        .accessibilityAddTraits(setup == client ? .isSelected : [])
                        .accessibilityIdentifier("mcp.newToken.client.\(client.title)")
                }
                Spacer(minLength: 0)
            }
            secret(line, label: "Set-up line with the token. Hidden from assistive technology; use Copy.",
                   id: "mcp.newToken.line")
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button(copied ? "Copied" : "Copy") { copy(line) }
                    .buttonStyle(.duostore(.secondary, size: .regular))
                    .accessibilityLabel(copied ? "Set-up line copied" : "Copy the set-up line with the token")
                    .accessibilityIdentifier("mcp.newToken.copy")
                Button("Done") { dismiss() }
                    .buttonStyle(.duostore(.primary, size: .regular))
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("mcp.newToken.done")
            }
        }
    }

    /// Visible text that never appears in the accessibility tree's values.
    private func secret(_ text: String, label: String, id: String) -> some View {
        Text(text)
            .font(Theme.Font.mono)
            .foregroundStyle(Theme.Color.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Color.border, lineWidth: 1))
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(label)
            .accessibilityIdentifier(id)
    }

    private func create() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !creating else { return }
        creating = true
        Task {
            await mcp.createClient(named: trimmed)
            creating = false
        }
    }

    private func copy(_ line: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(line, forType: .string)
        // Tells clipboard managers to skip it.
        pasteboard.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        copied = true
        AccessibilityNotification.Announcement("Set-up line copied").post()
    }
}
