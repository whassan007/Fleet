# Checkpoint Portability & Durable Recovery (C26)

## 1. Durable Storage Foundation

All checkpoints and session state are persisted in `FleetStorage` (SQLite3 WAL mode) via `DeepSeekHarnessRuntimeAdapter` (`Sources/FleetCore/MetaOrchestration/DeepSeekHarnessRuntimeAdapter.swift`). Production entrypoints (`ControlPlaneRuntime` and `GitOperationsCoordinator`) use `FleetStorage.defaultDirectory` rather than `.inMemory`.

## 2. `DeepSeekCheckpoint` Portability

`DeepSeekCheckpoint` captures:
- `sessionID`, `projectID`, `runID`, `goalID`, `objective`
- `state` (`DeepSeekSessionState`), `securityClassification` (`DeepSeekSecurityClassification`)
- `tasks` (`[DeepSeekTaskRecord]`), `childSessionIDs`
- `consumedTokens`, `consumedCostUSD`, `contextTokensUsed`, `compactionCount`

When a worker crashes mid-task (`worker_crash_mid_task`) or a Tailscale partition occurs (`network_partition_tailscale`), a fresh `DeepSeekHarnessRuntimeAdapter` instance backed by the same `FleetStorage` reconstructs the session state (`session/restore`) and resumes on another qualified remote worker (`checkpoint_portable_resume_across_host`) without duplicating committed side effects.

## 3. Corrupt Checkpoint Handling

`FaultInjectionScenarioKind.checkpointCorrupted` tests detection and safe failure/quarantine of tampered or unreadable checkpoints without silent state synthesis or `try!` crashes.
