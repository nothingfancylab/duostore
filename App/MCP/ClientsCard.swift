import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// "Connected clients": each client and when it was last used. Tokens, and so "+ New token" and
/// "Revoke", arrive with the server.
struct ClientsCard: View {
    let mcp: MCPModel

    static let laterNote = "Tokens arrive with the server in a later version."
    /// Clients shown before "Show all".
    static let limit = 5

    @State private var showsAll = false

    var body: some View {
        Card(padded: false) {
            CardHeader(title: "Connected clients", overrideText: nil) {
                Button("+ New token") {}
                    .buttonStyle(.duostore(.primary))
                    .disabled(true)
                    .help(Self.laterNote)
                    .accessibilityHint(Self.laterNote)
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
            Button("Revoke") {}
                .buttonStyle(.duostore(.destructive))
                .disabled(true)
                .help(Self.laterNote)
                .accessibilityLabel("Revoke \(client.name)")
                .accessibilityHint(Self.laterNote)
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .padding(.vertical, Theme.Space.rowVerticalLoose)
        .rowDivider()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(client.name)
    }
}
