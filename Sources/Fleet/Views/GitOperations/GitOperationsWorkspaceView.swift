import FleetCore
import SwiftUI

enum GitOperationsSection: String, CaseIterable, Identifiable {
    case overview = "Repository Overview"
    case topology = "Repository Topology"
    case commitGraph = "Commit Graph"
    case branchExplorer = "Branch Explorer"
    case subtreeExplorer = "Subtree Explorer"
    case worktrees = "Worktree Management"
    case reconciliationCanvas = "Reconciliation Canvas"
    case conflictAnalysis = "Conflict Analysis"
    case mergeQueue = "Merge Queue"
    case releaseManagement = "Release Management"
    case rollbackRecovery = "Rollback and Recovery"
    case analytics = "Contribution Analytics"
    case history = "Reconciliation History"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .overview: "folder.badge.gearshape"
        case .topology: "point.3.connected.trianglepath.dotted"
        case .commitGraph: "point.topleft.down.to.point.bottomright.curvepath"
        case .branchExplorer: "arrow.triangle.branch"
        case .subtreeExplorer: "shippingbox.and.arrow.backward"
        case .worktrees: "square.stack.3d.up"
        case .reconciliationCanvas: "arrow.triangle.merge"
        case .conflictAnalysis: "exclamationmark.triangle"
        case .mergeQueue: "list.number"
        case .releaseManagement: "tag"
        case .rollbackRecovery: "arrow.uturn.backward.circle"
        case .analytics: "chart.bar.xaxis"
        case .history: "clock.arrow.circlepath"
        }
    }
}

struct GitOperationsWorkspaceView: View {
    @Environment(FleetStore.self) private var store
    @State private var section: GitOperationsSection = .reconciliationCanvas
    @State private var topologyLayout: TopologyLayoutMode = .repositoryRelationshipGraph
    @State private var selectedTopologyNodeID: String?
    @State private var commits: [GitCommitNode] = []
    @State private var selectedCommitSHAs: Set<String> = []

    // Reconciliation Canvas state
    @State private var availableSources: [GitIntegrationCandidateNode] = []
    @State private var canvasCandidates: [GitIntegrationCandidateNode] = []
    @State private var conflictReport: ConflictAnalysisReport?
    @State private var strategyResult: StrategyGenerationResult?
    @State private var simulationAttempt: GitIntegrationAttemptNode?
    @State private var evaluationResult: GitEvaluationResultNode?
    @State private var prDraft: GitHubPullRequestDraft?
    @State private var benchmarkReport: AcceptanceBenchmarkReport?
    @State private var statusBanner: String?
    @State private var drawerLogs: [String] = []
    @State private var searchFilter: String = ""

    private var selectedRepo: GitRepositoryNode? {
        guard let repos = store.gitDiscovery?.repositories else { return nil }
        return repos.first(where: { $0.id == store.gitSelectedRepoID }) ?? repos.first
    }

    private var isCompactOrLaptop: Bool {
        store.workspace.layout.profile <= .laptop
    }

    var body: some View {
        @Bindable var store = store
        VStack(spacing: 0) {
            topNavBar
            Divider()
            quickGitActionBar
            Divider()
            gitQualityGateStrip
            Divider()

            if let msg = store.lastGitActionMessage {
                Banner(kind: msg.hasPrefix("Git error:") ? .error : .info, text: msg)
                Divider()
            } else if let statusBanner {
                Banner(kind: .info, text: statusBanner)
                Divider()
            }

            if store.gitSimpleMode {
                simpleGitDashboard
            } else {
                AdaptiveWorkspace(inspectorTitle: "Evidence & Decision Inspector") {
                    HStack(spacing: 0) {
                        if !isCompactOrLaptop {
                            List(GitOperationsSection.allCases, selection: $section) { item in
                                Label(item.rawValue, systemImage: item.symbol)
                                    .workspaceFont(.body)
                                    .tag(item)
                            }
                            .listStyle(.sidebar)
                            .frame(width: 210)
                            Divider()
                        }

                        VStack(spacing: 0) {
                            if isCompactOrLaptop {
                                HStack {
                                    Picker("Git Section", selection: $section) {
                                        ForEach(GitOperationsSection.allCases) { item in
                                            Label(item.rawValue, systemImage: item.symbol).tag(item)
                                        }
                                    }
                                    .accessibilityLabel("Git operations section")
                                    Spacer()
                                }
                                .padding(.horizontal, FleetTheme.Spacing.m)
                                .padding(.vertical, FleetTheme.Spacing.s)
                                Divider()
                            }

                            centralContent
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                } inspector: {
                    rightInspector
                } bottom: {
                    bottomExecutionDrawer
                }
            }
        }
        .task {
            await refreshDiscovery()
        }
        .onChange(of: store.contextGenerationID) { _, _ in
            commits = []
            selectedCommitSHAs = []
            availableSources = []
            canvasCandidates = []
            conflictReport = nil
            strategyResult = nil
            simulationAttempt = nil
            evaluationResult = nil
            prDraft = nil
            statusBanner = nil
            drawerLogs = []
            Task { await refreshDiscovery() }
        }
    }

    // MARK: - Top Navigation Bar

    private var topNavBar: some View {
        @Bindable var store = store
        return AdaptiveActionRow {
            Picker("Repository", selection: Binding(
                get: { store.gitSelectedRepoID ?? selectedRepo?.id ?? "" },
                set: { newID in
                    store.gitSelectedRepoID = newID
                    Task { await loadRepoDetails() }
                }
            )) {
                ForEach(store.gitDiscovery?.repositories ?? []) { repo in
                    Text("\(repo.name) (\(repo.classification.rawValue))").tag(repo.id)
                }
            }
            .accessibilityLabel("Active repository")

            StatusBadge("Target: \(selectedRepo?.defaultBranch ?? store.selectedTargetBranch)", status: .ok, systemImage: "shield.fill")

            Picker("Mode", selection: $store.gitOrchestrationMode) {
                ForEach(GitOrchestrationMode.allCases, id: \.self) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .accessibilityLabel("Git orchestration mode")

            if let run = store.gitActiveRun {
                StatusBadge(run.state.rawValue, status: run.state == .readyForReview ? .ok : .running, systemImage: "gearshape.2")
            }

            StatusBadge("Workers: \(store.state.onlineCount)/\(store.state.hostOrder.count)", status: store.state.onlineCount > 0 ? .ok : .neutral, systemImage: "server.rack")
            StatusBadge("Approvals: \(store.gitPendingApprovalsCount)", status: store.gitPendingApprovalsCount > 0 ? .warning : .neutral, systemImage: "checkmark.shield")

            Picker("View", selection: $store.gitSimpleMode) {
                Text("Simple").tag(true)
                Text("Advanced (13)").tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("Git Operations view mode")

            Button {
                Task {
                    await store.refreshProjectGitContext()
                    await refreshDiscovery()
                }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Refresh Git discovery, branches, worktrees, and commits")

            if !store.gitSimpleMode {
                Button {
                    store.workspace.toggleInspector()
                } label: {
                    Label("Inspector", systemImage: "sidebar.trailing")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Toggle evidence & decision inspector (⌥⌘I)")
            }
        }
        .padding(.horizontal, FleetTheme.Spacing.m)
        .padding(.vertical, FleetTheme.Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
    }

    private var quickGitActionBar: some View {
        @Bindable var store = store
        return AdaptiveActionRow {
            TextField("Commit message (optional — auto-filled if blank)…", text: $store.gitQuickCommitMessage)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 200, maxWidth: 360)
                .accessibilityLabel("Commit message")

            Button {
                Task { await store.commitProjectChanges(push: false) }
            } label: {
                Label("Commit All (\(store.changedProjectFiles.count))", systemImage: "checkmark.circle.fill")
            }
            .buttonStyle(.bordered)
            .tint(FleetTheme.Status.ok.color)
            .controlSize(.small)
            .disabled(store.isRunningGitQuickAction || store.changedProjectFiles.isEmpty)
            .help("Stage and commit all changed files locally")

            Button {
                Task { await store.mergeAllBranchesAndCommit(push: false) }
            } label: {
                Label("Merge All & Commit", systemImage: "arrow.triangle.merge")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(store.isRunningGitQuickAction)
            .help("Merge branches and commit locally")

            Button {
                Task { await store.mergeAllBranchesAndCommit(push: true) }
            } label: {
                Label("Merge, Commit & Push", systemImage: "arrow.up.circle.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(store.isRunningGitQuickAction)
            .help("Merge branches, commit, and push to remote")

            if store.isRunningGitQuickAction {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.horizontal, FleetTheme.Spacing.m)
        .padding(.vertical, FleetTheme.Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary)
    }

    @ViewBuilder
    private var gitQualityGateStrip: some View {
        let gateEval = store.unifiedQualitySnapshot?.gitGateEvaluation
        AdaptiveActionRow(spacing: FleetTheme.Spacing.s) {
            Text("Quality Pipeline:")
                .workspaceFont(.bodyEmphasis)
                .foregroundStyle(.secondary)
            ForEach(GitQualityPipelineStage.allCases) { stage in
                let isCurrent = gateEval?.currentStage == stage
                StatusBadge(
                    stage.rawValue,
                    status: isCurrent ? (gateEval?.readinessState == .blocked ? .failure : .ok) : .neutral
                )
            }
            if let gateEval {
                StatusBadge(
                    gateEval.readinessState.rawValue,
                    status: gateEval.canRelease ? .ok : (gateEval.canMerge ? .warning : .failure)
                )
                Text(gateEval.blockingSummary)
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text("Quality gates not assessed yet")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            }
            Button("Evaluate Gates") {
                store.runUnifiedQualityWorkflow(.preReleaseVerification, scope: .preMerge)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Evaluate merge and release quality gates")
        }
        .padding(.horizontal, FleetTheme.Spacing.m)
        .padding(.vertical, FleetTheme.Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.tertiary)
    }

    private var simpleGitDashboard: some View {
        let changed = store.changedProjectFiles
        let branches = (store.gitDiscovery?.branches ?? []).filter { selectedRepo == nil || $0.repoID == selectedRepo?.id }
        return ScrollView {
            AdaptiveGrid(minColumnWidth: 280, maxColumns: 3, spacing: FleetTheme.Spacing.m) {
                SectionCard(
                    title: "Changed Files (\(changed.count))",
                    systemImage: "doc.badge.plus",
                    statusBadge: changed.isEmpty ? ("Clean", .ok) : ("\(changed.count) Changed", .warning)
                ) {
                    if changed.isEmpty {
                        Text("No uncommitted changes in \(URL(fileURLWithPath: store.projectFolderPath).lastPathComponent).")
                            .workspaceFont(.secondary)
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                            ForEach(changed, id: \.self) { file in
                                Label(file, systemImage: "doc.badge.plus")
                                    .workspaceFont(.monoSmall)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                SectionCard(
                    title: "Branches (\(branches.count))",
                    systemImage: "arrow.triangle.branch"
                ) {
                    if branches.isEmpty {
                        Text("No branches discovered.")
                            .workspaceFont(.secondary)
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                            ForEach(branches) { b in
                                HStack(spacing: FleetTheme.Spacing.xs) {
                                    Image(systemName: b.isProtected ? "shield.fill" : "arrow.triangle.branch")
                                        .foregroundStyle(b.isCurrent ? FleetTheme.Status.ok.color : .secondary)
                                        .accessibilityHidden(true)
                                    Text(b.name).workspaceFont(.monoSmall).lineLimit(1)
                                    if b.isCurrent { StatusBadge("HEAD", status: .ok) }
                                    Spacer()
                                    if b.aheadCount > 0 || b.behindCount > 0 {
                                        StatusBadge("+\(b.aheadCount)/-\(b.behindCount)", status: .warning)
                                    }
                                    Text(String(b.commitSHA.prefix(7)))
                                        .workspaceFont(.monoSmall)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                SectionCard(
                    title: "Recent Commits (\(commits.count))",
                    systemImage: "clock.arrow.circlepath",
                    collapsibleOnCompact: true
                ) {
                    if commits.isEmpty {
                        Text("No commits loaded.")
                            .workspaceFont(.secondary)
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                            ForEach(commits.prefix(25)) { c in
                                HStack(spacing: FleetTheme.Spacing.xs) {
                                    Text(c.shortSHA).workspaceFont(.monoSmall).foregroundStyle(.secondary)
                                    Text(c.subject).workspaceFont(.body).lineLimit(1)
                                    Spacer()
                                    Text(c.authorName).workspaceFont(.secondary).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .padding(FleetTheme.Spacing.l)
        }
    }

    // MARK: - Central Content Router

    @ViewBuilder
    private var centralContent: some View {
        switch section {
        case .overview:
            overviewView
        case .topology:
            topologyView
        case .commitGraph:
            CommitDAGListView(commits: commits, selectedSHAs: $selectedCommitSHAs) {
                let chosen = commits.filter { selectedCommitSHAs.contains($0.sha) }
                for c in chosen where !canvasCandidates.contains(where: { $0.immutableCommitSHA == c.sha }) {
                    canvasCandidates.append(GitIntegrationCandidateNode(
                        repoID: selectedRepo?.id ?? "fleet",
                        title: c.subject,
                        immutableCommitSHA: c.sha,
                        branchName: c.branchRefs.first ?? c.shortSHA,
                        authorAgentID: c.authorName,
                        baseRevisionSHA: c.parentSHAs.first ?? ""
                    ))
                }
                section = .reconciliationCanvas
            }
        case .branchExplorer:
            branchExplorerView
        case .subtreeExplorer:
            subtreeExplorerView
        case .worktrees:
            worktreesView
        case .reconciliationCanvas:
            reconciliationCanvasView
        case .conflictAnalysis:
            ConflictHeatmapAndDiffView(report: conflictReport)
        case .mergeQueue:
            mergeQueueView
        case .releaseManagement, .rollbackRecovery:
            releaseAndRecoveryView
        case .analytics:
            analyticsView
        case .history:
            historyAndBenchmarkView
        }
    }

    // MARK: - Section Views

    private var overviewView: some View {
        let repos = store.gitDiscovery?.repositories ?? []
        return List(repos) { repo in
            AdaptiveActionRow {
                VStack(alignment: .leading, spacing: 2) {
                    Text(repo.name).workspaceFont(.headline)
                    Text(repo.path).workspaceFont(.monoSmall).foregroundStyle(.secondary)
                }
                StatusBadge(repo.classification.rawValue, status: .running, systemImage: "folder")
                StatusBadge(repo.syncState.label, status: .ok)
                if repo.dirtyFileCount > 0 {
                    StatusBadge("\(repo.dirtyFileCount) dirty", status: .warning)
                }
            }
        }
    }

    private var topologyView: some View {
        VStack(spacing: 0) {
            AdaptiveActionRow {
                Picker("Layout", selection: $topologyLayout) {
                    ForEach(TopologyLayoutMode.allCases, id: \.self) { l in
                        Text(l.rawValue).tag(l)
                    }
                }
                .accessibilityLabel("Topology layout mode")
                TextField("Filter nodes…", text: $searchFilter)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 160, maxWidth: 240)
                    .accessibilityLabel("Filter topology nodes")
            }
            .padding(FleetTheme.Spacing.s)
            Divider()
            if let disc = store.gitDiscovery {
                let snap = buildFilteredTopology(disc: disc)
                GitTopologyGraphCanvas(snapshot: snap, selectedNodeID: $selectedTopologyNodeID)
            } else {
                ProgressView("Discovering repositories…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var branchExplorerView: some View {
        let branches = (store.gitDiscovery?.branches ?? []).filter { selectedRepo == nil || $0.repoID == selectedRepo?.id }
        return List(branches) { b in
            AdaptiveActionRow {
                Image(systemName: b.isProtected ? "shield.fill" : "arrow.triangle.branch")
                    .foregroundStyle(b.isCurrent ? FleetTheme.Status.ok.color : .secondary)
                    .accessibilityHidden(true)
                Text(b.name).workspaceFont(.mono)
                if b.isCurrent { StatusBadge("HEAD", status: .ok) }
                if b.isStale { StatusBadge("Stale", status: .neutral) }
                if b.aheadCount > 0 || b.behindCount > 0 {
                    StatusBadge("+\(b.aheadCount)/-\(b.behindCount)", status: .warning)
                }
                Text(String(b.commitSHA.prefix(7))).workspaceFont(.monoSmall).foregroundStyle(.secondary)
            }
        }
    }

    private var subtreeExplorerView: some View {
        let subtrees = store.gitDiscovery?.subtrees ?? []
        return List(subtrees) { s in
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                AdaptiveActionRow {
                    Text("\(s.repoID): \(s.prefixPath)").workspaceFont(.mono)
                    StatusBadge(s.mechanism.rawValue, status: .simulated)
                    StatusBadge(s.divergenceStatus.label, status: .warning)
                }
                Text("Upstream: \(s.upstreamRepoURL) (\(s.upstreamRef)) · Last Sync: \(s.lastSynchronizedSHA?.prefix(7) ?? "unknown")")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, FleetTheme.Spacing.xs)
        }
    }

    private var worktreesView: some View {
        let wts = (store.gitDiscovery?.worktrees ?? []).filter { selectedRepo == nil || $0.repoID == selectedRepo?.id }
        return List(wts) { wt in
            AdaptiveActionRow {
                VStack(alignment: .leading, spacing: 2) {
                    Text(wt.path).workspaceFont(.mono)
                    Text("Branch: \(wt.branchName) · SHA: \(wt.headSHA.prefix(7))")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                }
                if wt.isMainWorktree { StatusBadge("Main", status: .running) }
                if wt.isDirty { StatusBadge("Human Dirty (\(wt.dirtyFiles.count))", status: .warning) }
                if wt.isPrunable { StatusBadge("Prunable", status: .neutral) }
            }
        }
    }

    /// Adaptive Visual Reconciliation Canvas (side-by-side when wide, stacked when narrow)
    private var reconciliationCanvasView: some View {
        ScrollView {
            AdaptiveSplit(narrowBehavior: .stack(minSideBySideWidth: 680), spacing: FleetTheme.Spacing.m) {
                SectionCard(title: "Available Sources (\(availableSources.count))", systemImage: "arrow.triangle.branch") {
                    if availableSources.isEmpty {
                        Text("No non-current branches discovered.")
                            .workspaceFont(.secondary)
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                            ForEach(availableSources) { src in
                                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                                    HStack {
                                        Text(src.branchName).workspaceFont(.mono)
                                        Spacer()
                                        Button("Add") {
                                            if !canvasCandidates.contains(where: { $0.id == src.id }) {
                                                canvasCandidates.append(src)
                                            }
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        .help("Add \(src.branchName) to reconciliation canvas")
                                    }
                                    Text("\(src.authorAgentID) · \(src.modelID) @ \(src.machineID)")
                                        .workspaceFont(.secondary)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(FleetTheme.Spacing.s)
                                .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                                .draggable(src.id)
                            }
                        }
                    }
                }
            } secondary: {
                SectionCard(title: "Reconciliation Canvas (\(canvasCandidates.count) candidates)", systemImage: "arrow.triangle.merge") {
                    Button("Analyze") { Task { await runAnalysis() } }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Analyze conflicts and recommend integration strategy")
                    Button("Simulate") { Task { await runSimulation() } }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .help("Run isolated worktree integration simulation")
                    Button("Create PR Draft") { Task { await createPRDraft() } }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Build auditable pull request draft")
                } content: {
                    if canvasCandidates.isEmpty {
                        ContentUnavailableView(
                            "Drop or Add Integration Sources",
                            systemImage: "arrow.triangle.merge",
                            description: Text("Drag sources or click Add. Staging candidates never mutates Git.")
                        )
                    } else {
                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                            ForEach(Array(canvasCandidates.enumerated()), id: \.element.id) { idx, cand in
                                HStack(spacing: FleetTheme.Spacing.s) {
                                    Text("\(idx + 1).").workspaceFont(.numeric).foregroundStyle(.secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(cand.branchName).workspaceFont(.mono)
                                        Text("\(cand.immutableCommitSHA.prefix(7)) · \(cand.title)")
                                            .workspaceFont(.secondary)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button {
                                        if idx > 0 { canvasCandidates.swapAt(idx, idx - 1) }
                                    } label: { Image(systemName: "arrow.up") }
                                    .controlSize(.small)
                                    .disabled(idx == 0)
                                    .help("Move candidate up")
                                    .accessibilityLabel("Move \(cand.branchName) up")

                                    Button {
                                        if idx + 1 < canvasCandidates.count { canvasCandidates.swapAt(idx, idx + 1) }
                                    } label: { Image(systemName: "arrow.down") }
                                    .controlSize(.small)
                                    .disabled(idx + 1 >= canvasCandidates.count)
                                    .help("Move candidate down")
                                    .accessibilityLabel("Move \(cand.branchName) down")

                                    Button("Remove", role: .destructive) {
                                        canvasCandidates.removeAll { $0.id == cand.id }
                                    }
                                    .controlSize(.small)
                                    .help("Remove \(cand.branchName) from canvas")
                                }
                                .padding(FleetTheme.Spacing.s)
                                .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                            }
                        }
                    }

                    if let strat = strategyResult {
                        AdaptiveActionRow {
                            StatusBadge(strat.recommendedStrategy.kind.rawValue, status: .simulated, systemImage: "wand.and.stars")
                            Text(strat.recommendedStrategy.rationale)
                                .workspaceFont(.secondary)
                                .foregroundStyle(.secondary)
                        }
                        .padding(FleetTheme.Spacing.s)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                    }
                }
                .dropDestination(for: String.self) { items, _ in
                    for id in items {
                        if let src = availableSources.first(where: { $0.id == id }),
                           !canvasCandidates.contains(where: { $0.id == src.id }) {
                            canvasCandidates.append(src)
                        }
                    }
                    return true
                }
            }
            .padding(FleetTheme.Spacing.m)
        }
    }

    private var mergeQueueView: some View {
        ContentUnavailableView(
            "Merge Queue",
            systemImage: "list.number",
            description: Text("Validated, approved candidates appear here before protected-branch integration.")
        )
    }

    private var releaseAndRecoveryView: some View {
        ScrollView {
            SectionCard(title: "Release Timeline & Recovery Checkpoints", systemImage: "arrow.uturn.backward.circle") {
                if let cp = store.gitActiveRun?.recoveryCheckpoint {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        Text("Pre-Integration SHA: \(cp.preIntegrationSHA.prefix(7))").workspaceFont(.mono)
                        Text("Recovery Policy: \(cp.externalSideEffectsNote)")
                            .workspaceFont(.secondary)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("Run a reconciliation simulation to capture a pre-integration recovery checkpoint.")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(FleetTheme.Spacing.m)
        }
    }

    private var analyticsView: some View {
        ScrollView {
            SectionCard(title: "Model Contribution & Capability Profiles", systemImage: "chart.bar.xaxis") {
                Text("Tracks net engineering outcomes (penalizing regressions, reverts, and human rework) across 9 capabilities.")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            }
            .padding(FleetTheme.Spacing.m)
        }
    }

    private var historyAndBenchmarkView: some View {
        ScrollView {
            SectionCard(title: "Acceptance Scenarios & Reconciliation History", systemImage: "clock.arrow.circlepath") {
                Button("Run 20-Scenario Verification") {
                    Task {
                        let rep = await store.gitCoordinator.runAllAcceptanceScenarios()
                        benchmarkReport = rep
                        drawerLogs.append("Acceptance suite: \(rep.passedCount)/\(rep.totalScenarios) passed -> \(rep.reportHTMLPath)")
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .help("Run 20 deterministic Git reconciliation acceptance scenarios")
            } content: {
                if let rep = benchmarkReport {
                    Text("Passed \(rep.passedCount)/\(rep.totalScenarios) · \(rep.improvementLoopSummary)")
                        .workspaceFont(.bodyEmphasis)
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        ForEach(rep.scenarios) { s in
                            HStack(spacing: FleetTheme.Spacing.s) {
                                StatusBadge(s.passed ? "PASS" : "FAIL", status: s.passed ? .ok : .failure)
                                Text("#\(s.id) \(s.title)").workspaceFont(.body)
                                Spacer()
                                Text(s.actualBehavior)
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .padding(FleetTheme.Spacing.s)
                            .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                        }
                    }
                } else {
                    Text("Run the acceptance verification suite to measure reconciliation outcomes.")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(FleetTheme.Spacing.m)
        }
    }

    // MARK: - Right Inspector & Bottom Drawer

    private var rightInspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
                if let attempt = simulationAttempt {
                    StatusBadge(
                        attempt.succeeded ? "Simulation Passed" : "Simulation Conflict",
                        status: attempt.succeeded ? .ok : .failure
                    )
                    Text("Isolated WT: \(URL(fileURLWithPath: attempt.isolatedWorktreePath).lastPathComponent)")
                        .workspaceFont(.monoSmall)
                        .foregroundStyle(.secondary)
                    Text("Conflicts: \(attempt.conflictsDetected.count)").workspaceFont(.body)
                }
                if let draft = prDraft {
                    Divider()
                    Text("PR Draft Ready").workspaceFont(.headline)
                    Text(draft.title).workspaceFont(.monoSmall)
                }
                if let report = conflictReport {
                    Divider()
                    Text("Conflicts: \(report.conflicts.filter(\.isConfirmedConflict).count) confirmed, \(report.overlappingCleanFiles.count) clean overlap")
                        .workspaceFont(.body)
                }
                if simulationAttempt == nil && prDraft == nil && conflictReport == nil {
                    Text("Run Analyze or Simulate on the Reconciliation Canvas to inspect evidence, conflict findings, and PR drafts.")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(FleetTheme.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var bottomExecutionDrawer: some View {
        let ws = store.workspace
        let state = ws.preferences.bottomState
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: FleetTheme.Spacing.s) {
                Label("Execution & Agent Logs", systemImage: "list.bullet.rectangle")
                    .workspaceFont(.bodyEmphasis)
                Text("\(drawerLogs.count) event(s)")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
                Spacer()
                Button { ws.toggleBottomMaximized() } label: {
                    Image(systemName: state == .maximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                }
                .buttonStyle(.borderless)
                .help(state == .maximized ? "Restore panel" : "Maximize panel")
                .accessibilityLabel(state == .maximized ? "Restore logs panel" : "Maximize logs panel")

                Button { ws.toggleBottomWorkspace() } label: {
                    Image(systemName: state == .collapsed ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(.borderless)
                .help(state == .collapsed ? "Show logs panel (⇧⌘Y)" : "Collapse logs panel (⇧⌘Y)")
                .accessibilityLabel(state == .collapsed ? "Show logs panel" : "Collapse logs panel")
            }
            .padding(.horizontal, FleetTheme.Spacing.m)
            .frame(height: FleetTheme.Metrics.tabBarHeight)
            .background(.background.secondary)

            if state != .collapsed {
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        ForEach(Array(drawerLogs.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .workspaceFont(.monoSmall)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(FleetTheme.Spacing.s)
                }
            }
        }
    }

    // MARK: - Actions

    private func refreshDiscovery() async {
        let root = URL(fileURLWithPath: store.projectFolderPath).deletingLastPathComponent().path
        let disc = await store.gitCoordinator.discovery.discoverWorkspace(rootPath: root, extraRepoPaths: [store.projectFolderPath])
        store.gitDiscovery = disc
        if store.gitSelectedRepoID == nil {
            store.gitSelectedRepoID = disc.repositories.first?.id
        }
        drawerLogs.append("Discovered \(disc.repositories.count) repos, \(disc.branches.count) branches, \(disc.worktrees.count) worktrees, \(disc.subtrees.count) subtrees.")
        await loadRepoDetails()
    }

    private func loadRepoDetails() async {
        guard let repo = selectedRepo else { return }
        let loadedCommits = await store.gitCoordinator.discovery.loadCommitDAG(repoPath: repo.path, repoID: repo.id, limit: 60)
        commits = loadedCommits
        let branches = (store.gitDiscovery?.branches ?? []).filter { $0.repoID == repo.id && !$0.isCurrent }
        availableSources = branches.map { b in
            GitIntegrationCandidateNode(
                repoID: repo.id,
                title: "Branch \(b.name)",
                immutableCommitSHA: b.commitSHA,
                branchName: b.name,
                authorAgentID: b.authorAgentID ?? "developer",
                modelID: b.modelID ?? "local",
                machineID: b.machineID ?? repo.machineID,
                baseRevisionSHA: repo.headSHA
            )
        }
    }

    private func runAnalysis() async {
        guard let repo = selectedRepo, !canvasCandidates.isEmpty else { return }
        let rep = await store.gitCoordinator.conflicts.analyze(
            repoPath: repo.path,
            targetBranch: repo.defaultBranch,
            targetSHA: repo.headSHA,
            candidates: canvasCandidates
        )
        conflictReport = rep
        strategyResult = await store.gitCoordinator.strategies.generateStrategies(
            targetBranch: repo.defaultBranch,
            targetRevisionSHA: repo.headSHA,
            candidates: canvasCandidates,
            conflicts: rep.conflicts
        )
        store.workspace.setInspector(visible: true)
        drawerLogs.append("Analyzed \(canvasCandidates.count) candidate(s): \(rep.conflicts.count) finding(s).")
    }

    private func runSimulation() async {
        guard let repo = selectedRepo, !canvasCandidates.isEmpty else { return }
        if strategyResult == nil { await runAnalysis() }
        guard let strat = strategyResult?.recommendedStrategy else { return }
        let plan = GitReconciliationPlanNode(
            repoID: repo.id,
            targetBranch: repo.defaultBranch,
            pinnedTargetSHA: repo.headSHA,
            candidates: canvasCandidates,
            selectedStrategy: strat,
            alternativeStrategies: strategyResult?.alternatives ?? []
        )
        let run = await store.gitCoordinator.stateMachine.createRun(plan: plan, mode: store.gitOrchestrationMode)
        store.gitActiveRun = run
        do {
            let attempt = try await store.gitCoordinator.stateMachine.simulateInIsolatedWorktree(runID: run.id, repoPath: repo.path)
            simulationAttempt = attempt
            store.gitActiveRun = await store.gitCoordinator.stateMachine.loadRun(id: run.id)
            store.workspace.setInspector(visible: true)
            drawerLogs.append("Isolated simulation \(attempt.succeeded ? "PASSED" : "CONFLICT"): \(attempt.isolatedWorktreePath)")
        } catch {
            statusBanner = error.message
            drawerLogs.append("Simulation error: \(error.message)")
        }
    }

    private func createPRDraft() async {
        guard let run = store.gitActiveRun else { return }
        let draft = await store.gitCoordinator.github.buildPullRequestDraft(
            plan: run.plan,
            evaluation: evaluationResult,
            resolvedConflicts: conflictReport?.conflicts ?? [],
            artefactLinks: []
        )
        prDraft = draft
        store.workspace.setInspector(visible: true)
        drawerLogs.append("Generated auditable PR draft: \(draft.title)")
    }

    private func buildFilteredTopology(disc: WorkspaceDiscoveryResult) -> RepositoryTopologySnapshot {
        let base = RepositoryTopologySnapshot(
            layout: topologyLayout,
            nodes: disc.repositories.map {
                TopologyGraphNode(
                    id: "repo:\($0.id)",
                    kind: .repository,
                    label: $0.name,
                    subtitle: $0.classification.rawValue,
                    repoID: $0.id,
                    syncState: $0.syncState,
                    machineID: $0.machineID,
                    isProtected: $0.isProtected
                )
            },
            edges: []
        )
        if searchFilter.trimmingCharacters(in: .whitespaces).isEmpty { return base }
        let q = searchFilter.lowercased()
        return RepositoryTopologySnapshot(
            layout: base.layout,
            nodes: base.nodes.filter { $0.label.lowercased().contains(q) || $0.subtitle.lowercased().contains(q) },
            edges: base.edges
        )
    }
}
