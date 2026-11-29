# Worker & Model Comparison (Phase 0 Measured Baseline)

All measurements below are taken directly from `reports/qualification/model-qualification.json` (`2026-11-29T02:34:18Z`). No unmeasured models or synthetic throughput numbers are included.

## 1. Measured Model Probe Results

| Worker ID | Runtime | Model | Status | Multi-Turn | Tool Calling | Usage Reporting | Latency (ms) | Throughput (tok/s) |
|---|---|---|---|---|---|---|---|---|
| `studio` | `mlx` (`:8081`) | `Qwen3-Coder-30B-A3B-Instruct-MLX-4bit` | `VERIFIED` | `true` | `true` | `true` | `1130.4` | `47.8` |
| `dgx` | `ollama` | `qwen3-coder:30b` | `VERIFIED` | `true` | `true` | `true` | `7780.2` | `11.1` |
| `dgx` | `ollama` | `qwen3.6:35b-a3b-q8_0` | `VERIFIED` | `false` | `false` | `true` | `16352.0` | `7.3` |
| `rtx` | `ollama` | `qwen3-coder:30b` | `VERIFIED` | `true` | `true` | `true` | `18835.1` | `5.0` |
| `rtx` | `ollama` | `gpt-oss:20b` | `VERIFIED` | `false` | `true` | `true` | `41894.5` | `2.9` |
| `jetson` | `ollama` | `qwen3-coder:30b` | `FAILED` (timed out) | — | — | — | `93604.3` | — |
| `jetson` | `ollama` | `qwen3.6:35b-a3b-q8_0` | `FAILED` (timed out) | — | — | — | `45018.1` | — |

## 2. Routing Implications

- **Primary Coding & Tool-Calling Tier**: `studio` (`mlx` `:8081`, `47.8 tok/s`) and `dgx` (`qwen3-coder:30b`, `11.1 tok/s`) are both `VERIFIED` with `multi_turn_ok: true`, `tool_calling_ok: true`, and `usage_reporting_ok: true`.
- **Secondary / Overflow Tier**: `rtx` (`qwen3-coder:30b`, `5.0 tok/s`) is `VERIFIED` for multi-turn + tool-calling; `rtx` (`gpt-oss:20b`, `2.9 tok/s`) supports single-turn tool-calling (`multi_turn_ok: false`).
- **Non-Tool-Calling Tier**: `dgx` (`qwen3.6:35b-a3b-q8_0`, `7.3 tok/s`) is `VERIFIED` for single-turn non-tool tasks (`multi_turn_ok: false`, `tool_calling_ok: false`).
- **Degraded / Offline**: `jetson` timed out on both `qwen3-coder:30b` and `qwen3.6:35b-a3b-q8_0`; `gb10` and `legion` were offline during Phase 0; `macbook` local runtimes are disabled per [ADR-001](../architecture/decision-records/ADR-001-baseline-and-remote-only-macbook.md).
