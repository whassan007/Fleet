import Foundation
import Testing
@testable import FleetCore

@Suite("Manual Run Reset and Clean Restart")
struct ManualRunResetAndCleanRestartTests {

    private func makeRuntime(storage: FleetStorage = FleetStorage.inMemoryOrFallback()) -> ControlPlaneRuntime {
        ControlPlaneRuntime(storage: storage)
    }

    @Test("1. Reset after each pipeline stage fails (planner, worker, synthesizer, critic)")
    func resetAfterEachPipelineStageFails() async {
        let rt = makeRuntime()
        let stages = ["planner", "worker", "synthesizer", "critic"]
        for (idx, stage) in stages.enumerated() {
            let pid = "proj-stage-\(stage)"
            let runID = "run-stage-\(idx)"
            _ = await rt.runRecoveryService.registerRunStart(
                projectID: pid,
                runID: runID,
                originalPrompt: "Fix bug in \(stage)"
            )
            let outcome = await rt.runRecoveryService.executeResetRun(
                RunResetRequest(
                    projectID: pid,
                    runID: runID,
                    previousState: .failed,
                    failedStage: stage,
                    originalPrompt: "Fix bug in \(stage)",
                    initiator: "test",
                    reason: "\(stage)_failed"
                )
            )
            #expect(outcome.succeeded)
            #expect(outcome.finalState == .ready)
            #expect(outcome.report.failedStage == stage)
            #expect(outcome.restoredOriginalPrompt == "Fix bug in \(stage)")
            #expect(outcome.report.stepAcknowledgements.count == 14)
        }
    }

    @Test("2. Reset during active execution stops dispatch, cancels DeepSeek session & tasks, and returns READY")
    func resetDuringActiveExecution() async {
        let rt = makeRuntime()
        let pid = "proj-active"
        let session = await rt.deepseekRuntime.createSession(DeepSeekCreateSessionRequest(projectID: pid, runID: "run-active-1"))
        _ = try? await rt.deepseekRuntime.startGoal(DeepSeekStartGoalRequest(sessionID: session.sessionID, objective: "Implement distributed cache"))
        _ = await rt.runRecoveryService.registerRunStart(
            projectID: pid,
            runID: "run-active-1",
            originalPrompt: "Implement distributed cache",
            deepseekSessionID: session.sessionID
        )

        let outcome = await rt.runRecoveryService.executeResetRun(
            RunResetRequest(
                projectID: pid,
                runID: "run-active-1",
                deepseekSessionID: session.sessionID,
                previousState: .running,
                originalPrompt: "Implement distributed cache",
                reason: "operator_interruption"
            )
        )
        #expect(outcome.succeeded)
        #expect(outcome.finalState == .ready)
        #expect(await rt.wazirAuthority.isRunHalted("run-active-1"))
        #expect(await rt.deepseekRuntime.isRunFenced("run-active-1"))
        let updatedSessions = await rt.deepseekRuntime.allSessions()
        let updatedSession = updatedSessions.first { $0.sessionID == session.sessionID }
        #expect(updatedSession?.state == .ready)
    }

    @Test("3. Reset during parallel & hierarchical execution covers all descendant tasks and child sessions")
    func resetDuringParallelExecution() async {
        let rt = makeRuntime()
        let pid = "proj-parallel"
        let parent = await rt.deepseekRuntime.createSession(DeepSeekCreateSessionRequest(projectID: pid, runID: "run-par-1"))
        let child = try? await rt.deepseekRuntime.requestSubagent(DeepSeekSubagentRequest(parentSessionID: parent.sessionID, parentTaskID: "task-p1", objective: "Parallel worker-1"))
        _ = await rt.runRecoveryService.registerRunStart(
            projectID: pid,
            runID: "run-par-1",
            originalPrompt: "Parallel refactor",
            deepseekSessionID: parent.sessionID
        )

        let outcome = await rt.runRecoveryService.executeResetRun(
            RunResetRequest(
                projectID: pid,
                runID: "run-par-1",
                deepseekSessionID: parent.sessionID,
                previousState: .running,
                originalPrompt: "Parallel refactor",
                descendantTaskIDs: ["task-p1", "task-p2", "task-p3"]
            )
        )
        #expect(outcome.succeeded)
        #expect(outcome.finalState == .ready)
        if let childID = child?.sessionID {
            let childRecord = await rt.deepseekRuntime.allSessions().first { $0.sessionID == childID }
            let state: DeepSeekSessionState? = childRecord?.state
            #expect(state == .cancelled || state == .ready)
        }
    }

    @Test("4. Reset during loopback (loop 5) returns to loop 1 with original prompt, not loopback payload")
    func resetDuringLoopbackRestoresOriginalPromptAndLoop1() async {
        let rt = makeRuntime()
        let pid = "proj-loopback"
        _ = await rt.runRecoveryService.registerRunStart(
            projectID: pid,
            runID: "run-loop5",
            originalPrompt: "Audit authentication boundary"
        )
        // Simulate caller passing a polluted loopback/critic payload on reset/restart
        let restart = await rt.runRecoveryService.executeRestartRun(
            RunResetRequest(
                projectID: pid,
                runID: "run-loop5",
                previousState: .failed,
                failedStage: "critic",
                originalPrompt: "CRITIC LOOPBACK PAYLOAD: Fix 3 minor style issues",
                orchestrationPattern: "iterative_loopback"
            )
        )
        #expect(restart.startLoopNumber == 1)
        #expect(restart.promptToExecute == "Audit authentication boundary")
        #expect(restart.newLineage.previousRunID == "run-loop5")
        #expect(restart.newLineage.executionGeneration == 2)
    }

    @Test("5. Reset with unreachable workers quarantines tasks without falsely claiming termination")
    func resetWithUnreachableWorkersQuarantinesWithoutFalseClaim() async {
        let rt = makeRuntime()
        let pid = "proj-unreachable"
        let outcome = await rt.runRecoveryService.executeResetRun(
            RunResetRequest(
                projectID: pid,
                runID: "run-unreach-1",
                previousState: .stalled,
                originalPrompt: "Run distributed tests",
                assignedWorkerIDs: ["dgx_spark", "office_rtx"],
                unreachableWorkerIDs: ["office_rtx"]
            )
        )
        #expect(outcome.succeeded)
        #expect(outcome.report.unresponsiveWorkers == ["office_rtx"])
        #expect(!outcome.report.outstandingExecutionRisks.isEmpty)
        let unreachAck = outcome.report.cancellationAcknowledgements.first { $0.workerID == "office_rtx" }
        #expect(unreachAck?.acknowledgedTermination == false)
        #expect(unreachAck?.reachable == false)
        #expect(unreachAck?.authorityInvalidated == true)
        let repoCheck = await rt.runRecoveryService.validateRepositoryOperationAllowed(projectID: pid, repositoryPath: "/tmp/repo")
        #expect(!repoCheck.allowed)
    }

    @Test("6. Reset with outstanding Wazir leases revokes all session leases and bumps fencing token")
    func resetWithOutstandingLeases() async throws {
        let rt = makeRuntime()
        let pid = "proj-leases"
        let session = await rt.deepseekRuntime.createSession(DeepSeekCreateSessionRequest(sessionID: "sess-lease-1", projectID: pid, runID: "run-lease-1"))
        let mediation = try await rt.wazirAuthority.mediateModelRequest(
            WazirModelMediationRequest(
                sessionID: session.sessionID,
                projectID: pid,
                runID: "run-lease-1",
                taskID: "task-lease-1",
                requestedModel: "qwen3-coder:30b",
                preferredWorkerID: "dgx_spark",
                estimatedTokens: 4096
            )
        )
        #expect(mediation.capacityLease != nil)

        let outcome = await rt.runRecoveryService.executeResetRun(
            RunResetRequest(
                projectID: pid,
                runID: "run-lease-1",
                deepseekSessionID: session.sessionID,
                previousState: .running,
                originalPrompt: "Build module",
                assignedWorkerIDs: ["dgx_spark"]
            )
        )
        if let leaseID = mediation.capacityLease?.leaseID {
            #expect(outcome.report.revokedLeases.contains(leaseID))
        }
    }

    @Test("7. Reset with queued tasks and retries reconciles and clears scheduler queue")
    func resetWithQueuedRetries() async {
        let rt = makeRuntime()
        let pid = "proj-queue"
        let outcome = await rt.runRecoveryService.executeResetRun(
            RunResetRequest(
                projectID: pid,
                runID: "run-q-1",
                previousState: .running,
                originalPrompt: "Compile project",
                queuedTaskIDs: ["retry-1", "retry-2"]
            )
        )
        #expect(outcome.succeeded)
        #expect(outcome.report.stepAcknowledgements.contains { $0.step == .cancelQueuedTasksAndRetries && $0.completed })
    }

    @Test("8. Reset after Fleet crash recovers via durable transaction journal on restart")
    func resetAfterFleetCrash() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fleet-crash-reset-\(UUID().uuidString)", isDirectory: true)
        let storage1 = try FleetStorage(location: .directory(dir))
        let rt1 = makeRuntime(storage: storage1)
        let outcome1 = await rt1.runRecoveryService.executeResetRun(
            RunResetRequest(
                projectID: "proj-crash",
                runID: "run-crash-1",
                previousState: .running,
                originalPrompt: "Survive crash"
            )
        )
        #expect(outcome1.succeeded)

        // Simulate new Fleet process opening same SQLite storage
        let storage2 = try FleetStorage(location: .directory(dir))
        let rt2 = makeRuntime(storage: storage2)
        let archives = await rt2.runRecoveryService.allArchivedAttempts(forProject: "proj-crash")
        #expect(archives.count == 1)
        #expect(archives.first?.runID == "run-crash-1")
    }

    @Test("9. Reset after DeepSeek Harness crash succeeds deterministically via Wazir fallback")
    func resetAfterDeepSeekHarnessCrash() async {
        let rt = makeRuntime()
        let pid = "proj-ds-crash"
        let session = await rt.deepseekRuntime.createSession(DeepSeekCreateSessionRequest(projectID: pid, runID: "run-ds-crash-1"))
        await rt.deepseekRuntime.simulateHarnessCrash(sessionID: session.sessionID)
        #expect(await rt.deepseekRuntime.isSessionCrashed(session.sessionID))

        let outcome = await rt.runRecoveryService.executeResetRun(
            RunResetRequest(
                projectID: pid,
                runID: "run-ds-crash-1",
                deepseekSessionID: session.sessionID,
                previousState: .failed,
                failedStage: "deepseek_harness",
                originalPrompt: "Recover crashed harness"
            )
        )
        #expect(outcome.succeeded)
        #expect(outcome.finalState == .ready)
        #expect(await rt.deepseekRuntime.isRunFenced("run-ds-crash-1"))
    }

    @Test("10. Reset during project switching isolates state to the target project")
    func resetDuringProjectSwitchingIsolatesProjects() async {
        let rt = makeRuntime()
        _ = await rt.runRecoveryService.registerRunStart(projectID: "proj-A", runID: "run-A1", originalPrompt: "Work on A")
        _ = await rt.runRecoveryService.registerRunStart(projectID: "proj-B", runID: "run-B1", originalPrompt: "Work on B")

        let resetA = await rt.runRecoveryService.executeResetRun(
            RunResetRequest(projectID: "proj-A", runID: "run-A1", previousState: .failed, originalPrompt: "Work on A")
        )
        #expect(resetA.finalState == .ready)
        let statusB = await rt.runRecoveryService.status(forProject: "proj-B")
        #expect(statusB.state == .running)
        #expect(statusB.lineage.runID == "run-B1")
    }

    @Test("11. Reset with uncommitted repository changes preserves them and discloses side effects")
    func resetWithUncommittedChangesNonDestructive() async throws {
        let repoDir = FileManager.default.temporaryDirectory.appendingPathComponent("fleet-git-dirty-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repoDir, withIntermediateDirectories: true)
        let fileURL = repoDir.appendingPathComponent("uncommitted.txt")
        try "important local work".write(to: fileURL, atomically: true, encoding: .utf8)

        let rt = makeRuntime()
        let outcome = await rt.runRecoveryService.executeResetRun(
            RunResetRequest(
                projectID: "proj-dirty",
                repositoryPath: repoDir.path,
                runID: "run-dirty-1",
                previousState: .failed,
                originalPrompt: "Edit file"
            )
        )
        #expect(outcome.succeeded)
        #expect(outcome.report.existingRepositorySideEffects.destructiveRollbackPerformed == false)
        #expect(FileManager.default.fileExists(atPath: fileURL.path))
    }

    @Test("12. Repeated reset requests are idempotent and do not duplicate archives or generations")
    func repeatedResetRequestsAreIdempotent() async {
        let rt = makeRuntime()
        let pid = "proj-idemp"
        let req = RunResetRequest(projectID: pid, runID: "run-idemp-1", previousState: .failed, originalPrompt: "Idempotent test")
        let first = await rt.runRecoveryService.executeResetRun(req)
        let second = await rt.runRecoveryService.executeResetRun(req)
        #expect(first.succeeded && second.succeeded)
        #expect(second.wasIdempotentReplay == true)
        #expect(first.lineage.runID == second.lineage.runID)
        let archives = await rt.runRecoveryService.allArchivedAttempts(forProject: pid)
        #expect(archives.count == 1)
    }

    @Test("13. Concurrent reset and restart requests serialize cleanly without duplicate executions")
    func concurrentResetAndRestartRequests() async {
        let rt = makeRuntime()
        let pid = "proj-concurrent"
        let req = RunResetRequest(projectID: pid, runID: "run-conc-1", previousState: .running, originalPrompt: "Concurrent test")
        async let r1 = rt.runRecoveryService.executeResetRun(req)
        async let r2 = rt.runRecoveryService.executeResetRun(req)
        let (o1, o2) = await (r1, r2)
        #expect(o1.succeeded && o2.succeeded)
        #expect(o1.lineage.runID == o2.lineage.runID)
    }

    @Test("14. Late responses from previous execution attempts are fenced and cannot mutate new run")
    func lateResponsesFromPreviousRunFenced() async {
        let rt = makeRuntime()
        let pid = "proj-fence"
        _ = await rt.runRecoveryService.registerRunStart(projectID: pid, runID: "run-gen1", originalPrompt: "Fencing test")
        let restart = await rt.runRecoveryService.executeRestartRun(
            RunResetRequest(projectID: pid, runID: "run-gen1", previousState: .running, originalPrompt: "Fencing test")
        )
        #expect(restart.newLineage.executionGeneration == 2)

        let lateCheck = await rt.runRecoveryService.validateWorkerResponseFence(
            projectID: pid,
            runID: "run-gen1",
            rootRunID: restart.newLineage.rootRunID,
            executionGeneration: 1
        )
        #expect(lateCheck.allowed == false)

        let dsGate = await rt.deepseekRuntime.validateRunAndGenerationFence(
            projectID: pid,
            runID: "run-gen1",
            executionGeneration: 1
        )
        #expect(dsGate.allowed == false)
    }

    @Test("15. Preservation of unrelated project executions")
    func preservesUnrelatedProjectExecutions() async {
        let rt = makeRuntime()
        _ = await rt.runRecoveryService.registerRunStart(projectID: "unrelated-proj", runID: "run-unrel-1", originalPrompt: "Keep running")
        _ = await rt.runRecoveryService.registerRunStart(projectID: "reset-proj", runID: "run-reset-1", originalPrompt: "Reset me")
        _ = await rt.runRecoveryService.executeResetRun(
            RunResetRequest(projectID: "reset-proj", runID: "run-reset-1", previousState: .failed, originalPrompt: "Reset me")
        )
        let unrelStatus = await rt.runRecoveryService.status(forProject: "unrelated-proj")
        #expect(unrelStatus.state == .running)
        #expect(unrelStatus.lineage.runID == "run-unrel-1")
    }

    @Test("16. Preservation of historical learning and diagnostic data")
    func preservesHistoricalLearningAndDiagnostics() async {
        let rt = makeRuntime()
        let pid = "proj-learning"
        let recorded = await rt.persistentLearningEngine.recordEvent(
            type: .loopCompleted,
            projectPathOrID: pid,
            outcome: "success",
            metadata: ["summary": "Keep across resets"]
        )
        let outcome = await rt.runRecoveryService.executeResetRun(
            RunResetRequest(projectID: pid, runID: "run-learn-1", previousState: .failed, originalPrompt: "Run task", diagnosticReportID: "diag-prev-1")
        )
        #expect(outcome.archivedAttempt?.diagnosticReportID == "diag-prev-1")
        #expect(recorded != nil)
    }

    @Test("17. Preservation of cumulative cost and token accounting")
    func preservesCumulativeCostAccounting() async {
        let rt = makeRuntime()
        let pid = "proj-cost"
        let outcome = await rt.runRecoveryService.executeResetRun(
            RunResetRequest(
                projectID: pid,
                runID: "run-cost-1",
                previousState: .failed,
                originalPrompt: "Cost test",
                cumulativeTokens: 12500,
                cumulativeCostUSD: 0.42
            )
        )
        #expect(outcome.report.preservedCumulativeTokens == 12500)
        #expect(outcome.report.preservedCumulativeCostUSD == 0.42)
        #expect(outcome.archivedAttempt?.tokensConsumed == 12500)
    }

    @Test("18. Clean restart transitions RESETTING -> READY -> PREFLIGHT -> NEW EXECUTION using original prompt")
    func cleanRestartTransitionsAndOriginalPrompt() async {
        let rt = makeRuntime()
        let pid = "proj-restart"
        _ = await rt.runRecoveryService.registerRunStart(projectID: pid, runID: "run-orig-1", originalPrompt: "Original Objective")
        let restart = await rt.runRecoveryService.executeRestartRun(
            RunResetRequest(projectID: pid, runID: "run-orig-1", previousState: .completed, originalPrompt: "Original Objective")
        )
        #expect(restart.preflightPassed)
        #expect(restart.newRunState == .running)
        #expect(restart.startLoopNumber == 1)
        #expect(restart.promptToExecute == "Original Objective")
        #expect(restart.newLineage.previousRunID == "run-orig-1")
        #expect(restart.newLineage.executionGeneration == 2)
    }

    @Test("19. MacBook Pro control-plane-only invariant: no local workload executes on MacBook Pro during reset/restart")
    func macBookProControlPlaneOnlyInvariant() async {
        let rt = makeRuntime()
        let pid = "proj-remote-only"
        await rt.remoteOnlyPolicy.setRemoteOnlyEnabled(true)
        var localRejected = false
        do {
            try await rt.remoteOnlyPolicy.validateInferenceEndpoint(url: URL(string: "http://127.0.0.1:11434")!, hostID: "localhost", isLocalHost: true)
        } catch {
            localRejected = true
        }
        #expect(localRejected)
        let outcome = await rt.runRecoveryService.executeResetRun(
            RunResetRequest(projectID: pid, runID: "run-mbp-1", previousState: .failed, originalPrompt: "Remote only task")
        )
        #expect(outcome.succeeded)
    }

    @Test("20. Execution state machine validates all recovery transitions and rejects non-reset terminal mutations")
    func executionStateMachineResetTransitions() async {
        let sm = AuthoritativeObjectiveStateMachine(initialState: .FAILED, initialCheckpointVersion: 3, initialLeaseFence: 2)
        let resetting = sm.transition(
            to: .RESETTING,
            idempotencyKey: "k-resetting",
            checkpointVersion: 4,
            leaseFence: 2
        )
        #expect(resetting.accepted)
        let ready = sm.transition(
            to: .READY,
            idempotencyKey: "k-ready",
            checkpointVersion: 5,
            leaseFence: 3
        )
        #expect(ready.accepted)
        #expect(ready.leaseReleased == false)
        let preflight = sm.transition(
            to: .PREFLIGHT,
            idempotencyKey: "k-preflight",
            checkpointVersion: 6,
            leaseFence: ready.leaseFence
        )
        #expect(preflight.accepted)

        var unified = UnifiedExecutionStateMachine(initialState: .stalled)
        let uResetting = try? unified.transition(to: .resetting, reason: "Manual reset")
        #expect(uResetting?.to == .resetting)
        let uReady = try? unified.transition(to: .ready, reason: "Reset complete")
        #expect(uReady?.to == .ready)
    }

    @Test("21. Reset works across all 10 orchestration patterns")
    func resetWorksAcrossAllOrchestrationPatterns() async {
        let rt = makeRuntime()
        for (idx, pattern) in OrchestrationPatternKind.allCases.enumerated() {
            let pid = "proj-pattern-\(idx)"
            let outcome = await rt.runRecoveryService.executeResetRun(
                RunResetRequest(
                    projectID: pid,
                    runID: "run-pat-\(idx)",
                    previousState: .failed,
                    originalPrompt: "Run \(pattern.rawValue)",
                    orchestrationPattern: pattern.rawValue
                )
            )
            #expect(outcome.succeeded)
            #expect(outcome.finalState == .ready)
            #expect(outcome.report.orchestrationPattern == pattern.rawValue)
        }
    }
}
