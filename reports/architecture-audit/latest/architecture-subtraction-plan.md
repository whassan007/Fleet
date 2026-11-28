# Architecture Subtraction Plan

| Component | Action | Rationale |
|---|---|---|
| `LiveAgentRun` custom retry/state loop | CONSOLIDATE | Merge into `DurableExecutionStateMachine` |
| `WorkerPool` inside `FlowView.swift` | SIMPLIFY / MOVE | Move to `FleetCore` and unify with `WorkloadFallbackChainEngine` |
| Unused synthetic demo scaffolds in `MetaOrchestration` | SIMPLIFY | Retain 10 core patterns; prune redundant wrapper layers |