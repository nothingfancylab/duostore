import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// "Allow this client?": a client asked to sign in over MCP. Only this sheet can allow it. Neither button
/// is the default; Escape, closing the window or the sheet going away any other way means "Don't Allow".
struct SignInSheet: View {
    let request: MCPSignInRequest
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.section) {
            Text("Allow this client?")
                .font(Theme.Font.cardTitleLarge)
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 2) {
                Text("It calls itself")
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textSecondary)
                Text(request.clientName)
                    .font(Theme.Font.bodyEmphasis)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .accessibilityIdentifier("mcp.signIn.name")
                Text("It returns to \(request.redirectHost) on this Mac.")
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            .accessibilityElement(children: .combine)
            paragraph(
                "Any program on this Mac can start a request like this. Allow it only if you just added "
                    + "Duostore to a client yourself."
            )
            paragraph(
                "It can read your numbers and reviews. Tools that send only work while their switch is on, on "
                    + "the MCP screen. Remove it under Connected clients at any time."
            )
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button("Don't Allow") { decide(false) }
                    .buttonStyle(.duostore(.secondary, size: .regular))
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("mcp.signIn.deny")
                Button("Allow") { decide(true) }
                    .buttonStyle(.duostore(.secondary, size: .regular))
                    .accessibilityLabel("Allow \(request.clientName)")
                    .accessibilityIdentifier("mcp.signIn.allow")
            }
        }
        .padding(Theme.Space.page)
        .frame(width: 520)
        .background(Theme.Color.sidebar)
        .interactiveDismissDisabled()
        .onDisappear { decide(false) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Allow this client?")
        .accessibilityIdentifier("sheet.signIn")
    }

    private func paragraph(_ text: String) -> some View {
        Text(text)
            .font(Theme.Font.body)
            .lineSpacing(Theme.Font.bodyLineSpacing)
            .foregroundStyle(Theme.Color.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Ignored once the request was answered or has ended.
    private func decide(_ allow: Bool) {
        let id = request.id
        Task { await model.decideSignIn(id, allow: allow) }
    }
}
