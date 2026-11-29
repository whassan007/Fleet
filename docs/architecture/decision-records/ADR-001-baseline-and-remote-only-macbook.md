# ADR-001: Baseline Configuration and Remote-Only MacBook Control Plane (Gate ⛔0)

- **Status**: Accepted
- **Date**: 2026-11-29
- **Gate**: ⛔0 (Baseline & Remote-Only MacBook)
- **Owners**: `Sources/FleetCore/Config.swift`, `Sources/FleetCore/DefaultFleet.swift`, `Sources/FleetCore/ControlPlane/RemoteOnlyExecutionGuard.swift`

## Context

The primary control-plane workstation (`macbook`) is a 24 GB Apple Silicon MacBook Pro. Running local LLM inference or heavy coding workloads on a 24 GB control-plane host starves macOS, Xcode/Swift builds, and Fleet's SwiftUI control plane, while risking silent fallback to local loopback endpoints (`127.0.0.1`, `localhost`).

At the same time, Fleet's default configuration must remain safe by default (`dryRunByDefault = true`, `pollIntervalSeconds = 10`) and allow Fleet's own Swift self-build/test verification (`swift test --build-system native`, `./scripts/bundle.sh`) on `macbook` as an explicit control-plane exception.

## Decision

1. **Disable Local Inference Runtimes on `macbook`**:
   - In `DefaultFleet.swift`, `macbook` (`isLocal: true`) disables local inference runtimes (`ollama` and `lmstudio` with `enabled: false`).
   - `FleetFeatureFlags.remoteOnlyExecution` defaults to `true` (`remote_only_execution` in `hosts.json`), and `FleetFeatureFlags.rollbackToSafeBaseline()` never re-enables local MacBook inference.
2. **Enforce `RemoteOnlyExecutionPolicy` (C19)**:
   - `RemoteOnlyExecutionPolicy` (`Sources/FleetCore/ControlPlane/RemoteOnlyExecutionGuard.swift`) blocks local inference endpoints (`localhost`, `127.0.0.1`, `::1`, `0.0.0.0`, or `hostID == "macbook"`) with `RemoteExecutionPolicyViolation.localInferenceDenied`.
   - Local shell workload execution is denied with `RemoteExecutionPolicyViolation.localWorkloadExecutionDenied`, while sanctioned control-plane operations (SSH transport, git metadata reads, Wazir/DeepSeek supervision, and local MacBook Fleet self-build/test) are permitted.
3. **Safe Defaults**:
   - `FleetConfig.dryRunByDefault` defaults to `true`.
   - `FleetConfig.pollIntervalSeconds` defaults to `10` (minimum enforced: `5` seconds).
4. **Verified Remote Runtimes & Studio MLX `:8081`**:
   - `RuntimeKind.mlx` defaults to port `8081` (`studio` MLX verified at `:8081`, 47.8 tok/s in `reports/qualification/model-qualification.json`).
   - Remote inference workers (`jetson`, `dgx`, `gb10`, `studio`, `rtx`, `legion`) serve all model workloads.
5. **🔒 Private Task Definition**:
   - Tasks marked `DeepSeekSecurityClassification.private` (`🔒`) or `privacySensitive == true` must execute exclusively on authorized LAN/Tailscale open-weight cluster workers (`dgx`, `jetson`, `studio`, `rtx`, `gb10`, `legion`).
   - `RemoteOnlyExecutionPolicy.validatePrivateTaskTarget(...)` denies cloud providers or unauthorized targets with `RemoteExecutionPolicyViolation.privateTaskEgressDenied`.

## Consequences

- `macbook` remains responsive as a pure control-plane supervisor and Swift build/test host.
- All inference traffic is routed to verified remote workers (`studio`, `dgx`, `rtx`, `jetson`, etc.), with `RemoteOnlyAuditEvent` records persisted in `FleetStorage`.
- Any attempt to route `🔒` private tasks to cloud providers is blocked at the policy layer and triggers a FOQI disqualifier (`unauthorized_cloud_inference`).
