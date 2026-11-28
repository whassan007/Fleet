# Fleet Release Notes

## v1.6.0 (2026-11-28) — Outcome-Driven Quality System, Persistent Learning & UX Review

- **Branch / Tag**: `main` (`v1.6.0`).
- **Outcome-Driven Quality System & Quality Command Center (`QualityCommandCenterView`, `OutcomeDrivenQualityEngine`)**:
  - Added `QualityCommandCenterView`, `OutcomeDrivenQualityEngine`, `ProductMaturityAndResilienceEngine`, and `RepositoryContextAndReviewIntegrityEngine` with full test coverage in `OutcomeDrivenQualitySystemTests`.
- **Persistent Learning & Global Intelligence (`PersistentLearningAndGlobalIntelligenceEngine`)**:
  - Added cross-session persistent learning and global intelligence routing with tests in `PersistentLearningAndGlobalIntelligenceTests`.
- **Solo-Operator UX Review & Prompt Studio / Settings Refinements**:
  - Documented solo-operator UX review in `docs/UX_REVIEW_SOLO_OPERATOR.md` and synchronized `FleetStore`, `PromptComposerWindow`, `SettingsView`, and audit reports.

---

## v1.4.0 (2026-11-28) — Architecture & Quality Audits, Redesigned Prompt Studio, Adaptive Critique Cascade & Stationary Satellites

- **Branch / Tag**: `main` (`v1.4.0`), build `6`.
- **1-Click Project Architecture Audit (`ArchitectureAuditEngine`)**:
  - Added **Audit Architecture** buttons in the project header bar, AI Prompt Studio, and Flow bottom bar, generating the 28-section `/goal` audit prompt and all 34 deliverables in `reports/architecture-audit/latest/` alongside an interactive `ArchitectureAuditSheetView`.
- **Comprehensive Quality & Generic Assurance Audits (`ComprehensiveQualityAuditEngine`, `GenericAuditAndAssuranceEngine`)**:
  - Added evidence-backed quality scoring, hardware capacity discovery, remediation backlog, and HTML dashboard in `reports/quality-audit/latest/`.
- **AI Prompt Architect Studio & Acceptance Gate Reconciliation (`v1.3.1` Hotfix Included)**:
  - Dark-theme Prompt Studio (`PromptComposerWindow`), live progress/duration/ETA indicators, request-correlated async coordinator (`PromptGenerationCoordinator`), `PromptSessionRecoveryStore`, and deterministic `reconcileAcceptanceGates` eliminating the `Dictionary(uniqueKeysWithValues:)` crash.
  - Hardened all remaining `Dictionary(uniqueKeysWithValues:)` and `try! FleetStorage(location: .inMemory)` sites across `FleetCore`.
- **Stationary Completed-Stage Satellites & Flow Telemetry (`FlowCanvas`, `FlowView`, `LiveAgentRun`)**:
  - Satellite subagents and liquid waves stop moving when a stage is completed (`FlowStatus.isCompleted`), with per-node duration and operator acceptance badges.
- **Adaptive 5-Tier Multi-Model Critique Cascade, Qwen Meta-Orchestration Gateway, Autonomous Learning & Provider Reliability**:
  - Added `AdaptiveCritiqueCascadeEngine`, `QwenMetaOrchestrationGateway`, `AutonomousLearningSystem`, and `AntigravityAdapterAndProviderReliability`.

---

## v1.3.0 (2026-11-28) — Codex-Primary Prompt Studio, Running Function Progress Quantifier & Hugging Face / Unsloth Integration

- **Branch / Tag**: `main` (`v1.3.0`).
- **Codex-Primary Craft with AI (`PromptComposerWindow` & `PromptArchitectEngine`)**:
  - Prioritizes OpenAI Codex (`gpt-6-astra`) as the primary prompt-crafting engine with read-only ephemeral execution (`exec --skip-git-repo-check --ephemeral -s read-only --color never -m <model> [-C <repo>]`), automatic pre-fill from active prompt, and priority ranking across cloud & local sources.
- **Running Function Progress Quantifier (`RunningFunctionProgressQuantifier`)**:
  - Unified progress quantification across Flow, LiveAgentRun, ActivityView, MenuBarView, and ControlPlaneRuntime.
- **Hugging Face Hub & Unsloth Integration (`HuggingFaceAndUnslothEngine`)**:
  - Added Hugging Face & Unsloth fine-tuning/export integration and auto-run defaults.

---

## v1.2.0 (2026-11-28) — Fleet Meta-Orchestration, Operating Modes & Continuous Self-Improvement

- **Branch / Tag**: `main` (`v1.2.0`).
- **Mission Lifecycle, 8 Operating Modes & Governance**:
  - `MissionManager` with 16 lifecycle states, `FleetStorage` persistence, crash recovery, and idempotency keys.
  - `OperatingModeRegistry` with versioned contracts for `/plan`, `/execute`, `/audit`, `/optimize`, `/goal`, `/learn`, `/experiment`, and `/monitor`, enforcing source-modification boundaries and duplicate/recursion guards.
  - `MissionConfiguration` YAML parser/serializer with server-side validation and `GovernanceEngine` (`A0`–`A5` effective authority intersection, credential redaction, prompt-injection sanitization, worker quarantine, emergency stop, SHA-256 hash-chained audit trail).
- **10 Composable Orchestration Patterns & Auto-Selector**:
  - `PatternRegistry` & `ComposableWorkflowGraph` supporting nested sub-workflows, `BoundedLoopConstruct` loops, cycle rejection on ordinary DAG edges, JSON import/export, and `MetaPatternSelector` across 10 workload heuristics.
- **L1/L2/L3 Continuous Self-Improvement & Constrained Model Routing**:
  - `WorkProductImprovementEngine` (L1 best-candidate retention & lineage), `OrchestrationImprovementEngine` (L2 token/agent inflation rejection), `PersistentLearningRegistry` (L3 10-stage policy promotion lifecycle), `ImprovementStrategySelector` (12 strategies), and 11 termination conditions.
  - `ModelCapabilityRegistry` (21-dimension observations, 17 task categories, low-confidence/unknown heatmap state) and `ConstrainedModelRouter` (8 objective profiles + controlled exploration).
- **Visual Telemetry, 10 Mandatory Demos (A–J), Studio & 12 Workspaces**:
  - `MissionOperationalTelemetryBuilder` (16 telemetry-backed visual artifacts) and `MetaOrchestrationDemoRunner` (Demos A–J).
  - 12-interface `ExtensionSDK` + `GenericDomainReferenceExtension`, upgraded 5-region `VisualOrchestrationStudioView`, and 12 consolidated Control Plane workspaces in `FleetWorkspaces`.
- **Verification**: All 130 tests in 14 suites passing (`MetaOrchestrationAcceptanceTests`, `FaultTolerantOrchestrationTests`, `GitOperationsAcceptanceTests`, `FleetCoreAcceptanceTests`, `FleetCoreV2IntegrationTests`).

---

## v1.1.0 (2026-11-28) — Git Operations & Intelligent Repository Reconciliation Workbench

- **Branch / Tag**: `main` (`v1.1.0`), integrating `release/fleet-core-1.0.0-rc1`.
- **Git Operations & Repository Reconciliation Workbench**:
  - **Unified Git Operational Ontology**: 27 versioned entity types and typed relationships distinguishing authoritative Git facts (`git_authoritative`), runtime observations (`runtime_observed`), and AI semantic hypotheses (`ai_inferred`).
  - **Repository Discovery & Topology**: Multi-repository discovery (`git-subtree-dir:` trailers, `.gitmodules`, `UPSTREAM_SYNC.json`, worktrees, branches), paginated Commit DAG, 5 topology layouts, and bidirectional subtree synchronization previews.
  - **3-Level Conflict Intelligence**: Level 1 native `git merge-tree --write-tree` textual conflicts, Level 2 structural/dependency/database-migration/symbol collisions, Level 3 semantic hypotheses & static security/secret scans, plus conflict heatmaps and 3-way diffs.
  - **Reconciliation Strategy Engine**: 14 strategies with topological dependency sorting, cycle detection, and bounded alternative generation.
  - **Durable State Machine & Isolated Simulation**: 19-state machine persisted in `FleetStorage` (SQLite3 WAL), target-pin drift (`STALE`) detection, worktree mutation locks, disposable isolated worktree simulation, 8-dimension evaluation rubric with hard gates, auditable `git revert` checkpoints, and continuous learning capability profiles.
  - **GitHub & Governance**: Idempotent webhook ingestion, secret redaction, prompt-injection quarantine, least-privilege permissions, SHA-256 hash-chained audit trail, and PR draft builder.
  - **Visual Artefact Registry & Workbench UI**: 13 artefact types (HTML/JSON/SVG/PNG/Markdown) and top-level **Git Operations** workspace with 13 sections, 3-panel drag-and-drop Reconciliation Canvas, and `/git status` & `/git benchmark` CLI commands.
  - **Verification**: 20/20 acceptance scenarios verified against disposable Git repositories (`reports/git-operations/latest/index.html`).
- **Meta-Orchestration & Fault-Tolerant Recovery**:
  - Added deterministic `RecoverySupervisorEngine`, failure ontology & circuit breakers, durable execution state machine, and `MetaOrchestration` pattern/learning/telemetry engines.

---

# Fleet Core 1.0.0-rc1 Release Notes

- **Branch**: `release/fleet-core-1.0.0-rc1` (not merged to `main` pending explicit authorization).
- **New Capabilities**:
  - Distributed Execution Engine with `vllm` & `openaiCompatible` support, `ResourceAwareScheduler`, and `ExecutionReplayEngine`.
  - Meta-Orchestration Engine with 13 topologies and `DecisionJournal`.
  - Continuous Improvement Loop Engine with regression rejection and best-candidate retention.
  - Evaluation & Quality Engine separating `ExecutionOutcome` from `ValidationState`.
  - Domain-agnostic Ontology, Policy, Workflow, Project Intelligence, and Execution Intelligence registries.
  - Extension SDK with two synthetic reference extensions (`SyntheticRoboticsExtension`, `SyntheticDataEngineeringExtension`).
  - `FleetCLI` (`fleet`) supporting all 16 slash commands (`/goal` .. `/history`) in human and `--json` modes.
