import FleetCore
import SwiftUI

/// Flow workspace: compact header, one progress/status row and the canvas as the primary surface; node details in
/// the adaptive inspector; prompt, output, timeline, loops, logs and evidence in the tabbed bottom workspace.
struct FlowView: View {
    @Environment(FleetStore.self) private var store
    @State private var showPlannerPicker = false
    @State private var showPatternLibrary = false
    @State private var selectedOrchestrationPattern: OrchestrationPatternKind = .fleetCanonical
    @State private var showLegend = false
    /// Nil = the layout profile's default (expanded only on roomy desktop layouts).
    @State private var objectiveExpanded: Bool?
    @State private var runDetailsExpanded = true
    @State private var fleetStatsExpanded = false
    @State private var historicalRuns: [ObjectiveRunRecord] = []
    @State private var selectedHistoricalRun: ObjectiveRunRecord?
    @State private var clipboardNotice: (isError: Bool, text: String)?
    @State private var showExportPreview = false
    @State private var exportPreviewText = ""
    @State private var redactSecretsOnExport = true
    @State private var inspectedDependencyNote: String?
    @State private var inspectorTab: FlowInspectorTab = .details

    private enum FlowInspectorTab: String, CaseIterable, Identifiable {
        case details = "Details"
        case budgets = "Budgets"
        var id: String { rawValue }
    }

    private var source: FlowSource? {
        get { store.flowSource }
        nonmutating set { store.flowSource = newValue }
    }
    private var demo: AgentSimulation { store.flowDemo }
    private var live: LiveAgentRun { store.flowLive }
    private var selectedNode: String? {
        get { store.flowSelectedNode }
        nonmutating set { store.flowSelectedNode = newValue }
    }
    private var selectedNodeBinding: Binding<String?> {
        Binding(get: { store.flowSelectedNode }, set: { store.flowSelectedNode = $0 })
    }
    private var viewportBinding: Binding<FlowViewport> {
        Binding(get: { store.flowViewport }, set: { store.flowViewport = $0 })
    }
    /// The prompt editor binds straight to the canonical draft (`demo.prompt`, mirrored to `store.activePromptText`),
    /// so tab switches, panel resizes and layout changes never lose text.
    private var promptBinding: Binding<String> {
        Binding(get: { store.flowDemo.prompt }, set: { store.flowDemo.prompt = $0 })
    }
    private var executionPattern: FlowExecutionPattern {
        get { store.flowExecutionPattern }
        nonmutating set { store.flowExecutionPattern = newValue }
    }
    private var maxLoopIterations: Int {
        get { store.flowMaxLoopIterations }
        nonmutating set { store.flowMaxLoopIterations = newValue }
    }
    private var plannerChoice: FleetWorker? {
        get { store.flowPlannerChoice }
        nonmutating set { store.flowPlannerChoice = newValue }
    }

    private var liveMode: Bool { store.flowLiveMode }

    private func switchToLiveMode() {
        demo.stop()
        store.flowLiveMode = true
        refreshPreview()
    }

    private func toggleRunMode() {
        if liveMode {
            live.stop()
            store.flowLiveMode = false
        } else {
            switchToLiveMode()
        }
    }

    private var resolved: FlowSource {
        if let source { return source }
        return .demo
    }

    private func snapshot(clock: Double) -> (FlowGraph, Double) {
        switch resolved {
        case .demo:
            var g = agentRun.graph
            if !liveMode, g.sourceSubtitle.isEmpty { g.sourceSubtitle = planner?.label ?? "" }
            return (g, agentRun.time)
        case .operation(let id):
            guard let op = store.state.operation(id) else { return (.empty, clock) }
            return (FleetFlow.graph(for: op), clock)
        }
    }

    // MARK: Canonical status

    /// The one run status every Flow indicator reads (strip, result banner, Accept button).
    private var runSummary: RunStatusSummary {
        switch resolved {
        case .demo:
            return FlowRunStatus.summary(graph: agentRun.graph, isRunning: agentRun.isRunning,
                                         record: liveMode ? live.objectiveRecord : nil,
                                         accepted: liveMode && live.isResultAccepted, simulated: !liveMode)
        case .operation(let id):
            if let op = store.state.operation(id) { return FlowRunStatus.summary(operation: op) }
            return RunStatusSummary.derive(stagesTotal: 0, stagesCompleted: 0, stagesFailed: 0, isExecuting: false,
                                           outcome: nil, verification: nil, accepted: false)
        }
    }

    /// Accepting requires both the canonical summary and the live run to agree (the stricter of the two).
    private func canAccept(_ summary: RunStatusSummary) -> Bool {
        liveMode && summary.canAccept && live.canAcceptResult
    }

    // MARK: Body

    var body: some View {
        withSyncHandlers(baseWorkspace)
            .onAppear { handleOnAppear() }
            .sheet(isPresented: $showExportPreview) { exportPreviewSheet }
            .confirmationDialog(
                "Reset current execution?",
                isPresented: Binding(get: { store.showResetConfirmationDialog }, set: { store.showResetConfirmationDialog = $0 }),
                titleVisibility: .visible
            ) {
                Button("Reset Run", role: .destructive) {
                    Task {
                        let outcome = await store.resetCurrentRun()
                        await MainActor.run {
                            self.demo.prompt = outcome.restoredOriginalPrompt
                            self.selectedNode = nil
                        }
                    }
                }
                Button("Reset & Restart", role: .destructive) {
                    Task {
                        let outcome = await store.resetCurrentRun(reason: "manual_ui_restart")
                        await MainActor.run {
                            self.demo.prompt = outcome.restoredOriginalPrompt
                            self.selectedNode = nil
                            self.runLive()
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This stops the current execution and clears its active state. Your original prompt, project settings and historical diagnostics will be preserved.\n\nExisting repository changes and incurred costs will not be reversed.")
            }
    }

    private var baseWorkspace: some View {
        AdaptiveWorkspace(inspectorTitle: "Details") {
            flowContent
        } inspector: {
            inspectorContent
        } bottom: {
            bottomWorkspace
        }
        .background(FleetTheme.Surface.canvas)
        .environment(\.colorScheme, .dark)
    }

    private func withSyncHandlers<V: View>(_ view: V) -> some View {
        view
            .onChange(of: store.contextGenerationID) { _, _ in
                selectedNode = nil
                demo.prompt = store.activePromptText
                refreshPreview()
                let pid = store.activeProjectID
                let branch = store.selectedTargetBranch
                let promptText = store.activePromptText
                Task {
                    await store.promptEvolution.loadOrStartSession(
                        projectID: pid,
                        branchName: branch,
                        initialPrompt: promptText
                    )
                }
            }
            .onChange(of: resolved) {
                selectedNode = nil
                ensureValidBottomTab()
            }
            .onChange(of: store.flowLiveMode) { refreshPreview() }
            .onChange(of: store.lastFullRefresh) { refreshPreview() }
            .onChange(of: planner) { refreshPreview() }
            .onChange(of: live.finalAnswer) { if live.finalAnswer != nil { selectedNode = "result" } }
            .onChange(of: live.stage) { _, newStage in
                if newStage == .finished {
                    Task { await store.refreshProjectGitContext() }
                }
            }
            .onChange(of: store.activePromptText) { _, val in if demo.prompt != val { demo.prompt = val } }
            .onChange(of: demo.prompt) { _, val in if store.activePromptText != val { store.activePromptText = val } }
            .onChange(of: store.flowExecutionPattern) { _, next in
                demo.executionPattern = next
                live.executionPattern = next
            }
            .onChange(of: store.flowMaxLoopIterations) { _, val in
                demo.maxLoopIterations = val
                live.maxLoopIterations = val
            }
            .onChange(of: store.flowSelectedNode) { _, id in revealInspectorIfRoomy(for: id) }
            .onChange(of: store.triggerFlowRunOnAppear) { _, shouldRun in
                guard shouldRun else { return }
                store.triggerFlowRunOnAppear = false
                demo.prompt = store.activePromptText
                startRun()
            }
    }

    private func handleOnAppear() {
        ensureValidBottomTab()
        Task {
            await store.promptEvolution.loadOrStartSession(
                projectID: store.projectFolderPath,
                branchName: store.selectedTargetBranch,
                initialPrompt: store.activePromptText
            )
        }
        if !live.isRunning && live.stage == .idle && !demo.isRunning {
            demo.prompt = store.activePromptText
            refreshPreview()
        }
        Task { await store.refreshProjectGitContext() }
        Task { await reloadHistoricalRuns() }
        if store.triggerFlowRunOnAppear {
            store.triggerFlowRunOnAppear = false
            demo.prompt = store.activePromptText
            startRun()
        }
    }

    private var exportPreviewSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                Toggle("Redact secrets (API keys, tokens, passwords, cookies, SSH keys, OAuth, env secrets)", isOn: $redactSecretsOnExport)
                    .onChange(of: redactSecretsOnExport) { _, _ in
                        exportPreviewText = CompleteExecutionReportGenerator.generateFullReportMarkdown(
                            snapshot: activeExecutionSnapshot,
                            redactSecrets: redactSecretsOnExport
                        )
                    }
                ScrollView {
                    Text(exportPreviewText)
                        .workspaceFont(.monoSmall)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(FleetTheme.Spacing.s)
                .background(FleetTheme.Surface.raised, in: RoundedRectangle(cornerRadius: 6))
            }
            .padding()
            .navigationTitle("Diagnostic Export Preview")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { showExportPreview = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Copy Preview") {
                        copyToClipboard(exportPreviewText, label: "Export Preview")
                    }
                }
            }
        }
        .frame(minWidth: 760, minHeight: 540)
    }

    /// Desktop and ultrawide dock the inspector, so selecting a block opens it. Laptop and compact layouts keep the
    /// canvas clear and offer a "Show details" button instead of forcing an overlay open.
    private func revealInspectorIfRoomy(for id: String?) {
        let ws = store.workspace
        guard id != nil, !ws.isCanvasFullScreen, ws.layout.inspectorPresentation == .docked, !ws.isInspectorVisible else { return }
        ws.setInspector(visible: true)
    }

    // MARK: Content (header, progress row, canvas)

    @ViewBuilder private var flowContent: some View {
        let ws = store.workspace
        VStack(spacing: 0) {
            if !ws.isCanvasFullScreen {
                header
                if let notice = clipboardNotice {
                    HStack(spacing: FleetTheme.Spacing.s) {
                        Image(systemName: notice.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(notice.isError ? FleetTheme.Status.failure.color : FleetTheme.Status.ok.color)
                        Text(notice.text).workspaceFont(.secondary).textSelection(.enabled)
                        Spacer()
                        Button("Dismiss") { clipboardNotice = nil }
                            .buttonStyle(.borderless)
                            .controlSize(.mini)
                    }
                    .padding(.horizontal, FleetTheme.Spacing.m)
                    .padding(.vertical, 4)
                    .background((notice.isError ? FleetTheme.Status.failure.color : FleetTheme.Status.ok.color).opacity(0.12))
                    .overlay(alignment: .bottom) { Divider() }
                }
                if let depNote = inspectedDependencyNote {
                    HStack(spacing: FleetTheme.Spacing.s) {
                        Image(systemName: "point.3.connected.trianglepath.dotted").foregroundStyle(.secondary)
                        Text(depNote).workspaceFont(.monoSmall).textSelection(.enabled).lineLimit(3)
                        Spacer()
                        Button("Copy") { copyToClipboard(depNote, label: "Dependencies") }
                            .buttonStyle(.borderless).controlSize(.mini)
                        Button("Close") { inspectedDependencyNote = nil }
                            .buttonStyle(.borderless).controlSize(.mini)
                    }
                    .padding(.horizontal, FleetTheme.Spacing.m)
                    .padding(.vertical, 4)
                    .background(FleetTheme.Surface.raised)
                    .overlay(alignment: .bottom) { Divider() }
                }
                FlowProgressRow(stage: resolved == .demo ? currentStage : nil,
                                isRunning: resolved == .demo && agentRun.isRunning,
                                elapsedSeconds: resolved == .demo ? agentRun.time : 0,
                                summary: runSummary) {
                    if resolved == .demo, liveMode {
                        ObjectiveProgressSummary(record: live.objectiveRecord,
                                                 interruptedCount: store.interruptedObjectiveRuns.count,
                                                 isExpanded: objectiveExpandedBinding)
                    }
                }
                if showsInlineObjectiveDetails {
                    ObjectiveProgressPanel(record: live.objectiveRecord, isRunning: live.isRunning,
                                           interrupted: store.interruptedObjectiveRuns, maxHeight: 220) { request in
                        demo.prompt = request
                        runLive()
                    }
                    .overlay(alignment: .bottom) { Divider() }
                }
            }
            canvas
        }
        .background(FleetTheme.Surface.canvas)
    }

    private var objectiveExpandedBinding: Binding<Bool> {
        Binding(get: {
            if let objectiveExpanded { return objectiveExpanded }
            let layout = store.workspace.layout
            return layout.profile >= .desktop && !layout.isHeightConstrained && !layout.isFocus
        }, set: { objectiveExpanded = $0 })
    }

    /// Inline objective details: only when expanded, and not while the Evidence tab already shows the same panel.
    private var showsInlineObjectiveDetails: Bool {
        let ws = store.workspace
        guard resolved == .demo, liveMode, live.objectiveRecord != nil || !store.interruptedObjectiveRuns.isEmpty,
              objectiveExpandedBinding.wrappedValue else { return false }
        return !(ws.isBottomVisible && ws.preferences.bottomTab == .evidence)
    }

    private var header: some View {
        HStack(spacing: FleetTheme.Spacing.s) {
            Picker("Source", selection: Binding(get: { resolved }, set: { source = $0 })) {
                Text(liveMode ? "Agent run" : "Agent run (simulated)").tag(FlowSource.demo)
                if !store.state.operations.isEmpty {
                    Divider()
                    ForEach(store.state.operations) { op in
                        Text("\(op.dryRun ? "[dry] " : "")\(op.plan.summary)").tag(FlowSource.operation(op.id))
                    }
                }
            }
            .labelsHidden()
            .frame(minWidth: 140, maxWidth: 300)
            .help("What the canvas shows: the agent run, or a fleet operation")
            .accessibilityLabel("Flow source")

            if resolved == .demo {
                modeToggle
                Picker("Pattern", selection: Binding(get: { store.flowExecutionPattern }, set: { store.flowExecutionPattern = $0 })) {
                    ForEach(FlowExecutionPattern.allCases) { p in
                        Label(p.rawValue, systemImage: p.symbol).tag(p)
                    }
                }
                .labelsHidden()
                .fixedSize()
                .help("Execution pattern for the next run")
                .accessibilityLabel("Execution pattern")
                Stepper("Loops: \(maxLoopIterations)",
                        value: Binding(get: { store.flowMaxLoopIterations }, set: { store.flowMaxLoopIterations = $0 }), in: 1...12)
                    .workspaceFont(.secondary)
                    .monospacedDigit()
                    .fixedSize()
                    .help("Authorized user orchestration loops (governed by Wazir)")
                if agentRun.canExitLoopEarly {
                    Button("Exit Loop") { agentRun.requestLoopExit() }
                        .help("Finish the current iteration, then stop looping")
                }
            }

            Spacer(minLength: FleetTheme.Spacing.s)

            resetControlsHeaderItem

            Button {
                copyGlobalPayload(.fullExecutionReport)
            } label: {
                Label("Copy Full Execution Report", systemImage: "doc.on.doc.fill")
            }
            .buttonStyle(.bordered)
            .help("One-click copy of the complete 25-section execution report (includes collapsed, off-screen, and persisted records)")
            .accessibilityLabel("Copy Full Execution Report")

            diagnosticsToolbarMenu
            historicalRunsMenu

            Button { showLegend.toggle() } label: { Image(systemName: "info.circle") }
                .buttonStyle(.borderless)
                .help("Legend: what each block state means")
                .accessibilityLabel("Show legend")
                .popover(isPresented: $showLegend, arrowEdge: .bottom) { legend }
            Button { store.showDetachedStatsWindow = true } label: { Image(systemName: "waveform.path.ecg.rectangle") }
                .buttonStyle(.borderless)
                .help("Open live fleet stats")
                .accessibilityLabel("Open live fleet stats")
            canvasMenu
            Button { store.workspace.toggleInspector() } label: { Image(systemName: "sidebar.trailing") }
                .buttonStyle(.borderless)
                .help(store.workspace.isInspectorVisible ? "Hide details (⌥⌘I)" : "Show details (⌥⌘I)")
                .accessibilityLabel(store.workspace.isInspectorVisible ? "Hide details" : "Show details")
        }
        .controlSize(.small)
        .padding(.horizontal, FleetTheme.Spacing.m)
        .padding(.vertical, 6)
        .background(FleetTheme.Surface.panel)
        .overlay(alignment: .bottom) { Divider() }
    }

    @ViewBuilder
    private var resetControlsHeaderItem: some View {
        if live.resetState == .ready, let ts = live.lastResetTimestampUTC {
            HStack(spacing: FleetTheme.Spacing.xs) {
                Label("READY", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(FleetTheme.Status.ok.color)
                Text("Gen \(live.executionGeneration) · \(ts)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                if let report = store.latestResetDiagnosticReport {
                    Button("Copy Reset Report") {
                        store.copyLatestResetDiagnosticReport()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption2)
                    .help("Copy archived Reset Diagnostic Report (\(report.reportID))")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(FleetTheme.Surface.raised, in: Capsule())
        }

        if store.isResettingCurrentRun {
            HStack(spacing: FleetTheme.Spacing.xs) {
                ProgressView().controlSize(.small)
                Text("Resetting (\(store.activeResetSteps.count)/14 acks): \(store.activeResetSteps.last?.detail ?? "Halting dispatch…")")
                    .font(.caption2)
                    .lineLimit(1)
            }
        }

        Menu {
            Button("Retry Failed Gate") { store.retryFailedGateForCurrentRun() }
            Button("Resume Run") { store.resumeCurrentRun() }
            Divider()
            Button("Reset Run", role: .destructive) { store.showResetConfirmationDialog = true }
            Button("Restart Run", role: .destructive) {
                Task {
                    let outcome = await store.resetCurrentRun(reason: "manual_ui_restart")
                    await MainActor.run {
                        store.activePromptText = outcome.restoredOriginalPrompt
                        self.selectedNode = nil
                        self.runLive()
                    }
                }
            }
        } label: {
            Label("Reset Run", systemImage: "arrow.counterclockwise.circle")
        } primaryAction: {
            store.showResetConfirmationDialog = true
        }
        .help("Reset current execution (or choose Retry Failed Gate, Resume Run, Restart Run)")
        .accessibilityLabel("Reset Run")
    }

    private var modeToggle: some View {
        let switchBlocked = liveMode && live.isRunning
        return Button { toggleRunMode() } label: {
            Label(liveMode ? "Live" : "Simulated",
                  systemImage: liveMode ? "bolt.horizontal.circle" : FleetTheme.Status.simulated.systemImage)
                .workspaceFont(.secondary)
        }
        .buttonStyle(.bordered)
        .tint(liveMode ? nil : FleetTheme.Status.simulated.color)
        .disabled(switchBlocked)
        .help(switchBlocked
              ? "Live run in progress. Stop it before switching to the simulated demo."
              : (liveMode ? "Live: runs on your machines. Click to switch to the simulated demo."
                          : "Simulated: nothing is sent to your machines. Click to switch to live."))
        .accessibilityLabel(liveMode ? "Live mode. Switch to simulated demo" : "Simulated mode. Switch to live")
    }

    private var canvasMenu: some View {
        let ws = store.workspace
        return Menu {
            Button("Fit to View") { ws.requestFitCanvas() }
            Button("Zoom to Selection") { ws.requestZoomToSelection() }
                .disabled(selectedNode == nil)
            Button(ws.isCanvasFullScreen ? "Exit Full-Screen Canvas" : "Full-Screen Canvas") { ws.isCanvasFullScreen.toggle() }
            Divider()
            Button("Reset Canvas Layout") { withAnimation(.snappy) { store.flowViewport = FlowViewport() } }
            Button("Reset Workspace Layout") { ws.resetLayout() }
            if resolved == .demo {
                Divider()
                Button(liveMode ? "Switch to Simulated Demo Mode" : "Switch to Live Mode") { toggleRunMode() }
                    .disabled(liveMode && live.isRunning)
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Canvas and layout options")
        .accessibilityLabel("Canvas and layout options")
    }

    // MARK: Global Execution Diagnostics & Export

    private var diagnosticsToolbarMenu: some View {
        Menu {
            Button { copyGlobalPayload(.fullExecutionReport) } label: {
                Label("Copy Full Execution Report", systemImage: "doc.on.doc.fill")
            }
            Button { copyGlobalPayload(.failureDiagnostics) } label: {
                Label("Copy Failure Diagnostics", systemImage: "exclamationmark.triangle")
            }
            Divider()
            Button { copyGlobalPayload(.allLogs) } label: {
                Label("Copy All Logs", systemImage: "list.bullet.rectangle")
            }
            Button { copyGlobalPayload(.allModelResponses) } label: {
                Label("Copy All Model Responses", systemImage: "chevron.left.forwardslash.chevron.right")
            }
            Button { copyGlobalPayload(.allPrompts) } label: {
                Label("Copy All Prompts", systemImage: "text.cursor")
            }
            Button { copyGlobalPayload(.allEvidence) } label: {
                Label("Copy All Evidence", systemImage: "checkmark.seal")
            }
            Button { copyGlobalPayload(.executionTimeline) } label: {
                Label("Copy Execution Timeline", systemImage: "clock")
            }
            Button { copyGlobalPayload(.executionConfiguration) } label: {
                Label("Copy Execution Configuration", systemImage: "gearshape")
            }
            Divider()
            Menu("Export Diagnostic Bundle…") {
                Button("Export Complete ZIP Bundle (.zip)") { exportDiagnosticBundle(format: .zipBundle) }
                Button("Export Markdown Report (.md)") { exportDiagnosticBundle(format: .markdown) }
                Button("Export Canonical JSON (.json)") { exportDiagnosticBundle(format: .json) }
                Button("Export Plain Text (.txt)") { exportDiagnosticBundle(format: .plainText) }
                Button("Export Event Stream (.jsonl)") { exportDiagnosticBundle(format: .jsonl) }
            }
            Button("Preview Export & Redactions…") {
                exportPreviewText = CompleteExecutionReportGenerator.generateFullReportMarkdown(
                    snapshot: activeExecutionSnapshot,
                    redactSecrets: redactSecretsOnExport
                )
                showExportPreview = true
            }
            Toggle("Redact Secrets on Copy/Export", isOn: $redactSecretsOnExport)
        } label: {
            Label("Diagnostics", systemImage: "square.and.arrow.up")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Copy or export execution diagnostics, logs, prompts, responses, and evidence")
        .accessibilityLabel("Diagnostics and export")
    }

    private var historicalRunsMenu: some View {
        Menu {
            Button(selectedHistoricalRun == nil ? "✓ Active / Current Run" : "Active / Current Run") {
                selectedHistoricalRun = nil
            }
            if !historicalRuns.isEmpty {
                Divider()
                ForEach(historicalRuns.prefix(15)) { run in
                    let label = "\(run.outcome.rawValue) · \(String(run.id.prefix(8))) · \(run.originalRequest.prefix(36))"
                    Button(selectedHistoricalRun?.id == run.id ? "✓ \(label)" : label) {
                        selectedHistoricalRun = run
                    }
                }
            }
            Divider()
            Button("Refresh Historical Runs") {
                Task { await reloadHistoricalRuns() }
            }
        } label: {
            Label(selectedHistoricalRun.map { "Run \(String($0.id.prefix(8)))" } ?? "History", systemImage: "clock.arrow.circlepath")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Reopen a persisted historical execution to inspect or export")
        .accessibilityLabel("Historical executions")
    }

    private var activeExecutionSnapshot: CanonicalExecutionSnapshot {
        if let hist = selectedHistoricalRun {
            return CanonicalExecutionSnapshot.build(from: hist)
        }
        let evo = store.promptEvolution.activeSession
        let evoLabel = evo.map { "\($0.currentLoopIndex)/\($0.stagnationPolicy.maxLoopBudget)" }
        return live.canonicalSnapshot(
            availableModels: chatModels,
            allHosts: store.orderedHosts,
            promptEvolutionLoopLabel: evoLabel,
            promptEvolutionMaxBudget: evo?.stagnationPolicy.maxLoopBudget,
            accepted: live.isResultAccepted
        )
    }

    private func copyGlobalPayload(_ kind: GlobalExecutionCopyKind) {
        let snap = activeExecutionSnapshot
        let result = GlobalExecutionCopyPayloadBuilder.build(
            kind: kind,
            snapshot: snap,
            redactSecrets: redactSecretsOnExport
        )
        let redNote = result.redactionSummary.totalRedactions > 0
            ? " · \(result.redactionSummary.totalRedactions) secret(s) redacted"
            : ""
        copyToClipboard(result.text, label: "\(kind.rawValue)\(redNote)")
    }

    private func copyToClipboard(_ text: String, label: String) {
        guard !text.isEmpty else {
            clipboardNotice = (true, "Copy failed for \(label): no content available.")
            return
        }
        NSPasteboard.general.clearContents()
        let ok = NSPasteboard.general.setString(text, forType: .string)
        if ok {
            let kb = String(format: "%.1f KB", Double(text.utf8.count) / 1024.0)
            clipboardNotice = (false, "Copied \(label) to clipboard (\(kb)).")
        } else {
            clipboardNotice = (true, "Failed to write \(label) to system clipboard.")
        }
    }

    private func exportDiagnosticBundle(format: DiagnosticExportFormat) {
        let snap = activeExecutionSnapshot
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "fleet-run-\(snap.runID.prefix(8)).\(format.rawValue)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let redact = redactSecretsOnExport
        Task.detached(priority: .userInitiated) {
            do {
                let manifest = try ExecutionDiagnosticBundleExporter.export(
                    snapshot: snap,
                    format: format,
                    to: url,
                    redactSecrets: redact
                )
                await MainActor.run {
                    clipboardNotice = (false, "Exported \(url.lastPathComponent) (\(manifest.files.count) file(s), \(manifest.redactionSummary.totalRedactions) redactions).")
                }
            } catch {
                await MainActor.run {
                    clipboardNotice = (true, "Export failed: \(error.localizedDescription)")
                }
            }
        }
    }

    private func handleCanvasContextAction(nodeID: String?, actionID: String) {
        switch actionID {
        case "execution.retryFailedGate":
            store.retryFailedGateForCurrentRun()
            return
        case "execution.resumeRun":
            store.resumeCurrentRun()
            return
        case "execution.resetRun":
            store.showResetConfirmationDialog = true
            return
        case "execution.restartRun":
            Task {
                let outcome = await store.resetCurrentRun(reason: "manual_canvas_restart")
                await MainActor.run {
                    self.demo.prompt = outcome.restoredOriginalPrompt
                    self.store.activePromptText = outcome.restoredOriginalPrompt
                    self.selectedNode = nil
                    self.runLive()
                }
            }
            return
        default:
            break
        }
        if let nodeID, let act = NodeDiagnosticCopyAction(rawValue: actionID) {
            handleNodeDiagnosticAction(act, nodeID: nodeID)
            return
        }
        if let nodeID, actionID == "workflowNode.inspect" {
            selectedNode = nodeID
            store.workspace.setInspector(visible: true)
        }
    }

    private func handleNodeDiagnosticAction(_ action: NodeDiagnosticCopyAction, nodeID: String) {
        let snap = activeExecutionSnapshot
        guard let rec = snap.nodes.first(where: { $0.nodeID == nodeID }) else {
            clipboardNotice = (true, "Node diagnostics unavailable for '\(nodeID)'.")
            return
        }
        let payload = rec.copyPayload(for: action, redact: redactSecretsOnExport)
        switch action {
        case .inspectUpstreamDependencies, .inspectDownstreamDependencies:
            inspectedDependencyNote = payload
        case .exportNodeAsJSON:
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "fleet-node-\(nodeID).json"
            if panel.runModal() == .OK, let url = panel.url {
                do {
                    try Data(payload.utf8).write(to: url, options: .atomic)
                    clipboardNotice = (false, "Exported node '\(nodeID)' to \(url.lastPathComponent).")
                } catch {
                    clipboardNotice = (true, "Failed to export node '\(nodeID)': \(error.localizedDescription)")
                }
            }
        default:
            copyToClipboard(payload, label: "\(rec.title) (\(action.title))")
        }
    }

    private func reloadHistoricalRuns() async {
        let runs = await store.objectiveStore.runs(projectKey: store.activeProjectID)
        let all = runs.isEmpty ? await store.objectiveStore.allRuns() : runs
        await MainActor.run {
            self.historicalRuns = all
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            Text("Block states").workspaceFont(.headline)
            ForEach([FlowStatus.potential, .chosen, .queued, .running, .done, .evaluated, .verified, .learned,
                     .retrying, .recovering, .replanning, .failed, .blocked], id: \.label) { s in
                HStack(spacing: FleetTheme.Spacing.s) {
                    Circle().fill(s.color).frame(width: 8, height: 8).accessibilityHidden(true)
                    Image(systemName: s.workspaceSymbol).foregroundStyle(.secondary).frame(width: 16)
                    Text(s.label).workspaceFont(.body)
                }
                .accessibilityElement(children: .combine)
            }
            Text("A completed block only finished executing. Validation and the objective are shown in the status row.")
                .workspaceFont(.metadata).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(FleetTheme.Spacing.l)
        .frame(width: 280)
    }

    private var canvas: some View {
        TimelineView(.animation) { tl in
            let clock = tl.date.timeIntervalSinceReferenceDate
            let (graph, now) = snapshot(clock: clock)
            FlowCanvas(graph: graph, now: now, clock: clock, selection: selectedNodeBinding,
                       viewport: viewportBinding, pumpHint: pumpHint,
                       showPumpPopover: Binding(get: { showPlannerPicker && resolved == .demo },
                                                set: { showPlannerPicker = $0 }),
                       pumpPopover: {
                PlannerPicker(models: chatModels, selection: Binding(get: { planner }, set: { setPlanner($0) }),
                              reviewPlan: Binding(get: { live.reviewPlan }, set: { live.reviewPlan = $0 }),
                              isRunning: agentRun.isRunning)
            },
                       onContextAction: { nodeID, _, actionID in
                handleCanvasContextAction(nodeID: nodeID, actionID: actionID)
            })
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topLeading) { canvasHUD }
        .overlay(alignment: .topTrailing) { canvasTopTrailing }
        .overlay(alignment: .bottom) {
            VStack(spacing: FleetTheme.Spacing.s) {
                reviewBanner
                resultBanner
            }
            .padding(.bottom, 52)
        }
        .overlay(alignment: .bottomTrailing) { canvasControls }
    }

    /// Minimal HUD: chosen and standby counts only. Project, generation and branch live in the app header.
    @ViewBuilder private var canvasHUD: some View {
        if resolved == .demo {
            let nodes = agentRun.graph.nodes
            let standby = nodes.filter { $0.status == .potential }.count
            if !nodes.isEmpty {
                HStack(spacing: FleetTheme.Spacing.m) {
                    Label("Chosen \(nodes.count - standby)", systemImage: "person.crop.circle.badge.checkmark")
                    Label("Standby \(standby)", systemImage: "circle.dashed")
                }
                .workspaceFont(.secondary)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.horizontal, FleetTheme.Spacing.s).padding(.vertical, FleetTheme.Spacing.xs)
                .background(Capsule().fill(FleetTheme.Surface.panel.opacity(0.85)))
                .padding(FleetTheme.Spacing.s)
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private var canvasTopTrailing: some View {
        let ws = store.workspace
        HStack(spacing: FleetTheme.Spacing.s) {
            if ws.isCanvasFullScreen {
                Button { ws.isCanvasFullScreen = false } label: {
                    Label("Exit Full Screen", systemImage: "arrow.down.right.and.arrow.up.left")
                }
                .help("Exit full-screen canvas (⌥⌘↩)")
            } else if selectedNode != nil, !ws.isInspectorVisible {
                Button { ws.setInspector(visible: true) } label: {
                    Label("Show details", systemImage: "sidebar.trailing")
                }
                .help("Show details for the selected block (⌥⌘I)")
            }
        }
        .controlSize(.small)
        .workspaceFont(.secondary)
        .padding(FleetTheme.Spacing.s)
    }

    private var canvasControls: some View {
        HStack(spacing: FleetTheme.Spacing.xs) {
            Button { store.flowViewport.zoom(to: store.flowViewport.zoom / 1.2, around: .zero) } label: { Image(systemName: "minus.magnifyingglass") }
                .help("Zoom out")
                .accessibilityLabel("Zoom out")
            Text("\(Int(store.flowViewport.zoom * 100))%")
                .workspaceFont(.numeric)
                .frame(minWidth: 40)
                .accessibilityLabel("Zoom \(Int(store.flowViewport.zoom * 100)) percent")
            Button { store.flowViewport.zoom(to: store.flowViewport.zoom * 1.2, around: .zero) } label: { Image(systemName: "plus.magnifyingglass") }
                .help("Zoom in")
                .accessibilityLabel("Zoom in")
            Divider().frame(height: 14)
            Button("Fit") { store.workspace.requestFitCanvas() }
                .help("Fit the flow to the canvas (⌥⌘0)")
        }
        .buttonStyle(.borderless)
        .workspaceFont(.secondary)
        .padding(.horizontal, FleetTheme.Spacing.s).padding(.vertical, FleetTheme.Spacing.xs)
        .background(Capsule().fill(FleetTheme.Surface.panel.opacity(0.85)))
        .padding(FleetTheme.Spacing.s)
    }

    private var pumpHint: String? {
        guard resolved == .demo, !agentRun.isRunning, live.stage == .idle else { return nil }
        return planner == nil ? "Click to choose a planner machine" : "Click to change the planner"
    }

    @ViewBuilder private var reviewBanner: some View {
        if resolved == .demo, liveMode, live.stage == .review {
            FlowReviewBanner(subtaskCount: live.agents.filter { $0.node.wave == 1 }.count,
                             onRun: { live.approve() }, onCancel: { live.stop() })
        }
    }

    @ViewBuilder private var resultBanner: some View {
        if resolved == .demo, liveMode, live.stage == .finished, live.finalAnswer != nil {
            let summary = runSummary
            FlowResultBanner(summary: summary, canAccept: canAccept(summary), isAccepted: live.isResultAccepted,
                             duration: live.time, problem: live.problem,
                             onAccept: acceptResult,
                             onLoopToPrompt: { loopResultToPrompt(executeImmediately: false) },
                             onLoopAndExecute: { loopResultToPrompt(executeImmediately: true) },
                             onShowEvidence: { store.workspace.showBottom(.evidence) })
        }
    }

    private func acceptResult() {
        guard canAccept(runSummary) else { return }
        live.acceptResult()
        store.recordPromptOnBranch(
            prompt: demo.prompt,
            branch: store.selectedTargetBranch,
            status: "Accepted",
            machines: workerPool.map(\.host)
        )
    }

    private func loopResultToPrompt(executeImmediately: Bool, actionOverride: ExplicitUIExecutionAction? = nil) {
        guard let answer = live.finalAnswer, !answer.isEmpty else { return }
        let record = live.objectiveRecord
        let rawOriginal = record?.originalRequest ?? demo.prompt
        let baseOriginal = RepositoryPreflight.primaryObjectiveText(from: rawOriginal)
        let verifiedFindings = record?.latest?.verification.verifiedFindings ?? []
        let remediationItems = record?.latest?.criticVerdict?.remediation ?? []

        var candidateFindings: [CandidateRecommendationFinding] = verifiedFindings.enumerated().map { idx, vf in
            CandidateRecommendationFinding(
                findingID: "vf-\(idx + 1)-\(vf.fingerprint)",
                title: vf.summary,
                claim: vf.summary,
                severity: .medium,
                category: "code_review",
                targetFiles: [vf.file],
                acceptanceCriteria: ["Verify \(vf.fingerprint) remediation builds and passes tests"]
            )
        }
        if candidateFindings.isEmpty && !remediationItems.isEmpty {
            let fallbackFiles = record?.inspectedFiles.prefix(3).map { $0 } ?? []
            candidateFindings = remediationItems.enumerated().map { idx, item in
                CandidateRecommendationFinding(
                    findingID: "rem-\(idx + 1)",
                    title: item,
                    claim: item,
                    severity: .medium,
                    category: "remediation",
                    targetFiles: fallbackFiles,
                    acceptanceCriteria: [item]
                )
            }
        }

        let currentIntent = record?.effectiveIntent
            ?? TypedExecutionIntent.from(ObjectiveKindClassifier.classify(baseOriginal, mentionsRegisteredProject: true))
        let context = LoopActionContext(
            objectiveID: record?.id ?? UUID().uuidString,
            executionID: record?.id ?? live.workflowID?.uuidString ?? UUID().uuidString,
            diagnosticID: live.latestDiagnosticReport?.reportID ?? "none",
            currentIntent: currentIntent,
            originalPrompt: baseOriginal,
            priorResultSummary: answer,
            priorFullResponseText: answer,
            validatedFindings: candidateFindings,
            existingProvenance: live.originalReviewPromptProvenance
        )
        let action: ExplicitUIExecutionAction = actionOverride ?? (executeImmediately ? .LOOP_AND_EXECUTE : .LOOP_RESULT_TO_PROMPT)
        let resolution = LoopActionTransitionResolver.resolve(action: action, context: context)

        var nextPrompt = resolution.activePrompt
        if resolution.nextIntent == .REVIEW {
            let priorFiles = RepositoryPreflight.previouslyInspectedFiles(in: rawOriginal)
                .union(record?.inspectedFiles ?? [])
                .sorted()
            if !priorFiles.isEmpty {
                nextPrompt += "\n\nFiles inspected:\n" + priorFiles.map { "- \($0)" }.joined(separator: "\n")
            }
        }

        demo.prompt = nextPrompt
        store.activePromptText = nextPrompt
        store.isPromptAccepted = false

        let model = planner?.model ?? "synthesizer"
        let host = planner?.host ?? "macbook"
        Task {
            await store.promptEvolution.proposeLoop(
                proposedPrompt: nextPrompt,
                proposedByModel: model,
                providerID: host,
                workerID: host,
                changeSummary: resolution.shouldExecute
                    ? "Transitioned \(resolution.sourceIntent.rawValue) -> \(resolution.nextIntent.rawValue) (\(resolution.emittedTasks.count) task(s))"
                    : "Looped result to editable draft prompt"
            )
            if resolution.shouldExecute {
                _ = await store.promptEvolution.approveAndExecuteActiveRevision(modelID: model, providerID: host, workerID: host)
                runLive(
                    explicitIntent: resolution.nextIntent,
                    explicitUIAction: action,
                    remediationTasks: resolution.emittedTasks,
                    originalReviewPromptProvenance: resolution.originalReviewPromptProvenance
                )
            }
        }
    }

    private var currentStage: StageBar.Stage {
        if liveMode {
            switch live.stage {
            case .idle: return .prompt
            case .planning: return .plan
            case .review: return .review
            case .running, .finished:
                if live.finalAnswer != nil { return .result }
                let assembling = ["synth", "critic"].contains { live.agent($0)?.node.status.isActive == true }
                return assembling ? .assemble : (live.stage == .finished ? .result : .run)
            }
        }
        let g = demo.graph
        guard !g.nodes.isEmpty else { return .prompt }
        if g.node("result")?.status.isTerminalSuccess == true { return .result }
        if ["synth", "critic"].contains(where: { g.node($0)?.status.isActive == true }) { return .assemble }
        if g.nodes.count > 1 { return .run }
        return .plan
    }

    // MARK: Inspector

    private var inspectorContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
                Picker("Inspector Tab", selection: $inspectorTab) {
                    ForEach(FlowInspectorTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if inspectorTab == .budgets {
                    FlowBudgetInspectorView(liveRun: liveMode ? live : nil, compact: true)
                } else {
                    switch resolved {
                    case .demo:
                        if selectedNode == FlowLayout.wazirID || selectedNode == FlowLayout.deepseekID {
                            HarnessLayerInspectorView(
                                isWazir: selectedNode == FlowLayout.wazirID,
                                record: live.objectiveRecord,
                                graph: activeGraphForInspector,
                                onCopyDiagnostics: { text, label in
                                    copyToClipboard(text, label: label)
                                }
                            )
                        } else if let a = agentRun.agent(selectedNode) {
                            agentInspector(a)
                        } else {
                            hint
                        }
                        Divider()
                        runSection
                    case .operation(let id):
                        if let op = store.state.operation(id) {
                            operationSummary(op)
                            Divider()
                            operationStepInspector(op)
                        } else {
                            hint
                        }
                    }
                }
            }
            .padding(FleetTheme.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var activeGraphForInspector: FlowGraph {
        liveMode ? live.graph : demo.graph
    }

    private func agentInspector(_ a: AgentSimulation.Agent) -> some View {
        let snap = activeExecutionSnapshot
        let canonicalNode = snap.nodes.first { $0.nodeID == a.node.id }
        return FlowNodeInspector(
            detail: FlowNodeDetail(agent: a),
            buildIdentity: liveMode ? live.buildIdentity : nil,
            canonicalRecord: canonicalNode,
            onNodeAction: { act in handleNodeDiagnosticAction(act, nodeID: a.node.id) },
            onSelectNode: { targetID in selectedNode = targetID }
        ) {
            if liveMode, live.canReassign(selectedNode), let id = selectedNode {
                reassignMenu(id: id, current: a.worker)
            }
            if liveMode, selectedNode == "result", live.finalAnswer != nil {
                HStack(spacing: FleetTheme.Spacing.s) {
                    Button("Loop to Prompt") { loopResultToPrompt(executeImmediately: false) }
                        .help("Put the original objective, outstanding work and this result back into the prompt")
                    Button("Loop & Execute") { loopResultToPrompt(executeImmediately: true) }
                        .buttonStyle(.borderedProminent)
                        .help("Loop the result back into the prompt and run it again now")
                }
                .controlSize(.small)
            }
        }
        .id(a.node.id)
        .contextMenu { agentContextMenu(a) }
    }

    @ViewBuilder private func agentContextMenu(_ a: AgentSimulation.Agent) -> some View {
        let agentState: ContextObjectRuntimeState = a.node.status.isActive ? .running : (a.node.status == .failed ? .failed : .idle)
        let agentCtx = ContextActionContext(
            projectID: store.projectFolderPath,
            repositoryID: store.projectFolderPath,
            objectID: a.node.id,
            objectType: .agent,
            objectState: agentState,
            objectDisplayName: a.node.title
        )
        ForEach(ContextMenuProvider.menu(for: agentCtx)) { item in
            Button {
                if item.actionID == "agent.pause" || item.actionID == "agent.restart" {
                    if liveMode { live.stop() } else { demo.stop() }
                }
            } label: {
                Label(item.title, systemImage: item.systemImage)
            }
            .disabled(!item.isEnabled)
        }
        if !a.output.isEmpty {
            Divider()
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(a.output, forType: .string)
            } label: {
                Label("Copy Output", systemImage: "doc.on.doc")
            }
        }
    }

    @ViewBuilder private var runSection: some View {
        DisclosureGroup(isExpanded: $runDetailsExpanded) {
            runControls.padding(.top, FleetTheme.Spacing.xs)
        } label: {
            Label("Run details", systemImage: "gauge.with.dots.needle.33percent").workspaceFont(.bodyEmphasis)
        }
        DisclosureGroup(isExpanded: $fleetStatsExpanded) {
            AnimatedFleetStatsView(
                activeRunTokens: agentRun.totalTokens,
                activeLoopIteration: agentRun.currentLoopIteration,
                maxLoopIterations: maxLoopIterations,
                activePatternName: executionPattern.rawValue,
                isEmbeddedInSidebar: true,
                isRunActive: agentRun.isRunning
            )
            .frame(height: 420)
        } label: {
            Label("Live fleet stats", systemImage: "waveform.path.ecg.rectangle").workspaceFont(.bodyEmphasis)
        }
    }

    /// Run telemetry that the status row does not already show (stage counts and verdicts live there).
    private var runControls: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            if liveMode {
                let workers = workerPool
                let runIDShort = live.workflowID?.uuidString.prefix(8) ?? "idle"
                let cfgFP = live.configurationProvenance?.configurationFingerprint ?? "pending"
                let authCounters = live.authoritativeState.counters
                if chatModels.isEmpty {
                    Label("No chat models found on online machines. Refresh, or load a model first.",
                          systemImage: FleetTheme.Status.warning.systemImage)
                        .workspaceFont(.secondary)
                        .foregroundStyle(FleetTheme.Status.warning.color)
                } else {
                    Text("Run \(runIDShort) · Flow Loop \(live.currentLoopIteration)/\(maxLoopIterations) · Obj Iter \(live.objectiveRecord?.iterations.count ?? 0)/\(live.objectiveRecord?.contract?.budget.maxIterations ?? maxLoopIterations) · Phase \(live.phases.phase.rawValue) · Config \(cfgFP)")
                        .workspaceFont(.monoSmall).foregroundStyle(.secondary).textSelection(.enabled)
                    Text("Available: \(chatModels.count) models · Selected pool: \(workers.count) · Allocated: \(authCounters.allocatedWorkers) · Running: \(authCounters.runningTasks) · Queued: \(authCounters.queuedTasks)")
                        .workspaceFont(.secondary).foregroundStyle(.secondary)
                }
                if let pinnedBranch = live.pinnedGitContext?.executionBranch, live.isRunning {
                    Label("Pinned to branch \(pinnedBranch)", systemImage: "pin")
                        .workspaceFont(.secondary).foregroundStyle(.secondary)
                }
                let counts = live.subagentCountsByHost
                if !counts.isEmpty {
                    Text("Subagents: " + counts.keys.sorted().map { "\($0) \(counts[$0] ?? 0)" }.joined(separator: " · "))
                        .workspaceFont(.monoSmall).foregroundStyle(.secondary)
                }
                if let scopeNote = live.authoritativeState.scopeChangeExplanation {
                    Text(scopeNote).workspaceFont(.metadata).foregroundStyle(.secondary)
                }
                if let problem = live.problem {
                    Label(problem, systemImage: FleetTheme.Status.failure.systemImage)
                        .workspaceFont(.secondary).foregroundStyle(FleetTheme.Status.failure.color)
                        .textSelection(.enabled)
                }
            } else {
                Label("Simulated: nothing is sent to your machines. Workers are assigned to models on the fleet.",
                      systemImage: FleetTheme.Status.simulated.systemImage)
                    .workspaceFont(.secondary).foregroundStyle(.secondary)
                Button("Switch to Live") { switchToLiveMode() }
                    .controlSize(.small)
                    .help("Run prompts on your machines")
            }
            let run = agentRun
            let g = run.graph
            let activeNodes = g.nodes.filter { !$0.id.hasPrefix("standby-") && $0.id != "result" }
            let counters = RunCounterSnapshot(
                runID: liveMode ? (live.workflowID?.uuidString ?? "") : "simulated",
                nodes: activeNodes.map { .init(isTerminalSuccess: $0.status.isTerminalSuccess, isActive: $0.status.isActive, isFailed: $0.status == .failed) }
            )
            let q = run.progressQuantification
            let isPlanning = liveMode && (live.phases.phase == .planning || live.phases.phase == .validating || live.phases.phase == .replanning) && live.isRunning
            let validationFailed = liveMode && (live.objectiveRecord?.outcome == .failed || live.objectiveRecord?.outcome == .blocked || live.objectiveRecord?.outcome == .invalid)
            let progressLabel = isPlanning ? "Planning…" : (validationFailed && q.percentComplete >= 100 ? "100% (Failed)" : "\(q.percentComplete)%")
            let etaLabel: String = if liveMode && live.phases.phase == .completed {
                "None"
            } else if isPlanning || !run.isRunning {
                run.isRunning ? "Estimating" : "None"
            } else {
                q.timeDelayLabel
            }
            statGrid([("Run", counters.runID.isEmpty ? "—" : String(counters.runID.prefix(8))),
                      ("Stage execution", progressLabel),
                      ("Running", "\(counters.running)"),
                      ("ETA", etaLabel),
                      ("Retries", "\(run.retries)"),
                      ("Tokens", String(format: "%.1fk", Double(run.totalTokens) / 1000)),
                      ("Elapsed", String(format: "%.1fs", run.time))])
            if liveMode, let evidence = live.evidenceSummary {
                Text(evidence).workspaceFont(.monoSmall).foregroundStyle(.secondary).textSelection(.enabled)
            }
            let problems = counters.inconsistencies(percentComplete: q.percentComplete)
            if !problems.isEmpty {
                Label("Counter mismatch: \(problems.joined(separator: "; "))", systemImage: FleetTheme.Status.warning.systemImage)
                    .workspaceFont(.metadata).foregroundStyle(FleetTheme.Status.warning.color)
            }
        }
    }

    private func operationSummary(_ op: OperationRecord) -> some View {
        let elapsed = (op.finishedAt ?? Date()).timeIntervalSince(op.startedAt)
        let phaseStatus: (FleetTheme.Status, String?) = switch op.phase {
        case .running: (.running, nil)
        case .succeeded: (.neutral, "checkmark.circle")
        case .failed: (.failure, nil)
        case .cancelled: (.neutral, "xmark.circle")
        }
        return VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            Text(op.plan.input).workspaceFont(.mono).textSelection(.enabled)
            HStack(spacing: FleetTheme.Spacing.s) {
                StatusBadge(op.dryRun ? "Dry run" : "Live", status: op.dryRun ? .simulated : .attention)
                FlowStatusLabel(text: "Execution: \(op.phase.label)", status: phaseStatus.0, systemImage: phaseStatus.1)
                Spacer()
                if op.phase == .running {
                    Button("Cancel") { store.cancel(op.id) }
                        .controlSize(.small)
                        .help("Cancel this operation")
                }
            }
            if case .failed(let reason) = op.phase {
                Text(reason).workspaceFont(.secondary).foregroundStyle(FleetTheme.Status.failure.color).textSelection(.enabled)
            }
            statGrid([("Execution progress", op.progressQuantification().formatted),
                      ("Steps", "\(op.plan.steps.count)"),
                      ("Elapsed", String(format: "%.1fs", elapsed))])
            Text("Operations have no objective verifier: finished steps report execution only, not verified success.")
                .workspaceFont(.metadata).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func operationStepInspector(_ op: OperationRecord) -> some View {
        if let sel = selectedNode, let step = op.plan.steps.first(where: { "step-\($0.id)" == sel }) {
            let node = FleetFlow.graph(for: op).node(sel)
            FlowNodeInspector(detail: FlowNodeDetail(
                id: sel, title: step.title, status: node?.status ?? .queued,
                model: step.runtime.displayName, modelLabel: "Runtime", machine: step.hostName,
                meta: "\(step.hostName) · \(step.runtime.displayName)", input: step.detail,
                log: op.log.filter { $0.stepID == step.id }.suffix(40).map(\.text), node: node)) { EmptyView() }
                .id(sel)
        } else {
            hint
        }
    }

    private func reassignMenu(id: String, current: FleetWorker?) -> some View {
        Menu {
            ForEach(WorkerPool.byHost(chatModels), id: \.host) { group in
                Menu(group.host) {
                    ForEach(group.models, id: \.self) { w in
                        Button {
                            if id == "planner" { setPlanner(w) } else { live.reassign(id, to: w) }
                        } label: {
                            Text("\(w == current ? "✓ " : "")\(w.model)\(w.isLoaded ? "  ● loaded" : "")")
                        }
                    }
                }
            }
        } label: {
            Label("Run on: \(current?.label ?? "—")", systemImage: "arrow.triangle.swap")
                .workspaceFont(.secondary)
        }
        .menuStyle(.button)
        .fixedSize()
        .help("Move this block to another machine or model before it starts")
    }

    private var hint: some View {
        Text(resolved == .demo
             ? "Click a block to see its task, output and log. Before it starts, you can move it to another machine."
             : "Click a block to see its task and log.")
            .workspaceFont(.body).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func statGrid(_ items: [(String, String)]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: FleetTheme.Spacing.s) {
            ForEach(items, id: \.0) { label, value in
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).workspaceFont(.metadata).foregroundStyle(.secondary)
                    Text(value).workspaceFont(.headline).monospacedDigit().lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(FleetTheme.Spacing.s)
                .background(RoundedRectangle(cornerRadius: FleetTheme.Radius.control).fill(FleetTheme.Surface.raised))
                .accessibilityElement(children: .combine)
            }
        }
    }

    // MARK: Bottom workspace

    private var bottomTabs: [BottomWorkspaceTab] {
        resolved == .demo ? BottomWorkspaceTab.allCases : [.timeline, .logs]
    }

    /// Operations have no prompt, loops or objective evidence; fall back to a tab that exists.
    private func ensureValidBottomTab() {
        let tabs = bottomTabs
        let ws = store.workspace
        if !tabs.contains(ws.preferences.bottomTab), let first = tabs.first {
            ws.preferences.bottomTab = first
        }
    }

    private var bottomBadges: [BottomWorkspaceTab: String] {
        var badges: [BottomWorkspaceTab: String] = [:]
        guard resolved == .demo else { return badges }
        if liveMode, live.finalAnswer != nil { badges[.output] = "ready" }
        if let session = store.promptEvolution.activeSession {
            badges[.loops] = "\(session.currentLoopIndex)/\(session.stagnationPolicy.maxLoopBudget)"
        }
        if liveMode, let record = live.objectiveRecord, !record.iterations.isEmpty {
            badges[.evidence] = "\(record.iterations.count)"
        }
        return badges
    }

    private var bottomWorkspace: some View {
        let ws = store.workspace
        let tabs = bottomTabs
        let tab = tabs.contains(ws.preferences.bottomTab) ? ws.preferences.bottomTab : (tabs.first ?? .timeline)
        return VStack(spacing: 0) {
            BottomWorkspaceTabBar(tabs: tabs, badges: bottomBadges) { bottomTrailing }
            if ws.preferences.bottomState != .collapsed {
                Divider()
                bottomContent(tab)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(FleetTheme.Surface.panel)
    }

    /// Run / Stop stay in the tab bar so they are reachable even with the panel collapsed.
    @ViewBuilder private var bottomTrailing: some View {
        if resolved == .demo {
            HStack(spacing: FleetTheme.Spacing.s) {
                if agentRun.isRunning {
                    Button(action: stopRun) { Label("Stop", systemImage: "stop.circle.fill") }
                        .tint(FleetTheme.Status.failure.color)
                        .help("Stop the run")
                }
                Button(action: startRun) {
                    Label(agentRun.isRunning ? "Restart" : "Run", systemImage: "arrow.up.circle.fill")
                        .workspaceFont(.bodyEmphasis)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(liveMode && (planner == nil || demo.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                .help(liveMode ? "Run the prompt on your fleet (⌘↩)" : "Run the simulated demo (⌘↩)")
            }
            .controlSize(.small)
        }
    }

    @ViewBuilder private func bottomContent(_ tab: BottomWorkspaceTab) -> some View {
        switch tab {
        case .prompt:
            VStack(spacing: 0) {
                HStack(spacing: FleetTheme.Spacing.s) {
                    Text("Prompt").workspaceFont(.bodyEmphasis)
                    Spacer()
                    Button("Copy Prompt") { copyToClipboard(demo.prompt, label: "Active Prompt") }
                        .buttonStyle(.borderless)
                    Button("Copy All Prompts") { copyGlobalPayload(.allPrompts) }
                        .buttonStyle(.borderless)
                }
                .controlSize(.small)
                .padding(.horizontal, FleetTheme.Spacing.m)
                .padding(.vertical, 4)
                Divider()
                promptComposer
            }
        case .output:
            let selected = selectedNode == "result" ? nil : agentRun.agent(selectedNode)
            let allResp = GlobalExecutionCopyPayloadBuilder.build(kind: .allModelResponses, snapshot: activeExecutionSnapshot, redactSecrets: redactSecretsOnExport).text
            FlowOutputPanel(
                finalAnswer: liveMode ? live.finalAnswer : demo.agent("result")?.output,
                selectedTitle: selected?.node.title,
                selectedOutput: selected?.output,
                allUnderlyingOutputs: allResp,
                onCopyNotification: { label in
                    clipboardNotice = (false, "Copied \(label) to clipboard.")
                }
            )
        case .timeline:
            VStack(spacing: 0) {
                HStack(spacing: FleetTheme.Spacing.s) {
                    Text("Execution Timeline").workspaceFont(.bodyEmphasis)
                    Spacer()
                    Button("Copy Timeline") { copyGlobalPayload(.executionTimeline) }
                        .buttonStyle(.borderless)
                    Button("Export JSONL…") { exportDiagnosticBundle(format: .jsonl) }
                        .buttonStyle(.borderless)
                }
                .controlSize(.small)
                .padding(.horizontal, FleetTheme.Spacing.m)
                .padding(.vertical, 4)
                Divider()
                TimelineView(.animation) { tl in
                    let (graph, now) = snapshot(clock: tl.date.timeIntervalSinceReferenceDate)
                    FlowTimelineStrip(graph: graph, now: now)
                }
            }
        case .loops:
            FlowLoopsPanel(
                fallbackCount: live.fallbackCount,
                onApproveAndExecute: {
                    Task {
                        if await store.promptEvolution.approveAndExecuteActiveRevision() != nil {
                            store.isPromptAccepted = true
                            if liveMode { runLive() }
                        }
                    }
                },
                onContinueLoop: { loopResultToPrompt(executeImmediately: true, actionOverride: .CONTINUE) },
                onDeleteSession: {
                    Task {
                        live.stop()
                        await store.promptEvolution.deleteActiveSession()
                        store.activePromptText = ""
                        demo.prompt = ""
                    }
                }
            )
        case .logs:
            FlowLogsPanel(
                entries: logEntries,
                selection: selectedNodeBinding,
                snapshot: activeExecutionSnapshot,
                onCopyText: { text, label in copyToClipboard(text, label: label) }
            )
        case .budgets:
            ScrollView {
                FlowBudgetInspectorView(liveRun: liveMode ? live : nil, compact: false)
                    .padding(FleetTheme.Spacing.m)
            }
        case .evidence:
            evidencePanel
        }
    }

    private var logEntries: [FlowLogsPanel.Entry] {
        switch resolved {
        case .demo:
            let agents = liveMode ? live.agents : demo.agents
            return agents.map {
                .init(
                    id: $0.node.id,
                    title: $0.node.title,
                    status: $0.node.status,
                    machine: $0.worker?.host ?? $0.node.machineID,
                    model: $0.worker?.model ?? $0.node.actualModel,
                    phase: CanonicalGraphNodeType.infer(nodeID: $0.node.id, title: $0.node.title).rawValue,
                    lines: $0.log
                )
            }
        case .operation(let id):
            guard let op = store.state.operation(id) else { return [] }
            let graph = FleetFlow.graph(for: op)
            return op.plan.steps.map { step in
                .init(id: "step-\(step.id)", title: step.title, status: graph.node("step-\(step.id)")?.status ?? .queued,
                      machine: step.hostName, model: step.model, phase: "operation",
                      lines: op.log.filter { $0.stepID == step.id }.map(\.text))
            }
        }
    }

    @ViewBuilder private var evidencePanel: some View {
        if liveMode {
            VStack(spacing: 0) {
                if let evidence = live.evidenceSummary {
                    Text(evidence)
                        .workspaceFont(.monoSmall).foregroundStyle(.secondary).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, FleetTheme.Spacing.m).padding(.vertical, FleetTheme.Spacing.xs)
                    Divider()
                }
                ObjectiveProgressPanel(record: live.objectiveRecord, isRunning: live.isRunning,
                                       interrupted: store.interruptedObjectiveRuns, maxHeight: nil) { request in
                    demo.prompt = request
                    runLive()
                }
            }
        } else {
            FlowEmptyState(title: "No evidence in simulated mode",
                           message: "Simulated runs send nothing to your machines, so nothing is verified. Switch to live to collect evidence.",
                           systemImage: FleetTheme.Status.simulated.systemImage)
        }
    }

    private var promptComposer: some View {
        let projectName = URL(fileURLWithPath: store.projectFolderPath).lastPathComponent
        return VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: promptBinding)
                    .workspaceFont(.body)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, FleetTheme.Spacing.xs)
                    .padding(.vertical, FleetTheme.Spacing.s)
                    .accessibilityLabel("Prompt")
                    .help("Describe the objective. Press ⌘↩ to run.")
                if demo.prompt.isEmpty {
                    Text("Describe what to build, fix, or optimize in \(projectName)…")
                        .workspaceFont(.body)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, FleetTheme.Spacing.s + 1)
                        .padding(.vertical, FleetTheme.Spacing.s)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: FleetTheme.Radius.control).fill(FleetTheme.Surface.raised))
            .overlay(RoundedRectangle(cornerRadius: FleetTheme.Radius.control).strokeBorder(FleetTheme.Surface.border))
            ViewThatFits(in: .horizontal) {
                composerControls(projectName: projectName, compact: false)
                composerControls(projectName: projectName, compact: true)
            }
        }
        .padding(.horizontal, FleetTheme.Spacing.m)
        .padding(.vertical, FleetTheme.Spacing.s)
    }

    private func composerControls(projectName: String, compact: Bool) -> some View {
        HStack(spacing: FleetTheme.Spacing.s) {
            Button { store.promptForProjectFolder() } label: {
                adaptiveLabel(projectName, systemImage: "folder.fill", compact: compact)
            }
            .help("Project folder: \(store.projectFolderPath). Click to choose another.")
            .accessibilityLabel("Project folder \(projectName)")

            Menu {
                ForEach(store.projectContext?.branches ?? []) { br in
                    Button {
                        store.selectedTargetBranch = br.name
                    } label: {
                        Text("\(br.name == store.selectedTargetBranch ? "✓ " : "")\(br.name)\(br.isCurrent ? " (HEAD)" : "")")
                    }
                }
                Divider()
                Button("Manage Branches & Prompts…") { store.showBranchesPopover = true }
                Button("Open Git Workspace") { store.selection = .gitOperations }
            } label: {
                Label(store.selectedTargetBranch, systemImage: "arrow.triangle.branch")
                    .workspaceFont(.mono)
                    .lineLimit(1)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Target branch for this prompt")
            .accessibilityLabel("Target branch \(store.selectedTargetBranch)")

            Button { showPlannerPicker = true } label: {
                Label(compact ? (planner?.model ?? "Planner…") : (planner?.label ?? "Choose Planner…"), systemImage: "cpu")
                    .workspaceFont(.mono)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .disabled(agentRun.isRunning)
            .help("Planner: the model that breaks the prompt into subtasks")
            .accessibilityLabel("Planner \(planner?.label ?? "not chosen")")

            Button { showPatternLibrary = true } label: {
                adaptiveLabel(selectedOrchestrationPattern.patternCode, systemImage: "square.grid.3x3.topleft.filled", compact: compact)
            }
            .help("Open Orchestration Pattern Library (Patterns 00–10)")
            .sheet(isPresented: $showPatternLibrary) {
                OrchestrationPatternLibrarySheet(selectedPattern: $selectedOrchestrationPattern)
            }

            Button { store.showPromptComposer = true } label: {
                adaptiveLabel("Craft with AI", systemImage: "sparkles", compact: compact)
            }
            .help("Open the prompt composer to draft this prompt with AI")
            .accessibilityLabel("Craft with AI")

            if liveMode {
                Toggle("Review plan", isOn: Binding(get: { live.reviewPlan }, set: { live.reviewPlan = $0 }))
                    .toggleStyle(.checkbox)
                    .help("Pause after planning so you can review and reassign the plan")
            }

            if !store.changedProjectFiles.isEmpty {
                Menu {
                    Button("Commit \(store.changedProjectFiles.count) Changed File(s)") {
                        Task { await store.commitProjectChanges(push: false) }
                    }
                    Button("Commit & Push") {
                        Task { await store.commitProjectChanges(push: true) }
                    }
                    Button("Merge All Branches & Commit") {
                        Task { await store.mergeAllBranchesAndCommit(push: false) }
                    }
                } label: {
                    Label("Commit (\(store.changedProjectFiles.count))", systemImage: "checkmark.circle.badge.plus")
                } primaryAction: {
                    Task { await store.commitProjectChanges(push: false) }
                }
                .fixedSize()
                .disabled(store.isRunningGitQuickAction)
                .help("Commit the \(store.changedProjectFiles.count) changed file(s) in the project")
            }

            if !compact, let gitMsg = store.lastGitActionMessage {
                Text(gitMsg)
                    .workspaceFont(.metadata)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(gitMsg)
            }
            Spacer(minLength: 0)
        }
        .controlSize(.small)
        .workspaceFont(.secondary)
    }

    @ViewBuilder private func adaptiveLabel(_ title: String, systemImage: String, compact: Bool) -> some View {
        if compact {
            Label(title, systemImage: systemImage).labelStyle(.iconOnly)
        } else {
            Label(title, systemImage: systemImage).lineLimit(1)
        }
    }

    // MARK: Run control

    private func startRun() {
        if liveMode {
            runLive()
        } else {
            startSimulation()
        }
    }

    private func stopRun() {
        if liveMode {
            live.stop()
            refreshPreview(keepResults: true)
        } else {
            demo.stop()
        }
    }

    private func startSimulation() {
        selectedNode = nil
        store.flowViewport.offsets = [:]
        let pool = planner.map { [($0.model, $0.host)] } ?? []
        demo.start(pool: pool + fleetPool.filter { $0.model != planner?.model || $0.host != planner?.host })
    }

    private func runLive(
        explicitIntent: TypedExecutionIntent? = nil,
        explicitUIAction: ExplicitUIExecutionAction? = nil,
        remediationTasks: [StructuredRemediationTask] = [],
        originalReviewPromptProvenance: OriginalReviewPromptProvenance? = nil
    ) {
        guard store.allowsNewProjectExecution else {
            store.commandMessage = CommandMessage(kind: .error, text: "Project switch in progress; wait for project context activation before starting an execution.")
            return
        }
        guard let planner else { showPlannerPicker = true; return }
        selectedNode = nil
        store.flowViewport.offsets = store.flowViewport.offsets.filter { $0.key == FlowLayout.pumpID }
        store.recordPromptOnBranch(prompt: demo.prompt, branch: store.selectedTargetBranch, status: "Running", machines: workerPool.map(\.host))
        live.isHostOnlineProvider = { [weak store] hostID in
            guard let store else { return true }
            // Unified resource state first, so Flow never dispatches to what the Resources page shows offline.
            if let st = store.resources.state(forHost: hostID)?.status, st != .unknown {
                return st.acceptsNewWork || st == .degraded
            }
            if let hs = store.state.hosts[hostID] {
                return hs.reachability.isOnline
            }
            return true
        }
        live.resourceGate = ResourceExecutionGate(center: store.resources, projectID: store.projectFolderPath,
                                                  learning: { [weak store] rec in store?.recordResourceOutcome(rec) })
        live.pinnedGitContext = PinnedExecutionGitContext(
            projectPath: store.projectFolderPath,
            repositoryName: URL(fileURLWithPath: store.projectFolderPath).lastPathComponent,
            executionBranch: store.selectedTargetBranch,
            worktreePath: store.projectFolderPath,
            baseCommitSHA: store.activeProjectIdentity?.currentCommitSHA ?? "HEAD",
            releaseTag: nil,
            isTaggedRelease: false
        )
        let promptToRun = demo.prompt
        let proj = store.projectFolderPath
        let branch = store.selectedTargetBranch
        Task {
            _ = await store.promptEvolution.ensureSession(projectID: proj, branchName: branch, initialPrompt: promptToRun)
        }
        let resolvedIdentity = store.activeProjectIdentity ?? (try? CanonicalProjectResolver.resolve(path: proj))
        let execContext = resolvedIdentity.map {
            ExecutionContext(identity: $0, originalObjective: promptToRun)
        }
        live.executionPattern = executionPattern
        live.selectedPattern = selectedOrchestrationPattern
        live.maxLoopIterations = maxLoopIterations
        live.budgetLedger = store.controlPlane.budgetLedger
        live.budgetLearningOptimizer = store.controlPlane.budgetLearningOptimizer
        live.registeredProjects = store.registeredProjects
        live.objectiveStore = store.objectiveStore
        live.diagnosticEngine = store.controlPlane.diagnosticReportEngine
        live.telemetryEngine = store.controlPlane.masterTelemetryEngine
        live.start(
            prompt: demo.prompt,
            planner: planner,
            workers: workerPool,
            projectPath: proj,
            executionContext: execContext,
            explicitIntent: explicitIntent,
            explicitUIAction: explicitUIAction,
            remediationTasks: remediationTasks,
            originalReviewPromptProvenance: originalReviewPromptProvenance
        )
    }

    private func refreshPreview(keepResults: Bool = false) {
        guard liveMode, !live.isRunning, live.stage == .idle, !keepResults else { return }
        live.preview(planner: planner, potentialMachines: potentialMachines)
    }

    private func setPlanner(_ w: FleetWorker?) {
        plannerChoice = w
        if liveMode, !live.isRunning { live.preview(planner: w, potentialMachines: potentialMachines) }
    }

    private var potentialMachines: [PotentialMachineBox] {
        var boxes: [PotentialMachineBox] = store.orderedHosts.map { cfg, hs in
            let memFrac = hs.metrics?.memoryUsedFraction
            let memText: String = if let t = hs.metrics?.memTotalBytes, let a = hs.metrics?.memAvailableBytes, t > 0 {
                "\(Format.bytes(t - a))/\(Format.bytes(t))"
            } else if let gb = cfg.memoryGB {
                "\(gb) GB"
            } else {
                ""
            }
            let gpuText = hs.metrics?.gpus.first?.utilizationPercent.map { "GPU \(Int($0))%" } ?? ""
            let topModel = hs.allModels.first(where: { $0.1.isLoaded })?.1.name ?? hs.allModels.first?.1.name ?? "no model"
            return PotentialMachineBox(
                id: cfg.id,
                name: cfg.name,
                modelLabel: "\(topModel) @ \(cfg.id)",
                memoryLabel: memText,
                memoryFraction: memFrac,
                gpuLabel: gpuText,
                spendLabel: "Local · $0.00"
            )
        }
        for (cfg, snap) in store.orderedCloudServices {
            boxes.append(PotentialMachineBox(
                id: "cloud-\(cfg.id)",
                name: cfg.displayName,
                modelLabel: snap?.discoveredModels.first(where: \.isActiveDefault)?.displayName ?? cfg.planName,
                memoryLabel: "Cloud",
                memoryFraction: nil,   // a plan has no memory; never show a budget fraction here
                gpuLabel: "",
                spendLabel: "Plan limits not exposed"
            ))
        }
        return boxes
    }

    // MARK: Models

    private var agentRun: any AgentRunModel { liveMode ? live : demo }

    private var chatModels: [FleetWorker] {
        WorkerPool.chatModels(store.orderedHosts, cloudServices: store.orderedCloudServices)
    }

    /// The chosen planner if it's still available, else the default pick.
    private var planner: FleetWorker? {
        let models = chatModels
        if let c = plannerChoice, let m = models.first(where: { $0.model == c.model && $0.host == c.host && $0.kind == c.kind }) {
            return m
        }
        return WorkerPool.defaultPlanner(models, localHost: store.config.hosts.first(where: \.isLocal)?.id)
    }

    private var workerPool: [FleetWorker] { WorkerPool.workers(chatModels, memoryGB: memoryByHost) }

    private var memoryByHost: [String: Int] {
        Dictionary(store.config.hosts.compactMap { h in h.memoryGB.map { (h.id, $0) } }, uniquingKeysWith: { a, _ in a })
    }

    /// (model, host) pairs from the fleet's inventory, loaded models first.
    private var fleetPool: [(model: String, host: String)] {
        var loaded: [(String, String)] = [], other: [(String, String)] = []
        for (cfg, hs) in store.orderedHosts where hs.reachability.isOnline {
            for (_, m) in hs.allModels {
                if m.isLoaded { loaded.append((m.name, cfg.id)) } else { other.append((m.name, cfg.id)) }
            }
        }
        return Array((loaded + other).prefix(8))
    }
}

// MARK: - Worker selection

enum WorkerPool {
    static let nonChat = ["embed", "rerank", "whisper", "clip", "bge-", "minilm", "tts", "text_encoder"]
    /// Models the planner picker suggests first: Gemini (agy), agentic, and Nemotron models.
    static let preferredPlanners = ["gemini-4-argon", "gemini-4-neon", "gemini-4-hydrogen", "gemini", "agentworld", "antigravity", "nemotron"]
    /// MacBook Pro (24 GB RAM) is reserved for control-plane orchestration when remote/cloud workers are available.
    static let enforceMacBookControlPlaneOnly = true

    /// Every chat-capable model on an online machine or available cloud CLI.
    @MainActor
    static func chatModels(_ hosts: [(HostConfig, HostState)], cloudServices: [(CloudServicePlanConfig, CloudServiceSnapshot?)] = []) -> [FleetWorker] {
        var out: [FleetWorker] = []
        for (cfg, snap) in cloudServices {
            let execPath = cfg.executablePath
            let models = snap?.discoveredModels ?? []
            for m in models {
                let safeCloudID = cfg.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "cloud"
                guard let cloudBaseURL = URL(string: "https://cloud.fleet.local/\(safeCloudID)") else { continue }
                out.append(FleetWorker(
                    model: m.id,
                    host: cfg.id,
                    kind: .openaiCompatible,
                    base: cloudBaseURL,
                    isLoaded: true,
                    sizeBytes: nil,
                    cloudProviderID: cfg.id,
                    cloudExecutablePath: execPath.isEmpty ? nil : execPath
                ))
            }
        }
        for (cfg, hs) in hosts where hs.reachability.isOnline {
            for (kind, m) in hs.allModels {
                let lower = m.name.lowercased()
                guard !nonChat.contains(where: lower.contains), lower != "transformer",
                      let rt = cfg.enabledRuntimes.first(where: { $0.kind == kind }),
                      let base = Endpoint.baseURL(host: cfg, runtime: rt, state: hs) else { continue }
                out.append(FleetWorker(model: m.name, host: cfg.id, kind: kind, base: base,
                                       isLoaded: m.isLoaded, sizeBytes: m.sizeBytes))
            }
        }
        return out
    }

    static func byHost(_ models: [FleetWorker]) -> [(host: String, models: [FleetWorker])] {
        var order: [String] = []
        var groups: [String: [FleetWorker]] = [:]
        for m in models {
            if groups[m.host] == nil { order.append(m.host) }
            groups[m.host, default: []].append(m)
        }
        return order.map { h in (h, groups[h]!.sorted { rank($0) < rank($1) }) }
    }

    /// Lower is better: loaded first, then suggested planners, then name.
    static func rank(_ w: FleetWorker) -> (Int, Int, String) {
        let lower = w.model.lowercased()
        return (w.isLoaded ? 0 : 1, preferredPlanners.contains(where: lower.contains) ? 0 : 1, lower)
    }

    static func isSuggested(_ w: FleetWorker) -> Bool {
        let lower = w.model.lowercased()
        return preferredPlanners.contains(where: lower.contains)
    }

    /// Default planner: selects highest-capability eligible remote/cloud worker without
    /// unconditional Gemini or local MacBook control-plane defaults.
    static func defaultPlanner(_ models: [FleetWorker], localHost: String?) -> FleetWorker? {
        let eligible = models.filter { w in
            let lowerHost = w.host.lowercased()
            let isLocalControlPlane = lowerHost.contains("macbook") || (localHost != nil && w.host == localHost && !w.isCloud)
            return !isLocalControlPlane || w.isCloud
        }
        return eligible.max { capabilityScore($0) < capabilityScore($1) }
    }

    static func estimatedSizeBytes(for w: FleetWorker) -> Int64 {
        if let s = w.sizeBytes { return s }
        let m = w.model.lowercased()
        let gb: Int64 = if m.contains("120b") { 65 }
            else if m.contains("70b") || m.contains("72b") { 42 }
            else if m.contains("35b") || m.contains("32b") || m.contains("30b") { 20 }
            else if m.contains("26b") || m.contains("24b") || m.contains("20b") { 15 }
            else if m.contains("14b") || m.contains("13b") { 9 }
            else if m.contains("7b") || m.contains("8b") || m.contains("9b") { 5 }
            else { 6 }
        return gb * 1_000_000_000
    }

    static func capabilityScore(_ w: FleetWorker) -> Int {
        var score = w.isLoaded ? 40 : 0
        let m = w.model.lowercased()
        if w.kind == .lmstudio { score += 25 }
        if m.contains("qwen3-coder-next") || m.contains("nemotron-3.5") || m.contains("qwen3-30b-a3b") { score += 50 }
        else if m.contains("gpt-oss-120b") { score += 35 } // Reserved for L4 arbitration rather than default routine boost
        else if m.contains("qwen3.6:35b") || m.contains("qwen3-coder:30b") || m.contains("qwen-agentworld") || m.contains("nemotron-3-nano") { score += 45 }
        else if m.contains("llama-3.3-70b") || m.contains("20b") || m.contains("26b") || m.contains("24b") { score += 30 }
        else if m.contains("7b") || m.contains("8b") || m.contains("9b") { score += 10 }
        else if m.contains("3b") || m.contains("1b") || m.contains("2b") || m.contains("llama3.2:latest") { score -= 15 }
        return score
    }

    private static func hostPriority(_ host: String, kind: RuntimeKind, isCloud: Bool) -> Int {
        if isCloud { return 90 }
        let h = host.lowercased()
        if h == "dgx" && kind == .lmstudio { return 1 }
        if h == "jetson" { return 2 }
        if h == "dgx" { return 3 }
        if h == "rtx" { return 4 }
        if h == "studio" { return 5 }
        if h == "gb10" { return 6 }
        if h == "legion" { return 7 }
        if h == "macbook" { return 50 }
        return 20
    }

    /// Parallel workers: prioritizes dedicated physical GPU nodes (DGX LM Studio, Jetson, DGX Ollama, RTX, Studio)
    /// ahead of MacBook Pro and cloud CLI fallbacks. High-memory hosts (>=64GB) get independent slots per runtime
    /// and select their highest-capability fitting model when idle.
    static func workers(_ models: [FleetWorker], memoryGB: [String: Int]) -> [FleetWorker] {
        let hasRemoteOrCloud = models.contains { !$0.host.lowercased().contains("macbook") }
        let eligibleModels = (enforceMacBookControlPlaneOnly && hasRemoteOrCloud)
            ? models.filter { !$0.host.lowercased().contains("macbook") }
            : models
        var slots: [(priority: Int, list: [FleetWorker])] = []
        for (host, list) in byHost(eligibleModels) {
            let isCloud = list.first?.isCloud ?? false
            let hostMem = memoryGB[host] ?? 0
            let isHighMem = hostMem >= 64
            let runtimeGroups: [(RuntimeKind, [FleetWorker])] = if !isCloud && isHighMem {
                Dictionary(grouping: list, by: \.kind)
                    .sorted { $0.key.rawValue < $1.key.rawValue }
                    .map { ($0.key, $0.value) }
            } else {
                [(list.first?.kind ?? .ollama, list)]
            }

            for (kind, group) in runtimeGroups {
                let loaded = group.filter(\.isLoaded).sorted { capabilityScore($0) > capabilityScore($1) }
                let prio = hostPriority(host, kind: kind, isCloud: isCloud)
                if !loaded.isEmpty {
                    slots.append((prio, loaded))
                    continue
                }
                let limit = memoryGB[host].map { Int64($0) * 1_000_000_000 * 6 / 10 }
                let fits = group.filter { m in
                    let est = estimatedSizeBytes(for: m)
                    return limit.map { est <= $0 } ?? true
                }
                if let best = fits.max(by: { capabilityScore($0) < capabilityScore($1) }) {
                    slots.append((prio, [best]))
                } else if let fallback = group.max(by: { capabilityScore($0) < capabilityScore($1) }) {
                    slots.append((prio, [fallback]))
                }
            }
        }
        slots.sort { $0.priority < $1.priority }
        var out: [FleetWorker] = []
        var round = 0
        while out.count < 8, slots.contains(where: { round < $0.list.count }) {
            for slot in slots where round < slot.list.count && out.count < 8 {
                out.append(slot.list[round])
            }
            round += 1
        }
        return out
    }
}

// MARK: - Planner picker (popover on the Prompt pump)

struct PlannerPicker: View {
    var models: [FleetWorker]
    @Binding var selection: FleetWorker?
    @Binding var reviewPlan: Bool
    var isRunning: Bool
    @State private var host: String?
    @State private var filter = ""

    var body: some View {
        let groups = WorkerPool.byHost(models)
        let activeHost = host ?? selection?.host ?? groups.first?.host
        VStack(alignment: .leading, spacing: 10) {
            Text("Who breaks down the prompt?").workspaceFont(.headline)
            Text("The planner splits your prompt into subtasks. Workers on other machines then run them in parallel.")
                .workspaceFont(.secondary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if groups.isEmpty {
                Text("No online machine has a chat model. Refresh the fleet, or start a runtime.")
                    .workspaceFont(.body).foregroundStyle(.secondary)
            } else {
                Picker("Machine", selection: Binding(get: { activeHost ?? "" }, set: { host = $0 })) {
                    ForEach(groups, id: \.host) { g in
                        Text("\(g.host)  (\(g.models.count))").tag(g.host)
                    }
                }
                TextField("Filter models", text: $filter).textFieldStyle(.roundedBorder)
                let list = (groups.first { $0.host == activeHost }?.models ?? [])
                    .filter { filter.isEmpty || $0.model.localizedCaseInsensitiveContains(filter) }
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(list, id: \.self) { w in row(w) }
                    }
                }
                .frame(height: min(300, CGFloat(max(list.count, 1)) * 34))
            }
            Divider()
            Toggle("Pause to review the plan before running it", isOn: $reviewPlan).workspaceFont(.secondary)
        }
        .padding(16)
        .frame(width: 360)
        .environment(\.colorScheme, .dark)
    }

    private func row(_ w: FleetWorker) -> some View {
        let selected = w == selection
        return Button { selection = w } label: {
            HStack(spacing: 8) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? FleetTheme.Status.running.color : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(w.model).workspaceFont(.monoSmall).lineLimit(1)
                    HStack(spacing: 6) {
                        Text(w.kind.displayName)
                        if let s = w.sizeBytes { Text(ByteCountFormatter.string(fromByteCount: s, countStyle: .file)) }
                    }
                    .workspaceFont(.metadata).foregroundStyle(.secondary)
                }
                Spacer()
                if WorkerPool.isSuggested(w) {
                    Text("agentic").workspaceFont(.metadata)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(FleetTheme.Status.simulated.color.opacity(0.3)))
                }
                if w.isLoaded {
                    Label("loaded", systemImage: "memorychip").workspaceFont(.metadata).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(selected ? FleetTheme.Surface.border : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(w.model) on \(w.host)\(w.isLoaded ? ", loaded" : "")")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
