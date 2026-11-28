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

    var body: some View {
        switch workspace {
        case .orchestrationStudio:
            VisualOrchestrationStudioView()
        case .gitOperations:
            GitOperationsWorkspaceView()
        default:
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Image(systemName: workspace.symbol).font(.title2).foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(workspace.rawValue).font(.title2.weight(.semibold))
                            Text(workspace.purpose).font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Chip(text: "LIVE TELEMETRY", color: .green)
                    }
                    Divider()
                    workspaceBody
                }
                .padding(20)
            }
            .task { await refreshWorkspaceState() }
        }
    }

    @ViewBuilder private var workspaceBody: some View {
        switch workspace {
        case .commandCenter:
            VStack(alignment: .leading, spacing: 12) {
                Text("8 Operating Modes").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220))], spacing: 10) {
                    ForEach(OperatingModeRegistry.defaultContracts) { c in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(c.slashCommand).font(.callout.monospaced().weight(.semibold))
                                Spacer()
                                Chip(text: c.defaultPattern.displayName, color: .blue)
                            }
                            Text(c.title).font(.subheadline.weight(.medium))
                            Text(c.purpose).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        .padding(10)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                Text("Active & Historical Missions (\(missions.count))").font(.headline)
                if missions.isEmpty {
                    Text("No missions recorded yet. Run the Experiment Lab demos or execute a workflow in Studio.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(missions) { m in
                        HStack {
                            Text(m.configuration.name).font(.callout.weight(.medium))
                            Chip(text: m.lifecycleState.rawValue, color: .blue)
                            Chip(text: m.configuration.autonomy.rawValue, color: .orange)
                            Spacer()
                            if let art = m.bestValidatedArtifactID {
                                Text("Best: \(art)").font(.caption.monospaced()).foregroundStyle(.green)
                            }
                        }
                        .padding(8)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }

        case .experimentLab:
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("10 Mandatory End-to-End Demonstration Missions (Demos A–J)").font(.headline)
                    Spacer()
                    Button(isRunningDemos ? "Running Demos A–J…" : "Run All 10 Demos") {
                        runAllDemos()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isRunningDemos)
                }
                ForEach(demoOutcomes) { d in
                    HStack(alignment: .top, spacing: 10) {
                        Chip(text: "Demo \(d.demoCode)", color: d.succeeded ? .green : .red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.title).font(.callout.weight(.semibold))
                            Text(d.summary).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(d.succeeded ? "PASS" : "FAIL")
                            .font(.caption.monospaced().weight(.bold))
                            .foregroundStyle(d.succeeded ? .green : .red)
                    }
                    .padding(10)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                }
            }

        case .governance:
            VStack(alignment: .leading, spacing: 12) {
                Text("Mission YAML Configuration & Server-Side Validation").font(.headline)
                Text(yamlPreview).font(.caption.monospaced())
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                Text("Tamper-Evident Audit Trail (\(auditEvents.count) events)").font(.headline)
                ForEach(auditEvents.suffix(12)) { ev in
                    HStack {
                        Text("#\(ev.sequence)").font(.caption.monospaced())
                        Text(ev.action).font(.caption.weight(.semibold))
                        Text(ev.details).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        Text(String(ev.eventHash.prefix(10))).font(.caption2.monospaced()).foregroundStyle(.secondary)
                    }
                }
            }

        case .knowledgeCenter:
            VStack(alignment: .leading, spacing: 10) {
                Text("12 Improvement Strategies").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220))], spacing: 8) {
                    ForEach(ImprovementStrategyKind.allCases) { s in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.rawValue).font(.caption.monospaced().weight(.semibold))
                            Text(s.actionDescription).font(.caption2).foregroundStyle(.secondary)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }

        default:
            VStack(alignment: .leading, spacing: 10) {
                Text("Fleet Core Control Plane — \(workspace.rawValue)").font(.headline)
                Text("Online hosts: \(store.state.onlineCount)/\(store.state.hostOrder.count) · Running ops: \(store.state.runningOperations.count)")
                    .font(.callout).foregroundStyle(.secondary)
                Text("16 Visual Telemetry Artifacts supported and derived from real execution telemetry.")
                    .font(.caption).foregroundStyle(.secondary)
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
}
