import Foundation

// MARK: - 1. Triggers & Delivery Status

public enum ExecutionDiagnosticTrigger: String, Codable, Sendable, CaseIterable {
    case executionFailed = "execution_failed"
    case preflightFailed = "preflight_failed"
    case invalidProjectContext = "invalid_project_context"
    case criticBlockedResult = "critic_blocked_result"
    case workerUnavailable = "worker_unavailable"
    case modelTimedOut = "model_timed_out"
    case repeatedRetries = "repeated_retries"
    case verificationContradictsEvidence = "verification_contradicts_evidence"
    case applicationCrashed = "application_crashed"
    case executionStalled = "execution_stalled"
    case manualUserRequest = "manual_user_request"
}

public enum TelemetryDeliveryStatus: String, Codable, Sendable, CaseIterable {
    case storedLocally = "Stored locally"
    case pendingUpload = "Pending upload"
    case queued = "QUEUED"
    case delivered = "DELIVERED"
    case uploaded = "Uploaded"
    case acknowledged = "ACKNOWLEDGED"
    case uploadFailed = "Upload failed"
    case deliveryFailed = "DELIVERY_FAILED"
    case uploadDisabled = "Upload disabled"

    public var canonicalState: String {
        switch self {
        case .storedLocally: return "STORED_LOCALLY"
        case .pendingUpload, .queued: return "QUEUED"
        case .delivered: return "DELIVERED"
        case .uploaded, .acknowledged: return "ACKNOWLEDGED"
        case .uploadFailed, .deliveryFailed: return "DELIVERY_FAILED"
        case .uploadDisabled: return "UPLOAD_DISABLED"
        }
    }
}

// MARK: - 2. Report Sections

/// Single source of the running build's identity. Never substitutes a hard-coded version.
public enum FleetBuildInfo {
    public static func value(_ key: String, in info: [String: Any]? = Bundle.main.infoDictionary) -> String {
        guard let text = info?[key] as? String, !text.isEmpty else { return "unknown" }
        return text
    }
    public static var version: String { value("CFBundleShortVersionString") }
    public static var buildNumber: String { value("CFBundleVersion") }
    public static var gitCommit: String { value("CFBundleGitCommit") }
}

/// Wording shared by every report surface.
public enum DiagnosticTruthLabels {
    public static let tokenScope = "recorded from successful calls only; failed and in-progress attempts are not included"
    public static let noWazirDecision = "not recorded (authority unverified)"
    public static let noSession = "not recorded"
}

public struct FleetRuntimeVersionIdentity: Codable, Sendable, Equatable {
    public var fleetVersion: String
    public var buildNumber: String
    public var gitCommitShort: String
    public var wazirVersion: String
    public var deepseekVersion: String
    public var metaHarnessAuthority: String
    public var agentHarnessRuntime: String
    public var decisionModelSummary: String
    public var versionIdentifier: String
    public var compositeAuthorityStamp: String

    public init(
        fleetVersion: String,
        buildNumber: String,
        gitCommitShort: String,
        wazirVersion: String = "0.5.0",
        deepseekVersion: String = "0.1.6-alpha.2 (ddefc45)",
        metaHarnessAuthority: String,
        agentHarnessRuntime: String,
        decisionModelSummary: String
    ) {
        self.fleetVersion = fleetVersion
        self.buildNumber = buildNumber
        self.gitCommitShort = gitCommitShort
        self.wazirVersion = wazirVersion
        self.deepseekVersion = deepseekVersion
        self.metaHarnessAuthority = metaHarnessAuthority
        self.agentHarnessRuntime = agentHarnessRuntime
        self.decisionModelSummary = decisionModelSummary
        self.versionIdentifier = "Fleet-v\(fleetVersion)-b\(buildNumber)@\(gitCommitShort)"
        self.compositeAuthorityStamp = "\(self.versionIdentifier) | Meta:\(metaHarnessAuthority) | Harness:\(agentHarnessRuntime)"
    }

    public static func current(
        featureFlags: FleetFeatureFlags = FleetFeatureFlags(),
        decisionModelSummary: String = "Unassigned"
    ) -> FleetRuntimeVersionIdentity {
        let ver = FleetBuildInfo.version
        let build = FleetBuildInfo.buildNumber
        let gitSHA = FleetBuildInfo.gitCommit
        let meta = featureFlags.wazirScheduler
            ? "Wazir-0.5.0 (Authoritative)"
            : "FleetControlPlane (Wazir-0.5.0 Shadow)"
        let harness = featureFlags.deepseekHarness
            ? "DeepSeek-ddefc45 (Cordis)"
            : "ObjectiveLoopRunner (Mediated)"
        return FleetRuntimeVersionIdentity(
            fleetVersion: ver,
            buildNumber: build,
            gitCommitShort: gitSHA,
            metaHarnessAuthority: meta,
            agentHarnessRuntime: harness,
            decisionModelSummary: decisionModelSummary
        )
    }

    public func stampCrashCode(_ baseCode: String) -> String {
        "\(baseCode) [\(compositeAuthorityStamp) | Decision:\(decisionModelSummary)]"
    }
}

public struct DiagnosticApplicationEnvironment: Codable, Sendable, Equatable {
    public var fleetVersion: String
    public var buildNumber: String
    public var operatingSystem: String
    public var architecture: String
    public var configSchemaVersion: Int
    public var enabledFeatures: [String]
    public var availableCapabilities: [String]
    public var applicationSessionID: String

    public static func current(
        sessionID: String,
        enabledFeatures: [String] = ["execution_context_v1", "preflight_10_step", "bounded_recover_context", "master_telemetry_spool"],
        availableCapabilities: [String] = ["git", "swift", "local_llm", "cloud_cli"]
    ) -> DiagnosticApplicationEnvironment {
        let ver = FleetBuildInfo.version
        let build = FleetBuildInfo.buildNumber
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x86_64"
        #endif
        return DiagnosticApplicationEnvironment(
            fleetVersion: ver,
            buildNumber: build,
            operatingSystem: os,
            architecture: arch,
            configSchemaVersion: 1,
            enabledFeatures: enabledFeatures,
            availableCapabilities: availableCapabilities,
            applicationSessionID: sessionID
        )
    }
}

public struct DiagnosticProjectContextSection: Codable, Sendable, Equatable {
    public var expectedProjectUUID: String
    public var expectedProjectID: String
    public var expectedProjectName: String
    public var expectedRepositoryPath: String
    public var actualProjectUUID: String
    public var actualProjectID: String
    public var actualProjectName: String
    public var actualRepositoryPath: String
    public var branchFingerprint: String
    public var commitFingerprint: String
    public var expectedContextHash: String
    public var actualContextHash: String
    public var projectSelectionHistory: [String]
    public var projectSwitchingEvents: [String]
    public var contextPropagationFailures: [String]
    public var failingComponent: String?
    public var isContextValid: Bool
}

public struct DiagnosticTimelineEvent: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(timestampUTC)|\(stage)|\(event)" }
    public var timestampUTC: String
    public var localTimestampWithTimezone: String
    public var stage: String
    public var event: String
    public var detail: String
}

public struct DiagnosticExecutionTimelineSection: Codable, Sendable, Equatable {
    public var executionID: String
    public var parentRunID: String?
    public var loopNumber: Int
    public var attemptNumber: Int
    public var startedAtUTC: String
    public var finishedAtUTC: String?
    public var durationSeconds: Double
    public var queueDelayMs: Double
    public var stageTransitions: [DiagnosticTimelineEvent]
    public var recoveryEvents: [String]
    public var cancellationEvents: [String]
}

public struct DiagnosticWorkerDiagnosticItem: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(stageID)|\(workerID)|\(attempt)" }
    public var stageID: String
    public var workerID: String
    public var provider: String
    public var model: String
    public var capabilityClass: String
    public var available: Bool
    public var routingDecision: String
    public var routingRationale: String
    public var latencyMs: Double
    public var tokensUsed: Int
    public var estimatedCostUSD: Double?
    public var actualCostUSD: Double?
    public var attempt: Int
    public var timedOut: Bool
    public var fallbackReason: String?

    public init(
        stageID: String,
        workerID: String,
        provider: String,
        model: String,
        capabilityClass: String,
        available: Bool,
        routingDecision: String,
        routingRationale: String,
        latencyMs: Double,
        tokensUsed: Int,
        estimatedCostUSD: Double? = nil,
        actualCostUSD: Double? = nil,
        attempt: Int = 1,
        timedOut: Bool = false,
        fallbackReason: String? = nil
    ) {
        self.stageID = stageID
        self.workerID = workerID
        self.provider = provider
        self.model = model
        self.capabilityClass = capabilityClass
        self.available = available
        self.routingDecision = routingDecision
        self.routingRationale = routingRationale
        self.latencyMs = latencyMs
        self.tokensUsed = tokensUsed
        self.estimatedCostUSD = estimatedCostUSD
        self.actualCostUSD = actualCostUSD
        self.attempt = attempt
        self.timedOut = timedOut
        self.fallbackReason = fallbackReason
    }
}

public struct DiagnosticModelResourceSection: Codable, Sendable, Equatable {
    public var workers: [DiagnosticWorkerDiagnosticItem]
    public var totalTokens: Int
    public var totalRetries: Int
    public var fallbackCount: Int
}

public struct DiagnosticEvidenceIntegritySection: Codable, Sendable, Equatable {
    public var evidenceFingerprints: [String]
    public var repositoryMismatches: [String]
    public var missingEvidence: [String]
    public var staleArtifacts: [String]
    public var cacheHits: Int
    public var cacheMisses: Int
    public var verificationContradictions: [String]
    public var expectedFindingCount: Int
    public var actualFindingCount: Int
}

public struct DiagnosticWazirDeepSeekSection: Codable, Sendable, Equatable {
    public var routingMeasurementState: InfrastructureMeasurementState
    public var routingDecisionSummary: String
    public var candidateWorkersAndModels: [String]
    public var selectedWorkerAndModel: String
    public var rejectedWorkersWithReasons: [String: String]

    public var harnessMeasurementState: InfrastructureMeasurementState
    public var harnessIdentity: String
    public var harnessBuildVersion: String
    public var availableTools: [String]
    public var toolInvocationsCount: Int
    public var toolResultsSummary: [String]

    public var leaseMeasurementState: InfrastructureMeasurementState
    public var leaseStateSummary: String
    public var leaseExpiresAtUTC: String?

    public var checkpointMeasurementState: InfrastructureMeasurementState
    public var checkpointReferenceSummary: String

    public var budgetMeasurementState: InfrastructureMeasurementState
    public var tokenBudget: Int
    public var tokensConsumed: Int
    public var timeBudgetSeconds: Double
    public var timeConsumedSeconds: Double
    public var estimatedCostUSD: Double?
    public var actualCostUSD: Double?

    public var retryPolicySummary: String
    public var retryCount: Int
    public var recoveryMeasurementState: InfrastructureMeasurementState
    public var recoverySummary: String
    public var verificationMeasurementState: InfrastructureMeasurementState
    public var verificationOutcomeSummary: String

    public init(
        routingMeasurementState: InfrastructureMeasurementState = .notMeasured,
        routingDecisionSummary: String = "NOT_MEASURED",
        candidateWorkersAndModels: [String] = [],
        selectedWorkerAndModel: String = "NOT_MEASURED",
        rejectedWorkersWithReasons: [String: String] = [:],
        harnessMeasurementState: InfrastructureMeasurementState = .notMeasured,
        harnessIdentity: String = "DeepSeekHarnessRuntimeAdapter",
        harnessBuildVersion: String = "unmeasured",
        availableTools: [String] = [],
        toolInvocationsCount: Int = 0,
        toolResultsSummary: [String] = [],
        leaseMeasurementState: InfrastructureMeasurementState = .missing,
        leaseStateSummary: String = "MISSING",
        leaseExpiresAtUTC: String? = nil,
        checkpointMeasurementState: InfrastructureMeasurementState = .missing,
        checkpointReferenceSummary: String = "MISSING",
        budgetMeasurementState: InfrastructureMeasurementState = .notMeasured,
        tokenBudget: Int = 0,
        tokensConsumed: Int = 0,
        timeBudgetSeconds: Double = 0,
        timeConsumedSeconds: Double = 0,
        estimatedCostUSD: Double? = nil,
        actualCostUSD: Double? = nil,
        retryPolicySummary: String = "bounded_max_2",
        retryCount: Int = 0,
        recoveryMeasurementState: InfrastructureMeasurementState = .notApplicable,
        recoverySummary: String = "NOT_APPLICABLE",
        verificationMeasurementState: InfrastructureMeasurementState = .notMeasured,
        verificationOutcomeSummary: String = "NOT_MEASURED"
    ) {
        self.routingMeasurementState = routingMeasurementState
        self.routingDecisionSummary = routingDecisionSummary
        self.candidateWorkersAndModels = candidateWorkersAndModels
        self.selectedWorkerAndModel = selectedWorkerAndModel
        self.rejectedWorkersWithReasons = rejectedWorkersWithReasons
        self.harnessMeasurementState = harnessMeasurementState
        self.harnessIdentity = harnessIdentity
        self.harnessBuildVersion = harnessBuildVersion
        self.availableTools = availableTools
        self.toolInvocationsCount = toolInvocationsCount
        self.toolResultsSummary = toolResultsSummary
        self.leaseMeasurementState = leaseMeasurementState
        self.leaseStateSummary = leaseStateSummary
        self.leaseExpiresAtUTC = leaseExpiresAtUTC
        self.checkpointMeasurementState = checkpointMeasurementState
        self.checkpointReferenceSummary = checkpointReferenceSummary
        self.budgetMeasurementState = budgetMeasurementState
        self.tokenBudget = tokenBudget
        self.tokensConsumed = tokensConsumed
        self.timeBudgetSeconds = timeBudgetSeconds
        self.timeConsumedSeconds = timeConsumedSeconds
        self.estimatedCostUSD = estimatedCostUSD
        self.actualCostUSD = actualCostUSD
        self.retryPolicySummary = retryPolicySummary
        self.retryCount = retryCount
        self.recoveryMeasurementState = recoveryMeasurementState
        self.recoverySummary = recoverySummary
        self.verificationMeasurementState = verificationMeasurementState
        self.verificationOutcomeSummary = verificationOutcomeSummary
    }
}

public struct DiagnosticFailureAnalysisSection: Codable, Sendable, Equatable {
    public var diagnosticTrigger: String
    public var executionFailureCode: String
    public var failureClassification: DiagnosticFailureClassificationCode
    public var failureDetectionComponent: String
    public var suspectedOriginComponent: String
    public var confirmedOriginComponent: String
    public var violatedInvariant: String
    public var observedSymptoms: [String]
    public var rootCauseHypotheses: [String]
    public var confirmedRootCause: String
    public var attributionConfidence: Double
    public var supportingEvidence: [String]
    public var recoveryEligibility: String
    public var recoveryOutcome: String

    // Legacy / convenience fields kept in sync
    public var errorCode: String
    public var errorCategory: String
    public var severity: String
    public var sanitizedStackTrace: [String]
    public var failingComponent: String
    public var failedInvariant: String
    public var relatedExecutionEvents: [String]
    /// Always explicitly labeled as a hypothesis.
    public var probableCauseHypothesis: String
    public var recoveryAction: String
    public var remediationGuidance: String

    public init(
        diagnosticTrigger: String = "manual_user_request",
        executionFailureCode: String? = nil,
        failureClassification: DiagnosticFailureClassificationCode = .rootCauseUndetermined,
        failureDetectionComponent: String? = nil,
        suspectedOriginComponent: String = "undetermined",
        confirmedOriginComponent: String = "undetermined",
        violatedInvariant: String? = nil,
        observedSymptoms: [String] = [],
        rootCauseHypotheses: [String] = [],
        confirmedRootCause: String = "undetermined",
        attributionConfidence: Double = 0.0,
        supportingEvidence: [String] = [],
        recoveryEligibility: String = "not_evaluated",
        errorCode: String,
        errorCategory: String,
        severity: String,
        sanitizedStackTrace: [String],
        failingComponent: String,
        failedInvariant: String,
        relatedExecutionEvents: [String],
        probableCauseHypothesis: String,
        recoveryAction: String,
        recoveryOutcome: String,
        remediationGuidance: String
    ) {
        self.diagnosticTrigger = diagnosticTrigger
        self.executionFailureCode = executionFailureCode ?? errorCode
        self.failureClassification = failureClassification
        self.failureDetectionComponent = failureDetectionComponent ?? failingComponent
        self.suspectedOriginComponent = suspectedOriginComponent
        self.confirmedOriginComponent = confirmedOriginComponent
        self.violatedInvariant = violatedInvariant ?? failedInvariant
        self.observedSymptoms = observedSymptoms
        self.rootCauseHypotheses = rootCauseHypotheses.isEmpty ? [probableCauseHypothesis] : rootCauseHypotheses
        self.confirmedRootCause = confirmedRootCause
        self.attributionConfidence = attributionConfidence
        self.supportingEvidence = supportingEvidence
        self.recoveryEligibility = recoveryEligibility
        self.errorCode = errorCode
        self.errorCategory = errorCategory
        self.severity = severity
        self.sanitizedStackTrace = sanitizedStackTrace
        self.failingComponent = failingComponent
        self.failedInvariant = failedInvariant
        self.relatedExecutionEvents = relatedExecutionEvents
        self.probableCauseHypothesis = probableCauseHypothesis
        self.recoveryAction = recoveryAction
        self.recoveryOutcome = recoveryOutcome
        self.remediationGuidance = remediationGuidance
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let errorCode = try c.decode(String.self, forKey: .errorCode)
        let errorCategory = try c.decode(String.self, forKey: .errorCategory)
        let severity = try c.decode(String.self, forKey: .severity)
        let stack = try c.decode([String].self, forKey: .sanitizedStackTrace)
        let failingComponent = try c.decode(String.self, forKey: .failingComponent)
        let failedInvariant = try c.decode(String.self, forKey: .failedInvariant)
        let events = try c.decode([String].self, forKey: .relatedExecutionEvents)
        let hypothesis = try c.decode(String.self, forKey: .probableCauseHypothesis)
        let recoveryAction = try c.decode(String.self, forKey: .recoveryAction)
        let recoveryOutcome = try c.decode(String.self, forKey: .recoveryOutcome)
        let remediation = try c.decode(String.self, forKey: .remediationGuidance)
        self.init(
            diagnosticTrigger: try c.decodeIfPresent(String.self, forKey: .diagnosticTrigger) ?? "manual_user_request",
            executionFailureCode: try c.decodeIfPresent(String.self, forKey: .executionFailureCode) ?? errorCode,
            failureClassification: try c.decodeIfPresent(DiagnosticFailureClassificationCode.self, forKey: .failureClassification) ?? .rootCauseUndetermined,
            failureDetectionComponent: try c.decodeIfPresent(String.self, forKey: .failureDetectionComponent) ?? failingComponent,
            suspectedOriginComponent: try c.decodeIfPresent(String.self, forKey: .suspectedOriginComponent) ?? "undetermined",
            confirmedOriginComponent: try c.decodeIfPresent(String.self, forKey: .confirmedOriginComponent) ?? "undetermined",
            violatedInvariant: try c.decodeIfPresent(String.self, forKey: .violatedInvariant) ?? failedInvariant,
            observedSymptoms: try c.decodeIfPresent([String].self, forKey: .observedSymptoms) ?? [],
            rootCauseHypotheses: try c.decodeIfPresent([String].self, forKey: .rootCauseHypotheses) ?? [hypothesis],
            confirmedRootCause: try c.decodeIfPresent(String.self, forKey: .confirmedRootCause) ?? "undetermined",
            attributionConfidence: try c.decodeIfPresent(Double.self, forKey: .attributionConfidence) ?? 0.0,
            supportingEvidence: try c.decodeIfPresent([String].self, forKey: .supportingEvidence) ?? [],
            recoveryEligibility: try c.decodeIfPresent(String.self, forKey: .recoveryEligibility) ?? "not_evaluated",
            errorCode: errorCode,
            errorCategory: errorCategory,
            severity: severity,
            sanitizedStackTrace: stack,
            failingComponent: failingComponent,
            failedInvariant: failedInvariant,
            relatedExecutionEvents: events,
            probableCauseHypothesis: hypothesis,
            recoveryAction: recoveryAction,
            recoveryOutcome: recoveryOutcome,
            remediationGuidance: remediation
        )
    }
}

public struct DiagnosticUserInteractionSection: Codable, Sendable, Equatable {
    public var activeScreen: String
    public var recentNavigationEvents: [String]
    public var projectSwitchingActions: [String]
    public var userTriggeredActions: [String]
    public var buttonActionIDs: [String]
    public var uiStateTransitions: [String]
    public var manualCancellations: [String]
    public var relevantFeatureUsage: [String]
}

// MARK: - 3. Comprehensive Diagnostic Report & Sanitized Upload Payload

public struct SanitizedExecutionDiagnosticPayload: Codable, Sendable, Equatable, Identifiable {
    public var id: String { reportID }
    public var schemaVersion: Int
    public var reportID: String
    public var installationPseudonymID: String
    public var sessionID: String
    public var executionID: String
    public var parentExecutionID: String?
    public var pseudonymousProjectID: String
    public var trigger: ExecutionDiagnosticTrigger
    public var generatedAtUTC: String
    public var fleetVersion: String
    public var osCategory: String
    public var architecture: String
    public var unifiedState: UnifiedExecutionLifecycleState
    public var errorCode: String
    public var errorCategory: String
    public var severity: String
    public var failingComponent: String
    public var failedInvariant: String
    public var contextValid: Bool
    public var recoveryAction: String
    public var recoveryOutcome: String
    public var loopNumber: Int
    public var attemptNumber: Int
    public var durationMs: Int
    public var totalTokens: Int
    public var totalRetries: Int
    public var modelCategories: [String]
    public var workerClasses: [String]
    public var findingCountDiscrepancy: Int
    public var activeScreen: String
}

public struct ExecutionDiagnosticReport: Codable, Sendable, Equatable, Identifiable {
    public var id: String { reportID }
    public var schemaVersion: Int
    public var reportID: String
    public var trigger: ExecutionDiagnosticTrigger
    public var generatedAt: Date
    public var generatedAtUTC: String
    public var isFleetSelfDiagnostic: Bool
    public var unifiedState: UnifiedExecutionLifecycleState
    public var outcomeDimensions: ExecutionOutcomeDimensions
    public var applicationEnvironment: DiagnosticApplicationEnvironment
    public var projectContext: DiagnosticProjectContextSection
    public var executionTimeline: DiagnosticExecutionTimelineSection
    public var modelAndResourceDiagnostics: DiagnosticModelResourceSection
    public var evidenceIntegrity: DiagnosticEvidenceIntegritySection
    public var failureAnalysis: DiagnosticFailureAnalysisSection
    public var userInteractionContext: DiagnosticUserInteractionSection
    public var deliveryStatus: TelemetryDeliveryStatus

    // Phase 12 Wazir / DeepSeek observability & routing fields
    public var wazirVersion: String
    public var deepseekVersion: String
    public var featureFlags: FleetFeatureFlags
    public var leaseState: String?
    public var checkpointReference: String?
    public var budgetSnapshot: String?
    public var workerInventorySnapshot: [String]
    public var candidateWorkers: [String]
    public var excludedWorkers: [String]
    public var routingDecision: String?
    public var isPrivateTask: Bool
    public var wazirDeepSeekTelemetry: DiagnosticWazirDeepSeekSection
    public var versionIdentity: FleetRuntimeVersionIdentity
    public var stampedCrashCode: String

    // §15 Intent, State Transition & Remediation Diagnostics
    public var originalUserIntent: String?
    public var effectiveExecutionIntent: String?
    public var triggeringUIAction: String?
    public var beforeAndAfterState: String?
    public var stateTransitionSequence: [String]
    public var remediationTasksCount: Int
    public var duplicateOutputFingerprints: [String]
    public var actualFailureLocation: String?
    public var latestResetDiagnosticReport: ResetDiagnosticReport?
    /// Only set from identifiers persisted on the run; nil means none was recorded.
    public var wazirDecisionID: String? = nil
    public var deepseekSessionID: String? = nil

    public init(
        schemaVersion: Int = 1,
        reportID: String,
        trigger: ExecutionDiagnosticTrigger,
        generatedAt: Date,
        generatedAtUTC: String,
        isFleetSelfDiagnostic: Bool,
        unifiedState: UnifiedExecutionLifecycleState,
        outcomeDimensions: ExecutionOutcomeDimensions,
        applicationEnvironment: DiagnosticApplicationEnvironment,
        projectContext: DiagnosticProjectContextSection,
        executionTimeline: DiagnosticExecutionTimelineSection,
        modelAndResourceDiagnostics: DiagnosticModelResourceSection,
        evidenceIntegrity: DiagnosticEvidenceIntegritySection,
        failureAnalysis: DiagnosticFailureAnalysisSection,
        userInteractionContext: DiagnosticUserInteractionSection,
        deliveryStatus: TelemetryDeliveryStatus,
        wazirVersion: String = "unknown",
        deepseekVersion: String = "unknown",
        featureFlags: FleetFeatureFlags = FleetFeatureFlags(),
        leaseState: String? = nil,
        checkpointReference: String? = nil,
        budgetSnapshot: String? = nil,
        workerInventorySnapshot: [String] = [],
        candidateWorkers: [String] = [],
        excludedWorkers: [String] = [],
        routingDecision: String? = nil,
        isPrivateTask: Bool = false,
        wazirDeepSeekTelemetry: DiagnosticWazirDeepSeekSection? = nil,
        originalUserIntent: String? = nil,
        effectiveExecutionIntent: String? = nil,
        triggeringUIAction: String? = nil,
        beforeAndAfterState: String? = nil,
        stateTransitionSequence: [String] = [],
        remediationTasksCount: Int = 0,
        duplicateOutputFingerprints: [String] = [],
        actualFailureLocation: String? = nil,
        versionIdentity: FleetRuntimeVersionIdentity? = nil,
        stampedCrashCode: String? = nil,
        latestResetDiagnosticReport: ResetDiagnosticReport? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.reportID = reportID
        self.trigger = trigger
        self.generatedAt = generatedAt
        self.generatedAtUTC = generatedAtUTC
        self.isFleetSelfDiagnostic = isFleetSelfDiagnostic
        self.unifiedState = unifiedState
        self.outcomeDimensions = outcomeDimensions
        self.applicationEnvironment = applicationEnvironment
        self.projectContext = projectContext
        self.executionTimeline = executionTimeline
        self.modelAndResourceDiagnostics = modelAndResourceDiagnostics
        self.evidenceIntegrity = evidenceIntegrity
        self.failureAnalysis = failureAnalysis
        self.userInteractionContext = userInteractionContext
        self.deliveryStatus = isPrivateTask ? .storedLocally : deliveryStatus
        self.wazirVersion = wazirVersion
        self.deepseekVersion = deepseekVersion
        self.featureFlags = featureFlags
        self.leaseState = leaseState
        self.checkpointReference = checkpointReference
        self.budgetSnapshot = budgetSnapshot
        self.workerInventorySnapshot = workerInventorySnapshot
        self.candidateWorkers = candidateWorkers
        self.excludedWorkers = excludedWorkers
        self.routingDecision = routingDecision
        self.isPrivateTask = isPrivateTask
        self.wazirDeepSeekTelemetry = wazirDeepSeekTelemetry ?? DiagnosticWazirDeepSeekSection(
            routingMeasurementState: routingDecision == nil ? .notMeasured : .verified,
            routingDecisionSummary: routingDecision ?? InfrastructureMeasurementState.notMeasured.rawValue,
            candidateWorkersAndModels: candidateWorkers,
            leaseMeasurementState: leaseState == nil ? .missing : .verified,
            leaseStateSummary: leaseState ?? InfrastructureMeasurementState.missing.rawValue,
            checkpointMeasurementState: checkpointReference == nil ? .missing : .verified,
            checkpointReferenceSummary: checkpointReference ?? InfrastructureMeasurementState.missing.rawValue,
            budgetMeasurementState: budgetSnapshot == nil ? .notMeasured : .verified
        )
        self.originalUserIntent = originalUserIntent
        self.effectiveExecutionIntent = effectiveExecutionIntent
        self.triggeringUIAction = triggeringUIAction
        self.beforeAndAfterState = beforeAndAfterState
        self.stateTransitionSequence = stateTransitionSequence
        self.remediationTasksCount = remediationTasksCount
        self.duplicateOutputFingerprints = duplicateOutputFingerprints
        self.actualFailureLocation = actualFailureLocation
        let resolvedIdentity = versionIdentity ?? FleetRuntimeVersionIdentity.current(
            featureFlags: featureFlags,
            decisionModelSummary: modelAndResourceDiagnostics.workers.first?.workerID ?? "Unassigned"
        )
        self.versionIdentity = resolvedIdentity
        self.stampedCrashCode = stampedCrashCode ?? resolvedIdentity.stampCrashCode(failureAnalysis.errorCode)
        self.latestResetDiagnosticReport = latestResetDiagnosticReport
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.reportID = try c.decode(String.self, forKey: .reportID)
        self.trigger = try c.decode(ExecutionDiagnosticTrigger.self, forKey: .trigger)
        self.generatedAt = try c.decode(Date.self, forKey: .generatedAt)
        self.generatedAtUTC = try c.decode(String.self, forKey: .generatedAtUTC)
        self.isFleetSelfDiagnostic = try c.decodeIfPresent(Bool.self, forKey: .isFleetSelfDiagnostic) ?? false
        self.unifiedState = try c.decode(UnifiedExecutionLifecycleState.self, forKey: .unifiedState)
        self.outcomeDimensions = try c.decode(ExecutionOutcomeDimensions.self, forKey: .outcomeDimensions)
        self.applicationEnvironment = try c.decode(DiagnosticApplicationEnvironment.self, forKey: .applicationEnvironment)
        self.projectContext = try c.decode(DiagnosticProjectContextSection.self, forKey: .projectContext)
        self.executionTimeline = try c.decode(DiagnosticExecutionTimelineSection.self, forKey: .executionTimeline)
        self.modelAndResourceDiagnostics = try c.decode(DiagnosticModelResourceSection.self, forKey: .modelAndResourceDiagnostics)
        self.evidenceIntegrity = try c.decode(DiagnosticEvidenceIntegritySection.self, forKey: .evidenceIntegrity)
        self.failureAnalysis = try c.decode(DiagnosticFailureAnalysisSection.self, forKey: .failureAnalysis)
        self.userInteractionContext = try c.decode(DiagnosticUserInteractionSection.self, forKey: .userInteractionContext)
        self.deliveryStatus = try c.decodeIfPresent(TelemetryDeliveryStatus.self, forKey: .deliveryStatus) ?? .storedLocally
        self.wazirVersion = try c.decodeIfPresent(String.self, forKey: .wazirVersion) ?? "unknown"
        self.deepseekVersion = try c.decodeIfPresent(String.self, forKey: .deepseekVersion) ?? "unknown"
        self.featureFlags = try c.decodeIfPresent(FleetFeatureFlags.self, forKey: .featureFlags) ?? FleetFeatureFlags()
        let decodedLease = try c.decodeIfPresent(String.self, forKey: .leaseState)
        let decodedCP = try c.decodeIfPresent(String.self, forKey: .checkpointReference)
        let decodedBudget = try c.decodeIfPresent(String.self, forKey: .budgetSnapshot)
        let decodedRouting = try c.decodeIfPresent(String.self, forKey: .routingDecision)
        let decodedCandidates = try c.decodeIfPresent([String].self, forKey: .candidateWorkers) ?? []
        self.leaseState = decodedLease
        self.checkpointReference = decodedCP
        self.budgetSnapshot = decodedBudget
        self.workerInventorySnapshot = try c.decodeIfPresent([String].self, forKey: .workerInventorySnapshot) ?? []
        self.candidateWorkers = decodedCandidates
        self.excludedWorkers = try c.decodeIfPresent([String].self, forKey: .excludedWorkers) ?? []
        self.routingDecision = decodedRouting
        self.isPrivateTask = try c.decodeIfPresent(Bool.self, forKey: .isPrivateTask) ?? false
        self.wazirDeepSeekTelemetry = try c.decodeIfPresent(DiagnosticWazirDeepSeekSection.self, forKey: .wazirDeepSeekTelemetry)
            ?? DiagnosticWazirDeepSeekSection(
                routingMeasurementState: decodedRouting == nil ? .notMeasured : .verified,
                routingDecisionSummary: decodedRouting ?? InfrastructureMeasurementState.notMeasured.rawValue,
                candidateWorkersAndModels: decodedCandidates,
                leaseMeasurementState: decodedLease == nil ? .missing : .verified,
                leaseStateSummary: decodedLease ?? InfrastructureMeasurementState.missing.rawValue,
                checkpointMeasurementState: decodedCP == nil ? .missing : .verified,
                checkpointReferenceSummary: decodedCP ?? InfrastructureMeasurementState.missing.rawValue,
                budgetMeasurementState: decodedBudget == nil ? .notMeasured : .verified
            )
        self.originalUserIntent = try c.decodeIfPresent(String.self, forKey: .originalUserIntent)
        self.effectiveExecutionIntent = try c.decodeIfPresent(String.self, forKey: .effectiveExecutionIntent)
        self.triggeringUIAction = try c.decodeIfPresent(String.self, forKey: .triggeringUIAction)
        self.beforeAndAfterState = try c.decodeIfPresent(String.self, forKey: .beforeAndAfterState)
        self.stateTransitionSequence = try c.decodeIfPresent([String].self, forKey: .stateTransitionSequence) ?? []
        self.remediationTasksCount = try c.decodeIfPresent(Int.self, forKey: .remediationTasksCount) ?? 0
        self.duplicateOutputFingerprints = try c.decodeIfPresent([String].self, forKey: .duplicateOutputFingerprints) ?? []
        self.actualFailureLocation = try c.decodeIfPresent(String.self, forKey: .actualFailureLocation)
        let decodedFlags = self.featureFlags
        let fallbackIdentity = FleetRuntimeVersionIdentity.current(
            featureFlags: decodedFlags,
            decisionModelSummary: self.modelAndResourceDiagnostics.workers.first?.workerID ?? "Unassigned"
        )
        self.versionIdentity = try c.decodeIfPresent(FleetRuntimeVersionIdentity.self, forKey: .versionIdentity) ?? fallbackIdentity
        self.stampedCrashCode = try c.decodeIfPresent(String.self, forKey: .stampedCrashCode)
            ?? self.versionIdentity.stampCrashCode(self.failureAnalysis.errorCode)
        self.latestResetDiagnosticReport = try c.decodeIfPresent(ResetDiagnosticReport.self, forKey: .latestResetDiagnosticReport)
        self.wazirDecisionID = try c.decodeIfPresent(String.self, forKey: .wazirDecisionID)
        self.deepseekSessionID = try c.decodeIfPresent(String.self, forKey: .deepseekSessionID)
    }

    public func toJSONString() -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(self), let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    public func toHumanReadableMarkdown() -> String {
        var lines: [String] = [
            "# Fleet Execution Diagnostic Report (`\(reportID)`)",
            "- **Version Identifier**: `\(versionIdentity.versionIdentifier)` · **Meta-Harness**: `\(versionIdentity.metaHarnessAuthority)` · **Agent Harness**: `\(versionIdentity.agentHarnessRuntime)`",
            "- **Stamped Crash / Status Code**: `\(stampedCrashCode)`",
            "- **Trigger**: `\(trigger.rawValue)` · **State**: `\(unifiedState.rawValue)` · **Generated**: \(generatedAtUTC)",
            "- **Delivery Status**: \(deliveryStatus.canonicalState)\(isPrivateTask ? " · 🔒 Private Task (local-only)" : "")",
            "- **Wazir / DeepSeek**: `\(wazirVersion)` / `\(deepseekVersion)` · **Routing**: \(routingDecision ?? wazirDeepSeekTelemetry.routingMeasurementState.rawValue)",
            "- **Wazir Decision ID**: \(wazirDecisionID ?? DiagnosticTruthLabels.noWazirDecision) · **DeepSeek Session ID**: \(deepseekSessionID ?? DiagnosticTruthLabels.noSession) · **DeepSeek Checkpoint ID**: \(checkpointReference ?? DiagnosticTruthLabels.noSession)",
            "- **Lease / Checkpoint / Budget**: \(leaseState ?? wazirDeepSeekTelemetry.leaseMeasurementState.rawValue) · \(checkpointReference ?? wazirDeepSeekTelemetry.checkpointMeasurementState.rawValue) · \(budgetSnapshot ?? wazirDeepSeekTelemetry.budgetMeasurementState.rawValue)",
            "",
            "## Root Cause & Failure Analysis",
            "- **Trigger**: `\(failureAnalysis.diagnosticTrigger)` · **Failure Code**: `\(failureAnalysis.executionFailureCode)` (`\(failureAnalysis.failureClassification.rawValue)` · \(failureAnalysis.severity))",
            "- **Detection Component**: `\(failureAnalysis.failureDetectionComponent)` · **Suspected Origin**: `\(failureAnalysis.suspectedOriginComponent)` · **Confirmed Origin**: `\(failureAnalysis.confirmedOriginComponent)`",
            "- **Violated Invariant**: \(failureAnalysis.violatedInvariant)",
            "- **Confirmed Root Cause**: \(failureAnalysis.confirmedRootCause) (confidence: \(String(format: "%.2f", failureAnalysis.attributionConfidence)))",
            "- **Probable Cause Hypotheses**: \(failureAnalysis.rootCauseHypotheses.joined(separator: " | "))",
            "- **Recovery**: \(failureAnalysis.recoveryEligibility) · \(failureAnalysis.recoveryAction) → \(failureAnalysis.recoveryOutcome)",
            "- **Remediation**: \(failureAnalysis.remediationGuidance)",
            "",
            "## Project Context",
            "- **Expected**: `\(projectContext.expectedProjectName)` (`\(projectContext.expectedProjectUUID)`) @ `\(projectContext.expectedRepositoryPath)`",
            "- **Actual**: `\(projectContext.actualProjectName)` (`\(projectContext.actualProjectUUID)`) @ `\(projectContext.actualRepositoryPath)`",
            "- **Branch / Commit**: `\(projectContext.branchFingerprint)` @ `\(projectContext.commitFingerprint)`",
            "- **Context Hash (Expected vs Actual)**: `\(projectContext.expectedContextHash.prefix(12))` vs `\(projectContext.actualContextHash.prefix(12))` · **Valid**: \(projectContext.isContextValid)",
            "",
            "## Execution Timeline",
            "- **Execution ID**: `\(executionTimeline.executionID)` · **Loop**: \(executionTimeline.loopNumber) · **Attempt**: \(executionTimeline.attemptNumber)",
            "- **Duration**: \(String(format: "%.2fs", executionTimeline.durationSeconds)) · **Tokens**: \(modelAndResourceDiagnostics.totalTokens) (\(DiagnosticTruthLabels.tokenScope)) · **Retries**: \(modelAndResourceDiagnostics.totalRetries)",
            "",
            "## Evidence Integrity",
            "- **Finding Counts**: Expected/Synthesized \(evidenceIntegrity.expectedFindingCount) vs Verified/Reconciled \(evidenceIntegrity.actualFindingCount)",
            "- **Repository Mismatches**: \(evidenceIntegrity.repositoryMismatches.isEmpty ? "None" : evidenceIntegrity.repositoryMismatches.joined(separator: "; "))",
            "- **Verification Contradictions**: \(evidenceIntegrity.verificationContradictions.isEmpty ? "None" : evidenceIntegrity.verificationContradictions.joined(separator: "; "))",
        ]
        if !executionTimeline.recoveryEvents.isEmpty {
            lines.append("")
            lines.append("## Recovery Events")
            for ev in executionTimeline.recoveryEvents { lines.append("- \(ev)") }
        }
        if let resetReport = latestResetDiagnosticReport {
            lines.append("")
            lines.append(resetReport.toMarkdown())
        }
        return lines.joined(separator: "\n")
    }

    /// Returns a sanitized telemetry upload payload, or `nil` when `isPrivateTask == true`
    /// (`🔒` private tasks stay strictly local and are never uploaded).
    public func toSanitizedUploadPayload(installationPseudonymID: String) -> SanitizedExecutionDiagnosticPayload? {
        guard !isPrivateTask else { return nil }
        let projectSeed = "\(projectContext.expectedProjectUUID)|\(projectContext.expectedRepositoryPath)"
        let pseudoProject = "proj_" + String(PromptHashing.sha256(projectSeed).prefix(16))
        let modelCats = Array(Set(modelAndResourceDiagnostics.workers.map { Self.categorizeModel($0.model) })).sorted()
        let workerClasses = Array(Set(modelAndResourceDiagnostics.workers.map(\.capabilityClass))).sorted()
        return SanitizedExecutionDiagnosticPayload(
            schemaVersion: 1,
            reportID: reportID,
            installationPseudonymID: installationPseudonymID,
            sessionID: applicationEnvironment.applicationSessionID,
            executionID: executionTimeline.executionID,
            parentExecutionID: executionTimeline.parentRunID,
            pseudonymousProjectID: pseudoProject,
            trigger: trigger,
            generatedAtUTC: generatedAtUTC,
            fleetVersion: applicationEnvironment.fleetVersion,
            osCategory: "macOS",
            architecture: applicationEnvironment.architecture,
            unifiedState: unifiedState,
            errorCode: failureAnalysis.errorCode,
            errorCategory: failureAnalysis.errorCategory,
            severity: failureAnalysis.severity,
            failingComponent: failureAnalysis.failingComponent,
            failedInvariant: failureAnalysis.failedInvariant,
            contextValid: projectContext.isContextValid,
            recoveryAction: failureAnalysis.recoveryAction,
            recoveryOutcome: failureAnalysis.recoveryOutcome,
            loopNumber: executionTimeline.loopNumber,
            attemptNumber: executionTimeline.attemptNumber,
            durationMs: Int((executionTimeline.durationSeconds * 1000).rounded()),
            totalTokens: modelAndResourceDiagnostics.totalTokens,
            totalRetries: modelAndResourceDiagnostics.totalRetries,
            modelCategories: modelCats,
            workerClasses: workerClasses,
            findingCountDiscrepancy: abs(evidenceIntegrity.expectedFindingCount - evidenceIntegrity.actualFindingCount),
            activeScreen: userInteractionContext.activeScreen
        )
    }

    private static func categorizeModel(_ model: String) -> String {
        let m = model.lowercased()
        if m.contains("qwen") { return "qwen_family" }
        if m.contains("claude") { return "claude_family" }
        if m.contains("gemini") { return "gemini_family" }
        if m.contains("gpt") || m.contains("codex") { return "openai_family" }
        if m.contains("nemotron") { return "nemotron_family" }
        return "other_model"
    }
}

// MARK: - 4. Diagnostic Report Generator & Persistent Engine

public actor ExecutionDiagnosticReportEngine {
    private let storage: FleetStorage?
    private let sessionID: String

    public init(storage: FleetStorage? = nil, sessionID: String = UUID().uuidString) {
        self.storage = storage
        self.sessionID = sessionID
    }

    private static let outboxNamespace = "diagnostic_upload_outbox"

    public func generateAndSave(
        record: ObjectiveRunRecord,
        trigger: ExecutionDiagnosticTrigger,
        expectedProjectUUID: String? = nil,
        expectedProjectName: String? = nil,
        expectedRepositoryPath: String? = nil,
        workerDiagnostics: [DiagnosticWorkerDiagnosticItem] = [],
        uiContext: DiagnosticUserInteractionSection? = nil,
        isFleetSelfDiagnostic: Bool = false,
        deliveryStatus: TelemetryDeliveryStatus = .storedLocally,
        wazirVersion: String = "unknown",
        deepseekVersion: String = "unknown",
        featureFlags: FleetFeatureFlags = FleetFeatureFlags(),
        leaseState: String? = nil,
        checkpointReference: String? = nil,
        budgetSnapshot: String? = nil,
        workerInventorySnapshot: [String] = [],
        candidateWorkers: [String] = [],
        excludedWorkers: [String] = [],
        routingDecision: String? = nil,
        isPrivateTask: Bool = false
    ) -> ExecutionDiagnosticReport {
        let report = Self.buildReport(
            record: record,
            trigger: trigger,
            sessionID: sessionID,
            expectedProjectUUID: expectedProjectUUID,
            expectedProjectName: expectedProjectName,
            expectedRepositoryPath: expectedRepositoryPath,
            workerDiagnostics: workerDiagnostics,
            uiContext: uiContext,
            isFleetSelfDiagnostic: isFleetSelfDiagnostic,
            deliveryStatus: isPrivateTask ? .storedLocally : deliveryStatus,
            wazirVersion: wazirVersion,
            deepseekVersion: deepseekVersion,
            featureFlags: featureFlags,
            leaseState: leaseState,
            checkpointReference: checkpointReference,
            budgetSnapshot: budgetSnapshot,
            workerInventorySnapshot: workerInventorySnapshot,
            candidateWorkers: candidateWorkers,
            excludedWorkers: excludedWorkers,
            routingDecision: routingDecision,
            isPrivateTask: isPrivateTask
        )
        save(report)
        return report
    }

    public func save(_ report: ExecutionDiagnosticReport) {
        var sanitizedReport = report
        if sanitizedReport.isPrivateTask {
            sanitizedReport.deliveryStatus = .storedLocally
        }
        let ns = ProjectIsolationKeyBuilder.diagnosticNamespace(
            isFleetApplicationSelfDiagnostic: sanitizedReport.isFleetSelfDiagnostic,
            projectUUID: sanitizedReport.projectContext.expectedProjectUUID
        )
        try? storage?.save(sanitizedReport, namespace: ns, id: sanitizedReport.reportID)
    }

    /// Enqueues a sanitized payload in the durable `FleetStorage` outbox unless `report.isPrivateTask == true`.
    /// Private (`🔒`) tasks stay strictly local and are never queued for upload.
    @discardableResult
    public func enqueueForUploadIfEligible(
        _ report: ExecutionDiagnosticReport,
        installationPseudonymID: String
    ) -> Bool {
        guard !report.isPrivateTask,
              let payload = report.toSanitizedUploadPayload(installationPseudonymID: installationPseudonymID) else {
            return false
        }
        try? storage?.save(payload, namespace: Self.outboxNamespace, id: report.reportID)
        return true
    }

    public func pendingOutboxPayloads() -> [SanitizedExecutionDiagnosticPayload] {
        ((try? storage?.loadAll(SanitizedExecutionDiagnosticPayload.self, namespace: Self.outboxNamespace)) ?? [])
    }

    public func markOutboxUploaded(reportID: String) {
        try? storage?.delete(namespace: Self.outboxNamespace, id: reportID)
    }

    public func reports(forProjectUUID projectUUID: String?, isFleetSelfDiagnostic: Bool = false) -> [ExecutionDiagnosticReport] {
        let ns = ProjectIsolationKeyBuilder.diagnosticNamespace(
            isFleetApplicationSelfDiagnostic: isFleetSelfDiagnostic,
            projectUUID: projectUUID
        )
        return ((try? storage?.loadAll(ExecutionDiagnosticReport.self, namespace: ns)) ?? [])
            .sorted { $0.generatedAt > $1.generatedAt }
    }

    public func updateDeliveryStatus(reportID: String, projectUUID: String?, isFleetSelfDiagnostic: Bool = false, status: TelemetryDeliveryStatus) {
        let ns = ProjectIsolationKeyBuilder.diagnosticNamespace(
            isFleetApplicationSelfDiagnostic: isFleetSelfDiagnostic,
            projectUUID: projectUUID
        )
        guard var report = try? storage?.load(ExecutionDiagnosticReport.self, namespace: ns, id: reportID) else { return }
        report.deliveryStatus = report.isPrivateTask ? .storedLocally : status
        try? storage?.save(report, namespace: ns, id: reportID)
    }

    public static func buildReport(
        record: ObjectiveRunRecord,
        trigger: ExecutionDiagnosticTrigger,
        sessionID: String = UUID().uuidString,
        expectedProjectUUID: String? = nil,
        expectedProjectName: String? = nil,
        expectedRepositoryPath: String? = nil,
        workerDiagnostics: [DiagnosticWorkerDiagnosticItem] = [],
        uiContext: DiagnosticUserInteractionSection? = nil,
        isFleetSelfDiagnostic: Bool = false,
        deliveryStatus: TelemetryDeliveryStatus = .storedLocally,
        wazirVersion: String = "unknown",
        deepseekVersion: String = "unknown",
        featureFlags: FleetFeatureFlags = FleetFeatureFlags(),
        leaseState: String? = nil,
        checkpointReference: String? = nil,
        budgetSnapshot: String? = nil,
        workerInventorySnapshot: [String] = [],
        candidateWorkers: [String] = [],
        excludedWorkers: [String] = [],
        routingDecision: String? = nil,
        isPrivateTask: Bool = false
    ) -> ExecutionDiagnosticReport {
        let now = Date()
        let deterministicPlan = record.kind == .codeReview && !record.inspectedFiles.isEmpty
        let workers = workerDiagnostics.map { item -> DiagnosticWorkerDiagnosticItem in
            guard deterministicPlan, item.stageID == "planner", item.tokensUsed == 0 else { return item }
            var w = item
            w.workerID = "control_plane"
            w.provider = "fleet"
            w.model = "deterministic_partition"
            w.capabilityClass = "deterministic"
            w.routingDecision = "deterministic_code_review_partition"
            w.routingRationale = "Deterministic partition by Fleet; no model call; start time and latency not recorded"
            w.latencyMs = 0
            w.estimatedCostUSD = nil
            w.actualCostUSD = nil
            return w
        }
        let modelWorkers = workers.filter { $0.model != "deterministic_partition" }
        let expUUID = expectedProjectUUID ?? record.contract?.projectUUID ?? "unknown"
        let expName = expectedProjectName ?? record.contract?.projectName ?? "unknown"
        let expPath = expectedRepositoryPath ?? record.contract?.repositoryPath ?? ""
        let actPath = record.preflight?.resolvedPath ?? record.contract?.repositoryPath ?? ""
        let actUUID = record.preflight?.profile?.projectUUID ?? record.contract?.projectUUID ?? "unknown"
        let actName = record.preflight?.profile?.name ?? (actPath.isEmpty ? "unknown" : (actPath as NSString).lastPathComponent)
        let expHash = record.contract?.executionContextHash ?? ""
        let actHash = record.preflight?.executionContext?.executionContextHash ?? expHash

        let unifiedState = UnifiedExecutionLifecycleState.from(outcome: record.outcome, accepted: record.outcome == .completed)
        let outcomeDimensions = ExecutionOutcomeDimensions.derive(
            stagesTotal: max(1, record.iterations.count),
            stagesCompleted: record.outcome == .completed ? max(1, record.iterations.count) : 0,
            stagesFailed: record.outcome == .failed ? 1 : 0,
            outcome: record.outcome,
            verification: record.latest?.verification,
            accepted: record.outcome == .completed
        )

        let violations = (record.preflight?.violations ?? []) + (record.latest?.verification.violations ?? [])
        let hasContextFailure = violations.contains { [.projectIdentityMismatch, .crossProjectContamination, .workingDirectoryIncorrect].contains($0.gate) }
            || (record.latest?.criticVerdict?.projectContextValid == false)
            || (!expPath.isEmpty && !actPath.isEmpty && RepositoryPreflight.canonicalPath(expPath) != RepositoryPreflight.canonicalPath(actPath))
        let hasInferenceOnlyOnRepoTask = (record.contract?.requiresRepository == true)
            && workers.contains(where: { $0.capabilityClass == ExecutionWorkerCapabilityClass.inferenceOnlyModel.rawValue || $0.capabilityClass == AgenticExecutionCapabilityLevel.inferenceOnly.rawValue })
        let hasFabricatedRefs = !(record.latest?.verification.fabricatedReferences.isEmpty ?? true)
        let hasInspectedEvidence = !(record.inspectedFiles.isEmpty) && (record.latest?.verification.filesInspected ?? 0) > 0

        let detectionComponent: String
        if !(record.preflight?.violations.isEmpty ?? true) {
            detectionComponent = "RepositoryPreflight"
        } else if record.latest?.verification.violations.isEmpty == false {
            detectionComponent = "DeliverableVerifier"
        } else if record.latest?.criticVerdict?.nextAction == .recoverContext {
            detectionComponent = "CriticAdjudication"
        } else {
            detectionComponent = "ObjectiveLoopRunner"
        }

        let failureClass: DiagnosticFailureClassificationCode
        let suspectedOrigin: String
        let confirmedOrigin: String
        let confirmedCause: String
        let confidence: Double
        let errCode: String
        let errCat: String

        if hasContextFailure {
            failureClass = .workerContextMismatch
            detectionComponent == "DeliverableVerifier" ? (suspectedOrigin = "WorkerContextPropagation / ProjectContextResolution") : (suspectedOrigin = "ProjectContextResolution")
            confirmedOrigin = "ProjectContextResolution"
            confirmedCause = "Execution bound to '\(actName)' (\(actPath)) instead of selected project '\(expName)' (\(expPath)), or worker returned cross-project references."
            confidence = 0.92
            errCode = "ERR_WORKER_CONTEXT_MISMATCH"
            errCat = "context_isolation"
        } else if violations.contains(where: { $0.gate == .commitMismatch }) {
            failureClass = .repositoryRevisionMismatch
            suspectedOrigin = "WorkerRuntimeCapabilityHandshake"
            confirmedOrigin = "WorkerRuntimeCapabilityHandshake"
            confirmedCause = violations.first(where: { $0.gate == .commitMismatch })?.detail ?? "Worker repository revision mismatch."
            confidence = 0.95
            errCode = "ERR_REPOSITORY_REVISION_MISMATCH"
            errCat = "repository_access"
        } else if violations.contains(where: { $0.gate == .toolsUnavailable }) || (hasInferenceOnlyOnRepoTask && !hasInspectedEvidence) {
            failureClass = .harnessToolUnavailable
            suspectedOrigin = "WorkerRouting / InferenceOnlyDispatch"
            confirmedOrigin = "WorkerRouting / InferenceOnlyDispatch"
            confirmedCause = "Repository-dependent task was routed to an INFERENCE_ONLY worker without tool access or DeepSeek Harness adapter."
            confidence = 0.90
            errCode = "ERR_HARNESS_TOOL_UNAVAILABLE"
            errCat = "orchestration_defect"
        } else if hasFabricatedRefs || violations.contains(where: { $0.gate == .fabricatedSourceReferences || $0.gate == .rejectedClaimRecurred }) {
            failureClass = .modelUnsupportedReference
            suspectedOrigin = hasInspectedEvidence ? "ModelCitationGrounding" : "WorkerRouting / MissingSourceInspection"
            confirmedOrigin = hasInspectedEvidence ? "ModelCitationGrounding" : "undetermined"
            confirmedCause = hasInspectedEvidence
                ? "Model cited unsupported or out-of-range file/line references (\(record.latest?.verification.fabricatedReferences.prefix(4).joined(separator: ", ") ?? "")) despite verified source inspection."
                : "Unsupported file references detected; model_reasoning not confirmed because tool-backed source inspection evidence was absent."
            confidence = hasInspectedEvidence ? 0.90 : 0.55
            errCode = "ERR_MODEL_UNSUPPORTED_REFERENCE"
            errCat = hasInspectedEvidence ? "model_reasoning" : "orchestration_defect"
        } else if violations.contains(where: { $0.gate == .zeroFilesInspected || $0.gate == .noExecutionEvidence }) {
            failureClass = .evidenceCollectionFailure
            suspectedOrigin = "SourceEvidenceCollector / ToolExecution"
            confirmedOrigin = hasInspectedEvidence ? "ModelDeliverableGrounding" : "SourceEvidenceCollector"
            confirmedCause = violations.first(where: { $0.gate == .zeroFilesInspected || $0.gate == .noExecutionEvidence })?.detail ?? "Required runtime inspection evidence was not captured."
            confidence = 0.88
            errCode = "ERR_EVIDENCE_COLLECTION_FAILURE"
            errCat = "orchestration_defect"
        } else if violations.contains(where: { $0.gate == .workerUnavailable }) {
            failureClass = .routingFailure
            suspectedOrigin = "WorkerPool / WazirScheduler"
            confirmedOrigin = "WorkerPool"
            confirmedCause = "No eligible worker was available."
            confidence = 0.85
            errCode = "ERR_ROUTING_FAILURE"
            errCat = "worker_infrastructure"
        } else if trigger == .modelTimedOut {
            failureClass = .toolExecutionFailure
            suspectedOrigin = "WorkerExecutionRuntime"
            confirmedOrigin = "WorkerExecutionRuntime"
            confirmedCause = "Worker execution timed out."
            confidence = 0.85
            errCode = "ERR_TIMEOUT"
            errCat = "model_timeout"
        } else if record.outcome == .completed {
            failureClass = .rootCauseUndetermined
            suspectedOrigin = "none"
            confirmedOrigin = "none"
            confirmedCause = "Execution completed without failure."
            confidence = 1.0
            errCode = "ERR_NONE"
            errCat = "none"
        } else {
            failureClass = .rootCauseUndetermined
            suspectedOrigin = detectionComponent
            confirmedOrigin = "undetermined"
            confirmedCause = "Failure cause undetermined from available runtime evidence (\(record.reason))."
            confidence = 0.40
            errCode = "ERR_ROOT_CAUSE_UNDETERMINED"
            errCat = "undetermined"
        }

        var symptoms: [String] = violations.map { "\($0.gate.rawValue): \($0.detail)" }
        if symptoms.isEmpty && !record.blockers.isEmpty {
            symptoms = record.blockers
        }
        if symptoms.isEmpty && !record.reason.isEmpty {
            symptoms = [record.reason]
        }

        var hypotheses: [String] = []
        if hasInferenceOnlyOnRepoTask {
            hypotheses.append("Hypothesis: Task required repository access but was dispatched via INFERENCE_ONLY without DeepSeek Harness tools.")
        }
        if hasFabricatedRefs {
            hypotheses.append("Hypothesis: Model cited references absent at commit \(record.preflight?.profile?.commit ?? "HEAD"): \(record.latest?.verification.fabricatedReferences.prefix(4).joined(separator: ", ") ?? "").")
        }
        if hypotheses.isEmpty {
            hypotheses.append("Hypothesis: \(confirmedCause)")
        }

        let supportingEv: [String] =
            (record.latest?.verification.requiredInspectionEvidenceIDs ?? [])
            + (record.latest?.verification.referenceProvenanceRecords.map(\.explanation) ?? [])
            + record.inspectedFiles.map { "inspected:\($0)" }

        let recoveryEligibility = (record.recoveryAttempts < (record.contract?.budget.maxRecoveryAttempts ?? 2) && record.outcome != .completed)
            ? "eligible_bounded_recovery"
            : (record.outcome == .completed ? "not_applicable" : "exhausted_or_ineligible")

        let timelineEvents: [DiagnosticTimelineEvent] = record.iterations.map { it in
            DiagnosticTimelineEvent(
                timestampUTC: ExactTimestampFormatter.utcISO8601(it.finishedAt),
                localTimestampWithTimezone: ExactTimestampFormatter.localDisplay(it.finishedAt),
                stage: "iteration_\(it.number)",
                event: it.outcome.rawValue,
                detail: it.reason
            )
        }

        let latestVerification = record.latest?.verification
        let projectCtx = DiagnosticProjectContextSection(
            expectedProjectUUID: expUUID,
            expectedProjectID: record.contract?.projectID ?? "unknown",
            expectedProjectName: expName,
            expectedRepositoryPath: expPath,
            actualProjectUUID: actUUID,
            actualProjectID: record.preflight?.profile?.projectID ?? "unknown",
            actualProjectName: actName,
            actualRepositoryPath: actPath,
            branchFingerprint: record.preflight?.profile?.branch ?? record.contract?.branch ?? "unknown",
            commitFingerprint: record.preflight?.profile?.commit ?? record.contract?.repositoryCommit ?? "unknown",
            expectedContextHash: expHash,
            actualContextHash: actHash,
            projectSelectionHistory: [],
            projectSwitchingEvents: [],
            contextPropagationFailures: violations.map { "\($0.gate.rawValue): \($0.detail)" },
            failingComponent: detectionComponent,
            isContextValid: !hasContextFailure
        )

        let timeline = DiagnosticExecutionTimelineSection(
            executionID: record.id,
            parentRunID: nil,
            loopNumber: max(1, record.iterations.count),
            attemptNumber: 1 + record.recoveryAttempts,
            startedAtUTC: ExactTimestampFormatter.utcISO8601(record.startedAt),
            finishedAtUTC: record.finishedAt.map { ExactTimestampFormatter.utcISO8601($0) },
            durationSeconds: (record.finishedAt ?? now).timeIntervalSince(record.startedAt),
            queueDelayMs: 0,
            stageTransitions: timelineEvents,
            recoveryEvents: record.recoveryLog,
            cancellationEvents: record.outcome == .cancelled ? [record.reason] : []
        )

        let modelRes = DiagnosticModelResourceSection(
            workers: workers,
            totalTokens: record.tokensUsed,
            totalRetries: max(0, record.recoveryAttempts),
            fallbackCount: 0
        )

        let quarantined = record.iterations.filter { $0.outcome == .blocked || $0.outcome == .invalid }
        let evidenceSec = DiagnosticEvidenceIntegritySection(
            evidenceFingerprints: record.inspectedFiles,
            repositoryMismatches: latestVerification?.foreignProjectReferences ?? [],
            missingEvidence: latestVerification?.fabricatedReferences ?? [],
            staleArtifacts: quarantined.map { "quarantined_iter_\($0.number)" },
            cacheHits: 0,
            cacheMisses: 1,
            verificationContradictions: latestVerification?.contextMismatchDetail.map { [$0] } ?? [],
            expectedFindingCount: latestVerification?.synthesizedFindingCount ?? 0,
            actualFindingCount: latestVerification?.reconciledFindingCount ?? 0
        )

        let failureSec = DiagnosticFailureAnalysisSection(
            diagnosticTrigger: trigger.rawValue,
            executionFailureCode: errCode,
            failureClassification: failureClass,
            failureDetectionComponent: detectionComponent,
            suspectedOriginComponent: suspectedOrigin,
            confirmedOriginComponent: confirmedOrigin,
            violatedInvariant: violations.first?.detail ?? record.reason,
            observedSymptoms: symptoms,
            rootCauseHypotheses: hypotheses,
            confirmedRootCause: confirmedCause,
            attributionConfidence: confidence,
            supportingEvidence: supportingEv,
            recoveryEligibility: recoveryEligibility,
            errorCode: errCode,
            errorCategory: errCat,
            severity: hasContextFailure ? "critical" : (record.outcome == .completed ? "info" : "high"),
            sanitizedStackTrace: Thread.callStackSymbols.prefix(8).map { String($0.prefix(160)) },
            failingComponent: detectionComponent,
            failedInvariant: violations.first?.detail ?? record.reason,
            relatedExecutionEvents: record.blockers,
            probableCauseHypothesis: hypotheses.first ?? confirmedCause,
            recoveryAction: record.recoveryAttempts > 0 ? "bounded_recovery_\(record.recoveryAttempts)" : "none",
            recoveryOutcome: record.outcome.rawValue,
            remediationGuidance: hasContextFailure
                ? "Verify the selected project in Project Switcher matches '\(expPath)' and re-run preflight."
                : confirmedCause
        )

        let uiSec = uiContext ?? DiagnosticUserInteractionSection(
            activeScreen: "Flow",
            recentNavigationEvents: [],
            projectSwitchingActions: [],
            userTriggeredActions: ["run_objective"],
            buttonActionIDs: [],
            uiStateTransitions: [unifiedState.rawValue],
            manualCancellations: [],
            relevantFeatureUsage: ["objective_loop"]
        )

        let resolvedLeaseState = leaseState ?? record.wazirLeaseState
        let resolvedCheckpointRef = checkpointReference ?? record.deepseekCheckpointID
        let resolvedBudgetSnapshot = budgetSnapshot ?? record.budgetSnapshotSummary
        let resolvedRoutingDecision = routingDecision ?? record.wazirRoutingDecision
        let resolvedCandidateWorkers = candidateWorkers.isEmpty ? record.candidateWorkerIDs : candidateWorkers
        let resolvedExcludedWorkers = excludedWorkers.isEmpty ? Array(record.excludedWorkerReasons.keys).sorted() : excludedWorkers

        let telemetrySection = DiagnosticWazirDeepSeekSection(
            routingMeasurementState: resolvedRoutingDecision == nil ? .notMeasured : .verified,
            routingDecisionSummary: resolvedRoutingDecision ?? InfrastructureMeasurementState.notMeasured.rawValue,
            candidateWorkersAndModels: resolvedCandidateWorkers.isEmpty ? modelWorkers.map(\.workerID) : resolvedCandidateWorkers,
            selectedWorkerAndModel: modelWorkers.first?.workerID ?? record.actualWorkerAssignments.values.first ?? InfrastructureMeasurementState.notMeasured.rawValue,
            rejectedWorkersWithReasons: Dictionary(
                resolvedExcludedWorkers.map { ($0, record.excludedWorkerReasons[$0] ?? "excluded_by_policy_or_capability") },
                uniquingKeysWith: { a, _ in a }
            ),
            harnessMeasurementState: record.deepseekSessionID != nil ? .verified : .notMeasured,
            harnessIdentity: "DeepSeekHarnessRuntimeAdapter",
            harnessBuildVersion: deepseekVersion,
            availableTools: modelWorkers.contains(where: { $0.capabilityClass != ExecutionWorkerCapabilityClass.inferenceOnlyModel.rawValue }) ? ["git", "read_file", "search"] : [],
            toolInvocationsCount: record.preflight?.toolEvidence.count ?? 0,
            toolResultsSummary: record.preflight?.toolEvidence.map { "\($0.command) (exit \($0.exitCode))" } ?? [],
            leaseMeasurementState: resolvedLeaseState == nil ? .missing : .verified,
            leaseStateSummary: resolvedLeaseState ?? InfrastructureMeasurementState.missing.rawValue,
            checkpointMeasurementState: resolvedCheckpointRef == nil ? .missing : .verified,
            checkpointReferenceSummary: resolvedCheckpointRef ?? InfrastructureMeasurementState.missing.rawValue,
            budgetMeasurementState: resolvedBudgetSnapshot == nil ? .notMeasured : .verified,
            tokenBudget: record.contract?.budget.maxTokens ?? 0,
            tokensConsumed: record.tokensUsed,
            timeBudgetSeconds: record.contract?.budget.maxSeconds ?? 0,
            timeConsumedSeconds: timeline.durationSeconds,
            retryPolicySummary: "bounded_max_\(record.contract?.budget.maxRecoveryAttempts ?? 2)",
            retryCount: record.recoveryAttempts,
            recoveryMeasurementState: record.recoveryAttempts > 0 ? .verified : .notApplicable,
            recoverySummary: record.recoveryLog.isEmpty ? InfrastructureMeasurementState.notApplicable.rawValue : record.recoveryLog.joined(separator: "; "),
            verificationMeasurementState: latestVerification == nil ? .missing : (latestVerification?.verdict == .passed ? .verified : .failed),
            verificationOutcomeSummary: latestVerification?.verdict.rawValue ?? InfrastructureMeasurementState.missing.rawValue
        )

        let fpCounts = record.iterations.reduce(into: [String: Int]()) { acc, it in
            acc[it.deliverableFingerprint, default: 0] += 1
        }
        let duplicateFingerprints = fpCounts.filter { $0.value > 1 }.map(\.key).sorted()
        let transitionSeq = record.stateTransitionHistory.map { "\($0.fromState.rawValue)->\($0.toState.rawValue)(\($0.accepted ? "OK" : "REJECTED"))" }
        let beforeAfter: String? = record.stateTransitionHistory.first.flatMap { first in
            record.stateTransitionHistory.last.map { "\(first.fromState.rawValue) -> \($0.toState.rawValue)" }
        }
        let originalIntent = TypedExecutionIntent.from(
            ObjectiveKindClassifier.classify(record.originalRequest, mentionsRegisteredProject: !record.projectKey.isEmpty)
        ).rawValue
        let failureLoc = record.blockers.first
            ?? record.gateRecoveryCards.last(where: { $0.currentStatus != .passed })?.failingModule
            ?? (record.outcome == .completed ? nil : record.reason)

        var identity = FleetRuntimeVersionIdentity.current(
            featureFlags: featureFlags,
            decisionModelSummary: modelWorkers.first?.workerID ?? "not recorded"
        )
        // A feature flag is configuration, not evidence of who decided this run.
        identity = FleetRuntimeVersionIdentity(
            fleetVersion: identity.fleetVersion,
            buildNumber: identity.buildNumber,
            gitCommitShort: identity.gitCommitShort,
            metaHarnessAuthority: record.wazirLeaseID == nil ? "authority unverified (no Wazir decision recorded)" : identity.metaHarnessAuthority,
            agentHarnessRuntime: record.deepseekSessionID == nil ? "unverified (no DeepSeek session recorded)" : identity.agentHarnessRuntime,
            decisionModelSummary: identity.decisionModelSummary
        )

        var report = ExecutionDiagnosticReport(
            schemaVersion: 1,
            reportID: "diag-\(UUID().uuidString.prefix(12))",
            trigger: trigger,
            generatedAt: now,
            generatedAtUTC: ExactTimestampFormatter.utcISO8601(now),
            isFleetSelfDiagnostic: isFleetSelfDiagnostic,
            unifiedState: unifiedState,
            outcomeDimensions: outcomeDimensions,
            applicationEnvironment: .current(sessionID: sessionID),
            projectContext: projectCtx,
            executionTimeline: timeline,
            modelAndResourceDiagnostics: modelRes,
            evidenceIntegrity: evidenceSec,
            failureAnalysis: failureSec,
            userInteractionContext: uiSec,
            deliveryStatus: isPrivateTask ? .storedLocally : deliveryStatus,
            wazirVersion: wazirVersion,
            deepseekVersion: deepseekVersion,
            featureFlags: featureFlags,
            leaseState: resolvedLeaseState,
            checkpointReference: resolvedCheckpointRef,
            budgetSnapshot: resolvedBudgetSnapshot,
            workerInventorySnapshot: workerInventorySnapshot,
            candidateWorkers: resolvedCandidateWorkers,
            excludedWorkers: resolvedExcludedWorkers,
            routingDecision: resolvedRoutingDecision,
            isPrivateTask: isPrivateTask,
            wazirDeepSeekTelemetry: telemetrySection,
            originalUserIntent: originalIntent,
            effectiveExecutionIntent: record.effectiveIntent.rawValue,
            triggeringUIAction: record.explicitUIAction?.rawValue,
            beforeAndAfterState: beforeAfter,
            stateTransitionSequence: transitionSeq,
            remediationTasksCount: record.remediationTasks.count,
            duplicateOutputFingerprints: duplicateFingerprints,
            actualFailureLocation: failureLoc,
            versionIdentity: identity
        )
        report.wazirDecisionID = record.wazirLeaseID
        report.deepseekSessionID = record.deepseekSessionID
        return report
    }
}

// MARK: - Section 9 & 10: Gate Recovery Cards, Automatic & Exhausted Diagnostic Reports

public struct GateRecoveryCardModel: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(executionID)::\(gate.rawValue)" }
    public var executionID: String
    public var gate: ExecutionGateKind
    public var currentStatus: DurableGateExecutionState
    public var assignedWorkerID: String
    public var originalWorkerID: String
    public var replacementWorkerID: String?
    public var modelID: String
    public var providerID: String
    public var targetRepositoryID: String
    public var branch: String
    public var commitSHA: String
    public var attemptCount: Int
    public var executionDurationSeconds: Double
    public var costUSD: Double
    public var isActualCost: Bool
    public var failureReason: String?
    public var failingModule: String?
    public var recoveryDecision: String?
    public var alternativeWorkersConsidered: [String]
    public var replacementSelectionReason: String?
    public var evidenceJSON: String

    public init(
        executionID: String,
        gate: ExecutionGateKind,
        currentStatus: DurableGateExecutionState,
        assignedWorkerID: String,
        originalWorkerID: String,
        replacementWorkerID: String? = nil,
        modelID: String,
        providerID: String,
        targetRepositoryID: String,
        branch: String,
        commitSHA: String,
        attemptCount: Int,
        executionDurationSeconds: Double,
        costUSD: Double,
        isActualCost: Bool,
        failureReason: String? = nil,
        failingModule: String? = nil,
        recoveryDecision: String? = nil,
        alternativeWorkersConsidered: [String] = [],
        replacementSelectionReason: String? = nil,
        evidenceJSON: String = "{}"
    ) {
        self.executionID = executionID
        self.gate = gate
        self.currentStatus = currentStatus
        self.assignedWorkerID = assignedWorkerID
        self.originalWorkerID = originalWorkerID
        self.replacementWorkerID = replacementWorkerID
        self.modelID = modelID
        self.providerID = providerID
        self.targetRepositoryID = targetRepositoryID
        self.branch = branch
        self.commitSHA = commitSHA
        self.attemptCount = attemptCount
        self.executionDurationSeconds = executionDurationSeconds
        self.costUSD = costUSD
        self.isActualCost = isActualCost
        self.failureReason = failureReason
        self.failingModule = failingModule
        self.recoveryDecision = recoveryDecision
        self.alternativeWorkersConsidered = alternativeWorkersConsidered
        self.replacementSelectionReason = replacementSelectionReason
        self.evidenceJSON = evidenceJSON
    }
}

public struct AutomaticRecoveryReport: Codable, Sendable, Equatable, Identifiable {
    public var id: String { reportID }
    public var reportID: String
    public var executionID: String
    public var projectID: String
    public var gate: ExecutionGateKind
    public var initialFailure: GateOutcomeClassification
    public var failingModule: String
    public var originalWorkerID: String
    public var replacementWorkerID: String
    public var selectionRationale: String
    public var checkpointRestoredID: String
    public var attemptsUsed: Int
    public var totalDurationSeconds: Double
    public var totalCostUSD: Double
    public var isActualCost: Bool
    public var generatedAtUTC: String

    public init(
        reportID: String = "rec-\(UUID().uuidString.prefix(12))",
        executionID: String,
        projectID: String,
        gate: ExecutionGateKind,
        initialFailure: GateOutcomeClassification,
        failingModule: String,
        originalWorkerID: String,
        replacementWorkerID: String,
        selectionRationale: String,
        checkpointRestoredID: String,
        attemptsUsed: Int,
        totalDurationSeconds: Double,
        totalCostUSD: Double,
        isActualCost: Bool,
        generatedAtUTC: String = ExactTimestampFormatter.utcISO8601()
    ) {
        self.reportID = reportID
        self.executionID = executionID
        self.projectID = projectID
        self.gate = gate
        self.initialFailure = initialFailure
        self.failingModule = failingModule
        self.originalWorkerID = originalWorkerID
        self.replacementWorkerID = replacementWorkerID
        self.selectionRationale = selectionRationale
        self.checkpointRestoredID = checkpointRestoredID
        self.attemptsUsed = attemptsUsed
        self.totalDurationSeconds = totalDurationSeconds
        self.totalCostUSD = totalCostUSD
        self.isActualCost = isActualCost
        self.generatedAtUTC = generatedAtUTC
    }
}

public struct ExhaustedRecoveryDiagnosticReport: Codable, Sendable, Equatable, Identifiable {
    public var id: String { reportID }
    public var reportID: String
    public var executionID: String
    public var failureClassification: GateOutcomeClassification
    public var exactFailingModule: String
    public var confirmedEvidence: [String]
    public var unconfirmedHypotheses: [String]
    public var repositoryContext: RepositoryContextEnvelope
    public var workerAndModelDetails: [String]
    public var completeAttemptHistory: [GateAttemptLineageRecord]
    public var candidateWorkerRanking: [WorkerCandidateEvaluation]
    public var recoveryDecisions: [String]
    public var costConsumedUSD: Double
    public var isActualCost: Bool
    public var timeConsumedSeconds: Double
    public var lastValidCheckpointID: String
    public var recommendedRemediation: [String]
    public var codingAgentRepairPrompt: String
    public var generatedAtUTC: String

    public func redacted() -> ExhaustedRecoveryDiagnosticReport {
        var copy = self
        copy.confirmedEvidence = confirmedEvidence.map(TelemetryClientRedactor.redactString)
        copy.unconfirmedHypotheses = unconfirmedHypotheses.map(TelemetryClientRedactor.redactString)
        copy.workerAndModelDetails = workerAndModelDetails.map(TelemetryClientRedactor.redactString)
        copy.recoveryDecisions = recoveryDecisions.map(TelemetryClientRedactor.redactString)
        copy.recommendedRemediation = recommendedRemediation.map(TelemetryClientRedactor.redactString)
        copy.codingAgentRepairPrompt = TelemetryClientRedactor.redactString(codingAgentRepairPrompt)
        return copy
    }

    public func toMarkdown() -> String {
        let costKind = isActualCost ? "Actual" : "Estimated"
        var lines: [String] = [
            "# Fleet Recovery Diagnostic Report (`\(reportID)`)",
            "- **Execution ID**: `\(executionID)` · **Generated**: \(generatedAtUTC)",
            "- **Failure Classification**: `\(failureClassification.rawValue)`",
            "- **Exact Failing Module**: `\(exactFailingModule)`",
            "- **Last Valid Checkpoint**: `\(lastValidCheckpointID)`",
            "- **Cost & Time Consumed**: \(costKind) $\(String(format: "%.4f", costConsumedUSD)) · \(String(format: "%.2fs", timeConsumedSeconds))",
            "",
            "## Repository Context",
            "- **Project / Repo**: `\(repositoryContext.projectID)` / `\(repositoryContext.repositoryID)`",
            "- **Branch / Commit**: `\(repositoryContext.branch)` @ `\(repositoryContext.commitSHA)`",
            "- **Checkout**: `\(repositoryContext.workerCheckoutPath)`",
            "",
            "## Confirmed Evidence",
        ]
        lines.append(contentsOf: confirmedEvidence.isEmpty ? ["- None"] : confirmedEvidence.map { "- \($0)" })
        lines.append("\n## Unconfirmed Hypotheses")
        lines.append(contentsOf: unconfirmedHypotheses.isEmpty ? ["- None"] : unconfirmedHypotheses.map { "- \($0)" })
        lines.append("\n## Attempt History (\(completeAttemptHistory.count))")
        for a in completeAttemptHistory {
            lines.append("- Attempt #\(a.attemptNumber) [\(a.gate.rawValue)] worker=`\(a.workerID)` model=`\(a.modelID)` state=`\(a.state.rawValue)` outcome=`\(a.outcome?.rawValue ?? "none")`")
        }
        lines.append("\n## Recovery Decisions")
        lines.append(contentsOf: recoveryDecisions.isEmpty ? ["- None"] : recoveryDecisions.map { "- \($0)" })
        lines.append("\n## Recommended Remediation")
        lines.append(contentsOf: recommendedRemediation.isEmpty ? ["- Inspect worker and module logs"] : recommendedRemediation.map { "- \($0)" })
        lines.append("\n## Coding-Agent Repair Prompt\n```markdown\n\(codingAgentRepairPrompt)\n```")
        return lines.joined(separator: "\n")
    }

    public func toJSON() -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(self), let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}

public enum DiagnosticRepairPromptBuilder {
    public static func buildExhaustedReport(
        executionID: String,
        gate: ExecutionGateKind,
        failureClassification: GateOutcomeClassification,
        exactFailingModule: String,
        confirmedEvidence: [String],
        unconfirmedHypotheses: [String],
        repositoryContext: RepositoryContextEnvelope,
        workerAndModelDetails: [String],
        attemptHistory: [GateAttemptLineageRecord],
        candidateRanking: [WorkerCandidateEvaluation],
        recoveryDecisions: [String],
        lastValidCheckpointID: String,
        recommendedRemediation: [String]
    ) -> ExhaustedRecoveryDiagnosticReport {
        let totalCost = attemptHistory.reduce(0.0) { $0 + $1.costUSD }
        let anyActualCost = attemptHistory.contains(where: \.isActualCost)
        let totalTime = attemptHistory.reduce(0.0) { $0 + $1.durationSeconds }

        let repairPrompt = """
        Repair Fleet execution failure for project '\(repositoryContext.projectID)' (repo '\(repositoryContext.repositoryID)', branch '\(repositoryContext.branch)' @ \(repositoryContext.commitSHA)).
        - Failed Gate: \(gate.rawValue)
        - Failure Classification: \(failureClassification.rawValue)
        - Failing Module: \(exactFailingModule)
        - Last Valid Checkpoint: \(lastValidCheckpointID)
        - Confirmed Evidence:
        \(confirmedEvidence.map { "  - \($0)" }.joined(separator: "\n"))
        - Recommended Remediation:
        \(recommendedRemediation.map { "  - \($0)" }.joined(separator: "\n"))
        Resume from checkpoint '\(lastValidCheckpointID)' without repeating already-passed upstream gates, and verify with `swift test --build-system native`.
        """

        return ExhaustedRecoveryDiagnosticReport(
            reportID: "diag-\(UUID().uuidString.prefix(12))",
            executionID: executionID,
            failureClassification: failureClassification,
            exactFailingModule: exactFailingModule,
            confirmedEvidence: confirmedEvidence,
            unconfirmedHypotheses: unconfirmedHypotheses,
            repositoryContext: repositoryContext,
            workerAndModelDetails: workerAndModelDetails,
            completeAttemptHistory: attemptHistory,
            candidateWorkerRanking: candidateRanking,
            recoveryDecisions: recoveryDecisions,
            costConsumedUSD: totalCost,
            isActualCost: anyActualCost,
            timeConsumedSeconds: totalTime,
            lastValidCheckpointID: lastValidCheckpointID,
            recommendedRemediation: recommendedRemediation,
            codingAgentRepairPrompt: repairPrompt,
            generatedAtUTC: ExactTimestampFormatter.utcISO8601()
        ).redacted()
    }
}

// MARK: - Section 11: Learning & Critic Quality Calibration

public struct CriticQualityCalibrationRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(modelID)@\(workerID)" }
    public var modelID: String
    public var workerID: String
    public var providerID: String
    public var validatedFindingsCount: Int
    public var knownDefectsDetected: Int
    public var knownDefectsTotal: Int
    public var falsePositiveCount: Int
    public var totalClaimsEvaluated: Int
    public var verifiedEvidenceCitations: Int
    public var fabricatedCitations: Int
    public var approvalsCount: Int
    public var rejectionsCount: Int

    public var defectDetectionRate: Double {
        knownDefectsTotal > 0 ? Double(knownDefectsDetected) / Double(knownDefectsTotal) : 0.0
    }

    public var falsePositiveRate: Double {
        totalClaimsEvaluated > 0 ? Double(falsePositiveCount) / Double(totalClaimsEvaluated) : 0.0
    }

    public var evidenceAccuracyRate: Double {
        let total = verifiedEvidenceCitations + fabricatedCitations
        return total > 0 ? Double(verifiedEvidenceCitations) / Double(total) : 0.0
    }

    /// Evaluates critic quality strictly by defect detection, low false positives, and evidence accuracy.
    /// Never rewards a critic for approving more deliverables.
    public var calibratedCriticQualityScore: Double {
        let recall = defectDetectionRate
        let precisionProxy = max(0.0, 1.0 - falsePositiveRate)
        let accuracy = evidenceAccuracyRate
        return max(0.0, min(1.0, 0.40 * recall + 0.30 * precisionProxy + 0.30 * accuracy))
    }
}

public struct EmpiricalGateRoutingObservation: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var projectID: String
    public var modelID: String
    public var workerID: String
    public var providerID: String
    public var taskType: String
    public var gateType: ExecutionGateKind
    public var contextSizeRange: String
    public var toolRequirement: RepositoryAwareToolKind?
    public var failureCategory: GateOutcomeClassification?
    public var producedValidStructuredOutput: Bool
    public var latencySeconds: Double
    public var costPerAcceptedResultUSD: Double
    public var retryCount: Int
    public var fabricatedReferenceCount: Int
    public var recoverySucceeded: Bool
    public var criticQualityScore: Double?
    public var timestamp: Date

    public init(
        id: UUID = UUID(),
        projectID: String,
        modelID: String,
        workerID: String,
        providerID: String,
        taskType: String,
        gateType: ExecutionGateKind,
        contextSizeRange: String = "8k-32k",
        toolRequirement: RepositoryAwareToolKind? = nil,
        failureCategory: GateOutcomeClassification? = nil,
        producedValidStructuredOutput: Bool,
        latencySeconds: Double,
        costPerAcceptedResultUSD: Double,
        retryCount: Int,
        fabricatedReferenceCount: Int,
        recoverySucceeded: Bool,
        criticQualityScore: Double? = nil,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.projectID = projectID
        self.modelID = modelID
        self.workerID = workerID
        self.providerID = providerID
        self.taskType = taskType
        self.gateType = gateType
        self.contextSizeRange = contextSizeRange
        self.toolRequirement = toolRequirement
        self.failureCategory = failureCategory
        self.producedValidStructuredOutput = producedValidStructuredOutput
        self.latencySeconds = latencySeconds
        self.costPerAcceptedResultUSD = costPerAcceptedResultUSD
        self.retryCount = retryCount
        self.fabricatedReferenceCount = fabricatedReferenceCount
        self.recoverySucceeded = recoverySucceeded
        self.criticQualityScore = criticQualityScore
        self.timestamp = timestamp
    }
}

public actor GateOutcomeLearningStore {
    private var observations: [EmpiricalGateRoutingObservation] = []
    private var criticCalibrations: [String: CriticQualityCalibrationRecord] = [:]

    public init() {}

    public func recordObservation(_ obs: EmpiricalGateRoutingObservation) {
        observations.append(obs)
    }

    public func recordCriticEvaluation(
        modelID: String,
        workerID: String,
        providerID: String,
        validatedFindings: Int,
        knownDefectsDetected: Int,
        knownDefectsTotal: Int,
        falsePositives: Int,
        totalClaims: Int,
        verifiedCitations: Int,
        fabricatedCitations: Int,
        approvedDeliverable: Bool
    ) {
        let key = "\(modelID)@\(workerID)"
        var rec = criticCalibrations[key] ?? CriticQualityCalibrationRecord(
            modelID: modelID,
            workerID: workerID,
            providerID: providerID,
            validatedFindingsCount: 0,
            knownDefectsDetected: 0,
            knownDefectsTotal: 0,
            falsePositiveCount: 0,
            totalClaimsEvaluated: 0,
            verifiedEvidenceCitations: 0,
            fabricatedCitations: 0,
            approvalsCount: 0,
            rejectionsCount: 0
        )
        rec.validatedFindingsCount += validatedFindings
        rec.knownDefectsDetected += knownDefectsDetected
        rec.knownDefectsTotal += knownDefectsTotal
        rec.falsePositiveCount += falsePositives
        rec.totalClaimsEvaluated += totalClaims
        rec.verifiedEvidenceCitations += verifiedCitations
        rec.fabricatedCitations += fabricatedCitations
        if approvedDeliverable {
            rec.approvalsCount += 1
        } else {
            rec.rejectionsCount += 1
        }
        criticCalibrations[key] = rec
    }

    public func criticCalibration(modelID: String, workerID: String) -> CriticQualityCalibrationRecord? {
        criticCalibrations["\(modelID)@\(workerID)"]
    }

    public func observations(for projectID: String) -> [EmpiricalGateRoutingObservation] {
        observations.filter { $0.projectID == projectID }
    }
}
