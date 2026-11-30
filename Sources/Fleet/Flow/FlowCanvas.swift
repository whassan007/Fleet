import FleetCore
import SwiftUI

// MARK: - Generic flow graph

enum FlowStatus: Equatable {
    case potential, chosen, queued, running, done, evaluated, verified, learned, failed, retrying, recovering, replanning, skipped, blocked

    var label: String {
        switch self {
        case .potential: "Standby"
        case .chosen: "Chosen"
        case .queued: "Queued"
        case .running: "Running"
        case .done: "Completed"
        case .evaluated: "Evaluated"
        case .verified: "Verified"
        case .learned: "Learned"
        case .failed: "Failed"
        case .retrying: "Retrying"
        case .recovering: "Recovering"
        case .replanning: "Replanning"
        case .skipped: "Skipped"
        case .blocked: "Blocked"
        }
    }

    /// Status tint (Section 18 visual states). Always shown together with `systemImage` and `label`.
    var color: Color {
        switch self {
        case .potential, .queued, .skipped, .blocked: FlowPalette.Status.idle
        case .chosen: FlowPalette.Status.chosen
        case .running: FlowPalette.Status.running
        case .done: FlowPalette.Status.done
        case .evaluated: FlowPalette.Status.evaluated
        case .verified: FlowPalette.Status.verified
        case .learned: FlowPalette.Status.learned
        case .retrying: FlowPalette.Status.retrying
        case .recovering: FlowPalette.Status.recovering
        case .replanning: FlowPalette.Status.replanning
        case .failed: FlowPalette.Status.failed
        }
    }

    /// SF Symbol paired with the tint so status is never conveyed by color alone.
    var systemImage: String {
        switch self {
        case .potential: "circle.dashed"
        case .chosen: "circle.inset.filled"
        case .queued: "clock"
        case .running: "play.circle.fill"
        case .done: "checkmark.circle"
        case .evaluated: "checkmark.seal"
        case .verified: "checkmark.seal.fill"
        case .learned: "lightbulb.fill"
        case .failed: "xmark.octagon.fill"
        case .retrying: "arrow.clockwise.circle.fill"
        case .recovering: "cross.circle.fill"
        case .replanning: "arrow.triangle.branch"
        case .skipped: "forward.end.circle"
        case .blocked: "nosign"
        }
    }

    var isActive: Bool { self == .running || self == .retrying || self == .recovering || self == .replanning }
    var isTerminalSuccess: Bool { self == .done || self == .evaluated || self == .verified || self == .learned }
    var isTerminal: Bool { isTerminalSuccess || self == .failed || self == .skipped || self == .blocked }
    var isCompleted: Bool { isTerminalSuccess || self == .failed || self == .skipped }
}

enum MachinePalette {
    static func color(for hostOrID: String) -> Color {
        let key = hostOrID.lowercased().replacingOccurrences(of: "cloud-", with: "")
        if key.contains("agy") || key.contains("gemini") { return FlowPalette.Machine.gemini }
        if key.contains("dgx") { return FlowPalette.Machine.dgx }
        if key.contains("jetson") || key.contains("thor") { return FlowPalette.Machine.jetson }
        if key.contains("rtx") && !key.contains("legion") { return FlowPalette.Machine.rtx }
        if key.contains("legion") || key.contains("laptop") { return FlowPalette.Machine.laptop }
        if key.contains("macbook") { return FlowPalette.Machine.macbook }
        if key.contains("studio") { return FlowPalette.Machine.studio }
        if key.contains("gb10") || key.contains("gx10") { return FlowPalette.Machine.gb10 }
        if key.contains("codex") || key.contains("openai") { return FlowPalette.Machine.codex }
        if key.contains("claude") || key.contains("anthropic") { return FlowPalette.Machine.claude }
        return FlowPalette.Machine.other
    }
}

/// One block in the loop. Times share the graph's timebase (seconds).
struct FlowNode: Identifiable, Equatable {
    var id: String
    var title: String
    var subtitle: String
    var wave: Int
    var deps: [String]
    var status: FlowStatus
    /// nil while running means "progress unknown".
    var progress: Double?
    var detail: String
    var appearedAt: Double?
    var startedAt: Double?
    var finishedAt: Double?
    var machineID: String = ""
    var memoryLabel: String = ""
    var memoryFraction: Double? = nil
    var gpuLabel: String = ""
    var tokenLabel: String = ""
    var spendLabel: String = ""
    var forkedSubagents: Int = 0
    var isRecoveryEdge: Bool = false
    var failureCategory: String = ""
    var recoveryStrategy: String = ""
    var attemptHistory: [String] = []
    var remainingBudgetLabel: String = ""
    var checkpointLabel: String = ""
    var verificationLabel: String = ""
    var artifacts: [String] = []
    var qualityScore: Double? = nil
    var requestedModel: String = ""
    var actualModel: String = ""
    var providerID: String = ""
    var attemptCount: Int = 1
    var verificationStatus: String = "Pending"
    var substitutionLineage: [String] = []

    var wasSubstituted: Bool {
        !requestedModel.isEmpty && !actualModel.isEmpty && requestedModel != actualModel
    }
    var appliedLessons: [String] = []
    var agentContributionScore: Double? = nil
    var baselineImprovementDelta: Double? = nil
    var learningConfidence: Double? = nil
    var runtimeKind: String = ""
    var executionID: String = ""
    var promptRevision: Int = 0
    var promptHash: String = ""
    var loopNumber: Int = 1
    var evidenceClassification: String = "ESTIMATED"
    var isDeterministicFallback: Bool = false
    var fallbackReason: String = ""
    var costUSD: Double? = nil
    var costIsMeasured: Bool = false
    var tokensAreMeasured: Bool = false

    var hostKey: String {
        if !machineID.isEmpty { return machineID }
        if let atRange = subtitle.range(of: " @ ") {
            return String(subtitle[atRange.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        return ""
    }
}

enum FlowExecutionPattern: String, CaseIterable, Identifiable, Codable, Sendable {
    case parallelFanOut = "Parallel Fan-Out"
    case loopAndExit = "Loop & Exit"
    case competingModels = "Model Competition"
    case sequentialChain = "Sequential Chain"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .parallelFanOut: "arrow.triangle.branch"
        case .loopAndExit: "arrow.triangle.2.circlepath"
        case .competingModels: "trophy"
        case .sequentialChain: "arrow.right.to.line"
        }
    }
}

struct FlowFeedbackLoopEdge: Equatable {
    var fromID: String
    var toID: String
    var iteration: Int
    var maxIterations: Int
    var isActive: Bool
}

struct WazirCanvasSupervisorSummary: Equatable {
    var statusLabel: String
    var version: String
    var selectedPattern: String
    var iterationLabel: String
    var routingPolicy: String
    var budgetLabel: String
    var decisionSummary: String
    var contractHash: String
}

struct DeepSeekCanvasContainerSummary: Equatable {
    var statusLabel: String
    var runtimeVersion: String
    var contractAckSummary: String
    var adapterIdentity: String
    var delegatedStagesCount: Int
    var recoveryStatus: String
    var isCollapsed: Bool = false
}

struct FlowGraph: Equatable {
    var nodes: [FlowNode]
    var sourceLabel: String
    /// Shown under the pump, e.g. the machine and model that plans the prompt.
    var sourceSubtitle: String = ""
    /// When the pump started pushing into the root nodes.
    var sourceActiveAt: Double?
    var isActive: Bool
    var feedbackLoops: [FlowFeedbackLoopEdge] = []
    var wazirSupervisor: WazirCanvasSupervisorSummary? = nil
    var deepseekContainer: DeepSeekCanvasContainerSummary? = nil

    static let empty = FlowGraph(nodes: [], sourceLabel: "Idle", sourceActiveAt: nil, isActive: false)
    func node(_ id: String?) -> FlowNode? { nodes.first { $0.id == id } }
}

enum FlowTheme {
    static let background = FleetTheme.Surface.canvas
}

// MARK: - Viewport

/// Pan, zoom and per-block positions the user has dragged. World → screen is `p * zoom + pan`.
struct FlowViewport: Equatable {
    var pan: CGSize = .zero
    var zoom: CGFloat = 1
    var offsets: [String: CGSize] = [:]

    static let zoomRange: ClosedRange<CGFloat> = 0.2...2.5

    func toWorld(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - pan.width) / zoom, y: (p.y - pan.height) / zoom) }
    func toScreen(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * zoom + pan.width, y: p.y * zoom + pan.height) }

    /// Identity pan/zoom: nothing has positioned the view yet (or it was reset), so the canvas fits itself.
    var isUnfitted: Bool { pan == .zero && zoom == 1 }

    /// Zooms about a screen point so the content under it stays put.
    mutating func zoom(to z: CGFloat, around anchor: CGPoint) {
        let nz = min(Self.zoomRange.upperBound, max(Self.zoomRange.lowerBound, z))
        let w = toWorld(anchor)
        zoom = nz
        pan = CGSize(width: anchor.x - w.x * nz, height: anchor.y - w.y * nz)
    }
}

// MARK: - Canvas

/// The orchestration canvas. `now` drives state-based animation (appear, edge fill), `clock` the moving dash on
/// active edges. Drag empty space to pan, drag a block or the pump to move it (it is nudged clear of others),
/// pinch to zoom. Zoom changes what a block shows (semantic zoom), not just its scale. Large fan-outs collapse
/// into group cards; click one to expand it. Clicking the pump calls up `pumpPopover`.
struct FlowCanvas<Popover: View>: View {
    var graph: FlowGraph
    var now: Double
    var clock: Double
    @Binding var selection: String?
    @Binding var viewport: FlowViewport
    var pumpHint: String?
    @Binding var showPumpPopover: Bool
    var pumpPopover: () -> Popover
    var onContextAction: ((String?, (fromID: String, toID: String)?, String) -> Void)?
    /// Zoom / Fit overlay in the top-trailing corner. Hosts that provide their own controls can turn it off.
    var showsCanvasControls: Bool

    @Environment(FleetStore.self) private var store
    @Environment(\.workspaceTextScale) private var textScale

    @State private var drag: DragState?
    @State private var zoomStart: CGFloat?
    @State private var hovering: String?
    @State private var hoveringHandle: String?
    @State private var hoveringEdge: (fromID: String, toID: String)?
    @State private var cache = FlowLayoutCache()
    @State private var canvasSize: CGSize = .zero
    /// Pan/zoom the canvas itself last applied. Any difference means the user moved the view since.
    @State private var lastFit: FitStamp?

    init(graph: FlowGraph, now: Double, clock: Double, selection: Binding<String?>, viewport: Binding<FlowViewport>,
         pumpHint: String? = nil, showPumpPopover: Binding<Bool>, @ViewBuilder pumpPopover: @escaping () -> Popover,
         onContextAction: ((String?, (fromID: String, toID: String)?, String) -> Void)? = nil,
         showsCanvasControls: Bool = true) {
        self.graph = graph
        self.now = now
        self.clock = clock
        _selection = selection
        _viewport = viewport
        self.pumpHint = pumpHint
        _showPumpPopover = showPumpPopover
        self.pumpPopover = pumpPopover
        self.onContextAction = onContextAction
        self.showsCanvasControls = showsCanvasControls
    }

    private struct DragState {
        var target: String?  // node id, group id, pump id, or nil for panning
        var startOffset: CGSize
        var startPan: CGSize
    }

    private struct FitStamp: Equatable {
        var zoom: CGFloat
        var pan: CGSize
    }

    private enum FitTarget { case all, selection }

    private var level: SemanticZoomLevel { SemanticZoomLevel.forZoom(Double(viewport.zoom)) }
    private var projectID: String { store.projectFolderPath }
    private var expandedGroups: Set<String> { store.workspace.projectState(projectID).expandedGroups }
    private var groupCap: Int { store.workspace.layout.maxVisibleWorkersPerGroup }

    var body: some View {
        let level = self.level
        let expanded = expandedGroups
        let cap = groupCap
        GeometryReader { geo in
            let layout = cache.layout(nodes: graph.nodes, size: geo.size, level: level, maxVisible: cap,
                                      expanded: expanded, offsets: viewport.offsets)
            canvas(layout: layout, level: level)
                .onChange(of: geo.size, initial: true) { _, size in
                    canvasSize = size
                    autoFit()
                }
        }
        .onChange(of: graph.nodes.map(\.id)) { autoFit() }
        .onChange(of: expanded) { autoFit() }
        .onChange(of: cap) { autoFit() }
        .onChange(of: store.workspace.fitCanvasRequest) { fit(.all) }
        .onChange(of: store.workspace.zoomToSelectionRequest) { fit(.selection) }
        .onChange(of: level) { old, new in keepAnchor(from: old, to: new) }
        .onChange(of: viewport.isUnfitted) { _, unfitted in if unfitted { fit(.all) } }
    }

    private func canvas(layout: FlowLayout, level: SemanticZoomLevel) -> some View {
        let renderer = FlowCanvasRenderer(graph: graph, layout: layout, now: now, clock: clock, viewport: viewport,
                                          selectedID: layout.visibleID(for: selection), hoveredID: hovering,
                                          hoveredHandle: hoveringHandle, textScale: textScale)
        let pumpScreen = viewport.toScreen(layout.pump)
        return Canvas { ctx, size in renderer.draw(&ctx, size: size) }
            .contentShape(Rectangle())
            .gesture(dragGesture(layout: layout))
            .simultaneousGesture(MagnifyGesture()
                .onChanged { v in
                    let start = zoomStart ?? viewport.zoom
                    zoomStart = start
                    viewport.zoom(to: start * v.magnification, around: v.startLocation)
                }
                .onEnded { _ in zoomStart = nil })
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    let w = viewport.toWorld(p)
                    let handle = layout.hitCollapseHandle(w)
                    let item = handle == nil ? layout.hit(w) : nil
                    if handle != hoveringHandle { hoveringHandle = handle }
                    if item != hovering { hovering = item }
                    hoveringEdge = item == nil && handle == nil ? layout.hitEdge(w, nodes: graph.nodes) : nil
                case .ended:
                    hovering = nil
                    hoveringHandle = nil
                    hoveringEdge = nil
                }
            }
            .contextMenu { contextMenu(layout: layout) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Orchestration canvas")
            .accessibilityValue(accessibilitySummary(layout: layout, renderer: renderer))
            .accessibilityChildren { accessibleItems(layout: layout, renderer: renderer) }
            .overlay(alignment: .topLeading) {
                // Invisible anchor so the popover points at the pump wherever it has been dragged.
                Color.clear
                    .frame(width: layout.pumpRadius * 2 * viewport.zoom, height: layout.pumpRadius * 2 * viewport.zoom)
                    .position(pumpScreen)
                    .allowsHitTesting(false)
                    .popover(isPresented: $showPumpPopover, arrowEdge: .trailing) { pumpPopover() }
            }
            .overlay(alignment: .topLeading) {
                if let pumpHint {
                    Text(pumpHint)
                        .workspaceFont(.secondary)
                        .padding(.horizontal, FleetTheme.Spacing.s).padding(.vertical, FleetTheme.Spacing.xs)
                        .background(Capsule().fill(FlowStatus.running.color.opacity(0.18)))
                        .overlay(Capsule().stroke(FlowStatus.running.color.opacity(0.5)))
                        .foregroundStyle(FlowPalette.Ink.primary)
                        .fixedSize()
                        .position(x: pumpScreen.x, y: pumpScreen.y - (layout.pumpRadius + 22) * viewport.zoom)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) {
                if showsCanvasControls {
                    FlowCanvasControls(
                        zoom: viewport.zoom, level: level, hasSelection: selection != nil,
                        onZoomOut: { zoomAboutCenter(by: 1 / 1.2) },
                        onZoomIn: { zoomAboutCenter(by: 1.2) },
                        onFit: { store.workspace.requestFitCanvas() },
                        onZoomToSelection: { store.workspace.requestZoomToSelection() })
                    .padding(FleetTheme.Spacing.s)
                }
            }
    }

    // MARK: Gestures

    private func dragGesture(layout: FlowLayout) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                if drag == nil {
                    let w = viewport.toWorld(v.startLocation)
                    let target = layout.hitCollapseHandle(w) == nil ? layout.hit(w) : nil
                    drag = DragState(target: target, startOffset: target.flatMap { viewport.offsets[$0] } ?? .zero,
                                     startPan: viewport.pan)
                }
                guard let d = drag, hypot(v.translation.width, v.translation.height) > 3 else { return }
                if let t = d.target {
                    // The desired position is stored; `FlowLayout` nudges it clear of other items when drawn.
                    viewport.offsets[t] = CGSize(width: d.startOffset.width + v.translation.width / viewport.zoom,
                                                 height: d.startOffset.height + v.translation.height / viewport.zoom)
                } else {
                    viewport.pan = CGSize(width: d.startPan.width + v.translation.width,
                                          height: d.startPan.height + v.translation.height)
                }
            }
            .onEnded { v in
                defer { drag = nil }
                guard hypot(v.translation.width, v.translation.height) <= 3 else { return }
                // A click, not a drag.
                let w = viewport.toWorld(v.startLocation)
                if let handle = layout.hitCollapseHandle(w) { toggleGroup(handle); return }
                switch layout.hit(w) {
                case FlowLayout.pumpID?: showPumpPopover = true
                case let id? where layout.isGroup(id): toggleGroup(id)
                case let id: selection = id
                }
            }
    }

    private func toggleGroup(_ id: String) {
        store.workspace.toggleGroup(id, projectID: projectID)
    }

    private func zoomAboutCenter(by factor: CGFloat) {
        let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
        viewport.zoom(to: viewport.zoom * factor, around: center)
    }

    // MARK: Fit & zoom

    private var userAdjusted: Bool {
        if viewport.isUnfitted { return false }
        guard let lastFit else { return true }
        return !matches(lastFit)
    }

    private func matches(_ stamp: FitStamp) -> Bool {
        abs(viewport.zoom - stamp.zoom) < 0.0005
            && abs(viewport.pan.width - stamp.pan.width) < 0.5 && abs(viewport.pan.height - stamp.pan.height) < 0.5
    }

    /// Fits automatically (first appearance, new plan, resize, grouping change) unless the user has moved the view
    /// since the last fit. Never touches the run itself.
    private func autoFit() {
        guard !userAdjusted else { return }
        fit(.all)
    }

    private func layout(at level: SemanticZoomLevel) -> FlowLayout {
        cache.layout(at: level, nodes: graph.nodes, size: canvasSize, maxVisible: groupCap, expanded: expandedGroups,
                     offsets: viewport.offsets)
    }

    /// Sets pan/zoom so the target fills the canvas. The semantic level changes node sizes, so each level's own
    /// layout is fitted and the first one whose fitted zoom actually lands on that level is used.
    private func fit(_ target: FitTarget) {
        guard canvasSize.width > 1, canvasSize.height > 1 else { return }
        let vp = LayoutSize(width: Double(canvasSize.width), height: Double(canvasSize.height))
        let hasLoops = !graph.feedbackLoops.isEmpty
        for lvl in [SemanticZoomLevel.detailed, .standard, .overview] {
            let l = layout(at: lvl)
            var rect = FlowCanvasRenderer.contentBounds(l, hasLoops: hasLoops)
            var range: ClosedRange<Double> = Double(FlowViewport.zoomRange.lowerBound)...1.0
            if target == .selection, let id = l.visibleID(for: selection) {
                let r = id == FlowLayout.pumpID
                    ? CGRect(x: l.pump.x - l.pumpRadius, y: l.pump.y - l.pumpRadius, width: l.pumpRadius * 2, height: l.pumpRadius * 2)
                    : l.rects[id]
                if let r {
                    rect = r.insetBy(dx: -32, dy: -32)
                    range = 0.4...1.6
                }
            }
            let f = FlowGraphLayoutEngine.fit(LayoutRect(rect), in: vp, padding: 32, zoomRange: range)
            if SemanticZoomLevel.forZoom(f.zoom) == lvl || lvl == .overview {
                var v = viewport
                v.zoom = CGFloat(f.zoom)
                v.pan = CGSize(width: f.panX, height: f.panY)
                lastFit = FitStamp(zoom: v.zoom, pan: v.pan)
                viewport = v
                return
            }
        }
    }

    /// When pinching crosses a semantic level, node sizes and spacing change. Keep the selected block (or the one
    /// nearest the centre) at the same screen position so the content does not jump away from the user.
    private func keepAnchor(from old: SemanticZoomLevel, to new: SemanticZoomLevel) {
        guard old != new, canvasSize.width > 1, !(lastFit.map(matches) ?? false) else { return }
        let before = layout(at: old), after = layout(at: new)
        let center = viewport.toWorld(CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2))
        var anchor: String?
        if let s = before.visibleID(for: selection), before.rects[s] != nil, after.rects[s] != nil { anchor = s }
        if anchor == nil {
            anchor = before.rects.filter { after.rects[$0.key] != nil }
                .min { hypot($0.value.midX - center.x, $0.value.midY - center.y) < hypot($1.value.midX - center.x, $1.value.midY - center.y) }?
                .key
        }
        guard let id = anchor, let o = before.rects[id], let n = after.rects[id] else { return }
        let screen = viewport.toScreen(CGPoint(x: o.midX, y: o.midY))
        viewport.pan = CGSize(width: screen.x - n.midX * viewport.zoom, height: screen.y - n.midY * viewport.zoom)
    }

    // MARK: Context menu

    @ViewBuilder
    private func contextMenu(layout: FlowLayout) -> some View {
        if let gid = hoveringHandle ?? (layout.isGroup(hovering) ? hovering : nil) {
            Button {
                toggleGroup(gid)
            } label: {
                Label(hoveringHandle != nil ? "Collapse Group" : "Expand Group",
                      systemImage: hoveringHandle != nil ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
            }
        } else if hovering == FlowLayout.pumpID {
            ForEach(NodeDiagnosticCopyAction.allCases) { act in
                Button {
                    selection = "prompt"
                    onContextAction?("prompt", nil, act.rawValue)
                } label: {
                    Label(act.title, systemImage: act.systemImage)
                }
            }
        } else if let nodeID = hovering, nodeID != FlowLayout.pumpID,
                  let node = graph.nodes.first(where: { $0.id == nodeID }) {
            let state: ContextObjectRuntimeState = node.status.isActive ? .running : (node.status == .failed ? .failed : .idle)
            let ctx = ContextActionContext(
                projectID: "Fleet",
                repositoryID: "Fleet",
                objectID: node.id,
                objectType: .workflowNode,
                objectState: state,
                objectDisplayName: node.title
            )
            ForEach(ContextMenuProvider.menu(for: ctx)) { item in
                Button(role: item.isDestructive ? .destructive : nil) {
                    selection = node.id
                    onContextAction?(node.id, nil, item.actionID)
                } label: {
                    Label(item.title, systemImage: item.systemImage)
                }
                .disabled(!item.isEnabled)
            }
        } else if let edge = hoveringEdge {
            let ctx = ContextActionContext(
                projectID: "Fleet",
                repositoryID: "Fleet",
                objectID: "\(edge.fromID)->\(edge.toID)",
                objectType: .workflowConnection,
                objectState: .active,
                objectDisplayName: "\(edge.fromID) → \(edge.toID)"
            )
            ForEach(ContextMenuProvider.menu(for: ctx)) { item in
                Button(role: item.isDestructive ? .destructive : nil) {
                    onContextAction?(nil, edge, item.actionID)
                } label: {
                    Label(item.title, systemImage: item.systemImage)
                }
            }
        } else {
            let ctx = ContextActionContext(
                projectID: "Fleet",
                repositoryID: "Fleet",
                objectID: "flow-canvas",
                objectType: .emptyCanvas,
                objectState: .ready,
                objectDisplayName: "Flow Canvas"
            )
            ForEach(ContextMenuProvider.menu(for: ctx)) { item in
                Button {
                    if item.actionID == "emptyCanvas.resetView" || item.actionID == "emptyCanvas.fitToScreen" {
                        store.workspace.requestFitCanvas()
                    } else if item.actionID == "emptyCanvas.arrange" {
                        viewport.offsets = [:]
                    }
                    onContextAction?(nil, nil, item.actionID)
                } label: {
                    Label(item.title, systemImage: item.systemImage)
                }
            }
        }
    }

    // MARK: Accessibility

    private func accessibilitySummary(layout: FlowLayout, renderer: FlowCanvasRenderer) -> String {
        let nodes = graph.nodes
        let running = nodes.filter(\.status.isActive).count
        let failed = nodes.filter { $0.status == .failed }.count
        let done = nodes.filter(\.status.isTerminalSuccess).count
        var parts = ["\(nodes.count) blocks", "\(running) running", "\(done) completed"]
        if failed > 0 { parts.append("\(failed) failed") }
        if !layout.groups.isEmpty { parts.append("\(layout.groups.count) collapsed groups") }
        return parts.joined(separator: ", ")
    }

    private struct AccessibleItem: Identifiable {
        var id: String
        var label: String
        var isGroup: Bool
    }

    @ViewBuilder
    private func accessibleItems(layout: FlowLayout, renderer: FlowCanvasRenderer) -> some View {
        let items: [AccessibleItem] = layout.rects.keys.sorted().compactMap { id in
            if let g = renderer.summary(for: id) {
                return AccessibleItem(id: id, label: "\(g.title), \(g.countsText). Collapsed group", isGroup: true)
            }
            guard let n = graph.node(id) else { return nil }
            let detail = n.detail.isEmpty ? "" : ", \(n.detail)"
            return AccessibleItem(id: id, label: "\(n.title), \(n.status.label)\(detail)", isGroup: false)
        }
        ForEach(items) { item in
            Button(item.label) {
                if item.isGroup { toggleGroup(item.id) } else { selection = item.id }
            }
            .accessibilityHint(item.isGroup ? "Expands the group" : "Selects the block")
        }
        ForEach(layout.collapseHandles.keys.sorted(), id: \.self) { gid in
            Button("Collapse \(layout.expandedStages[gid].map { "wave \($0.stage + 1)" } ?? "group")") { toggleGroup(gid) }
        }
    }

    static func clip(_ s: String, _ n: Int) -> String { FlowText.clip(s, n) }
}

enum FlowText {
    static func clip(_ s: String, _ n: Int) -> String { s.count > n ? String(s.prefix(max(1, n - 1))) + "…" : s }
}

// MARK: - Timeline

/// Gantt strip: one row per block on a shared clock. Adapts to its height (the bottom workspace decides it,
/// 80–400 pt): rows that would be too short to label are aggregated per wave, then drawn unlabeled.
struct FlowTimelineStrip: View {
    var graph: FlowGraph
    var now: Double

    @Environment(\.workspaceTextScale) private var textScale

    private struct Row {
        var label: String
        var start: Double?
        var end: Double?
        var status: FlowStatus
    }

    var body: some View {
        Canvas { ctx, size in draw(&ctx, size: size) }
            .accessibilityElement()
            .accessibilityLabel("Timeline")
            .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        let started = graph.nodes.filter { $0.startedAt != nil }.count
        return "\(started) of \(graph.nodes.count) blocks started"
    }

    private func rows(aggregated: Bool) -> [Row] {
        guard aggregated else {
            return graph.nodes.map { n in
                Row(label: n.title, start: n.startedAt, end: n.startedAt == nil ? nil : (n.finishedAt ?? now), status: n.status)
            }
        }
        let byWave = Dictionary(grouping: graph.nodes, by: { max($0.wave, 0) })
        return byWave.keys.sorted().compactMap { w in
            guard let members = byWave[w] else { return nil }
            let starts = members.compactMap(\.startedAt)
            let ends = members.compactMap { $0.startedAt == nil ? nil : ($0.finishedAt ?? now) }
            let status: FlowStatus = members.contains { $0.status == .failed } ? .failed
                : members.first(where: \.status.isActive)?.status
                ?? (members.allSatisfy(\.status.isTerminalSuccess) ? .done : (members.first?.status ?? .potential))
            return Row(label: "Wave \(w + 1) · \(members.count)", start: starts.min(), end: ends.max(), status: status)
        }
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize) {
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(FleetTheme.Surface.canvas))
        let labelFont = FleetTheme.TextRole.metadata.font(scale: textScale)
        let starts = graph.nodes.compactMap(\.startedAt)
        guard let t0 = (starts + [graph.sourceActiveAt].compactMap { $0 }).min() else {
            ctx.draw(Text("The timeline fills in as blocks start.").font(labelFont).foregroundStyle(FlowPalette.Ink.tertiary),
                     at: CGPoint(x: size.width / 2, y: size.height / 2))
            return
        }
        let end = max(graph.nodes.compactMap(\.finishedAt).max() ?? now, graph.isActive ? now : 0)
        let total = max(end - t0, 10)

        let lineH = max(14, 14 * min(max(textScale, 0.85), 1.5))
        let axisH: CGFloat = size.height >= 120 ? lineH + 4 : 0
        let top: CGFloat = 6
        let avail = max(0, size.height - top * 2 - axisH)
        let perNodeFits = CGFloat(graph.nodes.count) * lineH <= avail
        var rows = rows(aggregated: !perNodeFits)
        if rows.isEmpty { rows = self.rows(aggregated: false) }
        let rowH = min(lineH + 8, avail / CGFloat(max(rows.count, 1)))
        let labeled = rowH >= lineH

        // Label column sized to the longest label, within limits that keep the bars useful.
        var labelW: CGFloat = 0
        if labeled {
            let maxLabel = min(size.width * 0.32, 260)
            let widest = rows.map { ctx.resolve(Text($0.label).font(labelFont)).measure(in: CGSize(width: 1000, height: 100)).width }.max() ?? 0
            labelW = min(max(widest + 28, 72), max(72, maxLabel))
        }
        let trackX = labelW + (labeled ? 0 : 12), trackW = max(10, size.width - trackX - 16)
        let maxChars = max(4, Int((labelW - 28) / (FleetTheme.TextRole.metadata.baseSize * min(max(textScale, 0.85), 1.5) * 0.56)))

        for (i, row) in rows.enumerated() {
            let y = top + CGFloat(i) * rowH
            if labeled {
                ctx.draw(Text(FlowText.clip(row.label, maxChars)).font(labelFont).foregroundStyle(FlowPalette.Ink.secondary),
                         at: CGPoint(x: 14, y: y + rowH / 2), anchor: .leading)
            }
            let barH = max(2, min(rowH - 4, 12))
            let track = CGRect(x: trackX, y: y + (rowH - barH) / 2, width: trackW, height: barH)
            ctx.fill(Path(roundedRect: track, cornerRadius: min(3, barH / 2)), with: .color(FlowPalette.Line.grid))
            guard let s = row.start else { continue }
            let e = row.end ?? now
            let bar = CGRect(x: track.minX + track.width * CGFloat((s - t0) / total), y: track.minY,
                             width: max(2, track.width * CGFloat(max(0, e - s) / total)), height: track.height)
            ctx.fill(Path(roundedRect: bar, cornerRadius: min(3, barH / 2)), with: .color(row.status.color.opacity(0.85)))
            if labeled {
                // Icon after the bar so status is never shown by color alone.
                ctx.draw(Text(Image(systemName: row.status.systemImage)).font(labelFont).foregroundStyle(row.status.color),
                         at: CGPoint(x: min(bar.maxX + 4, size.width - 14), y: y + rowH / 2), anchor: .leading)
            }
        }

        if axisH > 0 {
            let steps: [Double] = [1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 1800, 3600]
            let step = steps.first { total / $0 <= 6 } ?? 3600
            let y = size.height - axisH / 2 - 2
            var t = 0.0
            while t <= total {
                let x = trackX + trackW * CGFloat(t / total)
                let label = t >= 60 ? "\(Int(t) / 60)m\(Int(t) % 60 == 0 ? "" : " \(Int(t) % 60)s")" : "\(Int(t))s"
                ctx.draw(Text(label).font(labelFont).foregroundStyle(FlowPalette.Ink.tertiary), at: CGPoint(x: x, y: y),
                         anchor: t == 0 ? .leading : .center)
                t += step
            }
        }
    }
}
