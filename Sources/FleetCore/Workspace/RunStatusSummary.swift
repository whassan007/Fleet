import Foundation

/// Canonical, non-contradictory status for one run. Execution completion is never objective success.
public struct RunStatusSummary: Equatable, Sendable {
    public enum Tone: String, Sendable { case neutral, active, success, warning, failure }

    public enum Validation: String, Sendable {
        case notRun = "Not run", running = "Running", passed = "Passed", failed = "Failed", blocked = "Blocked"
    }
    public enum Objective: String, Sendable {
        case notStarted = "Not started", inProgress = "In progress", achieved = "Achieved", notAchieved = "Not achieved"
    }
    public enum Gate: String, Sendable {
        case notApplicable = "Not applicable", pending = "Pending", eligible = "Eligible", blocked = "Blocked", accepted = "Accepted"
    }

    public var stagesTotal: Int
    public var stagesCompleted: Int
    public var stagesFailed: Int
    public var isExecuting: Bool
    public var validation: Validation
    public var objective: Objective
    public var acceptance: Gate
    public var release: Gate
    public var unifiedState: UnifiedExecutionLifecycleState
    public var dimensions: ExecutionOutcomeDimensions
    /// Short actionable reason when something is blocked or failed (nil when nothing to do).
    public var blockingReason: String?
    /// Expandable technical details behind `blockingReason`.
    public var technicalDetails: [String]

    public var executionLabel: String {
        if stagesTotal == 0 { return isExecuting ? "Starting" : "Idle" }
        var s = "\(stagesCompleted)/\(stagesTotal) stages completed"
        if stagesFailed > 0 { s += ", \(stagesFailed) failed" }
        return s
    }

    /// Fraction of stages that finished executing. Says nothing about objective success.
    public var executionFraction: Double {
        stagesTotal == 0 ? 0 : min(1, Double(stagesCompleted + stagesFailed) / Double(stagesTotal))
    }

    public var canAccept: Bool { acceptance == .eligible }

    public static func tone(_ v: Validation) -> Tone {
        switch v { case .notRun: .neutral; case .running: .active; case .passed: .success; case .failed, .blocked: .failure }
    }
    public static func tone(_ o: Objective) -> Tone {
        switch o { case .notStarted: .neutral; case .inProgress: .active; case .achieved: .success; case .notAchieved: .failure }
    }
    public static func tone(_ g: Gate) -> Tone {
        switch g { case .notApplicable, .pending: .neutral; case .eligible: .warning; case .accepted: .success; case .blocked: .failure }
    }

    /// Derives every indicator from canonical inputs only.
    /// - Parameters:
    ///   - outcome: the objective run's integrity outcome (nil when no objective run exists).
    ///   - verification: the latest deterministic verifier result.
    ///   - accepted: whether the user already accepted the result.
    ///   - releaseChecksPassed: nil when release checks have not run.
    public static func derive(stagesTotal: Int, stagesCompleted: Int, stagesFailed: Int, isExecuting: Bool,
                              outcome: IntegrityOutcome?, verification: DeliverableVerification?,
                              accepted: Bool, releaseChecksPassed: Bool? = nil, blockers: [String] = []) -> RunStatusSummary {
        let total = max(stagesTotal, 0)
        let failed = min(max(stagesFailed, 0), total)
        let completed = min(max(stagesCompleted, 0), total - failed)

        let validation: Validation = {
            if let outcome {
                switch outcome {
                case .blocked, .awaitingUser, .pausedBudgetExhausted, .stoppedBudgetExhausted: return .blocked
                case .failed, .invalid, .stagnated, .interrupted: return .failed
                case .recovering: return isExecuting ? .running : .blocked
                default: break
                }
            }
            if let verification {
                switch verification.verdict {
                case .passed: return verification.mandatoryGatesPassed ? .passed : .failed
                case .failed, .invalid: return .failed
                case .blocked: return .blocked
                }
            }
            if let outcome {
                switch outcome {
                case .running, .continuing, .preparing: return isExecuting ? .running : .notRun
                default: return .notRun
                }
            }
            return isExecuting ? .running : .notRun
        }()

        let objective: Objective = {
            guard let outcome else { return isExecuting ? .inProgress : .notStarted }
            if outcome == .completed && validation == .passed { return .achieved }
            if outcome.isTerminal { return .notAchieved }
            return .inProgress
        }()

        let finished = !isExecuting && total > 0 && completed + failed == total
        let acceptance: Gate = {
            if accepted { return .accepted }
            if isExecuting || !finished { return outcome == nil && !isExecuting && total == 0 ? .notApplicable : .pending }
            return objective == .achieved && failed == 0 ? .eligible : .blocked
        }()

        let release: Gate = {
            guard acceptance == .accepted || acceptance == .eligible else {
                return acceptance == .blocked ? .blocked : (acceptance == .notApplicable ? .notApplicable : .pending)
            }
            switch releaseChecksPassed {
            case .some(true): return acceptance == .accepted ? .eligible : .pending
            case .some(false): return .blocked
            case .none: return .pending
            }
        }()

        var details: [String] = blockers
        if let v = verification {
            details += v.violations.map { "Gate: \(String(describing: $0))" }
            details += v.criteriaOutstanding.map { "Outstanding: \($0.rawValue)" }
            details += v.fabricatedReferences.map { "Unverified reference: \($0)" }
        }
        let reason: String? = {
            if failed > 0 { return "\(failed) stage\(failed == 1 ? "" : "s") failed. Retry or reassign the failed stage." }
            if validation == .failed { return "Validation failed. Review the outstanding criteria before accepting." }
            if validation == .blocked { return "Validation is blocked. Resolve the blocker, then run validation again." }
            if finished && objective == .notAchieved { return "The run finished but the objective was not achieved." }
            if releaseChecksPassed == false { return "Release checks failed." }
            return nil
        }()

        let unified: UnifiedExecutionLifecycleState = {
            if let outcome {
                return UnifiedExecutionLifecycleState.from(outcome: outcome, accepted: accepted)
            }
            return isExecuting ? .running : .created
        }()
        let dims = ExecutionOutcomeDimensions.derive(
            stagesTotal: total,
            stagesCompleted: completed,
            stagesFailed: failed,
            outcome: outcome,
            verification: verification,
            accepted: accepted
        )

        return RunStatusSummary(stagesTotal: total, stagesCompleted: completed, stagesFailed: failed, isExecuting: isExecuting,
                                validation: validation, objective: objective, acceptance: acceptance, release: release,
                                unifiedState: unified, dimensions: dims,
                                blockingReason: reason, technicalDetails: details)
    }
}
