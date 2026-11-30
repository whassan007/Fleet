# Harness Comparison (`E0`–`E5` Architecture Matrix)

This document contrasts the orchestration capabilities across the `FleetBenchExperimentSpec` ablation tiers (`E0`–`E5`) defined in `Sources/FleetCore/EvaluationEngine/FOQIScoringEngine.swift`.

| Capability | `E0` Baseline | `E1` Wazir | `E2` DeepSeek | `E3` Combined | `E4` Adaptive | `E5` Full Chaos |
|---|---|---|---|---|---|---|
| Remote-Only MacBook (`C19`) | Yes | Yes | Yes | Yes | Yes | Yes |
| Wazir Fenced Leases (`C03`/`C27`) | No | Yes | No | Yes | Yes | Yes |
| Provider Failover | No | Yes | No | Yes | Yes | Yes |
| DeepSeek Cordis Bridge (`C21`–`C25`) | No | No | Yes | Yes | Yes | Yes |
| Portable Checkpoints (`C26`) | No | No | Yes | Yes | Yes | Yes |
| Automatic Recovery | No | No | Yes | Yes | Yes | Yes |
| Hierarchical Budgets (`C05`) | No | No | No | No | Yes | Yes |
| Adaptive & Energy-Aware Routing | No | No | No | No | Yes | Yes |
| Continuous Optimization | No | No | No | No | No | Yes |
| Target Task Count | 20 | 25 | 25 | 30 | 40 | 50 |
| Minimum Qualified FOQI | `55.0` | `70.0` | `75.0` | `82.0` | `88.0` | `92.0` |

Note: Empirical FOQI scores for `E0`–`E5` are populated only when `/benchmark` runs execute against live tasks; unexecuted dimensions report `"Not measured"`.
