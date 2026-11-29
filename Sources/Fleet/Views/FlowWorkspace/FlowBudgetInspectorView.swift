import AppKit
import FleetCore
import SwiftUI

/// Authoritative Budget Governance view shared by the Flow Inspector `Budgets` tab,
/// the Flow Bottom `Budgets` workspace, and Fleet Resources `Budgets`.
struct FlowBudgetInspectorView: View {
    @Environment(FleetStore.self) private var store

    var liveRun: LiveAgentRun?
    var compact: Bool = true

    @State private var selectedScope: BudgetGovernanceScope = .run
    @State private var entries: [BudgetLedgerEntry] = []
    @State private var snapshot: AuthoritativeRunBudgetSnapshot?
    @State private var editingEntry: BudgetLedgerEntry?
    @State private var editLimitText: String = ""
    @State private var editReasonText: String = "Manual operator adjustment"
    @State private var statusBanner: String?
    @State private var isLoading = false

    private var runID: String? {
        liveRun?.objectiveRecord?.id ?? liveRun?.workflowID?.uuidString
    }

    private var projectID: String {
        liveRun?.objectiveRecord?.projectKey ?? store.activeProjectID
    }

    var body: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            headerSection
            if let record = liveRun?.objectiveRecord, record.outcome == .pausedBudgetExhausted {
                pausedExhaustionBanner(record)
            }
            if let snap = snapshot, !snap.warnings.isEmpty {
                warningsCard(snap.warnings)
            }
            if let statusBanner {
                Text(statusBanner)
                    .workspaceFont(.secondary)
                    .foregroundStyle(FleetTheme.Status.ok.color)
                    .padding(FleetTheme.Spacing.xs)
                    .background(FleetTheme.Status.ok.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
            }
            scopeAndModeControls
            if let snap = snapshot {
                estimatedRemainingCard(snap)
            }
            dimensionsSection
            if !entries.isEmpty {
                modificationHistorySection
            }
            exportActionsRow
        }
        .task(id: "\(runID ?? "none")-\(selectedScope.rawValue)-\(liveRun?.objectiveRecord?.updatedAt.timeIntervalSince1970 ?? 0)") {
            await reloadLedger()
        }
        .sheet(item: $editingEntry) { entry in
            editLimitSheet(entry)
        }
    }

    // MARK: - Header & Exhaustion Banner

    private var headerSection: some View {
        HStack(spacing: FleetTheme.Spacing.s) {
            Label("Wazir Budget Governance", systemImage: "chart.pie.fill")
                .workspaceFont(.headline)
            Spacer()
            if let disp = liveRun?.objectiveRecord?.budgetTerminalDisposition {
                Chip(
                    text: disp.rawValue,
                    color: disp == .completedVerified ? .green : (disp.isExhausted ? .orange : .blue)
                )
            }
            Button {
                Task { await reloadLedger() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("Refresh authoritative budget ledger")
        }
    }

    private func pausedExhaustionBanner(_ record: ObjectiveRunRecord) -> some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            Label("PAUSED — Budget Exhausted (Checkpoint & Deliverables Preserved)", systemImage: "pause.circle.fill")
                .workspaceFont(.bodyEmphasis)
                .foregroundStyle(FleetTheme.Status.warning.color)
            if let est = record.minimumAdditionalWorkEstimate {
                Text(est.rationale)
                    .workspaceFont(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Estimated minimum work: +\(est.estimatedAdditionalInternalIterations) internal iter · +\(est.estimatedAdditionalTokens) tok · +\(Int(est.estimatedAdditionalSeconds))s")
                    .workspaceFont(.monoSmall)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: FleetTheme.Spacing.s) {
                Button("Extend (+1 Loop, +40k tok) & Resume") {
                    liveRun?.resumePausedRun(additionalUserLoops: 1, additionalTokens: 40_000, additionalSeconds: 600)
                    statusBanner = "Resumed from checkpoint \(record.deepseekCheckpointID ?? "latest") with authorized extension."
                }
                .buttonStyle(.borderedProminent)
                Button("Stop & Preserve Deliverable") {
                    liveRun?.stopAndPreservePausedRun()
                    statusBanner = "Stopped cleanly; deliverables and verification evidence preserved."
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.small)
        }
        .padding(FleetTheme.Spacing.m)
        .background(FleetTheme.Status.warning.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(FleetTheme.Status.warning.color.opacity(0.35)))
    }

    private func warningsCard(_ warnings: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Budget Warnings", systemImage: "exclamationmark.triangle.fill")
                .workspaceFont(.bodyEmphasis)
                .foregroundStyle(FleetTheme.Status.warning.color)
            ForEach(warnings, id: \.self) { w in
                Text("• \(w)").workspaceFont(.secondary).foregroundStyle(.secondary)
            }
        }
        .padding(FleetTheme.Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FleetTheme.Status.warning.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    }

    // MARK: - Scope & Mode Controls

    private var scopeAndModeControls: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            Picker("Scope", selection: $selectedScope) {
                ForEach(BudgetGovernanceScope.allCases) { s in
                    Text(s.displayName).tag(s)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if let liveRun {
                HStack(spacing: FleetTheme.Spacing.s) {
                    Text("Mode:").workspaceFont(.secondary).foregroundStyle(.secondary)
                    Picker("Allocation Mode", selection: Binding(
                        get: { liveRun.budgetAllocationMode },
                        set: { liveRun.budgetAllocationMode = $0 }
                    )) {
                        ForEach(BudgetAllocationMode.allCases) { m in
                            Text(m.displayName).tag(m)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    Spacer()
                    if let rid = runID {
                        Button("+1 Loop") {
                            Task { await extendDimension(.userOrchestrationLoops, by: 1, runID: rid) }
                        }
                        .controlSize(.mini)
                        .buttonStyle(.bordered)
                        Button("+40k Tok") {
                            Task { await extendDimension(.inputOutputTokens, by: 40_000, runID: rid) }
                        }
                        .controlSize(.mini)
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    private func estimatedRemainingCard(_ snap: AuthoritativeRunBudgetSnapshot) -> some View {
        HStack(spacing: FleetTheme.Spacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text("User Loops").workspaceFont(.metadata).foregroundStyle(.secondary)
                Text("\(snap.userLoopsUsed)/\(snap.userLoopsAuthorized)").workspaceFont(.mono).monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Internal Iters").workspaceFont(.metadata).foregroundStyle(.secondary)
                Text(snap.internalIterationsAuthorized == Int.max ? "\(snap.internalIterationsUsed)/∞" : "\(snap.internalIterationsUsed)/\(snap.internalIterationsAuthorized)")
                    .workspaceFont(.mono).monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Retries / Failovers").workspaceFont(.metadata).foregroundStyle(.secondary)
                Text("\(snap.recoveryRetriesUsed) / \(snap.workerFailoversUsed)").workspaceFont(.mono).monospacedDigit()
            }
            Spacer()
            if let estCost = snap.estimatedRemainingCostUSD {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Est. Remaining").workspaceFont(.metadata).foregroundStyle(.secondary)
                    Text(String(format: "$%.4f", estCost)).workspaceFont(.mono).monospacedDigit()
                }
            }
        }
        .padding(FleetTheme.Spacing.s)
        .background(FleetTheme.Surface.raised, in: RoundedRectangle(cornerRadius: 6))
    }

    // MARK: - 12 Separated Dimensions

    private var dimensionsSection: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
            Text("\(selectedScope.displayName) Allocations (\(entries.count))")
                .workspaceFont(.bodyEmphasis)
            if entries.isEmpty {
                Text("No budget entries recorded for \(selectedScope.displayName) scope yet. Start or select a run to inspect live Wazir allocations.")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
                    .padding(FleetTheme.Spacing.s)
            } else {
                ForEach(entries) { entry in
                    dimensionRow(entry)
                }
            }
        }
    }

    private func dimensionRow(_ entry: BudgetLedgerEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: FleetTheme.Spacing.xs) {
                Text(entry.dimension.displayName).workspaceFont(.bodyEmphasis)
                Chip(text: entry.limitKind.displayName, color: entry.limitKind == .hard ? .red : .blue)
                Chip(text: entry.responsibleAuthority.rawValue, color: .secondary)
                Chip(
                    text: entry.isMeasured ? entry.configurationProvenance.displayName : "Not Measured",
                    color: entry.isMeasured ? .green : .orange
                )
                Spacer()
                Button("Edit") {
                    editingEntry = entry
                    editLimitText = entry.dimension.isIntegerQuantity
                        ? "\(Int(entry.currentAuthorizedAllocation.rounded()))"
                        : String(format: "%.2f", entry.currentAuthorizedAllocation)
                }
                .buttonStyle(.borderless)
                .controlSize(.mini)
            }
            HStack(spacing: FleetTheme.Spacing.m) {
                Text("Used: \(entry.dimension.format(entry.actualConsumption))")
                Text("Reserved: \(entry.dimension.format(entry.reservedResources))")
                Text("Remaining: \(entry.dimension.format(entry.remainingAllocation, isUnrestricted: entry.isUnrestrictedIterationCeiling))")
                Spacer()
                Text("Auth: \(entry.dimension.format(entry.currentAuthorizedAllocation, isUnrestricted: entry.isUnrestrictedIterationCeiling)) (orig \(entry.dimension.format(entry.originalAllocation)))")
                    .foregroundStyle(.secondary)
            }
            .workspaceFont(.monoSmall)
            if !entry.isUnrestrictedIterationCeiling && entry.currentAuthorizedAllocation > 0 {
                ProgressView(value: entry.utilizationFraction)
                    .tint(entry.isExhausted ? FleetTheme.Status.failure.color : (entry.isNearExhaustionWarning ? FleetTheme.Status.warning.color : .accentColor))
            }
        }
        .padding(FleetTheme.Spacing.s)
        .background(FleetTheme.Surface.raised, in: RoundedRectangle(cornerRadius: 6))
    }

    // MARK: - Modification History & Export

    private var modificationHistorySection: some View {
        let history = entries.flatMap { e in
            e.modificationHistory.map { (e.dimension, $0) }
        }.sorted { $0.1.timestampUTC > $1.1.timestampUTC }
        return DisclosureGroup("Modification History (\(history.count))") {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(history.prefix(25).enumerated()), id: \.offset) { _, pair in
                    let (dim, mod) = pair
                    Text("[\(mod.timestampUTC)] \(dim.displayName): \(dim.format(mod.previousAllocation)) → \(dim.format(mod.newAllocation)) by \(mod.authority.rawValue) (\(mod.reason))")
                        .workspaceFont(.monoSmall)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
        }
        .workspaceFont(.secondary)
    }

    private var exportActionsRow: some View {
        HStack(spacing: FleetTheme.Spacing.s) {
            Button("Copy Ledger JSON") { copyLedgerJSON() }
            Button("Copy Budget Summary") { copyBudgetSummary() }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func editLimitSheet(_ entry: BudgetLedgerEntry) -> some View {
        NavigationStack {
            Form {
                Section("Dimension") {
                    Text("\(entry.dimension.displayName) (\(entry.scope.displayName))")
                    Text("Consumed: \(entry.dimension.format(entry.actualConsumption)) · Hard ceiling: \(entry.dimension.format(entry.hardCeiling))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Authorized Allocation") {
                    TextField("New limit", text: $editLimitText)
                    TextField("Reason", text: $editReasonText)
                }
            }
            .navigationTitle("Edit Budget Limit")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { editingEntry = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Authorize") {
                        if let val = Double(editLimitText.trimmingCharacters(in: .whitespacesAndNewlines)) {
                            let targetID = entry.budgetID
                            let reason = editReasonText
                            Task {
                                _ = try? await store.controlPlane.budgetLedger.setAuthorizedLimit(
                                    budgetID: targetID,
                                    newAllocation: val,
                                    authority: .userOperator,
                                    reason: reason
                                )
                                await reloadLedger()
                                editingEntry = nil
                            }
                        }
                    }
                }
            }
        }
        .frame(minWidth: 380, minHeight: 260)
    }

    // MARK: - Actions

    private func reloadLedger() async {
        isLoading = true
        defer { isLoading = false }
        let ledger = await store.controlPlane.budgetLedger
        let loadedEntries = await ledger.entries(
            projectID: selectedScope == .global ? nil : projectID,
            runID: [.run, .loop, .stage, .agent].contains(selectedScope) ? runID : nil,
            scope: selectedScope
        )
        let snap: AuthoritativeRunBudgetSnapshot? = if let rid = runID {
            await ledger.runSnapshot(runID: rid, projectID: projectID)
        } else {
            nil
        }
        await MainActor.run {
            self.entries = loadedEntries
            self.snapshot = snap
        }
    }

    private func extendDimension(_ dim: BudgetDimension, by amount: Double, runID: String) async {
        let ctx = BudgetScopeContext(projectID: projectID, runID: runID)
        guard let bid = ctx.budgetID(scope: .run, dimension: dim) else { return }
        _ = try? await store.controlPlane.budgetLedger.requestExtension(
            budgetID: bid,
            additionalAmount: amount,
            authority: .userOperator,
            reason: "Manual operator extension from Flow Inspector",
            raiseHardCeilingIfUser: true
        )
        await reloadLedger()
        await MainActor.run {
            statusBanner = "Extended \(dim.displayName) by \(dim.format(amount))."
        }
    }

    private func copyLedgerJSON() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let payload: String
        if let snap = snapshot, let data = try? enc.encode(snap), let s = String(data: data, encoding: .utf8) {
            payload = s
        } else if let data = try? enc.encode(entries), let s = String(data: data, encoding: .utf8) {
            payload = s
        } else {
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(payload, forType: .string)
        statusBanner = "Copied authoritative budget ledger JSON to clipboard."
    }

    private func copyBudgetSummary() {
        var lines = ["# Wazir Authoritative Budget Summary"]
        if let snap = snapshot {
            lines.append("- Run: \(snap.runID) · Mode: \(snap.allocationMode.displayName) · Disposition: \(snap.terminalDisposition.rawValue)")
        }
        for e in entries {
            lines.append("- \(e.dimension.displayName) [\(e.limitKind.displayName), \(e.responsibleAuthority.rawValue)]: used \(e.dimension.format(e.actualConsumption)) / auth \(e.dimension.format(e.currentAuthorizedAllocation, isUnrestricted: e.isUnrestrictedIterationCeiling)) (rem \(e.dimension.format(e.remainingAllocation, isUnrestricted: e.isUnrestrictedIterationCeiling)))")
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        statusBanner = "Copied budget summary to clipboard."
    }
}
