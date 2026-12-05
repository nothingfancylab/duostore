import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// "Tools an MCP client can use": each tool's name, what it does, whether it only reads or sends to
/// the store, and a switch. Switching on a tool that sends asks first.
struct ToolsCard: View {
    let mcp: MCPModel

    /// Keyboard focus, by tool name: returned to the switch after a change settles.
    @FocusState private var focusedTool: String?
    @AccessibilityFocusState private var accessibilityFocusedTool: String?
    /// The switch the person just used. Focus goes back to it once the change has settled:
    /// when its rebuilt control appears, or when its value changes, and only with no dialog open.
    @State private var focusAfterChange: String?

    static let confirmTitle = "Let agents send replies?"
    static let confirmMessage =
        "With a store connected, a reply an agent sends is posted publicly on the store in your name and cannot be "
            + "taken back from here. On sample data nothing is sent."
    static let analyticsTool = "request_analytics_reports"
    static let analyticsConfirmTitle = "Let agents turn on analytics reports?"
    static let analyticsConfirmMessage =
        "With App Store Connect connected, an agent can create an ongoing analytics report request in your account "
            + "for each app that has none, as the Turn On Analytics Reports… button does. Nothing else is changed. "
            + "On sample data nothing is sent."

    /// The confirmation for the tool waiting to be switched on.
    private var pendingIsAnalytics: Bool {
        mcp.pendingWriteTool?.name == Self.analyticsTool
    }

    var body: some View {
        Card(padded: false) {
            SectionLabel("Tools an MCP client can use")
                .padding(.horizontal, Theme.Space.cardHorizontal)
                .padding(.top, Theme.Space.cardVertical)
                .padding(.bottom, 8)
            if let error = mcp.changeError {
                InlineProblem(message: error, identifier: "mcp.changeError", announces: false)
                    .padding(.horizontal, Theme.Space.rowHorizontal)
                    .padding(.bottom, Theme.Space.rowVertical)
            }
            ForEach(mcp.tools) { tool in
                ToolRow(
                    mcp: mcp,
                    tool: tool,
                    focus: $focusedTool,
                    accessibilityFocus: $accessibilityFocusedTool,
                    willChange: { focusAfterChange = tool.name },
                    settled: restoreFocus
                )
            }
            Text(
                "reply_to_review and request_analytics_reports are off until you turn them on here. With a store "
                    + "connected, reply_to_review posts the reply publicly on that store in your name, and "
                    + "request_analytics_reports creates analytics report requests in App Store Connect."
            )
            .font(Theme.Font.sub)
            .foregroundStyle(Theme.Color.textMuted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Space.rowHorizontal)
            .padding(.top, Theme.Space.rowVerticalLoose)
            .padding(.bottom, Theme.Space.cardVertical)
            .rowDivider()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tools an MCP client can use")
        .alert(
            pendingIsAnalytics ? Self.analyticsConfirmTitle : Self.confirmTitle,
            isPresented: Binding(
                get: { mcp.pendingWriteTool != nil },
                // The buttons decide; dismissing on its own changes nothing.
                set: { _ in }
            )
        ) {
            Button("Turn on") {
                Task.immediate { await mcp.confirmPendingWriteTool() }
            }
            Button("Cancel", role: .cancel) {
                mcp.cancelPendingWriteTool()
            }
        } message: {
            Text(pendingIsAnalytics ? Self.analyticsConfirmMessage : Self.confirmMessage)
        }
        .onChange(of: mcp.changeFailureCount) {
            if let error = mcp.changeError {
                AccessibilityNotification.Announcement(error).post()
            }
        }
    }

    /// Puts keyboard and VoiceOver focus back on the switch that was just used. Called by that
    /// switch once its change has settled; does nothing while the confirmation is open.
    private func restoreFocus(_ name: String) {
        guard mcp.pendingWriteTool == nil, focusAfterChange == name else { return }
        focusAfterChange = nil
        focusedTool = name
        accessibilityFocusedTool = name
    }
}

private struct ToolRow: View {
    let mcp: MCPModel
    let tool: MCPTool
    let focus: FocusState<String?>.Binding
    let accessibilityFocus: AccessibilityFocusState<String?>.Binding
    /// Called before the switch asks the model for a change.
    let willChange: () -> Void
    /// Called with the tool name when the change has settled (rebuilt control, or new value).
    let settled: (String) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(tool.name)
                    .font(Theme.Font.mono)
                    .foregroundStyle(Theme.Color.textPrimary)
                Text(tool.summary)
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Pill(tool.writes ? "Sends to the store" : "Read only", style: tool.writes ? .warning : .ok)
            // Not `.switch`: its AppKit switch breaks the accessibility tree (see `DuostoreSwitchStyle`).
            Toggle(tool.name, isOn: isOn)
                .toggleStyle(.duostoreSwitch)
                // Inside the identity below, so they run for each rebuilt control: it appears after a
                // declined change; a saved change updates the value.
                .onAppear { settled(tool.name) }
                .onChange(of: tool.isOn) { settled(tool.name) }
                // A change that did not happen (held for confirmation, cancelled, or not saved) gives
                // the switch a new identity, so its `onAppear` above runs and focus returns to it.
                .id(mcp.switchRevision)
                .focused(focus, equals: tool.name)
                .accessibilityFocused(accessibilityFocus, equals: tool.name)
                .accessibilityLabel(tool.name)
                .accessibilityIdentifier("mcp.tool.\(tool.name)")
            Text(tool.isOn ? "On" : "Off")
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: 24, alignment: .leading)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .padding(.vertical, Theme.Space.rowVertical)
        .frame(minHeight: Theme.Size.rowRegular)
        .rowDivider()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tool.name)
    }

    /// The model's value; a change asks the model, which may hold it for confirmation.
    private var isOn: Binding<Bool> {
        Binding(
            get: { tool.isOn },
            set: { isOn in
                willChange()
                Task.immediate { await mcp.setTool(tool.name, on: isOn) }
            }
        )
    }
}
