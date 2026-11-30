# §4 Single-Scheduler Ownership

## 1. Authority Split

To eliminate split-brain scheduling, Fleet and Wazir divide responsibilities cleanly:

| Domain | Owner | Mechanism |
|---|---|---|
| Goal admission, capacity leases, fencing tokens | **Wazir (`WazirAuthorityBridge`)** | `localhost:4800` HTTP/SSE boundary; `WazirCapacityLease` |
| Budget reservation & reconciliation | **Wazir (`WazirAuthorityBridge`)** | `WazirBudgetReservation` / `WazirSessionBudgetState` |
| Model & tool mediation | **Wazir + `RemoteOnlyExecutionPolicy`** | `WazirModelMediationDecision`, `WazirToolMediationDecision` |
| Agent loop, compaction, retries, checkpoints | **DeepSeek Harness (`dsh` + adapter)** | `DeepSeekHarnessRuntimeAdapter` via Cordis NDJSON-RPC |
| macOS UI, SQLite WAL persistence, SSH transport | **Fleet (`FleetCore`, `Fleet`, `FleetCLI`)** | `ControlPlaneRuntime`, `FleetStorage` |

## 2. Retirement of `wa fleet sync`

`wa fleet sync` is **frozen and retired**. All worker state, lease grants, and goal dispatches flow through `WazirAuthorityBridge` inside `ControlPlaneRuntime`, ensuring a single source of truth for active leases (`wazirActiveLeases`) and monotonic fencing tokens (`fencingToken`).

## 3. Fencing Token Enforcement (C03 / C27)

Every remote worker execution requires an active `WazirCapacityLease` with a monotonic `fencingToken`. Stale or missing leases are rejected with `RemoteExecutionPolicyViolation.unleasedWorkerExecutionDenied` or `WazirAuthorityError`, preventing duplicate committed effects across network partitions or worker restarts.
