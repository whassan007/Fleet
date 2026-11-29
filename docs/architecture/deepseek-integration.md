# DeepSeek Harness Integration Architecture (`ddefc45fbc`)

## 1. Non-Forked Cordis Bridge

DeepSeek Harness (`dsh` @ commit `ddefc45fbc`, **MIT** license) is integrated without forking via Cordis overlay configuration:
- **Patch Manifest**: `Resources/DeepSeekBridge/fleet-wazir.cordis.patch.yml` (`profile: sdk`, `DSH_TELEMETRY_DISABLED: "1"`, `FLEET_REMOTE_ONLY: "1"`).
- **Bridge Entrypoint**: `Resources/DeepSeekBridge/fleet-wazir-bridge.mjs` (NDJSON-RPC over Node built-in modules; zero third-party npm packages).
- **Intercepted Hooks**:
  - `agent/request`
  - `llm/stream`
  - `tools/pre-execute`
  - `tools/execute`
  - `ctx.tools.guard`
  - `session/create`, `session/checkpoint`, `session/restore`, `session/status`, `session/cancel`, `session/close`

## 2. `DeepSeekHarnessRuntimeAdapter` (`C21`–`C28`)

`Sources/FleetCore/MetaOrchestration/DeepSeekHarnessRuntimeAdapter.swift` provides the Swift actor runtime adapter:
- **Session & Task Lifecycle (C22)**: `DeepSeekSessionState` (`created`, `running`, `paused`, `completed`, `cancelled`, `failed`, `closed`) and `DeepSeekTaskState` (`pending`, `running`, `completed`, `cancelled`, `failed`).
- **Subagent Inheritance (C23)**: `DeepSeekSecurityClassification.constrained(byParent:)` guarantees child subagents can never widen permissions (`public < internal < confidential < private < restricted`) or exceed parent token/cost budgets or deadlines.
- **Context Compaction (C24)**: Checks `contextTokensUsed` against `contextWindowLimit` before model dispatch and records `compactionCount` and `lastCompactedAt`.
- **Bounded Retries (C25)**: Classifies transient provider errors and performs bounded retries while tracking `retryAttemptsTotal`.
- **Durable Checkpointing (C26)**: `DeepSeekCheckpoint` persists state to `FleetStorage` for cross-host restore.
- **Cancellation Cascade (C28)**: Cancelling a parent session propagates across child tasks, Wazir capacity leases, and child subagent sessions.
