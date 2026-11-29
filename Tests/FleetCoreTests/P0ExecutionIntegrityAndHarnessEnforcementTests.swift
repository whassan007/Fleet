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
                controlPlaneRepositoryPath: "/Users/wael/Code/lorecraft",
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
                controlPlaneRepositoryPath: "/Users/wael/Code/lorecraft",
                workerWorktreePath: "/Users/wael/Code/lorecraft",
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
                controlPlaneRepositoryPath: "/Users/wael/Code/lorecraft",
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

        let redacted = TelemetryClientRedactor.redactString("token sk-1234567890abcdef at /Users/wael/Code/lorecraft user@example.com")
        #expect(!redacted.contains("sk-1234567890abcdef"))
        #expect(!redacted.contains("/Users/wael"))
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
}
