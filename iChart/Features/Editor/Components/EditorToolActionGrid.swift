import SwiftUI

private struct EditorUniformToolCellKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var editorUniformToolCell: Bool {
        get { self[EditorUniformToolCellKey.self] }
        set { self[EditorUniformToolCellKey.self] = newValue }
    }
}

/// Toolbar commands keep the same compact face instead of sharing spare row
/// width. Measure real wrapped labels before choosing a common cell height.
struct EditorToolActionGrid<Content: View>: View {
    var preferredWidth: CGFloat = 110
    var minimumHeight: CGFloat = 62
    var spacing: CGFloat = 8
    @ViewBuilder let content: () -> Content

    var body: some View {
        EditorToolActionGridLayout(preferredWidth: preferredWidth,
            minimumHeight: minimumHeight, spacing: spacing) {
            content()
        }
        .environment(\.editorUniformToolCell, true)
    }
}

private struct EditorToolActionGridLayout: Layout {
    let preferredWidth: CGFloat
    let minimumHeight: CGFloat
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews,
        cache: inout ()) -> CGSize {
        metrics(width: proposal.width, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
        subviews: Subviews, cache: inout ()) {
        let grid = metrics(width: bounds.width, subviews: subviews)
        for index in subviews.indices {
            let row = index / grid.columns
            let column = index % grid.columns
            let count = min(grid.columns, subviews.count - row * grid.columns)
            let rowWidth = CGFloat(count) * grid.cell.width + CGFloat(max(0, count - 1)) * spacing
            let origin = CGPoint(x: bounds.midX - rowWidth / 2 + CGFloat(column) * (grid.cell.width + spacing),
                y: bounds.minY + CGFloat(row) * (grid.cell.height + spacing))
            subviews[index].place(at: origin, anchor: .topLeading, proposal: ProposedViewSize(grid.cell))
        }
    }

    private func metrics(width proposedWidth: CGFloat?, subviews: Subviews)
        -> (size: CGSize, cell: CGSize, columns: Int) {
        guard !subviews.isEmpty else { return (.zero, .zero, 1) }
        let idealWidth = max(EditorCommandLayoutPolicy.minimumTapTarget, preferredWidth)
        let available = proposedWidth.flatMap { $0.isFinite ? max(1, $0) : nil }
            ?? (CGFloat(subviews.count) * idealWidth + CGFloat(subviews.count - 1) * spacing)
        let cellWidth = min(idealWidth, available)
        let columns = min(subviews.count, max(1, Int((available + spacing) / (cellWidth + spacing))))
        let height = subviews.map {
            $0.sizeThatFits(ProposedViewSize(width: cellWidth, height: nil)).height
        }.reduce(max(EditorCommandLayoutPolicy.minimumTapTarget, minimumHeight), max)
        let cell = CGSize(width: cellWidth, height: height)
        let rows = (subviews.count + columns - 1) / columns
        return (CGSize(width: CGFloat(columns) * cellWidth + CGFloat(columns - 1) * spacing,
            height: CGFloat(rows) * height + CGFloat(rows - 1) * spacing), cell, columns)
    }
}
