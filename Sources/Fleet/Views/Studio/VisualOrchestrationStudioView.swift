import FleetCore
import SwiftUI

/// Fleet Orchestration Studio (Section 8):
/// Adaptive workspace with wrapping toolbar, collapsible palette on compact/laptop,
/// central workflow canvas, policy-controlled inspector, and resizable bottom telemetry panel.
struct VisualOrchestrationStudioView: View {
    @Environment(FleetStore.self) private var store

    enum StudioViewLayer: String, CaseIterable, Identifiable {
        case logicalWorkflow = "Logical Workflow"
        case physicalHardware = "Physical Hardware"
        case modelAllocation = "Model Allocation"
        case executionDependencies = "Execution Dependencies"
        case improvementLoops = "Improvement Loops"
        case gitBranches = "Git Branches"
        case artifactLineage = "Artifact Lineage"
        var id: String { rawValue }
    }

    enum BottomPanelTab: String, CaseIterable, Identifiable {
        case execution = "Live Execution"
        case evaluation = "Evaluation"
        case telemetry = "16 Visual Artifacts"
        case logs = "Logs"
        var id: String { rawValue }

        var systemImage: String {
            switch self {
            case .execution: "play.circle"
            case .evaluation: "checkmark.seal"
            case .telemetry: "square.grid.2x2"
            case .logs: "list.bullet.rectangle"
            }
        }
    }

    enum CritiqueComponentPreset: String, CaseIterable, Identifiable {
        case deterministicValidator = "Deterministic Validator (L0)"
        case lightweightCritic = "Lightweight Critic (L1)"
        case reasoningCritic = "Reasoning Critic (L2)"
        case independentCritic = "Independent Critic (L3)"
        case qualityGate = "Quality Gate"
        case correctionLoop = "Correction Loop"
        case arbitration = "Arbitration (L4)"
        case modelBenchmark = "Model Benchmark"
        case learningFeedback = "Learning Feedback"

        var id: String { rawValue }

        var nodeKind: WorkflowNodeKind {
            switch self {
            case .deterministicValidator, .qualityGate: return .deterministicTool
            case .lightweightCritic, .reasoningCritic, .independentCritic, .arbitration, .modelBenchmark: return .evaluator
            case .correctionLoop: return .improvementLoop
            case .learningFeedback: return .knowledgeSource
            }
        }

        var defaultMachineID: String {
            switch self {
            case .deterministicValidator, .qualityGate, .learningFeedback: return "macbook"
            case .lightweightCritic: return "rtx"
            case .reasoningCritic: return "jetson"
            case .independentCritic: return "studio"
            case .correctionLoop: return "jetson"
            case .arbitration, .modelBenchmark: return "dgx"
            }
        }

        var defaultModelID: String {
            switch self {
            case .deterministicValidator, .qualityGate, .learningFeedback: return "deterministic-l0"
            case .lightweightCritic: return "nemotron-nano-4b"
            case .reasoningCritic: return "nemotron-3.5-lightning"
            case .independentCritic: return "qwen3-30b-a3b"
            case .correctionLoop: return "nemotron-3.5-lightning"
            case .arbitration: return "openai/gpt-oss-120b"
            case .modelBenchmark: return "champion-challenger-eval"
            }
        }

        var tierLabel: String {
            switch self {
            case .deterministicValidator, .qualityGate: return "L0"
            case .lightweightCritic: return "L1"
            case .reasoningCritic, .correctionLoop: return "L2"
            case .independentCritic: return "L3"
            case .arbitration: return "L4"
            case .modelBenchmark, .learningFeedback: return "QA"
            }
        }
    }

    @State private var selectedMode: OperatingModeID = .fullAutonomousExecution
    @State private var selectedPattern: OrchestrationPatternKind = .plannerExecutorReviewer
    @State private var automaticPatternSelection: Bool = true
    @State private var selectedAutonomy: AutonomyLevel = .a4
    @State private var viewLayer: StudioViewLayer = .logicalWorkflow
    @State private var bottomTab: BottomPanelTab = .execution
    @State private var zoomLevel: Double = 1.0
    @State private var graph: ComposableWorkflowGraph = PatternRegistry.defaultGraph(for: .plannerExecutorReviewer)
    @State private var undoStack: [ComposableWorkflowGraph] = []
    @State private var redoStack: [ComposableWorkflowGraph] = []
    @State private var selectedNodeID: String?
    @State private var validationMessage: String?
    @State private var executionTrace: [PatternNodeTrace] = []
    @State private var executionLogs: [String] = []
    @State private var lastExecutionError: String?
    @State private var showPlannedVsActual: Bool = false
    @State private var isExecuting: Bool = false
    @State private var exportedJSONPreview: String?
    @State private var showPaletteDrawer: Bool = false

    private var isCompactOrLaptop: Bool {
        store.workspace.layout.profile <= .laptop
    }

    private var studioRunSummary: RunStatusSummary {
        let failedCount = lastExecutionError == nil ? 0 : 1
        let outcome: IntegrityOutcome? = isExecuting ? .running : (lastExecutionError != nil ? .failed : nil)
        let blockers = lastExecutionError.map { [$0] } ?? []
        return RunStatusSummary.derive(
            stagesTotal: graph.nodes.count,
            stagesCompleted: executionTrace.count,
            stagesFailed: failedCount,
            isExecuting: isExecuting,
            outcome: outcome,
            verification: nil,
            accepted: false,
            blockers: blockers
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            topToolbar
            if let validationMessage {
                Banner(
                    kind: validationMessage.contains("failed") || validationMessage.contains("error") ? .error : .info,
                    text: validationMessage
                )
            }
            Divider()

            AdaptiveWorkspace(inspectorTitle: "Component Inspector") {
                HStack(spacing: 0) {
                    if !isCompactOrLaptop {
                        leftPalette
                            .frame(width: 240)
                        Divider()
                    }
                    centerCanvas
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } inspector: {
                rightInspector
            } bottom: {
                bottomPanel
            }
        }
        .sheet(isPresented: $showPaletteDrawer) {
            VStack(spacing: 0) {
                HStack {
                    Text("Component Palette & Machines").workspaceFont(.headline)
                    Spacer()
                    Button("Done") { showPaletteDrawer = false }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                .padding(FleetTheme.Spacing.m)
                Divider()
                leftPalette
            }
            .frame(minWidth: 320, idealWidth: 380, minHeight: 420, idealHeight: 540)
        }
        .sheet(isPresented: Binding(get: { exportedJSONPreview != nil }, set: { if !$0 { exportedJSONPreview = nil } })) {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
                Text("Workflow Graph JSON").workspaceFont(.headline)
                ScrollView {
                    Text(exportedJSONPreview ?? "")
                        .workspaceFont(.monoSmall)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Spacer()
                    Button("Close") { exportedJSONPreview = nil }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(FleetTheme.Spacing.l)
            .frame(minWidth: 460, idealWidth: 620, minHeight: 340, idealHeight: 460)
        }
    }

    // MARK: - Top Toolbar

    private var topToolbar: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            AdaptiveActionRow {
                if isCompactOrLaptop {
                    Button {
                        showPaletteDrawer = true
                    } label: {
                        Label("Palette", systemImage: "plus.square.on.square")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Open machine & component palette")
                    .accessibilityLabel("Open component palette")
                }

                Picker("Mode", selection: $selectedMode) {
                    ForEach(OperatingModeID.allCases) { m in
                        Text("\(m.slashCommand) (\(m.rawValue))").tag(m)
                    }
                }
                .accessibilityLabel("Operating mode")

                Toggle("Auto Pattern", isOn: $automaticPatternSelection)
                    .toggleStyle(.checkbox)
                    .workspaceFont(.secondary)
                    .help("Automatically choose orchestration pattern")

                Picker("Pattern", selection: $selectedPattern) {
                    ForEach(OrchestrationPatternKind.allCases) { p in
                        Text(p.displayName).tag(p)
                    }
                }
                .disabled(automaticPatternSelection)
                .accessibilityLabel("Orchestration pattern")
                .onChange(of: selectedPattern) { _, next in
                    pushUndo()
                    graph = PatternRegistry.defaultGraph(for: next)
                    selectedNodeID = graph.nodes.first?.id
                }

                Picker("Autonomy", selection: $selectedAutonomy) {
                    ForEach(AutonomyLevel.allCases, id: \.self) { a in
                        Text(a.rawValue).tag(a)
                    }
                }
                .accessibilityLabel("Autonomy level")

                Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(undoStack.isEmpty)
                    .help("Undo graph change")
                    .accessibilityLabel("Undo")

                Button { redo() } label: { Image(systemName: "arrow.uturn.forward") }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(redoStack.isEmpty)
                    .help("Redo graph change")
                    .accessibilityLabel("Redo")

                Button("Validate") {
                    let errs = graph.validateGraph()
                    validationMessage = errs.isEmpty
                        ? "Graph '\(graph.title)' validated (\(graph.nodes.count) nodes, \(graph.edges.count) edges, 0 cycles)."
                        : "Validation failed: \(errs.joined(separator: "; "))"
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Validate workflow graph structure")

                Button("Export JSON") {
                    if let data = try? graph.exportJSON(), let str = String(data: data, encoding: .utf8) {
                        exportedJSONPreview = str
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Preview exported workflow graph JSON")

                Button {
                    store.workspace.toggleInspector()
                } label: {
                    Label("Inspector", systemImage: "sidebar.trailing")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Toggle component inspector (⌥⌘I)")
                .accessibilityLabel("Toggle component inspector")

                Button(isExecuting ? "Executing…" : "Execute Graph") {
                    runStudioGraph()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(isExecuting)
                .help("Execute workflow graph stages")
            }

            if !executionTrace.isEmpty || isExecuting || lastExecutionError != nil {
                RunStatusStrip(summary: studioRunSummary, compact: isCompactOrLaptop)
            }
        }
        .padding(.horizontal, FleetTheme.Spacing.m)
        .padding(.vertical, FleetTheme.Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
    }

    // MARK: - Left Palette: Hardware Inventory & Component Palette

    private var leftPalette: some View {
        List {
            Section("Physical Machines") {
                ForEach(store.orderedHosts, id: \.0.id) { cfg, hs in
                    HStack(spacing: FleetTheme.Spacing.s) {
                        Image(systemName: hs.reachability.systemImage)
                            .foregroundStyle(hs.reachability.themeStatus.color)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cfg.name).workspaceFont(.bodyEmphasis).lineLimit(1)
                            Text("\(hs.modelCount) models · \(cfg.memoryGB.map { "\($0)GB" } ?? "—")")
                                .workspaceFont(.secondary)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            addMachineNode(cfg: cfg, state: hs)
                        } label: {
                            Image(systemName: "plus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Add \(cfg.name) node to workflow")
                        .accessibilityLabel("Add \(cfg.name) machine node")
                    }
                }
            }

            Section("Critique Cascade Components (9)") {
                ForEach(CritiqueComponentPreset.allCases) { preset in
                    HStack(spacing: FleetTheme.Spacing.s) {
                        StatusBadge(
                            preset.tierLabel,
                            status: preset.tierLabel == "L4" ? .warning : (preset.tierLabel == "L0" ? .ok : .running)
                        )
                        Text(preset.rawValue).workspaceFont(.secondary).lineLimit(1)
                        Spacer()
                        Button {
                            addCritiquePresetNode(preset)
                        } label: {
                            Image(systemName: "plus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Add \(preset.rawValue) to workflow")
                        .accessibilityLabel("Add \(preset.rawValue)")
                    }
                }
            }

            Section("Component Palette (17)") {
                ForEach(WorkflowNodeKind.allCases.filter { $0 != .subWorkflow }) { kind in
                    HStack {
                        Text(kind.displayName).workspaceFont(.secondary)
                        Spacer()
                        Button {
                            addPaletteNode(kind: kind)
                        } label: {
                            Image(systemName: "plus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Add \(kind.displayName) node")
                        .accessibilityLabel("Add \(kind.displayName) node")
                    }
                }
            }
        }
    }

    // MARK: - Central Canvas

    private var centerCanvas: some View {
        VStack(spacing: FleetTheme.Spacing.s) {
            AdaptiveActionRow {
                Picker("Layer", selection: $viewLayer) {
                    ForEach(StudioViewLayer.allCases) { l in Text(l.rawValue).tag(l) }
                }
                .accessibilityLabel("Studio view layer")

                Toggle("Planned vs Actual", isOn: $showPlannedVsActual)
                    .toggleStyle(.checkbox)
                    .workspaceFont(.secondary)
                    .help("Compare requested vs actual machine/model allocation")

                HStack(spacing: FleetTheme.Spacing.s) {
                    Text("Zoom \(Int(zoomLevel * 100))%")
                        .workspaceFont(.numeric)
                        .foregroundStyle(.secondary)
                    Slider(value: $zoomLevel, in: 0.75...1.5)
                        .frame(minWidth: 80, maxWidth: 120)
                        .accessibilityLabel("Canvas zoom level")
                    Button("Auto Layout") { withAnimation { zoomLevel = 1.0 } }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Reset canvas zoom and layout")
                }
            }
            .padding(.horizontal, FleetTheme.Spacing.m)
            .padding(.top, FleetTheme.Spacing.s)

            ScrollView {
                AdaptiveGrid(minColumnWidth: max(200, 220 * zoomLevel), spacing: FleetTheme.Spacing.m) {
                    ForEach(graph.nodes) { node in
                        nodeCard(node)
                    }
                }
                .padding(FleetTheme.Spacing.m)
            }
        }
    }

    private func nodeCard(_ node: WorkflowNodeSpec) -> some View {
        let isSelected = selectedNodeID == node.id
        let trace = executionTrace.first { $0.nodeID == node.id }
        return Button {
            selectedNodeID = node.id
            store.workspace.setInspector(visible: true)
        } label: {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                HStack(alignment: .firstTextBaseline, spacing: FleetTheme.Spacing.s) {
                    Text(node.title)
                        .workspaceFont(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    StatusBadge(
                        node.assignmentPolicy.rawValue.uppercased(),
                        status: node.assignmentPolicy == .pinned ? .warning : .running
                    )
                }
                Text("\(node.kind.displayName) · \(node.inputType) → \(node.outputType)")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
                if let reqMachine = node.assignedMachineID {
                    Text("Requested: \(node.assignedModelID ?? "auto") @ \(reqMachine)")
                        .workspaceFont(.monoSmall)
                        .foregroundStyle(.secondary)
                }
                if showPlannedVsActual, let actMachine = node.actualMachineID {
                    Text("Actual: \(node.actualModelID ?? "—") @ \(actMachine)")
                        .workspaceFont(.monoSmall)
                        .foregroundStyle(FleetTheme.Status.ok.color)
                }
                AdaptiveActionRow(spacing: FleetTheme.Spacing.xs) {
                    if let sub = node.subWorkflowGraph {
                        StatusBadge("Nested: \(sub.nodes.count) nodes", status: .simulated, systemImage: "square.stack.3d.up")
                    }
                    if let loop = node.boundedLoop {
                        StatusBadge("Bounded Loop ≤\(loop.maxIterations)", status: .attention, systemImage: "arrow.triangle.2.circlepath")
                    }
                    if let trace {
                        StatusBadge(
                            "\(trace.status) · \(String(format: "%.2fs", trace.durationSeconds))",
                            status: .neutral,
                            systemImage: "flag.checkered"
                        )
                    }
                }
            }
            .padding(FleetTheme.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.card))
            .overlay(
                RoundedRectangle(cornerRadius: FleetTheme.Radius.card)
                    .stroke(
                        isSelected ? Color.accentColor : Color.secondary.opacity(0.25),
                        lineWidth: isSelected ? FleetTheme.Border.focus : FleetTheme.Border.regular
                    )
            )
        }
        .buttonStyle(.plain)
        .help("Select \(node.title) to edit policy and hardware assignment")
        .accessibilityLabel("Workflow node \(node.title), \(node.kind.displayName)")
    }

    // MARK: - Right Inspector

    private var rightInspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
                if let id = selectedNodeID, let idx = graph.nodes.firstIndex(where: { $0.id == id }) {
                    let node = graph.nodes[idx]
                    Text("\(node.title) (\(node.id))")
                        .workspaceFont(.mono)
                        .textSelection(.enabled)

                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        Text("Assignment Policy").workspaceFont(.secondary).foregroundStyle(.secondary)
                        Picker("Assignment Policy", selection: Binding(
                            get: { graph.nodes[idx].assignmentPolicy },
                            set: { pushUndo(); graph.nodes[idx].assignmentPolicy = $0 }
                        )) {
                            Text("Automatic").tag(NodeAssignmentPolicy.automatic)
                            Text("Preferred").tag(NodeAssignmentPolicy.preferred)
                            Text("Pinned").tag(NodeAssignmentPolicy.pinned)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    if let machineID = node.assignedMachineID, let cfg = store.config.host(id: machineID) {
                        let hs = store.state.hosts[machineID]
                        let installed = hs?.allModels.map(\.1) ?? []
                        Text("Hardware: \(cfg.name) (\(cfg.memoryGB.map { "\($0) GB" } ?? "—"))")
                            .workspaceFont(.body)
                        let feasibleSlots = max(1, (cfg.memoryGB ?? 16) / max(4, node.requiredMemoryMB / 1024))
                        Text("Estimated feasible concurrency: \(feasibleSlots) slot(s)")
                            .workspaceFont(.secondary)
                            .foregroundStyle(.secondary)
                        if !installed.isEmpty {
                            Picker("Model", selection: Binding(
                                get: { graph.nodes[idx].assignedModelID ?? "auto" },
                                set: { pushUndo(); graph.nodes[idx].assignedModelID = ($0 == "auto" ? nil : $0) }
                            )) {
                                Text("Automatic").tag("auto")
                                ForEach(installed) { m in
                                    Text("\(m.name)\(m.isLoaded ? " (loaded)" : "")").tag(m.name)
                                }
                            }
                            .accessibilityLabel("Assigned model")
                        }
                    }

                    if let reason = node.substitutionReason {
                        Label("Substitution: \(reason)", systemImage: FleetTheme.Status.warning.systemImage)
                            .workspaceFont(.secondary)
                            .foregroundStyle(FleetTheme.Status.warning.color)
                    }

                    Button("Remove Node", role: .destructive) {
                        pushUndo()
                        graph.nodes.removeAll { $0.id == id }
                        graph.edges.removeAll { $0.sourceNodeID == id || $0.targetNodeID == id }
                        selectedNodeID = graph.nodes.first?.id
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Remove selected node and its connected edges")
                } else {
                    Text("Select any node on the canvas to configure hardware, model policy, and capacity.")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(FleetTheme.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Bottom Panel

    private var bottomPanel: some View {
        let ws = store.workspace
        let state = ws.preferences.bottomState
        return VStack(spacing: 0) {
            HStack(spacing: FleetTheme.Spacing.xs) {
                ForEach(BottomPanelTab.allCases) { tab in
                    let selected = bottomTab == tab && state != .collapsed
                    Button {
                        if bottomTab == tab, state != .collapsed {
                            ws.toggleBottomWorkspace()
                        } else {
                            bottomTab = tab
                            if state == .collapsed { ws.toggleBottomWorkspace() }
                        }
                    } label: {
                        Label(tab.rawValue, systemImage: tab.systemImage)
                            .workspaceFont(selected ? .bodyEmphasis : .secondary)
                            .padding(.horizontal, FleetTheme.Spacing.s)
                            .padding(.vertical, 4)
                            .background(selected ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                Spacer(minLength: FleetTheme.Spacing.s)
                if !isCompactOrLaptop {
                    Text("Mode: \(selectedMode.slashCommand) · Autonomy: \(selectedAutonomy.rawValue)")
                        .workspaceFont(.monoSmall)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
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

            if state != .collapsed {
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                        switch bottomTab {
                        case .execution:
                            if executionTrace.isEmpty {
                                Text("Click 'Execute Graph' to run the active orchestration pattern.")
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(executionTrace) { t in
                                    Text("[\(t.status.uppercased())] \(t.nodeID) (\(t.kind.displayName)) — \(t.output)")
                                        .workspaceFont(.monoSmall)
                                }
                            }
                        case .evaluation:
                            Text("Independent evaluation & non-negotiable rubric gates active for \(selectedMode.slashCommand).")
                                .workspaceFont(.secondary)
                                .foregroundStyle(.secondary)
                        case .telemetry:
                            AdaptiveGrid(minColumnWidth: 180, spacing: FleetTheme.Spacing.s) {
                                ForEach(MissionVisualArtifactKind.allCases) { k in
                                    Text(k.displayName)
                                        .workspaceFont(.secondary)
                                        .padding(FleetTheme.Spacing.s)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                                }
                            }
                        case .logs:
                            if executionLogs.isEmpty {
                                Text("No execution logs yet.")
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(Array(executionLogs.enumerated()), id: \.offset) { _, line in
                                    Text(line)
                                        .workspaceFont(.monoSmall)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .padding(FleetTheme.Spacing.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: - Actions

    private func pushUndo() {
        undoStack.append(graph)
        redoStack.removeAll()
    }

    private func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(graph)
        graph = prev
    }

    private func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(graph)
        graph = next
    }

    private func addMachineNode(cfg: HostConfig, state: HostState) {
        pushUndo()
        let id = "node-\(cfg.id)-\(graph.nodes.count + 1)"
        let topModel = state.allModels.first(where: { $0.1.isLoaded })?.1.name ?? state.allModels.first?.1.name
        let node = WorkflowNodeSpec(
            id: id,
            title: cfg.name,
            kind: .physicalMachine,
            assignedMachineID: cfg.id,
            assignedModelID: topModel,
            assignmentPolicy: .preferred
        )
        if let last = graph.nodes.last {
            graph.edges.append(WorkflowEdgeSpec(sourceNodeID: last.id, targetNodeID: id))
        }
        graph.nodes.append(node)
        selectedNodeID = id
    }

    private func addPaletteNode(kind: WorkflowNodeKind) {
        pushUndo()
        let id = "\(kind.rawValue)-\(graph.nodes.count + 1)"
        let loop: BoundedLoopConstruct? = kind == .improvementLoop ? BoundedLoopConstruct(maxIterations: 5) : nil
        let node = WorkflowNodeSpec(id: id, title: kind.displayName, kind: kind, boundedLoop: loop)
        if let last = graph.nodes.last {
            graph.edges.append(WorkflowEdgeSpec(sourceNodeID: last.id, targetNodeID: id))
        }
        graph.nodes.append(node)
        selectedNodeID = id
    }

    private func addCritiquePresetNode(_ preset: CritiqueComponentPreset) {
        pushUndo()
        let id = "critique-\(preset.tierLabel.lowercased())-\(graph.nodes.count + 1)"
        let loop: BoundedLoopConstruct? = preset == .correctionLoop ? BoundedLoopConstruct(maxIterations: 3) : nil
        let node = WorkflowNodeSpec(
            id: id,
            title: preset.rawValue,
            kind: preset.nodeKind,
            inputType: "ArtifactDiff",
            outputType: "CritiqueContract",
            assignedMachineID: preset.defaultMachineID,
            assignedModelID: preset.defaultModelID,
            assignmentPolicy: .automatic,
            boundedLoop: loop
        )
        if let last = graph.nodes.last {
            graph.edges.append(WorkflowEdgeSpec(sourceNodeID: last.id, targetNodeID: id))
        }
        graph.nodes.append(node)
        selectedNodeID = id
    }

    private func runStudioGraph() {
        isExecuting = true
        lastExecutionError = nil
        executionLogs.append("Starting graph '\(graph.title)' in mode \(selectedMode.slashCommand) (\(selectedAutonomy.rawValue))...")
        let currentGraph = graph
        Task {
            do {
                let res = try await store.controlPlane.patternRegistry.executeGraph(currentGraph, input: store.activePromptText) { node, _ in
                    "Executed \(node.title) (\(node.kind.displayName))"
                }
                await MainActor.run {
                    executionTrace = res.nodeTraces
                    executionLogs.append("Executed \(res.nodeTraces.count) node(s) — awaiting independent validation.")
                    isExecuting = false
                }
            } catch {
                await MainActor.run {
                    lastExecutionError = error.localizedDescription
                    executionLogs.append("Execution failed: \(error.localizedDescription)")
                    isExecuting = false
                }
            }
        }
    }
}
