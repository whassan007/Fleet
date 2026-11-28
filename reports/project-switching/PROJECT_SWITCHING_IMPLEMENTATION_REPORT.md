# Fleet Project Switching, Context Isolation & Transition UX — Implementation Report

## 1. Verified Root Causes (Source File & Line Evidence)

1. **Fragmented Active-Project State & Premature Persistence (`Sources/Fleet/FleetStore.swift:70-95, 550-560`)**:
   - Active project identity was split across `projectFolderPath`, `projectContext`, `activeProjectIdentity`, `selectedTargetBranch`, and `gitSelectedRepoID`.
   - `loadProjectFolder(path:)` persisted `UserDefaults("FleetActiveProjectPath")` immediately before validating that the destination directory existed or was readable.
2. **Unstructured Async Switch Without Generation ID, Cancellation, or State Machine (`Sources/Fleet/FleetStore.swift:567-591`)**:
   - `loadProjectFolder(path:)` spawned an untracked `Task` with no `contextGenerationID`, no cancellation of prior loading tasks, and no explicit state machine.
   - Rapid consecutive switches (`Fleet → Lorecraft → Forge → Fleet`) could overwrite UI state out of order, and `if self.gitSelectedRepoID == nil` left Git Operations pinned to the first project's repository ID.
3. **Stale State Retained in `FleetStore` and SwiftUI Views (`Sources/Fleet/FleetStore.swift:53-111`, `Sources/Fleet/Views/ContentView.swift:217`, `Sources/Fleet/Views/FlowView.swift:128-140`, `Sources/Fleet/Views/Workspaces/FleetWorkspaces.swift:60-76, 568-605`, `Sources/Fleet/Views/GitOperations/GitOperationsWorkspaceView.swift:48-65, 122-124`)**:
   - Switching projects left `activePromptText`, `isPromptAccepted`, `activeLaunchStatus`, `lastPreCommitInspection`, `gitQuickCommitMessage`, `lastGitActionMessage`, `flowSelectedNode`, and `promptEvolution.activeSession` populated with previous-project data.
   - `FleetStore` used a single shared `flowLive` and `flowDemo` across all projects, leaking Flow graphs and running agent views between projects.
   - `RepoBranchesPopoverView` filtered `promptBranchSessions` only by `branchName` without matching `repoName`.
   - Dependent SwiftUI workspaces did not subscribe to `contextGenerationID` changes.
4. **Async Callbacks Missing Context Generation Attribution (`Sources/Fleet/FleetStore.swift:692-718, 929-948, 964-990`)**:
   - `runArchitectureAudit`, `runProductMaturityProgramme`, and `launchActiveProject` applied late results directly to `FleetStore` without verifying `projectID` or `contextGenerationID`.

## 2. Architecture Changes & Modified Files

### New & Modified Core Files
- **[ProjectSwitchingAndContextIsolationEngine.swift](file:///Users/wael/Code/Fleet/Sources/FleetCore/ControlPlane/ProjectSwitchingAndContextIsolationEngine.swift)**:
  - `ProjectSwitchLifecycleState`: Explicit state machine (`Active`, `Switch Requested`, `Preparing`, `Loading`, `Validating`, `Failed`, `Cancelled`, `Recovering`).
  - `AuthoritativeProjectContext`: Single source of truth containing `projectID`, `displayName`, `disambiguatedDisplayName`, `canonicalRepositoryPath`, `repositoryIdentity`, `currentBranch`, `commitSHA`, `associatedWorkspace`, `projectConfiguration`, `dataNamespace` (`proj_ns_<projectID>`), `contextGenerationID`, `activationTimestampUTC`, and `initializationStatus`.
  - `ProjectSwitchTransitionState` & `AsyncOperationContextEnvelope`: Transition tracking with stage-derived progress and `(projectID, contextGenerationID, requestID, executionID)` attribution guards.
  - `ProjectBackgroundWorkloadSummary` & `ProjectCatalogBuilder`: Categorized project catalog (`Active Project`, `Executing Workloads`, `Recently Used`, `Available Projects`, `Unavailable / Inaccessible`) with basename disambiguation for identically named repositories.
  - `ProjectContextCoordinator` (`actor`): 12-step atomic switching lifecycle, project-scoped `FleetStorage` namespaces, crash-safe `lastValidContext` persistence (only after `.active`), `GlobalVsProjectKnowledgePolicy`, structured `ProjectSwitchObservabilityEvent`s, and `ProjectContextIntegrityMetrics` (P50/P95/P99 latency, switch success rate, recovery rate, stale response rejection count, cross-project contamination count).
- **[ControlPlaneRuntime.swift](file:///Users/wael/Code/Fleet/Sources/FleetCore/CommandRuntime/ControlPlaneRuntime.swift)**:
  - Exposes `public nonisolated let projectContextCoordinator: ProjectContextCoordinator`.
- **[OutcomeDrivenQualityEngine.swift](file:///Users/wael/Code/Fleet/Sources/FleetCore/EvaluationEngine/OutcomeDrivenQualityEngine.swift)**:
  - Added `public init(...)` to `IndependentFindingVerification`.

### UI & Store Synchronization Files
- **[FleetStore.swift](file:///Users/wael/Code/Fleet/Sources/Fleet/FleetStore.swift)**:
  - Added `authoritativeProjectContext`, `switchTransition`, `contextGenerationID`, `projectCatalog`, `projectSwitchMetrics`, `projectSwitchEvents`, per-project `flowLiveByProjectID` / `flowDemoByProjectID`, per-project background workload counters, deterministic `switchProject(to:)`, `cancelProjectSwitch()`, `retryProjectSwitch()`, `returnToPreviousProject()`, and `AsyncOperationContextEnvelope` guards across audits, maturity checks, and project launches.
- **[ContentView.swift](file:///Users/wael/Code/Fleet/Sources/Fleet/Views/ContentView.swift)**:
  - Redesigned `ProjectHeaderBar` (disambiguated name, commit SHA, branch, status chip, relative activation time, categorized Switch Project menu, execution gating during transitions), `ProjectSwitchTransitionBannerView` (source → destination, completed stages, elapsed ms, Cancel/Retry/Return actions), `GlobalWorkloadsMonitorPopoverView`, `ProjectSwitchingSkeletonView`, and repo-scoped `RepoBranchesPopoverView`.
- **[FlowView.swift](file:///Users/wael/Code/Fleet/Sources/Fleet/Views/FlowView.swift)**, **[GitOperationsWorkspaceView.swift](file:///Users/wael/Code/Fleet/Sources/Fleet/Views/GitOperations/GitOperationsWorkspaceView.swift)**, **[FleetWorkspaces.swift](file:///Users/wael/Code/Fleet/Sources/Fleet/Views/Workspaces/FleetWorkspaces.swift)**:
  - Added `.onChange(of: store.contextGenerationID)` synchronization, `Gen #` ownership badge in Flow, exact `"No audit has been performed for this project."` empty state in Quality Center, and Section **H. Project Context Integrity & Switching Observability**.

## 3. Regression Test & Live Fleet Verification

- **Suite**: [ProjectSwitchingAndContextIsolationTests.swift](file:///Users/wael/Code/Fleet/Tests/FleetCoreTests/ProjectSwitchingAndContextIsolationTests.swift)
- **Result**: `swift test --disable-sandbox --build-system native --filter ProjectSwitchingAndContextIsolationTests` — **6/6 tests passed in 0.543s** (covering all 14 mandatory scenarios: populated Fleet vs Lorecraft isolation, unaudited project empty state, background audit/loop/Git isolation, rapid consecutive switching `Fleet → Lorecraft → Forge → Fleet`, late-response rejection, offline worker resilience, inaccessible repo failure & crash recovery, identical-name disambiguation & deletion, and latency/observability targets `< 100ms` ack, `< 500ms` cached, `< 2000ms` cold, `0` cross-project contamination).
- **Live Fleet Runtime Verification**:
  - `agy` CLI: `v1.5.19` online
  - MacBook Pro LM Studio (`127.0.0.1:1234`): online (`qwen-agentworld-35b-a3b`, `qwen3-coder-next`, `inkling-2-mini`, `mlx-community/qwen3.5-9b`)
  - DGX Spark LM Studio (`100.113.62.112:1234`): online (`qwen-agentworld-35b-a3b`, `qwen3-coder-next`, `inkling-2-mini`, `lfm2.5-24b-a2b`)
  - DGX Spark Ollama (`100.113.62.112:11434`): online (`qwen3.6:35b-a3b-q8_0`)
