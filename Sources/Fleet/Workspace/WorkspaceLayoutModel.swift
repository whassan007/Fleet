import FleetCore
import Observation
import SwiftUI

/// App-wide adaptive layout state. Owned by `FleetStore.workspace`; every screen reads layout decisions from here
/// instead of computing its own. Appearance preferences are user-level; `projectState` is per project.
@MainActor
@Observable
final class WorkspaceLayoutModel {
    private let defaults: UserDefaults

    /// Logical size of the main window's content (points). Updated live by `WorkspaceSizeReader`.
    private(set) var windowSize: CGSize = CGSize(width: 1280, height: 800)

    var preferences: WorkspaceAppearancePreferences {
        didSet { if preferences != oldValue { persistPreferences() } }
    }

    private var projectStates: ProjectWorkspaceStateStore {
        didSet { if projectStates != oldValue { persistProjectStates() } }
    }

    /// Incremented to ask the visible canvas to fit its content (⌥⌘0, Fit button, layout reset).
    private(set) var fitCanvasRequest = 0
    /// Incremented to ask the visible canvas to zoom to the current selection.
    private(set) var zoomToSelectionRequest = 0
    /// Full-screen canvas: hides sidebar, inspector and bottom workspace without changing saved preferences.
    var isCanvasFullScreen = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        preferences = WorkspaceAppearancePreferences.decode(defaults.data(forKey: WorkspaceAppearancePreferences.storageKey))
        projectStates = ProjectWorkspaceStateStore.decode(defaults.data(forKey: ProjectWorkspaceStateStore.storageKey))
    }

    // MARK: Resolved layout

    var layout: WorkspaceLayout {
        WorkspaceLayoutPolicy.resolve(width: windowSize.width, height: windowSize.height,
                                      mode: preferences.layoutMode, textScale: preferences.textScale)
    }

    var isFocusMode: Bool { preferences.layoutMode == .focus }

    var isSidebarVisible: Bool { !isCanvasFullScreen && preferences.isSidebarVisible(in: layout) }
    var isInspectorVisible: Bool { !isCanvasFullScreen && preferences.isInspectorVisible(in: layout) }
    var isBottomVisible: Bool { !isCanvasFullScreen && preferences.bottomState != .collapsed }

    var sidebarWidth: CGFloat {
        CGFloat(WorkspaceLayoutPolicy.clamp(preferences.sidebarWidth, to: layout.sidebarWidth, default: layout.sidebarWidth.lowerBound + 30))
    }
    var inspectorWidth: CGFloat {
        CGFloat(WorkspaceLayoutPolicy.clamp(preferences.inspectorWidth, to: layout.inspectorWidth, default: layout.inspectorWidth.lowerBound))
    }
    var bottomHeight: CGFloat {
        CGFloat(WorkspaceLayoutPolicy.clamp(preferences.bottomHeight, to: layout.bottomHeight, default: layout.defaultBottomHeight))
    }
    var textScale: CGFloat { CGFloat(preferences.textScale) }

    // MARK: Actions

    func updateWindowSize(_ size: CGSize) {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return }
        let rounded = CGSize(width: size.width.rounded(), height: size.height.rounded())
        if rounded != windowSize { windowSize = rounded }
    }

    func toggleSidebar() { preferences.sidebarVisible = !isSidebarVisible }
    func toggleInspector() {
        if isFocusMode, !isInspectorVisible { preferences.inspectorVisible = true; return }
        preferences.inspectorVisible = !isInspectorVisible
    }
    func setInspector(visible: Bool) { preferences.inspectorVisible = visible }
    func toggleBottomWorkspace() { preferences.bottomState = isBottomVisible ? .collapsed : .expanded }
    func toggleBottomMaximized() { preferences.bottomState = preferences.bottomState == .maximized ? .expanded : .maximized }
    func showBottom(_ tab: BottomWorkspaceTab) {
        preferences.bottomTab = tab
        if preferences.bottomState == .collapsed { preferences.bottomState = .expanded }
    }

    private var modeBeforeFocus: WorkspaceLayoutMode = .automatic
    func toggleFocusMode() {
        if isFocusMode {
            preferences.layoutMode = modeBeforeFocus == .focus ? .automatic : modeBeforeFocus
        } else {
            modeBeforeFocus = preferences.layoutMode
            preferences.layoutMode = .focus
            preferences.inspectorVisible = nil
        }
    }

    func setSidebarWidth(_ w: CGFloat) { preferences.sidebarWidth = WorkspaceLayoutPolicy.clamp(Double(w), to: layout.sidebarWidth) }
    func setInspectorWidth(_ w: CGFloat) { preferences.inspectorWidth = WorkspaceLayoutPolicy.clamp(Double(w), to: layout.inspectorWidth) }
    func setBottomHeight(_ h: CGFloat) { preferences.bottomHeight = WorkspaceLayoutPolicy.clamp(Double(h), to: layout.bottomHeight) }

    func requestFitCanvas() { fitCanvasRequest &+= 1 }
    func requestZoomToSelection() { zoomToSelectionRequest &+= 1 }

    /// Settings → Appearance → Reset Workspace Layout. Project drafts are kept.
    func resetLayout() {
        preferences.reset()
        isCanvasFullScreen = false
        requestFitCanvas()
    }

    // MARK: Per-project state

    func projectState(_ projectID: String) -> ProjectWorkspaceState { projectStates.state(for: projectID) }

    func updateProjectState(_ projectID: String, _ change: (inout ProjectWorkspaceState) -> Void) {
        var s = projectStates.state(for: projectID)
        change(&s)
        projectStates.update(s)
    }

    func isGroupExpanded(_ groupID: String, projectID: String) -> Bool {
        projectStates.state(for: projectID).expandedGroups.contains(groupID)
    }

    func toggleGroup(_ groupID: String, projectID: String) {
        updateProjectState(projectID) { s in
            if s.expandedGroups.contains(groupID) { s.expandedGroups.remove(groupID) } else { s.expandedGroups.insert(groupID) }
        }
    }

    // MARK: Persistence

    private func persistPreferences() {
        if let data = preferences.encoded() { defaults.set(data, forKey: WorkspaceAppearancePreferences.storageKey) }
    }
    private func persistProjectStates() {
        if let data = projectStates.encoded() { defaults.set(data, forKey: ProjectWorkspaceStateStore.storageKey) }
    }
}

/// Measures the window content size and feeds it to the layout model. Attach once, at the root.
struct WorkspaceSizeReader: ViewModifier {
    let model: WorkspaceLayoutModel
    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGSize.self) { $0.size } action: { model.updateWindowSize($0) }
    }
}

extension View {
    func measuresWorkspace(_ model: WorkspaceLayoutModel) -> some View { modifier(WorkspaceSizeReader(model: model)) }
}
