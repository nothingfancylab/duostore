import SwiftUI

/// Equal-width columns: `wide` columns when each gets at least `minimumWidth`, otherwise `narrow`.
/// The KPI row uses 4 and 2, so it is four across on a wide window and 2 × 2 at 1100 pt.
struct ColumnGrid: Layout {
    var wide = 4
    var narrow = 2
    var minimumWidth: CGFloat = 230
    var spacing: CGFloat = Theme.Space.cardGap

    private func columns(for width: CGFloat) -> Int {
        let needed = CGFloat(wide) * minimumWidth + CGFloat(wide - 1) * spacing
        return width >= needed ? wide : narrow
    }

    private func cellWidth(_ width: CGFloat, columns: Int) -> CGFloat {
        max(0, (width - CGFloat(columns - 1) * spacing) / CGFloat(columns))
    }

    private func rowHeights(_ subviews: Subviews, width: CGFloat, columns: Int) -> [CGFloat] {
        let cell = cellWidth(width, columns: columns)
        return stride(from: 0, to: subviews.count, by: columns).map { start in
            subviews[start ..< min(start + columns, subviews.count)]
                .map { $0.sizeThatFits(ProposedViewSize(width: cell, height: nil)).height }
                .max() ?? 0
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.width ?? CGFloat(wide) * minimumWidth + CGFloat(wide - 1) * spacing
        let heights = rowHeights(subviews, width: width, columns: columns(for: width))
        let total = heights.reduce(0, +) + CGFloat(max(heights.count - 1, 0)) * spacing
        return CGSize(width: width, height: total)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let columns = columns(for: bounds.width)
        let cell = cellWidth(bounds.width, columns: columns)
        let heights = rowHeights(subviews, width: bounds.width, columns: columns)
        var cursorY = bounds.minY
        for (row, height) in heights.enumerated() {
            for column in 0 ..< columns {
                let index = row * columns + column
                guard index < subviews.count else { break }
                let cellX = bounds.minX + CGFloat(column) * (cell + spacing)
                subviews[index].place(
                    at: CGPoint(x: cellX, y: cursorY),
                    proposal: ProposedViewSize(width: cell, height: height)
                )
            }
            cursorY += height + spacing
        }
    }
}

/// Cards side by side when each gets its minimum width (extra width shared by `weights`, as CSS
/// `flex-grow`), otherwise stacked at full width. Aligned to the top.
struct FlexRow: Layout {
    let minimumWidths: [CGFloat]
    let weights: [CGFloat]
    var spacing: CGFloat = Theme.Space.cardGap

    private var needed: CGFloat {
        minimumWidths.reduce(0, +) + CGFloat(max(minimumWidths.count - 1, 0)) * spacing
    }

    private func widths(for width: CGFloat, count: Int) -> [CGFloat]? {
        guard count == minimumWidths.count, width >= needed else { return nil }
        let extra = width - needed
        let total = weights.reduce(0, +)
        return zip(minimumWidths, weights).map { $0 + (total > 0 ? extra * $1 / total : 0) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.width ?? needed
        if let widths = widths(for: width, count: subviews.count) {
            let height = zip(subviews, widths)
                .map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }
                .max() ?? 0
            return CGSize(width: width, height: height)
        }
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        let total = heights.reduce(0, +) + CGFloat(max(heights.count - 1, 0)) * spacing
        return CGSize(width: width, height: total)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        if let widths = widths(for: bounds.width, count: subviews.count) {
            var cursorX = bounds.minX
            for (subview, width) in zip(subviews, widths) {
                subview.place(
                    at: CGPoint(x: cursorX, y: bounds.minY),
                    proposal: ProposedViewSize(width: width, height: nil)
                )
                cursorX += width + spacing
            }
            return
        }
        var cursorY = bounds.minY
        for subview in subviews {
            let proposal = ProposedViewSize(width: bounds.width, height: nil)
            subview.place(at: CGPoint(x: bounds.minX, y: cursorY), proposal: proposal)
            cursorY += subview.sizeThatFits(proposal).height + spacing
        }
    }
}

/// Table columns as in the mock-up's CSS grid: flexible columns share the width by fraction
/// (with an optional minimum), fixed columns keep their width. Cells are centred vertically.
struct TableColumns: Layout {
    enum Column {
        case flex(CGFloat, minimum: CGFloat = 0)
        case fixed(CGFloat)
    }

    let columns: [Column]
    var spacing: CGFloat = 12

    private var minimumWidth: CGFloat {
        columns.reduce(0) { total, column in
            switch column {
            case let .flex(_, minimum): total + minimum
            case let .fixed(width): total + width
            }
        } + CGFloat(max(columns.count - 1, 0)) * spacing
    }

    private var fixedTotal: CGFloat {
        columns.reduce(0) { total, column in
            if case let .fixed(width) = column {
                return total + width
            }
            return total
        }
    }

    private func widths(for width: CGFloat) -> [CGFloat] {
        var free = max(0, width - fixedTotal - CGFloat(max(columns.count - 1, 0)) * spacing)
        var widths: [CGFloat?] = columns.map { column in
            if case let .fixed(width) = column {
                return width
            }
            return nil
        }
        // A column whose share is below its minimum takes the minimum; the rest share what is left.
        while let index = belowMinimum(widths, free: free), case let .flex(_, minimum) = columns[index] {
            widths[index] = minimum
            free -= minimum
        }
        let fractions = openFractions(widths)
        return widths.enumerated().map { index, width in
            if let width {
                return width
            }
            guard case let .flex(fraction, _) = columns[index], fractions > 0 else { return 0 }
            return max(0, free * fraction / fractions)
        }
    }

    /// The sum of the fractions of columns that have no width yet.
    private func openFractions(_ widths: [CGFloat?]) -> CGFloat {
        zip(columns, widths).reduce(0) { total, pair in
            guard pair.1 == nil, case let .flex(fraction, _) = pair.0 else { return total }
            return total + fraction
        }
    }

    /// The first open column whose proportional share would be below its minimum.
    private func belowMinimum(_ widths: [CGFloat?], free: CGFloat) -> Int? {
        let fractions = openFractions(widths)
        guard fractions > 0 else { return nil }
        return columns.indices.first { index in
            guard widths[index] == nil, case let .flex(fraction, minimum) = columns[index] else { return false }
            return free * fraction / fractions < minimum
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = max(proposal.width ?? minimumWidth, 0)
        let widths = widths(for: width)
        let height = zip(subviews, widths)
            .map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }
            .max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        var cursorX = bounds.minX
        for (subview, width) in zip(subviews, widths(for: bounds.width)) {
            subview.place(
                at: CGPoint(x: cursorX, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(width: width, height: nil)
            )
            cursorX += width + spacing
        }
    }
}
