# Operations Runbook: Evidence-Driven Model Routing

`EvidenceDrivenRoutingEngine` ranks `(modelID, hostID)` pairs using historical `RoutingEvidenceSample` metrics:

$$\text{score} = w_q \cdot \text{successRate} + w_l \cdot (1 - \text{latencyPenalty}) + w_c \cdot (1 - \text{costPenalty})$$

## Hard Filters Applied Before Scoring

- Host must be in `FleetPolicyConstraints.availableHostIDs`
- Model must be in `FleetPolicyConstraints.availableModelIDs`
- Host free memory must satisfy `modelRequiredMemoryGB`
- Cloud models are excluded when `offline_air_gapped` or `allowCloudModels == false`
- **C19 Remote-Only Control-Plane Guard**: `RemoteOnlyExecutionPolicy` blocks `macbook` and loopback endpoints (`127.0.0.1`, `localhost`, `::1`, `0.0.0.0`); local inference runtimes on `macbook` are disabled in `DefaultFleet.swift`.
- **C13 🔒 Private Task Egress Guard**: Tasks classified as `DeepSeekSecurityClassification.private` (`🔒`) or `privacySensitive == true` are restricted by `RemoteOnlyExecutionPolicy.validatePrivateTaskTarget(...)` to authorized LAN/Tailscale open-weight workers (`dgx`, `jetson`, `studio`, `rtx`, `gb10`, `legion`).
- **C06 / C27 Wazir Mediation**: All model dispatches require `WazirAuthorityBridge` mediation and an active fenced `WazirCapacityLease`.

## Verified Phase 0 Worker & Model Tiers

From `reports/qualification/model-qualification.json` (`2026-11-29T02:34:18Z`) and `reports/qualification/worker-qualification.json`:
- **Primary Multi-Turn + Tool-Calling**:
  - `studio` (`mlx` `:8081`, `Qwen3-Coder-30B-A3B-Instruct-MLX-4bit`): `47.8 tok/s` (`1130.4 ms`)
  - `dgx` (`ollama`, `qwen3-coder:30b`): `11.1 tok/s` (`7780.2 ms`)
  - `rtx` (`ollama`, `qwen3-coder:30b`): `5.0 tok/s` (`18835.1 ms`)
- **Single-Turn Tool-Calling**: `rtx` (`ollama`, `gpt-oss:20b`): `2.9 tok/s` (`41894.5 ms`, `multi_turn_ok: false`)
- **Single-Turn Non-Tool**: `dgx` (`ollama`, `qwen3.6:35b-a3b-q8_0`): `7.3 tok/s` (`16352.0 ms`, `multi_turn_ok: false`, `tool_calling_ok: false`)
- **Degraded / Offline / Disabled**: `jetson` timed out on `qwen3-coder:30b` and `qwen3.6:35b-a3b-q8_0`; `gb10` and `legion` offline; `macbook` disabled.
