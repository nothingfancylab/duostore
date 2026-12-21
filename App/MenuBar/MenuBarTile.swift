import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// One headline figure in the menu bar panel: the title, the value, the change against the previous
/// period, the one store it counts when it leaves another out, and a sparkline. The change and the
/// sparkline are coloured by the change's direction as in `KPITile`. A figure whose value is not a
/// number ("Not connected", "Waiting", the placeholder) shows only that muted text.
///
/// The panel wraps the tile in a button and gives the button the label, the figure's
/// `accessibilityValue` and the note as help.
struct MenuBarTile: View {
    private let figure: MenuBarFigure

    init(_ figure: MenuBarFigure) {
        self.figure = figure
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionLabel(figure.title)
                .lineLimit(1)
                .accessibilityRemoveTraits(.isHeader)
            Text(figure.value)
                .font(Theme.Font.cardTitleLarge)
                .monospacedDigit()
                .foregroundStyle(figure.isValue ? Theme.Color.textPrimary : Theme.Color.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if figure.isValue {
                if figure.deltaText != nil || figure.coverage != nil {
                    HStack(spacing: 6) {
                        if let deltaText = figure.deltaText {
                            Text(Format.trendArrow(figure.trend) + deltaText)
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .foregroundStyle(trendColor)
                        }
                        // Only when the figure leaves out a store the apps are on.
                        if let coverage = figure.coverage {
                            Text(coverage)
                                .foregroundStyle(Theme.Color.textMuted)
                        }
                    }
                    .font(Theme.Font.sub)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
                if !figure.spark.isEmpty {
                    Sparkline(figure.spark, tint: trendColor, height: 22)
                }
            }
        }
        // Fits the tallest content (title, value, change and chart), so every tile has one height.
        .frame(minHeight: 84, alignment: .topLeading)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var trendColor: Color {
        Theme.Color.trend(figure.trend)
    }
}
