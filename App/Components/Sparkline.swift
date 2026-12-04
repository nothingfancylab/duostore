import Charts
import DuostoreCore
import SwiftUI

/// A small trend line with a soft area fill, no axes. Fixed height; empty series draw nothing and
/// a single point draws a dot. Hidden from accessibility: the view around it carries the value.
struct Sparkline: View {
    private let points: [DayValue]
    private let tint: Color
    private let height: CGFloat

    init(_ points: [DayValue], tint: Color, height: CGFloat = Theme.Size.sparklineHeight) {
        self.points = points.filter(\.value.isFinite)
        self.tint = tint
        self.height = height
    }

    var body: some View {
        chart
            .frame(height: height)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var chart: some View {
        if points.isEmpty {
            Color.clear
        } else {
            let domain = yDomain
            Chart(points, id: \.day) { point in
                if points.count == 1 {
                    PointMark(x: .value("Day", point.day), y: .value("Value", point.value))
                        .symbolSize(16)
                        .foregroundStyle(tint)
                } else {
                    AreaMark(
                        x: .value("Day", point.day),
                        yStart: .value("Base", domain.lowerBound),
                        yEnd: .value("Value", point.value)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [tint.opacity(0.28), tint.opacity(0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    LineMark(x: .value("Day", point.day), y: .value("Value", point.value))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(tint)
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
            .chartYScale(domain: domain)
            .chartPlotStyle { $0.clipped(antialiased: false) }
        }
    }

    /// Data min...max with a little headroom; a flat series is centred.
    private var yDomain: ClosedRange<Double> {
        let values = points.map(\.value)
        let low = values.min() ?? 0
        let high = values.max() ?? 0
        guard high > low else { return (low - 1) ... (high + 1) }
        let pad = (high - low) * 0.12
        return (low - pad) ... (high + pad)
    }
}
