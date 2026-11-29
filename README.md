<p align="center">
  <img src="Resources/Brand/fleet-logo-master.svg" alt="Fleet Logo" width="96" height="96" />
</p>

# Fleet

[![License: PolyForm Noncommercial 1.0.0](https://img.shields.io/badge/license-PolyForm%20Noncommercial-blue)](LICENSE.md)

A native macOS (SwiftUI) distributed AI orchestration platform, control plane, and quality-engineering dashboard for heterogeneous local LLM compute fleets (Jetson AGX Thor, DGX Spark, ASUS GX10, Mac Studio, MacBook Pro, RTX workstations) and frontier cloud CLIs (`codex`, `claude`, `agy`). Supports Ollama, LM Studio, llama.cpp, MLX, and vLLM.

## Core Architecture

```mermaid
flowchart TD
    UI["macOS SwiftUI App (7 Primary Workspaces)"] --> Store["FleetStore + Persistent FleetStorage (SQLite3 WAL)"]
    CLI["FleetCLI (fleet)"] --> CP["ControlPlaneRuntime"]
    Store --> CP
    CP --> Orch["Orchestration, PromptArchitect & Critique Cascade"]
    CP --> Quality["Quality Center, Architecture Audit & M0–M5 Maturity"]
    CP --> Learn["L1–L3 Learning & Behavioral Governance"]
    CP --> Git["GitOperationsCoordinator & Worktree Locks"]
```

## 7 Primary Workspaces
1. **Home**: Unified primary actions (`Run`, `Improve`, `Audit`, `Review`, `Commit`, `Merge`, `Launch`, `Release`), startup health, and fleet overview.
2. **Flow**: Visual multi-agent orchestration canvas, prompt evolution observatory, and live telemetry.
3. **Quality**: 10-Domain Product Quality baseline, `M0`–`M5` Feature Maturity Matrix, 12 reusable audits, and 1-click Architecture Audit.
4. **Learning**: L1–L3 empirical validation, isolated replay, and privacy-preserving 5-mode user behavioral governance.
5. **Git & Releases**: Multi-repo discovery, 3-level conflict intelligence, pre-commit safety inspection, and release management.
6. **Fleet Resources**: Cloud services, budgets, and physical compute host discovery.
7. **Settings**: Fleet configuration, polling intervals, and runtime preferences.

## Build & run

```sh
scripts/bundle.sh --open        # release build → build/Fleet.app (ad-hoc signed), then launch
scripts/bundle.sh --install     # copy to /Applications
swift test                      # unit tests (parser, planner, state machine, wire formats)
FLEET_LIVE=1 swift test --filter Live   # read-only smoke test against the real fleet
```

Run the bundled app rather than `swift run`. Only the bundle carries the Info.plist ATS
exception needed for plain-HTTP runtime APIs on 100.x and LAN addresses.

## Using it

- **Main window**: Overview grid (reachability, latency, IPs, runtimes, loaded models, mem/CPU/GPU
  meters), per-host detail (model tables with Reload/Update/Remove context menus and an
  Add Model button per runtime), and Activity (per-step status, progress, streamed logs, cancel).
- **Flow**: a liquid-cooling view of work moving through the fleet. The command is the pump and
  each plan step is a block named after its host. Coolant fills the tubes as steps start and is
  colored by status: blue while running, green when done, amber on retry, and a pulsing red on
  failure. A Gantt strip underneath shows the timing. Pick any operation from the source menu, or
  choose "Agent run" to watch a planner, parallel workers, a synthesizer and a critic spread
  across the models on your machines. **Simulated** (the default) sends nothing to any host.
  **Live** runs every agent as a streamed `/v1/chat/completions` call (Ollama, LM Studio,
  llama.cpp and MLX all serve it) against chat models on online machines. It prefers loaded
  models and interleaves machines so parallel workers land on different hardware. A failed agent
  fails over once to a model on another machine, shown amber in the loop. Click any block to
  see its streamed output; the Result block holds the critic's final answer.
- **Menu bar extra**: fleet status at a glance, running ops, and a quick command field.
- **Command bar** (⌘K, ↑/↓ for history):

```
add model qwen2.5 on machine jetson
pull llama3.2:3b to dgx via ollama --live
remove gemma3 from studio
update qwen2.5, llama3.2 on jetson and dgx
reload qwen3:8b @gb10
add mlx-community/Qwen3-4B-4bit on studio
add unsloth/Qwen3-8B-GGUF:Q4_K_M on macbook with llamacpp
add model=qwen2.5 host=jetson runtime=ollama --dry-run
refresh · refresh dgx · list studio · help
```

Every mutation first opens a **plan sheet** showing the exact HTTP request or SSH command per
step. For Ollama pulls it also shows a registry check (does the model exist, "did you mean",
download size) plus memory-fit and large-download warnings. Plans default to **dry-run**, which
sends nothing to any host. A live delete also needs a confirmation checkbox. When a live
operation finishes, the touched hosts' inventories are refreshed.

## How operations are executed

| Runtime   | Inventory                     | add / update                 | remove                | reload                     |
|-----------|-------------------------------|------------------------------|-----------------------|----------------------------|
| Ollama    | `/api/tags`, `/api/ps`        | `POST /api/pull` (streamed)  | `DELETE /api/delete`  | unload (`keep_alive:0`) + load |
| LM Studio | `/api/v0/models`              | `ssh … lms get`              | not supported by default | `ssh … lms unload; lms load` |
| llama.cpp | `/v1/models`                  | `ssh … hf download --include *QUANT*.gguf` into `modelsDir` | `rm -rf` that dir | configure |
| MLX       | `/v1/models`                  | `ssh … hf download <repo>`   | delete HF cache dir   | configure                  |

SSH runs with `BatchMode=yes` and never prompts, using your `~/.ssh/config` hosts. Every value
substituted into a command is shell-quoted, and model names are checked against a strict
character set. Default SSH templates assume a POSIX shell, so on the Windows hosts only Ollama
over HTTP works unless you give explicit commands.

## Configuration

`~/Library/Application Support/Fleet/hosts.json` is seeded on first launch with an example
seven-machine fleet (`Sources/FleetCore/DefaultFleet.swift`, RFC 5737 documentation addresses (`192.0.2.0/24`)) and never overwritten.
You can edit it in **Settings → Hosts** or by hand. Per host you can set: `id`, `aliases`,
`tailscaleIP`/`lanIP`, `sshTarget`, `os`, `isLocal`, `collectMetrics` and `runtimes[]`. Each
runtime takes `kind`, `port`, `baseURL` (for example an SSH tunnel), `modelsDir` and `commands`
(`add`/`remove`/`update`/`reload` templates). Templates accept the placeholders `{model}`,
`{repo}`, `{repoSlug}`, `{include}`, `{modelsDir}`, `{hfCacheDir}` and `{hfCacheName}`.
Global settings are `pollIntervalSeconds`, `dryRunByDefault`, timeouts, `registryLookup` and
`largeDownloadWarningGB`.

## Architecture

- `FleetCore` (library, no UI):
  - `CommandParser`: deterministic parsing of natural-language and structured commands.
  - `Planner` and `PlanEnricher`: pure functions from command + state to a plan.
  - `FleetReducer`: all state transitions, including the operation and step state machine,
    which rejects illegal transitions and records them as diagnostics.
  - Runtime clients, `ReachabilityProbe` (TCP races with a hard timeout), Tailscale status,
    SSH metrics, `PlanExecutor`.
- `Fleet` (app): the `@MainActor @Observable FleetStore` sends every change through the reducer.
  Probes run concurrently off the main actor, and overlapping refreshes of the same host are
  merged into one. The app re-polls after the Mac wakes. Hosts that are offline keep their
  last-known inventory, marked stale.

## Requirements

macOS 15+, Swift 6 toolchain (Xcode 16 or newer). Runtimes you want to manage must listen on a
reachable address (for Ollama, `OLLAMA_HOST=0.0.0.0`).

## License

Fleet is **source-available** under the [PolyForm Noncommercial License 1.0.0](LICENSE.md).
Personal, hobby, research, educational, nonprofit and government use are allowed, including
changes and redistribution under the same terms. **Any commercial use is prohibited.** For a
commercial license, open an issue to get in touch.

Because it restricts commercial use, this license is not an OSI-approved open-source license.


## Qwen Meta-Orchestration & Meta-Harness Architecture

Fleet implements model-independent meta-orchestration (`MetaOrchestrationGateway`) following the principle:
**Qwen thinks. Fleet controls. Specialized agents execute. Independent evaluators verify. Meta-Harness learns.**

- **Architecture & ADRs**: [docs/architecture/meta-orchestration.md](docs/architecture/meta-orchestration.md), [docs/architecture/qwen-integration.md](docs/architecture/qwen-integration.md), [docs/architecture/meta-harness.md](docs/architecture/meta-harness.md), [ADR-001](docs/architecture/decision-records/ADR-001-qwen-meta-orchestration-and-meta-harness.md)
- **Operations Runbooks**: [orchestrator-failover.md](docs/operations/orchestrator-failover.md), [model-routing.md](docs/operations/model-routing.md), [learning-governance.md](docs/operations/learning-governance.md)
- **CLI Commands**: `fleet /benchmark --json`, `fleet /optimize --json`

## Generic Audit, Assurance & Continuous Improvement Engine

Fleet includes a generic, evidence-driven audit and assurance engine (`GenericAuditAssuranceEngine`, integrated with `ControlPlaneRuntime` and Quality Center's `AuditAssuranceCenterSubView`):
- **12 Versioned Profiles** (Architecture, Data, Quality, Security, Privacy, Reliability, Performance, Scalability, UX/Accessibility, AI Orchestration, DevOps, Custom) with 16 SQLite-persisted canonical entities.
- **13-State Findings Lifecycle** with cross-profile deduplication, independent deterministic verification gates, regression reopening, and `AuditDecision` governance.
- **Documentation**: [docs/GENERIC_AUDIT_ASSURANCE_REPORT.md](docs/GENERIC_AUDIT_ASSURANCE_REPORT.md)

## Orchestration Integrity, Configuration Reliability & Evidence-Based Execution

Fleet enforces deterministic repository discovery (`DeterministicRepositoryDiscoveryService`), centralized provider invocation validation (`CentralizedProviderInvocationValidator`, `ProviderAwareInvocationValidator`), grounded planning with `REPLANNING` correction (`RepositoryGroundedPlanner`), capability-aware model allocation (`CapabilityAwareModelAllocator`), per-worker evidence gates (`PerWorkerEvidenceGate`), idempotent report aggregation (`IdempotentReportAggregatorAndDeduplicator`), outcome-based learning attribution (`OutcomeBasedWorkerLearningEvaluator`), and transparent rubric scoring (`TransparentQualityScoringEngine`) across [OrchestrationIntegrityAndExecutionEngine.swift](Sources/FleetCore/EvaluationEngine/OrchestrationIntegrityAndExecutionEngine.swift) and [OrchestrationIntegrityAndGroundingEngine.swift](Sources/FleetCore/EvaluationEngine/OrchestrationIntegrityAndGroundingEngine.swift).

## Global Right-Click Contextual Interaction System

Fleet provides native macOS right-click contextual menus across all 34 visual object kinds (`ContextObjectKind`), backed by:
- **Core Engine**: `ContextActionRegistry`, `ContextMenuProvider`, `ContextActionPolicy`, `ContextActionValidator`, `ContextActionDispatcher`, `CanvasSpatialHitTester`, `ContextualBehavioralTracker`, and `ContextualInteractionQualityEvaluator` in [ContextualInteractionEngine.swift](Sources/FleetCore/ControlPlane/ContextualInteractionEngine.swift).
- **SwiftUI Layer**: `.fleetContextMenu(...)` and `FleetOverflowActionMenu` in [ContextualMenuViews.swift](Sources/Fleet/Views/ContextualMenuViews.swift), wired across `FlowCanvas`, `FlowView`, `ContentView`, `OverviewView`, and `FleetWorkspaces`.
- Generated contextual-interaction reports remain local under `reports/contextual-interaction/`.

## Evidence-Verified Orchestration

Worker claims are checked against the target repository before they reach the synthesizer or the published report: paths against `git ls-files`, class and function names against `git grep`, and recommended libraries against the dependency manifests. Refuted claims are removed from the report, listed with their reason, and remembered per project, so later runs are told about them and repeats are counted. Learning scores come only from these checks; stages without a deterministic signal are marked not assessed. See [docs/P0_ORCHESTRATION_RECOVERY.md](docs/P0_ORCHESTRATION_RECOVERY.md).

## Adaptive Gate Recovery, Intelligent Worker Failover & Repository Context Integrity

Fleet protects every execution gate (`Planner`, `Critic`, `Code Reviewer`, `Security Reviewer`, `Privacy Reviewer`, `Deliverable Verifier`, `Repository Context Validator`, `Test Validator`, `Synchronization Gate`, `Execution Integrity Gate`, `Release and Merge Gate`) via [AdaptiveGateRecoveryAndContextIntegrityEngine.swift](Sources/FleetCore/Resilience/AdaptiveGateRecoveryAndContextIntegrityEngine.swift):
- **Adaptive Gate Decisioning**: Differentiates valid approvals, valid rejections (never bypassed by critic substitution), empty responses, schema errors, timeouts, quota exhaustion, tool failures, repository mismatches, synchronization failures, and fabricated evidence.
- **Intelligent Worker Failover**: Evaluates 10 mandatory eligibility filters, 7-scope circuit breakers (`physicalWorker`, `inferenceEndpoint`, `model`, `provider`, `agentRuntime`, `tool`, `fleetModule`), failure-domain independence, and 6 routing policies (`Balanced` default) optimizing expected time and cost per validated result.
- **Empty Response RCA**: Traces 14 pipeline stages with 22 structured fields per boundary, isolating the earliest failing module (or `UNKNOWN` + missing instrumentation) and blocking LLM rerouting when a shared Fleet module fails.
- **Mandatory Repository Context Envelope**: Binds `project_id`, `repository_id`, `canonical_remote`, `repository_root`, `worker_checkout_path`, `branch`, `commit_sha`, `worktree_id`, `workspace_revision`, `dirty_worktree_policy`, `execution_id`, `context_version`, `authorized_tool_scope`, and `permitted_write_paths` across UI switches and worker failover.
- **CLI & Dashboard**: `fleet objective` writes redacted coding-agent repair prompts (`--repair-prompt-out`, `--interactive-recovery`) when recovery is exhausted; `RecoveryControlCenterView` and `FlowPromptEvolutionViews` render per-gate recovery cards with right-click trace/prompt export. See [docs/ORCHESTRATION_RELIABILITY_AND_RECOVERY.md](docs/ORCHESTRATION_RELIABILITY_AND_RECOVERY.md).

## Authoritative Objective Lifecycle, Typed Intents & Loop-and-Execute

Fleet enforces an authoritative, deterministic 18-state objective lifecycle via `AuthoritativeObjectiveStateMachine` (`CREATED` → `PREFLIGHT` → `PLANNING`/`REVIEWING` → `RECOMMENDATIONS_READY` → `IMPLEMENTATION_PLANNING` → `IMPLEMENTING` → `BUILDING` → `TESTING` → `VERIFYING` → `CRITIC_REVIEW` → `REMEDIATING` → `ACCEPTANCE_READY` → `COMPLETED`, plus `PAUSED`, `BLOCKED`, `FAILED`, and `CANCELLED`) with monotonic checkpoints, lease fencing, and terminal lease release in [ObjectiveStateMachineAndIntentEngine.swift](Sources/FleetCore/MetaOrchestration/ObjectiveStateMachineAndIntentEngine.swift).

- **Typed Execution Intents**: `TypedExecutionIntent` separates read-only and repository-mutating runs across `REVIEW`, `PLAN`, `IMPLEMENT`, `VERIFY`, `REMEDIATE`, `OPTIMIZE`, and `DOCUMENT`.
- **Explicit UI Actions**: `ExplicitUIExecutionAction` dispatches `Run`, `Loop Result to Prompt`, `Loop & Execute`, `Retry Failed Stage`, `Continue`, and `Accept`.
- **Loop & Execute (`REVIEW → IMPLEMENT`)**: Preserves original review provenance, emits `StructuredRemediationTask` items validated by `RecommendationFindingValidator`, tracks canonical revision/iteration counters via `CanonicalExecutionCounterLedger`, and enforces intent-appropriate proof through `IntentSpecificEvidenceValidator` in [EvidenceContractsAndProgressLedger.swift](Sources/FleetCore/MetaOrchestration/EvidenceContractsAndProgressLedger.swift).
- **CLI Flags**: `fleet objective` accepts `--intent <review|plan|implement|verify|remediate|optimize|document>` and `--action <run|loop_and_execute|continue>`.

## Manual Run Reset and Clean Restart

Fleet supports deterministic, LLM-free **Manual Run Reset and Clean Restart** across the macOS Execution Observatory (`FlowView`, `RecoveryControlCenterView`, `ObjectiveProgressPanel`, `ExecutionDebuggerSheetView`) and `FleetCLI` (`fleet run`):

- **Four Recovery Actions**: `Retry Failed Gate`, `Resume Run`, `Reset Run` (`RESETTING -> READY`), and `Restart Run` (`RESETTING -> READY -> PREFLIGHT -> NEW EXECUTION` at loop 1 with the preserved original user prompt).
- **DeepSeek Harness + Wazir Authority**: `DeepSeekHarnessRuntimeAdapter` orchestrates turn/subagent cancellation, checkpoint/context invalidation, loop counter reset, and lineage generation (`run_id`, `previous_run_id`, `root_run_id`, `execution_generation`), with `WazirAuthorityBridge` halting dispatch, revoking capacity leases, advancing fencing tokens, and quarantining unreachable workers.
- **CLI Commands**: `fleet run status`, `fleet run retry --failed-gate`, `fleet run resume`, `fleet run reset --current`, and `fleet run restart --current` (`--json` supported). See [docs/MANUAL_RUN_RESET_AND_CLEAN_RESTART.md](docs/MANUAL_RUN_RESET_AND_CLEAN_RESTART.md).
