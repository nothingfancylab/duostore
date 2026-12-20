import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// One headline figure in the menu bar panel: the title, the value, the change against the previous
/// period and a sparkline, both coloured by the change's direction as in `KPITile`. A figure whose
/// value is not a number ("Not connected", "Waiting", the placeholder) shows only that muted text.
///
/// The panel wraps the tile in a button and gives the button the label, `accessibilityValue(_:)`
/// and the note as help.
struct MenuBarTile: View {
    private let figure: MenuBarFigure

    init(_ figure: MenuBarFigure) {
        self.figure = figure
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionLabel(figure.title)
                .lineLimit(1)
            Text(figure.value)
                .font(Theme.Font.cardTitleLarge)
                .monospacedDigit()
                .foregroundStyle(isNumber ? Theme.Color.textPrimary : Theme.Color.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if isNumber {
                if let deltaText = figure.deltaText {
                    Text(Self.arrow(figure.trend) + deltaText)
                        .font(Theme.Font.sub)
                        .monospacedDigit()
                        .foregroundStyle(trendColor)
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

    /// The value, with the direction of the change when it went up or down, worded as `KPITile` does:
    /// "1,204, up 12.4% vs previous period".
    static func accessibilityValue(_ figure: MenuBarFigure) -> String {
        guard let deltaText = figure.deltaText else { return figure.value }
        let magnitude = deltaText.trimmingCharacters(in: CharacterSet(charactersIn: "+\u{2212}"))
        switch figure.trend {
        case .up: return "\(figure.value), up \(magnitude) vs previous period"
        case .down: return "\(figure.value), down \(magnitude) vs previous period"
        case .flat, nil: return figure.value
        }
    }

    private static func arrow(_ trend: Trend?) -> String {
        switch trend {
        case .up: "↗ "
        case .down: "↘ "
        case .flat, nil: "→ "
        }
    }

    /// The state texts ("Not connected", "Waiting", "Not available", "—") have no digit; every value does.
    private var isNumber: Bool {
        figure.value.contains(where: \.isNumber)
    }

    private var trendColor: Color {
        switch figure.trend {
        case .up: Theme.Color.green
        case .down: Theme.Color.red
        case .flat, nil: Theme.Color.textMuted
        }
    }
}
