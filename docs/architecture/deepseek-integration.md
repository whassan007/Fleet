# DeepSeek Harness Integration Architecture (`ddefc45fbc`)

## 1. Non-Forked Cordis Bridge

DeepSeek Harness (`dsh` @ commit `ddefc45fbc`, **MIT** license) is integrated without forking via Cordis overlay configuration:
- **Patch Manifest**: `Resources/DeepSeekBridge/fleet-wazir.cordis.patch.yml` (`profile: sdk`, `DSH_TELEMETRY_DISABLED: "1"`, `FLEET_REMOTE_ONLY: "1"`).
- **Bridge Entrypoint**: `Resources/DeepSeekBridge/fleet-wazir-bridge.mjs` (NDJSON-RPC over Node built-in modules; zero third-party npm packages).
- **Intercepted Hooks**:
  - `agent/pre-step`
  - `agent/request`
  - `agent/request-error`
  - `agent/assistant-stream`
  - `agent/turn-stopping`
  - `llm/stream`
  - `tools/pre-execute`
  - `tools/execute`
  - `tools/post-execute`
  - `ctx.tools.guard`
  - `session/event`
  - `session/create`, `session/checkpoint`, `session/restore`, `session/status`, `session/cancel`, `session/close`

## 2. `DeepSeekHarnessRuntimeAdapter` (`C21`–`C28`)

`Sources/FleetCore/MetaOrchestration/DeepSeekHarnessRuntimeAdapter.swift` provides the Swift actor runtime adapter:
- **Session & Task Lifecycle (C22)**: `DeepSeekSessionState` (`created`, `running`, `paused`, `completed`, `cancelled`, `failed`, `closed`) and `DeepSeekTaskState` (`pending`, `running`, `completed`, `cancelled`, `failed`).
- **Subagent Inheritance (C23)**: `DeepSeekSecurityClassification.constrained(byParent:)` guarantees child subagents can never widen permissions (`public < internal < confidential < private < restricted`) or exceed parent token/cost budgets or deadlines.
- **Context Compaction (C24)**: Checks `contextTokensUsed` against `contextWindowLimit` before model dispatch and records `compactionCount` and `lastCompactedAt`.
- **Bounded Retries & Boundary RCA (C25)**: `handleAgentRequestError` runs `EmptyResponseRootCauseAnalyzer` across all 14 pipeline boundaries, performs bounded local retries when transient and not in a shared Fleet module, and escalates to `WazirAuthorityBridge.allocateReplacementWorker` when local recovery is unsuitable.
- **Stream & Tool-Only Handling**: `handleAssistantStream` detects lost chunk indices and explicitly treats valid tool-only responses (`toolCallCount > 0 && textByteCount == 0`) as valid rather than empty responses.
- **Gate Evaluation**: `handleAgentTurnStopping` enforces `AdaptiveGateDecisionEngine` so failed gates never approve and valid rejections never trigger critic substitution.
- **Repository-Aware Tools**: `handleToolsPreExecute` and `handleToolsPostExecute` enforce `ExecutionRepositoryIdentity` (Git root, canonical remote, branch, commit SHA, worktree ID, workspace revision, authorized tool scope, permitted write paths) at the execution boundary.
- **Durable & Portable Checkpointing (C26)**: `DeepSeekCheckpoint` and `DeepSeekPortableCheckpointContract` persist session snapshots, completed upstream gate outputs, reconciled idempotency keys, and `UnifiedExecutionTraceEvent` records to `FleetStorage` for cross-host restore.
- **Cancellation Cascade (C28)**: Cancelling a parent session propagates across child tasks, Wazir capacity leases, and child subagent sessions.
