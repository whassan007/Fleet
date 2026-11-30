# ADR-002: Wazir Single-Scheduler Ownership, Licensing Boundary, and DeepSeek Cordis Bridge (Gate ⛔1)

- **Status**: Accepted
- **Date**: 2026-11-29
- **Gate**: ⛔1 (Wazir Single-Scheduler & Licensing)
- **Owners**: `Sources/FleetCore/ControlPlane/WazirAuthorityBridge.swift`, `Sources/FleetCore/MetaOrchestration/DeepSeekHarnessRuntimeAdapter.swift`, `Resources/DeepSeekBridge/`

## Context

Integrating Wazir (`v0.5.0`, licensed under **AGPL-3.0**) and DeepSeek Harness (`dsh` @ commit `ddefc45fbc`, licensed under **MIT**) into Fleet (**PolyForm-NC**) introduces two architectural risks:
1. **License Contamination**: Linking or vendoring AGPL-3.0 Wazir code into Fleet's Swift targets would violate PolyForm-NC / proprietary boundary rules.
2. **Split-Brain Scheduling**: Running Wazir's `wa fleet sync` alongside Fleet's own scheduler creates competing task queues, stale worker heartbeats, and duplicate side-effect commits.

## Decision

1. **Strict Process & HTTP/SSE Boundary for Wazir (`v0.5.0`, AGPL-3.0)**:
   - Wazir runs as an external, out-of-process supervisor communicating over a local HTTP/SSE boundary at `localhost:4800` (no AGPL-3.0 code is compiled or linked into `FleetCore`, `Fleet`, or `FleetCLI`).
   - `wa fleet sync` is **frozen/retired** as a competing scheduler path.
2. **§4 Single-Scheduler Ownership via `WazirAuthorityBridge`**:
   - `WazirAuthorityBridge` (`Sources/FleetCore/ControlPlane/WazirAuthorityBridge.swift`) is the single authority for goal registration (`WazirGoalRegistration`), capacity leases with monotonic fencing tokens (`WazirCapacityLease`), budget reservations (`WazirBudgetReservation`), and model/tool mediation (`WazirModelMediationDecision`, `WazirToolMediationDecision`).
   - Fleet owns macOS UI, SQLite WAL persistence (`FleetStorage`), SSH/remote runtime execution, and SwiftUI workspaces; Wazir owns scheduling authority, fencing tokens, and mediation decisions.
3. **C01 Heartbeat & Poll Interval Correction**:
   - Worker heartbeat cadence is **5 seconds** (`5s`), while `FleetConfig.pollIntervalSeconds` is **10 seconds** (`10s`, minimum 5s), eliminating heartbeat/poll aliasing and premature lease expiry.
4. **DeepSeek Harness (`ddefc45fbc`, MIT) via Non-Forked Cordis Bridge**:
   - DeepSeek Harness is integrated without forking via `Resources/DeepSeekBridge/fleet-wazir.cordis.patch.yml` and `Resources/DeepSeekBridge/fleet-wazir-bridge.mjs` over NDJSON-RPC (`dsh --profile sdk --patch Resources/DeepSeekBridge/fleet-wazir.cordis.patch.yml`).
   - `DeepSeekHarnessRuntimeAdapter` (`Sources/FleetCore/MetaOrchestration/DeepSeekHarnessRuntimeAdapter.swift`) mediates all `agent/request`, `llm/stream`, `tools/pre-execute`, `tools/execute`, `ctx.tools.guard`, and `session/*` lifecycle hooks through `WazirAuthorityBridge` and `RemoteOnlyExecutionPolicy`.

## Consequences

- Zero AGPL-3.0 code enters Fleet's Swift binary; the HTTP/SSE boundary at `localhost:4800` preserves license isolation.
- Single-scheduler ownership eliminates split-brain execution and ensures every worker task carries a valid monotonic `fencingToken`.
- DeepSeek Harness upgrades remain clean because integration is declarative via the Cordis patch overlay.
