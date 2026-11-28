# Fleet — Comprehensive Architecture Audit Executive Summary

- **Audit ID**: `audit-20261128-010646`
- **Branch / Commit**: `main` @ `ea95b9b5c929`
- **App Version**: `1.3.1 (5)`
- **Timestamp**: `2026-11-28T09:06:46Z`
- **Overall Weighted Score**: **63.1/100** (*Functional but operationally fragile*)
- **Evidence Coverage**: **92.5%**

## Top Architectural Findings
- **[P0] ARCH-P0-001**: ControlPlaneRuntime defaults to in-memory SQLite storage in production FleetStore (`Sources/Fleet/FleetStore.swift, Sources/FleetCore/CommandRuntime/ControlPlaneRuntime.swift`)
- **[P1] ARCH-P1-002**: Dual disconnected orchestration pipelines (LiveAgentRun vs ControlPlaneRuntime/MetaOrchestrator) (`Sources/Fleet/Flow/LiveAgentRun.swift, Sources/FleetCore/MetaOrchestration/MetaOrchestrator.swift`)
- **[P1] ARCH-P1-003**: FleetStore and FlowView accumulate excessive application & business responsibilities (`Sources/Fleet/FleetStore.swift, Sources/Fleet/Views/FlowView.swift`)
- **[P2] ARCH-P2-004**: Cross-instance physical GPU reservation and Fleet-Wazir capability overlap (`Sources/FleetCore/ExecutionEngine/ResourceScheduler.swift, Sources/Fleet/FleetStore.swift`)

## Direct Answers to the 20 Executive Questions
1. **Is Fleet architecturally sound today?** Partially — `FleetCore` has strong modular engines, but production wiring (`FleetStore` / `LiveAgentRun`) bypasses persistence and durable orchestration.
2. **Verified architecture maturity score?** **63.1/100** (*Functional but operationally fragile*).
3. **How much was independently verified?** **92.5%** via static source inspection, `swift test --build-system native` (186 tests), and release bundle build.
4. **Five most serious defects?** (1) In-memory `ControlPlaneRuntime` default in `FleetStore`, (2) disconnected `LiveAgentRun` vs `MetaOrchestrator`, (3) `WorkerPool` & routing embedded in `FlowView`, (4) lack of cross-instance GPU host leases, (5) `FleetCLI` command parity gaps.
5. **Disconnected functionality?** `MetaOrchestrator`, `DurableExecutionStateMachine`, and `AutonomousLearningSystem` are largely disconnected from live `FlowView` runs.
6. **Redundant components?** Dual execution loops (`LiveAgentRun` vs `PlanExecutor`/`MetaOrchestrator`) and duplicated model-scoring heuristics (`WorkerPool` vs `WorkloadFallbackChainEngine`).
7. **What should be deleted or consolidated?** Consolidate `WorkerPool` into `FleetCore` and back `LiveAgentRun` with `DurableExecutionStateMachine`.
8. **Safe multi-project & distributed coordination?** Git worktrees are safe per-repo, but multiple Fleet instances lack shared GPU host reservation leases.
9. **Simultaneous model/machine failure recovery?** 4-hop failover and circuit breakers handle single-run failures; full process-crash recovery is wired for `PromptComposerView` but not `LiveAgentRun`.
10. **Genuine historical learning?** Persistent L3 learning passes unit tests, but live `FlowView` runs do not yet feed it.
11. **Data architecture sufficient?** SQLite WAL (`FleetStorage`) is sufficient once wired persistently into `FleetStore` with schema migrations.
12. **Model routing uses reliable evidence?** Partially — static heuristics in `WorkerPool` still override empirical telemetry.
13. **Duplicating Wazir?** Yes, high-level workflow orchestration overlaps (Wazir inspected: true).
14. **Reuse vs build?** Reuse SQLite3, Git CLI, and existing `FleetCore` engines rather than adding external orchestrator daemons.
15. **Recommended target architecture?** **Option A: Harden the existing modular monolith**.
16. **Implement first?** Inject persistent `FleetStorage` into `ControlPlaneRuntime` inside `FleetStore`.
17. **Defer?** Multi-node Raft/Kubernetes control plane and 500-agent distributed cluster scheduler.
18. **Minimum changes for production reliability?** Persistent `FleetStorage` wiring + `WorkerPool` extraction + `DurableExecutionStateMachine` integration in `LiveAgentRun`.
19. **Assumptions & missing evidence?** 50–500 agent load tests and automated XCUITests were not executed.
20. **Decisions requiring human approval?** Confirm Option A (Modular Monolith) and Fleet-vs-Wazir ownership boundary.