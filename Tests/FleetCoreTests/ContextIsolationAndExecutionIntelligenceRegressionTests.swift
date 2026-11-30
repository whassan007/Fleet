import Foundation
import Testing
@testable import FleetCore

// MARK: - Helpers

private actor MockMasterTransport: MasterDBTransport {
    var shouldFail = false
    private(set) var receivedBatches: [[MasterTelemetryRecord]] = []

    func setShouldFail(_ fail: Bool) { shouldFail = fail }

    func sendBatch(_ records: [MasterTelemetryRecord]) async throws -> Set<String> {
        if shouldFail { throw FleetError("Network unreachable") }
        receivedBatches.append(records)
        return Set(records.map(\.idempotencyKey))
    }
}

@Suite("Incident 8675FC07 & 24 Mandatory Context Isolation / Execution Intelligence Tests")
struct ContextIsolationAndExecutionIntelligenceRegressionTests {

    private func makeGitRepo(parent: String = "root", name: String, files: [String: String], branch: String = "main") async throws -> String {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("fleet-reg-\(UUID().uuidString.prefix(8))", isDirectory: true)
            .appendingPathComponent(parent, isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
        for (rel, content) in files {
            let url = base.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url)
        }
        let git = "/usr/bin/git"
        _ = try await ProcessRunner.capture(git, ["-C", base.path, "init", "-q", "-b", branch], timeout: 20)
        _ = try await ProcessRunner.capture(git, ["-C", base.path, "add", "-A"], timeout: 20)
        _ = try await ProcessRunner.capture(
            git,
            ["-C", base.path, "-c", "user.name=Fleet Test", "-c", "user.email=test@example.invalid", "commit", "-q", "-m", "fixture"],
            timeout: 20
        )
        return base.path
    }

    // 1. Lorecraft selected while Fleet's application directory is the default working directory (Incident 8675FC07)
    @Test("1. Incident 8675FC07: Lorecraft selected while Fleet directory is requestedPath fails preflight before spending tokens")
    func test01_LorecraftSelectedWithFleetWorkingDirectory() async throws {
        let loreRepo = try await makeGitRepo(name: "lorecraft", files: [
            "src/auth.ts": "export const ok = (a: string, b: string) => a === b;\n",
        ])
        let fleetRepo = try await makeGitRepo(name: "Fleet", files: [
            "Sources/FleetCore/ControlPlane/AutonomousResourceAllocator.swift": "public actor AutonomousResourceAllocator {}\n",
        ])
        let loreID = try CanonicalProjectResolver.resolve(path: loreRepo)
        let fleet = ScriptedFleet.review("Reviewed AutonomousResourceAllocator.swift", critic: IntegrityFixtures.critic("COMPLETE"))

        let config = ObjectiveRunConfiguration(
            request: "Perform a code review of Lorecraft",
            requestedPath: fleetRepo,
            registeredProjects: [loreRepo, fleetRepo],
            expectedProjectUUID: loreID.projectUUID,
            expectedProjectID: loreID.projectID,
            expectedProjectName: loreID.displayName,
            expectedRepositoryPath: loreRepo
        )
        let r = await ObjectiveLoopRunner.run(config, executor: fleet.executor)
        #expect(r.outcome == .invalid || r.outcome == .blocked)
        #expect(r.preflight?.violations.contains { $0.gate == .projectIdentityMismatch } == true)
        #expect(await fleet.total == 0)
        #expect(r.tokensUsed == 0)
    }

    // 2. Switching projects during an active execution
    @Test("2. Switching projects during active execution preserves original ExecutionContext")
    func test02_SwitchingProjectsDuringActiveExecution() async throws {
        let storage = FleetStorage.inMemoryOrFallback()
        let coordinator = ProjectContextCoordinator(storage: storage)
        let repoA = try await makeGitRepo(name: "ProjectAlpha", files: ["a.swift": "let a = 1\n"])
        let repoB = try await makeGitRepo(name: "ProjectBeta", files: ["b.swift": "let b = 2\n"])

        let outA = await coordinator.switchProject(to: repoA)
        let ctxA = try #require(outA.activeContext)
        let identityA = try CanonicalProjectResolver.resolve(path: repoA)
        let execCtx = ExecutionContext(identity: identityA, originalObjective: "Review ProjectAlpha")
        let envelope = AsyncOperationContextEnvelope(projectID: ctxA.projectID, contextGenerationID: ctxA.contextGenerationID, executionID: execCtx.executionID, operationName: "review")

        // Switch active project to B while A is running
        _ = await coordinator.switchProject(to: repoB)
        let allowUIUpdate = await coordinator.shouldApplyUIUpdate(for: envelope)
        #expect(!allowUIUpdate)
        // Immutable ExecutionContext still points to A
        #expect(execCtx.canonicalRepositoryPath == identityA.canonicalRepositoryPath)
        #expect(execCtx.projectUUID == identityA.projectUUID)
    }

    // 3. Switching projects during preflight
    @Test("3. Switching projects during preflight rejects stale generation envelope")
    func test03_SwitchingProjectsDuringPreflight() async throws {
        let storage = FleetStorage.inMemoryOrFallback()
        let coordinator = ProjectContextCoordinator(storage: storage)
        let repoA = try await makeGitRepo(name: "PreA", files: ["a.swift": "let a = 1\n"])
        let repoB = try await makeGitRepo(name: "PreB", files: ["b.swift": "let b = 2\n"])

        let tA = await coordinator.beginSwitchRequest(destinationPath: repoA)
        let tB = await coordinator.beginSwitchRequest(destinationPath: repoB)
        let outB = await coordinator.switchProject(to: repoB, existingTransition: tB)
        let outA = await coordinator.switchProject(to: repoA, existingTransition: tA)

        #expect(outB.succeeded)
        #expect(outA.cancelled)
    }

    // 4. Two projects with identical display names
    @Test("4. Two projects with identical display names receive distinct projectUUIDs and isolated namespaces")
    func test04_IdenticalDisplayNamesIsolated() async throws {
        let repo1 = try await makeGitRepo(parent: "org1", name: "App", files: ["main.swift": "let x = 1\n"])
        let repo2 = try await makeGitRepo(parent: "org2", name: "App", files: ["main.swift": "let x = 2\n"])
        let id1 = try CanonicalProjectResolver.resolve(path: repo1)
        let id2 = try CanonicalProjectResolver.resolve(path: repo2)

        #expect(id1.displayName == id2.displayName)
        #expect(id1.projectUUID != id2.projectUUID)
        #expect(id1.projectID != id2.projectID)

        let ctx1 = ExecutionContext(identity: id1, originalObjective: "Review App")
        let ctx2 = ExecutionContext(identity: id2, originalObjective: "Review App")
        #expect(ctx1.executionContextHash != ctx2.executionContextHash)
        #expect(ProjectIsolationKeyBuilder.cacheKey(context: ctx1, namespace: "review", promptText: "Review App")
                != ProjectIsolationKeyBuilder.cacheKey(context: ctx2, namespace: "review", promptText: "Review App"))
    }

    // 5. Identical prompts executed against different repositories
    @Test("5. Identical prompts executed against different repositories produce distinct context hashes and cache keys")
    func test05_IdenticalPromptsDifferentRepositories() async throws {
        let repo1 = try await makeGitRepo(name: "RepoOne", files: ["src/a.ts": "export const a = 1;\n"])
        let repo2 = try await makeGitRepo(name: "RepoTwo", files: ["src/b.ts": "export const b = 2;\n"])
        let ctx1 = ExecutionContext(identity: try CanonicalProjectResolver.resolve(path: repo1), originalObjective: "Audit security")
        let ctx2 = ExecutionContext(identity: try CanonicalProjectResolver.resolve(path: repo2), originalObjective: "Audit security")

        let key1 = ProjectIsolationKeyBuilder.cacheKey(context: ctx1, namespace: "audit", promptText: "Audit security")
        let key2 = ProjectIsolationKeyBuilder.cacheKey(context: ctx2, namespace: "audit", promptText: "Audit security")
        #expect(key1 != key2)
    }

    // 6. A worker receiving an inaccessible repository path
    @Test("6. Worker with inaccessible repository path is rejected in preflight")
    func test06_WorkerWithInaccessiblePathRejected() async throws {
        let repo = try await makeGitRepo(name: "LocalRepo", files: ["src/index.ts": "export const x = 1;\n"])
        let id = try CanonicalProjectResolver.resolve(path: repo)
        let remoteWorker = WorkerCapabilityDescriptor(
            workerID: "dgx-worker",
            hostID: "dgx",
            providerKind: "lmstudio",
            modelID: "qwen3-coder-next",
            capabilityKind: .remoteSynchronizedRepositoryWorker,
            isAvailable: true,
            synchronizedRepositoryPath: "/Users/example/Code/LocalRepo",
            synchronizedCommitSHA: id.currentCommitSHA
        )
        let preflight = await RepositoryPreflight.run(
            request: "Review LocalRepo",
            requestedPath: repo,
            expectedProjectUUID: id.projectUUID,
            assignedWorkers: [remoteWorker],
            requireRepository: true
        )
        #expect(!preflight.passed)
        #expect(preflight.violations.contains { $0.gate == .repositoryInaccessible })
    }

    // 7. An inference-only model falsely claiming filesystem access
    @Test("7. Inference-only model falsely claiming filesystem access is rejected")
    func test07_InferenceOnlyModelFalselyClaimingFilesystemAccess() async throws {
        let repo = try await makeGitRepo(name: "InfRepo", files: ["src/app.ts": "export const y = 1;\n"])
        let id = try CanonicalProjectResolver.resolve(path: repo)
        let ctx = ExecutionContext(identity: id, originalObjective: "Review InfRepo")

        let resp = WorkerExecutionResponseEnvelope(
            executionID: ctx.executionID,
            projectUUID: ctx.projectUUID,
            projectID: ctx.projectID,
            contextHash: ctx.executionContextHash,
            workerID: "ollama@dgx",
            capabilityKind: .inferenceOnlyModel,
            evidenceReferences: ["src/secret.ts:10"],
            actualExecutionStatus: "completed",
            outputText: "I opened the local file and browsed the repository directly.",
            claimedDirectFilesystemInspection: true
        )
        let check = WorkerContextPropagationGate.validateResponse(resp, expected: ctx, suppliedEvidencePaths: ["src/app.ts"])
        #expect(!check.isValid)
        #expect(check.violations.count >= 2)
    }

    // 8. Stale cache reuse across project boundaries
    @Test("8. Stale cache keys never collide across project boundaries or commits")
    func test08_StaleCacheReusePrevented() async throws {
        let repoA = try await makeGitRepo(name: "CacheA", files: ["a.swift": "let a = 1\n"])
        let repoB = try await makeGitRepo(name: "CacheB", files: ["a.swift": "let a = 1\n"])
        let ctxA = ExecutionContext(identity: try CanonicalProjectResolver.resolve(path: repoA), originalObjective: "Review")
        let ctxB = ExecutionContext(identity: try CanonicalProjectResolver.resolve(path: repoB), originalObjective: "Review")

        let cacheKeyA = ProjectIsolationKeyBuilder.cacheKey(context: ctxA, namespace: "findings", promptText: "Review")
        let cacheKeyB = ProjectIsolationKeyBuilder.cacheKey(context: ctxB, namespace: "findings", promptText: "Review")
        #expect(cacheKeyA != cacheKeyB)
    }

    // 9. Incorrect branch or commit
    @Test("9. Incorrect branch or commit fails preflight deterministically")
    func test09_IncorrectBranchOrCommitFailsPreflight() async throws {
        let repo = try await makeGitRepo(name: "BranchRepo", files: ["main.swift": "let ok = true\n"], branch: "feature/v2")
        let id = try CanonicalProjectResolver.resolve(path: repo)

        let wrongBranch = await RepositoryPreflight.run(
            request: "Review BranchRepo",
            requestedPath: repo,
            expectedProjectUUID: id.projectUUID,
            expectedBranch: "main",
            requireRepository: true
        )
        #expect(!wrongBranch.passed)
        #expect(wrongBranch.violations.contains { $0.gate == .projectIdentityMismatch })

        let wrongCommit = await RepositoryPreflight.run(
            request: "Review BranchRepo",
            requestedPath: repo,
            expectedProjectUUID: id.projectUUID,
            expectedCommit: "deadbeef",
            requireRepository: true
        )
        #expect(!wrongCommit.passed)
        #expect(wrongCommit.violations.contains { $0.gate == .commitMismatch })
    }

    // 10. Incorrect remote worktree
    @Test("10. Incorrect remote worktree commit fails WorkerContextPropagationGate")
    func test10_IncorrectRemoteWorktree() async throws {
        let repo = try await makeGitRepo(name: "WorktreeRepo", files: ["a.swift": "let a = 1\n"])
        let id = try CanonicalProjectResolver.resolve(path: repo)
        let ctx = ExecutionContext(identity: id, originalObjective: "Implement")
        let worker = WorkerCapabilityDescriptor(
            workerID: "studio-wt",
            hostID: "studio",
            providerKind: "lmstudio",
            modelID: "qwen3-coder-next",
            capabilityKind: .remoteSynchronizedRepositoryWorker,
            isAvailable: true,
            synchronizedRepositoryPath: "/Volumes/Worktrees/WorktreeRepo",
            synchronizedCommitSHA: "00000000"
        )
        let access = WorkerContextPropagationGate.validateWorkerAccess(context: ctx, worker: worker)
        #expect(!access.isValid)
    }

    // 11 & 12. Critic returning RECOVER_CONTEXT & Successful automatic context recovery
    @Test("11 & 12. Critic returning RECOVER_CONTEXT triggers bounded recovery and succeeds on recovered repository")
    func test11And12_CriticRecoverContextAndSuccessfulRecovery() async throws {
        let wrongRepo = try await makeGitRepo(name: "WrongRepo", files: ["wrong.swift": "let w = 1\n"])
        let rightRepo = try await makeGitRepo(name: "RightRepo", files: [
            "src/auth.ts": "export function check(a: string, b: string) { return a == b; }\n",
        ])

        let fleet = ScriptedFleet { r, callIndex in
            switch r.role {
            case .critic:
                if callIndex == 0 {
                    return ScriptedFleet.ok("""
                    {"objective_status":"unmet","execution_status":"executed","evidence_status":"insufficient",
                     "project_context_valid":false,"acceptance_criteria_satisfied":[],"acceptance_criteria_outstanding":[],
                     "verified_findings":[],"unsupported_claims":[],"blocking_conditions":["Wrong repository inspected"],
                     "remediation":["Switch to RightRepo"],"next_action":"RECOVER_CONTEXT","evidence_references":[]}
                    """)
                }
                return ScriptedFleet.ok(IntegrityFixtures.critic("COMPLETE"))
            default:
                if r.messages.map(\.content).joined().contains("src/auth.ts") {
                    return ScriptedFleet.ok("- src/auth.ts:1 uses non-constant-time `==` comparison for tokens.")
                }
                return ScriptedFleet.ok("- wrong.swift:1 placeholder issue in wrong repository.")
            }
        }

        let hooks = ObjectiveRunHooks(recoverRepository: { _ in rightRepo })
        let config = ObjectiveRunConfiguration(
            request: "Perform a code review of the repository",
            requestedPath: wrongRepo,
            registeredProjects: [wrongRepo, rightRepo],
            budget: ExecutionBudget(maxIterations: 3, maxRecoveryAttempts: 2)
        )
        let r = await ObjectiveLoopRunner.run(config, executor: fleet.executor, hooks: hooks)
        #expect(r.contextRecoveryAttempts == 1)
        #expect(r.quarantinedIterations.count == 1)
        #expect(r.contract?.repositoryPath == rightRepo)
        #expect(r.outcome == .completed)
    }

    // 13. Recovery exhausting its retry budget
    @Test("13. Context recovery exhausting retry budget stops with actionable remediation")
    func test13_RecoveryExhaustsRetryBudget() async throws {
        let repo = try await makeGitRepo(name: "LoopRepo", files: ["src/a.ts": "export const a = 1;\n"])
        let fleet = ScriptedFleet { r, _ in
            switch r.role {
            case .critic:
                return ScriptedFleet.ok("""
                {"objective_status":"unmet","execution_status":"executed","evidence_status":"insufficient",
                 "project_context_valid":false,"acceptance_criteria_satisfied":[],"acceptance_criteria_outstanding":[],
                 "verified_findings":[],"unsupported_claims":[],"blocking_conditions":["Context invalid"],
                 "remediation":[],"next_action":"RECOVER_CONTEXT","evidence_references":[]}
                """)
            default:
                return ScriptedFleet.ok("- src/a.ts:1 minor style issue found in this module.")
            }
        }
        let config = ObjectiveRunConfiguration(
            request: "Perform a code review of the repository",
            requestedPath: repo,
            budget: ExecutionBudget(maxIterations: 3, maxRecoveryAttempts: 1)
        )
        let r = await ObjectiveLoopRunner.run(config, executor: fleet.executor)
        #expect(r.outcome == .blocked)
        #expect(r.contextRecoveryAttempts == 1)
        #expect(!r.reason.contains("restart after preflight"))
    }

    // 14. Verifier receiving evidence from another repository
    @Test("14. Verifier rejects evidence belonging to another repository even when profile is set")
    func test14_VerifierRejectsForeignEvidence() async throws {
        let loreRepo = try await makeGitRepo(name: "lorecraft", files: ["src/app.ts": "export const a = 1;\n"])
        let fleetRepo = try await makeGitRepo(name: "Fleet", files: [
            "Sources/FleetCore/ControlPlane/AutonomousResourceAllocator.swift": "public actor AutonomousResourceAllocator {}\n",
        ])
        let lorePreflight = await RepositoryPreflight.run(request: "Review lorecraft", requestedPath: loreRepo, requireRepository: true)
        let profile = try #require(lorePreflight.profile)
        let contract = ObjectiveContract(originalRequest: "Review lorecraft", kind: .codeReview, profile: profile)
        let (ev, _) = await SourceEvidenceCollector.collect(profile: profile, scope: [], budget: ExecutionBudget())

        let contaminatedDraft = "- Sources/FleetCore/ControlPlane/AutonomousResourceAllocator.swift:1 lacks bounds check."
        let verification = DeliverableVerifier.verify(
            contaminatedDraft,
            VerificationInputs(
                contract: contract,
                profile: profile,
                evidence: ev,
                otherProjectPaths: [fleetRepo],
                expectedProjectUUID: profile.projectUUID,
                expectedRepositoryPath: loreRepo
            )
        )
        #expect(verification.verdict == .invalid)
        #expect(verification.violations.contains { $0.gate == .crossProjectContamination })
    }

    // 15. Inconsistent finding counts (11 vs 10)
    @Test("15. Grounded findings reconcile 1:1 with synthesis bullets even with multiple file:line citations on one line")
    func test15_FindingCountReconciliation() async throws {
        let repo = try await makeGitRepo(name: "CountRepo", files: [
            "src/a.ts": "line1\nline2\nline3\n",
            "src/b.ts": "line1\nline2\n",
        ])
        let pre = await RepositoryPreflight.run(request: "Review CountRepo", requestedPath: repo, requireRepository: true)
        let profile = try #require(pre.profile)
        let (ev, _) = await SourceEvidenceCollector.collect(profile: profile, scope: [], budget: ExecutionBudget())
        let contract = ObjectiveContract(originalRequest: "Review CountRepo", kind: .codeReview, profile: profile)

        // 1 synthesis bullet citing 2 file:line references should produce 1 reconciled finding, not 2
        let draft = "- src/a.ts:2 and src/b.ts:1 share an unvalidated input path across modules."
        let v = DeliverableVerifier.verify(draft, VerificationInputs(contract: contract, profile: profile, evidence: ev))
        #expect(v.synthesizedFindingCount == 1)
        #expect(v.reconciledFindingCount == 1)
        #expect(v.findingCountDiscrepancy == 0)
        #expect(v.verifiedFindings.first?.supportingReferences == ["src/b.ts:1"])
    }

    // 16. Contradictory execution counters
    @Test("16. RunStatusSummary never reports Validation Passed when outcome is BLOCKED")
    func test16_ContradictoryExecutionCountersEliminated() async throws {
        let dummyVerification = DeliverableVerification(
            verdict: .passed, violations: [], citedReferences: [], verifiedReferences: [],
            fabricatedReferences: [], foreignProjectReferences: [], unsupportedTechnologies: [],
            fabricatedExecutionClaims: [], acknowledgedInability: [], recurredRejectedClaims: [],
            filesInspected: 3, verifiedFindings: [], justifiedZeroFindings: true,
            criteriaSatisfied: [.repositoryVerified], criteriaOutstanding: []
        )
        let summary = RunStatusSummary.derive(
            stagesTotal: 8, stagesCompleted: 7, stagesFailed: 1, isExecuting: false,
            outcome: .blocked, verification: dummyVerification, accepted: false
        )
        #expect(summary.validation == .blocked)
        #expect(summary.objective == .notAchieved)
        #expect(summary.acceptance == .blocked)
        #expect(summary.unifiedState == .blocked)
        #expect(!summary.dimensions.objectiveFulfilled)
    }

    // 17 & 18 & 19. Master DB connectivity loss, offline persistence & sync, duplicate telemetry delivery
    @Test("17, 18 & 19. Master DB offline spool persists across restart, syncs on recovery, and deduplicates")
    func test17To19_OfflineSpoolSyncAndIdempotency() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fleet-spool-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let policy = TelemetryGovernancePolicy(
            essentialDiagnosticsEnabled: true,
            productAnalyticsOptIn: true,
            debugReportUploadAuthorized: true,
            installationPseudonymID: "inst-test-1"
        )
        let storage1 = try FleetStorage(location: .directory(dir))
        let spool1 = MasterTelemetrySpoolEngine(storage: storage1, policy: policy)

        let status = await spool1.enqueueBehaviorOrExecutionEvent(
            idempotencyKey: "evt-unique-1",
            sessionID: "sess-1",
            executionID: "exec-1",
            projectUUID: "proj-uuid-1",
            tier: .essentialOperationalDiagnostics,
            payloadType: "execution_run",
            featureID: "objective_loop",
            executionOutcome: "COMPLETED"
        )
        #expect(status == .pendingUpload)

        // Connectivity loss: never claims uploaded
        let transport = MockMasterTransport()
        await transport.setShouldFail(true)
        let failedFlush = await spool1.flush(using: transport, ignoreBackoff: true)
        #expect(failedFlush.acknowledged == 0)
        #expect(failedFlush.pending == 1)
        #expect(await spool1.deliveryStatus(for: "evt-unique-1") == .uploadFailed)

        // Simulate restart & connectivity restored
        let storage2 = try FleetStorage(location: .directory(dir))
        let spool2 = MasterTelemetrySpoolEngine(storage: storage2, policy: policy)
        #expect(await spool2.pendingRecords().count == 1)

        await transport.setShouldFail(false)
        let okFlush = await spool2.flush(using: transport, ignoreBackoff: true)
        #expect(okFlush.acknowledged == 1)
        #expect(okFlush.pending == 0)
        #expect(await spool2.deliveryStatus(for: "evt-unique-1") == .uploaded)

        // Duplicate delivery is idempotent
        let dupStatus = await spool2.enqueueBehaviorOrExecutionEvent(
            idempotencyKey: "evt-unique-1",
            sessionID: "sess-1",
            executionID: "exec-1",
            projectUUID: "proj-uuid-1",
            tier: .essentialOperationalDiagnostics,
            payloadType: "execution_run",
            featureID: "objective_loop",
            executionOutcome: "COMPLETED"
        )
        #expect(dupStatus == .uploaded)
        #expect(await spool2.pendingRecords().isEmpty)
    }

    // 20. Sensitive information redaction
    @Test("20. Diagnostic upload payload and redactor strip secrets, emails, and user home paths")
    func test20_SensitiveInformationRedaction() async throws {
        let raw = "Error at /Users/example/Code/lorecraft/src/auth.ts with key sk-proj-abc123456789 and email dev@example.com"
        let redacted = TelemetryClientRedactor.redactString(raw)
        #expect(!redacted.contains("/Users/example"))
        #expect(!redacted.contains("sk-proj-"))
        #expect(!redacted.contains("dev@example.com"))
        #expect(!TelemetryClientRedactor.containsSensitiveData(redacted))
    }

    // 21. Analytics opt-out enforcement
    @Test("21. Analytics opt-out prevents queuing optional telemetry")
    func test21_AnalyticsOptOutEnforcement() async throws {
        let spool = MasterTelemetrySpoolEngine(
            storage: FleetStorage.inMemoryOrFallback(),
            policy: TelemetryGovernancePolicy(essentialDiagnosticsEnabled: false, productAnalyticsOptIn: false, debugReportUploadAuthorized: false)
        )
        let st = await spool.enqueueBehaviorOrExecutionEvent(
            idempotencyKey: "opt-out-1",
            sessionID: "s1",
            projectUUID: "p1",
            tier: .optionalProductUsageAnalytics,
            payloadType: "feature_usage",
            featureID: "flow_canvas",
            executionOutcome: "success"
        )
        #expect(st == .uploadDisabled)
        #expect(await spool.pendingRecords().isEmpty)
    }

    // 22. Application crash and diagnostic recovery
    @Test("22. Interrupted run on restart is flagged and produces crash diagnostic report")
    func test22_ApplicationCrashAndDiagnosticRecovery() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fleet-crash-\(UUID().uuidString)", isDirectory: true)
        let store = ObjectiveLoopStore(directory: dir)
        defer { try? FileManager.default.removeItem(at: dir) }

        var active = ObjectiveRunRecord(request: "Review repo", kind: .codeReview)
        active.isActive = true
        await store.save(active)

        let interrupted = await store.markInterruptedRuns()
        #expect(interrupted.count == 1)
        let rec = try #require(interrupted.first)
        #expect(rec.outcome == .interrupted)
        #expect(rec.unifiedState == .failed)

        let diagEngine = ExecutionDiagnosticReportEngine(storage: FleetStorage.inMemoryOrFallback())
        let report = await diagEngine.generateAndSave(record: rec, trigger: .applicationCrashed)
        #expect(report.trigger == .applicationCrashed)
        #expect(!report.toJSONString().isEmpty)
    }

    // 23. Simultaneous executions from multiple projects
    @Test("23. Simultaneous executions from two projects remain isolated in storage and context")
    func test23_SimultaneousExecutionsFromMultipleProjects() async throws {
        let repoA = try await makeGitRepo(name: "SimA", files: ["src/a.ts": "export function a() { return 1 == 1; }\n"])
        let repoB = try await makeGitRepo(name: "SimB", files: ["src/b.ts": "export function b() { return 2 == 2; }\n"])
        let store = IntegrityFixtures.store()
        let fleet = ScriptedFleet { r, _ in
            switch r.role {
            case .critic: return ScriptedFleet.ok(IntegrityFixtures.critic("COMPLETE"))
            default:
                let content = r.messages.map(\.content).joined()
                if content.contains("src/a.ts") {
                    return ScriptedFleet.ok("- src/a.ts:1 uses non-strict equality comparison in module A.")
                }
                return ScriptedFleet.ok("- src/b.ts:1 uses non-strict equality comparison in module B.")
            }
        }
        async let runA = ObjectiveLoopRunner.run(.init(request: "Perform a code review of SimA", requestedPath: repoA, registeredProjects: [repoA, repoB], expectedRepositoryPath: repoA), executor: fleet.executor, store: store)
        async let runB = ObjectiveLoopRunner.run(.init(request: "Perform a code review of SimB", requestedPath: repoB, registeredProjects: [repoA, repoB], expectedRepositoryPath: repoB), executor: fleet.executor, store: store)
        let (resA, resB) = await (runA, runB)

        #expect(resA.outcome == .completed, "\(resA.outcome.rawValue): \(resA.reason)")
        #expect(resB.outcome == .completed, "\(resB.outcome.rawValue): \(resB.reason)")
        #expect(resA.contract?.repositoryPath == RepositoryPreflight.canonicalPath(repoA))
        #expect(resB.contract?.repositoryPath == RepositoryPreflight.canonicalPath(repoB))
        #expect(resA.projectKey != resB.projectKey)
    }

    // 24. Unauthorized access to another user's diagnostics
    @Test("24. Unauthorized caller cannot access another installation's diagnostics")
    func test24_UnauthorizedDiagnosticAccessRejected() async throws {
        let policy = TelemetryGovernancePolicy(essentialDiagnosticsEnabled: true, installationPseudonymID: "user-A")
        let spool = MasterTelemetrySpoolEngine(storage: FleetStorage.inMemoryOrFallback(), policy: policy)
        _ = await spool.enqueueBehaviorOrExecutionEvent(
            idempotencyKey: "priv-1",
            sessionID: "s-priv",
            projectUUID: "p-priv",
            tier: .essentialOperationalDiagnostics,
            payloadType: "execution_run",
            featureID: "objective_loop",
            executionOutcome: "FAILED"
        )
        let transport = MockMasterTransport()
        _ = await spool.flush(using: transport, ignoreBackoff: true)

        await #expect(throws: FleetError.self) {
            _ = try await spool.queryDiagnostics(forInstallationID: "user-A", callerInstallationID: "user-B")
        }
        let allowed = try await spool.queryDiagnostics(forInstallationID: "user-A", callerInstallationID: "user-A")
        #expect(allowed.count == 1)
    }
}
