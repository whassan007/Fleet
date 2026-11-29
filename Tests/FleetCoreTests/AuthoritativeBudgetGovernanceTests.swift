import Foundation
import Testing
@testable import FleetCore

@Suite("Authoritative Budget Governance & Wazir/DeepSeek Integration")
struct AuthoritativeBudgetGovernanceTests {
    static let groundedReview = """
    ## Findings
    - src/auth.ts:3 compares secrets with `==`, which is not constant-time; use a timing-safe comparison.
    - packages/core/src/index.ts:2 builds quest IDs without validating `n`.
    Reviewed: src/auth.ts, src/util.ts, packages/core/src/index.ts.
    """

    private final class SyncCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func next() -> Int {
            lock.withLock {
                let c = count
                count += 1
                return c
            }
        }
    }

    private func makeStorage() throws -> FleetStorage {
        try FleetStorage(location: .inMemory)
    }

    private func makeFileStorage() throws -> (FleetStorage, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fleet-budget-test-\(UUID().uuidString)", isDirectory: true)
        let storage = try FleetStorage(location: .directory(dir))
        return (storage, dir)
    }

    private func remoteCandidates() -> [WazirWorkerCandidate] {
        [
            WazirWorkerCandidate(
                workerID: "dgx-qwen3-coder-next",
                modelID: "qwen/qwen3-coder-next",
                providerID: "lmstudio",
                hostID: "dgx",
                isControlPlaneHost: false,
                isOnline: true,
                isLoaded: true,
                estimatedCostPer1kTokensUSD: 0.0,
                estimatedLatencyMs: 320,
                historicalSuccessRate: 0.94,
                policyAllowed: true,
                memoryGB: 128
            ),
            WazirWorkerCandidate(
                workerID: "jetson-qwen3.6",
                modelID: "qwen3.6:35b-a3b-q8_0",
                providerID: "ollama",
                hostID: "jetson",
                isControlPlaneHost: false,
                isOnline: true,
                isLoaded: true,
                estimatedCostPer1kTokensUSD: 0.0,
                estimatedLatencyMs: 450,
                historicalSuccessRate: 0.90,
                policyAllowed: true,
                memoryGB: 64
            ),
        ]
    }

    // 1. Three user-requested loops with an initial two-iteration internal allocation
    @Test("1. Three user-requested loops with initial 2-iteration internal allocation")
    func testThreeUserLoopsWithInitialTwoInternalIterationsAllocation() async throws {
        let storage = try makeStorage()
        let ledger = AuthoritativeBudgetLedger(storage: storage)
        let inputs = WazirBudgetAllocationInputs(
            projectID: "proj-lorecraft",
            runID: "run-3loops",
            taskComplexityScore: 0.6,
            selectedPattern: .fleetCanonical,
            userRequestedLoops: 3,
            allocationMode: .adaptive,
            availableWorkers: remoteCandidates(),
            availableMemoryGB: 128,
            acceptanceCriteriaCount: 8,
            manualInternalIterationsPerLoop: 2
        )
        let envelope = WazirAdaptiveBudgetAllocator.allocate(inputs)
        try await ledger.registerRunEnvelope(envelope)

        let snap = await ledger.runSnapshot(runID: "run-3loops", projectID: "proj-lorecraft")
        #expect(snap.userLoopsAuthorized == 3)
        #expect(snap.internalIterationsAuthorized == 6)
        #expect(envelope.feasibility.isFeasible)
        #expect(snap.entries.count == 12)
        for dim in BudgetDimension.allCases {
            #expect(snap.entry(dimension: dim) != nil)
        }
    }

    // 2. Critic failure and worker failover without consuming a user loop
    @Test("2. Critic failure and worker failover do not consume a user orchestration loop")
    func testCriticFailureAndWorkerFailoverDoNotConsumeUserLoop() async throws {
        let storage = try makeStorage()
        let ledger = AuthoritativeBudgetLedger(storage: storage)
        let repo = try await IntegrityFixtures.lorecraft()

        let criticAttemptCounter = SyncCounter()
        let fleet = ScriptedFleet { req, _ in
            if req.role == .critic {
                let n = criticAttemptCounter.next()
                if n == 0 {
                    return .workerUnavailable("jetson offline")
                }
                if n == 1 {
                    return ScriptedFleet.ok("   ", tokens: 25) // empty critic response triggers failover
                }
                return ScriptedFleet.ok(IntegrityFixtures.critic("COMPLETE"), tokens: 120)
            }
            if req.role == .worker || req.role == .synthesizer {
                return ScriptedFleet.ok(Self.groundedReview, tokens: 150)
            }
            return ScriptedFleet.ok(Self.groundedReview, tokens: 80)
        }

        let config = ObjectiveRunConfiguration(
            request: "Perform a code review of the repository",
            requestedPath: repo,
            budget: ExecutionBudget(maxIterations: 3),
            budgetLedger: ledger,
            budgetAllocationMode: .adaptive
        )
        let record = await ObjectiveLoopRunner.run(config, executor: fleet.executor)
        #expect(record.outcome == .completed, "reason=\(record.reason)")
        let snap = try #require(record.budgetLedgerSnapshot)
        #expect(snap.userLoopsUsed == 1)
        #expect(snap.userLoopsAuthorized == 3)
        #expect(snap.workerFailoversUsed >= 1)
    }

    // 3. Dynamic extension within authorized limits
    @Test("3. Dynamic Wazir extension within authorized hard ceiling succeeds")
    func testDynamicExtensionWithinAuthorizedLimits() async throws {
        let storage = try makeStorage()
        let ledger = AuthoritativeBudgetLedger(storage: storage)
        let envelope = WazirAdaptiveBudgetAllocator.allocate(WazirBudgetAllocationInputs(
            projectID: "proj-ext",
            runID: "run-ext",
            userRequestedLoops: 3,
            allocationMode: .adaptive,
            availableWorkers: remoteCandidates(),
            manualInternalIterationsPerLoop: 2
        ))
        try await ledger.registerRunEnvelope(envelope)

        let ctx = BudgetScopeContext(projectID: "proj-ext", runID: "run-ext")
        try await ledger.consume(
            dimension: .qualityImprovementIterations,
            scope: .run,
            scopeContext: ctx,
            amount: 6.0,
            idempotencyKey: "consume-qual-6"
        )

        let grace = try await WazirGracefulExhaustionCoordinator.evaluate(
            runID: "run-ext",
            projectID: "proj-ext",
            exhaustedDimension: .qualityImprovementIterations,
            allMandatoryCriteriaSatisfied: false,
            outstandingCriteriaCount: 1,
            remediationItems: ["Fix remaining check"],
            recentProgressFlags: [true, true],
            averageTokensPerIteration: 3000,
            averageSecondsPerIteration: 20,
            averageCostPerIterationUSD: nil,
            ledger: ledger,
            checkpointID: "cp-1"
        )
        if case .extendedByWazir(let dim, let newLimit, _) = grace {
            #expect(dim == .qualityImprovementIterations)
            #expect(newLimit > 6.0)
        } else {
            Issue.record("Expected Wazir soft extension within hard ceiling, got \(String(describing: grace))")
        }
    }

    // 4. Unauthorized budget extensions
    @Test("4. Unauthorized worker, runtime, and learning budget escalations are rejected")
    func testUnauthorizedBudgetExtensionsRejected() async throws {
        let storage = try makeStorage()
        let ledger = AuthoritativeBudgetLedger(storage: storage)
        let optimizer = BudgetLearningOptimizer(storage: storage)
        let ctx = BudgetScopeContext(projectID: "proj-sec", runID: "run-sec")
        let entry = try await ledger.registerAllocation(
            scope: .run,
            scopeContext: ctx,
            dimension: .financialExpenditure,
            allocation: 10.0,
            hardCeiling: 10.0,
            limitKind: .hard,
            provenance: .userExplicit,
            authority: .userOperator
        )

        await #expect(throws: BudgetGovernanceError.self) {
            _ = try await ledger.requestExtension(
                budgetID: entry.budgetID,
                additionalAmount: 5.0,
                authority: .workerDenied,
                reason: "Worker trying to raise budget"
            )
        }
        await #expect(throws: BudgetGovernanceError.self) {
            _ = try await ledger.requestExtension(
                budgetID: entry.budgetID,
                additionalAmount: 5.0,
                authority: .deepseekRuntime,
                reason: "Runtime trying to raise budget"
            )
        }
        await #expect(throws: BudgetGovernanceError.self) {
            _ = try await ledger.requestExtension(
                budgetID: entry.budgetID,
                additionalAmount: 5.0,
                authority: .wazir,
                reason: "Wazir cannot override HARD limit"
            )
        }
        await #expect(throws: BudgetGovernanceError.self) {
            try await optimizer.attemptModifyHardLimit(dimension: .financialExpenditure)
        }
    }

    // 5. Simultaneous agent reservations
    @Test("5. Simultaneous agent reservations are atomic, concurrency-safe, and idempotent")
    func testSimultaneousAgentReservationsConcurrencyAndIdempotency() async throws {
        let storage = try makeStorage()
        let ledger = AuthoritativeBudgetLedger(storage: storage)
        let runCtx = BudgetScopeContext(projectID: "proj-conc", runID: "run-conc")
        _ = try await ledger.registerAllocation(
            scope: .run,
            scopeContext: runCtx,
            dimension: .inputOutputTokens,
            allocation: 10_000,
            hardCeiling: 10_000,
            limitKind: .hard,
            provenance: .userExplicit,
            authority: .userOperator
        )

        // Attempt 5 concurrent reservations of 3,000 tokens each (max 3 can succeed = 9,000 <= 10,000)
        let results = await withTaskGroup(of: Bool.self) { group in
            for i in 0..<5 {
                group.addTask {
                    let agentCtx = BudgetScopeContext(projectID: "proj-conc", runID: "run-conc", agentID: "w\(i)")
                    do {
                        _ = try await ledger.reserve(
                            dimension: .inputOutputTokens,
                            scope: .agent,
                            scopeContext: agentCtx,
                            amount: 3_000,
                            idempotencyKey: "res-w\(i)"
                        )
                        return true
                    } catch {
                        return false
                    }
                }
            }
            var outcomes: [Bool] = []
            for await ok in group { outcomes.append(ok) }
            return outcomes
        }
        let succeeded = results.filter { $0 }.count
        #expect(succeeded == 3)

        // Idempotency: repeating an existing idempotencyKey returns the same receipt without reserving extra
        let dup = try await ledger.reserve(
            dimension: .inputOutputTokens,
            scope: .agent,
            scopeContext: BudgetScopeContext(projectID: "proj-conc", runID: "run-conc", agentID: "w0"),
            amount: 3_000,
            idempotencyKey: "res-w0"
        )
        #expect(dup.reservedAmount == 3_000)
        let snap = await ledger.runSnapshot(runID: "run-conc", projectID: "proj-conc")
        let tokEntry = try #require(snap.entry(dimension: .inputOutputTokens))
        #expect(Int(tokEntry.reservedResources) == 9_000)
    }

    // 6. Token and cost accounting
    @Test("6. Token and cost accounting tracks measured vs unmeasured without fabrication")
    func testTokenAndCostAccountingAcrossScopesWithoutFabrication() async throws {
        let storage = try makeStorage()
        let ledger = AuthoritativeBudgetLedger(storage: storage)
        let projCtx = BudgetScopeContext(projectID: "proj-acct")
        let runCtx = BudgetScopeContext(projectID: "proj-acct", runID: "run-acct")

        _ = try await ledger.registerAllocation(
            scope: .project,
            scopeContext: projCtx,
            dimension: .inputOutputTokens,
            allocation: 100_000,
            limitKind: .hard,
            provenance: .projectPolicy,
            authority: .wazir
        )
        _ = try await ledger.registerAllocation(
            scope: .run,
            scopeContext: runCtx,
            dimension: .inputOutputTokens,
            allocation: 50_000,
            limitKind: .hard,
            provenance: .wazirAdaptive,
            authority: .wazir
        )
        let res = try await ledger.reserve(
            dimension: .inputOutputTokens,
            scope: .run,
            scopeContext: runCtx,
            amount: 10_000,
            idempotencyKey: "tok-res-1"
        )
        let settled = try await ledger.settleReservation(reservationID: res.reservationID, actualAmount: 4_200, isMeasured: true)
        #expect(settled.settled)
        #expect(settled.releasedAmount == 5_800)

        // Idempotent duplicate settlement does not double-count
        _ = try await ledger.settleReservation(reservationID: res.reservationID, actualAmount: 4_200, isMeasured: true)

        let projEntry = try #require(await ledger.entry(budgetID: "project:proj-acct::input_output_tokens"))
        let runEntry = try #require(await ledger.entry(budgetID: "run:proj-acct:run-acct::input_output_tokens"))
        #expect(Int(projEntry.actualConsumption) == 4_200)
        #expect(Int(runEntry.actualConsumption) == 4_200)
        #expect(Int(runEntry.reservedResources) == 0)
        #expect(Int(runEntry.remainingAllocation) == 45_800)

        // Local GPU run with no paid cloud workers marks financial expenditure as unmeasured when no manual cap is given
        let localEnvelope = WazirAdaptiveBudgetAllocator.allocate(WazirBudgetAllocationInputs(
            projectID: "proj-acct",
            runID: "run-local-free",
            availableWorkers: remoteCandidates()
        ))
        let finEntry = localEnvelope.entries.first { $0.dimension == .financialExpenditure }
        #expect(finEntry?.isMeasured == false)
    }

    // 7. Budget exhaustion followed by checkpoint and resume
    @Test("7. Budget exhaustion saves checkpoint, pauses, preserves deliverable, and resumes to completion")
    func testBudgetExhaustionCheckpointAndResumePreservesDeliverables() async throws {
        let storage = try makeStorage()
        let ledger = AuthoritativeBudgetLedger(storage: storage)
        let repo = try await IntegrityFixtures.lorecraft()
        let store = IntegrityFixtures.store()

        let criticCalls = SyncCounter()
        let synthCalls = SyncCounter()
        let fleet = ScriptedFleet { req, n in
            if req.role == .critic {
                let c = criticCalls.next()
                if c < 2 {
                    return ScriptedFleet.ok(
                        IntegrityFixtures.critic(
                            "CONTINUE",
                            objective: "partially_met",
                            execution: "partial",
                            evidence: "insufficient",
                            outstanding: ["Remaining module coverage"],
                            remediation: ["Inspect remaining module"]
                        ),
                        tokens: 300
                    )
                }
                return ScriptedFleet.ok(IntegrityFixtures.critic("COMPLETE"), tokens: 300)
            }
            if req.role == .synthesizer {
                let s = synthCalls.next()
                let draft = if s == 0 {
                    """
                    ## Findings (Pass 1)
                    - src/auth.ts:3 compares secrets with `==`, which is not constant-time; use a timing-safe comparison.
                    Reviewed: src/auth.ts.
                    """
                } else if s == 1 {
                    """
                    ## Findings (Pass 2)
                    - src/auth.ts:3 compares secrets with `==`, which is not constant-time; use a timing-safe comparison.
                    - src/util.ts:2 `clamp` does not guard against `lo > hi` or `NaN`.
                    Reviewed: src/auth.ts, src/util.ts.
                    """
                } else {
                    """
                    ## Findings (Pass 3)
                    - src/auth.ts:3 compares secrets with `==`, which is not constant-time; use a timing-safe comparison.
                    - src/util.ts:2 `clamp` does not guard against `lo > hi` or `NaN`.
                    - packages/core/src/index.ts:2 builds quest IDs without validating `n`.
                    Reviewed: src/auth.ts, src/util.ts, packages/core/src/index.ts.
                    """
                }
                return ScriptedFleet.ok(draft, tokens: 300)
            }
            return ScriptedFleet.ok(Self.groundedReview + "\n<!-- call \(n) -->", tokens: 100)
        }

        // Run with 2-loop hard limit; critic asks for 3rd pass -> pauses gracefully with deliverable preserved
        let paused = await ObjectiveLoopRunner.run(
            ObjectiveRunConfiguration(
                request: "Perform a code review of the repository",
                requestedPath: repo,
                budget: ExecutionBudget(maxIterations: 2),
                budgetLedger: ledger,
                budgetAllocationMode: .manual
            ),
            executor: fleet.executor,
            store: store
        )
        #expect(paused.outcome == .pausedBudgetExhausted, "reason=\(paused.reason)")
        #expect(paused.stopReason == .pausedBudgetExhausted)
        #expect(paused.budgetTerminalDisposition == .pausedBudgetExhausted)
        #expect(paused.finalDeliverable != nil)
        #expect(paused.deepseekCheckpointID != nil)
        #expect(paused.minimumAdditionalWorkEstimate != nil)
        #expect(paused.ledger.entries.contains { $0.provenance == .verifiedRepositoryFact && !$0.quarantined })

        // Resume with +1 user loop authorization -> completes verified
        let resumed = await ObjectiveLoopRunner.resume(
            pausedRecord: paused,
            budgetLedger: ledger,
            additionalUserLoops: 1,
            executor: fleet.executor,
            store: store
        )
        #expect(resumed.outcome == .completed)
        #expect(resumed.budgetTerminalDisposition == .completedVerified)
    }

    // 8. Successful completion at the exact budget boundary
    @Test("8. Successful completion at exact budget boundary (2/2) marks COMPLETED_VERIFIED")
    func testSuccessfulCompletionAtExactBudgetBoundary() async throws {
        let storage = try makeStorage()
        let ledger = AuthoritativeBudgetLedger(storage: storage)
        let repo = try await IntegrityFixtures.lorecraft()
        let criticCalls = SyncCounter()
        let fleet = ScriptedFleet { req, _ in
            if req.role == .critic {
                let n = criticCalls.next()
                return ScriptedFleet.ok(n == 0 ? IntegrityFixtures.critic("CONTINUE", objective: "partially_met") : IntegrityFixtures.critic("COMPLETE"))
            }
            return ScriptedFleet.ok(Self.groundedReview, tokens: 200)
        }
        let record = await ObjectiveLoopRunner.run(
            ObjectiveRunConfiguration(
                request: "Perform a code review of the repository",
                requestedPath: repo,
                budget: ExecutionBudget(maxIterations: 2),
                budgetLedger: ledger,
                budgetAllocationMode: .manual
            ),
            executor: fleet.executor
        )
        #expect(record.iterations.count == 2)
        #expect(record.outcome == .completed)
        #expect(record.stopReason == .objectiveComplete)
        #expect(record.budgetTerminalDisposition == .completedVerified)
    }

    // 9. Non-converging quality iterations
    @Test("9. Non-converging quality iterations refuse automatic Wazir extension")
    func testNonConvergingQualityIterationsRefuseAutoExtension() async throws {
        let storage = try makeStorage()
        let ledger = AuthoritativeBudgetLedger(storage: storage)
        let envelope = WazirAdaptiveBudgetAllocator.allocate(WazirBudgetAllocationInputs(
            projectID: "proj-nonconv",
            runID: "run-nonconv",
            userRequestedLoops: 3,
            allocationMode: .adaptive,
            availableWorkers: remoteCandidates()
        ))
        try await ledger.registerRunEnvelope(envelope)

        let grace = try await WazirGracefulExhaustionCoordinator.evaluate(
            runID: "run-nonconv",
            projectID: "proj-nonconv",
            exhaustedDimension: .qualityImprovementIterations,
            allMandatoryCriteriaSatisfied: false,
            outstandingCriteriaCount: 2,
            remediationItems: ["Still failing"],
            recentProgressFlags: [false, false],
            averageTokensPerIteration: 2000,
            averageSecondsPerIteration: 20,
            averageCostPerIterationUSD: nil,
            ledger: ledger,
            checkpointID: "cp-nonconv"
        )
        if case .pausedAwaitingUser(let estimate, let cpID, _) = grace {
            #expect(!estimate.isConverging)
            #expect(cpID == "cp-nonconv")
        } else {
            Issue.record("Expected non-converging run to pause instead of auto-extending")
        }
    }

    // 10. Project isolation
    @Test("10. Budget ledger and Learning Center strictly isolate projects")
    func testProjectIsolationInBudgetLedgerAndLearningCenter() async throws {
        let storage = try makeStorage()
        let ledger = AuthoritativeBudgetLedger(storage: storage)
        let optimizer = BudgetLearningOptimizer(storage: storage)

        try await ledger.registerRunEnvelope(WazirAdaptiveBudgetAllocator.allocate(
            WazirBudgetAllocationInputs(projectID: "proj-A", runID: "run-A", userRequestedLoops: 3)
        ))
        try await ledger.registerRunEnvelope(WazirAdaptiveBudgetAllocator.allocate(
            WazirBudgetAllocationInputs(projectID: "proj-B", runID: "run-B", userRequestedLoops: 5)
        ))

        let entriesA = await ledger.entries(projectID: "proj-A")
        let entriesB = await ledger.entries(projectID: "proj-B")
        #expect(entriesA.allSatisfy { $0.projectID == "proj-A" })
        #expect(entriesB.allSatisfy { $0.projectID == "proj-B" })
        #expect(entriesA.first { $0.dimension == .userOrchestrationLoops }?.currentAuthorizedAllocation == 3)
        #expect(entriesB.first { $0.dimension == .userOrchestrationLoops }?.currentAuthorizedAllocation == 5)

        try await optimizer.recordOutcome(BudgetExecutionOutcomeRecord(
            projectID: "proj-A", runID: "run-A", pattern: .fleetCanonical,
            estimatedTokens: 40_000, actualTokens: 38_000, estimatedSeconds: 60, actualSeconds: 50,
            internalIterationsUsed: 2, criteriaVerified: 7, converged: true
        ))
        let profA = await optimizer.learnedProfile(forProject: "proj-A")
        let profB = await optimizer.learnedProfile(forProject: "proj-B")
        #expect(profA?.sampleCount == 1)
        #expect(profB == nil)
    }

    // 11. Application restart and ledger restoration
    @Test("11. Authoritative budget ledger and learning profiles survive SQLite restart")
    func testApplicationRestartAndLedgerRestorationFromSQLite() async throws {
        let (storage1, dir) = try makeFileStorage()
        defer { try? FileManager.default.removeItem(at: dir) }

        let ledger1 = AuthoritativeBudgetLedger(storage: storage1)
        let ctx = BudgetScopeContext(projectID: "proj-restart", runID: "run-restart")
        _ = try await ledger1.registerAllocation(
            scope: .run,
            scopeContext: ctx,
            dimension: .inputOutputTokens,
            allocation: 75_000,
            limitKind: .hard,
            provenance: .userExplicit,
            authority: .userOperator
        )
        try await ledger1.consume(
            dimension: .inputOutputTokens,
            scope: .run,
            scopeContext: ctx,
            amount: 12_500,
            idempotencyKey: "restart-consume-1"
        )
        _ = try await ledger1.saveCheckpointSnapshot(runID: "run-restart", projectID: "proj-restart", checkpointID: "cp-restart")

        // Simulate app restart with fresh FleetStorage and AuthoritativeBudgetLedger instance
        let storage2 = try FleetStorage(location: .directory(dir))
        let ledger2 = AuthoritativeBudgetLedger(storage: storage2)
        let restoredSnap = await ledger2.runSnapshot(runID: "run-restart", projectID: "proj-restart")
        let restoredEntry = try #require(restoredSnap.entry(dimension: .inputOutputTokens))
        #expect(Int(restoredEntry.currentAuthorizedAllocation) == 75_000)
        #expect(Int(restoredEntry.actualConsumption) == 12_500)
        #expect(Int(restoredEntry.remainingAllocation) == 62_500)
    }

    // 12. Consistency between Fleet UI, CLI, Wazir, and DeepSeek
    @Test("12. Fleet UI, CLI, Wazir, and DeepSeek share identical authoritative budget values")
    func testConsistencyBetweenFleetUICLIWazirAndDeepSeek() async throws {
        let storage = try makeStorage()
        let runtime = ControlPlaneRuntime(storage: storage)
        let contractBudget = ExecutionBudget(maxIterations: 4, maxTokens: 90_000, maxSeconds: 900)
        let dsBudget = DeepSeekContractBudget(
            maxCost: contractBudget.maxFinancialExpenditureUSD,
            maxTokens: contractBudget.maxTokens,
            maxContextWindowTokens: contractBudget.maxContextWindowTokens,
            maxDurationSeconds: contractBudget.maxSeconds,
            maxRetries: max(1, contractBudget.maxRecoveryAttempts),
            maxUserLoops: contractBudget.userOrchestrationLoops
        )
        #expect(dsBudget.maxUserLoops == contractBudget.userOrchestrationLoops)
        #expect(dsBudget.maxTokens == contractBudget.maxTokens)

        let env = WazirAdaptiveBudgetAllocator.allocate(WazirBudgetAllocationInputs(
            projectID: "proj-sync",
            runID: "run-sync",
            userRequestedLoops: contractBudget.userOrchestrationLoops,
            allocationMode: .manual,
            manualTokenLimit: contractBudget.maxTokens
        ))
        try await runtime.budgetLedger.registerRunEnvelope(env)
        let snap = await runtime.budgetLedger.runSnapshot(runID: "run-sync", projectID: "proj-sync")
        #expect(snap.userLoopsAuthorized == 4)
        #expect(snap.totalTokensAuthorized == 90_000)
    }

    // 13. Consistent terminal state and acceptance status
    @Test("13. Terminal state and acceptance status never contradict on paused or failed runs")
    func testConsistentTerminalStateAndAcceptanceStatus() {
        let paused = RunStatusSummary.derive(
            stagesTotal: 13, stagesCompleted: 13, stagesFailed: 0, isExecuting: false,
            outcome: .pausedBudgetExhausted, verification: nil, accepted: false
        )
        #expect(paused.validation == .blocked)
        #expect(paused.objective == .notAchieved)
        #expect(paused.acceptance == .blocked)
        #expect(!paused.canAccept)

        let verified = RunStatusSummary.derive(
            stagesTotal: 13, stagesCompleted: 13, stagesFailed: 0, isExecuting: false,
            outcome: .completed,
            verification: DeliverableVerification(
                verdict: .passed, violations: [], citedReferences: [], verifiedReferences: [],
                fabricatedReferences: [], foreignProjectReferences: [], unsupportedTechnologies: [],
                fabricatedExecutionClaims: [], acknowledgedInability: [], recurredRejectedClaims: [],
                filesInspected: 3, verifiedFindings: [], justifiedZeroFindings: true,
                criteriaSatisfied: [.repositoryVerified], criteriaOutstanding: []
            ),
            accepted: false
        )
        #expect(verified.validation == .passed)
        #expect(verified.objective == .achieved)
        #expect(verified.acceptance == .eligible)
        #expect(verified.canAccept)
    }

    // 14. All supported orchestration patterns
    @Test("14. All 11 supported orchestration patterns allocate and validate Wazir budgets")
    func testAllElevenSupportedOrchestrationPatternsBudgetGovernance() async throws {
        let storage = try makeStorage()
        let ledger = AuthoritativeBudgetLedger(storage: storage)
        #expect(OrchestrationPatternKind.allCases.count == 11)

        for pattern in OrchestrationPatternKind.allCases {
            let runID = "run-\(pattern.rawValue)"
            let env = WazirAdaptiveBudgetAllocator.allocate(WazirBudgetAllocationInputs(
                projectID: "proj-patterns",
                runID: runID,
                selectedPattern: pattern,
                userRequestedLoops: 3,
                allocationMode: .adaptive,
                availableWorkers: remoteCandidates()
            ))
            try await ledger.registerRunEnvelope(env)
            let snap = await ledger.runSnapshot(runID: runID, projectID: "proj-patterns")
            #expect(snap.userLoopsAuthorized == 3)
            #expect(snap.entries.count == 12)
            #expect(env.feasibility.isFeasible)
        }
    }
}
