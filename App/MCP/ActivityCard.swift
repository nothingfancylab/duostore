import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// "Recent activity": the latest calls, 20 at a time, each with its time, tool, client and result.
/// Calls that wrote to a store show their tool in amber and say so.
struct ActivityCard: View {
    let mcp: MCPModel

    var body: some View {
        Card(padded: false) {
            SectionLabel("Recent activity")
                .padding(.horizontal, Theme.Space.cardHorizontal)
                .padding(.top, Theme.Space.cardVertical)
                .padding(.bottom, 8)
            if mcp.activity.isEmpty {
                CardNote(text: "No activity yet.")
            } else {
                ForEach(mcp.visibleActivity) { entry in
                    row(entry)
                }
                if mcp.hasMoreActivity {
                    showMore
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Recent activity")
        .accessibilityIdentifier("mcp.activity")
    }

    private func row(_ entry: MCPActivity) -> some View {
        let time = mcp.activityTime(entry.date)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(time)
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
                .monospacedDigit()
                .frame(width: 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(entry.tool)
                        .font(Theme.Font.mono)
                        .foregroundStyle(entry.wrote ? Theme.Color.amber : Theme.Color.textSecondary)
                    // Said in text too, not only by the amber colour.
                    if entry.wrote {
                        Text("Sent to the store")
                            .font(Theme.Font.sub)
                            .foregroundStyle(Theme.Color.amberPillText)
                    }
                }
                Text(Self.result(entry))
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .padding(.vertical, Theme.Space.rowVertical)
        .rowDivider()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(time), \(entry.tool)\(entry.wrote ? ", sent to the store" : ""): \(Self.result(entry))"
        )
    }

    /// "Desktop agent · Needs reply, all apps · 12 results"; the summary alone when the client is unknown.
    private static func result(_ entry: MCPActivity) -> String {
        guard let client = entry.client, !client.isEmpty else { return entry.summary }
        return "\(client) · \(entry.summary)"
    }

    private var showMore: some View {
        HStack(spacing: 12) {
            Text(
                "Showing \(Format.count(Double(mcp.visibleActivity.count))) of \(Format.count(Double(mcp.activity.count)))"
            )
            .font(Theme.Font.sub)
            .foregroundStyle(Theme.Color.textMuted)
            .monospacedDigit()
            Spacer(minLength: 8)
            Button("Show \(mcp.nextActivityPage) more") {
                mcp.showMoreActivity()
            }
            .buttonStyle(.duostore(.secondary))
            .accessibilityIdentifier("mcp.activity.showMore")
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .padding(.vertical, Theme.Space.rowVertical)
        .rowDivider()
    }
}
