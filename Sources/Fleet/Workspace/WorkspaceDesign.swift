import FleetCore
import SwiftUI

/// Design tokens for the Wired workspaces. Extends `FleetTheme` (shared with the Simple interface) so status
/// colors, spacing and radii are identical everywhere. Use these instead of `.font(.system(size:))`,
/// `Color(red:…)` or literal paddings.
extension FleetTheme {
    /// Text roles. Ordinary UI text is 13 pt, secondary metadata 12 pt (×`textScale`). Nothing smaller than 11 pt.
    enum TextRole {
        case title, headline, body, bodyEmphasis, secondary, metadata, mono, monoSmall, numeric

        var baseSize: CGFloat {
            switch self {
            case .title: 17
            case .headline: 14
            case .body, .bodyEmphasis, .mono, .numeric: 13
            case .secondary, .monoSmall: 12
            case .metadata: 11
            }
        }

        func font(scale: CGFloat = 1) -> Font {
            let size = (baseSize * min(max(scale, 0.85), 1.5)).rounded(.toNearestOrAwayFromZero)
            switch self {
            case .title: return .system(size: size, weight: .semibold)
            case .headline: return .system(size: size, weight: .semibold)
            case .body, .secondary, .metadata: return .system(size: size)
            case .bodyEmphasis: return .system(size: size, weight: .medium)
            case .mono, .monoSmall: return .system(size: size, design: .monospaced)
            case .numeric: return .system(size: size).monospacedDigit()
            }
        }
    }

    enum IconSize {
        static let small: CGFloat = 12
        static let regular: CGFloat = 16
        static let large: CGFloat = 20
        static let sidebar: CGFloat = 18
    }

    enum Border {
        static let hairline: CGFloat = 0.5
        static let regular: CGFloat = 1
        static let focus: CGFloat = 2
    }

    /// Panel and control dimensions. Panel ranges come from `WorkspaceLayoutPolicy`; these are the fixed parts.
    enum Metrics {
        static let toolbarHeight: CGFloat = 44
        static let statusStripHeight: CGFloat = 28
        static let tabBarHeight: CGFloat = 32
        static let resizeHandle: CGFloat = 6
        static let iconSidebarWidth = CGFloat(WorkspaceLayoutPolicy.iconSidebarWidth)
        static let minimumHitTarget: CGFloat = 24
    }

    /// Surfaces for the dark Flow canvas. Kept here so no view declares raw RGB.
    enum Surface {
        static let canvas = Color(red: 0.03, green: 0.035, blue: 0.055)
        static let panel = Color(red: 0.045, green: 0.05, blue: 0.07)
        static let raised = Color(red: 0.07, green: 0.08, blue: 0.11)
        static let border = Color.white.opacity(0.12)
    }
}

extension RunStatusSummary.Tone {
    var themeStatus: FleetTheme.Status {
        switch self {
        case .neutral: .neutral
        case .active: .running
        case .success: .ok
        case .warning: .attention
        case .failure: .failure
        }
    }
}

private struct WorkspaceTextScaleKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }

extension EnvironmentValues {
    /// Application text scale from Settings → Appearance. Applied by `workspaceFont(_:)`.
    var workspaceTextScale: CGFloat {
        get { self[WorkspaceTextScaleKey.self] }
        set { self[WorkspaceTextScaleKey.self] = newValue }
    }
}

private struct WorkspaceFontModifier: ViewModifier {
    @Environment(\.workspaceTextScale) private var scale
    let role: FleetTheme.TextRole
    func body(content: Content) -> some View { content.font(role.font(scale: scale)) }
}

extension View {
    /// Applies a design-system text role honouring the app text scale.
    func workspaceFont(_ role: FleetTheme.TextRole) -> some View { modifier(WorkspaceFontModifier(role: role)) }
}
