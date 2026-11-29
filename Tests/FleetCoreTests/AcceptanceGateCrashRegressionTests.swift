import Foundation
import Testing
@testable import FleetCore

private struct SeededRNG {
    private var state: UInt64
    init(seed: UInt64) { self.state = seed == 0 ? 0x123456789ABCDEF : seed }
    mutating func next() -> UInt64 {
        state &*= 6364136223846793005
        state &+= 1442695040888963407
        return state
    }
    mutating func nextInt(_ upperBound: Int) -> Int {
        Int(next() % UInt64(max(1, upperBound)))
    }
}

private actor UnavailableMockTransport: MasterDBTransport {
    func sendBatch(_ records: [MasterTelemetryRecord]) async throws -> Set<String> {
        throw FleetError("Telemetry endpoint unreachable (503)")
    }
}

@Suite("Acceptance Gate Crash Regression & Resilience (CR-01..CR-20)")
struct AcceptanceGateCrashRegressionTests {
    let engine = PromptArchitectEngine()

    @Test("Isolated crash reproduction: Dictionary(uniqueKeysWithValues:) traps on duplicate keys while AcceptanceGateValidator succeeds")
    func isolatedDuplicateKeyCrashReproduction() async throws {
        // Reproduce the exact Swift stdlib trap in an isolated child process so the test runner stays alive.
        let trapResult = try await ProcessRunner.capture(
            "/usr/bin/swift",
            ["-e", #"let pairs = [("Run tests", true), ("Run tests", false)]; let _ = Dictionary(uniqueKeysWithValues: pairs)"#],
            timeout: 20
        )
        #expect(trapResult.status != 0)

        // Now verify the hardened domain validator processes the exact same duplicate gate keys safely.
        let g1 = PromptAcceptanceGate(id: "Run tests", title: "Run tests", verificationCommand: "swift test", isAccepted: true)
        let g2 = PromptAcceptanceGate(id: "Run tests", title: "Run tests", verificationCommand: "swift test", isAccepted: false)
        let res = AcceptanceGateValidator.reconcile(incoming: [g1, g2], projectID: "/Users/wael/Code/Fleet")
        #expect(res.gates.count == 1)
        #expect(res.gates[0].duplicateCount == 2)
    }

    @Test("CR-01: Identical duplicate gates deduplicate safely")
    func cr01_identicalDuplicateGates() {
        let a = PromptAcceptanceGate(id: "gate-build", title: "Build succeeds", verificationCommand: "swift build", projectID: "/repo/A")
        let b = PromptAcceptanceGate(id: "gate-build", title: "Build succeeds", verificationCommand: "swift build", projectID: "/repo/A")
        let res = engine.reconcileAcceptanceGates(incoming: [a, b], projectID: "/repo/A")
        #expect(res.gates.count == 1)
        #expect(res.gates[0].duplicateCount == 2)
        #expect(res.hasUnresolvedConflicts == false)
        #expect(res.diagnostics.contains { $0.code == .acceptanceGateDuplicate })
    }

    @Test("CR-02: Conflicting duplicate gates produce recoverable validation error and block execution")
    func cr02_conflictingDuplicateGates() {
        let a = PromptAcceptanceGate(id: "gate-test", title: "Run tests", verificationCommand: "swift test", isAccepted: true)
        let b = PromptAcceptanceGate(id: "gate-test", title: "Run tests", verificationCommand: "pytest", isAccepted: true)
        let res = engine.reconcileAcceptanceGates(incoming: [a, b], projectID: "/repo/A")
        #expect(res.gates.count == 1)
        #expect(res.gates[0].status == .conflicting)
        #expect(res.gates[0].isAccepted == false)
        #expect(res.hasUnresolvedConflicts == true)
        #expect(res.canAuthorizeExecution == false)
        #expect(res.diagnostics.contains { $0.code == .acceptanceGateConflict && $0.requiresUserIntervention })
    }

    @Test("CR-03: Empty gate collection remains safe and enforces required mandatory gates")
    func cr03_emptyGateCollectionEnforcesMandatoryGates() {
        let emptyRes = engine.reconcileAcceptanceGates(incoming: [], projectID: "/repo/A")
        #expect(emptyRes.gates.isEmpty)
        #expect(emptyRes.canAuthorizeExecution == false)

        let mandatory = [
            PromptAcceptanceGate(id: "mandatory-tests", title: "Tests pass", verificationCommand: "swift test", isMandatory: true)
        ]
        let enforced = engine.reconcileAcceptanceGates(incoming: [], projectID: "/repo/A", requiredMandatoryGates: mandatory)
        #expect(enforced.gates.count == 1)
        #expect(enforced.gates[0].status == .unresolved)
        #expect(enforced.missingMandatoryGateIDs == [mandatory[0].canonicalID])
        #expect(enforced.canAuthorizeExecution == false)
    }

    @Test("CR-04: Missing or invalid gate IDs are assigned deterministically or quarantined safely")
    func cr04_missingOrInvalidGateIDs() {
        let missingEmpty = PromptAcceptanceGate(id: "", title: "Verify build", verificationCommand: "swift build")
        let missingAuto = PromptAcceptanceGate(id: "auto", title: "Verify lint", verificationCommand: "git diff --check")
        let whitespaceID = PromptAcceptanceGate(id: "   ", title: "Bad whitespace ID")
        let nullID = PromptAcceptanceGate(id: "bad\0gate", title: "Null byte")

        let res = engine.reconcileAcceptanceGates(incoming: [missingEmpty, missingAuto, whitespaceID, nullID], projectID: "/repo/A")
        #expect(res.gates.count == 2)
        #expect(res.gates.allSatisfy { !$0.canonicalID.isEmpty && $0.canonicalID.hasPrefix("gate-") })
        #expect(res.quarantinedGates.count == 2)
        #expect(res.hasQuarantinedRecords == true)
    }

    @Test("CR-05: Malformed model output never crashes extraction")
    func cr05_malformedModelOutput() {
        let malformedInputs = [
            "",
            "\0\0\0",
            "## Acceptance Criteria\n- [ ] `unclosed backtick\n- [ ]    \n* \n- [x] [  ] blank bracket",
            "## Acceptance Criteria\n- [ ] [G1] Title A (`cmd1`)\n- [ ] [G1] Title B (`cmd2`)",
            String(repeating: "- [ ] Repeated bullet\n", count: 200),
        ]
        for input in malformedInputs {
            let res = engine.extractAndReconcileAcceptanceGates(from: input, projectID: "/repo/A")
            #expect(!res.gates.isEmpty || res.hasQuarantinedRecords || input.isEmpty)
        }
    }

    @Test("CR-06: Repeated prompt generation does not accumulate duplicate gates")
    func cr06_repeatedPromptGenerationNoAccumulation() {
        var existing: [PromptAcceptanceGate] = []
        for i in 0..<25 {
            let prompt = engine.synthesizeStructuredFallbackPrompt(
                roughIdea: "Harden gate validation",
                style: .engineeringGoal,
                repoContext: ProjectRepositoryContext(repoPath: "/Users/wael/Code/Fleet", gitBranch: "main", detectedBuildSystem: .swiftPackage)
            )
            let res = engine.extractAndReconcileAcceptanceGates(
                from: prompt,
                existing: existing,
                projectID: "/Users/wael/Code/Fleet",
                runID: "run-\(i)"
            )
            existing = res.gates
            #expect(existing.count == 4)
        }
    }

    @Test("CR-07: Concurrent generation requests only apply current active request")
    func cr07_concurrentGenerationRequests() async {
        let coord = PromptGenerationCoordinator()
        let c1 = await coord.beginGeneration(projectPath: "/repo/A", runID: "r1", contextRevision: 1)
        let c2 = await coord.beginGeneration(projectPath: "/repo/A", runID: "r2", contextRevision: 1)

        let d1 = await coord.validateCallback(correlation: c1, currentProjectPath: "/repo/A", currentContextRevision: 1, text: "stale-1")
        let d2 = await coord.validateCallback(correlation: c2, currentProjectPath: "/repo/A", currentContextRevision: 1, text: "fresh-2")
        if case .rejectStale = d1 {} else { Issue.record("Expected c1 to be rejected") }
        #expect(d2 == .accept(text: "fresh-2"))
    }

    @Test("CR-08: Project switch during generation rejects previous response")
    func cr08_projectSwitchRejectsPreviousResponse() async {
        let coord = PromptGenerationCoordinator()
        let c1 = await coord.beginGeneration(projectPath: "/repo/Alpha", runID: "r1", contextRevision: 1)
        await coord.switchProject(to: "/repo/Beta", contextRevision: 2)

        let late = await coord.validateCallback(correlation: c1, currentProjectPath: "/repo/Beta", currentContextRevision: 2, text: "late-alpha")
        if case .rejectStale(let diag) = late {
            #expect(diag.code == .staleGenerationResponse)
        } else {
            Issue.record("Expected stale rejection on project switch")
        }
        #expect(await coord.staleRejectionCount >= 1)
    }

    @Test("CR-09 & CR-10: Worker disconnect and model timeout preserve draft and fallback safely")
    func cr09And10_workerDisconnectAndModelTimeout() async {
        // Point to an unreachable loopback port to exercise deterministic disconnect/timeout handling.
        let unreachable = URL(string: "http://127.0.0.1:59999")!
        let src = PromptGeneratorSource.localModel(
            hostID: "offline-node",
            hostName: "Offline Node",
            model: "qwen3-coder-next",
            runtime: .ollama,
            baseURL: unreachable,
            isLoaded: false
        )
        var outputs: [String] = []
        do {
            for try await chunk in engine.generatePrompt(
                roughIdea: "Recover gracefully",
                style: .bugFixAndAudit,
                source: src,
                repoContext: nil
            ) {
                outputs.append(chunk)
            }
        } catch {
            Issue.record("Unexpected uncaught error: \(error)")
        }
        #expect(!outputs.isEmpty)
        let reconciled = engine.extractAndReconcileAcceptanceGates(from: outputs.last ?? "", projectID: "/repo/A")
        #expect(!reconciled.gates.isEmpty)
    }

    @Test("CR-11: Corrupt persisted state starts safely without crashing")
    func cr11_corruptPersistedStateSafeStartup() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fleet-corrupt-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let storage = try FleetStorage(location: .directory(dir))
        // Write invalid/corrupt raw JSON into the recovery namespace.
        try storage.save(["corrupt": "{not-valid-snapshot"], namespace: "prompt_composer_sessions", id: "session-deadbeef")
        let recoveryStore = PromptSessionRecoveryStore(storage: storage)
        let loaded = recoveryStore.load(projectPath: "/nonexistent/corrupt")
        #expect(loaded.snapshot == nil)

        let crashEngine = StartupAndCrashResilienceEngine(storage: storage)
        let health = await crashEngine.evaluateStartup(
            persistentStorageOK: false,
            onlineHosts: 0,
            availableProviders: 0,
            interruptedSessions: 1
        )
        #expect(health.isDegradedMode == true)
    }

    @Test("CR-12: Process interruption flags interrupted runs for reconciliation")
    func cr12_processInterruptionSessionReconciliation() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fleet-interrupt-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let loopStore = ObjectiveLoopStore(directory: dir)
        var rec = ObjectiveRunRecord(request: "Fix P0 crash", kind: .codeReview)
        rec.isActive = true
        await loopStore.save(rec)

        let interrupted = await loopStore.markInterruptedRuns()
        #expect(interrupted.count == 1)
        #expect(interrupted[0].outcome == .interrupted)
    }

    @Test("CR-13: Telemetry endpoint unavailable queues locally without affecting app")
    func cr13_telemetryEndpointUnavailableQueuesLocally() async {
        let spool = MasterTelemetrySpoolEngine(
            storage: FleetStorage.inMemoryOrFallback(),
            policy: TelemetryGovernancePolicy(essentialDiagnosticsEnabled: true, installationPseudonymID: "inst-cr13")
        )
        let status = await spool.enqueueBehaviorOrExecutionEvent(
            idempotencyKey: "cr13-evt",
            sessionID: "s13",
            projectUUID: "p13",
            tier: .essentialOperationalDiagnostics,
            payloadType: "crash_diagnostic",
            featureID: "prompt_composer",
            executionOutcome: "FAILED"
        )
        #expect(status == .pendingUpload)
        let flush = await spool.flush(using: UnavailableMockTransport(), ignoreBackoff: true)
        #expect(flush.acknowledged == 0)
        #expect(flush.pending == 1)
        #expect(await spool.deliveryStatus(for: "cr13-evt") == .uploadFailed)
    }

    @Test("CR-14: Duplicate worker response is idempotent")
    func cr14_duplicateWorkerResponseIdempotent() async {
        let coord = PromptGenerationCoordinator()
        let corr = await coord.beginGeneration(projectPath: "/repo/A", runID: "r14", contextRevision: 1)
        let first = await coord.validateCallback(correlation: corr, currentProjectPath: "/repo/A", currentContextRevision: 1, text: "payload")
        let dup = await coord.validateCallback(correlation: corr, currentProjectPath: "/repo/A", currentContextRevision: 1, text: "payload")
        #expect(first == .accept(text: "payload"))
        #expect(dup == .ignoreDuplicate)
    }

    @Test("CR-15: Mandatory gate conflict blocks execution and merge approval")
    func cr15_mandatoryGateConflictBlocksApproval() {
        let passing = PromptAcceptanceGate(id: "g-lint", title: "Lint passes", isAccepted: true, isMandatory: false, status: .passed)
        let conflictA = PromptAcceptanceGate(id: "g-tests", title: "Tests", verificationCommand: "swift test", isMandatory: true)
        let conflictB = PromptAcceptanceGate(id: "g-tests", title: "Tests", verificationCommand: "cargo test", isMandatory: true)
        let res = engine.reconcileAcceptanceGates(incoming: [passing, conflictA, conflictB], projectID: "/repo/A")
        #expect(res.hasUnresolvedConflicts == true)
        #expect(res.canAuthorizeExecution == false)
    }

    @Test("CR-16: Invalid gate from another project is rejected with diagnostic evidence")
    func cr16_crossProjectGateRejectedWithDiagnostic() {
        let own = PromptAcceptanceGate(id: "g-own", title: "Own gate", projectID: "/Users/wael/Code/Fleet")
        let foreign = PromptAcceptanceGate(id: "g-foreign", title: "Foreign gate", projectID: "/Users/wael/Code/Lorecraft")
        let res = engine.reconcileAcceptanceGates(incoming: [own, foreign], projectID: "/Users/wael/Code/Fleet")
        #expect(res.gates.count == 1)
        #expect(res.rejectedCrossProjectGates.count == 1)
        #expect(res.hasProjectContextViolations == true)
        #expect(res.canAuthorizeExecution == false)
        #expect(res.diagnostics.contains { $0.code == .projectContextViolation })
    }

    @Test("CR-17: Restart after confirmed crash recovers session and records diagnostic")
    func cr17_restartAfterCrashRecoversAndRecordsDiagnostic() async {
        let storage = FleetStorage.inMemoryOrFallback()
        let crashEngine = StartupAndCrashResilienceEngine(storage: storage)
        let report = await crashEngine.recordCrashDiagnostic(
            appVersion: "1.3.0",
            commitSHA: "0ec22cb",
            reason: "EXC_BREAKPOINT (SIGTRAP) duplicate key in PromptComposerWindow.swift:714",
            stackTrace: "PromptComposerView.refreshAcceptanceGates()",
            workspace: "PromptComposer",
            runningOperations: ["prompt_generation"],
            logs: ["token=ghp_secret123456"]
        )
        #expect(report.sanitizedLogs.first?.contains("[REDACTED]") == true)
        let loaded = await crashEngine.lastCrashDiagnostic()
        #expect(loaded?.id == report.id)

        let recovery = PromptSessionRecoveryStore(storage: storage)
        recovery.save(PromptComposerSessionSnapshot(
            projectPath: "/Users/wael/Code/Fleet",
            roughIdea: "Saved before crash",
            generatedPrompt: "## Objective\nSaved before crash",
            wasInterruptedDuringGeneration: true
        ))
        let restored = recovery.load(projectPath: "/Users/wael/Code/Fleet")
        #expect(restored.snapshot?.roughIdea == "Saved before crash")
        #expect(restored.diagnostic?.code == .sessionRecoveryRequired)
    }

    @Test("CR-18 & 1,000+ randomized acceptance gate validation stress suite")
    func cr18_thousandRandomizedGateValidationCases() {
        var rng = SeededRNG(seed: 20261128)
        let sampleIDs = ["", "   ", "auto", "missing", "gate-1", "gate-2", "canon-a", "canon-b", "bad\0id"]
        let sampleTitles = ["", "Build passes", "Tests pass", "Security check", "Null\0Title"]
        let sampleCmds: [String?] = [nil, "swift test", "swift build", "npm test", "git diff --check"]
        let sampleProjects: [String?] = [nil, "/Users/wael/Code/Fleet", "/Users/wael/Code/OtherProject"]
        let sampleStatuses: [AcceptanceGateStatus] = [.pending, .passed, .failed, .unknown, .quarantined]

        for iteration in 0..<1_050 {
            let count = 1 + rng.nextInt(8)
            var gates: [PromptAcceptanceGate] = []
            for _ in 0..<count {
                let id = sampleIDs[rng.nextInt(sampleIDs.count)]
                let title = sampleTitles[rng.nextInt(sampleTitles.count)]
                let cmd = sampleCmds[rng.nextInt(sampleCmds.count)]
                let proj = sampleProjects[rng.nextInt(sampleProjects.count)]
                let st = sampleStatuses[rng.nextInt(sampleStatuses.count)]
                gates.append(PromptAcceptanceGate(
                    id: id,
                    title: title,
                    verificationCommand: cmd,
                    isAccepted: st == .passed,
                    isMandatory: rng.nextInt(2) == 0,
                    status: st,
                    projectID: proj
                ))
            }
            let res = engine.reconcileAcceptanceGates(
                incoming: gates,
                projectID: "/Users/wael/Code/Fleet",
                runID: "stress-\(iteration)"
            )
            // Idempotency & zero-trap invariant: re-reconciling output must never trap or invent duplicates.
            let secondPass = engine.reconcileAcceptanceGates(
                incoming: res.gates,
                projectID: "/Users/wael/Code/Fleet",
                runID: "stress-\(iteration)"
            )
            #expect(secondPass.gates.count == res.gates.count)
        }
    }

    @Test("CR-19: Instant and standard generation modes both pass validation")
    func cr19_instantAndStandardModesValidated() async throws {
        let ctx = ProjectRepositoryContext(repoPath: "/Users/wael/Code/Fleet", gitBranch: "main", detectedBuildSystem: .swiftPackage)
        let instantPrompt = engine.synthesizeStructuredFallbackPrompt(roughIdea: "Fix P0", style: .bugFixAndAudit, repoContext: ctx)
        let instantRes = engine.extractAndReconcileAcceptanceGates(from: instantPrompt, repoContext: ctx, projectID: ctx.repoPath, providerProvenance: "instant")
        #expect(!instantRes.gates.isEmpty)
        #expect(!instantRes.hasUnresolvedConflicts)

        let unreachable = URL(string: "http://127.0.0.1:59998")!
        let src = PromptGeneratorSource.localModel(hostID: "mock", hostName: "Mock", model: "qwen3", runtime: .ollama, baseURL: unreachable, isLoaded: false)
        var standardPrompt = ""
        for try await chunk in engine.generatePrompt(roughIdea: "Fix P0", style: .engineeringGoal, source: src, repoContext: ctx) {
            standardPrompt = chunk
        }
        let standardRes = engine.extractAndReconcileAcceptanceGates(from: standardPrompt, repoContext: ctx, projectID: ctx.repoPath, providerProvenance: src.displayName)
        #expect(!standardRes.gates.isEmpty)
        #expect(!standardRes.hasUnresolvedConflicts)
    }

    @Test("CR-20: Existing valid gate behavior works with zero regression")
    func cr20_existingValidGateBehavior() {
        let g1 = PromptAcceptanceGate(id: "g-build", title: "Build succeeds", verificationCommand: "swift build", isAccepted: true, status: .passed)
        let g2 = PromptAcceptanceGate(id: "g-test", title: "Tests pass", verificationCommand: "swift test", isAccepted: true, status: .passed)
        let res = engine.reconcileAcceptanceGates(incoming: [g1, g2], projectID: "/Users/wael/Code/Fleet")
        #expect(res.gates.count == 2)
        #expect(res.allMandatoryGatesSatisfied == true)
        #expect(res.canAuthorizeExecution == true)
    }

    @Test("100+ simulated project-switching and stale-response scenarios")
    func hundredProjectSwitchingAndStaleResponseScenarios() async {
        let coord = PromptGenerationCoordinator()
        for idx in 0..<110 {
            let projA = "/tmp/ProjA-\(idx)"
            let projB = "/tmp/ProjB-\(idx)"
            let corrA = await coord.beginGeneration(projectPath: projA, runID: "run-\(idx)", contextRevision: UInt64(idx))
            await coord.switchProject(to: projB, contextRevision: UInt64(idx + 1))
            let decision = await coord.validateCallback(
                correlation: corrA,
                currentProjectPath: projB,
                currentContextRevision: UInt64(idx + 1),
                text: "stale-\(idx)"
            )
            if case .rejectStale = decision {} else {
                Issue.record("Expected stale rejection at iteration \(idx)")
            }
        }
        #expect(await coord.staleRejectionCount == 110)
    }
}
