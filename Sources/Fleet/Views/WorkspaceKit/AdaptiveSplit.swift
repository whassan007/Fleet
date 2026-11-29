import FleetCore
import SwiftUI

/// Responsive two-pane split: renders side-by-side when wide and stacks vertically (or places detail
/// in `AdaptiveWorkspace`'s policy-controlled inspector) when narrow.
struct AdaptiveSplit<Primary: View, Secondary: View>: View {
    enum NarrowBehavior {
        /// Stacks primary above secondary when available width is below `minSideBySideWidth`.
        case stack(minSideBySideWidth: CGFloat = 780)
        /// Hosts primary as content and secondary in `AdaptiveWorkspace`'s inspector (docked on desktop/ultrawide,
        /// overlay drawer on compact/laptop).
        case inspector(title: String)
    }

    var narrowBehavior: NarrowBehavior = .stack()
    var spacing: CGFloat = FleetTheme.Spacing.l
    var primaryRatio: CGFloat = 0.5
    @ViewBuilder var primary: () -> Primary
    @ViewBuilder var secondary: () -> Secondary

    @State private var availableWidth: CGFloat = 900

    var body: some View {
        switch narrowBehavior {
        case .inspector(let title):
            AdaptiveWorkspace(inspectorTitle: title) {
                primary()
            } inspector: {
                secondary()
            }
        case .stack(let threshold):
            Group {
                if availableWidth >= threshold {
                    HStack(alignment: .top, spacing: spacing) {
                        primary()
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        secondary()
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                } else {
                    VStack(alignment: .leading, spacing: spacing) {
                        primary()
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        secondary()
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { w in
                if w.isFinite, w > 0, abs(w - availableWidth) >= 1 {
                    availableWidth = w
                }
            }
        }
    }
}
