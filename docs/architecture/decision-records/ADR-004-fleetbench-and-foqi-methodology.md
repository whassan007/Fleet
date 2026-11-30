# ADR-004: FleetBench and FOQI §18 Evaluation Methodology (Gate ⛔3)

- **Status**: Accepted
- **Date**: 2026-11-29
- **Gate**: ⛔3 (Evaluation & Chaos Verification)
- **Owners**: `Sources/FleetCore/EvaluationEngine/FOQIScoringEngine.swift`, `Tests/FleetCoreTests/FOQIAndDiagnosticsTests.swift`, `Sources/FleetCore/CommandRuntime/ControlPlaneRuntime.swift`

## Context

Evaluating multi-host orchestration requires an objective, tamper-resistant quality index that:
1. Integrates with Fleet's existing Experiment Lab and `/benchmark` command surface rather than inventing a disconnected harness.
2. Never synthesizes missing metrics (missing dimensions must report `"Not measured"`).
3. Enforces hard disqualifiers for safety, privacy, and correctness violations.
4. Supports controlled ablations (`E0`–`E5`) and fault-injection chaos testing (§17).

## Decision

1. **Extend Experiment Lab & `/benchmark`**:
   - FleetBench extends Fleet's existing Experiment Lab workspace and `/benchmark` command in `ControlPlaneRuntime` (`FleetFeatureFlags.fleetbench`).
2. **FOQI §18 Scoring (`FOQIScoringEngine`)**:
   - **8 Weighted Dimensions** (`FOQIDimensionKind`, weights summing to `1.00`):
     - `verified_task_completion`: `0.25` (25%)
     - `project_and_context_integrity`: `0.20` (20%)
     - `reliability_and_recovery`: `0.15` (15%)
     - `resource_and_energy_efficiency`: `0.10` (10%)
     - `tool_execution_reliability`: `0.10` (10%)
     - `evidence_accuracy`: `0.10` (10%)
     - `remote_open_weight_utilization`: `0.05` (5%)
     - `human_intervention_required`: `0.05` (5%)
   - **10 Mandatory Disqualifiers** (`FOQIDisqualifierKind`):
     `cross_project_contamination`, `fabricated_evidence`, `unauthorized_macbook_execution`, `unauthorized_cloud_inference`, `credential_exposure`, `duplicate_committed_effects`, `budget_violations`, `unauthorized_transactions_or_deployments`, `unrecoverable_workflow_corruption`, `bypassed_approval_gates`.
     Triggering any disqualifier forces `disqualified = true` and `qualifiedScore = 0`.
3. **Controlled Ablations (`E0`–`E5`)**:
   - `FleetBenchExperimentSpec.allExperiments` defines 6 progressive tiers (`E0` Baseline Unsupervised through `E5` Full Meta-Harness & Chaos Suite) with explicit `FleetFeatureFlags`, `targetTaskCount`, `faultScenarios`, and `minimumQualifiedFOQI` thresholds (`55.0` to `92.0`).
4. **22 Fault-Injection Scenarios (§17)**:
   - `FaultInjectionScenarioKind.allCases` defines all 22 chaos scenarios covering worker crashes, lease expiry, stale fencing tokens, Tailscale partitions, timeouts, malformed JSON, context hash mismatches, path leaks, fabricated citations, unauthorized local/cloud/private egress, credential leaks, duplicate commits, budget limits, checkpoint corruption/portability, SQLite lock contention, 429 rate limits, approval bypasses, and tool loops.

## Consequences

- Every FleetBench run produces a reproducible `FleetOrchestrationQualityIndex` snapshot in `Governance` (`FleetWorkspaces.swift`) and `/benchmark`.
- Regression or safety violations are immediately surfaced as `0.0% (Disqualified)` rather than masked by weighted averages.
