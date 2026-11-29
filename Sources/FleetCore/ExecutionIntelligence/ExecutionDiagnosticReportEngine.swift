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
    case uploaded = "Uploaded"
    case uploadFailed = "Upload failed"
    case uploadDisabled = "Upload disabled"
}

// MARK: - 2. Report Sections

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
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.5.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "dev"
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

public struct DiagnosticFailureAnalysisSection: Codable, Sendable, Equatable {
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
    public var recoveryOutcome: String
    public var remediationGuidance: String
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
        wazirVersion: String = "1.0.0",
        deepseekVersion: String = "1.0.0",
        featureFlags: FleetFeatureFlags = FleetFeatureFlags(),
        leaseState: String? = nil,
        checkpointReference: String? = nil,
        budgetSnapshot: String? = nil,
        workerInventorySnapshot: [String] = [],
        candidateWorkers: [String] = [],
        excludedWorkers: [String] = [],
        routingDecision: String? = nil,
        isPrivateTask: Bool = false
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
        self.wazirVersion = try c.decodeIfPresent(String.self, forKey: .wazirVersion) ?? "1.0.0"
        self.deepseekVersion = try c.decodeIfPresent(String.self, forKey: .deepseekVersion) ?? "1.0.0"
        self.featureFlags = try c.decodeIfPresent(FleetFeatureFlags.self, forKey: .featureFlags) ?? FleetFeatureFlags()
        self.leaseState = try c.decodeIfPresent(String.self, forKey: .leaseState)
        self.checkpointReference = try c.decodeIfPresent(String.self, forKey: .checkpointReference)
        self.budgetSnapshot = try c.decodeIfPresent(String.self, forKey: .budgetSnapshot)
        self.workerInventorySnapshot = try c.decodeIfPresent([String].self, forKey: .workerInventorySnapshot) ?? []
        self.candidateWorkers = try c.decodeIfPresent([String].self, forKey: .candidateWorkers) ?? []
        self.excludedWorkers = try c.decodeIfPresent([String].self, forKey: .excludedWorkers) ?? []
        self.routingDecision = try c.decodeIfPresent(String.self, forKey: .routingDecision)
        self.isPrivateTask = try c.decodeIfPresent(Bool.self, forKey: .isPrivateTask) ?? false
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
            "- **Trigger**: `\(trigger.rawValue)` · **State**: `\(unifiedState.rawValue)` · **Generated**: \(generatedAtUTC)",
            "- **Delivery Status**: \(deliveryStatus.rawValue)\(isPrivateTask ? " · 🔒 Private Task (local-only)" : "")",
            "- **Wazir / DeepSeek**: `\(wazirVersion)` / `\(deepseekVersion)` · **Routing**: \(routingDecision ?? "Not measured")",
            "- **Lease / Checkpoint / Budget**: \(leaseState ?? "None") · \(checkpointReference ?? "None") · \(budgetSnapshot ?? "Not measured")",
            "",
            "## Root Cause & Failure Analysis",
            "- **Error Code**: `\(failureAnalysis.errorCode)` (\(failureAnalysis.errorCategory) · \(failureAnalysis.severity))",
            "- **Failing Component**: `\(failureAnalysis.failingComponent)`",
            "- **Failed Invariant**: \(failureAnalysis.failedInvariant)",
            "- **Probable Cause**: \(failureAnalysis.probableCauseHypothesis)",
            "- **Recovery Action**: \(failureAnalysis.recoveryAction) → \(failureAnalysis.recoveryOutcome)",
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
            "- **Duration**: \(String(format: "%.2fs", executionTimeline.durationSeconds)) · **Tokens**: \(modelAndResourceDiagnostics.totalTokens) · **Retries**: \(modelAndResourceDiagnostics.totalRetries)",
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
        wazirVersion: String = "1.0.0",
        deepseekVersion: String = "1.0.0",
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
        wazirVersion: String = "1.0.0",
        deepseekVersion: String = "1.0.0",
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

        let failingComponent: String
        if !(record.preflight?.violations.isEmpty ?? true) {
            failingComponent = "RepositoryPreflight"
        } else if hasContextFailure {
            failingComponent = "ProjectContextResolution / DeliverableVerifier"
        } else if record.latest?.verification.violations.isEmpty == false {
            failingComponent = "DeliverableVerifier"
        } else if record.latest?.criticVerdict?.nextAction == .recoverContext {
            failingComponent = "CriticAdjudication"
        } else {
            failingComponent = "ObjectiveLoopRunner"
        }

        let errCode: String
        let errCat: String
        if hasContextFailure {
            errCode = "ERR_PROJECT_CONTEXT_MISMATCH"
            errCat = "context_isolation"
        } else if violations.contains(where: { $0.gate == .workerUnavailable }) {
            errCode = "ERR_WORKER_UNAVAILABLE"
            errCat = "worker_infrastructure"
        } else if trigger == .modelTimedOut {
            errCode = "ERR_TIMEOUT"
            errCat = "model_timeout"
        } else {
            errCode = "ERR_\(trigger.rawValue.uppercased())"
            errCat = record.attribution.rawValue
        }

        let hypothesis: String
        if hasContextFailure {
            hypothesis = "Hypothesis: Execution bound to '\(actName)' (\(actPath)) instead of selected project '\(expName)' (\(expPath)), or a worker returned evidence from an unrelated repository."
        } else if !record.blockers.isEmpty {
            hypothesis = "Hypothesis: Mandatory integrity gate blocked completion: \(record.blockers.first ?? "")."
        } else {
            hypothesis = "Hypothesis: Execution triggered diagnostic capture via \(trigger.rawValue): \(record.reason)"
        }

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
            failingComponent: failingComponent,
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
            workers: workerDiagnostics,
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
            errorCode: errCode,
            errorCategory: errCat,
            severity: hasContextFailure ? "critical" : (record.outcome == .completed ? "info" : "high"),
            sanitizedStackTrace: Thread.callStackSymbols.prefix(8).map { String($0.prefix(160)) },
            failingComponent: failingComponent,
            failedInvariant: violations.first?.detail ?? record.reason,
            relatedExecutionEvents: record.blockers,
            probableCauseHypothesis: hypothesis,
            recoveryAction: record.recoveryAttempts > 0 ? "preflight_recovery" : "none",
            recoveryOutcome: record.outcome.rawValue,
            remediationGuidance: hasContextFailure
                ? "Verify the selected project in Project Switcher matches '\(expPath)' and re-run preflight."
                : record.reason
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

        return ExecutionDiagnosticReport(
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
            leaseState: leaseState,
            checkpointReference: checkpointReference,
            budgetSnapshot: budgetSnapshot,
            workerInventorySnapshot: workerInventorySnapshot,
            candidateWorkers: candidateWorkers,
            excludedWorkers: excludedWorkers,
            routingDecision: routingDecision,
            isPrivateTask: isPrivateTask
        )
    }
}
