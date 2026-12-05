import AppKit
import DuostoreFeatures
import SwiftUI

/// "Add by address": the command that adds the server to Claude Code with its address only. The client
/// then signs in by itself and the app asks the person to allow it.
struct AddByAddressCard: View {
    let mcp: MCPModel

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
                .help(laterNote)
                .accessibilityLabel(copied ? "Command copied" : "Copy the command for Claude Code")
                .accessibilityHint(laterNote)
                .accessibilityIdentifier("mcp.addByAddress.copy")
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(mcp.addByAddressLine)
                    .font(Theme.Font.mono)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("mcp.addByAddress.command")
                line("Your client opens the browser, and Duostore asks you to allow it. The server must be on.")
                line("A client that cannot sign in can still use a token.")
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

    private func line(_ text: String) -> some View {
        Text(text)
            .font(Theme.Font.body)
            .foregroundStyle(Theme.Color.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The preview's reason the button is off; empty once the server runs.
    private var laterNote: String {
        mcp.app.isMCPPreview ? MCPModel.serverLaterNote : ""
    }

    private func copy() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(mcp.addByAddressLine, forType: .string)
        copied = true
        AccessibilityNotification.Announcement("Command copied").post()
        copyReset?.cancel()
        copyReset = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }
}
