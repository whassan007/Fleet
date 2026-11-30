# Fleet Quality Center — Scoring Methodology & Integrity Specification (Policy v3.0.0)

## 1. Policy Versioning & Migration (`v2.0.0` → `v3.0.0`)

Fleet Quality Center enforces **Scoring Policy v3.0.0** (`ScoringPolicyMigrationInfo.v3`).

### What Changed from `v2.0.0`
- **No Silent Passing for Unexecuted Dimensions**: In `v2.0.0`, dimensions not inspected by `RealRepositoryAuditScanner` defaulted to `.verifiedPass` (100/100) whenever zero findings existed in that dimension. In `v3.0.0`, any dimension without executed verification evidence remains **Unverified** (`currentVerifiedScore = nil`, `evidenceCoveragePercent = 0%`, `confidence = 0.0`).
- **Reproducible Feature Maturity Scoring**: In `v2.0.0`, `featureMaturity` received a flat `0.5` (50/100) whenever `0 < m4Plus < total`. In `v3.0.0`, feature maturity is computed deterministically from M0–M5 criteria weighted by criticality.
- **Separation of Evidence Coverage and Audit Confidence**: Coverage measures the weighted share of selected criteria that actually executed checks; Confidence measures the weighted mean criterion confidence (penalizing unexecuted dimensions and discovery-only test checks).
- **Mandatory Gate → Remediation Coupling**: Every failed mandatory release gate and every critical feature below M4 automatically generates a prioritized remediation action.
- **Honest Improvement Loop Accounting**: Zero-progress loops (`Δ <= 0` and `0` findings closed) are classified as `NO PROGRESS` rather than `VERIFIED`, and stalled loops trigger stop/replan.

---

## 2. Separated Quality Measurements

All Quality Center views derive from a single immutable `OutcomeQualityCommandCenterSnapshot` exposing eight separated measurements (`SeparatedQualityMeasurements`):

1. **Engineering Quality**:
   $$\text{EngineeringQuality} = \frac{\sum_{d \in E_{\text{assessed}}} s_d \cdot w_d}{\sum_{d \in E_{\text{assessed}}} w_d}$$
   Only assessed engineering dimensions enter the denominator; unexecuted dimensions are tracked explicitly in Evidence Coverage.
2. **Functional Correctness**: Requires actual test execution (`executedTestSummary`). Test-file discovery alone never awards a passing functional score.
3. **Product Completeness**:
   $$\text{ProductCompleteness} = 0.6 \times \text{M4+Ratio\%} + 0.4 \times \text{WeightedFeatureMaturity}$$
4. **Feature Maturity (M0–M5)**:
   - Level points: `M0 = 0`, `M1 = 20`, `M2 = 40`, `M3 = 60`, `M4 = 85`, `M5 = 100`.
   - Criticality weights: `Critical = 3.0`, `High = 2.0`, `Standard = 1.0`.
   - Formula:
     $$\text{WeightedFeatureMaturity} = \frac{\sum_{f} \text{points}(f.\text{maturity}) \cdot \text{weight}(f.\text{criticality})}{\sum_{f} \text{weight}(f.\text{criticality})}$$
5. **Evidence Coverage**:
   $$\text{EvidenceCoverage} = \frac{\sum_{d \in S} \text{dimCoverage}_d \cdot w_d}{\sum_{d \in S} w_d}$$
   Computed over **all** selected applicable dimensions $S$ (unexecuted dimensions contribute `0%`).
6. **Audit Confidence**:
   $$\text{AuditConfidence} = \frac{\sum_{d \in S} \text{dimConfidence}_d \cdot w_d}{\sum_{d \in S} w_d}$$
   Discovery-only test checks are capped at `0.45`; unexecuted checks contribute `0.0`.
7. **Release Readiness**: Derived strictly from mandatory release gates (`Ready`, `Conditional`, `Blocked`, `Unverified`). An aggregate score never overrides a failed mandatory gate.
8. **Improvement Effectiveness**: Tracks verified progress iterations, stalled/no-progress loops, failed runs, net verified delta, and automatic stall detection (`consecutiveNoImprovement` / `duplicatePromptRejected`).

---

## 3. Project-Specific Quality Profiles

Profiles are versioned (`v3.0.0`) and normalized to **100%** total weight:
- **Generic Software**: 15 core dimensions summing to 100%.
- **Gaming & Educational Software**: 15 core dimensions (84%) + 5 domain dimensions (16%):
  - `educational_effectiveness` (4%)
  - `gameplay_completeness` (4%)
  - `content_quality` (3%)
  - `engagement` (2%)
  - `platform_readiness` (3%)

---

## 4. Assessment States & Pre-Publication Integrity Validation

Before publishing any assessment snapshot, `QualityScoringIntegrityValidator` enforces all 12 mandatory rules and assigns an explicit `QualityAssessmentState`:
- `Not Assessed`, `Running`, `Partially Assessed`, `Unverified`, `Inconsistent`, `Verified`, `Failed`, `Stale`.

An assessment with any integrity violation is downgraded to `Inconsistent` and **never** published as `Verified`.

---

## 5. Fleet Orchestration Quality Index (FOQI §18)

For multi-host orchestration and FleetBench runs (`/benchmark`), `FOQIScoringEngine` (`Sources/FleetCore/EvaluationEngine/FOQIScoringEngine.swift`) computes `FleetOrchestrationQualityIndex` using the same no-synthetic-metrics principle:

- **8 Weighted Dimensions (`FOQIDimensionKind`, summing to `1.00`)**:
  - `verified_task_completion` (`0.25`)
  - `project_and_context_integrity` (`0.20`)
  - `reliability_and_recovery` (`0.15`)
  - `resource_and_energy_efficiency` (`0.10`)
  - `tool_execution_reliability` (`0.10`)
  - `evidence_accuracy` (`0.10`)
  - `remote_open_weight_utilization` (`0.05`)
  - `human_intervention_required` (`0.05`)
  Unmeasured dimensions remain `nil` and display `"Not measured"`.
- **10 Mandatory Disqualifiers (`FOQIDisqualifierKind`)**: `cross_project_contamination`, `fabricated_evidence`, `unauthorized_macbook_execution`, `unauthorized_cloud_inference`, `credential_exposure`, `duplicate_committed_effects`, `budget_violations`, `unauthorized_transactions_or_deployments`, `unrecoverable_workflow_corruption`, `bypassed_approval_gates`. Triggering any disqualifier forces `disqualified = true` and `qualifiedScore = 0`.
- **FleetBench Integration**: `FleetBenchExperimentSpec.allExperiments` (`E0`–`E5`) and `FaultInjectionScenarioKind.allCases` (22 §17 scenarios) are surfaced in `FleetWorkspaces.swift` (`governanceFOQISummarySection`) and `/benchmark`. See [FleetBench Methodology](benchmarks/fleetbench-methodology.md).
