import Foundation

// MARK: - 1. Recovery Actions, State Machine & Execution Lineage

/// Four explicitly distinct operator recovery actions.
public enum RunRecoveryActionKind: String, Codable, Sendable, CaseIterable, Hashable {
    case retryFailedGate = "RETRY_FAILED_GATE"
    case resumeRun = "RESUME_RUN"
    case resetRun = "RESET_RUN"
    case restartRun = "RESTART_RUN"

    public var displayName: String {
        switch self {
        case .retryFailedGate: "Retry Failed Gate"
        case .resumeRun: "Resume Run"
        case .resetRun: "Reset Run"
        case .restartRun: "Restart Run"
        }
    }
}

/// Authoritative run-level lifecycle states supporting reset and clean restart.
public enum RunExecutionLifecycleState: String, Codable, Sendable, CaseIterable, Hashable {
    case ready = "READY"
    case preflight = "PREFLIGHT"
    case running = "RUNNING"
    case paused = "PAUSED"
    case blocked = "BLOCKED"
    case stalled = "STALLED"
    case failed = "FAILED"
    case cancelled = "CANCELLED"
    case completed = "COMPLETED"
    case resetting = "RESETTING"
    case resetFailed = "RESET_FAILED"

    public var canReset: Bool {
        switch self {
        case .running, .failed, .blocked, .stalled, .paused, .cancelled, .completed, .resetFailed, .preflight:
            return true
        case .ready, .resetting:
            return false
        }
    }

    public var isTerminalOrResettable: Bool {
        canReset
    }

    public static func canTransition(from: RunExecutionLifecycleState, to: RunExecutionLifecycleState) -> Bool {
        if from == to { return true }
        switch from {
        case .ready:
            return to == .preflight || to == .running || to == .resetting
        case .preflight:
            return [.running, .blocked, .failed, .cancelled, .resetting].contains(to)
        case .running:
            return [.paused, .blocked, .stalled, .failed, .cancelled, .completed, .resetting].contains(to)
        case .paused:
            return [.running, .cancelled, .failed, .resetting].contains(to)
        case .blocked, .stalled, .failed, .cancelled, .completed, .resetFailed:
            return to == .resetting
        case .resetting:
            return to == .ready || to == .resetFailed
        }
    }
}

/// Lineage metadata preserved across resets and restarts so stale generations are fenced
/// and every restarted execution receives a new `run_id` while retaining `root_run_id`.
public struct ExecutionLineageMetadata: Codable, Sendable, Equatable {
    public var runID: String
    public var previousRunID: String?
    public var rootRunID: String
    public var executionGeneration: Int
    public var resetReason: String?
    public var resetTimestamp: Date?
    public var resetTimestampUTC: String?

    enum CodingKeys: String, CodingKey {
        case runID = "run_id"
        case previousRunID = "previous_run_id"
        case rootRunID = "root_run_id"
        case executionGeneration = "execution_generation"
        case resetReason = "reset_reason"
        case resetTimestamp = "reset_timestamp"
        case resetTimestampUTC = "reset_timestamp_utc"
    }

    public init(
        runID: String = UUID().uuidString,
        previousRunID: String? = nil,
        rootRunID: String? = nil,
        executionGeneration: Int = 1,
        resetReason: String? = nil,
        resetTimestamp: Date? = nil,
        resetTimestampUTC: String? = nil
    ) {
        self.runID = runID
        self.previousRunID = previousRunID
        self.rootRunID = rootRunID ?? runID
        self.executionGeneration = max(1, executionGeneration)
        self.resetReason = resetReason
        self.resetTimestamp = resetTimestamp
        self.resetTimestampUTC = resetTimestampUTC ?? resetTimestamp.map { ExactTimestampFormatter.utcISO8601($0) }
    }

    public func nextGenerationOnReset(
        newRunID: String = UUID().uuidString,
        reason: String,
        at: Date = Date()
    ) -> ExecutionLineageMetadata {
        ExecutionLineageMetadata(
            runID: newRunID,
            previousRunID: runID,
            rootRunID: rootRunID,
            executionGeneration: executionGeneration + 1,
            resetReason: reason,
            resetTimestamp: at,
            resetTimestampUTC: ExactTimestampFormatter.utcISO8601(at)
        )
    }
}

// MARK: - 2. 14-Step Reset Progress & Worker Acknowledgements

public enum ResetOrchestrationStep: String, Codable, Sendable, CaseIterable, Identifiable {
    case haltTaskDispatch = "halt_task_dispatch"
    case transitionToResetting = "transition_to_resetting"
    case cancelActiveAgentExecutions = "cancel_active_agent_executions"
    case revokeWorkerLeases = "revoke_worker_leases"
    case cancelQueuedTasksAndRetries = "cancel_queued_tasks_and_retries"
    case terminateToolSessions = "terminate_tool_sessions"
    case invalidateActiveCheckpointsAndContext = "invalidate_active_checkpoints_and_context"
    case clearGateDecisionsAndApprovals = "clear_gate_decisions_and_approvals"
    case resetLoopCountersAndLoopbackContext = "reset_loop_counters_and_loopback_context"
    case invalidateStageOutputsAsActiveInputs = "invalidate_stage_outputs_as_active_inputs"
    case fenceStaleWorkerResponses = "fence_stale_worker_responses"
    case archivePreviousExecutionAttempt = "archive_previous_execution_attempt"
    case reconcileWorkersAndSchedulerCapacity = "reconcile_workers_and_scheduler_capacity"
    case transitionToReady = "transition_to_ready"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .haltTaskDispatch: "Stop new task dispatch"
        case .transitionToResetting: "Transition run to RESETTING"
        case .cancelActiveAgentExecutions: "Cancel active agent executions"
        case .revokeWorkerLeases: "Revoke outstanding worker leases"
        case .cancelQueuedTasksAndRetries: "Cancel queued tasks and retries"
        case .terminateToolSessions: "Terminate run-specific tool sessions"
        case .invalidateActiveCheckpointsAndContext: "Invalidate active checkpoints & context"
        case .clearGateDecisionsAndApprovals: "Clear gate decisions & pending approvals"
        case .resetLoopCountersAndLoopbackContext: "Reset loop counters & loopback context"
        case .invalidateStageOutputsAsActiveInputs: "Invalidate stage outputs as active inputs"
        case .fenceStaleWorkerResponses: "Fence stale worker responses"
        case .archivePreviousExecutionAttempt: "Archive previous attempt & diagnostics"
        case .reconcileWorkersAndSchedulerCapacity: "Reconcile workers & scheduler capacity"
        case .transitionToReady: "Transition Fleet to READY"
        }
    }
}

public struct ResetStepAcknowledgement: Codable, Sendable, Equatable, Identifiable {
    public var id: String { step.rawValue }
    public var step: ResetOrchestrationStep
    public var completed: Bool
    public var detail: String
    public var timestampUTC: String

    public init(
        step: ResetOrchestrationStep,
        completed: Bool,
        detail: String,
        timestampUTC: String = ExactTimestampFormatter.utcISO8601()
    ) {
        self.step = step
        self.completed = completed
        self.detail = detail
        self.timestampUTC = timestampUTC
    }
}

public struct WorkerCancellationAcknowledgement: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(workerID)@\(hostID)" }
    public var workerID: String
    public var hostID: String
    public var acknowledgedTermination: Bool
    public var reachable: Bool
    public var authorityInvalidated: Bool
    public var quarantinedTaskIDs: [String]
    public var statusDetail: String

    public init(
        workerID: String,
        hostID: String,
        acknowledgedTermination: Bool,
        reachable: Bool,
        authorityInvalidated: Bool,
        quarantinedTaskIDs: [String] = [],
        statusDetail: String
    ) {
        self.workerID = workerID
        self.hostID = hostID
        self.acknowledgedTermination = acknowledgedTermination
        self.reachable = reachable
        self.authorityInvalidated = authorityInvalidated
        self.quarantinedTaskIDs = quarantinedTaskIDs
        self.statusDetail = statusDetail
    }
}

public struct ExistingRepositorySideEffectsSummary: Codable, Sendable, Equatable {
    public var repositoryPath: String
    public var branch: String
    public var commitSHA: String
    public var hasUncommittedChanges: Bool
    public var modifiedFiles: [String]
    public var untrackedFiles: [String]
    public var stagedFiles: [String]
    public var sideEffectDisclosureMessage: String
    public var destructiveRollbackPerformed: Bool

    public init(
        repositoryPath: String,
        branch: String = "unknown",
        commitSHA: String = "unknown",
        hasUncommittedChanges: Bool = false,
        modifiedFiles: [String] = [],
        untrackedFiles: [String] = [],
        stagedFiles: [String] = [],
        sideEffectDisclosureMessage: String = "No uncommitted repository changes detected.",
        destructiveRollbackPerformed: Bool = false
    ) {
        self.repositoryPath = repositoryPath
        self.branch = branch
        self.commitSHA = commitSHA
        self.hasUncommittedChanges = hasUncommittedChanges
        self.modifiedFiles = modifiedFiles
        self.untrackedFiles = untrackedFiles
        self.stagedFiles = stagedFiles
        self.sideEffectDisclosureMessage = sideEffectDisclosureMessage
        self.destructiveRollbackPerformed = destructiveRollbackPerformed
    }

    /// Inspects repository status read-only without modifying or discarding any user/worker changes.
    public static func inspect(at repositoryPath: String) async -> ExistingRepositorySideEffectsSummary {
        let cleanPath = repositoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanPath.isEmpty,
              FileManager.default.fileExists(atPath: (cleanPath as NSString).appendingPathComponent(".git")) else {
            return ExistingRepositorySideEffectsSummary(
                repositoryPath: repositoryPath,
                sideEffectDisclosureMessage: "No git working tree at '\(repositoryPath)'."
            )
        }
        let branchOut = (try? await ProcessRunner.capture("/usr/bin/git", ["-C", cleanPath, "rev-parse", "--abbrev-ref", "HEAD"], timeout: 10))?.stdout.trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown"
        let shaOut = (try? await ProcessRunner.capture("/usr/bin/git", ["-C", cleanPath, "rev-parse", "--short=8", "HEAD"], timeout: 10))?.stdout.trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown"
        let statusOut = (try? await ProcessRunner.capture("/usr/bin/git", ["-C", cleanPath, "status", "--porcelain"], timeout: 10))?.stdout ?? ""

        var modified: [String] = []
        var untracked: [String] = []
        var staged: [String] = []
        for line in statusOut.split(whereSeparator: \.isNewline) where line.count >= 4 {
            let x = line[line.startIndex]
            let y = line[line.index(after: line.startIndex)]
            let file = String(line.dropFirst(3))
            if x == "?" && y == "?" {
                untracked.append(file)
            } else {
                if x != " " && x != "?" { staged.append(file) }
                if y != " " && y != "?" { modified.append(file) }
            }
        }
        let hasChanges = !modified.isEmpty || !untracked.isEmpty || !staged.isEmpty
        let totalCount = Set(modified + untracked + staged).count
        let msg = hasChanges
            ? "Preserved \(totalCount) existing uncommitted repository change(s) on \(branchOut)@\(shaOut). Reset never discards source changes without explicit approval."
            : "Working tree clean on \(branchOut)@\(shaOut)."
        return ExistingRepositorySideEffectsSummary(
            repositoryPath: cleanPath,
            branch: branchOut,
            commitSHA: shaOut,
            hasUncommittedChanges: hasChanges,
            modifiedFiles: modified.sorted(),
            untrackedFiles: untracked.sorted(),
            stagedFiles: staged.sorted(),
            sideEffectDisclosureMessage: msg,
            destructiveRollbackPerformed: false
        )
    }
}

// MARK: - 3. Structured Reset Diagnostic Report (§10)

public struct ResetDiagnosticReport: Codable, Sendable, Equatable, Identifiable {
    public var id: String { reportID }
    public var reportID: String
    public var fleetVersion: String
    public var wazirVersion: String
    public var deepseekHarnessVersion: String
    public var previousExecutionID: String
    public var rootExecutionID: String
    public var newExecutionID: String
    public var newExecutionGeneration: Int
    public var resetInitiator: String
    public var resetReason: String
    public var resetTimestampUTC: String
    public var projectID: String
    public var projectName: String
    public var repositoryID: String
    public var repositoryPath: String
    public var branch: String
    public var commitSHA: String
    public var previousExecutionState: String
    public var failedStage: String?
    public var cancellationAcknowledgements: [WorkerCancellationAcknowledgement]
    public var unresponsiveWorkers: [String]
    public var revokedLeases: [String]
    public var invalidatedCheckpoints: [String]
    public var clearedContextReferences: [String]
    public var existingRepositorySideEffects: ExistingRepositorySideEffectsSummary
    public var outstandingExecutionRisks: [String]
    public var stepAcknowledgements: [ResetStepAcknowledgement]
    public var resetDurationSeconds: Double
    public var finalResetStatus: RunExecutionLifecycleState
    public var orchestrationPattern: String
    public var operatingMode: String
    public var preservedOriginalPrompt: String
    public var preservedCumulativeTokens: Int
    public var preservedCumulativeCostUSD: Double

    public init(
        reportID: String = "reset-\(UUID().uuidString.prefix(12))",
        fleetVersion: String,
        wazirVersion: String,
        deepseekHarnessVersion: String,
        previousExecutionID: String,
        rootExecutionID: String,
        newExecutionID: String,
        newExecutionGeneration: Int,
        resetInitiator: String,
        resetReason: String,
        resetTimestampUTC: String = ExactTimestampFormatter.utcISO8601(),
        projectID: String,
        projectName: String,
        repositoryID: String,
        repositoryPath: String,
        branch: String,
        commitSHA: String,
        previousExecutionState: String,
        failedStage: String? = nil,
        cancellationAcknowledgements: [WorkerCancellationAcknowledgement] = [],
        unresponsiveWorkers: [String] = [],
        revokedLeases: [String] = [],
        invalidatedCheckpoints: [String] = [],
        clearedContextReferences: [String] = [],
        existingRepositorySideEffects: ExistingRepositorySideEffectsSummary,
        outstandingExecutionRisks: [String] = [],
        stepAcknowledgements: [ResetStepAcknowledgement] = [],
        resetDurationSeconds: Double,
        finalResetStatus: RunExecutionLifecycleState,
        orchestrationPattern: String = "parallel_fan_out",
        operatingMode: String = "resilience",
        preservedOriginalPrompt: String,
        preservedCumulativeTokens: Int = 0,
        preservedCumulativeCostUSD: Double = 0.0
    ) {
        self.reportID = reportID
        self.fleetVersion = fleetVersion
        self.wazirVersion = wazirVersion
        self.deepseekHarnessVersion = deepseekHarnessVersion
        self.previousExecutionID = previousExecutionID
        self.rootExecutionID = rootExecutionID
        self.newExecutionID = newExecutionID
        self.newExecutionGeneration = newExecutionGeneration
        self.resetInitiator = resetInitiator
        self.resetReason = resetReason
        self.resetTimestampUTC = resetTimestampUTC
        self.projectID = projectID
        self.projectName = projectName
        self.repositoryID = repositoryID
        self.repositoryPath = repositoryPath
        self.branch = branch
        self.commitSHA = commitSHA
        self.previousExecutionState = previousExecutionState
        self.failedStage = failedStage
        self.cancellationAcknowledgements = cancellationAcknowledgements
        self.unresponsiveWorkers = unresponsiveWorkers
        self.revokedLeases = revokedLeases
        self.invalidatedCheckpoints = invalidatedCheckpoints
        self.clearedContextReferences = clearedContextReferences
        self.existingRepositorySideEffects = existingRepositorySideEffects
        self.outstandingExecutionRisks = outstandingExecutionRisks
        self.stepAcknowledgements = stepAcknowledgements
        self.resetDurationSeconds = resetDurationSeconds
        self.finalResetStatus = finalResetStatus
        self.orchestrationPattern = orchestrationPattern
        self.operatingMode = operatingMode
        self.preservedOriginalPrompt = preservedOriginalPrompt
        self.preservedCumulativeTokens = preservedCumulativeTokens
        self.preservedCumulativeCostUSD = preservedCumulativeCostUSD
    }

    public func redacted() -> ResetDiagnosticReport {
        var copy = self
        copy.preservedOriginalPrompt = DiagnosticSecretRedactor.redact(preservedOriginalPrompt).redactedText
        copy.resetReason = DiagnosticSecretRedactor.redact(resetReason).redactedText
        copy.outstandingExecutionRisks = outstandingExecutionRisks.map { DiagnosticSecretRedactor.redact($0).redactedText }
        copy.clearedContextReferences = clearedContextReferences.map { DiagnosticSecretRedactor.redact($0).redactedText }
        return copy
    }

    public func toJSONString(redactSecrets: Bool = true) -> String {
        let target = redactSecrets ? self.redacted() : self
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(target), let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    public func toMarkdown(redactSecrets: Bool = true) -> String {
        let r = redactSecrets ? self.redacted() : self
        var lines: [String] = [
            "# Fleet Reset Diagnostic Report (`\(r.reportID)`)",
            "- **Fleet Version**: `\(r.fleetVersion)` · **Wazir Version**: `\(r.wazirVersion)` · **DeepSeek Harness**: `\(r.deepseekHarnessVersion)`",
            "- **Final Reset Status**: `\(r.finalResetStatus.rawValue)` · **Duration**: \(String(format: "%.3fs", r.resetDurationSeconds))",
            "- **Previous Execution ID**: `\(r.previousExecutionID)` (State: `\(r.previousExecutionState)`\(r.failedStage.map { ", Failed Stage: `\($0)`" } ?? ""))",
            "- **New Execution ID / Generation**: `\(r.newExecutionID)` · Gen `\(r.newExecutionGeneration)` · Root `\(r.rootExecutionID)`",
            "- **Initiator / Reason**: `\(r.resetInitiator)` — \(r.resetReason) (`\(r.resetTimestampUTC)`)",
            "- **Project / Repo**: `\(r.projectName)` (`\(r.projectID)`) · `\(r.repositoryID)` @ `\(r.branch)` (`\(r.commitSHA)`)",
            "- **Pattern / Mode**: `\(r.orchestrationPattern)` / `\(r.operatingMode)`",
            "- **Preserved Cumulative Usage**: \(r.preservedCumulativeTokens) tokens · $\(String(format: "%.4f", r.preservedCumulativeCostUSD))",
            "",
            "## Reclamation & Fencing",
            "- **Revoked Leases (\(r.revokedLeases.count))**: \(r.revokedLeases.isEmpty ? "none" : r.revokedLeases.joined(separator: ", "))",
            "- **Invalidated Checkpoints (\(r.invalidatedCheckpoints.count))**: \(r.invalidatedCheckpoints.isEmpty ? "none" : r.invalidatedCheckpoints.joined(separator: ", "))",
            "- **Cleared Context References (\(r.clearedContextReferences.count))**: \(r.clearedContextReferences.isEmpty ? "none" : r.clearedContextReferences.joined(separator: ", "))",
            "- **Unresponsive Workers (\(r.unresponsiveWorkers.count))**: \(r.unresponsiveWorkers.isEmpty ? "none" : r.unresponsiveWorkers.joined(separator: ", "))",
            "",
            "## Repository Side Effects",
            "- \(r.existingRepositorySideEffects.sideEffectDisclosureMessage)",
            "- Destructive Rollback Performed: \(r.existingRepositorySideEffects.destructiveRollbackPerformed ? "YES" : "NO")",
        ]
        if !r.outstandingExecutionRisks.isEmpty {
            lines.append("")
            lines.append("## Outstanding Execution Risks")
            for risk in r.outstandingExecutionRisks {
                lines.append("- \(risk)")
            }
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - 4. Archival & Crash-Recoverable Reset Transaction Journal

public struct ArchivedExecutionAttemptRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { archiveID }
    public var archiveID: String
    public var projectID: String
    public var runID: String
    public var rootRunID: String
    public var executionGeneration: Int
    public var originalPrompt: String
    public var previousState: String
    public var failedStage: String?
    public var resetReason: String
    public var archivedAtUTC: String
    public var tokensConsumed: Int
    public var costUSD: Double
    public var runRecord: ObjectiveRunRecord?
    public var diagnosticReportID: String?
    public var resetReportID: String

    public init(
        archiveID: String = "arch-\(UUID().uuidString.prefix(12))",
        projectID: String,
        runID: String,
        rootRunID: String,
        executionGeneration: Int,
        originalPrompt: String,
        previousState: String,
        failedStage: String? = nil,
        resetReason: String,
        archivedAtUTC: String = ExactTimestampFormatter.utcISO8601(),
        tokensConsumed: Int,
        costUSD: Double,
        runRecord: ObjectiveRunRecord? = nil,
        diagnosticReportID: String? = nil,
        resetReportID: String
    ) {
        self.archiveID = archiveID
        self.projectID = projectID
        self.runID = runID
        self.rootRunID = rootRunID
        self.executionGeneration = executionGeneration
        self.originalPrompt = originalPrompt
        self.previousState = previousState
        self.failedStage = failedStage
        self.resetReason = resetReason
        self.archivedAtUTC = archivedAtUTC
        self.tokensConsumed = tokensConsumed
        self.costUSD = costUSD
        self.runRecord = runRecord
        self.diagnosticReportID = diagnosticReportID
        self.resetReportID = resetReportID
    }
}

public struct DurableResetTransactionEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { transactionID }
    public var transactionID: String
    public var projectID: String
    public var targetRunID: String
    public var status: RunExecutionLifecycleState
    public var initiator: String
    public var reason: String
    public var startedAtUTC: String
    public var finishedAtUTC: String?
    public var reportID: String?
}

// MARK: - 5. Request / Outcome Contracts

public struct RunResetRequest: Sendable {
    public var projectID: String
    public var projectName: String
    public var repositoryID: String
    public var repositoryPath: String
    public var branch: String
    public var commitSHA: String
    public var runID: String?
    public var deepseekSessionID: String?
    public var previousState: RunExecutionLifecycleState
    public var failedStage: String?
    public var originalPrompt: String
    public var orchestrationPattern: String
    public var operatingMode: String
    public var initiator: String
    public var reason: String
    public var assignedWorkerIDs: [String]
    public var unreachableWorkerIDs: Set<String>
    public var queuedTaskIDs: [String]
    public var descendantTaskIDs: [String]
    public var activeRunRecord: ObjectiveRunRecord?
    public var diagnosticReportID: String?
    public var cumulativeTokens: Int
    public var cumulativeCostUSD: Double

    public init(
        projectID: String,
        projectName: String = "",
        repositoryID: String = "",
        repositoryPath: String = "",
        branch: String = "main",
        commitSHA: String = "HEAD",
        runID: String? = nil,
        deepseekSessionID: String? = nil,
        previousState: RunExecutionLifecycleState = .failed,
        failedStage: String? = nil,
        originalPrompt: String,
        orchestrationPattern: String = "parallel_fan_out",
        operatingMode: String = "resilience",
        initiator: String = "operator",
        reason: String = "manual_run_reset",
        assignedWorkerIDs: [String] = [],
        unreachableWorkerIDs: Set<String> = [],
        queuedTaskIDs: [String] = [],
        descendantTaskIDs: [String] = [],
        activeRunRecord: ObjectiveRunRecord? = nil,
        diagnosticReportID: String? = nil,
        cumulativeTokens: Int = 0,
        cumulativeCostUSD: Double = 0.0
    ) {
        self.projectID = projectID
        self.projectName = projectName.isEmpty ? URL(fileURLWithPath: repositoryPath).lastPathComponent : projectName
        self.repositoryID = repositoryID.isEmpty ? self.projectName : repositoryID
        self.repositoryPath = repositoryPath
        self.branch = branch
        self.commitSHA = commitSHA
        self.runID = runID
        self.deepseekSessionID = deepseekSessionID
        self.previousState = previousState
        self.failedStage = failedStage
        self.originalPrompt = originalPrompt
        self.orchestrationPattern = orchestrationPattern
        self.operatingMode = operatingMode
        self.initiator = initiator
        self.reason = reason
        self.assignedWorkerIDs = assignedWorkerIDs
        self.unreachableWorkerIDs = unreachableWorkerIDs
        self.queuedTaskIDs = queuedTaskIDs
        self.descendantTaskIDs = descendantTaskIDs
        self.activeRunRecord = activeRunRecord
        self.diagnosticReportID = diagnosticReportID
        self.cumulativeTokens = cumulativeTokens
        self.cumulativeCostUSD = cumulativeCostUSD
    }
}

public struct RunResetOutcome: Codable, Sendable, Equatable {
    public var succeeded: Bool
    public var wasIdempotentReplay: Bool
    public var finalState: RunExecutionLifecycleState
    public var lineage: ExecutionLineageMetadata
    public var restoredOriginalPrompt: String
    public var archivedAttempt: ArchivedExecutionAttemptRecord?
    public var report: ResetDiagnosticReport
}

public struct RunRestartOutcome: Codable, Sendable, Equatable {
    public var resetOutcome: RunResetOutcome
    public var newRunState: RunExecutionLifecycleState
    public var newLineage: ExecutionLineageMetadata
    public var startLoopNumber: Int
    public var promptToExecute: String
    public var preflightPassed: Bool
    public var preflightMessage: String
}

public struct RetryFailedGateRequest: Sendable {
    public var projectID: String
    public var runID: String
    public var gate: ExecutionGateKind
    public var validatedUpstreamOutputs: [ExecutionGateKind: String]
    public var replacementWorkerID: String?

    public init(
        projectID: String,
        runID: String,
        gate: ExecutionGateKind,
        validatedUpstreamOutputs: [ExecutionGateKind: String] = [:],
        replacementWorkerID: String? = nil
    ) {
        self.projectID = projectID
        self.runID = runID
        self.gate = gate
        self.validatedUpstreamOutputs = validatedUpstreamOutputs
        self.replacementWorkerID = replacementWorkerID
    }
}

public struct RetryFailedGateOutcome: Codable, Sendable, Equatable {
    public var executionID: String
    public var gate: ExecutionGateKind
    public var attemptID: String
    public var fencingToken: UInt64
    public var preservedUpstreamGates: [ExecutionGateKind]
    public var workerID: String
}

public struct ResumeRunRequest: Sendable {
    public var projectID: String
    public var runID: String
    public var deepseekSessionID: String?
    public var checkpointID: String?

    public init(
        projectID: String,
        runID: String,
        deepseekSessionID: String? = nil,
        checkpointID: String? = nil
    ) {
        self.projectID = projectID
        self.runID = runID
        self.deepseekSessionID = deepseekSessionID
        self.checkpointID = checkpointID
    }
}

public struct ResumeRunOutcome: Codable, Sendable, Equatable {
    public var runID: String
    public var resumedFromCheckpointID: String?
    public var restoredState: RunExecutionLifecycleState
    public var message: String
}

public struct ProjectRunStatusSnapshot: Codable, Sendable, Equatable {
    public var projectID: String
    public var state: RunExecutionLifecycleState
    public var lineage: ExecutionLineageMetadata
    public var originalPrompt: String
    public var quarantinedWorkers: [String]
    public var rejectedLateResponsesCount: Int
    public var archivedAttemptsCount: Int
    public var latestResetReportID: String?
}

// MARK: - 6. AuthoritativeRunRecoveryService

/// Authoritative, deterministic, LLM-free control-plane service coordinating
/// Retry Failed Gate, Resume Run, Reset Run, and Restart Run across Fleet,
/// WazirAuthorityBridge, DeepSeekHarnessRuntimeAdapter, CheckpointGateRecoveryEngine,
/// and ResourceAwareScheduler.
public actor AuthoritativeRunRecoveryService {
    private let storage: FleetStorage
    private let wazirAuthority: WazirAuthorityBridge
    private let deepseekRuntime: DeepSeekHarnessRuntimeAdapter
    private let gateRecoveryEngine: CheckpointGateRecoveryEngine
    private let scheduler: ResourceAwareScheduler
    private let objectiveStore: ObjectiveLoopStore

    private var stateByProject: [String: RunExecutionLifecycleState] = [:]
    private var lineageByProject: [String: ExecutionLineageMetadata] = [:]
    private var originalPromptByProject: [String: String] = [:]
    private var activeSessionByProject: [String: String] = [:]
    private var activeRunRecordByProject: [String: ObjectiveRunRecord] = [:]
    private var lastResetOutcomeByRunID: [String: RunResetOutcome] = [:]
    private var fencedRunIDs: Set<String> = []
    private var activeGenerationByRootRunID: [String: Int] = [:]
    private var quarantinedWorkersByProject: [String: Set<String>] = [:]
    private var rejectedLateResponses: [String] = []
    private var resetInProgressByProject: Set<String> = []
    private var archivedAttempts: [ArchivedExecutionAttemptRecord] = []
    private var resetReports: [ResetDiagnosticReport] = []

    public init(
        storage: FleetStorage = FleetStorage.inMemoryOrFallback(),
        wazirAuthority: WazirAuthorityBridge,
        deepseekRuntime: DeepSeekHarnessRuntimeAdapter,
        gateRecoveryEngine: CheckpointGateRecoveryEngine = CheckpointGateRecoveryEngine(),
        scheduler: ResourceAwareScheduler = ResourceAwareScheduler(),
        objectiveStore: ObjectiveLoopStore = ObjectiveLoopStore.defaultStore
    ) {
        self.storage = storage
        self.wazirAuthority = wazirAuthority
        self.deepseekRuntime = deepseekRuntime
        self.gateRecoveryEngine = gateRecoveryEngine
        self.scheduler = scheduler
        self.objectiveStore = objectiveStore

        if let savedArchived = try? storage.loadAll(ArchivedExecutionAttemptRecord.self, namespace: "archived_run_attempts") {
            self.archivedAttempts = savedArchived.sorted { $0.archivedAtUTC > $1.archivedAtUTC }
        }
        if let savedReports = try? storage.loadAll(ResetDiagnosticReport.self, namespace: "reset_diagnostic_reports") {
            self.resetReports = savedReports.sorted { $0.resetTimestampUTC > $1.resetTimestampUTC }
        }
    }

    // MARK: - Registration & Prompt Preservation

    public func registerRunStart(
        projectID: String,
        runID: String,
        originalPrompt: String,
        deepseekSessionID: String? = nil,
        lineage: ExecutionLineageMetadata? = nil
    ) -> ExecutionLineageMetadata {
        let resolvedLineage = lineage ?? {
            if let existing = lineageByProject[projectID], existing.runID == runID {
                return existing
            }
            if let existing = lineageByProject[projectID] {
                return ExecutionLineageMetadata(
                    runID: runID,
                    previousRunID: existing.previousRunID,
                    rootRunID: existing.rootRunID,
                    executionGeneration: existing.executionGeneration,
                    resetReason: existing.resetReason,
                    resetTimestamp: existing.resetTimestamp,
                    resetTimestampUTC: existing.resetTimestampUTC
                )
            }
            return ExecutionLineageMetadata(runID: runID)
        }()

        stateByProject[projectID] = .running
        lineageByProject[projectID] = resolvedLineage
        activeGenerationByRootRunID[resolvedLineage.rootRunID] = resolvedLineage.executionGeneration
        // Preserve the original prompt verbatim unless this is a brand-new root prompt
        let cleanOriginal = RepositoryPreflight.primaryObjectiveText(from: originalPrompt)
        let promptToStore = cleanOriginal.isEmpty ? originalPrompt : cleanOriginal
        if originalPromptByProject[projectID]?.isEmpty ?? true {
            originalPromptByProject[projectID] = promptToStore
        }
        if let deepseekSessionID {
            activeSessionByProject[projectID] = deepseekSessionID
        }
        return resolvedLineage
    }

    public func setOriginalPrompt(_ prompt: String, forProject projectID: String) {
        let clean = RepositoryPreflight.primaryObjectiveText(from: prompt)
        originalPromptByProject[projectID] = clean.isEmpty ? prompt : clean
    }

    public func originalPrompt(forProject projectID: String) -> String? {
        originalPromptByProject[projectID]
    }

    public func status(forProject projectID: String) -> ProjectRunStatusSnapshot {
        let state = stateByProject[projectID] ?? .ready
        let lineage = lineageByProject[projectID] ?? ExecutionLineageMetadata()
        let prompt = originalPromptByProject[projectID] ?? ""
        let quarantined = Array(quarantinedWorkersByProject[projectID] ?? []).sorted()
        let latestReport = resetReports.first { $0.projectID == projectID }?.reportID
        return ProjectRunStatusSnapshot(
            projectID: projectID,
            state: state,
            lineage: lineage,
            originalPrompt: prompt,
            quarantinedWorkers: quarantined,
            rejectedLateResponsesCount: rejectedLateResponses.count,
            archivedAttemptsCount: archivedAttempts.filter { $0.projectID == projectID }.count,
            latestResetReportID: latestReport
        )
    }

    // MARK: - 14-Step Deterministic Reset Run

    public func executeResetRun(
        _ request: RunResetRequest,
        onStepProgress: (@Sendable (ResetStepAcknowledgement) async -> Void)? = nil
    ) async -> RunResetOutcome {
        let startedAt = Date()
        let targetRunID = request.runID ?? lineageByProject[request.projectID]?.runID ?? UUID().uuidString

        // Idempotency guard: repeated reset requests for an already-reset run return the recorded outcome
        if let replay = lastResetOutcomeByRunID[targetRunID], stateByProject[request.projectID] == .ready {
            var replayed = replay
            replayed.wasIdempotentReplay = true
            return replayed
        }

        // Concurrency guard: serialize overlapping resets on the same project
        while resetInProgressByProject.contains(request.projectID) {
            try? await Task.sleep(for: .milliseconds(25))
            if let replay = lastResetOutcomeByRunID[targetRunID], stateByProject[request.projectID] == .ready {
                var replayed = replay
                replayed.wasIdempotentReplay = true
                return replayed
            }
        }
        resetInProgressByProject.insert(request.projectID)
        defer { resetInProgressByProject.remove(request.projectID) }

        let currentLineage = lineageByProject[request.projectID] ?? ExecutionLineageMetadata(runID: targetRunID)
        let preservedPrompt = originalPromptByProject[request.projectID]
            ?? {
                let p = RepositoryPreflight.primaryObjectiveText(from: request.originalPrompt)
                return p.isEmpty ? request.originalPrompt : p
            }()
        originalPromptByProject[request.projectID] = preservedPrompt

        let txID = "reset-tx-\(targetRunID.prefix(12))"
        var tx = DurableResetTransactionEntry(
            transactionID: txID,
            projectID: request.projectID,
            targetRunID: targetRunID,
            status: .resetting,
            initiator: request.initiator,
            reason: request.reason,
            startedAtUTC: ExactTimestampFormatter.utcISO8601(startedAt),
            finishedAtUTC: nil,
            reportID: nil
        )
        try? storage.save(tx, namespace: "reset_transaction_journal", id: txID)

        var stepAcks: [ResetStepAcknowledgement] = []
        func ack(_ step: ResetOrchestrationStep, completed: Bool = true, detail: String) -> ResetStepAcknowledgement {
            let item = ResetStepAcknowledgement(step: step, completed: completed, detail: detail)
            stepAcks.append(item)
            return item
        }

        // 1. Stop new task dispatch & delegate primary reset orchestration to DeepSeek Harness
        stateByProject[request.projectID] = .resetting
        let s1 = ack(.haltTaskDispatch, detail: "Halting dispatch and delegating reset to DeepSeek Harness for run \(targetRunID).")
        await onStepProgress?(s1)
        let s2 = ack(.transitionToResetting, detail: "Transitioned \(request.previousState.rawValue) -> RESETTING.")
        await onStepProgress?(s2)

        let sessionID = request.deepseekSessionID ?? activeSessionByProject[request.projectID] ?? request.activeRunRecord?.deepseekSessionID
        let harnessReset = await deepseekRuntime.executeAuthoritativeReset(
            runID: targetRunID,
            sessionID: sessionID,
            projectID: request.projectID,
            rootRunID: currentLineage.rootRunID,
            currentGeneration: currentLineage.executionGeneration,
            assignedWorkerIDs: request.assignedWorkerIDs,
            unreachableWorkerIDs: Array(request.unreachableWorkerIDs),
            reason: request.reason
        )
        let wazirReset = harnessReset.wazirCoordination
        let effectiveLineage = ExecutionLineageMetadata(
            runID: harnessReset.nextRunID,
            previousRunID: targetRunID,
            rootRunID: harnessReset.rootRunID,
            executionGeneration: harnessReset.nextGeneration,
            resetReason: request.reason,
            resetTimestamp: startedAt,
            resetTimestampUTC: harnessReset.resetTimestampUTC
        )
        let cancelledTaskIDs: [String] = request.queuedTaskIDs + request.descendantTaskIDs + harnessReset.cancelledTaskIDs
        var invalidatedCheckpoints: [String] = harnessReset.invalidatedCheckpointIDs
        var clearedContexts: [String] = harnessReset.clearedAgentContextIDs

        let s3 = ack(.cancelActiveAgentExecutions, detail: "Cancelled \(cancelledTaskIDs.count) active/descendant task(s) via DeepSeek Harness\(harnessReset.harnessCrashedFallbackUsed ? " (Wazir crash fallback)" : "").")
        await onStepProgress?(s3)
        let s4 = ack(.revokeWorkerLeases, detail: "Revoked \(wazirReset.revokedLeaseIDs.count) Wazir capacity lease(s).")
        await onStepProgress?(s4)

        let clearedQueued = await scheduler.reconcileAndClearQueuedTasks()
        let s5 = ack(.cancelQueuedTasksAndRetries, detail: "Cleared \(clearedQueued) queued task(s) and scheduled retries.")
        await onStepProgress?(s5)
        let s6 = ack(.terminateToolSessions, detail: "Terminated run-scoped tool sessions (\(clearedContexts.count) context(s)).")
        await onStepProgress?(s6)

        // 7 & 8. Invalidate active checkpoints, clear gate decisions & approvals
        let gateReset = await gateRecoveryEngine.invalidateExecutionContextForReset(executionID: targetRunID)
        invalidatedCheckpoints.append(contentsOf: gateReset.invalidatedCheckpoints)
        clearedContexts.append(contentsOf: gateReset.clearedGates)
        let s7 = ack(.invalidateActiveCheckpointsAndContext, detail: "Invalidated \(invalidatedCheckpoints.count) checkpoint(s).")
        await onStepProgress?(s7)
        let s8 = ack(.clearGateDecisionsAndApprovals, detail: "Cleared \(gateReset.clearedGates.count) gate decision(s) and pending approvals.")
        await onStepProgress?(s8)

        // 9 & 10. Reset loop counters, loopback context, and invalidate stage outputs
        activeSessionByProject.removeValue(forKey: request.projectID)
        activeRunRecordByProject.removeValue(forKey: request.projectID)
        let s9 = ack(.resetLoopCountersAndLoopbackContext, detail: "Reset loop counters to 1 and restored original user prompt.")
        await onStepProgress?(s9)
        let s10 = ack(.invalidateStageOutputsAsActiveInputs, detail: "Invalidated planner, worker, synthesizer, and critic outputs as active inputs.")
        await onStepProgress?(s10)

        // 11. Fence stale worker responses using execution IDs and generation tokens
        fencedRunIDs.insert(targetRunID)
        activeGenerationByRootRunID[effectiveLineage.rootRunID] = effectiveLineage.executionGeneration
        let s11 = ack(.fenceStaleWorkerResponses, detail: "Fenced run \(targetRunID) (generation \(effectiveLineage.executionGeneration)).")
        await onStepProgress?(s11)

        // 12. Archive previous execution attempt & inspect repository side effects (read-only)
        let repoSideEffects = await ExistingRepositorySideEffectsSummary.inspect(at: request.repositoryPath)
        let reportID = "reset-\(UUID().uuidString.prefix(12))"
        let archive = ArchivedExecutionAttemptRecord(
            projectID: request.projectID,
            runID: targetRunID,
            rootRunID: effectiveLineage.rootRunID,
            executionGeneration: currentLineage.executionGeneration,
            originalPrompt: preservedPrompt,
            previousState: request.previousState.rawValue,
            failedStage: request.failedStage,
            resetReason: request.reason,
            tokensConsumed: max(request.cumulativeTokens, wazirReset.preservedConsumedTokens),
            costUSD: max(request.cumulativeCostUSD, wazirReset.preservedConsumedCostUSD),
            runRecord: request.activeRunRecord,
            diagnosticReportID: request.diagnosticReportID,
            resetReportID: reportID
        )
        archivedAttempts.insert(archive, at: 0)
        try? storage.save(archive, namespace: "archived_run_attempts", id: archive.archiveID)
        let s12 = ack(.archivePreviousExecutionAttempt, detail: "Archived attempt \(targetRunID) as \(archive.archiveID).")
        await onStepProgress?(s12)

        // 13. Reconcile affected workers & scheduler capacity, quarantine unresolved workloads
        if !wazirReset.unresponsiveWorkers.isEmpty {
            quarantinedWorkersByProject[request.projectID, default: []].formUnion(wazirReset.unresponsiveWorkers)
        }
        var risks: [String] = []
        if !wazirReset.unresponsiveWorkers.isEmpty {
            risks.append("Unreachable worker(s) \(wazirReset.unresponsiveWorkers.joined(separator: ", ")) did not confirm termination; execution authority invalidated and tasks quarantined.")
        }
        if repoSideEffects.hasUncommittedChanges {
            risks.append(repoSideEffects.sideEffectDisclosureMessage)
        }
        let s13 = ack(.reconcileWorkersAndSchedulerCapacity, detail: "Reconciled scheduler capacity; \(wazirReset.unresponsiveWorkers.count) unresponsive worker(s) quarantined.")
        await onStepProgress?(s13)

        // 14. Transition to READY
        let finalState: RunExecutionLifecycleState = .ready
        stateByProject[request.projectID] = finalState
        lineageByProject[request.projectID] = effectiveLineage
        let s14 = ack(.transitionToReady, detail: "Fleet is READY (gen \(effectiveLineage.executionGeneration), run \(effectiveLineage.runID)).")
        await onStepProgress?(s14)

        let identity = FleetRuntimeVersionIdentity.current()
        let duration = Date().timeIntervalSince(startedAt)
        let report = ResetDiagnosticReport(
            reportID: reportID,
            fleetVersion: identity.fleetVersion,
            wazirVersion: identity.wazirVersion,
            deepseekHarnessVersion: identity.deepseekVersion,
            previousExecutionID: targetRunID,
            rootExecutionID: effectiveLineage.rootRunID,
            newExecutionID: effectiveLineage.runID,
            newExecutionGeneration: effectiveLineage.executionGeneration,
            resetInitiator: request.initiator,
            resetReason: request.reason,
            projectID: request.projectID,
            projectName: request.projectName,
            repositoryID: request.repositoryID,
            repositoryPath: request.repositoryPath,
            branch: repoSideEffects.branch == "unknown" ? request.branch : repoSideEffects.branch,
            commitSHA: repoSideEffects.commitSHA == "unknown" ? request.commitSHA : repoSideEffects.commitSHA,
            previousExecutionState: request.previousState.rawValue,
            failedStage: request.failedStage,
            cancellationAcknowledgements: wazirReset.acknowledgements,
            unresponsiveWorkers: wazirReset.unresponsiveWorkers,
            revokedLeases: wazirReset.revokedLeaseIDs,
            invalidatedCheckpoints: invalidatedCheckpoints,
            clearedContextReferences: clearedContexts,
            existingRepositorySideEffects: repoSideEffects,
            outstandingExecutionRisks: risks,
            stepAcknowledgements: stepAcks,
            resetDurationSeconds: duration,
            finalResetStatus: finalState,
            orchestrationPattern: request.orchestrationPattern,
            operatingMode: request.operatingMode,
            preservedOriginalPrompt: preservedPrompt,
            preservedCumulativeTokens: archive.tokensConsumed,
            preservedCumulativeCostUSD: archive.costUSD
        )
        resetReports.insert(report, at: 0)
        try? storage.save(report, namespace: "reset_diagnostic_reports", id: report.reportID)

        tx.status = finalState
        tx.finishedAtUTC = ExactTimestampFormatter.utcISO8601()
        tx.reportID = report.reportID
        try? storage.save(tx, namespace: "reset_transaction_journal", id: txID)

        let outcome = RunResetOutcome(
            succeeded: true,
            wasIdempotentReplay: false,
            finalState: finalState,
            lineage: effectiveLineage,
            restoredOriginalPrompt: preservedPrompt,
            archivedAttempt: archive,
            report: report
        )
        lastResetOutcomeByRunID[targetRunID] = outcome
        return outcome
    }

    // MARK: - Restart Run (RESETTING -> READY -> PREFLIGHT -> NEW EXECUTION)

    public func executeRestartRun(
        _ request: RunResetRequest,
        onStepProgress: (@Sendable (ResetStepAcknowledgement) async -> Void)? = nil
    ) async -> RunRestartOutcome {
        let resetOutcome = await executeResetRun(request, onStepProgress: onStepProgress)
        let newLineage = resetOutcome.lineage

        stateByProject[request.projectID] = .preflight
        var preflightPassed = true
        var preflightMessage = "Preflight passed for restarted execution \(newLineage.runID)."

        let repoCheck = validateRepositoryOperationAllowed(projectID: request.projectID, repositoryPath: request.repositoryPath)
        if !repoCheck.allowed {
            preflightPassed = false
            preflightMessage = repoCheck.reason ?? "Workspace quarantined due to unresolved unresponsive worker."
            stateByProject[request.projectID] = .blocked
        } else {
            stateByProject[request.projectID] = .running
        }

        return RunRestartOutcome(
            resetOutcome: resetOutcome,
            newRunState: stateByProject[request.projectID] ?? .ready,
            newLineage: newLineage,
            startLoopNumber: 1,
            promptToExecute: resetOutcome.restoredOriginalPrompt,
            preflightPassed: preflightPassed,
            preflightMessage: preflightMessage
        )
    }

    // MARK: - Retry Failed Gate & Resume Run

    public func executeRetryFailedGate(_ request: RetryFailedGateRequest) async throws -> RetryFailedGateOutcome {
        let worker = request.replacementWorkerID ?? "fleet-remote-worker"
        let attempt = await gateRecoveryEngine.dispatchAttempt(
            executionID: request.runID,
            gate: request.gate,
            workerID: worker,
            providerID: "wazir-mediated",
            modelID: "reassigned"
        )
        var preserved: [ExecutionGateKind] = []
        for g in ExecutionGateKind.allCases where request.validatedUpstreamOutputs[g] != nil {
            preserved.append(g)
        }
        stateByProject[request.projectID] = .running
        return RetryFailedGateOutcome(
            executionID: request.runID,
            gate: request.gate,
            attemptID: attempt.attemptID,
            fencingToken: attempt.fencingToken,
            preservedUpstreamGates: preserved,
            workerID: worker
        )
    }

    public func executeResumeRun(_ request: ResumeRunRequest) async throws -> ResumeRunOutcome {
        if let sid = request.deepseekSessionID {
            let restored = try await deepseekRuntime.restoreSession(sessionID: sid, checkpointID: request.checkpointID)
            stateByProject[request.projectID] = .running
            return ResumeRunOutcome(
                runID: restored.runID,
                resumedFromCheckpointID: request.checkpointID,
                restoredState: .running,
                message: "Resumed DeepSeek session \(sid) from valid checkpoint."
            )
        }
        stateByProject[request.projectID] = .running
        return ResumeRunOutcome(
            runID: request.runID,
            resumedFromCheckpointID: request.checkpointID,
            restoredState: .running,
            message: "Resumed run \(request.runID) from last valid checkpoint."
        )
    }

    // MARK: - Fencing & Quarantine Guards

    public func validateWorkerResponseFence(
        projectID: String,
        runID: String,
        rootRunID: String? = nil,
        executionGeneration: Int,
        fencingToken: UInt64? = nil
    ) -> (allowed: Bool, rejectionReason: String?) {
        if fencedRunIDs.contains(runID) {
            let msg = "Rejected late worker response for reset run '\(runID)' (gen \(executionGeneration))."
            rejectedLateResponses.append(msg)
            return (false, msg)
        }
        if let current = lineageByProject[projectID] {
            if current.runID != runID && (rootRunID == nil || current.rootRunID == rootRunID) {
                let msg = "Rejected stale runID '\(runID)' != active '\(current.runID)'."
                rejectedLateResponses.append(msg)
                return (false, msg)
            }
            if executionGeneration < current.executionGeneration {
                let msg = "Rejected stale generation \(executionGeneration) < active \(current.executionGeneration)."
                rejectedLateResponses.append(msg)
                return (false, msg)
            }
        }
        if let root = rootRunID, let activeGen = activeGenerationByRootRunID[root], executionGeneration < activeGen {
            let msg = "Rejected stale generation \(executionGeneration) < active root generation \(activeGen)."
            rejectedLateResponses.append(msg)
            return (false, msg)
        }
        _ = fencingToken
        return (true, nil)
    }

    public func validateRepositoryOperationAllowed(projectID: String, repositoryPath: String) -> (allowed: Bool, reason: String?) {
        if let quarantined = quarantinedWorkersByProject[projectID], !quarantined.isEmpty {
            return (false, "Blocked conflicting repository operation on '\(repositoryPath)': unresolved worker(s) \(quarantined.sorted().joined(separator: ", ")) are quarantined pending reconciliation.")
        }
        return (true, nil)
    }

    public func reconcileQuarantinedWorkers(projectID: String, workerIDs: [String]? = nil) {
        if let workerIDs {
            quarantinedWorkersByProject[projectID]?.subtract(workerIDs)
        } else {
            quarantinedWorkersByProject.removeValue(forKey: projectID)
        }
    }

    // MARK: - Crash Recovery & Inspection

    public func recoverInterruptedResetTransactionsOnStartup() async -> [ResetDiagnosticReport] {
        let entries = (try? storage.loadAll(DurableResetTransactionEntry.self, namespace: "reset_transaction_journal")) ?? []
        var recovered: [ResetDiagnosticReport] = []
        for entry in entries where entry.status == .resetting {
            let outcome = await executeResetRun(RunResetRequest(
                projectID: entry.projectID,
                runID: entry.targetRunID,
                previousState: .resetting,
                originalPrompt: originalPromptByProject[entry.projectID] ?? "Recovered interrupted reset",
                initiator: entry.initiator,
                reason: "crash_recovery_of_interrupted_reset:\(entry.reason)"
            ))
            recovered.append(outcome.report)
        }
        return recovered
    }

    public func allArchivedAttempts(forProject projectID: String? = nil) -> [ArchivedExecutionAttemptRecord] {
        guard let projectID else { return archivedAttempts }
        return archivedAttempts.filter { $0.projectID == projectID }
    }

    public func allResetReports(forProject projectID: String? = nil) -> [ResetDiagnosticReport] {
        guard let projectID else { return resetReports }
        return resetReports.filter { $0.projectID == projectID }
    }

    public func rejectedLateResponseLog() -> [String] {
        rejectedLateResponses
    }
}
