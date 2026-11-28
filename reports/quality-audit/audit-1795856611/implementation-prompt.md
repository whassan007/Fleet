## Phase 0: Prevent Crashes, Data Loss & Build Collisions
Rename CLI executable product in Package.swift from 'fleet' to 'fleet-cli' (or separate target output) so default `swift test` and `swift build` pass without `--build-system native`.

## Phase 1: Stabilize Endurance & Sustained Operations
Add a 15-minute and 1-hour endurance runner verifying SQLite WAL size, memory stability, and zero leaked tasks.

## Phase 2: Close Live Flow Learning Loop
Pass ControlPlaneRuntime into LiveAgentRun so every completed interactive Flow run records HistoricalExecutionTrace and distills validated behavioral lessons.

## Phase 3: Modularize SwiftUI Views & UI Snapshot Tests
Extract VisualLearningCenterView and ComprehensiveQualityAuditView into standalone files under Sources/Fleet/Views/Workspaces/.