import SwiftUI

/// Lays one setting's buttons out as a group that fills the width. Every label stays on one line: one row when
/// they all fit, otherwise even columns in balanced rows. Same rule as `web/src/buttonGroup.ts`.
struct ButtonGroupLayout: Layout {
    var spacing: CGFloat = 6

    static func columns(_ widths: [CGFloat], available: CGFloat, spacing: CGFloat) -> Int {
        let count = widths.count
        guard count > 1, let widest = widths.max() else { return 1 }
        let total = widths.reduce(0, +) + spacing * CGFloat(count - 1)
        if total <= available { return count }
        let fit = max(1, Int((available + spacing) / (widest + spacing)))
        let rows = (count + fit - 1) / fit
        return (count + rows - 1) / rows
    }

    /// Equal shares of one row, except that a label wider than its share keeps the width it needs.
    static func rowWidths(_ widths: [CGFloat], available: CGFloat, spacing: CGFloat) -> [CGFloat] {
        var result = widths
        var open = Array(widths.indices)
        var free = available - spacing * CGFloat(widths.count - 1)
        while !open.isEmpty {
            let share = free / CGFloat(open.count)
            let wide = open.filter { widths[$0] > share }
            if wide.isEmpty {
                for index in open { result[index] = share }
                break
            }
            for index in wide { free -= widths[index] }
            open.removeAll { wide.contains($0) }
        }
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let natural = naturalWidths(subviews)
        let ideal = natural.reduce(0, +) + spacing * CGFloat(max(subviews.count - 1, 0))
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? ideal
        return CGSize(width: width, height: cells(subviews, natural: natural, width: width).last?.maxY ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, cell) in cells(subviews, natural: naturalWidths(subviews), width: bounds.width).enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + cell.minX, y: bounds.minY + cell.minY), proposal: ProposedViewSize(cell.size))
        }
    }

    private func naturalWidths(_ subviews: Subviews) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(.unspecified).width.rounded(.up) }
    }

    private func cells(_ subviews: Subviews, natural: [CGFloat], width: CGFloat) -> [CGRect] {
        guard !subviews.isEmpty else { return [] }
        let count = Self.columns(natural, available: width, spacing: spacing)
        let even = max(0, (width - spacing * CGFloat(count - 1)) / CGFloat(count))
        let widths = count == subviews.count
            ? Self.rowWidths(natural, available: width, spacing: spacing)
            : Array(repeating: even, count: count)
        var cells: [CGRect] = []
        var y: CGFloat = 0
        for start in stride(from: 0, to: subviews.count, by: count) {
            let row = start..<min(start + count, subviews.count)
            let height = row.map { subviews[$0].sizeThatFits(ProposedViewSize(width: widths[$0 - start], height: nil)).height }.max() ?? 0
            var x: CGFloat = 0
            for index in row {
                cells.append(CGRect(x: x, y: y, width: widths[index - start], height: height))
                x += widths[index - start] + spacing
            }
            y += height + spacing
        }
        return cells
    }
}
