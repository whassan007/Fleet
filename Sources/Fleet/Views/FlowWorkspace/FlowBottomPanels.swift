import AppKit
import FleetCore
import SwiftUI

// MARK: - Shared Tab Observability Toolbar

enum FlowTimestampDisplayMode: String, CaseIterable, Identifiable {
    case both = "UTC + Rel"
    case absolute = "Absolute"
    case relative = "Relative"
    var id: String { rawValue }
}

struct FlowTabObservabilityBar: View {
    @Binding var searchText: String
    @Binding var nodeFilter: String
    @Binding var machineFilter: String
    @Binding var modelFilter: String
    @Binding var severityFilter: String
    @Binding var phaseFilter: String
    @Binding var timestampMode: FlowTimestampDisplayMode

    var availableNodes: [String] = []
    var availableMachines: [String] = []
    var availableModels: [String] = []
    var availablePhases: [String] = []

    var onExpandAll: (() -> Void)? = nil
    var onCollapseAll: (() -> Void)? = nil
    var onCopySelected: (() -> Void)? = nil
    var onCopySection: () -> Void
    var onCopyAllRecords: () -> Void
    var onExportFiltered: () -> Void
    var onExportUnfiltered: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: FleetTheme.Spacing.xs) {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search…", text: $searchText)
                        .textFieldStyle(.plain)
                        .frame(width: 130)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5).fill(FleetTheme.Surface.raised))

                if !availableNodes.isEmpty {
                    filterPicker("Node", selection: $nodeFilter, options: availableNodes)
                }
                if !availableMachines.isEmpty {
                    filterPicker("Machine", selection: $machineFilter, options: availableMachines)
                }
                if !availableModels.isEmpty {
                    filterPicker("Model", selection: $modelFilter, options: availableModels)
                }
                filterPicker("Severity", selection: $severityFilter, options: ["info", "warning", "error", "critical"])
                if !availablePhases.isEmpty {
                    filterPicker("Phase", selection: $phaseFilter, options: availablePhases)
                }

                Picker("Time", selection: $timestampMode) {
                    ForEach(FlowTimestampDisplayMode.allCases) { m in Text(m.rawValue).tag(m) }
                }
                .labelsHidden()
                .fixedSize()
                .help("Toggle absolute UTC/local vs relative timestamps")

                if let onExpandAll {
                    Button("Expand All", action: onExpandAll).buttonStyle(.borderless)
                }
                if let onCollapseAll {
                    Button("Collapse All", action: onCollapseAll).buttonStyle(.borderless)
                }

                Divider().frame(height: 14)

                if let onCopySelected {
                    Button("Copy Selected", action: onCopySelected).buttonStyle(.borderless)
                }
                Button("Copy Section", action: onCopySection).buttonStyle(.borderless)
                Button("Copy All Records", action: onCopyAllRecords).buttonStyle(.borderless)

                Menu {
                    Button("Export Filtered…", action: onExportFiltered)
                    Button("Export Unfiltered…", action: onExportUnfiltered)
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .controlSize(.mini)
            .workspaceFont(.secondary)
            .padding(.horizontal, FleetTheme.Spacing.m)
            .padding(.vertical, 4)
        }
        .background(FleetTheme.Surface.panel)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func filterPicker(_ title: String, selection: Binding<String>, options: [String]) -> some View {
        Menu {
            Button(selection.wrappedValue.isEmpty ? "✓ All \(title)s" : "All \(title)s") {
                selection.wrappedValue = ""
            }
            Divider()
            ForEach(options, id: \.self) { opt in
                Button(selection.wrappedValue == opt ? "✓ \(opt)" : opt) {
                    selection.wrappedValue = opt
                }
            }
        } label: {
            Text(selection.wrappedValue.isEmpty ? title : "\(title): \(selection.wrappedValue)")
                .lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
}

// MARK: - Output

/// Final answer, or the selected block's output when a block other than the result is selected.
struct FlowOutputPanel: View {
    var finalAnswer: String?
    var selectedTitle: String?
    var selectedOutput: String?
    var allUnderlyingOutputs: String = ""
    var onCopyNotification: ((String) -> Void)? = nil

    @State private var showFinal = false
    @State private var searchText = ""

    var body: some View {
        let hasSelected = !(selectedOutput ?? "").isEmpty
        let hasFinal = !(finalAnswer ?? "").isEmpty
        let showingSelected = hasSelected && !(showFinal && hasFinal)
        let activeText = (showingSelected ? selectedOutput : finalAnswer) ?? ""
        let filteredText: String = {
            guard !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return activeText }
            let q = searchText.lowercased()
            return activeText.components(separatedBy: .newlines).filter { $0.lowercased().contains(q) }.joined(separator: "\n")
        }()

        VStack(spacing: 0) {
            if hasSelected || hasFinal {
                HStack(spacing: FleetTheme.Spacing.s) {
                    if hasSelected && hasFinal {
                        Picker("Show", selection: $showFinal) {
                            Text(selectedTitle ?? "Selected block").tag(false)
                            Text("Final result").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                        .help("Choose between the selected block's output and the final result")
                    } else {
                        Text(showingSelected ? (selectedTitle ?? "Selected block") : "Final result")
                            .workspaceFont(.bodyEmphasis)
                    }
                    TextField("Search output…", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 160)
                    Spacer()
                    Button {
                        copyText(filteredText, label: "Section Output")
                    } label: { Label("Copy Section", systemImage: "doc.on.doc") }
                        .buttonStyle(.borderless)
                        .workspaceFont(.secondary)
                    Button {
                        copyText(allUnderlyingOutputs.isEmpty ? activeText : allUnderlyingOutputs, label: "All Model Responses")
                    } label: { Label("Copy All", systemImage: "doc.on.doc.fill") }
                        .buttonStyle(.borderless)
                        .workspaceFont(.secondary)
                }
                .controlSize(.small)
                .padding(.horizontal, FleetTheme.Spacing.m)
                .padding(.vertical, FleetTheme.Spacing.xs)
                Divider()
                ScrollView {
                    SafeMarkdownReportView(text: filteredText.isEmpty ? "No lines match '\(searchText)'." : filteredText)
                        .padding(FleetTheme.Spacing.m)
                }
            } else {
                FlowEmptyState(title: "No output yet",
                               message: "The final answer appears here when a run finishes. Select a block to see its output.",
                               systemImage: "doc.plaintext")
            }
        }
    }

    private func copyText(_ text: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        onCopyNotification?(label)
    }
}

// MARK: - Logs

/// Per-agent logs with search, multi-dimensional filters, expand/collapse, absolute/relative timestamps, copy & export.
struct FlowLogsPanel: View {
    struct Entry: Identifiable {
        var id: String
        var title: String
        var status: FlowStatus
        var machine: String = ""
        var model: String = ""
        var phase: String = ""
        var lines: [String]
    }

    var entries: [Entry]
    @Binding var selection: String?
    var snapshot: CanonicalExecutionSnapshot? = nil
    var onCopyText: ((String, String) -> Void)? = nil
    var onExportText: ((String, String) -> Void)? = nil

    @State private var searchText = ""
    @State private var nodeFilter = ""
    @State private var machineFilter = ""
    @State private var modelFilter = ""
    @State private var severityFilter = ""
    @State private var phaseFilter = ""
    @State private var timestampMode: FlowTimestampDisplayMode = .both
    @State private var expandedNodes: Set<String> = []

    var body: some View {
        if entries.isEmpty {
            FlowEmptyState(title: "No logs yet", message: "Agent logs stream here while a run executes.",
                           systemImage: "list.bullet.rectangle")
        } else {
            let current = entries.first { $0.id == selection } ?? entries[0]
            let filteredLines = filterLines(for: current)
            let allFilteredText = entries.filter { nodeFilter.isEmpty || $0.id == nodeFilter }
                .flatMap { e in filterLines(for: e).map { "[\(e.id)] \($0)" } }
                .joined(separator: "\n")
            let allUnfilteredText = entries.flatMap { e in e.lines.map { "[\(e.id)] \($0)" } }.joined(separator: "\n")

            VStack(spacing: 0) {
                FlowTabObservabilityBar(
                    searchText: $searchText,
                    nodeFilter: $nodeFilter,
                    machineFilter: $machineFilter,
                    modelFilter: $modelFilter,
                    severityFilter: $severityFilter,
                    phaseFilter: $phaseFilter,
                    timestampMode: $timestampMode,
                    availableNodes: entries.map(\.id),
                    availableMachines: Array(Set(entries.map(\.machine).filter { !$0.isEmpty })).sorted(),
                    availableModels: Array(Set(entries.map(\.model).filter { !$0.isEmpty })).sorted(),
                    availablePhases: Array(Set(entries.map(\.phase).filter { !$0.isEmpty })).sorted(),
                    onExpandAll: { expandedNodes = Set(entries.map(\.id)) },
                    onCollapseAll: { expandedNodes.removeAll() },
                    onCopySelected: { copy(filteredLines.joined(separator: "\n"), label: "Selected Node Logs (\(current.title))") },
                    onCopySection: { copy(allFilteredText, label: "Filtered Logs") },
                    onCopyAllRecords: { copy(allUnfilteredText, label: "All Execution Logs") },
                    onExportFiltered: { export(allFilteredText, filename: "fleet-logs-filtered.txt") },
                    onExportUnfiltered: { export(allUnfilteredText, filename: "fleet-logs-all.txt") }
                )

                HStack(spacing: 0) {
                    List(entries, selection: Binding<String?>(get: { current.id }, set: { if let id = $0 { selection = id } })) { e in
                        HStack(spacing: FleetTheme.Spacing.xs) {
                            Image(systemName: e.status.workspaceSymbol).foregroundStyle(e.status.workspaceStatus.color)
                            Text(e.title).lineLimit(1)
                            Spacer(minLength: 0)
                            Text("\(e.lines.count)").monospacedDigit().foregroundStyle(.secondary)
                        }
                        .workspaceFont(.secondary)
                        .tag(e.id)
                    }
                    .listStyle(.sidebar)
                    .scrollContentBackground(.hidden)
                    .frame(width: 220)
                    Divider()
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 2) {
                                ForEach(Array(filteredLines.enumerated()), id: \.offset) { idx, line in
                                    Text(formatLine(line, nodeID: current.id))
                                        .workspaceFont(.monoSmall)
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .id(idx)
                                }
                                if filteredLines.isEmpty {
                                    Text("No matching log lines for \(current.title).").workspaceFont(.secondary).foregroundStyle(.secondary)
                                }
                            }
                            .padding(FleetTheme.Spacing.m)
                        }
                        .onChange(of: filteredLines.count) { _, count in
                            if count > 0 { proxy.scrollTo(count - 1, anchor: .bottom) }
                        }
                    }
                }
            }
        }
    }

    private func filterLines(for entry: Entry) -> [String] {
        if !machineFilter.isEmpty && entry.machine != machineFilter { return [] }
        if !modelFilter.isEmpty && entry.model != modelFilter { return [] }
        if !phaseFilter.isEmpty && entry.phase != phaseFilter { return [] }
        return entry.lines.filter { line in
            let lower = line.lowercased()
            if !searchText.isEmpty && !lower.contains(searchText.lowercased()) { return false }
            if !severityFilter.isEmpty {
                switch severityFilter {
                case "error", "critical":
                    if !lower.contains("fail") && !lower.contains("error") && !lower.contains("illegal") && !lower.contains("block") { return false }
                case "warning":
                    if !lower.contains("warn") && !lower.contains("retry") && !lower.contains("recover") { return false }
                default:
                    break
                }
            }
            return true
        }
    }

    private func formatLine(_ line: String, nodeID: String) -> String {
        switch timestampMode {
        case .both, .relative:
            return line
        case .absolute:
            let utc = snapshot?.startedAtUTC ?? ExactTimestampFormatter.utcISO8601()
            return "[\(utc)] [\(nodeID)] \(line)"
        }
    }

    private func copy(_ text: String, label: String) {
        if let onCopyText {
            onCopyText(text, label)
        } else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }

    private func export(_ text: String, filename: String) {
        if let onExportText {
            onExportText(text, filename)
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = filename
        if panel.runModal() == .OK, let url = panel.url {
            try? Data(text.utf8).write(to: url, options: .atomic)
        }
    }
}

// MARK: - Loops

/// Loop Observatory content for the bottom workspace: counters, prompt-evolution timeline, revision comparison
/// and the synchronized approval controls. Exact timestamps, iteration and revision numbers are preserved.
struct FlowLoopsPanel: View {
    @Environment(FleetStore.self) private var store
    var fallbackCount: Int
    var onApproveAndExecute: () -> Void
    var onContinueLoop: () -> Void
    var onDeleteSession: () -> Void

    var body: some View {
        let evo = store.promptEvolution
        if let session = evo.activeSession {
            VStack(spacing: 0) {
                HStack(spacing: FleetTheme.Spacing.s) {
                    counter("Prompt Evolution Loop", "\(session.currentLoopIndex)/\(session.stagnationPolicy.maxLoopBudget)")
                    counter("Revisions", "\(session.revisions.count)")
                    counter("Attempts", "\(session.counters.totalExecutionAttempts)")
                    counter("Fallbacks", "\(fallbackCount)")
                    if let reason = session.stoppingReason {
                        FlowStatusLabel(text: "Stopped: \(reason.rawValue)", status: .warning, systemImage: "pause.circle.fill")
                    }
                    Spacer()
                    Button("Copy Loop History") {
                        let text = session.transitionAuditLog.joined(separator: "\n")
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text.isEmpty ? "Loop \(session.currentLoopIndex)/\(session.stagnationPolicy.maxLoopBudget)" : text, forType: .string)
                    }
                    .buttonStyle(.borderless)
                    Button("Clear") { evo.clearActiveSession() }
                        .help("Clear the loop session from view (history is kept)")
                    Button("Delete Session", role: .destructive, action: onDeleteSession)
                        .help("Stop the run and permanently delete this loop session")
                }
                .controlSize(.small)
                .padding(.horizontal, FleetTheme.Spacing.m)
                .padding(.vertical, FleetTheme.Spacing.xs)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        LoopObservatoryPanelView(
                            session: session,
                            selectedMetricKeys: Binding(get: { evo.selectedMetricKeys }, set: { evo.selectedMetricKeys = $0 })
                        )
                        PromptEvolutionTimelineView(
                            session: session,
                            isCompact: Binding(get: { evo.isCompactTimeline }, set: { evo.isCompactTimeline = $0 }),
                            onSelectRevision: { rev in Task { await evo.inspectRevision(rev.revisionID) } }
                        )
                        PromptRevisionComparisonView(
                            session: session,
                            target: Binding(get: { evo.selectedComparisonTarget }, set: { evo.selectedComparisonTarget = $0 })
                        )
                    }
                }
                Divider()
                SynchronizedExecutionControlsBar(onApproveAndExecute: onApproveAndExecute, onContinueLoop: onContinueLoop)
            }
        } else {
            FlowEmptyState(title: "No loop session",
                           message: "Enter a prompt and run it. Loop iterations, prompt revisions and validation outcomes appear here.",
                           systemImage: "arrow.triangle.2.circlepath")
        }
    }

    private func counter(_ label: String, _ value: String) -> some View {
        HStack(spacing: FleetTheme.Spacing.xs) {
            Text(label).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }
        .workspaceFont(.secondary)
        .accessibilityElement(children: .combine)
    }
}
