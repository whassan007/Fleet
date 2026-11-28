# Global Right-Click Contextual Interaction Report

## 1. Executive Summary

Fleet now provides a unified, native macOS contextual interaction system across all 34 visual object types in `Sources/FleetCore/ControlPlane/ContextualInteractionEngine.swift`, `Sources/Fleet/Views/ContextualMenuViews.swift`, and Fleet's SwiftUI workspaces.

- **Pre-implementation baseline**: 2 of 34 visual object categories (`5.9%` coverage) exposed ad-hoc context menus.
- **Post-implementation coverage**: 34 of 34 visual object categories (`100.0%` coverage) expose state-aware, validated, keyboard-accessible contextual actions with overflow menus and confirmation/error handling.

## 2. Architecture

1. **`ContextObjectKind` (34 object types)**: Covers `project`, `agent`, `model`, `hardware`, `prompt`, `promptIteration`, `loop`, `task`, `workflowNode`, `workflowConnection`, `workflowGroup`, `execution`, `executionOutput`, `auditFinding`, `qualityMetric`, `securityFinding`, `recommendation`, `logEntry`, `artifact`, `gitRepository`, `gitBranch`, `gitCommit`, `gitChange`, `gitConflict`, `checkpoint`, `workspace`, `memory`, `lesson`, `policy`, `telemetry`, `report`, `benchmark`, `canvasEmpty`, and `multiSelection`.
2. **`ContextActionRegistry` & `ContextMenuProvider`**: Single source of truth for action descriptors, SF Symbols, keyboard shortcuts, destructive/confirmation flags, and section grouping.
3. **`ContextActionPolicy` & `ContextActionValidator`**: Enforces runtime-state eligibility (`ContextObjectRuntimeState`), role/permission checks, cross-project isolation, and stale-state verification before dispatching.
4. **`ContextActionDispatcher`**: Executes validated actions, records structured telemetry, and returns deterministic outcomes.
5. **`CanvasSpatialHitTester`**: Resolves zoomed, panned, overlapping, and edge/group canvas coordinates to the exact target object or empty canvas.
6. **`ContextualBehavioralTracker` & `ContextualInteractionQualityEvaluator`**: Privacy-preserving interaction telemetry with a 10-metric quality scorecard (`coverage`, `availabilityAccuracy`, `dispatchSuccessRate`, `p95LatencyMs`, `policyCompliance`, `multiSelectSupport`, `keyboardParity`, `destructiveSafety`, `telemetryCompleteness`, and `overallScore`).
7. **SwiftUI Integration (`ContextualMenuViews.swift`)**:
   - `.fleetContextMenu(...)` modifier providing native macOS `.contextMenu`, confirmation dialogs for destructive actions, and error alerts.
   - `FleetOverflowActionMenu` for keyboard and pointer parity.
   - Wired into `FlowCanvas.swift`, `FlowView.swift`, `ContentView.swift`, `OverviewView.swift`, and `FleetWorkspaces.swift`.

## 3. Verification

- **Deterministic test suite**: `swift test --disable-sandbox --build-system native` — **328 tests in 34 suites passed** (including `ContextualInteractionTests` covering all 34 object kinds, state-aware availability, canvas spatial hit testing, multi-selection, cross-project/stale-state/confirmation enforcement, behavioral persistence, `<100ms` p95 latency, and the 10-metric scorecard).
- **Live Qwen integration**: `FLEET_LIVE_QWEN=1 ... --filter QwenLiveMetaOrchestrationTests` — **2/2 tests passed**.
- **Lorecraft isolation**: `/Users/wael/Code/lorecraft` remains unmodified.
