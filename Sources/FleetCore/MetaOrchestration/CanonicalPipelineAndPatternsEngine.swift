import Foundation

// MARK: - §2 Six Independent Architectural Dimensions

public enum PatternSelectionPolicyMode: String, Codable, Sendable, Equatable, CaseIterable {
    case automatic
    case explicit
}

public enum CrossIterationPatternMode: String, Codable, Sendable, Equatable, CaseIterable {
    case fixed
    case adaptive
}

public struct CanonicalPipelineDescriptor: Codable, Sendable, Equatable {
    public let canonicalPatternID: String
    public let requiredStages: [CanonicalPipelineStageID]

    public init(
        canonicalPatternID: String = OrchestrationPatternKind.fleetCanonical.rawValue,
        requiredStages: [CanonicalPipelineStageID] = CanonicalPipelineStageID.allCases
    ) {
        self.canonicalPatternID = canonicalPatternID
        self.requiredStages = requiredStages
    }
}

public struct OrchestrationPatternConfiguration: Codable, Sendable, Equatable {
    public var selectedPattern: OrchestrationPatternKind
    public var patternVersion: String
    public var stagePatterns: [CanonicalPipelineStageID: OrchestrationPatternKind]
    public var allowedSubpatterns: [OrchestrationPatternKind]
    public var selectionMode: PatternSelectionPolicyMode
    public var crossIterationMode: CrossIterationPatternMode
    public var maxParallelAgents: Int
    public var delegationDepthLimit: Int

    public init(
        selectedPattern: OrchestrationPatternKind = .fleetCanonical,
        patternVersion: String = "1.0.0",
        stagePatterns: [CanonicalPipelineStageID: OrchestrationPatternKind] = [:],
        allowedSubpatterns: [OrchestrationPatternKind] = OrchestrationPatternKind.allCases,
        selectionMode: PatternSelectionPolicyMode = .automatic,
        crossIterationMode: CrossIterationPatternMode = .adaptive,
        maxParallelAgents: Int = 4,
        delegationDepthLimit: Int = 2
    ) {
        self.selectedPattern = selectedPattern
        self.patternVersion = patternVersion
        self.stagePatterns = stagePatterns
        self.allowedSubpatterns = allowedSubpatterns
        self.selectionMode = selectionMode
        self.crossIterationMode = crossIterationMode
        self.maxParallelAgents = max(1, maxParallelAgents)
        self.delegationDepthLimit = max(1, delegationDepthLimit)
    }
}

public struct CanonicalRoutingPolicyConfiguration: Codable, Sendable, Equatable {
    public var policyName: String
    public var assignmentPolicyVersion: String
    public var controlPlaneInferenceAllowed: Bool
    public var fallbackScope: String
    public var pinnedPlannerPreference: String?
    public var requireDistinctCriticFromSynthesizer: Bool

    public init(
        policyName: String = "adaptive",
        assignmentPolicyVersion: String = "2.1.0",
        controlPlaneInferenceAllowed: Bool = false,
        fallbackScope: String = "explicit_authorization_only",
        pinnedPlannerPreference: String? = nil,
        requireDistinctCriticFromSynthesizer: Bool = true
    ) {
        self.policyName = policyName
        self.assignmentPolicyVersion = assignmentPolicyVersion
        self.controlPlaneInferenceAllowed = controlPlaneInferenceAllowed
        self.fallbackScope = fallbackScope
        self.pinnedPlannerPreference = pinnedPlannerPreference
        self.requireDistinctCriticFromSynthesizer = requireDistinctCriticFromSynthesizer
    }
}

public struct CanonicalIterationPolicyConfiguration: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var strategy: String
    public var maxIterations: Int
    public var convergenceThreshold: Double
    public var stopConditions: [String]

    public init(
        enabled: Bool = false,
        strategy: String = "output_as_next_input",
        maxIterations: Int = 3,
        convergenceThreshold: Double = 0.01,
        stopConditions: [String] = ["objective_complete", "iteration_budget_exhausted", "no_measurable_progress"]
    ) {
        self.enabled = enabled
        self.strategy = strategy
        self.maxIterations = max(1, maxIterations)
        self.convergenceThreshold = convergenceThreshold
        self.stopConditions = stopConditions
    }
}

public struct CanonicalCompletionPolicyConfiguration: Codable, Sendable, Equatable {
    public var adjudicationRequired: Bool
    public var mandatoryGatesMustPass: Bool
    public var synthesizerMandatory: Bool
    public var criticMandatory: Bool
    public var authorizedDecisions: [String]

    public init(
        adjudicationRequired: Bool = true,
        mandatoryGatesMustPass: Bool = true,
        synthesizerMandatory: Bool = true,
        criticMandatory: Bool = true,
        authorizedDecisions: [String] = ["complete", "continue", "replan_requested", "blocked", "failed", "human_review_required"]
    ) {
        self.adjudicationRequired = adjudicationRequired
        self.mandatoryGatesMustPass = mandatoryGatesMustPass
        self.synthesizerMandatory = synthesizerMandatory
        self.criticMandatory = criticMandatory
        self.authorizedDecisions = authorizedDecisions
    }
}

/// §2 Six independently configurable and composable architectural dimensions.
public struct CanonicalArchitecturalDimensions: Codable, Sendable, Equatable {
    public var operatingMode: OperatingModeID
    public let canonicalPipeline: CanonicalPipelineDescriptor
    public var orchestrationPattern: OrchestrationPatternConfiguration
    public var routingPolicy: CanonicalRoutingPolicyConfiguration
    public var iterationPolicy: CanonicalIterationPolicyConfiguration
    public let completionPolicy: CanonicalCompletionPolicyConfiguration

    public init(
        operatingMode: OperatingModeID = .execution,
        canonicalPipeline: CanonicalPipelineDescriptor = CanonicalPipelineDescriptor(),
        orchestrationPattern: OrchestrationPatternConfiguration = OrchestrationPatternConfiguration(),
        routingPolicy: CanonicalRoutingPolicyConfiguration = CanonicalRoutingPolicyConfiguration(),
        iterationPolicy: CanonicalIterationPolicyConfiguration = CanonicalIterationPolicyConfiguration(),
        completionPolicy: CanonicalCompletionPolicyConfiguration = CanonicalCompletionPolicyConfiguration()
    ) {
        self.operatingMode = operatingMode
        self.canonicalPipeline = canonicalPipeline
        self.orchestrationPattern = orchestrationPattern
        self.routingPolicy = routingPolicy
        self.iterationPolicy = iterationPolicy
        self.completionPolicy = completionPolicy
    }

    /// Changing the orchestration pattern never alters operatingMode, canonicalPipeline,
    /// iterationPolicy, or completionPolicy.
    public func withOrchestrationPattern(_ pattern: OrchestrationPatternKind) -> CanonicalArchitecturalDimensions {
        var copy = self
        copy.orchestrationPattern.selectedPattern = pattern
        copy.orchestrationPattern.selectionMode = .explicit
        return copy
    }
}

// MARK: - §5 Six Canonical Stages & Stage I/O Contracts

public enum CanonicalPipelineStageID: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case prompt
    case planner
    case execute
    case synthesizer
    case critic
    case result

    public var id: String { rawValue }

    public var stageNumber: Int {
        switch self {
        case .prompt: 1
        case .planner: 2
        case .execute: 3
        case .synthesizer: 4
        case .critic: 5
        case .result: 6
        }
    }

    public var displayName: String {
        switch self {
        case .prompt: "Prompt"
        case .planner: "Planner"
        case .execute: "Execute"
        case .synthesizer: "Synthesizer"
        case .critic: "Critic"
        case .result: "Result"
        }
    }

    public var isDeterministicControlPlaneEligible: Bool {
        self == .prompt || self == .result
    }
}

/// Stage 01 Output (`Prompt`)
public struct ValidatedExecutionIntent: Codable, Sendable, Equatable {
    public let intentID: String
    public let originalUserPrompt: String
    public let executionIntent: TypedExecutionIntent
    public let operatingMode: OperatingModeID
    public let projectID: String
    public let projectUUID: String
    public let repositoryID: String
    public let repositoryPath: String
    public let branch: String
    public let commitSHA: String
    public let acceptanceCriteria: [AcceptanceCriterion]
    public let preferredPattern: OrchestrationPatternKind?
    public let iterationPolicy: CanonicalIterationPolicyConfiguration
    public let budget: ExecutionBudget
    public let preflightPassed: Bool
    public let contextHash: String

    public init(
        intentID: String = UUID().uuidString,
        originalUserPrompt: String,
        executionIntent: TypedExecutionIntent,
        operatingMode: OperatingModeID,
        projectID: String,
        projectUUID: String,
        repositoryID: String,
        repositoryPath: String,
        branch: String,
        commitSHA: String,
        acceptanceCriteria: [AcceptanceCriterion],
        preferredPattern: OrchestrationPatternKind? = nil,
        iterationPolicy: CanonicalIterationPolicyConfiguration = CanonicalIterationPolicyConfiguration(),
        budget: ExecutionBudget = ExecutionBudget(),
        preflightPassed: Bool,
        contextHash: String
    ) {
        self.intentID = intentID
        self.originalUserPrompt = originalUserPrompt
        self.executionIntent = executionIntent
        self.operatingMode = operatingMode
        self.projectID = projectID
        self.projectUUID = projectUUID
        self.repositoryID = repositoryID
        self.repositoryPath = repositoryPath
        self.branch = branch
        self.commitSHA = commitSHA
        self.acceptanceCriteria = acceptanceCriteria
        self.preferredPattern = preferredPattern
        self.iterationPolicy = iterationPolicy
        self.budget = budget
        self.preflightPassed = preflightPassed
        self.contextHash = contextHash
    }
}

public struct PlannedTaskSpecification: Codable, Sendable, Equatable, Identifiable {
    public var id: String { taskID }
    public let taskID: String
    public let title: String
    public let instruction: String
    public let dependencies: [String]
    public let estimatedComplexity: Double
    public let requiredCapabilities: [String]
    public let proposedWorkerID: String?
    public let expectedDeliverable: String

    public init(
        taskID: String,
        title: String,
        instruction: String,
        dependencies: [String] = [],
        estimatedComplexity: Double = 0.5,
        requiredCapabilities: [String] = ["reasoning"],
        proposedWorkerID: String? = nil,
        expectedDeliverable: String = "Grounded artifact"
    ) {
        self.taskID = taskID
        self.title = title
        self.instruction = instruction
        self.dependencies = dependencies
        self.estimatedComplexity = estimatedComplexity
        self.requiredCapabilities = requiredCapabilities
        self.proposedWorkerID = proposedWorkerID
        self.expectedDeliverable = expectedDeliverable
    }
}

/// Stage 02 Output (`Planner`)
public struct ValidatedExecutionPlan: Codable, Sendable, Equatable {
    public let planID: String
    public let intentID: String
    public let tasks: [PlannedTaskSpecification]
    public let proposedPattern: OrchestrationPatternKind
    public let authorizedPattern: OrchestrationPatternKind
    public let verificationRequirements: [String]
    public let wazirDecisionID: String
    public let authorizedPlannerAssignment: WazirRoleAssignment
    public let observedPlannerModel: String
    public let observedPlannerProvider: String
    public let observedPlannerHost: String
    public let wazirAuthorized: Bool

    public init(
        planID: String = UUID().uuidString,
        intentID: String,
        tasks: [PlannedTaskSpecification],
        proposedPattern: OrchestrationPatternKind,
        authorizedPattern: OrchestrationPatternKind,
        verificationRequirements: [String],
        wazirDecisionID: String,
        authorizedPlannerAssignment: WazirRoleAssignment,
        observedPlannerModel: String,
        observedPlannerProvider: String,
        observedPlannerHost: String,
        wazirAuthorized: Bool = true
    ) {
        self.planID = planID
        self.intentID = intentID
        self.tasks = tasks
        self.proposedPattern = proposedPattern
        self.authorizedPattern = authorizedPattern
        self.verificationRequirements = verificationRequirements
        self.wazirDecisionID = wazirDecisionID
        self.authorizedPlannerAssignment = authorizedPlannerAssignment
        self.observedPlannerModel = observedPlannerModel
        self.observedPlannerProvider = observedPlannerProvider
        self.observedPlannerHost = observedPlannerHost
        self.wazirAuthorized = wazirAuthorized
    }
}

public struct ExecutedTaskArtifact: Codable, Sendable, Equatable, Identifiable {
    public var id: String { taskID }
    public let taskID: String
    public let title: String
    public let outputText: String
    public let workerID: String
    public let modelID: String
    public let providerID: String
    public let hostID: String
    public let repositoryRevision: String
    public let succeeded: Bool
    public let failureReason: String?
    public let tokensUsed: Int
    public let durationSeconds: Double
    public let artifactIDs: [String]

    public init(
        taskID: String,
        title: String,
        outputText: String,
        workerID: String,
        modelID: String,
        providerID: String,
        hostID: String,
        repositoryRevision: String,
        succeeded: Bool,
        failureReason: String? = nil,
        tokensUsed: Int = 0,
        durationSeconds: Double = 0,
        artifactIDs: [String] = []
    ) {
        self.taskID = taskID
        self.title = title
        self.outputText = outputText
        self.workerID = workerID
        self.modelID = modelID
        self.providerID = providerID
        self.hostID = hostID
        self.repositoryRevision = repositoryRevision
        self.succeeded = succeeded
        self.failureReason = failureReason
        self.tokensUsed = tokensUsed
        self.durationSeconds = durationSeconds
        self.artifactIDs = artifactIDs
    }
}

/// Stage 03 Output (`Execute`)
public struct ExecutionArtifactSet: Codable, Sendable, Equatable {
    public let artifactSetID: String
    public let planID: String
    public let patternExecuted: OrchestrationPatternKind
    public let taskArtifacts: [ExecutedTaskArtifact]
    public let modifiedFiles: [String]
    public let toolEvidence: [ToolExecutionEvidence]
    public let recoveryEvents: [String]
    public let repositoryRevisionsObserved: [String]

    public var hasMixedRepositoryRevisions: Bool {
        Set(repositoryRevisionsObserved.filter { !$0.isEmpty }).count > 1
    }

    public init(
        artifactSetID: String = UUID().uuidString,
        planID: String,
        patternExecuted: OrchestrationPatternKind,
        taskArtifacts: [ExecutedTaskArtifact],
        modifiedFiles: [String] = [],
        toolEvidence: [ToolExecutionEvidence] = [],
        recoveryEvents: [String] = [],
        repositoryRevisionsObserved: [String] = []
    ) {
        self.artifactSetID = artifactSetID
        self.planID = planID
        self.patternExecuted = patternExecuted
        self.taskArtifacts = taskArtifacts
        self.modifiedFiles = modifiedFiles
        self.toolEvidence = toolEvidence
        self.recoveryEvents = recoveryEvents
        self.repositoryRevisionsObserved = repositoryRevisionsObserved
    }
}

/// Stage 04 Output (`Synthesizer`)
public struct SynthesizedDeliverable: Codable, Sendable, Equatable {
    public let deliverableID: String
    public let artifactSetID: String
    public let candidateDeliverableText: String
    public let workerFindingProvenance: [String: [String]]
    public let inspectedRevision: String
    public let supportingArtifactIDs: [String]
    public let failedTaskIDs: [String]
    public let missingEvidence: [String]
    public let unresolvedDisagreements: [String]
    public let requiresAdditionalExecution: Bool
    public let synthesizerModelID: String
    public let synthesizerHostID: String
    public let manifestHash: String

    public init(
        deliverableID: String = UUID().uuidString,
        artifactSetID: String,
        candidateDeliverableText: String,
        workerFindingProvenance: [String: [String]],
        inspectedRevision: String,
        supportingArtifactIDs: [String],
        failedTaskIDs: [String] = [],
        missingEvidence: [String] = [],
        unresolvedDisagreements: [String] = [],
        requiresAdditionalExecution: Bool = false,
        synthesizerModelID: String,
        synthesizerHostID: String
    ) {
        self.deliverableID = deliverableID
        self.artifactSetID = artifactSetID
        self.candidateDeliverableText = candidateDeliverableText
        self.workerFindingProvenance = workerFindingProvenance
        self.inspectedRevision = inspectedRevision
        self.supportingArtifactIDs = supportingArtifactIDs
        self.failedTaskIDs = failedTaskIDs
        self.missingEvidence = missingEvidence
        self.unresolvedDisagreements = unresolvedDisagreements
        self.requiresAdditionalExecution = requiresAdditionalExecution
        self.synthesizerModelID = synthesizerModelID
        self.synthesizerHostID = synthesizerHostID
        self.manifestHash = PromptHashing.sha256([
            artifactSetID,
            inspectedRevision,
            candidateDeliverableText,
            supportingArtifactIDs.joined(separator: ",")
        ].joined(separator: "|"))
    }
}

public enum AuthorizedCriticDisposition: String, Codable, Sendable, CaseIterable, Equatable {
    case pass = "PASS"
    case passWithWarnings = "PASS_WITH_WARNINGS"
    case requiresReexecution = "REQUIRES_REEXECUTION"
    case requiresResynthesis = "REQUIRES_RESYNTHESIS"
    case requiresReplanning = "REQUIRES_REPLANNING"
    case requiresIndependentReview = "REQUIRES_INDEPENDENT_REVIEW"
    case blocked = "BLOCKED"
    case failed = "FAILED"
}

/// Stage 05 Output (`Critic`)
public struct CriticAssessment: Codable, Sendable, Equatable {
    public let assessmentID: String
    public let deliverableID: String
    public let findings: [String]
    public let evidenceReferences: [String]
    public let highestSeverity: AuditSeverity
    public let passedGates: [String]
    public let failedGates: [String]
    public let requiredCorrections: [String]
    public let remainingRisks: [String]
    public let recommendedDisposition: AuthorizedCriticDisposition
    public let criticVerdict: CriticParseResult
    public let criticModelID: String
    public let criticProviderID: String
    public let criticHostID: String
    public let independentOfSynthesizer: Bool

    /// `PASS_WITH_WARNINGS` is permitted ONLY when all mandatory gates pass (`failedGates.isEmpty`).
    public var isDispositionValid: Bool {
        if recommendedDisposition == .passWithWarnings || recommendedDisposition == .pass {
            return failedGates.isEmpty
        }
        return true
    }

    public init(
        assessmentID: String = UUID().uuidString,
        deliverableID: String,
        findings: [String],
        evidenceReferences: [String],
        highestSeverity: AuditSeverity = .info,
        passedGates: [String],
        failedGates: [String],
        requiredCorrections: [String] = [],
        remainingRisks: [String] = [],
        recommendedDisposition: AuthorizedCriticDisposition,
        criticVerdict: CriticParseResult,
        criticModelID: String,
        criticProviderID: String,
        criticHostID: String,
        independentOfSynthesizer: Bool
    ) {
        self.assessmentID = assessmentID
        self.deliverableID = deliverableID
        self.findings = findings
        self.evidenceReferences = evidenceReferences
        self.highestSeverity = highestSeverity
        self.passedGates = passedGates
        self.failedGates = failedGates
        self.requiredCorrections = requiredCorrections
        self.remainingRisks = remainingRisks
        self.recommendedDisposition = recommendedDisposition
        self.criticVerdict = criticVerdict
        self.criticModelID = criticModelID
        self.criticProviderID = criticProviderID
        self.criticHostID = criticHostID
        self.independentOfSynthesizer = independentOfSynthesizer
    }
}

public enum ExecutionCompletionGranularity: String, Codable, Sendable, Equatable {
    case stageCompleted = "stage_completed"
    case iterationCompleted = "iteration_completed"
    case workflowCompleted = "workflow_completed"
    case partialDeliverable = "partial_deliverable"
    case blockedExecution = "blocked_execution"
    case failedExecution = "failed_execution"
    case cancelledExecution = "cancelled_execution"
}

public struct WazirContinuationDecision: Codable, Sendable, Equatable {
    public let decisionID: String
    public let action: String // "complete_workflow", "continue_loop", "recover_stage", "block", "fail"
    public let reason: String
    public let nextIterationNumber: Int?
    public let nextPattern: OrchestrationPatternKind?
    public let decidedAtUTC: String

    public init(
        decisionID: String = UUID().uuidString,
        action: String,
        reason: String,
        nextIterationNumber: Int? = nil,
        nextPattern: OrchestrationPatternKind? = nil,
        decidedAtUTC: String = ExactTimestampFormatter.utcISO8601()
    ) {
        self.decisionID = decisionID
        self.action = action
        self.reason = reason
        self.nextIterationNumber = nextIterationNumber
        self.nextPattern = nextPattern
        self.decidedAtUTC = decidedAtUTC
    }
}

/// Stage 06 Output (`Result`)
public struct AdjudicatedExecutionResult: Codable, Sendable, Equatable {
    public let resultID: String
    public let iterationNumber: Int
    public let deliverable: SynthesizedDeliverable
    public let criticAssessment: CriticAssessment
    public let verification: DeliverableVerification
    public let adjudication: IterationDecision
    public let completionGranularity: ExecutionCompletionGranularity
    public let continuationDecision: WazirContinuationDecision
    public let remainingIssues: [String]
    public let totalCostUSD: Double
    public let totalTokens: Int
    public let durationSeconds: Double

    /// A failed or incomplete execution may produce a diagnostic result, never a verified successful deliverable.
    public var isVerifiedSuccessfulDeliverable: Bool {
        adjudication.outcome == .completed
            && verification.verdict == .passed
            && verification.violations.isEmpty
            && criticAssessment.isDispositionValid
    }

    public init(
        resultID: String = UUID().uuidString,
        iterationNumber: Int,
        deliverable: SynthesizedDeliverable,
        criticAssessment: CriticAssessment,
        verification: DeliverableVerification,
        adjudication: IterationDecision,
        completionGranularity: ExecutionCompletionGranularity,
        continuationDecision: WazirContinuationDecision,
        remainingIssues: [String] = [],
        totalCostUSD: Double = 0,
        totalTokens: Int = 0,
        durationSeconds: Double = 0
    ) {
        self.resultID = resultID
        self.iterationNumber = iterationNumber
        self.deliverable = deliverable
        self.criticAssessment = criticAssessment
        self.verification = verification
        self.adjudication = adjudication
        self.completionGranularity = completionGranularity
        self.continuationDecision = continuationDecision
        self.remainingIssues = remainingIssues
        self.totalCostUSD = totalCostUSD
        self.totalTokens = totalTokens
        self.durationSeconds = durationSeconds
    }
}

// MARK: - §3 & §12 Wazir Authoritative Per-Role Model Selection

public struct WazirWorkerCandidate: Codable, Sendable, Equatable {
    public let workerID: String
    public let modelID: String
    public let providerID: String
    public let hostID: String
    public let isControlPlaneHost: Bool
    public let isOnline: Bool
    public let isLoaded: Bool
    public let supportsTools: Bool
    public let supportsStructuredOutput: Bool
    public let hasRepositoryAccess: Bool
    public let estimatedCostPer1kTokensUSD: Double
    public let estimatedLatencyMs: Double
    public let historicalSuccessRate: Double?
    public let policyAllowed: Bool
    public let memoryGB: Int

    public init(
        workerID: String,
        modelID: String,
        providerID: String,
        hostID: String,
        isControlPlaneHost: Bool = false,
        isOnline: Bool = true,
        isLoaded: Bool = true,
        supportsTools: Bool = true,
        supportsStructuredOutput: Bool = true,
        hasRepositoryAccess: Bool = true,
        estimatedCostPer1kTokensUSD: Double = 0.0,
        estimatedLatencyMs: Double = 800,
        historicalSuccessRate: Double? = nil,
        policyAllowed: Bool = true,
        memoryGB: Int = 64
    ) {
        self.workerID = workerID
        self.modelID = modelID
        self.providerID = providerID
        self.hostID = hostID
        self.isControlPlaneHost = isControlPlaneHost
        self.isOnline = isOnline
        self.isLoaded = isLoaded
        self.supportsTools = supportsTools
        self.supportsStructuredOutput = supportsStructuredOutput
        self.hasRepositoryAccess = hasRepositoryAccess
        self.estimatedCostPer1kTokensUSD = estimatedCostPer1kTokensUSD
        self.estimatedLatencyMs = estimatedLatencyMs
        self.historicalSuccessRate = historicalSuccessRate
        self.policyAllowed = policyAllowed
        self.memoryGB = memoryGB
    }
}

public struct WazirRoleAssignment: Codable, Sendable, Equatable {
    public let role: CanonicalPipelineStageID
    public let modelID: String
    public let providerID: String
    public let hostID: String
    public let workerID: String
    public let decisionID: String
    public let rationale: String
    public let wasUserPinned: Bool
    public let fallbackWorkerIDs: [String]
}

public struct WazirRoleSelectionOutcome: Codable, Sendable, Equatable {
    public let authorized: Bool
    public let assignments: [CanonicalPipelineStageID: WazirRoleAssignment]
    public let excludedCandidates: [String: String]
    public let blockerReason: String?
    public let decisionID: String
}

/// Wazir's authoritative per-role model selector.
/// Never defaults unconditionally to Gemini or the local MacBook Pro control plane.
public enum WazirRoleAssignmentEngine {
    public static func authorizeAssignments(
        candidates: [WazirWorkerCandidate],
        routingPolicy: CanonicalRoutingPolicyConfiguration,
        requiresRepositoryAccess: Bool,
        operatingMode: OperatingModeID
    ) -> WazirRoleSelectionOutcome {
        let decisionID = "wazir-dec-\(UUID().uuidString.prefix(8))"
        var excluded: [String: String] = [:]
        var eligible: [WazirWorkerCandidate] = []

        for c in candidates {
            if c.isControlPlaneHost && !routingPolicy.controlPlaneInferenceAllowed {
                excluded[c.workerID] = "control_plane_inference_denied: MacBook Pro control plane cannot run inference or repository workloads"
                continue
            }
            if !c.isOnline {
                excluded[c.workerID] = "worker_offline"
                continue
            }
            if !c.policyAllowed {
                excluded[c.workerID] = "policy_denied"
                continue
            }
            if requiresRepositoryAccess && !c.hasRepositoryAccess {
                excluded[c.workerID] = "missing_repository_authorization"
                continue
            }
            eligible.append(c)
        }

        guard !eligible.isEmpty else {
            return WazirRoleSelectionOutcome(
                authorized: false,
                assignments: [:],
                excludedCandidates: excluded,
                blockerReason: "BLOCKED: No eligible remote/authorized worker candidates available for \(operatingMode.rawValue). Excluded: \(excluded.count) candidate(s).",
                decisionID: decisionID
            )
        }

        func score(_ c: WazirWorkerCandidate, role: CanonicalPipelineStageID) -> Double {
            var s = c.isLoaded ? 40.0 : 10.0
            if c.supportsStructuredOutput { s += 20.0 }
            if c.supportsTools { s += 15.0 }
            if let hist = c.historicalSuccessRate {
                s += hist * 50.0
            }
            // Simplicity & efficiency: avoid unnecessary cost when local remote GPU fits
            s -= c.estimatedCostPer1kTokensUSD * 100.0
            s -= min(20.0, c.estimatedLatencyMs / 500.0)
            if role == .planner, let pin = routingPolicy.pinnedPlannerPreference?.lowercased(), !pin.isEmpty {
                if c.modelID.lowercased() == pin || c.workerID.lowercased() == pin {
                    s += 60.0
                }
            }
            return s
        }

        let plannerSorted = eligible.sorted { score($0, role: .planner) > score($1, role: .planner) }
        guard let planner = plannerSorted.first else {
            return WazirRoleSelectionOutcome(
                authorized: false,
                assignments: [:],
                excludedCandidates: excluded,
                blockerReason: "BLOCKED: No eligible Planner candidate available.",
                decisionID: decisionID
            )
        }

        let execSorted = eligible.sorted { score($0, role: .execute) > score($1, role: .execute) }
        let executor = execSorted.first ?? planner

        let synthSorted = eligible.sorted { score($0, role: .synthesizer) > score($1, role: .synthesizer) }
        let synthesizer = synthSorted.first ?? planner

        let criticPool: [WazirWorkerCandidate]
        if routingPolicy.requireDistinctCriticFromSynthesizer {
            let distinct = eligible.filter { $0.modelID != synthesizer.modelID || $0.providerID != synthesizer.providerID || $0.hostID != synthesizer.hostID }
            criticPool = distinct.isEmpty ? eligible : distinct
        } else {
            criticPool = eligible
        }
        let criticSorted = criticPool.sorted { score($0, role: .critic) > score($1, role: .critic) }
        let critic = criticSorted.first ?? synthesizer

        let plannerPinned: Bool = if let pin = routingPolicy.pinnedPlannerPreference?.lowercased(), !pin.isEmpty {
            planner.modelID.lowercased() == pin || planner.workerID.lowercased() == pin
        } else {
            false
        }

        let assignments: [CanonicalPipelineStageID: WazirRoleAssignment] = [
            .planner: WazirRoleAssignment(
                role: .planner,
                modelID: planner.modelID,
                providerID: planner.providerID,
                hostID: planner.hostID,
                workerID: planner.workerID,
                decisionID: decisionID,
                rationale: plannerPinned
                    ? "Authorized user-pinned Planner '\(planner.modelID)' on '\(planner.hostID)'."
                    : "Selected highest-scoring eligible Planner '\(planner.modelID)' on '\(planner.hostID)' without unconditional provider defaults.",
                wasUserPinned: plannerPinned,
                fallbackWorkerIDs: plannerSorted.dropFirst().map(\.workerID)
            ),
            .execute: WazirRoleAssignment(
                role: .execute,
                modelID: executor.modelID,
                providerID: executor.providerID,
                hostID: executor.hostID,
                workerID: executor.workerID,
                decisionID: decisionID,
                rationale: "Selected eligible Execute worker '\(executor.modelID)' on '\(executor.hostID)'.",
                wasUserPinned: false,
                fallbackWorkerIDs: execSorted.dropFirst().map(\.workerID)
            ),
            .synthesizer: WazirRoleAssignment(
                role: .synthesizer,
                modelID: synthesizer.modelID,
                providerID: synthesizer.providerID,
                hostID: synthesizer.hostID,
                workerID: synthesizer.workerID,
                decisionID: decisionID,
                rationale: "Selected eligible Synthesizer '\(synthesizer.modelID)' on '\(synthesizer.hostID)'.",
                wasUserPinned: false,
                fallbackWorkerIDs: synthSorted.dropFirst().map(\.workerID)
            ),
            .critic: WazirRoleAssignment(
                role: .critic,
                modelID: critic.modelID,
                providerID: critic.providerID,
                hostID: critic.hostID,
                workerID: critic.workerID,
                decisionID: decisionID,
                rationale: critic.modelID != synthesizer.modelID
                    ? "Selected independent Critic '\(critic.modelID)' on '\(critic.hostID)' distinct from Synthesizer."
                    : "Selected Critic '\(critic.modelID)' on '\(critic.hostID)' (isolated review context).",
                wasUserPinned: false,
                fallbackWorkerIDs: criticSorted.dropFirst().map(\.workerID)
            ),
        ]

        return WazirRoleSelectionOutcome(
            authorized: true,
            assignments: assignments,
            excludedCandidates: excluded,
            blockerReason: nil,
            decisionID: decisionID
        )
    }
}
