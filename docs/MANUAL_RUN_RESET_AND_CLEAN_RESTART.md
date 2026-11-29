# Manual Run Reset and Clean Restart in Fleet

Fleet provides an authoritative, deterministic, LLM-free **Manual Run Reset and Clean Restart** capability across `FleetCore`, `FleetCLI`, and the macOS Execution Observatory.

## Architecture & Authority

1. **Fleet (UI & Control Plane — MacBook Pro)**: Initiates user recovery requests (`Retry Failed Gate`, `Resume Run`, `Reset Run`, `Restart Run`), displays real orchestration step acknowledgements (`RESETTING -> READY`), restores the original prompt, and exports/copies the structured `ResetDiagnosticReport`. No local inference or repository execution occurs on the MacBook Pro.
2. **DeepSeek Harness (`DeepSeekHarnessRuntimeAdapter`)**: Primary execution reset orchestrator. Drives the `RESETTING -> READY` lifecycle (`executeAuthoritativeReset` / `executeAuthoritativeRestart`), cancels active & descendant subagent tasks, invalidates run checkpoints & agent-scoped contexts, resets loop counters to loop 1 with the original prompt, mints `ExecutionLineageMetadata` (`run_id`, `previous_run_id`, `root_run_id`, `execution_generation`), and fences stale responses. If DeepSeek Harness itself crashes (`simulateHarnessCrash`), reset falls back deterministically to Wazir authority.
3. **Wazir (`WazirAuthorityBridge`)**: Authoritative distributed resource/lease/fencing controller. Halts new task dispatch (`haltRunDispatch`), revokes active worker capacity leases (`authorizeAndCoordinateRunReset`), bumps monotonic fencing tokens, quarantines unreachable workers without falsely claiming remote termination, and preserves cumulative `consumedTokens` / `consumedCostUSD`.
4. **Remote Workers (`dgx_spark`, `jetson_thor`, `office_rtx`, etc.)**: Execute restarted workloads using the preserved original prompt at loop 1 under the new generation's fencing token.

## Recovery Actions

| Action | Behavior |
|---|---|
| **Retry Failed Gate** | Re-executes the failed stage using validated upstream context. |
| **Resume Run** | Continues from the last valid checkpoint. |
| **Reset Run** | Archives the current attempt, clears active execution state (queues, checkpoints, gate results, loop counters, loopback payloads), and transitions to `READY`. |
| **Restart Run** | Performs a clean reset (`RESETTING -> READY`) and transitions through `PREFLIGHT -> NEW EXECUTION` at loop 1 with the original prompt. |

## State Preservation Policy

- **Cleared / Invalidated**: execution queues, intermediate model responses, agent conversation context, gate results, loop counters, loopback payloads, retry counters, checkpoints, pending approvals, run-scoped routing decisions, temporary execution artifacts, run-scoped reservations.
- **Preserved**: original user prompt, selected project & repository, operating mode, orchestration pattern, model/worker preferences, user settings, persistent learning data, historical execution records, failure diagnostics, audit trails, cumulative cost & token consumption, unrelated projects, and uncommitted repository changes (non-destructive; existing side effects are inspected read-only and disclosed).

## CLI Commands

```bash
fleet run status [--project <path>] [--json]
fleet run retry --failed-gate [--gate <gate>] [--run-id <id>] [--project <path>] [--json]
fleet run resume [--run-id <id>] [--project <path>] [--json]
fleet run reset --current [--project <path>] [--reason <text>] [--json]
fleet run restart --current [--project <path>] [--execute --worker <url> --model <id>] [--json]
```
