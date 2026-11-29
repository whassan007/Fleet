# ADR-003: Zero New Third-Party Dependencies (Gate ⛔2)

- **Status**: Accepted
- **Date**: 2026-11-29
- **Gate**: ⛔2 (Dependency & License Hygiene)
- **Owners**: `Package.swift`, `reports/qualification/license-review.json`

## Context

Adding SwiftPM dependencies or vendored C/JS libraries for Wazir mediation, DeepSeek Harness bridging, or FleetBench evaluation would increase supply-chain surface, complicate `swift test --build-system native` and `./scripts/bundle.sh`, and introduce license review overhead.

## Decision

1. **Zero New Third-Party Dependencies**:
   - `Package.swift` adds **0** external SwiftPM dependencies. `FleetCore`, `Fleet`, `FleetCLI`, and `FleetCoreTests` continue to rely solely on Apple platform frameworks (`Foundation`, `SwiftUI`, etc.) and the system `sqlite3` library.
2. **External Process Boundaries**:
   - Wazir (`v0.5.0`, AGPL-3.0) is accessed strictly out-of-process over `localhost:4800` HTTP/SSE.
   - DeepSeek Harness (`ddefc45fbc`, MIT) is invoked out-of-process via Node (`fleet-wazir-bridge.mjs` using built-in Node modules only) and `dsh --profile sdk --patch ...`.
3. **Formal License Qualification**:
   - All dependency and boundary decisions are recorded and verified in `reports/qualification/license-review.json`.

## Consequences

- `swift test --build-system native` and `./scripts/bundle.sh` remain self-contained and reproducible offline.
- No third-party license obligations are added to the compiled Swift targets.
