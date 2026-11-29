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
        case .created, .preflight, .queued, .running, .verifying, .recovering:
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
            return [.verifying, .recovering, .blocked, .failed, .cancelled].contains(to)
        case .verifying:
            return [.running, .recovering, .blocked, .failed, .completed, .cancelled].contains(to)
        case .recovering:
            return [.preflight, .queued, .running, .verifying, .blocked, .failed, .cancelled].contains(to)
        case .completed:
            return [.accepted, .recovering].contains(to)
        case .blocked, .failed, .cancelled, .accepted:
            return false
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

    public init(
        workerID: String,
        hostID: String,
        providerKind: String,
        modelID: String,
        capabilityKind: ExecutionWorkerCapabilityClass,
        isAvailable: Bool = true,
        synchronizedRepositoryPath: String? = nil,
        synchronizedCommitSHA: String? = nil
    ) {
        self.workerID = workerID
        self.hostID = hostID
        self.providerKind = providerKind
        self.modelID = modelID
        self.capabilityKind = capabilityKind
        self.isAvailable = isAvailable
        self.synchronizedRepositoryPath = synchronizedRepositoryPath
        self.synchronizedCommitSHA = synchronizedCommitSHA
    }

    public static func classify(
        hostID: String,
        providerKind: String,
        modelID: String,
        hasLocalCLIExecutable: Bool,
        synchronizedRepoPath: String? = nil,
        synchronizedCommitSHA: String? = nil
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
        return WorkerCapabilityDescriptor(
            workerID: "\(modelID)@\(hostID)",
            hostID: hostID,
            providerKind: providerKind,
            modelID: modelID,
            capabilityKind: cap,
            isAvailable: true,
            synchronizedRepositoryPath: synchronizedRepoPath,
            synchronizedCommitSHA: synchronizedCommitSHA
        )
    }
}

public struct WorkerDispatchPayload: Codable, Sendable, Equatable {
    public let executionID: String
    public let projectUUID: String
    public let projectID: String
    public let contextHash: String
    public let workerID: String
    public let capabilityKind: ExecutionWorkerCapabilityClass
    /// Nil for inference-only or remote workers without a verified remote workspace. Never exposes local `/Users/...` paths remotely.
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
