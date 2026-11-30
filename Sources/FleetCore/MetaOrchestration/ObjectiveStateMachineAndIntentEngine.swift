import Foundation
import os

// MARK: - §1 Regression Fixture: Incident 56272067

/// Captures the §1 regression fixture for Incident 56272067 where 13/13 stages
/// reported completion while the objective remained unachieved with zero tool invocations.
public struct Incident56272067Fixture: Codable, Sendable, Equatable {
    public let executionID: String
    public let diagnosticID: String
    public let fleetVersion: String
    public let buildNumber: String
    public let project: String
    public let commit: String
    public let stagesCompleted: Int
    public let stagesTotal: Int
    public let objectiveAchieved: Bool
    public let evidenceCompleteness: Double
    public let loopObservatory: String
    public let duplicateRevisions: Int
    public let deepseekHarnessEnabled: Bool
    public let wazirSchedulerEnabled: Bool
    public let automaticRecoveryEnabled: Bool
    public let toolInvocations: Int

    public static let canonical = Incident56272067Fixture()

    public init(
        executionID: String = "56272067-8064-4A61-99D7-81BEF78FC223",
        diagnosticID: String = "diag-56CE5B55-6E0",
        fleetVersion: String = "1.8.0",
        buildNumber: String = "11",
        project: String = "Lorecraft",
        commit: String = "d822f991",
        stagesCompleted: Int = 13,
        stagesTotal: Int = 13,
        objectiveAchieved: Bool = false,
        evidenceCompleteness: Double = 0.88,
        loopObservatory: String = "24/8",
        duplicateRevisions: Int = 21,
        deepseekHarnessEnabled: Bool = false,
        wazirSchedulerEnabled: Bool = false,
        automaticRecoveryEnabled: Bool = false,
        toolInvocations: Int = 0
    ) {
        self.executionID = executionID
        self.diagnosticID = diagnosticID
        self.fleetVersion = fleetVersion
        self.buildNumber = buildNumber
        self.project = project
        self.commit = commit
        self.stagesCompleted = stagesCompleted
        self.stagesTotal = stagesTotal
        self.objectiveAchieved = objectiveAchieved
        self.evidenceCompleteness = evidenceCompleteness
        self.loopObservatory = loopObservatory
        self.duplicateRevisions = duplicateRevisions
        self.deepseekHarnessEnabled = deepseekHarnessEnabled
        self.wazirSchedulerEnabled = wazirSchedulerEnabled
        self.automaticRecoveryEnabled = automaticRecoveryEnabled
        self.toolInvocations = toolInvocations
    }

    /// True when all stages reported done despite objectiveAchieved == false.
    public var isHollowCompletion: Bool {
        stagesCompleted == stagesTotal && !objectiveAchieved
    }

    /// True when no tool invocations occurred during the execution.
    public var hasZeroToolInvocations: Bool {
        toolInvocations == 0
    }
}

// MARK: - §3 Typed Execution Intent

/// Strongly-typed execution intent separating read-only review/planning from
/// repository-mutating implementation/remediation/optimization.
public enum TypedExecutionIntent: String, Codable, Sendable, CaseIterable {
    case REVIEW
    case PLAN
    case IMPLEMENT
    case VERIFY
    case REMEDIATE
    case OPTIMIZE
    case DOCUMENT

    /// Maps this typed execution intent to the corresponding `ObjectiveKind`.
    public var objectiveKind: ObjectiveKind {
        switch self {
        case .REVIEW, .VERIFY:
            return .codeReview
        case .PLAN:
            return .planning
        case .IMPLEMENT, .REMEDIATE, .OPTIMIZE:
            return .implementation
        case .DOCUMENT:
            return .research
        }
    }

    /// Creates a `TypedExecutionIntent` from an `ObjectiveKind`.
    public static func from(_ kind: ObjectiveKind) -> TypedExecutionIntent {
        switch kind {
        case .codeReview:
            return .REVIEW
        case .planning:
            return .PLAN
        case .implementation:
            return .IMPLEMENT
        case .research:
            return .DOCUMENT
        case .general:
            return .PLAN
        }
    }

    /// Convenience initializer from `ObjectiveKind`.
    public init(objectiveKind: ObjectiveKind) {
        self = TypedExecutionIntent.from(objectiveKind)
    }

    /// Whether this intent requires repository mutation capability.
    public var requiresRepositoryMutation: Bool {
        switch self {
        case .IMPLEMENT, .REMEDIATE, .OPTIMIZE:
            return true
        case .REVIEW, .PLAN, .VERIFY, .DOCUMENT:
            return false
        }
    }
}

// MARK: - §3 Explicit UI Execution Actions & Loop Transition Resolver

/// Explicit user-triggered actions from the Fleet UI.
public enum ExplicitUIExecutionAction: String, Codable, Sendable, CaseIterable {
    case RUN
    case LOOP_RESULT_TO_PROMPT
    case LOOP_AND_EXECUTE
    case RETRY_FAILED_STAGE
    case CONTINUE
    case RESUME_RUN
    case RESET_RUN
    case RESTART_RUN
    case ACCEPT

    /// Whether this action immediately starts/resumes execution.
    public var triggersExecution: Bool {
        switch self {
        case .RUN, .LOOP_AND_EXECUTE, .RETRY_FAILED_STAGE, .CONTINUE, .RESUME_RUN, .RESTART_RUN:
            return true
        case .LOOP_RESULT_TO_PROMPT, .RESET_RUN, .ACCEPT:
            return false
        }
    }
}

/// Immutable provenance record of the original review prompt preserved across loop transitions.
public struct OriginalReviewPromptProvenance: Codable, Sendable, Equatable {
    public let reviewExecutionID: String
    public let reviewDiagnosticID: String
    public let originalPrompt: String
    public let originalIntent: TypedExecutionIntent
    public let capturedAt: Date

    public init(
        reviewExecutionID: String,
        reviewDiagnosticID: String,
        originalPrompt: String,
        originalIntent: TypedExecutionIntent = .REVIEW,
        capturedAt: Date = Date()
    ) {
        self.reviewExecutionID = reviewExecutionID
        self.reviewDiagnosticID = reviewDiagnosticID
        self.originalPrompt = originalPrompt
        self.originalIntent = originalIntent
        self.capturedAt = capturedAt
    }
}

/// Input context for resolving an explicit UI execution action.
public struct LoopActionContext: Codable, Sendable, Equatable {
    public let objectiveID: String
    public let executionID: String
    public let diagnosticID: String
    public let currentIntent: TypedExecutionIntent
    public let originalPrompt: String
    public let priorResultSummary: String
    public let priorFullResponseText: String
    public let validatedFindings: [CandidateRecommendationFinding]
    public let existingProvenance: OriginalReviewPromptProvenance?

    public init(
        objectiveID: String,
        executionID: String,
        diagnosticID: String,
        currentIntent: TypedExecutionIntent,
        originalPrompt: String,
        priorResultSummary: String,
        priorFullResponseText: String = "",
        validatedFindings: [CandidateRecommendationFinding] = [],
        existingProvenance: OriginalReviewPromptProvenance? = nil
    ) {
        self.objectiveID = objectiveID
        self.executionID = executionID
        self.diagnosticID = diagnosticID
        self.currentIntent = currentIntent
        self.originalPrompt = originalPrompt
        self.priorResultSummary = priorResultSummary
        self.priorFullResponseText = priorFullResponseText
        self.validatedFindings = validatedFindings
        self.existingProvenance = existingProvenance
    }
}

/// Resolution output produced by `LoopActionTransitionResolver`.
public struct LoopActionResolution: Codable, Sendable, Equatable {
    public let action: ExplicitUIExecutionAction
    public let shouldExecute: Bool
    public let isEditableDraftOnly: Bool
    public let sourceIntent: TypedExecutionIntent
    public let nextIntent: TypedExecutionIntent
    public let activePrompt: String
    public let originalReviewPromptProvenance: OriginalReviewPromptProvenance?
    public let emittedTasks: [StructuredRemediationTask]
    public let appendedFullPreviousResponse: Bool

    public init(
        action: ExplicitUIExecutionAction,
        shouldExecute: Bool,
        isEditableDraftOnly: Bool,
        sourceIntent: TypedExecutionIntent,
        nextIntent: TypedExecutionIntent,
        activePrompt: String,
        originalReviewPromptProvenance: OriginalReviewPromptProvenance?,
        emittedTasks: [StructuredRemediationTask],
        appendedFullPreviousResponse: Bool
    ) {
        self.action = action
        self.shouldExecute = shouldExecute
        self.isEditableDraftOnly = isEditableDraftOnly
        self.sourceIntent = sourceIntent
        self.nextIntent = nextIntent
        self.activePrompt = activePrompt
        self.originalReviewPromptProvenance = originalReviewPromptProvenance
        self.emittedTasks = emittedTasks
        self.appendedFullPreviousResponse = appendedFullPreviousResponse
    }
}

/// Resolves explicit UI actions into deterministic intent transitions, editable drafts,
/// immutable review provenance, and linked `StructuredRemediationTask`s without
/// recursively appending full previous responses to the active prompt.
public enum LoopActionTransitionResolver {
    public static func resolve(
        action: ExplicitUIExecutionAction,
        context: LoopActionContext,
        now: Date = Date()
    ) -> LoopActionResolution {
        let provenance = context.existingProvenance ?? (
            context.currentIntent == .REVIEW
                ? OriginalReviewPromptProvenance(
                    reviewExecutionID: context.executionID,
                    reviewDiagnosticID: context.diagnosticID,
                    originalPrompt: context.originalPrompt,
                    originalIntent: .REVIEW,
                    capturedAt: now
                )
                : nil
        )

        switch action {
        case .LOOP_RESULT_TO_PROMPT:
            let draft = buildCompactDraftPrompt(
                originalPrompt: context.originalPrompt,
                summary: context.priorResultSummary,
                findings: context.validatedFindings,
                provenance: provenance
            )
            return LoopActionResolution(
                action: action,
                shouldExecute: false,
                isEditableDraftOnly: true,
                sourceIntent: context.currentIntent,
                nextIntent: context.currentIntent,
                activePrompt: draft,
                originalReviewPromptProvenance: provenance,
                emittedTasks: [],
                appendedFullPreviousResponse: false
            )

        case .LOOP_AND_EXECUTE:
            let nextIntent: TypedExecutionIntent = (context.currentIntent == .REVIEW && context.validatedFindings.isEmpty)
                ? .REVIEW
                : nextIntentForLoopAndExecute(from: context.currentIntent)
            let tasks = nextIntent == .REVIEW ? [] : buildLinkedRemediationTasks(
                context: context,
                targetIntent: nextIntent,
                now: now
            )
            let cleanPrompt = buildCleanExecutionPrompt(
                originalPrompt: context.originalPrompt,
                targetIntent: nextIntent,
                tasks: tasks,
                summary: context.priorResultSummary,
                provenance: provenance
            )
            return LoopActionResolution(
                action: action,
                shouldExecute: true,
                isEditableDraftOnly: false,
                sourceIntent: context.currentIntent,
                nextIntent: nextIntent,
                activePrompt: cleanPrompt,
                originalReviewPromptProvenance: provenance,
                emittedTasks: tasks,
                appendedFullPreviousResponse: false
            )

        case .RUN:
            return LoopActionResolution(
                action: action,
                shouldExecute: true,
                isEditableDraftOnly: false,
                sourceIntent: context.currentIntent,
                nextIntent: context.currentIntent,
                activePrompt: context.originalPrompt,
                originalReviewPromptProvenance: provenance,
                emittedTasks: [],
                appendedFullPreviousResponse: false
            )

        case .RETRY_FAILED_STAGE, .CONTINUE, .RESUME_RUN, .RESTART_RUN:
            return LoopActionResolution(
                action: action,
                shouldExecute: true,
                isEditableDraftOnly: false,
                sourceIntent: context.currentIntent,
                nextIntent: context.currentIntent,
                activePrompt: context.originalPrompt,
                originalReviewPromptProvenance: provenance,
                emittedTasks: [],
                appendedFullPreviousResponse: false
            )

        case .ACCEPT, .RESET_RUN:
            return LoopActionResolution(
                action: action,
                shouldExecute: false,
                isEditableDraftOnly: false,
                sourceIntent: context.currentIntent,
                nextIntent: context.currentIntent,
                activePrompt: context.originalPrompt,
                originalReviewPromptProvenance: provenance,
                emittedTasks: [],
                appendedFullPreviousResponse: false
            )
        }
    }

    private static func nextIntentForLoopAndExecute(from intent: TypedExecutionIntent) -> TypedExecutionIntent {
        switch intent {
        case .REVIEW:
            return .IMPLEMENT
        case .PLAN:
            return .IMPLEMENT
        case .IMPLEMENT:
            return .VERIFY
        case .VERIFY:
            return .REMEDIATE
        case .REMEDIATE:
            return .VERIFY
        case .OPTIMIZE:
            return .VERIFY
        case .DOCUMENT:
            return .REVIEW
        }
    }

    private static func buildCompactDraftPrompt(
        originalPrompt: String,
        summary: String,
        findings: [CandidateRecommendationFinding],
        provenance: OriginalReviewPromptProvenance?
    ) -> String {
        var lines: [String] = []
        let primaryObjective = RepositoryPreflight.primaryObjectiveText(from: originalPrompt)
        if !primaryObjective.isEmpty {
            lines.append(primaryObjective)
        }
        if let provenance {
            lines.append("Provenance: review=\(provenance.reviewExecutionID) (\(provenance.reviewDiagnosticID))")
        }
        let trimmedSummary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSummary.isEmpty {
            lines.append("Summary: \(String(trimmedSummary.prefix(600)))")
        }
        if !findings.isEmpty {
            lines.append("Findings (\(findings.count)):")
            for finding in findings {
                lines.append("- [\(finding.severity.rawValue)] \(finding.findingID): \(finding.title) (\(finding.targetFiles.joined(separator: ", ")))")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func buildCleanExecutionPrompt(
        originalPrompt: String,
        targetIntent: TypedExecutionIntent,
        tasks: [StructuredRemediationTask],
        summary: String,
        provenance: OriginalReviewPromptProvenance?
    ) -> String {
        var lines: [String] = []
        let primaryObjective = RepositoryPreflight.primaryObjectiveText(from: originalPrompt)
        if !primaryObjective.isEmpty {
            lines.append(primaryObjective)
        }
        lines.append("Intent: \(targetIntent.rawValue)")
        if let provenance {
            lines.append("OriginalReviewProvenance: executionID=\(provenance.reviewExecutionID), diagnosticID=\(provenance.reviewDiagnosticID)")
        }
        if !tasks.isEmpty {
            lines.append("StructuredRemediationTasks (\(tasks.count)):")
            for task in tasks {
                lines.append("- \(task.id): \(task.title) [files: \(task.targetFiles.joined(separator: ", "))]")
            }
        } else {
            let trimmed = summary.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                lines.append("ObjectiveSummary: \(String(trimmed.prefix(400)))")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func buildLinkedRemediationTasks(
        context: LoopActionContext,
        targetIntent: TypedExecutionIntent,
        now: Date
    ) -> [StructuredRemediationTask] {
        if context.validatedFindings.isEmpty {
            return [
                StructuredRemediationTask(
                    id: "rem-\(context.executionID)-001",
                    parentObjectiveID: context.objectiveID,
                    sourceReviewExecutionID: context.executionID,
                    sourceFindingID: "summary-finding",
                    title: "Execute \(targetIntent.rawValue.lowercased()) pass from review \(context.diagnosticID)",
                    summary: String(context.priorResultSummary.prefix(400)),
                    severity: .medium,
                    category: "remediation",
                    targetFiles: [],
                    targetSymbols: [],
                    dependencyFiles: [],
                    verificationCommands: ["swift test --build-system native"],
                    acceptanceCriteria: ["All targeted remediation changes build and pass verification."],
                    status: .pending,
                    evidenceStatus: .unverified,
                    assignedIntent: targetIntent,
                    createdAt: now
                )
            ]
        }

        return context.validatedFindings.enumerated().map { index, finding in
            StructuredRemediationTask(
                id: "rem-\(context.executionID)-\(String(format: "%03d", index + 1))",
                parentObjectiveID: context.objectiveID,
                sourceReviewExecutionID: context.executionID,
                sourceFindingID: finding.findingID,
                title: finding.title,
                summary: finding.claim,
                severity: finding.severity,
                category: finding.category,
                targetFiles: finding.targetFiles,
                targetSymbols: finding.targetSymbols,
                dependencyFiles: finding.dependencyFiles,
                verificationCommands: finding.verificationCommands.isEmpty
                    ? ["swift test --build-system native"]
                    : finding.verificationCommands,
                acceptanceCriteria: finding.acceptanceCriteria.isEmpty
                    ? ["Verify \(finding.findingID) is resolved with passing tests."]
                    : finding.acceptanceCriteria,
                status: .pending,
                evidenceStatus: .repoVerified,
                assignedIntent: targetIntent,
                createdAt: now
            )
        }
    }
}

// MARK: - §4 Objective Lifecycle State & Authoritative State Machine

/// Authoritative lifecycle states for an objective execution (covering all §13 states
/// as well as fine-grained implementation/review sub-states).
public enum ObjectiveLifecycleState: String, Codable, Sendable, CaseIterable {
    case CREATED
    case CONTRACT_VALIDATING
    case PREFLIGHT
    case PLANNING
    case SCHEDULED
    case DISPATCHED
    case EXECUTING
    case WAITING_FOR_DEPENDENCIES
    case CONSOLIDATING
    case REVIEWING
    case RECOMMENDATIONS_READY
    case IMPLEMENTATION_PLANNING
    case IMPLEMENTING
    case BUILDING
    case TESTING
    case VERIFYING
    case CRITIC_REVIEW
    case ADJUDICATING
    case CHECKPOINTING
    case RECOVERING
    case REPLANNING
    case LOOP_PREPARATION
    case REMEDIATING
    case ACCEPTANCE_READY
    case COMPLETED
    case PAUSED
    case BLOCKED
    case STALLED
    case RESETTING
    case READY
    case RESET_FAILED
    case FAILED
    case CANCELLED

    /// Whether this state is terminal and must release any held execution lease.
    public var isTerminal: Bool {
        switch self {
        case .COMPLETED, .FAILED, .CANCELLED:
            return true
        case .CREATED, .CONTRACT_VALIDATING, .PREFLIGHT, .PLANNING, .SCHEDULED, .DISPATCHED,
             .EXECUTING, .WAITING_FOR_DEPENDENCIES, .CONSOLIDATING, .REVIEWING,
             .RECOMMENDATIONS_READY, .IMPLEMENTATION_PLANNING, .IMPLEMENTING, .BUILDING,
             .TESTING, .VERIFYING, .CRITIC_REVIEW, .ADJUDICATING, .CHECKPOINTING,
             .RECOVERING, .REPLANNING, .LOOP_PREPARATION, .REMEDIATING,
             .ACCEPTANCE_READY, .PAUSED, .BLOCKED, .STALLED, .RESETTING, .READY, .RESET_FAILED:
            return false
        }
    }
}

/// Diagnostic record for any attempted state transition (accepted or rejected).
public struct StateTransitionDiagnostic: Codable, Sendable, Equatable {
    public let timestamp: Date
    public let fromState: ObjectiveLifecycleState
    public let toState: ObjectiveLifecycleState
    public let idempotencyKey: String
    public let checkpointVersion: Int
    public let leaseFence: UInt64
    public let accepted: Bool
    public let rejectionReason: StateTransitionRejectionReason?
    public let detail: String

    public init(
        timestamp: Date = Date(),
        fromState: ObjectiveLifecycleState,
        toState: ObjectiveLifecycleState,
        idempotencyKey: String,
        checkpointVersion: Int,
        leaseFence: UInt64,
        accepted: Bool,
        rejectionReason: StateTransitionRejectionReason?,
        detail: String
    ) {
        self.timestamp = timestamp
        self.fromState = fromState
        self.toState = toState
        self.idempotencyKey = idempotencyKey
        self.checkpointVersion = checkpointVersion
        self.leaseFence = leaseFence
        self.accepted = accepted
        self.rejectionReason = rejectionReason
        self.detail = detail
    }
}

/// Reason a state transition was rejected.
public enum StateTransitionRejectionReason: String, Codable, Sendable, Equatable {
    case duplicateIdempotencyKey
    case staleCheckpointVersion
    case staleLeaseFence
    case terminalLeaseAlreadyReleased
    case invalidTransition
    case missingRepositoryMutationCapability
    case missingTestExecutionEvidence
    case missingObjectiveArtifacts
    case mandatoryCriteriaUnsatisfied
    case acceptancePolicyFailed
}

/// Result returned by `AuthoritativeObjectiveStateMachine.transition(...)`.
public struct StateTransitionOutcome: Codable, Sendable, Equatable {
    public let accepted: Bool
    public let previousState: ObjectiveLifecycleState
    public let currentState: ObjectiveLifecycleState
    public let checkpointVersion: Int
    public let leaseFence: UInt64
    public let leaseReleased: Bool
    public let rejectionReason: StateTransitionRejectionReason?
    public let diagnostic: StateTransitionDiagnostic
}

/// Lease release record captured when entering a terminal state.
public struct TerminalLeaseReleaseRecord: Codable, Sendable, Equatable {
    public let terminalState: ObjectiveLifecycleState
    public let leaseFence: UInt64
    public let checkpointVersion: Int
    public let releasedAt: Date
}

/// Serialized, authoritative state machine enforcing the 18-state objective lifecycle,
/// transition table, capability/evidence guards, idempotency, monotonic checkpoints,
/// lease fencing, terminal lease release tracking, and transition diagnostics.
public final class AuthoritativeObjectiveStateMachine: Sendable {
    private struct MutableState: Sendable {
        var currentState: ObjectiveLifecycleState
        var checkpointVersion: Int
        var leaseFence: UInt64
        var leaseReleased: Bool
        var terminalLeaseRelease: TerminalLeaseReleaseRecord?
        var processedIdempotencyKeys: Set<String>
        var diagnostics: [StateTransitionDiagnostic]
    }

    private let lock: OSAllocatedUnfairLock<MutableState>

    /// Authoritative transition table across all lifecycle states.
    public static let transitionTable: [ObjectiveLifecycleState: Set<ObjectiveLifecycleState>] = [
        .CREATED: [.CONTRACT_VALIDATING, .PREFLIGHT, .CANCELLED, .FAILED],
        .CONTRACT_VALIDATING: [.PREFLIGHT, .PLANNING, .BLOCKED, .PAUSED, .FAILED, .CANCELLED],
        .PREFLIGHT: [.CONTRACT_VALIDATING, .PLANNING, .REVIEWING, .BLOCKED, .PAUSED, .FAILED, .CANCELLED],
        .PLANNING: [.SCHEDULED, .REVIEWING, .IMPLEMENTATION_PLANNING, .IMPLEMENTING, .REPLANNING, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .SCHEDULED: [.DISPATCHED, .EXECUTING, .WAITING_FOR_DEPENDENCIES, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .DISPATCHED: [.EXECUTING, .WAITING_FOR_DEPENDENCIES, .RECOVERING, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .EXECUTING: [.WAITING_FOR_DEPENDENCIES, .CONSOLIDATING, .VERIFYING, .CHECKPOINTING, .RECOVERING, .PAUSED, .BLOCKED, .STALLED, .RESETTING, .FAILED, .CANCELLED],
        .WAITING_FOR_DEPENDENCIES: [.EXECUTING, .CONSOLIDATING, .RECOVERING, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .CONSOLIDATING: [.REVIEWING, .VERIFYING, .CRITIC_REVIEW, .RECOVERING, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .REVIEWING: [.RECOMMENDATIONS_READY, .CONSOLIDATING, .VERIFYING, .CRITIC_REVIEW, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .RECOMMENDATIONS_READY: [.IMPLEMENTATION_PLANNING, .IMPLEMENTING, .REMEDIATING, .ACCEPTANCE_READY, .LOOP_PREPARATION, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .IMPLEMENTATION_PLANNING: [.SCHEDULED, .IMPLEMENTING, .REMEDIATING, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .IMPLEMENTING: [.BUILDING, .TESTING, .VERIFYING, .CONSOLIDATING, .REMEDIATING, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .BUILDING: [.TESTING, .VERIFYING, .REMEDIATING, .IMPLEMENTING, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .TESTING: [.VERIFYING, .CRITIC_REVIEW, .REMEDIATING, .ACCEPTANCE_READY, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .VERIFYING: [.CRITIC_REVIEW, .ADJUDICATING, .ACCEPTANCE_READY, .REMEDIATING, .RECOVERING, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .CRITIC_REVIEW: [.ADJUDICATING, .ACCEPTANCE_READY, .REMEDIATING, .RECOVERING, .REPLANNING, .RECOMMENDATIONS_READY, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .ADJUDICATING: [.ACCEPTANCE_READY, .CHECKPOINTING, .LOOP_PREPARATION, .RECOVERING, .REPLANNING, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .CHECKPOINTING: [.EXECUTING, .CONSOLIDATING, .VERIFYING, .LOOP_PREPARATION, .ACCEPTANCE_READY, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .RECOVERING: [.PLANNING, .SCHEDULED, .DISPATCHED, .EXECUTING, .CONSOLIDATING, .VERIFYING, .CRITIC_REVIEW, .REPLANNING, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .REPLANNING: [.PLANNING, .SCHEDULED, .DISPATCHED, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .LOOP_PREPARATION: [.CONTRACT_VALIDATING, .PREFLIGHT, .PLANNING, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .REMEDIATING: [.IMPLEMENTING, .BUILDING, .TESTING, .VERIFYING, .CONSOLIDATING, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .ACCEPTANCE_READY: [.COMPLETED, .LOOP_PREPARATION, .REMEDIATING, .CRITIC_REVIEW, .PAUSED, .BLOCKED, .FAILED, .CANCELLED],
        .PAUSED: [.CONTRACT_VALIDATING, .PREFLIGHT, .PLANNING, .SCHEDULED, .DISPATCHED, .EXECUTING, .WAITING_FOR_DEPENDENCIES, .CONSOLIDATING, .REVIEWING, .RECOMMENDATIONS_READY, .IMPLEMENTATION_PLANNING, .IMPLEMENTING, .BUILDING, .TESTING, .VERIFYING, .CRITIC_REVIEW, .ADJUDICATING, .CHECKPOINTING, .RECOVERING, .REPLANNING, .LOOP_PREPARATION, .REMEDIATING, .ACCEPTANCE_READY, .RESETTING, .CANCELLED, .FAILED],
        .BLOCKED: [.CONTRACT_VALIDATING, .PREFLIGHT, .PLANNING, .SCHEDULED, .DISPATCHED, .EXECUTING, .CONSOLIDATING, .REVIEWING, .RECOMMENDATIONS_READY, .IMPLEMENTATION_PLANNING, .IMPLEMENTING, .BUILDING, .TESTING, .VERIFYING, .CRITIC_REVIEW, .ADJUDICATING, .RECOVERING, .REPLANNING, .LOOP_PREPARATION, .REMEDIATING, .ACCEPTANCE_READY, .PAUSED, .RESETTING, .CANCELLED, .FAILED],
        .STALLED: [.RECOVERING, .RESETTING, .FAILED, .CANCELLED],
        .RESETTING: [.READY, .RESET_FAILED],
        .READY: [.PREFLIGHT, .CONTRACT_VALIDATING, .PLANNING, .CANCELLED],
        .RESET_FAILED: [.RESETTING, .CANCELLED],
        .COMPLETED: [.RESETTING],
        .FAILED: [.RESETTING],
        .CANCELLED: [.RESETTING]
    ]

    public init(
        initialState: ObjectiveLifecycleState = .CREATED,
        initialCheckpointVersion: Int = 0,
        initialLeaseFence: UInt64 = 1
    ) {
        let initialTerminal = initialState.isTerminal
        let releaseRecord = initialTerminal
            ? TerminalLeaseReleaseRecord(
                terminalState: initialState,
                leaseFence: initialLeaseFence,
                checkpointVersion: initialCheckpointVersion,
                releasedAt: Date()
            )
            : nil
        self.lock = OSAllocatedUnfairLock(
            initialState: MutableState(
                currentState: initialState,
                checkpointVersion: initialCheckpointVersion,
                leaseFence: initialLeaseFence,
                leaseReleased: initialTerminal,
                terminalLeaseRelease: releaseRecord,
                processedIdempotencyKeys: [],
                diagnostics: []
            )
        )
    }

    public var currentState: ObjectiveLifecycleState {
        lock.withLock { $0.currentState }
    }

    public var currentCheckpointVersion: Int {
        lock.withLock { $0.checkpointVersion }
    }

    public var currentLeaseFence: UInt64 {
        lock.withLock { $0.leaseFence }
    }

    public var isLeaseReleased: Bool {
        lock.withLock { $0.leaseReleased }
    }

    public var terminalLeaseRelease: TerminalLeaseReleaseRecord? {
        lock.withLock { $0.terminalLeaseRelease }
    }

    public var diagnostics: [StateTransitionDiagnostic] {
        lock.withLock { $0.diagnostics }
    }

    /// Attempts an authoritative, guarded state transition.
    @discardableResult
    public func transition(
        to targetState: ObjectiveLifecycleState,
        idempotencyKey: String,
        checkpointVersion: Int,
        leaseFence: UInt64,
        hasRepositoryMutationCapability: Bool = false,
        hasTestExecutionEvidence: Bool = false,
        hasObjectiveArtifacts: Bool = false,
        allMandatoryCriteriaSatisfied: Bool = false,
        acceptancePolicyPassed: Bool = false
    ) -> StateTransitionOutcome {
        lock.withLock { state in
            let from = state.currentState

            func reject(
                _ reason: StateTransitionRejectionReason,
                detail: String
            ) -> StateTransitionOutcome {
                let diag = StateTransitionDiagnostic(
                    fromState: from,
                    toState: targetState,
                    idempotencyKey: idempotencyKey,
                    checkpointVersion: checkpointVersion,
                    leaseFence: leaseFence,
                    accepted: false,
                    rejectionReason: reason,
                    detail: detail
                )
                state.diagnostics.append(diag)
                return StateTransitionOutcome(
                    accepted: false,
                    previousState: from,
                    currentState: state.currentState,
                    checkpointVersion: state.checkpointVersion,
                    leaseFence: state.leaseFence,
                    leaseReleased: state.leaseReleased,
                    rejectionReason: reason,
                    diagnostic: diag
                )
            }

            if state.processedIdempotencyKeys.contains(idempotencyKey) {
                return reject(
                    .duplicateIdempotencyKey,
                    detail: "Duplicate idempotencyKey '\(idempotencyKey)' rejected."
                )
            }

            let isResetTransition = (targetState == .RESETTING || (from == .RESETTING && (targetState == .READY || targetState == .RESET_FAILED)))
            if !isResetTransition && (state.leaseReleased || from.isTerminal) {
                return reject(
                    .terminalLeaseAlreadyReleased,
                    detail: "Terminal state '\(from.rawValue)' already released lease fence \(state.leaseFence)."
                )
            }

            if leaseFence < state.leaseFence {
                return reject(
                    .staleLeaseFence,
                    detail: "Stale leaseFence \(leaseFence) < current \(state.leaseFence)."
                )
            }

            if checkpointVersion < state.checkpointVersion {
                return reject(
                    .staleCheckpointVersion,
                    detail: "Stale checkpointVersion \(checkpointVersion) < current \(state.checkpointVersion)."
                )
            }

            let allowed = Self.transitionTable[from] ?? []
            guard allowed.contains(targetState) else {
                return reject(
                    .invalidTransition,
                    detail: "Transition '\(from.rawValue)' -> '\(targetState.rawValue)' is not permitted."
                )
            }

            // Capability & evidence guards
            switch targetState {
            case .IMPLEMENTING, .BUILDING, .REMEDIATING:
                if !hasRepositoryMutationCapability {
                    return reject(
                        .missingRepositoryMutationCapability,
                        detail: "Transition to '\(targetState.rawValue)' requires repository mutation capability."
                    )
                }
            case .VERIFYING:
                if !hasObjectiveArtifacts && !hasTestExecutionEvidence {
                    return reject(
                        .missingObjectiveArtifacts,
                        detail: "Transition to 'VERIFYING' requires objective artifacts or test execution evidence."
                    )
                }
            case .ACCEPTANCE_READY:
                if !hasObjectiveArtifacts {
                    return reject(
                        .missingObjectiveArtifacts,
                        detail: "Transition to 'ACCEPTANCE_READY' requires objective artifacts."
                    )
                }
                if !hasTestExecutionEvidence {
                    return reject(
                        .missingTestExecutionEvidence,
                        detail: "Transition to 'ACCEPTANCE_READY' requires test execution evidence."
                    )
                }
                if !allMandatoryCriteriaSatisfied {
                    return reject(
                        .mandatoryCriteriaUnsatisfied,
                        detail: "Transition to 'ACCEPTANCE_READY' requires all mandatory criteria to be satisfied."
                    )
                }
            case .COMPLETED:
                if !hasObjectiveArtifacts {
                    return reject(
                        .missingObjectiveArtifacts,
                        detail: "Transition to 'COMPLETED' requires objective artifacts."
                    )
                }
                if !allMandatoryCriteriaSatisfied {
                    return reject(
                        .mandatoryCriteriaUnsatisfied,
                        detail: "Transition to 'COMPLETED' requires all mandatory criteria to be satisfied."
                    )
                }
                if !acceptancePolicyPassed {
                    return reject(
                        .acceptancePolicyFailed,
                        detail: "Transition to 'COMPLETED' requires acceptance policy to pass."
                    )
                }
            default:
                break
            }

            // Commit transition
            state.processedIdempotencyKeys.insert(idempotencyKey)
            state.currentState = targetState
            state.checkpointVersion = max(state.checkpointVersion + 1, checkpointVersion)
            state.leaseFence = leaseFence

            if targetState.isTerminal {
                state.leaseReleased = true
                state.terminalLeaseRelease = TerminalLeaseReleaseRecord(
                    terminalState: targetState,
                    leaseFence: leaseFence,
                    checkpointVersion: state.checkpointVersion,
                    releasedAt: Date()
                )
            } else if targetState == .READY {
                state.leaseReleased = false
                state.terminalLeaseRelease = nil
                state.leaseFence = max(state.leaseFence + 1, leaseFence)
            }

            let diag = StateTransitionDiagnostic(
                fromState: from,
                toState: targetState,
                idempotencyKey: idempotencyKey,
                checkpointVersion: state.checkpointVersion,
                leaseFence: state.leaseFence,
                accepted: true,
                rejectionReason: nil,
                detail: "Transitioned '\(from.rawValue)' -> '\(targetState.rawValue)'."
            )
            state.diagnostics.append(diag)

            return StateTransitionOutcome(
                accepted: true,
                previousState: from,
                currentState: state.currentState,
                checkpointVersion: state.checkpointVersion,
                leaseFence: state.leaseFence,
                leaseReleased: state.leaseReleased,
                rejectionReason: nil,
                diagnostic: diag
            )
        }
    }
}

// MARK: - §5 & §8 Structured Remediation Tasks, Finding Validation & Dependency-Aware Planning

public enum RemediationSeverity: String, Codable, Sendable, CaseIterable {
    case critical
    case high
    case medium
    case low
}

public enum RemediationTaskStatus: String, Codable, Sendable, CaseIterable {
    case pending
    case inProgress
    case verified
    case rejected
    case completed
    case failed
}

public enum RemediationEvidenceStatus: String, Codable, Sendable, CaseIterable {
    case unverified
    case repoVerified
    case rejectedUnverified
}

/// §5 Structured remediation task with all 17 contract fields.
public struct StructuredRemediationTask: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let parentObjectiveID: String
    public let sourceReviewExecutionID: String
    public let sourceFindingID: String
    public let title: String
    public let summary: String
    public let severity: RemediationSeverity
    public let category: String
    public let targetFiles: [String]
    public let targetSymbols: [String]
    public let dependencyFiles: [String]
    public let verificationCommands: [String]
    public let acceptanceCriteria: [String]
    public let status: RemediationTaskStatus
    public let evidenceStatus: RemediationEvidenceStatus
    public let assignedIntent: TypedExecutionIntent
    public let createdAt: Date

    public init(
        id: String,
        parentObjectiveID: String,
        sourceReviewExecutionID: String,
        sourceFindingID: String,
        title: String,
        summary: String,
        severity: RemediationSeverity,
        category: String,
        targetFiles: [String],
        targetSymbols: [String],
        dependencyFiles: [String],
        verificationCommands: [String],
        acceptanceCriteria: [String],
        status: RemediationTaskStatus,
        evidenceStatus: RemediationEvidenceStatus,
        assignedIntent: TypedExecutionIntent,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.parentObjectiveID = parentObjectiveID
        self.sourceReviewExecutionID = sourceReviewExecutionID
        self.sourceFindingID = sourceFindingID
        self.title = title
        self.summary = summary
        self.severity = severity
        self.category = category
        self.targetFiles = targetFiles
        self.targetSymbols = targetSymbols
        self.dependencyFiles = dependencyFiles
        self.verificationCommands = verificationCommands
        self.acceptanceCriteria = acceptanceCriteria
        self.status = status
        self.evidenceStatus = evidenceStatus
        self.assignedIntent = assignedIntent
        self.createdAt = createdAt
    }
}

/// Candidate finding emitted by a review pass prior to repository-grounded validation.
public struct CandidateRecommendationFinding: Codable, Sendable, Equatable {
    public let findingID: String
    public let title: String
    public let claim: String
    public let severity: RemediationSeverity
    public let category: String
    public let targetFiles: [String]
    public let targetSymbols: [String]
    public let expectedSnippet: String?
    public let dependencyFiles: [String]
    public let verificationCommands: [String]
    public let acceptanceCriteria: [String]

    public init(
        findingID: String,
        title: String,
        claim: String,
        severity: RemediationSeverity = .medium,
        category: String = "code_review",
        targetFiles: [String],
        targetSymbols: [String] = [],
        expectedSnippet: String? = nil,
        dependencyFiles: [String] = [],
        verificationCommands: [String] = [],
        acceptanceCriteria: [String] = []
    ) {
        self.findingID = findingID
        self.title = title
        self.claim = claim
        self.severity = severity
        self.category = category
        self.targetFiles = targetFiles
        self.targetSymbols = targetSymbols
        self.expectedSnippet = expectedSnippet
        self.dependencyFiles = dependencyFiles
        self.verificationCommands = verificationCommands
        self.acceptanceCriteria = acceptanceCriteria
    }
}

/// Outcome for a single finding validated against actual repository content.
public struct ValidatedFindingOutcome: Codable, Sendable, Equatable {
    public let finding: CandidateRecommendationFinding
    public let accepted: Bool
    public let reason: String

    public init(finding: CandidateRecommendationFinding, accepted: Bool, reason: String) {
        self.finding = finding
        self.accepted = accepted
        self.reason = reason
    }
}

/// Aggregate result of validating candidate findings against repository content.
public struct FindingValidationReport: Codable, Sendable, Equatable {
    public let acceptedFindings: [CandidateRecommendationFinding]
    public let rejectedFindings: [ValidatedFindingOutcome]

    public init(
        acceptedFindings: [CandidateRecommendationFinding],
        rejectedFindings: [ValidatedFindingOutcome]
    ) {
        self.acceptedFindings = acceptedFindings
        self.rejectedFindings = rejectedFindings
    }
}

/// Validates recommendation findings against actual repository file contents,
/// rejecting hallucinated claims (such as false `babylon_centre` rotation claims)
/// and accepting findings verified in the repository.
public enum RecommendationFindingValidator {
    /// Validates `findings` against `repositoryFiles` (keyed by relative path).
    public static func validate(
        findings: [CandidateRecommendationFinding],
        repositoryFiles: [String: String]
    ) -> FindingValidationReport {
        var accepted: [CandidateRecommendationFinding] = []
        var rejected: [ValidatedFindingOutcome] = []

        for finding in findings {
            let outcome = validateSingle(finding: finding, repositoryFiles: repositoryFiles)
            if outcome.accepted {
                accepted.append(finding)
            } else {
                rejected.append(outcome)
            }
        }

        return FindingValidationReport(acceptedFindings: accepted, rejectedFindings: rejected)
    }

    private static func validateSingle(
        finding: CandidateRecommendationFinding,
        repositoryFiles: [String: String]
    ) -> ValidatedFindingOutcome {
        guard !finding.targetFiles.isEmpty else {
            return ValidatedFindingOutcome(
                finding: finding,
                accepted: false,
                reason: "Finding has no targetFiles to verify against repository."
            )
        }

        var matchedContents: [String] = []
        for path in finding.targetFiles {
            guard let content = repositoryFiles[path] else {
                return ValidatedFindingOutcome(
                    finding: finding,
                    accepted: false,
                    reason: "Target file '\(path)' does not exist in repository."
                )
            }
            matchedContents.append(content)
        }

        let combinedContent = matchedContents.joined(separator: "\n")

        // Reject false `babylon_centre` rotation claims when repository content does not corroborate them.
        let lowerClaim = "\(finding.title) \(finding.claim)".lowercased()
        if lowerClaim.contains("babylon_centre") && lowerClaim.contains("rotation") {
            let hasBabylonCentre = combinedContent.contains("babylon_centre")
            let hasRotation = combinedContent.lowercased().contains("rotation")
            if !hasBabylonCentre || !hasRotation {
                return ValidatedFindingOutcome(
                    finding: finding,
                    accepted: false,
                    reason: "Rejected unverified babylon_centre rotation claim: repository content does not contain matching babylon_centre rotation defect."
                )
            }
            if let snippet = finding.expectedSnippet, !snippet.isEmpty, !combinedContent.contains(snippet) {
                return ValidatedFindingOutcome(
                    finding: finding,
                    accepted: false,
                    reason: "Rejected babylon_centre rotation claim: expected snippet not found in repository."
                )
            }
        }

        // Verify all declared target symbols exist in the target files.
        for symbol in finding.targetSymbols where !symbol.isEmpty {
            if !combinedContent.contains(symbol) {
                return ValidatedFindingOutcome(
                    finding: finding,
                    accepted: false,
                    reason: "Target symbol '\(symbol)' not found in target files."
                )
            }
        }

        // Verify optional expected snippet if provided.
        if let snippet = finding.expectedSnippet, !snippet.isEmpty {
            if !combinedContent.contains(snippet) {
                return ValidatedFindingOutcome(
                    finding: finding,
                    accepted: false,
                    reason: "Expected snippet not found in target files."
                )
            }
        }

        return ValidatedFindingOutcome(
            finding: finding,
            accepted: true,
            reason: "Verified against repository content."
        )
    }
}

/// Priority tier assigned by `DependencyAwareTaskPlanner`.
public enum TaskPlanPriorityTier: Int, Codable, Sendable, Comparable {
    case targetFile = 0
    case importDependency = 1
    case testDependency = 2

    public static func < (lhs: TaskPlanPriorityTier, rhs: TaskPlanPriorityTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// A prioritized file/symbol step in a dependency-aware task plan.
public struct PlannedTaskFileStep: Codable, Sendable, Equatable {
    public let path: String
    public let tier: TaskPlanPriorityTier
    public let matchedSymbols: [String]
    public let reason: String

    public init(
        path: String,
        tier: TaskPlanPriorityTier,
        matchedSymbols: [String] = [],
        reason: String
    ) {
        self.path = path
        self.tier = tier
        self.matchedSymbols = matchedSymbols
        self.reason = reason
    }
}

/// Record of a file excluded from the task plan as out-of-scope.
public struct ExcludedOutOfScopeFile: Codable, Sendable, Equatable {
    public let path: String
    public let reason: String

    public init(path: String, reason: String) {
        self.path = path
        self.reason = reason
    }
}

/// Result of `DependencyAwareTaskPlanner.plan(...)`.
public struct DependencyAwareTaskPlan: Codable, Sendable, Equatable {
    public let prioritizedSteps: [PlannedTaskFileStep]
    public let excludedFiles: [ExcludedOutOfScopeFile]

    public init(
        prioritizedSteps: [PlannedTaskFileStep],
        excludedFiles: [ExcludedOutOfScopeFile]
    ) {
        self.prioritizedSteps = prioritizedSteps
        self.excludedFiles = excludedFiles
    }
}

/// Plans implementation/remediation file ordering by prioritizing target files/symbols
/// and their import/test dependencies while excluding unrelated Minecraft, Roblox,
/// Android, and unrelated API files.
public enum DependencyAwareTaskPlanner {
    private static let excludedDomainMarkers: [String] = [
        "minecraft",
        "roblox",
        "android",
        ".gradle",
        "build.gradle",
        "androidmanifest.xml"
    ]

    public static func plan(
        targetFiles: [String],
        targetSymbols: [String],
        importDependenciesByFile: [String: [String]] = [:],
        testDependenciesByFile: [String: [String]] = [:],
        candidateRepositoryFiles: [String]
    ) -> DependencyAwareTaskPlan {
        let targetSet = Set(targetFiles)
        var directImports = Set<String>()
        var testDeps = Set<String>()

        for target in targetFiles {
            for dep in importDependenciesByFile[target] ?? [] {
                directImports.insert(dep)
            }
            for testDep in testDependenciesByFile[target] ?? [] {
                testDeps.insert(testDep)
            }
        }

        var steps: [PlannedTaskFileStep] = []
        var excluded: [ExcludedOutOfScopeFile] = []

        for path in candidateRepositoryFiles {
            if let exclusionReason = outOfScopeReason(for: path, explicitlyTargeted: targetSet.contains(path)) {
                excluded.append(ExcludedOutOfScopeFile(path: path, reason: exclusionReason))
                continue
            }

            if targetSet.contains(path) {
                steps.append(
                    PlannedTaskFileStep(
                        path: path,
                        tier: .targetFile,
                        matchedSymbols: targetSymbols,
                        reason: "Primary target file"
                    )
                )
            } else if directImports.contains(path) {
                steps.append(
                    PlannedTaskFileStep(
                        path: path,
                        tier: .importDependency,
                        matchedSymbols: [],
                        reason: "Direct import dependency of target"
                    )
                )
            } else if testDeps.contains(path) {
                steps.append(
                    PlannedTaskFileStep(
                        path: path,
                        tier: .testDependency,
                        matchedSymbols: [],
                        reason: "Test dependency covering target"
                    )
                )
            } else {
                excluded.append(
                    ExcludedOutOfScopeFile(
                        path: path,
                        reason: "Unrelated file not in target, import, or test dependency set"
                    )
                )
            }
        }

        let sortedSteps = steps.sorted { lhs, rhs in
            if lhs.tier != rhs.tier {
                return lhs.tier < rhs.tier
            }
            return lhs.path < rhs.path
        }

        return DependencyAwareTaskPlan(
            prioritizedSteps: sortedSteps,
            excludedFiles: excluded.sorted { $0.path < $1.path }
        )
    }

    private static func outOfScopeReason(for path: String, explicitlyTargeted: Bool) -> String? {
        if explicitlyTargeted {
            return nil
        }
        let lower = path.lowercased()
        for marker in excludedDomainMarkers where lower.contains(marker) {
            return "Excluded unrelated \(marker) file"
        }
        if lower.hasSuffix(".kt") || lower.hasSuffix(".kts") || lower.hasSuffix(".java") || lower.hasSuffix(".rbxl") || lower.hasSuffix(".luau") {
            return "Excluded unrelated platform source file"
        }
        if lower.contains("/api/") || lower.hasPrefix("api/") || lower.contains("apiclient") || lower.contains("api_routes") {
            return "Excluded unrelated API file"
        }
        return nil
    }
}
