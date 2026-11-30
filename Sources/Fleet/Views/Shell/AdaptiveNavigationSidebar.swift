import FleetCore
import SwiftUI

/// Adaptive navigation container driven by `store.workspace`:
/// - `.full`: resizable labelled sidebar whose width persists via `setSidebarWidth(_:)`
/// - `.iconOnly`: compact 56 pt icon rail with tooltips and popovers for Machines & Advanced
/// - `.hidden` (or when sidebar toggled off / Focus / full-screen canvas): renders nothing.
struct AdaptiveNavigationSidebar: View {
    @Environment(FleetStore.self) private var store

    var body: some View {
        let ws = store.workspace
        let layout = ws.layout

        if ws.isSidebarVisible {
            switch layout.navigation {
            case .full:
                HStack(spacing: 0) {
                    WiredFullSidebarView()
                        .frame(width: ws.sidebarWidth)
                        .frame(maxHeight: .infinity)
                    ResizeHandle(axis: .horizontal) { delta in
                        ws.setSidebarWidth(ws.sidebarWidth + delta)
                    }
                }
            case .iconOnly:
                HStack(spacing: 0) {
                    WiredIconSidebarRail()
                        .frame(width: FleetTheme.Metrics.iconSidebarWidth)
                        .frame(maxHeight: .infinity)
                    Divider()
                }
            case .hidden:
                EmptyView()
            }
        }
    }
}

// MARK: - Shared navigation definitions

private enum ShellNavigationCatalog {
    static var advancedWorkspaces: [GenericWorkspace] {
        GenericWorkspace.allCases.filter {
            $0 != .qualityCenter && $0 != .learningCenter && $0 != .gitOperations
        }
    }

    @MainActor
    static func flowBadge(for store: FleetStore) -> (text: String, status: FleetTheme.Status)? {
        let summary = ShellStatusResolver.runSummary(from: store)
        if summary.isExecuting {
            return ("RUN", store.flowLiveMode ? .running : .simulated)
        }
        if summary.objective == .achieved {
            return ("OK", .ok)
        }
        if summary.validation == .blocked || summary.validation == .failed || summary.stagesFailed > 0 {
            return ("FAIL", .failure)
        }
        if summary.stagesTotal > 0 && summary.stagesCompleted == summary.stagesTotal && summary.validation == .notRun {
            return ("CHECK", .warning)
        }
        return nil
    }
}

// MARK: - Full Labelled Sidebar

private struct WiredFullSidebarView: View {
    @Environment(FleetStore.self) private var store
    @State private var infrastructureExpandedOverride: Bool? = nil
    @State private var showAdvanced = false

    private var collapseInfrastructure: Bool {
        store.workspace.layout.collapseInfrastructure
    }

    private var isInfrastructureExpanded: Binding<Bool> {
        Binding(
            get: { infrastructureExpandedOverride ?? !collapseInfrastructure },
            set: { infrastructureExpandedOverride = $0 }
        )
    }

    var body: some View {
        let runningOps = store.state.runningOperations.count
        let repoCount = store.gitDiscovery?.repositories.count ?? 0
        let flowBadge = ShellNavigationCatalog.flowBadge(for: store)

        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
                    sectionHeader("Primary Workspaces")
                    VStack(spacing: 2) {
                        navRow(
                            title: "Home",
                            systemImage: "house.fill",
                            item: .overview,
                            countBadge: runningOps > 0 ? "\(runningOps)" : nil
                        )
                        navRow(
                            title: "Flow",
                            systemImage: "drop.halffull",
                            item: .flow,
                            statusBadge: flowBadge
                        )
                        navRow(
                            title: "Quality Center",
                            systemImage: "checkmark.seal.fill",
                            item: .workspace(.qualityCenter)
                        )
                        navRow(
                            title: "Learning Center",
                            systemImage: "brain",
                            item: .workspace(.learningCenter)
                        )
                        navRow(
                            title: "Git & Releases",
                            systemImage: "arrow.triangle.pull",
                            item: .gitOperations,
                            countBadge: repoCount > 0 ? "\(repoCount)" : nil
                        )
                    }

                    sectionHeader("Operations & Diagnostics")
                    VStack(spacing: 2) {
                        navRow(
                            title: "Activity",
                            systemImage: "list.bullet.rectangle",
                            item: .activity,
                            countBadge: runningOps > 0 ? "\(runningOps)" : nil
                        )
                        navRow(
                            title: "Recovery Center",
                            systemImage: "cross.case.fill",
                            item: .recovery
                        )
                        navRow(
                            title: "Live Stats",
                            systemImage: "waveform.path.ecg.rectangle",
                            item: .liveStats
                        )
                        navRow(
                            title: "Visual Studio",
                            systemImage: "square.3.layers.3d",
                            item: .studio
                        )
                    }

                    sectionHeader("Infrastructure & Resources")
                    VStack(alignment: .leading, spacing: 2) {
                        infrastructureDisclosureGroup
                        navRow(
                            title: "Cloud Services",
                            systemImage: "server.rack",
                            item: .cloudServices
                        )
                        navRow(
                            title: "Hugging Face",
                            systemImage: "shippingbox.and.arrow.backward.fill",
                            item: .huggingFaceUnsloth
                        )
                    }

                    sectionHeader("Advanced")
                    DisclosureGroup(isExpanded: $showAdvanced) {
                        VStack(spacing: 2) {
                            ForEach(ShellNavigationCatalog.advancedWorkspaces) { ws in
                                navRow(
                                    title: ws.rawValue,
                                    systemImage: ws.symbol,
                                    item: .workspace(ws)
                                )
                            }
                            navRow(
                                title: "Release Notes",
                                systemImage: "sparkles.rectangle.stack.fill",
                                item: .releaseNotes,
                                countBadge: FleetReleaseNotesCatalog.currentVersionTag
                            )
                        }
                        .padding(.top, FleetTheme.Spacing.xs)
                    } label: {
                        HStack(spacing: FleetTheme.Spacing.s) {
                            Image(systemName: "slider.horizontal.3")
                                .frame(width: FleetTheme.IconSize.sidebar)
                                .foregroundStyle(.secondary)
                            Text("Control Plane & Notes")
                                .workspaceFont(.body)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .padding(.horizontal, FleetTheme.Spacing.s)
                    .padding(.vertical, FleetTheme.Spacing.xs)
                    .accessibilityLabel("Advanced workspaces and release notes")
                }
                .padding(.horizontal, FleetTheme.Spacing.s)
                .padding(.vertical, FleetTheme.Spacing.m)
            }

            Divider()

            sidebarFooter
        }
        .background(.background.secondary)
        .onChange(of: collapseInfrastructure) { _, _ in
            infrastructureExpandedOverride = nil
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Workspace navigation")
    }

    private var infrastructureDisclosureGroup: some View {
        let online = store.state.onlineCount
        let total = store.state.hostOrder.count
        let offline = ShellStatusResolver.offlineHostCount(in: store)
        let warnings = ShellStatusResolver.warningHostCount(in: store)

        return DisclosureGroup(isExpanded: isInfrastructureExpanded) {
            VStack(spacing: 2) {
                if store.orderedHosts.isEmpty {
                    Text("No machines configured")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, FleetTheme.Spacing.s)
                        .padding(.vertical, FleetTheme.Spacing.xs)
                } else {
                    ForEach(store.orderedHosts, id: \.0.id) { cfg, hs in
                        hostSelectionRow(cfg: cfg, state: hs)
                    }
                }
            }
            .padding(.top, FleetTheme.Spacing.xs)
        } label: {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                HStack(spacing: FleetTheme.Spacing.xs) {
                    Image(systemName: offline > 0 ? "exclamationmark.triangle.fill" : "desktopcomputer")
                        .foregroundStyle(offline > 0 ? FleetTheme.Status.failure.color : Color.secondary)
                        .frame(width: FleetTheme.IconSize.sidebar)
                    Text("Machines: \(online)/\(total) online")
                        .workspaceFont(.bodyEmphasis)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                if offline > 0 || warnings > 0 {
                    HStack(spacing: FleetTheme.Spacing.xs) {
                        if offline > 0 {
                            StatusBadge("\(offline) offline", status: .failure)
                        }
                        if warnings > 0 {
                            StatusBadge("\(warnings) warn", status: .warning)
                        }
                    }
                    .padding(.leading, FleetTheme.IconSize.sidebar + FleetTheme.Spacing.xs)
                }
            }
            .contentShape(Rectangle())
        }
        .padding(.horizontal, FleetTheme.Spacing.s)
        .padding(.vertical, FleetTheme.Spacing.xs)
        .help("Machines: \(online) of \(total) online\(offline > 0 ? ", \(offline) offline" : ""). Click to expand.")
        .accessibilityLabel("Machines: \(online) of \(total) online\(offline > 0 ? ", \(offline) offline" : "")")
    }

    private func hostSelectionRow(cfg: HostConfig, state: HostState) -> some View {
        let isSelected = store.selection == .host(cfg.id)
        return Button {
            store.selection = .host(cfg.id)
        } label: {
            HostRow(host: cfg, state: state)
                .padding(.horizontal, FleetTheme.Spacing.s)
                .padding(.vertical, FleetTheme.Spacing.xs)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    isSelected ? Color.accentColor.opacity(0.18) : Color.clear,
                    in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help("\(cfg.name) (\(cfg.id)) — \(state.reachability.shortLabel)")
        .contextMenu {
            hostContextMenu(cfg: cfg, state: state)
        }
    }

    @ViewBuilder
    private func hostContextMenu(cfg: HostConfig, state: HostState) -> some View {
        let hwState: ContextObjectRuntimeState = state.reachability.isOnline ? .online : .offline
        let hwCtx = ContextActionContext(
            projectID: store.projectFolderPath,
            repositoryID: store.projectFolderPath,
            objectID: cfg.id,
            objectType: .hardware,
            objectState: hwState,
            isRuntimeAvailable: state.reachability.isOnline,
            objectDisplayName: cfg.name
        )
        ForEach(ContextMenuProvider.menu(for: hwCtx)) { item in
            Button {
                switch item.actionID {
                case "hardware.inspectResources", "hardware.viewWorkloads":
                    store.selection = .host(cfg.id)
                case "hardware.reconnect", "hardware.diagnose":
                    Task { await store.refreshAll() }
                default:
                    store.selection = .host(cfg.id)
                }
            } label: {
                Label(item.title, systemImage: item.systemImage)
            }
            .disabled(!item.isEnabled)
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .workspaceFont(.metadata)
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .padding(.horizontal, FleetTheme.Spacing.s)
            .padding(.top, FleetTheme.Spacing.xs)
    }

    private func navRow(
        title: String,
        systemImage: String,
        item: SidebarItem,
        countBadge: String? = nil,
        statusBadge: (text: String, status: FleetTheme.Status)? = nil
    ) -> some View {
        let isSelected = store.selection == item
        return Button {
            store.selection = item
        } label: {
            HStack(spacing: FleetTheme.Spacing.s) {
                Image(systemName: systemImage)
                    .frame(width: FleetTheme.IconSize.sidebar)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                Text(title)
                    .workspaceFont(isSelected ? .bodyEmphasis : .body)
                    .foregroundStyle(isSelected ? Color.primary : Color.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: FleetTheme.Spacing.xs)
                if let statusBadge {
                    StatusBadge(statusBadge.text, status: statusBadge.status)
                } else if let countBadge {
                    Text(countBadge)
                        .workspaceFont(.metadata)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                }
            }
            .padding(.horizontal, FleetTheme.Spacing.s)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? Color.accentColor.opacity(0.18) : Color.clear,
                in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
            SettingsLink {
                HStack(spacing: FleetTheme.Spacing.s) {
                    Image(systemName: "gearshape")
                        .frame(width: FleetTheme.IconSize.sidebar)
                        .foregroundStyle(.secondary)
                    Text("Settings")
                        .workspaceFont(.body)
                    Spacer()
                }
                .padding(.horizontal, FleetTheme.Spacing.s)
                .padding(.vertical, FleetTheme.Spacing.xs)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open Fleet Settings (⌘,)")
            .accessibilityLabel("Settings")

            HStack(spacing: FleetTheme.Spacing.xs) {
                let id = FleetRuntimeVersionIdentity.current(featureFlags: store.config.featureFlags)
                Text("v\(id.fleetVersion) (b\(id.buildNumber)) · \(store.config.featureFlags.wazirScheduler ? "Wazir" : "Shadow")+\(store.config.featureFlags.deepseekHarness ? "DeepSeek" : "Loop")")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, FleetTheme.Spacing.s)

            HStack(spacing: FleetTheme.Spacing.xs) {
                if store.isRefreshing {
                    ProgressView().controlSize(.mini)
                }
                if let health = store.startupHealth {
                    let status: FleetTheme.Status = health.isDegradedMode ? .warning : .ok
                    Image(systemName: status.systemImage)
                        .foregroundStyle(status.color)
                        .imageScale(.small)
                    Text(health.summaryLabel)
                        .workspaceFont(.metadata)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                RelativeTime(date: store.lastFullRefresh, prefix: "")
                    .workspaceFont(.metadata)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, FleetTheme.Spacing.s)
        }
        .padding(.horizontal, FleetTheme.Spacing.s)
        .padding(.vertical, FleetTheme.Spacing.s)
    }
}

// MARK: - Compact / Laptop Icon-Only Rail

private struct WiredIconSidebarRail: View {
    @Environment(FleetStore.self) private var store
    @State private var showMachinesPopover = false
    @State private var showAdvancedPopover = false

    var body: some View {
        let online = store.state.onlineCount
        let total = store.state.hostOrder.count
        let offline = ShellStatusResolver.offlineHostCount(in: store)
        let runningOps = store.state.runningOperations.count
        let flowBadge = ShellNavigationCatalog.flowBadge(for: store)

        let isHostSelected: Bool = {
            if case .host = store.selection { return true }
            return false
        }()
        let isAdvancedSelected: Bool = {
            switch store.selection {
            case .releaseNotes: return true
            case .workspace(let ws): return ShellNavigationCatalog.advancedWorkspaces.contains(ws)
            default: return false
            }
        }()

        VStack(spacing: FleetTheme.Spacing.xs) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: FleetTheme.Spacing.xs) {
                    // Primary Workspaces
                    railButton(title: "Home", systemImage: "house.fill", item: .overview, badgeCount: runningOps)
                    railButton(
                        title: "Flow",
                        systemImage: "drop.halffull",
                        item: .flow,
                        badgeStatus: flowBadge?.status
                    )
                    railButton(title: "Quality Center", systemImage: "checkmark.seal.fill", item: .workspace(.qualityCenter))
                    railButton(title: "Learning Center", systemImage: "brain", item: .workspace(.learningCenter))
                    railButton(title: "Git & Releases", systemImage: "arrow.triangle.pull", item: .gitOperations)

                    Divider()
                        .padding(.horizontal, FleetTheme.Spacing.s)
                        .padding(.vertical, 2)

                    // Operations & Diagnostics
                    railButton(title: "Activity", systemImage: "list.bullet.rectangle", item: .activity, badgeCount: runningOps)
                    railButton(title: "Recovery Center", systemImage: "cross.case.fill", item: .recovery)
                    railButton(title: "Live Stats", systemImage: "waveform.path.ecg.rectangle", item: .liveStats)
                    railButton(title: "Visual Studio", systemImage: "square.3.layers.3d", item: .studio)

                    Divider()
                        .padding(.horizontal, FleetTheme.Spacing.s)
                        .padding(.vertical, 2)

                    // Infrastructure & Resources
                    Button {
                        showMachinesPopover.toggle()
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: offline > 0 ? "exclamationmark.triangle.fill" : "desktopcomputer")
                                .workspaceFont(.title)
                                .foregroundStyle(
                                    offline > 0
                                        ? FleetTheme.Status.failure.color
                                        : (isHostSelected ? Color.accentColor : Color.secondary)
                                )
                                .frame(width: 40, height: 34)
                                .background(
                                    (isHostSelected || showMachinesPopover) ? Color.accentColor.opacity(0.18) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control)
                                )
                            if offline > 0 {
                                Text("\(offline)")
                                    .workspaceFont(.metadata)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 4)
                                    .background(FleetTheme.Status.failure.color, in: Capsule())
                                    .offset(x: 2, y: -2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Machines: \(online)/\(total) online\(offline > 0 ? " (\(offline) offline)" : "")")
                    .accessibilityLabel("Machines: \(online) of \(total) online\(offline > 0 ? ", \(offline) offline" : "")")
                    .popover(isPresented: $showMachinesPopover, arrowEdge: .trailing) {
                        machinesPopover
                    }

                    railButton(title: "Cloud Services", systemImage: "server.rack", item: .cloudServices)
                    railButton(title: "Hugging Face", systemImage: "shippingbox.and.arrow.backward.fill", item: .huggingFaceUnsloth)

                    Divider()
                        .padding(.horizontal, FleetTheme.Spacing.s)
                        .padding(.vertical, 2)

                    // Advanced
                    Button {
                        showAdvancedPopover.toggle()
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .workspaceFont(.title)
                            .foregroundStyle(isAdvancedSelected ? Color.accentColor : Color.secondary)
                            .frame(width: 40, height: 34)
                            .background(
                                (isAdvancedSelected || showAdvancedPopover) ? Color.accentColor.opacity(0.18) : Color.clear,
                                in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Advanced workspaces and Release Notes")
                    .accessibilityLabel("Advanced workspaces and Release Notes")
                    .popover(isPresented: $showAdvancedPopover, arrowEdge: .trailing) {
                        advancedPopover
                    }
                }
                .padding(.vertical, FleetTheme.Spacing.s)
            }

            Divider()
                .padding(.horizontal, FleetTheme.Spacing.s)

            SettingsLink {
                Image(systemName: "gearshape")
                    .workspaceFont(.title)
                    .foregroundStyle(.secondary)
                    .frame(width: 40, height: 34)
            }
            .buttonStyle(.plain)
            .help("Settings (⌘,)")
            .accessibilityLabel("Settings")
            .padding(.bottom, FleetTheme.Spacing.s)
        }
        .background(.background.secondary)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Navigation rail")
    }

    private func railButton(
        title: String,
        systemImage: String,
        item: SidebarItem,
        badgeCount: Int = 0,
        badgeStatus: FleetTheme.Status? = nil
    ) -> some View {
        let isSelected = store.selection == item
        return Button {
            store.selection = item
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: systemImage)
                    .workspaceFont(.title)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .frame(width: 40, height: 34)
                    .background(
                        isSelected ? Color.accentColor.opacity(0.18) : Color.clear,
                        in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control)
                    )
                if let badgeStatus {
                    Image(systemName: badgeStatus.systemImage)
                        .imageScale(.small)
                        .foregroundStyle(badgeStatus.color)
                        .background(Circle().fill(.background))
                        .offset(x: 2, y: -2)
                } else if badgeCount > 0 {
                    Text("\(badgeCount)")
                        .workspaceFont(.metadata)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .background(FleetTheme.Status.running.color, in: Capsule())
                        .offset(x: 2, y: -2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var machinesPopover: some View {
        let online = store.state.onlineCount
        let total = store.state.hostOrder.count
        let offline = ShellStatusResolver.offlineHostCount(in: store)

        return VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            HStack(spacing: FleetTheme.Spacing.s) {
                Text("Machines: \(online)/\(total) online")
                    .workspaceFont(.headline)
                Spacer()
                if offline > 0 {
                    StatusBadge("\(offline) offline", status: .failure)
                }
            }
            Divider()
            if store.orderedHosts.isEmpty {
                Text("No machines configured.")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(spacing: FleetTheme.Spacing.xs) {
                        ForEach(store.orderedHosts, id: \.0.id) { cfg, hs in
                            let selected = store.selection == .host(cfg.id)
                            Button {
                                store.selection = .host(cfg.id)
                                showMachinesPopover = false
                            } label: {
                                HostRow(host: cfg, state: hs)
                                    .padding(.horizontal, FleetTheme.Spacing.s)
                                    .padding(.vertical, FleetTheme.Spacing.xs)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(
                                        selected ? Color.accentColor.opacity(0.18) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control)
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(cfg.name), \(hs.reachability.shortLabel)")
                        }
                    }
                }
                .frame(maxHeight: 320)
            }
        }
        .padding(FleetTheme.Spacing.m)
        .frame(width: 280)
    }

    private var advancedPopover: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            Text("Advanced Workspaces")
                .workspaceFont(.headline)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(ShellNavigationCatalog.advancedWorkspaces) { ws in
                        let selected = store.selection == .workspace(ws)
                        Button {
                            store.selection = .workspace(ws)
                            showAdvancedPopover = false
                        } label: {
                            HStack(spacing: FleetTheme.Spacing.s) {
                                Image(systemName: ws.symbol)
                                    .frame(width: FleetTheme.IconSize.sidebar)
                                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                                Text(ws.rawValue)
                                    .workspaceFont(selected ? .bodyEmphasis : .body)
                                Spacer()
                            }
                            .padding(.horizontal, FleetTheme.Spacing.s)
                            .padding(.vertical, 6)
                            .background(
                                selected ? Color.accentColor.opacity(0.18) : Color.clear,
                                in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    Divider()
                        .padding(.vertical, FleetTheme.Spacing.xs)
                    Button {
                        store.selection = .releaseNotes
                        showAdvancedPopover = false
                    } label: {
                        HStack(spacing: FleetTheme.Spacing.s) {
                            Image(systemName: "sparkles.rectangle.stack.fill")
                                .frame(width: FleetTheme.IconSize.sidebar)
                                .foregroundStyle(store.selection == .releaseNotes ? Color.accentColor : Color.secondary)
                            Text("Release Notes")
                                .workspaceFont(.body)
                            Spacer()
                            Text(FleetReleaseNotesCatalog.currentVersionTag)
                                .workspaceFont(.metadata)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, FleetTheme.Spacing.s)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxHeight: 360)
        }
        .padding(FleetTheme.Spacing.m)
        .frame(width: 260)
    }
}
