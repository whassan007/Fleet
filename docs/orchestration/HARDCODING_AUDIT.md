# Hardcoding audit (partial)

Base commit: `276d06e`. Uncommitted work in the main checkout is **not** covered.

**Status: PARTIALLY VERIFIED.** Candidate detection is reproducible. No finding has been adjudicated by a person. Design intent is established only for Gemini-first planning.

## What was scanned

Line-based rules over tracked files in `Sources/`, `scripts/`, `Cloudflare/`, `.github/`, `Resources/` and `Package.swift`.

**Not covered:** `Tests/`, `docs/`, database schemas, persisted preferences, and literals the rules do not model, including timeouts, backoff, pricing, context windows, model sizes, token budgets, prompts, permissions and completion criteria.

## Candidates by rule

| Rule | Candidates |
|---|---|
| host-identity | 189 |
| provider-preference | 109 |
| fixed-allocation | 40 |
| local-endpoint | 30 |
| user-path | 3 |
| ip-address | 1 |
| **total** | **372** |

## Files with most candidates

| File | Candidates |
|---|---|
| `Sources/FleetCore/ControlPlane/WorkloadFallbackChainEngine.swift` | 51 |
| `Sources/FleetCore/MetaOrchestration/QwenMetaOrchestrationGateway.swift` | 42 |
| `Sources/FleetCore/ResourceIntelligence/ProviderAdapter.swift` | 23 |
| `Sources/FleetCore/EvaluationEngine/AdaptiveCritiqueCascadeEngine.swift` | 22 |
| `Sources/Fleet/Views/FlowView.swift` | 18 |
| `Sources/Fleet/Flow/LiveAgentRun.swift` | 16 |
| `Sources/FleetCore/DefaultFleet.swift` | 14 |
| `Sources/FleetCore/Resilience/AntigravityAdapterAndProviderReliability.swift` | 14 |
| `Sources/FleetCore/ControlPlane/WazirAuthorityBridge.swift` | 12 |
| `Sources/FleetCore/MetaOrchestration/VisualTelemetryAndDemos.swift` | 12 |
| `Sources/Fleet/Flow/FlowCanvas.swift` | 10 |
| `Sources/FleetCore/ExecutionIntelligence/ExecutionObservabilityAndExportEngine.swift` | 10 |
| `Sources/FleetCore/MetaOrchestration/LearningExperimentBenchmarkEngine.swift` | 10 |
| `Sources/Fleet/Views/Studio/VisualOrchestrationStudioView.swift` | 8 |
| `Sources/FleetCore/ExecutionEngine/ModelAdapters.swift` | 8 |

## Distributed model review

| Host | Model | Batches | Verdicts | Busy seconds |
|---|---|---|---|---|
| dgx | qwen3-coder:30b | 18 | 215 | 253 |
| jetson | qwen3-coder:30b | 14 | 168 | 271 |
| rtx | qwen3-coder:30b | 12 | 144 | 263 |
| studio | Qwen3-Coder-30B-A3B-Instruct-MLX-4bit | 18 | 216 | 258 |

Verdict counts cover both runs. Trace: `docs/orchestration/routing-traces/audit-dispatch.jsonl`.

**The violation verdicts are not usable.** The first prompt produced 0 violations out of 372, including none for the known Gemini-first list. After adding examples, the same models produced 363 out of 371. Verdicts that follow the prompt this closely do not separate violations from legitimate literals. The proposals (class, owner, replacement) are kept in the inventory as unreviewed hints only.

## Confirmed by reading the code

In `Sources/Fleet/Views/FlowView.swift` at the base commit:

- `WorkerPool.preferredPlanners` and `defaultPlanner` select a Gemini model on `agy` first.
- `capabilityScore` scores models by substrings of their names.
- `hostPriority` orders machines by hardcoded host ids.
- `estimatedSizeBytes` guesses a model's size from its name.
- `enforceMacBookControlPlaneOnly` matches the string `macbook` and is bypassed when no other candidate exists, so the control plane can become a worker.

Commit and date for each line are in the inventory.

**Gemini-first history:** intentional. Commit `4c6637e` (2026-11-27) is titled 'Default Gemini orchestrator, ...' and added the Gemini entries. `preferredPlanners` itself first appears in `d7220c3`. The commit does not say why Gemini was preferred.
