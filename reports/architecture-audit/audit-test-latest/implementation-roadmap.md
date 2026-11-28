# Architecture Improvement Roadmap

- **Phase 0 (Stabilization)**: Inject persistent `FleetStorage` into `ControlPlaneRuntime` (`ARCH-P0-001`).
- **Phase 1 (Foundation)**: Move `WorkerPool` to `FleetCore` and establish single authoritative state.
- **Phase 2 (Execution Reliability)**: Connect `LiveAgentRun` to `DurableExecutionStateMachine` & `GitWorktreeCoordinator`.
- **Phase 3 (Evaluation & Learning)**: Persist every live Flow outcome into `AutonomousLearningSystem`.
- **Phase 4 (Integration & Simplification)**: Standardize `fleet` CLI contracts for Wazir.
- **Phase 5 (Scalability)**: Add 100+ agent synthetic load benchmarks and Canvas repaint throttling.