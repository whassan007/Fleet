import Foundation
import Testing
@testable import FleetCore

@Suite("Phase 3 DeepSeek Harness & Wazir Mediation")
struct DeepSeekHarnessRuntimeAdapterTests {
    @Test("§10 lifecycle, Wazir mediation, and usage reconciliation")
    func lifecycleAndWazirMediation() async throws {
        let storage = FleetStorage.inMemoryOrFallback()
        let runtime = ControlPlaneRuntime(storage: storage)

        let session = await runtime.deepseekRuntime.createSession(
            DeepSeekCreateSessionRequest(projectID: "proj-alpha", maxTokens: 10_000, maxCostUSD: 5.0)
        )
        let started = try await runtime.deepseekRuntime.startGoal(
            DeepSeekStartGoalRequest(sessionID: session.sessionID, objective: "Verify Wazir mediation")
        )
        #expect(started.state == .running)

        let modelRes = try await runtime.deepseekRuntime.requestModel(
            DeepSeekModelRequest(
                sessionID: session.sessionID,
                requestedModel: "qwen3-coder:30b",
                preferredWorkerID: "dgx",
                estimatedTokens: 1000,
                estimatedCostUSD: 0.50,
                promptTokens: 200
            )
        )
        #expect(modelRes.selectedWorkerID == "dgx")
        #expect(modelRes.fencingToken >= 1)

        let toolRes = try await runtime.deepseekRuntime.requestExecution(
            DeepSeekExecutionRequest(
                sessionID: session.sessionID,
                toolName: "swift_test",
                argumentsSummary: "--filter Smoke",
                preferredWorkerID: "dgx"
            )
        )
        #expect(toolRes.success)
        #expect(toolRes.workerID == "dgx")

        let cp = try await runtime.deepseekRuntime.checkpointSession(sessionID: session.sessionID, label: "post-tool")
        #expect(cp.sequenceNumber == 1)

        let status = try await runtime.deepseekRuntime.queryStatus(sessionID: session.sessionID)
        #expect(status.checkpointCount == 1)
        #expect(status.remainingTokens < 10_000)

        let closed = try await runtime.deepseekRuntime.closeSession(sessionID: session.sessionID)
        #expect(closed.state == .closed)
    }

    @Test("C19 remote-only policy blocks loopback inference and local tool execution")
    func remoteOnlyBlocksLocal() async throws {
        let storage = FleetStorage.inMemoryOrFallback()
        let runtime = ControlPlaneRuntime(storage: storage)
        let session = await runtime.deepseekRuntime.createSession(
            DeepSeekCreateSessionRequest(projectID: "proj-remote-only")
        )
        _ = try await runtime.deepseekRuntime.startGoal(
            DeepSeekStartGoalRequest(sessionID: session.sessionID, objective: "Test remote-only")
        )

        await #expect(throws: RemoteExecutionPolicyViolation.self) {
            try await runtime.deepseekRuntime.requestModel(
                DeepSeekModelRequest(
                    sessionID: session.sessionID,
                    requestedModel: "local-model",
                    preferredWorkerID: "macbook",
                    preferredEndpointURL: "http://127.0.0.1:1234/v1"
                )
            )
        }

        await #expect(throws: RemoteExecutionPolicyViolation.self) {
            try await runtime.deepseekRuntime.requestExecution(
                DeepSeekExecutionRequest(
                    sessionID: session.sessionID,
                    toolName: "shell",
                    preferredWorkerID: "macbook"
                )
            )
        }
    }

    @Test("Subagent inheritance never widens permissions or exceeds parent budget/deadline")
    func subagentInheritanceAndConstraints() async throws {
        let storage = FleetStorage.inMemoryOrFallback()
        let runtime = ControlPlaneRuntime(storage: storage)
        let parentDeadline = Date().addingTimeInterval(120)
        let parent = await runtime.deepseekRuntime.createSession(
            DeepSeekCreateSessionRequest(
                projectID: "proj-sec",
                runID: "run-42",
                securityClassification: .private,
                maxTokens: 5_000,
                maxCostUSD: 2.0,
                deadline: parentDeadline
            )
        )
        _ = try await runtime.deepseekRuntime.startGoal(
            DeepSeekStartGoalRequest(sessionID: parent.sessionID, objective: "Parent goal")
        )

        let child = try await runtime.deepseekRuntime.requestSubagent(
            DeepSeekSubagentRequest(
                parentSessionID: parent.sessionID,
                parentTaskID: "task-1",
                objective: "Child subtask",
                requestedClassification: .publicOpen,
                requestedTokenSlice: 50_000,
                requestedCostSliceUSD: 99.0,
                requestedDeadline: parentDeadline.addingTimeInterval(3600)
            )
        )

        #expect(child.projectID == "proj-sec")
        #expect(child.runID == "run-42")
        #expect(child.parentTaskID == "task-1")
        #expect(child.securityClassification == .private)
        #expect(child.maxTokens <= 5_000)
        #expect(child.maxCostUSD <= 2.0)
        #expect(child.deadline == parentDeadline)
    }

    @Test("C24 context compaction, C25 bounded retries, C26 durable restore, C28 cancellation cascade")
    func compactionRetriesPersistenceAndCancellation() async throws {
        let storage = FleetStorage.inMemoryOrFallback()
        let policy = RemoteOnlyExecutionPolicy(storage: storage, remoteOnlyEnabled: true)
        let wazir = WazirAuthorityBridge(storage: storage, remoteOnlyPolicy: policy)
        let adapter = DeepSeekHarnessRuntimeAdapter(storage: storage, wazirAuthority: wazir, remoteOnlyPolicy: policy)

        let session = await adapter.createSession(
            DeepSeekCreateSessionRequest(
                projectID: "proj-resilience",
                maxTokens: 100_000,
                contextWindowLimit: 4096
            )
        )
        _ = try await adapter.startGoal(DeepSeekStartGoalRequest(sessionID: session.sessionID, objective: "Resilience test"))

        // C25: Transient error succeeds on 2nd attempt
        actor AttemptCounter {
            var count = 0
            func next() -> Int { count += 1; return count }
        }
        let counter = AttemptCounter()
        let retried = try await adapter.requestModel(
            DeepSeekModelRequest(
                sessionID: session.sessionID,
                requestedModel: "qwen3-coder:30b",
                estimatedTokens: 3800,
                promptTokens: 3600,
                maxRetries: 3
            )
        ) { _, _, _, _ in
            let n = await counter.next()
            if n == 1 {
                throw DeepSeekHarnessError.transientProviderError("429 rate limit")
            }
            return ("recovered", 300, 0.01)
        }
        #expect(retried.attempts == 2)

        // C24: Trigger context compaction on next high-prompt request
        _ = try await adapter.requestModel(
            DeepSeekModelRequest(
                sessionID: session.sessionID,
                requestedModel: "qwen3-coder:30b",
                estimatedTokens: 1000,
                promptTokens: 3500
            )
        )
        let statusAfterCompact = try await adapter.queryStatus(sessionID: session.sessionID)
        #expect(statusAfterCompact.compactionCount >= 1)

        // C26: Durable reconstruction in a fresh adapter instance sharing FleetStorage
        let adapter2 = DeepSeekHarnessRuntimeAdapter(storage: storage, wazirAuthority: wazir, remoteOnlyPolicy: policy)
        let restored = try await adapter2.restoreSession(sessionID: session.sessionID)
        #expect(restored.projectID == "proj-resilience")
        #expect(restored.compactionCount >= 1)

        // C28: Cancellation cascade to child subagent
        let child = try await adapter2.requestSubagent(
            DeepSeekSubagentRequest(parentSessionID: session.sessionID, parentTaskID: "t-parent", objective: "Child work")
        )
        _ = try await adapter2.cancelTask(sessionID: session.sessionID, taskID: nil, reason: "User stop")
        let childStatus = try await adapter2.queryStatus(sessionID: child.sessionID)
        #expect(childStatus.state == .cancelled)
    }

    @Test("ControlPlaneRuntime slash commands wire /goal, /pause, /resume, /stop, /replay, /resources, /machines")
    func controlPlaneSlashCommands() async {
        let runtime = ControlPlaneRuntime(storage: FleetStorage.inMemoryOrFallback())
        let goalResp = await runtime.handleSlashCommand("/goal Build Phase 3")
        #expect(goalResp.status == "ok")
        let sid = goalResp.data["sessionID"] ?? ""
        #expect(!sid.isEmpty)

        let pauseResp = await runtime.handleSlashCommand("/pause \(sid)")
        #expect(pauseResp.status == "ok")
        #expect(pauseResp.data["state"] == "paused")

        let resumeResp = await runtime.handleSlashCommand("/resume \(sid)")
        #expect(resumeResp.status == "ok")
        #expect(resumeResp.data["state"] == "running")

        let replayResp = await runtime.handleSlashCommand("/replay \(sid)")
        #expect(replayResp.status == "ok")

        let resourcesResp = await runtime.handleSlashCommand("/resources")
        #expect(resourcesResp.status == "ok")
        #expect(resourcesResp.data["remoteOnlyEnabled"] == "true")

        let machinesResp = await runtime.handleSlashCommand("/machines")
        #expect(machinesResp.status == "ok")
        #expect(machinesResp.data["remoteOnlyEnabled"] == "true")

        let stopResp = await runtime.handleSlashCommand("/stop \(sid)")
        #expect(stopResp.status == "ok")
        #expect(stopResp.data["state"] == "cancelled")
    }
}
