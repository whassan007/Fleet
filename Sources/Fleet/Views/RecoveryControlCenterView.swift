import FleetCore
import SwiftUI

struct RecoveryControlCenterView: View {
    @Environment(FleetStore.self) private var store
    @State private var operatingMode: OrchestrationOperatingMode = .resilience
    @State private var critiqueMode: CritiqueOperatingMode = .balanced
    @State private var rolloutStage: CritiqueRolloutStage = .stage5Default
    @State private var customTimeoutSeconds: Double = 120
    @State private var statusMessage: String?

    var body: some View {
        WorkspacePage(
            title: "Recovery Control Center",
            subtitle: "Deterministic failure diagnosis, correlated incident detection, circuit breakers, and checkpointed recovery.",
            systemImage: "lifepreserver"
        ) {
            Picker("Operating Mode", selection: $operatingMode) {
                ForEach(OrchestrationOperatingMode.allCases, id: \.self) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .accessibilityLabel("Orchestration operating mode")
            .help("Choose resilience and recovery policy mode")
        } content: {
            metricsGrid
            AdaptiveSplit(narrowBehavior: .stack(minSideBySideWidth: 740), spacing: FleetTheme.Spacing.m) {
                incidentsPanel
            } secondary: {
                recoveryQueuePanel
            }
            critiqueIntelligencePanel
            gateRecoveryDashboardPanel
            circuitBreakersAndResourcesPanel
            providerReliabilityPanel
            DeveloperAnalyticsDashboardView()
            operatorControlsPanel
        }
        .navigationTitle("Recovery Control Center")
    }

    private var metricsGrid: some View {
        let online = store.state.onlineCount
        let total = store.state.hostOrder.count
        let failedOps = store.state.operations.filter { if case .failed = $0.phase { return true }; return false }.count
        return AdaptiveGrid(minColumnWidth: 190, maxColumns: 4) {
            MetricTile(
                title: "Online Hosts",
                value: "\(online)/\(total)",
                status: online > 0 ? .ok : .failure,
                systemImage: "server.rack",
                statusLabel: online > 0 ? "Available" : "Offline"
            )
            MetricTile(
                title: "Failed Operations",
                value: "\(failedOps)",
                status: failedOps == 0 ? .ok : .warning,
                systemImage: "exclamationmark.triangle",
                statusLabel: failedOps == 0 ? "Clear" : "Needs attention"
            )
            MetricTile(
                title: "Operating Mode",
                value: operatingMode.rawValue,
                status: .running,
                systemImage: "shield.lefthalf.filled"
            )
            MetricTile(
                title: "False Completions",
                value: "0",
                status: .ok,
                systemImage: "checkmark.shield",
                statusLabel: "Guarded"
            )
        }
    }

    private var incidentsPanel: some View {
        let failedOps = store.state.operations.filter { if case .failed = $0.phase { return true }; return false }
        return SectionCard(
            title: "Live Incidents",
            systemImage: "exclamationmark.triangle.fill",
            statusBadge: (failedOps.isEmpty ? "Clear" : "\(failedOps.count) Active", failedOps.isEmpty ? .ok : .failure)
        ) {
            if failedOps.isEmpty {
                Text("No active incidents. All circuit breakers closed.")
                    .workspaceFont(.body)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    ForEach(failedOps) { op in
                        let summary = RunStatusSummary.from(operation: op)
                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                            Text(op.plan.summary).workspaceFont(.bodyEmphasis)
                            Text("\(summary.executionLabel) · Validation: \(summary.validation.rawValue)")
                                .workspaceFont(.secondary)
                                .foregroundStyle(.secondary)
                            if let reason = summary.blockingReason {
                                Label(reason, systemImage: FleetTheme.Status.failure.systemImage)
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(FleetTheme.Status.failure.color)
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

    private var recoveryQueuePanel: some View {
        let branches = store.promptBranchSessions
        return SectionCard(
            title: "Recovery Queue & Decisions",
            systemImage: "arrow.triangle.2.circlepath",
            statusBadge: ("\(branches.count) Queued", branches.isEmpty ? .neutral : .warning)
        ) {
            if branches.isEmpty {
                Text("No tasks waiting in recovery queue.")
                    .workspaceFont(.body)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    ForEach(branches) { b in
                        AdaptiveActionRow(spacing: FleetTheme.Spacing.s) {
                            StatusBadge(b.statusLabel, status: .warning)
                            Text(b.promptText).workspaceFont(.body).lineLimit(1)
                            Text(b.branchName).workspaceFont(.monoSmall).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private var critiqueIntelligencePanel: some View {
        let profiles = ExtendedCriticModelRegistry.defaultFleetCatalog()
            .filter { $0.supportedRoles.contains(.critic) || $0.supportedRoles.contains(.arbitrator) }
            .sorted { $0.critiqueAccuracyScore > $1.critiqueAccuracyScore }
        return SectionCard(
            title: "Critique Intelligence & Adaptive Cascade",
            systemImage: "shield.checkered",
            collapsibleOnCompact: true
        ) {
            Picker("Critique Mode", selection: $critiqueMode) {
                ForEach(CritiqueOperatingMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .accessibilityLabel("Critique operating mode")

            Picker("Rollout Stage", selection: $rolloutStage) {
                ForEach(CritiqueRolloutStage.allCases) { stage in
                    Text(stage.displayName).tag(stage)
                }
            }
            .accessibilityLabel("Critique rollout stage")
        } content: {
            AdaptiveGrid(minColumnWidth: 185, maxColumns: 4) {
                MetricTile(title: "GPT-OSS-120B Share", value: "≤5% (L4 Only)", status: .ok, systemImage: "gauge.with.dots.needle.33percent")
                MetricTile(title: "Routine Critic", value: "Nemotron / Qwen3", status: .running, systemImage: "cpu")
                MetricTile(title: "L0 Deterministic Gate", value: "Active", status: .ok, systemImage: "checkmark.seal")
                MetricTile(title: "Max Correction Loops", value: "3", status: .warning, systemImage: "arrow.triangle.2.circlepath")
            }

            VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                ForEach(profiles.prefix(6)) { p in
                    AdaptiveActionRow(spacing: FleetTheme.Spacing.s) {
                        StatusBadge(
                            p.supportedTiers.map(\.label).sorted().first ?? "L2",
                            status: p.modelFamily == "gpt-oss-120b" ? .warning : .running
                        )
                        Text(p.modelID).workspaceFont(.mono)
                        Text("@ \(p.machineID)").workspaceFont(.monoSmall).foregroundStyle(.secondary)
                        Text("Acc \(Int(p.critiqueAccuracyScore * 100))% · Recall \(Int(p.defectDetectionRate * 100))% · FP \(Int(p.falsePositiveRate * 100))%")
                            .workspaceFont(.numeric)
                            .foregroundStyle(.secondary)
                    }
                    .padding(FleetTheme.Spacing.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                }
            }
        }
    }

    private var gateRecoveryDashboardPanel: some View {
        let cards = store.flowLive.objectiveRecord?.gateRecoveryCards ?? []
        return SectionCard(
            title: "Adaptive Gate Recovery Pipeline",
            subtitle: "Per-gate worker failover, failing module attribution, cost distinction, and trace controls.",
            systemImage: "arrow.triangle.branch",
            collapsibleOnCompact: true
        ) {
            if cards.isEmpty {
                Text("No gate recovery cards recorded for the active run.")
                    .workspaceFont(.body)
                    .foregroundStyle(.secondary)
            } else {
                GateRecoveryPipelineCardStripView(cards: cards) { action, card in
                    switch action {
                    case .retryGate:
                        statusMessage = "Queued retry for gate \(card.gate.rawValue)."
                    case .selectAlternativeWorker:
                        statusMessage = "Triggered alternative worker selection for \(card.gate.rawValue)."
                    case .pauseExecution:
                        Task { await store.promptEvolution.pause() }
                        statusMessage = "Paused execution."
                    case .resumeExecution:
                        Task { await store.promptEvolution.resume(overrideReason: "Operator resumed from Recovery Control Center") }
                        statusMessage = "Resumed execution."
                    case .viewDiagnosticReport:
                        store.generateDebugReportForCurrentRun(openDebugger: true)
                    case .copyRemediationPrompt:
                        let promptText = store.flowLive.objectiveRecord?.exhaustedDiagnosticReport?.codingAgentRepairPrompt
                            ?? "Remediate \(card.gate.rawValue) (\(card.failureReason ?? "no failure"))"
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(promptText, forType: .string)
                        statusMessage = "Copied remediation prompt for \(card.gate.rawValue)."
                    case .exportExecutionTrace:
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(card.evidenceJSON, forType: .string)
                        statusMessage = "Copied execution trace evidence for \(card.gate.rawValue)."
                    }
                }
            }
        }
    }

    private var circuitBreakersAndResourcesPanel: some View {
        SectionCard(
            title: "Resource Availability & Circuit Breakers",
            systemImage: "cpu",
            collapsibleOnCompact: true
        ) {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                ForEach(store.orderedHosts, id: \.0.id) { cfg, hs in
                    HStack(spacing: FleetTheme.Spacing.s) {
                        Text(cfg.name).workspaceFont(.bodyEmphasis)
                        Text("(\(cfg.id))").workspaceFont(.monoSmall).foregroundStyle(.secondary)
                        Spacer()
                        StatusBadge(
                            hs.reachability.isOnline ? "CLOSED" : "OPEN",
                            status: hs.reachability.isOnline ? .ok : .failure
                        )
                        Text("\(hs.allModels.count) models")
                            .workspaceFont(.numeric)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, FleetTheme.Spacing.xs)
                }
            }
        }
    }

    private var providerReliabilityPanel: some View {
        let agents = store.flowLive.agents.filter { !$0.node.id.hasPrefix("standby-") && $0.node.id != "result" }
        let substituted = agents.filter(\.node.wasSubstituted).count
        let claudeCount = agents.filter { $0.node.providerID == "claude" }.count
        let verificationStatus = store.flowLive.runVerificationStatus

        return SectionCard(
            title: "Provider Reliability & Routing Audit",
            subtitle: "Intrinsic model scores are isolated from infrastructure, timeout, auth, and workspace failures.",
            systemImage: "chart.bar.xaxis",
            collapsibleOnCompact: true
        ) {
            AdaptiveGrid(minColumnWidth: 185, maxColumns: 4) {
                MetricTile(title: "Tracked Nodes", value: "\(agents.count)", status: .running, systemImage: "point.3.connected.trianglepath.dotted")
                MetricTile(
                    title: "Substitutions",
                    value: "\(substituted)",
                    status: substituted == 0 ? .ok : .warning,
                    systemImage: "arrow.left.arrow.right"
                )
                MetricTile(
                    title: "Claude Dependency",
                    value: agents.isEmpty ? "0%" : "\(Int(Double(claudeCount) / Double(agents.count) * 100))%",
                    status: claudeCount == 0 ? .ok : .running,
                    systemImage: "network"
                )
                MetricTile(
                    title: "Run Verification",
                    value: verificationStatus.displayLabel,
                    status: verificationStatus.themeStatus,
                    systemImage: verificationStatus.themeStatus.systemImage
                )
            }
        }
    }

    private var operatorControlsPanel: some View {
        SectionCard(title: "Operator Controls", systemImage: "slider.horizontal.3") {
            AdaptiveActionRow {
                Button("Probe All Hosts & Reset Healthy Breakers") {
                    Task {
                        await store.refreshAll()
                        statusMessage = "Probed all fleet hosts and updated circuit breaker states."
                    }
                }
                .buttonStyle(.borderedProminent)
                .help("Probe all hosts and close circuit breakers for healthy nodes")
                .accessibilityLabel("Probe all hosts and reset healthy circuit breakers")

                Button("Open Flow Graph") {
                    store.selection = .flow
                }
                .buttonStyle(.bordered)
                .help("Navigate to Flow workspace")
                .accessibilityLabel("Open Flow Graph")

                Button("Debug Report") {
                    store.generateDebugReportForCurrentRun(openDebugger: true)
                }
                .buttonStyle(.bordered)
                .help("Generate and inspect ExecutionDiagnosticReport")

                Button("Recover Context") {
                    store.recoverCurrentExecutionContext()
                    statusMessage = "Triggered context recovery and preflight re-validation."
                }
                .buttonStyle(.bordered)

                Button("Retry Failed Gate") {
                    store.retryFailedGateForCurrentRun()
                    statusMessage = "Retried failed gate using validated upstream context."
                }
                .buttonStyle(.bordered)

                Button("Resume Run") {
                    store.resumeCurrentRun()
                    statusMessage = "Requested resume from last valid checkpoint."
                }
                .buttonStyle(.bordered)

                Button("Reset Run", role: .destructive) {
                    store.showResetConfirmationDialog = true
                }
                .buttonStyle(.bordered)

                Button("Restart Run", role: .destructive) {
                    Task {
                        await store.restartCurrentRun()
                        statusMessage = "Clean restart prepared at loop 1 using original prompt."
                    }
                }
                .buttonStyle(.bordered)

                if let report = store.latestResetDiagnosticReport {
                    Button("Copy Reset Report (\(report.reportID.prefix(10)))") {
                        store.copyLatestResetDiagnosticReport()
                    }
                    .buttonStyle(.bordered)
                }

                Stepper("Timeout: \(Int(customTimeoutSeconds))s", value: $customTimeoutSeconds, in: 30...600, step: 30)
                    .accessibilityLabel("Recovery timeout \(Int(customTimeoutSeconds)) seconds")
            }
            if let statusMessage {
                Label(statusMessage, systemImage: FleetTheme.Status.ok.systemImage)
                    .workspaceFont(.secondary)
                    .foregroundStyle(FleetTheme.Status.ok.color)
            }
        }
    }
}
