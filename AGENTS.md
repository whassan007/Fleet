# AGENTS.md — Fleet Repository Guide for AI Agents

## Architecture
- `Sources/FleetCore/`: Pure Swift 6 domain, control-plane, orchestration, evaluation, learning, persistence (`FleetStorage` SQLite3 WAL), and Git operations.
- `Sources/Fleet/`: Native macOS SwiftUI application (`FleetStore`, 7 primary workspaces, `FlowCanvas`, `PromptComposerWindow`).
- `Sources/FleetCLI/`: Headless `fleet` CLI sharing `ControlPlaneRuntime`.
- `Tests/FleetCoreTests/` & `Tests/FleetTests/`: Swift Testing unit, integration, and acceptance suites.
- `docs/REWRITE_ARCHITECTURE_BLUEPRINT.md`: Canonical v2 major rewrite architecture blueprint, verified vulnerabilities (`V1`–`V7`), and component subtraction plan.

## Non-Negotiable Rules
1. **No Runtime Traps**: Never use `Dictionary(uniqueKeysWithValues:)` or `try!` on external, persisted, or model-generated data.
2. **Persistence**: Production entrypoints must pass `FleetStorage.defaultDirectory` (not `.inMemory`) to `ControlPlaneRuntime` and `GitOperationsCoordinator`.
3. **Independent Verification**: Never mark an implementation complete without running `swift test --build-system native` and `./scripts/bundle.sh`.
4. **No Secrets**: Never commit real IPs, tokens, credentials, or `HANDOFF.md`.
