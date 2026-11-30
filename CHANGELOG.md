# Changelog

## [1.8.0] - 2026-11-29
### Added
- **Authoritative Objective State Machine & Typed Intents**: Added the deterministic 18-state `AuthoritativeObjectiveStateMachine` (`CREATED` through `COMPLETED`/`PAUSED`/`BLOCKED`/`FAILED`/`CANCELLED`) with idempotency, monotonic checkpoints, lease fencing, and terminal lease release, alongside `TypedExecutionIntent` (`REVIEW`, `PLAN`, `IMPLEMENT`, `VERIFY`, `REMEDIATE`, `OPTIMIZE`, `DOCUMENT`) and `ExplicitUIExecutionAction` (`Run`, `Loop Result to Prompt`, `Loop & Execute`, `Retry Failed Stage`, `Continue`, `Accept`).
- **Loop & Execute (`REVIEW → IMPLEMENT`) & Evidence Validation**: Added `StructuredRemediationTask` generation, `RecommendationFindingValidator`, `CanonicalExecutionCounterLedger`, and `IntentSpecificEvidenceValidator`.
- **CLI Intent & Action Flags**: Added `--intent` and `--action` flags to `fleet objective`.

## [1.7.0] - 2026-11-28
### Added
- **Comprehensive Execution Observability & Diagnostic Exports**: 1-click 25-section Markdown execution reports, compact failure diagnostics, per-node context menus, secret redaction (`DiagnosticSecretRedactor`), streaming ZIP diagnostic bundles, and deterministic contradiction detection (`ExecutionObservabilityAndExportEngine`).
- **Wazir & DeepSeek Meta-Harness Integration (`C01`–`C28`)**: Unified authority bridge, runtime feature flags (`FleetFeatureFlags`) with locked remote-only execution policy, FOQI §18 scoring, FleetBench experiment specs, and hierarchical budgets.

## [1.6.1] - 2026-11-28
### Fixed
- **P0 Prompt Composer Duplicate-Key Crash**: Eliminated `Dictionary(uniqueKeysWithValues:)` runtime traps, extracted authoritative `AcceptanceGateValidator` enforcing the 7-rule collision and cross-project ownership policy, and fixed upstream gate parsing in `PromptArchitectEngine`.
- **Async Stale-Response Protection**: Added `PromptGenerationCorrelationID` (`projectID`, `runID`, `requestID`, `contextRevision`) to `PromptGenerationCoordinator` and `PromptComposerView` to cancel superseded tasks, reject stale/cross-project callbacks, and preserve unvalidated drafts gracefully.
- **Targeted Runtime Trap Audit**: Eliminated 4 verified force-unwrap traps in `MainActorPromptEvolutionCoordinator.swift`, `FlowView.swift`, and `PromptEvolutionAndLoopObservatoryEngine.swift`.

### Added
- **Crash Recovery & Diagnostic Journaling**: Added `PreCrashDiagnosticJournalEvent`, `SessionLifecycleMarker`, macOS `.ips`/`.crash` report collection, crash-loop detection, `RemoteJobExecutionRecord` reconciliation, and Master DB `/v1/crash/report` ingestion with retention pruning.
- **Quality Center Reliability & Stability Tab**: Exposed all 12 measured reliability metrics with denominators, observation periods, data sources, freshness, and crash fingerprint evidence links.

## [1.5.0] - 2026-11-28
### Added
- **10-Domain Product Quality Framework & Feature Maturity Registry (`M0`–`M5`)** in `ProductMaturityAndResilienceEngine.swift`, integrated into the unified **Quality** workspace.
- **Simplified 7-Workspace Navigation** (`Home`, `Flow`, `Quality`, `Learning`, `Git & Releases`, `Fleet Resources`, `Settings`) with progressive disclosure and **8 Unified Primary Actions** (`Run`, `Improve`, `Audit`, `Review`, `Commit`, `Merge`, `Launch`, `Release`).
- **Privacy-Preserving User Behavioral Learning** (`UserBehavioralLearningStore`) with 5 governance modes (defaulting to `Observe Only`), secret redaction, project isolation, and Export/Reset/Delete controls.
- **Graceful Startup, Crash Self-Healing & Performance Benchmarks** (`StartupAndCrashResilienceEngine`, `PerformanceBenchmarkSuite`).
- **Unified Project Launch & Pre-Commit Safety Inspector** (`UnifiedOperationsCoordinator`).
- **Fleet Brand Identity & Native macOS App Icon** (`Resources/Brand/`, `Resources/AppIcon.icns`).
- **Repository Documentation**: Added `AGENTS.md`, `CONTRIBUTING.md`, `SECURITY.md`, and `CHANGELOG.md`.

### Fixed
- **Persistent Control-Plane Storage (`ARCH-P0-001`)**: `FleetStore` now injects disk-backed `FleetStorage` (`defaultDirectory`) into `ControlPlaneRuntime` and `GitOperationsCoordinator`.

## [1.4.0] - 2026-11-28
- Added 1-Click Project Architecture Audit (`ArchitectureAuditEngine`, 34 deliverables), Quality & Generic Assurance Audits, Adaptive 5-Tier Critique Cascade, and Stationary Completed-Stage Satellites.

## [1.3.1] - 2026-11-28
- P0 Hotfix: Eliminated `PromptComposerView` duplicate-key `SIGTRAP` crash, added deterministic `reconcileAcceptanceGates`, request-correlated async state, and `PromptSessionRecoveryStore`.

## [1.3.0] - 2026-11-28
- Codex-Primary Prompt Studio, `RunningFunctionProgressQuantifier`, and Hugging Face / Unsloth integration.
