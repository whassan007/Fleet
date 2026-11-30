# macOS Control-Plane Architecture (`macbook`)

## 1. Role of the 24 GB MacBook Pro (`macbook`)

Per [ADR-001](decision-records/ADR-001-baseline-and-remote-only-macbook.md), `macbook` (`DefaultFleet.swift`, `isLocal: true`) serves exclusively as the **control-plane host**:
- Runs the native macOS SwiftUI app (`Sources/Fleet/`), headless `fleet` CLI (`Sources/FleetCLI/`), `ControlPlaneRuntime`, `FleetStorage` (SQLite3 WAL), Wazir supervisor (`localhost:4800`), and DeepSeek Cordis bridge (`dsh --profile sdk --patch ...`).
- Local inference runtimes (`ollama`, `lmstudio`) are disabled (`enabled: false`) on `macbook`.
- **Self-Build Exception**: Local Swift build/test verification (`swift test --build-system native`, `./scripts/bundle.sh`) is explicitly permitted on `macbook`.

## 2. Control-Plane Workspaces & Settings

- `Sources/Fleet/Views/SettingsView.swift`: Exposes `FleetFeatureFlags` toggles (`Wazir Scheduler`, `DeepSeek Harness`, `FleetBench`, etc.) with `C19` `Remote-Only Execution` locked ON.
- `Sources/Fleet/Views/Workspaces/FleetWorkspaces.swift`: Renders `governanceFOQISummarySection` showing live `FOQIScoringEngine` status, `10` disqualifiers, `6` FleetBench specs (`E0`–`E5`), and `22` fault scenarios.
- `Sources/Fleet/Views/ObjectiveProgressPanel.swift` & `Sources/FleetCLI/ObjectiveCommand.swift`: Surface goal/session progress and Wazir/DeepSeek runtime telemetry.
- `Sources/FleetCore/CommandRuntime/ControlPlaneRuntime.swift`: Wires `/goal`, `/pause`, `/resume`, `/stop`, `/replay`, `/resources`, `/machines`, and `/benchmark`.
