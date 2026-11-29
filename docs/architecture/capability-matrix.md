# Capability Matrix (C01–C28)

This matrix maps all 28 capabilities (`C01`–`C28`) across Fleet, Wazir (`v0.5.0` HTTP/SSE boundary), and DeepSeek Harness (`ddefc45fbc` Cordis bridge). Machine-readable mirror: `reports/qualification/capability-matrix.json`.

| ID | Capability | Owner | Implementation Path(s) | Test Coverage | State |
|---|---|---|---|---|---|
| **C01** | Heartbeat & poll cadence (5s worker heartbeat / 10s poll) | Fleet + Wazir | `Sources/FleetCore/Config.swift` | `Config` validation (`pollIntervalSeconds >= 5`, default `10`) | `verified` |
| **C02** | Single-scheduler ownership (`wa fleet sync` retired) | Wazir | `Sources/FleetCore/ControlPlane/WazirAuthorityBridge.swift` | `DeepSeekHarnessRuntimeAdapterTests` | `verified` |
| **C03** | Monotonic fencing tokens on capacity leases | Wazir | `Sources/FleetCore/ControlPlane/WazirAuthorityBridge.swift` (`WazirCapacityLease`) | `DeepSeekHarnessRuntimeAdapterTests` | `verified` |
| **C04** | Goal registration & lifecycle tracking | Wazir + Fleet | `WazirAuthorityBridge.swift`, `ControlPlaneRuntime.swift` (`/goal`) | `DeepSeekHarnessRuntimeAdapterTests` | `verified` |
| **C05** | Pre-execution budget reservation & actual usage reconciliation | Wazir | `WazirAuthorityBridge.swift` (`WazirBudgetReservation`) | `DeepSeekHarnessRuntimeAdapterTests` | `verified` |
| **C06** | Model mediation & endpoint authorization | Wazir | `WazirAuthorityBridge.swift` (`WazirModelMediationRequest` / `Decision`) | `DeepSeekHarnessRuntimeAdapterTests` | `verified` |
| **C07** | Tool mediation & pre-execution guard | Wazir | `WazirAuthorityBridge.swift`, `Resources/DeepSeekBridge/fleet-wazir-bridge.mjs` | `DeepSeekHarnessRuntimeAdapterTests` | `verified` |
| **C08** | Tamper-evident Wazir & remote-only audit trails | Wazir + Fleet | `WazirAuditEntry`, `RemoteOnlyAuditEvent`, `FleetStorage` | `DeepSeekHarnessRuntimeAdapterTests` | `verified` |
| **C09** | HTTP/SSE Wazir boundary (`localhost:4800`, AGPL-3.0 isolation) | Wazir | `docs/architecture/wazir-integration.md`, `WazirAuthorityBridge.swift` | `license-review.json` | `verified` |
| **C10** | Safe defaults (`dryRunByDefault = true`, `pollIntervalSeconds = 10`) | Fleet | `Sources/FleetCore/Config.swift` | `Config` defaults | `verified` |
| **C11** | Feature flag gating (`FleetFeatureFlags`, 11 flags + safe rollback) | Fleet | `Sources/FleetCore/Config.swift`, `Sources/Fleet/Views/SettingsView.swift` | `FOQIAndDiagnosticsTests` | `verified` |
| **C12** | Slash commands (`/goal`, `/pause`, `/resume`, `/stop`, `/replay`, `/resources`, `/machines`, `/benchmark`) | Fleet | `Sources/FleetCore/CommandRuntime/ControlPlaneRuntime.swift` | `DeepSeekHarnessRuntimeAdapterTests` | `verified` |
| **C13** | 🔒 Private task classification & egress blocking | Fleet + Wazir | `RemoteOnlyExecutionGuard.swift` (`validatePrivateTaskTarget`), `DeepSeekSecurityClassification` | `FOQIAndDiagnosticsTests` | `verified` |
| **C14** | FOQI §18 8-dimension scoring (no synthesized metrics) | Fleet | `Sources/FleetCore/EvaluationEngine/FOQIScoringEngine.swift` | `FOQIAndDiagnosticsTests` | `verified` |
| **C15** | FOQI §18 10 mandatory disqualifiers (`qualifiedScore = 0`) | Fleet | `Sources/FleetCore/EvaluationEngine/FOQIScoringEngine.swift` | `FOQIAndDiagnosticsTests` | `verified` |
| **C16** | FleetBench `E0`–`E5` controlled ablation specs | Fleet | `FOQIScoringEngine.swift` (`FleetBenchExperimentSpec`) | `FOQIAndDiagnosticsTests` | `verified` |
| **C17** | §17 22 fault-injection chaos scenarios | Fleet | `FOQIScoringEngine.swift` (`FaultInjectionScenarioKind`) | `FOQIAndDiagnosticsTests` | `verified` |
| **C18** | Phase 12 execution diagnostics & telemetry | Fleet | `Sources/FleetCore/ExecutionIntelligence/ExecutionDiagnosticReportEngine.swift` | `FOQIAndDiagnosticsTests` | `verified` |
| **C19** | Remote-only MacBook execution guard (loopback & local workload block) | Fleet | `Sources/FleetCore/ControlPlane/RemoteOnlyExecutionGuard.swift`, `DefaultFleet.swift` | `DeepSeekHarnessRuntimeAdapterTests` | `verified` |
| **C20** | macOS control-plane UI (`SettingsView`, `FleetWorkspaces`, `ObjectiveProgressPanel`) | Fleet | `Sources/Fleet/Views/` | `FleetWorkspaces.swift` governance FOQI preview | `verified` |
| **C21** | DeepSeek Harness Cordis non-forked NDJSON-RPC bridge (`ddefc45fbc`) | DeepSeek | `Resources/DeepSeekBridge/fleet-wazir.cordis.patch.yml`, `fleet-wazir-bridge.mjs` | `DeepSeekHarnessRuntimeAdapterTests` | `verified` |
| **C22** | Session & task lifecycle (`created`..`closed`) | DeepSeek | `DeepSeekHarnessRuntimeAdapter.swift` (`DeepSeekSessionRecord`, `DeepSeekTaskRecord`) | `DeepSeekHarnessRuntimeAdapterTests` | `verified` |
| **C23** | Subagent permission & budget inheritance (never widens permissions) | DeepSeek | `DeepSeekSecurityClassification.constrained(byParent:)`, `DeepSeekSubagentRequest` | `DeepSeekHarnessRuntimeAdapterTests` | `verified` |
| **C24** | Context window compaction before model dispatch | DeepSeek | `DeepSeekHarnessRuntimeAdapter.swift` | `DeepSeekHarnessRuntimeAdapterTests` | `verified` |
| **C25** | Bounded provider-aware retries | DeepSeek | `DeepSeekHarnessRuntimeAdapter.swift` | `DeepSeekHarnessRuntimeAdapterTests` | `verified` |
| **C26** | Durable checkpointing & portable cross-host session restore | DeepSeek | `DeepSeekCheckpoint`, `DeepSeekHarnessRuntimeAdapter.swift` (`FleetStorage`) | `DeepSeekHarnessRuntimeAdapterTests` | `verified` |
| **C27** | Fenced worker lease enforcement on remote execution | Wazir + DeepSeek | `RemoteExecutionPolicyViolation.unleasedWorkerExecutionDenied`, `WazirAuthorityBridge` | `DeepSeekHarnessRuntimeAdapterTests` | `verified` |
| **C28** | Hierarchical cancellation cascade (tasks, leases, child sessions) | DeepSeek + Wazir | `DeepSeekHarnessRuntimeAdapter.swift` | `DeepSeekHarnessRuntimeAdapterTests` | `verified` |

## Delegated Execution Recovery & Distributed Failover Ownership Matrix (`KEEP / DELEGATE / EXTEND / REPLACE / DELETE`)

| Capability | DeepSeek Harness (`dsh-v0.1.6-alpha.2`) | Wazir (`v0.5.0`) | Fleet Control Plane | Action |
|---|---|---|---|---|
| **Agent lifecycle & step loop** | Native (`@deepseek-ai/dsh-agent`, `dsh-agent-loop`, `agent/pre-step`) | Lease & goal mediation | Consumes `session/event` | **DELEGATE** to DeepSeek; **DELETE** standalone `AdaptiveGateRecoveryAndContextIntegrityEngine.swift` |
| **Model request retries & RCA** | Native (`@deepseek-ai/dsh-llm-retry`, `agent/request-error`) | Escalation target for replacement worker | Sets budget/retry policy | **EXTEND** `agent/request-error` with module boundary RCA |
| **Streaming & tool-only detection** | Native (`agent/assistant-stream`) | Stream lease liveness | Renders progress | **EXTEND** `agent/assistant-stream` to treat tool-only responses as valid |
| **Gate evaluation & turn stopping** | Native (`agent/turn-stopping`) | N/A | Defines gate rules & diagnostic reports | **EXTEND** `agent/turn-stopping` (never bypass valid rejections) |
| **Repository-aware tool enforcement** | Native (`tools/pre-execute`, `ctx.tools.guard`, `tools/post-execute`) | Resolves worker checkout path | Establishes immutable `ExecutionRepositoryIdentity` | **EXTEND** `tools/pre-execute` & `ctx.tools.guard` |
| **Distributed worker failover & sync** | Requests replacement via `agent/request-error` | Owns discovery, ranking, workspace sync, & fencing (`WazirAuthorityBridge`) | Owns routing policy & learning | **EXTEND** `WazirAuthorityBridge.allocateReplacementWorker` |
| **Portable checkpoints** | Native `session/checkpoint` + `DeepSeekPortableCheckpointContract` | Restores transferable context on target worker | Persists in `FleetStorage` | **EXTEND** with explicit `DeepSeekPortableCheckpointContract` |
| **Unified execution trace** | Native `session/event` (`UnifiedExecutionTraceEvent`) | Emits lease/failover audit | Displays in UI & CLI | **EXTEND** `session/event` across all 3 layers |
