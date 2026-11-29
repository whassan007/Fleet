import FleetCore
import SwiftUI

/// Shared card chrome for banners that float over the bottom of the Flow canvas.
private struct FlowBannerCard: ViewModifier {
    var status: FleetTheme.Status

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, FleetTheme.Spacing.m)
            .padding(.vertical, FleetTheme.Spacing.s)
            .frame(maxWidth: 760, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: FleetTheme.Radius.card).fill(FleetTheme.Surface.raised))
            .overlay(RoundedRectangle(cornerRadius: FleetTheme.Radius.card)
                .strokeBorder(status == .neutral ? FleetTheme.Surface.border : status.color.opacity(0.45)))
            .padding(.horizontal, FleetTheme.Spacing.m)
    }
}

/// Shown when a live run pauses after planning so the plan can be reviewed and reassigned.
struct FlowReviewBanner: View {
    var subtaskCount: Int
    var onRun: () -> Void
    var onCancel: () -> Void

    var body: some View {
        HStack(spacing: FleetTheme.Spacing.m) {
            Image(systemName: "list.bullet.indent").foregroundStyle(FleetTheme.Status.attention.color)
            VStack(alignment: .leading, spacing: 2) {
                Text("Plan ready: \(subtaskCount) subtask\(subtaskCount == 1 ? "" : "s")").workspaceFont(.headline)
                Text("Drag blocks to arrange them. Click one to move it to another machine.")
                    .workspaceFont(.secondary).foregroundStyle(.secondary)
            }
            Spacer(minLength: FleetTheme.Spacing.s)
            Button("Cancel", action: onCancel)
                .help("Cancel this run without executing the plan")
            Button("Run plan", action: onRun)
                .buttonStyle(.borderedProminent)
                .help("Approve the plan and run every subtask")
        }
        .modifier(FlowBannerCard(status: .attention))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Plan review")
    }
}

/// End-of-run banner. Separates execution (stages finished) from validation, objective and acceptance using the
/// canonical `RunStatusSummary`, so a finished run whose objective failed never reads as a success.
struct FlowResultBanner: View {
    var summary: RunStatusSummary
    /// Stricter of `summary.canAccept` and `LiveAgentRun.canAcceptResult`, computed by the caller.
    var canAccept: Bool
    var isAccepted: Bool
    var duration: Double
    var problem: String?
    var onAccept: () -> Void
    var onLoopToPrompt: () -> Void
    var onLoopAndExecute: () -> Void
    var onShowEvidence: () -> Void

    @State private var isCollapsed = false
    @State private var showDetails = false

    private var headline: (text: String, status: FleetTheme.Status) {
        if isAccepted { return ("Result accepted", .ok) }
        if canAccept { return ("Objective verified. Review and accept the result", .attention) }
        switch summary.objective {
        case .notAchieved: return ("Objective not achieved", .failure)
        case .inProgress: return ("Run finished. Objective still in progress", .warning)
        case .achieved, .notStarted: return ("Run finished", .neutral)
        }
    }

    private var message: String {
        if isAccepted { return "Loop the result back into the prompt to refine it further." }
        if let reason = summary.blockingReason { return reason }
        if canAccept { return "Accept the result, or loop it back into the prompt to refine it." }
        return "Loop the result back into the prompt with the outstanding work, or open Evidence to see why."
    }

    var body: some View {
        let head = headline
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            HStack(spacing: FleetTheme.Spacing.s) {
                Image(systemName: head.status.systemImage).foregroundStyle(head.status.color)
                Text(head.text).workspaceFont(.headline).lineLimit(1)
                Text(String(format: "ran %.1fs", duration))
                    .workspaceFont(.metadata).monospacedDigit().foregroundStyle(.secondary)
                Spacer(minLength: FleetTheme.Spacing.s)
                Button { withAnimation(.snappy(duration: 0.15)) { isCollapsed.toggle() } } label: {
                    Image(systemName: isCollapsed ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(.borderless)
                .help(isCollapsed ? "Expand result summary" : "Collapse result summary")
                .accessibilityLabel(isCollapsed ? "Expand result summary" : "Collapse result summary")
            }
            if !isCollapsed {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    statusLine("Execution", summary.executionLabel,
                               tone: summary.stagesFailed > 0 ? .failure : .neutral)
                    HStack(spacing: FleetTheme.Spacing.l) {
                        statusLine("Validation", summary.validation.rawValue, tone: RunStatusSummary.tone(summary.validation))
                        statusLine("Objective", summary.objective.rawValue, tone: RunStatusSummary.tone(summary.objective))
                        statusLine("Acceptance", summary.acceptance.rawValue, tone: RunStatusSummary.tone(summary.acceptance))
                    }
                }
                Text(message).workspaceFont(.secondary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if hasDetails {
                    DisclosureGroup("Technical details", isExpanded: $showDetails) {
                        VStack(alignment: .leading, spacing: 2) {
                            if let problem { Text(problem).workspaceFont(.monoSmall).foregroundStyle(FleetTheme.Status.failure.color) }
                            ForEach(Array(summary.technicalDetails.prefix(12).enumerated()), id: \.offset) { _, line in
                                Text(line).workspaceFont(.monoSmall).foregroundStyle(.secondary)
                            }
                        }
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .workspaceFont(.secondary)
                }
                actions
            }
        }
        .modifier(FlowBannerCard(status: head.status))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Run result")
    }

    private var hasDetails: Bool { problem != nil || !summary.technicalDetails.isEmpty }

    private var actions: some View {
        HStack(spacing: FleetTheme.Spacing.s) {
            if canAccept && !isAccepted {
                Button(action: onAccept) { Label("Accept Result", systemImage: "checkmark.seal") }
                    .buttonStyle(.borderedProminent)
                    .help("Accept the verified result and record it on the branch")
            }
            Button("Evidence", action: onShowEvidence)
                .help("Open the Evidence tab: verification, criteria and iteration history")
            Spacer(minLength: FleetTheme.Spacing.s)
            Button("Loop Result to Prompt", action: onLoopToPrompt)
                .help("Put the original objective, outstanding work and this result back into the prompt")
            if canAccept || isAccepted {
                loopAndExecuteButton.buttonStyle(.bordered)
            } else {
                loopAndExecuteButton.buttonStyle(.borderedProminent)
            }
        }
        .controlSize(.small)
    }

    private var loopAndExecuteButton: some View {
        Button("Loop & Execute", action: onLoopAndExecute)
            .help("Loop the result back into the prompt and run it again now")
    }

    private func statusLine(_ name: String, _ value: String, tone: RunStatusSummary.Tone) -> some View {
        let status = tone.themeStatus
        return HStack(spacing: FleetTheme.Spacing.xs) {
            Image(systemName: status.systemImage).foregroundStyle(status.color)
            Text(name + ":").foregroundStyle(.secondary)
            Text(value).foregroundStyle(tone == .neutral ? .secondary : .primary)
        }
        .workspaceFont(.secondary)
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): \(value)")
    }
}
