import CryptoKit
import Foundation

// MARK: - §6 Required Execution Capabilities & Runtime Activation Lifecycle

/// Discrete execution capabilities that a runtime or tool harness may declare.
public enum RequiredExecutionCapability: String, Codable, Sendable, CaseIterable {
    case inference = "INFERENCE"
    case repositoryRead = "REPOSITORY_READ"
    case repositoryWrite = "REPOSITORY_WRITE"
    case shellExecution = "SHELL_EXECUTION"
    case gitOperations = "GIT_OPERATIONS"
    case buildExecution = "BUILD_EXECUTION"
    case testExecution = "TEST_EXECUTION"
    case browserAutomation = "BROWSER_AUTOMATION"
    case artifactGeneration = "ARTIFACT_GENERATION"

    /// Capabilities that mutate state or execute build/test/shell/git operations and therefore
    /// cannot be claimed by an inference-only model without verified tool-harness backing.
    public var requiresExecutionHarness: Bool {
        switch self {
        case .repositoryWrite, .shellExecution, .gitOperations, .buildExecution, .testExecution:
            return true
        case .inference, .repositoryRead, .browserAutomation, .artifactGeneration:
            return false
        }
    }
}

/// Lifecycle states for runtime activation and readiness reporting.
public enum RuntimeActivationLifecycleState: String, Codable, Sendable, CaseIterable {
    case installed = "INSTALLED"
    case configured = "CONFIGURED"
    case enabled = "ENABLED"
    case available = "AVAILABLE"
    case selected = "SELECTED"
    case executing = "EXECUTING"
    case verified = "VERIFIED"
    case disabled = "DISABLED"
    case degraded = "DEGRADED"
}

/// Describes a runtime's activation state and capability pairing for validation.
public struct RuntimeActivationDescriptor: Codable, Sendable, Equatable {
    public let runtimeID: String
    public let isEnabled: Bool
    public let reportedState: RuntimeActivationLifecycleState
    public let nativeCapabilities: Set<RequiredExecutionCapability>
    public let claimedCapabilities: Set<RequiredExecutionCapability>
    public let pairedViaDeepSeekHarness: Bool
    public let verifiedRemoteToolCapabilities: Set<RequiredExecutionCapability>

    public init(
        runtimeID: String,
        isEnabled: Bool,
        reportedState: RuntimeActivationLifecycleState,
        nativeCapabilities: Set<RequiredExecutionCapability>,
        claimedCapabilities: Set<RequiredExecutionCapability>,
        pairedViaDeepSeekHarness: Bool = false,
        verifiedRemoteToolCapabilities: Set<RequiredExecutionCapability> = []
    ) {
        self.runtimeID = runtimeID
        self.isEnabled = isEnabled
        self.reportedState = reportedState
        self.nativeCapabilities = nativeCapabilities
        self.claimedCapabilities = claimedCapabilities
        self.pairedViaDeepSeekHarness = pairedViaDeepSeekHarness
        self.verifiedRemoteToolCapabilities = verifiedRemoteToolCapabilities
    }
}

/// Result of validating a runtime's activation state and capability claims.
public struct RuntimeActivationValidationResult: Codable, Sendable, Equatable {
    public let isValid: Bool
    public let effectiveState: RuntimeActivationLifecycleState
    public let violations: [String]

    public init(
        isValid: Bool,
        effectiveState: RuntimeActivationLifecycleState,
        violations: [String]
    ) {
        self.isValid = isValid
        self.effectiveState = effectiveState
        self.violations = violations
    }
}

/// Validates runtime activation lifecycle invariants:
/// - Disabled runtimes can never be reported as `VERIFIED`.
/// - Inference-only models cannot claim repository mutation, git, shell, build, or test execution
///   unless paired with verified remote tools via DeepSeek Harness.
public enum RuntimeActivationValidator {
    public static func validate(_ descriptor: RuntimeActivationDescriptor) -> RuntimeActivationValidationResult {
        var violations: [String] = []
        var effectiveState = descriptor.reportedState

        if !descriptor.isEnabled {
            if descriptor.reportedState == .verified {
                violations.append(
                    "Disabled runtime '\(descriptor.runtimeID)' cannot be reported as VERIFIED."
                )
            }
            effectiveState = .disabled
        }

        let isInferenceOnly = descriptor.nativeCapabilities == [.inference] || descriptor.nativeCapabilities.isEmpty
        let harnessBackedCapabilities = descriptor.pairedViaDeepSeekHarness
            ? descriptor.verifiedRemoteToolCapabilities
            : []

        for capability in descriptor.claimedCapabilities where capability.requiresExecutionHarness {
            let hasNative = descriptor.nativeCapabilities.contains(capability)
            let hasVerifiedHarness = descriptor.pairedViaDeepSeekHarness && harnessBackedCapabilities.contains(capability)

            if isInferenceOnly && !hasVerifiedHarness {
                violations.append(
                    "Inference-only runtime '\(descriptor.runtimeID)' cannot claim \(capability.rawValue) without verified remote tools via DeepSeek Harness."
                )
            } else if !hasNative && !hasVerifiedHarness {
                violations.append(
                    "Runtime '\(descriptor.runtimeID)' claims \(capability.rawValue) without native support or verified DeepSeek Harness remote tool backing."
                )
            }
        }

        return RuntimeActivationValidationResult(
            isValid: violations.isEmpty,
            effectiveState: effectiveState,
            violations: violations
        )
    }
}

// MARK: - §7 Immutable Task Execution Context & Project ID Canonicalizer

/// Canonicalizes project UUIDs so matching UUIDs always produce the exact same canonical project ID.
public enum ProjectIDCanonicalizer {
    public static func canonicalProjectID(for projectUUID: String) -> String {
        let trimmed = projectUUID.trimmingCharacters(in: .whitespacesAndNewlines)
        if let parsed = UUID(uuidString: trimmed) {
            return parsed.uuidString.lowercased()
        }
        return trimmed.lowercased()
    }
}

/// Immutable execution context bound to a specific task revision and workspace lease.
public struct ImmutableTaskExecutionContext: Codable, Sendable, Equatable {
    public let projectUUID: String
    public let repositoryIdentity: String
    public let remoteWorkspacePath: String
    public let branch: String
    public let baseCommit: String
    public let executionID: String
    public let objectiveID: String
    public let taskID: String
    public let revisionID: String
    public let contextHash: String
    public let leaseFence: Int

    enum CodingKeys: String, CodingKey {
        case projectUUID = "project_uuid"
        case repositoryIdentity = "repository_identity"
        case remoteWorkspacePath = "remote_workspace_path"
        case branch = "branch"
        case baseCommit = "base_commit"
        case executionID = "execution_id"
        case objectiveID = "objective_id"
        case taskID = "task_id"
        case revisionID = "revision_id"
        case contextHash = "context_hash"
        case leaseFence = "lease_fence"
    }

    public init(
        projectUUID: String,
        repositoryIdentity: String,
        remoteWorkspacePath: String,
        branch: String,
        baseCommit: String,
        executionID: String,
        objectiveID: String,
        taskID: String,
        revisionID: String,
        contextHash: String? = nil,
        leaseFence: Int
    ) {
        let canonicalProjectUUID = ProjectIDCanonicalizer.canonicalProjectID(for: projectUUID)
        self.projectUUID = canonicalProjectUUID
        self.repositoryIdentity = repositoryIdentity
        self.remoteWorkspacePath = remoteWorkspacePath
        self.branch = branch
        self.baseCommit = baseCommit
        self.executionID = executionID
        self.objectiveID = objectiveID
        self.taskID = taskID
        self.revisionID = revisionID
        self.leaseFence = leaseFence
        self.contextHash = contextHash ?? Self.computeContextHash(
            projectUUID: canonicalProjectUUID,
            repositoryIdentity: repositoryIdentity,
            remoteWorkspacePath: remoteWorkspacePath,
            branch: branch,
            baseCommit: baseCommit,
            executionID: executionID,
            objectiveID: objectiveID,
            taskID: taskID,
            revisionID: revisionID,
            leaseFence: leaseFence
        )
    }

    public var canonicalProjectID: String {
        ProjectIDCanonicalizer.canonicalProjectID(for: projectUUID)
    }

    public var isContextHashValid: Bool {
        let expected = Self.computeContextHash(
            projectUUID: projectUUID,
            repositoryIdentity: repositoryIdentity,
            remoteWorkspacePath: remoteWorkspacePath,
            branch: branch,
            baseCommit: baseCommit,
            executionID: executionID,
            objectiveID: objectiveID,
            taskID: taskID,
            revisionID: revisionID,
            leaseFence: leaseFence
        )
        return contextHash == expected
    }

    public static func computeContextHash(
        projectUUID: String,
        repositoryIdentity: String,
        remoteWorkspacePath: String,
        branch: String,
        baseCommit: String,
        executionID: String,
        objectiveID: String,
        taskID: String,
        revisionID: String,
        leaseFence: Int
    ) -> String {
        let canonical = [
            ProjectIDCanonicalizer.canonicalProjectID(for: projectUUID),
            repositoryIdentity,
            remoteWorkspacePath,
            branch,
            baseCommit,
            executionID,
            objectiveID,
            taskID,
            revisionID,
            String(leaseFence),
        ].joined(separator: "|")
        let digest = SHA256.hash(data: Data(canonical.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - §9 Source Range Delivery & Verification

/// Tracks requested vs delivered line ranges, file/commit hashes, truncation, and context utilization.
public struct SourceRangeDeliveryRecord: Codable, Sendable, Equatable {
    public let filePath: String
    public let requestedStartLine: Int
    public let requestedEndLine: Int
    public let deliveredStartLine: Int
    public let deliveredEndLine: Int
    public let fileSHA256: String
    public let commitSHA: String
    public let isTruncated: Bool
    public let contextWindowUtilization: Double

    public init(
        filePath: String,
        requestedStartLine: Int,
        requestedEndLine: Int,
        deliveredStartLine: Int,
        deliveredEndLine: Int,
        fileSHA256: String,
        commitSHA: String,
        isTruncated: Bool,
        contextWindowUtilization: Double
    ) {
        self.filePath = filePath
        self.requestedStartLine = requestedStartLine
        self.requestedEndLine = requestedEndLine
        self.deliveredStartLine = deliveredStartLine
        self.deliveredEndLine = deliveredEndLine
        self.fileSHA256 = fileSHA256
        self.commitSHA = commitSHA
        self.isTruncated = isTruncated
        self.contextWindowUtilization = min(1.0, max(0.0, contextWindowUtilization))
    }

    /// True only when the full requested range was delivered without truncation and with valid hashes.
    public var isFullyInspected: Bool {
        guard !isTruncated else { return false }
        guard requestedStartLine >= 1, requestedEndLine >= requestedStartLine else { return false }
        guard deliveredStartLine >= 1, deliveredEndLine >= deliveredStartLine else { return false }
        guard deliveredStartLine <= requestedStartLine, deliveredEndLine >= requestedEndLine else { return false }
        guard !fileSHA256.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard !commitSHA.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return true
    }
}

/// Targeted line range request emitted when delivered source context is incomplete or truncated.
public struct SourceRangeRequest: Codable, Sendable, Equatable {
    public let filePath: String
    public let startLine: Int
    public let endLine: Int

    public init(filePath: String, startLine: Int, endLine: Int) {
        self.filePath = filePath
        self.startLine = startLine
        self.endLine = endLine
    }
}

/// Delivery status emitted by `SourceDeliveryVerifier`. Never emits `NO_DEFECTS_FOUND` for partial excerpts.
public enum SourceDeliveryStatus: String, Codable, Sendable, Equatable {
    case fullyDelivered = "FULLY_DELIVERED"
    case insufficientContext = "INSUFFICIENT_CONTEXT"
}

/// Verification result for one or more `SourceRangeDeliveryRecord` entries.
public struct SourceDeliveryVerificationResult: Codable, Sendable, Equatable {
    public let status: SourceDeliveryStatus
    public let isFullyInspected: Bool
    public let missingRanges: [SourceRangeRequest]
    public let reasons: [String]

    public init(
        status: SourceDeliveryStatus,
        isFullyInspected: Bool,
        missingRanges: [SourceRangeRequest],
        reasons: [String]
    ) {
        self.status = status
        self.isFullyInspected = isFullyInspected
        self.missingRanges = missingRanges
        self.reasons = reasons
    }
}

/// Verifies that requested source line ranges were delivered completely without truncation.
public enum SourceDeliveryVerifier {
    public static func verify(_ record: SourceRangeDeliveryRecord) -> SourceDeliveryVerificationResult {
        verify([record])
    }

    public static func verify(_ records: [SourceRangeDeliveryRecord]) -> SourceDeliveryVerificationResult {
        guard !records.isEmpty else {
            return SourceDeliveryVerificationResult(
                status: .insufficientContext,
                isFullyInspected: false,
                missingRanges: [],
                reasons: ["No source delivery records were provided."]
            )
        }

        var missingRanges: [SourceRangeRequest] = []
        var reasons: [String] = []

        for record in records {
            if record.fileSHA256.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                reasons.append("Missing file SHA-256 for '\(record.filePath)'.")
            }
            if record.commitSHA.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                reasons.append("Missing commit SHA for '\(record.filePath)'.")
            }

            if record.isTruncated {
                reasons.append("Delivered excerpt for '\(record.filePath)' was truncated.")
            }

            let hasValidRange = record.requestedStartLine >= 1 && record.requestedEndLine >= record.requestedStartLine
            if !hasValidRange {
                reasons.append("Invalid requested line range \(record.requestedStartLine)-\(record.requestedEndLine) for '\(record.filePath)'.")
                continue
            }

            if record.deliveredEndLine < record.deliveredStartLine || record.deliveredStartLine < 1 {
                missingRanges.append(
                    SourceRangeRequest(
                        filePath: record.filePath,
                        startLine: record.requestedStartLine,
                        endLine: record.requestedEndLine
                    )
                )
                reasons.append("No valid delivered lines for '\(record.filePath)' (\(record.requestedStartLine)-\(record.requestedEndLine)).")
                continue
            }

            if record.deliveredStartLine > record.requestedStartLine {
                let gapEnd = min(record.requestedEndLine, record.deliveredStartLine - 1)
                if record.requestedStartLine <= gapEnd {
                    missingRanges.append(
                        SourceRangeRequest(
                            filePath: record.filePath,
                            startLine: record.requestedStartLine,
                            endLine: gapEnd
                        )
                    )
                    reasons.append("Missing leading lines \(record.requestedStartLine)-\(gapEnd) in '\(record.filePath)'.")
                }
            }

            if record.deliveredEndLine < record.requestedEndLine {
                let gapStart = max(record.requestedStartLine, record.deliveredEndLine + 1)
                if gapStart <= record.requestedEndLine {
                    missingRanges.append(
                        SourceRangeRequest(
                            filePath: record.filePath,
                            startLine: gapStart,
                            endLine: record.requestedEndLine
                        )
                    )
                    reasons.append("Missing trailing lines \(gapStart)-\(record.requestedEndLine) in '\(record.filePath)'.")
                }
            } else if record.isTruncated && missingRanges.isEmpty {
                missingRanges.append(
                    SourceRangeRequest(
                        filePath: record.filePath,
                        startLine: record.requestedStartLine,
                        endLine: record.requestedEndLine
                    )
                )
            }
        }

        let allFullyInspected = reasons.isEmpty && missingRanges.isEmpty && records.allSatisfy(\.isFullyInspected)
        return SourceDeliveryVerificationResult(
            status: allFullyInspected ? .fullyDelivered : .insufficientContext,
            isFullyInspected: allFullyInspected,
            missingRanges: missingRanges,
            reasons: reasons
        )
    }
}

// MARK: - §10 Intent-Specific Evidence Contracts

/// Execution intents with distinct verification evidence contracts.
public enum ExecutionEvidenceIntent: String, Codable, Sendable, CaseIterable {
    case review = "REVIEW"
    case implement = "IMPLEMENT"
    case verify = "VERIFY"
}

/// Evidence payload for `REVIEW` intents.
public struct ReviewEvidencePayload: Codable, Sendable, Equatable {
    public let inspectedFiles: [SourceRangeDeliveryRecord]
    public let findings: [String]
    public let defectFreeClaimed: Bool

    public init(
        inspectedFiles: [SourceRangeDeliveryRecord],
        findings: [String] = [],
        defectFreeClaimed: Bool = false
    ) {
        self.inspectedFiles = inspectedFiles
        self.findings = findings
        self.defectFreeClaimed = defectFreeClaimed
    }
}

/// Evidence payload for `IMPLEMENT` intents.
public struct ImplementEvidencePayload: Codable, Sendable, Equatable {
    public let baselineCommit: String
    public let verifiedTaskIDs: [String]
    public let appliedDiff: String?
    public let changedFileHashes: [String: String]
    public let testExecutionRecorded: Bool
    public let testPassed: Bool
    public let acceptanceComparisonSummary: String
    public let verifiedNoChangeProof: String?

    public init(
        baselineCommit: String,
        verifiedTaskIDs: [String],
        appliedDiff: String? = nil,
        changedFileHashes: [String: String] = [:],
        testExecutionRecorded: Bool,
        testPassed: Bool,
        acceptanceComparisonSummary: String,
        verifiedNoChangeProof: String? = nil
    ) {
        self.baselineCommit = baselineCommit
        self.verifiedTaskIDs = verifiedTaskIDs
        self.appliedDiff = appliedDiff
        self.changedFileHashes = changedFileHashes
        self.testExecutionRecorded = testExecutionRecorded
        self.testPassed = testPassed
        self.acceptanceComparisonSummary = acceptanceComparisonSummary
        self.verifiedNoChangeProof = verifiedNoChangeProof
    }
}

/// Evidence payload for `VERIFY` intents.
public struct VerifyEvidencePayload: Codable, Sendable, Equatable {
    public let commandsExecuted: [String]
    public let exitCodes: [Int]
    public let testResultsSummary: String
    public let testPassed: Bool
    public let artifactIdentity: String

    public init(
        commandsExecuted: [String],
        exitCodes: [Int],
        testResultsSummary: String,
        testPassed: Bool,
        artifactIdentity: String
    ) {
        self.commandsExecuted = commandsExecuted
        self.exitCodes = exitCodes
        self.testResultsSummary = testResultsSummary
        self.testPassed = testPassed
        self.artifactIdentity = artifactIdentity
    }
}

/// Outcome of validating an intent-specific evidence payload.
public struct IntentEvidenceValidationResult: Codable, Sendable, Equatable {
    public let intent: ExecutionEvidenceIntent
    public let isValid: Bool
    public let missingRequirements: [String]
    public let violations: [String]

    public init(
        intent: ExecutionEvidenceIntent,
        isValid: Bool,
        missingRequirements: [String],
        violations: [String]
    ) {
        self.intent = intent
        self.isValid = isValid
        self.missingRequirements = missingRequirements
        self.violations = violations
    }
}

/// Enforces distinct evidence contracts for `REVIEW`, `IMPLEMENT`, and `VERIFY`.
public enum IntentSpecificEvidenceValidator {
    public static func validateReview(_ payload: ReviewEvidencePayload) -> IntentEvidenceValidationResult {
        var missing: [String] = []
        var violations: [String] = []

        let delivery = SourceDeliveryVerifier.verify(payload.inspectedFiles)
        if payload.inspectedFiles.isEmpty {
            missing.append("inspectedFiles")
        }
        if !delivery.isFullyInspected {
            if payload.defectFreeClaimed {
                violations.append(
                    "Cannot claim defect-free review under \(delivery.status.rawValue): \(delivery.reasons.joined(separator: " "))"
                )
            } else {
                missing.append("complete source range delivery (\(delivery.status.rawValue))")
            }
        }

        return IntentEvidenceValidationResult(
            intent: .review,
            isValid: missing.isEmpty && violations.isEmpty,
            missingRequirements: missing,
            violations: violations
        )
    }

    public static func validateImplement(_ payload: ImplementEvidencePayload) -> IntentEvidenceValidationResult {
        var missing: [String] = []
        var violations: [String] = []

        if payload.baselineCommit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            missing.append("baselineCommit")
        }
        if payload.verifiedTaskIDs.isEmpty {
            missing.append("verifiedTaskIDs")
        }

        let hasDiff = !(payload.appliedDiff?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let hasChangedHashes = !payload.changedFileHashes.isEmpty
        let hasNoChangeProof = !(payload.verifiedNoChangeProof?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)

        if !hasNoChangeProof && (!hasDiff || !hasChangedHashes) {
            if !hasDiff { missing.append("appliedDiff (or verifiedNoChangeProof)") }
            if !hasChangedHashes { missing.append("changedFileHashes (or verifiedNoChangeProof)") }
        }

        if !payload.testExecutionRecorded {
            missing.append("testExecutionRecorded")
        } else if !payload.testPassed {
            violations.append("Implementation tests did not pass.")
        }

        if payload.acceptanceComparisonSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            missing.append("acceptanceComparisonSummary")
        }

        return IntentEvidenceValidationResult(
            intent: .implement,
            isValid: missing.isEmpty && violations.isEmpty,
            missingRequirements: missing,
            violations: violations
        )
    }

    public static func validateVerify(_ payload: VerifyEvidencePayload) -> IntentEvidenceValidationResult {
        var missing: [String] = []
        var violations: [String] = []

        if payload.commandsExecuted.isEmpty {
            missing.append("commandsExecuted")
        }
        if payload.exitCodes.isEmpty {
            missing.append("exitCodes")
        } else if payload.exitCodes.count != payload.commandsExecuted.count {
            violations.append("exitCodes count (\(payload.exitCodes.count)) does not match commandsExecuted count (\(payload.commandsExecuted.count)).")
        } else if payload.exitCodes.contains(where: { $0 != 0 }) {
            violations.append("One or more verification commands exited with a non-zero status.")
        }

        if payload.testResultsSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            missing.append("testResultsSummary")
        }
        if !payload.testPassed {
            violations.append("Verification test suite did not pass.")
        }
        if payload.artifactIdentity.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            missing.append("artifactIdentity")
        }

        return IntentEvidenceValidationResult(
            intent: .verify,
            isValid: missing.isEmpty && violations.isEmpty,
            missingRequirements: missing,
            violations: violations
        )
    }
}

// MARK: - §11 Typed Critic Verdict & Deterministic Contradiction Validator

/// Recommended next action emitted by the typed critic.
public enum CriticRecommendedAction: String, Codable, Sendable, CaseIterable {
    case complete = "COMPLETE"
    case remediate = "REMEDIATE"
    case requestContext = "REQUEST_CONTEXT"
    case retryStage = "RETRY_STAGE"
    case switchWorker = "SWITCH_WORKER"
    case replan = "REPLAN"
    case block = "BLOCK"
}

/// Objective satisfaction status in a critic verdict.
public enum CriticObjectiveStatus: String, Codable, Sendable, CaseIterable {
    case satisfied = "SATISFIED"
    case partial = "PARTIAL"
    case unsatisfied = "UNSATISFIED"
    case blocked = "BLOCKED"
}

/// Artifact verification status in a critic verdict.
public enum CriticArtifactStatus: String, Codable, Sendable, CaseIterable {
    case verified = "VERIFIED"
    case incomplete = "INCOMPLETE"
    case invalid = "INVALID"
    case missing = "MISSING"
}

/// Execution outcome status in a critic verdict.
public enum CriticExecutionStatus: String, Codable, Sendable, CaseIterable {
    case succeeded = "SUCCEEDED"
    case partial = "PARTIAL"
    case failed = "FAILED"
    case aborted = "ABORTED"
}

/// Evidence sufficiency status in a critic verdict.
public enum CriticEvidenceStatus: String, Codable, Sendable, CaseIterable {
    case complete = "COMPLETE"
    case insufficient = "INSUFFICIENT"
    case contradictory = "CONTRADICTORY"
    case missing = "MISSING"
}

/// Typed 10-field critic verdict contract.
public struct TypedCriticVerdict: Codable, Sendable, Equatable {
    public let objectiveStatus: CriticObjectiveStatus
    public let artifactStatus: CriticArtifactStatus
    public let executionStatus: CriticExecutionStatus
    public let evidenceStatus: CriticEvidenceStatus
    public let satisfiedCriteria: [String]
    public let outstandingCriteria: [String]
    public let blockingConditions: [String]
    public let unsupportedClaims: [String]
    public let remediationTasks: [String]
    public let nextAction: CriticRecommendedAction

    enum CodingKeys: String, CodingKey {
        case objectiveStatus = "objective_status"
        case artifactStatus = "artifact_status"
        case executionStatus = "execution_status"
        case evidenceStatus = "evidence_status"
        case satisfiedCriteria = "satisfied_criteria"
        case outstandingCriteria = "outstanding_criteria"
        case blockingConditions = "blocking_conditions"
        case unsupportedClaims = "unsupported_claims"
        case remediationTasks = "remediation_tasks"
        case nextAction = "next_action"
    }

    public init(
        objectiveStatus: CriticObjectiveStatus,
        artifactStatus: CriticArtifactStatus,
        executionStatus: CriticExecutionStatus,
        evidenceStatus: CriticEvidenceStatus,
        satisfiedCriteria: [String],
        outstandingCriteria: [String],
        blockingConditions: [String],
        unsupportedClaims: [String],
        remediationTasks: [String],
        nextAction: CriticRecommendedAction
    ) {
        self.objectiveStatus = objectiveStatus
        self.artifactStatus = artifactStatus
        self.executionStatus = executionStatus
        self.evidenceStatus = evidenceStatus
        self.satisfiedCriteria = satisfiedCriteria
        self.outstandingCriteria = outstandingCriteria
        self.blockingConditions = blockingConditions
        self.unsupportedClaims = unsupportedClaims
        self.remediationTasks = remediationTasks
        self.nextAction = nextAction
    }
}

/// Result of deterministic validation on a `TypedCriticVerdict`.
public struct CriticVerdictValidationResult: Codable, Sendable, Equatable {
    public let isValid: Bool
    public let contradictions: [String]

    public init(isValid: Bool, contradictions: [String]) {
        self.isValid = isValid
        self.contradictions = contradictions
    }
}

/// Deterministic validator that rejects contradictory `COMPLETE` verdicts.
public enum CriticVerdictValidator {
    public static func validate(_ verdict: TypedCriticVerdict) -> CriticVerdictValidationResult {
        var contradictions: [String] = []

        if verdict.nextAction == .complete {
            if verdict.objectiveStatus != .satisfied {
                contradictions.append("COMPLETE verdict requires objective_status == SATISFIED, found \(verdict.objectiveStatus.rawValue).")
            }
            if verdict.artifactStatus != .verified {
                contradictions.append("COMPLETE verdict requires artifact_status == VERIFIED, found \(verdict.artifactStatus.rawValue).")
            }
            if verdict.executionStatus != .succeeded {
                contradictions.append("COMPLETE verdict requires execution_status == SUCCEEDED, found \(verdict.executionStatus.rawValue).")
            }
            if verdict.evidenceStatus != .complete {
                contradictions.append("COMPLETE verdict requires evidence_status == COMPLETE, found \(verdict.evidenceStatus.rawValue).")
            }
            if !verdict.outstandingCriteria.isEmpty {
                contradictions.append("COMPLETE verdict cannot have outstanding_criteria (\(verdict.outstandingCriteria.count) remaining).")
            }
            if !verdict.blockingConditions.isEmpty {
                contradictions.append("COMPLETE verdict cannot have blocking_conditions (\(verdict.blockingConditions.count) present).")
            }
            if !verdict.unsupportedClaims.isEmpty {
                contradictions.append("COMPLETE verdict cannot have unsupported_claims (\(verdict.unsupportedClaims.count) present).")
            }
            if !verdict.remediationTasks.isEmpty {
                contradictions.append("COMPLETE verdict cannot have remediation_tasks (\(verdict.remediationTasks.count) pending).")
            }
        }

        return CriticVerdictValidationResult(
            isValid: contradictions.isEmpty,
            contradictions: contradictions
        )
    }
}

// MARK: - §12 & §13 Canonical Execution Counter Ledger

/// Lifecycle state for an individual revision tracked by `CanonicalExecutionCounterLedger`.
public enum RevisionExecutionState: String, Codable, Sendable, Equatable {
    case executing = "EXECUTING"
    case completed = "COMPLETED"
    case failed = "FAILED"
    case cancelled = "CANCELLED"
    case swept = "SWEPT"
}

/// Terminal state for sweeping dangling executing revisions.
public enum LedgerTerminalState: String, Codable, Sendable, Equatable {
    case completed = "COMPLETED"
    case failed = "FAILED"
    case cancelled = "CANCELLED"
}

/// Result of attempting to authorize a new objective iteration.
public enum IterationAuthorizationResult: Sendable, Equatable {
    case authorized(iteration: Int)
    case deniedHardCap(maxIterations: Int)
    case blockedDuplicatePrompt(promptHash: String)
}

/// Immutable snapshot of all counters in `CanonicalExecutionCounterLedger`.
public struct ExecutionCounterLedgerSnapshot: Codable, Sendable, Equatable {
    public let maxIterations: Int
    public let objectiveIterations: Int
    public let promptRevisions: Int
    public let executionAttempts: Int
    public let workerAttempts: Int
    public let providerFallbacks: Int
    public let stageRetries: Int
    public let recoveryAttempts: Int
    public let duplicateResponses: Int
    public let tokens: Int
    public let monetaryCostUSD: Double
    public let wallClockSeconds: Double
    public let executingRevisionIDs: [String]
}

/// Reconciliation report checking counter invariants across retries, fallbacks, and iterations.
public struct CounterReconciliationReport: Codable, Sendable, Equatable {
    public let isConsistent: Bool
    public let totalRetryAndFallbackEvents: Int
    public let anomalies: [String]
}

/// Thread-safe canonical ledger of separate execution counters, hard iteration caps,
/// duplicate prompt revision blocking, and terminal revision sweeping.
public actor CanonicalExecutionCounterLedger {
    public let maxIterations: Int

    public private(set) var objectiveIterations: Int = 0
    public private(set) var promptRevisions: Int = 0
    public private(set) var executionAttempts: Int = 0
    public private(set) var workerAttempts: Int = 0
    public private(set) var providerFallbacks: Int = 0
    public private(set) var stageRetries: Int = 0
    public private(set) var recoveryAttempts: Int = 0
    public private(set) var duplicateResponses: Int = 0
    public private(set) var tokens: Int = 0
    public private(set) var monetaryCostUSD: Double = 0
    public private(set) var wallClockSeconds: Double = 0

    private var seenPromptHashes: Set<String> = []
    private var revisionStates: [String: RevisionExecutionState] = [:]

    public init(maxIterations: Int = 8) {
        self.maxIterations = max(1, maxIterations)
    }

    /// Authorizes the next objective iteration if under `maxIterations` and the prompt revision
    /// is not a duplicate of a previously authorized revision.
    public func authorizeNextIteration(
        revisionID: String,
        promptHash: String
    ) -> IterationAuthorizationResult {
        if objectiveIterations >= maxIterations {
            return .deniedHardCap(maxIterations: maxIterations)
        }

        let normalizedHash = promptHash.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if seenPromptHashes.contains(normalizedHash) {
            duplicateResponses += 1
            return .blockedDuplicatePrompt(promptHash: normalizedHash)
        }

        seenPromptHashes.insert(normalizedHash)
        objectiveIterations += 1
        promptRevisions += 1
        revisionStates[revisionID] = .executing
        return .authorized(iteration: objectiveIterations)
    }

    public func recordExecutionAttempt(revisionID: String) {
        executionAttempts += 1
        if revisionStates[revisionID] == nil {
            revisionStates[revisionID] = .executing
        }
    }

    public func recordWorkerAttempt() {
        workerAttempts += 1
    }

    public func recordProviderFallback() {
        providerFallbacks += 1
    }

    public func recordStageRetry() {
        stageRetries += 1
    }

    public func recordRecoveryAttempt() {
        recoveryAttempts += 1
    }

    public func recordDuplicateResponse() {
        duplicateResponses += 1
    }

    public func recordUsage(tokens: Int, monetaryCostUSD: Double, wallClockSeconds: Double) {
        self.tokens += max(0, tokens)
        self.monetaryCostUSD += max(0.0, monetaryCostUSD)
        self.wallClockSeconds += max(0.0, wallClockSeconds)
    }

    public func markRevision(_ revisionID: String, state: RevisionExecutionState) {
        revisionStates[revisionID] = state
    }

    /// Sweeps any revisions still marked `EXECUTING` when the run reaches a terminal state.
    @discardableResult
    public func sweepExecutingRevisions(on terminalState: LedgerTerminalState) -> [String] {
        var swept: [String] = []
        for (revisionID, state) in revisionStates where state == .executing {
            revisionStates[revisionID] = .swept
            swept.append(revisionID)
        }
        return swept.sorted()
    }

    /// Reconciles fallback, retry, and iteration invariants.
    public func reconcile() -> CounterReconciliationReport {
        var anomalies: [String] = []

        if objectiveIterations > maxIterations {
            anomalies.append("objectiveIterations (\(objectiveIterations)) exceeded maxIterations (\(maxIterations)).")
        }
        if executionAttempts > 0 && workerAttempts == 0 {
            anomalies.append("executionAttempts (\(executionAttempts)) recorded without any workerAttempts.")
        }
        let totalRetryAndFallbackEvents = providerFallbacks + stageRetries + recoveryAttempts
        if totalRetryAndFallbackEvents > 0 && executionAttempts == 0 && workerAttempts == 0 {
            anomalies.append("Fallback/retry events (\(totalRetryAndFallbackEvents)) recorded without any execution or worker attempts.")
        }

        return CounterReconciliationReport(
            isConsistent: anomalies.isEmpty,
            totalRetryAndFallbackEvents: totalRetryAndFallbackEvents,
            anomalies: anomalies
        )
    }

    public func snapshot() -> ExecutionCounterLedgerSnapshot {
        let executing = revisionStates
            .filter { $0.value == .executing }
            .map(\.key)
            .sorted()

        return ExecutionCounterLedgerSnapshot(
            maxIterations: maxIterations,
            objectiveIterations: objectiveIterations,
            promptRevisions: promptRevisions,
            executionAttempts: executionAttempts,
            workerAttempts: workerAttempts,
            providerFallbacks: providerFallbacks,
            stageRetries: stageRetries,
            recoveryAttempts: recoveryAttempts,
            duplicateResponses: duplicateResponses,
            tokens: tokens,
            monetaryCostUSD: monetaryCostUSD,
            wallClockSeconds: wallClockSeconds,
            executingRevisionIDs: executing
        )
    }
}
