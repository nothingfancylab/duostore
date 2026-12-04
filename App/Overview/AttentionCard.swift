import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// "Needs your attention": one row per item with its status, title, detail and action.
struct AttentionCard: View {
    let overview: OverviewModel

    var body: some View {
        Card(padded: false) {
            CardHeader(title: "Needs your attention", overrideText: nil) {
                if case let .loaded(items) = overview.attention {
                    Text(counted(items.count, "item", "items"))
                        .font(Theme.Font.sub)
                        .monospacedDigit()
                        .foregroundStyle(Theme.Color.textMuted)
                        .fixedSize()
                }
                DataSourceButton(OverviewProvenance.attention)
            }
            content
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Needs your attention")
    }

    @ViewBuilder private var content: some View {
        switch overview.attention {
        case .loading:
            ForEach(0 ..< 3, id: \.self) { _ in
                SkeletonBar(height: 12)
                    .padding(.horizontal, Theme.Space.rowHorizontal)
                    .padding(.vertical, 20)
                    .rowDivider()
            }
        case let .failed(message):
            CardFailure(message: message, card: "Needs your attention") { Task { await overview.load() } }
        case let .loaded(items) where items.isEmpty:
            CardNote(text: "Nothing needs your attention.")
        case let .loaded(items):
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                row(item, index: index)
            }
        }
    }

    private func row(_ item: AttentionItem, index: Int) -> some View {
        HStack(spacing: 12) {
            StatusDot(level: item.level, label: Self.levelName(item.level))
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title)
                    .font(Theme.Font.bodyEmphasis)
                    .foregroundStyle(Theme.Color.textPrimary)
                Text(item.detail)
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(item.action) { overview.open(item) }
                .buttonStyle(.duostore(.secondary))
                .fixedSize()
                .accessibilityLabel("\(item.action): \(item.title)")
                .accessibilityIdentifier("overview.attention.\(index)")
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .padding(.vertical, Theme.Space.rowVertical)
        .rowDivider()
    }

    static func levelName(_ level: StatusLevel) -> String {
        switch level {
        case .problem: "Critical"
        case .warning: "Warning"
        case .ok: "OK"
        case .inactive: "Info"
        }
    }
}
