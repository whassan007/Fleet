import FleetCore
import SwiftUI

struct OverviewView: View {
    @Environment(FleetStore.self) private var store
    @State private var groupByMachine = false

    var body: some View {
        WorkspacePage(
            title: "Fleet Overview",
            subtitle: "Unified operations, compute nodes, cloud budgets, and workload routing.",
            systemImage: "square.grid.2x2"
        ) {
            if let health = store.startupHealth {
                StatusBadge(
                    "Startup: \(health.summaryLabel)",
                    status: health.isDegradedMode ? .warning : .ok
                )
            }
            if let maturity = store.activeProductMaturityReport {
                StatusBadge(
                    String(format: "Quality %.1f/100 · M4+ %.0f%%", maturity.overallProductQualityScore, maturity.m4OrHigherPercent),
                    status: maturity.meetsTargetAcceptanceCriteria ? .ok : .warning
                )
            }
        } content: {
            unifiedActionsAndHealthSection
            summary
            if !store.orderedCloudServices.isEmpty {
                cloudServicesSection
            }
            tailscaleSection
            hostsSection
            workloadRoutingSection
        }
    }

    private var unifiedActionsAndHealthSection: some View {
        SectionCard(
            title: "Unified Operations & Product Health",
            subtitle: "Run, improve, audit, review, commit, merge, launch, and release from one place.",
            systemImage: "bolt.shield"
        ) {
            AdaptiveActionRow {
                Button { store.selection = .flow } label: { Label("Run", systemImage: "play.fill") }
                    .buttonStyle(.borderedProminent)
                    .help("Open Flow workspace to run orchestration")
                    .accessibilityLabel("Run orchestration")
                Button { store.showPromptComposer = true } label: { Label("Improve", systemImage: "sparkles") }
                    .buttonStyle(.bordered)
                    .help("Open Prompt Composer")
                    .accessibilityLabel("Improve with Prompt Composer")
                Button { store.runArchitectureAudit() } label: { Label("Audit", systemImage: "building.columns.fill") }
                    .buttonStyle(.bordered)
                    .help("Run architecture audit")
                    .accessibilityLabel("Run architecture audit")
                Button { store.runProductMaturityProgramme(); store.selection = .workspace(.qualityCenter) } label: { Label("Review", systemImage: "checkmark.seal.fill") }
                    .buttonStyle(.bordered)
                    .help("Run product maturity review and open Quality Center")
                    .accessibilityLabel("Review quality and maturity")
                Button { store.inspectPreCommitSafety() } label: { Label("Commit", systemImage: "checkmark.circle") }
                    .buttonStyle(.bordered)
                    .help("Inspect pre-commit safety")
                    .accessibilityLabel("Inspect pre-commit safety")
                Button { store.selection = .gitOperations } label: { Label("Merge", systemImage: "arrow.triangle.merge") }
                    .buttonStyle(.bordered)
                    .help("Open Git Operations for branch merging")
                    .accessibilityLabel("Open Git Operations to merge")
                Button { store.launchActiveProject() } label: { Label("Launch", systemImage: "rocket.fill") }
                    .buttonStyle(.bordered)
                    .help("Launch the active project")
                    .accessibilityLabel("Launch active project")
                Button { store.selection = .gitOperations } label: { Label("Release", systemImage: "shippingbox.fill") }
                    .buttonStyle(.bordered)
                    .help("Open Git Operations release management")
                    .accessibilityLabel("Open release management")
            }

            if let pre = store.lastPreCommitInspection {
                Label(
                    "Pre-Commit: \(pre.summary) Suggested: `\(pre.suggestedCommitMessage)`",
                    systemImage: pre.safeToCommit ? FleetTheme.Status.ok.systemImage : FleetTheme.Status.failure.systemImage
                )
                .workspaceFont(.monoSmall)
                .foregroundStyle(pre.safeToCommit ? Color.secondary : FleetTheme.Status.failure.color)
            }
            if let launch = store.activeLaunchStatus {
                Label(
                    "Launch (\(launch.profile.id)): \(launch.message)",
                    systemImage: launch.isRunning ? FleetTheme.Status.running.systemImage : FleetTheme.Status.warning.systemImage
                )
                .workspaceFont(.monoSmall)
                .foregroundStyle(launch.isRunning ? FleetTheme.Status.running.color : FleetTheme.Status.warning.color)
            }
        }
    }

    private var summary: some View {
        let hosts = store.state.hosts.values
        let models = hosts.reduce(0) { $0 + $1.modelCount }
        let loaded = hosts.reduce(0) { $0 + $1.loadedCount }
        let online = store.state.onlineCount
        let total = store.state.hostOrder.count
        let running = store.state.runningOperations.count

        return AdaptiveGrid(minColumnWidth: 190, maxColumns: 4) {
            MetricTile(
                title: "Online Hosts",
                value: "\(online) / \(total)",
                status: online > 0 ? .ok : .failure,
                systemImage: "dot.radiowaves.left.and.right",
                statusLabel: online > 0 ? "Online" : "Offline"
            )
            MetricTile(
                title: "Installed Models",
                value: "\(models)",
                status: models > 0 ? .neutral : .warning,
                systemImage: "shippingbox"
            )
            MetricTile(
                title: "Loaded in Memory",
                value: "\(loaded)",
                status: loaded > 0 ? .ok : .neutral,
                systemImage: "bolt.fill"
            )
            MetricTile(
                title: "Running Operations",
                value: "\(running)",
                status: running > 0 ? .running : .neutral,
                systemImage: "gearshape.2",
                statusLabel: running > 0 ? "Executing" : "Idle"
            )
        }
    }

    private var cloudServicesSection: some View {
        SectionCard(
            title: "Frontier Cloud Services & Budgets",
            systemImage: "cloud",
            collapsibleOnCompact: true
        ) {
            Button("Manage Plans & Login") { store.selection = .cloudServices }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Open Cloud Services & Budgets")
                .accessibilityLabel("Manage cloud plans and login")
        } content: {
            AdaptiveGrid(minColumnWidth: 260) {
                ForEach(store.orderedCloudServices, id: \.0.id) { cfg, snap in
                    let authed = snap?.isAuthenticated ?? false
                    Button {
                        store.selection = .cloudServices
                    } label: {
                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                            HStack(spacing: FleetTheme.Spacing.s) {
                                Text(cfg.displayName)
                                    .workspaceFont(.bodyEmphasis)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer()
                                StatusBadge(authed ? "Authenticated" : "Sign-in needed", status: authed ? .ok : .warning)
                            }
                            HStack {
                                Text("\(snap?.discoveredModels.count ?? 0) frontier models · \(cfg.planName)")
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Spacer()
                                Text("$\(Int(cfg.totalBudgetCeilingUSD))")
                                    .workspaceFont(.numeric)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(FleetTheme.Spacing.m)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                    }
                    .buttonStyle(.plain)
                    .help("Open settings and spend details for \(cfg.displayName)")
                    .accessibilityLabel("\(cfg.displayName), \(authed ? "authenticated" : "sign-in needed"), budget $\(Int(cfg.totalBudgetCeilingUSD))")
                }
            }
        }
    }

    @ViewBuilder
    private var tailscaleSection: some View {
        if let tsWake = store.state.tailscaleWakeAuth {
            SectionCard(
                title: "Tailscale Mesh" + (tsWake.tailnetName.map { " (\($0))" } ?? ""),
                subtitle: tsWake.summary,
                systemImage: "network",
                statusBadge: (
                    tsWake.backendState.rawValue,
                    tsWake.allExecutionDevicesAuthenticated ? .ok : .warning
                )
            ) {
                RelativeTime(date: tsWake.verifiedAt, prefix: "Verified ")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
                Button("Verify Auth") {
                    Task { await store.refreshTailscale(trigger: "manual") }
                }
                .controlSize(.small)
                .help("Re-verify Tailscale authentication state")
                .accessibilityLabel("Verify Tailscale authentication")
            } content: {
                EmptyView()
            }
        } else if let ts = store.state.tailscaleError {
            Label("Tailscale status unavailable: \(ts)", systemImage: FleetTheme.Status.warning.systemImage)
                .workspaceFont(.secondary)
                .foregroundStyle(FleetTheme.Status.warning.color)
        }
    }

    private var hostsSection: some View {
        let online = store.state.onlineCount
        let total = store.state.hostOrder.count
        return SectionCard(
            title: "Compute Nodes (\(online)/\(total) online)",
            systemImage: "server.rack",
            statusBadge: ("\(online) Online", online > 0 ? .ok : .failure),
            collapsibleOnCompact: store.workspace.layout.collapseInfrastructure && store.orderedHosts.count > 4
        ) {
            AdaptiveGrid(minColumnWidth: 300) {
                ForEach(store.orderedHosts, id: \.0.id) { cfg, hs in
                    HostCard(host: cfg, state: hs)
                        .onTapGesture { store.selection = .host(cfg.id) }
                        .contextMenu {
                            let hwState: ContextObjectRuntimeState = hs.reachability.isOnline ? .online : .offline
                            let hwCtx = ContextActionContext(
                                projectID: store.projectFolderPath,
                                repositoryID: store.projectFolderPath,
                                objectID: cfg.id,
                                objectType: .hardware,
                                objectState: hwState,
                                isRuntimeAvailable: hs.reachability.isOnline,
                                objectDisplayName: cfg.name
                            )
                            ForEach(ContextMenuProvider.menu(for: hwCtx)) { item in
                                Button {
                                    if item.actionID == "hardware.reconnect" || item.actionID == "hardware.diagnose" {
                                        Task { await store.refreshAll() }
                                    } else {
                                        store.selection = .host(cfg.id)
                                    }
                                } label: {
                                    Label(item.title, systemImage: item.systemImage)
                                }
                                .disabled(!item.isEnabled)
                            }
                        }
                }
            }
        }
    }

    private var workloadRoutingSection: some View {
        let engine = WorkloadFallbackChainEngine()
        let onlineIDs = Set(store.orderedHosts.filter { $0.1.reachability.isOnline }.map(\.0.id))
        let cloudIDs = Set(store.orderedCloudServices.filter { $0.1?.isAuthenticated == true }.map(\.0.id))
        return SectionCard(
            title: "Workload Fallback Chains",
            systemImage: "arrow.triangle.branch",
            collapsibleOnCompact: true
        ) {
            Picker("Group", selection: $groupByMachine) {
                Text("By Activity").tag(false)
                Text("By Machine").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("Group fallback chains by activity or machine")
            .help("Switch between grouping by activity or by machine")
        } content: {
            if groupByMachine {
                AdaptiveGrid(minColumnWidth: 250) {
                    ForEach(engine.groupByMachine(), id: \.hostOrProviderID) { item in
                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                            Text(item.hostOrProviderID)
                                .workspaceFont(.bodyEmphasis)
                            ForEach(item.roles.prefix(4)) { role in
                                Text("#\(role.rank) \(role.activity.rawValue)")
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(FleetTheme.Spacing.m)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    ForEach(WorkloadFallbackChain.defaultChains) { chain in
                        let resolved = engine.resolve(activity: chain.activity, onlineHostIDs: onlineIDs, authenticatedCloudIDs: cloudIDs)
                        AdaptiveActionRow {
                            Text(chain.activity.rawValue)
                                .workspaceFont(.bodyEmphasis)
                            if let sel = resolved.selectedSlot {
                                StatusBadge("#\(sel.rank) \(sel.displayName)", status: sel.rank == 1 ? .ok : .warning)
                            } else {
                                StatusBadge("No online slot", status: .failure)
                            }
                            Text("\(resolved.fallbackQueue.count) fallbacks")
                                .workspaceFont(.secondary)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, FleetTheme.Spacing.xs)
                    }
                }
            }
        }
    }
}

struct Stat: View {
    var title: String
    var value: String
    var symbol: String
    var status: FleetTheme.Status = .neutral

    var body: some View {
        MetricTile(title: title, value: value, status: status, systemImage: symbol)
    }
}

struct HostCard: View {
    var host: HostConfig
    var state: HostState

    var body: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            HStack(alignment: .firstTextBaseline, spacing: FleetTheme.Spacing.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(host.name)
                        .workspaceFont(.headline)
                        .lineLimit(1)
                    Text(([host.id] + host.aliases.prefix(2)).joined(separator: " · "))
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: FleetTheme.Spacing.s)
                StatusBadge(reachabilityLabel, status: state.reachability.themeStatus, systemImage: state.reachability.systemImage)
                Image(systemName: host.os.symbol)
                    .foregroundStyle(.secondary)
                    .help(host.os.displayName)
                    .accessibilityLabel(host.os.displayName)
            }

            HStack(spacing: FleetTheme.Spacing.s) {
                Label(host.tailscaleIP ?? host.lanIP ?? "—", systemImage: "network")
                    .workspaceFont(.monoSmall)
                    .lineLimit(1)
                Spacer()
                statusText
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            }

            AdaptiveActionRow(spacing: FleetTheme.Spacing.xs) {
                ForEach(host.enabledRuntimes) { rt in
                    let rs = state.runtimes[rt.kind]
                    StatusBadge(
                        rt.kind.displayName + (rs.map { $0.models.isEmpty ? "" : " \($0.models.count)" } ?? ""),
                        status: rs?.themeStatus ?? .neutral
                    )
                    .help(runtimeHelp(rs))
                }
            }

            if let m = state.metrics, state.reachability.isOnline {
                AdaptiveGrid(minColumnWidth: 85, maxColumns: 3, spacing: FleetTheme.Spacing.s) {
                    MeterBar(label: "Mem", fraction: m.memoryUsedFraction, detail: m.memoryUsedFraction.map { "\(Int($0 * 100))%" } ?? "—")
                    MeterBar(label: "CPU", fraction: m.loadFraction, detail: m.load1.map { String(format: "%.1f", $0) } ?? "—")
                    if let g = m.gpus.first {
                        MeterBar(
                            label: "GPU",
                            fraction: g.utilizationPercent.map { $0 / 100 },
                            detail: [g.utilizationPercent.map { "\(Int($0))%" }, g.temperatureC.map { "\(Int($0))°" }]
                                .compactMap { $0 }.joined(separator: " ")
                        )
                    }
                }
            }

            let loaded = state.allModels.filter { $0.1.isLoaded }
            if !loaded.isEmpty {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    ForEach(loaded.prefix(3), id: \.1.name) { kind, m in
                        Label(m.name, systemImage: "bolt.fill")
                            .workspaceFont(.secondary)
                            .foregroundStyle(FleetTheme.Status.ok.color)
                            .lineLimit(1)
                            .help("Loaded in \(kind.displayName)")
                    }
                    if loaded.count > 3 {
                        Text("+\(loaded.count - 3) more loaded")
                            .workspaceFont(.metadata)
                            .foregroundStyle(.secondary)
                    }
                }
            } else if state.modelCount > 0 {
                Text("\(state.modelCount) models available, none loaded")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(FleetTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.card))
        .overlay(
            RoundedRectangle(cornerRadius: FleetTheme.Radius.card)
                .stroke(state.reachability.themeStatus.color.opacity(0.35), lineWidth: FleetTheme.Border.regular)
        )
        .contentShape(Rectangle())
        .opacity(state.reachability.isOnline || state.reachability == .unknown ? 1 : 0.8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Open details for \(host.name)")
    }

    private var reachabilityLabel: String {
        switch state.reachability {
        case .online: "Online"
        case .offline: "Offline"
        case .unknown: state.isProbing ? "Probing" : "Unknown"
        }
    }

    @ViewBuilder private var statusText: some View {
        switch state.reachability {
        case .online(let ms, _):
            Text(ms < 1 ? "local" : String(format: "%.0f ms", ms))
        case .offline:
            RelativeTime(date: state.lastSeen, prefix: "offline · seen ")
        case .unknown:
            Text(state.isProbing ? "probing…" : "not probed")
        }
    }

    private func runtimeHelp(_ rs: RuntimeState?) -> String {
        guard let rs else { return "" }
        switch rs.status {
        case .online: return "\(rs.kind.displayName) online" + (rs.version.map { " v\($0)" } ?? "")
        case .unreachable(let e): return e + (rs.isStale ? " (showing last-known models)" : "")
        case .unknown: return "Not checked yet"
        }
    }
}
