import Foundation
import Testing
@testable import FleetCore

@Suite("P0 Amendment: Execution Integrity, Harness Enforcement & Diagnostic Accuracy")
struct P0ExecutionIntegrityAndHarnessEnforcementTests {
    // MARK: - Helpers

    private func makeTempGitRepo(name: String = "temp-repo", files: [String: String]) throws -> (url: URL, commit: String) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fleet-p0-amendment-\(name)-\(UUID().uuidString)", isDirectory: true)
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

    // MARK: - Scenario 1 & 2: Reject INFERENCE_ONLY / Tool-less Dispatch on Repo Tasks

    @Test("Scenario 1 & 2: Rejects INFERENCE_ONLY worker without DeepSeek adapter for repository audit")
    func rejectsInferenceOnlyDispatchWithoutAdapter() {
        let inferenceOnlyWorker = WorkerCapabilityDescriptor.classify(
            hostID: "dgx",
            providerKind: "lmstudio",
            modelID: "qwen3-coder-next",
            hasLocalCLIExecutable: false,
            deepSeekAdapterEnabled: false
        )
        #expect(inferenceOnlyWorker.executionCapabilityLevel == .inferenceOnly)

        let rejected = AgenticExecutionAssignmentGate.validateAssignment(
            requiresRepository: true,
            worker: inferenceOnlyWorker,
            deepSeekAdapterAvailable: false
        )
        #expect(!rejected.allowed)
        #expect(rejected.failureClassification == .harnessToolUnavailable)
        #expect(rejected.rejectionReason?.contains("INFERENCE_ONLY") == true)

        let upgraded = AgenticExecutionAssignmentGate.validateAssignment(
            requiresRepository: true,
            worker: inferenceOnlyWorker,
            deepSeekAdapterAvailable: true
        )
        #expect(upgraded.allowed)
        #expect(upgraded.usedDeepSeekAdapter)
        #expect(upgraded.effectiveCapabilityLevel == .verifiedAgenticExecution)

        let macbookInference = WorkerCapabilityDescriptor.classify(
            hostID: "macbook_pro",
            providerKind: "mlx",
            modelID: "qwen3-30b",
            hasLocalCLIExecutable: false
        )
        let macDenied = AgenticExecutionAssignmentGate.validateAssignment(
            requiresRepository: true,
            worker: macbookInference,
            deepSeekAdapterAvailable: true,
            enforceRemoteOnlyControlPlane: true
        )
        #expect(!macDenied.allowed)
        #expect(macDenied.failureClassification == .orchestrationPolicyViolation)
    }

    // MARK: - Scenario 3 & 4: Runtime Capability Handshake (Commit Mismatch & MacBook Path Leak)

    @Test("Scenario 3 & 4: Handshake rejects wrong commit revision and unmapped MacBook path on Linux worker")
    func runtimeCapabilityHandshakeValidation() {
        let revMismatch = WorkerRuntimeCapabilityHandshake.verify(
            WorkerPreflightHandshakeRequest(
                executionID: "FC9674D4-D834-4610-87F4-B65A35584A52",
                workerID: "codex@dgx",
                workerOperatingSystem: "Linux x86_64",
                projectUUID: "EDCD9784-EBA5-9E88-1028-DEF97F0D39D9",
                projectID: "lorecraft",
                repositoryIdentity: "lorecraft",
                controlPlaneRepositoryPath: "/Users/example/Code/lorecraft",
                workerWorktreePath: "/srv/workspaces/lorecraft",
                expectedGitRevision: "d822f991",
                reportedGitRevision: "aaaa1111",
                authorizedFilesystemAccess: true,
                functionalCommandExecution: true,
                functionalToolResultDelivery: true,
                evidenceCollectionCapable: true
            )
        )
        #expect(!revMismatch.passed)
        #expect(!revMismatch.verifiedGitRevision)
        #expect(revMismatch.failureClassification == .repositoryRevisionMismatch)

        let macPathLeak = WorkerRuntimeCapabilityHandshake.verify(
            WorkerPreflightHandshakeRequest(
                executionID: "FC9674D4-D834-4610-87F4-B65A35584A52",
                workerID: "codex@dgx",
                workerOperatingSystem: "Linux x86_64",
                projectUUID: "EDCD9784-EBA5-9E88-1028-DEF97F0D39D9",
                projectID: "lorecraft",
                repositoryIdentity: "lorecraft",
                controlPlaneRepositoryPath: "/Users/example/Code/lorecraft",
                workerWorktreePath: "/Users/example/Code/lorecraft",
                expectedGitRevision: "d822f991",
                reportedGitRevision: "d822f991",
                authorizedFilesystemAccess: true,
                functionalCommandExecution: true,
                functionalToolResultDelivery: true,
                evidenceCollectionCapable: true
            )
        )
        #expect(!macPathLeak.passed)
        #expect(!macPathLeak.verifiedRepositoryMapping)
        #expect(macPathLeak.failureClassification == .workerContextMismatch)

        let valid = WorkerRuntimeCapabilityHandshake.verify(
            WorkerPreflightHandshakeRequest(
                executionID: "FC9674D4-D834-4610-87F4-B65A35584A52",
                workerID: "codex@dgx",
                workerOperatingSystem: "Linux x86_64",
                projectUUID: "EDCD9784-EBA5-9E88-1028-DEF97F0D39D9",
                projectID: "lorecraft",
                repositoryIdentity: "lorecraft",
                controlPlaneRepositoryPath: "/Users/example/Code/lorecraft",
                workerWorktreePath: "/srv/workspaces/lorecraft",
                expectedGitRevision: "d822f991",
                reportedGitRevision: "d822f991",
                authorizedFilesystemAccess: true,
                functionalCommandExecution: true,
                functionalToolResultDelivery: true,
                evidenceCollectionCapable: true
            )
        )
        #expect(valid.passed)
        #expect(valid.failureClassification == nil)
    }

    // MARK: - Scenario 5: Stale Project Context Quarantined

    @Test("Scenario 5: Stale project context is quarantined and cannot leak across projects")
    func staleContextQuarantined() throws {
        var ledger = ProjectContextLedger(projectID: "lorecraft")
        _ = try ledger.record("stale model hypothesis", provenance: .modelHypothesis, runID: "run-1", iteration: 1, projectID: "lorecraft")
        ledger.quarantine(runID: "run-1", reason: "Project switched")
        #expect(ledger.quarantinedCount == 1)
        #expect(ledger.authoritativeContext.isEmpty)
        #expect(throws: FleetError.self) {
            _ = try ledger.record("foreign", provenance: .verifiedRepositoryFact, runID: "run-2", iteration: 1, projectID: "other-proj")
        }
    }

    // MARK: - Scenario 6 & 7: Lorecraft Path Provenance Classification

    @Test("Scenario 6 & 7: Classifies non-existent vs moved Lorecraft paths accurately")
    func lorecraftPathProvenanceClassification() throws {
        let tracked = [
            "playwright.config.ts",
            "lorecraft-artifacts/generate_lorecraft_artifacts.py",
            "data/map/OWNERSHIP.md",
            "generated/geography/minecraft-geospatial-cities-manifest.json",
        ]
        let (repoURL, commit) = try makeTempGitRepo(name: "lorecraft-sim", files: [
            "playwright.config.ts": "export default {};\n",
            "lorecraft-artifacts/generate_lorecraft_artifacts.py": "print('ok')\n",
            "data/map/OWNERSHIP.md": "# map\n",
            "generated/geography/minecraft-geospatial-cities-manifest.json": "{}\n",
        ])
        defer { try? FileManager.default.removeItem(at: repoURL) }

        let coords = SourceReferenceProvenanceClassifier.classify(
            citedReference: "data/map/coordinates.json",
            repositoryPath: repoURL.path,
            commitSHA: commit,
            trackedFiles: tracked
        )
        #expect(coords.classifications.contains(.neverExisted))
        #expect(coords.classifications.contains(.inventedByModel))

        let projections = SourceReferenceProvenanceClassifier.classify(
            citedReference: "generated/geography/projections.json",
            repositoryPath: repoURL.path,
            commitSHA: commit,
            trackedFiles: tracked
        )
        #expect(projections.classifications.contains(.neverExisted))
        #expect(projections.classifications.contains(.inventedByModel))

        let playwright = SourceReferenceProvenanceClassifier.classify(
            citedReference: "apps/api/playwright.config.ts",
            repositoryPath: repoURL.path,
            commitSHA: commit,
            trackedFiles: tracked
        )
        #expect(playwright.primaryClassification == .existsUnderAnotherPath)
        #expect(playwright.resolvedAlternativePaths.contains("playwright.config.ts"))

        let generator = SourceReferenceProvenanceClassifier.classify(
            citedReference: "apps/api/generate_lorecraft_artifacts.py",
            repositoryPath: repoURL.path,
            commitSHA: commit,
            trackedFiles: tracked
        )
        #expect(generator.primaryClassification == .existsUnderAnotherPath)
        #expect(generator.resolvedAlternativePaths.contains("lorecraft-artifacts/generate_lorecraft_artifacts.py"))
    }

    // MARK: - Scenario 8 & 9: Zero-Finding Audit With vs Without Inspection Evidence

    @Test("Scenario 8 & 9: Zero-finding audit passes with inspection evidence and fails without it")
    func zeroFindingAuditEvidenceRequirement() throws {
        let (repoURL, commit) = try makeTempGitRepo(name: "zero-findings", files: [
            "Sources/App.swift": "struct App {}\n",
        ])
        defer { try? FileManager.default.removeItem(at: repoURL) }

        let profile = RepositoryProfile(
            path: repoURL.path, name: "zero-findings", branch: "main", commit: commit,
            trackedFileCount: 1, languages: ["Swift": 1], technologies: ["swift"],
            buildSystems: ["swiftpm"], testCommands: ["swift test"], topLevelEntries: ["Sources"]
        )
        let contract = ObjectiveContract(originalRequest: "Review Sources/App.swift", kind: .codeReview, profile: profile)
        let inspected = InspectedFile(path: "Sources/App.swift", lineCount: 1, byteCount: 15, sha256: "abc123", excerpt: "1| struct App {}", excerptLineCount: 1)
        let evidence = SourceEvidence(files: [inspected], candidateFileCount: 1, scope: [], commit: commit)

        let validZero = DeliverableVerifier.verify(
            "No defects found in Sources/App.swift.",
            VerificationInputs(contract: contract, profile: profile, evidence: evidence)
        )
        #expect(validZero.verdict == .passed)
        #expect(validZero.justifiedZeroFindings)
        #expect(!validZero.requiredInspectionEvidenceIDs.isEmpty)

        let invalidZero = DeliverableVerifier.verify(
            "No defects found in Sources/App.swift.",
            VerificationInputs(contract: contract, profile: profile, evidence: nil)
        )
        #expect(invalidZero.verdict != .passed)
        #expect(!invalidZero.justifiedZeroFindings)
        #expect(invalidZero.violations.contains { $0.gate == .zeroFilesInspected })
    }

    // MARK: - Scenario 10, 11 & 18: Incident diag-6BED3F23-881 & Manual Trigger Attribution

    @Test("Scenario 10, 11 & 18: Reproduces diag-6BED3F23-881 without ERR_MANUAL_USER_REQUEST or None placeholders")
    func incidentDiagnosticAttributionAndNoManualErrorCode() throws {
        let (repoURL, commit) = try makeTempGitRepo(name: "lorecraft", files: [
            "playwright.config.ts": "export default {};\n",
            "lorecraft-artifacts/generate_lorecraft_artifacts.py": "print('ok')\n",
        ])
        defer { try? FileManager.default.removeItem(at: repoURL) }

        let profile = RepositoryProfile(
            path: repoURL.path, name: "lorecraft", branch: "main", commit: commit,
            trackedFileCount: 2, languages: ["TypeScript": 1, "Python": 1], technologies: ["typescript"],
            buildSystems: [], testCommands: [], topLevelEntries: ["playwright.config.ts"]
        )
        let contract = ObjectiveContract(originalRequest: "Audit lorecraft", kind: .codeReview, profile: profile)
        let verification = DeliverableVerifier.verify(
            "Found issues in data/map/coordinates.json:10, generated/geography/projections.json:5, apps/api/playwright.config.ts:1, apps/api/generate_lorecraft_artifacts.py:1.",
            VerificationInputs(contract: contract, profile: profile, evidence: nil, isInferenceOnlyWorker: true)
        )
        #expect(verification.verifiedFindings.isEmpty)
        #expect(verification.fabricatedReferences.count == 4)

        var record = ObjectiveRunRecord(request: "Audit lorecraft", kind: .codeReview)
        record.contract = contract
        record.preflight = PreflightResult(requestedPath: repoURL.path, resolvedPath: repoURL.path, profile: profile)
        record.outcome = .failed
        record.reason = "Deliverable cited fabricated paths"
        record.iterations = [
            IterationRecord(
                number: 1, startedAt: Date().addingTimeInterval(-96.36), finishedAt: Date(),
                promptVersion: "v1", promptExcerpt: "", worker: "inference-worker", model: "qwen3-coder",
                actions: ["verifier: INVALID"], evidence: [],
                metrics: IterationMetrics.from(verification, tokens: 3345, duration: 96.36, objectiveComplete: false, tests: [], previousFindings: []),
                verification: verification, criticVerdict: nil, criticInvalidReason: nil,
                rejectedClaims: verification.fabricatedReferences, outcome: .invalid, reason: "fabricated references",
                deliverableExcerpt: "", deliverableFingerprint: "fp", measurableProgress: false, criticMisclassified: false
            )
        ]

        let workerDiag = DiagnosticWorkerDiagnosticItem(
            stageID: "w0", workerID: "qwen3-coder@dgx", provider: "lmstudio", model: "qwen3-coder",
            capabilityClass: ExecutionWorkerCapabilityClass.inferenceOnlyModel.rawValue,
            available: true, routingDecision: "primary", routingRationale: "test",
            latencyMs: 96360, tokensUsed: 3345
        )
        let report = ExecutionDiagnosticReportEngine.buildReport(
            record: record,
            trigger: .manualUserRequest,
            expectedProjectUUID: "EDCD9784-EBA5-9E88-1028-DEF97F0D39D9",
            expectedProjectName: "lorecraft",
            expectedRepositoryPath: repoURL.path,
            workerDiagnostics: [workerDiag]
        )

        #expect(report.failureAnalysis.diagnosticTrigger == "manual_user_request")
        #expect(report.failureAnalysis.executionFailureCode != "ERR_MANUAL_USER_REQUEST")
        #expect(report.failureAnalysis.failureClassification == .harnessToolUnavailable)
        #expect(report.failureAnalysis.failureDetectionComponent == "DeliverableVerifier")
        #expect(report.failureAnalysis.confirmedOriginComponent == "WorkerRouting / InferenceOnlyDispatch")
        #expect(report.wazirDeepSeekTelemetry.leaseMeasurementState == .missing)
        #expect(report.wazirDeepSeekTelemetry.checkpointMeasurementState == .missing)
        #expect(report.wazirDeepSeekTelemetry.routingMeasurementState == .notMeasured)

        let markdown = report.toHumanReadableMarkdown()
        #expect(!markdown.contains("ERR_MANUAL_USER_REQUEST"))
        #expect(!markdown.contains("None · None"))
        #expect(markdown.contains("MISSING"))
        #expect(markdown.contains("NOT_MEASURED"))
    }

    // MARK: - Scenario 12: Expired Lease Fenced & Rejected

    @Test("Scenario 12: Expired Wazir lease is fenced and rejected with LEASE_FAILURE")
    func expiredLeaseFenced() async throws {
        let storage = FleetStorage.inMemoryOrFallback()
        let bridge = WazirAuthorityBridge(storage: storage)
        let decision = try await bridge.mediateModelRequest(
            WazirModelMediationRequest(
                sessionID: "s-lease", projectID: "lorecraft", runID: "r-lease",
                taskID: "t-lease", requestedModel: "qwen3-coder", preferredWorkerID: "dgx"
            )
        )
        let lease = try #require(decision.capacityLease)
        let future = lease.expiresAt.addingTimeInterval(60)
        do {
            _ = try await bridge.validateLeaseFencing(leaseID: lease.leaseID, providedFencingToken: lease.fencingToken, at: future)
            Issue.record("Expected expired lease to throw")
        } catch {
            #expect(String(describing: error).contains("LEASE_FAILURE"))
        }
    }

    // MARK: - Scenario 13 & 14: Checkpoint Recovery & Bounded 2-Attempt Exhaustion

    @Test("Scenario 13 & 14: Bounded recovery prevents identical retry and escalates after 2 attempts")
    func boundedRecoveryAndExhaustion() {
        let fp1 = BoundedAutomaticRecoveryEngine.configurationFingerprint(
            workerID: "w1", modelID: "qwen", capabilityLevel: .inferenceOnly, promptHash: "p1", evidenceDigest: "e1"
        )
        let identical = BoundedAutomaticRecoveryEngine.evaluate(
            attemptCount: 0, maxAttempts: 2, previousFingerprints: [fp1],
            workerID: "w1", modelID: "qwen", capabilityLevel: .inferenceOnly,
            promptHash: "p1", evidenceDigest: "e1", quarantinedIteration: 1,
            failureClassification: .harnessToolUnavailable, strategyApplied: "retry", fencingToken: 1
        )
        if case .rejectIdenticalConfig = identical {} else {
            Issue.record("Expected rejectIdenticalConfig")
        }

        let validRecovery = BoundedAutomaticRecoveryEngine.evaluate(
            attemptCount: 1, maxAttempts: 2, previousFingerprints: [fp1],
            workerID: "w2", modelID: "codex", capabilityLevel: .verifiedAgenticExecution,
            promptHash: "p1", evidenceDigest: "e2", quarantinedIteration: 1,
            failureClassification: .modelUnsupportedReference, checkpointID: "cp-1",
            reassignedWorkerID: "w2", strategyApplied: "switch_to_agentic_worker", fencingToken: 2
        )
        if case .recover(let rec) = validRecovery {
            #expect(rec.attemptNumber == 2)
            #expect(rec.checkpointRestoredID == "cp-1")
        } else {
            Issue.record("Expected recover")
        }

        let exhausted = BoundedAutomaticRecoveryEngine.evaluate(
            attemptCount: 2, maxAttempts: 2, previousFingerprints: [fp1],
            workerID: "w3", modelID: "codex", capabilityLevel: .verifiedAgenticExecution,
            promptHash: "p2", evidenceDigest: "e3", quarantinedIteration: 2,
            failureClassification: .evidenceCollectionFailure, strategyApplied: "escalate", fencingToken: 3
        )
        if case .escalateExhausted = exhausted {} else {
            Issue.record("Expected escalateExhausted")
        }
    }

    // MARK: - Scenario 15, 16 & 17: Redaction, Delivery States & Cross-Project Isolation

    @Test("Scenario 15, 16 & 17: Secret redaction, delivery state transitions, and installation isolation")
    func redactionDeliveryAndIsolation() async throws {
        let storage = FleetStorage.inMemoryOrFallback()
        let spool = MasterTelemetrySpoolEngine(
            storage: storage,
            policy: TelemetryGovernancePolicy(
                essentialDiagnosticsEnabled: true,
                productAnalyticsOptIn: false,
                debugReportUploadAuthorized: true,
                installationPseudonymID: "inst-lorecraft"
            )
        )

        let redacted = TelemetryClientRedactor.redactString("token sk-1234567890abcdef at /Users/example/Code/lorecraft user@example.com")
        #expect(!redacted.contains("sk-1234567890abcdef"))
        #expect(!redacted.contains("/Users/example"))
        #expect(!redacted.contains("user@example.com"))

        let status = await spool.enqueueBehaviorOrExecutionEvent(
            idempotencyKey: "p0-diag-1",
            sessionID: "sess-1",
            projectUUID: "EDCD9784-EBA5-9E88-1028-DEF97F0D39D9",
            tier: .explicitlyAuthorizedDebugReports,
            payloadType: "diagnostic_report",
            featureID: "objective_loop",
            executionOutcome: "FAILED"
        )
        #expect(status.canonicalState == "QUEUED")

        await spool.markDelivered(idempotencyKey: "p0-diag-1")
        let deliveredStatus = await spool.deliveryStatus(for: "p0-diag-1")
        #expect(deliveredStatus.canonicalState == "DELIVERED")

        let offlineFlush = await spool.flush(using: CloudflareMasterDBTransport(endpointURL: nil), ignoreBackoff: true)
        #expect(offlineFlush.failed == 1)
        #expect((await spool.deliveryStatus(for: "p0-diag-1")).canonicalState == "DELIVERY_FAILED")

        await #expect(throws: FleetError.self) {
            _ = try await spool.queryDiagnostics(forInstallationID: "inst-other", callerInstallationID: "inst-lorecraft")
        }
    }

    // MARK: - Mandatory 11-Stage Lifecycle Gate Machine

    @Test("Section 3: Mandatory 11-stage lifecycle gate machine requires evidence at every stage")
    func mandatoryLifecycleGateMachine() throws {
        var machine = MandatoryExecutionLifecycleGateMachine()
        #expect(machine.currentStage == .created)

        #expect(throws: FleetError.self) {
            try machine.transition(
                to: .contextValidated,
                executionID: "exec-1", taskID: "t-1", workerID: "w-1",
                provider: "codex", model: "gpt-6-astra", harnessIdentity: "DeepSeekHarness",
                repositoryRevision: "d822f991", evidenceIDs: [], reason: "missing evidence"
            )
        }

        let stages: [MandatoryExecutionLifecycleStage] = [
            .contextValidated, .workerAssigned, .leaseAcquired, .runtimePreflightPassed,
            .harnessInitialized, .executing, .evidenceCollected, .verifying, .verified, .completed,
        ]
        for s in stages {
            try machine.transition(
                to: s,
                executionID: "exec-1", taskID: "t-1", workerID: "w-1",
                provider: "codex", model: "gpt-6-astra", harnessIdentity: "DeepSeekHarness",
                repositoryRevision: "d822f991", evidenceIDs: ["ev-\(s.rawValue)"], reason: "passed \(s.rawValue)"
            )
        }
        #expect(machine.currentStage == .completed)
        #expect(machine.transitions.count == 10)
    }

    // MARK: - Section 8: Fleet Orchestration Authority Gate

    @Test("Section 8: FleetOrchestrationAuthorityGate rejects remote overrides and MacBook Pro workloads")
    func fleetOrchestrationAuthorityGate() {
        let contract = FleetExecutionAuthorityContract(
            modelSelection: "codex:gpt-6-astra",
            taskAssignment: "audit-lorecraft",
            repositorySelection: "lorecraft",
            executionPermissions: ["read_repository", "run_read_only_commands"],
            evidenceRequirements: ["source_evidence", "tool_evidence"],
            verificationGates: ["DeliverableVerifier", "CompletionAdjudicator"]
        )

        let validReport = FleetWorkerAuthorityReport(
            workerID: "codex@dgx",
            hostID: "dgx",
            modelSelection: "codex:gpt-6-astra",
            taskAssignment: "audit-lorecraft",
            repositorySelection: "lorecraft",
            executionPermissions: ["read_repository", "run_read_only_commands"],
            evidenceRequirements: ["source_evidence", "tool_evidence"],
            verificationGates: ["DeliverableVerifier", "CompletionAdjudicator"]
        )
        let ok = FleetOrchestrationAuthorityGate.validate(contract: contract, workerReport: validReport)
        #expect(ok.authorized)
        #expect(ok.overriddenDimensions.isEmpty)

        let overriddenReport = FleetWorkerAuthorityReport(
            workerID: "qwen@macbook_pro",
            hostID: "macbook_pro",
            modelSelection: "qwen3-30b",
            taskAssignment: "audit-lorecraft",
            repositorySelection: "other-repo",
            executionPermissions: ["read_repository"],
            evidenceRequirements: [],
            verificationGates: [],
            retryPolicy: "unlimited",
            resourceAllocation: "unleased",
            attemptedLocalMacWorkload: true
        )
        let denied = FleetOrchestrationAuthorityGate.validate(contract: contract, workerReport: overriddenReport)
        #expect(!denied.authorized)
        #expect(denied.failureClassification == .orchestrationPolicyViolation)
        #expect(denied.overriddenDimensions.contains("control_plane_only_macbook"))
        #expect(denied.overriddenDimensions.contains("modelSelection"))
        #expect(denied.overriddenDimensions.contains("repositorySelection"))
        #expect(denied.overriddenDimensions.contains("verificationGates"))
    }

    // MARK: - End-to-End Wazir -> DeepSeek Instrumented Execution & Bounded Recovery in ObjectiveLoopRunner

    @Test("End-to-End: ObjectiveLoopRunner instruments Wazir/DeepSeek, enforces handshake, recovers from fabricated refs, and verifies")
    func endToEndWazirDeepSeekAndBoundedRecovery() async throws {
        let (repoURL, commit) = try makeTempGitRepo(name: "e2e-lorecraft", files: [
            "playwright.config.ts": "export default { timeout: 30000 };\n",
            "lorecraft-artifacts/generate_lorecraft_artifacts.py": "def main():\n    return 'ok'\n",
        ])
        defer { try? FileManager.default.removeItem(at: repoURL) }

        let primaryWorker = WorkerCapabilityDescriptor.classify(
            hostID: "dgx",
            providerKind: "codex",
            modelID: "gpt-6-astra",
            hasLocalCLIExecutable: true,
            synchronizedRepoPath: repoURL.path,
            synchronizedCommitSHA: commit,
            deepSeekAdapterEnabled: true,
            operatingSystem: "macOS"
        )
        let backupWorker = WorkerCapabilityDescriptor.classify(
            hostID: "studio",
            providerKind: "claude",
            modelID: "claude-opus-5-5-high",
            hasLocalCLIExecutable: true,
            synchronizedRepoPath: repoURL.path,
            synchronizedCommitSHA: commit,
            deepSeekAdapterEnabled: true,
            operatingSystem: "macOS"
        )

        actor CallCounter {
            var synthCalls = 0
            func nextSynth() -> Int {
                synthCalls += 1
                return synthCalls
            }
        }
        let counter = CallCounter()

        let config = ObjectiveRunConfiguration(
            request: "Code review of playwright.config.ts and lorecraft-artifacts/generate_lorecraft_artifacts.py",
            requestedPath: repoURL.path,
            registeredProjects: [repoURL.path],
            expectedRepositoryPath: repoURL.path,
            expectedBranch: "main",
            expectedCommit: commit,
            assignedWorkers: [primaryWorker, backupWorker],
            budget: ExecutionBudget(maxIterations: 3, maxRecoveryAttempts: 2)
        )

        let record = await ObjectiveLoopRunner.run(config) { req in
            switch req.role {
            case .planner:
                return .success(.init(text: "Plan ready", tokens: 100, worker: "codex@dgx", model: "gpt-6-astra"))
            case .worker:
                return .success(.init(text: "Inspected playwright.config.ts:1 timeout setting.", tokens: 150, worker: "codex@dgx", model: "gpt-6-astra"))
            case .synthesizer:
                let call = await counter.nextSynth()
                if call <= 2 {
                    // Iteration 1 (initial + in-stage correction): inject fabricated path reference from incident diag-6BED3F23-881
                    return .success(.init(
                        text: "Found issue in data/map/coordinates.json:10 and apps/api/playwright.config.ts:1.",
                        tokens: 200, worker: "codex@dgx", model: "gpt-6-astra"
                    ))
                }
                return .success(.init(
                    text: """
                    ## Findings
                    - playwright.config.ts:1 configures timeout 30000 without environment override for CI.
                    - lorecraft-artifacts/generate_lorecraft_artifacts.py:1 defines main() returning a static string.
                    Reviewed: playwright.config.ts, lorecraft-artifacts/generate_lorecraft_artifacts.py.
                    """,
                    tokens: 220, worker: "claude-opus-5-5-high@studio", model: "claude-opus-5-5-high"
                ))
            case .critic:
                return .success(.init(
                    text: #"{"objective_status":"met","execution_status":"executed","evidence_status":"sufficient","project_context_valid":true,"acceptance_criteria_satisfied":["repo_inspected","findings_grounded"],"acceptance_criteria_outstanding":[],"verified_findings":["playwright.config.ts:1 timeout"],"unsupported_claims":[],"blocking_conditions":[],"remediation":[],"next_action":"COMPLETE","evidence_references":["playwright.config.ts:1"]}"#,
                    tokens: 90, worker: "claude-opus-5-5-high@studio", model: "claude-opus-5-5-high"
                ))
            }
        }

        #expect(record.outcome == .completed)
        #expect(record.recoveryAttempts == 1)
        #expect(record.quarantinedIterations.count == 1)
        #expect(record.boundedRecoveryRecords.count == 1)
        #expect(record.wazirLeaseID != nil)
        #expect(record.deepseekSessionID != nil)
        #expect(record.deepseekCheckpointID != nil)
        #expect(record.wazirRoutingDecision != nil)
        #expect(record.budgetSnapshotSummary != nil)
        #expect(record.preflight?.handshakeEvidences.count == 2)
        #expect(record.preflight?.handshakeEvidences.allSatisfy(\.passed) == true)
        #expect(record.mandatoryLifecycleMachine.currentStage == .completed)

        let diag = ExecutionDiagnosticReportEngine.buildReport(record: record, trigger: .manualUserRequest)
        #expect(diag.wazirDeepSeekTelemetry.routingMeasurementState == .verified)
        #expect(diag.wazirDeepSeekTelemetry.leaseMeasurementState == .verified)
        #expect(diag.wazirDeepSeekTelemetry.checkpointMeasurementState == .verified)
        #expect(diag.wazirDeepSeekTelemetry.budgetMeasurementState == .verified)
        #expect(diag.wazirDeepSeekTelemetry.recoveryMeasurementState == .verified)
    }

    @Test("End-to-End: ObjectiveLoopRunner halts and escalates after exhausting 2 bounded recovery attempts")
    func endToEndRecoveryExhaustionEscalates() async throws {
        let (repoURL, commit) = try makeTempGitRepo(name: "e2e-exhaust", files: [
            "Sources/App.swift": "struct App {}\n",
        ])
        defer { try? FileManager.default.removeItem(at: repoURL) }

        let worker = WorkerCapabilityDescriptor.classify(
            hostID: "dgx",
            providerKind: "codex",
            modelID: "gpt-6-astra",
            hasLocalCLIExecutable: true,
            synchronizedRepoPath: repoURL.path,
            synchronizedCommitSHA: commit,
            deepSeekAdapterEnabled: true,
            operatingSystem: "macOS"
        )

        actor IterCounter {
            var count = 0
            func next() -> Int { count += 1; return count }
        }
        let counter = IterCounter()

        let config = ObjectiveRunConfiguration(
            request: "Review Sources/App.swift",
            requestedPath: repoURL.path,
            registeredProjects: [repoURL.path],
            expectedRepositoryPath: repoURL.path,
            assignedWorkers: [worker],
            budget: ExecutionBudget(maxIterations: 5, maxRecoveryAttempts: 2)
        )

        let record = await ObjectiveLoopRunner.run(config) { req in
            switch req.role {
            case .planner:
                return .success(.init(text: "Plan", tokens: 50, worker: "codex@dgx", model: "gpt-6-astra"))
            case .worker:
                return .success(.init(text: "Checked", tokens: 50, worker: "codex@dgx", model: "gpt-6-astra"))
            case .synthesizer:
                let n = await counter.next()
                return .success(.init(text: "Issue in nonexistent/file_\(n).swift:1", tokens: 50, worker: "codex@dgx", model: "gpt-6-astra"))
            case .critic:
                return .success(.init(
                    text: #"{"objective_status":"unmet","execution_status":"failed","evidence_status":"absent","project_context_valid":true,"acceptance_criteria_satisfied":[],"acceptance_criteria_outstanding":["findings_grounded"],"verified_findings":[],"unsupported_claims":["nonexistent"],"blocking_conditions":["fabricated"],"remediation":["ground findings"],"next_action":"FAIL","evidence_references":[]}"#,
                    tokens: 50, worker: "codex@dgx", model: "gpt-6-astra"
                ))
            }
        }

        #expect(record.outcome == .invalid)
        #expect(record.recoveryAttempts == 2)
        #expect(record.boundedRecoveryRecords.count == 2)
        #expect(record.mandatoryLifecycleMachine.currentStage == .escalated)
    }

    // MARK: - Incident 720D8A2B-F2F8-4479-A060-1DD52BEAB6E9: Out-of-Range Line Citations & Diagnostic Attribution

    @Test("Incident 720D8A2B: Scrubs out-of-range worker citations, prevents rejected_claim_recurred, and attributes to MODEL_UNSUPPORTED_REFERENCE")
    func outOfRangeLineCitationsRemediatedAndAttributed() async throws {
        let bootstrapContent = (1...173).map { "export const line\($0) = \($0);" }.joined(separator: "\n") + "\n"
        let dialContent = (1...312).map { "export const dial\($0) = \($0);" }.joined(separator: "\n") + "\n"
        let (repoURL, commit) = try makeTempGitRepo(name: "lorecraft-720d8a2b", files: [
            "apps/minecraft/scripts/src/bootstrap/index.ts": bootstrapContent,
            "src/map/era/CompassRoseEraDial.tsx": dialContent,
        ])
        defer { try? FileManager.default.removeItem(at: repoURL) }

        let worker = WorkerCapabilityDescriptor.classify(
            hostID: "dgx",
            providerKind: "codex",
            modelID: "gpt-6-astra",
            hasLocalCLIExecutable: true,
            synchronizedRepoPath: repoURL.path,
            synchronizedCommitSHA: commit,
            deepSeekAdapterEnabled: true,
            operatingSystem: "macOS"
        )

        let config = ObjectiveRunConfiguration(
            request: "Code review of apps/minecraft/scripts/src/bootstrap/index.ts and src/map/era/CompassRoseEraDial.tsx",
            requestedPath: repoURL.path,
            registeredProjects: [repoURL.path],
            expectedRepositoryPath: repoURL.path,
            expectedBranch: "main",
            expectedCommit: commit,
            assignedWorkers: [worker],
            budget: ExecutionBudget(maxIterations: 3, maxRecoveryAttempts: 2)
        )

        let record = await ObjectiveLoopRunner.run(config) { req in
            switch req.role {
            case .planner:
                return .success(.init(text: "Plan", tokens: 50, worker: "codex@dgx", model: "gpt-6-astra"))
            case .worker:
                // Worker initially hallucinates out-of-range lines 189..270 on 173-line bootstrap/index.ts
                // alongside valid findings on 312-line CompassRoseEraDial.tsx
                return .success(.init(
                    text: """
                    - apps/minecraft/scripts/src/bootstrap/index.ts:189: missing null check in bootstrap init.
                    - apps/minecraft/scripts/src/bootstrap/index.ts:210: unhandled promise rejection in loader.
                    - src/map/era/CompassRoseEraDial.tsx:15: MIN_TAP_TARGET_PX constant lacks validation guard.
                    - src/map/era/CompassRoseEraDial.tsx:40: getCompassNeedleRotationDeg does not handle null orientation.
                    """,
                    tokens: 120, worker: "codex@dgx", model: "gpt-6-astra"
                ))
            case .synthesizer:
                // Synthesizer echoes whatever findings survived worker-level out-of-range scrubbing
                let userPrompt = req.messages.last?.content ?? ""
                return .success(.init(text: userPrompt, tokens: 100, worker: "codex@dgx", model: "gpt-6-astra"))
            case .critic:
                return .success(.init(
                    text: #"{"objective_status":"met","execution_status":"executed","evidence_status":"sufficient","project_context_valid":true,"acceptance_criteria_satisfied":["repo_inspected","findings_grounded"],"acceptance_criteria_outstanding":[],"verified_findings":["src/map/era/CompassRoseEraDial.tsx:15 MIN_TAP_TARGET_PX"],"unsupported_claims":[],"blocking_conditions":[],"remediation":[],"next_action":"COMPLETE","evidence_references":["src/map/era/CompassRoseEraDial.tsx:15"]}"#,
                    tokens: 80, worker: "codex@dgx", model: "gpt-6-astra"
                ))
            }
        }

        #expect(record.outcome == .completed)
        #expect(record.latest?.verification.fabricatedReferences.isEmpty == true)
        #expect(record.latest?.verification.recurredRejectedClaims.isEmpty == true)
        #expect(record.latest?.verification.verifiedFindings.isEmpty == false)

        // Also verify diagnostic attribution when out-of-range references fail with inspected evidence present
        let profile = RepositoryProfile(
            path: repoURL.path, name: "lorecraft", branch: "main", commit: commit,
            trackedFileCount: 2, languages: ["TypeScript": 2], technologies: ["typescript"],
            buildSystems: [], testCommands: [], topLevelEntries: ["apps", "src"]
        )
        let contract = ObjectiveContract(originalRequest: "Code review", kind: .codeReview, profile: profile)
        let inspected = InspectedFile(path: "apps/minecraft/scripts/src/bootstrap/index.ts", lineCount: 173, byteCount: 100, sha256: "abc", excerpt: "1| x", excerptLineCount: 1)
        let ev = SourceEvidence(files: [inspected], candidateFileCount: 2, scope: [], commit: commit)
        let ver = DeliverableVerifier.verify(
            "- apps/minecraft/scripts/src/bootstrap/index.ts:189: fabricated line beyond 173.",
            VerificationInputs(contract: contract, profile: profile, evidence: ev, isInferenceOnlyWorker: true)
        )
        var failRecord = ObjectiveRunRecord(request: "Code review", kind: .codeReview)
        failRecord.contract = contract
        failRecord.preflight = PreflightResult(requestedPath: repoURL.path, resolvedPath: repoURL.path, profile: profile)
        failRecord.inspectedFiles = ["apps/minecraft/scripts/src/bootstrap/index.ts"]
        failRecord.outcome = .invalid
        failRecord.iterations = [
            IterationRecord(
                number: 1, startedAt: Date(), finishedAt: Date(), promptVersion: "v1", promptExcerpt: "",
                worker: "rtx", model: "llama3.2:latest", actions: ["verifier: INVALID"], evidence: [],
                metrics: IterationMetrics.from(ver, tokens: 100, duration: 1.0, objectiveComplete: false, tests: [], previousFindings: []),
                verification: ver, criticVerdict: nil, criticInvalidReason: nil,
                rejectedClaims: ver.fabricatedReferences, outcome: .invalid, reason: "out-of-range line",
                deliverableExcerpt: "", deliverableFingerprint: "fp", measurableProgress: false, criticMisclassified: false
            )
        ]
        let workerDiag = DiagnosticWorkerDiagnosticItem(
            stageID: "w2", workerID: "llama3.2:latest @ rtx", provider: "ollama", model: "llama3.2:latest",
            capabilityClass: ExecutionWorkerCapabilityClass.inferenceOnlyModel.rawValue,
            available: true, routingDecision: "primary", routingRationale: "test", latencyMs: 1000, tokensUsed: 100
        )
        let diag = ExecutionDiagnosticReportEngine.buildReport(
            record: failRecord,
            trigger: .manualUserRequest,
            workerDiagnostics: [workerDiag]
        )
        #expect(diag.failureAnalysis.failureClassification == .modelUnsupportedReference)
        #expect(diag.failureAnalysis.executionFailureCode == "ERR_MODEL_UNSUPPORTED_REFERENCE")
        #expect(diag.failureAnalysis.confirmedOriginComponent == "ModelCitationGrounding")
    }
}
