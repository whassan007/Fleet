# Wazir Integration Architecture (`v0.5.0`)

## 1. Process & License Boundary

Wazir (`v0.5.0`) is licensed under **AGPL-3.0**, whereas Fleet is licensed under **PolyForm-NC**. Per [ADR-002](decision-records/ADR-002-wazir-single-scheduler-and-licensing.md):
- Wazir runs strictly out-of-process as a local control-plane supervisor listening on `localhost:4800` (HTTP/SSE).
- No AGPL-3.0 source files or libraries are compiled into `FleetCore`, `Fleet`, or `FleetCLI`.
- `wa fleet sync` is **frozen/retired** so Wazir and Fleet never run competing schedulers.

## 2. `WazirAuthorityBridge` Responsibilities

`Sources/FleetCore/ControlPlane/WazirAuthorityBridge.swift` is the Swift actor interface representing Wazir's authority inside `ControlPlaneRuntime`:
1. **Goal Registration (`WazirGoalRegistration`)**: Tracks active goals (`/goal`) with project, run, and session bindings.
2. **Fenced Capacity Leases (`WazirCapacityLease`)**: Issues leases with monotonically increasing `fencingToken: UInt64`, `workerID`, `hostID`, `modelID`, and `expiresAt` (`WazirLeaseState`: `active`, `released`, `revoked`, `expired`).
3. **Budget Reservation & Reconciliation (`WazirBudgetReservation`, `WazirSessionBudgetState`)**: Reserves `reservedTokens` and `reservedCostUSD` before inference, then reconciles `actualTokens` and `actualCostUSD` after completion.
4. **Model & Tool Mediation (`WazirModelMediationRequest` / `Decision`, `WazirToolMediationRequest` / `Decision`)**: Enforces `RemoteOnlyExecutionPolicy` (C19), `🔒` private task egress rules (C13), and lease validity (C27).
5. **Distributed Worker Failover & Workspace Synchronization (`allocateReplacementWorker`)**: Discovers authorized remote workers, filters by capability/quality/memory/tools/repo/security/quota/7-scope circuit breakers, ranks by expected cost and time per validated result (`IntelligentWorkerFailoverSelector`), avoids correlated failure domains, synchronizes the authorized repository workspace, revokes obsolete task leases, and issues a fenced replacement lease.
6. **Audit Trail (`WazirAuditEntry`)**: Persists mediation and lease events into `FleetStorage` SQLite WAL.

## 3. Heartbeat & Poll Cadence (C01)

- Worker heartbeats operate on a **5-second** (`5s`) interval.
- `FleetConfig.pollIntervalSeconds` defaults to **10 seconds** (`10s`, minimum `5s` enforced by `FleetConfig.validate()`), preventing heartbeat/poll aliasing.
