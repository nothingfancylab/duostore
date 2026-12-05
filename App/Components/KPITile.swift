import DuostoreCore
import SwiftUI

/// A health tile: section-label title, the value at 28/700, the change against the previous
/// period, a sub line and a sparkline in the lower right.
///
/// - `.value` shows the figure, delta and sparkline.
/// - `.notConnected` shows muted "Not connected" instead of the figure.
/// - `.waiting(note)` shows a skeleton bar and the note.
///
/// The header holds an optional override pill (e.g. "Only App Store · differs from top filter"),
/// an optional store control (usually a small `Segmented`) and the `DataSourceButton`.
struct KPITile<StoreControl: View>: View {
    private let kpi: KPI
    private let overridePill: String?
    private let storeControl: StoreControl

    init(_ kpi: KPI, overridePill: String? = nil, @ViewBuilder storeControl: () -> StoreControl) {
        self.kpi = kpi
        self.overridePill = overridePill
        self.storeControl = storeControl()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            valueSection
            Text(kpi.sub)
                .font(Theme.Font.sub)
                .monospacedDigit()
                .foregroundStyle(Theme.Color.textMuted)
                // Wraps instead of truncating; the tile grows to fit.
                .fixedSize(horizontal: false, vertical: true)
                .padding(.trailing, showsTrend ? Theme.Size.sparklineWidth + 8 : 0)
        }
        .padding(Theme.Space.cardInsets)
        // Fills the height the row offers, so tiles in one row (sized to the tallest) line up.
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottomTrailing) {
            if showsTrend {
                Sparkline(kpi.spark, tint: trendColor)
                    .frame(width: Theme.Size.sparklineWidth)
                    .padding(16)
            }
        }
        .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Color.border, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(kpi.title)
    }

    /// Title and "Data source" button on the first line; the override pill and the store control,
    /// when given, on a second line so a narrow tile never pushes the title out.
    @ViewBuilder private var header: some View {
        HStack(spacing: 8) {
            SectionLabel(kpi.title)
                .frame(maxWidth: .infinity, alignment: .leading)
            DataSourceButton(kpi.provenance)
        }
        if overridePill != nil || StoreControl.self != EmptyView.self {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    storeControl
                    overrideTag
                }
                VStack(alignment: .leading, spacing: 8) {
                    storeControl
                    overrideTag
                }
            }
        }
    }

    @ViewBuilder private var valueSection: some View {
        switch kpi.value {
        case let .value(text):
            Text(text)
                .font(Theme.Font.kpiValue)
                .monospacedDigit()
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            deltaRow
        case .notConnected:
            Text("Not connected")
                .font(Theme.Font.cardTitle)
                .foregroundStyle(Theme.Color.textMuted)
                .frame(minHeight: valueLineHeight, alignment: .leading)
        case let .notAvailable(source):
            Text("Not available")
                .font(Theme.Font.cardTitle)
                .foregroundStyle(Theme.Color.textMuted)
                .frame(minHeight: valueLineHeight, alignment: .leading)
                .help("Not available from \(source.displayName)")
        case let .waiting(note):
            SkeletonBar(width: 120, height: 22)
                .frame(minHeight: valueLineHeight, alignment: .leading)
            Text(note)
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var deltaRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(deltaText)
                .fontWeight(.semibold)
                .foregroundStyle(trendColor)
            Text("vs previous period")
                .foregroundStyle(Theme.Color.textMuted)
        }
        .font(Theme.Font.body)
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(deltaAccessibilityLabel)
    }

    @ViewBuilder private var overrideTag: some View {
        if let overridePill {
            Pill(overridePill, style: .warning)
        }
    }

    /// The 28 pt value line is about 31 pt high; other states keep the tile the same height.
    private var valueLineHeight: CGFloat {
        31
    }

    private var showsTrend: Bool {
        if case .value = kpi.value {
            return true
        }
        return false
    }

    private var direction: Int {
        guard let fraction = kpi.delta?.fraction, Format.delta(kpi.delta) != "0%" else { return 0 }
        return fraction > 0 ? 1 : -1
    }

    private var deltaText: String {
        let formatted = Format.delta(kpi.delta)
        guard kpi.delta?.fraction != nil else { return formatted }
        switch direction {
        case 1: return "↗ " + formatted
        case -1: return "↘ " + formatted
        default: return "→ " + formatted
        }
    }

    private var deltaAccessibilityLabel: String {
        let formatted = Format.delta(kpi.delta)
        guard kpi.delta?.fraction != nil else { return "No change available" }
        let magnitude = formatted.trimmingCharacters(in: CharacterSet(charactersIn: "+\u{2212}"))
        switch direction {
        case 1: return "Up \(magnitude) vs previous period"
        case -1: return "Down \(magnitude) vs previous period"
        default: return "No change vs previous period"
        }
    }

    private var trendColor: Color {
        switch direction {
        case 1: Theme.Color.green
        case -1: Theme.Color.red
        default: Theme.Color.textMuted
        }
    }
}

extension KPITile where StoreControl == EmptyView {
    init(_ kpi: KPI, overridePill: String? = nil) {
        self.init(kpi, overridePill: overridePill) { EmptyView() }
    }
}
