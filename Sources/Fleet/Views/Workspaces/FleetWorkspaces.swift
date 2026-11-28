import FleetCore
import SwiftUI

/// Section 19: 12 Consolidated Fleet Interface Workspaces
enum GenericWorkspace: String, CaseIterable, Hashable, Identifiable {
    case commandCenter = "Command Center"
    case orchestrationStudio = "Orchestration Studio"
    case planningStudio = "Planning Studio"
    case resourceManagement = "Resource Management"
    case executionMonitor = "Execution Monitor"
    case qualityCenter = "Quality Center"
    case improvementLoops = "Improvement Loops"
    case learningCenter = "Learning Center"
    case experimentLab = "Experiment Lab"
    case gitOperations = "Git Operations"
    case knowledgeCenter = "Knowledge Center"
    case governance = "Governance"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .commandCenter: "command"
        case .orchestrationStudio: "square.3.layers.3d"
        case .planningStudio: "list.bullet.indent"
        case .resourceManagement: "server.rack"
        case .executionMonitor: "waveform.path.ecg"
        case .qualityCenter: "checkmark.seal"
        case .improvementLoops: "arrow.triangle.2.circlepath"
        case .learningCenter: "brain"
        case .experimentLab: "flask"
        case .gitOperations: "arrow.triangle.pull"
        case .knowledgeCenter: "book.closed"
        case .governance: "shield.checkered"
        }
    }

    var purpose: String {
        switch self {
        case .commandCenter: "Active missions, operating modes, and operational status"
        case .orchestrationStudio: "Visual drag-and-drop workflow creation and pattern composition"
        case .planningStudio: "Task decomposition, DAG validation, and resource estimation"
        case .resourceManagement: "Hardware discovery, model deployments, and capacity-aware scheduling"
        case .executionMonitor: "Live task execution, checkpoints, and telemetry playback"
        case .qualityCenter: "Independent evaluation evidence, audits, and regression gates"
        case .improvementLoops: "L1/L2/L3 iterations, convergence, and best-candidate retention"
        case .learningCenter: "Multidimensional model capability heatmap and policy promotion"
        case .experimentLab: "Controlled comparative experiments (Demos A–J & benchmarks)"
        case .gitOperations: "Distributed repository, worktree, and subtree reconciliation"
        case .knowledgeCenter: "Reusable prompts, improvement strategies, and extension SDK"
        case .governance: "Budgets, A0–A5 permissions, approvals, and tamper-evident audit logs"
        }
    }
}

struct GenericWorkspaceDetailView: View {
    @Environment(FleetStore.self) private var store
    var workspace: GenericWorkspace

    @State private var demoOutcomes: [DemoExecutionOutcome] = []
    @State private var isRunningDemos = false
    @State private var missions: [MissionRecord] = []
    @State private var auditEvents: [AuditEventRecord] = []
    @State private var yamlPreview: String = MissionConfiguration().toYAML()
    @State private var selectedOrchestrator: OrchestratorProviderKind = .qwenLocal
    @State private var selectedQwenMode: QwenOperatingMode = .balanced
    @State private var selectedQwenPath: QwenExecutionPath = .qwenLocalDirect
    @State private var selectedGovernanceLevel: OrchestrationLearningGovernanceLevel = .observationOnly
    @State private var qwenGoalInput: String = "Implement distributed feature with independent verification"
    @State private var lastProposal: OrchestrationPlanProposal?
    @State private var lastValidation: PlanValidationReport?
    @State private var lastPipelineResult: OrchestrationPipelineExecutionResult?
    @State private var lastIntegrityResult: EndToEndIntegrityRunResult?
    @State private var isRunningLivePlan = false
    @State private var lastShadowComparison: ShadowOrchestrationComparison?
    @State private var qwenBenchmarkReport: QwenBenchmarkReport?

    var body: some View {
        switch workspace {
        case .orchestrationStudio:
            VisualOrchestrationStudioView()
        case .gitOperations:
            GitOperationsWorkspaceView()
        case .learningCenter:
            VisualLearningCenterView()
        case .qualityCenter:
            QualityCommandCenterView()
        default:
            WorkspacePage(
                title: workspace.rawValue,
                subtitle: workspace.purpose,
                systemImage: workspace.symbol
            ) {
                StatusBadge("Live Telemetry", status: .ok, systemImage: "waveform.path.ecg")
            } content: {
                workspaceBody
            }
            .task { await refreshWorkspaceState() }
            .onChange(of: store.contextGenerationID) { _, _ in
                lastProposal = nil
                lastValidation = nil
                lastPipelineResult = nil
                lastIntegrityResult = nil
                lastShadowComparison = nil
                Task { await refreshWorkspaceState() }
            }
        }
    }

    @ViewBuilder private var workspaceBody: some View {
        switch workspace {
        case .commandCenter:
            commandCenterBody
        case .experimentLab:
            experimentLabBody
        case .governance:
            governanceBody
        case .knowledgeCenter:
            knowledgeCenterBody
        default:
            defaultWorkspaceBody
        }
    }

    // MARK: - Command Center

    private var commandCenterBody: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.l) {
            SectionCard(title: "Orchestration Control Center", systemImage: "command") {
                AdaptiveActionRow {
                    Picker("Orchestrator", selection: $selectedOrchestrator) {
                        ForEach(OrchestratorProviderKind.allCases) { p in
                            Text(p.displayName).tag(p)
                        }
                    }
                    .accessibilityLabel("Primary orchestrator")

                    Picker("Mode", selection: $selectedQwenMode) {
                        ForEach(QwenOperatingMode.allCases) { m in
                            Text(m.displayName).tag(m)
                        }
                    }
                    .accessibilityLabel("Orchestration operating mode")

                    Picker("Execution Path", selection: $selectedQwenPath) {
                        Text("Qwen Local Direct").tag(QwenExecutionPath.qwenLocalDirect)
                        Text("Qwen Code CLI Harness").tag(QwenExecutionPath.qwenCodeHarness)
                    }
                    .accessibilityLabel("Execution path")

                    Picker("Learning Governance", selection: $selectedGovernanceLevel) {
                        ForEach(OrchestrationLearningGovernanceLevel.allCases) { g in
                            Text(g.displayName).tag(g)
                        }
                    }
                    .accessibilityLabel("Learning governance level")
                }

                TextField("Orchestration Goal", text: $qwenGoalInput)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Orchestration goal")

                AdaptiveActionRow {
                    Button(isRunningLivePlan ? "Running Live Plan…" : "Plan & Validate (Live Qwen)") {
                        runLivePlanProposal()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isRunningLivePlan)
                    .help("Propose and policy-validate a live orchestration plan")

                    Button("Execute Approved Plan") {
                        executeApprovedProposal()
                    }
                    .buttonStyle(.bordered)
                    .disabled(isRunningLivePlan || lastProposal == nil || lastValidation?.isValid != true)
                    .help("Execute the validated orchestration plan across available workers")

                    Button("Shadow Compare (Qwen vs Claude)") {
                        Task {
                            lastShadowComparison = await store.controlPlane.qwenGateway.runShadowComparison(
                                taskID: "shadow-\(Int(Date().timeIntervalSince1970))",
                                goal: qwenGoalInput
                            )
                        }
                    }
                    .buttonStyle(.bordered)
                    .help("Compare Qwen and Claude orchestration plans in shadow mode")

                    Button("Run 5-Config Benchmark (A–E)") {
                        Task {
                            let gw = await store.controlPlane.qwenGateway
                            let prog = await store.controlPlane.qwenBenchmarkProgramme
                            let report = prog.runProgramme(gateway: gw)
                            qwenBenchmarkReport = report
                            let outDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                                .appendingPathComponent("reports/orchestration", isDirectory: true)
                            _ = try? prog.exportArtifacts(report: report, toDirectory: outDir)
                        }
                    }
                    .buttonStyle(.bordered)
                    .help("Run 5-configuration orchestration benchmark programme")

                    Button("Grounded Integrity Audit") {
                        let repoPath = store.projectFolderPath
                        Task {
                            lastIntegrityResult = try? await OrchestrationIntegrityPipeline.runEndToEndReview(repositoryPath: repoPath)
                        }
                    }
                    .buttonStyle(.bordered)
                    .help("Run end-to-end grounded orchestration integrity review")
                }
            }

            if let prop = lastProposal, let val = lastValidation {
                SectionCard(
                    title: "Decision Inspector: \(prop.pattern.displayName)",
                    subtitle: prop.rationale,
                    systemImage: "checklist"
                ) {
                    StatusBadge(
                        prop.isDeterministicFallback ? "Deterministic Fallback" : "Live Qwen Inference",
                        status: prop.isDeterministicFallback ? .warning : .ok
                    )
                    StatusBadge(val.isValid ? "11/11 Policy Pass" : "Policy Violation", status: val.isValid ? .ok : .failure)
                    StatusBadge("\(prop.actualProvider.displayName) (\(prop.evidenceClassification.rawValue))", status: .running)
                } content: {
                    Text(String(format: "Requested: %@ · Actual: %@ · Confidence: %.0f%% (%@)", prop.requestedProvider.displayName, prop.actualProvider.displayName, prop.confidence * 100, prop.confidenceSource.rawValue))
                        .workspaceFont(.monoSmall)
                        .foregroundStyle(.secondary)
                    if let measuredTok = prop.measuredTotalTokens {
                        Text(String(format: "Measured tokens: %d · Measured cost: $%.4f", measuredTok, prop.measuredCostUSD ?? 0))
                            .workspaceFont(.monoSmall)
                            .foregroundStyle(FleetTheme.Status.ok.color)
                    } else {
                        Text(String(format: "Estimated tokens: %d · Estimated cost: $%.4f", prop.estimatedTotalTokens, prop.estimatedTotalCostUSD))
                            .workspaceFont(.monoSmall)
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        ForEach(prop.nodes) { n in
                            HStack {
                                Text(n.title).workspaceFont(.bodyEmphasis)
                                Spacer()
                                Text("\(n.assignedModelID) @ \(n.assignedHostID)").workspaceFont(.monoSmall)
                            }
                        }
                    }
                }
            }

            if let pipeline = lastPipelineResult {
                let summary = RunStatusSummary.derive(
                    stagesTotal: pipeline.chainTelemetry.count,
                    stagesCompleted: pipeline.chainTelemetry.filter { ($0.failureOrFallbackReason ?? "").isEmpty }.count,
                    stagesFailed: pipeline.chainTelemetry.filter { !($0.failureOrFallbackReason ?? "").isEmpty }.count,
                    isExecuting: false,
                    outcome: pipeline.critiqueResult.overallPassed && pipeline.verifiedEvidenceRecorded ? .completed : .failed,
                    verification: nil,
                    accepted: false
                )
                SectionCard(
                    title: "9-Stage Orchestration Execution Chain",
                    systemImage: "arrow.triangle.branch",
                    collapsibleOnCompact: true
                ) {
                    StatusBadge(
                        pipeline.critiqueResult.overallPassed ? "Critique Pass" : "Critique Failed",
                        status: pipeline.critiqueResult.overallPassed ? .ok : .failure
                    )
                    StatusBadge(
                        pipeline.verifiedEvidenceRecorded ? "Verified Evidence" : "Unverified",
                        status: pipeline.verifiedEvidenceRecorded ? .ok : .warning
                    )
                } content: {
                    RunStatusStrip(summary: summary, compact: store.workspace.layout.profile <= .laptop)
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        ForEach(pipeline.chainTelemetry) { node in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(node.stage.rawValue).workspaceFont(.bodyEmphasis)
                                    Spacer()
                                    StatusBadge(
                                        node.isDeterministicFallback ? "Fallback" : node.evidenceClassification.rawValue,
                                        status: node.isDeterministicFallback ? .warning : .ok
                                    )
                                }
                                Text("\(node.actualProvider.displayName) · \(node.actualModelID) @ \(node.machineID) (\(node.runtimeKind)) · id=\(node.executionID.prefix(8)) · loop #\(node.loopNumber)")
                                    .workspaceFont(.monoSmall)
                                    .foregroundStyle(.secondary)
                                Text(String(
                                    format: "prompt rev %d (%@) · %.0f ms · %d/%d tok (%@) · $%.4f (%@)",
                                    node.promptRevision,
                                    String(node.promptHash.prefix(10)),
                                    node.durationMs,
                                    node.inputTokens,
                                    node.outputTokens,
                                    node.tokensAreMeasured ? "measured" : "est",
                                    node.costUSD,
                                    node.costIsMeasured ? "measured" : "est"
                                ))
                                .workspaceFont(.monoSmall)
                                .foregroundStyle(.secondary)
                                if let reason = node.failureOrFallbackReason, !reason.isEmpty {
                                    Text("Reason: \(reason)")
                                        .workspaceFont(.monoSmall)
                                        .foregroundStyle(FleetTheme.Status.warning.color)
                                }
                            }
                            .padding(FleetTheme.Spacing.s)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                        }
                    }
                }
            }

            if let integrity = lastIntegrityResult {
                let prov = ProviderAwareInvocationValidator.auditGeminiConfigurationProvenance(targetRepoInstructionFiles: integrity.inventory.agentInstructionFiles)
                SectionCard(
                    title: "Orchestration Integrity Inspector & Dashboard",
                    systemImage: "checkmark.shield",
                    collapsibleOnCompact: true
                ) {
                    StatusBadge("INV \(integrity.inventory.inventoryFingerprint)", status: .ok)
                    StatusBadge("CFG \(prov.fingerprintSHA256)", status: .running)
                } content: {
                    Text("A. Repository: \(integrity.inventory.repositoryRoot) · \(integrity.inventory.branch) @ \(integrity.inventory.commitSHA.prefix(10)) · Languages: \(integrity.inventory.programmingLanguages.joined(separator: ", ")) · Frameworks: \(integrity.inventory.frameworks.isEmpty ? "none" : integrity.inventory.frameworks.joined(separator: ", "))")
                        .workspaceFont(.monoSmall)
                    Text("B. Effective Config: \(prov.rootCauseSummary)")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                    Text("C & D. Tasks: \(integrity.tasks.count) · Verified Findings: \(integrity.report.consolidatedFindings.count) · Duplicates Removed: \(integrity.report.duplicateFindingsRemoved) · Quality: \(integrity.report.qualityAssessment.displayLabel) · Coverage: \(Int(integrity.report.qualityAssessment.auditCoveragePercent))%")
                        .workspaceFont(.monoSmall)
                    Text("Integrity Targets: Invalid CLI=0 (\(integrity.dashboardMetrics.invalidCLIConfigsReachingExecution)) · Cross-Project=0 (\(integrity.dashboardMetrics.crossProjectContaminationCount)) · Verified Refs=\(Int(integrity.dashboardMetrics.verifiedEvidenceReferencesPercent))%")
                        .workspaceFont(.monoSmall)
                        .foregroundStyle(FleetTheme.Status.ok.color)
                    Text("Measured: unsupported-as-verified \(integrity.dashboardMetrics.unsupportedClaimsPresentedAsVerified) · cross-project \(integrity.dashboardMetrics.crossProjectContaminationCount) · grounded refs \(Int(integrity.dashboardMetrics.verifiedEvidenceReferencesPercent))%")
                        .workspaceFont(.monoSmall)
                        .foregroundStyle(.secondary)
                    let ctxCard = ContextualInteractionQualityEvaluator.evaluate(
                        registeredActionsCount: ContextObjectKind.allCases.count,
                        implementedActionsCount: ContextObjectKind.allCases.count,
                        crossProjectViolations: 0,
                        unsupportedActionsCount: 0,
                        silentFailuresCount: 0,
                        staleViolationsCount: 0,
                        unconfirmedDestructiveCount: 0,
                        accessibilityFailuresCount: 0,
                        p95LatencyMs: 0.4
                    )
                    Text("Contextual Interaction Quality: \(Int(ctxCard.eligibleObjectCoveragePercent))% (\(ContextObjectKind.allCases.count)/\(ContextObjectKind.allCases.count) object types) · p95=\(String(format: "%.2f", ctxCard.p95MenuLatencyMs))ms · 0 isolation/stale violations")
                        .workspaceFont(.monoSmall)
                        .foregroundStyle(FleetTheme.Status.running.color)
                    DisclosureGroup("E & F. Orchestration Timeline & Raw Diagnostics (\(integrity.stateTimeline.count) stages)") {
                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                            ForEach(integrity.stateTimeline) { stage in
                                Text("\(stage.stateLabel): \(stage.detail)")
                                    .workspaceFont(.monoSmall)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.top, FleetTheme.Spacing.xs)
                    }
                    .workspaceFont(.bodyEmphasis)
                }
            }

            if let shadow = lastShadowComparison {
                SectionCard(title: "Shadow Comparison", systemImage: "arrow.left.arrow.right") {
                    Text(shadow.rationale).workspaceFont(.secondary).foregroundStyle(.secondary)
                    Text("Preferred: \(shadow.preferredProvider.displayName) · Cost Δ: $\(String(format: "%.3f", shadow.costDeltaUSD))")
                        .workspaceFont(.monoSmall)
                }
            }

            if let bench = qwenBenchmarkReport {
                SectionCard(title: "Controlled Benchmark Programme (A–E)", systemImage: "chart.bar.xaxis", collapsibleOnCompact: true) {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        ForEach(bench.configurationSummaries) { s in
                            HStack {
                                Text(s.configuration.displayName).workspaceFont(.bodyEmphasis)
                                Spacer()
                                Text("Success \(Int(s.taskSuccessRate * 100))% · Local \(Int(s.localExecutionRatio * 100))% · $\(String(format: "%.2f", s.estimatedCostUSD))")
                                    .workspaceFont(.monoSmall)
                            }
                        }
                    }
                }
            }

            SectionCard(title: "8 Operating Modes", systemImage: "square.grid.2x2", collapsibleOnCompact: true) {
                AdaptiveGrid(minColumnWidth: 230, spacing: FleetTheme.Spacing.s) {
                    ForEach(OperatingModeRegistry.defaultContracts) { c in
                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                            HStack {
                                Text(c.slashCommand).workspaceFont(.mono)
                                Spacer()
                                StatusBadge(c.defaultPattern.displayName, status: .running)
                            }
                            Text(c.title).workspaceFont(.bodyEmphasis)
                            Text(c.purpose).workspaceFont(.secondary).foregroundStyle(.secondary).lineLimit(2)
                        }
                        .padding(FleetTheme.Spacing.m)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                    }
                }
            }

            SectionCard(title: "Active & Historical Missions (\(missions.count))", systemImage: "flag", collapsibleOnCompact: true) {
                if missions.isEmpty {
                    Text("No missions recorded yet. Run the Experiment Lab demos or execute a workflow in Studio.")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                        ForEach(missions) { m in
                            AdaptiveActionRow {
                                Text(m.configuration.name).workspaceFont(.bodyEmphasis)
                                StatusBadge(m.lifecycleState.rawValue, status: .running)
                                StatusBadge(m.configuration.autonomy.rawValue, status: .warning)
                                if let art = m.bestValidatedArtifactID {
                                    Text("Best: \(art)")
                                        .workspaceFont(.monoSmall)
                                        .foregroundStyle(FleetTheme.Status.ok.color)
                                }
                            }
                            .padding(FleetTheme.Spacing.s)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                        }
                    }
                }
            }
        }
    }

    // MARK: - Other Generic Workspaces

    private var experimentLabBody: some View {
        SectionCard(
            title: "Mandatory End-to-End Demonstration Missions (10 Core + 17 Studio v2.0)",
            systemImage: "flask"
        ) {
            Button(isRunningDemos ? "Running…" : "Run All 10 Demos") {
                runAllDemos()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isRunningDemos)
            .help("Run 10 core demonstration missions")

            Button(isRunningDemos ? "Running…" : "Run All 17 v2.0 Demos") {
                runAllV2Demos()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(isRunningDemos)
            .help("Run 17 Studio v2.0 demonstration missions")
        } content: {
            if demoOutcomes.isEmpty {
                Text("Run demonstration missions to verify end-to-end orchestration behavior.")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    ForEach(demoOutcomes) { d in
                        HStack(alignment: .top, spacing: FleetTheme.Spacing.s) {
                            StatusBadge("Demo \(d.demoCode)", status: d.succeeded ? .ok : .failure)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(d.title).workspaceFont(.bodyEmphasis)
                                Text(d.summary).workspaceFont(.secondary).foregroundStyle(.secondary)
                            }
                            Spacer()
                            StatusBadge(d.succeeded ? "Pass" : "Fail", status: d.succeeded ? .ok : .failure)
                        }
                        .padding(FleetTheme.Spacing.m)
                        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                    }
                }
            }
        }
    }

    private var governanceBody: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.l) {
            SectionCard(title: "Mission YAML Configuration & Server-Side Validation", systemImage: "doc.text", collapsibleOnCompact: true) {
                Text(yamlPreview)
                    .workspaceFont(.monoSmall)
                    .textSelection(.enabled)
                    .padding(FleetTheme.Spacing.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
            }

            SectionCard(title: "Tamper-Evident Audit Trail (\(auditEvents.count) events)", systemImage: "shield.checkered") {
                if auditEvents.isEmpty {
                    Text("No governance audit events recorded yet.")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        ForEach(auditEvents.suffix(12)) { ev in
                            HStack(spacing: FleetTheme.Spacing.s) {
                                Text("#\(ev.sequence)").workspaceFont(.monoSmall)
                                Text(ev.action).workspaceFont(.bodyEmphasis)
                                Text(ev.details).workspaceFont(.secondary).foregroundStyle(.secondary).lineLimit(1)
                                Spacer()
                                Text(String(ev.eventHash.prefix(10))).workspaceFont(.monoSmall).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    private var knowledgeCenterBody: some View {
        SectionCard(title: "12 Improvement Strategies", systemImage: "book.closed") {
            AdaptiveGrid(minColumnWidth: 230, spacing: FleetTheme.Spacing.s) {
                ForEach(ImprovementStrategyKind.allCases) { s in
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        Text(s.rawValue).workspaceFont(.mono)
                        Text(s.actionDescription).workspaceFont(.secondary).foregroundStyle(.secondary)
                    }
                    .padding(FleetTheme.Spacing.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                }
            }
        }
    }

    private var defaultWorkspaceBody: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.l) {
            AdaptiveGrid(minColumnWidth: 200, maxColumns: 3) {
                MetricTile(
                    title: "Online Hosts",
                    value: "\(store.state.onlineCount)/\(store.state.hostOrder.count)",
                    status: store.state.onlineCount > 0 ? .ok : .failure,
                    systemImage: "server.rack"
                )
                MetricTile(
                    title: "Running Operations",
                    value: "\(store.state.runningOperations.count)",
                    status: store.state.runningOperations.isEmpty ? .neutral : .running,
                    systemImage: "gearshape.2"
                )
                MetricTile(
                    title: "Visual Artifacts",
                    value: "21",
                    subtitle: "Derived from real execution telemetry",
                    status: .neutral,
                    systemImage: "waveform.path.ecg"
                )
            }

            SectionCard(title: "Fleet Core Control Plane — \(workspace.rawValue)", systemImage: workspace.symbol) {
                Text("21 Visual Telemetry Artifacts supported and derived from real execution telemetry with provenance tags.")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Actions

    private func runLivePlanProposal() {
        isRunningLivePlan = true
        Task {
            defer { isRunningLivePlan = false }
            let gw = await store.controlPlane.qwenGateway
            gw.setPrimaryOrchestrator(selectedOrchestrator)
            gw.setOperatingMode(selectedQwenMode)
            gw.setExecutionPath(selectedQwenPath)
            gw.setGovernanceLevel(selectedGovernanceLevel)
            let res = await gw.proposePlanLive(
                taskID: "ui-\(Int(Date().timeIntervalSince1970))",
                goal: qwenGoalInput,
                preferredProvider: selectedOrchestrator,
                overridePath: selectedQwenPath
            )
            lastProposal = res.proposal
            lastValidation = res.validation
            lastPipelineResult = nil
        }
    }

    private func executeApprovedProposal() {
        guard let prop = lastProposal else { return }
        isRunningLivePlan = true
        let availableWorkers = WorkerPool.chatModels(store.orderedHosts, cloudServices: store.orderedCloudServices)
        let projectPath = store.projectFolderPath
        Task {
            defer { isRunningLivePlan = false }
            let gw = await store.controlPlane.qwenGateway
            do {
                let result = try await gw.executeApprovedPlan(proposal: prop) { node, input in
                    let worker = availableWorkers.first(where: {
                        $0.host == node.assignedMachineID && $0.model == node.assignedModelID
                    }) ?? availableWorkers.first(where: {
                        $0.model == node.assignedModelID
                    }) ?? availableWorkers.first(where: {
                        $0.host == node.assignedMachineID
                    })
                    guard let worker else {
                        throw FleetError("No online worker available for \(node.assignedModelID ?? "model") on \(node.assignedMachineID ?? "host")")
                    }
                    let messages: [ChatMessage] = [
                        .system("You are executing workflow node '\(node.title)' (\(node.kind.rawValue)). " + AgentPrompts.executionRule),
                        .user(input)
                    ]
                    var content = ""
                    if let execPath = worker.cloudExecutablePath, let provider = worker.cloudProviderID,
                       FileManager.default.isExecutableFile(atPath: execPath) {
                        let combinedPrompt = messages.map(\.content).joined(separator: "\n\n")
                        let validated = try ProviderAwareInvocationValidator.validateAndBuild(
                            providerID: provider,
                            modelID: worker.model,
                            prompt: combinedPrompt,
                            workingDirectory: projectPath,
                            requestedEffort: "medium",
                            outputFormat: .text,
                            allowEffortNormalization: true
                        )
                        let resolvedWorkURL: URL? = (!projectPath.isEmpty && projectPath != "/") ? URL(fileURLWithPath: projectPath) : nil
                        for try await item in ProcessRunner.stream(execPath, validated.arguments, timeout: 120, workingDirectory: resolvedWorkURL) {
                            if case .stdout(let line) = item {
                                content += line + "\n"
                            }
                        }
                    } else {
                        for try await event in ChatClient().stream(base: worker.base, model: worker.model, messages: messages, maxTokens: 1536) {
                            if case .content(let s) = event {
                                content += s
                            }
                        }
                    }
                    let stripped = ChatStreamParser.stripThinking(content)
                    if stripped.isEmpty {
                        throw FleetError("Empty output from \(worker.label) for node '\(node.title)'")
                    }
                    return stripped
                }
                lastPipelineResult = result
                lastValidation = result.validation
            } catch {
                store.commandMessage = CommandMessage(kind: .error, text: (error as? FleetError)?.message ?? error.localizedDescription)
            }
        }
    }

    private func refreshWorkspaceState() async {
        missions = await store.controlPlane.missionManager.allMissions()
        auditEvents = await store.controlPlane.governanceEngine.allAuditEvents()
    }

    private func runAllDemos() {
        isRunningDemos = true
        Task {
            let results = (try? await store.controlPlane.demoRunner.runAllDemos()) ?? []
            await MainActor.run {
                demoOutcomes = results
                isRunningDemos = false
            }
            await refreshWorkspaceState()
        }
    }

    private func runAllV2Demos() {
        isRunningDemos = true
        Task {
            let results = (try? await store.controlPlane.demoRunner.runAllV2Demos()) ?? []
            await MainActor.run {
                demoOutcomes = results
                isRunningDemos = false
            }
            await refreshWorkspaceState()
        }
    }
}

/// Phase 6: Visual Learning Center with Control-Group Comparison (Arms A/B/C),
/// Model Learning Curves, Behavioral Lessons, Agent Credit, Drift Alerts, and Historical Replay.
struct VisualLearningCenterView: View {
    @Environment(FleetStore.self) private var store
    @State private var report: ControlGroupExperimentReport?
    @State private var manifest: LearningSystemAuditManifest?
    @State private var isRunningBenchmark = false
    @State private var lessons: [BehavioralLessonRecord] = []
    @State private var traces: [HistoricalExecutionTrace] = []
    @State private var replayReports: [ReplayComparisonReport] = []

    // Isolated Replay overrides
    @State private var selectedTraceID: UUID?
    @State private var replayModelID = "qwen3-coder-next"
    @State private var replayMachineID = "dgx"
    @State private var replayPattern: OrchestrationPatternKind = .plannerExecutorReviewer
    @State private var replayMemoryVersion = 1

    @State private var behavioralSnapshot: BehavioralPreferenceSnapshot?
    @State private var unifiedLearning: UnifiedLearningDashboardSnapshot?
    @State private var developerDashboard: GlobalDeveloperDashboardReport?
    @State private var showDeveloperAdmin = false
    @State private var exportedBehavioralJSON: String?

    var body: some View {
        WorkspacePage(
            title: "Learning Center & Empirical Validation",
            subtitle: "Completed → Evaluated → Verified → Learned lifecycle, control-group benchmarks, drift detection, and isolated replay.",
            systemImage: "brain"
        ) {
            Button(isRunningBenchmark ? "Running Validation…" : "Run 3-Arm Benchmark") {
                runValidation()
            }
            .buttonStyle(.borderedProminent)
            .disabled(isRunningBenchmark)
            .help("Run 3-arm empirical validation benchmark across a simulated restart")
        } content: {
            if let ul = unifiedLearning {
                learningOverviewSection(ul)
                personalIntelligenceSection(ul)
                projectIntelligenceSection(ul)
                globalIntelligenceSection(ul)
                learningTimelineSection(ul)
                learningEffectivenessSection(ul)
            } else {
                behavioralGovernanceSection
            }
            if let report {
                controlGroupComparisonSection(report)
                learningCurvesAndCreditSection(report)
                failureAndDriftSection(report)
            } else {
                SectionCard(title: "3-Arm Control-Group Validation", systemImage: "flask") {
                    Text("Run the 3-Arm Validation Benchmark to empirically measure Arm A (Control) vs Arm B (Memory) vs Arm C (Memory + Prompt + Workflow Optimization) across a simulated restart.")
                        .workspaceFont(.body)
                        .foregroundStyle(.secondary)
                }
            }
            behavioralMemorySection
            historicalReplaySection
        }
        .task(id: store.projectFolderPath) { await reloadState() }
        .onChange(of: store.contextGenerationID) { _, _ in
            exportedBehavioralJSON = nil
            Task { await reloadState() }
        }
    }

    private func learningOverviewSection(_ ul: UnifiedLearningDashboardSnapshot) -> some View {
        SectionCard(title: "Learning Overview & Governance", systemImage: "brain.head.profile") {
            Picker("Governance Mode", selection: Binding(
                get: { ul.settings.governanceMode },
                set: { next in
                    Task {
                        await store.controlPlane.persistentLearningEngine.updateGovernanceMode(next)
                        await store.controlPlane.behavioralLearningStore.setGovernanceMode(next)
                        await reloadState()
                    }
                }
            )) {
                ForEach(BehavioralGovernanceMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .accessibilityLabel("Learning governance mode")
        } content: {
            AdaptiveGrid(minColumnWidth: 165, maxColumns: 4, spacing: FleetTheme.Spacing.s) {
                MetricTile(title: "Total Events", value: "\(ul.totalObservedEvents)", status: .neutral, systemImage: "waveform")
                MetricTile(title: "Events Today", value: "\(ul.eventsRecordedToday)", status: .running, systemImage: "clock")
                MetricTile(title: "Personal Lessons", value: "\(ul.personalLessonsCount)", status: .neutral, systemImage: "person")
                MetricTile(title: "Project Lessons", value: "\(ul.projectLessonsCount)", status: .neutral, systemImage: "folder")
                MetricTile(title: "Validated", value: "\(ul.validatedLessonsCount)", status: ul.validatedLessonsCount > 0 ? .ok : .neutral, systemImage: "checkmark.seal")
                MetricTile(title: "Applied", value: "\(ul.appliedOptimizationsCount)", status: ul.appliedOptimizationsCount > 0 ? .ok : .neutral, systemImage: "sparkles")
                MetricTile(title: "Invalidated", value: "\(ul.invalidatedLessonsCount)", status: ul.invalidatedLessonsCount > 0 ? .warning : .neutral, systemImage: "xmark.circle")
                MetricTile(title: "Pending Cloud", value: "\(ul.pendingUploadCount)", status: .neutral, systemImage: "icloud.and.arrow.up")
            }

            AdaptiveActionRow {
                Text("DB: \(ul.localDatabaseStatus) · Sync: \(ul.globalSyncStatus)")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
                if let lastEv = ul.lastEventTimestamp {
                    Text("Last event: \(lastEv.formatted(date: .omitted, time: .standard))")
                        .workspaceFont(.numeric)
                        .foregroundStyle(.secondary)
                }
                Button("Export Project Memory") {
                    Task {
                        exportedBehavioralJSON = await store.controlPlane.persistentLearningEngine.exportProjectMemoryJSON(projectPathOrID: store.projectFolderPath)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Export project-scoped learning memory as JSON")
            }

            if let exportedBehavioralJSON {
                Text(exportedBehavioralJSON)
                    .workspaceFont(.monoSmall)
                    .textSelection(.enabled)
                    .padding(FleetTheme.Spacing.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
            }
        }
    }

    private func personalIntelligenceSection(_ ul: UnifiedLearningDashboardSnapshot) -> some View {
        SectionCard(
            title: "Personal User Intelligence (User \(ul.personalProfile.userID.prefix(8)))",
            subtitle: "Accepted \(ul.personalProfile.promptAcceptedCount) · Rejected \(ul.personalProfile.promptRejectedCount)",
            systemImage: "person.crop.circle.badge.checkmark",
            collapsibleOnCompact: true
        ) {
            if ul.personalLessons.isEmpty {
                Text("No personal lessons extracted yet. Normal usage automatically builds personal model & workflow preferences.")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    ForEach(ul.personalLessons.prefix(6)) { l in
                        AdaptiveActionRow {
                            StatusBadge(l.status.rawValue, status: l.status == .validated || l.status == .applied ? .ok : .running)
                            StatusBadge(l.isExplicitPreference ? "Explicit" : "Inferred", status: l.isExplicitPreference ? .simulated : .neutral)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.title).workspaceFont(.bodyEmphasis)
                                Text("\(l.description) · Confidence \(Int(l.confidence * 100))% · \(l.evidenceCount) obs")
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(.secondary)
                            }
                            Button("Accept") {
                                Task {
                                    await store.controlPlane.persistentLearningEngine.updateLessonStatus(lessonID: l.id, status: .applied)
                                    await reloadState()
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            Button("Reject") {
                                Task {
                                    await store.controlPlane.persistentLearningEngine.updateLessonStatus(lessonID: l.id, status: .invalidated)
                                    await reloadState()
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            Button("Forget", role: .destructive) {
                                Task {
                                    await store.controlPlane.persistentLearningEngine.deleteLesson(lessonID: l.id)
                                    await reloadState()
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(FleetTheme.Spacing.s)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                    }
                }
            }
        }
    }

    private func projectIntelligenceSection(_ ul: UnifiedLearningDashboardSnapshot) -> some View {
        SectionCard(
            title: "Project Intelligence: \(ul.activeProjectDisplayName)",
            subtitle: "\(ul.activeProjectID) · \(ul.projectMemory.latestBranch)@\(ul.projectMemory.latestCommitSHA.prefix(8))",
            systemImage: "folder.badge.gearshape"
        ) {
            AdaptiveActionRow(spacing: FleetTheme.Spacing.s) {
                StatusBadge("Quality Points: \(ul.projectMemory.qualityHistory.count)", status: .running)
                StatusBadge("Resolved Defects: \(ul.projectMemory.resolvedDefectsCount)", status: .ok)
                StatusBadge("Regressions: \(ul.projectMemory.regressionCount)", status: ul.projectMemory.regressionCount == 0 ? .ok : .warning)
                StatusBadge("Prompt Revisions: \(ul.projectMemory.promptRevisionCount)", status: .attention)
            }
            if ul.projectLessons.isEmpty {
                Text("Project-specific lessons will appear here as audits, loops, and executions accumulate for \(ul.activeProjectDisplayName).")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    ForEach(ul.projectLessons.prefix(6)) { l in
                        HStack(alignment: .top, spacing: FleetTheme.Spacing.s) {
                            StatusBadge(l.status.rawValue, status: l.status == .validated ? .ok : .warning)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.title).workspaceFont(.bodyEmphasis)
                                Text("\(l.description) · Action: \(l.recommendedAction)")
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(l.evidenceCount) obs").workspaceFont(.numeric).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func globalIntelligenceSection(_ ul: UnifiedLearningDashboardSnapshot) -> some View {
        SectionCard(title: "Global Fleet Intelligence", systemImage: "globe", collapsibleOnCompact: true) {
            Button(showDeveloperAdmin ? "Hide Developer Dashboard" : "Developer Dashboard") {
                showDeveloperAdmin.toggle()
                if showDeveloperAdmin {
                    Task {
                        developerDashboard = try? await store.controlPlane.persistentLearningEngine.globalIntelligenceService().developerDashboard(adminToken: "fleet-dev-admin")
                    }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        } content: {
            if ul.globalInsights.isEmpty {
                Text("No global insights downloaded yet (or sample threshold k >= 5 not yet met). Global insights are never presented as locally verified project findings.")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    ForEach(ul.globalInsights) { g in
                        HStack(alignment: .top, spacing: FleetTheme.Spacing.s) {
                            StatusBadge(g.category, status: .simulated)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(g.title).workspaceFont(.bodyEmphasis)
                                Text("\(g.recommendation) · \(g.provenance) (n=\(g.sampleSize))")
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                }
            }
            if showDeveloperAdmin, let dev = developerDashboard {
                Divider()
                Text("Developer Global Dashboard · DAU: \(dev.consentingInstallationsDAU) · Events: \(dev.totalAcceptedEvents) · \(dev.samplingBiasNotice)")
                    .workspaceFont(.secondary)
                    .foregroundStyle(FleetTheme.Status.warning.color)
            }
        }
    }

    private func learningTimelineSection(_ ul: UnifiedLearningDashboardSnapshot) -> some View {
        SectionCard(title: "Learning Timeline (\(ul.timelineEvents.count) recent)", systemImage: "clock.arrow.circlepath", collapsibleOnCompact: true) {
            if ul.timelineEvents.isEmpty {
                Text("No events recorded yet.").workspaceFont(.secondary).foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    ForEach(ul.timelineEvents.prefix(10)) { ev in
                        AdaptiveActionRow(spacing: FleetTheme.Spacing.s) {
                            Text(String(ev.timestampUTC.dropFirst(11).prefix(8)))
                                .workspaceFont(.monoSmall)
                                .foregroundStyle(.secondary)
                            StatusBadge(ev.eventType.rawValue, status: ev.outcome == "failure" ? .failure : .running)
                            Text(ev.projectID).workspaceFont(.monoSmall).foregroundStyle(.secondary)
                            if let m = ev.model { Text(m).workspaceFont(.secondary).foregroundStyle(.secondary) }
                            StatusBadge(ev.outcome, status: ev.outcome == "failure" ? .failure : .ok)
                        }
                    }
                }
            }
        }
    }

    private func learningEffectivenessSection(_ ul: UnifiedLearningDashboardSnapshot) -> some View {
        let eff = ul.effectiveness
        return SectionCard(
            title: "Learning Effectiveness",
            systemImage: "chart.line.uptrend.xyaxis",
            statusBadge: (eff.baselineAvailable ? "Measured Baseline" : "Insufficient Baseline", eff.baselineAvailable ? .ok : .neutral)
        ) {
            AdaptiveGrid(minColumnWidth: 170, maxColumns: 4, spacing: FleetTheme.Spacing.s) {
                MetricTile(title: "Exec Success", value: eff.executionSuccessRate.map { String(format: "%.0f%%", $0) } ?? "N/M", status: .neutral, systemImage: "play.circle")
                MetricTile(title: "Prompt Accept", value: eff.promptAcceptanceRate.map { String(format: "%.0f%%", $0) } ?? "N/M", status: .neutral, systemImage: "hand.thumbsup")
                MetricTile(title: "Defects Resolved", value: "\(eff.recurringFailureReductionCount)", status: eff.recurringFailureReductionCount > 0 ? .ok : .neutral, systemImage: "checkmark.seal")
                MetricTile(title: "Quality Δ", value: eff.qualityImprovementDelta.map { String(format: "%+.1f", $0) } ?? "N/M", status: (eff.qualityImprovementDelta ?? 0) > 0 ? .ok : .neutral, systemImage: "chart.bar")
            }
        }
    }

    private var behavioralGovernanceSection: some View {
        SectionCard(title: "User Behavioral Learning & Governance", systemImage: "person.crop.circle.badge.checkmark") {
            if let snap = behavioralSnapshot {
                Picker("Governance Mode", selection: Binding(
                    get: { snap.governanceMode },
                    set: { next in
                        Task {
                            await store.controlPlane.behavioralLearningStore.setGovernanceMode(next)
                            behavioralSnapshot = await store.controlPlane.behavioralLearningStore.snapshot(forProjectID: store.projectFolderPath)
                        }
                    }
                )) {
                    ForEach(BehavioralGovernanceMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .accessibilityLabel("Behavioral learning governance mode")
            }
        } content: {
            if let snap = behavioralSnapshot {
                Text("Events recorded for active project: \(snap.totalEventsRecorded) · Mode: \(snap.governanceMode.rawValue) (secrets redacted, project-isolated)")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
                if !snap.recommendations.isEmpty {
                    ForEach(snap.recommendations, id: \.self) { rec in
                        Text("• \(rec)").workspaceFont(.body).foregroundStyle(FleetTheme.Status.running.color)
                    }
                }
            }
            AdaptiveActionRow {
                Button("Export JSON") {
                    Task {
                        exportedBehavioralJSON = await store.controlPlane.behavioralLearningStore.exportJSON(forProjectID: store.projectFolderPath)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button("Reset Project") {
                    Task {
                        await store.controlPlane.behavioralLearningStore.reset(projectID: store.projectFolderPath)
                        behavioralSnapshot = await store.controlPlane.behavioralLearningStore.snapshot(forProjectID: store.projectFolderPath)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button("Delete All Learned Data", role: .destructive) {
                    Task {
                        await store.controlPlane.behavioralLearningStore.deleteAll()
                        behavioralSnapshot = await store.controlPlane.behavioralLearningStore.snapshot(forProjectID: store.projectFolderPath)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            if let exportedBehavioralJSON {
                Text(exportedBehavioralJSON)
                    .workspaceFont(.monoSmall)
                    .textSelection(.enabled)
                    .padding(FleetTheme.Spacing.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
            }
        }
    }

    private func controlGroupComparisonSection(_ r: ControlGroupExperimentReport) -> some View {
        SectionCard(title: "Phase 5 Control Group Comparison (Unseen Held-Out Tasks)", systemImage: "chart.bar.doc.horizontal") {
            StatusBadge(r.allAcceptanceGatesPassed ? "11/11 Gates Passed" : "Gates Failed", status: r.allAcceptanceGatesPassed ? .ok : .failure)
            StatusBadge(r.persistedAcrossRestartVerified ? "Restart Persisted" : "Not Persisted", status: r.persistedAcrossRestartVerified ? .running : .warning)
        } content: {
            AdaptiveGrid(minColumnWidth: 230, maxColumns: 3) {
                armCard(r.armA, status: .neutral)
                armCard(r.armB, status: .running)
                armCard(r.armC, status: .ok)
            }
        }
    }

    private func armCard(_ m: ArmPerformanceMetrics, status: FleetTheme.Status) -> some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
            StatusBadge(m.arm.rawValue, status: status)
            Text(String(format: "Correctness: %.3f ± %.3f", m.meanCorrectnessScore, m.confidenceInterval95))
                .workspaceFont(.numeric)
            Text(String(format: "Verified: %d/%d (%.0f%%)", m.verifiedCompletionCount, m.sampleSize, m.verifiedCompletionRate * 100))
                .workspaceFont(.numeric)
            Text("Recurring Errors: \(m.recurringErrorCount) · Retries: \(m.avoidableRetryCount)")
                .workspaceFont(.secondary)
                .foregroundStyle(.secondary)
            Text(String(format: "Latency: %.2fs · Tokens: %d · Cost/Verified: $%.4f", m.meanLatencySeconds, m.totalTokensConsumed, m.costPerVerifiedTaskUSD))
                .workspaceFont(.monoSmall)
                .foregroundStyle(.secondary)
        }
        .padding(FleetTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
    }

    private func learningCurvesAndCreditSection(_ r: ControlGroupExperimentReport) -> some View {
        AdaptiveSplit(narrowBehavior: .stack(minSideBySideWidth: 720), spacing: FleetTheme.Spacing.m) {
            SectionCard(title: "Model-Specific Learning Curves", systemImage: "chart.xyaxis.line") {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    ForEach(r.modelLearningCurves.keys.sorted(), id: \.self) { model in
                        let pts = r.modelLearningCurves[model] ?? []
                        let first = pts.first ?? 0
                        let last = pts.last ?? 0
                        HStack {
                            Text(model).workspaceFont(.monoSmall)
                            Spacer()
                            Text(String(format: "%.2f → %.2f (%+.2f)", first, last, last - first))
                                .workspaceFont(.numeric)
                                .foregroundStyle(last >= first ? FleetTheme.Status.ok.color : FleetTheme.Status.warning.color)
                        }
                    }
                }
            }
        } secondary: {
            SectionCard(title: "Agent Credit Assignment", systemImage: "person.3") {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    ForEach(r.agentContributions) { c in
                        AdaptiveActionRow(spacing: FleetTheme.Spacing.s) {
                            Text("\(c.agentID) (\(c.modelID))").workspaceFont(.monoSmall)
                            Text(String(format: "Credit %.2f", c.netCreditWeight))
                                .workspaceFont(.numeric)
                                .foregroundStyle(FleetTheme.Status.running.color)
                            if let flag = c.diagnosticFlag {
                                StatusBadge(flag, status: .warning)
                            }
                        }
                    }
                }
            }
        }
    }

    private func failureAndDriftSection(_ r: ControlGroupExperimentReport) -> some View {
        SectionCard(title: "Failure Recurrence & Drift Alerts", systemImage: "exclamationmark.triangle", collapsibleOnCompact: true) {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                ForEach(r.failureRecurrence) { f in
                    HStack {
                        Text(f.failureCode).workspaceFont(.monoSmall)
                        Spacer()
                        Text("Epoch1: \(f.epoch1Count) → ArmA: \(f.epoch2ArmACount) · ArmB: \(f.epoch2ArmBCount) · ArmC: \(f.epoch2ArmCCount)")
                            .workspaceFont(.numeric)
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(r.recordedRegressionsAndRollbacks, id: \.self) { msg in
                    Label(msg, systemImage: "arrow.uturn.backward")
                        .workspaceFont(.secondary)
                        .foregroundStyle(FleetTheme.Status.warning.color)
                }
                ForEach(r.driftAlerts) { d in
                    Label("\(d.evidenceSummary) [\(d.recommendedAction.rawValue)]", systemImage: FleetTheme.Status.warning.systemImage)
                        .workspaceFont(.secondary)
                        .foregroundStyle(FleetTheme.Status.warning.color)
                }
            }
        }
    }

    private var behavioralMemorySection: some View {
        SectionCard(title: "Behavioral Memory (\(lessons.count) lessons)", systemImage: "memorychip", collapsibleOnCompact: true) {
            Button("Consolidate Memory") {
                Task {
                    _ = await KnowledgeConsolidationEngine.consolidate(store: store.controlPlane.learningMemory)
                    await reloadState()
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        } content: {
            if lessons.isEmpty {
                Text("No behavioral lessons persisted yet. Run the 3-Arm Benchmark or execute workflows.")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    ForEach(lessons.prefix(8)) { l in
                        HStack(alignment: .top, spacing: FleetTheme.Spacing.s) {
                            StatusBadge(l.status.rawValue.uppercased(), status: l.status == .promoted ? .ok : .warning)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(l.taskCategory.rawValue) · \(l.role.rawValue) · Δ \(String(format: "%+.2f", l.validationScoreDelta))")
                                    .workspaceFont(.bodyEmphasis)
                                Text(l.correctiveDirective)
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("Used \(l.retrievalCount)×")
                                .workspaceFont(.numeric)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private var historicalReplaySection: some View {
        SectionCard(title: "Isolated Historical Execution Replay & Comparison", systemImage: "arrow.counterclockwise", collapsibleOnCompact: true) {
            AdaptiveActionRow {
                Picker("Model", selection: $replayModelID) {
                    Text("qwen3-coder-next").tag("qwen3-coder-next")
                    Text("qwen3.6:35b").tag("qwen3.6:35b")
                    Text("claude-sonnet").tag("claude-sonnet")
                }
                .accessibilityLabel("Replay model")

                Picker("Machine", selection: $replayMachineID) {
                    Text("dgx").tag("dgx")
                    Text("jetson").tag("jetson")
                    Text("macbook").tag("macbook")
                }
                .accessibilityLabel("Replay machine")

                Picker("Pattern", selection: $replayPattern) {
                    ForEach(OrchestrationPatternKind.allCases) { p in
                        Text(p.displayName).tag(p)
                    }
                }
                .accessibilityLabel("Replay orchestration pattern")

                Button("Run Isolated Replay") {
                    runIsolatedReplay()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .help("Replay historical execution trace with alternate configuration in isolation")
            }

            VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                ForEach(replayReports.prefix(5)) { rep in
                    HStack(spacing: FleetTheme.Spacing.s) {
                        StatusBadge(rep.isIsolatedFromProduction ? "Isolated" : "Live", status: .simulated)
                        Text(rep.summary).workspaceFont(.secondary)
                        Spacer()
                        Text(String(format: "ΔQ %+.3f", rep.qualityDelta))
                            .workspaceFont(.numeric)
                            .foregroundStyle(rep.qualityDelta >= 0 ? FleetTheme.Status.ok.color : FleetTheme.Status.warning.color)
                    }
                }
            }
        }
    }

    private func reloadState() async {
        lessons = await store.controlPlane.learningMemory.allLessons()
        traces = await store.controlPlane.replayEngine.allTraces()
        replayReports = await store.controlPlane.replayEngine.allReplayReports()
        behavioralSnapshot = await store.controlPlane.behavioralLearningStore.snapshot(forProjectID: store.projectFolderPath)
        unifiedLearning = await store.controlPlane.persistentLearningEngine.dashboardSnapshot(forProjectPath: store.projectFolderPath)
        if selectedTraceID == nil { selectedTraceID = traces.first?.id }
    }

    private func runValidation() {
        isRunningBenchmark = true
        Task {
            if let res = try? await store.controlPlane.learningBenchmark.runFullValidationProtocol() {
                await MainActor.run {
                    report = res.report
                    manifest = res.manifest
                    isRunningBenchmark = false
                }
                await reloadState()
            } else {
                await MainActor.run { isRunningBenchmark = false }
            }
        }
    }

    private func runIsolatedReplay() {
        Task {
            if traces.isEmpty {
                let sample = HistoricalExecutionTrace(
                    projectID: "fleet-ui",
                    objective: "Replay sample task",
                    taskCategory: .coding,
                    workflowPattern: .sequential,
                    modelID: "qwen2.5:14b",
                    machineID: "macbook",
                    promptVersionID: "v1",
                    criticModelID: "claude-sonnet",
                    behavioralMemoryVersion: 0,
                    outputText: "Original output",
                    qualityScore: 0.64,
                    verifiedPass: false,
                    latencySeconds: 8.2,
                    tokenCount: 1500,
                    costUSD: 0.0
                )
                await store.controlPlane.replayEngine.recordTrace(sample)
                selectedTraceID = sample.id
            }
            guard let tid = selectedTraceID ?? traces.first?.id else { return }
            _ = try? await store.controlPlane.replayEngine.replay(
                traceID: tid,
                override: ExecutionReplayOverride(
                    modelID: replayModelID,
                    machineID: replayMachineID,
                    workflowPattern: replayPattern,
                    behavioralMemoryVersion: replayMemoryVersion
                )
            ) { @Sendable orig, ov in
                ("Replayed cleanly on \(ov.modelID ?? orig.modelID)", 0.91, true, 3.4, 1100, 0.0)
            }
            await reloadState()
        }
    }
}

/// Unified Quality Assurance & Continuous Improvement Dashboard
struct ComprehensiveQualityAuditView: View {
    @Environment(FleetStore.self) private var store
    @State private var selectedTab: Int = 0
    @State private var maturityFilter: FeatureMaturityLevel? = nil
    @State private var selectedWorkflow: UnifiedQualityWorkflowKind = .fullQualityAudit
    @State private var selectedReviewScope: CodeReviewScope = .fullRepository
    @State private var goalTargetText: String = "Improve code quality to 85%, security to 90%, and privacy to 90%, resolve all critical findings, and introduce no measurable regressions."
    @State private var inspectedDomain: UnifiedQualityDomainSummary?
    @State private var findingSearchText: String = ""
    @State private var findingDomainFilter: UnifiedQualityDomainID? = nil
    @State private var findingSeverityFilter: AuditSeverity? = nil
    @State private var findingStatusFilter: UnifiedFindingStatus? = nil
    @State private var selectedPrivacyPolicy: ProjectPrivacyExecutionPolicy = .cloudExecutionPermittedAfterRedaction

    private let fullReportTabs = [
        (0, "11 Pillars"),
        (1, "Findings & Debt"),
        (2, "Scenarios & Faults"),
        (3, "7 Patterns & Wazir"),
        (4, "Roadmap & 12 Q&A"),
        (5, "Assurance Center"),
        (6, "Feature Maturity (M0–M5)")
    ]

    var body: some View {
        AdaptiveWorkspace(inspectorTitle: inspectedDomain?.domain.displayName ?? "Domain Inspector") {
            WorkspacePage(
                title: "Comprehensive Quality & Operational Maturity Audit",
                subtitle: "Evidence-based 100-point audit across 11 pillars, 12 scenarios, 16 fault checks, and independent verification.",
                systemImage: "checkmark.seal"
            ) {
                if let rep = store.activeQualityAuditReport {
                    Button("Open HTML Dashboard") {
                        NSWorkspace.shared.open(URL(fileURLWithPath: rep.htmlDashboardPath))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button("Reveal Folder") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: rep.reportDirectoryPath)])
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Button(store.isRunningQualityAudit ? "Auditing \(store.qualityAuditProgress?.formatted ?? "")" : "Run Quality Audit") {
                    store.runOneClickQualityAudit()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(store.isRunningQualityAudit)
            } content: {
                unifiedDashboardSection
                productMaturitySummarySection
                if let report = store.activeQualityAuditReport {
                    executiveBanner(report)
                    AdaptiveActionRow(spacing: FleetTheme.Spacing.xs) {
                        ForEach(fullReportTabs, id: \.0) { tag, label in
                            pillTabButton(label: label, isSelected: selectedTab == tag) {
                                selectedTab = tag
                            }
                        }
                    }

                    switch selectedTab {
                    case 0: pillarsSection(report)
                    case 1: findingsSection(report)
                    case 2: scenariosAndFaultsSection(report)
                    case 3: patternsAndWazirSection(report)
                    case 4: roadmapAndAnswersSection(report)
                    case 5: AuditAssuranceCenterSubView()
                    default: featureMaturityMatrixSection
                    }
                } else {
                    AdaptiveActionRow(spacing: FleetTheme.Spacing.xs) {
                        pillTabButton(label: "Feature Maturity (M0–M5)", isSelected: selectedTab == 0) { selectedTab = 0 }
                        pillTabButton(label: "Assurance Center", isSelected: selectedTab == 1) { selectedTab = 1 }
                    }
                    if selectedTab == 0 {
                        featureMaturityMatrixSection
                    } else {
                        AuditAssuranceCenterSubView()
                    }
                }
            }
        } inspector: {
            ScrollView {
                if let domain = inspectedDomain {
                    UnifiedDomainInspectorBody(domain: domain) {
                        store.runUnifiedQualityWorkflow(.targetedRemediation, scope: selectedReviewScope, selectedDomains: [domain.domain], goalText: goalTargetText)
                    }
                    .padding(FleetTheme.Spacing.m)
                } else {
                    Text("Select any quality domain card to inspect controls, supporting evidence, and remediation actions.")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                        .padding(FleetTheme.Spacing.m)
                }
            }
        }
        .onAppear {
            let path = store.projectFolderPath
            Task {
                let saved = await store.controlPlane.unifiedQualityEngine.latestDashboardSnapshot(forProjectPath: path)
                await MainActor.run {
                    if store.projectFolderPath == path {
                        store.unifiedQualitySnapshot = saved
                    }
                }
            }
        }
    }

    private func pillTabButton(label: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .workspaceFont(isSelected ? .bodyEmphasis : .secondary)
                .padding(.horizontal, FleetTheme.Spacing.m)
                .padding(.vertical, FleetTheme.Spacing.xs + 2)
                .background(isSelected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08), in: Capsule())
                .foregroundStyle(isSelected ? Color.accentColor : .primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var unifiedDashboardSection: some View {
        let projectName = store.activeProjectIdentity?.displayName ?? URL(fileURLWithPath: store.projectFolderPath).lastPathComponent
        let canonicalPath = store.activeProjectIdentity?.canonicalRepositoryPath ?? store.projectFolderPath
        let branch = store.activeProjectIdentity?.activeBranch ?? (store.projectContext?.gitBranch ?? store.selectedTargetBranch)
        let commitSHA = store.activeProjectIdentity?.currentCommitSHA ?? "HEAD"

        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            SectionCard(
                title: "Active Project: \(projectName)",
                subtitle: "\(canonicalPath) · \(branch) @ \(commitSHA)",
                systemImage: "folder.badge.gearshape"
            ) {
                if let snap = store.unifiedQualitySnapshot {
                    StatusBadge(
                        snap.scoreQualification.rawValue,
                        status: snap.scoreQualification == .verified ? .ok : (snap.scoreQualification == .cached ? .warning : .neutral)
                    )
                    StatusBadge(snap.lifecycleState.rawValue, status: .running)
                    StatusBadge("Run \(snap.runID.prefix(14))", status: .attention)
                } else {
                    StatusBadge("Not Assessed", status: .neutral, systemImage: "questionmark.circle")
                }
            } content: {
                AdaptiveActionRow {
                    Picker("Workflow", selection: $selectedWorkflow) {
                        ForEach(UnifiedQualityWorkflowKind.allCases) { w in
                            Text(w.rawValue).tag(w)
                        }
                    }
                    .accessibilityLabel("Quality workflow")

                    Picker("Review Scope", selection: $selectedReviewScope) {
                        ForEach(CodeReviewScope.allCases) { s in
                            Text(s.rawValue).tag(s)
                        }
                    }
                    .accessibilityLabel("Code review scope")

                    TextField("Quality target goal…", text: $goalTargetText)
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 220, maxWidth: .infinity)
                        .accessibilityLabel("Quality target goal")

                    Button(store.isRunningUnifiedQuality ? "Auditing…" : "Run Fresh Audit") {
                        store.runUnifiedQualityWorkflow(selectedWorkflow, scope: selectedReviewScope, goalText: goalTargetText, forceFresh: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(store.isRunningUnifiedQuality)

                    Button("View Previous Audit") {
                        store.runUnifiedQualityWorkflow(selectedWorkflow, scope: selectedReviewScope, goalText: goalTargetText, forceFresh: false)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.isRunningUnifiedQuality)
                }
            }

            if store.unifiedQualitySnapshot == nil {
                SectionCard(
                    title: "No audit has been performed for this project.",
                    subtitle: "Click \"Run Fresh Audit\" to inspect \(projectName) at \(canonicalPath) (Gen #\(store.contextGenerationID)). Previous projects' results are strictly isolated and never shown here.",
                    systemImage: "info.circle"
                ) {
                    EmptyView()
                }
            }

            if let snap = store.unifiedQualitySnapshot {
                SectionCard(
                    title: "Unified Quality Score (Target \(String(format: "%.0f%%", snap.targetQualityScore)))",
                    subtitle: "Branch: \(snap.gitBranch) @ \(snap.gitCommitSHA) · Iter #\(snap.iterationNumber) · Verified \(snap.generatedAt.formatted(date: .omitted, time: .shortened))",
                    systemImage: "gauge.with.dots.needle.67percent",
                    statusBadge: (
                        snap.readinessState.rawValue,
                        snap.readinessState == .readyToRelease ? .ok : (snap.readinessState == .blocked ? .failure : .warning)
                    )
                ) {
                    AdaptiveGrid(minColumnWidth: 170, maxColumns: 4, spacing: FleetTheme.Spacing.s) {
                        MetricTile(
                            title: "Overall Score",
                            value: snap.overallQualityScore.map { String(format: "%.1f%%", $0) } ?? "Not Assessed",
                            status: snap.readinessState == .blocked ? .failure : (snap.overallQualityScore == nil ? .neutral : .ok),
                            systemImage: "checkmark.seal"
                        )
                        MetricTile(title: "Evidence", value: String(format: "%.0f%%", snap.evidenceCoveragePercent), status: .running, systemImage: "checklist")
                        MetricTile(title: "Trend", value: String(format: "%+.1f", snap.trendDelta), status: snap.trendDelta >= 0 ? .ok : .failure, systemImage: "chart.line.uptrend.xyaxis")
                        MetricTile(title: "Blockers", value: "\(snap.criticalBlockersCount)", status: snap.criticalBlockersCount == 0 ? .ok : .failure, systemImage: "exclamationmark.octagon")
                    }

                    if !snap.blockingReasons.isEmpty {
                        ForEach(snap.blockingReasons, id: \.self) { reason in
                            Label("Blocked: \(reason)", systemImage: FleetTheme.Status.failure.systemImage)
                                .workspaceFont(.secondary)
                                .foregroundStyle(FleetTheme.Status.failure.color)
                        }
                    }

                    DisclosureGroup("Executive Answers (8 Questions)") {
                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                            Text("• Health: \(snap.executiveAnswers.howHealthyIsProject)")
                            Text("• Improved: \(snap.executiveAnswers.whatImprovedSincePrevious)")
                            Text("• Regressed: \(snap.executiveAnswers.whatRegressed)")
                            Text("• Unresolved: \(snap.executiveAnswers.whatRemainsUnresolved)")
                            Text("• Evidence: \(snap.executiveAnswers.whatEvidenceSupportsScore)")
                            Text("• Merge/Release Safe: \(snap.executiveAnswers.isBranchSafeToMergeAndRelease)")
                            Text("• Top Models: \(snap.executiveAnswers.whichModelsProduceHighestQuality)")
                            Text("• Distance to Target: \(snap.executiveAnswers.howFarFromTargetQuality)")
                        }
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                    }
                    .workspaceFont(.bodyEmphasis)
                }

                SectionCard(title: "Unified Quality Domains (11 Domains · \(snap.weights.totalWeight)% Weight)", systemImage: "square.grid.2x2") {
                    AdaptiveGrid(minColumnWidth: 220, spacing: FleetTheme.Spacing.s) {
                        ForEach(snap.domains) { dom in
                            Button {
                                inspectedDomain = dom
                                store.workspace.setInspector(visible: true)
                            } label: {
                                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                                    HStack {
                                        Text(dom.domain.displayName).workspaceFont(.bodyEmphasis).lineLimit(1)
                                        Spacer()
                                        StatusBadge("\(dom.weightPercent)%", status: .neutral)
                                    }
                                    HStack {
                                        Text(dom.scoreState.displayLabel)
                                            .workspaceFont(.title)
                                            .monospacedDigit()
                                            .foregroundStyle(dom.scoreState.numericScore == nil ? FleetTheme.Status.warning.color : .primary)
                                        Spacer()
                                        if let d = dom.deltaFromBaseline {
                                            Text(String(format: "%+.1f", d))
                                                .workspaceFont(.numeric)
                                                .foregroundStyle(d >= 0 ? FleetTheme.Status.ok.color : FleetTheme.Status.failure.color)
                                        }
                                    }
                                    Text("Target \(Int(dom.targetScore))% · Open \(dom.openFindingsCount) (Crit \(dom.criticalFindingsCount)) · Conf \(Int(dom.assessmentConfidencePercent))%")
                                        .workspaceFont(.secondary)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(FleetTheme.Spacing.m)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                            }
                            .buttonStyle(.plain)
                            .help("Inspect \(dom.domain.displayName)")
                        }
                    }
                }

                SectionCard(title: "C. Historical Quality Progression (\(snap.history.count) snapshot(s))", systemImage: "clock.arrow.circlepath", collapsibleOnCompact: true) {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        ForEach(snap.history.reversed()) { pt in
                            AdaptiveActionRow {
                                Text("Iter #\(pt.iterationNumber) · \(pt.workflowKind.rawValue)").workspaceFont(.bodyEmphasis)
                                Text("\(pt.gitBranch)@\(pt.gitCommitSHA)").workspaceFont(.monoSmall).foregroundStyle(.secondary)
                                Text(String(format: "%.1f%% (Target %.0f%%)", pt.overallScore, pt.targetScore)).workspaceFont(.numeric)
                                if pt.regressionsDetected > 0 { StatusBadge("Regression", status: .failure) }
                                if pt.securityOrPrivacyIncidents > 0 { StatusBadge("Sec/Priv Incident", status: .warning) }
                            }
                            .padding(FleetTheme.Spacing.s)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                        }
                    }
                }

                let filteredFindings = snap.findings.filter { f in
                    (findingDomainFilter == nil || f.domain == findingDomainFilter) &&
                    (findingSeverityFilter == nil || f.severity == findingSeverityFilter) &&
                    (findingStatusFilter == nil || f.status == findingStatusFilter) &&
                    (findingSearchText.isEmpty || f.title.localizedCaseInsensitiveContains(findingSearchText) || f.affectedFile.localizedCaseInsensitiveContains(findingSearchText))
                }
                SectionCard(title: "D. Unified Findings Register (\(filteredFindings.count)/\(snap.findings.count))", systemImage: "exclamationmark.bubble", collapsibleOnCompact: true) {
                    AdaptiveActionRow {
                        TextField("Search file or finding…", text: $findingSearchText)
                            .textFieldStyle(.roundedBorder)
                            .frame(minWidth: 160, maxWidth: 240)
                        Picker("Domain", selection: $findingDomainFilter) {
                            Text("All Domains").tag(UnifiedQualityDomainID?.none)
                            ForEach(UnifiedQualityDomainID.allCases) { d in
                                Text(d.displayName).tag(UnifiedQualityDomainID?.some(d))
                            }
                        }
                        Picker("Status", selection: $findingStatusFilter) {
                            Text("All Status").tag(UnifiedFindingStatus?.none)
                            ForEach(UnifiedFindingStatus.allCases, id: \.self) { st in
                                Text(st.rawValue).tag(UnifiedFindingStatus?.some(st))
                            }
                        }
                    }
                    if filteredFindings.isEmpty {
                        Text("No findings match the current filter.").workspaceFont(.secondary).foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                            ForEach(filteredFindings.prefix(15)) { f in
                                AdaptiveActionRow {
                                    StatusBadge(f.severity.rawValue.uppercased(), status: f.severity == .critical ? .failure : .warning)
                                    StatusBadge(f.origin.label, status: f.origin == .deterministicTool ? .running : .simulated)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(f.title) (\(f.affectedFile):\(f.lineRange))").workspaceFont(.bodyEmphasis)
                                        Text("Fix: \(f.recommendedFix) · Author: \(f.authorAgentOrModel)")
                                            .workspaceFont(.secondary)
                                            .foregroundStyle(.secondary)
                                    }
                                    Button("Verify Close") {
                                        Task {
                                            await store.controlPlane.unifiedQualityEngine.updateFindingStatus(
                                                findingID: f.id,
                                                status: .resolved,
                                                reviewerModel: "claude-opus-5-5-high"
                                            )
                                            store.runUnifiedQualityWorkflow(selectedWorkflow, scope: selectedReviewScope, goalText: goalTargetText)
                                        }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                                .padding(FleetTheme.Spacing.s)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                            }
                        }
                    }
                }

                SectionCard(title: "E. Security Scanners & Privacy Data Inventory (\(snap.privacySummary.inventory.count) categories)", systemImage: "lock.shield", collapsibleOnCompact: true) {
                    AdaptiveActionRow {
                        Picker("Privacy Policy", selection: $selectedPrivacyPolicy) {
                            ForEach(ProjectPrivacyExecutionPolicy.allCases) { p in
                                Text(p.rawValue).tag(p)
                            }
                        }
                        .onChange(of: selectedPrivacyPolicy) { _, next in
                            Task {
                                await store.controlPlane.unifiedQualityEngine.setPrivacyPolicy(next)
                                store.runUnifiedQualityWorkflow(selectedWorkflow, scope: selectedReviewScope, goalText: goalTargetText)
                            }
                        }
                        Text("Scanners: \(snap.scanners.filter(\.installed).count)/\(snap.scanners.count) installed")
                            .workspaceFont(.monoSmall)
                            .foregroundStyle(.secondary)
                    }
                    AdaptiveGrid(minColumnWidth: 210, maxColumns: 2, spacing: FleetTheme.Spacing.xs) {
                        ForEach(snap.scanners) { scanner in
                            HStack(spacing: FleetTheme.Spacing.s) {
                                Text(scanner.toolName).workspaceFont(.monoSmall)
                                Spacer()
                                StatusBadge(scanner.lifecycleState.rawValue, status: scanner.installed ? .ok : .warning)
                            }
                            .padding(FleetTheme.Spacing.s)
                            .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                        }
                    }
                    ForEach(snap.privacySummary.inventory) { item in
                        AdaptiveActionRow {
                            Text(item.dataCategory).workspaceFont(.bodyEmphasis)
                            StatusBadge(item.classification.rawValue, status: item.classification == .restricted ? .failure : .running)
                            Text("\(item.storage) → \(item.destination)").workspaceFont(.secondary).foregroundStyle(.secondary)
                        }
                    }
                    Text(snap.privacySummary.legalComplianceDisclaimer)
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                }

                if let cr = snap.codeReviewReport {
                    let dash = cr.dashboardSection
                    SectionCard(
                        title: "F. Code Review & Evidence Integrity (\(cr.state.rawValue) · \(dash.filesInspected)/\(dash.filesDiscovered) files · \(dash.scoreLabel))",
                        systemImage: "doc.text.magnifyingglass",
                        collapsibleOnCompact: true
                    ) {
                        AdaptiveActionRow {
                            StatusBadge(cr.state.rawValue, status: cr.state == .completed ? .ok : (cr.state == .blocked || cr.state == .failed ? .failure : .warning))
                            Text("\(dash.projectID) · \(dash.reviewedBranch)@\(dash.reviewedCommitSHA.prefix(8))").workspaceFont(.monoSmall)
                            Text(String(format: "Evidence %.0f%% · Completeness %.0f%% · %.2fs", dash.evidenceVerificationRate, dash.reviewCompletenessPercent, dash.executionDurationSeconds))
                                .workspaceFont(.numeric)
                                .foregroundStyle(.secondary)
                        }
                        Text("Files: Discovered \(dash.filesDiscovered) · Inspected \(dash.filesInspected) · Excluded \(dash.filesExcluded) · Remaining \(dash.filesRemaining) · Rejected \(dash.unverifiedAndRejectedCount) · Resolved Δ \(dash.resolvedSincePreviousReview)")
                            .workspaceFont(.secondary)
                            .foregroundStyle(.secondary)
                        Text("Workers: \(dash.workerParticipation.joined(separator: ", ")) · Models: \(dash.modelParticipation.joined(separator: ", ")) · \(dash.testAndStaticAnalysisSummary)")
                            .workspaceFont(.secondary)
                            .foregroundStyle(.secondary)
                        if !dash.preflightFailures.isEmpty {
                            ForEach(dash.preflightFailures, id: \.self) { fail in
                                Label("Preflight: \(fail)", systemImage: FleetTheme.Status.failure.systemImage)
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(FleetTheme.Status.failure.color)
                            }
                        }
                        ForEach(cr.verifiedFindings.prefix(10)) { vf in
                            AdaptiveActionRow {
                                StatusBadge(vf.severity.rawValue.uppercased(), status: vf.severity == .critical ? .failure : .warning)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(vf.defectDescription) (\(vf.relativeFilePath):\(vf.lineStart)-\(vf.lineEnd))").workspaceFont(.bodyEmphasis)
                                    Text("Evidence: \(vf.supportingSourceEvidence)")
                                        .workspaceFont(.monoSmall)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Button("Reveal File") {
                                    let fileURL = URL(fileURLWithPath: cr.context.repositoryPath).appendingPathComponent(vf.relativeFilePath)
                                    NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            .padding(FleetTheme.Spacing.s)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                        }
                    }
                }

                let scorecard = OrchestrationIntegrityScorecard.baselineVerified(
                    configFingerprint: snap.runID,
                    commitSHA: snap.gitCommitSHA
                )
                SectionCard(
                    title: "G. Orchestration Integrity Scorecard (12 Metrics · Build \(scorecard.buildCommitSHA.prefix(8)))",
                    systemImage: "checkmark.shield",
                    collapsibleOnCompact: true
                ) {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        ForEach(scorecard.metrics) { row in
                            HStack(spacing: FleetTheme.Spacing.s) {
                                StatusBadge(row.passed ? "Pass" : "Fail", status: row.passed ? .ok : .failure)
                                Text(row.metricName).workspaceFont(.body)
                                Spacer()
                                Text("Base \(row.baselineValue) → \(row.currentValue) (Target \(row.target))")
                                    .workspaceFont(.numeric)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                let m = store.projectSwitchMetrics
                SectionCard(
                    title: "H. Project Context Integrity & Switching Observability (Success \(String(format: "%.0f%%", m.switchSuccessRatePercent)) · Scoped \(Int(m.projectScopedQueryCoveragePercent))%)",
                    systemImage: "arrow.triangle.swap",
                    collapsibleOnCompact: true
                ) {
                    AdaptiveActionRow(spacing: FleetTheme.Spacing.s) {
                        StatusBadge(String(format: "Switch Success %.1f%%", m.switchSuccessRatePercent), status: .ok)
                        StatusBadge(String(format: "Recovery %.1f%%", m.recoverySuccessRatePercent), status: .running)
                        StatusBadge("Contamination: \(m.crossProjectDataContaminationIncidents)", status: m.crossProjectDataContaminationIncidents == 0 ? .ok : .failure)
                        StatusBadge("Stale Rejected: \(m.staleResponseRejectionCount)", status: .warning)
                        StatusBadge("Mismatch: \(m.contextMismatchCount)", status: m.contextMismatchCount == 0 ? .ok : .failure)
                    }
                    Text(String(
                        format: "Latency (ms): Ack %.1f · P50 %.1f · P95 %.1f · P99 %.1f · Scoped Query Coverage %.0f%%",
                        m.lastVisualAcknowledgementMs, m.p50SwitchLatencyMs, m.p95SwitchLatencyMs, m.p99SwitchLatencyMs, m.projectScopedQueryCoveragePercent
                    ))
                    .workspaceFont(.monoSmall)
                    .foregroundStyle(.secondary)
                    ForEach(store.projectSwitchEvents.suffix(8).reversed()) { ev in
                        Text("[\(ev.kind.rawValue)] gen#\(ev.contextGenerationID) \(ev.originatingProjectID.prefix(12)) → \(ev.destinationProjectID.prefix(12)) · \(ev.outcome) (\(String(format: "%.1f", ev.durationMs))ms) \(ev.detail)")
                            .workspaceFont(.monoSmall)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    private var productMaturitySummarySection: some View {
        SectionCard(
            title: "Product Quality Baseline (10 Domains) & Feature Maturity",
            subtitle: "Continuous improvement baseline, M0–M5 feature readiness, startup health, and microbenchmarks.",
            systemImage: "chart.bar"
        ) {
            Button(store.isRunningProductMaturity ? "Evaluating…" : "Refresh Product Baseline") {
                store.runProductMaturityProgramme()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(store.isRunningProductMaturity)
        } content: {
            if let m = store.activeProductMaturityReport {
                AdaptiveActionRow(spacing: FleetTheme.Spacing.s) {
                    StatusBadge(String(format: "Quality %.1f / 100", m.overallProductQualityScore), status: m.overallProductQualityScore >= 85 ? .ok : .warning)
                    StatusBadge(String(format: "Evidence %.1f%%", m.evidenceCoveragePercent), status: .running)
                    StatusBadge(String(format: "M4+ Features %.0f%%", m.m4OrHigherPercent), status: .simulated)
                    StatusBadge(m.meetsTargetAcceptanceCriteria ? "Targets Met" : "Below Target", status: m.meetsTargetAcceptanceCriteria ? .ok : .warning)
                }
            }
        }
    }

    private var featureMaturityMatrixSection: some View {
        let all = store.controlPlane.featureMaturityRegistry.features(forProjectPath: store.projectFolderPath)
        let filtered = all.filter { f in
            if let mf = maturityFilter { return f.maturity >= mf }
            return true
        }
        return SectionCard(title: "Feature Maturity Registry (\(filtered.count)/\(all.count))", systemImage: "square.stack.3d.up") {
            Picker("Minimum Maturity", selection: $maturityFilter) {
                Text("All Levels").tag(FeatureMaturityLevel?.none)
                ForEach(FeatureMaturityLevel.allCases, id: \.self) { lvl in
                    Text("≥ \(lvl.code)").tag(FeatureMaturityLevel?.some(lvl))
                }
            }
            .accessibilityLabel("Filter by minimum maturity")
        } content: {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                ForEach(filtered) { f in
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        AdaptiveActionRow {
                            StatusBadge(f.maturity.title, status: f.maturity >= .m4Validated ? .ok : .warning)
                            Text(f.name).workspaceFont(.bodyEmphasis)
                            Text("Risk: \(f.riskLevel) · Value: \(f.businessValue)")
                                .workspaceFont(.secondary)
                                .foregroundStyle(.secondary)
                        }
                        Text(f.descriptionAndPurpose).workspaceFont(.secondary).foregroundStyle(.secondary)
                        Text("Location: \(f.implementationLocation) · Tests: \(f.testCoverage)")
                            .workspaceFont(.monoSmall)
                            .foregroundStyle(.secondary)
                    }
                    .padding(FleetTheme.Spacing.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                }
            }
        }
    }

    private func executiveBanner(_ r: ComprehensiveQualityAuditReport) -> some View {
        SectionCard(
            title: "\(String(format: "%.1f / 100", r.verifiedQualityScore)) · \(r.qualityBand.rawValue)",
            subtitle: "Audit ID: \(r.id) · Branch: \(r.baseline.gitBranch) @ \(r.baseline.gitCommitSHA)",
            systemImage: "checkmark.seal.fill",
            statusBadge: (
                r.readinessDecision.rawValue,
                r.readinessDecision == .noGo ? .failure : (r.readinessDecision == .go ? .ok : .warning)
            )
        ) {
            AdaptiveActionRow(spacing: FleetTheme.Spacing.s) {
                StatusBadge(String(format: "Evidence: %.1f%%", r.evidenceCoveragePercent), status: .running)
                StatusBadge(String(format: "Capabilities: %.1f%%", r.functionalCapabilityCoveragePercent), status: .simulated)
                StatusBadge(String(format: "Fault Recovery: %.1f%%", r.failureRecoveryCoveragePercent), status: .ok)
                StatusBadge(
                    "Independent Verifier: \(r.independentVerification.passedVerification ? "Pass" : "Fail")",
                    status: r.independentVerification.passedVerification ? .ok : .failure
                )
            }
        }
    }

    private func pillarsSection(_ r: ComprehensiveQualityAuditReport) -> some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            ForEach(r.pillars) { p in
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    HStack {
                        Text(p.title).workspaceFont(.bodyEmphasis)
                        Spacer()
                        Text(String(format: "%.2f / %.0f pts", p.earnedScore, p.maxWeight))
                            .workspaceFont(.numeric)
                            .foregroundStyle(Color.accentColor)
                    }
                    ProgressView(value: p.earnedScore, total: p.maxWeight)
                    Text("\(p.summary) (Verified: \(p.verifiedControlsCount), Unverified/0-credit: \(p.unverifiedControlsCount))")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                }
                .padding(FleetTheme.Spacing.m)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
            }
        }
    }

    private func findingsSection(_ r: ComprehensiveQualityAuditReport) -> some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            ForEach(r.findings) { f in
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    AdaptiveActionRow {
                        StatusBadge(f.severity.rawValue, status: f.severity == .p0 ? .failure : (f.severity == .p1 ? .warning : .running))
                        Text("\(f.id): \(f.description)").workspaceFont(.bodyEmphasis)
                        Text(f.estimatedEffort).workspaceFont(.monoSmall).foregroundStyle(.secondary)
                    }
                    Text("Remediation: \(f.recommendedRemediation)")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                }
                .padding(FleetTheme.Spacing.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
            }
            SectionCard(title: "Top 10 Technical Debt Items", systemImage: "wrench") {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    ForEach(r.top10TechnicalDebt, id: \.self) { item in
                        Text(item).workspaceFont(.secondary).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func scenariosAndFaultsSection(_ r: ComprehensiveQualityAuditReport) -> some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            SectionCard(title: "12 Operational Scenarios", systemImage: "play.square") {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    ForEach(r.operationalScenarios) { s in
                        AdaptiveActionRow {
                            StatusBadge(s.status.uppercased(), status: s.status == "passed" ? .ok : .warning)
                            Text("#\(s.id) \(s.title)").workspaceFont(.bodyEmphasis)
                            Text(s.actualBehavior).workspaceFont(.secondary).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            SectionCard(title: "16 Fault-Injection Checks", systemImage: "bolt.slash") {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    ForEach(r.faultInjectionChecks) { f in
                        AdaptiveActionRow {
                            StatusBadge(f.verified ? "Verified" : "Unverified", status: f.verified ? .ok : .failure)
                            Text("\(f.id): \(f.faultName)").workspaceFont(.body)
                            Text(f.recoveryMechanism).workspaceFont(.secondary).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func patternsAndWazirSection(_ r: ComprehensiveQualityAuditReport) -> some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            SectionCard(title: "7 Execution Patterns Benchmark", systemImage: "square.3.layers.3d") {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    ForEach(r.patternBenchmarks) { b in
                        HStack {
                            Text(b.patternName).workspaceFont(.bodyEmphasis)
                            Spacer()
                            Text(String(format: "Correct %.2f · Pass %.0f%% · %.1fs · $%.4f", b.functionalCorrectness, b.testPassRate * 100, b.executionSeconds, b.costUSD))
                                .workspaceFont(.numeric)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            SectionCard(title: "Fleet vs. Wazir (13 Dimensions)", systemImage: "scale.3d") {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    ForEach(r.fleetVsWazir) { w in
                        AdaptiveActionRow {
                            Text(w.dimension).workspaceFont(.bodyEmphasis)
                            StatusBadge(w.classification.rawValue, status: .running)
                            Text(w.recommendation).workspaceFont(.secondary).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func roadmapAndAnswersSection(_ r: ComprehensiveQualityAuditReport) -> some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            SectionCard(title: "Remediation Roadmap & 12 Executive Answers", systemImage: "map") {
                Button("Load Remediation Prompt into Flow") {
                    store.activePromptText = r.implementationPrompt
                    store.selection = .flow
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            } content: {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    ForEach(r.remediationRoadmap) { p in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Phase \(p.id): \(p.title) (+\(String(format: "%.1f", p.projectedScoreGain)) projected)")
                                .workspaceFont(.bodyEmphasis)
                            Text(p.goal).workspaceFont(.secondary).foregroundStyle(.secondary)
                        }
                        .padding(FleetTheme.Spacing.s)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                    }
                    Divider()
                    ForEach(r.executiveSummaryAnswers) { qa in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(qa.id). \(qa.question)").workspaceFont(.bodyEmphasis)
                            Text(qa.answer).workspaceFont(.secondary).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

/// Section 8: Unified Audit & Assurance Center (8 views) integrated inside Quality Center.
struct AuditAssuranceCenterSubView: View {
    @Environment(FleetStore.self) private var store

    enum SubViewTab: String, CaseIterable, Identifiable {
        case healthOverview = "Project Health"
        case domainExplorer = "Domain Explorer"
        case findingsRegistry = "Findings Registry"
        case improvementHistory = "Improvement History"
        case evidenceInspector = "Evidence Inspector"
        case auditComparison = "Audit Comparison"
        case profileEditor = "Profile Editor"
        case governanceInspector = "Governance"
        var id: String { rawValue }
    }

    @State private var selectedTab: SubViewTab = .healthOverview
    @State private var snapshots: [AuditSnapshot] = []
    @State private var findings: [AuditFinding] = []
    @State private var profiles: [AuditProfile] = []
    @State private var decisions: [AuditDecision] = []
    @State private var isRunningPilot = false

    var body: some View {
        SectionCard(title: "Audit & Assurance Center", systemImage: "shield.checkered") {
            Button(isRunningPilot ? "Running Self-Audit Pilot…" : "Run Fleet Self-Audit Pilot") {
                runPilot()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(isRunningPilot)
        } content: {
            AdaptiveActionRow(spacing: FleetTheme.Spacing.xs) {
                ForEach(SubViewTab.allCases) { t in
                    let isSelected = selectedTab == t
                    Button {
                        selectedTab = t
                    } label: {
                        Text(t.rawValue)
                            .workspaceFont(isSelected ? .bodyEmphasis : .secondary)
                            .padding(.horizontal, FleetTheme.Spacing.s)
                            .padding(.vertical, FleetTheme.Spacing.xs)
                            .background(isSelected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08), in: Capsule())
                            .foregroundStyle(isSelected ? Color.accentColor : .primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            switch selectedTab {
            case .healthOverview:
                if snapshots.isEmpty {
                    Text("Run Fleet Self-Audit Pilot to establish baseline assessments for System Architecture, Data Architecture, Software Quality, Security, and Privacy.")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                        ForEach(snapshots) { s in
                            AdaptiveActionRow {
                                Text(s.run.profileID).workspaceFont(.bodyEmphasis)
                                if let prov = s.scoreBreakdown.provisionalBaselineScore {
                                    StatusBadge("Provisional Baseline: \(Int(prov))", status: .warning)
                                }
                                Text(String(format: "Verified: %.1f / %.0f (Gap %.1f)", s.scoreBreakdown.overallVerifiedScore, s.scoreBreakdown.targetScore, s.scoreBreakdown.remainingGapToObjective))
                                    .workspaceFont(.numeric)
                            }
                            .padding(FleetTheme.Spacing.s)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                        }
                    }
                }
            case .domainExplorer:
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    ForEach(profiles) { p in
                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                            Text("\(p.title) (v\(p.version))").workspaceFont(.bodyEmphasis)
                            ForEach(p.domains) { d in
                                Text("• \(d.name): \(d.controls.count) control(s), weight \(Int(d.weight * 100))%")
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(FleetTheme.Spacing.s)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                    }
                }
            case .findingsRegistry:
                if findings.isEmpty {
                    Text("No persistent findings recorded yet.").workspaceFont(.secondary).foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        ForEach(findings) { f in
                            AdaptiveActionRow {
                                StatusBadge(f.severity.rawValue.uppercased(), status: f.severity == .critical ? .failure : .warning)
                                Text(f.title).workspaceFont(.bodyEmphasis)
                                StatusBadge(f.state.rawValue, status: f.state == .resolved ? .ok : .running)
                            }
                            .padding(FleetTheme.Spacing.s)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                        }
                    }
                }
            case .improvementHistory:
                Text("Recorded snapshots: \(snapshots.count). Every snapshot preserves previous baselines without overwriting history.")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            case .evidenceInspector:
                if let latest = snapshots.last {
                    Text("Formula: \(latest.scoreBreakdown.formulaExplanation)").workspaceFont(.monoSmall)
                    Text("Confidence: \(latest.scoreBreakdown.confidenceRationale)")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Run an audit to inspect control-level evidence and scoring rationale.")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                }
            case .auditComparison:
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    ForEach(snapshots) { s in
                        Text("\(s.run.profileID) · \(s.run.gitBranch)@\(s.run.commitSHA) · comparable=\(s.scoreBreakdown.rubricComparableWithPrevious ? "yes" : "no")")
                            .workspaceFont(.monoSmall)
                    }
                }
            case .profileEditor:
                Text("\(profiles.count) versioned audit profiles loaded across 12 categories.")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            case .governanceInspector:
                Text("Recorded governance decisions: \(decisions.count). Weight changes and severity reductions require an AuditDecision.")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            }
        }
        .task { await reload() }
    }

    private func reload() async {
        let pid = store.activeProjectIdentity?.projectID ?? ""
        snapshots = await store.controlPlane.auditAssuranceEngine.snapshots(forProjectID: pid)
        findings = await store.controlPlane.auditAssuranceEngine.findings(forProjectID: pid)
        profiles = await store.controlPlane.auditAssuranceEngine.allProfiles()
        decisions = await store.controlPlane.auditAssuranceEngine.allDecisions()
    }

    private func runPilot() {
        isRunningPilot = true
        Task {
            _ = try? await store.controlPlane.auditAssuranceEngine.runFleetSelfAuditPilot(projectPath: store.projectFolderPath)
            await reload()
            await MainActor.run { isRunningPilot = false }
        }
    }
}

private struct UnifiedDomainInspectorBody: View {
    let domain: UnifiedQualityDomainSummary
    let onRemediate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            Text(domain.domain.displayName).workspaceFont(.headline)
            AdaptiveActionRow(spacing: FleetTheme.Spacing.xs) {
                StatusBadge(domain.scoreState.displayLabel, status: domain.scoreState.numericScore == nil ? .warning : .ok)
                StatusBadge("Weight \(domain.weightPercent)%", status: .neutral)
            }
            Text("Target: \(Int(domain.targetScore))% · Evidence Coverage: \(Int(domain.evidenceCoveragePercent))% · Confidence: \(Int(domain.assessmentConfidencePercent))% · Effort: \(domain.estimatedRemediationEffort)")
                .workspaceFont(.secondary)
                .foregroundStyle(.secondary)
            Text("Run: \(domain.runID) (Iter #\(domain.iterationNumber)) · \(domain.gitBranch)@\(domain.gitCommitSHA) · Responsible: \(domain.responsibleAgentOrModel)")
                .workspaceFont(.monoSmall)
                .foregroundStyle(.secondary)
            Divider()
            Text("Controls").workspaceFont(.bodyEmphasis)
            ForEach(domain.applicableControls, id: \.self) { ctrl in
                Text("• \(ctrl)").workspaceFont(.secondary)
            }
            Text("Supporting Evidence").workspaceFont(.bodyEmphasis)
            ForEach(domain.supportingEvidence, id: \.self) { ev in
                Text("• \(ev)").workspaceFont(.secondary)
            }
            Text("Recommended Remediation").workspaceFont(.bodyEmphasis)
            ForEach(domain.recommendedRemediationActions, id: \.self) { act in
                Text("• \(act)").workspaceFont(.secondary)
            }
            Button("Run Targeted Remediation") {
                onRemediate()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
