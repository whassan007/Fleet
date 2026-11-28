# Prioritized Remediation Backlog

## [P1] F-001: Xcode default build system collides on case-insensitive APFS between 'Fleet' and 'fleet' products.
- **Subsystem**: Build & Packaging
- **Category**: Defect requiring immediate correction
- **Remediation**: Rename CLI executable product to 'fleet-cli' or configure distinct output naming.
- **Effort**: 0.5h

## [P1] F-002: Multi-hour endurance tiers (15m, 1h, 6h, 24h) have not been executed.
- **Subsystem**: Sustained Operations
- **Category**: Incomplete feature
- **Remediation**: Run scheduled 15m and 1h endurance harness via `/schedule`.
- **Effort**: 4h

## [P2] F-003: Interactive Flow LiveAgentRun does not yet auto-distill behavioral lessons on completion.
- **Subsystem**: Live Flow Learning
- **Category**: Incomplete feature
- **Remediation**: Pass store.controlPlane into LiveAgentRun.start(...) to record traces and distill lessons.
- **Effort**: 2h

## [P2] F-004: FlowView.swift (>1,100 lines) and FleetWorkspaces.swift (>500 lines) combine multiple complex views.
- **Subsystem**: UI Maintainability
- **Category**: Architectural weakness
- **Remediation**: Extract PlannerPicker, StageBar, VisualLearningCenterView, and ComprehensiveQualityAuditView into dedicated files.
- **Effort**: 2h

## [P3] F-005: Working tree contains 3299 uncommitted/untracked item(s) including HANDOFF.md.
- **Subsystem**: Repository Hygiene
- **Category**: Defect requiring immediate correction
- **Remediation**: Clean or gitignore temporary handoff artifacts before release tagging.
- **Effort**: 0.25h
