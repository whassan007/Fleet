# Remaining Defects & Blockers

1. **ProductMaturityAndResilienceTests (`m4OrHigherPercent`)**: `OutcomeDrivenQualityEngine` / `ProductMaturityAndResilienceEngine` from `a847ea1` reports `m4OrHigherPercent = 100.0` for Fleet's declared feature records, whereas `fleet/qa-dashboard-switching`'s `ProductMaturityAndResilienceTests.swift:18-19` expects `0.0` until verified.
2. **Offline Overflow Endpoints**: `dgx_lms` (`:1234`) and `rtx_ollama` (`:11434`) were offline during the Wave 0 probe.
3. **10 Minor Test Issues**: 490 tests across 56 suites ran in `task-915` with 10 issues remaining to align test expectations with the unified `a847ea1` + `qa-dashboard-switching` merge.
