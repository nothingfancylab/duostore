import DuostoreCore
import SwiftUI

/// "First sync in progress": the overall percentage and one progress row per source.
struct FirstSyncCard: View {
    let progress: FirstSyncProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    title
                    subtitle
                    Spacer(minLength: 8)
                    percent
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        title
                        Spacer(minLength: 8)
                        percent
                    }
                    subtitle
                }
            }
            // Four across when each row gets 240 pt, else two: three columns truncated the notes at 1100 pt.
            ColumnGrid(wide: 4, narrow: 2, minimumWidth: 240, spacing: 12) {
                ForEach(progress.rows, id: \.source) { row in
                    SyncRow(row: row)
                }
            }
        }
        .padding(Theme.Space.cardInsets)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Color.border, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("First sync, \(progress.percent)% done")
    }

    private var title: some View {
        Text("First sync in progress")
            .font(Theme.Font.cardTitle)
            .foregroundStyle(Theme.Color.textPrimary)
            .fixedSize()
            .accessibilityAddTraits(.isHeader)
    }

    private var subtitle: some View {
        Text("You can use the app while it runs. Cards fill in one by one.")
            .font(Theme.Font.sub)
            .foregroundStyle(Theme.Color.textMuted)
    }

    private var percent: some View {
        Text("\(progress.percent)%")
            .font(Theme.Font.subEmphasis)
            .monospacedDigit()
            .foregroundStyle(Theme.Color.textPrimary)
            .fixedSize()
            .accessibilityIdentifier("overview.firstSync.percent")
    }
}

private struct SyncRow: View {
    let row: FirstSyncRow

    private var isDone: Bool {
        row.fraction >= 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(row.source.displayName)
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(row.note)
                    .foregroundStyle(isDone ? Theme.Color.green : Theme.Color.textMuted)
                    .lineLimit(1)
            }
            .font(Theme.Font.sub)
            .monospacedDigit()
            GeometryReader { proxy in
                Capsule()
                    .fill(Theme.Color.hover)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(isDone ? Theme.Color.green : Theme.Color.accent)
                            .frame(width: proxy.size.width * min(max(row.fraction, 0), 1))
                    }
                    .clipShape(Capsule())
            }
            .frame(height: Theme.Size.progressBar)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel("\(row.source.displayName): \(row.note)")
    }
}
