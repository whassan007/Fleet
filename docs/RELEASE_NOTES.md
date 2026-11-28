# Fleet Release Notes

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
