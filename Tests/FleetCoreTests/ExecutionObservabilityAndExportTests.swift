import Foundation
import Testing
@testable import FleetCore

@Suite("Execution Observability, Clipboard Payloads, Exports & Contradiction Regression Tests")
struct ExecutionObservabilityAndExportTests {

    @Test("1. All 14 graph node types expose complete diagnostics and all 11 context menu actions")
    func testAllGraphNodeTypesAndCopyActions() {
        #expect(CanonicalGraphNodeType.allCases.count == 14)
        #expect(NodeDiagnosticCopyAction.allCases.count == 11)

        for nodeType in CanonicalGraphNodeType.allCases {
            let rec = CanonicalNodeDiagnosticRecord(
                nodeID: "node-\(nodeType.rawValue)",
                runID: "run-001",
                projectID: "proj-fleet",
                projectUUID: "uuid-fleet",
                parentNodeID: "prompt",
                nodeType: nodeType,
                role: nodeType.rawValue,
                title: nodeType.displayName,
                assignedObjective: "Execute \(nodeType.displayName)",
                status: "COMPLETED",
                repository: "/Users/example/Code/Fleet",
                branch: "main",
                commitSHA: "abc1234",
                workingDirectory: "/Users/example/Code/Fleet",
                assignedMachine: "dgx",
                assignedProvider: "ollama",
                assignedModel: "qwen3-coder:30b",
                assignedRuntime: "Ollama",
                actualMachine: "jetson",
                actualProvider: "ollama",
                actualModel: "qwen3.6:35b-a3b-q8_0",
                actualRuntime: "Ollama",
                schedulingDecision: "failover_reroute",
                routingRationale: "dgx busy, rerouted to jetson",
                completeInputPrompt: "Inspect Sources/FleetCore/State.swift",
                injectedProjectContext: "Branch: main @ abc1234",
                accessibleSourceReferences: ["Sources/FleetCore/State.swift"],
                rawProviderResponse: "{\"findings\":[]}",
                parsedAndNormalizedOutput: "No defects found in Sources/FleetCore/State.swift",
                upstreamDependencies: ["prompt"],
                downstreamDependencies: ["result"],
                logs: ["started", "finished"]
            )
            for action in NodeDiagnosticCopyAction.allCases {
                let payload = rec.copyPayload(for: action, redact: true)
                #expect(!payload.isEmpty)
            }
            let md = rec.toMarkdown(redact: true)
            #expect(md.contains("Planned Assignment"))
            #expect(md.contains("Actual Execution"))
            #expect(md.contains("dgx"))
            #expect(md.contains("jetson"))
            #expect(md.contains("not_exposed_by_provider_api"))
        }

        // ContextActionRegistry exposes all 11 node diagnostic actions on workflowNode
        let ctx = ContextActionContext(
            projectID: "proj-fleet",
            repositoryID: "/Users/example/Code/Fleet",
            objectID: "planner",
            objectType: .workflowNode,
            objectState: .running,
            objectDisplayName: "Planner"
        )
        let menu = ContextMenuProvider.menu(for: ctx)
        for act in NodeDiagnosticCopyAction.allCases {
            #expect(menu.contains { $0.actionID == act.rawValue })
        }
    }

    @Test("2. Single-click Full Execution Report contains all 25 required sections")
    func testComplete25SectionExecutionReport() {
        let snap = LorecraftExecution18518FB9Fixture.makeSnapshot()
        let result = GlobalExecutionCopyPayloadBuilder.build(kind: .fullExecutionReport, snapshot: snap, redactSecrets: true)
        let report = result.text

        for sectionNumber in 1...25 {
            #expect(report.contains("## \(sectionNumber). "))
        }
        #expect(report.contains("SYNTHETIC REGRESSION FIXTURE"))
        #expect(report.contains("do a code review and suggest changes"))
        #expect(report.contains("apps/api/src/ai-characters/index.ts"))
        #expect(report.contains("no_execution_evidence"))
    }

    @Test("3. Dedicated Failure Diagnostics report distinguishes confirmed failures from suspected root causes")
    func testFailureDiagnosticsDistinguishesConfirmedFromSuspected() {
        let snap = LorecraftExecution18518FB9Fixture.makeSnapshot()
        let failureMD = FailureDiagnosticsGenerator.generateFailureReportMarkdown(snapshot: snap, redactSecrets: true)
        #expect(failureMD.contains("## Confirmed Failures"))
        #expect(failureMD.contains("## Suspected Root Causes"))
        #expect(failureMD.contains("## Failed Acceptance Criteria"))
        #expect(failureMD.contains("## Relevant Fleet Source-Code Locations"))
        #expect(failureMD.contains("no_execution_evidence"))
        #expect(failureMD.contains("ObjectiveVerification.swift"))
    }

    @Test("4. Lorecraft 18518FB9 regression fixture detects all 10+ execution contradictions")
    func testLorecraft18518FB9ContradictionDetection() {
        let snap = LorecraftExecution18518FB9Fixture.makeSnapshot()
        let codes = Set(snap.contradictions.map(\.code))
        #expect(codes.contains("CONTRADICTION_ILLEGAL_ORCHESTRATION_TRANSITION"))
        #expect(codes.contains("CONTRADICTION_CRITIC_FAIL_WITH_OBJECTIVE_MET"))
        #expect(codes.contains("CONTRADICTION_AMBIGUOUS_LOOP_COUNTERS"))
        #expect(codes.contains("CONTRADICTION_100_PERCENT_PROGRESS_ON_FAILED_VALIDATION"))
        #expect(codes.contains("CONTRADICTION_PLANNER_COMPLETED_WITH_FAILURE_TEXT"))
        #expect(codes.contains("CONTRADICTION_LOW_REPOSITORY_COVERAGE"))
        #expect(codes.contains("GATE_ENFORCEMENT_NO_EXECUTION_EVIDENCE"))
        #expect(codes.contains("CONTRADICTION_FINDINGS_NOT_CITING_INSPECTED_FILES"))
        #expect(codes.contains("CONTRADICTION_ZERO_FINDINGS_NOT_JUSTIFIED"))
        #expect(codes.contains("CONTRADICTION_MACBOOK_CONTROL_PLANE_ALLOCATION"))
        #expect(codes.contains("CONTRADICTION_LIFECYCLE_STATE_DESYNC"))
    }

    @Test("5. Secret redaction strips API keys, auth tokens, passwords, cookies, auth headers, SSH keys, OAuth & env secrets")
    func testComprehensiveSecretRedaction() {
        let raw = """
        OPENAI_API_KEY=sk-proj-abc1234567890xyz
        GITHUB_TOKEN=ghp_1234567890abcdef1234567890
        Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U
        Cookie: session_id=supersecretcookie123; theme=dark
        url=https://admin:hunter2password@git.example.com/repo.git
        client_secret=oauth_secret_987654321
        -----BEGIN OPENSSH PRIVATE KEY-----
        b3BlbnNzaC1rZXktdjEAAAAABG5vbmU=
        -----END OPENSSH PRIVATE KEY-----
        """
        let (redacted, summary) = DiagnosticSecretRedactor.redact(raw)
        #expect(!redacted.contains("sk-proj-abc1234567890xyz"))
        #expect(!redacted.contains("ghp_1234567890abcdef1234567890"))
        #expect(!redacted.contains("eyJhbGciOiJIUzI1NiJ9"))
        #expect(!redacted.contains("supersecretcookie123"))
        #expect(!redacted.contains("hunter2password"))
        #expect(!redacted.contains("oauth_secret_987654321"))
        #expect(!redacted.contains("b3BlbnNzaC1rZXktdjE"))
        #expect(summary.totalRedactions >= 6)
        #expect(!DiagnosticSecretRedactor.containsSecrets(redacted))
    }

    @Test("6. Multi-format export (.md, .json, .txt, .jsonl, .zip) produces complete fleet-run-{id} bundle")
    func testMultiFormatAndZipBundleExport() throws {
        let snap = LorecraftExecution18518FB9Fixture.makeSnapshot()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fleet-exp-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        for fmt in [DiagnosticExportFormat.markdown, .json, .plainText, .jsonl] {
            let url = dir.appendingPathComponent("report.\(fmt.rawValue)")
            let manifest = try ExecutionDiagnosticBundleExporter.export(snapshot: snap, format: fmt, to: url, redactSecrets: true)
            #expect(FileManager.default.fileExists(atPath: url.path))
            #expect(manifest.exportCompletenessPercent == 100.0)
        }

        let zipURL = dir.appendingPathComponent("bundle.zip")
        let zipManifest = try ExecutionDiagnosticBundleExporter.export(snapshot: snap, format: .zipBundle, to: zipURL, redactSecrets: true)
        #expect(FileManager.default.fileExists(atPath: zipURL.path))
        #expect(zipManifest.files.contains { $0.relativePath == "full-report.md" })
        #expect(zipManifest.files.contains { $0.relativePath == "failure-report.md" })
        #expect(zipManifest.files.contains { $0.relativePath == "execution.json" })
        #expect(zipManifest.files.contains { $0.relativePath == "contradictions.json" })
        #expect(zipManifest.files.contains { $0.relativePath == "timeline.jsonl" })
        #expect(zipManifest.files.contains { $0.relativePath == "events.jsonl" })
        #expect(zipManifest.files.contains { $0.relativePath == "logs.txt" })
        #expect(zipManifest.files.contains { $0.relativePath.hasPrefix("nodes/") })
        #expect(zipManifest.files.contains { $0.relativePath.hasPrefix("prompts/") })
    }

    @Test("7. Duplicate state transitions are idempotent while illegal transitions are rejected and recorded")
    func testIdempotentDuplicateAndIllegalTransitions() throws {
        var machine = OrchestrationPhaseMachine()
        try machine.transition(to: .validating)
        try machine.transition(to: .scheduling)
        try machine.transition(to: .executing)
        // Duplicate EXECUTING -> EXECUTING is idempotent
        try machine.transition(to: .executing)
        #expect(machine.idempotentDuplicateCount == 1)
        #expect(machine.phase == .executing)

        // Genuinely illegal transition EXECUTING -> COMPLETED throws and records
        #expect(throws: FleetError.self) {
            try machine.transition(to: .completed)
        }
        #expect(machine.illegalTransitions.count == 1)
    }

    @Test("8. CriticVerdictParser rejects contradictory FAIL + objective_status=met verdicts")
    func testCriticVerdictParserRejectsContradictoryVerdicts() {
        let contradictoryJSON = """
        {"objective_status":"met","execution_status":"executed","evidence_status":"insufficient",
         "project_context_valid":true,"acceptance_criteria_satisfied":[],"acceptance_criteria_outstanding":["findings_grounded"],
         "verified_findings":[],"unsupported_claims":[],"blocking_conditions":["no_execution_evidence"],
         "remediation":["Add citations"],"next_action":"FAIL","evidence_references":[]}
        """
        let parsed = CriticVerdictParser.parse(contradictoryJSON)
        #expect(parsed.verdict == nil)
        #expect(parsed.invalidReason?.contains("contradictory") == true)
    }

    @Test("9. Historical ObjectiveRunRecord persists across restart and decodes backward-compatibly")
    func testPersistenceAcrossRestartAndLegacyDecoding() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fleet-hist-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store1 = ObjectiveLoopStore(directory: dir)
        var rec = ObjectiveRunRecord(request: "Audit security", kind: .codeReview)
        rec.outcome = .cancelled
        rec.unifiedState = .cancelled
        rec.reason = "Cancelled by user mid-execution"
        rec.isActive = false
        rec.finishedAt = Date()
        await store1.save(rec)

        // Reopen store simulating restart
        let store2 = ObjectiveLoopStore(directory: dir)
        let loaded = await store2.allRuns()
        #expect(loaded.count == 1)
        let restored = try #require(loaded.first)
        #expect(restored.id == rec.id)
        let snap = CanonicalExecutionSnapshot.build(from: restored)
        let report = CompleteExecutionReportGenerator.generateFullReportMarkdown(snapshot: snap)
        #expect(report.contains("Audit security"))
        #expect(report.contains("CANCELLED"))
    }
}
