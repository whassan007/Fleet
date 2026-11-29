# Fleet vs Wazir Capability Reconciliation

Wazir Repository Inspected: sibling `Wazir` repository (Present)

| Capability | Fleet | Wazir | Recommended Owner | Action |
|---|---|---|---|---|
| Hardware & Runtime Discovery | `Probes.swift`, `PhysicalMachineRegistry` | Scripts/config | Fleet | Retain in Fleet |
| Model Inventory & Scheduling | `ResourceScheduler`, `WorkloadFallbackChain` | Agent routing | Fleet | Retain in Fleet |
| Multi-Agent Coding Workflows | `LiveAgentRun`, `MetaOrchestrator` | `.wazir` / CLI orchestration | Wazir (high-level) / Fleet (infra) | Expose Fleet ControlPlane CLI/API |
| Git Worktree Isolation | `GitWorktreeCoordinator` | `.worktrees` | Shared contract | Fleet enforces worktree locks |