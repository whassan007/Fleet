import FleetCore
import SwiftUI

/// Everything the inspector shows for one Flow block, built from the canonical run state
/// (`AgentSimulation.Agent` / `LiveAgentRun` agents, or an operation step). Nothing here is recomputed.
struct FlowNodeDetail {
    var id: String
    var title: String
    var status: FlowStatus
    var model: String
    /// "Model" for agents, "Runtime" for operation steps.
    var modelLabel = "Model"
    var machine: String
    var meta: String
    var input: String
    var output: String = ""
    var log: [String]
    var node: FlowNode?
    var attempt: Int = 1
    var tokens: Int = 0

    init(agent a: AgentSimulation.Agent) {
        id = a.node.id
        title = a.node.title
        status = a.node.status
        let n = a.node
        let executed = n.actualModel.isEmpty ? n.requestedModel : n.actualModel
        model = a.worker?.model ?? (executed.isEmpty ? n.subtitle : executed)
        machine = a.worker.map { "\($0.host) · \($0.kind.displayName)" } ?? (n.hostKey.isEmpty ? "—" : n.hostKey)
        meta = n.subtitle
        input = a.task
        output = a.output
        log = a.log
        node = n
        attempt = a.attempt
        tokens = a.tokens
    }

    init(id: String, title: String, status: FlowStatus, model: String, modelLabel: String, machine: String, meta: String,
         input: String, log: [String], node: FlowNode?) {
        self.id = id
        self.title = title
        self.status = status
        self.model = model
        self.modelLabel = modelLabel
        self.machine = machine
        self.meta = meta
        self.input = input
        self.log = log
        self.node = node
    }
}

/// Node detail organised as sections. Status, model and machine are always visible; the rest is collapsed
/// unless relevant (errors open on failure, output opens once there is output).
struct FlowNodeInspector<Actions: View>: View {
    enum Section: Hashable { case input, output, evidence, errors, retries, performance, log }

    var detail: FlowNodeDetail
    var buildIdentity: RunningApplicationBuildVerifier?
    var canonicalRecord: CanonicalNodeDiagnosticRecord? = nil
    var onNodeAction: ((NodeDiagnosticCopyAction) -> Void)? = nil
    var onSelectNode: ((String) -> Void)? = nil
    @ViewBuilder var actions: () -> Actions
    @State private var expanded: Set<Section>

    init(detail: FlowNodeDetail,
         buildIdentity: RunningApplicationBuildVerifier? = nil,
         canonicalRecord: CanonicalNodeDiagnosticRecord? = nil,
         onNodeAction: ((NodeDiagnosticCopyAction) -> Void)? = nil,
         onSelectNode: ((String) -> Void)? = nil,
         @ViewBuilder actions: @escaping () -> Actions) {
        self.detail = detail
        self.buildIdentity = buildIdentity
        self.canonicalRecord = canonicalRecord
        self.onNodeAction = onNodeAction
        self.onSelectNode = onSelectNode
        self.actions = actions
        _expanded = State(initialValue: Self.defaultSections(detail))
    }

    private static func defaultSections(_ d: FlowNodeDetail) -> Set<Section> {
        var s: Set<Section> = []
        if d.output.isEmpty { s.insert(.input) } else { s.insert(.output) }
        if hasErrors(d) { s.insert(.errors) }
        return s
    }

    private static func hasErrors(_ d: FlowNodeDetail) -> Bool {
        d.status == .failed || d.status == .blocked || !(d.node?.failureCategory.isEmpty ?? true)
            || !(d.node?.fallbackReason.isEmpty ?? true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            summary
            actions()
            section(.input, "Input prompt", systemImage: "text.cursor") { inputSection }
            if !detail.output.isEmpty {
                section(.output, "Output", systemImage: "doc.plaintext") { outputSection }
            }
            if let node = detail.node, hasEvidence(node) {
                section(.evidence, "Evidence & validation", systemImage: "checkmark.seal") { evidenceSection(node) }
            }
            if Self.hasErrors(detail) {
                section(.errors, "Errors", systemImage: FleetTheme.Status.failure.systemImage) { errorSection }
            }
            if detail.attempt > 1 || (detail.node?.attemptHistory.isEmpty == false) || (detail.node?.attemptCount ?? 1) > 1 {
                section(.retries, "Retry history", systemImage: "arrow.clockwise") { retrySection }
            }
            section(.performance, "Performance", systemImage: "speedometer") { performanceSection }
            if !detail.log.isEmpty {
                section(.log, "Log (\(detail.log.count))", systemImage: "list.bullet.rectangle") { logSection }
            }
        }
        .onChange(of: detail.status) { _, status in
            if status == .failed || status == .blocked { expanded.insert(.errors) }
        }
        .onChange(of: detail.output.isEmpty) { _, isEmpty in
            if !isEmpty { expanded.insert(.output) }
        }
    }

    // MARK: Always visible

    private var summary: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            HStack(alignment: .top, spacing: FleetTheme.Spacing.s) {
                Text(detail.title).workspaceFont(.headline).lineLimit(2).textSelection(.enabled)
                Spacer(minLength: 4)
                if let onNodeAction {
                    HStack(spacing: 4) {
                        Button {
                            onNodeAction(.copyAllNodeDetails)
                        } label: {
                            Label("Copy All", systemImage: "doc.on.doc.fill")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .help("Copy all diagnostic details for this node")

                        Menu {
                            ForEach(NodeDiagnosticCopyAction.allCases) { act in
                                Button {
                                    onNodeAction(act)
                                } label: {
                                    Label(act.title, systemImage: act.systemImage)
                                }
                            }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help("Copy or export node diagnostics")
                    }
                }
            }
            StatusBadge(detail.status.label, status: detail.status.workspaceStatus, systemImage: detail.status.workspaceSymbol)
            Grid(alignment: .leading, horizontalSpacing: FleetTheme.Spacing.s, verticalSpacing: FleetTheme.Spacing.xs) {
                row(detail.modelLabel, detail.model)
                row("Machine", detail.machine)
                if let rec = canonicalRecord {
                    row("Node Type", rec.nodeType.displayName)
                    if rec.assignedMachine != rec.actualMachine || rec.assignedModel != rec.actualModel {
                        row("Planned", "\(rec.assignedModel) @ \(rec.assignedMachine)")
                    }
                    if !rec.upstreamDependencies.isEmpty {
                        row("Upstream", rec.upstreamDependencies.joined(separator: ", "))
                    }
                    if !rec.downstreamDependencies.isEmpty {
                        row("Downstream", rec.downstreamDependencies.joined(separator: ", "))
                    }
                }
                if detail.tokens > 0 || detail.attempt > 1 {
                    row("Attempt", "\(detail.attempt) · \(detail.tokens.formatted()) tokens")
                }
                if let n = detail.node, n.wasSubstituted {
                    row("Requested", n.requestedModel)
                }
            }
            if let rec = canonicalRecord, (!rec.upstreamDependencies.isEmpty || !rec.downstreamDependencies.isEmpty), let onSelectNode {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(rec.upstreamDependencies, id: \.self) { dep in
                            Button("↑ \(dep)") { onSelectNode(dep) }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                        }
                        ForEach(rec.downstreamDependencies, id: \.self) { dep in
                            Button("↓ \(dep)") { onSelectNode(dep) }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                        }
                    }
                }
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).workspaceFont(.secondary).foregroundStyle(.secondary)
            Text(value.isEmpty ? "—" : value).workspaceFont(.mono).lineLimit(2).textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Sections

    private func section<Content: View>(_ id: Section, _ title: String, systemImage: String,
                                        @ViewBuilder content: @escaping () -> Content) -> some View {
        DisclosureGroup(isExpanded: Binding(get: { expanded.contains(id) },
                                            set: { if $0 { expanded.insert(id) } else { expanded.remove(id) } })) {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, FleetTheme.Spacing.xs)
        } label: {
            Label(title, systemImage: systemImage).workspaceFont(.bodyEmphasis)
        }
        .accessibilityLabel(title)
    }

    @ViewBuilder private var inputSection: some View {
        if detail.input.isEmpty {
            Text("No input recorded.").workspaceFont(.secondary).foregroundStyle(.secondary)
        } else {
            Text(detail.input).workspaceFont(.body).textSelection(.enabled)
        }
    }

    @ViewBuilder private var outputSection: some View {
        let output = detail.output
        let parsedCards = AgentPrompts.parseSubtasks(output, limit: 8)
        let isPlan = !parsedCards.isEmpty && (detail.title.lowercased().contains("planner")
            || output.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{"))
        HStack {
            Text(isPlan ? "Structured plan (\(parsedCards.count) subtasks)" : "Answer")
                .workspaceFont(.secondary).foregroundStyle(.secondary)
            Spacer()
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(output, forType: .string)
            }
            .buttonStyle(.borderless)
            .workspaceFont(.secondary)
            .help("Copy this block's output")
        }
        if isPlan {
            ForEach(Array(parsedCards.enumerated()), id: \.offset) { idx, card in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(idx + 1). \(card.title)").workspaceFont(.bodyEmphasis)
                    Text(card.task).workspaceFont(.secondary).foregroundStyle(.secondary)
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(FleetTheme.Surface.raised))
            }
        } else {
            SafeMarkdownReportView(text: output)
        }
        DisclosureGroup(isPlan ? "Raw model response" : "Raw output & provenance") {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                if let build = buildIdentity {
                    Text("Build: \(build.applicationVersion) (\(build.sourceCommit)) · Config: \(build.configurationFingerprint)")
                        .workspaceFont(.monoSmall).foregroundStyle(.secondary)
                    Text("Executable: \(build.executablePath)")
                        .workspaceFont(.monoSmall).foregroundStyle(.secondary)
                }
                Text(output).workspaceFont(.monoSmall).textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .workspaceFont(.secondary)
    }

    private func hasEvidence(_ n: FlowNode) -> Bool {
        n.qualityScore != nil || !n.appliedLessons.isEmpty || !n.verificationLabel.isEmpty || !n.artifacts.isEmpty
            || n.agentContributionScore != nil || n.verificationStatus != "Pending" || n.isDeterministicFallback
            || !n.executionID.isEmpty
    }

    @ViewBuilder private func evidenceSection(_ n: FlowNode) -> some View {
        FlowStatusLabel(text: n.isDeterministicFallback ? "Deterministic fallback" : "Live inference",
                        status: n.isDeterministicFallback ? .warning : .neutral,
                        systemImage: n.isDeterministicFallback ? "gearshape.2" : "cpu")
        mono("Verification: \(n.verificationStatus)\(n.verificationLabel.isEmpty ? "" : " · \(n.verificationLabel)")")
        mono("Evidence: \(n.evidenceClassification)")
        if let q = n.qualityScore {
            mono(String(format: "Quality: %.2f · Confidence: %@", q, n.learningConfidence.map { String(format: "%.0f%%", $0 * 100) } ?? "n/a"))
        }
        if let contrib = n.agentContributionScore {
            mono(String(format: "Agent credit: %.2f · Baseline Δ: %@", contrib,
                        n.baselineImprovementDelta.map { String(format: "%+.2f", $0) } ?? "n/a (no history)"))
        }
        if !n.artifacts.isEmpty {
            mono("Artifacts: " + n.artifacts.joined(separator: ", "))
        }
        ForEach(n.appliedLessons, id: \.self) { lesson in
            Text("• \(lesson)").workspaceFont(.secondary).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var errorSection: some View {
        if let n = detail.node {
            if !n.failureCategory.isEmpty {
                Label("Root cause: \(n.failureCategory) → \(n.recoveryStrategy)", systemImage: FleetTheme.Status.failure.systemImage)
                    .workspaceFont(.secondary).foregroundStyle(FleetTheme.Status.failure.color).textSelection(.enabled)
            }
            if !n.fallbackReason.isEmpty {
                Label("Fallback reason: \(n.fallbackReason)", systemImage: FleetTheme.Status.warning.systemImage)
                    .workspaceFont(.secondary).foregroundStyle(FleetTheme.Status.warning.color).textSelection(.enabled)
            }
            ForEach(n.substitutionLineage, id: \.self) { sub in
                mono("↳ \(sub)")
            }
        }
        if detail.status == .failed, detail.node?.failureCategory.isEmpty ?? true {
            Text("This block failed. See the log for the last messages.")
                .workspaceFont(.secondary).foregroundStyle(.secondary)
        }
        if let last = detail.log.last, detail.status == .failed {
            mono(last)
        }
    }

    @ViewBuilder private var retrySection: some View {
        if let n = detail.node {
            mono("Attempts: \(max(n.attemptCount, detail.attempt))")
            if !n.requestedModel.isEmpty {
                mono("Requested: \(n.requestedModel) · Executed: \(n.actualModel.isEmpty ? n.requestedModel : n.actualModel)")
            }
            ForEach(Array(n.attemptHistory.enumerated()), id: \.offset) { idx, entry in
                mono("\(idx + 1). \(entry)")
            }
        } else {
            mono("Attempt \(detail.attempt)")
        }
    }

    @ViewBuilder private var performanceSection: some View {
        if let n = detail.node {
            if let s = n.startedAt, let f = n.finishedAt, f >= s {
                mono(String(format: "Duration: %.1fs", f - s))
            }
            mono("Tokens: \(detail.tokens.formatted()) (\(n.tokensAreMeasured ? "measured" : "estimated"))")
            if let cost = n.costUSD {
                mono(String(format: "Cost: $%.4f (%@)", cost, n.costIsMeasured ? "measured" : "estimated"))
            }
            if !n.executionID.isEmpty || !n.runtimeKind.isEmpty {
                mono("Exec: \(n.executionID.isEmpty ? "-" : n.executionID) · Runtime: \(n.runtimeKind.isEmpty ? "-" : n.runtimeKind) · Loop #\(n.loopNumber)")
            }
            if n.promptRevision > 0 || !n.promptHash.isEmpty {
                mono("Prompt rev \(n.promptRevision) (\(n.promptHash.prefix(12)))")
            }
            if !n.memoryLabel.isEmpty || !n.gpuLabel.isEmpty {
                mono([n.memoryLabel, n.gpuLabel].filter { !$0.isEmpty }.joined(separator: " · "))
            }
        } else {
            mono("Tokens: \(detail.tokens.formatted())")
        }
    }

    private var logSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(detail.log.suffix(200).enumerated()), id: \.offset) { _, line in
                Text(line).workspaceFont(.monoSmall).foregroundStyle(.secondary).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func mono(_ text: String) -> some View {
        Text(text).workspaceFont(.monoSmall).foregroundStyle(.secondary).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Markdown report

/// Minimal, safe Markdown renderer for model output (headings, bullets, code blocks, inline styles).
struct SafeMarkdownReportView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let level, let title):
                    Text(inlineMarkdown(title))
                        .workspaceFont(level == 1 ? .title : (level == 2 ? .headline : .bodyEmphasis))
                        .textSelection(.enabled)
                        .padding(.top, 4)
                case .codeBlock(let code):
                    Text(code)
                        .workspaceFont(.monoSmall)
                        .textSelection(.enabled)
                        .padding(FleetTheme.Spacing.s)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 6).fill(FleetTheme.Surface.raised))
                case .bullet(let item):
                    HStack(alignment: .top, spacing: 6) {
                        Text("•").foregroundStyle(.secondary)
                        Text(inlineMarkdown(item)).textSelection(.enabled)
                    }
                    .workspaceFont(.body)
                case .paragraph(let bodyText):
                    Text(inlineMarkdown(bodyText))
                        .workspaceFont(.body)
                        .textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private enum Block {
        case heading(Int, String)
        case codeBlock(String)
        case bullet(String)
        case paragraph(String)
    }

    private var blocks: [Block] {
        var out: [Block] = []
        var inCode = false
        var codeLines: [String] = []
        for raw in text.components(separatedBy: .newlines) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if inCode {
                    out.append(.codeBlock(codeLines.joined(separator: "\n")))
                    codeLines = []
                }
                inCode.toggle()
                continue
            }
            if inCode {
                codeLines.append(raw)
                continue
            }
            guard !trimmed.isEmpty else { continue }
            if trimmed.hasPrefix("### ") {
                out.append(.heading(3, String(trimmed.dropFirst(4))))
            } else if trimmed.hasPrefix("## ") {
                out.append(.heading(2, String(trimmed.dropFirst(3))))
            } else if trimmed.hasPrefix("# ") {
                out.append(.heading(1, String(trimmed.dropFirst(2))))
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                out.append(.bullet(String(trimmed.dropFirst(2))))
            } else {
                out.append(.paragraph(trimmed))
            }
        }
        if !codeLines.isEmpty {
            out.append(.codeBlock(codeLines.joined(separator: "\n")))
        }
        return out
    }

    private func inlineMarkdown(_ raw: String) -> AttributedString {
        (try? AttributedString(markdown: raw, options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(raw)
    }
}

// MARK: - §16 Wazir & DeepSeek Harness Layer Inspector

struct HarnessLayerInspectorView: View {
    let isWazir: Bool
    let record: ObjectiveRunRecord?
    let graph: FlowGraph
    let onCopyDiagnostics: (String, String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            HStack {
                Image(systemName: isWazir ? "crown.fill" : "cpu.fill")
                    .foregroundStyle(isWazir ? .purple : .blue)
                Text(isWazir ? "Wazir Meta-Harness (Supervisory)" : "DeepSeek Harness (Agent Runtime)")
                    .workspaceFont(.headline)
                Spacer()
                Button("Copy JSON") {
                    let payload = DiagnosticSecretRedactor.redact(jsonSummary).redactedText
                    onCopyDiagnostics(payload, isWazir ? "Wazir Diagnostics" : "DeepSeek Diagnostics")
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            if isWazir {
                let wz = graph.wazirSupervisor
                Grid(alignment: .leading, horizontalSpacing: FleetTheme.Spacing.s, verticalSpacing: FleetTheme.Spacing.xs) {
                    row("Authority", "Authoritative Meta-Harness")
                    row("Version", wz?.version ?? "0.5.0")
                    row("Status", wz?.statusLabel ?? "Ready")
                    row("Pattern", wz?.selectedPattern ?? "Pattern 00: Fleet Canonical")
                    row("Iteration", wz?.iterationLabel ?? "1/3")
                    row("Routing", wz?.routingPolicy ?? "Adaptive")
                    row("Budget", wz?.budgetLabel ?? "—")
                    row("Lease", record?.wazirLeaseState ?? "—")
                    row("Decision", wz?.decisionSummary ?? "—")
                    row("Contract", wz?.contractHash ?? "—")
                }
                if let roles = record?.wazirRoleAssignments, !roles.isEmpty {
                    Divider()
                    Text("Authorized Role Assignments").workspaceFont(.bodyEmphasis)
                    ForEach(roles, id: \.role) { assign in
                        Text("• \(assign.role.displayName): \(assign.modelID) @ \(assign.hostID) (\(assign.decisionID))")
                            .workspaceFont(.monoSmall)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                let ds = graph.deepseekContainer
                Grid(alignment: .leading, horizontalSpacing: FleetTheme.Spacing.s, verticalSpacing: FleetTheme.Spacing.xs) {
                    row("Runtime", ds?.adapterIdentity ?? "DeepSeekHarnessRuntimeAdapter")
                    row("Version", ds?.runtimeVersion ?? "0.1.6-alpha.2")
                    row("Status", ds?.statusLabel ?? "Ready")
                    row("Contract ACK", ds?.contractAckSummary ?? "Contract v2.1")
                    row("Stages", "\(ds?.delegatedStagesCount ?? 0)")
                    row("Recovery", ds?.recoveryStatus ?? "Healthy")
                    row("Session ID", record?.deepseekSessionID ?? "—")
                    row("Checkpoint", record?.deepseekCheckpointID ?? "—")
                }
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).workspaceFont(.secondary).foregroundStyle(.secondary)
            Text(value).workspaceFont(.monoSmall).textSelection(.enabled)
        }
    }

    private var jsonSummary: String {
        let dict: [String: String]
        if isWazir {
            dict = [
                "layer": "wazir_meta_harness",
                "version": graph.wazirSupervisor?.version ?? "0.5.0",
                "status": graph.wazirSupervisor?.statusLabel ?? "Ready",
                "pattern": graph.wazirSupervisor?.selectedPattern ?? "Pattern 00",
                "decision": graph.wazirSupervisor?.decisionSummary ?? "",
                "contract_hash": record?.deepseekContractHash ?? "",
                "lease": record?.wazirLeaseState ?? ""
            ]
        } else {
            dict = [
                "layer": "deepseek_agent_runtime",
                "version": graph.deepseekContainer?.runtimeVersion ?? "0.1.6-alpha.2",
                "status": graph.deepseekContainer?.statusLabel ?? "Ready",
                "contract_ack": record?.deepseekContractAckSummary ?? "",
                "session_id": record?.deepseekSessionID ?? "",
                "checkpoint_id": record?.deepseekCheckpointID ?? ""
            ]
        }
        if let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return "{}"
    }
}
