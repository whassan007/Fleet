import Foundation

// MARK: - Display profiles

/// Coarse layout profile chosen from the window's logical size (points, never pixels).
public enum DisplayProfile: String, Codable, Sendable, CaseIterable, Comparable {
    case compact, laptop, desktop, ultrawide

    /// Width breakpoints (lower bounds, logical points).
    public static let laptopMinWidth: Double = 1100
    public static let desktopMinWidth: Double = 1500
    public static let ultrawideMinWidth: Double = 2200
    /// Below this height the layout is treated as height-constrained regardless of width.
    public static let shortHeight: Double = 760

    public static func forWidth(_ width: Double) -> DisplayProfile {
        guard width.isFinite, width > 0 else { return .compact }
        if width >= ultrawideMinWidth { return .ultrawide }
        if width >= desktopMinWidth { return .desktop }
        if width >= laptopMinWidth { return .laptop }
        return .compact
    }

    public var title: String {
        switch self {
        case .compact: "Compact"
        case .laptop: "Laptop"
        case .desktop: "Desktop"
        case .ultrawide: "Ultrawide"
        }
    }

    private var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    public static func < (a: DisplayProfile, b: DisplayProfile) -> Bool { a.rank < b.rank }
}

/// User override under Settings → Appearance → Workspace Layout.
public enum WorkspaceLayoutMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case automatic, focus, comfortable, standard, controlRoom

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .automatic: "Automatic"
        case .focus: "Focus"
        case .comfortable: "Comfortable"
        case .standard: "Standard"
        case .controlRoom: "Control Room"
        }
    }
    public var explanation: String {
        switch self {
        case .automatic: "Adapts to the window size."
        case .focus: "Canvas, objective, run controls and validation only."
        case .comfortable: "Laptop layout: icon sidebar, inspector on demand."
        case .standard: "Desktop layout: labelled sidebar and docked inspector."
        case .controlRoom: "Every panel docked at once, for large displays."
        }
    }
}

public enum NavigationPresentation: String, Codable, Sendable { case full, iconOnly, hidden }
public enum InspectorPresentation: String, Codable, Sendable { case docked, overlay, bottom, hidden }
public enum ToolbarDensity: String, Codable, Sendable { case minimal, standard, expanded }

// MARK: - Resolved layout

/// Everything a screen needs to lay itself out. Pure value; computed by `WorkspaceLayoutPolicy`.
public struct WorkspaceLayout: Equatable, Sendable {
    public var profile: DisplayProfile
    public var mode: WorkspaceLayoutMode
    public var isFocus: Bool
    public var isHeightConstrained: Bool
    public var navigation: NavigationPresentation
    /// Where the inspector goes when the user opens it.
    public var inspectorPresentation: InspectorPresentation
    /// Whether the inspector is open by default (before any explicit user choice).
    public var inspectorOpenByDefault: Bool
    public var toolbar: ToolbarDensity
    public var sidebarWidth: ClosedRange<Double>
    public var inspectorWidth: ClosedRange<Double>
    public var bottomHeight: ClosedRange<Double>
    public var defaultBottomHeight: Double
    /// Collapse long machine lists into a health summary.
    public var collapseInfrastructure: Bool
    /// Max workers drawn individually per stage before grouping.
    public var maxVisibleWorkersPerGroup: Int
    /// Minimum fraction of content width reserved for the primary canvas.
    public var minimumCanvasFraction: Double
}

/// Single source of truth for adaptive layout decisions.
public enum WorkspaceLayoutPolicy {
    public static let iconSidebarWidth: Double = 56

    /// - Parameters:
    ///   - width/height: the window's content size in logical points.
    ///   - textScale: application text scale (1 = default). Larger text behaves like a narrower window.
    public static func resolve(width: Double, height: Double, mode: WorkspaceLayoutMode = .automatic,
                               textScale: Double = 1) -> WorkspaceLayout {
        let scale = textScale.isFinite ? min(max(textScale, 0.8), 1.6) : 1
        let effectiveWidth = (width.isFinite ? max(width, 0) : 0) / scale
        let effectiveHeight = (height.isFinite ? max(height, 0) : 0) / scale
        let measured = DisplayProfile.forWidth(effectiveWidth)
        let short = effectiveHeight < DisplayProfile.shortHeight

        let profile: DisplayProfile = switch mode {
        case .automatic, .focus: measured
        case .comfortable: .laptop
        case .standard: .desktop
        case .controlRoom: .ultrawide
        }

        var layout = base(for: profile, mode: mode, short: short)
        if mode == .focus {
            layout.isFocus = true
            layout.navigation = .hidden
            layout.inspectorPresentation = .overlay
            layout.inspectorOpenByDefault = false
            layout.toolbar = .minimal
            layout.collapseInfrastructure = true
            layout.minimumCanvasFraction = 0.85
        }
        // A forced large mode on a small window must still fit: never dock what cannot fit.
        if mode != .automatic, profile > measured, layout.inspectorPresentation == .docked,
           effectiveWidth < layout.sidebarWidth.lowerBound + layout.inspectorWidth.lowerBound + 640 {
            layout.inspectorPresentation = .overlay
        }
        return layout
    }

    private static func base(for profile: DisplayProfile, mode: WorkspaceLayoutMode, short: Bool) -> WorkspaceLayout {
        switch profile {
        case .compact:
            return WorkspaceLayout(profile: .compact, mode: mode, isFocus: false, isHeightConstrained: short,
                                   navigation: .iconOnly, inspectorPresentation: .overlay, inspectorOpenByDefault: false,
                                   toolbar: .minimal, sidebarWidth: 180...240, inspectorWidth: 280...360,
                                   bottomHeight: 120...(short ? 300 : 380), defaultBottomHeight: short ? 160 : 200,
                                   collapseInfrastructure: true, maxVisibleWorkersPerGroup: 3, minimumCanvasFraction: 0.75)
        case .laptop:
            return WorkspaceLayout(profile: .laptop, mode: mode, isFocus: false, isHeightConstrained: short,
                                   navigation: .iconOnly, inspectorPresentation: .overlay, inspectorOpenByDefault: false,
                                   toolbar: .standard, sidebarWidth: 200...280, inspectorWidth: 300...400,
                                   bottomHeight: 140...(short ? 340 : 440), defaultBottomHeight: short ? 180 : 220,
                                   collapseInfrastructure: true, maxVisibleWorkersPerGroup: 4, minimumCanvasFraction: 0.70)
        case .desktop:
            return WorkspaceLayout(profile: .desktop, mode: mode, isFocus: false, isHeightConstrained: short,
                                   navigation: .full, inspectorPresentation: .docked, inspectorOpenByDefault: true,
                                   toolbar: .standard, sidebarWidth: 210...320, inspectorWidth: 320...460,
                                   bottomHeight: 160...560, defaultBottomHeight: 260,
                                   collapseInfrastructure: short, maxVisibleWorkersPerGroup: 6, minimumCanvasFraction: 0.55)
        case .ultrawide:
            return WorkspaceLayout(profile: .ultrawide, mode: mode, isFocus: false, isHeightConstrained: short,
                                   navigation: .full, inspectorPresentation: .docked, inspectorOpenByDefault: true,
                                   toolbar: .expanded, sidebarWidth: 220...360, inspectorWidth: 360...560,
                                   bottomHeight: 180...720, defaultBottomHeight: 300,
                                   collapseInfrastructure: false, maxVisibleWorkersPerGroup: 10, minimumCanvasFraction: 0.50)
        }
    }

    /// Clamps a persisted panel size into the range allowed for the current layout.
    public static func clamp(_ value: Double?, to range: ClosedRange<Double>, default fallback: Double? = nil) -> Double {
        guard let value, value.isFinite else { return fallback.map { min(max($0, range.lowerBound), range.upperBound) } ?? range.lowerBound }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    /// Width left for the primary canvas after docked panels. Overlay panels do not reduce it.
    public static func canvasWidth(windowWidth: Double, layout: WorkspaceLayout, sidebarVisible: Bool, sidebarWidth: Double,
                                   inspectorVisible: Bool, inspectorWidth: Double) -> Double {
        var w = max(windowWidth, 0)
        if sidebarVisible {
            switch layout.navigation {
            case .full: w -= clamp(sidebarWidth, to: layout.sidebarWidth)
            case .iconOnly: w -= iconSidebarWidth
            case .hidden: break
            }
        }
        if inspectorVisible, layout.inspectorPresentation == .docked {
            w -= clamp(inspectorWidth, to: layout.inspectorWidth)
        }
        return max(w, 0)
    }
}
