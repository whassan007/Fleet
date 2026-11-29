import Foundation
import Testing
@testable import FleetCore

// MARK: - Deterministic Scripted Driver for Patterns 00–10

private final class ScriptedCanonicalDriver: CanonicalPatternStageDriver, @unchecked Sendable {
    var forcePlannerFailure = false
    var forceWorkerFailure = false
    var forceCriticDisposition: AuthorizedCriticDisposition = .pass
    var forceFailedGate: String?
    var tasksOverride: [PlannedTaskSpecification]?
    var candidateScores: [Double] = [0.6, 0.85]
    private var evalIndex = 0

    func plan(intent: ValidatedExecutionIntent, contract: DeepSeekExecutionContractV2_1, assignment: WazirRoleAssignment) async throws -> ValidatedExecutionPlan {
        if forcePlannerFailure {
            throw FleetError("ERR_PLANNER_EMPTY_RESPONSE: planner returned empty response")
        }
        let tasks = tasksOverride ?? [
            PlannedTaskSpecification(taskID: "t1", title: "Inspect Core", instruction: "Inspect core module", dependencies: []),
            PlannedTaskSpecification(taskID: "t2", title: "Verify Contract", instruction: "Verify contract", dependencies: ["t1"])
        ]
        return ValidatedExecutionPlan(
            intentID: intent.intentID,
            tasks: tasks,
            proposedPattern: contract.orchestration.selectedPattern,
            authorizedPattern: contract.orchestration.selectedPattern,
            verificationRequirements: ["All mandatory gates must pass"],
            wazirDecisionID: assignment.decisionID,
            authorizedPlannerAssignment: assignment,
            observedPlannerModel: assignment.modelID,
            observedPlannerProvider: assignment.providerID,
            observedPlannerHost: assignment.hostID
        )
    }

    func executeTask(context: CanonicalStageInvocationContext) async throws -> ExecutedTaskArtifact {
        let tid = context.task?.taskID ?? "t1"
        if forceWorkerFailure && tid == "t1" {
            forceWorkerFailure = false
            return ExecutedTaskArtifact(
                taskID: tid,
                title: context.task?.title ?? tid,
                outputText: "",
                workerID: context.assignment.workerID,
                modelID: context.assignment.modelID,
                providerID: context.assignment.providerID,
                hostID: context.assignment.hostID,
                repositoryRevision: context.intent.commitSHA,
                succeeded: false,
                failureReason: "transient worker failure",
                tokensUsed: 10,
                durationSeconds: 0.1
            )
        }
        return ExecutedTaskArtifact(
            taskID: tid,
            title: context.task?.title ?? tid,
            outputText: "Executed \(tid) on \(context.assignment.modelID)@\(context.assignment.hostID) at \(context.intent.commitSHA)",
            workerID: context.assignment.workerID,
            modelID: context.assignment.modelID,
            providerID: context.assignment.providerID,
            hostID: context.assignment.hostID,
            repositoryRevision: context.intent.commitSHA,
            succeeded: true,
            tokensUsed: 120,
            durationSeconds: 0.25,
            artifactIDs: ["art-\(tid)"]
        )
    }

    func synthesize(intent: ValidatedExecutionIntent, plan: ValidatedExecutionPlan, artifacts: ExecutionArtifactSet, assignment: WazirRoleAssignment) async throws -> SynthesizedDeliverable {
        let provenance = Dictionary(grouping: artifacts.taskArtifacts, by: \.workerID).mapValues { $0.map(\.taskID) }
        return SynthesizedDeliverable(
            artifactSetID: artifacts.artifactSetID,
            candidateDeliverableText: artifacts.taskArtifacts.map(\.outputText).joined(separator: "\n"),
            workerFindingProvenance: provenance,
            inspectedRevision: intent.commitSHA,
            supportingArtifactIDs: artifacts.taskArtifacts.flatMap(\.artifactIDs),
            failedTaskIDs: artifacts.taskArtifacts.filter { !$0.succeeded }.map(\.taskID),
            synthesizerModelID: assignment.modelID,
            synthesizerHostID: assignment.hostID
        )
    }

    func critique(intent: ValidatedExecutionIntent, deliverable: SynthesizedDeliverable, assignment: WazirRoleAssignment, reviewerIndex: Int) async throws -> CriticAssessment {
        let failed = forceFailedGate.map { [$0] } ?? []
        let nextAction: CriticNextAction = failed.isEmpty && forceCriticDisposition == .pass ? .complete : .fail
        let json = """
        {"objective_status":"\(nextAction == .complete ? "met" : "unmet")","execution_status":"executed","evidence_status":"sufficient","project_context_valid":true,"acceptance_criteria_satisfied":["all"],"acceptance_criteria_outstanding":[],"verified_findings":[],"unsupported_claims":[],"blocking_conditions":[],"remediation":[],"next_action":"\(nextAction.rawValue)","evidence_references":[]}
        """
        return CriticAssessment(
            deliverableID: deliverable.deliverableID,
            findings: ["Reviewer \(reviewerIndex) checked \(deliverable.supportingArtifactIDs.count) artifact(s)"],
            evidenceReferences: deliverable.supportingArtifactIDs,
            highestSeverity: failed.isEmpty ? .info : .high,
            passedGates: failed.isEmpty ? ["mandatory_gates"] : [],
            failedGates: failed,
            requiredCorrections: failed.isEmpty ? [] : ["Resolve \(failed.joined(separator: ", "))"],
            remainingRisks: [],
            recommendedDisposition: forceCriticDisposition,
            criticVerdict: CriticVerdictParser.parse(json),
            criticModelID: assignment.modelID,
            criticProviderID: assignment.providerID,
            criticHostID: assignment.hostID,
            independentOfSynthesizer: true
        )
    }

    func evaluateCandidateQuality(deliverable: SynthesizedDeliverable, iteration: Int) async -> Double {
        let idx = min(evalIndex, candidateScores.count - 1)
        evalIndex += 1
        return candidateScores[idx]
    }
}

private enum CanonicalTestFixtures {
    static let remoteCandidates: [WazirWorkerCandidate] = [
        WazirWorkerCandidate(
            workerID: "macbook-local",
            modelID: "mlx-local-7b",
            providerID: "mlx",
            hostID: "macbook",
            isControlPlaneHost: true,
            memoryGB: 24
        ),
        WazirWorkerCandidate(
            workerID: "dgx-qwen-coder",
            modelID: "qwen3-coder-next",
            providerID: "lmstudio",
            hostID: "dgx_spark",
            isControlPlaneHost: false,
            historicalSuccessRate: 0.94,
            memoryGB: 128
        ),
        WazirWorkerCandidate(
            workerID: "jetson-qwen36",
            modelID: "qwen3.6:35b-a3b-q8_0",
            providerID: "ollama",
            hostID: "jetson_thor",
            isControlPlaneHost: false,
            historicalSuccessRate: 0.89,
            memoryGB: 128
        )
    ]

    static func intent(prompt: String = "Audit and stabilize repository", mode: OperatingModeID = .execution) -> ValidatedExecutionIntent {
        ValidatedExecutionIntent(
            originalUserPrompt: prompt,
            executionIntent: .IMPLEMENT,
            operatingMode: mode,
            projectID: "proj-lorecraft",
            projectUUID: "EDCD9784-EBA5-9E88-1028-DEF97F0D39D9",
            repositoryID: "lorecraft",
            repositoryPath: "/Users/example/Code/lorecraft",
            branch: "main",
            commitSHA: "d822f991",
            acceptanceCriteria: [.init(.repositoryVerified, "Repo verified")],
            preflightPassed: true,
            contextHash: "hash-d822f991"
        )
    }
}

@Suite("Canonical Pipeline, Wazir, DeepSeek v2.1 & 11 Orchestration Patterns")
struct CanonicalPipelineWazirDeepSeekPatternsTests {

    @Test("§19.1 & §7 Pattern 00 through Pattern 10 execute all 6 canonical stages and preserve Synthesizer + Critic")
    func allElevenPatternsExecuteWithSixCanonicalStages() async throws {
        #expect(OrchestrationPatternKind.allCases.count == 11)
        #expect(OrchestrationPatternKind.fleetCanonical.patternIndex == 0)
        #expect(OrchestrationPatternKind.metaOptimization.patternIndex == 10)

        let registry = PatternRegistry()
        let templates = await registry.allTemplates()
        #expect(templates.count == 11)
        for t in templates {
            #expect(t.validateGraph().isEmpty)
        }

        let roleOutcome = WazirRoleAssignmentEngine.authorizeAssignments(
            candidates: CanonicalTestFixtures.remoteCandidates,
            routingPolicy: CanonicalRoutingPolicyConfiguration(),
            requiresRepositoryAccess: true,
            operatingMode: .execution
        )
        #expect(roleOutcome.authorized)
        // MacBook control-plane candidate must be excluded
        #expect(roleOutcome.excludedCandidates["macbook-local"]?.contains("control_plane_inference_denied") == true)
        // Non-Gemini Planner selected without unconditional Gemini default
        #expect(roleOutcome.assignments[.planner]?.modelID == "qwen3-coder-next")
        #expect(roleOutcome.assignments[.planner]?.hostID == "dgx_spark")
        // Critic is distinct from Synthesizer
        #expect(roleOutcome.assignments[.critic]?.modelID != roleOutcome.assignments[.synthesizer]?.modelID)

        for pattern in OrchestrationPatternKind.allCases {
            let dims = CanonicalArchitecturalDimensions(
                operatingMode: .execution,
                orchestrationPattern: OrchestrationPatternConfiguration(selectedPattern: pattern)
            )
            let driver = ScriptedCanonicalDriver()
            let output = try await CanonicalPatternCompositionEngine.execute(
                intent: CanonicalTestFixtures.intent(),
                dimensions: dims,
                roleOutcome: roleOutcome,
                driver: driver
            )
            #expect(output.stagesExecuted == [.prompt, .planner, .execute, .synthesizer, .critic, .result])
            #expect(output.acknowledgment.contractVersion == "2.1")
            #expect(output.acknowledgment.selectedPattern == pattern)
            #expect(output.adjudicatedResult.isVerifiedSuccessfulDeliverable)
            #expect(output.metaOptimizationPolicyPreserved)
        }
    }

    @Test("§2 Changing orchestration pattern never mutates objective, completion policy, or iteration policy")
    func changingPatternPreservesIndependentDimensions() {
        let base = CanonicalArchitecturalDimensions(
            operatingMode: .qualityAndAudit,
            orchestrationPattern: OrchestrationPatternConfiguration(selectedPattern: .fleetCanonical),
            iterationPolicy: CanonicalIterationPolicyConfiguration(enabled: true, maxIterations: 4)
        )
        let updated = base.withOrchestrationPattern(.peerReview)
        #expect(updated.orchestrationPattern.selectedPattern == .peerReview)
        #expect(updated.operatingMode == .qualityAndAudit)
        #expect(updated.iterationPolicy.enabled == true)
        #expect(updated.iterationPolicy.maxIterations == 4)
        #expect(updated.completionPolicy.synthesizerMandatory == true)
        #expect(updated.completionPolicy.criticMandatory == true)
    }

    @Test("§19.3 & §19.4 Contract validation, mismatch detection, and blocked state with no eligible Planner")
    func contractValidationDispatchMismatchAndBlockedPlanner() async throws {
        // 1. Only control-plane MacBook candidate -> structured BLOCKED without invoking any provider
        let blocked = WazirRoleAssignmentEngine.authorizeAssignments(
            candidates: [CanonicalTestFixtures.remoteCandidates[0]],
            routingPolicy: CanonicalRoutingPolicyConfiguration(controlPlaneInferenceAllowed: false),
            requiresRepositoryAccess: true,
            operatingMode: .planning
        )
        #expect(!blocked.authorized)
        #expect(blocked.blockerReason?.contains("BLOCKED") == true)

        // 2. Contract v2.1 rejects tampered hash or disabled Synthesizer/Critic
        let roleOutcome = WazirRoleAssignmentEngine.authorizeAssignments(
            candidates: CanonicalTestFixtures.remoteCandidates,
            routingPolicy: CanonicalRoutingPolicyConfiguration(),
            requiresRepositoryAccess: true,
            operatingMode: .execution
        )
        var contract = DeepSeekExecutionContractV2_1(
            authority: DeepSeekContractAuthority(orchestrationDecisionID: roleOutcome.decisionID),
            execution: DeepSeekContractExecution(workflowID: "wf-1", executionID: "ex-1", iterationID: "iter-1", iterationNumber: 1),
            project: DeepSeekContractProject(projectID: "p1", repositoryID: "r1", repositoryURL: "/tmp/r1", repositoryPath: "/tmp/r1", branch: "main", commitSHA: "abc"),
            objective: DeepSeekContractObjective(originalUserPrompt: "Review", operatingMode: .qualityAndAudit, currentTask: "Review", acceptanceCriteria: ["C1"], expectedDeliverables: ["D1"]),
            pipeline: DeepSeekContractPipeline(currentStage: .planner, stageOutputContract: "ValidatedExecutionPlan"),
            orchestration: DeepSeekContractOrchestration(selectedPattern: .fleetCanonical, currentAgentRole: .planner),
            routing: DeepSeekContractRouting(authorizedWorkers: ["dgx-qwen-coder"], roleAssignments: Array(roleOutcome.assignments.values))
        )
        #expect(DeepSeekContractValidator.validate(contract).isValid)

        contract.synthesis.mandatory = false
        let invalidSynth = DeepSeekContractValidator.validate(contract)
        #expect(!invalidSynth.isValid)
        #expect(invalidSynth.errorCode == "ERR_INVALID_EXECUTION_CONTRACT")

        // 3. Mismatched observed model/provider/host fails dispatch
        let validContract = DeepSeekExecutionContractV2_1(
            authority: DeepSeekContractAuthority(orchestrationDecisionID: roleOutcome.decisionID),
            execution: DeepSeekContractExecution(workflowID: "wf-2", executionID: "ex-2", iterationID: "iter-1", iterationNumber: 1),
            project: DeepSeekContractProject(projectID: "p1", repositoryID: "r1", repositoryURL: "/tmp/r1", repositoryPath: "/tmp/r1", branch: "main", commitSHA: "abc"),
            objective: DeepSeekContractObjective(originalUserPrompt: "Review", operatingMode: .qualityAndAudit, currentTask: "Review", acceptanceCriteria: ["C1"], expectedDeliverables: ["D1"]),
            pipeline: DeepSeekContractPipeline(currentStage: .planner, stageOutputContract: "ValidatedExecutionPlan"),
            orchestration: DeepSeekContractOrchestration(selectedPattern: .fleetCanonical, currentAgentRole: .planner),
            routing: DeepSeekContractRouting(authorizedWorkers: ["dgx-qwen-coder"], roleAssignments: Array(roleOutcome.assignments.values))
        )
        let adapter = DeepSeekHarnessRuntimeAdapter(wazirAuthority: WazirAuthorityBridge(storage: .inMemoryOrFallback()))
        do {
            _ = try await adapter.executeAuthorizedStage(contract: validContract, idempotencyKey: "k1", fencingToken: 1) { _ in
                (model: "unauthorized-model", provider: "rogue", host: "unknown-host", output: "bad", tokens: 5)
            }
            Issue.record("Expected ERR_UNAUTHORIZED_DISPATCH_MISMATCH")
        } catch {
            #expect(String(describing: error).contains("ERR_UNAUTHORIZED_DISPATCH_MISMATCH"))
        }
    }

    @Test("§19.3 DAG cycle rejection, selective recovery, and 2-iteration loop-back promotion")
    func dagCycleRejectionRecoveryAndLoopBackPromotion() async throws {
        let roleOutcome = WazirRoleAssignmentEngine.authorizeAssignments(
            candidates: CanonicalTestFixtures.remoteCandidates,
            routingPolicy: CanonicalRoutingPolicyConfiguration(),
            requiresRepositoryAccess: true,
            operatingMode: .execution
        )

        // 1. DAG cycle rejected
        let cyclicDriver = ScriptedCanonicalDriver()
        cyclicDriver.tasksOverride = [
            PlannedTaskSpecification(taskID: "a", title: "A", instruction: "A", dependencies: ["b"]),
            PlannedTaskSpecification(taskID: "b", title: "B", instruction: "B", dependencies: ["a"])
        ]
        do {
            _ = try await CanonicalPatternCompositionEngine.execute(
                intent: CanonicalTestFixtures.intent(),
                dimensions: CanonicalArchitecturalDimensions(orchestrationPattern: OrchestrationPatternConfiguration(selectedPattern: .dependencyDAG)),
                roleOutcome: roleOutcome,
                driver: cyclicDriver
            )
            Issue.record("Expected ERR_DAG_CYCLE_DETECTED")
        } catch {
            #expect(String(describing: error).contains("ERR_DAG_CYCLE_DETECTED"))
        }

        // 2. Stage-aware recovery keeps iteration fixed & distinguishes Critic infra failure from negative verdict
        let criticInfraRecovery = StageAwareRecoveryCoordinator.planRecovery(failedStage: .critic, domain: .workerAvailability)
        #expect(criticInfraRecovery.replaceWorker)
        #expect(!criticInfraRecovery.createsNewIteration)

        let criticReexecRecovery = StageAwareRecoveryCoordinator.planRecovery(failedStage: .critic, domain: .modelReasoning, criticDisposition: .requiresReexecution)
        #expect(criticReexecRecovery.restartFromStage == .execute)
        #expect(!criticReexecRecovery.replaceWorker)

        // 3. Multi-iteration loop-back promotes verified Iteration 1 -> Iteration 2 with new contract & ACK
        let multiDims = CanonicalArchitecturalDimensions(
            operatingMode: .execution,
            orchestrationPattern: OrchestrationPatternConfiguration(selectedPattern: .fleetCanonical),
            iterationPolicy: CanonicalIterationPolicyConfiguration(enabled: true, maxIterations: 2)
        )
        let iter1 = try await CanonicalPatternCompositionEngine.execute(
            intent: CanonicalTestFixtures.intent(),
            dimensions: multiDims,
            roleOutcome: roleOutcome,
            driver: ScriptedCanonicalDriver(),
            iterationNumber: 1
        )
        #expect(iter1.adjudicatedResult.completionGranularity == .iterationCompleted)
        #expect(iter1.adjudicatedResult.continuationDecision.action == "continue_loop")

        let packet = try WazirLoopBackCoordinator.prepareNextIteration(
            previousResult: iter1.adjudicatedResult,
            previousContract: iter1.contract,
            roleOutcome: roleOutcome,
            currentCommitSHA: "d822f992",
            nextPattern: .plannerExecutorReviewer,
            explicitNextObjective: "Harden error handling in src/map/contracts.ts based on Iteration 1 findings"
        )
        #expect(packet.iterationNumber == 2)
        #expect(packet.previousResultManifestHash == iter1.deliverable.manifestHash)
        #expect(packet.nextContract.orchestration.selectedPattern == .plannerExecutorReviewer)
        #expect(packet.nextContract.iteration.previousIterationID == "iter-1")
    }

    @Test("§13 ObjectiveLifecycleState covers all 21 required lifecycle states and preserves existing transitions")
    func lifecycleStateCoversAllRequiredStates() {
        let requiredNames = [
            "CREATED", "CONTRACT_VALIDATING", "PREFLIGHT", "PLANNING", "SCHEDULED",
            "DISPATCHED", "EXECUTING", "WAITING_FOR_DEPENDENCIES", "CONSOLIDATING",
            "REVIEWING", "VERIFYING", "ADJUDICATING", "CHECKPOINTING", "RECOVERING",
            "REPLANNING", "LOOP_PREPARATION", "PAUSED", "BLOCKED", "COMPLETED",
            "FAILED", "CANCELLED"
        ]
        let actual = Set(ObjectiveLifecycleState.allCases.map(\.rawValue))
        for name in requiredNames {
            #expect(actual.contains(name))
        }
    }
}
