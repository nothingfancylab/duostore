import AppKit
import DuostoreFeatures
import SwiftUI

/// The server's state, its address and where it can be reached from, "Copy address" and "Turn on/off".
struct ServerCard: View {
    let mcp: MCPModel

    @State private var copied = false
    @State private var copyReset: Task<Void, Never>?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 16) {
                stateMark
                details
                Spacer(minLength: 8)
                buttons
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 16) {
                    stateMark
                    details
                }
                buttons
            }
        }
        .padding(Theme.Space.cardInsets)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Color.border, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Server")
        .onDisappear { copyReset?.cancel() }
        // Every failure is announced, also when the same message is already showing.
        .onChange(of: mcp.serverFailureCount) {
            if let error = mcp.serverError {
                AccessibilityNotification.Announcement(error).post()
            }
        }
    }

    /// A filled lime dot when on, a grey ring when off; the text next to it says which.
    private var stateMark: some View {
        Group {
            if mcp.isServerOn {
                Circle().fill(Theme.Color.accent)
            } else {
                Circle().strokeBorder(Theme.Color.textMuted, lineWidth: 2)
            }
        }
        .frame(width: 10, height: 10)
        .accessibilityHidden(true)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(mcp.serverStateText)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityIdentifier("mcp.server.state")
            Text(mcp.address)
                .font(Theme.Font.mono)
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
                // Selectable, and read as its own text: an explicit accessibility label on a
                // selectable Text makes SwiftUI recurse while resolving the label and crash.
                .textSelection(.enabled)
                .accessibilityIdentifier("mcp.server.address")
            Text(mcp.reachabilityText)
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            if mcp.app.isMCPPreview {
                // The disabled buttons' hint, also as visible text (a tooltip is easy to miss).
                Text(MCPModel.serverPreviewNote)
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("mcp.server.previewNote")
            }
            if let error = mcp.serverError {
                HStack(spacing: 6) {
                    StatusDot(level: .problem, label: "Problem")
                    Text(error)
                        .font(Theme.Font.sub)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
                .padding(.top, 4)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("mcp.serverError")
            }
        }
        .frame(minWidth: 280, alignment: .leading)
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button(action: copy) {
                // The longer label keeps the width, so the button does not jump to "Copied".
                ZStack {
                    Text("Copy address").hidden()
                    Text(copied ? "Copied" : "Copy address")
                }
            }
            .buttonStyle(.duostore(.secondary, size: .regular))
            // Nothing listens at the address in the preview, so there is nothing to copy yet.
            .disabled(!mcp.app.isMCPServerAvailable)
            .help(previewNote)
            .accessibilityLabel(copied ? "Address copied" : "Copy address")
            .accessibilityHint(previewNote)
            .accessibilityIdentifier("mcp.server.copy")
            Button(mcp.isServerOn ? "Turn off" : "Turn on") {
                Task { await mcp.toggleServer() }
            }
            .disabled(!mcp.canToggleServer)
            .buttonStyle(.duostore(.outline, size: .regular))
            .help(previewNote)
            .accessibilityLabel(mcp.isServerOn ? "Turn off the MCP server" : "Turn on the MCP server")
            .accessibilityHint(previewNote)
            .accessibilityIdentifier("mcp.server.toggle")
        }
        .fixedSize()
    }

    /// The preview's reason the buttons are off; empty once the server runs.
    private var previewNote: String {
        mcp.app.isMCPPreview ? MCPModel.serverPreviewNote : ""
    }

    private func copy() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(mcp.address, forType: .string)
        copied = true
        AccessibilityNotification.Announcement("Address copied").post()
        copyReset?.cancel()
        copyReset = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }
}
