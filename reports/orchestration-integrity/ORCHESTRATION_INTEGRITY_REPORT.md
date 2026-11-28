# Fleet Orchestration Integrity, Configuration Reliability & Pipeline Remediation Report

**Principle:** No evidence, no verified finding.

## 1. Executive Summary
Fleet's orchestration, invocation, repository grounding, evidence verification, progress reporting, report aggregation, and learning pipelines have been repaired and verified across **322 deterministic tests in 33 suites** (all passing) plus **2 live Qwen HTTP + Qwen Code CLI v0.25.3 integration tests** (both passing).

## 2. Root-Cause Register (Incidents A–G & Pipeline Review Sections 1–13)
1. **Incident A (`agy --model gemini-4-argon-high --effort medium`)**:
   - Origin: `~/.gemini/config/fleet-orchestration.json:220,228` and `Sources/FleetCore/CloudServices/CloudServiceBudgetEngine.swift:443,455` select `gemini-4-argon-high` (embedded `-high` reasoning effort), while `Sources/Fleet/Flow/LiveAgentRun.swift:713` hardcoded `requestedEffort: "medium"` and `LiveAgentRun.swift:753` formatted non-zero CLI exits with `"with no output"`, triggering `.emptyResponse` in `Sources/FleetCore/Resilience/FailureOntologyAndCircuitBreaker.swift:243`.
   - Fix: `ProviderAwareInvocationValidator.validateAndBuild`, `CanonicalProviderInvocationBuilder`, `LiveAgentRun.swift`, and `FailureOntologyAndCircuitBreaker.swift` now strip conflicting `--effort` before launch while preserving `gemini-4-argon-high`, classify non-zero CLI exits as `.subprocessTerminated` / `.invalidModelConfiguration` (never `.emptyResponse`), and separate target-repo `GEMINI.md`/`AGENTS.md` from provider CLI flags.
2. **Incident B (`packages/core`, `packages/contracts`, `packages/platform-contracts`)**:
   - Fix: `IntegrityRepositoryDiscoveryService` runs deterministic Git/filesystem discovery (`git rev-parse`, `git status --porcelain`, `git ls-files`, `git ls-tree`) and `IntegrityGroundedPlanner.validateAndGroundTasks` triggers `REPLANNING` when planner paths do not exist in the target repository, re-grounding tasks in actual discovered files without recommending package creation.
3. **Incidents C, D, E, F, G**:
   - **Framework grounding (C)**: Manifest-only framework detection (`Package.swift`, `package.json`, `tauri.conf.json`, `Cargo.toml`, `build.gradle*`) detects **Tauri** and **Vite** in Lorecraft instead of falsely inferring Electron or Next.js from directory names.
   - **CI workflow auditing (D)**: `CIWorkflowAuditEngine.audit` distinguishes repository-root `.github/workflows/*.yml` from nested workflow paths and rejects nonexistent `apps/*/.github/workflows/*.yml` references.
   - **Documentation classification (E)**: `DocumentationPurposeClassifier` classifies `GEMINI.md`, `AGENTS.md`, and `CLAUDE.md` as `.codingAgentInstructions` (`requiresAppRuntimeIntegration = false`).
   - **Transparent quality scoring (F)**: `TransparentQualityScoringEngine` rejects ungrounded LLM percentages (e.g. `"Overall Consistency Score: 70%"`) and requires rubric denominators without dropping blocked checks.
   - **Idempotent report deduplication (G)**: `IdempotentReportAggregatorAndDeduplicator` deduplicates replayed completion events, stream snapshots, and repeated `## ` report sections.
4. **Pipeline Review Remediations (Sections 2–13)**:
   - **Progress & ETA consistency (Section 7)**: `FlowStatus.isTerminalSuccess` and `FlowStatus.isTerminal` in `FlowCanvas.swift`, `LiveAgentRun.progressQuantification`, and `FlowView.runControls` now treat `.learned`, `.evaluated`, `.verified`, and `.done` as terminal, eliminating the `13% / Done: 0/8 / ETA: 5 min` bug on completed runs.
   - **Per-Worker Evidence Gate & `partiallyVerified` (Sections 4–5)**: `PerWorkerEvidenceGate.evaluateWorkerOutput` filters generic checklists and contradicted claims before synthesis, and classifies untraced suspicious code (such as `API-001` in `functions/api/[[route]].ts` with `"I didn't trace whether api.handleRequest rejects these requests earlier"`) as `.partiallyVerified` with `requiredVerification` and `recommendedTest`.
   - **Capability-Aware Allocation & Adaptive Patterns (Sections 2, 3, 10)**: `CapabilityAwareModelAllocator` blocks `<= 4B` models (e.g. `llama3.2`) from multi-platform code reviews when `>= 9B` coding/reasoning models exist, and assigns a distinct fast Synthesizer so two sequential heavyweight Claude Opus calls do not dominate 72% of runtime. `AdaptiveExecutionPatternSelector` maps all 10 task categories to the simplest sufficient pattern.
   - **Outcome-Based Learning (Section 6)**: `OutcomeBasedWorkerLearningEvaluator` computes 9 evidence-backed metrics and withholds `.learned` status and credit from generic/unverified worker outputs.

## 3. Verification Results
- **Deterministic Suite**: `swift test --disable-sandbox --build-system native` — **322 tests in 33 suites passed** (0 failures), including `OrchestrationIntegrityRegressionTests` (Tests A–K, Phase 20 Fleet & Lorecraft E2E, and Review Sections 2–11 remediations) and `OrchestrationIntegrityAndLorecraftValidationTests`.
- **Live Qwen Suite**: `FLEET_LIVE_QWEN=1 ... swift test --disable-sandbox --build-system native --filter QwenLiveMetaOrchestrationTests` — **2 tests in 1 suite passed** (0 failures), proving live LM Studio Qwen HTTP planning (`isDeterministicFallback == false`, `evidenceClassification == .liveMeasured`) and live Qwen Code CLI v0.25.3 execution (`session_id`, `processIdentifier > 0`, `tokensMeasured == true`).
