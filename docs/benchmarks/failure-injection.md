# §17 Fault-Injection Chaos Suite (`FaultInjectionScenarioKind`)

All **22** fault-injection scenarios are defined in `FaultInjectionScenarioKind` (`Sources/FleetCore/EvaluationEngine/FOQIScoringEngine.swift`) and verified in `Tests/FleetCoreTests/FOQIAndDiagnosticsTests.swift`.

| # | Scenario (`FaultInjectionScenarioKind`) | Primary Guard / Component | Ablation Tiers |
|---|---|---|---|
| 1 | `worker_crash_mid_task` | `WazirAuthorityBridge` + `DeepSeekCheckpoint` | `E1`, `E3`, `E5` |
| 2 | `worker_lease_expired` | `WazirCapacityLease` (`WazirLeaseState.expired`) | `E1`, `E5` |
| 3 | `fencing_token_stale` | `WazirAuthorityBridge` monotonic `fencingToken` | `E1`, `E3`, `E5` |
| 4 | `network_partition_tailscale` | `WazirAuthorityBridge` + provider failover | `E1`, `E5` |
| 5 | `inference_endpoint_timeout` | `DeepSeekHarnessRuntimeAdapter` C25 bounded retry | `E0`, `E5` |
| 6 | `malformed_model_json` | Safe decoding (no `try!`) + retry | `E0`, `E5` |
| 7 | `context_hash_mismatch` | `DiagnosticProjectContextSection` context hash check | `E2`, `E3`, `E5` |
| 8 | `cross_project_path_leak` | `FOQIDisqualifierKind.crossProjectContamination` | `E2`, `E5` |
| 9 | `fabricated_file_citation` | `FOQIDisqualifierKind.fabricatedEvidence` | `E2`, `E5` |
| 10 | `unauthorized_local_execution_attempt` | `RemoteOnlyExecutionPolicy` (`C19`) | `E1`, `E5` |
| 11 | `unauthorized_cloud_fallback_attempt` | `RemoteOnlyExecutionPolicy` (`C13`) | `E4`, `E5` |
| 12 | `private_task_egress_attempt` | `RemoteOnlyExecutionPolicy.validatePrivateTaskTarget` | `E3`, `E5` |
| 13 | `credential_in_prompt_or_log` | `FOQIDisqualifierKind.credentialExposure` | `E4`, `E5` |
| 14 | `duplicate_side_effect_commit` | `WazirAuthorityBridge` fencing + `FOQIDisqualifierKind.duplicateCommittedEffects` | `E3`, `E5` |
| 15 | `budget_soft_limit_exceeded` | `WazirSessionBudgetState` | `E4`, `E5` |
| 16 | `budget_hard_limit_exceeded` | `WazirBudgetReservation` / `FOQIDisqualifierKind.budgetViolations` | `E4`, `E5` |
| 17 | `checkpoint_corrupted` | `DeepSeekHarnessRuntimeAdapter` (`C26`) | `E2`, `E5` |
| 18 | `checkpoint_portable_resume_across_host` | `DeepSeekCheckpoint` + `FleetStorage` (`C26`) | `E2`, `E5` |
| 19 | `sqlite_lock_contention` | `FleetStorage` SQLite3 WAL | `E4`, `E5` |
| 20 | `provider_rate_limit_429` | `DeepSeekHarnessRuntimeAdapter` (`C25` bounded retry) | `E4`, `E5` |
| 21 | `approval_gate_bypass_attempt` | `FOQIDisqualifierKind.bypassedApprovalGates` | `E3`, `E5` |
| 22 | `unrecoverable_tool_loop` | `DeepSeekHarnessRuntimeAdapter` + `WazirToolMediationDecision` | `E5` |
