import FleetCore
import SwiftUI

struct ActivityView: View {
    @Environment(FleetStore.self) private var store

    private var selectedOperation: OperationRecord? {
        if let id = store.selectedOperation, let op = store.state.operation(id) {
            return op
        }
        return store.state.operations.first
    }

    var body: some View {
        @Bindable var store = store
        if store.state.operations.isEmpty {
            WorkspacePage(
                title: "Activity",
                subtitle: "Execution history, stage logs, and canonical run status.",
                systemImage: "list.bullet.rectangle",
                scrollable: false
            ) {
                ContentUnavailableView(
                    "No operations yet",
                    systemImage: "list.bullet.rectangle",
                    description: Text("Type a command above, e.g. `add model qwen2.5 on machine jetson`.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            AdaptiveSplit(narrowBehavior: .inspector(title: "Operation Inspector")) {
                WorkspacePage(
                    title: "Activity",
                    subtitle: "\(store.state.operations.count) operation(s) · Execution progress is tracked separately from validation.",
                    systemImage: "list.bullet.rectangle",
                    scrollable: false
                ) {
                    Button {
                        store.workspace.toggleInspector()
                    } label: {
                        Label(store.workspace.isInspectorVisible ? "Hide Details" : "Inspect", systemImage: "sidebar.trailing")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Toggle operation inspector (⌥⌘I)")
                    .accessibilityLabel("Toggle operation inspector")

                    Button("Clear Finished") {
                        store.send(.clearFinishedOperations)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!store.state.operations.contains { $0.phase.isTerminal })
                    .help("Clear finished operations from the list")
                    .accessibilityLabel("Clear finished operations")
                } content: {
                    if let selected = selectedOperation {
                        SectionCard(
                            title: "Selected Operation Status",
                            subtitle: selected.plan.summary,
                            systemImage: "waveform.path.ecg"
                        ) {
                            RunStatusStrip(
                                summary: RunStatusSummary.from(operation: selected),
                                compact: store.workspace.layout.profile <= .laptop
                            )
                        }
                    }
                    List(selection: $store.selectedOperation) {
                        ForEach(store.state.operations) { op in
                            OperationRow(op: op)
                                .tag(op.id)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    store.selectedOperation = op.id
                                    store.workspace.setInspector(visible: true)
                                }
                        }
                    }
                    .listStyle(.inset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } secondary: {
                if let op = selectedOperation {
                    OperationDetail(op: op)
                } else {
                    ContentUnavailableView("Select an operation", systemImage: "sidebar.right")
                }
            }
        }
    }
}

extension OperationPhase {
    var themeStatus: FleetTheme.Status {
        switch self {
        case .running: .running
        case .succeeded: .neutral
        case .failed: .failure
        case .cancelled: .warning
        }
    }

    var color: Color { themeStatus.color }

    var symbol: String {
        switch self {
        case .running: "arrow.triangle.2.circlepath"
        case .succeeded: "flag.checkered"
        case .failed: "xmark.octagon.fill"
        case .cancelled: "stop.circle.fill"
        }
    }

    /// Distinguishes execution completion from verified objective success.
    var executionDisplayLabel: String {
        switch self {
        case .running: "Executing"
        case .succeeded: "Execution finished"
        case .failed: "Failed"
        case .cancelled: "Cancelled"
        }
    }
}

struct OperationRow: View {
    var op: OperationRecord

    var body: some View {
        let summary = RunStatusSummary.from(operation: op)
        return VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: FleetTheme.Spacing.s) {
                Text(op.plan.summary)
                    .workspaceFont(.bodyEmphasis)
                    .lineLimit(2)
                Spacer(minLength: FleetTheme.Spacing.s)
                StatusBadge(op.phase.executionDisplayLabel, status: op.phase.themeStatus, systemImage: op.phase.symbol)
            }
            AdaptiveActionRow(spacing: FleetTheme.Spacing.s) {
                Text(summary.executionLabel)
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
                Text("Validation: \(summary.validation.rawValue)")
                    .workspaceFont(.secondary)
                    .foregroundStyle(RunStatusSummary.tone(summary.validation).themeStatus.color)
                if op.dryRun {
                    StatusBadge("Dry run", status: .simulated)
                }
                Text(op.startedAt, style: .time)
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
                if op.phase == .running {
                    let q = op.progressQuantification()
                    Text(q.formatted)
                        .workspaceFont(.numeric)
                        .foregroundStyle(FleetTheme.Status.running.color)
                }
            }
            if op.phase == .running {
                ProgressView(value: op.progressQuantification().fractionComplete)
                    .accessibilityLabel("Execution progress")
            }
        }
        .padding(.vertical, FleetTheme.Spacing.xs)
        .accessibilityElement(children: .combine)
    }
}

struct OperationDetail: View {
    @Environment(FleetStore.self) private var store
    var op: OperationRecord
    @State private var follow = true

    var body: some View {
        let summary = RunStatusSummary.from(operation: op)
        let isCompact = store.workspace.layout.profile <= .laptop

        return VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                HStack(alignment: .top, spacing: FleetTheme.Spacing.s) {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        Text(op.plan.summary)
                            .workspaceFont(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        AdaptiveActionRow(spacing: FleetTheme.Spacing.s) {
                            StatusBadge(op.phase.executionDisplayLabel, status: op.phase.themeStatus, systemImage: op.phase.symbol)
                            if op.dryRun {
                                StatusBadge("Dry run", status: .simulated)
                            }
                            if let end = op.finishedAt {
                                Text(String(format: "%.1fs", end.timeIntervalSince(op.startedAt)))
                                    .workspaceFont(.numeric)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Spacer(minLength: FleetTheme.Spacing.s)
                    if op.phase == .running {
                        Button("Cancel", role: .destructive) { store.cancel(op.id) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("Cancel running operation")
                            .accessibilityLabel("Cancel operation")
                    }
                }

                // Canonical status indicators derived from RunStatusSummary (wrapped cleanly for narrow inspector)
                AdaptiveActionRow(spacing: FleetTheme.Spacing.xs) {
                    StatusBadge("Exec: \(summary.executionLabel)", status: summary.isExecuting ? .running : (summary.stagesFailed > 0 ? .failure : .neutral))
                    StatusBadge("Validation: \(summary.validation.rawValue)", status: RunStatusSummary.tone(summary.validation).themeStatus)
                    StatusBadge("Objective: \(summary.objective.rawValue)", status: RunStatusSummary.tone(summary.objective).themeStatus)
                    if !isCompact {
                        StatusBadge("Acceptance: \(summary.acceptance.rawValue)", status: RunStatusSummary.tone(summary.acceptance).themeStatus)
                        StatusBadge("Release: \(summary.release.rawValue)", status: RunStatusSummary.tone(summary.release).themeStatus)
                    }
                }
            }

            if case .failed(let why) = op.phase {
                Label(why, systemImage: FleetTheme.Status.failure.systemImage)
                    .workspaceFont(.body)
                    .foregroundStyle(FleetTheme.Status.failure.color)
                    .textSelection(.enabled)
            }

            if op.phase == .running {
                let q = op.progressQuantification()
                HStack(spacing: FleetTheme.Spacing.s) {
                    ProgressView(value: q.fractionComplete)
                    Text(q.formatted)
                        .workspaceFont(.numeric)
                        .foregroundStyle(FleetTheme.Status.running.color)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Execution progress \(q.formatted)")
            }

            VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                Text("Stages (\(summary.executionLabel))")
                    .workspaceFont(.bodyEmphasis)
                ForEach(op.plan.steps) { step in
                    StepRow(
                        step: step,
                        status: op.steps[step.id] ?? .pending,
                        quantification: op.stepProgressQuantification(for: step.id)
                    )
                }
            }

            Divider()

            AdaptiveActionRow {
                Text("Log (\(op.log.count))").workspaceFont(.headline)
                Toggle("Follow", isOn: $follow)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .help("Auto-scroll to latest log line")
                Button("Copy Log") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(op.log.map { "[\($0.level.rawValue)] \($0.text)" }.joined(separator: "\n"), forType: .string)
                }
                .controlSize(.small)
                .help("Copy full operation log to clipboard")
                .accessibilityLabel("Copy operation log")
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(op.log) { line in
                            Text(line.text)
                                .workspaceFont(.monoSmall)
                                .foregroundStyle(color(line.level))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                                .id(line.id)
                        }
                    }
                    .padding(FleetTheme.Spacing.s)
                }
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                .onChange(of: op.log.last?.id) { _, last in
                    if follow, let last { proxy.scrollTo(last, anchor: .bottom) }
                }
            }
        }
        .padding(FleetTheme.Spacing.m)
    }

    private func color(_ l: LogLine.Level) -> Color {
        switch l {
        case .info: .primary
        case .output: .secondary
        case .warning: FleetTheme.Status.warning.color
        case .error: FleetTheme.Status.failure.color
        }
    }
}

struct StepRow: View {
    var step: PlanStep
    var status: StepStatus
    var quantification: TaskProgressQuantification? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: FleetTheme.Spacing.s) {
            icon
                .frame(width: FleetTheme.IconSize.regular)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: FleetTheme.Spacing.s) {
                    Text(step.title).workspaceFont(.body)
                    Text(statusText)
                        .workspaceFont(.secondary)
                        .foregroundStyle(statusColor)
                }
                switch status {
                case .running(let p, let detail):
                    AdaptiveActionRow(spacing: FleetTheme.Spacing.s) {
                        if let frac = quantification?.fractionComplete ?? p {
                            ProgressView(value: frac).frame(maxWidth: 180)
                        } else {
                            ProgressView().controlSize(.mini)
                        }
                        if let q = quantification {
                            Text(q.formatted)
                                .workspaceFont(.numeric)
                                .foregroundStyle(FleetTheme.Status.running.color)
                        }
                        if let detail {
                            Text(detail)
                                .workspaceFont(.secondary)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                case .failed(let m):
                    Text(m).workspaceFont(.secondary).foregroundStyle(FleetTheme.Status.failure.color).textSelection(.enabled)
                case .skipped(let m):
                    Text(m).workspaceFont(.secondary).foregroundStyle(.secondary)
                case .succeeded(let m?):
                    Text(m).workspaceFont(.secondary).foregroundStyle(.secondary)
                default:
                    EmptyView()
                }
            }
        }
    }

    private var statusText: String {
        switch status {
        case .pending: "Pending"
        case .running: "Running"
        case .succeeded: "Completed"
        case .failed: "Failed"
        case .skipped: "Skipped"
        }
    }

    private var statusColor: Color {
        switch status {
        case .pending, .skipped, .succeeded: .secondary
        case .running: FleetTheme.Status.running.color
        case .failed: FleetTheme.Status.failure.color
        }
    }

    @ViewBuilder private var icon: some View {
        switch status {
        case .pending:
            Image(systemName: "circle").foregroundStyle(.secondary)
        case .running:
            ProgressView().controlSize(.mini)
        case .succeeded:
            Image(systemName: "checkmark.circle").foregroundStyle(.secondary)
        case .failed:
            Image(systemName: FleetTheme.Status.failure.systemImage).foregroundStyle(FleetTheme.Status.failure.color)
        case .skipped:
            Image(systemName: "minus.circle").foregroundStyle(.secondary)
        }
    }
}
