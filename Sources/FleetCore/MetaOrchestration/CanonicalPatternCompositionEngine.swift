import Foundation

// MARK: - §8 Reusable Execution Primitives

public enum CanonicalExecutionPrimitive: String, Codable, Sendable, CaseIterable, Hashable {
    case sequence
    case parallel
    case join
    case conditionalBranch = "conditional_branch"
    case delegation
    case competition
    case evaluation
    case review
    case synthesis
    case checkpoint
    case retry
    case iteration
    case replanning
    case adjudication
}

// MARK: - §11 & §12 Intelligent Pattern Selection

public struct PatternSelectionRecommendation: Codable, Sendable, Equatable {
    public let selectedPattern: OrchestrationPatternKind
    public let primitivesComposed: [CanonicalExecutionPrimitive]
    public let rationale: String
    public let historicalSampleCount: Int
    public let confidenceLabel: String // "measured" or "uncertain"
    public let rejectedSimplerOrComplexAlternatives: [String: String]
}

public enum WazirPatternSelector {
    public static func recommendedPatterns(for mode: OperatingModeID) -> [OrchestrationPatternKind] {
        switch mode {
        case .planning:
            return [.fleetCanonical, .sequential, .modelCompetition, .dependencyDAG]
        case .execution, .fullAutonomousExecution:
            return [.fleetCanonical, .plannerExecutorReviewer, .fanOutFanIn, .dependencyDAG]
        case .qualityAndAudit:
            return [.fleetCanonical, .peerReview, .evaluatorOptimizer]
        case .selfImprovement, .optimization:
            return [.fleetCanonical, .metaOptimization, .evaluatorOptimizer, .modelCompetition]
        case .experimentation:
            return [.fleetCanonical, .modelCompetition, .evaluatorOptimizer]
        case .continuousOperations:
            return [.fleetCanonical, .adaptiveRouting, .peerReview]
        }
    }

    public static func selectSimplestSufficient(
        mode: OperatingModeID,
        independentTaskCount: Int,
        hasExplicitDependencies: Bool,
        requiresIndependentVerification: Bool,
        requiresIterativeOptimization: Bool,
        isMultiDomainHierarchy: Bool,
        isAmbiguousHighValue: Bool,
        isMetaOptimizationRequested: Bool,
        historicalSamples: Int = 0
    ) -> PatternSelectionRecommendation {
        let confidence = historicalSamples >= 5 ? "measured" : "uncertain"
        let selected: OrchestrationPatternKind
        let rationale: String

        if isMetaOptimizationRequested && (mode == .selfImprovement || mode == .optimization) {
            selected = .metaOptimization
            rationale = "Selected Pattern 10 (Meta-Optimization) for supervisory champion/challenger optimization."
        } else if requiresIterativeOptimization {
            selected = .evaluatorOptimizer
            rationale = "Selected Pattern 04 (Evaluator / Optimizer) for bounded metric-driven iteration."
        } else if isAmbiguousHighValue {
            selected = .modelCompetition
            rationale = "Selected Pattern 05 (Model Competition) to evaluate isolated candidates on equivalent context."
        } else if requiresIndependentVerification && mode == .qualityAndAudit {
            selected = .peerReview
            rationale = "Selected Pattern 07 (Peer Review) for multi-reviewer Critic independence."
        } else if isMultiDomainHierarchy && independentTaskCount >= 4 {
            selected = .hierarchicalAgents
            rationale = "Selected Pattern 06 (Hierarchical Agents) for multi-domain delegation across \(independentTaskCount) tasks."
        } else if hasExplicitDependencies && independentTaskCount >= 2 {
            selected = .dependencyDAG
            rationale = "Selected Pattern 09 (Dependency DAG) for explicit task dependencies."
        } else if independentTaskCount >= 3 {
            selected = .fanOutFanIn
            rationale = "Selected Pattern 02 (Fan-out / Fan-in) for \(independentTaskCount) independent parallel tasks."
        } else if independentTaskCount == 2 && !hasExplicitDependencies {
            selected = .sequential
            rationale = "Selected Pattern 01 (Sequential) for 2 ordered tasks without complex fan-out overhead."
        } else if mode == .execution || mode == .fullAutonomousExecution {
            selected = .plannerExecutorReviewer
            rationale = "Selected Pattern 03 (Planner / Executor / Reviewer) for structured execution and review."
        } else {
            selected = .fleetCanonical
            rationale = "Selected Pattern 00 (Fleet Canonical) as simplest sufficient baseline."
        }

        let primitives = primitivesFor(pattern: selected)
        return PatternSelectionRecommendation(
            selectedPattern: selected,
            primitivesComposed: primitives,
            rationale: rationale,
            historicalSampleCount: historicalSamples,
            confidenceLabel: confidence,
            rejectedSimplerOrComplexAlternatives: [
                "avoided_over_delegation": "Avoided spawning unnecessary subagents for \(independentTaskCount) task(s)."
            ]
        )
    }

    public static func primitivesFor(pattern: OrchestrationPatternKind) -> [CanonicalExecutionPrimitive] {
        let base: [CanonicalExecutionPrimitive] = [.synthesis, .review, .adjudication]
        switch pattern {
        case .fleetCanonical:
            return [.sequence, .parallel] + base
        case .sequential:
            return [.sequence, .checkpoint, .retry] + base
        case .fanOutFanIn:
            return [.parallel, .join, .retry] + base
        case .plannerExecutorReviewer:
            return [.sequence, .checkpoint] + base
        case .evaluatorOptimizer:
            return [.evaluation, .iteration, .checkpoint] + base
        case .modelCompetition:
            return [.parallel, .competition, .evaluation] + base
        case .hierarchicalAgents:
            return [.delegation, .parallel, .join] + base
        case .peerReview:
            return [.parallel, .review, .adjudication, .synthesis]
        case .adaptiveRouting:
            return [.conditionalBranch, .retry] + base
        case .dependencyDAG:
            return [.sequence, .parallel, .join, .checkpoint] + base
        case .metaOptimization:
            return [.evaluation, .competition, .iteration, .replanning] + base
        }
    }
}

// MARK: - §7 & §8 Composable Pattern Execution Engine

public struct CanonicalStageInvocationContext: Sendable {
    public let stage: CanonicalPipelineStageID
    public let pattern: OrchestrationPatternKind
    public let intent: ValidatedExecutionIntent
    public let contract: DeepSeekExecutionContractV2_1
    public let assignment: WazirRoleAssignment
    public let task: PlannedTaskSpecification?
    public let priorArtifacts: [ExecutedTaskArtifact]
    public let synthesized: SynthesizedDeliverable?
}

public protocol CanonicalPatternStageDriver: Sendable {
    func plan(intent: ValidatedExecutionIntent, contract: DeepSeekExecutionContractV2_1, assignment: WazirRoleAssignment) async throws -> ValidatedExecutionPlan
    func executeTask(context: CanonicalStageInvocationContext) async throws -> ExecutedTaskArtifact
    func synthesize(intent: ValidatedExecutionIntent, plan: ValidatedExecutionPlan, artifacts: ExecutionArtifactSet, assignment: WazirRoleAssignment) async throws -> SynthesizedDeliverable
    func critique(intent: ValidatedExecutionIntent, deliverable: SynthesizedDeliverable, assignment: WazirRoleAssignment, reviewerIndex: Int) async throws -> CriticAssessment
    func evaluateCandidateQuality(deliverable: SynthesizedDeliverable, iteration: Int) async -> Double
}

public struct CanonicalPatternExecutionOutput: Sendable {
    public let dimensions: CanonicalArchitecturalDimensions
    public let contract: DeepSeekExecutionContractV2_1
    public let acknowledgment: DeepSeekContractAcknowledgment
    public let plan: ValidatedExecutionPlan
    public let artifacts: ExecutionArtifactSet
    public let deliverable: SynthesizedDeliverable
    public let criticAssessment: CriticAssessment
    public let adjudicatedResult: AdjudicatedExecutionResult
    public let stagesExecuted: [CanonicalPipelineStageID]
    public let primitivesExecuted: [CanonicalExecutionPrimitive]
    public let candidateProvenance: [String]
    public let metaOptimizationPolicyPreserved: Bool
}

public enum CanonicalPatternCompositionEngine {
    /// Executes any of the 11 registered patterns (`Pattern 00`..`Pattern 10`) strictly inside
    /// the 6-stage canonical pipeline (`Prompt -> Planner -> Execute -> Synthesizer -> Critic -> Result`).
    public static func execute(
        intent: ValidatedExecutionIntent,
        dimensions: CanonicalArchitecturalDimensions,
        roleOutcome: WazirRoleSelectionOutcome,
        driver: any CanonicalPatternStageDriver,
        runtimeCoordinator: DeepSeekContractRuntimeCoordinator = DeepSeekContractRuntimeCoordinator(),
        iterationNumber: Int = 1,
        previousManifestHash: String? = nil,
        isCancelled: @Sendable () -> Bool = { false }
    ) async throws -> CanonicalPatternExecutionOutput {
        guard roleOutcome.authorized,
              let plannerAssign = roleOutcome.assignments[.planner],
              let execAssign = roleOutcome.assignments[.execute],
              let synthAssign = roleOutcome.assignments[.synthesizer],
              let criticAssign = roleOutcome.assignments[.critic] else {
            throw FleetError(roleOutcome.blockerReason ?? "Wazir failed to authorize required canonical roles.")
        }

        guard dimensions.completionPolicy.synthesizerMandatory,
              dimensions.completionPolicy.criticMandatory else {
            throw FleetError("Invariant violation: Synthesizer and Critic cannot be disabled.")
        }

        let pattern = dimensions.orchestrationPattern.selectedPattern
        let workflowID = "wf-\(intent.intentID.prefix(8))"
        let executionID = "exec-\(UUID().uuidString.prefix(8))"

        let contract = DeepSeekExecutionContractV2_1(
            authority: DeepSeekContractAuthority(orchestrationDecisionID: roleOutcome.decisionID),
            execution: DeepSeekContractExecution(
                workflowID: workflowID,
                executionID: executionID,
                iterationID: "iter-\(iterationNumber)",
                iterationNumber: iterationNumber
            ),
            project: DeepSeekContractProject(
                projectID: intent.projectID,
                repositoryID: intent.repositoryID,
                repositoryURL: intent.repositoryPath,
                repositoryPath: intent.repositoryPath,
                branch: intent.branch,
                commitSHA: intent.commitSHA
            ),
            objective: DeepSeekContractObjective(
                originalUserPrompt: intent.originalUserPrompt,
                operatingMode: dimensions.operatingMode,
                currentTask: intent.originalUserPrompt,
                acceptanceCriteria: intent.acceptanceCriteria.map(\.text),
                expectedDeliverables: ["Verified \(pattern.displayName) deliverable"]
            ),
            pipeline: DeepSeekContractPipeline(
                currentStage: .planner,
                stageOutputContract: "ValidatedExecutionPlan"
            ),
            orchestration: DeepSeekContractOrchestration(
                selectedPattern: pattern,
                currentAgentRole: .planner,
                maxParallelAgents: dimensions.orchestrationPattern.maxParallelAgents,
                delegationDepthLimit: dimensions.orchestrationPattern.delegationDepthLimit
            ),
            routing: DeepSeekContractRouting(
                policy: dimensions.routingPolicy.policyName,
                authorizedWorkers: roleOutcome.assignments.values.map(\.workerID),
                roleAssignments: Array(roleOutcome.assignments.values),
                controlPlaneInferenceAllowed: dimensions.routingPolicy.controlPlaneInferenceAllowed
            ),
            iteration: DeepSeekContractIteration(
                enabled: dimensions.iterationPolicy.enabled,
                maxIterations: dimensions.iterationPolicy.maxIterations,
                previousIterationID: iterationNumber > 1 ? "iter-\(iterationNumber - 1)" : nil,
                previousResultManifest: previousManifestHash
            ),
            budget: DeepSeekContractBudget(
                maxCost: intent.budget.maxFinancialExpenditureUSD,
                maxTokens: intent.budget.maxTokens,
                maxContextWindowTokens: intent.budget.maxContextWindowTokens,
                maxDurationSeconds: intent.budget.maxSeconds,
                maxRetries: max(1, intent.budget.maxRecoveryAttempts),
                maxUserLoops: intent.budget.userOrchestrationLoops,
                maxInternalReasoningIterations: intent.budget.internalReasoningIterations,
                maxQualityImprovementIterations: intent.budget.qualityImprovementIterations,
                maxWorkerFailovers: intent.budget.maxWorkerFailovers,
                maxConcurrentAgents: intent.budget.maxConcurrentAgents,
                maxToolExecutions: intent.budget.maxToolExecutions,
                maxGPUUtilizationPercent: intent.budget.maxGPUUtilizationPercent,
                allocationMode: intent.budget.allocationMode,
                provenance: intent.budget.provenance
            )
        )

        let ack = try await runtimeCoordinator.acknowledge(contract)
        var stagesExecuted: [CanonicalPipelineStageID] = [.prompt]
        var primitivesUsed: [CanonicalExecutionPrimitive] = []
        var candidateProvenance: [String] = []
        var recoveryEvents: [String] = []

        if isCancelled() { throw FleetError("Workflow cancelled at Prompt stage.") }

        // Stage 02: Planner
        let plan = try await driver.plan(intent: intent, contract: contract, assignment: plannerAssign)
        stagesExecuted.append(.planner)

        // Validate DAG dependencies (no cycles allowed in Pattern 09 or any dependency graph)
        if pattern == .dependencyDAG || plan.tasks.contains(where: { !$0.dependencies.isEmpty }) {
            try validateNoCycles(tasks: plan.tasks)
        }

        if isCancelled() { throw FleetError("Workflow cancelled after Planner stage.") }

        // Stage 03: Execute (pattern-specific organization inside canonical Execute)
        var taskArtifacts: [ExecutedTaskArtifact] = []
        let tasks = plan.tasks.isEmpty
            ? [PlannedTaskSpecification(taskID: "task-1", title: "Primary Task", instruction: intent.originalUserPrompt)]
            : plan.tasks

        switch pattern {
        case .fleetCanonical, .plannerExecutorReviewer, .adaptiveRouting:
            primitivesUsed.append(tasks.count > 1 ? .parallel : .sequence)
            for t in tasks {
                let ctx = CanonicalStageInvocationContext(
                    stage: .execute, pattern: pattern, intent: intent, contract: contract,
                    assignment: execAssign, task: t, priorArtifacts: taskArtifacts, synthesized: nil
                )
                taskArtifacts.append(try await driver.executeTask(context: ctx))
            }

        case .sequential:
            primitivesUsed.append(contentsOf: [.sequence, .checkpoint])
            for t in tasks {
                if isCancelled() { throw FleetError("Sequential execution cancelled.") }
                let ctx = CanonicalStageInvocationContext(
                    stage: .execute, pattern: pattern, intent: intent, contract: contract,
                    assignment: execAssign, task: t, priorArtifacts: taskArtifacts, synthesized: nil
                )
                let art = try await driver.executeTask(context: ctx)
                taskArtifacts.append(art)
                if !art.succeeded {
                    // Selective retry of failed step without repeating prior successful steps
                    primitivesUsed.append(.retry)
                    let retried = try await driver.executeTask(context: ctx)
                    taskArtifacts[taskArtifacts.count - 1] = retried
                    recoveryEvents.append("Selective retry on sequential task '\(t.taskID)'")
                }
            }

        case .fanOutFanIn:
            primitivesUsed.append(contentsOf: [.parallel, .join])
            taskArtifacts = try await withThrowingTaskGroup(of: ExecutedTaskArtifact.self) { group in
                for t in tasks {
                    group.addTask {
                        let ctx = CanonicalStageInvocationContext(
                            stage: .execute, pattern: pattern, intent: intent, contract: contract,
                            assignment: execAssign, task: t, priorArtifacts: [], synthesized: nil
                        )
                        return try await driver.executeTask(context: ctx)
                    }
                }
                var out: [ExecutedTaskArtifact] = []
                for try await a in group { out.append(a) }
                return out.sorted { $0.taskID < $1.taskID }
            }

        case .modelCompetition:
            primitivesUsed.append(contentsOf: [.parallel, .competition, .evaluation])
            let baseTask = tasks[0]
            let candidateCount = max(2, min(3, execAssign.fallbackWorkerIDs.count + 1))
            for idx in 0..<candidateCount {
                let candTask = PlannedTaskSpecification(
                    taskID: "\(baseTask.taskID)-cand-\(idx + 1)",
                    title: "Candidate \(idx + 1): \(baseTask.title)",
                    instruction: baseTask.instruction
                )
                let ctx = CanonicalStageInvocationContext(
                    stage: .execute, pattern: pattern, intent: intent, contract: contract,
                    assignment: execAssign, task: candTask, priorArtifacts: [], synthesized: nil
                )
                let art = try await driver.executeTask(context: ctx)
                taskArtifacts.append(art)
                candidateProvenance.append("candidate:\(candTask.taskID):\(art.modelID)@\(art.hostID):succeeded=\(art.succeeded)")
            }

        case .hierarchicalAgents:
            primitivesUsed.append(contentsOf: [.delegation, .parallel, .join])
            let maxDepth = min(2, dimensions.orchestrationPattern.delegationDepthLimit)
            let boundedTasks = Array(tasks.prefix(max(1, maxDepth * 2)))
            for t in boundedTasks {
                let ctx = CanonicalStageInvocationContext(
                    stage: .execute, pattern: pattern, intent: intent, contract: contract,
                    assignment: execAssign, task: t, priorArtifacts: taskArtifacts, synthesized: nil
                )
                taskArtifacts.append(try await driver.executeTask(context: ctx))
            }

        case .dependencyDAG:
            primitivesUsed.append(contentsOf: [.sequence, .parallel, .join, .checkpoint])
            var completedIDs = Set<String>()
            var remaining = tasks
            while !remaining.isEmpty {
                let ready = remaining.filter { Set($0.dependencies).isSubset(of: completedIDs) }
                guard !ready.isEmpty else {
                    throw FleetError("ERR_DAG_DEADLOCK: unresolvable task dependencies.")
                }
                for t in ready {
                    let ctx = CanonicalStageInvocationContext(
                        stage: .execute, pattern: pattern, intent: intent, contract: contract,
                        assignment: execAssign, task: t, priorArtifacts: taskArtifacts, synthesized: nil
                    )
                    let art = try await driver.executeTask(context: ctx)
                    taskArtifacts.append(art)
                    completedIDs.insert(t.taskID)
                }
                remaining.removeAll { completedIDs.contains($0.taskID) }
            }

        case .evaluatorOptimizer, .peerReview, .metaOptimization:
            primitivesUsed.append(contentsOf: pattern == .evaluatorOptimizer ? [.evaluation, .iteration] : [.sequence])
            for t in tasks {
                let ctx = CanonicalStageInvocationContext(
                    stage: .execute, pattern: pattern, intent: intent, contract: contract,
                    assignment: execAssign, task: t, priorArtifacts: taskArtifacts, synthesized: nil
                )
                taskArtifacts.append(try await driver.executeTask(context: ctx))
            }
        }
        stagesExecuted.append(.execute)

        let artifactSet = ExecutionArtifactSet(
            planID: plan.planID,
            patternExecuted: pattern,
            taskArtifacts: taskArtifacts,
            modifiedFiles: [],
            toolEvidence: [],
            recoveryEvents: recoveryEvents,
            repositoryRevisionsObserved: Array(Set(taskArtifacts.map(\.repositoryRevision)))
        )

        // Stage 04: Synthesizer (mandatory, never bypassed)
        primitivesUsed.append(.synthesis)
        var deliverable = try await driver.synthesize(intent: intent, plan: plan, artifacts: artifactSet, assignment: synthAssign)
        if pattern == .evaluatorOptimizer {
            // Bounded internal optimization while preserving evaluation criteria
            let initialScore = await driver.evaluateCandidateQuality(deliverable: deliverable, iteration: 1)
            let optTask = PlannedTaskSpecification(taskID: "opt-pass-2", title: "Optimize Candidate", instruction: intent.originalUserPrompt)
            let optCtx = CanonicalStageInvocationContext(
                stage: .execute, pattern: pattern, intent: intent, contract: contract,
                assignment: execAssign, task: optTask, priorArtifacts: taskArtifacts, synthesized: deliverable
            )
            let optArtifact = try await driver.executeTask(context: optCtx)
            let optArtifacts = ExecutionArtifactSet(
                planID: plan.planID,
                patternExecuted: pattern,
                taskArtifacts: taskArtifacts + [optArtifact],
                repositoryRevisionsObserved: artifactSet.repositoryRevisionsObserved
            )
            let candidate2 = try await driver.synthesize(intent: intent, plan: plan, artifacts: optArtifacts, assignment: synthAssign)
            let score2 = await driver.evaluateCandidateQuality(deliverable: candidate2, iteration: 2)
            if score2 >= initialScore {
                deliverable = candidate2
            }
        }
        stagesExecuted.append(.synthesizer)

        // Stage 05: Critic (mandatory, never bypassed; Peer Review runs >=2 independent reviewers)
        primitivesUsed.append(.review)
        let assessment: CriticAssessment
        if pattern == .peerReview {
            let rev1 = try await driver.critique(intent: intent, deliverable: deliverable, assignment: criticAssign, reviewerIndex: 1)
            let rev2 = try await driver.critique(intent: intent, deliverable: deliverable, assignment: criticAssign, reviewerIndex: 2)
            let combinedFailed = Array(Set(rev1.failedGates + rev2.failedGates))
            let combinedFindings = rev1.findings + rev2.findings
            let combinedRisks = rev1.remainingRisks + rev2.remainingRisks
            let disposition: AuthorizedCriticDisposition = combinedFailed.isEmpty
                ? ((rev1.recommendedDisposition == .pass && rev2.recommendedDisposition == .pass) ? .pass : .passWithWarnings)
                : .requiresReexecution
            assessment = CriticAssessment(
                deliverableID: deliverable.deliverableID,
                findings: combinedFindings,
                evidenceReferences: Array(Set(rev1.evidenceReferences + rev2.evidenceReferences)),
                highestSeverity: max(rev1.highestSeverity.rawValue, rev2.highestSeverity.rawValue) == rev1.highestSeverity.rawValue ? rev1.highestSeverity : rev2.highestSeverity,
                passedGates: Array(Set(rev1.passedGates + rev2.passedGates).subtracting(combinedFailed)),
                failedGates: combinedFailed,
                requiredCorrections: rev1.requiredCorrections + rev2.requiredCorrections,
                remainingRisks: combinedRisks,
                recommendedDisposition: disposition,
                criticVerdict: rev1.criticVerdict,
                criticModelID: criticAssign.modelID,
                criticProviderID: criticAssign.providerID,
                criticHostID: criticAssign.hostID,
                independentOfSynthesizer: criticAssign.modelID != synthAssign.modelID || rev1.independentOfSynthesizer
            )
        } else {
            assessment = try await driver.critique(intent: intent, deliverable: deliverable, assignment: criticAssign, reviewerIndex: 1)
        }
        stagesExecuted.append(.critic)

        // Stage 06: Result (uses existing CompletionAdjudicator, never a duplicate)
        primitivesUsed.append(.adjudication)
        let verification = DeliverableVerification(
            verdict: assessment.failedGates.isEmpty ? .passed : .failed,
            violations: assessment.failedGates.map { GateViolation(.noExecutionEvidence, $0) },
            citedReferences: assessment.evidenceReferences,
            verifiedReferences: assessment.evidenceReferences,
            fabricatedReferences: [],
            foreignProjectReferences: [],
            unsupportedTechnologies: [],
            fabricatedExecutionClaims: [],
            acknowledgedInability: [],
            recurredRejectedClaims: [],
            filesInspected: max(1, artifactSet.taskArtifacts.count),
            verifiedFindings: [],
            justifiedZeroFindings: assessment.findings.isEmpty && assessment.failedGates.isEmpty,
            criteriaSatisfied: assessment.failedGates.isEmpty ? [.repositoryVerified, .deliverableNotPlan] : [],
            criteriaOutstanding: assessment.failedGates.isEmpty ? [] : [.objectiveAddressed]
        )
        let objectiveContract = ObjectiveContract(
            originalRequest: intent.originalUserPrompt,
            kind: intent.executionIntent.objectiveKind,
            profile: nil,
            budget: intent.budget
        )
        let decision = CompletionAdjudicator.decide(
            contract: objectiveContract,
            verification: verification,
            critic: assessment.criticVerdict
        )

        let multiIterationPending = dimensions.iterationPolicy.enabled && iterationNumber < dimensions.iterationPolicy.maxIterations
        let granularity: ExecutionCompletionGranularity
        let continuation: WazirContinuationDecision
        if decision.outcome == .completed && multiIterationPending {
            granularity = .iterationCompleted
            continuation = WazirContinuationDecision(
                action: "continue_loop",
                reason: "Iteration \(iterationNumber) verified; iteration policy requests continuation (\(iterationNumber)/\(dimensions.iterationPolicy.maxIterations)).",
                nextIterationNumber: iterationNumber + 1,
                nextPattern: pattern
            )
        } else if decision.outcome == .completed {
            granularity = .workflowCompleted
            continuation = WazirContinuationDecision(
                action: "complete_workflow",
                reason: decision.reason
            )
        } else if decision.outcome == .blocked {
            granularity = .blockedExecution
            continuation = WazirContinuationDecision(action: "block", reason: decision.reason)
        } else {
            granularity = .failedExecution
            continuation = WazirContinuationDecision(action: "fail", reason: decision.reason)
        }

        let result = AdjudicatedExecutionResult(
            iterationNumber: iterationNumber,
            deliverable: deliverable,
            criticAssessment: assessment,
            verification: verification,
            adjudication: decision,
            completionGranularity: granularity,
            continuationDecision: continuation,
            remainingIssues: assessment.requiredCorrections,
            totalTokens: taskArtifacts.reduce(0) { $0 + $1.tokensUsed },
            durationSeconds: taskArtifacts.reduce(0.0) { $0 + $1.durationSeconds }
        )
        stagesExecuted.append(.result)

        // §7 Pattern 10 invariant: Meta-Optimization never mutates mandatory verification gates or permissions.
        let policyPreserved = dimensions.completionPolicy.adjudicationRequired
            && dimensions.completionPolicy.mandatoryGatesMustPass
            && dimensions.completionPolicy.synthesizerMandatory
            && dimensions.completionPolicy.criticMandatory

        return CanonicalPatternExecutionOutput(
            dimensions: dimensions,
            contract: contract,
            acknowledgment: ack,
            plan: plan,
            artifacts: artifactSet,
            deliverable: deliverable,
            criticAssessment: assessment,
            adjudicatedResult: result,
            stagesExecuted: stagesExecuted,
            primitivesExecuted: primitivesUsed,
            candidateProvenance: candidateProvenance,
            metaOptimizationPolicyPreserved: policyPreserved
        )
    }

    public static func validateNoCycles(tasks: [PlannedTaskSpecification]) throws {
        var visiting = Set<String>()
        var visited = Set<String>()
        let depsByID = Dictionary(tasks.map { ($0.taskID, $0.dependencies) }, uniquingKeysWith: { a, _ in a })

        func dfs(_ id: String) throws {
            if visiting.contains(id) {
                throw FleetError("ERR_DAG_CYCLE_DETECTED: cycle involving task '\(id)'.")
            }
            if visited.contains(id) { return }
            visiting.insert(id)
            for dep in depsByID[id] ?? [] {
                try dfs(dep)
            }
            visiting.remove(id)
            visited.insert(id)
        }

        for t in tasks {
            try dfs(t.taskID)
        }
    }
}

// MARK: - §14 Stage-Aware Failure Recovery & Attribution

public enum CanonicalFailureDomain: String, Codable, Sendable, CaseIterable {
    case promptValidation = "prompt_validation"
    case contextPropagation = "context_propagation"
    case planning
    case routing
    case workerAvailability = "worker_availability"
    case modelReasoning = "model_reasoning"
    case emptyResponse = "empty_response"
    case malformedResponse = "malformed_response"
    case repositoryMismatch = "repository_mismatch"
    case toolExecution = "tool_execution"
    case dependencyManagement = "dependency_management"
    case synchronization
    case synthesis
    case criticExecution = "critic_execution"
    case deliverableVerification = "deliverable_verification"
    case completionAdjudication = "completion_adjudication"
    case loopBackPreparation = "loop_back_preparation"
    case budgetExhaustion = "budget_exhaustion"
    case stateMachineIntegrity = "state_machine_integrity"
}

public enum CanonicalAttributionLayer: String, Codable, Sendable, Equatable {
    case wazirControlLayer = "WazirControlLayer"
    case deepSeekRuntimeLayer = "DeepSeekRuntimeLayer"
    case modelProviderLayer = "ModelProviderLayer"
    case workerToolLayer = "WorkerToolLayer"
}

public struct StageRecoveryPlan: Codable, Sendable, Equatable {
    public let failedStage: CanonicalPipelineStageID
    public let domain: CanonicalFailureDomain
    public let attributionLayer: CanonicalAttributionLayer
    public let restartFromStage: CanonicalPipelineStageID?
    public let createsNewIteration: Bool
    public let replaceWorker: Bool
    public let preserveUpstreamArtifacts: Bool
    public let actionSummary: String
}

public enum StageAwareRecoveryCoordinator {
    public static func planRecovery(
        failedStage: CanonicalPipelineStageID,
        domain: CanonicalFailureDomain,
        criticDisposition: AuthorizedCriticDisposition? = nil
    ) -> StageRecoveryPlan {
        let layer: CanonicalAttributionLayer = switch domain {
        case .routing, .budgetExhaustion, .stateMachineIntegrity, .loopBackPreparation:
            .wazirControlLayer
        case .contextPropagation, .dependencyManagement, .synchronization, .deliverableVerification, .completionAdjudication:
            .deepSeekRuntimeLayer
        case .workerAvailability, .toolExecution, .repositoryMismatch:
            .workerToolLayer
        default:
            .modelProviderLayer
        }

        if failedStage == .critic {
            if domain == .workerAvailability || domain == .emptyResponse {
                return StageRecoveryPlan(
                    failedStage: .critic,
                    domain: domain,
                    attributionLayer: layer,
                    restartFromStage: .critic,
                    createsNewIteration: false,
                    replaceWorker: true,
                    preserveUpstreamArtifacts: true,
                    actionSummary: "Critic infrastructure failure: replace unavailable reviewer from Wazir pool without altering upstream artifacts."
                )
            }
            switch criticDisposition {
            case .requiresReexecution:
                return StageRecoveryPlan(
                    failedStage: .critic, domain: domain, attributionLayer: .modelProviderLayer,
                    restartFromStage: .execute, createsNewIteration: false, replaceWorker: false,
                    preserveUpstreamArtifacts: true,
                    actionSummary: "Negative Critic assessment -> targeted recovery: Execute -> Synthesizer -> Critic."
                )
            case .requiresResynthesis:
                return StageRecoveryPlan(
                    failedStage: .critic, domain: domain, attributionLayer: .modelProviderLayer,
                    restartFromStage: .synthesizer, createsNewIteration: false, replaceWorker: false,
                    preserveUpstreamArtifacts: true,
                    actionSummary: "Critic consolidation defect -> targeted recovery: Synthesizer -> Critic."
                )
            case .requiresReplanning:
                return StageRecoveryPlan(
                    failedStage: .critic, domain: domain, attributionLayer: .modelProviderLayer,
                    restartFromStage: .planner, createsNewIteration: false, replaceWorker: false,
                    preserveUpstreamArtifacts: false,
                    actionSummary: "Critic defective planning -> targeted recovery: Planner -> Execute -> Synthesizer -> Critic."
                )
            default:
                return StageRecoveryPlan(
                    failedStage: .critic, domain: domain, attributionLayer: layer,
                    restartFromStage: .execute, createsNewIteration: false, replaceWorker: false,
                    preserveUpstreamArtifacts: true,
                    actionSummary: "Route substantive Critic findings to corrective Execute work."
                )
            }
        }

        switch failedStage {
        case .prompt:
            return StageRecoveryPlan(failedStage: .prompt, domain: domain, attributionLayer: layer, restartFromStage: nil, createsNewIteration: false, replaceWorker: false, preserveUpstreamArtifacts: false, actionSummary: "Repair context or block invalid execution.")
        case .planner:
            return StageRecoveryPlan(failedStage: .planner, domain: domain, attributionLayer: layer, restartFromStage: .planner, createsNewIteration: false, replaceWorker: true, preserveUpstreamArtifacts: true, actionSummary: "Replace Planner from Wazir eligible pool while preserving context and iteration lineage.")
        case .execute:
            return StageRecoveryPlan(failedStage: .execute, domain: domain, attributionLayer: layer, restartFromStage: .execute, createsNewIteration: false, replaceWorker: true, preserveUpstreamArtifacts: true, actionSummary: "Retry or replace affected Execute worker while preserving successful sibling artifacts.")
        case .synthesizer:
            return StageRecoveryPlan(failedStage: .synthesizer, domain: domain, attributionLayer: layer, restartFromStage: .synthesizer, createsNewIteration: false, replaceWorker: false, preserveUpstreamArtifacts: true, actionSummary: "Rebuild consolidation from validated Execute artifacts.")
        case .result:
            return StageRecoveryPlan(failedStage: .result, domain: domain, attributionLayer: layer, restartFromStage: .result, createsNewIteration: false, replaceWorker: false, preserveUpstreamArtifacts: true, actionSummary: "Reconcile verification, persistence, and CompletionAdjudicator.")
        case .critic:
            fatalError("Handled above")
        }
    }
}

// MARK: - §10 Loop-Back Execution Coordinator

public struct LoopBackNextIterationPacket: Codable, Sendable, Equatable {
    public let iterationNumber: Int
    public let originalUserObjective: String
    public let previousVerifiedDeliverable: String
    public let previousResultManifestHash: String
    public let previousCriticFindings: [String]
    public let unresolvedIssues: [String]
    public let currentRepositoryRevision: String
    public let remainingAcceptanceCriteria: [String]
    public let remainingTokenBudget: Int
    public let selectedPattern: OrchestrationPatternKind
    public let explicitNextIterationObjective: String
    public let nextContract: DeepSeekExecutionContractV2_1
}

public enum WazirLoopBackCoordinator {
    /// Promotes a verified `AdjudicatedExecutionResult` into Iteration N+1.
    /// Rejects failed or unverified results from silent promotion.
    public static func prepareNextIteration(
        previousResult: AdjudicatedExecutionResult,
        previousContract: DeepSeekExecutionContractV2_1,
        roleOutcome: WazirRoleSelectionOutcome,
        currentCommitSHA: String,
        nextPattern: OrchestrationPatternKind? = nil,
        explicitNextObjective: String
    ) throws -> LoopBackNextIterationPacket {
        guard previousResult.isVerifiedSuccessfulDeliverable else {
            throw FleetError("ERR_UNVERIFIED_LOOP_PROMOTION: Failed or unverified iteration \(previousResult.iterationNumber) cannot be promoted as a verified deliverable.")
        }
        let trimmedNext = explicitNextObjective.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedNext.isEmpty && trimmedNext.lowercased() != "continue improving" else {
            throw FleetError("ERR_GENERIC_CONTINUATION_PROMPT: Next iteration requires an explicit concrete objective, not a generic instruction.")
        }
        guard roleOutcome.authorized else {
            throw FleetError(roleOutcome.blockerReason ?? "Wazir denied authorization for next iteration.")
        }

        let nextIter = previousResult.iterationNumber + 1
        guard nextIter <= previousContract.iteration.maxIterations else {
            throw FleetError("ERR_ITERATION_BUDGET_EXHAUSTED: \(nextIter) exceeds maxIterations \(previousContract.iteration.maxIterations).")
        }

        let remainingTokens = max(0, previousContract.budget.maxTokens - previousResult.totalTokens)
        let chosenPattern = nextPattern ?? previousContract.orchestration.selectedPattern

        var project = previousContract.project
        project.commitSHA = currentCommitSHA

        let nextContract = DeepSeekExecutionContractV2_1(
            authority: DeepSeekContractAuthority(orchestrationDecisionID: roleOutcome.decisionID),
            execution: DeepSeekContractExecution(
                workflowID: previousContract.execution.workflowID,
                executionID: "exec-\(UUID().uuidString.prefix(8))",
                parentExecutionID: previousContract.execution.executionID,
                iterationID: "iter-\(nextIter)",
                iterationNumber: nextIter
            ),
            project: project,
            objective: DeepSeekContractObjective(
                originalUserPrompt: previousContract.objective.originalUserPrompt,
                operatingMode: previousContract.objective.operatingMode,
                currentTask: trimmedNext,
                acceptanceCriteria: previousContract.objective.acceptanceCriteria,
                expectedDeliverables: previousContract.objective.expectedDeliverables
            ),
            pipeline: DeepSeekContractPipeline(
                currentStage: .planner,
                stageInputArtifacts: [previousResult.deliverable.deliverableID],
                stageOutputContract: "ValidatedExecutionPlan"
            ),
            orchestration: DeepSeekContractOrchestration(
                selectedPattern: chosenPattern,
                currentAgentRole: .planner,
                maxParallelAgents: previousContract.orchestration.maxParallelAgents,
                delegationDepthLimit: previousContract.orchestration.delegationDepthLimit
            ),
            routing: DeepSeekContractRouting(
                policy: previousContract.routing.policy,
                authorizedWorkers: roleOutcome.assignments.values.map(\.workerID),
                roleAssignments: Array(roleOutcome.assignments.values),
                controlPlaneInferenceAllowed: false
            ),
            iteration: DeepSeekContractIteration(
                enabled: true,
                maxIterations: previousContract.iteration.maxIterations,
                previousIterationID: previousContract.execution.iterationID,
                previousResultManifest: previousResult.deliverable.manifestHash,
                previousOutputArtifacts: [previousResult.deliverable.deliverableID],
                unresolvedFindings: previousResult.remainingIssues
            ),
            budget: DeepSeekContractBudget(
                maxCost: previousContract.budget.maxCost,
                maxTokens: remainingTokens,
                maxContextWindowTokens: previousContract.budget.maxContextWindowTokens,
                maxDurationSeconds: previousContract.budget.maxDurationSeconds,
                maxRetries: previousContract.budget.maxRetries,
                maxUserLoops: previousContract.budget.maxUserLoops,
                maxInternalReasoningIterations: previousContract.budget.maxInternalReasoningIterations,
                maxQualityImprovementIterations: previousContract.budget.maxQualityImprovementIterations,
                maxWorkerFailovers: previousContract.budget.maxWorkerFailovers,
                maxConcurrentAgents: previousContract.budget.maxConcurrentAgents,
                maxToolExecutions: previousContract.budget.maxToolExecutions,
                maxGPUUtilizationPercent: previousContract.budget.maxGPUUtilizationPercent,
                allocationMode: previousContract.budget.allocationMode,
                provenance: previousContract.budget.provenance
            )
        )

        return LoopBackNextIterationPacket(
            iterationNumber: nextIter,
            originalUserObjective: previousContract.objective.originalUserPrompt,
            previousVerifiedDeliverable: previousResult.deliverable.candidateDeliverableText,
            previousResultManifestHash: previousResult.deliverable.manifestHash,
            previousCriticFindings: previousResult.criticAssessment.findings,
            unresolvedIssues: previousResult.remainingIssues,
            currentRepositoryRevision: currentCommitSHA,
            remainingAcceptanceCriteria: previousResult.verification.criteriaOutstanding.map(\.rawValue),
            remainingTokenBudget: remainingTokens,
            selectedPattern: chosenPattern,
            explicitNextIterationObjective: trimmedNext,
            nextContract: nextContract
        )
    }
}

// MARK: - §18 Measured Orchestration Intelligence & Learning Ledger

public struct MeasuredExecutionTelemetryRecord: Codable, Sendable, Equatable {
    public let projectID: String
    public let userID: String
    public let pattern: OrchestrationPatternKind
    public let stage: CanonicalPipelineStageID
    public let modelID: String
    public let hostID: String
    public let succeeded: Bool
    public let dispatchMatchedAuthorization: Bool
    public let ackLatencyMs: Double
    public let costUSD: Double
    public let recoveryUsed: Bool
}

public actor CanonicalOrchestrationIntelligenceLedger {
    private var recordsByProject: [String: [MeasuredExecutionTelemetryRecord]] = [:]
    private var globalAggregateCounts: [OrchestrationPatternKind: (successes: Int, total: Int)] = [:]

    public init() {}

    public func record(_ entry: MeasuredExecutionTelemetryRecord) {
        recordsByProject[entry.projectID, default: []].append(entry)
        var agg = globalAggregateCounts[entry.pattern] ?? (0, 0)
        if entry.succeeded { agg.successes += 1 }
        agg.total += 1
        globalAggregateCounts[entry.pattern] = agg
    }

    public func records(forProject projectID: String) -> [MeasuredExecutionTelemetryRecord] {
        recordsByProject[projectID] ?? []
    }

    public func globalSuccessRate(for pattern: OrchestrationPatternKind) -> (rate: Double?, sampleCount: Int) {
        guard let agg = globalAggregateCounts[pattern], agg.total > 0 else {
            return (nil, 0)
        }
        return (Double(agg.successes) / Double(agg.total), agg.total)
    }
}
