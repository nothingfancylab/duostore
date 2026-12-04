import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// MCP: the local server agents connect to, the tools they may call, clients and recent activity.
/// An interface preview on demo data: no server runs yet.
struct MCPScreen: View {
    @State private var mcp: MCPModel

    init(model: AppModel) {
        _mcp = State(initialValue: MCPModel(app: model, timeZone: LaunchOptions.current.displayTimeZone))
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Theme.Space.section) {
                PreviewBanner()
                header
                if mcp.hasLoaded {
                    if let error = mcp.loadError {
                        // A reload failed: the last loaded values stay below.
                        Card(padded: false) {
                            CardFailure(message: error, card: "MCP") {
                                Task { await mcp.load() }
                            }
                        }
                        .accessibilityIdentifier("mcp.loadError")
                    }
                    ServerCard(mcp: mcp)
                    HowReplyingWorks()
                    FlexRow(minimumWidths: [480, 360], weights: [2, 1]) {
                        ToolsCard(mcp: mcp)
                        VStack(alignment: .leading, spacing: Theme.Space.cardGap) {
                            ClientsCard(mcp: mcp)
                            ActivityCard(mcp: mcp)
                        }
                    }
                } else if let error = mcp.loadError {
                    Card(padded: false) {
                        CardFailure(message: error, card: "MCP") {
                            Task { await mcp.load() }
                        }
                    }
                }
            }
            .padding(Theme.Space.page)
            .frame(maxWidth: 1120, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.automatic)
        .background(Theme.Color.window)
        .task(id: mcp.app.dataRevision) {
            await mcp.load()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("MCP server")
        .accessibilityIdentifier("screen.mcp")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("MCP")
                .font(Theme.Font.pageTitle)
                .tracking(-0.24)
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(
                "Connect an MCP client on this Mac to your apps. When the server ships, a client can read your "
                    + "numbers and reviews and, if you allow it, reply to reviews. It is never given your store keys."
            )
            .font(Theme.Font.body)
            .lineSpacing(Theme.Font.bodyLineSpacing)
            .foregroundStyle(Theme.Color.textMuted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 600, alignment: .leading)
        }
    }
}

/// "Interface preview. The server arrives in a later version." as an amber notice.
private struct PreviewBanner: View {
    static let text = "Interface preview. The server arrives in a later version."

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13))
                .foregroundStyle(Theme.Color.amber)
                .accessibilityHidden(true)
            Text(Self.text)
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.amberPillText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Color.amber.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Color.amberBorder, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel("Notice: \(Self.text)")
        .accessibilityIdentifier("mcp.banner")
    }
}

/// The three "How replying over MCP works" steps.
private struct HowReplyingWorks: View {
    private static let steps: [(String, String)] = [
        ("1 · You ask your client", "Your MCP client calls list_reviews and sees the reviews that need a reply."),
        (
            "2 · The client asks you",
            "Most clients show the reply and ask before a call that sends. This app does not ask again."
        ),
        ("3 · The reply goes out", "This app sends it straight to the store and marks the review as replied here.")
    ]

    var body: some View {
        ColumnGrid(wide: 3, narrow: 1, minimumWidth: 220) {
            ForEach(Self.steps, id: \.0) { title, text in
                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel(title)
                    Text(text)
                        .font(Theme.Font.body)
                        .lineSpacing(Theme.Font.bodyLineSpacing)
                        .foregroundStyle(Theme.Color.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(Theme.Space.cardInsets)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Color.border, lineWidth: 1)
                )
                .accessibilityElement(children: .combine)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("How replying over MCP works")
    }
}

/// A failed change, shown above the cards.
struct InlineProblem: View {
    let message: String
    let identifier: String
    /// False when the caller announces each failure itself.
    var announces = true

    var body: some View {
        HStack(spacing: 10) {
            StatusDot(level: .problem, label: "Problem")
            Text(message)
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Theme.Space.cardHorizontal)
        .padding(.vertical, Theme.Space.rowVertical)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Color.redBorder, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
        .onAppear {
            if announces {
                AccessibilityNotification.Announcement(message).post()
            }
        }
    }
}
