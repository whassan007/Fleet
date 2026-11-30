# Orchestration authority audit

Base commit `276d06e`, before the changes on this branch. Uncommitted work in the main checkout is not covered.

## Headline

**Fleet integrates neither the real Wazir nor the real DeepSeek Harness. Status: NOT IMPLEMENTED.**

- `wazir` 0.5.0 and `dsh` 0.1.0-rc.6 are installed on the control-plane Mac (`wazir` also on `dgx`). Checked with `--version` and `--help`.
- Fleet's `WazirAuthorityBridge` and `DeepSeekHarnessRuntimeAdapter` are in-process Swift actors. A search of `Sources/` for launches of either binary found none.
- Wiring Fleet to the external tools needs an interface decision (ADR) first.

Provenance: the sections below were written by Gemini 4 Neon (High) in read-only mode. The orchestrator spot-checked the feature-flag defaults, the static worker map, the CLI loopback default and the synthetic placeholder result. Other claims are the model's and are not independently verified, including where it says VERIFIED.

## 1. Wazir Runtime & DeepSeek Harness (`dsh`) Integration

- **In-repo Swift actors only, no external Wazir or `dsh` client in inspected code [VERIFIED]; unread files could still exist [UNCERTAIN]:**
  - `WazirAuthorityBridge` (`Sources/FleetCore/ControlPlane/WazirAuthorityBridge.swift:344-833`) is a pure in-process Swift `actor` backed by SQLite namespaces (`wazir_goals`, `wazir_budgets`, `wazir_leases`, `wazir_audit_entries`, `:371-388,407,436,798,831`) and a hardcoded static map `authorizedRemoteWorkers` of 6 host IDs (`dgx`, `jetson`, `studio`, `rtx`, `gb10`, `legion`, `:355-362`). It makes no `Process`, `ProcessRunner`, HTTP, MCP, or IPC calls to an external `wazir` binary or daemon.
  - `DeepSeekHarnessRuntimeAdapter` (`Sources/FleetCore/MetaOrchestration/DeepSeekHarnessRuntimeAdapter.swift:537-1455`) is a pure in-process Swift `actor` backed by SQLite (`deepseek_sessions`, `deepseek_checkpoints`, `deepseek_events`, `deepseek_portable_checkpoints`, `:559-579,1018,1169,1187,1437`) and `WazirAuthorityBridge`. Although comments reference `dsh-v0.1.6-alpha.2` plugin hooks (`:1207`), the hook methods (`handleAgentPreStep`..`handleToolsPostExecute`, `:1218-1412`) are pure Swift functions with no subprocess invocation of `dsh`.
  - Feature flags `wazirScheduler` and `deepseekHarness` both default to `false` (`Sources/FleetCore/Config.swift:318-319,360-361`).
  - The only external CLIs actually spawned in inspected code are `git`, `ssh`, `open`, `qwen` (`Sources/FleetCore/ExecutionEngine/ModelAdapters.swift:477,630,702`), and cloud CLIs `agy`, `codex`, `claude` (`Sources/FleetCore/CloudServices/CloudServiceBudgetEngine.swift:62-111`; `Sources/Fleet/Flow/LiveAgentRun.swift:875-899`; `Sources/Fleet/Views/Workspaces/FleetWorkspaces.swift:197-214`).
- **Runtime behavior when an external `wazir` or `dsh` binary is absent [VERIFIED]:**
  - **No binary-missing failure occurs**, because neither actor checks for, launches, or connects to an external `wazir` or `dsh` process (`WazirAuthorityBridge.swift:344-833`; `DeepSeekHarnessRuntimeAdapter.swift:537-1455`).
  - `DeepSeekHarnessRuntimeAdapter.requestModel` (`:695-703`) and `requestExecution` (`:827-835`) execute an injected Swift `remoteHandler` closure; if `remoteHandler == nil`, they silently return synthetic placeholder strings (`"[Wazir-mediated ... fence=...]"` / `"[Wazir-leased tool ... fence=...]"`).
  - In CLI `fleet objective --harness deepseek` (`Sources/FleetCLI/ObjectiveCommand.swift:72-80,106-120`), `requestModel` invokes `ChatClient.stream` via the supplied closure. Note: because `remoteOnlyExecution` defaults to `true` (`Config.swift:320`) and `--base` defaults to a loopback endpoint (`ObjectiveCommand.swift:17`), `WazirAuthorityBridge.mediateModelRequest` (`WazirAuthorityBridge.swift:468-474`) rejects the default loopback URL with `RemoteExecutionPolicyViolation.localInferenceDenied` (`Sources/FleetCore/ControlPlane/RemoteOnlyExecutionGuard.swift:69-81`) — an in-process policy rejection, not a missing binary.
  - Inside `ObjectiveLoopRunner.run` (`Sources/FleetCore/MetaOrchestration/ObjectiveLoopRunner.swift:851-881`), an ephemeral in-memory `WazirAuthorityBridge` + `DeepSeekHarnessRuntimeAdapter` is created for one bookkeeping call wrapped in `try?`; errors are swallowed and the mediation result is not passed to the stage `executor`.

---

## 2. Code Paths Assigning a Model or Host Without `WazirAuthorityBridge`

1. **GUI Flow worker/planner selection [VERIFIED]:** `WorkerPool.chatModels`, `defaultPlanner`, and `workers` (`Sources/Fleet/Views/FlowView.swift:1622-1635,1655-1820`) select `(model, host, baseURL)` directly from `store.orderedHosts` and `store.orderedCloudServices`, passing them straight to `LiveAgentRun.start` (`:1507-1570`).
2. **GUI `LiveAgentRun` stage execution, critic/synthesizer assignment, manual reassignment & failover [VERIFIED]:** `LiveAgentRun` selects critic/synthesizer (`Sources/Fleet/Flow/LiveAgentRun.swift:363-372,1100-1175`), rotates workers (`:482-483`), supports manual `reassign(_:to:)` (`:203-210`), fails over across up to 4 hops (`:778-805,1075-1098`), and calls `ProcessRunner.stream` or `ChatClient.stream` directly (`:874-966`) — gated only by online status, local `ScopedCircuitBreakerRegistry`, and optional `ResourceExecutionGate`. (`ObjectiveLoopRunner`'s internal `try?` bookkeeping at `ObjectiveLoopRunner.swift:851-881` does not steer `LiveAgentRun`.)
3. **GUI Command Center Qwen plan & execution [VERIFIED]:** `GenericWorkspaceDetailView` (`Sources/Fleet/Views/Workspaces/FleetWorkspaces.swift:158-227`) calls `qwenGateway.proposePlanLive` / `executeApprovedPlan` and dispatches via `WorkerPool.chatModels` to `ProcessRunner.stream` or `ChatClient().stream` without `WazirAuthorityBridge`.
4. **CLI `fleet objective` with default `--harness fleet` [VERIFIED]:** When `featureFlags.deepseekHarness` is `false` (default, `Config.swift:319`) and `--harness deepseek` is not passed, `ObjectiveCommand` skips `ControlPlaneRuntime` / `wazirAuthority` and streams directly to `--base` / `--model` via `ChatClient().stream` (`Sources/FleetCLI/ObjectiveCommand.swift:18,69-84,121-125`).
5. **CLI `fleet resources --schedule` & GUI `ResourceCenter.schedule` [VERIFIED]:** `ResourcesCommand.swift:47-63` and `Sources/Fleet/Resources/ResourceCenter.swift:138-142` route through `ResourceStateStore.schedule` (`Sources/FleetCore/ResourceIntelligence/ResourceStateStore.swift:474-496`) → `CapacityScheduler.decide` (`Sources/FleetCore/ResourceIntelligence/CapacityScheduler.swift:20-133`), assigning `(chosenProfileID, chosenModelID)` with no `WazirAuthorityBridge` call.
6. **Meta-Orchestration Gateway routing [VERIFIED]:** `EvidenceDrivenRoutingEngine.selectRoute`, `TieredCritiqueEngine.selectIndependentCritic`, `MetaOrchestrationGateway.resolveHealthyOrchestrator`, `proposePlan`/`proposePlanLive` (which also embeds `"macbook"` / loopback fallbacks at `:2661,2675-2689`), and `executeApprovedPlan` (`Sources/FleetCore/MetaOrchestration/QwenMetaOrchestrationGateway.swift:1157-1232,1308-1344,2278-2300,2492-2903,3053-3177`) assign models/hosts without `WazirAuthorityBridge`.
7. **Core allocators, schedulers, switchers, and command planner [VERIFIED]:**
   - `AutonomousResourceAllocator.allocate` (`Sources/FleetCore/ControlPlane/AutonomousResourceAllocator.swift:82-176`)
   - `DynamicModelSwitcher.evaluateSwitch` (`Sources/FleetCore/ControlPlane/DynamicModelSwitcher.swift:34-82`)
   - `ResourceAwareScheduler.leaseNext` (`Sources/FleetCore/ExecutionEngine/ResourceScheduler.swift:108-124`)
   - `CapabilityAwareModelAllocator.selectBestWorker` / `selectFastSynthesizer` (`Sources/FleetCore/EvaluationEngine/OrchestrationIntegrityAndGroundingEngine.swift:1755-1788`)
   - `Planner.plan` / `chooseRuntime` (`Sources/FleetCore/Planner.swift:163-255`, invoked from `Sources/Fleet/FleetStore.swift:618-631`)
8. **`ConstrainedModelRouter` [UNCERTAIN]:** Instantiated in `ControlPlaneRuntime` (`Sources/FleetCore/CommandRuntime/ControlPlaneRuntime.swift:52,112,128`), but its source file was not located/read, so whether it consults `WazirAuthorityBridge` is unverified.

---

## 3. Duplicated Routing & Scheduling Logic Inside Fleet

- **Model/host selection & routing (8+ distinct implementations) [VERIFIED; `ConstrainedModelRouter` internals UNCERTAIN]:**
  1. `WorkerPool` (`FlowView.swift:1655-1820`): static host priority table (`dgx` lms > `jetson` > `dgx` > `rtx` > `studio` > `gb10` > `legion` > `macbook` > cloud), parameter/capability heuristic (`capabilityScore`), 60% host RAM filter, round-robin interleaving, `defaultPlanner`.
  2. `LiveAgentRun` (`LiveAgentRun.swift:366-370,482-483,1075-1175`): separate `selectBestCritic`/`selectBestSynthesizer` (`criticScore` ranks `jetson` +48 > `studio` +42 > `dgx` +40, conflicting with `WorkerPool`), `workerRotation`, and 4-hop `failover`.
  3. `CapacityScheduler.decide` (`CapacityScheduler.swift:20-154`): multi-factor strategy scoring (`balanced`, `costOptimized`, `performanceOptimized`, `qualityOptimized`), Bayesian reliability, its own `parameterBillions` regex parser (`:145-154`), and 90% machine-memory fit (`:88-90`).
  4. `WazirAuthorityBridge` + `IntelligentWorkerFailoverSelector` (`WazirAuthorityBridge.swift:355-362,459-475,1132-1312`): default-to-`"dgx"` static worker map plus a 6-policy / 10-filter failover selector optimizing expected validated time/cost.
  5. `EvidenceDrivenRoutingEngine` + `TieredCritiqueEngine` + `resolveHealthyOrchestrator` (`QwenMetaOrchestrationGateway.swift:1110-1344,2278-2300`): seeded `(quality, latency, cost)` scoring, memory check, and provider failover chain.
  6. `AutonomousResourceAllocator` + `DynamicModelSwitcher` (`AutonomousResourceAllocator.swift:52-193`; `DynamicModelSwitcher.swift:31-83`): per-machine memory-fit (`weights + KV + overhead + buffers + 15%`), slot reuse, `pinned`/`preferred`/`auto` substitution, and checkpoint-boundary model switching.
  7. `ResourceAwareScheduler` (`ExecutionEngine/ResourceScheduler.swift:67-141`): priority queue, global/per-host concurrency caps, backpressure, token/cost budget gating.
  8. `CapabilityAwareModelAllocator` (`OrchestrationIntegrityAndGroundingEngine.swift:1738-1815`): another parameter-size estimator + `selectBestWorker`/`selectFastSynthesizer`.
  9. `ObjectiveLoopRunner` (`ObjectiveLoopRunner.swift:830-848,1409-1425`): `AgenticExecutionAssignmentGate` + modulo `activeWorkerIndex` rotation.
  10. `ConstrainedModelRouter` (`ControlPlaneRuntime.swift:52,112`) — presence **VERIFIED**, algorithm **UNCERTAIN**.
- **Duplicated leases/reservations (6 implementations) [VERIFIED]:**
  - `WazirCapacityLease` (`WazirAuthorityBridge.swift:53-92`), `TaskLease` (`Sources/FleetCore/ControlPlane/ResilienceAndMigrationEngine.swift:3-53`), `ResourceStateStore.Reservation` (`ResourceStateStore.swift:39-47,481-516`), `ModelServingInstance` (`AutonomousResourceAllocator.swift:16-42`), `CheckpointGateRecoveryEngine` fencing (`DeepSeekHarnessRuntimeAdapter.swift:2545-2670`), and `StageTaskMigrationCoordinator` leases (`LiveAgentRun.swift:104,765,1033`).
- **Duplicated circuit breakers (3 implementations) [VERIFIED]:**
  - `ScopedCircuitBreakerRegistry` (`LiveAgentRun.swift:103,772,1031,1059`), `SevenScopeCircuitBreakerRegistry` (`WazirAuthorityBridge.swift:1351-1439`; `ControlPlaneRuntime.swift:88`), and `ResourceStateStore` `consecutiveFailures >= breakerThreshold` (`ResourceStateStore.swift:13,506,531-539`; `CapacityScheduler.swift:53`).
- **Duplicated & inconsistent MacBook control-plane-only exclusion [VERIFIED]:**
  - Enforced independently in `DefaultFleet.swift:40-49`, `Config.swift:416-426`, `RemoteOnlyExecutionGuard.swift:52-89`, `FlowView.swift:1660,1773-1776`, `LiveAgentRun.swift:377-380`, and `WazirAuthorityBridge.swift:1148-1151`, while `QwenMetaOrchestrationGateway.swift:835,858,1116-1125,2661,2685` still seeds `"macbook"` and loopback endpoints.

---

## 4. Do GUI and CLI Use the Same Routing Path?

**No for objective/agent execution; partially yes for resource scheduling; diverged for slash commands [VERIFIED].**

| Surface | Entrypoint | Routing / Selection Path | Uses `WazirAuthorityBridge`? | Status |
|---|---|---|---|---|
| **GUI Flow** | `FlowView.swift:1507-1570` → `LiveAgentRun.swift:433` | `WorkerPool` + `LiveAgentRun` (`selectBestCritic`/`selectBestSynthesizer`, `workerRotation`, 4-hop failover) → post-selection `ResourceExecutionGate` (`ResourceStateStore.reserve`, `ResourceExecutionGate.swift:39-44`) → `ChatClient.stream` / `ProcessRunner.stream` | **No** (only uncoupled `try?` in-memory bookkeeping inside `ObjectiveLoopRunner.swift:851-881`) | **VERIFIED** |
| **GUI Command Center** | `FleetWorkspaces.swift:149-234` | `controlPlane.qwenGateway.proposePlanLive` / `executeApprovedPlan` matched against `WorkerPool.chatModels` → `ChatClient.stream` / `ProcessRunner.stream` | **No** | **VERIFIED** |
| **CLI `fleet objective`** | `ObjectiveCommand.swift:153` | Caller-supplied `--model` + `--base` only (no `WorkerPool`, no `LiveAgentRun`, no `ResourceStateStore`, no multi-host failover). Both GUI and CLI call `ObjectiveLoopRunner.run`, which delegates actual routing to the caller's `executor` closure (`ObjectiveLoopRunner.swift:48,591,946`). | **Only when `--harness deepseek`** (or `deepseekHarness == true`, default `false`) (`ObjectiveCommand.swift:18,69-84,106-125`) | **VERIFIED** |
| **CLI `fleet resources --schedule` vs GUI `ResourceCenter`** | `ResourcesCommand.swift:22,54` vs `FleetStore.swift:343`, `ResourceCenter.swift:138-142` | **Same core path:** both call `ResourceStateStore.schedule` → `CapacityScheduler.decide`. However, GUI Flow (`LiveAgentRun`) does **not** call `schedule` to pick workers; it only calls `reserve` after `WorkerPool`/`LiveAgentRun` already picked one (`ResourceExecutionGate.swift:39-44`). | **No** | **VERIFIED** |
| **CLI slash commands vs GUI command bar** | `FleetCLIMain.swift:18-24` vs `FleetStore.swift:338-342,579-632` | **Diverged:** CLI instantiates `ControlPlaneRuntime()` with **default in-memory storage** (`ControlPlaneRuntime.swift:91`) and calls `handleSlashCommand`; GUI initializes `ControlPlaneRuntime` with disk storage (`FleetStorage.defaultDirectory`), while `FleetStore.submitCommand` routes through `CommandParser` + `Planner` instead of `handleSlashCommand`. | **Depends on slash command** (not all slash handlers audited) | **VERIFIED** (dispatch) / **UNCERTAIN** (all handlers) |
