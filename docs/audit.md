# Fleet × Wazir × DeepSeek Harness — §25 Architecture & Qualification Audit

- **Worktree**: `/Users/example/Code/Fleet-wazir-deepseek`
- **Baseline Date**: 2026-11-29
- **Policy Compliance**: Zero runtime traps (`Dictionary(uniqueKeysWithValues:)` / `try!` avoided on external data), `FleetStorage` SQLite3 WAL persistence, zero new third-party SwiftPM dependencies (`Package.swift`), and zero real IP addresses or secrets committed.

## 1. Gate Summary (⛔0 – ⛔3)

| Gate | Decision Record | Status | Summary |
|---|---|---|---|
| **⛔0** | [ADR-001](architecture/decision-records/ADR-001-baseline-and-remote-only-macbook.md) | Accepted & Implemented | 24 GB `macbook` local runtimes disabled; `RemoteOnlyExecutionPolicy` active (`remoteOnlyExecution = true`, `dryRunByDefault = true`, `pollIntervalSeconds = 10`); `studio` MLX `:8081` verified; `🔒` private tasks restricted to LAN/Tailscale open-weight cluster workers. |
| **⛔1** | [ADR-002](architecture/decision-records/ADR-002-wazir-single-scheduler-and-licensing.md) | Accepted & Implemented | Wazir (`v0.5.0`, AGPL-3.0) isolated behind `localhost:4800` HTTP/SSE boundary; `wa fleet sync` frozen/retired; `WazirAuthorityBridge` enforces §4 single-scheduler ownership; C01 5s heartbeat / 10s poll correction; DeepSeek Harness (`ddefc45fbc`, MIT) integrated via non-forked Cordis bridge (`Resources/DeepSeekBridge/`). |
| **⛔2** | [ADR-003](architecture/decision-records/ADR-003-zero-new-third-party-dependencies.md) | Accepted & Verified | 0 new third-party dependencies in `Package.swift`; license boundaries documented in `reports/qualification/license-review.json`. |
| **⛔3** | [ADR-004](architecture/decision-records/ADR-004-fleetbench-and-foqi-methodology.md) | Accepted & Implemented | `FOQIScoringEngine` implements 8 FOQI §18 weights, 10 mandatory disqualifiers, `E0`–`E5` ablations, and all 22 §17 fault-injection scenarios extending Experiment Lab and `/benchmark`. |

## 2. Live Worker & Model Probe Findings (Phase 0)

Measured in `reports/qualification/model-qualification.json` (`2026-11-29T02:34:18Z`) and `reports/qualification/worker-qualification.json`:
- **Online & Verified**:
  - `studio` (`mlx` `:8081`, `Qwen3-Coder-30B-A3B-Instruct-MLX-4bit`): `VERIFIED`, multi-turn `true`, tool-calling `true`, usage `true`, `1130.4 ms`, `47.8 tok/s`.
  - `dgx` (`ollama`, `qwen3-coder:30b`): `VERIFIED`, multi-turn `true`, tool-calling `true`, usage `true`, `7780.2 ms`, `11.1 tok/s`.
  - `dgx` (`ollama`, `qwen3.6:35b-a3b-q8_0`): `VERIFIED`, multi-turn `false`, tool-calling `false`, usage `true`, `16352.0 ms`, `7.3 tok/s`.
  - `rtx` (`ollama`, `qwen3-coder:30b`): `VERIFIED`, multi-turn `true`, tool-calling `true`, usage `true`, `18835.1 ms`, `5.0 tok/s`.
  - `rtx` (`ollama`, `gpt-oss:20b`): `VERIFIED`, multi-turn `false`, tool-calling `true`, usage `true`, `41894.5 ms`, `2.9 tok/s`.
- **Online with Model Timeout**:
  - `jetson` (`ollama`): `qwen3-coder:30b` timed out (`93604.3 ms`); `qwen3.6:35b-a3b-q8_0` timed out (`45018.1 ms`).
- **Offline**: `gb10`, `legion`.
- **Disabled (Control-Plane Only)**: `macbook` (`ollama` & `lmstudio` disabled).

## 3. Verification Artifacts

- `reports/qualification/capability-matrix.json`
- `reports/qualification/wazir-qualification.json`
- `reports/qualification/deepseek-qualification.json`
- `reports/qualification/worker-qualification.json`
- `reports/qualification/model-qualification.json`
- `reports/qualification/license-review.json`
