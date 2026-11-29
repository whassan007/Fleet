import FleetCore
import SwiftUI

/// One-line objective-loop summary for the Flow progress row: outcome, iteration count and an expand toggle.
/// The run's validation/objective/acceptance verdicts are in `RunStatusStrip`; this only adds loop position.
struct ObjectiveProgressSummary: View {
    let record: ObjectiveRunRecord?
    let interruptedCount: Int
    @Binding var isExpanded: Bool

    var body: some View {
        if record != nil || interruptedCount > 0 {
            Button { withAnimation(.snappy(duration: 0.15)) { isExpanded.toggle() } } label: {
                HStack(spacing: FleetTheme.Spacing.xs) {
                    if let record {
                        let status = record.outcome.workspaceStatus
                        Image(systemName: status.systemImage).foregroundStyle(status.color)
                        Text("Objective loop: \(record.outcome.workspaceTitle)")
                        let maxIt = record.contract?.budget.maxIterations ?? 0
                        Text("· iteration \(record.iterations.count)/\(maxIt)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    } else {
                        Image(systemName: FleetTheme.Status.warning.systemImage).foregroundStyle(FleetTheme.Status.warning.color)
                        Text("\(interruptedCount) interrupted run\(interruptedCount == 1 ? "" : "s")")
                    }
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .foregroundStyle(.secondary)
                }
                .workspaceFont(.secondary)
                .lineLimit(1)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help(isExpanded ? "Hide objective details" : "Show objective details: criteria, verifier, critic and iteration history")
            .accessibilityLabel(isExpanded ? "Hide objective details" : "Show objective details")
        }
    }
}

/// Objective Progress: the authoritative state of the current objective loop, read from the
/// same `ObjectiveRunRecord` the runner persists. Inspecting an iteration never changes the run.
struct ObjectiveProgressPanel: View {
    @Environment(FleetStore.self) private var store
    let record: ObjectiveRunRecord?
    let isRunning: Bool
    let interrupted: [ObjectiveRunRecord]
    /// Nil fills the available height (bottom Evidence tab); a value caps the inline panel.
    var maxHeight: CGFloat? = 250
    var onRerun: (String) -> Void = { _ in }

    @State private var inspected: Int?

    var body: some View {
        if record != nil || !interrupted.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    if let record {
                        header(record)
                        details(record)
                    }
                    interruptedRuns
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, FleetTheme.Spacing.m)
                .padding(.vertical, FleetTheme.Spacing.s)
            }
            .frame(maxHeight: maxHeight ?? .infinity)
            .background(FleetTheme.Surface.panel)
        } else {
            FlowEmptyState(title: "No objective run yet",
                           message: "Run a live prompt. Evidence, verification and acceptance criteria for each iteration appear here.",
                           systemImage: "checkmark.seal")
        }
    }

    // MARK: Header

    private func header(_ record: ObjectiveRunRecord) -> some View {
        let identity = FleetRuntimeVersionIdentity.current(
            featureFlags: store.config.featureFlags,
            decisionModelSummary: record.actualWorkerAssignments.values.first ?? "Unassigned"
        )
        return HStack(spacing: FleetTheme.Spacing.s) {
            FlowStatusLabel(text: record.outcome.workspaceTitle, status: record.outcome.workspaceStatus)
            if record.explicitUIAction == .LOOP_AND_EXECUTE || record.effectiveIntent == .IMPLEMENT {
                Text("REVIEW → IMPLEMENT")
                    .workspaceFont(.metadata)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.15))
                    .foregroundStyle(Color.accentColor)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            let maxIt = record.contract?.budget.maxIterations ?? 0
            Text("Objective Iteration \(record.iterations.count)/\(maxIt)").workspaceFont(.numeric).foregroundStyle(.secondary)
            Chip(text: identity.versionIdentifier, color: .secondary)
            Chip(text: store.config.featureFlags.wazirScheduler ? "Meta:Wazir" : "Meta:Shadow",
                 color: store.config.featureFlags.wazirScheduler ? .green : .orange)
            Chip(text: store.config.featureFlags.deepseekHarness ? "Harness:DeepSeek" : "Harness:Loop",
                 color: store.config.featureFlags.deepseekHarness ? .blue : .secondary)
            Spacer()
            Text("Started \(stamp(record.startedAt)) · updated \(stamp(record.updatedAt))")
                .workspaceFont(.metadata).monospacedDigit().foregroundStyle(.secondary)
                .textSelection(.enabled)
            Button("Copy Evidence") {
                let snap = CanonicalExecutionSnapshot.build(from: record)
                let text = GlobalExecutionCopyPayloadBuilder.build(kind: .allEvidence, snapshot: snap, redactSecrets: true).text
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .help("Copy all execution evidence and verification checks")
            Button("Debug Report") {
                store.generateDebugReportForCurrentRun(openDebugger: true)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .help("Open structured ExecutionDiagnosticReport")

            Button("Retry Gate") {
                store.retryFailedGateForCurrentRun()
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .help("Retry Failed Gate using validated upstream context")

            Button("Resume") {
                store.resumeCurrentRun()
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .help("Resume Run from last valid checkpoint")

            Button("Reset Run", role: .destructive) {
                store.showResetConfirmationDialog = true
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .help("Archive current attempt, clear active state, and return to READY")

            Button("Restart") {
                Task { await store.restartCurrentRun() }
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .help("Reset and immediately start a clean execution at loop 1")
        }
    }

    // MARK: Details

    @ViewBuilder private func details(_ r: ObjectiveRunRecord) -> some View {
        Text(r.originalRequest).workspaceFont(.body).textSelection(.enabled).lineLimit(3)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: FleetTheme.Spacing.l) { contextFields(r) }
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) { contextFields(r) }
        }
        if r.effectiveIntent == .IMPLEMENT {
            implementationPipelineView(r)
        }
        if !r.remediationTasks.isEmpty {
            implementationTasksProgress(r)
        }
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: FleetTheme.Spacing.xl) {
                criteria(r)
                verdicts(r)
            }
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                criteria(r)
                verdicts(r)
            }
        }
        if !r.blockers.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                sectionTitle("Blockers", color: FleetTheme.Status.failure.color)
                ForEach(r.blockers, id: \.self) { b in
                    Label(b, systemImage: FleetTheme.Status.failure.systemImage)
                        .workspaceFont(.secondary)
                        .foregroundStyle(FleetTheme.Status.failure.color)
                        .textSelection(.enabled)
                }
            }
        }
        evidence(r)
        executionLedgerSummary(r)
        if !r.recoveryLog.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                sectionTitle("Recovery")
                ForEach(r.recoveryLog, id: \.self) { Text($0).workspaceFont(.secondary).foregroundStyle(.secondary) }
            }
        }
        iterationHistory(r)
    }

    @ViewBuilder private func contextFields(_ r: ObjectiveRunRecord) -> some View {
        labeled("Type", r.kind.displayName)
        labeled("Project", r.contract?.projectName ?? r.preflight?.resolvedPath ?? "—")
        labeled("Commit", r.contract.map { "\($0.branch) @ \($0.repositoryCommit)" } ?? "—")
        if r.kind == .codeReview {
            labeled("Inspected", "\(r.inspectedFiles.count) of \(max(r.candidateFileCount, r.inspectedFiles.count)) source files")
        }
        labeled("Tokens", "\(r.tokensUsed)")
    }

    private func verdicts(_ r: ObjectiveRunRecord) -> some View {
        let snap = CanonicalExecutionSnapshot.build(from: r)
        return VStack(alignment: .leading, spacing: 3) {
            labeled("Verifier", r.verifierVerdictSummary)
            labeled("Critic", r.criticVerdictSummary)
            labeled("Evidence completeness", snap.dimensions.evidenceCompleteness)
            labeled("Objective", snap.dimensions.objectiveAchievement)
            labeled("Acceptance", snap.dimensions.acceptanceStatus)
            labeled(r.outcome.isTerminal ? "Stop reason" : "Why another iteration", r.reason)
            if !snap.contradictions.isEmpty {
                labeled("Contradictions", "\(snap.contradictions.count) detected: " + snap.contradictions.map(\.title).joined(separator: "; "))
            }
        }
    }

    @ViewBuilder private func criteria(_ r: ObjectiveRunRecord) -> some View {
        let satisfied = Set(r.latest?.verification.criteriaSatisfied ?? [])
        let complete = r.outcome == .completed
        let totalCriteria = r.contract?.acceptanceCriteria.count ?? 0
        let passedCriteria = (r.contract?.acceptanceCriteria ?? []).filter { c in
            satisfied.contains(c.check) || (c.check == .objectiveAddressed && complete)
        }.count
        VStack(alignment: .leading, spacing: 2) {
            sectionTitle("Acceptance criteria (\(passedCriteria)/\(totalCriteria))")
            ForEach(r.contract?.acceptanceCriteria ?? []) { c in
                let ok = satisfied.contains(c.check) || (c.check == .objectiveAddressed && complete)
                Label {
                    Text(c.text).foregroundStyle(ok ? .primary : .secondary)
                } icon: {
                    Image(systemName: ok ? FleetTheme.Status.ok.systemImage : "circle")
                        .foregroundStyle(ok ? FleetTheme.Status.ok.color : .secondary)
                }
                .workspaceFont(.secondary)
                .accessibilityLabel("\(c.text): \(ok ? "satisfied" : "outstanding")")
            }
        }
        .frame(maxWidth: 420, alignment: .leading)
    }

    @ViewBuilder private func implementationTasksProgress(_ r: ObjectiveRunRecord) -> some View {
        let verifiedCount = r.remediationTasks.filter { $0.status == .verified || $0.status == .completed }.count
        VStack(alignment: .leading, spacing: 3) {
            sectionTitle("Implementation Tasks (\(verifiedCount)/\(r.remediationTasks.count))")
            ProgressView(value: Double(verifiedCount), total: Double(max(1, r.remediationTasks.count)))
                .progressViewStyle(.linear)
            ForEach(r.remediationTasks.prefix(8)) { task in
                let done = task.status == .verified || task.status == .completed
                Label {
                    Text("\(task.title) [\(task.status.rawValue)]")
                        .foregroundStyle(done ? .primary : .secondary)
                } icon: {
                    Image(systemName: done ? FleetTheme.Status.ok.systemImage : "hammer")
                        .foregroundStyle(done ? FleetTheme.Status.ok.color : .secondary)
                }
                .workspaceFont(.secondary)
            }
        }
    }

    @ViewBuilder private func implementationPipelineView(_ r: ObjectiveRunRecord) -> some View {
        let stages = [
            "Review", "Validate Findings", "Implementation Plan", "Apply Changes",
            "Build", "Test", "Verify", "Critic", "Acceptance"
        ]
        let latestState = r.stateTransitionHistory.last?.toState
        let activeStageIndex: Int = {
            if r.outcome == .completed { return stages.count }
            switch latestState {
            case .REVIEWING, .RECOMMENDATIONS_READY: return 1
            case .PLANNING, .IMPLEMENTATION_PLANNING: return 2
            case .IMPLEMENTING, .REMEDIATING: return 3
            case .BUILDING: return 4
            case .TESTING: return 5
            case .VERIFYING: return 6
            case .CRITIC_REVIEW: return 7
            case .ACCEPTANCE_READY, .COMPLETED: return 8
            default: return 3
            }
        }()
        VStack(alignment: .leading, spacing: 4) {
            sectionTitle("Implementation Pipeline (9 stages)")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(stages.enumerated()), id: \.offset) { idx, name in
                        let isDone = idx < activeStageIndex
                        let isCurrent = idx == activeStageIndex && !r.outcome.isTerminal
                        Text(name)
                            .workspaceFont(.metadata)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(isDone ? FleetTheme.Status.ok.color.opacity(0.18) : (isCurrent ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.1)))
                            .foregroundStyle(isDone ? FleetTheme.Status.ok.color : (isCurrent ? Color.accentColor : .secondary))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                        if idx < stages.count - 1 {
                            Image(systemName: "arrow.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func executionLedgerSummary(_ r: ObjectiveRunRecord) -> some View {
        let ledger = r.ledger
        VStack(alignment: .leading, spacing: 3) {
            sectionTitle("Execution Ledger (§26)")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FleetTheme.Spacing.m) {
                    labeled("Project", ledger.projectID)
                    labeled("Entries", "\(ledger.entries.count)")
                    labeled("Authoritative", "\(ledger.authoritativeContext.count)")
                    labeled("Quarantined", "\(ledger.quarantinedCount)")
                    labeled("Rejected", "\(ledger.rejectedClaims.count)")
                    labeled("Attribution", r.attribution.rawValue)
                }
                VStack(alignment: .leading, spacing: 2) {
                    labeled("Project", ledger.projectID)
                    labeled("Entries", "\(ledger.entries.count) (authoritative \(ledger.authoritativeContext.count), quarantined \(ledger.quarantinedCount), rejected \(ledger.rejectedClaims.count))")
                    labeled("Attribution", r.attribution.rawValue)
                }
            }
            if let latestAuth = ledger.authoritativeContext.last {
                Text("Latest authoritative: \(latestAuth.content)")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
        }
    }

    @ViewBuilder private func evidence(_ r: ObjectiveRunRecord) -> some View {
        let items = (r.preflight?.checks ?? []) + (r.latest?.evidence ?? [])
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                sectionTitle("Evidence")
                ForEach(items, id: \.self) { Text("• \($0)").workspaceFont(.secondary).foregroundStyle(.secondary).textSelection(.enabled) }
                if !r.inspectedFiles.isEmpty {
                    Text("Files: " + r.inspectedFiles.prefix(12).joined(separator: ", ") + (r.inspectedFiles.count > 12 ? " …" : ""))
                        .workspaceFont(.monoSmall).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
        }
    }

    // MARK: Iteration history

    @ViewBuilder private func iterationHistory(_ r: ObjectiveRunRecord) -> some View {
        if !r.iterations.isEmpty {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                sectionTitle("Iteration history (inspecting does not change the run)")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(r.iterations) { it in
                            let status = it.outcome.workspaceStatus
                            Button { inspected = inspected == it.number ? nil : it.number } label: {
                                HStack(spacing: FleetTheme.Spacing.xs) {
                                    Image(systemName: status.systemImage).foregroundStyle(status.color)
                                    Text("#\(it.number)").monospacedDigit()
                                    if it.measurableProgress { Image(systemName: "arrow.up.right").foregroundStyle(.secondary) }
                                }
                                .workspaceFont(.secondary)
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 6)
                                    .fill(inspected == it.number ? FleetTheme.Surface.border : FleetTheme.Surface.raised))
                            }
                            .buttonStyle(.plain)
                            .help("Iteration \(it.number): \(it.outcome.workspaceTitle)\(it.measurableProgress ? ", measurable progress" : "")")
                            .accessibilityLabel("Iteration \(it.number), \(it.outcome.workspaceTitle)")
                            .accessibilityAddTraits(inspected == it.number ? .isSelected : [])
                        }
                    }
                }
                if let n = inspected, let it = r.iterations.first(where: { $0.number == n }) {
                    iterationDetail(it)
                }
            }
        }
    }

    private func iterationDetail(_ it: IterationRecord) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FleetTheme.Spacing.m) { iterationContext(it) }
                VStack(alignment: .leading, spacing: 3) { iterationContext(it) }
            }
            labeled("Actions", it.actions.joined(separator: " · "))
            labeled("Evidence", it.evidence.joined(separator: " · "))
            labeled("Verified improvement", it.measurableProgress
                ? "yes — criteria \(it.metrics.criteriaCompleted), findings \(it.metrics.verifiedFindings), tests passed \(it.metrics.testsPassed)"
                : "none measured")
            if !it.rejectedClaims.isEmpty { labeled("Rejected claims", it.rejectedClaims.joined(separator: ", ")) }
            if let reason = it.criticInvalidReason { labeled("Critic verdict rejected", reason) }
            labeled(it.outcome.workspaceTitle, it.reason)
            DisclosureGroup("Deliverable excerpt") {
                Text(it.deliverableExcerpt).workspaceFont(.monoSmall).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .workspaceFont(.secondary)
        }
        .padding(FleetTheme.Spacing.s)
        .background(RoundedRectangle(cornerRadius: FleetTheme.Radius.control).fill(FleetTheme.Surface.raised))
    }

    @ViewBuilder private func iterationContext(_ it: IterationRecord) -> some View {
        labeled("Prompt version", it.promptVersion)
        labeled("Worker", "\(it.model) @ \(it.worker)")
        labeled("When", "\(stamp(it.startedAt)) → \(stamp(it.finishedAt))")
    }

    @ViewBuilder private var interruptedRuns: some View {
        if !interrupted.isEmpty, !isRunning {
            VStack(alignment: .leading, spacing: 3) {
                sectionTitle("Interrupted by a restart", color: FleetTheme.Status.warning.color)
                ForEach(interrupted.prefix(3)) { run in
                    HStack {
                        Text(run.originalRequest).workspaceFont(.secondary).lineLimit(1)
                        Spacer()
                        Button("Re-run with preflight") { onRerun(run.originalRequest) }
                            .workspaceFont(.secondary)
                            .buttonStyle(.borderless)
                            .help("Run this objective again, starting with a fresh preflight")
                    }
                }
            }
        }
    }

    // MARK: Helpers

    private func sectionTitle(_ text: String, color: Color = .secondary) -> some View {
        Text(text).workspaceFont(.metadata).fontWeight(.semibold).foregroundStyle(color)
    }

    private func labeled(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: FleetTheme.Spacing.xs) {
            Text(label + ":").workspaceFont(.metadata).fontWeight(.semibold).foregroundStyle(.secondary)
            Text(value).workspaceFont(.secondary).textSelection(.enabled).lineLimit(3)
        }
    }

    private func stamp(_ d: Date) -> String { ExactTimestampFormatter.localDisplay(d) }
}
