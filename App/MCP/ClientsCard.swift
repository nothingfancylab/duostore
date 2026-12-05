import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// "Connected clients": each client and when it was last used, "+ New token" and "Revoke".
/// In the interface preview (no server) both buttons are off.
struct ClientsCard: View {
    let mcp: MCPModel

    static let laterNote = "Tokens arrive with the server in a later version."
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
                    .help(laterNote)
                    .accessibilityHint(laterNote)
                    .accessibilityIdentifier("mcp.newToken")
            }
            if mcp.clients.isEmpty {
                CardNote(text: "No clients yet. A client shows here after it connects with a token.")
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
            Button("Revoke token", role: .destructive) {
                Task { await mcp.revoke(client) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { client in
            Text("\(client.name) stops working right away. This cannot be undone.")
        }
    }

    private var available: Bool {
        mcp.app.isMCPServerAvailable
    }

    /// The preview's reason the buttons are off; empty once the server runs.
    private var laterNote: String {
        mcp.app.isMCPPreview ? Self.laterNote : ""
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
                Text(mcp.lastUsedText(client.lastUsed))
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button("Revoke") { revoking = client }
                .buttonStyle(.duostore(.destructive))
                .disabled(!available)
                .help(laterNote)
                .accessibilityLabel("Revoke \(client.name)")
                .accessibilityHint(laterNote)
                .accessibilityIdentifier("mcp.client.revoke")
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .padding(.vertical, Theme.Space.rowVerticalLoose)
        .rowDivider()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(client.name)
    }
}
