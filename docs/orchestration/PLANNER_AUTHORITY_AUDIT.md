# Hardcoding audit (partial: routing decisions only)

Baseline commit `276d06e`; line numbers refer to it. Each row was checked against source.
**Not a repository-wide audit.** Timeouts, retries, circuit breakers, pricing, budgets, prompts,
CLI, migrations and documentation have not been audited.

## Fixed on this branch
| Location (`Sources/Fleet/Views/FlowView.swift`) | Literal | Intent (git) | Impact | Replacement | Test |
|---|---|---|---|---|---|
| 1671 `preferredPlanners` | Gemini/Antigravity/Nemotron names | Deliberate: `4c6637e` "Default Gemini orchestrator" | Provider priority in the view | Policy data in `WazirRoutingPolicy` | "Gemini available gets no priority" |
| 1721 `rank`, 1732 `defaultPlanner` | Gemini first, then local host | Same | Could pick the control-plane Mac | `selectPlanner` | "Control-plane host is never selected…" |
| 1742 `estimatedSizeBytes` | GB guessed from model name | Inherited from `d7220c3` allocator | Wrong fit decisions | Declared size only | "…size substrings do not affect dynamic ranking" |
| 1755 `capabilityScore` | Scores by model name | Not established | Unmeasured ranking | Measured quality when supplied | Same |
| 1768 `hostPriority` | Fixed host order | Deliberate: `85ee16f` | Host names decide allocation | `policy.hostOrder`, empty by default | Round-robin test |
| 1673 `enforceMacBookControlPlaneOnly` | Mac excluded only if others exist | `ecb84e3` | Mac could execute as a last resort | Always excluded | "…including when it is the only host" |

## Open, highest impact first
| Location | Finding | Impact | Replacement | Verification needed |
|---|---|---|---|---|
| `MetaOrchestration/ObjectiveLoopRunner.swift:863` | Wazir mediation is called with `try?`; execution continues and records `.leaseAcquired` | A denial does not stop work | Fail closed | Denial runs no worker |
| `MetaOrchestration/ObjectiveLoopRunner.swift:851` | New in-memory Wazir bridge and harness per run | Budgets, leases and audit not persisted or shared | Use the runtime's instances | State survives restart |
| `ControlPlane/WazirAuthorityBridge.swift:771-775` | No preference means `"dgx"` | One host chosen without explanation | Route via policy | Decision lists candidates |
| `ControlPlane/WazirAuthorityBridge.swift:355-362, 460, 584` | Fixed worker table; unknown worker gets the DGX endpoint | Silent substitution | Host configuration; reject unknown | Unknown worker is denied |
| `Fleet/Flow/LiveAgentRun.swift:1100-1170` | Critic and synthesizer scored by host and model name | Hardcoded assignment remains in the live GUI run | Move to the shared policy | Same ranking tests as planner |
| `ControlPlane/WorkloadFallbackChainEngine.swift:63-125` | Fixed provider/model fallback chains | Unauthorized fallbacks | Policy data | Fallback appears in trace |
| `EvaluationEngine/OrchestrationIntegrityAndGroundingEngine.swift:1742` | Model size from name substrings | Unmeasured allocation | Measured capability | Ranking ignores names |
| `EvaluationEngine/AdaptiveCritiqueCascadeEngine.swift:367` | Fixed critic catalog | Assigns models that may not exist | Discovered inventory | Catalog equals inventory |
| `CloudServices/CloudServiceBudgetEngine.swift:228-410` | Fixed fallback model lists and defaults | Stale provider defaults | Discovery or policy | Discovery failure is visible |
| `MetaOrchestration/QwenMetaOrchestrationGateway.swift:1222, 2949, 3157-3163` | Missing host becomes `"macbook"` or `"jetson"` in plans and telemetry | Trace can name a machine that did not run | Record "unknown" | Trace equals runtime |
| `ExecutionIntelligence/ExecutionObservabilityAndExportEngine.swift:2849` | A real user home path in a labeled synthetic fixture | Personal path in a public repository | Placeholder path | `repository-privacy` check |

## Observations
- No reachable Ollama or MLX endpoint listed a DeepSeek inference model on 2026-11-28 (jetson, dgx,
  studio, rtx). Until one is installed or a permitted provider offers one, planning is always
  "dynamically selected".
- Nothing supplies `measuredQualityScore` yet, so among equally loaded remote candidates the choice
  is alphabetical by host and model. It is deterministic but not a quality judgement.

## Method
Gemini 4 (Antigravity) while implementing, `qwen3-coder:30b` on DGX and Jetson over pattern-matched
excerpts, and source plus `git blame` checks. Model output was used only as leads.
