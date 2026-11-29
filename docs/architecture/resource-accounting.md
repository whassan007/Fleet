# Resource & Budget Accounting

## 1. Two-Phase Budget Reservation & Reconciliation

`WazirAuthorityBridge` (`Sources/FleetCore/ControlPlane/WazirAuthorityBridge.swift`) enforces hierarchical session budgets (`WazirSessionBudgetState`, default `maxTokens: 250_000`, `maxCostUSD: 25.0`):
1. **Reserve**: Before dispatching a model call, `WazirBudgetReservation` reserves `reservedTokens` and `reservedCostUSD` against `remainingTokens` and `remainingCostUSD` (`max - consumed - reserved`).
2. **Reconcile**: After completion, `actualTokens` and `actualCostUSD` are recorded and `reconciled = true` releases any unused reservation back to the session pool.
3. **Subagent Inheritance**: `DeepSeekHarnessRuntimeAdapter` ensures child subagent sessions never exceed their parent session's `remainingTokens`, `remainingCostUSD`, or `deadline`.

## 2. Token & Throughput Telemetry

Live model probes in `reports/qualification/model-qualification.json` capture `prompt_tokens`, `completion_tokens`, `total_tokens`, `prompt_tokens_details.cached_tokens`, `latency_ms`, and `effective_tok_per_s`:
- `studio` (`mlx` `:8081`): `47.8 tok/s` (`1130.4 ms`, 5 cached tokens)
- `dgx` (`ollama`, `qwen3-coder:30b`): `11.1 tok/s` (`7780.2 ms`)
- `dgx` (`ollama`, `qwen3.6:35b-a3b-q8_0`): `7.3 tok/s` (`16352.0 ms`)
- `rtx` (`ollama`, `qwen3-coder:30b`): `5.0 tok/s` (`18835.1 ms`)
- `rtx` (`ollama`, `gpt-oss:20b`): `2.9 tok/s` (`41894.5 ms`)

## 3. Energy-Aware & Adaptive Scheduling

Under `FleetFeatureFlags.hierarchicalBudgets` and `FleetFeatureFlags.energyAwareScheduling` (FleetBench `E4`–`E5`), `FOQIDimensionKind.resourceAndEnergyEfficiency` (10% weight) and `FOQIDimensionKind.remoteOpenWeightUtilization` (5% weight) score cost/energy efficiency and preference for verified remote open-weight workers over cloud APIs.
