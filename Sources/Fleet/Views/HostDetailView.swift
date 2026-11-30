import FleetCore
import SwiftUI

struct HostDetailView: View {
    @Environment(FleetStore.self) private var store
    var host: HostConfig
    var state: HostState

    private var subtitleText: String? {
        let joined = [host.role, host.hardware].compactMap { $0 }.joined(separator: " · ")
        return joined.isEmpty ? nil : joined
    }

    private var reachabilityBadgeTitle: String {
        switch state.reachability {
        case .online(let ms, _):
            return ms < 1 ? "Online (local)" : String(format: "Online · %.0f ms", ms)
        case .offline:
            return "Offline"
        case .unknown:
            return state.isProbing ? "Probing…" : "Not probed"
        }
    }

    var body: some View {
        WorkspacePage(
            title: host.name,
            subtitle: subtitleText,
            systemImage: host.os.symbol
        ) {
            StatusBadge(reachabilityBadgeTitle, status: state.reachability.themeStatus, systemImage: state.reachability.systemImage)
            Button {
                Task { await store.refresh(host.id) }
            } label: {
                Label(state.isProbing ? "Refreshing…" : "Refresh", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .disabled(state.isProbing)
            .help("Probe reachability, metrics, and runtime inventory for \(host.name)")
            .accessibilityLabel("Refresh \(host.name)")
        } content: {
            infoSection
            if host.collectMetrics { metricsSection }
            ForEach(host.enabledRuntimes) { rt in
                RuntimeSection(
                    host: host,
                    runtime: rt,
                    state: state.runtimes[rt.kind] ?? RuntimeState(kind: rt.kind),
                    baseURL: Endpoint.baseURL(host: host, runtime: rt, state: state)
                )
            }
            if host.enabledRuntimes.isEmpty {
                ContentUnavailableView(
                    "No runtimes configured",
                    systemImage: "shippingbox",
                    description: Text("Add Ollama, LM Studio, llama.cpp or MLX in Settings → Hosts.")
                )
            }
        }
    }

    private var infoSection: some View {
        SectionCard(title: "Host Information", systemImage: "info.circle") {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: FleetTheme.Spacing.l, verticalSpacing: FleetTheme.Spacing.s) {
                row("Status") {
                    switch state.reachability {
                    case .online(let ms, let addr):
                        Label(
                            ms < 1 ? "Online (this Mac)" : String(format: "Online · %.1f ms via %@", ms, addr),
                            systemImage: FleetTheme.Status.ok.systemImage
                        )
                        .foregroundStyle(FleetTheme.Status.ok.color)
                    case .offline(let reason):
                        Label("Offline: \(reason)", systemImage: FleetTheme.Status.failure.systemImage)
                            .foregroundStyle(FleetTheme.Status.failure.color)
                    case .unknown:
                        Label(state.isProbing ? "Probing…" : "Not probed yet", systemImage: FleetTheme.Status.neutral.systemImage)
                            .foregroundStyle(.secondary)
                    }
                }
                row("Last seen") { RelativeTime(date: state.lastSeen) }
                row("Aliases") { Text(([host.id] + host.aliases).joined(separator: ", ")).textSelection(.enabled) }
                row("OS") { Label(host.os.displayName, systemImage: host.os.symbol) }
                if let ip = state.tailscale?.ipv4Address ?? host.tailscaleIP {
                    row("Tailscale") {
                        AdaptiveActionRow(spacing: FleetTheme.Spacing.s) {
                            CopyableText(text: ip)
                            if let dns = state.tailscale?.dnsName {
                                Text(dns.trimmingCharacters(in: CharacterSet(charactersIn: ".")))
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(.secondary)
                            }
                            tailscaleBadge
                        }
                    }
                }
                if let ip = host.lanIP { row("LAN") { CopyableText(text: ip) } }
                row("SSH") {
                    if let target = host.sshTarget {
                        CopyableText(text: "ssh \(target)")
                    } else {
                        Text("not configured").foregroundStyle(.secondary)
                    }
                }
                if let gb = host.memoryGB { row("Memory") { Text("\(gb) GB").workspaceFont(.numeric) } }
            }
            .workspaceFont(.body)
        }
    }

    @ViewBuilder private var tailscaleBadge: some View {
        if let ts = state.tailscale {
            StatusBadge(ts.online ? "Tailnet online" : "Tailnet offline", status: ts.online ? .ok : .warning)
                .help("Tailscale name: \(ts.hostName)")
        }
        if let auth = state.tailscaleAuthState {
            StatusBadge(auth.shortLabel, status: auth.isAuthenticatedForExecution ? .ok : .failure)
        }
    }

    private func row<V: View>(_ label: String, @ViewBuilder _ value: () -> V) -> some View {
        GridRow {
            Text(label)
                .workspaceFont(.secondary)
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.trailing)
            value()
        }
    }

    private var metricsSection: some View {
        SectionCard(title: "Resources", systemImage: "cpu") {
            if let d = state.metricsUpdated {
                RelativeTime(date: d, prefix: "Updated ")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            }
        } content: {
            if let m = state.metrics {
                AdaptiveGrid(minColumnWidth: 240, maxColumns: 2) {
                    MeterBar(label: "Memory", fraction: m.memoryUsedFraction, detail: m.memoryDetail)
                    MeterBar(label: "CPU load (1m)", fraction: m.loadFraction, detail: m.loadDetail)
                }
                ForEach(Array(m.gpus.enumerated()), id: \.offset) { _, g in
                    AdaptiveGrid(minColumnWidth: 200, maxColumns: 3) {
                        MeterBar(
                            label: g.name,
                            fraction: g.utilizationPercent.map { $0 / 100 },
                            detail: g.utilizationPercent.map { "\(Int($0))% util" } ?? "util n/a"
                        )
                        MeterBar(
                            label: "VRAM",
                            fraction: vramFraction(g),
                            detail: g.memoryTotalMB == nil ? "unified memory" :
                                "\(Int(g.memoryUsedMB ?? 0)) / \(Int(g.memoryTotalMB!)) MB"
                        )
                        MetricTile(
                            title: "Temperature",
                            value: g.temperatureC.map { "\(Int($0)) °C" } ?? "—",
                            status: (g.temperatureC ?? 0) > 85 ? .warning : .neutral,
                            systemImage: "thermometer.medium"
                        )
                    }
                }
                AdaptiveActionRow(spacing: FleetTheme.Spacing.m) {
                    if let os = m.osVersion { Text(os) }
                    if let chip = m.chip { Text(chip) }
                    if let up = m.uptimeSeconds {
                        Text("up \(Format.relative(Date().addingTimeInterval(-Double(up))).replacingOccurrences(of: " ago", with: ""))")
                    }
                }
                .workspaceFont(.secondary)
                .foregroundStyle(.secondary)
            } else if let e = state.metricsError {
                Label(e, systemImage: FleetTheme.Status.warning.systemImage)
                    .workspaceFont(.secondary)
                    .foregroundStyle(FleetTheme.Status.warning.color)
            } else if host.sshTarget == nil && !host.isLocal {
                Text("Set an SSH target to collect CPU/memory/GPU metrics.")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            } else {
                Text(state.reachability.isOnline ? "Collecting…" : "Unavailable while offline")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func vramFraction(_ g: GPUMetrics) -> Double? {
        guard let u = g.memoryUsedMB, let t = g.memoryTotalMB, t > 0 else { return nil }
        return u / t
    }
}

struct RuntimeSection: View {
    @Environment(FleetStore.self) private var store
    var host: HostConfig
    var runtime: RuntimeConfig
    var state: RuntimeState
    var baseURL: URL?
    @State private var showingAdd = false
    @State private var newModel = ""
    @State private var selectedModel: ModelInfo.ID?

    private var runtimeStatusTitle: String {
        switch state.status {
        case .online: "Online"
        case .unreachable: state.isStale ? "Stale" : "Unreachable"
        case .unknown: "Unknown"
        }
    }

    var body: some View {
        SectionCard(
            title: runtime.kind.displayName + (state.version.map { " v\($0)" } ?? ""),
            systemImage: "shippingbox",
            statusBadge: (runtimeStatusTitle, state.themeStatus)
        ) {
            if let u = baseURL {
                CopyableText(text: u.absoluteString)
                    .workspaceFont(.monoSmall)
                    .foregroundStyle(.secondary)
            }
            if state.isStale {
                StatusBadge("Cached inventory", status: .warning, systemImage: "clock")
            }
            if let d = state.lastUpdated {
                RelativeTime(date: d)
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            }
            Button {
                showingAdd = true
            } label: {
                Label("Add Model", systemImage: "plus")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Plan adding a model to \(host.name) (\(runtime.kind.displayName))")
            .accessibilityLabel("Add model to \(runtime.kind.displayName)")
            .popover(isPresented: $showingAdd, arrowEdge: .bottom) { addPopover }
        } content: {
            if case .unreachable(let e) = state.status {
                Label(e, systemImage: FleetTheme.Status.warning.systemImage)
                    .workspaceFont(.secondary)
                    .foregroundStyle(state.isStale ? FleetTheme.Status.warning.color : FleetTheme.Status.failure.color)
            }
            if state.models.isEmpty {
                Text(state.status == .online ? "No models installed." : "No inventory yet.")
                    .workspaceFont(.body)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, FleetTheme.Spacing.xs)
            } else if store.workspace.layout.profile <= .laptop {
                compactModelList
            } else {
                modelTable
            }
        }
    }

    private var compactModelList: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            ForEach(state.models) { m in
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    HStack(spacing: FleetTheme.Spacing.s) {
                        if m.isLoaded {
                            StatusBadge("Loaded", status: .ok, systemImage: "bolt.fill")
                        }
                        Text(m.name)
                            .workspaceFont(.mono)
                            .textSelection(.enabled)
                            .lineLimit(1)
                        Spacer()
                        Text(m.sizeBytes.map(Format.bytes) ?? "—")
                            .workspaceFont(.numeric)
                            .foregroundStyle(.secondary)
                    }
                    AdaptiveActionRow(spacing: FleetTheme.Spacing.m) {
                        if let p = m.parameterSize { Text("Params: \(p)") }
                        if let q = m.quantization { Text("Quant: \(q)") }
                        if let v = m.vramBytes.map(Format.bytes) { Text("VRAM: \(v)") }
                        if let mod = m.modifiedAt.map({ Format.relative($0) }) { Text("Modified: \(mod)") }
                    }
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
                }
                .padding(FleetTheme.Spacing.s)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                .contextMenu { modelActions(for: m.id) }
            }
        }
    }

    private var modelTable: some View {
        Table(state.models, selection: $selectedModel) {
            TableColumn("Model") { m in
                HStack(spacing: FleetTheme.Spacing.s) {
                    if m.isLoaded {
                        Image(systemName: "bolt.fill")
                            .foregroundStyle(FleetTheme.Status.ok.color)
                            .help("Loaded in memory")
                            .accessibilityLabel("Loaded in memory")
                    }
                    Text(m.name).workspaceFont(.mono).textSelection(.enabled)
                }
            }
            .width(min: 180, ideal: 300)
            TableColumn("Params") { m in Text(m.parameterSize ?? "—").workspaceFont(.secondary) }.width(min: 55, ideal: 75)
            TableColumn("Quant") { m in Text(m.quantization ?? "—").workspaceFont(.secondary) }.width(min: 65, ideal: 90)
            TableColumn("Size") { m in Text(m.sizeBytes.map(Format.bytes) ?? "—").workspaceFont(.numeric) }.width(min: 65, ideal: 80)
            TableColumn("VRAM") { m in Text(m.vramBytes.map(Format.bytes) ?? (m.isLoaded ? "loaded" : "—")).workspaceFont(.numeric) }.width(min: 65, ideal: 80)
            TableColumn("Modified") { m in Text(m.modifiedAt.map { Format.relative($0) } ?? "—").workspaceFont(.secondary) }.width(min: 70, ideal: 90)
        }
        .contextMenu(forSelectionType: ModelInfo.ID.self) { ids in
            if let name = ids.first {
                modelActions(for: name)
            }
        }
        .frame(minHeight: min(280, CGFloat(state.models.count) * 28 + 34), maxHeight: 360)
    }

    @ViewBuilder
    private func modelActions(for name: String) -> some View {
        Button("Reload \(name)") { store.prepare(.reload, model: name, host: host.id, runtime: runtime.kind) }
        Button("Update \(name)") { store.prepare(.update, model: name, host: host.id, runtime: runtime.kind) }
        Divider()
        Button("Remove \(name)…", role: .destructive) { store.prepare(.remove, model: name, host: host.id, runtime: runtime.kind) }
        Divider()
        Button("Copy Name") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(name, forType: .string)
        }
    }

    private var addPopover: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            Text("Add model to \(host.name) · \(runtime.kind.displayName)")
                .workspaceFont(.headline)
            TextField(runtime.kind == .ollama ? "e.g. qwen2.5:7b" : "e.g. org/repo or org/repo:Q4_K_M", text: $newModel)
                .textFieldStyle(.roundedBorder)
                .workspaceFont(.mono)
                .frame(minWidth: 260, idealWidth: 320)
                .onSubmit(plan)
            HStack {
                Spacer()
                Button("Cancel") { showingAdd = false }
                Button("Plan…", action: plan)
                    .keyboardShortcut(.defaultAction)
                    .disabled(newModel.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(FleetTheme.Spacing.m)
    }

    private func plan() {
        let m = newModel.trimmingCharacters(in: .whitespaces)
        guard !m.isEmpty else { return }
        showingAdd = false
        newModel = ""
        store.prepare(.add, model: m, host: host.id, runtime: runtime.kind)
    }
}
