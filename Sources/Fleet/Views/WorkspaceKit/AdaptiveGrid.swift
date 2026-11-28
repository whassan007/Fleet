import SwiftUI

/// Responsive card grid whose column count derives from the actual available width.
/// Never clips at 1024 pt (or narrower split panes) and spreads out naturally on desktop/ultrawide.
struct AdaptiveGrid<Content: View>: View {
    var minColumnWidth: CGFloat = 240
    var maxColumns: Int? = nil
    var spacing: CGFloat = FleetTheme.Spacing.m
    @ViewBuilder var content: () -> Content

    @State private var availableWidth: CGFloat = 800

    private var columnCount: Int {
        let safeMin = max(120, minColumnWidth)
        let computed = max(1, Int(floor((availableWidth + spacing) / (safeMin + spacing))))
        if let maxColumns {
            return max(1, min(computed, maxColumns))
        }
        return computed
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 0), spacing: spacing, alignment: .top), count: columnCount)
    }

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: spacing) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            if newWidth.isFinite, newWidth > 0, abs(newWidth - availableWidth) >= 1 {
                availableWidth = newWidth
            }
        }
    }
}

/// Horizontal wrapping flow layout so toolbar buttons, pickers, filters, and status chips
/// wrap cleanly onto additional lines instead of clipping or requiring horizontal scrollbars.
struct WrapFlowLayout: Layout {
    var horizontalSpacing: CGFloat = FleetTheme.Spacing.s
    var verticalSpacing: CGFloat = FleetTheme.Spacing.s

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let layout = arrange(maxWidth: maxWidth, subviews: subviews)
        return layout.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = arrange(maxWidth: bounds.width, subviews: subviews)
        for (index, origin) in layout.origins.enumerated() where index < subviews.count {
            let subview = subviews[index]
            let subProposal = ProposedViewSize(
                width: min(layout.sizes[index].width, bounds.width),
                height: layout.sizes[index].height
            )
            subview.place(
                at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                anchor: .topLeading,
                proposal: subProposal
            )
        }
    }

    private func arrange(maxWidth: CGFloat, subviews: Subviews) -> (size: CGSize, origins: [CGPoint], sizes: [CGSize]) {
        var origins: [CGPoint] = []
        var sizes: [CGSize] = []
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxRowWidth: CGFloat = 0

        let limit = maxWidth.isFinite && maxWidth > 0 ? maxWidth : .greatestFiniteMagnitude

        for subview in subviews {
            let ideal = subview.sizeThatFits(.unspecified)
            let constrained: CGSize
            if ideal.width > limit {
                constrained = subview.sizeThatFits(ProposedViewSize(width: limit, height: nil))
            } else {
                constrained = ideal
            }

            if currentX > 0, currentX + constrained.width > limit {
                currentX = 0
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }

            origins.append(CGPoint(x: currentX, y: currentY))
            sizes.append(constrained)
            currentX += constrained.width + horizontalSpacing
            rowHeight = max(rowHeight, constrained.height)
            maxRowWidth = max(maxRowWidth, currentX - horizontalSpacing)
        }

        let totalHeight = origins.isEmpty ? 0 : currentY + rowHeight
        let finalWidth = maxWidth.isFinite ? min(maxWidth, max(maxRowWidth, 0)) : maxRowWidth
        return (CGSize(width: finalWidth, height: totalHeight), origins, sizes)
    }
}

/// Convenience container applying `WrapFlowLayout` with design-system spacing.
struct AdaptiveActionRow<Content: View>: View {
    var spacing: CGFloat = FleetTheme.Spacing.s
    @ViewBuilder var content: () -> Content

    var body: some View {
        WrapFlowLayout(horizontalSpacing: spacing, verticalSpacing: spacing) {
            content()
        }
    }
}
