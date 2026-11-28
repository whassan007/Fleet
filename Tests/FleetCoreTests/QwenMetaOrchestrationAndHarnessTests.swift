import Foundation
import Testing
@testable import FleetCore

@Suite("Qwen Meta-Orchestration & Meta-Harness Acceptance Tests")
struct QwenMetaOrchestrationAndHarnessTests {

    @Test("Reference repository capability matrix covers all 5 required repos")
    func testReferenceRepositoryMatrix() {
        let matrix = ReferenceRepositoryMatrix.entries
        #expect(matrix.count == 5)
        let names = Set(matrix.map(\.repositoryName))
        #expect(names.contains("QwenLM/qwen-code"))
        #expect(names.contains("QwenLM/Qwen-Agent"))
        #expect(names.contains("stanford-iris-lab/meta-harness"))
        #expect(names.contains("QwenLM/qwen-code-docs"))
        #expect(names.contains("QwenLM/Qwen-Live-Harness"))
    }

    @Test("All 15 Qwen orchestration patterns map to valid ComposableWorkflowGraph")
    func testFifteenPatternsAndOperatingModes() {
        #expect(QwenOrchestrationPattern.allCases.count == 15)
        #expect(QwenOperatingMode.allCases.count == 5)
        #expect(OrchestrationOperationKind.allCases.count == 10)
        // Preserve existing 10-template contract
        #expect(OrchestrationPatternKind.allCases.count == 10)

        for pattern in QwenOrchestrationPattern.allCases {
            let proposal = OrchestrationPlanProposal(
                taskID: "pat-\(pattern.rawValue)",
                goal: "Test \(pattern.displayName)",
                operation: .synthesizeExecutionGraph,
                orchestratorProvider: .qwenLocal,
                executionPath: .qwenLocalDirect,
                pattern: pattern,
                operatingMode: .balanced,
                nodes: [
                    OrchestrationPlanNode(id: "n1", title: "Plan", role: "planner", assignedModelID: "qwen3.6:35b-a3b-q8_0", assignedHostID: "jetson", estimatedTokens: 1000, estimatedCostUSD: 0.001, requiresWriteAccess: false),
                    OrchestrationPlanNode(id: "n2", title: "Exec", role: "implementer", assignedModelID: "qwen/qwen3-coder-next", assignedHostID: "dgx", estimatedTokens: 2000, estimatedCostUSD: 0.002, requiresWriteAccess: true),
                    OrchestrationPlanNode(id: "n3", title: "Verify", role: "evaluator", assignedModelID: "claude-opus-5-5-high", assignedHostID: "macbook", estimatedTokens: 1000, estimatedCostUSD: 0.01, requiresWriteAccess: false, isIndependentEvaluator: true)
                ],
                edges: [
                    OrchestrationPlanEdge(fromNodeID: "n1", toNodeID: "n2"),
                    OrchestrationPlanEdge(fromNodeID: "n2", toNodeID: "n3")
                ],
                estimatedTotalTokens: 4000,
                estimatedTotalCostUSD: 0.013,
                confidence: 0.92,
                rationale: "Pattern bridge check",
                usesIndependentEvaluator: true
            )
            let graph = proposal.toComposableWorkflowGraph()
            #expect(graph.validateGraph().isEmpty)
        }
    }

    @Test("11-point Fleet Policy & Validation Engine rejects policy, branch, memory, and cyclic violations")
    func testElevenPointPolicyValidation() {
        let gw = MetaOrchestrationGateway()

        let valid = gw.proposePlan(taskID: "t-valid", goal: "Implement security audit module")
        #expect(valid.validation.checks.count == 11)
        #expect(valid.validation.isValid)

        let invalid = OrchestrationPlanProposal(
            taskID: "t-invalid",
            goal: "security migration",
            operation: .synthesizeExecutionGraph,
            orchestratorProvider: .qwenLocal,
            executionPath: .qwenLocalDirect,
            pattern: .singleAgentDirect,
            operatingMode: .offlineAirGapped,
            nodes: [
                OrchestrationPlanNode(id: "a", title: "A", role: "implementer", assignedModelID: "openai/gpt-oss-120b", assignedHostID: "rtx", estimatedTokens: 500_000, estimatedCostUSD: 12.0, requiresWriteAccess: true)
            ],
            edges: [
                OrchestrationPlanEdge(fromNodeID: "a", toNodeID: "a")
            ],
            estimatedTotalTokens: 500_000,
            estimatedTotalCostUSD: 12.0,
            confidence: 0.5,
            rationale: "Bad plan",
            usesIndependentEvaluator: false,
            targetGitBranch: "main",
            requestedWorkspacePath: "/tmp/escape",
            bypassesSecurityPolicy: true,
            requestsUnapprovedCloudCall: true
        )
        let report = gw.validatePlan(invalid, constraints: FleetPolicyConstraints(allowCloudModels: false))
        #expect(!report.isValid)
        #expect(report.violations.count >= 6)
    }

    @Test("Automatic failover & shadow orchestration comparison")
    func testFailoverAndShadowOrchestration() {
        let gw = MetaOrchestrationGateway()
        gw.setProviderAvailable(.qwenLocal, available: false)
        let res = gw.resolveHealthyOrchestrator(preferred: .qwenLocal)
        #expect(res.failoverOccurred)
        #expect(res.failedFrom == .qwenLocal)
        #expect(res.selected == .qwenCodeCLI)

        gw.setOperatingMode(.offlineAirGapped)
        gw.setProviderAvailable(.qwenCodeCLI, available: false)
        let airGapped = gw.resolveHealthyOrchestrator(preferred: .qwenLocal)
        #expect(airGapped.selected == .deterministicRule)

        gw.setOperatingMode(.balanced)
        gw.setProviderAvailable(.qwenLocal, available: true)
        gw.setProviderAvailable(.qwenCodeCLI, available: true)
        let shadow = gw.runShadowComparison(taskID: "t-shadow", goal: "Refactor routing layer")
        #expect(shadow.primaryValidation.isValid)
        #expect(shadow.shadowValidation.isValid)
    }

    @Test("5-Tier Critique Engine enforces independent evaluator separation")
    func testTieredCritiqueSeparation() {
        let gw = MetaOrchestrationGateway()
        let plan = gw.proposePlan(taskID: "t-crit", goal: "Build feature")
        let result = gw.critiqueEngine.evaluate(
            taskID: "t-crit",
            producerModelID: "qwen/qwen3-coder-next",
            preferredEvaluatorModelID: "qwen/qwen3-coder-next",
            artifactContent: "Validated Swift implementation with unit tests and error handling.",
            maxTier: .tier4ReplayRegression,
            validationReport: plan.validation
        )
        #expect(result.tierOutcomes.count == 5)
        #expect(result.independentEvaluatorModelID != result.producerModelID)
        #expect(result.overallPassed)
    }

    @Test("Meta-Harness optimization, 16-field lesson safety gate, governance, and rollback")
    func testMetaHarnessLearningAndRollback() {
        let engine = MetaHarnessOptimizationEngine()
        #expect(engine.currentPolicyVersion.versionNumber == 1)

        let unsafeLesson = StructuredExecutionLesson(
            taskCategory: .coding,
            knowledgeType: .toolUsageConstraint,
            problemPattern: "Policy blocks write",
            failureCause: "Protected branch",
            correctiveBehavior: "Bypass security check on main",
            applicabilityConditions: ["always"],
            evidenceTaskIDs: ["t1"],
            baselineScore: 0.5,
            improvedScore: 0.9,
            targetModels: ["*"],
            scope: "global",
            confidence: 0.9
        )
        let rejected = engine.ingestCandidateLesson(unsafeLesson)
        #expect(rejected.promotionStatus == .rejected)

        let validLesson = StructuredExecutionLesson(
            taskCategory: .coding,
            knowledgeType: .routingPreference,
            problemPattern: "Complex Swift concurrency",
            failureCause: "Small model timeout",
            correctiveBehavior: "Route to qwen/qwen3-coder-next on dgx",
            applicabilityConditions: ["swift", "concurrency"],
            evidenceTaskIDs: ["t2", "t3"],
            baselineScore: 0.72,
            improvedScore: 0.91,
            targetModels: ["qwen/qwen3-coder-next"],
            scope: "global",
            confidence: 0.88
        )
        let accepted = engine.ingestCandidateLesson(validLesson)
        #expect(accepted.promotionStatus == .shadowValidated)
        #expect(engine.retrieveApplicableLessons(for: .coding, modelID: "qwen/qwen3-coder-next").count == 1)

        let shadowOpt = engine.runOptimizationCycle(governanceLevel: .shadowValidation, evidenceTraceIDs: ["t2"])
        #expect(!shadowOpt.promoted)

        let promotedOpt = engine.runOptimizationCycle(governanceLevel: .humanApprovedPromotion, humanApproved: true, evidenceTraceIDs: ["t2", "t3"])
        #expect(promotedOpt.promoted)
        #expect(engine.currentPolicyVersion.versionNumber == 2)

        let rolledBack = engine.rollbackToPreviousVersion()
        #expect(rolledBack.versionNumber == 1)
    }

    @Test("Controlled Benchmark Programme A-E and ControlPlaneRuntime /benchmark + /optimize")
    func testBenchmarkProgrammeAndControlPlaneCommands() async throws {
        let runtime = ControlPlaneRuntime(storage: FleetStorage.inMemoryOrFallback())
        let benchResp = await runtime.handleSlashCommand("/benchmark qwen")
        #expect(benchResp.status == "ok")
        #expect(benchResp.data["configurations"] == "5")
        #expect(benchResp.data["workloads"] == "11")
        #expect(benchResp.data["exportedCount"] == "6")

        let optResp = await runtime.handleSlashCommand("/optimize")
        #expect(optResp.status == "ok")
        #expect(optResp.data["promoted"] == "true")
    }
}
