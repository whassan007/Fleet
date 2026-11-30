import Foundation

// MARK: - Stage execution interface

public enum ObjectiveStageRole: String, Codable, Sendable {
    case planner, worker, synthesizer, critic
}

public struct ObjectiveStageRequest: Sendable {
    public let stageID: String
    public let role: ObjectiveStageRole
    public let title: String
    public let messages: [ChatMessage]
    public let tokenBudget: Int
    public let executionContext: ExecutionContext?

    public init(stageID: String, role: ObjectiveStageRole, title: String, messages: [ChatMessage],
                tokenBudget: Int, executionContext: ExecutionContext? = nil) {
        self.stageID = stageID
        self.role = role
        self.title = title
        self.messages = messages
        self.tokenBudget = tokenBudget
        self.executionContext = executionContext
    }
}

public struct ObjectiveStageOutput: Sendable, Equatable {
    public var text: String
    public var tokens: Int
    public var worker: String
    public var model: String
    public init(text: String, tokens: Int, worker: String, model: String) {
        self.text = text
        self.tokens = tokens
        self.worker = worker
        self.model = model
    }
}

public enum ObjectiveStageResult: Sendable, Equatable {
    case success(ObjectiveStageOutput)
    case workerUnavailable(String)
    case failed(String)
    case cancelled
}

public typealias ObjectiveStageExecutor = @Sendable (ObjectiveStageRequest) async -> ObjectiveStageResult

public enum ObjectiveRunEvent: Sendable {
    case updated(ObjectiveRunRecord)
    case planned([AgentPrompts.Subtask], firstIndex: Int, deterministic: Bool)
    case log(stageID: String, String)
}

public struct ObjectiveRunHooks: Sendable {
    public var events: @Sendable (ObjectiveRunEvent) async -> Void
    /// Called after the plan is built; false cancels the run.
    public var approvePlan: (@Sendable ([AgentPrompts.Subtask]) async -> Bool)?
    /// Bounded recovery for repository preflight failures. Returns a new path to try, or nil.
    public var recoverRepository: (@Sendable (PreflightResult) async -> String?)?
    /// Working-tree changes and tool runs Fleet itself observed (implementation objectives).
    public var collectExecutionEvidence: (@Sendable (ObjectiveContract) async -> (modifiedFiles: [String], tools: [ToolExecutionEvidence]))?
    /// True when the user cancelled or ended the loop.
    public var shouldStop: (@Sendable () async -> Bool)?

    public init(events: @escaping @Sendable (ObjectiveRunEvent) async -> Void = { _ in },
                approvePlan: (@Sendable ([AgentPrompts.Subtask]) async -> Bool)? = nil,
                recoverRepository: (@Sendable (PreflightResult) async -> String?)? = nil,
                collectExecutionEvidence: (@Sendable (ObjectiveContract) async -> (modifiedFiles: [String], tools: [ToolExecutionEvidence]))? = nil,
                shouldStop: (@Sendable () async -> Bool)? = nil) {
        self.events = events
        self.approvePlan = approvePlan
        self.recoverRepository = recoverRepository
        self.collectExecutionEvidence = collectExecutionEvidence
        self.shouldStop = shouldStop
    }
}

public struct ObjectiveRunConfiguration: Sendable {
    public var request: String
    public var requestedPath: String
    public var registeredProjects: [String]
    public var expectedProjectUUID: String?
    public var expectedProjectID: String?
    public var expectedProjectName: String?
    public var expectedRepositoryPath: String?
    public var expectedBranch: String?
    public var expectedCommit: String?
    public var executionContext: ExecutionContext?
    public var assignedWorkers: [WorkerCapabilityDescriptor]
    public var budget: ExecutionBudget
    public var maxSubtasks: Int
    public var sequentialWorkers: Bool
    public var explicitIntent: TypedExecutionIntent?
    public var explicitUIAction: ExplicitUIExecutionAction?
    public var remediationTasks: [StructuredRemediationTask]
    public var selectedPattern: OrchestrationPatternKind
    public var budgetLedger: AuthoritativeBudgetLedger?
    public var budgetAllocationMode: BudgetAllocationMode

    public init(request: String, requestedPath: String, registeredProjects: [String] = [],
                expectedProjectUUID: String? = nil, expectedProjectID: String? = nil,
                expectedProjectName: String? = nil, expectedRepositoryPath: String? = nil,
                expectedBranch: String? = nil, expectedCommit: String? = nil,
                executionContext: ExecutionContext? = nil,
                assignedWorkers: [WorkerCapabilityDescriptor] = [],
                budget: ExecutionBudget = ExecutionBudget(), maxSubtasks: Int = 4, sequentialWorkers: Bool = false,
                explicitIntent: TypedExecutionIntent? = nil,
                explicitUIAction: ExplicitUIExecutionAction? = nil,
                remediationTasks: [StructuredRemediationTask] = [],
                selectedPattern: OrchestrationPatternKind = .fleetCanonical,
                budgetLedger: AuthoritativeBudgetLedger? = nil,
                budgetAllocationMode: BudgetAllocationMode = .adaptive) {
        self.request = request
        self.requestedPath = requestedPath
        self.registeredProjects = registeredProjects
        self.expectedProjectUUID = expectedProjectUUID
        self.expectedProjectID = expectedProjectID
        self.expectedProjectName = expectedProjectName
        self.expectedRepositoryPath = expectedRepositoryPath
        self.expectedBranch = expectedBranch
        self.expectedCommit = expectedCommit
        self.executionContext = executionContext
        self.assignedWorkers = assignedWorkers
        self.budget = budget
        self.maxSubtasks = max(1, maxSubtasks)
        self.sequentialWorkers = sequentialWorkers
        self.explicitIntent = explicitIntent
        self.explicitUIAction = explicitUIAction
        self.remediationTasks = remediationTasks
        self.selectedPattern = selectedPattern
        self.budgetLedger = budgetLedger
        self.budgetAllocationMode = budgetAllocationMode
    }
}

// MARK: - Bounded Automatic Recovery (Section 7)

public struct BoundedAutomaticRecoveryRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(attemptNumber)-\(configurationFingerprint)" }
    public let attemptNumber: Int
    public let timestampUTC: String
    public let quarantinedIteration: Int
    public let failureClassification: DiagnosticFailureClassificationCode
    public let configurationFingerprint: String
    public let checkpointRestoredID: String?
    public let reassignedWorkerID: String?
    public let strategyApplied: String
    public let fencingToken: UInt64
    public let escalated: Bool
}

public enum BoundedAutomaticRecoveryDecision: Sendable, Equatable {
    case recover(BoundedAutomaticRecoveryRecord)
    case rejectIdenticalConfig(String)
    case escalateExhausted(String)
}

public enum BoundedAutomaticRecoveryEngine {
    public static func configurationFingerprint(
        workerID: String,
        modelID: String,
        capabilityLevel: AgenticExecutionCapabilityLevel,
        promptHash: String,
        evidenceDigest: String
    ) -> String {
        PromptHashing.sha256([workerID, modelID, capabilityLevel.rawValue, promptHash, evidenceDigest].joined(separator: "|"))
    }

    public static func evaluate(
        attemptCount: Int,
        maxAttempts: Int = 2,
        previousFingerprints: Set<String>,
        workerID: String,
        modelID: String,
        capabilityLevel: AgenticExecutionCapabilityLevel,
        promptHash: String,
        evidenceDigest: String,
        quarantinedIteration: Int,
        failureClassification: DiagnosticFailureClassificationCode,
        checkpointID: String? = nil,
        reassignedWorkerID: String? = nil,
        strategyApplied: String,
        fencingToken: UInt64
    ) -> BoundedAutomaticRecoveryDecision {
        if attemptCount >= maxAttempts {
            return .escalateExhausted("Bounded recovery exhausted (\(attemptCount)/\(maxAttempts)); escalating with diagnostic report.")
        }
        let fp = configurationFingerprint(
            workerID: workerID,
            modelID: modelID,
            capabilityLevel: capabilityLevel,
            promptHash: promptHash,
            evidenceDigest: evidenceDigest
        )
        if previousFingerprints.contains(fp) {
            return .rejectIdenticalConfig("Refusing to retry identical failing configuration (\(workerID)/\(modelID)/\(capabilityLevel.rawValue)).")
        }
        let rec = BoundedAutomaticRecoveryRecord(
            attemptNumber: attemptCount + 1,
            timestampUTC: ExactTimestampFormatter.utcISO8601(),
            quarantinedIteration: quarantinedIteration,
            failureClassification: failureClassification,
            configurationFingerprint: fp,
            checkpointRestoredID: checkpointID,
            reassignedWorkerID: reassignedWorkerID,
            strategyApplied: strategyApplied,
            fencingToken: fencingToken,
            escalated: false
        )
        return .recover(rec)
    }
}

// MARK: - Run record

public struct ObjectiveRunRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var originalRequest: String
    public var kind: ObjectiveKind
    public var contract: ObjectiveContract?
    public var preflight: PreflightResult?
    public var inspectedFiles: [String]
    public var candidateFileCount: Int
    public var iterations: [IterationRecord]
    public var outcome: IntegrityOutcome
    public var stopReason: LoopStopReason?
    public var reason: String
    public var finalDeliverable: String?
    public var criticVerdictSummary: String
    public var verifierVerdictSummary: String
    public var blockers: [String]
    public var recoveryLog: [String]
    public var recoveryAttempts: Int
    public var tokensUsed: Int
    public var startedAt: Date
    public var updatedAt: Date
    public var finishedAt: Date?
    public var isActive: Bool
    public var ledger: ProjectContextLedger
    public var attribution: FailureAttribution
    public var executionContext: ExecutionContext?
    public var unifiedState: UnifiedExecutionLifecycleState
    public var outcomeDimensions: ExecutionOutcomeDimensions
    public var quarantinedIterations: [IterationRecord]
    public var contextRecoveryAttempts: Int
    public var nodeDiagnostics: [CanonicalNodeDiagnosticRecord]
    public var executionEvents: [CanonicalExecutionEventRecord]
    public var illegalTransitions: [String]
    public var plannedWorkerAssignments: [String: String]
    public var actualWorkerAssignments: [String: String]
    public var mandatoryLifecycleMachine: MandatoryExecutionLifecycleGateMachine
    public var boundedRecoveryRecords: [BoundedAutomaticRecoveryRecord]
    public var wazirRoutingDecision: String?
    public var wazirLeaseID: String?
    public var wazirLeaseState: String?
    public var wazirFencingToken: UInt64?
    public var deepseekSessionID: String?
    public var deepseekCheckpointID: String?
    public var budgetSnapshotSummary: String?
    public var candidateWorkerIDs: [String]
    public var excludedWorkerReasons: [String: String]
    public var repositoryEnvelope: RepositoryContextEnvelope?
    public var gateRecoveryCards: [GateRecoveryCardModel]
    public var automaticRecoveryReports: [AutomaticRecoveryReport]
    public var exhaustedDiagnosticReport: ExhaustedRecoveryDiagnosticReport?
    public var explicitIntent: TypedExecutionIntent?
    public var explicitUIAction: ExplicitUIExecutionAction?
    public var remediationTasks: [StructuredRemediationTask]
    public var stateTransitionHistory: [StateTransitionDiagnostic]
    public var counterLedgerSnapshot: ExecutionCounterLedgerSnapshot?
    public var selectedPattern: OrchestrationPatternKind
    public var deepseekContractHash: String?
    public var deepseekContractAckSummary: String?
    public var wazirRoleAssignments: [WazirRoleAssignment]
    public var budgetTerminalDisposition: BudgetGovernanceTerminalDisposition
    public var budgetLedgerSnapshot: AuthoritativeRunBudgetSnapshot?
    public var minimumAdditionalWorkEstimate: MinimumAdditionalWorkEstimate?
    public var lineage: ExecutionLineageMetadata?
    public var resetDiagnosticReport: ResetDiagnosticReport?

    public var projectKey: String { executionContext?.projectID ?? contract?.projectID ?? preflight?.profile?.projectID ?? "no-project" }
    public var latest: IterationRecord? { iterations.last }
    public var effectiveIntent: TypedExecutionIntent { explicitIntent ?? TypedExecutionIntent.from(kind) }

    public init(request: String, kind: ObjectiveKind, executionContext: ExecutionContext? = nil,
                explicitIntent: TypedExecutionIntent? = nil,
                explicitUIAction: ExplicitUIExecutionAction? = nil,
                remediationTasks: [StructuredRemediationTask] = [],
                selectedPattern: OrchestrationPatternKind = .fleetCanonical) {
        id = executionContext?.executionID ?? UUID().uuidString
        originalRequest = request
        self.kind = kind
        inspectedFiles = []
        candidateFileCount = 0
        iterations = []
        outcome = .preparing
        reason = "running preflight"
        criticVerdictSummary = "—"
        verifierVerdictSummary = "—"
        blockers = []
        recoveryLog = []
        recoveryAttempts = 0
        tokensUsed = 0
        startedAt = Date()
        updatedAt = Date()
        isActive = true
        ledger = ProjectContextLedger(projectID: executionContext?.projectID ?? "no-project")
        attribution = .none
        self.executionContext = executionContext
        self.unifiedState = .preflight
        self.outcomeDimensions = ExecutionOutcomeDimensions()
        self.quarantinedIterations = []
        self.contextRecoveryAttempts = 0
        self.nodeDiagnostics = []
        self.executionEvents = []
        self.illegalTransitions = []
        self.plannedWorkerAssignments = [:]
        self.actualWorkerAssignments = [:]
        self.mandatoryLifecycleMachine = MandatoryExecutionLifecycleGateMachine()
        self.boundedRecoveryRecords = []
        self.wazirRoutingDecision = nil
        self.wazirLeaseID = nil
        self.wazirLeaseState = nil
        self.wazirFencingToken = nil
        self.deepseekSessionID = nil
        self.deepseekCheckpointID = nil
        self.budgetSnapshotSummary = nil
        self.candidateWorkerIDs = []
        self.excludedWorkerReasons = [:]
        self.repositoryEnvelope = nil
        self.gateRecoveryCards = []
        self.automaticRecoveryReports = []
        self.exhaustedDiagnosticReport = nil
        self.explicitIntent = explicitIntent
        self.explicitUIAction = explicitUIAction
        self.remediationTasks = remediationTasks
        self.stateTransitionHistory = []
        self.counterLedgerSnapshot = nil
        self.selectedPattern = selectedPattern
        self.deepseekContractHash = nil
        self.deepseekContractAckSummary = nil
        self.wazirRoleAssignments = []
        self.lineage = ExecutionLineageMetadata(runID: executionContext?.executionID ?? id)
        self.resetDiagnosticReport = nil
        self.budgetTerminalDisposition = .running
        self.budgetLedgerSnapshot = nil
        self.minimumAdditionalWorkEstimate = nil
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        originalRequest = try c.decode(String.self, forKey: .originalRequest)
        kind = try c.decode(ObjectiveKind.self, forKey: .kind)
        contract = try c.decodeIfPresent(ObjectiveContract.self, forKey: .contract)
        preflight = try c.decodeIfPresent(PreflightResult.self, forKey: .preflight)
        inspectedFiles = try c.decodeIfPresent([String].self, forKey: .inspectedFiles) ?? []
        candidateFileCount = try c.decodeIfPresent(Int.self, forKey: .candidateFileCount) ?? 0
        iterations = try c.decodeIfPresent([IterationRecord].self, forKey: .iterations) ?? []
        outcome = try c.decode(IntegrityOutcome.self, forKey: .outcome)
        stopReason = try c.decodeIfPresent(LoopStopReason.self, forKey: .stopReason)
        reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
        finalDeliverable = try c.decodeIfPresent(String.self, forKey: .finalDeliverable)
        criticVerdictSummary = try c.decodeIfPresent(String.self, forKey: .criticVerdictSummary) ?? "—"
        verifierVerdictSummary = try c.decodeIfPresent(String.self, forKey: .verifierVerdictSummary) ?? "—"
        blockers = try c.decodeIfPresent([String].self, forKey: .blockers) ?? []
        recoveryLog = try c.decodeIfPresent([String].self, forKey: .recoveryLog) ?? []
        recoveryAttempts = try c.decodeIfPresent(Int.self, forKey: .recoveryAttempts) ?? 0
        tokensUsed = try c.decodeIfPresent(Int.self, forKey: .tokensUsed) ?? 0
        startedAt = try c.decode(Date.self, forKey: .startedAt)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        finishedAt = try c.decodeIfPresent(Date.self, forKey: .finishedAt)
        isActive = try c.decodeIfPresent(Bool.self, forKey: .isActive) ?? false
        ledger = try c.decode(ProjectContextLedger.self, forKey: .ledger)
        attribution = try c.decodeIfPresent(FailureAttribution.self, forKey: .attribution) ?? .none
        executionContext = try c.decodeIfPresent(ExecutionContext.self, forKey: .executionContext)
        unifiedState = try c.decodeIfPresent(UnifiedExecutionLifecycleState.self, forKey: .unifiedState)
            ?? UnifiedExecutionLifecycleState.from(outcome: outcome, accepted: false)
        outcomeDimensions = try c.decodeIfPresent(ExecutionOutcomeDimensions.self, forKey: .outcomeDimensions) ?? ExecutionOutcomeDimensions()
        quarantinedIterations = try c.decodeIfPresent([IterationRecord].self, forKey: .quarantinedIterations) ?? []
        contextRecoveryAttempts = try c.decodeIfPresent(Int.self, forKey: .contextRecoveryAttempts) ?? 0
        nodeDiagnostics = try c.decodeIfPresent([CanonicalNodeDiagnosticRecord].self, forKey: .nodeDiagnostics) ?? []
        executionEvents = try c.decodeIfPresent([CanonicalExecutionEventRecord].self, forKey: .executionEvents) ?? []
        illegalTransitions = try c.decodeIfPresent([String].self, forKey: .illegalTransitions) ?? []
        plannedWorkerAssignments = try c.decodeIfPresent([String: String].self, forKey: .plannedWorkerAssignments) ?? [:]
        actualWorkerAssignments = try c.decodeIfPresent([String: String].self, forKey: .actualWorkerAssignments) ?? [:]
        mandatoryLifecycleMachine = try c.decodeIfPresent(MandatoryExecutionLifecycleGateMachine.self, forKey: .mandatoryLifecycleMachine)
            ?? MandatoryExecutionLifecycleGateMachine()
        boundedRecoveryRecords = try c.decodeIfPresent([BoundedAutomaticRecoveryRecord].self, forKey: .boundedRecoveryRecords) ?? []
        wazirRoutingDecision = try c.decodeIfPresent(String.self, forKey: .wazirRoutingDecision)
        wazirLeaseID = try c.decodeIfPresent(String.self, forKey: .wazirLeaseID)
        wazirLeaseState = try c.decodeIfPresent(String.self, forKey: .wazirLeaseState)
        wazirFencingToken = try c.decodeIfPresent(UInt64.self, forKey: .wazirFencingToken)
        deepseekSessionID = try c.decodeIfPresent(String.self, forKey: .deepseekSessionID)
        deepseekCheckpointID = try c.decodeIfPresent(String.self, forKey: .deepseekCheckpointID)
        budgetSnapshotSummary = try c.decodeIfPresent(String.self, forKey: .budgetSnapshotSummary)
        candidateWorkerIDs = try c.decodeIfPresent([String].self, forKey: .candidateWorkerIDs) ?? []
        excludedWorkerReasons = try c.decodeIfPresent([String: String].self, forKey: .excludedWorkerReasons) ?? [:]
        repositoryEnvelope = try c.decodeIfPresent(RepositoryContextEnvelope.self, forKey: .repositoryEnvelope)
        gateRecoveryCards = try c.decodeIfPresent([GateRecoveryCardModel].self, forKey: .gateRecoveryCards) ?? []
        automaticRecoveryReports = try c.decodeIfPresent([AutomaticRecoveryReport].self, forKey: .automaticRecoveryReports) ?? []
        exhaustedDiagnosticReport = try c.decodeIfPresent(ExhaustedRecoveryDiagnosticReport.self, forKey: .exhaustedDiagnosticReport)
        explicitIntent = try c.decodeIfPresent(TypedExecutionIntent.self, forKey: .explicitIntent)
        explicitUIAction = try c.decodeIfPresent(ExplicitUIExecutionAction.self, forKey: .explicitUIAction)
        remediationTasks = try c.decodeIfPresent([StructuredRemediationTask].self, forKey: .remediationTasks) ?? []
        stateTransitionHistory = try c.decodeIfPresent([StateTransitionDiagnostic].self, forKey: .stateTransitionHistory) ?? []
        counterLedgerSnapshot = try c.decodeIfPresent(ExecutionCounterLedgerSnapshot.self, forKey: .counterLedgerSnapshot)
        selectedPattern = try c.decodeIfPresent(OrchestrationPatternKind.self, forKey: .selectedPattern) ?? .fleetCanonical
        deepseekContractHash = try c.decodeIfPresent(String.self, forKey: .deepseekContractHash)
        deepseekContractAckSummary = try c.decodeIfPresent(String.self, forKey: .deepseekContractAckSummary)
        wazirRoleAssignments = try c.decodeIfPresent([WazirRoleAssignment].self, forKey: .wazirRoleAssignments) ?? []
        lineage = try c.decodeIfPresent(ExecutionLineageMetadata.self, forKey: .lineage)
        resetDiagnosticReport = try c.decodeIfPresent(ResetDiagnosticReport.self, forKey: .resetDiagnosticReport)
        budgetTerminalDisposition = try c.decodeIfPresent(BudgetGovernanceTerminalDisposition.self, forKey: .budgetTerminalDisposition) ?? .running
        budgetLedgerSnapshot = try c.decodeIfPresent(AuthoritativeRunBudgetSnapshot.self, forKey: .budgetLedgerSnapshot)
        minimumAdditionalWorkEstimate = try c.decodeIfPresent(MinimumAdditionalWorkEstimate.self, forKey: .minimumAdditionalWorkEstimate)
    }
}

// MARK: - Persistence

/// Project-scoped JSON persistence for objective runs and verified routing history.
public actor ObjectiveLoopStore {
    nonisolated public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public static var defaultStore: ObjectiveLoopStore {
        ObjectiveLoopStore(directory: FleetStorage.defaultDirectory.appendingPathComponent("objective-runs", isDirectory: true))
    }

    private func projectDir(_ key: String) -> URL {
        let safe = key.replacingOccurrences(of: "/", with: "_")
        return directory.appendingPathComponent(safe, isDirectory: true)
    }

    private func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }

    private func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    public func save(_ record: ObjectiveRunRecord) {
        let dir = projectDir(record.projectKey).appendingPathComponent("runs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? encoder().encode(record) else { return }
        try? data.write(to: dir.appendingPathComponent("\(record.id).json"), options: .atomic)
    }

    public func runs(projectKey: String) -> [ObjectiveRunRecord] {
        let dir = projectDir(projectKey).appendingPathComponent("runs", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? decoder().decode(ObjectiveRunRecord.self, from: Data(contentsOf: $0)) }
            .sorted { $0.startedAt > $1.startedAt }
    }

    public func allRuns() -> [ObjectiveRunRecord] {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return dirs.flatMap { runs(projectKey: $0.lastPathComponent) }.sorted { $0.startedAt > $1.startedAt }
    }

    /// Call on launch: a run still marked active was interrupted by a restart. It is never resumed
    /// silently; resuming starts a new run that must pass preflight again.
    @discardableResult
    public func markInterruptedRuns() -> [ObjectiveRunRecord] {
        var out: [ObjectiveRunRecord] = []
        for var r in allRuns() where r.isActive {
            r.isActive = false
            r.outcome = .interrupted
            r.unifiedState = UnifiedExecutionLifecycleState.from(outcome: .interrupted, accepted: false)
            r.reason = "Fleet restarted during this run; resuming requires a new preflight"
            r.updatedAt = Date()
            r.finishedAt = Date()
            save(r)
            out.append(r)
        }
        return out
    }

    public func routingHistory(projectKey: String) -> VerifiedRoutingHistory {
        let url = projectDir(projectKey).appendingPathComponent("routing.json")
        return (try? decoder().decode(VerifiedRoutingHistory.self, from: Data(contentsOf: url))) ?? VerifiedRoutingHistory(projectID: projectKey)
    }

    public func saveRoutingHistory(_ h: VerifiedRoutingHistory) {
        let dir = projectDir(h.projectID)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? encoder().encode(h) else { return }
        try? data.write(to: dir.appendingPathComponent("routing.json"), options: .atomic)
    }
}

// MARK: - Prompts

public enum ObjectivePrompts {
    public static func reviewWorker(_ contract: ObjectiveContract, profile: RepositoryProfile, files: [InspectedFile]) -> [ChatMessage] {
        let blocks = files.map { f in
            "=== FILE \(f.path) (\(f.lineCount) lines, showing \(f.excerptLineCount)) ===\n\(f.excerpt)"
        }.joined(separator: "\n\n")
        let manifest = files.map { "- \($0.path) (valid lines: 1..\(min($0.excerptLineCount, $0.lineCount)))" }.joined(separator: "\n")
        return [
            .system("""
            You are a code reviewer in Fleet. Fleet has read the source below from \(profile.name) at commit \(profile.commit). \
            Review ONLY this code. Languages in this repository: \(profile.languageSummary). \
            Every finding bullet must include an inline `path:line` citation (for example `- apps/api/src/index.ts:72: ...`) using the exact line numbers shown. NEVER cite a line number greater than the file's total lines, and never write literal `path:lines` placeholders. \
            If the objective asks for stability, security, or code-improvement recommendations, report concrete defects, stability risks, or actionable improvement recommendations grounded in the inspected lines with `path:line` citations. Only reply "No defects found" and list the files you checked if these files have neither defects nor relevant improvement opportunities. \
            Do not discuss technologies that are not in this code. Do not claim to have run commands or tests. \
            Never reply with a plan or a JSON task list.
            """),
            .user("""
            \(contract.promptHeader)

            Valid file paths and line ranges (NEVER cite a line number outside 1..maxLine):
            \(manifest)

            Source read by Fleet:

            \(blocks)
            """),
        ]
    }

    public static func workerCoverageCorrection(files: [InspectedFile]) -> ChatMessage {
        let manifest = files.map { "- \($0.path) (valid lines: 1..\(min($0.excerptLineCount, $0.lineCount)))" }.joined(separator: "\n")
        return .user("""
        Your reply did not name any of the files you were given, so Fleet cannot verify it. Review each file below. \
        For each file, either report concrete defects as `path:line` bullets, or write the file path followed by what you \
        checked in it and that you found no defects (for example `- src/a.ts: checked input validation and error handling; no defects`). \
        Use only these files:
        \(manifest)
        """)
    }

    public static func workerReferenceCorrection(invalidRefs: [String], files: [InspectedFile]) -> ChatMessage {
        let manifest = files.map { "- \($0.path) (valid lines: 1..\(min($0.excerptLineCount, $0.lineCount)))" }.joined(separator: "\n")
        return .user("""
        Your response cited invalid or out-of-range references that do not exist in the inspected source: \(invalidRefs.prefix(8).joined(separator: ", ")).
        Rewrite your findings using ONLY these exact inspected file paths and valid line ranges (1..maxLine), or state "No defects found" listing the checked files:
        \(manifest)
        """)
    }

    public static func worker(_ contract: ObjectiveContract, subtask: AgentPrompts.Subtask, repository: RepositoryContextSnapshot?,
                              priorOutput: String?) -> [ChatMessage] {
        var messages = AgentPrompts.worker(goal: contract.originalRequest, subtask: subtask, repository: repository)
        messages[1] = .user(contract.promptHeader + "\n\nYour subtask (\(subtask.title)): \(subtask.task)"
                            + (priorOutput.map { "\n\nPrior step output (unverified):\n\($0)" } ?? ""))
        return messages
    }

    public static func synthesizer(_ contract: ObjectiveContract, findings: [(String, String)], iteration: Int,
                                   remediation: [String], rejectedClaims: [String], previousDraft: String?,
                                   evidence: SourceEvidence? = nil) -> [ChatMessage] {
        let body = findings.map { "## \($0.0)\n\($0.1)" }.joined(separator: "\n\n")
        var user = "\(contract.promptHeader)\n\nFindings from the team:\n\n\(body)"
        if let evidence, !evidence.files.isEmpty {
            let manifest = evidence.files.map { "- \($0.path) (valid lines: 1..\(min($0.excerptLineCount, $0.lineCount)))" }.joined(separator: "\n")
            user += "\n\nAuthoritative inspected files and valid line ranges (NEVER cite a path or line outside this list):\n\(manifest)"
        }
        if iteration > 1 {
            if !remediation.isEmpty { user += "\n\nRemaining work identified for this iteration:\n- " + remediation.joined(separator: "\n- ") }
            if let previousDraft { user += "\n\nPrevious draft (UNVERIFIED, keep only what the findings support):\n\(previousDraft.prefix(4000))" }
        }
        if !rejectedClaims.isEmpty {
            user += "\n\nRejected claims (verified false, do not repeat them):\n- " + rejectedClaims.prefix(20).joined(separator: "\n- ")
        }
        let reviewRule = contract.kind == .codeReview
            ? " Keep every inline `path:line` citation on each finding bullet exactly as the findings give it (never replace the file path with `path:lines` and never invent or extrapolate line numbers). Do not add findings the team did not report."
            : ""
        return [.system("You are the synthesizer. Merge the findings into one deliverable that directly fulfils the original objective. Remove repetition; keep specifics." + reviewRule + " " + AgentPrompts.executionRule),
                .user(user)]
    }

    public static func synthesizerReferenceCorrection(fabricated: [String], recurred: [String], evidence: SourceEvidence?) -> ChatMessage {
        let bad = (fabricated + recurred).prefix(10).joined(separator: ", ")
        let manifest = evidence?.files.map { "- \($0.path) (valid lines: 1..\(min($0.excerptLineCount, $0.lineCount)))" }.joined(separator: "\n") ?? ""
        return .user("""
        Your synthesis was rejected because it included invalid, out-of-range, or previously rejected citations: \(bad).
        Remove every finding citing those invalid references. Output ONLY findings grounded in these inspected files and valid line ranges:
        \(manifest)
        """)
    }

    public static func critic(_ contract: ObjectiveContract, draft: String, verification: DeliverableVerification) -> [ChatMessage] {
        let criteria = contract.acceptanceCriteria.map { "- \($0.check.rawValue): \($0.text)" }.joined(separator: "\n")
        let gates = verification.violations.isEmpty ? "none" : verification.violations.map { "- \($0.gate.rawValue): \($0.detail)" }.joined(separator: "\n")
        let satisfied = verification.criteriaSatisfied.map(\.rawValue).joined(separator: ", ")
        return [
            .system("""
            You are the critic. Judge the draft ONLY against the original objective and the evidence Fleet verified. \
            Coherent or well-formatted text is not completion; an acknowledged limitation is a failure, not success. \
            Reply with one JSON object and nothing else:
            {"objective_status":"met|partially_met|unmet","execution_status":"executed|partial|not_executed|failed",\
            "evidence_status":"sufficient|insufficient|absent","project_context_valid":true,\
            "acceptance_criteria_satisfied":["<criterion id>"],"acceptance_criteria_outstanding":["<criterion id>"],\
            "verified_findings":["path:line summary"],"unsupported_claims":["..."],"blocking_conditions":["..."],\
            "remediation":["specific remaining work"],\
            "next_action":"COMPLETE|CONTINUE|RETRY_EXECUTION|REROUTE_WORKER|RECOVER_CONTEXT|REQUEST_USER_INPUT|BLOCK|FAIL",\
            "evidence_references":["path:line"]}
            Use COMPLETE only if the objective is met, execution happened, evidence is sufficient and nothing is outstanding.
            """),
            .user("""
            \(contract.promptHeader)

            Acceptance criteria:
            \(criteria)

            Fleet verification: verdict \(verification.verdict.rawValue); files inspected \(verification.filesInspected); \
            verified findings \(verification.verifiedFindings.count); criteria proven by Fleet: \(satisfied.isEmpty ? "none" : satisfied)
            Failed mandatory gates:
            \(gates)

            Draft:
            \(draft.prefix(max(32_000, min(contract.budget.maxContextWindowTokens * 3, 120_000))))
            """),
        ]
    }

    public static func criticCorrection(_ reason: String) -> ChatMessage {
        .user("Your verdict was rejected: \(reason). Reply again with only the JSON object in the required schema.")
    }
}

// MARK: - Runner

/// Latest result of one worker subtask, kept so bounded recovery can re-run only what failed.
private struct SubtaskResult: Sendable {
    let task: AgentPrompts.Subtask
    let batch: [InspectedFile]
    let stageID: String
    var output: String?
    /// Fleet had to scrub invalid references out of the worker's reply, even after one correction.
    let scrubbed: Bool
}

public enum ObjectiveLoopRunner {
    public static func run(_ config: ObjectiveRunConfiguration, executor: @escaping ObjectiveStageExecutor,
                           hooks: ObjectiveRunHooks = ObjectiveRunHooks(), store: ObjectiveLoopStore? = nil) async -> ObjectiveRunRecord {
        let mentioned = RepositoryPreflight.mentionedProjects(in: config.request, registeredProjects: config.registeredProjects)
        let resolvedIntent = config.explicitIntent ?? TypedExecutionIntent.from(ObjectiveKindClassifier.classify(config.request, mentionsRegisteredProject: !mentioned.isEmpty))
        let kind = resolvedIntent.objectiveKind
        var record = ObjectiveRunRecord(
            request: config.request,
            kind: kind,
            executionContext: config.executionContext,
            explicitIntent: config.explicitIntent,
            explicitUIAction: config.explicitUIAction,
            remediationTasks: config.remediationTasks,
            selectedPattern: config.selectedPattern
        )
        let stateMachine = AuthoritativeObjectiveStateMachine(initialState: .CREATED, initialCheckpointVersion: 0, initialLeaseFence: 1)
        let budgetLedger = config.budgetLedger ?? AuthoritativeBudgetLedger()
        var effectiveBudget = config.budget
        let counterLedger = CanonicalExecutionCounterLedger(maxIterations: effectiveBudget.hardMaxQualityIterations)
        var smStep = 0
        func advanceStateMachine(
            to target: ObjectiveLifecycleState,
            tag: String,
            hasRepoMutation: Bool = false,
            hasTestEvidence: Bool = false,
            hasArtifacts: Bool = false,
            allCriteriaSatisfied: Bool = false,
            acceptancePassed: Bool = false
        ) {
            smStep += 1
            let nextCP = stateMachine.currentCheckpointVersion + 1
            let fence = max(1, record.wazirFencingToken ?? stateMachine.currentLeaseFence)
            let outcome = stateMachine.transition(
                to: target,
                idempotencyKey: "\(record.id)-\(tag)-\(smStep)",
                checkpointVersion: nextCP,
                leaseFence: fence,
                hasRepositoryMutationCapability: hasRepoMutation,
                hasTestExecutionEvidence: hasTestEvidence,
                hasObjectiveArtifacts: hasArtifacts,
                allMandatoryCriteriaSatisfied: allCriteriaSatisfied,
                acceptancePolicyPassed: acceptancePassed
            )
            record.stateTransitionHistory = stateMachine.diagnostics
            if !outcome.accepted {
                record.illegalTransitions.append("\(outcome.previousState.rawValue)->\(target.rawValue): \(outcome.diagnostic.detail)")
            }
        }
        let started = Date()

        func publish() async {
            record.updatedAt = Date()
            record.unifiedState = UnifiedExecutionLifecycleState.from(outcome: record.outcome, accepted: false)
            await store?.save(record)
            await hooks.events(.updated(record))
        }
        func log(_ stage: String, _ text: String) async { await hooks.events(.log(stageID: stage, text)) }
        func finish(_ outcome: IntegrityOutcome, _ reason: String, stop: LoopStopReason? = nil) async -> ObjectiveRunRecord {
            record.outcome = outcome
            record.unifiedState = UnifiedExecutionLifecycleState.from(outcome: outcome, accepted: false)
            record.reason = reason
            record.stopReason = stop
            record.isActive = false
            record.finishedAt = Date()
            let last = record.latest
            record.outcomeDimensions = ExecutionOutcomeDimensions.derive(
                stagesTotal: max(1, record.iterations.count),
                stagesCompleted: outcome == .completed ? max(1, record.iterations.count) : 0,
                stagesFailed: (outcome == .failed || outcome == .blocked || outcome == .invalid) ? 1 : 0,
                outcome: outcome,
                verification: last?.verification,
                accepted: false
            )
            record.attribution = LearningEligibilityPolicy.attribute(
                outcome: outcome,
                violations: (record.preflight?.violations ?? []) + (last?.verification.violations ?? []),
                criticMisclassified: last?.criticMisclassified ?? false)
            if outcome != .completed, outcome != .cancelled, outcome != .pausedBudgetExhausted, outcome != .stoppedBudgetExhausted {
                record.ledger.quarantine(runID: record.id, reason: "\(outcome.rawValue): \(reason)")
            }
            let disposition: BudgetGovernanceTerminalDisposition = switch outcome {
            case .completed: .completedVerified
            case .pausedBudgetExhausted: .pausedBudgetExhausted
            case .stoppedBudgetExhausted: .stoppedBudgetExhausted
            default: .failedExecution
            }
            record.budgetTerminalDisposition = disposition
            try? await budgetLedger.setTerminalDisposition(runID: record.id, disposition: disposition)
            record.budgetLedgerSnapshot = await budgetLedger.runSnapshot(runID: record.id, projectID: record.projectKey)
            record.budgetSnapshotSummary = record.budgetLedgerSnapshot?.summaryLine
            let finalLifecycleStage: MandatoryExecutionLifecycleStage = switch outcome {
            case .completed: .completed
            case .cancelled: .cancelled
            case .blocked, .awaitingUser, .pausedBudgetExhausted, .stoppedBudgetExhausted: .blocked
            default: .failed
            }
            let primaryWorkerID = config.assignedWorkers.first?.workerID ?? "fleet-worker"
            let primaryModel = last?.model ?? config.assignedWorkers.first?.modelID ?? "unknown"
            let primaryProvider = config.assignedWorkers.first?.providerKind ?? "fleet"
            let rev = record.preflight?.profile?.commit ?? record.executionContext?.commitSHA ?? "unknown"
            let evIDs = (last?.verification.requiredInspectionEvidenceIDs ?? []) + (record.preflight?.toolEvidence.map(\.outputDigest) ?? [])
            if finalLifecycleStage == .completed {
                _ = try? record.mandatoryLifecycleMachine.transition(
                    to: .evidenceCollected, executionID: record.id, taskID: "collect", workerID: primaryWorkerID,
                    provider: primaryProvider, model: primaryModel, harnessIdentity: "SourceEvidenceCollector",
                    repositoryRevision: rev, evidenceIDs: evIDs.isEmpty ? ["run-\(record.id)"] : evIDs, reason: "Evidence collected"
                )
                _ = try? record.mandatoryLifecycleMachine.transition(
                    to: .verifying, executionID: record.id, taskID: "verify", workerID: primaryWorkerID,
                    provider: primaryProvider, model: primaryModel, harnessIdentity: "ObjectiveLoopRunner",
                    repositoryRevision: rev, evidenceIDs: evIDs.isEmpty ? ["run-\(record.id)"] : evIDs, reason: "Verifying deliverable"
                )
                _ = try? record.mandatoryLifecycleMachine.transition(
                    to: .verified, executionID: record.id, taskID: "verify", workerID: primaryWorkerID,
                    provider: primaryProvider, model: primaryModel, harnessIdentity: "DeliverableVerifier",
                    repositoryRevision: rev, evidenceIDs: evIDs.isEmpty ? ["run-\(record.id)"] : evIDs, reason: reason
                )
            }
            if record.mandatoryLifecycleMachine.currentStage != .escalated {
                _ = try? record.mandatoryLifecycleMachine.transition(
                    to: finalLifecycleStage, executionID: record.id, taskID: "run", workerID: primaryWorkerID,
                    provider: primaryProvider, model: primaryModel, harnessIdentity: "ObjectiveLoopRunner",
                    repositoryRevision: rev, evidenceIDs: evIDs.isEmpty ? ["run-\(record.id)"] : evIDs, reason: reason
                )
            }
            let terminalLedgerState: LedgerTerminalState = switch outcome {
            case .completed: .completed
            case .cancelled: .cancelled
            default: .failed
            }
            _ = await counterLedger.sweepExecutingRevisions(on: terminalLedgerState)
            record.counterLedgerSnapshot = await counterLedger.snapshot()
            let smTarget: ObjectiveLifecycleState = switch outcome {
            case .completed: .COMPLETED
            case .cancelled: .CANCELLED
            case .pausedBudgetExhausted: .PAUSED
            case .blocked, .awaitingUser, .stoppedBudgetExhausted: .BLOCKED
            default: .FAILED
            }
            if !stateMachine.currentState.isTerminal {
                if smTarget == .COMPLETED {
                    if stateMachine.currentState != .ACCEPTANCE_READY {
                        advanceStateMachine(
                            to: .ACCEPTANCE_READY,
                            tag: "acceptance-ready",
                            hasRepoMutation: resolvedIntent.requiresRepositoryMutation,
                            hasTestEvidence: !(last?.verification.violations.contains(where: { $0.gate == .noExecutionEvidence }) ?? false),
                            hasArtifacts: true,
                            allCriteriaSatisfied: true,
                            acceptancePassed: true
                        )
                    }
                    advanceStateMachine(
                        to: .COMPLETED,
                        tag: "finish",
                        hasRepoMutation: resolvedIntent.requiresRepositoryMutation,
                        hasTestEvidence: true,
                        hasArtifacts: true,
                        allCriteriaSatisfied: true,
                        acceptancePassed: true
                    )
                } else {
                    advanceStateMachine(to: smTarget, tag: "finish")
                }
            }
            if let store, let last {
                var history = await store.routingHistory(projectKey: record.projectKey)
                history.record(model: last.model, role: "synthesizer", outcome: outcome, attribution: record.attribution)
                if last.criticMisclassified, let criticModel = last.actions.first(where: { $0.hasPrefix("critic:") })?.dropFirst(7) {
                    history.record(model: String(criticModel), role: "critic", outcome: .failed, attribution: .criticMisclassification)
                }
                await store.saveRoutingHistory(history)
            }
            await publish()
            return record
        }
        func stopRequested() async -> Bool { await hooks.shouldStop?() ?? false }

        // 1. Preflight (with bounded recovery). No model is called until it passes.
        advanceStateMachine(to: .PREFLIGHT, tag: "preflight")
        let requireRepo = kind.requiresRepository || !mentioned.isEmpty || !(config.expectedRepositoryPath?.isEmpty ?? true)
        var preflight = await RepositoryPreflight.run(
            request: config.request,
            requestedPath: config.requestedPath,
            registeredProjects: config.registeredProjects,
            expectedProjectUUID: config.expectedProjectUUID,
            expectedProjectID: config.expectedProjectID,
            expectedProjectName: config.expectedProjectName,
            expectedRepositoryPath: config.expectedRepositoryPath,
            expectedBranch: config.expectedBranch,
            expectedCommit: config.expectedCommit,
            assignedWorkers: config.assignedWorkers,
            executionContext: config.executionContext,
            requireRepository: requireRepo
        )
        record.preflight = preflight
        if let from = preflight.recoveredFrom {
            record.recoveryLog.append("Resolved \(preflight.resolvedPath) from Fleet's registered projects (requested '\(from)')")
        }
        while !preflight.violations.isEmpty, preflight.violations.allSatisfy({ $0.gate.isRecoverableInfrastructure }),
              record.recoveryAttempts < config.budget.maxRecoveryAttempts, let recover = hooks.recoverRepository {
            record.recoveryAttempts += 1
            record.outcome = .recovering
            record.reason = "recovering repository access (attempt \(record.recoveryAttempts)/\(config.budget.maxRecoveryAttempts))"
            await publish()
            guard let newPath = await recover(preflight) else { break }
            record.recoveryLog.append("Recovery attempt \(record.recoveryAttempts): retrying preflight at \(newPath)")
            preflight = await RepositoryPreflight.run(
                request: config.request,
                requestedPath: newPath,
                registeredProjects: config.registeredProjects,
                expectedProjectUUID: config.expectedProjectUUID,
                expectedProjectID: config.expectedProjectID,
                expectedProjectName: config.expectedProjectName,
                expectedRepositoryPath: config.expectedRepositoryPath,
                expectedBranch: config.expectedBranch,
                expectedCommit: config.expectedCommit,
                assignedWorkers: config.assignedWorkers,
                executionContext: config.executionContext,
                requireRepository: requireRepo
            )
            record.preflight = preflight
        }
        if !preflight.violations.isEmpty {
            record.blockers = preflight.violations.map { "\($0.gate.rawValue): \($0.detail)" }
            let outcome = preflight.violations.map(\.gate.classification).contains(.invalid) ? IntegrityOutcome.invalid : .blocked
            return await finish(outcome, "preflight failed: \(record.blockers.joined(separator: "; "))", stop: .prerequisiteMissing)
        }
        var profile = preflight.profile
        var activeContext = preflight.executionContext
        record.executionContext = activeContext
        if let activeContext {
            record.repositoryEnvelope = RepositoryContextEnvelope(from: activeContext)
        }
        var scope = profile.map { RepositoryPreflight.reviewScope(for: config.request, in: $0) } ?? []
        var contract = ObjectiveContract(originalRequest: config.request, kind: kind, profile: profile, reviewScope: scope,
                                         budget: effectiveBudget, executionContext: activeContext)
        record.contract = contract
        let wazirEnvelope = WazirAdaptiveBudgetAllocator.allocate(WazirBudgetAllocationInputs(
            projectID: record.projectKey,
            runID: record.id,
            taskComplexityScore: 0.5,
            selectedPattern: config.selectedPattern,
            userRequestedLoops: effectiveBudget.userOrchestrationLoops,
            allocationMode: config.budgetAllocationMode,
            availableMemoryGB: 64,
            acceptanceCriteriaCount: max(1, contract.acceptanceCriteria.count),
            requiresRemoteExecution: !config.assignedWorkers.isEmpty,
            manualTokenLimit: (config.budgetAllocationMode == .manual || effectiveBudget.maxTokens != 80_000) ? effectiveBudget.maxTokens : nil,
            manualTimeLimitSeconds: (config.budgetAllocationMode == .manual || effectiveBudget.maxSeconds != 1_200) ? effectiveBudget.maxSeconds : nil,
            manualCostLimitUSD: config.budgetAllocationMode == .manual ? effectiveBudget.maxFinancialExpenditureUSD : nil,
            manualInternalIterationsPerLoop: effectiveBudget.qualityImprovementIterations
        ))
        try? await budgetLedger.registerRunEnvelope(wazirEnvelope)
        if config.budgetAllocationMode == .adaptive && effectiveBudget.maxTokens == 80_000 {
            effectiveBudget.maxTokens = max(effectiveBudget.maxTokens, Int(wazirEnvelope.limit(for: .inputOutputTokens)))
        }
        if config.budgetAllocationMode == .adaptive && effectiveBudget.maxSeconds == 1_200 {
            effectiveBudget.maxSeconds = max(effectiveBudget.maxSeconds, wazirEnvelope.limit(for: .wallClockExecutionTime))
        }
        record.budgetLedgerSnapshot = await budgetLedger.runSnapshot(runID: record.id, projectID: record.projectKey)
        record.budgetSnapshotSummary = record.budgetLedgerSnapshot?.summaryLine
        record.ledger = ProjectContextLedger(projectID: contract.projectID)
        try? record.ledger.record(config.request, provenance: .userInstruction, runID: record.id, iteration: 0, projectID: contract.projectID)
        if let profile {
            let facts = ["Repository \(profile.name) at \(profile.branch)@\(profile.commit), \(profile.trackedFileCount) tracked files",
                         "Languages: \(profile.languageSummary)", "Technologies: \(profile.technologies.joined(separator: ", "))"]
            for f in facts { try? record.ledger.record(f, provenance: .verifiedRepositoryFact, runID: record.id, iteration: 0, projectID: contract.projectID) }
        }
        if let store {
            // Claims rejected in earlier runs of this project stay rejected.
            let prior = await store.runs(projectKey: contract.projectID).flatMap(\.ledger.rejectedClaims)
            for claim in Set(prior) {
                try? record.ledger.record(claim, provenance: .rejectedFinding, runID: record.id, iteration: 0, projectID: contract.projectID)
            }
        }
        let otherProjects = config.registeredProjects.filter { $0 != profile?.path }
        var toolEvidence = preflight.toolEvidence
        var eligibleWorkers: [WorkerCapabilityDescriptor] = []
        for worker in config.assignedWorkers {
            record.candidateWorkerIDs.append(worker.workerID)
            let decision = AgenticExecutionAssignmentGate.validateAssignment(
                requiresRepository: requireRepo,
                worker: worker,
                deepSeekAdapterAvailable: worker.capabilityProfile.usesDeepSeekExternalExecutionAdapter
            )
            if decision.allowed {
                eligibleWorkers.append(worker)
            } else if let why = decision.rejectionReason {
                record.excludedWorkerReasons[worker.workerID] = why
            }
        }
        let primaryWorker = eligibleWorkers.first ?? config.assignedWorkers.first
        let wID = primaryWorker?.workerID ?? "fleet-worker"
        let wProv = primaryWorker?.providerKind ?? "fleet"
        let wModel = primaryWorker?.modelID ?? "unknown"
        let rev = profile?.commit ?? activeContext?.commitSHA ?? "unknown"

        // Initialize Wazir authority mediation & DeepSeek Harness session + baseline checkpoint
        let wazirBridge = WazirAuthorityBridge(storage: .inMemoryOrFallback())
        let deepseekHarness = DeepSeekHarnessRuntimeAdapter(storage: .inMemoryOrFallback(), wazirAuthority: wazirBridge)
        let dsSession = await deepseekHarness.createSession(DeepSeekCreateSessionRequest(
            projectID: contract.projectID,
            runID: record.id,
            maxTokens: config.budget.maxTokens
        ))
        _ = try? await deepseekHarness.startGoal(DeepSeekStartGoalRequest(
            sessionID: dsSession.sessionID,
            objective: config.request
        ))
        record.deepseekSessionID = dsSession.sessionID
        let mediationDecision = try? await wazirBridge.mediateModelRequest(WazirModelMediationRequest(
            sessionID: dsSession.sessionID,
            projectID: contract.projectID,
            runID: record.id,
            taskID: "objective-exec",
            requestedModel: wModel,
            preferredWorkerID: wID,
            estimatedTokens: min(config.budget.maxTokens, 16_384)
        ))
        if let lease = mediationDecision?.capacityLease {
            record.wazirLeaseID = lease.leaseID
            record.wazirLeaseState = "active (fence:\(lease.fencingToken))"
            record.wazirFencingToken = lease.fencingToken
            record.wazirRoutingDecision = "selected=\(wModel)@\(wID) via WazirAuthorityBridge"
        } else {
            record.wazirRoutingDecision = "selected=\(wModel)@\(wID)"
        }
        let baselineCP = try? await deepseekHarness.checkpointSession(sessionID: dsSession.sessionID, label: "preflight-baseline")
        record.deepseekCheckpointID = baselineCP?.checkpointID
        let roleAssignments: [WazirRoleAssignment] = [
            .planner, .execute, .synthesizer, .critic
        ].map { role in
            WazirRoleAssignment(
                role: role,
                modelID: wModel,
                providerID: wProv,
                hostID: wID,
                workerID: wID,
                decisionID: mediationDecision?.capacityLease?.leaseID ?? "wazir-\(record.id.prefix(8))",
                rationale: "Authorized by WazirAuthorityBridge",
                wasUserPinned: false,
                fallbackWorkerIDs: eligibleWorkers.dropFirst().map(\.workerID)
            )
        }
        record.wazirRoleAssignments = roleAssignments
        let v21Contract = DeepSeekContractMigrator.migrate(
            from: contract,
            workflowID: record.id,
            executionID: record.id,
            iterationNumber: 1,
            selectedPattern: config.selectedPattern,
            operatingMode: .execution,
            currentStage: .planner,
            roleAssignments: roleAssignments,
            decisionID: mediationDecision?.capacityLease?.leaseID ?? "wazir-\(record.id.prefix(8))"
        )
        record.deepseekContractHash = v21Contract.authority.contractHash
        if let ack = try? await deepseekHarness.acknowledgeContract(v21Contract) {
            record.deepseekContractAckSummary = "ACK v\(ack.contractVersion) · \(ack.selectedPattern.patternCode) · \(ack.contractHash.prefix(10))"
        }
        record.budgetSnapshotSummary = "tokens 0/\(config.budget.maxTokens) · time 0s/\(Int(config.budget.maxSeconds))s · maxRecovery \(config.budget.maxRecoveryAttempts)"

        let preflightEv: [String] = {
            var ids = toolEvidence.map(\.outputDigest) + preflight.handshakeEvidences.map(\.evidenceID)
            if let leaseID = record.wazirLeaseID { ids.append("lease:\(leaseID)") }
            if let cpID = record.deepseekCheckpointID { ids.append("cp:\(cpID)") }
            return ids.isEmpty ? ["preflight-\(record.id)"] : ids
        }()
        for stage in [
            MandatoryExecutionLifecycleStage.contextValidated,
            .workerAssigned,
            .leaseAcquired,
            .runtimePreflightPassed,
            .harnessInitialized,
            .executing,
        ] {
            _ = try? record.mandatoryLifecycleMachine.transition(
                to: stage,
                executionID: record.id,
                taskID: "preflight",
                workerID: wID,
                provider: wProv,
                model: wModel,
                harnessIdentity: "DeepSeekHarnessRuntimeAdapter",
                repositoryRevision: rev,
                evidenceIDs: preflightEv,
                reason: "Stage \(stage.rawValue) passed"
            )
        }
        record.outcome = .running
        record.reason = "preflight passed"
        advanceStateMachine(to: .PLANNING, tag: "planning")
        await publish()

        // 2. Evidence & plan
        var evidence: SourceEvidence?
        var subtasks: [AgentPrompts.Subtask] = []
        var reviewBatches: [[InspectedFile]] = []
        if kind == .codeReview, let profile {
            let priorInspected = RepositoryPreflight.previouslyInspectedFiles(in: config.request)
            var (ev, tool) = await SourceEvidenceCollector.collect(profile: profile, scope: scope, budget: config.budget, excluding: priorInspected)
            if let tool { toolEvidence.append(tool) }
            if ev.files.isEmpty && !priorInspected.isEmpty {
                let (retryEv, retryTool) = await SourceEvidenceCollector.collect(profile: profile, scope: scope, budget: config.budget, excluding: [])
                if let retryTool { toolEvidence.append(retryTool) }
                ev = retryEv
            }
            if ev.files.isEmpty && !scope.isEmpty {
                scope = []
                contract = ObjectiveContract(originalRequest: config.request, kind: kind, profile: profile, reviewScope: scope,
                                             budget: config.budget, executionContext: activeContext)
                record.contract = contract
                let (repoEv, repoTool) = await SourceEvidenceCollector.collect(profile: profile, scope: [], budget: config.budget, excluding: priorInspected)
                if let repoTool { toolEvidence.append(repoTool) }
                if repoEv.files.isEmpty && !priorInspected.isEmpty {
                    let (fullEv, fullTool) = await SourceEvidenceCollector.collect(profile: profile, scope: [], budget: config.budget, excluding: [])
                    if let fullTool { toolEvidence.append(fullTool) }
                    ev = fullEv
                } else {
                    ev = repoEv
                }
            }
            evidence = ev
            record.inspectedFiles = ev.files.map(\.path)
            record.candidateFileCount = ev.candidateFileCount
            for f in ev.files {
                try? record.ledger.record("inspected \(f.path) sha256:\(f.sha256)", provenance: .executionEvidence,
                                          runID: record.id, iteration: 0, projectID: contract.projectID)
            }
            guard !ev.files.isEmpty else {
                record.blockers = ["zero_files_inspected: no reviewable source files in scope"]
                return await finish(.failed, "no reviewable source files in \(scope.isEmpty ? "the repository" : scope.joined(separator: ", "))",
                                    stop: .prerequisiteMissing)
            }
            reviewBatches = partition(ev.files, into: config.maxSubtasks)
            subtasks = reviewBatches.map { batch in
                AgentPrompts.Subtask(title: "Review " + commonDirectory(batch.map(\.path)),
                                     task: "Review " + batch.map(\.path).joined(separator: ", "))
            }
            await hooks.events(.planned(subtasks, firstIndex: 0, deterministic: true))
            await log("planner", "deterministic review partition: \(ev.files.count) files read by Fleet in \(subtasks.count) batches")
        } else {
            let snapshot: RepositoryContextSnapshot? = profile == nil ? nil : await RepositoryContextSnapshot.capture(at: profile?.path ?? "")
            var messages = AgentPrompts.planner(goal: contract.promptHeader, maxSubtasks: config.maxSubtasks, repository: snapshot)
            var planText = ""
            switch await executor(.init(stageID: "planner", role: .planner, title: "Planner", messages: messages, tokenBudget: 4096, executionContext: activeContext)) {
            case .success(let out):
                planText = out.text
                record.tokensUsed += out.tokens
            case .workerUnavailable(let why):
                record.blockers = ["worker_unavailable: \(why)"]
                return await finish(.blocked, "planner worker unavailable: \(why)", stop: .prerequisiteMissing)
            case .failed(let why):
                await log("planner", "planner failed (\(why)); using deterministic decomposition")
            case .cancelled:
                return await finish(.cancelled, "cancelled during planning", stop: .cancelled)
            }
            subtasks = AgentPrompts.parseSubtasks(planText, limit: config.maxSubtasks)
            let unknown = snapshot.map { s in s.ungroundedPaths(in: subtasks.map { "\($0.title) \($0.task)" }.joined(separator: "\n")) } ?? []
            if subtasks.isEmpty || !unknown.isEmpty, !planText.isEmpty {
                let issue = subtasks.isEmpty ? "no subtasks could be parsed" : "it references paths that do not exist: \(unknown.prefix(5).joined(separator: ", "))"
                await log("planner", "plan rejected (\(issue)); asking for one correction")
                messages += [ChatMessage(role: "assistant", content: planText), AgentPrompts.plannerCorrection(problem: issue)]
                if case .success(let out) = await executor(.init(stageID: "planner", role: .planner, title: "Planner", messages: messages, tokenBudget: 4096, executionContext: activeContext)) {
                    record.tokensUsed += out.tokens
                    let reparsed = AgentPrompts.parseSubtasks(out.text, limit: config.maxSubtasks)
                    let stillUnknown = snapshot.map { s in s.ungroundedPaths(in: reparsed.map { "\($0.title) \($0.task)" }.joined(separator: "\n")) } ?? []
                    subtasks = stillUnknown.isEmpty ? reparsed : []
                } else {
                    subtasks = []
                }
            }
            if subtasks.isEmpty {
                subtasks = AgentPrompts.deterministicDecompose(goal: config.request, limit: config.maxSubtasks)
                await log("planner", "using deterministic decomposition")
            }
            await hooks.events(.planned(subtasks, firstIndex: 0, deterministic: false))
        }
        if let approve = hooks.approvePlan, !(await approve(subtasks)) {
            return await finish(.cancelled, "plan not approved", stop: .cancelled)
        }
        let hasRepoMutationCap = !eligibleWorkers.isEmpty && !eligibleWorkers.allSatisfy {
            $0.capabilityKind == .inferenceOnlyModel && !$0.capabilityProfile.usesDeepSeekExternalExecutionAdapter
        }
        if resolvedIntent.requiresRepositoryMutation {
            advanceStateMachine(to: .IMPLEMENTATION_PLANNING, tag: "impl-plan")
            advanceStateMachine(to: .IMPLEMENTING, tag: "implement", hasRepoMutation: hasRepoMutationCap)
        } else {
            advanceStateMachine(to: .REVIEWING, tag: "review")
        }
        await publish()

        // 3. Execute workers
        let snapshotForWorkers: RepositoryContextSnapshot? = (kind == .codeReview || profile == nil) ? nil
            : await RepositoryContextSnapshot.capture(at: profile?.path ?? "")
        func runWorkers(_ tasks: [AgentPrompts.Subtask], batches: [[InspectedFile]], firstIndex: Int,
                        workerProfile: RepositoryProfile?, workerContext: ExecutionContext?, workerContract: ObjectiveContract,
                        workerEvidence: SourceEvidence?, priorOutputs: [Int: String] = [:])
            async -> (findings: [(String, String)], unavailable: [String], models: [String], results: [SubtaskResult]) {
            func messages(_ i: Int, prior: String?) -> [ChatMessage] {
                if kind == .codeReview, let workerProfile, i < batches.count {
                    return ObjectivePrompts.reviewWorker(workerContract, profile: workerProfile, files: batches[i])
                }
                return ObjectivePrompts.worker(workerContract, subtask: tasks[i], repository: snapshotForWorkers, priorOutput: prior)
            }
            func runOne(_ i: Int, prior: String?) async -> (Int, ObjectiveStageResult, Int, Bool) {
                let id = "w\(firstIndex + i)"
                await counterLedger.recordWorkerAttempt()
                let base = messages(i, prior: prior)
                var tokens = 0
                var scrubbedReferences = false
                var result = await executor(.init(stageID: id, role: .worker, title: tasks[i].title, messages: base, tokenBudget: 2048, executionContext: workerContext))
                if case .workerUnavailable = result {
                    // Bounded recovery: one re-dispatch; the executor may fail over to another worker.
                    result = await executor(.init(stageID: id, role: .worker, title: tasks[i].title, messages: base, tokenBudget: 2048, executionContext: workerContext))
                }
                if case .success(let out) = result, PlannerResponseContract.classify(out.text) == .taskDecomposition {
                    tokens += out.tokens
                    let retry = base + [ChatMessage(role: "assistant", content: out.text), AgentPrompts.executeNotPlanCorrection()]
                    result = await executor(.init(stageID: id, role: .worker, title: tasks[i].title, messages: retry, tokenBudget: 2048, executionContext: workerContext))
                    if case .success(let again) = result, PlannerResponseContract.classify(again.text) == .taskDecomposition {
                        result = .failed("returned a task breakdown twice instead of doing the work")
                    }
                }
                // A bare "No defects found" that names none of the batch's files is not a review Fleet can
                // verify: ask once for per-file coverage before the reference check validates the answer.
                if case .success(let out) = result, kind == .codeReview, i < batches.count,
                   !ReviewCoverage.namesAnyFile(out.text, files: batches[i]) {
                    tokens += out.tokens
                    let coveragePrompt = base + [
                        ChatMessage(role: "assistant", content: out.text),
                        ObjectivePrompts.workerCoverageCorrection(files: batches[i])
                    ]
                    if case .success(let covered) = await executor(.init(stageID: id, role: .worker, title: tasks[i].title, messages: coveragePrompt, tokenBudget: 2048, executionContext: workerContext)),
                       PlannerResponseContract.classify(covered.text) != .taskDecomposition {
                        result = .success(covered)
                    }
                }
                if case .success(var out) = result, kind == .codeReview, i < batches.count {
                    let badRefs = DeliverableVerifier.invalidReferences(
                        in: out.text,
                        profile: workerProfile,
                        evidence: workerEvidence,
                        otherProjects: otherProjects
                    )
                    if !badRefs.isEmpty {
                        tokens += out.tokens
                        let fixPrompt = base + [
                            ChatMessage(role: "assistant", content: out.text),
                            ObjectivePrompts.workerReferenceCorrection(invalidRefs: badRefs, files: batches[i])
                        ]
                        if case .success(let fixed) = await executor(.init(stageID: id, role: .worker, title: tasks[i].title, messages: fixPrompt, tokenBudget: 2048, executionContext: workerContext)) {
                            out = fixed
                        }
                        let remainingBad = DeliverableVerifier.invalidReferences(
                            in: out.text,
                            profile: workerProfile,
                            evidence: workerEvidence,
                            otherProjects: otherProjects
                        )
                        if !remainingBad.isEmpty {
                            scrubbedReferences = true
                            let scrubbed = DeliverableVerifier.stripLinesWithInvalidReferences(out.text, invalidRefs: remainingBad)
                            if !scrubbed.isEmpty {
                                out.text = scrubbed
                            }
                        }
                        result = .success(out)
                    }
                }
                return (i, result, tokens, scrubbedReferences)
            }
            var results: [(Int, ObjectiveStageResult, Int, Bool)] = []
            if config.sequentialWorkers {
                var prior: String?
                for i in tasks.indices {
                    let r = await runOne(i, prior: priorOutputs[i] ?? prior)
                    if case .success(let out) = r.1 { prior = out.text }
                    results.append(r)
                }
            } else {
                results = await withTaskGroup(of: (Int, ObjectiveStageResult, Int, Bool).self) { group in
                    for i in tasks.indices { group.addTask { await runOne(i, prior: nil) } }
                    var acc: [(Int, ObjectiveStageResult, Int, Bool)] = []
                    for await r in group { acc.append(r) }
                    return acc.sorted { $0.0 < $1.0 }
                }
            }
            var findings: [(String, String)] = [], unavailable: [String] = [], models: [String] = []
            var subtaskResults: [SubtaskResult] = []
            for (i, r, extra, scrubbed) in results {
                record.tokensUsed += extra
                var output: String?
                if case .success(let out) = r { output = out.text }
                subtaskResults.append(SubtaskResult(task: tasks[i], batch: i < batches.count ? batches[i] : [],
                                                    stageID: "w\(firstIndex + i)", output: output, scrubbed: scrubbed))
                switch r {
                case .success(let out):
                    record.tokensUsed += out.tokens
                    findings.append((tasks[i].title, out.text))
                    models.append(out.model)
                    try? record.ledger.record(out.text, provenance: .modelHypothesis, runID: record.id,
                                              iteration: record.iterations.count + 1, projectID: contract.projectID)
                case .workerUnavailable(let why): unavailable.append("\(tasks[i].title): \(why)")
                case .failed(let why): await log("w\(firstIndex + i)", "failed: \(why)")
                case .cancelled: break
                }
            }
            return (findings, unavailable, models, subtaskResults)
        }

        var (findings, unavailable, _, subtaskResults) = await runWorkers(subtasks, batches: reviewBatches, firstIndex: 0, workerProfile: profile, workerContext: activeContext, workerContract: contract, workerEvidence: evidence)
        await publish()
        if await stopRequested() { return await finish(.cancelled, "cancelled by user", stop: .cancelled) }
        if findings.isEmpty {
            if !unavailable.isEmpty {
                record.blockers = unavailable.map { "worker_unavailable: \($0)" }
                return await finish(.blocked, "no worker was available after bounded recovery", stop: .prerequisiteMissing)
            }
            record.blockers = ["no_execution_evidence: every worker failed"]
            return await finish(.failed, "every worker failed, so there was nothing to verify", stop: .prerequisiteMissing)
        }
        if !unavailable.isEmpty {
            record.recoveryLog.append("Workers unavailable after recovery: \(unavailable.joined(separator: "; "))")
        }

        // 4. Iterate: synthesize → verify (deterministic) → critic (typed) → adjudicate
        var remediation: [String] = []
        var previousDraft: String?
        var nextWorkerIndex = subtasks.count
        var foundSoFar = Set<String>()
        var recoveryFingerprints = Set<String>()
        var activeWorkerIndex = 0
        while true {
            let iteration = record.iterations.count + 1
            let iterStart = Date()
            let iterRevID = "iter-\(iteration)"
            let iterPromptHash = PromptHashing.sha256(
                ([config.request] + findings.map(\.1) + remediation).joined(separator: "|")
            )
            let authResult = await counterLedger.authorizeNextIteration(revisionID: iterRevID, promptHash: iterPromptHash)
            if case .deniedHardCap(let maxCap) = authResult {
                return await finish(.blocked, "Canonical execution counter ledger hard cap reached (\(maxCap)/\(maxCap))", stop: .iterationBudgetExhausted)
            }
            await counterLedger.recordExecutionAttempt(revisionID: iterRevID)
            var actions: [String] = []
            let rejected = record.ledger.rejectedClaims
            let synthMessages = ObjectivePrompts.synthesizer(contract, findings: findings, iteration: iteration,
                                                             remediation: remediation, rejectedClaims: rejected,
                                                             previousDraft: previousDraft, evidence: evidence)
            var draft = findings.map { "## \($0.0)\n\($0.1)" }.joined(separator: "\n\n")
            var worker = "fleet", model = "deterministic-merge"
            var iterTokens = 0
            switch await executor(.init(stageID: "synth", role: .synthesizer, title: "Synthesizer", messages: synthMessages, tokenBudget: 4096, executionContext: activeContext)) {
            case .success(let out):
                if PlannerResponseContract.classify(out.text) != .taskDecomposition { draft = out.text }
                worker = out.worker
                model = out.model
                iterTokens += out.tokens
                actions.append("synthesizer:\(out.model)")
            case .cancelled:
                return await finish(.cancelled, "cancelled by user", stop: .cancelled)
            case .workerUnavailable(let why), .failed(let why):
                actions.append("synthesizer failed (\(why)); merged worker findings deterministically")
            }

            var execModified: [String] = []
            if let collect = hooks.collectExecutionEvidence {
                let observed = await collect(contract)
                execModified = observed.modifiedFiles
                toolEvidence += observed.tools
                if !observed.tools.isEmpty { actions.append("observed \(observed.tools.count) tool run(s)") }
            }
            let allInferenceOnly = !config.assignedWorkers.isEmpty
                && config.assignedWorkers.allSatisfy { $0.capabilityKind == .inferenceOnlyModel && !$0.capabilityProfile.usesDeepSeekExternalExecutionAdapter }
            let inputs = VerificationInputs(contract: contract, profile: profile, evidence: evidence, toolEvidence: toolEvidence,
                                            rejectedClaims: rejected, otherProjectPaths: otherProjects, modifiedFiles: execModified,
                                            expectedProjectUUID: config.expectedProjectUUID ?? activeContext?.projectUUID,
                                            expectedProjectID: config.expectedProjectID ?? activeContext?.projectID,
                                            expectedProjectName: config.expectedProjectName ?? activeContext?.projectName,
                                            expectedRepositoryPath: config.expectedRepositoryPath ?? activeContext?.canonicalRepositoryPath,
                                            executionContextHash: activeContext?.executionContextHash,
                                            isInferenceOnlyWorker: allInferenceOnly)
            var verification = DeliverableVerifier.verify(draft, inputs)
            if (!verification.fabricatedReferences.isEmpty || !verification.recurredRejectedClaims.isEmpty) && !config.assignedWorkers.isEmpty {
                let correctionMessages = synthMessages + [
                    ChatMessage(role: "assistant", content: draft),
                    ObjectivePrompts.synthesizerReferenceCorrection(
                        fabricated: verification.fabricatedReferences,
                        recurred: verification.recurredRejectedClaims,
                        evidence: evidence
                    )
                ]
                if case .success(let fixedOut) = await executor(.init(stageID: "synth", role: .synthesizer, title: "Synthesizer", messages: correctionMessages, tokenBudget: 4096, executionContext: activeContext)) {
                    iterTokens += fixedOut.tokens
                    if PlannerResponseContract.classify(fixedOut.text) != .taskDecomposition {
                        draft = fixedOut.text
                    }
                    verification = DeliverableVerifier.verify(draft, inputs)
                }
                if !verification.fabricatedReferences.isEmpty || !verification.recurredRejectedClaims.isEmpty {
                    let scrubbed = DeliverableVerifier.stripLinesWithInvalidReferences(
                        draft,
                        invalidRefs: verification.fabricatedReferences,
                        rejectedClaims: verification.recurredRejectedClaims
                    )
                    if !scrubbed.isEmpty {
                        draft = scrubbed
                        verification = DeliverableVerifier.verify(draft, inputs)
                    }
                }
            }
            // The synthesizer may drop the evidence the reviewers gave (for example collapsing
            // "No defects found" plus the checked files into a bare "No defects found."). If its draft
            // fails the mandatory gates but the reviewers' own merged outputs pass the same gates,
            // deliver the merge. The gate is unchanged: the merge must pass it on its own.
            if contract.kind == .codeReview, !verification.mandatoryGatesPassed {
                let merged = findings.map { "## \($0.0)\n\($0.1)" }.joined(separator: "\n\n")
                if !merged.isEmpty, merged != draft {
                    let mergedVerification = DeliverableVerifier.verify(merged, inputs)
                    if mergedVerification.mandatoryGatesPassed {
                        draft = merged
                        verification = mergedVerification
                        actions.append("synthesizer dropped the reviewers' cited evidence; delivered the deterministic merge of worker findings")
                    }
                }
            }
            actions.append("verifier: \(verification.verdict.rawValue)")
            let hasExecEvidence = !toolEvidence.isEmpty || !record.inspectedFiles.isEmpty
            if stateMachine.currentState == .REVIEWING {
                advanceStateMachine(to: .RECOMMENDATIONS_READY, tag: "rec-ready-\(iteration)")
            } else if stateMachine.currentState == .IMPLEMENTING || stateMachine.currentState == .REMEDIATING {
                advanceStateMachine(to: .VERIFYING, tag: "verify-\(iteration)", hasTestEvidence: hasExecEvidence, hasArtifacts: !draft.isEmpty)
            }
            if stateMachine.currentState == .VERIFYING || stateMachine.currentState == .REVIEWING {
                advanceStateMachine(to: .CRITIC_REVIEW, tag: "critic-\(iteration)")
            }

            var criticResult = CriticParseResult.invalid(reason: "critic not run")
            var criticModel = ""
            var criticWorker = ""
            var criticOriginalWorker: String?
            var criticRecoveryUsed = false
            var criticAttempts = 0
            let criticStart = Date()
            var criticMessages = ObjectivePrompts.critic(contract, draft: draft, verification: verification)
            criticLoop: for attempt in 0..<3 {
                criticAttempts += 1
                let execResult = await executor(.init(stageID: attempt == 0 ? "critic" : "critic-failover-\(attempt)", role: .critic, title: "Critic", messages: criticMessages, tokenBudget: 2048, executionContext: activeContext))
                switch execResult {
                case .success(let out):
                    iterTokens += out.tokens
                    if criticOriginalWorker == nil { criticOriginalWorker = out.worker }
                    criticWorker = out.worker
                    criticModel = out.model
                    let trimmed = out.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty {
                        criticRecoveryUsed = true
                        criticResult = .invalid(reason: "critic returned empty response")
                        let scopeCtx = BudgetScopeContext(projectID: record.projectKey, runID: record.id, loopID: iterRevID, stageID: "critic")
                        try? await budgetLedger.recordInternalEvent(
                            dimension: .workerFailover,
                            scopeContext: scopeCtx,
                            count: 1,
                            tokens: out.tokens,
                            idempotencyKey: "\(record.id)-critic-empty-\(iteration)-\(attempt)"
                        )
                        if attempt < 2 {
                            // Fail over to alternative critic worker without altering the objective or shopping past a valid rejection
                            continue criticLoop
                        }
                        break criticLoop
                    }
                    criticResult = CriticVerdictParser.parse(out.text)
                    // Reject fabricated evidence references inside critic output
                    if let verdict = criticResult.verdict, !verdict.evidenceReferences.isEmpty {
                        let badCriticRefs = DeliverableVerifier.invalidReferences(
                            in: verdict.evidenceReferences.joined(separator: "\n"),
                            profile: profile,
                            evidence: evidence,
                            otherProjects: otherProjects
                        )
                        if !badCriticRefs.isEmpty {
                            criticResult = .invalid(reason: "critic fabricated source references: \(badCriticRefs.prefix(4).joined(separator: ", "))")
                            break criticLoop
                        }
                    }
                    // If critic returned a valid rejection (fail/block), NEVER substitute another critic
                    if let v = criticResult.verdict, v.nextAction == .fail || v.nextAction == .block {
                        break criticLoop
                    }
                    if let reason = criticResult.invalidReason {
                        if attempt == 0 {
                            criticMessages += [ChatMessage(role: "assistant", content: out.text), ObjectivePrompts.criticCorrection(reason)]
                            continue criticLoop
                        }
                        break criticLoop
                    }
                    break criticLoop
                case .workerUnavailable(let why), .failed(let why):
                    criticRecoveryUsed = true
                    criticResult = .invalid(reason: "critic unavailable: \(why)")
                    if attempt < 2 {
                        continue criticLoop
                    }
                    break criticLoop
                case .cancelled:
                    return await finish(.cancelled, "cancelled by user", stop: .cancelled)
                }
                if criticResult.verdict != nil { break criticLoop }
            }
            if !criticModel.isEmpty { actions.append("critic:\(criticModel)") }
            if criticRecoveryUsed, criticResult.verdict != nil,
               let orig = criticOriginalWorker, !criticWorker.isEmpty {
                let recReport = AutomaticRecoveryReport(
                    executionID: record.id,
                    projectID: contract.projectID,
                    gate: .critic,
                    initialFailure: .emptyResponse,
                    failingModule: "Model/CriticWorker",
                    originalWorkerID: orig,
                    replacementWorkerID: criticWorker,
                    selectionRationale: "Recovered critic gate via bounded failover after empty/unavailable response",
                    checkpointRestoredID: record.deepseekCheckpointID ?? "cp-baseline",
                    attemptsUsed: criticAttempts,
                    totalDurationSeconds: Date().timeIntervalSince(criticStart),
                    totalCostUSD: 0.0,
                    isActualCost: false
                )
                record.automaticRecoveryReports.append(recReport)
                record.recoveryLog.append("Critic gate recovered: \(orig) -> \(criticWorker) in \(criticAttempts) attempt(s)")
            }
            record.gateRecoveryCards.append(GateRecoveryCardModel(
                executionID: record.id,
                gate: .critic,
                currentStatus: criticResult.verdict != nil ? (criticRecoveryUsed ? .recovered : .passed) : .failureDetected,
                assignedWorkerID: criticWorker.isEmpty ? wID : criticWorker,
                originalWorkerID: criticOriginalWorker ?? wID,
                replacementWorkerID: criticRecoveryUsed ? criticWorker : nil,
                modelID: criticModel.isEmpty ? wModel : criticModel,
                providerID: wProv,
                targetRepositoryID: contract.projectID,
                branch: profile?.branch ?? activeContext?.branchName ?? "main",
                commitSHA: rev,
                attemptCount: criticAttempts,
                executionDurationSeconds: Date().timeIntervalSince(criticStart),
                costUSD: 0.0,
                isActualCost: false,
                failureReason: criticResult.invalidReason,
                failingModule: criticResult.invalidReason == nil ? nil : "Critic",
                recoveryDecision: criticRecoveryUsed ? "Adaptive failover to \(criticWorker)" : nil,
                alternativeWorkersConsidered: record.candidateWorkerIDs,
                replacementSelectionReason: criticRecoveryUsed ? "Qualified alternative critic selected after empty/unavailable response" : nil
            ))
            // A critic rewrite is only used if it also passes every deterministic check.
            if let revised = criticResult.verdict?.revisedAnswer?.trimmingCharacters(in: .whitespacesAndNewlines), !revised.isEmpty {
                let rv = DeliverableVerifier.verify(revised, inputs)
                if rv.violations.isEmpty && rv.criteriaSatisfied.count >= verification.criteriaSatisfied.count {
                    draft = revised
                    verification = rv
                }
            }
            record.tokensUsed += iterTokens
            let decision = CompletionAdjudicator.decide(contract: contract, verification: verification, critic: criticResult)
            if decision.outcome == .completed {
                if !verification.criteriaSatisfied.contains(.objectiveAddressed) {
                    verification.criteriaSatisfied.append(.objectiveAddressed)
                }
                verification.criteriaOutstanding.removeAll { $0 == .objectiveAddressed }
            }

            // Rejected claims are remembered so they cannot silently return.
            var rejectedNow: [String] = verification.fabricatedReferences + verification.foreignProjectReferences
            for family in verification.unsupportedTechnologies {
                rejectedNow += DeliverableVerifier.technologyFamilies.first { $0.family == family }?.keywords.prefix(4).map { $0 } ?? []
            }
            for claim in rejectedNow {
                try? record.ledger.record(claim, provenance: .rejectedFinding, runID: record.id, iteration: iteration, projectID: contract.projectID)
            }
            if verification.violations.contains(where: { [.crossProjectContamination, .fabricatedSourceReferences, .unsupportedTechnology].contains($0.gate) }) {
                record.ledger.quarantine(runID: record.id, reason: "context integrity failure in iteration \(iteration)")
                // Rebuild authoritative context from verified repository facts only.
                if let profile {
                    try? record.ledger.record("Rebuilt from preflight: \(profile.name)@\(profile.commit); technologies \(profile.technologies.joined(separator: ", "))",
                                              provenance: .verifiedRepositoryFact, runID: record.id, iteration: iteration, projectID: contract.projectID)
                }
            }

            let objectiveComplete = decision.outcome == .completed
            var metrics = IterationMetrics.from(verification, tokens: iterTokens, duration: Date().timeIntervalSince(iterStart),
                                                objectiveComplete: objectiveComplete, tests: toolEvidence, previousFindings: foundSoFar)
            let current = Set(verification.verifiedFindings.map(\.fingerprint))
            let newFindings = current.subtracting(foundSoFar).count
            foundSoFar.formUnion(current)
            if let prev = record.latest?.metrics, prev.testsPassed > metrics.testsPassed {
                metrics.regressions = prev.testsPassed - metrics.testsPassed
            }
            let progress = record.latest.map { ProgressComparator.hasMeasurableProgress(from: $0.metrics, to: metrics, newFindings: newFindings) } ?? true
            let iterRecord = IterationRecord(
                number: iteration, startedAt: iterStart, finishedAt: Date(),
                promptVersion: String(PromptHashing.sha256(synthMessages.map(\.content).joined()).prefix(10)),
                promptExcerpt: String(synthMessages.last?.content.prefix(600) ?? ""),
                worker: worker, model: model, actions: actions,
                evidence: ["\(verification.filesInspected) files inspected", "\(verification.verifiedReferences.count) references verified",
                           "\(verification.verifiedFindings.count) grounded findings"] + toolEvidence.suffix(3).map { "ran: \($0.command) (exit \($0.exitCode))" },
                metrics: metrics, verification: verification, criticVerdict: criticResult.verdict,
                criticInvalidReason: criticResult.invalidReason, rejectedClaims: rejectedNow, outcome: decision.outcome,
                reason: decision.reason, deliverableExcerpt: String(draft.prefix(3000)),
                deliverableFingerprint: String(PromptHashing.sha256(draft).prefix(12)), measurableProgress: progress,
                criticMisclassified: decision.criticMisclassified)
            record.iterations.append(iterRecord)
            await counterLedger.markRevision(iterRevID, state: decision.outcome == .completed ? .completed : .failed)
            let iterDuration = Date().timeIntervalSince(iterStart)
            await counterLedger.recordUsage(tokens: iterTokens, monetaryCostUSD: 0.0, wallClockSeconds: iterDuration)
            record.counterLedgerSnapshot = await counterLedger.snapshot()
            let iterScopeCtx = BudgetScopeContext(projectID: record.projectKey, runID: record.id, loopID: iterRevID)
            try? await budgetLedger.consume(
                dimension: .userOrchestrationLoops,
                scope: .run,
                scopeContext: iterScopeCtx,
                amount: 1.0,
                idempotencyKey: "\(record.id)-user-loop-\(iteration)",
                enforceLimit: false
            )
            try? await budgetLedger.recordInternalEvent(
                dimension: .internalReasoningIterations,
                scopeContext: iterScopeCtx,
                count: 1.0,
                tokens: iterTokens,
                wallClockSeconds: iterDuration,
                idempotencyKey: "\(record.id)-iter-usage-\(iteration)"
            )
            record.budgetLedgerSnapshot = await budgetLedger.runSnapshot(runID: record.id, projectID: record.projectKey)
            record.verifierVerdictSummary = verification.violations.isEmpty
                ? "PASSED · \(verification.criteriaSatisfied.count) criteria proven"
                : "\(verification.verdict.rawValue) · \(verification.violations.map(\.gate.rawValue).joined(separator: ", "))"
            record.criticVerdictSummary = criticResult.verdict.map { "\($0.nextAction.rawValue) · objective \($0.objectiveStatus)" }
                ?? "INVALID · \(criticResult.invalidReason ?? "")"
            record.blockers = verification.violations.map { "\($0.gate.rawValue): \($0.detail)" }
            if verification.violations.isEmpty { record.finalDeliverable = draft }
            record.reason = decision.reason
            await publish()

            // Update measured budget snapshot
            let elapsedNow = Date().timeIntervalSince(started)
            record.budgetSnapshotSummary = "tokens \(record.tokensUsed)/\(config.budget.maxTokens) · time \(Int(elapsedNow.rounded()))s/\(Int(config.budget.maxSeconds))s · recovery \(record.recoveryAttempts)/\(min(2, config.budget.maxRecoveryAttempts))"

            // Terminal decisions
            if decision.outcome == .completed {
                if let leaseID = record.wazirLeaseID {
                    _ = await wazirBridge.reconcileModelUsage(
                        reservationID: mediationDecision?.budgetReservation?.reservationID ?? "",
                        leaseID: leaseID,
                        actualTokens: record.tokensUsed,
                        actualCostUSD: 0.0
                    )
                    record.wazirLeaseState = "released (fence:\(record.wazirFencingToken ?? 0))"
                }
                var reason = decision.reason
                if kind == .codeReview {
                    // Never let a sampled review read as a full one.
                    let total = max(record.candidateFileCount, record.inspectedFiles.count)
                    reason += " · scope: \(record.inspectedFiles.count) of \(total) source files inspected"
                        + (record.inspectedFiles.count < total ? " (sampled review)" : "")
                    if let coverage = evidence?.coverageSummary() { reason += " · \(coverage.summaryLine)" }
                }
                return await finish(.completed, reason, stop: .objectiveComplete)
            }

            let recoverableEvidenceGates: Set<IntegrityGate> = [
                .fabricatedSourceReferences, .noExecutionEvidence, .zeroFilesInspected
            ]
            let isRecoverableFailure = [.failed, .invalid].contains(decision.outcome)
                && !config.assignedWorkers.isEmpty
                && !verification.violations.isEmpty
                && verification.violations.allSatisfy { recoverableEvidenceGates.contains($0.gate) }
                && iteration < config.budget.maxIterations
                && config.budget.maxRecoveryAttempts > 0

            if isRecoverableFailure {
                let currentWorker = eligibleWorkers.isEmpty
                    ? primaryWorker
                    : eligibleWorkers[activeWorkerIndex % eligibleWorkers.count]
                let nextWorkerIdx = eligibleWorkers.count > 1 ? (activeWorkerIndex + 1) % eligibleWorkers.count : activeWorkerIndex
                let nextWorker = eligibleWorkers.isEmpty ? primaryWorker : eligibleWorkers[nextWorkerIdx]
                let nextWorkerID = nextWorker?.workerID ?? "remediated-\(wID)"
                let nextModelID = nextWorker?.modelID ?? wModel
                let capLevel = nextWorker?.executionCapabilityLevel ?? (allInferenceOnly ? .inferenceOnly : .verifiedAgenticExecution)
                let evDigest = String(PromptHashing.sha256((record.inspectedFiles + verification.fabricatedReferences).joined(separator: "|")).prefix(16))
                let failClass: DiagnosticFailureClassificationCode = verification.fabricatedReferences.isEmpty
                    ? .evidenceCollectionFailure
                    : .modelUnsupportedReference
                let strategy = eligibleWorkers.count > 1
                    ? "quarantine_restore_checkpoint_reassign_\(nextWorkerID)"
                    : "quarantine_restore_checkpoint_remediate_citations"
                let nextFence = (record.wazirFencingToken ?? 0) + UInt64(record.recoveryAttempts + 1)

                let recoveryDecision = BoundedAutomaticRecoveryEngine.evaluate(
                    attemptCount: record.recoveryAttempts,
                    maxAttempts: min(2, config.budget.maxRecoveryAttempts),
                    previousFingerprints: recoveryFingerprints,
                    workerID: currentWorker?.workerID ?? wID,
                    modelID: currentWorker?.modelID ?? wModel,
                    capabilityLevel: capLevel,
                    promptHash: iterRecord.promptVersion,
                    evidenceDigest: evDigest,
                    quarantinedIteration: iteration,
                    failureClassification: failClass,
                    checkpointID: record.deepseekCheckpointID,
                    reassignedWorkerID: nextWorkerID,
                    strategyApplied: strategy,
                    fencingToken: nextFence
                )

                switch recoveryDecision {
                case .recover(let rec):
                    recoveryFingerprints.insert(rec.configurationFingerprint)
                    record.recoveryAttempts = rec.attemptNumber
                    record.boundedRecoveryRecords.append(rec)
                    record.quarantinedIterations.append(iterRecord)
                    record.ledger.quarantine(runID: record.id, reason: "Bounded recovery #\(rec.attemptNumber): quarantined iteration \(iteration)")
                    record.recoveryLog.append("Bounded recovery #\(rec.attemptNumber): \(rec.strategyApplied) (cp=\(rec.checkpointRestoredID ?? "none"), fence=\(rec.fencingToken))")
                    if let cpID = rec.checkpointRestoredID, let dsID = record.deepseekSessionID {
                        _ = try? await deepseekHarness.restoreSession(sessionID: dsID, checkpointID: cpID)
                    }
                    _ = try? record.mandatoryLifecycleMachine.transition(
                        to: .recovering, executionID: record.id, taskID: "recovery-\(rec.attemptNumber)",
                        workerID: nextWorkerID, provider: wProv, model: nextModelID,
                        harnessIdentity: "BoundedAutomaticRecoveryEngine", repositoryRevision: rev,
                        evidenceIDs: [rec.checkpointRestoredID ?? "cp-none", "fence-\(rec.fencingToken)"],
                        reason: rec.strategyApplied
                    )
                    _ = try? record.mandatoryLifecycleMachine.transition(
                        to: .executing, executionID: record.id, taskID: "recovery-\(rec.attemptNumber)",
                        workerID: nextWorkerID, provider: wProv, model: nextModelID,
                        harnessIdentity: "DeepSeekHarnessRuntimeAdapter", repositoryRevision: rev,
                        evidenceIDs: [rec.checkpointRestoredID ?? "cp-none", "fence-\(rec.fencingToken)"],
                        reason: "Resumed from checkpoint after bounded recovery #\(rec.attemptNumber)"
                    )
                    activeWorkerIndex = nextWorkerIdx
                    remediation = [
                        "Previous deliverable was quarantined (\(verification.violations.map(\.gate.rawValue).joined(separator: ", "))). Only cite inspected files: \(record.inspectedFiles.prefix(8).joined(separator: ", "))."
                    ]
                    previousDraft = nil
                    // Targeted recovery: successful outputs and the evidence they were grounded in are kept.
                    // Only evidence gates reach this branch; identity and contamination violations never do.
                    func invalidRefs(_ text: String) -> [String] {
                        DeliverableVerifier.invalidReferences(in: text, profile: profile, evidence: evidence, otherProjects: otherProjects)
                    }
                    let redo = subtaskResults.indices.filter { i in
                        let result = subtaskResults[i]
                        guard let text = result.output, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return true }
                        return result.scrubbed || !invalidRefs(text).isEmpty
                    }
                    let reused = subtaskResults.indices.filter { !redo.contains($0) }
                    func describe(_ indices: [Int]) -> String {
                        indices.isEmpty ? "none" : indices.map { "\(subtaskResults[$0].stageID) \(subtaskResults[$0].task.title)" }.joined(separator: ", ")
                    }
                    record.recoveryLog.append("Bounded recovery #\(rec.attemptNumber): reused \(reused.count) subtask(s): \(describe(reused)); re-running \(redo.count): \(describe(redo))")
                    unavailable = []
                    if !redo.isEmpty {
                        let tasks = redo.map { subtaskResults[$0].task }
                        // Sequential relays hand a re-run step the output of the reused step before it.
                        var priorOutputs: [Int: String] = [:]
                        for (k, i) in redo.enumerated() where i > 0 && !redo.contains(i - 1) {
                            priorOutputs[k] = subtaskResults[i - 1].output
                        }
                        await hooks.events(.planned(tasks, firstIndex: nextWorkerIndex, deterministic: kind == .codeReview))
                        let recoveredRun = await runWorkers(tasks, batches: redo.map { subtaskResults[$0].batch }, firstIndex: nextWorkerIndex, workerProfile: profile, workerContext: activeContext, workerContract: contract, workerEvidence: evidence, priorOutputs: priorOutputs)
                        nextWorkerIndex += tasks.count
                        unavailable = recoveredRun.unavailable
                        for (i, fresh) in zip(redo, recoveredRun.results) {
                            if let text = fresh.output, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                subtaskResults[i] = fresh
                            } else if let old = subtaskResults[i].output {
                                // The re-run produced nothing: keep only the grounded part of the earlier output.
                                let cleaned = DeliverableVerifier.stripLinesWithInvalidReferences(
                                    old,
                                    invalidRefs: invalidRefs(old) + verification.fabricatedReferences,
                                    rejectedClaims: verification.recurredRejectedClaims
                                )
                                subtaskResults[i].output = cleaned.isEmpty ? nil : cleaned
                            }
                        }
                    }
                    findings = subtaskResults.compactMap { result in
                        guard let text = result.output, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                        return (result.task.title, text)
                    }
                    record.outcome = .running
                    record.reason = "re-executing after bounded recovery #\(rec.attemptNumber)"
                    await publish()
                    continue
                case .rejectIdenticalConfig(let why), .escalateExhausted(let why):
                    record.recoveryLog.append(why)
                    _ = try? record.mandatoryLifecycleMachine.transition(
                        to: .escalated, executionID: record.id, taskID: "recovery-escalated",
                        workerID: wID, provider: wProv, model: wModel,
                        harnessIdentity: "BoundedAutomaticRecoveryEngine", repositoryRevision: rev,
                        evidenceIDs: ["recovery-exhausted"], reason: why
                    )
                    return await finish(decision.outcome, "\(decision.reason) (\(why))", stop: .integrityGateFailed)
                }
            }

            if [.blocked, .failed, .invalid, .awaitingUser].contains(decision.outcome) {
                return await finish(decision.outcome, decision.reason,
                                    stop: decision.outcome == .awaitingUser ? .userAuthorizationRequired : .integrityGateFailed)
            }
            if decision.outcome == .recovering {
                let prevFingerprint = activeContext?.repositoryStateFingerprint ?? ""
                let maxContextRecoveries = max(1, config.budget.maxRecoveryAttempts)
                if record.contextRecoveryAttempts >= maxContextRecoveries {
                    let expectedDesc = config.expectedRepositoryPath ?? config.expectedProjectName ?? config.requestedPath
                    let actualDesc = profile?.path ?? preflight.resolvedPath
                    return await finish(
                        .blocked,
                        "Context recovery exhausted (\(record.contextRecoveryAttempts)/\(maxContextRecoveries)): expected '\(expectedDesc)', active '\(actualDesc)'. Verify the selected project folder and permissions in Project Switcher, then start a new run.",
                        stop: .prerequisiteMissing
                    )
                }
                record.contextRecoveryAttempts += 1
                record.outcome = .recovering
                record.unifiedState = .recovering
                record.reason = "RECOVER_CONTEXT (attempt \(record.contextRecoveryAttempts)/\(maxContextRecoveries)): quarantining invalid artifacts and re-running preflight"
                record.ledger.quarantine(runID: record.id, reason: "RECOVER_CONTEXT triggered at iteration \(iteration)")
                record.quarantinedIterations.append(iterRecord)
                record.recoveryLog.append("RECOVER_CONTEXT #\(record.contextRecoveryAttempts): quarantined iteration \(iteration) (\(profile?.path ?? "unknown"))")
                await publish()

                let recoveryPath: String?
                if let exp = config.expectedRepositoryPath, !exp.isEmpty {
                    recoveryPath = exp
                } else if let hookRecover = hooks.recoverRepository {
                    recoveryPath = await hookRecover(preflight)
                } else if let mentionedMatch = RepositoryPreflight.mentionedProjects(in: config.request, registeredProjects: config.registeredProjects).first {
                    recoveryPath = mentionedMatch
                } else {
                    recoveryPath = nil
                }

                guard let targetPath = recoveryPath, !targetPath.isEmpty else {
                    return await finish(
                        .blocked,
                        "Context recovery could not resolve a valid target repository path. Select the target project in Fleet and re-run.",
                        stop: .prerequisiteMissing
                    )
                }

                let newPreflight = await RepositoryPreflight.run(
                    request: config.request,
                    requestedPath: targetPath,
                    registeredProjects: config.registeredProjects,
                    expectedProjectUUID: config.expectedProjectUUID,
                    expectedProjectID: config.expectedProjectID,
                    expectedProjectName: config.expectedProjectName,
                    expectedRepositoryPath: targetPath,
                    expectedBranch: config.expectedBranch,
                    expectedCommit: config.expectedCommit,
                    assignedWorkers: config.assignedWorkers,
                    executionContext: nil,
                    requireRepository: requireRepo
                )
                record.preflight = newPreflight
                guard newPreflight.passed, let recoveredProfile = newPreflight.profile else {
                    let why = newPreflight.violations.map { "\($0.gate.rawValue): \($0.detail)" }.joined(separator: "; ")
                    return await finish(.blocked, "Context recovery preflight failed: \(why)", stop: .prerequisiteMissing)
                }
                let newFingerprint = newPreflight.executionContext?.repositoryStateFingerprint ?? ""
                if !prevFingerprint.isEmpty && newFingerprint == prevFingerprint {
                    return await finish(
                        .blocked,
                        "Context recovery halted: re-preflight produced identical repository state (\(recoveredProfile.path) @ \(recoveredProfile.commit)) with no remediation.",
                        stop: .blockerPersisted
                    )
                }

                profile = recoveredProfile
                activeContext = newPreflight.executionContext
                record.executionContext = activeContext
                scope = RepositoryPreflight.reviewScope(for: config.request, in: recoveredProfile)
                contract = ObjectiveContract(originalRequest: config.request, kind: kind, profile: recoveredProfile,
                                             reviewScope: scope, budget: config.budget, executionContext: activeContext)
                record.contract = contract
                record.ledger = ProjectContextLedger(projectID: contract.projectID)
                try? record.ledger.record(config.request, provenance: .userInstruction, runID: record.id, iteration: iteration, projectID: contract.projectID)
                findings = []
                previousDraft = nil
                remediation = []
                foundSoFar.removeAll()
                evidence = nil
                record.inspectedFiles = []
                record.recoveryLog.append("RECOVER_CONTEXT #\(record.contextRecoveryAttempts): re-bound to \(recoveredProfile.name) at \(recoveredProfile.path) (\(recoveredProfile.commit))")

                if kind == .codeReview {
                    let (ev, tool) = await SourceEvidenceCollector.collect(profile: recoveredProfile, scope: scope, budget: config.budget)
                    if let tool { toolEvidence.append(tool) }
                    evidence = ev
                    record.inspectedFiles = ev.files.map(\.path)
                    record.candidateFileCount = ev.candidateFileCount
                    reviewBatches = partition(ev.files, into: config.maxSubtasks)
                    subtasks = reviewBatches.map { batch in
                        AgentPrompts.Subtask(title: "Review " + commonDirectory(batch.map(\.path)),
                                             task: "Review " + batch.map(\.path).joined(separator: ", "))
                    }
                    await hooks.events(.planned(subtasks, firstIndex: nextWorkerIndex, deterministic: true))
                }
                let recoveredRun = await runWorkers(subtasks, batches: reviewBatches, firstIndex: nextWorkerIndex, workerProfile: recoveredProfile, workerContext: activeContext, workerContract: contract, workerEvidence: evidence)
                nextWorkerIndex += subtasks.count
                findings = recoveredRun.findings
                subtaskResults = recoveredRun.results
                unavailable = recoveredRun.unavailable
                if findings.isEmpty {
                    return await finish(.blocked, "Context recovery succeeded at \(recoveredProfile.path), but no worker produced output.", stop: .prerequisiteMissing)
                }
                record.outcome = .running
                await publish()
                continue
            }
            if let (stop, outcome, why) = LoopTerminationEngine.evaluate(history: record.iterations, budget: effectiveBudget,
                                                                        tokensUsed: record.tokensUsed,
                                                                        elapsedSeconds: Date().timeIntervalSince(started)) {
                let exhaustedDim: BudgetDimension? = switch stop {
                case .iterationBudgetExhausted:
                    config.budgetAllocationMode == .manual ? .userOrchestrationLoops : .qualityImprovementIterations
                case .tokenBudgetExhausted: .inputOutputTokens
                case .timeBudgetExhausted: .wallClockExecutionTime
                default: nil
                }
                if let dim = exhaustedDim {
                    let cpID = "cp-budget-\(record.id.prefix(8))-iter\(iteration)"
                    if let dsID = record.deepseekSessionID {
                        _ = try? await deepseekHarness.checkpointSession(sessionID: dsID, label: cpID)
                    }
                    record.deepseekCheckpointID = cpID
                    let outstanding = max(
                        verification.criteriaOutstanding.count,
                        criticResult.verdict?.acceptanceCriteriaOutstanding.count ?? 0
                    )
                    let remItems = criticResult.verdict?.remediation ?? []
                    let avgTokens = record.iterations.isEmpty ? 4096 : max(1024, record.tokensUsed / record.iterations.count)
                    let avgSecs = record.iterations.isEmpty ? 30.0 : max(5.0, Date().timeIntervalSince(started) / Double(record.iterations.count))
                    let grace = try? await WazirGracefulExhaustionCoordinator.evaluate(
                        runID: record.id,
                        projectID: record.projectKey,
                        exhaustedDimension: dim,
                        allMandatoryCriteriaSatisfied: verification.violations.isEmpty && outstanding == 0,
                        outstandingCriteriaCount: outstanding,
                        remediationItems: remItems,
                        recentProgressFlags: record.iterations.map(\.measurableProgress),
                        averageTokensPerIteration: avgTokens,
                        averageSecondsPerIteration: avgSecs,
                        averageCostPerIterationUSD: nil,
                        ledger: budgetLedger,
                        checkpointID: cpID
                    )
                    switch grace {
                    case .alreadyComplete:
                        return await finish(.completed, "objective verified complete at budget boundary", stop: .objectiveComplete)
                    case .extendedByWazir(_, let newLimit, let extReason):
                        if dim == .qualityImprovementIterations || dim == .internalReasoningIterations {
                            effectiveBudget.maxIterations = max(effectiveBudget.maxIterations, Int(newLimit.rounded()))
                        } else if dim == .inputOutputTokens {
                            effectiveBudget.maxTokens = max(effectiveBudget.maxTokens, Int(newLimit.rounded()))
                        } else if dim == .wallClockExecutionTime {
                            effectiveBudget.maxSeconds = max(effectiveBudget.maxSeconds, newLimit)
                        }
                        record.recoveryLog.append("Wazir budget extension on \(dim.displayName) -> \(dim.format(newLimit)): \(extReason)")
                        record.budgetLedgerSnapshot = await budgetLedger.runSnapshot(runID: record.id, projectID: record.projectKey)
                        record.budgetSnapshotSummary = record.budgetLedgerSnapshot?.summaryLine
                        remediation = criticResult.verdict?.remediation ?? ["Address: \(decision.reason)"]
                        previousDraft = draft
                        await publish()
                        continue
                    case .pausedAwaitingUser(let estimate, _, let pauseReason):
                        record.minimumAdditionalWorkEstimate = estimate
                        if stop == .tokenBudgetExhausted && config.budgetLedger == nil {
                            return await finish(outcome, why, stop: stop)
                        }
                        return await finish(.pausedBudgetExhausted, pauseReason, stop: .pausedBudgetExhausted)
                    case nil:
                        break
                    }
                }
                return await finish(outcome, why, stop: stop)
            }
            if await stopRequested() { return await finish(.cancelled, "loop ended by user", stop: .cancelled) }

            // Continue: carry forward remediation, never the previous answer as fact.
            record.outcome = .continuing
            await publish()
            remediation = criticResult.verdict?.remediation ?? ["Address: \(decision.reason)"]
            previousDraft = draft
            if kind == .codeReview, let profile, let current = evidence {
                let (more, tool) = await SourceEvidenceCollector.collect(profile: profile, scope: scope, budget: config.budget,
                                                                          excluding: current.inspectedPaths)
                if let tool { toolEvidence.append(tool) }
                if !more.files.isEmpty {
                    evidence?.files += more.files
                    record.inspectedFiles = evidence?.files.map(\.path) ?? []
                    let batches = partition(more.files, into: config.maxSubtasks)
                    let tasks = batches.map { AgentPrompts.Subtask(title: "Review " + commonDirectory($0.map(\.path)), task: "Review " + $0.map(\.path).joined(separator: ", ")) }
                    await hooks.events(.planned(tasks, firstIndex: nextWorkerIndex, deterministic: true))
                    let more = await runWorkers(tasks, batches: batches, firstIndex: nextWorkerIndex, workerProfile: profile, workerContext: activeContext, workerContract: contract, workerEvidence: evidence)
                    nextWorkerIndex += tasks.count
                    findings += more.findings
                    subtaskResults += more.results
                    unavailable = more.unavailable
                }
            }
        }
    }

    /// Resumes a `PAUSED_BUDGET_EXHAUSTED` run from its saved checkpoint after applying
    /// an authorized budget extension, preserving prior iterations, inspected files, and deliverables.
    public static func resume(
        pausedRecord: ObjectiveRunRecord,
        budgetLedger: AuthoritativeBudgetLedger,
        additionalUserLoops: Int = 1,
        additionalTokens: Int = 40_000,
        additionalSeconds: Double = 600,
        executor: @escaping ObjectiveStageExecutor,
        hooks: ObjectiveRunHooks = ObjectiveRunHooks(),
        store: ObjectiveLoopStore? = nil
    ) async -> ObjectiveRunRecord {
        if let cpID = pausedRecord.deepseekCheckpointID {
            _ = try? await budgetLedger.restoreCheckpointSnapshot(runID: pausedRecord.id, checkpointID: cpID)
        }
        let ctx = BudgetScopeContext(projectID: pausedRecord.projectKey, runID: pausedRecord.id)
        if additionalUserLoops > 0, let bid = ctx.budgetID(scope: .run, dimension: .userOrchestrationLoops) {
            _ = try? await budgetLedger.requestExtension(
                budgetID: bid,
                additionalAmount: Double(additionalUserLoops),
                authority: .userOperator,
                reason: "User authorized +\(additionalUserLoops) loop(s) on resume",
                raiseHardCeilingIfUser: true
            )
        }
        if additionalTokens > 0, let bid = ctx.budgetID(scope: .run, dimension: .inputOutputTokens) {
            _ = try? await budgetLedger.requestExtension(
                budgetID: bid,
                additionalAmount: Double(additionalTokens),
                authority: .userOperator,
                reason: "User authorized +\(additionalTokens) tokens on resume",
                raiseHardCeilingIfUser: true
            )
        }
        if additionalSeconds > 0, let bid = ctx.budgetID(scope: .run, dimension: .wallClockExecutionTime) {
            _ = try? await budgetLedger.requestExtension(
                budgetID: bid,
                additionalAmount: additionalSeconds,
                authority: .userOperator,
                reason: "User authorized +\(Int(additionalSeconds))s on resume",
                raiseHardCeilingIfUser: true
            )
        }
        var baseBudget = pausedRecord.contract?.budget ?? ExecutionBudget()
        baseBudget.maxIterations = max(1, pausedRecord.iterations.count + max(1, additionalUserLoops))
        baseBudget.userOrchestrationLoops = baseBudget.maxIterations
        baseBudget.maxTokens += max(0, additionalTokens)
        baseBudget.maxSeconds += max(0, additionalSeconds)

        let config = ObjectiveRunConfiguration(
            request: pausedRecord.originalRequest,
            requestedPath: pausedRecord.executionContext?.canonicalRepositoryPath ?? pausedRecord.preflight?.resolvedPath ?? "",
            executionContext: pausedRecord.executionContext,
            budget: baseBudget,
            explicitIntent: pausedRecord.explicitIntent,
            explicitUIAction: .RESUME_RUN,
            remediationTasks: pausedRecord.remediationTasks,
            selectedPattern: pausedRecord.selectedPattern,
            budgetLedger: budgetLedger,
            budgetAllocationMode: pausedRecord.budgetLedgerSnapshot?.allocationMode ?? .adaptive
        )
        var resumed = await run(config, executor: executor, hooks: hooks, store: store)
        if resumed.finalDeliverable == nil, let priorDeliverable = pausedRecord.finalDeliverable {
            resumed.finalDeliverable = priorDeliverable
        }
        resumed.recoveryLog = pausedRecord.recoveryLog + ["Resumed from checkpoint \(pausedRecord.deepseekCheckpointID ?? "none")"] + resumed.recoveryLog
        await store?.save(resumed)
        return resumed
    }

    static func partition(_ files: [InspectedFile], into n: Int) -> [[InspectedFile]] {
        let count = max(1, min(n, files.count))
        var out = Array(repeating: [InspectedFile](), count: count)
        for (i, f) in files.enumerated() { out[i % count].append(f) }
        return out.filter { !$0.isEmpty }
    }

    static func commonDirectory(_ paths: [String]) -> String {
        let dirs = paths.map { ($0 as NSString).deletingLastPathComponent }
        guard var prefix = dirs.first?.split(separator: "/").map(String.init) else { return "files" }
        for d in dirs.dropFirst() {
            let parts = d.split(separator: "/").map(String.init)
            prefix = Array(zip(prefix, parts).prefix { $0 == $1 }.map(\.0))
        }
        let shown = prefix.isEmpty ? "\(paths.count) files" : prefix.joined(separator: "/")
        return shown.count > 32 ? String(shown.suffix(32)) : shown
    }
}
