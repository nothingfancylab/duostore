import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// "Connected clients": each client and when it was last used, "+ New token" and "Revoke". A client that
/// signed in by itself is marked "Signed in". In the interface preview (no server) both buttons are off.
struct ClientsCard: View {
    let mcp: MCPModel

    static let previewNote = "Tokens need the MCP server, which does not run in this preview."
    /// Clients shown before "Show all".
    static let limit = 5

    @State private var showsAll = false
    @State private var showsNewToken = false
    @State private var revoking: MCPClient?

    var body: some View {
        Card(padded: false) {
            CardHeader(title: "Connected clients", overrideText: nil) {
                Button("+ New token") { showsNewToken = true }
                    .buttonStyle(.duostore(.primary))
                    .disabled(!available)
                    .help(previewNote)
                    .accessibilityHint(previewNote)
                    .accessibilityIdentifier("mcp.newToken")
            }
            if mcp.clients.isEmpty {
                CardNote(text: "No clients yet. A client shows here after it connects with a token or signs in.")
            } else {
                let shown = showsAll ? mcp.clients : Array(mcp.clients.prefix(Self.limit))
                ForEach(shown) { client in
                    row(client)
                }
                if mcp.clients.count > Self.limit {
                    Button(showsAll ? "Show fewer" : "Show all \(Format.count(Double(mcp.clients.count)))") {
                        showsAll.toggle()
                    }
                    .buttonStyle(.duostore(.plain))
                    .padding(.horizontal, Theme.Space.rowHorizontal - 12)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .rowDivider()
                    .accessibilityIdentifier("mcp.clients.showAll")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Connected clients")
        .accessibilityIdentifier("mcp.clients")
        .sheet(isPresented: $showsNewToken) {
            NewTokenSheet(mcp: mcp)
        }
        // A sign-in request waits until this sheet closes.
        .onChange(of: showsNewToken) { _, shown in mcp.app.isTokenSheetPresented = shown }
        .onDisappear { mcp.app.isTokenSheetPresented = false }
        .confirmationDialog(
            "Revoke \(revoking?.name ?? "this client")?",
            isPresented: Binding(get: { revoking != nil }, set: {
                if !$0 {
                    revoking = nil
                }
            }),
            titleVisibility: .visible,
            presenting: revoking
        ) { client in
            Button(client.access == .signIn ? "Revoke sign-in" : "Revoke token", role: .destructive) {
                Task { await mcp.revoke(client) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { client in
            Text(
                client.access == .signIn
                    ? "\(client.name) is signed out right away. It can ask to sign in again."
                    : "\(client.name) stops working right away. This cannot be undone."
            )
        }
    }

    private var available: Bool {
        mcp.app.isMCPServerAvailable
    }

    /// The preview's reason the buttons are off; empty once the server runs.
    private var previewNote: String {
        mcp.app.isMCPPreview ? Self.previewNote : ""
    }

    private func row(_ client: MCPClient) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(client.name)
                    .font(Theme.Font.bodyEmphasis)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(client.name)
                Text(client.access == .signIn
                    ? "Signed in · \(mcp.lastUsedText(client.lastUsed))" : mcp.lastUsedText(client.lastUsed))
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button("Revoke") { revoking = client }
                .buttonStyle(.duostore(.destructive))
                .disabled(!available)
                .help(previewNote)
                .accessibilityLabel("Revoke \(client.name)")
                .accessibilityHint(previewNote)
                .accessibilityIdentifier("mcp.client.revoke")
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .padding(.vertical, Theme.Space.rowVerticalLoose)
        .rowDivider()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(client.name)
    }
}
