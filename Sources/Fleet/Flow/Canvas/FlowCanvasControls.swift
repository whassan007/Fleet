import FleetCore
import SwiftUI

/// Compact zoom / fit controls drawn over the canvas. Fit and zoom-to-selection go through
/// `WorkspaceLayoutModel` so the menu shortcuts (⌥⌘0, ⌥⇧⌘0) and these buttons share one code path.
struct FlowCanvasControls: View {
    var zoom: CGFloat
    var level: SemanticZoomLevel
    var hasSelection: Bool
    var onZoomOut: () -> Void
    var onZoomIn: () -> Void
    var onFit: () -> Void
    var onZoomToSelection: () -> Void

    var body: some View {
        HStack(spacing: FleetTheme.Spacing.xs) {
            Button(action: onZoomOut) { Image(systemName: "minus.magnifyingglass") }
                .help("Zoom out")
                .accessibilityLabel("Zoom out")
            Text("\(Int((zoom * 100).rounded()))%")
                .workspaceFont(.numeric)
                .frame(minWidth: 40)
                .accessibilityLabel("Zoom \(Int((zoom * 100).rounded())) percent, \(levelName) detail")
            Button(action: onZoomIn) { Image(systemName: "plus.magnifyingglass") }
                .help("Zoom in")
                .accessibilityLabel("Zoom in")
            Divider().frame(height: 16)
            Button(action: onFit) { Label("Fit", systemImage: "arrow.up.left.and.arrow.down.right") }
                .help("Fit the whole graph in view (⌥⌘0)")
                .accessibilityLabel("Fit graph to view")
            Button(action: onZoomToSelection) { Image(systemName: "scope") }
                .disabled(!hasSelection)
                .help("Zoom to selection (⌥⇧⌘0)")
                .accessibilityLabel("Zoom to selection")
            Text(levelName)
                .workspaceFont(.metadata)
                .foregroundStyle(FlowPalette.Ink.tertiary)
                .help("Detail shown on blocks changes with zoom")
                .accessibilityHidden(true)
        }
        .workspaceFont(.secondary)
        .labelStyle(.titleAndIcon)
        .buttonStyle(.borderless)
        .foregroundStyle(FlowPalette.Ink.primary)
        .padding(.horizontal, FleetTheme.Spacing.m)
        .padding(.vertical, FleetTheme.Spacing.xs + 2)
        .background(Capsule().fill(FleetTheme.Surface.panel.opacity(0.94)))
        .overlay(Capsule().strokeBorder(FleetTheme.Surface.border))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Canvas controls")
    }

    private var levelName: String {
        switch level {
        case .overview: "Overview"
        case .standard: "Standard"
        case .detailed: "Detailed"
        }
    }
}
