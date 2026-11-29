import CryptoKit
import Foundation

// MARK: - 1. Canonical Immutable ExecutionContext

/// Immutable, versioned execution contract shared across every orchestrator, planner, worker,
/// synthesizer, critic, verifier, and persistence layer.
public struct ExecutionContext: Codable, Sendable, Equatable, Identifiable {
    public var id: String { executionID }
    public let schemaVersion: Int
    public let executionID: String
    public let parentExecutionID: String?
    public let sessionID: String
    public let accountID: String
    public let projectUUID: String
    public let projectID: String
    public let projectName: String
    public let repositoryIdentity: String
    public let canonicalRepositoryPath: String
    public let sanitizedGitRemoteIdentity: String?
    public let branchName: String
    public let commitSHA: String
    public let workspaceID: String
    public let worktreeID: String
    public let workingTreeSnapshotIdentity: String
    public let originalObjective: String
    public let promptRevision: Int
    public let promptHash: String
    public let loopNumber: Int
    public let attemptNumber: Int
    public let orchestratorIdentity: String
    public let executionContextHash: String
    public let createdAt: Date
    public let createdAtUTC: String

    public init(
        schemaVersion: Int = 1,
        executionID: String = UUID().uuidString,
        parentExecutionID: String? = nil,
        sessionID: String = UUID().uuidString,
        accountID: String = "anon-local",
        projectUUID: String,
        projectID: String,
        projectName: String,
        repositoryIdentity: String,
        canonicalRepositoryPath: String,
        sanitizedGitRemoteIdentity: String? = nil,
        branchName: String,
        commitSHA: String,
        workspaceID: String,
        worktreeID: String,
        workingTreeSnapshotIdentity: String,
        originalObjective: String,
        promptRevision: Int = 1,
        promptHash: String? = nil,
        loopNumber: Int = 1,
        attemptNumber: Int = 1,
        orchestratorIdentity: String = "fleet-control-plane",
        createdAt: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.executionID = executionID
        self.parentExecutionID = parentExecutionID
        self.sessionID = sessionID
        self.accountID = accountID
        self.projectUUID = projectUUID
        self.projectID = projectID
        self.projectName = projectName
        self.repositoryIdentity = repositoryIdentity
        self.canonicalRepositoryPath = canonicalRepositoryPath
        let cleanRemote = Self.sanitizeGitRemote(sanitizedGitRemoteIdentity)
        self.sanitizedGitRemoteIdentity = cleanRemote
        self.branchName = branchName
        self.commitSHA = commitSHA
        self.workspaceID = workspaceID
        self.worktreeID = worktreeID
        self.workingTreeSnapshotIdentity = workingTreeSnapshotIdentity
        self.originalObjective = originalObjective
        self.promptRevision = max(1, promptRevision)
        let resolvedPromptHash = promptHash ?? PromptHashing.sha256(originalObjective)
        self.promptHash = resolvedPromptHash
        self.loopNumber = max(1, loopNumber)
        self.attemptNumber = max(1, attemptNumber)
        self.orchestratorIdentity = orchestratorIdentity
        self.createdAt = createdAt
        self.createdAtUTC = ExactTimestampFormatter.utcISO8601(createdAt)
        self.executionContextHash = Self.computeContextHash(
            schemaVersion: schemaVersion,
            executionID: executionID,
            parentExecutionID: parentExecutionID,
            projectUUID: projectUUID,
            projectID: projectID,
            repositoryIdentity: repositoryIdentity,
            canonicalRepositoryPath: canonicalRepositoryPath,
            sanitizedGitRemoteIdentity: cleanRemote,
            branchName: branchName,
            commitSHA: commitSHA,
            workspaceID: workspaceID,
            worktreeID: worktreeID,
            workingTreeSnapshotIdentity: workingTreeSnapshotIdentity,
            promptRevision: max(1, promptRevision),
            promptHash: resolvedPromptHash,
            loopNumber: max(1, loopNumber),
            attemptNumber: max(1, attemptNumber),
            orchestratorIdentity: orchestratorIdentity
        )
    }

    public init(
        identity: CanonicalProjectIdentity,
        executionID: String = UUID().uuidString,
        parentExecutionID: String? = nil,
        sessionID: String = UUID().uuidString,
        accountID: String = "anon-local",
        workspaceID: String? = nil,
        originalObjective: String,
        promptRevision: Int = 1,
        loopNumber: Int = 1,
        attemptNumber: Int = 1,
        orchestratorIdentity: String = "fleet-control-plane",
        createdAt: Date = Date()
    ) {
        let cleanRemote = Self.sanitizeGitRemote(identity.remoteIdentity)
        let resolvedWorkspaceID = workspaceID
            ?? "ws-" + String(PromptHashing.sha256(identity.canonicalRepositoryPath).prefix(12))
        self.init(
            schemaVersion: 1,
            executionID: executionID,
            parentExecutionID: parentExecutionID,
            sessionID: sessionID,
            accountID: accountID,
            projectUUID: identity.projectUUID,
            projectID: identity.projectID,
            projectName: identity.displayName,
            repositoryIdentity: cleanRemote ?? identity.canonicalRepositoryPath,
            canonicalRepositoryPath: identity.canonicalRepositoryPath,
            sanitizedGitRemoteIdentity: cleanRemote,
            branchName: identity.activeBranch,
            commitSHA: identity.currentCommitSHA,
            workspaceID: resolvedWorkspaceID,
            worktreeID: identity.worktreeIdentity,
            workingTreeSnapshotIdentity: identity.workingTreeFingerprint,
            originalObjective: originalObjective,
            promptRevision: promptRevision,
            promptHash: PromptHashing.sha256(originalObjective),
            loopNumber: loopNumber,
            attemptNumber: attemptNumber,
            orchestratorIdentity: orchestratorIdentity,
            createdAt: createdAt
        )
    }

    /// Strips credentials (`user:token@`) and query parameters (`?token=...`) from Git remote URLs.
    public static func sanitizeGitRemote(_ rawRemote: String?) -> String? {
        guard let raw = rawRemote?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if var comps = URLComponents(string: raw) {
            comps.user = nil
            comps.password = nil
            comps.query = nil
            comps.fragment = nil
            if let sanitized = comps.string, !sanitized.isEmpty {
                return sanitized
            }
        }
        // Fallback for SCP-like git@github.com:org/repo.git
        if let atIdx = raw.firstIndex(of: "@"), let schemeEnd = raw.range(of: "://") {
            let prefix = raw[..<schemeEnd.upperBound]
            let suffix = raw[raw.index(after: atIdx)...]
            return String(prefix) + String(suffix)
        }
        return raw
    }

    public static func computeContextHash(
        schemaVersion: Int,
        executionID: String,
        parentExecutionID: String?,
        projectUUID: String,
        projectID: String,
        repositoryIdentity: String,
        canonicalRepositoryPath: String,
        sanitizedGitRemoteIdentity: String?,
        branchName: String,
        commitSHA: String,
        workspaceID: String,
        worktreeID: String,
        workingTreeSnapshotIdentity: String,
        promptRevision: Int,
        promptHash: String,
        loopNumber: Int,
        attemptNumber: Int,
        orchestratorIdentity: String
    ) -> String {
        let fields = [
            "v\(schemaVersion)",
            executionID,
            parentExecutionID ?? "",
            projectUUID,
            projectID,
            repositoryIdentity,
            canonicalRepositoryPath,
            sanitizedGitRemoteIdentity ?? "",
            branchName,
            commitSHA,
            workspaceID,
            worktreeID,
            workingTreeSnapshotIdentity,
            "\(promptRevision)",
            promptHash,
            "\(loopNumber)",
            "\(attemptNumber)",
            orchestratorIdentity,
        ]
        return PromptHashing.sha256(fields.joined(separator: "\u{1F}"))
    }

    public func nextIteration(_ loop: Int, promptRevision: Int, promptText: String) -> ExecutionContext {
        ExecutionContext(
            schemaVersion: schemaVersion,
            executionID: executionID,
            parentExecutionID: parentExecutionID,
            sessionID: sessionID,
            accountID: accountID,
            projectUUID: projectUUID,
            projectID: projectID,
            projectName: projectName,
            repositoryIdentity: repositoryIdentity,
            canonicalRepositoryPath: canonicalRepositoryPath,
            sanitizedGitRemoteIdentity: sanitizedGitRemoteIdentity,
            branchName: branchName,
            commitSHA: commitSHA,
            workspaceID: workspaceID,
            worktreeID: worktreeID,
            workingTreeSnapshotIdentity: workingTreeSnapshotIdentity,
            originalObjective: originalObjective,
            promptRevision: promptRevision,
            promptHash: PromptHashing.sha256(promptText),
            loopNumber: loop,
            attemptNumber: attemptNumber,
            orchestratorIdentity: orchestratorIdentity,
            createdAt: createdAt
        )
    }

    public func deriveRecoveryAttempt(
        newExecutionID: String = UUID().uuidString,
        resolvedIdentity: CanonicalProjectIdentity,
        attemptNumber: Int
    ) -> ExecutionContext {
        ExecutionContext(
            identity: resolvedIdentity,
            executionID: newExecutionID,
            parentExecutionID: executionID,
            sessionID: sessionID,
            accountID: accountID,
            workspaceID: "ws-" + String(PromptHashing.sha256(resolvedIdentity.canonicalRepositoryPath).prefix(12)),
            originalObjective: originalObjective,
            promptRevision: promptRevision,
            loopNumber: 1,
            attemptNumber: attemptNumber,
            orchestratorIdentity: orchestratorIdentity
        )
    }

    /// Deterministic hash over project/repo/snapshot/prompt without executionID, used to detect repeated identical recovery states.
    public var repositoryStateFingerprint: String {
        PromptHashing.sha256([
            projectUUID,
            projectID,
            canonicalRepositoryPath,
            branchName,
            commitSHA,
            worktreeID,
            workingTreeSnapshotIdentity,
            promptHash,
        ].joined(separator: "|"))
    }
}

// MARK: - 2. Unified Execution State Machine

public enum UnifiedExecutionLifecycleState: String, Codable, Sendable, CaseIterable, Equatable {
    case created = "CREATED"
    case preflight = "PREFLIGHT"
    case queued = "QUEUED"
    case running = "RUNNING"
    case verifying = "VERIFYING"
    case recovering = "RECOVERING"
    case stalled = "STALLED"
    case paused = "PAUSED"
    case resetting = "RESETTING"
    case ready = "READY"
    case resetFailed = "RESET_FAILED"
    case blocked = "BLOCKED"
    case failed = "FAILED"
    case cancelled = "CANCELLED"
    case completed = "COMPLETED"
    case accepted = "ACCEPTED"

    public var isTerminal: Bool {
        switch self {
        case .blocked, .failed, .cancelled, .accepted:
            return true
        case .completed:
            // Completed can transition to ACCEPTED or remain terminal if not accepted
            return false
        case .created, .preflight, .queued, .running, .verifying, .recovering, .stalled, .paused, .resetting, .ready, .resetFailed:
            return false
        }
    }

    public var isFinalizedOutcome: Bool {
        switch self {
        case .blocked, .failed, .cancelled, .completed, .accepted:
            return true
        default:
            return false
        }
    }

    public var isActiveExecution: Bool {
        switch self {
        case .preflight, .queued, .running, .verifying, .recovering:
            return true
        default:
            return false
        }
    }

    public static func from(outcome: IntegrityOutcome, accepted: Bool) -> UnifiedExecutionLifecycleState {
        if accepted && outcome == .completed { return .accepted }
        switch outcome {
        case .preparing: return .preflight
        case .running, .continuing: return .running
        case .recovering: return .recovering
        case .completed: return .completed
        case .pausedBudgetExhausted: return .paused
        case .stoppedBudgetExhausted: return .blocked
        case .blocked, .awaitingUser: return .blocked
        case .failed, .invalid, .stagnated, .interrupted: return .failed
        case .cancelled: return .cancelled
        }
    }
}

/// Distinguishes worker completion from verified engineering outcome.
public struct ExecutionOutcomeDimensions: Codable, Sendable, Equatable {
    public var workerExecutionCompleted: Bool
    public var workerExecutionSuccessful: Bool
    public var evidenceVerified: Bool
    public var objectiveFulfilled: Bool
    public var objectiveAccepted: Bool
    public var recoveryRequired: Bool

    public init(
        workerExecutionCompleted: Bool = false,
        workerExecutionSuccessful: Bool = false,
        evidenceVerified: Bool = false,
        objectiveFulfilled: Bool = false,
        objectiveAccepted: Bool = false,
        recoveryRequired: Bool = false
    ) {
        self.workerExecutionCompleted = workerExecutionCompleted
        self.workerExecutionSuccessful = workerExecutionSuccessful
        self.evidenceVerified = evidenceVerified
        self.objectiveFulfilled = objectiveFulfilled
        self.objectiveAccepted = objectiveAccepted
        self.recoveryRequired = recoveryRequired
    }

    public static func derive(
        stagesTotal: Int,
        stagesCompleted: Int,
        stagesFailed: Int,
        outcome: IntegrityOutcome?,
        verification: DeliverableVerification?,
        accepted: Bool
    ) -> ExecutionOutcomeDimensions {
        let workersDone = stagesTotal > 0 && (stagesCompleted + stagesFailed) >= stagesTotal
        let workersOK = workersDone && stagesFailed == 0
        let evVerified = verification?.verdict == .passed && (verification?.mandatoryGatesPassed ?? false)
        let fulfilled = outcome == .completed && evVerified
        let recoveryNeeded = outcome == .recovering
            || (verification?.violations.contains { $0.gate == .projectIdentityMismatch || $0.gate == .crossProjectContamination } ?? false)
        return ExecutionOutcomeDimensions(
            workerExecutionCompleted: workersDone,
            workerExecutionSuccessful: workersOK,
            evidenceVerified: evVerified,
            objectiveFulfilled: fulfilled,
            objectiveAccepted: accepted && fulfilled,
            recoveryRequired: recoveryNeeded
        )
    }
}

public struct UnifiedExecutionStateTransition: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(sequence)-\(to.rawValue)" }
    public let sequence: Int
    public let from: UnifiedExecutionLifecycleState
    public let to: UnifiedExecutionLifecycleState
    public let timestampUTC: String
    public let reason: String

    public init(sequence: Int, from: UnifiedExecutionLifecycleState, to: UnifiedExecutionLifecycleState, reason: String, at: Date = Date()) {
        self.sequence = sequence
        self.from = from
        self.to = to
        self.timestampUTC = ExactTimestampFormatter.utcISO8601(at)
        self.reason = reason
    }
}

public struct UnifiedExecutionStateMachine: Codable, Sendable, Equatable {
    public private(set) var currentState: UnifiedExecutionLifecycleState
    public private(set) var transitions: [UnifiedExecutionStateTransition] = []

    public init(initialState: UnifiedExecutionLifecycleState = .created) {
        self.currentState = initialState
    }

    public static func canTransition(from: UnifiedExecutionLifecycleState, to: UnifiedExecutionLifecycleState) -> Bool {
        if from == to { return true }
        switch from {
        case .created:
            return [.preflight, .cancelled, .failed, .blocked].contains(to)
        case .preflight:
            return [.queued, .running, .recovering, .blocked, .failed, .cancelled].contains(to)
        case .queued:
            return [.running, .recovering, .blocked, .failed, .cancelled].contains(to)
        case .running:
            return [.verifying, .recovering, .stalled, .paused, .resetting, .blocked, .failed, .cancelled].contains(to)
        case .verifying:
            return [.running, .recovering, .resetting, .blocked, .failed, .completed, .cancelled].contains(to)
        case .recovering:
            return [.preflight, .queued, .running, .verifying, .resetting, .blocked, .failed, .cancelled].contains(to)
        case .stalled, .paused:
            return [.running, .recovering, .resetting, .blocked, .failed, .cancelled].contains(to)
        case .resetting:
            return [.ready, .resetFailed].contains(to)
        case .ready:
            return [.preflight, .created, .cancelled].contains(to)
        case .resetFailed:
            return [.resetting, .cancelled].contains(to)
        case .completed:
            return [.accepted, .recovering, .resetting].contains(to)
        case .blocked, .failed, .cancelled:
            return to == .resetting
        case .accepted:
            return to == .resetting
        }
    }

    @discardableResult
    public mutating func transition(to next: UnifiedExecutionLifecycleState, reason: String, at: Date = Date()) throws(FleetError) -> UnifiedExecutionStateTransition {
        guard Self.canTransition(from: currentState, to: next) else {
            throw FleetError("Invalid execution state transition: \(currentState.rawValue) -> \(next.rawValue) (\(reason))")
        }
        let t = UnifiedExecutionStateTransition(sequence: transitions.count + 1, from: currentState, to: next, reason: reason, at: at)
        transitions.append(t)
        currentState = next
        return t
    }
}

// MARK: - 3. Distributed Worker Context Propagation & Capability Classification

public enum ExecutionWorkerCapabilityClass: String, Codable, Sendable, CaseIterable {
    /// LM Studio, Ollama, MLX, or remote HTTP inference endpoints without a synchronized repository checkout.
    case inferenceOnlyModel = "inference_only_model"
    /// Local CLI harness (Gemini/AGY, Codex, Qwen Code CLI) executing on the host with verified path containment.
    case localRepositoryAgent = "local_repository_agent"
    /// Remote compute node (DGX Spark, Jetson AGX Thor, Mac Studio, RTX workstation) with a verified snapshot/worktree.
    case remoteSynchronizedRepositoryWorker = "remote_synchronized_repository_worker"

    public var canAccessFilesystemDirectly: Bool {
        switch self {
        case .inferenceOnlyModel: return false
        case .localRepositoryAgent, .remoteSynchronizedRepositoryWorker: return true
        }
    }
}

/// Explicit Section 1 execution capability classification.
public enum AgenticExecutionCapabilityLevel: String, Codable, Sendable, CaseIterable, Comparable {
    case inferenceOnly = "INFERENCE_ONLY"
    case toolEnabledInference = "TOOL_ENABLED_INFERENCE"
    case agenticExecution = "AGENTIC_EXECUTION"
    case verifiedAgenticExecution = "VERIFIED_AGENTIC_EXECUTION"

    private var rank: Int {
        switch self {
        case .inferenceOnly: return 0
        case .toolEnabledInference: return 1
        case .agenticExecution: return 2
        case .verifiedAgenticExecution: return 3
        }
    }

    public static func < (lhs: AgenticExecutionCapabilityLevel, rhs: AgenticExecutionCapabilityLevel) -> Bool {
        lhs.rank < rhs.rank
    }

    public var supportsRepositoryDependentTasks: Bool {
        self >= .agenticExecution
    }
}

/// Explicit Section 5 diagnostic failure classification codes.
public enum DiagnosticFailureClassificationCode: String, Codable, Sendable, CaseIterable {
    case modelUnsupportedReference = "MODEL_UNSUPPORTED_REFERENCE"
    case harnessToolUnavailable = "HARNESS_TOOL_UNAVAILABLE"
    case toolExecutionFailure = "TOOL_EXECUTION_FAILURE"
    case workerContextMismatch = "WORKER_CONTEXT_MISMATCH"
    case repositoryRevisionMismatch = "REPOSITORY_REVISION_MISMATCH"
    case evidenceCollectionFailure = "EVIDENCE_COLLECTION_FAILURE"
    case verifierFalsePositive = "VERIFIER_FALSE_POSITIVE"
    case routingFailure = "ROUTING_FAILURE"
    case leaseFailure = "LEASE_FAILURE"
    case orchestrationPolicyViolation = "ORCHESTRATION_POLICY_VIOLATION"
    case rootCauseUndetermined = "ROOT_CAUSE_UNDETERMINED"
}

/// Explicit Section 6 measurement states so missing/unmeasured infrastructure is never reported as "None".
public enum InfrastructureMeasurementState: String, Codable, Sendable, CaseIterable {
    case notApplicable = "NOT_APPLICABLE"
    case notImplemented = "NOT_IMPLEMENTED"
    case notMeasured = "NOT_MEASURED"
    case missing = "MISSING"
    case failed = "FAILED"
    case verified = "VERIFIED"
}

public struct ProviderExecutionCapabilityProfile: Codable, Sendable, Equatable {
    public var supportsRepositoryInspection: Bool
    public var supportsFileReadWrite: Bool
    public var supportsCommandExecution: Bool
    public var supportsToolInvocationAndResultProcessing: Bool
    public var supportsMultiStepExecution: Bool
    public var supportsCheckpointing: Bool
    public var supportsIndependentVerification: Bool
    public var usesDeepSeekExternalExecutionAdapter: Bool

    public var capabilityLevel: AgenticExecutionCapabilityLevel {
        if supportsRepositoryInspection &&
            supportsCommandExecution &&
            supportsToolInvocationAndResultProcessing &&
            supportsMultiStepExecution &&
            supportsCheckpointing &&
            supportsIndependentVerification {
            return .verifiedAgenticExecution
        }
        if supportsRepositoryInspection &&
            supportsToolInvocationAndResultProcessing &&
            (supportsFileReadWrite || supportsCommandExecution || usesDeepSeekExternalExecutionAdapter) {
            return .agenticExecution
        }
        if supportsToolInvocationAndResultProcessing {
            return .toolEnabledInference
        }
        return .inferenceOnly
    }

    public init(
        supportsRepositoryInspection: Bool = false,
        supportsFileReadWrite: Bool = false,
        supportsCommandExecution: Bool = false,
        supportsToolInvocationAndResultProcessing: Bool = false,
        supportsMultiStepExecution: Bool = false,
        supportsCheckpointing: Bool = false,
        supportsIndependentVerification: Bool = false,
        usesDeepSeekExternalExecutionAdapter: Bool = false
    ) {
        self.supportsRepositoryInspection = supportsRepositoryInspection
        self.supportsFileReadWrite = supportsFileReadWrite
        self.supportsCommandExecution = supportsCommandExecution
        self.supportsToolInvocationAndResultProcessing = supportsToolInvocationAndResultProcessing
        self.supportsMultiStepExecution = supportsMultiStepExecution
        self.supportsCheckpointing = supportsCheckpointing
        self.supportsIndependentVerification = supportsIndependentVerification
        self.usesDeepSeekExternalExecutionAdapter = usesDeepSeekExternalExecutionAdapter
    }

    public static func infer(
        capabilityKind: ExecutionWorkerCapabilityClass,
        providerKind: String,
        deepSeekAdapterEnabled: Bool = false
    ) -> ProviderExecutionCapabilityProfile {
        let lowerProv = providerKind.lowercased()
        let isAgenticCLI = ["agy", "gemini", "codex", "claude", "qwen_code_harness"].contains(lowerProv)
        if capabilityKind == .localRepositoryAgent || isAgenticCLI {
            return ProviderExecutionCapabilityProfile(
                supportsRepositoryInspection: true,
                supportsFileReadWrite: true,
                supportsCommandExecution: true,
                supportsToolInvocationAndResultProcessing: true,
                supportsMultiStepExecution: true,
                supportsCheckpointing: true,
                supportsIndependentVerification: true,
                usesDeepSeekExternalExecutionAdapter: deepSeekAdapterEnabled
            )
        }
        if capabilityKind == .remoteSynchronizedRepositoryWorker {
            return ProviderExecutionCapabilityProfile(
                supportsRepositoryInspection: true,
                supportsFileReadWrite: true,
                supportsCommandExecution: true,
                supportsToolInvocationAndResultProcessing: true,
                supportsMultiStepExecution: true,
                supportsCheckpointing: deepSeekAdapterEnabled,
                supportsIndependentVerification: true,
                usesDeepSeekExternalExecutionAdapter: deepSeekAdapterEnabled
            )
        }
        if deepSeekAdapterEnabled {
            return ProviderExecutionCapabilityProfile(
                supportsRepositoryInspection: true,
                supportsFileReadWrite: true,
                supportsCommandExecution: true,
                supportsToolInvocationAndResultProcessing: true,
                supportsMultiStepExecution: true,
                supportsCheckpointing: true,
                supportsIndependentVerification: true,
                usesDeepSeekExternalExecutionAdapter: true
            )
        }
        return ProviderExecutionCapabilityProfile()
    }
}

public struct WorkerCapabilityDescriptor: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(hostID)|\(providerKind)|\(modelID)" }
    public let workerID: String
    public let hostID: String
    public let providerKind: String
    public let modelID: String
    public let capabilityKind: ExecutionWorkerCapabilityClass
    public let isAvailable: Bool
    public let synchronizedRepositoryPath: String?
    public let synchronizedCommitSHA: String?
    public let executionCapabilityLevel: AgenticExecutionCapabilityLevel
    public let capabilityProfile: ProviderExecutionCapabilityProfile
    public let operatingSystem: String

    public init(
        workerID: String,
        hostID: String,
        providerKind: String,
        modelID: String,
        capabilityKind: ExecutionWorkerCapabilityClass,
        isAvailable: Bool = true,
        synchronizedRepositoryPath: String? = nil,
        synchronizedCommitSHA: String? = nil,
        executionCapabilityLevel: AgenticExecutionCapabilityLevel? = nil,
        capabilityProfile: ProviderExecutionCapabilityProfile? = nil,
        operatingSystem: String = "macOS"
    ) {
        self.workerID = workerID
        self.hostID = hostID
        self.providerKind = providerKind
        self.modelID = modelID
        self.capabilityKind = capabilityKind
        self.isAvailable = isAvailable
        self.synchronizedRepositoryPath = synchronizedRepositoryPath
        self.synchronizedCommitSHA = synchronizedCommitSHA
        let inferredProfile = capabilityProfile ?? ProviderExecutionCapabilityProfile.infer(
            capabilityKind: capabilityKind,
            providerKind: providerKind
        )
        self.capabilityProfile = inferredProfile
        self.executionCapabilityLevel = executionCapabilityLevel ?? inferredProfile.capabilityLevel
        self.operatingSystem = operatingSystem
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let workerID = try c.decode(String.self, forKey: .workerID)
        let hostID = try c.decode(String.self, forKey: .hostID)
        let providerKind = try c.decode(String.self, forKey: .providerKind)
        let modelID = try c.decode(String.self, forKey: .modelID)
        let capabilityKind = try c.decode(ExecutionWorkerCapabilityClass.self, forKey: .capabilityKind)
        let isAvailable = try c.decodeIfPresent(Bool.self, forKey: .isAvailable) ?? true
        let syncPath = try c.decodeIfPresent(String.self, forKey: .synchronizedRepositoryPath)
        let syncSHA = try c.decodeIfPresent(String.self, forKey: .synchronizedCommitSHA)
        let profile = try c.decodeIfPresent(ProviderExecutionCapabilityProfile.self, forKey: .capabilityProfile)
            ?? ProviderExecutionCapabilityProfile.infer(capabilityKind: capabilityKind, providerKind: providerKind)
        let level = try c.decodeIfPresent(AgenticExecutionCapabilityLevel.self, forKey: .executionCapabilityLevel)
            ?? profile.capabilityLevel
        let os = try c.decodeIfPresent(String.self, forKey: .operatingSystem) ?? "macOS"
        self.init(
            workerID: workerID,
            hostID: hostID,
            providerKind: providerKind,
            modelID: modelID,
            capabilityKind: capabilityKind,
            isAvailable: isAvailable,
            synchronizedRepositoryPath: syncPath,
            synchronizedCommitSHA: syncSHA,
            executionCapabilityLevel: level,
            capabilityProfile: profile,
            operatingSystem: os
        )
    }

    public static func classify(
        hostID: String,
        providerKind: String,
        modelID: String,
        hasLocalCLIExecutable: Bool,
        synchronizedRepoPath: String? = nil,
        synchronizedCommitSHA: String? = nil,
        deepSeekAdapterEnabled: Bool = false,
        operatingSystem: String = "macOS"
    ) -> WorkerCapabilityDescriptor {
        let lowerHost = hostID.lowercased()
        let lowerProv = providerKind.lowercased()
        let cap: ExecutionWorkerCapabilityClass
        if hasLocalCLIExecutable || ["agy", "gemini", "codex", "claude", "qwen_code_harness"].contains(lowerProv) {
            cap = .localRepositoryAgent
        } else if let syncPath = synchronizedRepoPath, !syncPath.isEmpty,
                  ["dgx", "jetson", "studio", "rtx", "legion", "gb10"].contains(where: { lowerHost.contains($0) }) {
            cap = .remoteSynchronizedRepositoryWorker
        } else {
            cap = .inferenceOnlyModel
        }
        let profile = ProviderExecutionCapabilityProfile.infer(
            capabilityKind: cap,
            providerKind: providerKind,
            deepSeekAdapterEnabled: deepSeekAdapterEnabled
        )
        return WorkerCapabilityDescriptor(
            workerID: "\(modelID)@\(hostID)",
            hostID: hostID,
            providerKind: providerKind,
            modelID: modelID,
            capabilityKind: cap,
            isAvailable: true,
            synchronizedRepositoryPath: synchronizedRepoPath,
            synchronizedCommitSHA: synchronizedCommitSHA,
            executionCapabilityLevel: profile.capabilityLevel,
            capabilityProfile: profile,
            operatingSystem: operatingSystem
        )
    }

    public func upgradedWithDeepSeekAdapter() -> WorkerCapabilityDescriptor {
        let upgradedProfile = ProviderExecutionCapabilityProfile.infer(
            capabilityKind: capabilityKind,
            providerKind: providerKind,
            deepSeekAdapterEnabled: true
        )
        return WorkerCapabilityDescriptor(
            workerID: workerID,
            hostID: hostID,
            providerKind: providerKind,
            modelID: modelID,
            capabilityKind: capabilityKind,
            isAvailable: isAvailable,
            synchronizedRepositoryPath: synchronizedRepositoryPath,
            synchronizedCommitSHA: synchronizedCommitSHA,
            executionCapabilityLevel: upgradedProfile.capabilityLevel,
            capabilityProfile: upgradedProfile,
            operatingSystem: operatingSystem
        )
    }
}

public struct AgenticExecutionAssignmentDecision: Codable, Sendable, Equatable {
    public let allowed: Bool
    public let effectiveCapabilityLevel: AgenticExecutionCapabilityLevel
    public let usedDeepSeekAdapter: Bool
    public let rejectionReason: String?
    public let failureClassification: DiagnosticFailureClassificationCode?
}

public enum AgenticExecutionAssignmentGate {
    /// Rejects dispatching repository-dependent tasks to INFERENCE_ONLY endpoints unless backed by a validated DeepSeek Harness adapter.
    public static func validateAssignment(
        requiresRepository: Bool,
        worker: WorkerCapabilityDescriptor,
        deepSeekAdapterAvailable: Bool,
        enforceRemoteOnlyControlPlane: Bool = true
    ) -> AgenticExecutionAssignmentDecision {
        guard worker.isAvailable else {
            return AgenticExecutionAssignmentDecision(
                allowed: false,
                effectiveCapabilityLevel: worker.executionCapabilityLevel,
                usedDeepSeekAdapter: false,
                rejectionReason: "Worker '\(worker.workerID)' is unavailable.",
                failureClassification: .routingFailure
            )
        }
        if enforceRemoteOnlyControlPlane &&
            worker.hostID.lowercased().contains("macbook") &&
            worker.capabilityKind == .inferenceOnlyModel {
            return AgenticExecutionAssignmentDecision(
                allowed: false,
                effectiveCapabilityLevel: worker.executionCapabilityLevel,
                usedDeepSeekAdapter: false,
                rejectionReason: "Control-plane MacBook Pro (24 GB RAM) cannot execute local inference workloads.",
                failureClassification: .orchestrationPolicyViolation
            )
        }
        guard requiresRepository else {
            return AgenticExecutionAssignmentDecision(
                allowed: true,
                effectiveCapabilityLevel: worker.executionCapabilityLevel,
                usedDeepSeekAdapter: worker.capabilityProfile.usesDeepSeekExternalExecutionAdapter,
                rejectionReason: nil,
                failureClassification: nil
            )
        }
        if worker.executionCapabilityLevel.supportsRepositoryDependentTasks {
            return AgenticExecutionAssignmentDecision(
                allowed: true,
                effectiveCapabilityLevel: worker.executionCapabilityLevel,
                usedDeepSeekAdapter: worker.capabilityProfile.usesDeepSeekExternalExecutionAdapter,
                rejectionReason: nil,
                failureClassification: nil
            )
        }
        if deepSeekAdapterAvailable {
            let upgraded = worker.upgradedWithDeepSeekAdapter()
            return AgenticExecutionAssignmentDecision(
                allowed: true,
                effectiveCapabilityLevel: upgraded.executionCapabilityLevel,
                usedDeepSeekAdapter: true,
                rejectionReason: nil,
                failureClassification: nil
            )
        }
        return AgenticExecutionAssignmentDecision(
            allowed: false,
            effectiveCapabilityLevel: worker.executionCapabilityLevel,
            usedDeepSeekAdapter: false,
            rejectionReason: "Incompatible assignment: worker '\(worker.workerID)' is '\(worker.executionCapabilityLevel.rawValue)' without tool access or a DeepSeek Harness external execution adapter.",
            failureClassification: .harnessToolUnavailable
        )
    }
}

// MARK: - 3b. Runtime Capability Handshake (Section 2)

public struct WorkerPreflightHandshakeRequest: Codable, Sendable, Equatable {
    public let executionID: String
    public let workerID: String
    public let workerOperatingSystem: String
    public let projectUUID: String
    public let projectID: String
    public let repositoryIdentity: String
    public let controlPlaneRepositoryPath: String
    public let workerWorktreePath: String?
    public let expectedGitRevision: String
    public let reportedGitRevision: String?
    public let reportedWorkerIdentity: String?
    public let reportedProjectUUID: String?
    public let reportedRepositoryIdentity: String?
    public let authorizedFilesystemAccess: Bool
    public let functionalCommandExecution: Bool
    public let functionalToolResultDelivery: Bool
    public let grantedPermissions: [String]
    public let requiredPermissions: [String]
    public let evidenceCollectionCapable: Bool

    public init(
        executionID: String,
        workerID: String,
        workerOperatingSystem: String = "macOS",
        projectUUID: String,
        projectID: String,
        repositoryIdentity: String,
        controlPlaneRepositoryPath: String,
        workerWorktreePath: String?,
        expectedGitRevision: String,
        reportedGitRevision: String?,
        reportedWorkerIdentity: String? = nil,
        reportedProjectUUID: String? = nil,
        reportedRepositoryIdentity: String? = nil,
        authorizedFilesystemAccess: Bool,
        functionalCommandExecution: Bool,
        functionalToolResultDelivery: Bool,
        grantedPermissions: [String] = ["read_repository", "run_read_only_commands"],
        requiredPermissions: [String] = ["read_repository", "run_read_only_commands"],
        evidenceCollectionCapable: Bool
    ) {
        self.executionID = executionID
        self.workerID = workerID
        self.workerOperatingSystem = workerOperatingSystem
        self.projectUUID = projectUUID
        self.projectID = projectID
        self.repositoryIdentity = repositoryIdentity
        self.controlPlaneRepositoryPath = controlPlaneRepositoryPath
        self.workerWorktreePath = workerWorktreePath
        self.expectedGitRevision = expectedGitRevision
        self.reportedGitRevision = reportedGitRevision
        self.reportedWorkerIdentity = reportedWorkerIdentity ?? workerID
        self.reportedProjectUUID = reportedProjectUUID ?? projectUUID
        self.reportedRepositoryIdentity = reportedRepositoryIdentity ?? repositoryIdentity
        self.authorizedFilesystemAccess = authorizedFilesystemAccess
        self.functionalCommandExecution = functionalCommandExecution
        self.functionalToolResultDelivery = functionalToolResultDelivery
        self.grantedPermissions = grantedPermissions
        self.requiredPermissions = requiredPermissions
        self.evidenceCollectionCapable = evidenceCollectionCapable
    }
}

public struct WorkerPreflightHandshakeEvidence: Codable, Sendable, Equatable, Identifiable {
    public var id: String { evidenceID }
    public let evidenceID: String
    public let timestampUTC: String
    public let workerID: String
    public let verifiedWorkerIdentity: Bool
    public let projectUUID: String
    public let projectID: String
    public let verifiedProjectIdentity: Bool
    public let repositoryIdentity: String
    public let verifiedRepositoryIdentity: Bool
    public let controlPlaneRepositoryPath: String
    public let resolvedWorkerWorktreePath: String
    public let workerOperatingSystem: String
    public let verifiedRepositoryMapping: Bool
    public let expectedGitRevision: String
    public let reportedGitRevision: String
    public let verifiedGitRevision: Bool
    public let authorizedFilesystemAccess: Bool
    public let functionalCommandExecution: Bool
    public let functionalToolResultDelivery: Bool
    public let verifiedPermissions: Bool
    public let evidenceCollectionCapable: Bool
    public let passed: Bool
    public let failureReasons: [String]
    public let failureClassification: DiagnosticFailureClassificationCode?
}

public enum WorkerRuntimeCapabilityHandshake {
    /// Performs Section 2 preflight handshake using actual worker-generated preflight evidence.
    /// Never assumes MacBook `/Users/example/...` paths exist on Linux/Windows/remote workers.
    public static func verify(_ req: WorkerPreflightHandshakeRequest) -> WorkerPreflightHandshakeEvidence {
        var reasons: [String] = []
        var classification: DiagnosticFailureClassificationCode?

        let workerOK = !(req.reportedWorkerIdentity?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            && req.reportedWorkerIdentity == req.workerID
        if !workerOK {
            reasons.append("Worker identity mismatch: expected '\(req.workerID)', got '\(req.reportedWorkerIdentity ?? "missing")'")
            classification = classification ?? .workerContextMismatch
        }

        let projectOK = req.reportedProjectUUID == req.projectUUID
        if !projectOK {
            reasons.append("Project identity mismatch: expected '\(req.projectUUID)', got '\(req.reportedProjectUUID ?? "missing")'")
            classification = classification ?? .workerContextMismatch
        }

        let repoOK = req.reportedRepositoryIdentity == req.repositoryIdentity
        if !repoOK {
            reasons.append("Repository identity mismatch: expected '\(req.repositoryIdentity)', got '\(req.reportedRepositoryIdentity ?? "missing")'")
            classification = classification ?? .workerContextMismatch
        }

        let lowerOS = req.workerOperatingSystem.lowercased()
        let isRemoteOrNonMac = lowerOS.contains("linux") || lowerOS.contains("windows") || lowerOS.contains("ubuntu") || lowerOS.contains("remote")
        let worktree = (req.workerWorktreePath ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var mappingOK = !worktree.isEmpty
        if worktree.isEmpty {
            reasons.append("Worker '\(req.workerID)' lacks a resolved worker-specific worktree path")
            classification = classification ?? .workerContextMismatch
        } else if isRemoteOrNonMac && worktree.hasPrefix("/Users/") {
            mappingOK = false
            reasons.append("MacBook control-plane path '\(worktree)' cannot be assumed on '\(req.workerOperatingSystem)' worker '\(req.workerID)'")
            classification = classification ?? .workerContextMismatch
        }

        let expectedRev = req.expectedGitRevision.trimmingCharacters(in: .whitespacesAndNewlines)
        let reportedRev = (req.reportedGitRevision ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let revOK = !expectedRev.isEmpty && !reportedRev.isEmpty
            && (reportedRev.hasPrefix(expectedRev) || expectedRev.hasPrefix(reportedRev))
        if !revOK {
            reasons.append("Git revision mismatch: expected '\(expectedRev)', worker reported '\(reportedRev.isEmpty ? "none" : reportedRev)'")
            classification = classification ?? .repositoryRevisionMismatch
        }

        if !req.authorizedFilesystemAccess {
            reasons.append("Worker '\(req.workerID)' lacks authorized filesystem access")
            classification = classification ?? .workerContextMismatch
        }
        if !req.functionalCommandExecution {
            reasons.append("Worker '\(req.workerID)' failed functional command execution check")
            classification = classification ?? .toolExecutionFailure
        }
        if !req.functionalToolResultDelivery {
            reasons.append("Worker '\(req.workerID)' failed functional tool-result delivery check")
            classification = classification ?? .harnessToolUnavailable
        }

        let grantedSet = Set(req.grantedPermissions)
        let missingPerms = req.requiredPermissions.filter { !grantedSet.contains($0) }
        let permsOK = missingPerms.isEmpty
        if !permsOK {
            reasons.append("Worker '\(req.workerID)' missing required permissions: \(missingPerms.joined(separator: ", "))")
            classification = classification ?? .orchestrationPolicyViolation
        }
        if !req.evidenceCollectionCapable {
            reasons.append("Worker '\(req.workerID)' cannot capture runtime evidence")
            classification = classification ?? .evidenceCollectionFailure
        }

        let passed = reasons.isEmpty
        return WorkerPreflightHandshakeEvidence(
            evidenceID: "hs-" + String(UUID().uuidString.prefix(12)),
            timestampUTC: ExactTimestampFormatter.utcISO8601(),
            workerID: req.workerID,
            verifiedWorkerIdentity: workerOK,
            projectUUID: req.projectUUID,
            projectID: req.projectID,
            verifiedProjectIdentity: projectOK,
            repositoryIdentity: req.repositoryIdentity,
            verifiedRepositoryIdentity: repoOK,
            controlPlaneRepositoryPath: req.controlPlaneRepositoryPath,
            resolvedWorkerWorktreePath: worktree,
            workerOperatingSystem: req.workerOperatingSystem,
            verifiedRepositoryMapping: mappingOK,
            expectedGitRevision: expectedRev,
            reportedGitRevision: reportedRev,
            verifiedGitRevision: revOK,
            authorizedFilesystemAccess: req.authorizedFilesystemAccess,
            functionalCommandExecution: req.functionalCommandExecution,
            functionalToolResultDelivery: req.functionalToolResultDelivery,
            verifiedPermissions: permsOK,
            evidenceCollectionCapable: req.evidenceCollectionCapable,
            passed: passed,
            failureReasons: reasons,
            failureClassification: passed ? nil : (classification ?? .rootCauseUndetermined)
        )
    }
}

// MARK: - 3c. Mandatory 11-Stage Execution Lifecycle Gates (Section 3)

public enum MandatoryExecutionLifecycleStage: String, Codable, Sendable, CaseIterable {
    case created = "CREATED"
    case contextValidated = "CONTEXT_VALIDATED"
    case workerAssigned = "WORKER_ASSIGNED"
    case leaseAcquired = "LEASE_ACQUIRED"
    case runtimePreflightPassed = "RUNTIME_PREFLIGHT_PASSED"
    case harnessInitialized = "HARNESS_INITIALIZED"
    case executing = "EXECUTING"
    case evidenceCollected = "EVIDENCE_COLLECTED"
    case verifying = "VERIFYING"
    case verified = "VERIFIED"
    case completed = "COMPLETED"
    case failed = "FAILED"
    case cancelled = "CANCELLED"
    case recovering = "RECOVERING"
    case escalated = "ESCALATED"
    case blocked = "BLOCKED"

    public var requiresRuntimeEvidence: Bool {
        switch self {
        case .created, .failed, .cancelled, .recovering, .escalated, .blocked:
            return false
        default:
            return true
        }
    }
}

public struct MandatoryLifecycleTransitionRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(sequence)-\(toStage.rawValue)" }
    public let sequence: Int
    public let timestampUTC: String
    public let fromStage: MandatoryExecutionLifecycleStage
    public let toStage: MandatoryExecutionLifecycleStage
    public let executionID: String
    public let taskID: String
    public let workerID: String
    public let provider: String
    public let model: String
    public let harnessIdentity: String
    public let repositoryRevision: String
    public let evidenceIDs: [String]
    public let transitionReason: String
}

public struct MandatoryExecutionLifecycleGateMachine: Codable, Sendable, Equatable {
    public private(set) var currentStage: MandatoryExecutionLifecycleStage
    public private(set) var transitions: [MandatoryLifecycleTransitionRecord]

    public init(initialStage: MandatoryExecutionLifecycleStage = .created) {
        self.currentStage = initialStage
        self.transitions = []
    }

    public static func canTransition(
        from: MandatoryExecutionLifecycleStage,
        to: MandatoryExecutionLifecycleStage
    ) -> Bool {
        if [.failed, .cancelled, .recovering, .escalated, .blocked].contains(to) {
            return true
        }
        switch (from, to) {
        case (.created, .contextValidated),
             (.contextValidated, .workerAssigned),
             (.workerAssigned, .leaseAcquired),
             (.leaseAcquired, .runtimePreflightPassed),
             (.runtimePreflightPassed, .harnessInitialized),
             (.harnessInitialized, .executing),
             (.executing, .evidenceCollected),
             (.evidenceCollected, .verifying),
             (.verifying, .verified),
             (.verified, .completed),
             (.recovering, .contextValidated),
             (.recovering, .workerAssigned),
             (.recovering, .runtimePreflightPassed),
             (.recovering, .executing):
            return true
        default:
            return from == to
        }
    }

    @discardableResult
    public mutating func transition(
        to next: MandatoryExecutionLifecycleStage,
        executionID: String,
        taskID: String,
        workerID: String,
        provider: String,
        model: String,
        harnessIdentity: String,
        repositoryRevision: String,
        evidenceIDs: [String],
        reason: String
    ) throws(FleetError) -> MandatoryLifecycleTransitionRecord {
        guard Self.canTransition(from: currentStage, to: next) else {
            throw FleetError("Illegal mandatory lifecycle transition: \(currentStage.rawValue) -> \(next.rawValue)")
        }
        if next.requiresRuntimeEvidence && evidenceIDs.isEmpty {
            throw FleetError("Lifecycle gate \(next.rawValue) requires runtime evidenceIDs")
        }
        let rec = MandatoryLifecycleTransitionRecord(
            sequence: transitions.count + 1,
            timestampUTC: ExactTimestampFormatter.utcISO8601(),
            fromStage: currentStage,
            toStage: next,
            executionID: executionID,
            taskID: taskID,
            workerID: workerID,
            provider: provider,
            model: model,
            harnessIdentity: harnessIdentity,
            repositoryRevision: repositoryRevision,
            evidenceIDs: evidenceIDs,
            transitionReason: reason
        )
        transitions.append(rec)
        currentStage = next
        return rec
    }
}

public struct WorkerDispatchPayload: Codable, Sendable, Equatable {
    public let executionID: String
    public let projectUUID: String
    public let projectID: String
    public let contextHash: String
    public let workerID: String
    public let capabilityKind: ExecutionWorkerCapabilityClass
    /// Nil for inference-only or remote workers without a verified remote workspace. Never exposes local `/Users/example/...` paths remotely.
    public let workerWorkingDirectory: String?
    public let snapshotCommitSHA: String
    public let suppliedFilePaths: [String]
}

public struct WorkerExecutionResponseEnvelope: Codable, Sendable, Equatable {
    public let executionID: String
    public let projectUUID: String
    public let projectID: String
    public let contextHash: String
    public let workerID: String
    public let capabilityKind: ExecutionWorkerCapabilityClass
    public let evidenceReferences: [String]
    public let actualExecutionStatus: String
    public let outputText: String
    public let claimedDirectFilesystemInspection: Bool

    public init(
        executionID: String,
        projectUUID: String,
        projectID: String,
        contextHash: String,
        workerID: String,
        capabilityKind: ExecutionWorkerCapabilityClass,
        evidenceReferences: [String],
        actualExecutionStatus: String,
        outputText: String,
        claimedDirectFilesystemInspection: Bool = false
    ) {
        self.executionID = executionID
        self.projectUUID = projectUUID
        self.projectID = projectID
        self.contextHash = contextHash
        self.workerID = workerID
        self.capabilityKind = capabilityKind
        self.evidenceReferences = evidenceReferences
        self.actualExecutionStatus = actualExecutionStatus
        self.outputText = outputText
        self.claimedDirectFilesystemInspection = claimedDirectFilesystemInspection
    }
}

public struct WorkerContextValidationResult: Codable, Sendable, Equatable {
    public let isValid: Bool
    public let violations: [String]
}

public enum WorkerContextPropagationGate {
    /// Builds a dispatch payload that never leaks inaccessible local macOS paths to remote/inference-only workers.
    public static func prepareDispatch(
        context: ExecutionContext,
        worker: WorkerCapabilityDescriptor,
        suppliedFiles: [InspectedFile] = []
    ) -> WorkerDispatchPayload {
        let remoteSafeWorkdir: String?
        switch worker.capabilityKind {
        case .localRepositoryAgent:
            remoteSafeWorkdir = context.canonicalRepositoryPath
        case .remoteSynchronizedRepositoryWorker:
            remoteSafeWorkdir = worker.synchronizedRepositoryPath
        case .inferenceOnlyModel:
            remoteSafeWorkdir = nil
        }
        return WorkerDispatchPayload(
            executionID: context.executionID,
            projectUUID: context.projectUUID,
            projectID: context.projectID,
            contextHash: context.executionContextHash,
            workerID: worker.workerID,
            capabilityKind: worker.capabilityKind,
            workerWorkingDirectory: remoteSafeWorkdir,
            snapshotCommitSHA: context.commitSHA,
            suppliedFilePaths: suppliedFiles.map(\.path)
        )
    }

    public static func validateWorkerAccess(
        context: ExecutionContext,
        worker: WorkerCapabilityDescriptor
    ) -> WorkerContextValidationResult {
        var violations: [String] = []
        if !worker.isAvailable {
            violations.append("Worker \(worker.workerID) is unavailable")
        }
        switch worker.capabilityKind {
        case .localRepositoryAgent:
            var isDir: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: context.canonicalRepositoryPath, isDirectory: &isDir) && isDir.boolValue
            if !exists {
                violations.append("Local worker \(worker.workerID) cannot access repository at '\(context.canonicalRepositoryPath)'")
            }
        case .remoteSynchronizedRepositoryWorker:
            if let syncPath = worker.synchronizedRepositoryPath, !syncPath.isEmpty {
                if syncPath.hasPrefix("/Users/") {
                    violations.append("Remote worker \(worker.workerID) received inaccessible macOS local path '\(syncPath)'")
                }
                if let syncSHA = worker.synchronizedCommitSHA, !syncSHA.isEmpty,
                   !syncSHA.hasPrefix(context.commitSHA), !context.commitSHA.hasPrefix(syncSHA) {
                    violations.append("Remote worker \(worker.workerID) snapshot commit '\(syncSHA)' != '\(context.commitSHA)'")
                }
            } else {
                violations.append("Remote repository worker \(worker.workerID) lacks a verified synchronized workspace")
            }
        case .inferenceOnlyModel:
            break // Valid when supplied with explicit SourceEvidence excerpts from Fleet
        }
        return WorkerContextValidationResult(isValid: violations.isEmpty, violations: violations)
    }

    public static func validateResponse(
        _ response: WorkerExecutionResponseEnvelope,
        expected context: ExecutionContext,
        suppliedEvidencePaths: Set<String>
    ) -> WorkerContextValidationResult {
        var violations: [String] = []
        if response.executionID != context.executionID {
            violations.append("Execution ID mismatch: expected '\(context.executionID)', got '\(response.executionID)'")
        }
        if response.projectUUID != context.projectUUID {
            violations.append("Project UUID mismatch: expected '\(context.projectUUID)', got '\(response.projectUUID)'")
        }
        if response.projectID != context.projectID {
            violations.append("Project ID mismatch: expected '\(context.projectID)', got '\(response.projectID)'")
        }
        if response.contextHash != context.executionContextHash {
            violations.append("Execution context hash mismatch: expected '\(context.executionContextHash.prefix(12))', got '\(response.contextHash.prefix(12))'")
        }
        if response.capabilityKind == .inferenceOnlyModel {
            if response.claimedDirectFilesystemInspection {
                violations.append("Inference-only worker '\(response.workerID)' falsely claimed direct filesystem access")
            }
            let lower = response.outputText.lowercased()
            let fsClaims = [
                "i opened the local file", "i browsed the repository", "i searched the local filesystem",
                "i ran git", "i inspected the filesystem directly", "i read directly from disk"
            ]
            if fsClaims.contains(where: lower.contains) {
                violations.append("Inference-only worker '\(response.workerID)' claimed direct filesystem/command access")
            }
            let unsuppliedRefs = response.evidenceReferences.filter { ref in
                let path = ref.split(separator: ":").first.map(String.init) ?? ref
                return !path.isEmpty && !suppliedEvidencePaths.contains(path)
            }
            if !unsuppliedRefs.isEmpty {
                violations.append("Inference-only worker '\(response.workerID)' cited unsupplied files: \(unsuppliedRefs.prefix(3).joined(separator: ", "))")
            }
        }
        return WorkerContextValidationResult(isValid: violations.isEmpty, violations: violations)
    }
}

// MARK: - 4. Project-Level Data Isolation & Cache Keying

public enum ProjectIsolationKeyBuilder {
    public static func cacheKey(
        context: ExecutionContext,
        namespace: String,
        promptText: String
    ) -> String {
        let promptDigest = PromptHashing.sha256(promptText)
        let raw = [
            "v\(context.schemaVersion)",
            namespace,
            context.projectUUID,
            context.projectID,
            context.repositoryIdentity,
            context.branchName,
            context.commitSHA,
            context.workingTreeSnapshotIdentity,
            context.executionContextHash,
            promptDigest,
        ].joined(separator: "|")
        return PromptHashing.sha256(raw)
    }

    public static func storageNamespace(forProjectUUID uuid: String, domain: String) -> String {
        let safeUUID = uuid.replacingOccurrences(of: "/", with: "_")
        let safeDomain = domain.replacingOccurrences(of: "/", with: "_")
        return "proj_\(safeUUID)_\(safeDomain)"
    }

    /// Strictly separates Fleet's own application diagnostics from managed project diagnostics.
    public static func diagnosticNamespace(isFleetApplicationSelfDiagnostic: Bool, projectUUID: String?) -> String {
        if isFleetApplicationSelfDiagnostic {
            return "fleet_app_self_diagnostics"
        }
        let pid = (projectUUID?.isEmpty == false) ? projectUUID! : "unassigned"
        return "proj_diag_\(pid)"
    }
}

// MARK: - 5. Fleet Orchestration Authority Gate (Section 8)

/// Authoritative Fleet execution contract that remote hosts/workers may not silently override.
public struct FleetExecutionAuthorityContract: Codable, Sendable, Equatable {
    public let modelSelection: String
    public let taskAssignment: String
    public let repositorySelection: String
    public let executionPermissions: [String]
    public let evidenceRequirements: [String]
    public let verificationGates: [String]
    public let retryPolicy: String
    public let resourceAllocation: String

    public init(
        modelSelection: String,
        taskAssignment: String,
        repositorySelection: String,
        executionPermissions: [String],
        evidenceRequirements: [String],
        verificationGates: [String],
        retryPolicy: String = "bounded_max_2",
        resourceAllocation: String = "wazir_lease_fenced"
    ) {
        self.modelSelection = modelSelection
        self.taskAssignment = taskAssignment
        self.repositorySelection = repositorySelection
        self.executionPermissions = executionPermissions
        self.evidenceRequirements = evidenceRequirements
        self.verificationGates = verificationGates
        self.retryPolicy = retryPolicy
        self.resourceAllocation = resourceAllocation
    }
}

/// What a remote worker/host actually reported or attempted to use.
public struct FleetWorkerAuthorityReport: Codable, Sendable, Equatable {
    public let workerID: String
    public let hostID: String
    public let modelSelection: String
    public let taskAssignment: String
    public let repositorySelection: String
    public let executionPermissions: [String]
    public let evidenceRequirements: [String]
    public let verificationGates: [String]
    public let retryPolicy: String
    public let resourceAllocation: String
    public let attemptedLocalMacWorkload: Bool

    public init(
        workerID: String,
        hostID: String,
        modelSelection: String,
        taskAssignment: String,
        repositorySelection: String,
        executionPermissions: [String],
        evidenceRequirements: [String],
        verificationGates: [String],
        retryPolicy: String = "bounded_max_2",
        resourceAllocation: String = "wazir_lease_fenced",
        attemptedLocalMacWorkload: Bool = false
    ) {
        self.workerID = workerID
        self.hostID = hostID
        self.modelSelection = modelSelection
        self.taskAssignment = taskAssignment
        self.repositorySelection = repositorySelection
        self.executionPermissions = executionPermissions
        self.evidenceRequirements = evidenceRequirements
        self.verificationGates = verificationGates
        self.retryPolicy = retryPolicy
        self.resourceAllocation = resourceAllocation
        self.attemptedLocalMacWorkload = attemptedLocalMacWorkload
    }
}

public struct FleetAuthorityValidationResult: Codable, Sendable, Equatable {
    public let authorized: Bool
    public let overriddenDimensions: [String]
    public let violations: [String]
    public let failureClassification: DiagnosticFailureClassificationCode?
}

public enum FleetOrchestrationAuthorityGate {
    /// Verifies that a worker satisfies Fleet's authoritative contract without silently overriding
    /// any of the 8 protected dimensions or running workloads on the 24 GB control-plane MacBook Pro.
    public static func validate(
        contract: FleetExecutionAuthorityContract,
        workerReport: FleetWorkerAuthorityReport
    ) -> FleetAuthorityValidationResult {
        var overridden: [String] = []
        var violations: [String] = []
        var classification: DiagnosticFailureClassificationCode?

        let lowerHost = workerReport.hostID.lowercased()
        if workerReport.attemptedLocalMacWorkload || lowerHost.contains("macbook") {
            overridden.append("control_plane_only_macbook")
            violations.append("MacBook Pro (24 GB RAM) is control-plane-only; local inference, repo workloads, builds, or tests are forbidden.")
            classification = .orchestrationPolicyViolation
        }
        if workerReport.modelSelection != contract.modelSelection {
            overridden.append("modelSelection")
            violations.append("Worker '\(workerReport.workerID)' attempted to override modelSelection ('\(workerReport.modelSelection)' != '\(contract.modelSelection)').")
        }
        if workerReport.taskAssignment != contract.taskAssignment {
            overridden.append("taskAssignment")
            violations.append("Worker '\(workerReport.workerID)' attempted to override taskAssignment ('\(workerReport.taskAssignment)' != '\(contract.taskAssignment)').")
        }
        if workerReport.repositorySelection != contract.repositorySelection {
            overridden.append("repositorySelection")
            violations.append("Worker '\(workerReport.workerID)' attempted to override repositorySelection ('\(workerReport.repositorySelection)' != '\(contract.repositorySelection)').")
        }
        if Set(workerReport.executionPermissions) != Set(contract.executionPermissions) {
            overridden.append("executionPermissions")
            violations.append("Worker '\(workerReport.workerID)' attempted to alter executionPermissions.")
        }
        if !Set(contract.evidenceRequirements).isSubset(of: Set(workerReport.evidenceRequirements)) {
            overridden.append("evidenceRequirements")
            violations.append("Worker '\(workerReport.workerID)' dropped mandatory evidenceRequirements.")
        }
        if !Set(contract.verificationGates).isSubset(of: Set(workerReport.verificationGates)) {
            overridden.append("verificationGates")
            violations.append("Worker '\(workerReport.workerID)' attempted to weaken verificationGates.")
        }
        if workerReport.retryPolicy != contract.retryPolicy {
            overridden.append("retryPolicy")
            violations.append("Worker '\(workerReport.workerID)' attempted to override retryPolicy ('\(workerReport.retryPolicy)' != '\(contract.retryPolicy)').")
        }
        if workerReport.resourceAllocation != contract.resourceAllocation {
            overridden.append("resourceAllocation")
            violations.append("Worker '\(workerReport.workerID)' attempted to override resourceAllocation ('\(workerReport.resourceAllocation)' != '\(contract.resourceAllocation)').")
        }

        if !violations.isEmpty && classification == nil {
            classification = .orchestrationPolicyViolation
        }

        return FleetAuthorityValidationResult(
            authorized: violations.isEmpty,
            overriddenDimensions: overridden,
            violations: violations,
            failureClassification: classification
        )
    }
}
