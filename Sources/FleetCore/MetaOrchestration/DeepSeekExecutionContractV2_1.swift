import Foundation

// MARK: - §9 Versioned DeepSeek Harness Execution Contract (v2.1)

public struct DeepSeekContractAuthority: Codable, Sendable, Equatable {
    public var controlPlane: String
    public var metaHarness: String
    public var agentRuntime: String
    public var policyVersion: String
    public var fleetVersion: String
    public var wazirVersion: String
    public var deepseekRuntimeVersion: String
    public var orchestrationDecisionID: String
    public var contractHash: String
    public var authorizationScope: String

    public init(
        controlPlane: String = "fleet",
        metaHarness: String = "wazir",
        agentRuntime: String = "deepseek",
        policyVersion: String = "2.1.0",
        fleetVersion: String = "1.9.0",
        wazirVersion: String = "0.5.0",
        deepseekRuntimeVersion: String = "0.1.6-alpha.2",
        orchestrationDecisionID: String,
        contractHash: String = "",
        authorizationScope: String = "project_scoped_remote_execution"
    ) {
        self.controlPlane = controlPlane
        self.metaHarness = metaHarness
        self.agentRuntime = agentRuntime
        self.policyVersion = policyVersion
        self.fleetVersion = fleetVersion
        self.wazirVersion = wazirVersion
        self.deepseekRuntimeVersion = deepseekRuntimeVersion
        self.orchestrationDecisionID = orchestrationDecisionID
        self.contractHash = contractHash
        self.authorizationScope = authorizationScope
    }
}

public struct DeepSeekContractExecution: Codable, Sendable, Equatable {
    public var workflowID: String
    public var executionID: String
    public var parentExecutionID: String?
    public var iterationID: String
    public var iterationNumber: Int
    public var attemptNumber: Int

    public init(
        workflowID: String,
        executionID: String,
        parentExecutionID: String? = nil,
        iterationID: String,
        iterationNumber: Int,
        attemptNumber: Int = 1
    ) {
        self.workflowID = workflowID
        self.executionID = executionID
        self.parentExecutionID = parentExecutionID
        self.iterationID = iterationID
        self.iterationNumber = max(1, iterationNumber)
        self.attemptNumber = max(1, attemptNumber)
    }
}

public struct DeepSeekContractProject: Codable, Sendable, Equatable {
    public var projectID: String
    public var repositoryID: String
    public var repositoryURL: String
    public var repositoryPath: String
    public var branch: String
    public var commitSHA: String
    public var workspaceID: String

    public init(
        projectID: String,
        repositoryID: String,
        repositoryURL: String,
        repositoryPath: String,
        branch: String,
        commitSHA: String,
        workspaceID: String = "main"
    ) {
        self.projectID = projectID
        self.repositoryID = repositoryID
        self.repositoryURL = repositoryURL
        self.repositoryPath = repositoryPath
        self.branch = branch
        self.commitSHA = commitSHA
        self.workspaceID = workspaceID
    }
}

public struct DeepSeekContractObjective: Codable, Sendable, Equatable {
    public var originalUserPrompt: String
    public var operatingMode: OperatingModeID
    public var currentTask: String
    public var acceptanceCriteria: [String]
    public var expectedDeliverables: [String]

    public init(
        originalUserPrompt: String,
        operatingMode: OperatingModeID,
        currentTask: String,
        acceptanceCriteria: [String],
        expectedDeliverables: [String]
    ) {
        self.originalUserPrompt = originalUserPrompt
        self.operatingMode = operatingMode
        self.currentTask = currentTask
        self.acceptanceCriteria = acceptanceCriteria
        self.expectedDeliverables = expectedDeliverables
    }
}

public struct DeepSeekContractPipeline: Codable, Sendable, Equatable {
    public var canonicalPattern: String
    public var requiredStages: [CanonicalPipelineStageID]
    public var currentStage: CanonicalPipelineStageID
    public var completedStages: [CanonicalPipelineStageID]
    public var stageAttempt: Int
    public var stageInputArtifacts: [String]
    public var stageOutputContract: String

    public init(
        canonicalPattern: String = OrchestrationPatternKind.fleetCanonical.rawValue,
        requiredStages: [CanonicalPipelineStageID] = CanonicalPipelineStageID.allCases,
        currentStage: CanonicalPipelineStageID,
        completedStages: [CanonicalPipelineStageID] = [],
        stageAttempt: Int = 1,
        stageInputArtifacts: [String] = [],
        stageOutputContract: String
    ) {
        self.canonicalPattern = canonicalPattern
        self.requiredStages = requiredStages
        self.currentStage = currentStage
        self.completedStages = completedStages
        self.stageAttempt = max(1, stageAttempt)
        self.stageInputArtifacts = stageInputArtifacts
        self.stageOutputContract = stageOutputContract
    }
}

public struct DeepSeekContractOrchestration: Codable, Sendable, Equatable {
    public var selectedPattern: OrchestrationPatternKind
    public var patternVersion: String
    public var stagePatterns: [String: OrchestrationPatternKind]
    public var allowedSubpatterns: [OrchestrationPatternKind]
    public var dependencyGraph: [String]
    public var currentAgentRole: CanonicalPipelineStageID
    public var maxParallelAgents: Int
    public var delegationDepthLimit: Int

    public init(
        selectedPattern: OrchestrationPatternKind,
        patternVersion: String = "1.0.0",
        stagePatterns: [String: OrchestrationPatternKind] = [:],
        allowedSubpatterns: [OrchestrationPatternKind] = OrchestrationPatternKind.allCases,
        dependencyGraph: [String] = [],
        currentAgentRole: CanonicalPipelineStageID,
        maxParallelAgents: Int = 4,
        delegationDepthLimit: Int = 2
    ) {
        self.selectedPattern = selectedPattern
        self.patternVersion = patternVersion
        self.stagePatterns = stagePatterns
        self.allowedSubpatterns = allowedSubpatterns
        self.dependencyGraph = dependencyGraph
        self.currentAgentRole = currentAgentRole
        self.maxParallelAgents = max(1, maxParallelAgents)
        self.delegationDepthLimit = max(1, delegationDepthLimit)
    }
}

public struct DeepSeekContractRouting: Codable, Sendable, Equatable {
    public var policy: String
    public var authorizedWorkers: [String]
    public var requiredCapabilities: [String]
    public var replacementWorkerAllowed: Bool
    public var roleAssignments: [WazirRoleAssignment]
    public var assignmentPolicyVersion: String
    public var fallbackScope: String
    public var controlPlaneInferenceAllowed: Bool

    public init(
        policy: String = "adaptive",
        authorizedWorkers: [String],
        requiredCapabilities: [String] = ["reasoning"],
        replacementWorkerAllowed: Bool = true,
        roleAssignments: [WazirRoleAssignment],
        assignmentPolicyVersion: String = "2.1.0",
        fallbackScope: String = "explicit_authorization_only",
        controlPlaneInferenceAllowed: Bool = false
    ) {
        self.policy = policy
        self.authorizedWorkers = authorizedWorkers
        self.requiredCapabilities = requiredCapabilities
        self.replacementWorkerAllowed = replacementWorkerAllowed
        self.roleAssignments = roleAssignments
        self.assignmentPolicyVersion = assignmentPolicyVersion
        self.fallbackScope = fallbackScope
        self.controlPlaneInferenceAllowed = controlPlaneInferenceAllowed
    }
}

public struct DeepSeekContractRuntime: Codable, Sendable, Equatable {
    public var runtimeInstanceID: String
    public var supportedContractVersions: [String]
    public var acknowledgmentRequired: Bool
    public var observedModelProviderHostRequired: Bool
    public var controlPlaneOperationsDistinctFromModelCalls: Bool

    public init(
        runtimeInstanceID: String = "deepseek-harness-adapter",
        supportedContractVersions: [String] = ["2.1"],
        acknowledgmentRequired: Bool = true,
        observedModelProviderHostRequired: Bool = true,
        controlPlaneOperationsDistinctFromModelCalls: Bool = true
    ) {
        self.runtimeInstanceID = runtimeInstanceID
        self.supportedContractVersions = supportedContractVersions
        self.acknowledgmentRequired = acknowledgmentRequired
        self.observedModelProviderHostRequired = observedModelProviderHostRequired
        self.controlPlaneOperationsDistinctFromModelCalls = controlPlaneOperationsDistinctFromModelCalls
    }
}

public struct DeepSeekContractSynthesis: Codable, Sendable, Equatable {
    public var mandatory: Bool
    public var preserveProvenance: Bool
    public var detectContradictions: Bool
    public var missingArtifactPolicy: String

    public init(
        mandatory: Bool = true,
        preserveProvenance: Bool = true,
        detectContradictions: Bool = true,
        missingArtifactPolicy: String = "request_recovery"
    ) {
        self.mandatory = mandatory
        self.preserveProvenance = preserveProvenance
        self.detectContradictions = detectContradictions
        self.missingArtifactPolicy = missingArtifactPolicy
    }
}

public struct DeepSeekContractCritic: Codable, Sendable, Equatable {
    public var mandatory: Bool
    public var independentContext: Bool
    public var mandatoryGates: [String]
    public var evidenceRequired: Bool
    public var repositoryVerificationRequired: Bool

    public init(
        mandatory: Bool = true,
        independentContext: Bool = true,
        mandatoryGates: [String] = IntegrityGate.allCases.map(\.rawValue),
        evidenceRequired: Bool = true,
        repositoryVerificationRequired: Bool = true
    ) {
        self.mandatory = mandatory
        self.independentContext = independentContext
        self.mandatoryGates = mandatoryGates
        self.evidenceRequired = evidenceRequired
        self.repositoryVerificationRequired = repositoryVerificationRequired
    }
}

public struct DeepSeekContractIteration: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var strategy: String
    public var maxIterations: Int
    public var previousIterationID: String?
    public var previousResultManifest: String?
    public var previousOutputArtifacts: [String]
    public var unresolvedFindings: [String]
    public var convergenceCriteria: [String]
    public var stopConditions: [String]

    public init(
        enabled: Bool = false,
        strategy: String = "output_as_next_input",
        maxIterations: Int = 3,
        previousIterationID: String? = nil,
        previousResultManifest: String? = nil,
        previousOutputArtifacts: [String] = [],
        unresolvedFindings: [String] = [],
        convergenceCriteria: [String] = ["all_mandatory_gates_passed"],
        stopConditions: [String] = ["objective_complete", "iteration_budget_exhausted"]
    ) {
        self.enabled = enabled
        self.strategy = strategy
        self.maxIterations = max(1, maxIterations)
        self.previousIterationID = previousIterationID
        self.previousResultManifest = previousResultManifest
        self.previousOutputArtifacts = previousOutputArtifacts
        self.unresolvedFindings = unresolvedFindings
        self.convergenceCriteria = convergenceCriteria
        self.stopConditions = stopConditions
    }
}

public struct DeepSeekContractBudget: Codable, Sendable, Equatable {
    public var maxCost: Double
    public var maxTokens: Int
    public var maxContextWindowTokens: Int
    public var maxDurationSeconds: Double
    public var maxRetries: Int
    public var maxUserLoops: Int
    public var maxInternalReasoningIterations: Int
    public var maxQualityImprovementIterations: Int
    public var maxWorkerFailovers: Int
    public var maxConcurrentAgents: Int
    public var maxToolExecutions: Int
    public var maxGPUUtilizationPercent: Double
    public var allocationMode: BudgetAllocationMode
    public var provenance: BudgetConfigurationProvenance

    public init(
        maxCost: Double = 25.0,
        maxTokens: Int = 80_000,
        maxContextWindowTokens: Int = 128_000,
        maxDurationSeconds: Double = 1_200,
        maxRetries: Int = 2,
        maxUserLoops: Int = 3,
        maxInternalReasoningIterations: Int = 2,
        maxQualityImprovementIterations: Int = 2,
        maxWorkerFailovers: Int = 4,
        maxConcurrentAgents: Int = 6,
        maxToolExecutions: Int = 64,
        maxGPUUtilizationPercent: Double = 95.0,
        allocationMode: BudgetAllocationMode = .adaptive,
        provenance: BudgetConfigurationProvenance = .wazirAdaptive
    ) {
        self.maxCost = maxCost
        self.maxTokens = maxTokens
        self.maxContextWindowTokens = maxContextWindowTokens
        self.maxDurationSeconds = maxDurationSeconds
        self.maxRetries = maxRetries
        self.maxUserLoops = max(1, maxUserLoops)
        self.maxInternalReasoningIterations = max(1, maxInternalReasoningIterations)
        self.maxQualityImprovementIterations = max(1, maxQualityImprovementIterations)
        self.maxWorkerFailovers = max(0, maxWorkerFailovers)
        self.maxConcurrentAgents = max(1, maxConcurrentAgents)
        self.maxToolExecutions = max(1, maxToolExecutions)
        self.maxGPUUtilizationPercent = min(100.0, max(1.0, maxGPUUtilizationPercent))
        self.allocationMode = allocationMode
        self.provenance = provenance
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.maxCost = try c.decodeIfPresent(Double.self, forKey: .maxCost) ?? 25.0
        self.maxTokens = try c.decodeIfPresent(Int.self, forKey: .maxTokens) ?? 80_000
        self.maxContextWindowTokens = try c.decodeIfPresent(Int.self, forKey: .maxContextWindowTokens) ?? 128_000
        self.maxDurationSeconds = try c.decodeIfPresent(Double.self, forKey: .maxDurationSeconds) ?? 1_200
        self.maxRetries = try c.decodeIfPresent(Int.self, forKey: .maxRetries) ?? 2
        self.maxUserLoops = try c.decodeIfPresent(Int.self, forKey: .maxUserLoops) ?? 3
        self.maxInternalReasoningIterations = try c.decodeIfPresent(Int.self, forKey: .maxInternalReasoningIterations) ?? 2
        self.maxQualityImprovementIterations = try c.decodeIfPresent(Int.self, forKey: .maxQualityImprovementIterations) ?? 2
        self.maxWorkerFailovers = try c.decodeIfPresent(Int.self, forKey: .maxWorkerFailovers) ?? 4
        self.maxConcurrentAgents = try c.decodeIfPresent(Int.self, forKey: .maxConcurrentAgents) ?? 6
        self.maxToolExecutions = try c.decodeIfPresent(Int.self, forKey: .maxToolExecutions) ?? 64
        self.maxGPUUtilizationPercent = try c.decodeIfPresent(Double.self, forKey: .maxGPUUtilizationPercent) ?? 95.0
        self.allocationMode = try c.decodeIfPresent(BudgetAllocationMode.self, forKey: .allocationMode) ?? .adaptive
        self.provenance = try c.decodeIfPresent(BudgetConfigurationProvenance.self, forKey: .provenance) ?? .wazirAdaptive
    }
}

public struct DeepSeekContractRecovery: Codable, Sendable, Equatable {
    public var checkpointEnabled: Bool
    public var resumeFromFailedStage: Bool
    public var rerouteOnWorkerFailure: Bool

    public init(
        checkpointEnabled: Bool = true,
        resumeFromFailedStage: Bool = true,
        rerouteOnWorkerFailure: Bool = true
    ) {
        self.checkpointEnabled = checkpointEnabled
        self.resumeFromFailedStage = resumeFromFailedStage
        self.rerouteOnWorkerFailure = rerouteOnWorkerFailure
    }
}

public struct DeepSeekContractCompletion: Codable, Sendable, Equatable {
    public var adjudicationRequired: Bool
    public var mandatoryGatesMustPass: Bool
    public var authorizedDecisions: [String]

    public init(
        adjudicationRequired: Bool = true,
        mandatoryGatesMustPass: Bool = true,
        authorizedDecisions: [String] = ["complete", "continue", "replan_requested", "blocked", "failed", "human_review_required"]
    ) {
        self.adjudicationRequired = adjudicationRequired
        self.mandatoryGatesMustPass = mandatoryGatesMustPass
        self.authorizedDecisions = authorizedDecisions
    }
}

public struct DeepSeekExecutionContractV2_1: Codable, Sendable, Equatable {
    public static let currentVersion = "2.1"

    public var contractVersion: String
    public var authority: DeepSeekContractAuthority
    public var execution: DeepSeekContractExecution
    public var project: DeepSeekContractProject
    public var objective: DeepSeekContractObjective
    public var pipeline: DeepSeekContractPipeline
    public var orchestration: DeepSeekContractOrchestration
    public var routing: DeepSeekContractRouting
    public var runtime: DeepSeekContractRuntime
    public var synthesis: DeepSeekContractSynthesis
    public var critic: DeepSeekContractCritic
    public var iteration: DeepSeekContractIteration
    public var budget: DeepSeekContractBudget
    public var recovery: DeepSeekContractRecovery
    public var completion: DeepSeekContractCompletion

    public init(
        contractVersion: String = DeepSeekExecutionContractV2_1.currentVersion,
        authority: DeepSeekContractAuthority,
        execution: DeepSeekContractExecution,
        project: DeepSeekContractProject,
        objective: DeepSeekContractObjective,
        pipeline: DeepSeekContractPipeline,
        orchestration: DeepSeekContractOrchestration,
        routing: DeepSeekContractRouting,
        runtime: DeepSeekContractRuntime = DeepSeekContractRuntime(),
        synthesis: DeepSeekContractSynthesis = DeepSeekContractSynthesis(),
        critic: DeepSeekContractCritic = DeepSeekContractCritic(),
        iteration: DeepSeekContractIteration = DeepSeekContractIteration(),
        budget: DeepSeekContractBudget = DeepSeekContractBudget(),
        recovery: DeepSeekContractRecovery = DeepSeekContractRecovery(),
        completion: DeepSeekContractCompletion = DeepSeekContractCompletion()
    ) {
        self.contractVersion = contractVersion
        self.authority = authority
        self.execution = execution
        self.project = project
        self.objective = objective
        self.pipeline = pipeline
        self.orchestration = orchestration
        self.routing = routing
        self.runtime = runtime
        self.synthesis = synthesis
        self.critic = critic
        self.iteration = iteration
        self.budget = budget
        self.recovery = recovery
        self.completion = completion
        if self.authority.contractHash.isEmpty {
            self.authority.contractHash = computeContractHash()
        }
    }

    public func computeContractHash() -> String {
        let roleSig = routing.roleAssignments
            .sorted { $0.role.rawValue < $1.role.rawValue }
            .map { "\($0.role.rawValue)=\($0.modelID)@\($0.providerID)@\($0.hostID)#\($0.decisionID)" }
            .joined(separator: ";")
        let parts = [
            contractVersion,
            authority.orchestrationDecisionID,
            execution.workflowID,
            execution.executionID,
            execution.iterationID,
            "\(execution.iterationNumber)",
            project.projectID,
            project.repositoryPath,
            project.commitSHA,
            objective.originalUserPrompt,
            objective.operatingMode.rawValue,
            pipeline.canonicalPattern,
            pipeline.currentStage.rawValue,
            orchestration.selectedPattern.rawValue,
            roleSig,
            "\(synthesis.mandatory)",
            "\(critic.mandatory)",
            "\(routing.controlPlaneInferenceAllowed)"
        ]
        return PromptHashing.sha256(parts.joined(separator: "|"))
    }
}

// MARK: - Validation, Acknowledgment, Receipt & Migration

public struct DeepSeekContractValidationResult: Codable, Sendable, Equatable {
    public let isValid: Bool
    public let errorCode: String?
    public let violations: [String]
}

public enum DeepSeekContractValidator {
    public static func validate(_ contract: DeepSeekExecutionContractV2_1) -> DeepSeekContractValidationResult {
        var violations: [String] = []
        if contract.contractVersion != DeepSeekExecutionContractV2_1.currentVersion {
            violations.append("Unsupported contract_version '\(contract.contractVersion)' (expected '2.1').")
        }
        if contract.authority.contractHash != contract.computeContractHash() {
            violations.append("Contract hash mismatch: expected '\(contract.computeContractHash())', got '\(contract.authority.contractHash)'.")
        }
        if contract.project.projectID.isEmpty || contract.project.repositoryPath.isEmpty {
            violations.append("Project identity or repository path missing.")
        }
        if contract.objective.originalUserPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            violations.append("Original user prompt cannot be empty.")
        }
        if contract.pipeline.requiredStages != CanonicalPipelineStageID.allCases {
            violations.append("Pipeline required_stages must preserve all 6 canonical stages in order.")
        }
        if !contract.synthesis.mandatory {
            violations.append("Synthesis stage is mandatory and cannot be bypassed.")
        }
        if !contract.critic.mandatory {
            violations.append("Critic stage is mandatory and cannot be bypassed.")
        }
        if !contract.completion.adjudicationRequired || !contract.completion.mandatoryGatesMustPass {
            violations.append("Completion adjudication and mandatory gates cannot be disabled.")
        }
        if contract.routing.controlPlaneInferenceAllowed {
            violations.append("Control-plane inference is prohibited on MacBook Pro.")
        }
        for assignment in contract.routing.roleAssignments {
            if assignment.hostID.lowercased().contains("macbook") {
                violations.append("Role '\(assignment.role.rawValue)' illegally targets control-plane host '\(assignment.hostID)'.")
            }
        }
        return DeepSeekContractValidationResult(
            isValid: violations.isEmpty,
            errorCode: violations.isEmpty ? nil : "ERR_INVALID_EXECUTION_CONTRACT",
            violations: violations
        )
    }
}

public struct DeepSeekContractAcknowledgment: Codable, Sendable, Equatable {
    public let contractVersion: String
    public let contractHash: String
    public let projectID: String
    public let commitSHA: String
    public let currentStage: CanonicalPipelineStageID
    public let selectedPattern: OrchestrationPatternKind
    public let expectedInputSummary: String
    public let expectedOutputContract: String
    public let executionRole: CanonicalPipelineStageID
    public let iterationNumber: Int
    public let completionCriteriaCount: Int
    public let runtimeInstanceID: String
    public let acknowledgedAtUTC: String
}

public struct DeepSeekStageExecutionReceipt: Codable, Sendable, Equatable {
    public let decisionID: String
    public let attemptID: String
    public let idempotencyKey: String
    public let fencingToken: UInt64
    public let stage: CanonicalPipelineStageID
    public let authorizedModel: String
    public let authorizedProvider: String
    public let authorizedHost: String
    public let observedModel: String
    public let observedProvider: String
    public let observedHost: String
    public let runtimeVersion: String
    public let dispatchedAtUTC: String
    public let completedAtUTC: String
    public let disposition: String
    public let outputText: String
    public let tokensUsed: Int
    public let fallbackAuthorized: Bool
    public let fallbackReason: String?

    public var assignmentMatchedObserved: Bool {
        if authorizedModel == observedModel && authorizedProvider == observedProvider && authorizedHost == observedHost {
            return true
        }
        return fallbackAuthorized
    }
}

public enum DeepSeekContractMigrationError: Error, Sendable {
    case unsupportedLegacyVersion(String)
}

public enum DeepSeekContractMigrator {
    public static func migrate(
        from contract: ObjectiveContract,
        workflowID: String,
        executionID: String,
        iterationNumber: Int = 1,
        selectedPattern: OrchestrationPatternKind = .fleetCanonical,
        operatingMode: OperatingModeID = .execution,
        currentStage: CanonicalPipelineStageID = .planner,
        roleAssignments: [WazirRoleAssignment],
        decisionID: String
    ) -> DeepSeekExecutionContractV2_1 {
        DeepSeekExecutionContractV2_1(
            authority: DeepSeekContractAuthority(orchestrationDecisionID: decisionID),
            execution: DeepSeekContractExecution(
                workflowID: workflowID,
                executionID: executionID,
                iterationID: "iter-\(iterationNumber)",
                iterationNumber: iterationNumber
            ),
            project: DeepSeekContractProject(
                projectID: contract.projectID,
                repositoryID: contract.projectName,
                repositoryURL: contract.repositoryPath,
                repositoryPath: contract.repositoryPath,
                branch: contract.branch,
                commitSHA: contract.repositoryCommit
            ),
            objective: DeepSeekContractObjective(
                originalUserPrompt: contract.originalRequest,
                operatingMode: operatingMode,
                currentTask: contract.originalRequest,
                acceptanceCriteria: contract.acceptanceCriteria.map(\.text),
                expectedDeliverables: contract.deliverables
            ),
            pipeline: DeepSeekContractPipeline(
                currentStage: currentStage,
                stageOutputContract: "\(currentStage.displayName)ContractOutput"
            ),
            orchestration: DeepSeekContractOrchestration(
                selectedPattern: selectedPattern,
                currentAgentRole: currentStage
            ),
            routing: DeepSeekContractRouting(
                authorizedWorkers: roleAssignments.map(\.workerID),
                roleAssignments: roleAssignments
            ),
            iteration: DeepSeekContractIteration(
                enabled: contract.budget.maxIterations > 1,
                maxIterations: contract.budget.maxIterations
            ),
            budget: DeepSeekContractBudget(
                maxTokens: contract.budget.maxTokens,
                maxDurationSeconds: contract.budget.maxSeconds,
                maxRetries: max(1, contract.budget.maxRecoveryAttempts)
            )
        )
    }
}

// MARK: - Runtime Contract Coordinator (Acknowledgment, Fencing & Idempotent Dispatch)

public actor DeepSeekContractRuntimeCoordinator {
    private var acknowledgmentsByHash: [String: DeepSeekContractAcknowledgment] = [:]
    private var receiptsByIdempotencyKey: [String: DeepSeekStageExecutionReceipt] = [:]
    private var highestFenceByExecution: [String: UInt64] = [:]

    public init() {}

    public func acknowledge(_ contract: DeepSeekExecutionContractV2_1) throws -> DeepSeekContractAcknowledgment {
        let validation = DeepSeekContractValidator.validate(contract)
        guard validation.isValid else {
            throw FleetError("\(validation.errorCode ?? "ERR_INVALID_CONTRACT"): \(validation.violations.joined(separator: "; "))")
        }
        let ack = DeepSeekContractAcknowledgment(
            contractVersion: contract.contractVersion,
            contractHash: contract.authority.contractHash,
            projectID: contract.project.projectID,
            commitSHA: contract.project.commitSHA,
            currentStage: contract.pipeline.currentStage,
            selectedPattern: contract.orchestration.selectedPattern,
            expectedInputSummary: "\(contract.pipeline.stageInputArtifacts.count) input artifact(s); mode=\(contract.objective.operatingMode.rawValue)",
            expectedOutputContract: contract.pipeline.stageOutputContract,
            executionRole: contract.orchestration.currentAgentRole,
            iterationNumber: contract.execution.iterationNumber,
            completionCriteriaCount: contract.objective.acceptanceCriteria.count,
            runtimeInstanceID: contract.runtime.runtimeInstanceID,
            acknowledgedAtUTC: ExactTimestampFormatter.utcISO8601()
        )
        acknowledgmentsByHash[contract.authority.contractHash] = ack
        return ack
    }

    public func executeAuthorizedStage(
        contract: DeepSeekExecutionContractV2_1,
        idempotencyKey: String,
        fencingToken: UInt64,
        invoker: @Sendable (WazirRoleAssignment) async throws -> (model: String, provider: String, host: String, output: String, tokens: Int)
    ) async throws -> DeepSeekStageExecutionReceipt {
        if let existing = receiptsByIdempotencyKey[idempotencyKey] {
            return existing
        }
        let currentFence = highestFenceByExecution[contract.execution.executionID] ?? 0
        guard fencingToken >= currentFence else {
            throw FleetError("ERR_STALE_FENCING_TOKEN: attempt fence \(fencingToken) < active \(currentFence)")
        }
        highestFenceByExecution[contract.execution.executionID] = fencingToken

        _ = try acknowledge(contract)
        guard let assignment = contract.routing.roleAssignments.first(where: { $0.role == contract.pipeline.currentStage }) else {
            throw FleetError("ERR_NO_WAZIR_ASSIGNMENT: no Wazir assignment for stage '\(contract.pipeline.currentStage.rawValue)'")
        }

        let dispatchedAt = ExactTimestampFormatter.utcISO8601()
        let observed = try await invoker(assignment)
        let completedAt = ExactTimestampFormatter.utcISO8601()

        if observed.host.lowercased().contains("macbook") && !contract.routing.controlPlaneInferenceAllowed {
            throw FleetError("ERR_CONTROL_PLANE_EXECUTION_DENIED: observed host '\(observed.host)' is control-plane-only")
        }

        let exactMatch = (observed.model == assignment.modelID && observed.provider == assignment.providerID && observed.host == assignment.hostID)
        let fallbackAllowed = contract.routing.replacementWorkerAllowed && assignment.fallbackWorkerIDs.contains { fb in
            fb.contains(observed.model) || fb.contains(observed.host)
        }
        guard exactMatch || fallbackAllowed else {
            throw FleetError("ERR_UNAUTHORIZED_DISPATCH_MISMATCH: expected \(assignment.modelID)@\(assignment.providerID)@\(assignment.hostID), observed \(observed.model)@\(observed.provider)@\(observed.host)")
        }

        let receipt = DeepSeekStageExecutionReceipt(
            decisionID: assignment.decisionID,
            attemptID: "att-\(UUID().uuidString.prefix(8))",
            idempotencyKey: idempotencyKey,
            fencingToken: fencingToken,
            stage: contract.pipeline.currentStage,
            authorizedModel: assignment.modelID,
            authorizedProvider: assignment.providerID,
            authorizedHost: assignment.hostID,
            observedModel: observed.model,
            observedProvider: observed.provider,
            observedHost: observed.host,
            runtimeVersion: contract.authority.deepseekRuntimeVersion,
            dispatchedAtUTC: dispatchedAt,
            completedAtUTC: completedAt,
            disposition: "completed",
            outputText: observed.output,
            tokensUsed: observed.tokens,
            fallbackAuthorized: !exactMatch && fallbackAllowed,
            fallbackReason: exactMatch ? nil : "Authorized fallback within Wazir candidate list"
        )
        receiptsByIdempotencyKey[idempotencyKey] = receipt
        return receipt
    }

    public func acknowledgment(forContractHash hash: String) -> DeepSeekContractAcknowledgment? {
        acknowledgmentsByHash[hash]
    }
}
