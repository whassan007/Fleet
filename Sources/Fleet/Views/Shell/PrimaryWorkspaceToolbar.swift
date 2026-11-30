import AppKit
import FleetCore
import SwiftUI

/// Derives canonical run status and critical conditions from `FleetStore` so shell chrome
/// never contradicts workspace status and never displays unverified execution as success.
@MainActor
enum ShellStatusResolver {
    static func runSummary(from store: FleetStore) -> RunStatusSummary {
        let live = store.flowLive
        let isLive = store.flowLiveMode
        let agents = isLive ? live.agents : store.flowDemo.agents
        let isExecuting = isLive ? live.isRunning : store.flowDemo.isRunning
        let total = agents.count
        let failed = agents.filter { $0.node.status == .failed }.count
        let completed = agents.filter { $0.node.status.isTerminalSuccess }.count
        let record = isLive ? live.objectiveRecord : nil

        let releaseChecksPassed: Bool? = {
            guard let report = store.activeQualityAuditReport else { return nil }
            return report.mandatoryReleaseBlockers.isEmpty
        }()

        return RunStatusSummary.derive(
            stagesTotal: total,
            stagesCompleted: completed,
            stagesFailed: failed,
            isExecuting: isExecuting,
            outcome: record?.outcome,
            verification: record?.latest?.verification,
            accepted: isLive ? live.isResultAccepted : false,
            releaseChecksPassed: releaseChecksPassed,
            blockers: record?.blockers ?? []
        )
    }

    static func executionBadge(for store: FleetStore, summary: RunStatusSummary) -> (text: String, status: FleetTheme.Status, icon: String?) {
        if store.isProjectSwitchInProgress {
            return ("Switching…", .running, "arrow.triangle.2.circlepath")
        }
        if store.isRunningQualityAudit {
            let pct = store.qualityAuditProgress?.formatted ?? ""
            return (pct.isEmpty ? "Auditing" : "Auditing \(pct)", .running, nil)
        }
        if store.isRunningArchitectureAudit {
            return ("Arch audit", .running, nil)
        }
        if summary.isExecuting {
            if !store.flowLiveMode && store.flowDemo.isPaused {
                return ("Paused", .warning, "pause.circle.fill")
            }
            if store.flowLiveMode && store.flowLive.stage == .review {
                return ("Review plan", .attention, "eye.circle.fill")
            }
            if !store.flowLiveMode {
                return ("Simulating", .simulated, nil)
            }
            if summary.stagesTotal > 0 {
                return ("Running \(summary.stagesCompleted)/\(summary.stagesTotal)", .running, nil)
            }
            return ("Running", .running, nil)
        }
        if summary.objective == .achieved {
            return (summary.acceptance == .accepted ? "Accepted" : "Verified", .ok, nil)
        }
        if summary.validation == .blocked {
            return ("Blocked", .failure, nil)
        }
        if summary.validation == .failed || summary.stagesFailed > 0 || summary.objective == .notAchieved {
            return ("Not achieved", .failure, nil)
        }
        if summary.stagesTotal > 0 && summary.stagesCompleted == summary.stagesTotal && summary.validation == .notRun {
            return ("Unverified", .warning, "exclamationmark.triangle.fill")
        }
        let runningOps = store.state.runningOperations.count
        if runningOps > 0 {
            return ("\(runningOps) running", .running, nil)
        }
        return ("Idle", .neutral, nil)
    }

    static func offlineHostCount(in store: FleetStore) -> Int {
        store.state.hosts.values.reduce(into: 0) { count, hostState in
            if case .offline = hostState.reachability {
                count += 1
            }
        }
    }

    static func warningHostCount(in store: FleetStore) -> Int {
        store.state.hosts.values.reduce(into: 0) { count, hostState in
            guard hostState.reachability.isOnline else { return }
            let hasUnreachableRuntime = hostState.runtimes.values.contains {
                if case .unreachable = $0.status { return true }
                return false
            }
            if hasUnreachableRuntime {
                count += 1
            }
        }
    }

    static func criticalConditions(from store: FleetStore) -> [CriticalConditionsStrip.Condition] {
        var conditions: [CriticalConditionsStrip.Condition] = []

        if let err = store.configError, !err.isEmpty {
            let configURL = store.configStore.url
            conditions.append(.init(
                id: "config-error",
                text: "Config error (using last good config): \(err)",
                status: .failure,
                action: { NSWorkspace.shared.activateFileViewerSelecting([configURL]) }
            ))
        } else if let notice = store.configNotice, !notice.isEmpty {
            conditions.append(.init(
                id: "config-notice",
                text: notice,
                status: .warning,
                action: nil
            ))
        } else if let firstProblem = store.configProblems.first {
            conditions.append(.init(
                id: "config-validation",
                text: "Config validation: \(firstProblem)",
                status: .warning,
                action: nil
            ))
        }

        if let transition = store.switchTransition, transition.currentStage == .failed {
            let reason = transition.failureReason ?? "Failed switching to \(transition.destinationProjectName)"
            conditions.append(.init(
                id: "project-switch-failed",
                text: "Project switch failed: \(reason)",
                status: .failure,
                action: transition.canRetry ? { store.retryProjectSwitch() } : { store.returnToPreviousProject() }
            ))
        }

        if let inspection = store.lastPreCommitInspection, !inspection.potentialSecretsDetected.isEmpty {
            let n = inspection.potentialSecretsDetected.count
            conditions.append(.init(
                id: "secrets-detected",
                text: "\(n) potential secret\(n == 1 ? "" : "s") detected in working tree",
                status: .failure,
                action: { store.selection = .gitOperations }
            ))
        }

        if let report = store.activeQualityAuditReport, !report.mandatoryReleaseBlockers.isEmpty {
            let n = report.mandatoryReleaseBlockers.count
            conditions.append(.init(
                id: "release-blockers",
                text: "\(n) mandatory release blocker\(n == 1 ? "" : "s")",
                status: .failure,
                action: { store.selection = .workspace(.qualityCenter) }
            ))
        }

        let failedOps = store.state.operations.filter {
            if case .failed = $0.phase { return true }
            return false
        }
        if !failedOps.isEmpty {
            let n = failedOps.count
            let firstID = failedOps.first?.id
            conditions.append(.init(
                id: "failed-operations",
                text: "\(n) failed operation\(n == 1 ? "" : "s")",
                status: .failure,
                action: {
                    store.selectedOperation = firstID
                    store.selection = .activity
                }
            ))
        }

        let summary = runSummary(from: store)
        if summary.validation == .blocked || summary.validation == .failed {
            if let reason = summary.blockingReason {
                conditions.append(.init(
                    id: "quality-gate-blocked",
                    text: reason,
                    status: .failure,
                    action: { store.selection = .flow }
                ))
            }
        }

        let isRunActive = store.flowLive.isRunning
            || store.flowDemo.isRunning
            || !store.state.runningOperations.isEmpty
            || store.isRunningQualityAudit
            || store.isRunningArchitectureAudit
        let offlineCount = offlineHostCount(in: store)
        if isRunActive && offlineCount > 0 {
            conditions.append(.init(
                id: "offline-machines-active-run",
                text: "\(offlineCount) machine\(offlineCount == 1 ? "" : "s") offline during active run",
                status: .warning,
                action: { store.selection = .recovery }
            ))
        }

        return conditions
    }
}

/// Consolidated Row 1 toolbar for Wired workspaces.
/// Keeps chrome compact and uncluttered across Compact, Laptop, Desktop, and Ultrawide profiles.
struct PrimaryWorkspaceToolbar: View {
    @Environment(FleetStore.self) private var store
    @State private var showStatusPopover = false
    @State private var showProjectInfoPopover = false
    @State private var showVersionAuthorityPopover = false

    private var layout: WorkspaceLayout { store.workspace.layout }
    private var isMinimal: Bool { layout.toolbar == .minimal }

    var body: some View {
        @Bindable var store = store
        let summary = ShellStatusResolver.runSummary(from: store)
        let badge = ShellStatusResolver.executionBadge(for: store, summary: summary)

        HStack(spacing: FleetTheme.Spacing.s) {
            if !store.workspace.isFocusMode && !store.workspace.isCanvasFullScreen {
                Button {
                    store.workspace.toggleSidebar()
                } label: {
                    Image(systemName: "sidebar.leading")
                        .frame(minWidth: FleetTheme.Metrics.minimumHitTarget, minHeight: FleetTheme.Metrics.minimumHitTarget)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(store.workspace.isSidebarVisible ? Color.primary : Color.secondary)
                .help(store.workspace.isSidebarVisible ? "Hide Navigation (⌃⌘S)" : "Show Navigation (⌃⌘S)")
                .accessibilityLabel(store.workspace.isSidebarVisible ? "Hide navigation sidebar" : "Show navigation sidebar")
            }

            projectAndBranchMenu

            Button {
                showStatusPopover.toggle()
            } label: {
                StatusBadge(badge.text, status: badge.status, systemImage: badge.icon)
                    .fixedSize()
            }
            .buttonStyle(.plain)
            .help("Execution, validation, and objective status — click for details")
            .accessibilityLabel("Run status: \(badge.text)")
            .popover(isPresented: $showStatusPopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    Text("Current Run Status")
                        .workspaceFont(.headline)
                    RunStatusStrip(summary: summary, compact: false)
                    if let reason = summary.blockingReason {
                        Text(reason)
                            .workspaceFont(.secondary)
                            .foregroundStyle(FleetTheme.Status.failure.color)
                    }
                }
                .padding(FleetTheme.Spacing.l)
            }

            Spacer(minLength: FleetTheme.Spacing.xs)

            versionAndAuthorityPill

            primaryWorkspaceActions

            Divider()
                .frame(height: 18)

            inspectorToggleButton
            focusModeToggleButton
            overflowActionsMenu
        }
        .padding(.horizontal, FleetTheme.Spacing.m)
        .frame(minHeight: FleetTheme.Metrics.toolbarHeight)
        .background(.bar)
    }

    private var versionAndAuthorityPill: some View {
        let flags = store.config.featureFlags
        let lead = store.flowLive.agents.first(where: { $0.node.id == "planner" })?.worker?.label ?? "Unassigned"
        let identity = FleetRuntimeVersionIdentity.current(featureFlags: flags, decisionModelSummary: lead)
        let latestCrash = store.flowLive.latestDiagnosticReport?.stampedCrashCode
            ?? (store.flowLive.problem.map { identity.stampCrashCode($0) })

        return Button {
            showVersionAuthorityPopover.toggle()
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(flags.wazirScheduler ? Color.green : Color.orange)
                    .frame(width: 6, height: 6)
                Text("v\(identity.fleetVersion) (b\(identity.buildNumber))")
                    .font(.caption2.monospaced().weight(.semibold))
                Text("·")
                    .foregroundStyle(.secondary)
                Text(flags.wazirScheduler ? "Meta:Wazir" : "Meta:Shadow")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(flags.wazirScheduler ? Color.primary : Color.orange)
                Text("·")
                    .foregroundStyle(.secondary)
                Text(flags.deepseekHarness ? "Harness:DeepSeek" : "Harness:Loop")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(flags.deepseekHarness ? Color.accentColor : Color.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.quaternary.opacity(0.65), in: Capsule())
        }
        .buttonStyle(.plain)
        .help("Launched version, Meta-Harness & Agent Harness decision authority — click for details")
        .popover(isPresented: $showVersionAuthorityPopover, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Launched Version & Decision Authority")
                    .workspaceFont(.headline)
                Divider()
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                    GridRow {
                        Text("Version Identifier").foregroundStyle(.secondary)
                        Text(identity.versionIdentifier).font(.caption.monospaced()).textSelection(.enabled)
                    }
                    GridRow {
                        Text("Meta-Harness (Scheduler)").foregroundStyle(.secondary)
                        Text(identity.metaHarnessAuthority).font(.caption.weight(.semibold))
                    }
                    GridRow {
                        Text("Agent Harness (Runtime)").foregroundStyle(.secondary)
                        Text(identity.agentHarnessRuntime).font(.caption.weight(.semibold))
                    }
                    GridRow {
                        Text("Decision Maker (Planner)").foregroundStyle(.secondary)
                        Text(lead).font(.caption.monospaced())
                    }
                    GridRow {
                        Text("Bundle Path").foregroundStyle(.secondary)
                        Text(Bundle.main.bundlePath).font(.caption2.monospaced()).lineLimit(1).truncationMode(.middle)
                    }
                }
                if let latestCrash {
                    Divider()
                    Text("Latest Stamped Crash / Status Code")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(latestCrash)
                        .font(.caption2.monospaced())
                        .textSelection(.enabled)
                        .padding(6)
                        .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                }
                HStack {
                    Spacer()
                    Button("Copy Version & Authority Stamp") {
                        let stamp = latestCrash ?? identity.compositeAuthorityStamp
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(stamp, forType: .string)
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(14)
            .frame(width: 480)
        }
    }

    // MARK: - Project + Branch unified menu

    private var projectAndBranchMenu: some View {
        @Bindable var store = store
        let authCtx = store.authoritativeProjectContext
        let rawName = authCtx?.disambiguatedDisplayName ?? URL(fileURLWithPath: store.projectFolderPath).lastPathComponent
        let projectName = rawName.isEmpty ? "No Project" : rawName
        let branch = store.selectedTargetBranch
        let commitShort = authCtx?.shortCommitSHA ?? (store.activeProjectIdentity.map { String($0.currentCommitSHA.prefix(8)) } ?? "HEAD")
        let buildSystem = store.projectContext?.detectedBuildSystem.rawValue
        let branchCount = store.projectContext?.branches.count ?? 0
        let totalWorkloads = store.backgroundWorkloadSummaries.reduce(0) { $0 + $1.totalActiveWorkloads }

        return Menu {
            Section("Active Project") {
                Button {
                    showProjectInfoPopover = true
                } label: {
                    Label("Project Details (@\(commitShort)\(buildSystem.map { " · \($0)" } ?? ""))…", systemImage: "info.circle")
                }
                Button {
                    store.showBranchesPopover = true
                } label: {
                    Label(branchCount > 0 ? "Branches (\(branchCount))…" : "Branches…", systemImage: "arrow.triangle.branch")
                }
                if totalWorkloads > 0 {
                    Button {
                        store.showGlobalWorkloadsPopover = true
                    } label: {
                        Label("Background Workloads (\(totalWorkloads))…", systemImage: "gearshape.2.fill")
                    }
                }
                Button {
                    NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: store.projectFolderPath)
                } label: {
                    Label("Reveal in Finder", systemImage: "folder")
                }
            }

            ForEach(ProjectCatalogCategory.allCases, id: \.self) { category in
                let items = store.projectCatalog.filter { $0.category == category }
                if !items.isEmpty {
                    Section(category.rawValue) {
                        ForEach(items) { entry in
                            Button {
                                store.switchProject(to: entry.canonicalPath)
                            } label: {
                                projectCatalogRowLabel(entry)
                            }
                            .disabled(!entry.isAccessible || entry.category == .currentlyActive)
                        }
                    }
                }
            }

            Divider()

            Button {
                store.promptForProjectFolder()
            } label: {
                Label("Load Project Folder…", systemImage: "folder.badge.plus")
            }

            Menu {
                Button {
                    store.promptAndLaunchNewInstance()
                } label: {
                    Label("Choose Project Folder…", systemImage: "folder")
                }
                if !store.discoveredCodeProjects.isEmpty {
                    Divider()
                    ForEach(store.discoveredCodeProjects, id: \.self) { path in
                        Button("Open \(URL(fileURLWithPath: path).lastPathComponent)") {
                            store.launchNewInstance(forProjectPath: path)
                        }
                    }
                }
            } label: {
                Label("New Instance…", systemImage: "plus.square.on.square")
            }
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FleetTheme.Spacing.xs) {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(Color.accentColor)
                    Text(projectName)
                        .workspaceFont(.bodyEmphasis)
                        .lineLimit(1)
                    if !isMinimal {
                        Text("·")
                            .workspaceFont(.secondary)
                            .foregroundStyle(.secondary)
                        Image(systemName: "arrow.triangle.branch")
                            .foregroundStyle(.secondary)
                        Text(branch)
                            .workspaceFont(.secondary)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                HStack(spacing: FleetTheme.Spacing.xs) {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(Color.accentColor)
                    Text(projectName)
                        .workspaceFont(.bodyEmphasis)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .padding(.horizontal, FleetTheme.Spacing.s)
            .padding(.vertical, FleetTheme.Spacing.xs)
        }
        .menuStyle(.borderlessButton)
        .fixedSize(horizontal: false, vertical: true)
        .help("\(projectName) on \(branch) — switch project, branches, or open a new instance")
        .accessibilityLabel("Project \(projectName), branch \(branch)")
        .popover(isPresented: $store.showBranchesPopover, arrowEdge: .bottom) {
            RepoBranchesPopoverView().environment(store)
        }
        .popover(isPresented: $store.showGlobalWorkloadsPopover, arrowEdge: .bottom) {
            GlobalWorkloadsMonitorPopoverView().environment(store)
        }
        .popover(isPresented: $showProjectInfoPopover, arrowEdge: .bottom) {
            ProjectDetailsPopoverView().environment(store)
        }
    }

    @ViewBuilder
    private func projectCatalogRowLabel(_ entry: ProjectCatalogEntry) -> some View {
        let suffix: String = {
            if let workload = entry.activeWorkloadSummary { return " · \(workload)" }
            if let br = entry.branch, let sha = entry.shortCommitSHA { return " (\(br)@\(sha))" }
            if let reason = entry.inaccessibleReason { return " — \(reason)" }
            return ""
        }()
        if entry.category == .currentlyActive {
            Label("\(entry.disambiguatedDisplayName)\(suffix)", systemImage: "checkmark")
        } else if !entry.isAccessible {
            Label("\(entry.disambiguatedDisplayName)\(suffix)", systemImage: "exclamationmark.triangle")
        } else {
            Text("\(entry.disambiguatedDisplayName)\(suffix)")
        }
    }

    // MARK: - Primary Run / Pause / Stop Action

    @ViewBuilder
    private var primaryWorkspaceActions: some View {
        let selection = store.selection ?? .overview
        let isFlowRunning = store.flowLiveMode ? store.flowLive.isRunning : store.flowDemo.isRunning

        switch selection {
        case .flow:
            if isFlowRunning {
                HStack(spacing: FleetTheme.Spacing.xs) {
                    if !store.flowLiveMode {
                        toolbarActionButton(
                            title: store.flowDemo.isPaused ? "Resume" : "Pause",
                            systemImage: store.flowDemo.isPaused ? "play.fill" : "pause.fill",
                            help: store.flowDemo.isPaused ? "Resume simulated run" : "Pause simulated run",
                            prominent: false,
                            tint: nil
                        ) {
                            store.flowDemo.isPaused.toggle()
                        }
                    }
                    toolbarActionButton(
                        title: "Stop",
                        systemImage: "stop.fill",
                        help: "Stop active Flow run",
                        prominent: true,
                        tint: FleetTheme.Status.failure.color
                    ) {
                        if store.flowLiveMode {
                            store.flowLive.stop()
                        } else {
                            store.flowDemo.stop()
                        }
                    }
                }
            } else {
                toolbarActionButton(
                    title: "Run",
                    systemImage: "play.fill",
                    help: "Start Flow execution",
                    prominent: true,
                    tint: nil,
                    disabled: !store.allowsNewProjectExecution
                ) {
                    store.triggerFlowRunOnAppear = true
                }
            }

        case .workspace(.qualityCenter):
            toolbarActionButton(
                title: store.isRunningQualityAudit ? "Auditing…" : "Quality Audit",
                systemImage: "checkmark.seal.fill",
                help: "Run one-click Quality Audit",
                prominent: true,
                tint: nil,
                disabled: store.isRunningQualityAudit || !store.allowsNewProjectExecution
            ) {
                store.runOneClickQualityAudit()
            }

        case .gitOperations:
            toolbarActionButton(
                title: "Refresh Git",
                systemImage: "arrow.triangle.2.circlepath",
                help: "Refresh repository and branch status",
                prominent: false,
                tint: nil
            ) {
                Task { await store.refreshProjectGitContext() }
            }

        default:
            if isFlowRunning {
                toolbarActionButton(
                    title: "Stop",
                    systemImage: "stop.fill",
                    help: "Stop active Flow run",
                    prominent: true,
                    tint: FleetTheme.Status.failure.color
                ) {
                    store.flowLive.stop()
                    store.flowDemo.stop()
                }
            } else {
                toolbarActionButton(
                    title: "Run Flow",
                    systemImage: "play.fill",
                    help: "Open Flow and run active workflow",
                    prominent: true,
                    tint: nil,
                    disabled: !store.allowsNewProjectExecution
                ) {
                    store.selection = .flow
                    store.triggerFlowRunOnAppear = true
                }
            }
        }
    }

    @ViewBuilder
    private func toolbarActionButton(
        title: String,
        systemImage: String,
        help: String,
        prominent: Bool,
        tint: Color?,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let baseButton = Button(action: action) {
            if isMinimal {
                Image(systemName: systemImage)
                    .frame(minWidth: FleetTheme.Metrics.minimumHitTarget, minHeight: 20)
            } else {
                Label(title, systemImage: systemImage)
                    .workspaceFont(.bodyEmphasis)
                    .labelStyle(.titleAndIcon)
            }
        }
        .controlSize(.small)
        .disabled(disabled)
        .help(help)
        .accessibilityLabel(title)
        .fixedSize()

        if prominent {
            baseButton
                .buttonStyle(.borderedProminent)
                .tint(tint)
        } else {
            baseButton
                .buttonStyle(.bordered)
                .tint(tint)
        }
    }

    // MARK: - Inspector, Focus, and Overflow Controls

    private var inspectorToggleButton: some View {
        let open = store.workspace.isInspectorVisible
        return Button {
            store.workspace.toggleInspector()
        } label: {
            if layout.toolbar == .expanded {
                Label("Inspector", systemImage: "sidebar.trailing")
                    .workspaceFont(.secondary)
                    .labelStyle(.titleAndIcon)
            } else {
                Image(systemName: "sidebar.trailing")
                    .frame(minWidth: FleetTheme.Metrics.minimumHitTarget, minHeight: FleetTheme.Metrics.minimumHitTarget)
            }
        }
        .buttonStyle(.borderless)
        .foregroundStyle(open ? Color.accentColor : Color.secondary)
        .help(open ? "Hide Inspector (⌥⌘I)" : "Show Inspector (⌥⌘I)")
        .accessibilityLabel(open ? "Hide inspector" : "Show inspector")
        .fixedSize()
    }

    private var focusModeToggleButton: some View {
        let active = store.workspace.isFocusMode
        return Button {
            store.workspace.toggleFocusMode()
        } label: {
            if layout.toolbar == .expanded {
                Label(active ? "Exit Focus" : "Focus", systemImage: active ? "viewfinder.circle.fill" : "viewfinder")
                    .workspaceFont(.secondary)
                    .labelStyle(.titleAndIcon)
            } else {
                Image(systemName: active ? "viewfinder.circle.fill" : "viewfinder")
                    .frame(minWidth: FleetTheme.Metrics.minimumHitTarget, minHeight: FleetTheme.Metrics.minimumHitTarget)
            }
        }
        .buttonStyle(.borderless)
        .foregroundStyle(active ? Color.accentColor : Color.secondary)
        .help(active ? "Exit Focus Mode (⌥⌘F)" : "Enter Focus Mode (⌥⌘F)")
        .accessibilityLabel(active ? "Exit Focus Mode" : "Enter Focus Mode")
        .fixedSize()
    }

    private var overflowActionsMenu: some View {
        let modeSummary: String = {
            if store.config.autoRunByDefault && !store.config.dryRunByDefault { return "Mode: Auto-Run Live" }
            if store.config.dryRunByDefault { return "Mode: Dry-run default" }
            return "Mode: Live default"
        }()

        return Menu {
            Section("Project Actions") {
                Button {
                    store.launchActiveProject()
                } label: {
                    Label("Launch Project", systemImage: "play.circle.fill")
                }
                .disabled(!store.allowsNewProjectExecution)

                Button {
                    store.showPromptComposer = true
                } label: {
                    Label("AI Prompt Studio…", systemImage: "sparkles")
                }
                .disabled(!store.allowsNewProjectExecution)

                Button {
                    store.runOneClickQualityAudit()
                } label: {
                    Label(
                        store.isRunningQualityAudit ? "Quality Audit (Running…)" : "Quality Audit",
                        systemImage: "checkmark.seal.fill"
                    )
                }
                .disabled(store.isRunningQualityAudit || !store.allowsNewProjectExecution)

                Button {
                    store.runArchitectureAudit()
                } label: {
                    Label(
                        store.isRunningArchitectureAudit ? "Architecture Audit (Running…)" : "Architecture Audit",
                        systemImage: "building.columns.fill"
                    )
                }
                .disabled(store.isRunningArchitectureAudit || !store.allowsNewProjectExecution)
            }

            Divider()

            Section("Windows & Tools") {
                Button {
                    NotificationCenter.default.post(name: .focusCommandBar, object: nil)
                } label: {
                    Label("Command Bar (⌘K)", systemImage: "chevron.right.square")
                }

                Button {
                    store.showDetachedStatsWindow = true
                } label: {
                    Label("Stats Window…", systemImage: "waveform.path.ecg.rectangle")
                }

                Button {
                    store.showReleaseNotesSheet = true
                } label: {
                    Label("Release Notes…", systemImage: "sparkles.rectangle.stack.fill")
                }
            }

            Divider()

            Section(modeSummary) {
                Button {
                    Task { await store.refreshAll() }
                } label: {
                    Label("Refresh All (⌘R)", systemImage: "arrow.clockwise")
                }
                .disabled(store.isRefreshing)

                Button {
                    store.workspace.resetLayout()
                } label: {
                    Label("Reset Workspace Layout", systemImage: "arrow.counterclockwise")
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(minWidth: FleetTheme.Metrics.minimumHitTarget, minHeight: FleetTheme.Metrics.minimumHitTarget)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More actions (Launch, Prompt Studio, Audits, Stats, Release Notes, Refresh, Reset Layout)")
        .accessibilityLabel("More actions")
    }
}

/// Popover showing full project metadata (path, commit SHA, build system, generation)
/// moved out of permanent toolbar chips to keep top chrome clean.
struct ProjectDetailsPopoverView: View {
    @Environment(FleetStore.self) private var store

    var body: some View {
        let authCtx = store.authoritativeProjectContext
        let name = authCtx?.disambiguatedDisplayName ?? URL(fileURLWithPath: store.projectFolderPath).lastPathComponent
        let canonicalPath = authCtx?.canonicalRepositoryPath ?? store.projectFolderPath
        let commitShort = authCtx?.shortCommitSHA ?? (store.activeProjectIdentity.map { String($0.currentCommitSHA.prefix(8)) } ?? "HEAD")
        let statusLabel = store.switchTransition?.currentStage.rawValue ?? authCtx?.initializationStatus.rawValue ?? "Active"
        let buildSystem = store.projectContext?.detectedBuildSystem.rawValue ?? "Unknown"

        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            HStack(spacing: FleetTheme.Spacing.s) {
                Image(systemName: "folder.fill.badge.gearshape")
                    .foregroundStyle(Color.accentColor)
                Text(name.isEmpty ? "No Project" : name)
                    .workspaceFont(.headline)
                Spacer()
                StatusBadge(statusLabel, status: store.switchTransition?.currentStage == .failed ? .failure : .ok)
            }

            Divider()

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: FleetTheme.Spacing.m, verticalSpacing: FleetTheme.Spacing.xs) {
                GridRow {
                    Text("Path")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                    Text(canonicalPath)
                        .workspaceFont(.monoSmall)
                        .textSelection(.enabled)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
                GridRow {
                    Text("Branch")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                    Text(store.selectedTargetBranch)
                        .workspaceFont(.monoSmall)
                }
                GridRow {
                    Text("Commit")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                    Text("@\(commitShort)")
                        .workspaceFont(.monoSmall)
                        .textSelection(.enabled)
                }
                GridRow {
                    Text("Build System")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                    Text(buildSystem)
                        .workspaceFont(.body)
                }
                GridRow {
                    Text("Context Gen")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                    Text("#\(store.contextGenerationID)")
                        .workspaceFont(.numeric)
                }
                if let activated = authCtx?.activatedAt {
                    GridRow {
                        Text("Activated")
                            .workspaceFont(.secondary)
                            .foregroundStyle(.secondary)
                        RelativeTime(date: activated)
                            .workspaceFont(.secondary)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Divider()

            HStack(spacing: FleetTheme.Spacing.s) {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(canonicalPath, forType: .string)
                } label: {
                    Label("Copy Path", systemImage: "doc.on.doc")
                        .workspaceFont(.secondary)
                }
                .controlSize(.small)
                .help("Copy canonical repository path")
                .accessibilityLabel("Copy repository path")

                Button {
                    NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: canonicalPath)
                } label: {
                    Label("Reveal in Finder", systemImage: "folder")
                        .workspaceFont(.secondary)
                }
                .controlSize(.small)
                .help("Reveal project folder in Finder")
                .accessibilityLabel("Reveal project folder in Finder")

                Spacer()

                Button("Branches…") {
                    store.showBranchesPopover = true
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .help("Inspect and switch repository branches")
            }
        }
        .padding(FleetTheme.Spacing.l)
        .frame(width: 420)
    }
}
