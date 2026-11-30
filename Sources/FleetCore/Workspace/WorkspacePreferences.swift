import Foundation

/// Tabs of the unified bottom workspace. Only one occupies the panel at a time.
public enum BottomWorkspaceTab: String, Codable, Sendable, CaseIterable, Identifiable {
    case prompt, output, timeline, loops, budgets, logs, evidence

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .prompt: "Prompt"
        case .output: "Output"
        case .timeline: "Timeline"
        case .loops: "Loops"
        case .budgets: "Budgets"
        case .logs: "Logs"
        case .evidence: "Evidence"
        }
    }
    public var systemImage: String {
        switch self {
        case .prompt: "text.cursor"
        case .output: "doc.plaintext"
        case .timeline: "chart.bar.xaxis"
        case .loops: "arrow.triangle.2.circlepath"
        case .budgets: "chart.pie.fill"
        case .logs: "list.bullet.rectangle"
        case .evidence: "checkmark.seal"
        }
    }
}

public enum BottomWorkspaceState: String, Codable, Sendable { case collapsed, expanded, maximized }

/// User-level appearance preferences (same on every project). Stored as JSON in UserDefaults.
/// Optional fields mean "no explicit choice yet": the layout profile's default applies.
public struct WorkspaceAppearancePreferences: Codable, Equatable, Sendable {
    public static let storageKey = "fleet.workspace.appearance.v1"
    public static let currentVersion = 1

    public var version: Int = WorkspaceAppearancePreferences.currentVersion
    public var layoutMode: WorkspaceLayoutMode = .automatic
    public var textScale: Double = 1
    public var sidebarVisible: Bool? = nil
    public var sidebarWidth: Double? = nil
    public var inspectorVisible: Bool? = nil
    public var inspectorWidth: Double? = nil
    public var bottomHeight: Double? = nil
    public var bottomState: BottomWorkspaceState = .expanded
    public var bottomTab: BottomWorkspaceTab = .prompt
    /// Preferred zoom when a canvas is first shown or reset (fit-to-view is applied when nil).
    public var canvasZoom: Double? = nil

    public init() {}

    public static let textScaleRange: ClosedRange<Double> = 0.85...1.5

    /// Tolerant decode: unknown or corrupt data yields defaults instead of trapping.
    public static func decode(_ data: Data?) -> WorkspaceAppearancePreferences {
        guard let data, let prefs = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return prefs.sanitized()
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(sanitized()) }

    /// Removes non-finite or out-of-range values that could produce an invalid layout on startup.
    public func sanitized() -> WorkspaceAppearancePreferences {
        var p = self
        p.version = Self.currentVersion
        p.textScale = p.textScale.isFinite ? min(max(p.textScale, Self.textScaleRange.lowerBound), Self.textScaleRange.upperBound) : 1
        func ok(_ v: Double?, _ r: ClosedRange<Double>) -> Double? {
            guard let v, v.isFinite else { return nil }
            return min(max(v, r.lowerBound), r.upperBound)
        }
        p.sidebarWidth = ok(p.sidebarWidth, 120...600)
        p.inspectorWidth = ok(p.inspectorWidth, 200...900)
        p.bottomHeight = ok(p.bottomHeight, 80...1400)
        p.canvasZoom = ok(p.canvasZoom, 0.25...3)
        return p
    }

    /// Resolved visibility: explicit user choice wins, otherwise the profile default.
    public func isSidebarVisible(in layout: WorkspaceLayout) -> Bool {
        if layout.isFocus { return false }
        return sidebarVisible ?? (layout.navigation != .hidden)
    }

    public func isInspectorVisible(in layout: WorkspaceLayout) -> Bool {
        if layout.isFocus { return inspectorVisible == true && layout.inspectorPresentation != .hidden }
        return inspectorVisible ?? layout.inspectorOpenByDefault
    }

    public mutating func reset() { self = Self() }
}

/// Per-project workspace state (selection, unsaved prompt draft). Never shared across projects.
public struct ProjectWorkspaceState: Codable, Equatable, Sendable {
    public var projectID: String
    public var selectedNodeID: String? = nil
    public var promptDraft: String = ""
    public var expandedGroups: Set<String> = []

    public init(projectID: String) { self.projectID = projectID }
}

/// Keyed store of project workspace state. Switching projects returns that project's own state only.
public struct ProjectWorkspaceStateStore: Codable, Equatable, Sendable {
    public static let storageKey = "fleet.workspace.projects.v1"
    private var states: [String: ProjectWorkspaceState] = [:]

    public init() {}

    public func state(for projectID: String) -> ProjectWorkspaceState {
        states[projectID] ?? ProjectWorkspaceState(projectID: projectID)
    }

    public mutating func update(_ state: ProjectWorkspaceState) {
        states[state.projectID] = state
    }

    public mutating func remove(projectID: String) { states[projectID] = nil }

    public var projectIDs: [String] { states.keys.sorted() }

    public static func decode(_ data: Data?) -> ProjectWorkspaceStateStore {
        guard let data, let store = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return store
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }
}
