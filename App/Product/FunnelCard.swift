import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// "Conversion funnel": four vertical bars, scaled to the first step, each with its value and
/// "x% of previous".
struct FunnelCard: View {
    let product: ProductModel

    var body: some View {
        ProductCard(product: product, card: .funnel, title: "Conversion funnel", skeletonRows: 4) { snapshot in
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    let first = Self.firstValue(snapshot.funnel)
                    ForEach(Array(snapshot.funnel.enumerated()), id: \.offset) { index, step in
                        FunnelStepView(
                            step: step,
                            isFirst: index == 0,
                            fill: Self.fill(index: index, count: snapshot.funnel.count),
                            fraction: Self.fraction(step, first: first)
                        )
                    }
                }
                if let note = ProductModel.funnelNote(snapshot) {
                    Text(note)
                        .font(Theme.Font.sub)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("product.funnel.note")
                }
                // Page views wait on Apple's analytics reports; the Traffic card below has the button.
                if let state = ProductModel.analyticsNotice(snapshot) {
                    AnalyticsNotice(app: product.app, state: state, identifier: "product.funnel.analytics",
                                    showsButton: false)
                }
            }
            .padding(.horizontal, Theme.Space.cardHorizontal)
            .padding(.top, 8)
            .padding(.bottom, Theme.Space.cardVertical)
        }
        .accessibilityIdentifier("product.funnel")
    }

    /// The first step's value, the scale for every bar.
    private static func firstValue(_ steps: [FunnelStep]) -> Double {
        guard case let .value(value)? = steps.first?.value else { return 0 }
        return value
    }

    /// Bar heights are not linear (square root, as in the mock-up); the numbers above them carry the truth.
    private static func fraction(_ step: FunnelStep, first: Double) -> Double {
        guard case let .value(value) = step.value else { return 0 }
        return ProductModel.barFraction(value, first: first)
    }

    /// As in the mock-up: the first bar grey, the middle ones dark lime, the last (paid) lime.
    private static func fill(index: Int, count: Int) -> Color {
        if index == 0 {
            return Theme.Color.disabled
        }
        return index == count - 1 ? Theme.Color.accent : Theme.Color.accentBorder
    }
}

private struct FunnelStepView: View {
    let step: FunnelStep
    let isFirst: Bool
    let fill: Color
    let fraction: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // The element that reads the step is the title and value only: one spanning the bar too is
            // measured by the contrast audit against the bar's fill.
            VStack(alignment: .leading, spacing: 8) {
                Text(step.title)
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
                    .lineLimit(1)
                    .truncationMode(.tail)
                value
                    .frame(height: 28, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(ProductModel.funnelLabel(step, isFirst: isFirst))
            RoundedRectangle(cornerRadius: Theme.Radius.small)
                .fill(Theme.Color.sidebar)
                .frame(height: 96)
                .overlay(alignment: .bottom) {
                    GeometryReader { proxy in
                        Rectangle()
                            .fill(fill)
                            .frame(height: proxy.size.height * fraction)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.small))
                .accessibilityHidden(true)
            // Read with the step above ("9.3% of previous" is in its label).
            Text(ProductModel.ofPreviousText(step, isFirst: isFirst) ?? " ")
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
                .monospacedDigit()
                .lineLimit(1)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var value: some View {
        switch step.value {
        case let .value(number):
            Text(ProductModel.wholeNumber(number))
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Theme.Color.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        case .notConnected:
            Text("Not connected")
                .font(Theme.Font.cardTitle)
                .foregroundStyle(Theme.Color.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        case let .notAvailable(source):
            Text("Not available")
                .font(Theme.Font.cardTitle)
                .foregroundStyle(Theme.Color.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .help("Not available from \(source.displayName)")
        case .waiting:
            SkeletonBar(width: 80, height: 18)
        }
    }
}
