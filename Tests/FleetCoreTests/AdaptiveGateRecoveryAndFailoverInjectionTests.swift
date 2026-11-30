import Foundation
import Testing
@testable import FleetCore

@Suite("Adaptive Gate Recovery, Intelligent Failover & Repository Context Integrity (24+ Scenarios)")
struct AdaptiveGateRecoveryAndFailoverInjectionTests {
    // MARK: - Helpers

    private func makeTempGitRepo(name: String, files: [String: String]) throws -> (url: URL, commit: String) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fleet-gate-recovery-\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        func git(_ args: [String]) throws -> String {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            p.arguments = ["-C", dir.path] + args
            let out = Pipe()
            let err = Pipe()
            p.standardOutput = out
            p.standardError = err
            try p.run()
            p.waitUntilExit()
            return String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        }

        _ = try git(["init", "-b", "main"])
        _ = try git(["config", "user.name", "Fleet Test"])
        _ = try git(["config", "user.email", "test@fleet.local"])
        for (rel, content) in files {
            let fileURL = dir.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
        }
        _ = try git(["add", "."])
        _ = try git(["commit", "-m", "init"])
        let sha = try git(["rev-parse", "--short=8", "HEAD"]).trimmingCharacters(in: .whitespacesAndNewlines)
        return (dir, sha)
    }

    private func makeWorker(
        id: String,
        host: String,
        endpoint: String,
        model: String,
        provider: String,
        isCloud: Bool = false,
        isControlPlaneMacBook: Bool = false,
        isAvailable: Bool = true,
        quality: Double = 0.88,
        availMemMB: Int = 65536,
        reqMemMB: Int = 8192,
        queueWait: Double = 0.5,
        inferenceDuration: Double = 3.0,
        costUSD: Double = 0.01,
        quotaTokens: Int = 500_000,
        branch: String = "main",
        commit: String = "d822f991",
        repoID: String = "lorecraft"
    ) -> QualifiedWorkerCandidate {
        QualifiedWorkerCandidate(
            workerID: id,
            physicalHostID: host,
            inferenceEndpointID: endpoint,
            modelID: model,
            providerID: provider,
            isCloud: isCloud,
            isControlPlaneMacBook: isControlPlaneMacBook,
            isAvailable: isAvailable,
            demonstratedQualityScore: quality,
            availableMemoryMB: availMemMB,
            requiredMemoryMB: reqMemMB,
            accessibleRepositoryIDs: [repoID],
            hasRepositoryCheckout: true,
            checkoutBranch: branch,
            checkoutCommitSHA: commit,
            remainingProviderQuotaTokens: quotaTokens,
            predictedQueueWaitingSeconds: queueWait,
            expectedInferenceDurationSeconds: inferenceDuration,
            marginalExecutionCostUSD: costUSD
        )
    }

    private func makeEvidence(
        stage: RequestResponseChainStage,
        module: String,
        inBytes: Int,
        outBytes: Int,
        chunks: Int = 1,
        finishReason: String? = "stop",
        httpStatus: Int? = 200,
        toolCalls: Int = 0,
        parserStatus: String = "ok",
        validationStatus: String = "ok",
        persistenceStatus: String = "ok"
    ) -> RequestResponseBoundaryEvidence {
        RequestResponseBoundaryEvidence(
            executionID: "exec-1",
            projectID: "lorecraft",
            repositoryID: "lorecraft",
            taskID: "t-1",
            gateID: "critic",
            attemptID: "att-1",
            workerID: "codex@dgx",
            providerID: "codex",
            modelID: "gpt-6-astra",
            stage: stage,
            moduleName: module,
            inputByteCount: inBytes,
            outputByteCount: outBytes,
            streamChunkCount: chunks,
            modelFinishReason: finishReason,
            httpOrTransportStatus: httpStatus,
            toolCallCount: toolCalls,
            parserStatus: parserStatus,
            validationStatus: validationStatus,
            persistenceStatus: persistenceStatus
        )
    }

    // MARK: - Scenario 1: Critic empty response -> alternative worker completes gate

    @Test("Scenario 1: Critic returns empty response and alternative worker completes the gate")
    func scenario1CriticEmptyResponseFailover() async throws {
        let (repoURL, commit) = try makeTempGitRepo(name: "s1", files: [
            "Sources/App.swift": "struct App { let x = 1 }\n",
        ])
        defer { try? FileManager.default.removeItem(at: repoURL) }

        let w1 = WorkerCapabilityDescriptor.classify(
            hostID: "dgx", providerKind: "codex", modelID: "gpt-6-astra",
            hasLocalCLIExecutable: true, synchronizedRepoPath: repoURL.path,
            synchronizedCommitSHA: commit, deepSeekAdapterEnabled: true
        )
        let w2 = WorkerCapabilityDescriptor.classify(
            hostID: "studio", providerKind: "claude", modelID: "claude-opus-5-5-high",
            hasLocalCLIExecutable: true, synchronizedRepoPath: repoURL.path,
            synchronizedCommitSHA: commit, deepSeekAdapterEnabled: true
        )

        actor CriticCounter {
            var count = 0
            func next() -> Int { count += 1; return count }
        }
        let counter = CriticCounter()

        let config = ObjectiveRunConfiguration(
            request: "Code review of Sources/App.swift",
            requestedPath: repoURL.path,
            registeredProjects: [repoURL.path],
            expectedRepositoryPath: repoURL.path,
            expectedBranch: "main",
            expectedCommit: commit,
            assignedWorkers: [w1, w2]
        )

        let record = await ObjectiveLoopRunner.run(config) { req in
            switch req.role {
            case .planner:
                return .success(.init(text: "Plan", tokens: 30, worker: "codex@dgx", model: "gpt-6-astra"))
            case .worker:
                return .success(.init(text: "- Sources/App.swift:1: unused stored property should be removed or initialized explicitly.", tokens: 50, worker: "codex@dgx", model: "gpt-6-astra"))
            case .synthesizer:
                return .success(.init(text: "## Findings\n- Sources/App.swift:1: unused stored property should be removed or initialized explicitly.\nReviewed: Sources/App.swift.", tokens: 60, worker: "codex@dgx", model: "gpt-6-astra"))
            case .critic:
                let n = await counter.next()
                if n == 1 {
                    return .success(.init(text: "", tokens: 0, worker: "codex@dgx", model: "gpt-6-astra"))
                }
                return .success(.init(
                    text: #"{"objective_status":"met","execution_status":"executed","evidence_status":"sufficient","project_context_valid":true,"acceptance_criteria_satisfied":["repo_inspected","findings_grounded"],"acceptance_criteria_outstanding":[],"verified_findings":["Sources/App.swift:1 unused"],"unsupported_claims":[],"blocking_conditions":[],"remediation":[],"next_action":"COMPLETE","evidence_references":["Sources/App.swift:1"]}"#,
                    tokens: 80, worker: "claude-opus-5-5-high@studio", model: "claude-opus-5-5-high"
                ))
            }
        }

        #expect(record.outcome == .completed)
        #expect(record.automaticRecoveryReports.count == 1)
        #expect(record.automaticRecoveryReports.first?.originalWorkerID == "codex@dgx")
        #expect(record.automaticRecoveryReports.first?.replacementWorkerID == "claude-opus-5-5-high@studio")
        #expect(record.gateRecoveryCards.last?.currentStatus == .recovered)
    }

    // MARK: - Scenario 2: Critic legitimately rejects work -> no critic substitution

    @Test("Scenario 2: Critic legitimately rejects work and Fleet does not bypass the rejection")
    func scenario2ValidRejectionNotBypassed() async throws {
        let decision = AdaptiveGateDecisionEngine.evaluate(gate: .critic, outcome: .validRejection)
        #expect(!decision.isGateApproved)
        #expect(!decision.allowWorkerSubstitution)
        #expect(!decision.isRecoverableByWorkerFailover)
        #expect(decision.requiredBehavior == .returnWorkForRemediation)

        let (repoURL, commit) = try makeTempGitRepo(name: "s2", files: [
            "Sources/App.swift": "struct App {}\n",
        ])
        defer { try? FileManager.default.removeItem(at: repoURL) }

        let w1 = WorkerCapabilityDescriptor.classify(
            hostID: "dgx", providerKind: "codex", modelID: "gpt-6-astra",
            hasLocalCLIExecutable: true, synchronizedRepoPath: repoURL.path,
            synchronizedCommitSHA: commit, deepSeekAdapterEnabled: true
        )
        actor CriticCalls {
            var count = 0
            func inc() { count += 1 }
        }
        let calls = CriticCalls()

        let config = ObjectiveRunConfiguration(
            request: "Code review of Sources/App.swift",
            requestedPath: repoURL.path,
            registeredProjects: [repoURL.path],
            expectedRepositoryPath: repoURL.path,
            assignedWorkers: [w1],
            budget: ExecutionBudget(maxIterations: 1)
        )
        let record = await ObjectiveLoopRunner.run(config) { req in
            switch req.role {
            case .planner: return .success(.init(text: "Plan", tokens: 20, worker: "codex@dgx", model: "gpt-6-astra"))
            case .worker: return .success(.init(text: "- Sources/App.swift:1: missing docs.", tokens: 30, worker: "codex@dgx", model: "gpt-6-astra"))
            case .synthesizer: return .success(.init(text: "## Findings\n- Sources/App.swift:1: missing docs.", tokens: 30, worker: "codex@dgx", model: "gpt-6-astra"))
            case .critic:
                await calls.inc()
                return .success(.init(
                    text: #"{"objective_status":"unmet","execution_status":"executed","evidence_status":"sufficient","project_context_valid":true,"acceptance_criteria_satisfied":[],"acceptance_criteria_outstanding":["objective_addressed"],"verified_findings":[],"unsupported_claims":[],"blocking_conditions":["Missing security analysis"],"remediation":["Add security analysis"],"next_action":"FAIL","evidence_references":["Sources/App.swift:1"]}"#,
                    tokens: 50, worker: "codex@dgx", model: "gpt-6-astra"
                ))
            }
        }

        #expect(record.outcome == .failed)
        #expect(await calls.count == 1)
        #expect(record.automaticRecoveryReports.isEmpty)
    }

    // MARK: - Scenario 3: Provider returns HTTP 200 with empty completion

    @Test("Scenario 3: Provider returns HTTP 200 with empty completion")
    func scenario3ProviderHTTP200Empty() {
        let trace = [
            makeEvidence(stage: .promptBuilder, module: "ObjectivePrompts", inBytes: 100, outBytes: 400),
            makeEvidence(stage: .router, module: "WazirRouter", inBytes: 400, outBytes: 400),
            makeEvidence(stage: .workerAdapter, module: "OpenAIAdapter", inBytes: 400, outBytes: 400),
            makeEvidence(stage: .model, module: "RemoteLLM", inBytes: 400, outBytes: 0, chunks: 0, finishReason: "stop", httpStatus: 200, toolCalls: 0),
        ]
        let analysis = EmptyResponseRootCauseAnalyzer.analyze(trace: trace)
        #expect(analysis.rootCause == .providerReturnedEmptyCompletion)
        #expect(analysis.earliestFailingStage == .model)
        #expect(analysis.shouldRerouteToAlternativeLLM)
    }

    // MARK: - Scenario 4: Provider returns valid tool calls without text

    @Test("Scenario 4: Provider returns valid tool calls without text")
    func scenario4ToolCallsWithoutText() {
        let trace = [
            makeEvidence(stage: .promptBuilder, module: "ObjectivePrompts", inBytes: 100, outBytes: 400),
            makeEvidence(stage: .router, module: "WazirRouter", inBytes: 400, outBytes: 400),
            makeEvidence(stage: .model, module: "RemoteLLM", inBytes: 400, outBytes: 0, chunks: 2, finishReason: "tool_calls", httpStatus: 200, toolCalls: 3),
        ]
        let analysis = EmptyResponseRootCauseAnalyzer.analyze(trace: trace)
        #expect(analysis.rootCause == .modelReturnedToolCallsWithoutText)
        #expect(analysis.earliestFailingStage == .model)
    }

    // MARK: - Scenario 5: Streaming transport loses chunks

    @Test("Scenario 5: Streaming transport loses chunks")
    func scenario5StreamingTransportLostChunks() {
        let trace = [
            makeEvidence(stage: .promptBuilder, module: "ObjectivePrompts", inBytes: 100, outBytes: 400),
            makeEvidence(stage: .model, module: "RemoteLLM", inBytes: 400, outBytes: 512, chunks: 12, finishReason: "stop", httpStatus: 200),
            makeEvidence(stage: .streamingTransport, module: "URLSessionStream", inBytes: 512, outBytes: 0, chunks: 0, httpStatus: 206, parserStatus: "chunks_lost"),
        ]
        let analysis = EmptyResponseRootCauseAnalyzer.analyze(trace: trace)
        #expect(analysis.rootCause == .streamingTransportLostChunks)
        #expect(analysis.earliestFailingStage == .streamingTransport)
    }

    // MARK: - Scenario 6 & 20: Shared Fleet parser/module fails -> no LLM reroute

    @Test("Scenario 6 & 20: Shared Fleet parser discards valid response and blocks LLM rerouting")
    func scenario6And20SharedParserFailureNoLLMReroute() {
        let trace = [
            makeEvidence(stage: .promptBuilder, module: "ObjectivePrompts", inBytes: 100, outBytes: 400),
            makeEvidence(stage: .router, module: "WazirRouter", inBytes: 400, outBytes: 400),
            makeEvidence(stage: .workerAdapter, module: "AntigravityCLIAdapter", inBytes: 400, outBytes: 900),
            makeEvidence(stage: .model, module: "RemoteLLM", inBytes: 400, outBytes: 900, chunks: 8, finishReason: "stop", httpStatus: 200),
            makeEvidence(stage: .streamingTransport, module: "PipeStream", inBytes: 900, outBytes: 900, chunks: 8),
            makeEvidence(stage: .responseParser, module: "AntigravityStreamParser", inBytes: 900, outBytes: 0, parserStatus: "rejected_malformed_delta"),
        ]
        let analysis = EmptyResponseRootCauseAnalyzer.analyze(trace: trace)
        #expect(analysis.rootCause == .parserRejectedOrRemovedResponse)
        #expect(analysis.earliestFailingStage == .responseParser)
        #expect(analysis.isSharedFleetModuleFailure)
        #expect(!analysis.shouldRerouteToAlternativeLLM)

        let gateDecision = AdaptiveGateDecisionEngine.evaluate(gate: .critic, outcome: .emptyResponse, emptyResponseAnalysis: analysis)
        #expect(!gateDecision.allowWorkerSubstitution)
        #expect(!gateDecision.isRecoverableByWorkerFailover)
    }

    // MARK: - Scenario 7: Worker crashes during execution

    @Test("Scenario 7: Worker crashes during execution and fails over to healthy worker")
    func scenario7WorkerCrashFailover() async {
        let breakers = SevenScopeCircuitBreakerRegistry(defaultThreshold: 1, defaultCooldownSeconds: 60)
        _ = await breakers.recordFailure(scope: .physicalWorker("dgx"), projectID: "lorecraft", immediateOpen: true)
        let states = await breakers.snapshotMap()

        let crashed = makeWorker(id: "codex@dgx", host: "dgx", endpoint: "ep-dgx", model: "gpt-6-astra", provider: "codex")
        let healthy = makeWorker(id: "claude@studio", host: "studio", endpoint: "ep-studio", model: "claude-opus-5-5-high", provider: "claude")

        let sel = IntelligentWorkerFailoverSelector.selectBestWorker(
            candidates: [crashed, healthy],
            requirements: WorkerSelectionRequirements(gate: .codeReviewer, repositoryID: "lorecraft"),
            failedContext: FailedWorkerDomainContext(
                workerID: "codex@dgx", physicalHostID: "dgx", inferenceEndpointID: "ep-dgx",
                modelID: "gpt-6-astra", providerID: "codex", failureOutcome: .workerUnavailable
            ),
            circuitStates: states
        )
        #expect(sel.selectedWorker?.workerID == "claude@studio")
        #expect(sel.excludedCandidates.contains { $0.candidate.workerID == "codex@dgx" })
    }

    // MARK: - Scenario 8 & 23: Provider quota exhausted & shared provider across endpoints

    @Test("Scenario 8 & 23: Provider quota exhausted trips provider breaker across all shared-provider endpoints")
    func scenario8And23ProviderQuotaAndSharedProvider() async {
        let breakers = SevenScopeCircuitBreakerRegistry(defaultThreshold: 1, defaultCooldownSeconds: 120)
        _ = await breakers.recordFailure(scope: .provider("openai-cloud"), projectID: "lorecraft", immediateOpen: true)
        let states = await breakers.snapshotMap()

        let ep1 = makeWorker(id: "gpt@ep1", host: "cloud-1", endpoint: "ep-1", model: "gpt-6-astra", provider: "openai-cloud", isCloud: true, quotaTokens: 0)
        let ep2 = makeWorker(id: "gpt@ep2", host: "cloud-2", endpoint: "ep-2", model: "gpt-6-astra", provider: "openai-cloud", isCloud: true, quotaTokens: 100_000)
        let independent = makeWorker(id: "qwen@dgx", host: "dgx", endpoint: "ep-dgx", model: "qwen3-coder-next", provider: "lmstudio", isCloud: false)

        let sel = IntelligentWorkerFailoverSelector.selectBestWorker(
            candidates: [ep1, ep2, independent],
            requirements: WorkerSelectionRequirements(gate: .codeReviewer, repositoryID: "lorecraft"),
            failedContext: FailedWorkerDomainContext(
                workerID: "gpt@ep1", physicalHostID: "cloud-1", inferenceEndpointID: "ep-1",
                modelID: "gpt-6-astra", providerID: "openai-cloud", failureOutcome: .providerQuotaExhausted
            ),
            circuitStates: states
        )
        #expect(sel.selectedWorker?.workerID == "qwen@dgx")
        #expect(sel.excludedCandidates.contains { $0.candidate.workerID == "gpt@ep2" })
    }

    // MARK: - Scenario 9: Model exceeds available memory (model-scoped isolation)

    @Test("Scenario 9: Model OOM isolates model circuit breaker without disabling other models on same host")
    func scenario9ModelOOMIsolatedFromHost() async {
        let breakers = SevenScopeCircuitBreakerRegistry(defaultThreshold: 1, defaultCooldownSeconds: 60)
        _ = await breakers.recordFailure(scope: .model(hostID: "dgx", modelID: "gpt-oss-120b"), immediateOpen: true)

        #expect(await breakers.state(for: .model(hostID: "dgx", modelID: "gpt-oss-120b")) == .open)
        #expect(await breakers.state(for: .physicalWorker("dgx")) == .closed)

        let bigOOM = makeWorker(id: "120b@dgx", host: "dgx", endpoint: "ep-dgx", model: "gpt-oss-120b", provider: "lmstudio", availMemMB: 32_000, reqMemMB: 96_000)
        let smallerFit = makeWorker(id: "30b@dgx", host: "dgx", endpoint: "ep-dgx", model: "qwen3-coder:30b", provider: "ollama", availMemMB: 32_000, reqMemMB: 20_000)

        let states = await breakers.snapshotMap()
        let sel = IntelligentWorkerFailoverSelector.selectBestWorker(
            candidates: [bigOOM, smallerFit],
            requirements: WorkerSelectionRequirements(gate: .codeReviewer, repositoryID: "lorecraft"),
            circuitStates: states
        )
        #expect(sel.selectedWorker?.workerID == "30b@dgx")
        #expect(sel.excludedCandidates.contains { $0.candidate.workerID == "120b@dgx" })
    }

    // MARK: - Scenario 10 & 11: Wrong repo or wrong branch/commit

    @Test("Scenario 10 & 11: Preflight blocks wrong repository, branch, or commit SHA")
    func scenario10And11RepoAndBranchCommitMismatch() {
        let env = RepositoryContextEnvelope(
            projectID: "lorecraft",
            repositoryID: "lorecraft",
            canonicalRemote: "https://github.com/org/lorecraft.git",
            repositoryRoot: "/srv/workspaces/lorecraft",
            workerCheckoutPath: "/srv/workspaces/lorecraft",
            branch: "main",
            commitSHA: "d822f991",
            executionID: "exec-10"
        )

        let wrongRepo = WorkerRepositoryStateSnapshot(
            workerID: "w1",
            actualRepositoryRoot: "/srv/workspaces/other-repo",
            actualCanonicalRemote: "https://github.com/org/other-repo.git",
            actualBranch: "main",
            actualCommitSHA: "d822f991"
        )
        let res10 = RepositoryEnvelopeValidator.validatePreflight(envelope: env, workerState: wrongRepo)
        #expect(!res10.passed)
        #expect(res10.outcomeClassification == .repositoryMismatch)

        let wrongBranchCommit = WorkerRepositoryStateSnapshot(
            workerID: "w1",
            actualRepositoryRoot: "/srv/workspaces/lorecraft",
            actualCanonicalRemote: "https://github.com/org/lorecraft.git",
            actualBranch: "feature/experimental",
            actualCommitSHA: "deadbeef"
        )
        let res11 = RepositoryEnvelopeValidator.validatePreflight(envelope: env, workerState: wrongBranchCommit)
        #expect(!res11.passed)
        #expect(res11.outcomeClassification == .repositoryMismatch)
    }

    // MARK: - Scenario 12: User switches projects during active execution

    @Test("Scenario 12: Switching UI project during active execution does not mutate bound repository envelope")
    func scenario12ProjectSwitchIsolation() {
        let env = RepositoryContextEnvelope(
            projectID: "lorecraft",
            repositoryID: "lorecraft",
            canonicalRemote: "https://github.com/org/lorecraft.git",
            repositoryRoot: "/srv/workspaces/lorecraft",
            workerCheckoutPath: "/srv/workspaces/lorecraft",
            branch: "main",
            commitSHA: "d822f991",
            executionID: "exec-12"
        )
        let workerState = WorkerRepositoryStateSnapshot(
            workerID: "w1",
            actualRepositoryRoot: "/srv/workspaces/lorecraft",
            actualCanonicalRemote: "https://github.com/org/lorecraft.git",
            actualBranch: "main",
            actualCommitSHA: "d822f991"
        )
        let preflight = RepositoryEnvelopeValidator.validatePreflight(
            envelope: env,
            workerState: workerState,
            activeUIProjectID: "completely-different-project"
        )
        #expect(preflight.passed)
        #expect(env.projectID == "lorecraft")
    }

    // MARK: - Scenario 13: Tool invocation attempts to use another project's directory

    @Test("Scenario 13: Tool invocation targeting another project directory is blocked")
    func scenario13CrossProjectToolBlocked() {
        let env = RepositoryContextEnvelope(
            projectID: "lorecraft",
            repositoryID: "lorecraft",
            canonicalRemote: "https://github.com/org/lorecraft.git",
            repositoryRoot: "/srv/workspaces/lorecraft",
            workerCheckoutPath: "/srv/workspaces/lorecraft",
            branch: "main",
            commitSHA: "d822f991",
            executionID: "exec-13"
        )
        let res = RepositoryEnvelopeValidator.validateToolInvocation(
            tool: .fileSearchAndRetrieval,
            targetPath: "/srv/workspaces/fleet/Sources/App.swift",
            requiresWrite: false,
            envelope: env,
            otherRegisteredProjectRoots: ["/srv/workspaces/fleet"]
        )
        #expect(!res.allowed)
        #expect(res.outcomeClassification == .repositoryMismatch)
    }

    // MARK: - Scenario 14: Stale worker returns response after failover

    @Test("Scenario 14: Stale worker returning response after failover is rejected via fencing token")
    func scenario14StaleWorkerRejectedByFence() async {
        let engine = CheckpointGateRecoveryEngine()
        let attempt1 = await engine.dispatchAttempt(
            executionID: "exec-14", gate: .codeReviewer, workerID: "w1", providerID: "codex", modelID: "gpt-6-astra"
        )
        let attempt2 = await engine.dispatchAttempt(
            executionID: "exec-14", gate: .codeReviewer, parentAttemptID: attempt1.attemptID,
            workerID: "w2", providerID: "claude", modelID: "claude-opus-5-5-high"
        )

        let staleResult = await engine.acceptGateOutput(
            executionID: "exec-14", gate: .codeReviewer, attemptID: attempt1.attemptID,
            fencingToken: attempt1.fencingToken, output: "stale output",
            durationSeconds: 10.0, costUSD: 0.05, isActualCost: true
        )
        #expect(!staleResult.accepted)
        #expect(await !engine.staleRejections().isEmpty)

        let freshResult = await engine.acceptGateOutput(
            executionID: "exec-14", gate: .codeReviewer, attemptID: attempt2.attemptID,
            fencingToken: attempt2.fencingToken, output: "fresh verified output",
            durationSeconds: 4.0, costUSD: 0.03, isActualCost: true
        )
        #expect(freshResult.accepted)
    }

    // MARK: - Scenario 15 & 16: All workers unavailable & recovery budget exhausted

    @Test("Scenario 15 & 16: Exhausting workers or retry budget produces redacted diagnostic report and stops")
    func scenario15And16AllWorkersUnavailableAndBudgetExhausted() {
        let offline1 = makeWorker(id: "w1@dgx", host: "dgx", endpoint: "ep1", model: "qwen", provider: "lmstudio", isAvailable: false)
        let offline2 = makeWorker(id: "w2@jetson", host: "jetson", endpoint: "ep2", model: "qwen", provider: "ollama", isAvailable: false)

        let sel = IntelligentWorkerFailoverSelector.selectBestWorker(
            candidates: [offline1, offline2],
            requirements: WorkerSelectionRequirements(gate: .critic, repositoryID: "lorecraft")
        )
        #expect(sel.selectedWorker == nil)
        #expect(sel.excludedCandidates.count == 2)

        let budget = GateRetryBudgetConfiguration(defaultMaxAttemptsPerGate: 3)
        #expect(budget.maxAttempts(projectID: "lorecraft", gate: .critic, failureClass: .workerUnavailable) == 3)

        let env = RepositoryContextEnvelope(
            projectID: "lorecraft", repositoryID: "lorecraft", canonicalRemote: "origin",
            repositoryRoot: "/Users/example/Code/lorecraft", workerCheckoutPath: "/srv/workspaces/lorecraft",
            branch: "main", commitSHA: "d822f991", executionID: "exec-15"
        )
        let report = DiagnosticRepairPromptBuilder.buildExhaustedReport(
            executionID: "exec-15",
            gate: .critic,
            failureClassification: .workerUnavailable,
            exactFailingModule: "IntelligentWorkerFailoverSelector",
            confirmedEvidence: ["All workers offline with token sk-secret1234567890"],
            unconfirmedHypotheses: [],
            repositoryContext: env,
            workerAndModelDetails: ["w1@dgx", "w2@jetson"],
            attemptHistory: [],
            candidateRanking: sel.excludedCandidates,
            recoveryDecisions: ["Transitioned to RECOVERY_EXHAUSTED after 3 attempts"],
            lastValidCheckpointID: "cp-planner-1",
            recommendedRemediation: ["Restore DGX or Jetson worker connectivity"]
        )
        #expect(!report.codingAgentRepairPrompt.isEmpty)
        #expect(!report.confirmedEvidence.joined().contains("sk-secret1234567890"))
        #expect(report.lastValidCheckpointID == "cp-planner-1")
    }

    // MARK: - Scenario 17: Cheaper model fails quality threshold

    @Test("Scenario 17: Cheaper model below quality threshold is excluded before ranking")
    func scenario17CheaperModelFailsQualityThreshold() {
        let cheapLowQuality = makeWorker(id: "cheap@rtx", host: "rtx", endpoint: "ep-rtx", model: "tiny-3b", provider: "ollama", quality: 0.45, costUSD: 0.0001)
        let qualified = makeWorker(id: "qualified@dgx", host: "dgx", endpoint: "ep-dgx", model: "qwen3-coder-next", provider: "lmstudio", quality: 0.90, costUSD: 0.02)

        let sel = IntelligentWorkerFailoverSelector.selectBestWorker(
            candidates: [cheapLowQuality, qualified],
            requirements: WorkerSelectionRequirements(gate: .codeReviewer, repositoryID: "lorecraft", minimumQualityThreshold: 0.75),
            policy: .lowestExpectedCost
        )
        #expect(sel.selectedWorker?.workerID == "qualified@dgx")
        #expect(sel.excludedCandidates.contains { $0.candidate.workerID == "cheap@rtx" })
    }

    // MARK: - Scenario 18: Faster worker with longer queue is deprioritized

    @Test("Scenario 18: Faster worker with longer queue is deprioritized")
    func scenario18FasterWorkerWithLongQueueDeprioritized() {
        let fastLongQueue = makeWorker(id: "fast@dgx", host: "dgx", endpoint: "ep-dgx", model: "fast-model", provider: "lmstudio", queueWait: 45.0, inferenceDuration: 1.0)
        let readyShortQueue = makeWorker(id: "ready@jetson", host: "jetson", endpoint: "ep-jetson", model: "steady-model", provider: "ollama", queueWait: 0.5, inferenceDuration: 3.0)

        let sel = IntelligentWorkerFailoverSelector.selectBestWorker(
            candidates: [fastLongQueue, readyShortQueue],
            requirements: WorkerSelectionRequirements(gate: .codeReviewer, repositoryID: "lorecraft"),
            policy: .fastestQualified
        )
        #expect(sel.selectedWorker?.workerID == "ready@jetson")
    }

    // MARK: - Scenario 19: Critic fabricates source references

    @Test("Scenario 19: Critic fabricating source references is rejected")
    func scenario19CriticFabricatesSourceReferences() async throws {
        let (repoURL, commit) = try makeTempGitRepo(name: "s19", files: [
            "Sources/Real.swift": "struct Real {}\n",
        ])
        defer { try? FileManager.default.removeItem(at: repoURL) }

        let w1 = WorkerCapabilityDescriptor.classify(
            hostID: "dgx", providerKind: "codex", modelID: "gpt-6-astra",
            hasLocalCLIExecutable: true, synchronizedRepoPath: repoURL.path,
            synchronizedCommitSHA: commit, deepSeekAdapterEnabled: true
        )
        let config = ObjectiveRunConfiguration(
            request: "Code review of Sources/Real.swift",
            requestedPath: repoURL.path,
            registeredProjects: [repoURL.path],
            expectedRepositoryPath: repoURL.path,
            assignedWorkers: [w1],
            budget: ExecutionBudget(maxIterations: 1)
        )
        let record = await ObjectiveLoopRunner.run(config) { req in
            switch req.role {
            case .planner: return .success(.init(text: "Plan", tokens: 20, worker: "codex@dgx", model: "gpt-6-astra"))
            case .worker: return .success(.init(text: "- Sources/Real.swift:1: empty struct.", tokens: 30, worker: "codex@dgx", model: "gpt-6-astra"))
            case .synthesizer: return .success(.init(text: "## Findings\n- Sources/Real.swift:1: empty struct.\nReviewed: Sources/Real.swift.", tokens: 30, worker: "codex@dgx", model: "gpt-6-astra"))
            case .critic:
                return .success(.init(
                    text: #"{"objective_status":"met","execution_status":"executed","evidence_status":"sufficient","project_context_valid":true,"acceptance_criteria_satisfied":["repo_inspected"],"acceptance_criteria_outstanding":[],"verified_findings":[],"unsupported_claims":[],"blocking_conditions":[],"remediation":[],"next_action":"COMPLETE","evidence_references":["Sources/HallucinatedFile.swift:99"]}"#,
                    tokens: 40, worker: "codex@dgx", model: "gpt-6-astra"
                ))
            }
        }
        #expect(record.outcome != .completed)
        #expect(record.latest?.criticInvalidReason?.contains("fabricated") == true)
    }

    // MARK: - Scenario 21: Write completes but acknowledgment is lost

    @Test("Scenario 21: Write completes with lost acknowledgment and reconciles without duplicating side effects")
    func scenario21LostAckReconciliation() async {
        let engine = CheckpointGateRecoveryEngine()
        let first = await engine.recordSideEffectIntent(
            idempotencyKey: "write-exec21-patch1",
            executionID: "exec-21",
            gate: .executionIntegrityGate,
            tool: .codeEditing,
            targetPath: "Sources/Feature.swift",
            expectedContentHash: "sha256-expected"
        )
        #expect(first.shouldExecute)

        // Simulate lost ack: inspect disk and find expectedContentHash already written
        let reconciled = await engine.reconcileAmbiguousWrite(
            idempotencyKey: "write-exec21-patch1",
            actualContentHashOnDisk: "sha256-expected"
        )
        #expect(reconciled.alreadyCommitted)
        #expect(!reconciled.shouldRetryWrite)

        let secondAttempt = await engine.recordSideEffectIntent(
            idempotencyKey: "write-exec21-patch1",
            executionID: "exec-21",
            gate: .executionIntegrityGate,
            tool: .codeEditing,
            targetPath: "Sources/Feature.swift",
            expectedContentHash: "sha256-expected"
        )
        #expect(!secondAttempt.shouldExecute)
    }

    // MARK: - Scenario 22: Recovery resumes from checkpoint without repeating upstream work

    @Test("Scenario 22: Recovery resumes from failed gate checkpoint without repeating upstream planner work")
    func scenario22ResumeFromCheckpointPreservesUpstream() async {
        let engine = CheckpointGateRecoveryEngine()
        let plannerAttempt = await engine.dispatchAttempt(
            executionID: "exec-22", gate: .planner, workerID: "w1", providerID: "agy", modelID: "gemini-4-argon-high"
        )
        let saved = await engine.acceptGateOutput(
            executionID: "exec-22", gate: .planner, attemptID: plannerAttempt.attemptID,
            fencingToken: plannerAttempt.fencingToken, output: "Verified Plan v1",
            durationSeconds: 1.5, costUSD: 0.01, isActualCost: true
        )
        #expect(saved.accepted)

        // Downstream critic fails; planner checkpoint remains intact
        _ = await engine.dispatchAttempt(
            executionID: "exec-22", gate: .critic, workerID: "w1", providerID: "codex", modelID: "gpt-6-astra"
        )
        await engine.transitionGate(executionID: "exec-22", gate: .critic, attemptID: "att", to: .selectingAlternative, reason: "Critic failover")

        #expect(await engine.preservedCheckpointOutput(executionID: "exec-22", gate: .planner) == "Verified Plan v1")
        #expect(await engine.currentState(executionID: "exec-22", gate: .planner) == .passed)
        #expect(await engine.currentState(executionID: "exec-22", gate: .critic) == .selectingAlternative)
    }

    // MARK: - Scenario 24: Uncommitted workspace changes cannot be synchronized safely

    @Test("Scenario 24: Unsynchronized uncommitted workspace changes block unsafe failover")
    func scenario24UnsafeDirtyWorkspaceSyncBlocked() {
        let env = RepositoryContextEnvelope(
            projectID: "lorecraft",
            repositoryID: "lorecraft",
            canonicalRemote: "origin",
            repositoryRoot: "/srv/workspaces/lorecraft",
            workerCheckoutPath: "/srv/workspaces/lorecraft",
            branch: "main",
            commitSHA: "d822f991",
            dirtyWorktreePolicy: .synchronizeAuthorizedChanges,
            executionID: "exec-24",
            permittedWritePaths: ["Sources/"]
        )
        let targetState = WorkerRepositoryStateSnapshot(
            workerID: "w2",
            actualRepositoryRoot: "/srv/workspaces/lorecraft",
            actualCanonicalRemote: "origin",
            actualBranch: "main",
            actualCommitSHA: "d822f991",
            hasUncommittedConflictsOrBinaryLocks: true
        )
        let syncResult = RepositoryEnvelopeValidator.synchronizeWorkspaceOnFailover(
            envelope: env,
            sourceDirtyFiles: ["Sources/App.swift"],
            sourceHasUnsynchronizableChanges: true,
            targetWorkerState: targetState
        )
        #expect(!syncResult.succeeded)
        #expect(syncResult.outcomeClassification == .synchronizationFailure)
    }

    // MARK: - Section 11 & 14: Critic Quality Calibration + Lorecraft vs Second Repo Isolation

    @Test("Section 11 & 14: Critic quality calibration and Lorecraft vs second-repository project isolation")
    func criticCalibrationAndLorecraftIsolation() async throws {
        let learning = GateOutcomeLearningStore()
        // Rubber-stamp critic approves everything but catches 0 defects and fabricates citations
        await learning.recordCriticEvaluation(
            modelID: "rubber-stamp", workerID: "w1", providerID: "p1",
            validatedFindings: 0, knownDefectsDetected: 0, knownDefectsTotal: 4,
            falsePositives: 3, totalClaims: 4, verifiedCitations: 1, fabricatedCitations: 3,
            approvedDeliverable: true
        )
        // Rigorous critic rejects flawed work, catches 4/4 defects, 0 false positives, 100% accurate citations
        await learning.recordCriticEvaluation(
            modelID: "rigorous-critic", workerID: "w2", providerID: "p2",
            validatedFindings: 4, knownDefectsDetected: 4, knownDefectsTotal: 4,
            falsePositives: 0, totalClaims: 4, verifiedCitations: 4, fabricatedCitations: 0,
            approvedDeliverable: false
        )
        let stampScore = await learning.criticCalibration(modelID: "rubber-stamp", workerID: "w1")?.calibratedCriticQualityScore ?? 0
        let rigorousScore = await learning.criticCalibration(modelID: "rigorous-critic", workerID: "w2")?.calibratedCriticQualityScore ?? 0
        #expect(rigorousScore > stampScore)
        #expect(rigorousScore > 0.95)

        // Lorecraft + independent second repo isolation
        let (lorecraftRepo, lorecraftCommit) = try makeTempGitRepo(name: "lorecraft", files: [
            "playwright.config.ts": "export default { timeout: 30000 };\n",
        ])
        let (otherRepo, _) = try makeTempGitRepo(name: "other-project", files: [
            "Sources/Other.swift": "struct Other {}\n",
        ])
        defer {
            try? FileManager.default.removeItem(at: lorecraftRepo)
            try? FileManager.default.removeItem(at: otherRepo)
        }

        let lorecraftEnv = RepositoryContextEnvelope(
            projectID: "lorecraft",
            repositoryID: "lorecraft",
            canonicalRemote: "https://github.com/org/lorecraft.git",
            repositoryRoot: lorecraftRepo.path,
            workerCheckoutPath: lorecraftRepo.path,
            branch: "main",
            commitSHA: lorecraftCommit,
            executionID: "exec-lorecraft"
        )
        let crossRepoCheck = RepositoryEnvelopeValidator.validateToolInvocation(
            tool: .codeReview,
            targetPath: otherRepo.appendingPathComponent("Sources/Other.swift").path,
            requiresWrite: false,
            envelope: lorecraftEnv,
            otherRegisteredProjectRoots: [otherRepo.path]
        )
        #expect(!crossRepoCheck.allowed)
        #expect(crossRepoCheck.outcomeClassification == .repositoryMismatch)
    }

    // MARK: - Delegated DeepSeek Harness Hooks -> Wazir Failover -> Portable Checkpoint & Unified Trace

    @Test("Delegated DeepSeek Harness hooks (pre-step, assistant-stream, request-error, turn-stopping, tools/pre-execute, portable checkpoint) & Wazir failover")
    func delegatedDeepSeekHooksAndWazirFailover() async throws {
        let storage = FleetStorage.inMemoryOrFallback()
        let runtime = ControlPlaneRuntime(storage: storage)

        let session = await runtime.deepseekRuntime.createSession(
            DeepSeekCreateSessionRequest(projectID: "lorecraft", runID: "run-delegated-1", maxTokens: 50_000)
        )
        _ = try await runtime.deepseekRuntime.startGoal(
            DeepSeekStartGoalRequest(sessionID: session.sessionID, objective: "Verify delegated DeepSeek/Wazir recovery")
        )

        let env = ExecutionRepositoryIdentity(
            projectID: "lorecraft",
            repositoryID: "lorecraft",
            canonicalRemote: "https://github.com/org/lorecraft.git",
            repositoryRoot: "/srv/workspaces/lorecraft",
            workerCheckoutPath: "/srv/workspaces/lorecraft",
            branch: "main",
            commitSHA: "d822f991",
            executionID: "run-delegated-1"
        )

        // 1. Agent-scoped context + agent/pre-step
        await runtime.deepseekRuntime.registerAgentContext(DeepSeekAgentScopedContext(
            agentID: "critic-agent-1",
            sessionID: session.sessionID,
            gate: .critic,
            repositoryIdentity: env,
            restrictedTools: [.fileSearchAndRetrieval, .codeReview],
            providerID: "codex",
            modelID: "gpt-6-astra",
            workerID: "codex@dgx",
            fencingToken: 1
        ))
        let preStepOK = await runtime.deepseekRuntime.handleAgentPreStep(
            sessionID: session.sessionID, agentID: "critic-agent-1", expectedFencingToken: 1, activeFencingToken: 1
        )
        #expect(preStepOK.allowed)
        let preStepStale = await runtime.deepseekRuntime.handleAgentPreStep(
            sessionID: session.sessionID, agentID: "critic-agent-1", expectedFencingToken: 1, activeFencingToken: 2
        )
        #expect(!preStepStale.allowed)

        // 2. agent/assistant-stream: valid tool-only response is NOT empty
        let toolOnly = await runtime.deepseekRuntime.handleAssistantStream(
            sessionID: session.sessionID, gate: .codeReviewer, textByteCount: 0, toolCallCount: 2, chunkIndices: [0, 1], finishReason: "tool_calls"
        )
        #expect(toolOnly.isValidToolOnly)
        #expect(toolOnly.outcome == .validApproval)

        // 3. tools/pre-execute blocks wrong repository before execution
        let badTool = await runtime.deepseekRuntime.handleToolsPreExecute(
            sessionID: session.sessionID,
            tool: .codeReview,
            targetPath: "/srv/workspaces/other-repo/App.swift",
            requiresWrite: false,
            envelope: env,
            otherRegisteredProjectRoots: ["/srv/workspaces/other-repo"]
        )
        #expect(!badTool.allowed)

        // 4. agent/request-error runs RCA and escalates to Wazir for replacement worker allocation
        let crashedWorker = makeWorker(id: "codex@dgx", host: "dgx", endpoint: "ep-dgx", model: "gpt-6-astra", provider: "codex")
        let backupWorker = makeWorker(id: "claude@studio", host: "studio", endpoint: "ep-studio", model: "claude-opus-5-5-high", provider: "claude")
        let failoverReq = WazirFailoverAllocationRequest(
            sessionID: session.sessionID,
            taskID: "critic-task",
            repositoryIdentity: env,
            candidates: [crashedWorker, backupWorker],
            requirements: WorkerSelectionRequirements(gate: .critic, repositoryID: "lorecraft"),
            failedContext: FailedWorkerDomainContext(
                workerID: "codex@dgx", physicalHostID: "dgx", inferenceEndpointID: "ep-dgx",
                modelID: "gpt-6-astra", providerID: "codex", failureOutcome: .emptyResponse
            )
        )
        let errRecovery = try await runtime.deepseekRuntime.handleAgentRequestError(
            sessionID: session.sessionID,
            taskID: "critic-task",
            gate: .critic,
            agentID: "critic-agent-1",
            attemptID: "att-1",
            boundaryTrace: [
                makeEvidence(stage: .promptBuilder, module: "ObjectivePrompts", inBytes: 100, outBytes: 400),
                makeEvidence(stage: .model, module: "RemoteLLM", inBytes: 400, outBytes: 0, chunks: 0, finishReason: "stop", httpStatus: 200, toolCalls: 0),
            ],
            failoverRequest: failoverReq
        )
        #expect(errRecovery.escalatedToWazir)
        #expect(errRecovery.wazirDecision?.approved == true)
        #expect(errRecovery.wazirDecision?.selectedWorker?.workerID == "claude@studio")

        // 5. agent/turn-stopping never substitutes critic on valid rejection
        let stopDecision = await runtime.deepseekRuntime.handleAgentTurnStopping(
            sessionID: session.sessionID, gate: .critic, outcome: .validRejection
        )
        #expect(!stopDecision.isGateApproved)
        #expect(!stopDecision.allowWorkerSubstitution)

        // 6. Portable checkpoint export & restore + unified execution trace
        let portable = try await runtime.deepseekRuntime.exportPortableCheckpoint(
            sessionID: session.sessionID,
            repositoryIdentity: env,
            completedGateOutputs: [.planner: "Verified Plan v1"],
            reconciledIdempotencyKeys: ["write-1": "sha256-abc"],
            fencingToken: errRecovery.wazirDecision?.capacityLease?.fencingToken ?? 2
        )
        let restored = await runtime.deepseekRuntime.restorePortableCheckpoint(portable)
        #expect(restored.state == .running)
        let trace = await runtime.deepseekRuntime.unifiedTraceEvents(for: session.sessionID)
        #expect(!trace.isEmpty)
        #expect(trace.first?.executionID == "exec-1")
        #expect(trace.first?.recoveryDecision.contains("wazir_failover:claude@studio") == true)
    }
}
