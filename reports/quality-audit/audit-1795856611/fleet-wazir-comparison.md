# Fleet vs. Wazir Comparison

| Dimension | Fleet | Wazir | Classification | Recommendation |
|---|---|---|---|---|
| Orchestration & Patterns | 10 composable patterns + DAG validator | Local install detected | Fleet is superior | Retain Fleet PatternRegistry |
| Agent Lifecycle Management | DurableTaskState (19 states) + fencing tokens | Local install detected | Fleet is superior | Retain Fleet DurableExecutionStore |
| Model Routing | ConstrainedModelRouter + empirical capability lookup | Local install detected | Fleet is superior | Retain Fleet ConstrainedModelRouter |
| Provider Adapters | Ollama, LM Studio, llama.cpp, MLX, Cloud CLIs | Local install detected | Complementary functionality | Keep native Fleet adapters |
| Hardware Discovery | ReachabilityProbe + SSH/Tailscale telemetry | Local install detected | Fleet is superior | Retain Fleet probes |
| Failure Recovery | 44-code FailureOntology + RecoverySupervisor | Local install detected | Fleet is superior | Retain Fleet RecoverySupervisor |
| Evaluation | EvaluationEngine + non-negotiable rubric gates | Local install detected | Fleet is superior | Retain Fleet EvaluationEngine |
| Memory & Learning | BehavioralMemoryAndPromptStore + 3-Arm benchmark | Local install detected | Fleet is superior | Retain Fleet learning system |
| Git Operations | GitWorktreeCoordinator + 20-scenario harness | Local install detected | Fleet is superior | Retain Fleet GitOperations |
| Observability & UI | SwiftUI FlowCanvas + Learning Center + Quality Center | Local install detected | Fleet is superior | Retain Fleet native UI |
| Security & Governance | GovernanceEngine A0–A5 + audit hash chain | Local install detected | Fleet is superior | Retain Fleet GovernanceEngine |
| Workflow Persistence | SQLite3 FleetStorage WAL | Local install detected | Fleet is superior | Retain FleetStorage |
| Wazir MCP Bridge | Legacy MCP references in docs/rules | Local install detected | Insufficient evidence | Do not duplicate; keep standalone Fleet manifests |