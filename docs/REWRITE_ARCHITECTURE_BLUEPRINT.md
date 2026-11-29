# Fleet v2 Major Rewrite Architecture Blueprint & Subtraction Plan

## 1. Executive Summary & Rewrite Objectives
Fleet v1 grew organically to ~129,000 lines of Swift across `Sources/FleetCore/`, `Sources/Fleet/`, and `Sources/FleetCLI/`. While it has strong `Sendable` domain models, real SQLite3 WAL persistence (`FleetStorage`), Keychain credential isolation (`CredentialVault`), and path-traversal protection (`WorkspaceBoundaryValidator`), iterative layering created **competing authorities** across orchestration, scheduling, budgeting, persistence, and evaluation.

**Rewrite Goal**: Consolidate Fleet into a single-authority, modular control-plane architecture (~35k–45k LOC) where:
1. One authoritative state and persistence layer serves both the macOS SwiftUI app (`Fleet`) and headless CLI (`fleet`).
2. One resource, routing, and budget authority (`ResourceStateStore` + `CapacityScheduler` + `WazirRoutingPolicy` + `AuthoritativeBudgetLedger`) governs all local and remote worker dispatch.
3. All mutating agent executions run in isolated Git worktrees via `GitWorktreeCoordinator` and merge deterministically.
4. Evaluation and quality reporting rely exclusively on real build/test/static probes (`QualityAssessmentPipeline` + `RepositoryBuildTestProbe`), eliminating hardcoded scorecards and duplicate audit engines.

---

## 2. Verified Design Vulnerabilities in v1 (`V1`–`V7`)

| ID | Category | Severity | Root Cause & Source Evidence |
|---|---|---|---|
| **V1** | Persistence & Concurrency | **Critical** | `FleetStorage` (`Sources/FleetCore/Storage/FleetStorage.swift`) lacked `sqlite3_busy_timeout` for multi-process WAL contention; callers used `try? storage.save(...)`, silently dropping failed writes. Actors (`WazirAuthorityBridge`, `ResourceStateStore`, `ExecutionIntelligenceStore`) cached full tables in memory on `init()`. `FleetStore` and `ControlPlaneRuntime` instantiated duplicate `GitOperationsCoordinator` instances, and state was split across SQLite (`kv_records`), `ObjectiveLoopStore` JSON files, `MissionLedger` (`missions.json`), and `ConfigStore` (`hosts.json`). |
| **V2** | Split-Brain Authorities | **Critical** | Four competing machine/resource registries (`FleetStore.state.hosts`, `ResourceStateStore`, `PhysicalMachineRegistry`, and `WazirAuthorityBridge.authorizedRemoteWorkers`), four competing routers (`WorkerPool` in `FlowView.swift`, `CapacityScheduler`, `ConstrainedModelRouter`/`WorkloadFallbackChainEngine`, `MetaOrchestrationGateway`), four budget ledgers (`AuthoritativeBudgetLedger`, `WazirSessionBudgetState`, `ResourceAwareScheduler.budget`, `CloudServiceBudgetEngine`/`BusinessLedger`), and two unrelated `Mission` models (`Solo/Mission.swift` vs `MetaOrchestration/MissionAndModeRegistry.swift`). |
| **V3** | Git & Worktree Isolation | **High** | `LiveAgentRun` (`Sources/Fleet/Flow/LiveAgentRun.swift`) never invoked `GitWorktreeCoordinator` (`Sources/FleetCore/DistributedEngineering/GitWorktreeCoordinator.swift`); `FlowView.swift` passed `store.projectFolderPath` directly as `worktreePath`, allowing parallel CLI workers to race on the user's working tree. `observeWorkingTree` attributed pre-existing dirty files as agent evidence, and `quickMergeAllAndCommit` merged all `--no-merged` branches indiscriminately. |
| **V4** | Process & Network Security | **High** | `ProcessRunner` (`Sources/FleetCore/ProcessRunner.swift`) killed only the parent `pid` on timeout/cancellation, leaving grandchild processes orphaned. `ResourceHTTP.isPrivateHost` (`Sources/FleetCore/ResourceIntelligence/ProviderAdapter.swift`) allowed unencrypted HTTP bearer tokens for any dotless or `.local`/`.lan` hostname. `TailscaleWakeAuthenticationEngine.matchPeer` (`Sources/FleetCore/Probes.swift`) used fuzzy edit-distance matching for peer authorization. |
| **V5** | CLI & Policy Mismatch | **High** | `RunCommand` (`Sources/FleetCLI/RunCommand.swift`) and `ObjectiveCommand` (`Sources/FleetCLI/ObjectiveCommand.swift`) defaulted to `127.0.0.1` loopback URLs while enforcing `RemoteOnlyExecutionPolicy` (fixed in `fleet/orch-integrated` and this baseline). `WazirAuthorityBridge` fell back to synthetic `.tailnet.internal` URLs. |
| **V6** | Engine Sprawl & Hardcoded Audits | **Medium-High** | 14 overlapping evaluation/audit engines (>18k LOC). `ArchitectureAuditEngine` (`Sources/FleetCore/ProjectIntelligence/ArchitectureAuditEngine.swift`) returned hardcoded scores and Fleet-specific findings for any target path. 11 of 27 `FleetSlashCommand` cases in `ControlPlaneRuntime` fell through to a no-op `default:` branch. |
| **V7** | MainActor & Storage Scaling | **Medium** | `LiveAgentRun` accumulated SSE token streams and ran its 250ms watchdog ticker on `@MainActor` alongside `FlowView`'s display-refresh `TimelineView(.animation)`. `FleetStorage` and `ObjectiveLoopStore` had no retention/compaction policies. |

---

## 3. Target v2 Architecture & Authority Boundaries

```
┌───────────────────────────────────────────────────────────────────────────┐
│ Layer 5: Presentation & CLI (Thin Adapters)                               │
│  ├─ Sources/Fleet (SwiftUI Views + FleetStore UI-state only)              │
│  └─ Sources/FleetCLI (fleet CLI commands sharing ControlPlaneRuntime)     │
├───────────────────────────────────────────────────────────────────────────┤
│ Layer 4: Honest Evaluation & Learning                                     │
│  └─ QualityAssessmentPipeline + RepositoryBuildTestProbe + DeliverableVerifier │
├───────────────────────────────────────────────────────────────────────────┤
│ Layer 3: Unified Durable Execution & Worktree Isolation                   │
│  └─ ObjectiveLoopRunner + DeepSeekHarnessRuntimeAdapter + GitWorktreeCoordinator │
├───────────────────────────────────────────────────────────────────────────┤
│ Layer 2: Single Resource, Routing & Budget Authority                      │
│  └─ ResourceStateStore + CapacityScheduler + WazirRoutingPolicy + AuthoritativeBudgetLedger │
├───────────────────────────────────────────────────────────────────────────┤
│ Layer 1: Persistence & Vault                                              │
│  └─ FleetStorage (SQLite3 WAL, busy_timeout, migrations) + CredentialVault + ConfigStore │
└───────────────────────────────────────────────────────────────────────────┘
```

### Key Architectural Invariants for v2
1. **Single Source of Truth**: `ControlPlaneRuntime` owns one `FleetStorage`, one `ResourceStateStore`, one `AuthoritativeBudgetLedger`, one `GitOperationsCoordinator`, and one `GitWorktreeCoordinator`.
2. **Control-Plane Isolation**: The control-plane Mac never executes inference, builds, or tests locally (`ControlPlaneIsolation` + `RemoteOnlyExecutionPolicy`).
3. **Mandatory Worktree Isolation**: Every mutating or CLI-agent stage acquires a dedicated git worktree and file-ownership lease from `GitWorktreeCoordinator` before dispatch and merges deterministically after verification.
4. **Honest Telemetry & Evaluation**: Unmeasured metrics remain `nil`/`.notMeasured`; no hardcoded scorecards or fallback estimates.

---

## 4. Component Subtraction & Consolidation Matrix

| Component / Directory | Disposition | Target Owner / Action |
|---|---|---|
| `FleetCore/Storage/FleetStorage.swift` | **KEEP & HARDEN** | Add schema versioning, explicit error propagation, and namespace retention policies. |
| `FleetCore/ResourceIntelligence/*` | **KEEP** | Make `ResourceStateStore` + `CapacityScheduler` + `CredentialVault` the sole resource/capacity authority. |
| `FleetCore/ControlPlane/WazirRoutingPolicy.swift` | **KEEP & CONSOLIDATE** | Absorb `FlowView.WorkerPool`, `WorkloadFallbackChainEngine`, and `ModelSelectionPolicy`. |
| `FleetCore/ControlPlane/AuthoritativeBudgetGovernanceEngine.swift` | **KEEP & CONSOLIDATE** | Retire `WazirSessionBudgetState`, `ResourceAwareScheduler.budget`, and `BusinessLedger` duplicates. |
| `FleetCore/ResourcePlane/PhysicalMachineRegistry.swift` | **CONSOLIDATE → DELETE** | Merge endpoint deduplication into `ResourceStateStore.machines`. |
| `FleetCore/ExecutionEngine/ResourceScheduler.swift` | **CONSOLIDATE → DELETE** | Replace with `CapacityScheduler` + `ResourceStateStore` reservations. |
| `FleetCore/ControlPlane/WazirAuthorityBridge.swift` | **SIMPLIFY** | Remove hardcoded `authorizedRemoteWorkers` table; resolve workers from `ResourceStateStore` + `ConfigStore`. |
| `FleetCore/DistributedEngineering/GitWorktreeCoordinator.swift` | **KEEP & WIRE** | Wire directly into `ObjectiveLoopRunner` / `LiveAgentRun` stage execution. |
| `FleetCore/EvaluationEngine/QualityAssessmentPipeline.swift`, `RepositoryBuildTestProbe.swift` | **KEEP** | Primary honest evaluation pipeline. |
| `FleetCore/ProjectIntelligence/ArchitectureAuditEngine.swift`, `ComprehensiveQualityAuditEngine.swift`, `GenericAuditAndAssuranceEngine.swift`, `ProductMaturityAndResilienceEngine.swift` | **DELETE / ARCHIVE** | Remove hardcoded scorecards and redundant audit engines; migrate any useful static checks into `QualityAssessmentPipeline`. |
| `Fleet/Flow/LiveAgentRun.swift` | **EXTRACT & THIN** | Move execution/stream accumulation off `@MainActor` into `FleetCore`; keep only observable UI projection in `Fleet`. |
| `Fleet/FleetStore.swift` | **SPLIT** | Separate into focused `@Observable` stores (`ProjectSessionStore`, `RunMonitorStore`, `GitWorkspaceStore`) backed by `ControlPlaneRuntime`. |
| `FleetCLI/*` | **KEEP & UNIFY** | Remove dead/no-op slash handlers; route all commands through `ControlPlaneRuntime`. |

---

## 5. Phased Rewrite Execution Waves

1. **Wave 1 — Persistence & Authority Consolidation**:
   - Unify `ObjectiveLoopStore` and `MissionLedger` into `FleetStorage` SQLite tables with migrations and retention limits.
   - Retire `PhysicalMachineRegistry` and `ResourceAwareScheduler` in favor of `ResourceStateStore`.
   - *Gate*: `swift test --build-system native` + multi-process SQLite concurrency tests pass.
2. **Wave 2 — Routing & Budget Unification**:
   - Remove `WorkerPool` from `FlowView.swift`, `WorkloadFallbackChainEngine`, and `WazirAuthorityBridge.authorizedRemoteWorkers`; route all GUI and CLI selection through `WazirRoutingPolicy` + `CapacityScheduler`.
   - *Gate*: `python3 scripts/check-hardcoding.py` baseline drops below 100 findings; unit tests prove GUI & CLI produce identical routing decisions.
3. **Wave 3 — Worktree-Isolated Execution & Process Lifecycle**:
   - Move `LiveAgentRun` execution loop into `FleetCore` off `@MainActor` and enforce `GitWorktreeCoordinator` per-worker worktrees.
   - *Gate*: Integration tests verify parallel workers never touch the main working tree and child processes are cleanly reaped on cancel/timeout.
4. **Wave 4 — Evaluation Engine Subtraction**:
   - Delete redundant hardcoded audit engines (`ArchitectureAuditEngine`, `ComprehensiveQualityAuditEngine`, etc.) and consolidate UI/CLI quality gates onto `QualityAssessmentPipeline`.
   - *Gate*: `FleetCore` LOC reduced by >40% with zero regression in `QualityPipelineHonestyTests`.
5. **Wave 5 — Thin SwiftUI Presentation & Final Verification**:
   - Split `FleetStore` and `FlowView` into thin views + focused stores; verify full end-to-end distributed execution on remote nodes (`dgx`, `jetson`, `studio`).
   - *Gate*: `swift test --build-system native`, `./scripts/bundle.sh`, `scripts/check-repo-privacy.py`, and `scripts/check-hardcoding.py` all pass with 0 violations.
