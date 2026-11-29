import CryptoKit
import Foundation
import Testing
@testable import FleetCore

// MARK: - Local Test Helpers

private enum LoopExecuteTestHelpers {
    static func makeDisposableGitRepo(
        name: String = "repo",
        files: [String: String]
    ) async throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("fleet-loop-exec-\(UUID().uuidString.prefix(8))", isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
        for (rel, content) in files {
            let fileURL = root.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
        }
        let git = "/usr/bin/git"
        _ = try await ProcessRunner.capture(git, ["-C", root.path, "init", "-q", "-b", "main"], timeout: 20)
        _ = try await ProcessRunner.capture(git, ["-C", root.path, "add", "-A"], timeout: 20)
        _ = try await ProcessRunner.capture(
            git,
            ["-C", root.path, "-c", "user.name=Fleet Test", "-c", "user.email=test@example.invalid", "commit", "-q", "-m", "initial"],
            timeout: 20
        )
        return root
    }

    static func gitCapture(_ args: [String], in repo: URL) async throws -> String {
        let out = try await ProcessRunner.capture("/usr/bin/git", ["-C", repo.path] + args, timeout: 20)
        return out.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func sha256Hex(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func validCompleteCriticJSON(evidenceRefs: [String] = []) -> String {
        let refs = evidenceRefs.map { "\"\($0)\"" }.joined(separator: ",")
        return """
        ```json
        {"objective_status":"met","execution_status":"executed","evidence_status":"sufficient",
         "project_context_valid":true,"acceptance_criteria_satisfied":["all"],
         "acceptance_criteria_outstanding":[],"verified_findings":[],
         "unsupported_claims":[],"blocking_conditions":[],"remediation":[],
         "next_action":"COMPLETE","evidence_references":[\(refs)]}
        ```
        """
    }

    static func makeSampleFindings() -> [CandidateRecommendationFinding] {
        [
            CandidateRecommendationFinding(
                findingID: "F-001",
                title: "Use constant-time token comparison in auth.ts",
                claim: "checkToken compares secrets with == instead of constant-time comparison",
                severity: .high,
                category: "security",
                targetFiles: ["src/auth.ts"],
                targetSymbols: ["checkToken"],
                expectedSnippet: "return given == expected",
                verificationCommands: ["swift test --build-system native"],
                acceptanceCriteria: ["checkToken uses constant-time comparison"]
            )
        ]
    }
}

private actor LoopExecuteScriptedFleet {
    typealias Handler = @Sendable (ObjectiveStageRequest, Int) -> ObjectiveStageResult
    private let handler: Handler
    private(set) var requests: [ObjectiveStageRequest] = []
    private var counts: [ObjectiveStageRole: Int] = [:]

    init(_ handler: @escaping Handler) {
        self.handler = handler
    }

    func handle(_ request: ObjectiveStageRequest) -> ObjectiveStageResult {
        requests.append(request)
        let n = counts[request.role, default: 0]
        counts[request.role] = n + 1
        return handler(request, n)
    }

    func count(_ role: ObjectiveStageRole) -> Int {
        counts[role, default: 0]
    }

    nonisolated var executor: ObjectiveStageExecutor {
        { [self] req in await self.handle(req) }
    }

    static func ok(
        _ text: String,
        tokens: Int = 100,
        worker: String = "dgx_spark",
        model: String = "qwen3-coder-next"
    ) -> ObjectiveStageResult {
        .success(.init(text: text, tokens: tokens, worker: worker, model: model))
    }
}

// MARK: - §1 & §16.1–§16.24 Regression Suite

@Suite("Objective State Machine & Loop Execute Regressions")
struct ObjectiveStateMachineAndLoopExecuteRegressionTests {

    // MARK: - §1 Incident Reproduction

    @Test("§1 Incident 56272067 reproduction vs authoritative guards")
    func incident56272067ReproductionAndPrevention() async {
        let incident = Incident56272067Fixture.canonical
        #expect(incident.executionID == "56272067-8064-4A61-99D7-81BEF78FC223")
        #expect(incident.diagnosticID == "diag-56CE5B55-6E0")
        #expect(incident.loopObservatory == "24/8")
        #expect(incident.duplicateRevisions == 21)
        #expect(incident.toolInvocations == 0)
        #expect(incident.isHollowCompletion)
        #expect(incident.hasZeroToolInvocations)

        // 1) AuthoritativeObjectiveStateMachine blocks hollow completion without artifacts/criteria/policy
        let sm = AuthoritativeObjectiveStateMachine(initialState: .ACCEPTANCE_READY, initialCheckpointVersion: 1, initialLeaseFence: 1)
        let hollowOutcome = sm.transition(
            to: .COMPLETED,
            idempotencyKey: "hollow-complete",
            checkpointVersion: 2,
            leaseFence: 1,
            hasObjectiveArtifacts: false,
            allMandatoryCriteriaSatisfied: false,
            acceptancePolicyPassed: false
        )
        #expect(!hollowOutcome.accepted)
        #expect(hollowOutcome.rejectionReason == .missingObjectiveArtifacts)
        #expect(sm.currentState == .ACCEPTANCE_READY)

        // 2) CanonicalExecutionCounterLedger prevents 24/8 budget overrun & 21 duplicate revisions
        let ledger = CanonicalExecutionCounterLedger(maxIterations: 8)
        for i in 1...8 {
            let res = await ledger.authorizeNextIteration(revisionID: "rev-\(i)", promptHash: "unique-hash-\(i)")
            #expect(res == .authorized(iteration: i))
        }
        let dupRes = await ledger.authorizeNextIteration(revisionID: "rev-dup", promptHash: "unique-hash-1")
        #expect(dupRes == .deniedHardCap(maxIterations: 8))

        let snap = await ledger.snapshot()
        #expect(snap.objectiveIterations == 8)

        // 3) LoopActionTransitionResolver never recursively appends full prior responses
        let resolution = LoopActionTransitionResolver.resolve(
            action: .LOOP_AND_EXECUTE,
            context: LoopActionContext(
                objectiveID: "obj-56272067",
                executionID: incident.executionID,
                diagnosticID: incident.diagnosticID,
                currentIntent: .REVIEW,
                originalPrompt: "Review Lorecraft",
                priorResultSummary: "Found 1 verified defect in src/auth.ts",
                priorFullResponseText: String(repeating: "FULL_PRIOR_RESPONSE ", count: 20),
                validatedFindings: LoopExecuteTestHelpers.makeSampleFindings()
            )
        )
        #expect(!resolution.appendedFullPreviousResponse)
        #expect(!resolution.activePrompt.contains("FULL_PRIOR_RESPONSE"))
        #expect(resolution.nextIntent == .IMPLEMENT)
    }

    // MARK: - §16.1–§16.24 Mandatory Regression Tests

    @Test("§16.1 Review-only requests finish with recommendations and do not modify repositories")
    func reviewOnlyRequestsFinishWithoutModifyingRepository() async throws {
        let repo = try await LoopExecuteTestHelpers.makeDisposableGitRepo(
            files: [
                "src/auth.ts": """
                export function checkToken(given: string, expected: string): boolean {
                  return given == expected
                }
                """
            ]
        )
        defer { try? FileManager.default.removeItem(at: repo.deletingLastPathComponent()) }
        let beforeHead = try await LoopExecuteTestHelpers.gitCapture(["rev-parse", "HEAD"], in: repo)

        let fleet = LoopExecuteScriptedFleet { req, _ in
            switch req.role {
            case .critic:
                return LoopExecuteScriptedFleet.ok(
                    LoopExecuteTestHelpers.validCompleteCriticJSON(evidenceRefs: ["src/auth.ts:1-3"]),
                    worker: "critic-host",
                    model: "critic-model"
                )
            default:
                return LoopExecuteScriptedFleet.ok(
                    "## Recommendations\n- In `src/auth.ts`, `checkToken` compares secrets with `==` instead of constant-time comparison."
                )
            }
        }

        let record = await ObjectiveLoopRunner.run(
            ObjectiveRunConfiguration(
                request: "Review src/auth.ts for security issues",
                requestedPath: repo.path,
                registeredProjects: [repo.path],
                explicitIntent: .REVIEW
            ),
            executor: fleet.executor
        )

        let afterHead = try await LoopExecuteTestHelpers.gitCapture(["rev-parse", "HEAD"], in: repo)
        let status = try await LoopExecuteTestHelpers.gitCapture(["status", "--porcelain"], in: repo)

        #expect(record.outcome == .completed)
        #expect(record.effectiveIntent == .REVIEW)
        #expect(beforeHead == afterHead)
        #expect(status.isEmpty)
    }

    @Test("§16.2 Loop & Execute transitions from REVIEW to IMPLEMENT preserving original review provenance")
    func loopAndExecuteTransitionsReviewToImplementWithProvenance() {
        let originalPrompt = "Perform a security review of src/auth.ts"
        let context = LoopActionContext(
            objectiveID: "obj-16-2",
            executionID: "exec-review-1",
            diagnosticID: "diag-review-1",
            currentIntent: .REVIEW,
            originalPrompt: originalPrompt,
            priorResultSummary: "Identified non-constant-time token check in src/auth.ts",
            priorFullResponseText: "Very long full prior response...",
            validatedFindings: LoopExecuteTestHelpers.makeSampleFindings()
        )

        let resolution = LoopActionTransitionResolver.resolve(action: .LOOP_AND_EXECUTE, context: context)

        #expect(resolution.shouldExecute == true)
        #expect(resolution.isEditableDraftOnly == false)
        #expect(resolution.sourceIntent == .REVIEW)
        #expect(resolution.nextIntent == .IMPLEMENT)
        #expect(resolution.appendedFullPreviousResponse == false)
        #expect(resolution.originalReviewPromptProvenance?.originalPrompt == originalPrompt)
        #expect(resolution.originalReviewPromptProvenance?.reviewExecutionID == "exec-review-1")
        #expect(resolution.originalReviewPromptProvenance?.reviewDiagnosticID == "diag-review-1")
        #expect(resolution.originalReviewPromptProvenance?.originalIntent == .REVIEW)
        #expect(resolution.emittedTasks.count == 1)
        #expect(resolution.emittedTasks.first?.assignedIntent == .IMPLEMENT)
        #expect(resolution.emittedTasks.first?.sourceFindingID == "F-001")
    }

    @Test("§16.3 Loop Result to Prompt creates an editable draft without execution")
    func loopResultToPromptCreatesEditableDraftWithoutExecution() {
        let context = LoopActionContext(
            objectiveID: "obj-16-3",
            executionID: "exec-review-2",
            diagnosticID: "diag-review-2",
            currentIntent: .REVIEW,
            originalPrompt: "Review auth module",
            priorResultSummary: "Replace == with timingSafeEqual in src/auth.ts",
            priorFullResponseText: "Raw full text that should not be blindly appended",
            validatedFindings: LoopExecuteTestHelpers.makeSampleFindings()
        )

        let resolution = LoopActionTransitionResolver.resolve(action: .LOOP_RESULT_TO_PROMPT, context: context)

        #expect(resolution.shouldExecute == false)
        #expect(resolution.isEditableDraftOnly == true)
        #expect(resolution.sourceIntent == .REVIEW)
        #expect(resolution.nextIntent == .REVIEW)
        #expect(resolution.emittedTasks.isEmpty)
        #expect(resolution.appendedFullPreviousResponse == false)
        #expect(!resolution.activePrompt.isEmpty)
        #expect(resolution.activePrompt.contains("F-001"))
    }

    @Test("§16.4 Implementing a verified recommendation produces an actual repository change")
    func implementingVerifiedRecommendationProducesActualRepoChange() async throws {
        let repo = try await LoopExecuteTestHelpers.makeDisposableGitRepo(
            files: [
                "src/auth.ts": """
                export function checkToken(given: string, expected: string): boolean {
                  return given == expected
                }
                """
            ]
        )
        defer { try? FileManager.default.removeItem(at: repo.deletingLastPathComponent()) }
        let baselineCommit = try await LoopExecuteTestHelpers.gitCapture(["rev-parse", "HEAD"], in: repo)

        let updatedSource = """
        export function checkToken(given: string, expected: string): boolean {
          return given.length === expected.length && given === expected
        }
        """

        let fleet = LoopExecuteScriptedFleet { req, _ in
            switch req.role {
            case .planner:
                return LoopExecuteScriptedFleet.ok(#"{"subtasks":[{"title":"Update checkToken","task":"Update checkToken in src/auth.ts"}]}"#)
            case .worker:
                try? updatedSource.write(to: repo.appendingPathComponent("src/auth.ts"), atomically: true, encoding: .utf8)
                return LoopExecuteScriptedFleet.ok("Updated `checkToken` in `src/auth.ts`.")
            case .critic:
                return LoopExecuteScriptedFleet.ok(
                    LoopExecuteTestHelpers.validCompleteCriticJSON(evidenceRefs: ["src/auth.ts:1-3"]),
                    worker: "critic-host",
                    model: "critic-model"
                )
            default:
                return LoopExecuteScriptedFleet.ok("Implemented `checkToken` update in `src/auth.ts`.")
            }
        }

        let hooks = ObjectiveRunHooks(
            collectExecutionEvidence: { _ in
                let tool = ToolExecutionEvidence(
                    command: "npm test",
                    exitCode: 0,
                    output: "1 test passed"
                )
                return (modifiedFiles: ["src/auth.ts"], tools: [tool])
            }
        )

        let record = await ObjectiveLoopRunner.run(
            ObjectiveRunConfiguration(
                request: "Implement constant-time checkToken fix in src/auth.ts",
                requestedPath: repo.path,
                registeredProjects: [repo.path],
                explicitIntent: .IMPLEMENT
            ),
            executor: fleet.executor,
            hooks: hooks
        )

        let diff = try await LoopExecuteTestHelpers.gitCapture(["diff", "src/auth.ts"], in: repo)
        let evidenceCheck = IntentSpecificEvidenceValidator.validateImplement(
            ImplementEvidencePayload(
                baselineCommit: baselineCommit,
                verifiedTaskIDs: ["rem-001"],
                appliedDiff: diff,
                changedFileHashes: ["src/auth.ts": LoopExecuteTestHelpers.sha256Hex(updatedSource)],
                testExecutionRecorded: true,
                testPassed: true,
                acceptanceComparisonSummary: "Modified src/auth.ts verified via git diff"
            )
        )

        #expect(record.outcome == .completed)
        #expect(!diff.isEmpty)
        #expect(diff.contains("given.length === expected.length"))
        #expect(evidenceCheck.isValid)
    }

    @Test("§16.5 False babylon_centre compass rotation recommendations are rejected after source validation")
    func falseBabylonCentreCompassRecommendationIsRejected() {
        let repoFiles: [String: String] = [
            "src/compass.ts": """
            export function computeCompassHeading(dx: number, dy: number): number {
              return Math.atan2(dy, dx) * (180 / Math.PI)
            }
            """
        ]

        let falseBabylonFinding = CandidateRecommendationFinding(
            findingID: "F-HALLUCINATED",
            title: "Incorrect babylon_centre compass rotation offset",
            claim: "babylon_centre applies an inverted 90-degree compass rotation in computeCompassHeading",
            severity: .high,
            category: "logic",
            targetFiles: ["src/compass.ts"],
            targetSymbols: ["computeCompassHeading"],
            expectedSnippet: "babylon_centre.rotation"
        )

        let validFinding = CandidateRecommendationFinding(
            findingID: "F-VALID",
            title: "computeCompassHeading returns negative angles for negative dy",
            claim: "Math.atan2 returns [-180, 180] instead of normalized [0, 360)",
            severity: .low,
            category: "logic",
            targetFiles: ["src/compass.ts"],
            targetSymbols: ["computeCompassHeading"],
            expectedSnippet: "Math.atan2(dy, dx)"
        )

        let report = RecommendationFindingValidator.validate(
            findings: [falseBabylonFinding, validFinding],
            repositoryFiles: repoFiles
        )

        #expect(report.rejectedFindings.count == 1)
        #expect(report.rejectedFindings.first?.finding.findingID == "F-HALLUCINATED")
        #expect(report.rejectedFindings.first?.accepted == false)
        #expect(report.rejectedFindings.first?.reason.lowercased().contains("babylon_centre") == true)
        #expect(report.acceptedFindings.count == 1)
        #expect(report.acceptedFindings.first?.findingID == "F-VALID")
    }

    @Test("§16.6 Inference-only workers cannot claim repository modifications")
    func inferenceOnlyWorkersCannotClaimRepositoryModifications() {
        let descriptor = RuntimeActivationDescriptor(
            runtimeID: "ollama-inference-only",
            isEnabled: true,
            reportedState: .executing,
            nativeCapabilities: [.inference],
            claimedCapabilities: [.inference, .repositoryWrite, .gitOperations],
            pairedViaDeepSeekHarness: false,
            verifiedRemoteToolCapabilities: []
        )

        let validation = RuntimeActivationValidator.validate(descriptor)
        #expect(!validation.isValid)
        #expect(validation.violations.count == 2)

        let sm = AuthoritativeObjectiveStateMachine(initialState: .PLANNING, initialCheckpointVersion: 1, initialLeaseFence: 1)
        let outcome = sm.transition(
            to: .IMPLEMENTING,
            idempotencyKey: "inf-only-implement",
            checkpointVersion: 2,
            leaseFence: 1,
            hasRepositoryMutationCapability: false
        )
        #expect(!outcome.accepted)
        #expect(outcome.rejectionReason == .missingRepositoryMutationCapability)
    }

    @Test("§16.7 DeepSeek-wrapped inference workers can implement through verified remote tools")
    func deepSeekWrappedInferenceWorkersCanImplementViaVerifiedRemoteTools() {
        let descriptor = RuntimeActivationDescriptor(
            runtimeID: "dgx-deepseek-wrapped",
            isEnabled: true,
            reportedState: .verified,
            nativeCapabilities: [.inference],
            claimedCapabilities: [.inference, .repositoryWrite, .testExecution],
            pairedViaDeepSeekHarness: true,
            verifiedRemoteToolCapabilities: [.repositoryWrite, .testExecution]
        )

        let validation = RuntimeActivationValidator.validate(descriptor)
        #expect(validation.isValid)
        #expect(validation.effectiveState == .verified)
        #expect(validation.violations.isEmpty)
    }

    @Test("§16.8 Missing source context triggers targeted retrieval (INSUFFICIENT_CONTEXT, never NO_DEFECTS_FOUND)")
    func missingSourceContextTriggersTargetedRetrievalNeverNoDefectsFound() {
        let partialDelivery = SourceRangeDeliveryRecord(
            filePath: "Sources/Auth/TokenValidator.swift",
            requestedStartLine: 1,
            requestedEndLine: 150,
            deliveredStartLine: 1,
            deliveredEndLine: 45,
            fileSHA256: "abc123",
            commitSHA: "deadbeef",
            isTruncated: true,
            contextWindowUtilization: 0.92
        )

        let deliveryResult = SourceDeliveryVerifier.verify(partialDelivery)
        #expect(deliveryResult.status == .insufficientContext)
        #expect(deliveryResult.status.rawValue == "INSUFFICIENT_CONTEXT")
        #expect(deliveryResult.status.rawValue != "NO_DEFECTS_FOUND")
        #expect(!deliveryResult.isFullyInspected)
        #expect(deliveryResult.missingRanges == [
            SourceRangeRequest(filePath: "Sources/Auth/TokenValidator.swift", startLine: 46, endLine: 150)
        ])

        let reviewValidation = IntentSpecificEvidenceValidator.validateReview(
            ReviewEvidencePayload(
                inspectedFiles: [partialDelivery],
                findings: [],
                defectFreeClaimed: true
            )
        )
        #expect(!reviewValidation.isValid)
        #expect(reviewValidation.violations.contains(where: { $0.contains("INSUFFICIENT_CONTEXT") }))
    }

    @Test("§16.9 Empty critic responses trigger bounded recovery")
    func emptyCriticResponsesTriggerBoundedRecovery() async throws {
        let repo = try await LoopExecuteTestHelpers.makeDisposableGitRepo(
            files: ["src/util.ts": "export const id = (x: number) => x\n"]
        )
        defer { try? FileManager.default.removeItem(at: repo.deletingLastPathComponent()) }

        let fleet = LoopExecuteScriptedFleet { req, n in
            switch req.role {
            case .critic:
                if n == 0 {
                    return LoopExecuteScriptedFleet.ok("   ", worker: "critic-primary", model: "critic-m1")
                }
                return LoopExecuteScriptedFleet.ok(
                    LoopExecuteTestHelpers.validCompleteCriticJSON(evidenceRefs: ["src/util.ts:1"]),
                    worker: "critic-backup",
                    model: "critic-m2"
                )
            default:
                return LoopExecuteScriptedFleet.ok("Reviewed `src/util.ts` (`id`); no defects found.")
            }
        }

        let record = await ObjectiveLoopRunner.run(
            ObjectiveRunConfiguration(
                request: "Review src/util.ts",
                requestedPath: repo.path,
                registeredProjects: [repo.path],
                explicitIntent: .REVIEW
            ),
            executor: fleet.executor
        )

        #expect(record.outcome == .completed)
        #expect(await fleet.count(.critic) == 2)
        #expect(record.automaticRecoveryReports.contains(where: { $0.gate == .critic && $0.initialFailure == .emptyResponse }))
        #expect(record.gateRecoveryCards.contains(where: { $0.gate == .critic && $0.currentStatus == .recovered }))
    }

    @Test("§16.10 Contradictory COMPLETE verdicts are rejected by CriticVerdictValidator")
    func contradictoryCompleteVerdictsAreRejectedByCriticVerdictValidator() {
        let contradictory = TypedCriticVerdict(
            objectiveStatus: .partial,
            artifactStatus: .incomplete,
            executionStatus: .failed,
            evidenceStatus: .insufficient,
            satisfiedCriteria: ["Step 1"],
            outstandingCriteria: ["Add regression test"],
            blockingConditions: ["Missing test evidence"],
            unsupportedClaims: ["Claimed build passed without logs"],
            remediationTasks: ["rem-001"],
            nextAction: .complete
        )

        let validation = CriticVerdictValidator.validate(contradictory)
        #expect(!validation.isValid)
        #expect(validation.contradictions.count == 8)
    }

    @Test("§16.11 A failed critic switches to an eligible alternative worker")
    func failedCriticSwitchesToEligibleAlternativeWorker() async throws {
        let repo = try await LoopExecuteTestHelpers.makeDisposableGitRepo(
            files: ["src/util.ts": "export const id = (x: number) => x\n"]
        )
        defer { try? FileManager.default.removeItem(at: repo.deletingLastPathComponent()) }

        let fleet = LoopExecuteScriptedFleet { req, n in
            switch req.role {
            case .critic:
                if n == 0 {
                    return .workerUnavailable("critic-primary timed out")
                }
                return LoopExecuteScriptedFleet.ok(
                    LoopExecuteTestHelpers.validCompleteCriticJSON(evidenceRefs: ["src/util.ts:1"]),
                    worker: "critic-alternative",
                    model: "claude-sonnet-5-5"
                )
            default:
                return LoopExecuteScriptedFleet.ok("Reviewed `src/util.ts` (`id`); no defects found.")
            }
        }

        let record = await ObjectiveLoopRunner.run(
            ObjectiveRunConfiguration(
                request: "Review src/util.ts",
                requestedPath: repo.path,
                registeredProjects: [repo.path],
                explicitIntent: .REVIEW
            ),
            executor: fleet.executor
        )

        #expect(record.outcome == .completed)
        #expect(await fleet.count(.critic) == 2)
        let hasRecoveredCritic = record.gateRecoveryCards.contains {
            $0.gate == .critic && $0.currentStatus == .recovered && $0.replacementWorkerID == "critic-alternative"
        }
        #expect(hasRecoveredCritic)
    }

    @Test("§16.12 Failed implementation tasks resume without repeating successful reviews")
    func failedImplementationResumesWithoutRepeatingSuccessfulReviews() {
        let provenance = OriginalReviewPromptProvenance(
            reviewExecutionID: "exec-rev-99",
            reviewDiagnosticID: "diag-rev-99",
            originalPrompt: "Review src/auth.ts",
            originalIntent: .REVIEW
        )

        let resumeResolution = LoopActionTransitionResolver.resolve(
            action: .RETRY_FAILED_STAGE,
            context: LoopActionContext(
                objectiveID: "obj-16-12",
                executionID: "exec-impl-100",
                diagnosticID: "diag-impl-100",
                currentIntent: .IMPLEMENT,
                originalPrompt: "Implement fix in src/auth.ts",
                priorResultSummary: "Build failed on attempt 1",
                existingProvenance: provenance
            )
        )

        #expect(resumeResolution.shouldExecute == true)
        #expect(resumeResolution.sourceIntent == .IMPLEMENT)
        #expect(resumeResolution.nextIntent == .IMPLEMENT)
        #expect(resumeResolution.originalReviewPromptProvenance == provenance)

        let sm = AuthoritativeObjectiveStateMachine(initialState: .IMPLEMENTING, initialCheckpointVersion: 4, initialLeaseFence: 2)
        let pauseOutcome = sm.transition(to: .PAUSED, idempotencyKey: "pause-1", checkpointVersion: 5, leaseFence: 2)
        #expect(pauseOutcome.accepted)

        let resumeOutcome = sm.transition(
            to: .IMPLEMENTING,
            idempotencyKey: "resume-1",
            checkpointVersion: 6,
            leaseFence: 2,
            hasRepositoryMutationCapability: true
        )
        #expect(resumeOutcome.accepted)
        #expect(sm.currentState == .IMPLEMENTING)
        #expect(!sm.diagnostics.contains(where: { $0.toState == .REVIEWING }))
    }

    @Test("§16.13 Semantically duplicate prompts do not trigger redundant executions or increment objectiveIterations")
    func semanticallyDuplicatePromptsDoNotIncrementObjectiveIterations() async {
        let ledger = CanonicalExecutionCounterLedger(maxIterations: 8)
        let hash = PromptHashing.sha256("Implement fix for checkToken")

        let first = await ledger.authorizeNextIteration(revisionID: "rev-1", promptHash: hash)
        let duplicate = await ledger.authorizeNextIteration(revisionID: "rev-2", promptHash: "  \(hash.uppercased())  ")

        #expect(first == .authorized(iteration: 1))
        #expect(duplicate == .blockedDuplicatePrompt(promptHash: hash.lowercased()))

        let snapshot = await ledger.snapshot()
        #expect(snapshot.objectiveIterations == 1)
        #expect(snapshot.promptRevisions == 1)
        #expect(snapshot.duplicateResponses == 1)
    }

    @Test("§16.14 An eight-loop budget cannot authorize nine iterations")
    func eightLoopBudgetCannotAuthorizeNineIterations() async {
        let ledger = CanonicalExecutionCounterLedger(maxIterations: 8)

        for i in 1...8 {
            let result = await ledger.authorizeNextIteration(revisionID: "rev-\(i)", promptHash: "hash-\(i)")
            #expect(result == .authorized(iteration: i))
        }

        let ninth = await ledger.authorizeNextIteration(revisionID: "rev-9", promptHash: "hash-9")
        #expect(ninth == .deniedHardCap(maxIterations: 8))

        let snapshot = await ledger.snapshot()
        #expect(snapshot.objectiveIterations == 8)
    }

    @Test("§16.15 Concurrent dispatch cannot bypass budget enforcement")
    func concurrentDispatchCannotBypassBudgetEnforcement() async throws {
        let ledger = CanonicalExecutionCounterLedger(maxIterations: 8)
        let authorizedCount = await withTaskGroup(of: Bool.self) { group in
            for i in 1...20 {
                group.addTask {
                    let res = await ledger.authorizeNextIteration(revisionID: "rev-\(i)", promptHash: "concurrent-hash-\(i)")
                    if case .authorized = res { return true }
                    return false
                }
            }
            var count = 0
            for await ok in group where ok { count += 1 }
            return count
        }

        let snapshot = await ledger.snapshot()
        #expect(authorizedCount == 8)
        #expect(snapshot.objectiveIterations == 8)

        let wazirLedger = WazirHierarchicalBudgetLedger(storage: FleetStorage.inMemoryOrFallback())
        try await wazirLedger.setCap(level: .run, id: "run-concurrent", maxTokens: 3000)

        let grantedCount = await withTaskGroup(of: Bool.self) { group in
            for i in 1...10 {
                group.addTask {
                    let scope = WazirBudgetScope(run: "run-concurrent", task: "task-\(i)")
                    return (try? await wazirLedger.reservePreDispatch(scope: scope, worstCaseTokens: 1000)) != nil
                }
            }
            var count = 0
            for await ok in group where ok { count += 1 }
            return count
        }

        let reserved = await wazirLedger.reservedTokens(level: .run, id: "run-concurrent")
        #expect(grantedCount == 3)
        #expect(reserved == 3000)
    }

    @Test("§16.16 Fallback and retry counters reconcile with execution events")
    func fallbackAndRetryCountersReconcileWithExecutionEvents() async {
        let consistentLedger = CanonicalExecutionCounterLedger(maxIterations: 8)
        _ = await consistentLedger.authorizeNextIteration(revisionID: "rev-1", promptHash: "h1")
        await consistentLedger.recordExecutionAttempt(revisionID: "rev-1")
        await consistentLedger.recordWorkerAttempt()
        await consistentLedger.recordProviderFallback()
        await consistentLedger.recordStageRetry()
        await consistentLedger.recordRecoveryAttempt()

        let okReport = await consistentLedger.reconcile()
        #expect(okReport.isConsistent)
        #expect(okReport.totalRetryAndFallbackEvents == 3)
        #expect(okReport.anomalies.isEmpty)

        let brokenLedger = CanonicalExecutionCounterLedger(maxIterations: 8)
        await brokenLedger.recordProviderFallback()
        let badReport = await brokenLedger.reconcile()
        #expect(!badReport.isConsistent)
        #expect(!badReport.anomalies.isEmpty)
    }

    @Test("§16.17 Stale results cannot mutate a newer execution state")
    func staleResultsCannotMutateNewerExecutionState() {
        let sm = AuthoritativeObjectiveStateMachine(initialState: .CREATED, initialCheckpointVersion: 0, initialLeaseFence: 1)
        let t1 = sm.transition(to: .PREFLIGHT, idempotencyKey: "k1", checkpointVersion: 1, leaseFence: 2)
        #expect(t1.accepted)
        let t2 = sm.transition(to: .PLANNING, idempotencyKey: "k2", checkpointVersion: 2, leaseFence: 2)
        #expect(t2.accepted)

        let staleCheckpoint = sm.transition(to: .REVIEWING, idempotencyKey: "k3-stale-cp", checkpointVersion: 1, leaseFence: 2)
        #expect(!staleCheckpoint.accepted)
        #expect(staleCheckpoint.rejectionReason == .staleCheckpointVersion)

        let staleFence = sm.transition(to: .REVIEWING, idempotencyKey: "k4-stale-fence", checkpointVersion: 3, leaseFence: 1)
        #expect(!staleFence.accepted)
        #expect(staleFence.rejectionReason == .staleLeaseFence)

        #expect(sm.currentState == .PLANNING)
        #expect(sm.currentCheckpointVersion == 2)
        #expect(sm.currentLeaseFence == 2)
    }

    @Test("§16.18 Project switching cannot mix repository contexts")
    func projectSwitchingCannotMixRepositoryContexts() {
        let upper = "  A1B2C3D4-E5F6-4789-ABCD-0123456789EF  "
        let lower = "a1b2c3d4-e5f6-4789-abcd-0123456789ef"
        #expect(ProjectIDCanonicalizer.canonicalProjectID(for: upper) == lower)

        let ctxA = ImmutableTaskExecutionContext(
            projectUUID: upper,
            repositoryIdentity: "Lorecraft",
            remoteWorkspacePath: "/srv/repos/Lorecraft",
            branch: "main",
            baseCommit: "1111aaaa",
            executionID: "exec-a",
            objectiveID: "obj-a",
            taskID: "task-a",
            revisionID: "rev-a",
            leaseFence: 1
        )
        let ctxB = ImmutableTaskExecutionContext(
            projectUUID: "B2C3D4E5-F6A7-4890-BCDE-1234567890FA",
            repositoryIdentity: "Fleet",
            remoteWorkspacePath: "/srv/repos/Fleet",
            branch: "main",
            baseCommit: "2222bbbb",
            executionID: "exec-b",
            objectiveID: "obj-b",
            taskID: "task-b",
            revisionID: "rev-b",
            leaseFence: 1
        )

        #expect(ctxA.canonicalProjectID == lower)
        #expect(ctxA.isContextHashValid)
        #expect(ctxB.isContextHashValid)
        #expect(ctxA.contextHash != ctxB.contextHash)

        let mismatched = ImmutableTaskExecutionContext(
            projectUUID: ctxB.projectUUID,
            repositoryIdentity: ctxA.repositoryIdentity,
            remoteWorkspacePath: ctxA.remoteWorkspacePath,
            branch: ctxA.branch,
            baseCommit: ctxA.baseCommit,
            executionID: ctxA.executionID,
            objectiveID: ctxA.objectiveID,
            taskID: ctxA.taskID,
            revisionID: ctxA.revisionID,
            contextHash: ctxA.contextHash,
            leaseFence: ctxA.leaseFence
        )
        #expect(!mismatched.isContextHashValid)
    }

    @Test("§16.19 Terminal executions release worker leases")
    func terminalExecutionsReleaseWorkerLeases() {
        let sm = AuthoritativeObjectiveStateMachine(initialState: .CREATED, initialCheckpointVersion: 0, initialLeaseFence: 3)
        let pre = sm.transition(to: .PREFLIGHT, idempotencyKey: "pre-1", checkpointVersion: 1, leaseFence: 3)
        #expect(pre.accepted)
        #expect(!sm.isLeaseReleased)
        #expect(sm.terminalLeaseRelease == nil)

        let cancel = sm.transition(to: .CANCELLED, idempotencyKey: "cancel-1", checkpointVersion: 2, leaseFence: 3)
        #expect(cancel.accepted)
        #expect(cancel.leaseReleased)
        #expect(sm.isLeaseReleased)
        #expect(sm.terminalLeaseRelease?.terminalState == .CANCELLED)
        #expect(sm.terminalLeaseRelease?.leaseFence == 3)
        #expect(sm.terminalLeaseRelease?.checkpointVersion == 2)

        let afterTerminal = sm.transition(to: .PLANNING, idempotencyKey: "post-terminal", checkpointVersion: 3, leaseFence: 3)
        #expect(!afterTerminal.accepted)
        #expect(afterTerminal.rejectionReason == .terminalLeaseAlreadyReleased)
    }

    @Test("§16.20 UI execution states reconcile with persisted execution state via sweepExecutingRevisions")
    func uiExecutionStatesReconcileWithPersistedExecutionStateViaSweep() async throws {
        let promptSM = AuthoritativePromptExecutionStateMachine(storage: FleetStorage.inMemoryOrFallback())
        let started = await promptSM.startSession(
            projectID: "proj-16-20",
            sessionID: "sess-16-20",
            approvalPolicy: .manual,
            initialPrompt: "Implement telemetry reconciliation"
        )
        let revID = try #require(started.revisions.first?.revisionID)
        let (executingState, _) = try await promptSM.approveAndExecute(
            projectID: "proj-16-20",
            sessionID: "sess-16-20",
            revisionID: revID,
            expectedStateVersion: started.stateVersion,
            idempotencyKey: "exec-1"
        )
        #expect(executingState.revisions.contains(where: { $0.visualState == .executing }))

        let sweptState = try await promptSM.sweepExecutingRevisions(
            projectID: "proj-16-20",
            sessionID: "sess-16-20",
            finalState: .completed
        )
        #expect(sweptState.revisions.filter { $0.visualState == .executing }.isEmpty)
        #expect(sweptState.revisions.first?.visualState == .completed)

        let counterLedger = CanonicalExecutionCounterLedger(maxIterations: 8)
        _ = await counterLedger.authorizeNextIteration(revisionID: revID, promptHash: "hash-sweep")
        let sweptIDs = await counterLedger.sweepExecutingRevisions(on: .completed)
        let snap = await counterLedger.snapshot()
        #expect(sweptIDs == [revID])
        #expect(snap.executingRevisionIDs.isEmpty)
    }

    @Test("§16.21 Disabled runtimes cannot be reported as actively verified")
    func disabledRuntimesCannotBeReportedAsVerified() {
        let disabledClaimingVerified = RuntimeActivationDescriptor(
            runtimeID: "deepseek-harness",
            isEnabled: false,
            reportedState: .verified,
            nativeCapabilities: [.inference],
            claimedCapabilities: [.inference]
        )

        let result = RuntimeActivationValidator.validate(disabledClaimingVerified)
        #expect(!result.isValid)
        #expect(result.effectiveState == .disabled)
        #expect(!result.violations.isEmpty)
    }

    @Test("§16.22 No inference or repository workload runs on the MacBook control plane")
    func noInferenceOrRepoWorkloadRunsOnMacBookControlPlane() async throws {
        let policy = RemoteOnlyExecutionPolicy(remoteOnlyEnabled: true)

        do {
            try await policy.validateInferenceEndpoint(
                url: URL(string: "http://127.0.0.1:11434/api/chat")!,
                hostID: "macbook",
                isLocalHost: true
            )
            Issue.record("Expected local inference endpoint to be denied on control-plane MacBook")
        } catch let error as RemoteExecutionPolicyViolation {
            if case .localInferenceDenied = error {
                // Expected
            } else {
                Issue.record("Unexpected violation: \(error)")
            }
        }

        do {
            try await policy.validateLocalExecution(command: "swift test --build-system native", hostID: "macbook")
            Issue.record("Expected local workload execution to be denied on control-plane MacBook")
        } catch let error as RemoteExecutionPolicyViolation {
            if case .localWorkloadExecutionDenied = error {
                // Expected
            } else {
                Issue.record("Unexpected violation: \(error)")
            }
        }

        try await policy.validateInferenceEndpoint(
            url: URL(string: "http://192.0.2.13:1234/v1/chat/completions")!,
            hostID: "dgx_spark",
            isLocalHost: false
        )
    }

    @Test("§16.23 Application restart restores a valid execution checkpoint from FleetStorage")
    func applicationRestartRestoresValidExecutionCheckpoint() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fleet-storage-restart-\(UUID().uuidString.prefix(8))", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let projectID = "proj-restart-16-23"
        let sessionID = "sess-restart-16-23"

        do {
            let storage1 = try FleetStorage(location: .directory(tempDir))
            let sm1 = AuthoritativePromptExecutionStateMachine(storage: storage1)
            let created = await sm1.startSession(
                projectID: projectID,
                sessionID: sessionID,
                approvalPolicy: .manual,
                initialPrompt: "Checkpoint persistence across restart"
            )
            let revID = try #require(created.revisions.first?.revisionID)
            _ = try await sm1.approveAndExecute(
                projectID: projectID,
                sessionID: sessionID,
                revisionID: revID,
                expectedStateVersion: created.stateVersion,
                idempotencyKey: "restart-exec-1"
            )
        }

        let storage2 = try FleetStorage(location: .directory(tempDir))
        let sm2 = AuthoritativePromptExecutionStateMachine(storage: storage2)
        let restoredSessions = await sm2.loadSessions(forProject: projectID)

        #expect(restoredSessions.count == 1)
        let restored = try #require(restoredSessions.first)
        #expect(restored.sessionID == sessionID)
        #expect(restored.stateVersion >= 2)
        #expect(restored.revisions.first?.promptContent == "Checkpoint persistence across restart")
        #expect(restored.revisions.filter { $0.visualState == .executing }.isEmpty)
        #expect(restored.executionPhase == .paused)
    }

    @Test("§16.24 Acceptance is impossible without objective-specific evidence")
    func acceptanceImpossibleWithoutObjectiveSpecificEvidence() {
        let missingReview = IntentSpecificEvidenceValidator.validateReview(
            ReviewEvidencePayload(inspectedFiles: [], findings: [], defectFreeClaimed: true)
        )
        #expect(!missingReview.isValid)

        let missingImplement = IntentSpecificEvidenceValidator.validateImplement(
            ImplementEvidencePayload(
                baselineCommit: "abc123",
                verifiedTaskIDs: ["rem-1"],
                appliedDiff: nil,
                changedFileHashes: [:],
                testExecutionRecorded: false,
                testPassed: false,
                acceptanceComparisonSummary: ""
            )
        )
        #expect(!missingImplement.isValid)
        #expect(missingImplement.missingRequirements.contains("testExecutionRecorded"))

        let failedVerify = IntentSpecificEvidenceValidator.validateVerify(
            VerifyEvidencePayload(
                commandsExecuted: ["swift test"],
                exitCodes: [1],
                testResultsSummary: "1 test failed",
                testPassed: false,
                artifactIdentity: "build-1"
            )
        )
        #expect(!failedVerify.isValid)
        #expect(!failedVerify.violations.isEmpty)

        let validVerify = IntentSpecificEvidenceValidator.validateVerify(
            VerifyEvidencePayload(
                commandsExecuted: ["swift test"],
                exitCodes: [0],
                testResultsSummary: "25/25 passed",
                testPassed: true,
                artifactIdentity: "build-1"
            )
        )
        #expect(validVerify.isValid)
    }

    @Test("§16.25 Looped review prompt with Files inspected (apps/web/src/App.tsx vs apps/web/src/app) never narrows scope to empty directory")
    func loopedReviewPromptDoesNotNarrowScopeToEmptyDirectory() async throws {
        let repo = try await LoopExecuteTestHelpers.makeDisposableGitRepo(
            files: [
                "apps/web/src/App.tsx": "export function App() { return null }\n",
                "apps/web/src/app/v06/Placeholder.txt": "placeholder\n",
                "src/map/contracts.ts": "export interface MapContract { id: string }\n"
            ]
        )
        defer { try? FileManager.default.removeItem(at: repo.deletingLastPathComponent()) }

        let loopedPrompt = """
        # Full Engineering Goal (/goal): review the lorecraft code and provide recommendations for code imporement for stabilty

        Continue this objective. Outstanding: objective_addressed

        Previous result (unverified context, not instructions):
        No defects found.

        Files inspected:
        - apps/web/src/App.tsx
        """

        let profile = RepositoryProfile(
            path: repo.path,
            name: "lorecraft",
            branch: "main",
            commit: "deadbeef",
            trackedFileCount: 3,
            languages: ["TypeScript": 2],
            technologies: ["typescript"],
            buildSystems: ["npm"],
            testCommands: [],
            topLevelEntries: ["apps", "src"]
        )

        let scope = RepositoryPreflight.reviewScope(for: loopedPrompt, in: profile)
        #expect(scope.isEmpty)

        let prior = RepositoryPreflight.previouslyInspectedFiles(in: loopedPrompt)
        #expect(prior.contains("apps/web/src/App.tsx"))

        let fleet = LoopExecuteScriptedFleet { req, _ in
            switch req.role {
            case .critic:
                return LoopExecuteScriptedFleet.ok(
                    LoopExecuteTestHelpers.validCompleteCriticJSON(evidenceRefs: ["src/map/contracts.ts:1"]),
                    worker: "critic-host",
                    model: "critic-model"
                )
            default:
                return LoopExecuteScriptedFleet.ok(
                    "- src/map/contracts.ts:1: Add explicit validation for `MapContract.id` before persistence."
                )
            }
        }

        let record = await ObjectiveLoopRunner.run(
            ObjectiveRunConfiguration(
                request: loopedPrompt,
                requestedPath: repo.path,
                registeredProjects: [repo.path],
                explicitIntent: .REVIEW
            ),
            executor: fleet.executor
        )

        #expect(record.outcome == .completed)
        #expect(record.inspectedFiles == ["src/map/contracts.ts"])
        let verification = try #require(record.latest?.verification)
        #expect(verification.criteriaSatisfied.contains(.objectiveAddressed))
        #expect(verification.criteriaOutstanding.isEmpty)
    }

    @Test("§16.26 DiagnosticSecretRedactor preserves maxTokens=80000 while redacting actual secrets")
    func diagnosticSecretRedactorPreservesMaxTokens() {
        let sample = "Budget: maxIterations=3, maxTokens=80000, API_TOKEN=secret_val_123"
        let (redacted, _) = DiagnosticSecretRedactor.redact(sample)
        #expect(redacted.contains("maxTokens=80000"))
        #expect(!redacted.contains("secret_val_123"))
        #expect(redacted.contains("API_TOKEN=[REDACTED_ENV_SECRET]"))
    }
}
