import FleetCore
import SwiftUI

/// The one shared workspace scaffold: primary content, an optional inspector (docked or overlay, chosen by
/// `WorkspaceLayoutPolicy`) and an optional tabbed bottom workspace. Screens supply content only;
/// they never decide panel sizes themselves.
struct AdaptiveWorkspace<Content: View, Inspector: View, Bottom: View>: View {
    @Environment(FleetStore.self) private var store
    var inspectorTitle: String = "Inspector"
    @ViewBuilder var content: () -> Content
    @ViewBuilder var inspector: () -> Inspector
    @ViewBuilder var bottom: () -> Bottom

    private var hasInspector: Bool { Inspector.self != EmptyView.self }
    private var hasBottom: Bool { Bottom.self != EmptyView.self }

    var body: some View {
        let ws = store.workspace
        let layout = ws.layout
        let inspectorOpen = hasInspector && ws.isInspectorVisible
        let docked = inspectorOpen && layout.inspectorPresentation == .docked

        GeometryReader { geo in
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    content()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay(alignment: .trailing) {
                            if inspectorOpen && !docked {
                                inspectorPanel(width: min(ws.inspectorWidth, geo.size.width * 0.85), overlay: true)
                                    .transition(.move(edge: .trailing).combined(with: .opacity))
                            }
                        }
                    if docked {
                        ResizeHandle(axis: .horizontal) { delta in ws.setInspectorWidth(ws.inspectorWidth - delta) }
                        inspectorPanel(width: ws.inspectorWidth, overlay: false)
                    }
                }
                .frame(maxHeight: ws.preferences.bottomState == .maximized && hasBottom && ws.isBottomVisible ? 0 : .infinity)
                .clipped()

                if hasBottom && !ws.isCanvasFullScreen {
                    BottomWorkspaceContainer(availableHeight: geo.size.height) { bottom() }
                }
            }
        }
        .animation(.snappy(duration: 0.2), value: inspectorOpen)
        .animation(.snappy(duration: 0.2), value: ws.preferences.bottomState)
    }

    private func inspectorPanel(width: CGFloat, overlay: Bool) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(inspectorTitle).workspaceFont(.headline)
                Spacer()
                Button { store.workspace.setInspector(visible: false) } label: {
                    Image(systemName: "sidebar.trailing")
                }
                .buttonStyle(.borderless)
                .help("Hide inspector (⌥⌘I)")
                .accessibilityLabel("Hide inspector")
            }
            .padding(.horizontal, FleetTheme.Spacing.m)
            .frame(height: FleetTheme.Metrics.tabBarHeight)
            Divider()
            inspector()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .background(.regularMaterial)
        .overlay(alignment: .leading) { if overlay { Divider() } }
        .shadow(color: overlay ? .black.opacity(0.25) : .clear, radius: overlay ? 12 : 0, x: -2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(inspectorTitle)
    }
}

extension AdaptiveWorkspace where Bottom == EmptyView {
    init(inspectorTitle: String = "Inspector", @ViewBuilder content: @escaping () -> Content,
         @ViewBuilder inspector: @escaping () -> Inspector) {
        self.init(inspectorTitle: inspectorTitle, content: content, inspector: inspector, bottom: { EmptyView() })
    }
}

extension AdaptiveWorkspace where Inspector == EmptyView, Bottom == EmptyView {
    init(@ViewBuilder content: @escaping () -> Content) {
        self.init(content: content, inspector: { EmptyView() }, bottom: { EmptyView() })
    }
}

/// Collapsible, resizable, maximizable host for the bottom workspace. Content supplies its own tab content;
/// the tab bar is `BottomWorkspaceTabBar`.
struct BottomWorkspaceContainer<Content: View>: View {
    @Environment(FleetStore.self) private var store
    var availableHeight: CGFloat
    @ViewBuilder var content: () -> Content

    var body: some View {
        let ws = store.workspace
        let state = ws.preferences.bottomState
        VStack(spacing: 0) {
            if state == .expanded {
                ResizeHandle(axis: .vertical) { delta in ws.setBottomHeight(ws.bottomHeight - delta) }
            } else {
                Divider()
            }
            content()
                .frame(height: height(state: state, ws: ws), alignment: .top)
                .clipped()
        }
    }

    private func height(state: BottomWorkspaceState, ws: WorkspaceLayoutModel) -> CGFloat {
        switch state {
        case .collapsed: FleetTheme.Metrics.tabBarHeight
        case .expanded: min(ws.bottomHeight, max(availableHeight - 160, FleetTheme.Metrics.tabBarHeight))
        case .maximized: max(availableHeight - FleetTheme.Metrics.resizeHandle, FleetTheme.Metrics.tabBarHeight)
        }
    }
}

/// Tab strip + collapse/maximize controls for the bottom workspace. Only one tab's content shows at a time.
struct BottomWorkspaceTabBar<Trailing: View>: View {
    @Environment(FleetStore.self) private var store
    var tabs: [BottomWorkspaceTab]
    var badges: [BottomWorkspaceTab: String] = [:]
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        let ws = store.workspace
        let state = ws.preferences.bottomState
        HStack(spacing: FleetTheme.Spacing.xs) {
            ForEach(tabs) { tab in
                let selected = ws.preferences.bottomTab == tab && state != .collapsed
                Button {
                    if ws.preferences.bottomTab == tab, state != .collapsed {
                        ws.toggleBottomWorkspace()
                    } else {
                        ws.showBottom(tab)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: tab.systemImage)
                        Text(tab.title)
                        if let badge = badges[tab] {
                            Text(badge).workspaceFont(.metadata).foregroundStyle(.secondary)
                        }
                    }
                    .workspaceFont(selected ? .bodyEmphasis : .body)
                    .padding(.horizontal, FleetTheme.Spacing.s)
                    .padding(.vertical, 4)
                    .background(selected ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: FleetTheme.Spacing.s)
            trailing()
            Button { ws.toggleBottomMaximized() } label: {
                Image(systemName: state == .maximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
            }
            .buttonStyle(.borderless)
            .help(state == .maximized ? "Restore panel" : "Maximize panel")
            .accessibilityLabel(state == .maximized ? "Restore bottom panel" : "Maximize bottom panel")
            Button { ws.toggleBottomWorkspace() } label: {
                Image(systemName: state == .collapsed ? "chevron.up" : "chevron.down")
            }
            .buttonStyle(.borderless)
            .help(state == .collapsed ? "Show panel (⇧⌘Y)" : "Collapse panel (⇧⌘Y)")
            .accessibilityLabel(state == .collapsed ? "Show bottom panel" : "Collapse bottom panel")
        }
        .padding(.horizontal, FleetTheme.Spacing.s)
        .frame(height: FleetTheme.Metrics.tabBarHeight)
    }
}

extension BottomWorkspaceTabBar where Trailing == EmptyView {
    init(tabs: [BottomWorkspaceTab], badges: [BottomWorkspaceTab: String] = [:]) {
        self.init(tabs: tabs, badges: badges, trailing: { EmptyView() })
    }
}

/// Draggable divider. `onDrag` receives the incremental translation along its axis.
struct ResizeHandle: View {
    enum Axis { case horizontal, vertical }
    var axis: Axis
    var onDrag: (CGFloat) -> Void
    @State private var last: CGFloat = 0
    @State private var hovering = false

    var body: some View {
        Rectangle()
            .fill(hovering ? Color.accentColor.opacity(0.5) : Color(nsColor: .separatorColor))
            .frame(width: axis == .horizontal ? 1 : nil, height: axis == .vertical ? 1 : nil)
            .frame(width: axis == .horizontal ? FleetTheme.Metrics.resizeHandle : nil,
                   height: axis == .vertical ? FleetTheme.Metrics.resizeHandle : nil)
            .contentShape(Rectangle())
            .onHover { inside in
                hovering = inside
                if inside { (axis == .horizontal ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push() } else { NSCursor.pop() }
            }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { v in
                    let t = axis == .horizontal ? v.translation.width : v.translation.height
                    onDrag(t - last)
                    last = t
                }
                .onEnded { _ in last = 0 })
            .accessibilityHidden(true)
    }
}
