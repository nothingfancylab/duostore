import AppKit
import DuostoreFeatures
import SwiftUI

/// "Add by address": what adds the server to the chosen client with its address only. The client then signs
/// in by itself and the app asks the person to allow it. Clients that cannot sign in this way are named, with
/// the token as their way in.
struct AddByAddressCard: View {
    let mcp: MCPModel

    @State private var client = MCPModel.SetupClient.claudeCode
    @State private var copied = false
    @State private var copyReset: Task<Void, Never>?

    var body: some View {
        Card(padded: false) {
            CardHeader(title: "Add by address", overrideText: nil) {
                Button(action: copy) {
                    // The longer label keeps the width, so the button does not jump to "Copied".
                    ZStack {
                        Text("Copy").hidden()
                        Text(copied ? "Copied" : "Copy")
                    }
                }
                .buttonStyle(.duostore(.secondary))
                .disabled(!mcp.app.isMCPServerAvailable)
                .help(previewNote)
                .accessibilityLabel(copied ? "Copied" : "Copy the set-up text for \(client.title)")
                .accessibilityHint(previewNote)
                .accessibilityIdentifier("mcp.addByAddress.copy")
            }
            VStack(alignment: .leading, spacing: 8) {
                ClientChoice(
                    clients: MCPModel.SetupClient.signingIn, selection: $client,
                    identifier: "mcp.addByAddress.client", perRow: 4
                )
                Text(line)
                    .font(Theme.Font.mono)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("mcp.addByAddress.command")
                note(client.placement)
                    .accessibilityIdentifier("mcp.addByAddress.placement")
                note("Your client opens the browser, and Duostore asks you to allow it. " + MCPModel.tokenOnlyNote)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Space.cardHorizontal)
            .padding(.bottom, Theme.Space.cardVertical)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Add by address")
        .accessibilityIdentifier("mcp.addByAddress")
        .onDisappear { copyReset?.cancel() }
    }

    private var line: String {
        mcp.addByAddressLine(for: client) ?? ""
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Theme.Font.body)
            .foregroundStyle(Theme.Color.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The preview's reason the button is off; empty once the server runs.
    private var previewNote: String {
        mcp.app.isMCPPreview ? MCPModel.serverPreviewNote : ""
    }

    private func copy() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(line, forType: .string)
        copied = true
        AccessibilityNotification.Announcement("Copied").post()
        copyReset?.cancel()
        copyReset = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }
}
