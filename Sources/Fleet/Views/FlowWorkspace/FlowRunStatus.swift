import FleetCore
import SwiftUI

/// Builds the canonical `RunStatusSummary` for whatever the Flow workspace shows. Every Flow indicator
/// (status strip, result banner, Accept button, operation summary) reads from here so they cannot disagree.
@MainActor
enum FlowRunStatus {
    /// Stages counted for execution progress: real work nodes only. Standby suggestions, potential machines and
    /// the synthetic result node are not stages.
    static func stages(in graph: FlowGraph) -> [FlowNode] {
        graph.nodes.filter { !$0.id.hasPrefix("standby-") && $0.id != "result" && $0.status != .potential }
    }

    /// Summary for the agent run (live or simulated).
    /// - Parameters:
    ///   - record: the live objective record (nil for simulated runs or before the objective loop starts).
    ///   - accepted: whether the user already accepted the result.
    ///   - simulated: simulated runs execute nothing, so they are never eligible for acceptance.
    static func summary(graph: FlowGraph, isRunning: Bool, record: ObjectiveRunRecord?, accepted: Bool,
                        simulated: Bool) -> RunStatusSummary {
        let stages = stages(in: graph)
        let completed = stages.filter { $0.status.isTerminalSuccess || $0.status == .skipped }.count
        let failed = stages.filter { $0.status == .failed || $0.status == .blocked }.count
        let effectiveFailed: Int = {
            if let outcome = record?.outcome, [.blocked, .failed, .invalid].contains(outcome), failed == 0, !stages.isEmpty {
                return 1
            }
            return failed
        }()
        let effectiveCompleted = min(completed, max(0, stages.count - effectiveFailed))
        var blockers = record?.blockers ?? []
        if simulated { blockers.insert("Simulated run: nothing was sent to your machines and nothing was verified.", at: 0) }
        var summary = RunStatusSummary.derive(stagesTotal: stages.count, stagesCompleted: effectiveCompleted, stagesFailed: effectiveFailed,
                                              isExecuting: isRunning, outcome: simulated ? nil : record?.outcome,
                                              verification: simulated ? nil : record?.latest?.verification,
                                              accepted: accepted && !simulated, blockers: blockers)
        if simulated, summary.acceptance == .eligible { summary.acceptance = .blocked }
        return summary
    }

    /// Summary for a fleet operation. Operations have no objective verifier, so a finished operation reports its
    /// execution only: validation stays "Not run" and the objective is never shown as achieved.
    static func summary(operation op: OperationRecord) -> RunStatusSummary {
        var completed = 0, failed = 0
        for status in op.steps.values {
            switch status {
            case .succeeded, .skipped: completed += 1
            case .failed: failed += 1
            case .pending, .running: break
            }
        }
        let outcome: IntegrityOutcome? = switch op.phase {
        case .failed: .failed
        case .cancelled: .cancelled
        case .running, .succeeded: nil
        }
        var blockers: [String] = []
        if case .failed(let reason) = op.phase { blockers.append("Operation failed: \(reason)") }
        return RunStatusSummary.derive(stagesTotal: op.plan.steps.count, stagesCompleted: completed, stagesFailed: failed,
                                       isExecuting: op.phase == .running, outcome: outcome, verification: nil,
                                       accepted: false, blockers: blockers)
    }
}

extension FlowStatus {
    /// Icon + semantic status for text badges. A node finishing its work is execution progress, not success:
    /// only `verified` maps to the success style.
    var workspaceStatus: FleetTheme.Status {
        switch self {
        case .running, .retrying, .recovering, .replanning: .running
        case .verified: .ok
        case .failed, .blocked: .failure
        case .potential, .chosen, .queued, .skipped, .done, .evaluated, .learned: .neutral
        }
    }

    var workspaceSymbol: String {
        switch self {
        case .potential: "circle.dashed"
        case .chosen: "person.crop.circle.badge.checkmark"
        case .queued: "clock"
        case .running: "circle.dotted.circle"
        case .done: "checkmark.circle"
        case .evaluated: "chart.bar.doc.horizontal"
        case .verified: "checkmark.seal.fill"
        case .learned: "brain"
        case .failed: "xmark.octagon.fill"
        case .retrying: "arrow.clockwise.circle"
        case .recovering: "bandage"
        case .replanning: "arrow.triangle.branch"
        case .skipped: "forward.end"
        case .blocked: "nosign"
        }
    }
}

extension IntegrityOutcome {
    /// Icon + color for an objective-loop outcome. `completed` is only reached after verification passes.
    var workspaceStatus: FleetTheme.Status {
        switch self {
        case .completed: .ok
        case .running, .preparing, .continuing: .running
        case .recovering, .stagnated, .awaitingUser, .interrupted, .pausedBudgetExhausted: .warning
        case .blocked, .failed, .invalid, .stoppedBudgetExhausted: .failure
        case .cancelled: .neutral
        }
    }

    var workspaceTitle: String {
        switch self {
        case .preparing: "Preparing"
        case .running: "Running"
        case .continuing: "Continuing"
        case .recovering: "Recovering"
        case .completed: "Verified complete"
        case .pausedBudgetExhausted: "Paused (Budget Exhausted)"
        case .stoppedBudgetExhausted: "Stopped (Budget Exhausted)"
        case .blocked: "Blocked"
        case .failed: "Failed"
        case .invalid: "Invalid"
        case .stagnated: "Stagnated"
        case .awaitingUser: "Awaiting you"
        case .interrupted: "Interrupted"
        case .cancelled: "Cancelled"
        }
    }
}

/// Small icon + text status label in the workspace type scale. Never color alone.
struct FlowStatusLabel: View {
    var text: String
    var status: FleetTheme.Status
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: FleetTheme.Spacing.xs) {
            Image(systemName: systemImage ?? status.systemImage).foregroundStyle(status.color)
            Text(text).foregroundStyle(status == .neutral ? .secondary : .primary)
        }
        .workspaceFont(.secondary)
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// Consistent empty state for Flow panels.
struct FlowEmptyState: View {
    var title: String
    var message: String
    var systemImage: String

    var body: some View {
        VStack(spacing: FleetTheme.Spacing.s) {
            Image(systemName: systemImage)
                .imageScale(.large)
                .workspaceFont(.title)
                .foregroundStyle(.secondary)
            Text(title).workspaceFont(.headline)
            Text(message).workspaceFont(.secondary).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: 420)
        .padding(FleetTheme.Spacing.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
