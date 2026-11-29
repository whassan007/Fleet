import FleetCore
import SwiftUI

// MARK: - Output

/// Final answer, or the selected block's output when a block other than the result is selected.
struct FlowOutputPanel: View {
    var finalAnswer: String?
    var selectedTitle: String?
    var selectedOutput: String?

    @State private var showFinal = false

    var body: some View {
        let hasSelected = !(selectedOutput ?? "").isEmpty
        let hasFinal = !(finalAnswer ?? "").isEmpty
        let showingSelected = hasSelected && !(showFinal && hasFinal)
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
                    Spacer()
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString((showingSelected ? selectedOutput : finalAnswer) ?? "", forType: .string)
                    } label: { Label("Copy", systemImage: "doc.on.doc") }
                        .buttonStyle(.borderless)
                        .workspaceFont(.secondary)
                        .help("Copy this output")
                }
                .padding(.horizontal, FleetTheme.Spacing.m)
                .padding(.vertical, FleetTheme.Spacing.xs)
                Divider()
                ScrollView {
                    SafeMarkdownReportView(text: (showingSelected ? selectedOutput : finalAnswer) ?? "")
                        .padding(FleetTheme.Spacing.m)
                }
            } else {
                FlowEmptyState(title: "No output yet",
                               message: "The final answer appears here when a run finishes. Select a block to see its output.",
                               systemImage: "doc.plaintext")
            }
        }
    }
}

// MARK: - Logs

/// Per-agent logs. Selecting an agent selects its block on the canvas (and in the inspector).
struct FlowLogsPanel: View {
    struct Entry: Identifiable {
        var id: String
        var title: String
        var status: FlowStatus
        var lines: [String]
    }

    var entries: [Entry]
    @Binding var selection: String?

    var body: some View {
        if entries.isEmpty {
            FlowEmptyState(title: "No logs yet", message: "Agent logs stream here while a run executes.",
                           systemImage: "list.bullet.rectangle")
        } else {
            let current = entries.first { $0.id == selection } ?? entries[0]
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
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(e.title), \(e.status.label), \(e.lines.count) log lines")
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
                .frame(width: 220)
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(current.lines.enumerated()), id: \.offset) { idx, line in
                                Text(line).workspaceFont(.monoSmall).foregroundStyle(.secondary).textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(idx)
                            }
                            if current.lines.isEmpty {
                                Text("No log lines for \(current.title) yet.").workspaceFont(.secondary).foregroundStyle(.secondary)
                            }
                        }
                        .padding(FleetTheme.Spacing.m)
                    }
                    .onChange(of: current.lines.count) { _, count in
                        if count > 0 { proxy.scrollTo(count - 1, anchor: .bottom) }
                    }
                }
            }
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
                    counter("Loop", "\(session.currentLoopIndex)/\(session.stagnationPolicy.maxLoopBudget)")
                    counter("Revisions", "\(session.revisions.count)")
                    counter("Attempts", "\(session.counters.totalExecutionAttempts)")
                    counter("Fallbacks", "\(fallbackCount)")
                    if let reason = session.stoppingReason {
                        FlowStatusLabel(text: "Stopped: \(reason.rawValue)", status: .warning, systemImage: "pause.circle.fill")
                    }
                    Spacer()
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
