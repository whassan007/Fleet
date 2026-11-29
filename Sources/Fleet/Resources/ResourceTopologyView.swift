import AppKit
import FleetCore
import SwiftUI

/// Interactive layered left-to-right topology graph of the Fleet resource inventory:
/// Fleet → Providers → Machines → Runtimes/Accounts → Models → Active Tasks.
struct ResourceTopologyView: View {
    var onSelect: (String) -> Void

    @Environment(FleetStore.self) private var store
    private var center: ResourceCenter { store.resources }

    @State private var showAllModels = false
    @State private var selectedNodeID: String?
    @State private var popoverNodeID: String?
    @State private var zoomScale: CGFloat = 1.0
    @State private var gestureMagnification: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var dragTranslation: CGSize = .zero

    private var effectiveScale: CGFloat {
        min(max(zoomScale * gestureMagnification, 0.35), 2.2)
    }

    private var effectiveOffset: CGSize {
        CGSize(
            width: panOffset.width + dragTranslation.width,
            height: panOffset.height + dragTranslation.height
        )
    }

    var body: some View {
        let snapshot = center.snapshot
        let layout = TopologyLayout.build(
            from: snapshot,
            showAllModels: showAllModels,
            now: snapshot.generatedAt
        )

        VStack(spacing: 0) {
            toolbar(layout: layout, snapshot: snapshot)
            Divider()

            if !layout.bottlenecks.isEmpty {
                bottlenecksBar(bottlenecks: layout.bottlenecks)
                Divider()
            }

            if snapshot.profiles.isEmpty {
                emptyState
            } else {
                graphArea(layout: layout, snapshot: snapshot)
            }

            Divider()
            statusLegendBar
        }
        .background(.background)
    }

    // MARK: - Toolbar

    private func toolbar(layout: TopologyLayout, snapshot: ResourceInventorySnapshot) -> some View {
        HStack(spacing: 12) {
            Label("Resource Topology", systemImage: "point.3.connected.trianglepath.dotted")
                .font(.headline)

            if !snapshot.profiles.isEmpty {
                Toggle("Show all models", isOn: $showAllModels)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.callout)

                if layout.totalModelCount > 0 {
                    Text("\(layout.visibleModelCount) / \(layout.totalModelCount) models")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .help("Models discovered across connected runtimes (Source: Provider-reported / Measured)")
                }
            }

            Spacer()

            HStack(spacing: 4) {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) {
                        zoomScale = max(0.35, zoomScale - 0.15)
                    }
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                        .accessibilityLabel("Zoom out")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(effectiveScale <= 0.36)

                Button {
                    withAnimation(.easeOut(duration: 0.15)) {
                        zoomScale = 1.0
                        panOffset = .zero
                    }
                } label: {
                    Text("\(Int((effectiveScale * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .frame(minWidth: 38)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Reset zoom and pan")

                Button {
                    withAnimation(.easeOut(duration: 0.15)) {
                        zoomScale = min(2.2, zoomScale + 0.15)
                    }
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                        .accessibilityLabel("Zoom in")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(effectiveScale >= 2.19)
            }

            Button {
                Task { await center.refreshAll() }
            } label: {
                if center.isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 14, height: 14)
                } else {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(center.isRefreshing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: - Bottlenecks Legend

    private func bottlenecksBar(bottlenecks: [TopologyNode]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Label("Bottlenecks (\(bottlenecks.count))", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)

                ForEach(bottlenecks) { node in
                    Button {
                        selectedNodeID = node.id
                        popoverNodeID = node.id
                        onSelect(node.targetID)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: node.symbol)
                                .imageScale(.small)
                                .accessibilityHidden(true)
                            Text(node.title)
                                .lineLimit(1)
                            if let util = node.utilization {
                                Text(util.label)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.orange.opacity(0.14), in: Capsule())
                        .overlay(Capsule().strokeBorder(.orange.opacity(0.55), lineWidth: 1))
                        .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .help(node.utilization?.detail ?? "Saturated resource")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
        }
        .background(.orange.opacity(0.06))
    }

    // MARK: - Empty State

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Resources Connected", systemImage: "point.3.connected.trianglepath.dotted")
        } description: {
            Text("Connect a local inference server, cloud provider, or coding agent to see its live topology.")
        } actions: {
            Button {
                Task { await center.refreshAll() }
            } label: {
                Label("Refresh Inventory", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.borderedProminent)
            .disabled(center.isRefreshing)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Interactive Graph Area

    private func graphArea(layout: TopologyLayout, snapshot: ResourceInventorySnapshot) -> some View {
        let scaledWidth = max(layout.canvasSize.width * effectiveScale, 600)
        let scaledHeight = max(layout.canvasSize.height * effectiveScale, 420)

        return ScrollView([.horizontal, .vertical]) {
            ZStack(alignment: .topLeading) {
                Color.clear
                    .frame(width: scaledWidth, height: scaledHeight)

                ZStack(alignment: .topLeading) {
                    // Column headers
                    ForEach(layout.headers) { header in
                        HStack(spacing: 5) {
                            Text(header.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text("\(header.count)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(.quaternary.opacity(0.6), in: Capsule())
                        }
                        .frame(width: header.width, alignment: .leading)
                        .position(x: header.x + header.width / 2, y: 18)
                    }

                    // Edges canvas (single render pass for performance)
                    Canvas { context, _ in
                        for edge in layout.edges {
                            var path = Path()
                            path.move(to: edge.fromPoint)
                            let dx = max(32, (edge.toPoint.x - edge.fromPoint.x) * 0.5)
                            let c1 = CGPoint(x: edge.fromPoint.x + dx, y: edge.fromPoint.y)
                            let c2 = CGPoint(x: edge.toPoint.x - dx, y: edge.toPoint.y)
                            path.addCurve(to: edge.toPoint, control1: c1, control2: c2)

                            switch edge.style {
                            case .critical:
                                context.stroke(
                                    path,
                                    with: .color(.red.opacity(0.85)),
                                    style: StrokeStyle(lineWidth: 1.75, lineCap: .round, dash: [5, 4])
                                )
                            case .warning:
                                context.stroke(
                                    path,
                                    with: .color(.orange.opacity(0.85)),
                                    style: StrokeStyle(lineWidth: 1.75, lineCap: .round)
                                )
                            case .normal:
                                context.stroke(
                                    path,
                                    with: .color(.secondary.opacity(0.4)),
                                    style: StrokeStyle(lineWidth: 1.25, lineCap: .round)
                                )
                            }
                        }
                    }
                    .frame(width: layout.canvasSize.width, height: layout.canvasSize.height)
                    .allowsHitTesting(false)

                    // Nodes
                    ForEach(layout.nodes) { node in
                        let isSelected = selectedNodeID == node.id
                        let isRefreshing = isNodeRefreshing(node)
                        let isPopoverPresented = Binding<Bool>(
                            get: { popoverNodeID == node.id },
                            set: { presented in
                                if !presented && popoverNodeID == node.id {
                                    popoverNodeID = nil
                                }
                            }
                        )

                        TopologyNodeCard(
                            node: node,
                            isSelected: isSelected,
                            isRefreshing: isRefreshing
                        )
                        .frame(width: node.frame.width, height: node.frame.height)
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                        .onTapGesture {
                            selectedNodeID = node.id
                            popoverNodeID = node.id
                            onSelect(node.targetID)
                        }
                        .popover(isPresented: isPopoverPresented, arrowEdge: .trailing) {
                            TopologyNodeDetailPopover(
                                node: node,
                                snapshot: snapshot,
                                onRefresh: { refresh(node: node, snapshot: snapshot) },
                                onTogglePause: { togglePause(node: node) },
                                onCopyID: { copyToPasteboard(node.targetID) }
                            )
                        }
                        .contextMenu {
                            nodeContextMenu(node: node, snapshot: snapshot)
                        }
                        .position(x: node.frame.midX, y: node.frame.midY)
                    }
                }
                .frame(width: layout.canvasSize.width, height: layout.canvasSize.height, alignment: .topLeading)
                .scaleEffect(effectiveScale, anchor: .topLeading)
                .offset(effectiveOffset)
            }
            .contentShape(Rectangle())
            .gesture(panGesture)
            .simultaneousGesture(magnifyGesture)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                dragTranslation = value.translation
            }
            .onEnded { value in
                panOffset = CGSize(
                    width: panOffset.width + value.translation.width,
                    height: panOffset.height + value.translation.height
                )
                dragTranslation = .zero
            }
    }

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                gestureMagnification = value.magnification
            }
            .onEnded { value in
                zoomScale = min(max(zoomScale * value.magnification, 0.35), 2.2)
                gestureMagnification = 1.0
            }
    }

    // MARK: - Context Menu & Actions

    @ViewBuilder
    private func nodeContextMenu(node: TopologyNode, snapshot: ResourceInventorySnapshot) -> some View {
        Button {
            refresh(node: node, snapshot: snapshot)
        } label: {
            Label("Refresh", systemImage: "arrow.clockwise")
        }

        if case .runtime(let profileState) = node.kind {
            let isPaused = profileState.profile.policy.paused
            Button {
                center.setPaused(profileState.id, !isPaused)
            } label: {
                Label(
                    isPaused ? "Resume" : "Pause",
                    systemImage: isPaused ? "play.circle" : "pause.circle"
                )
            }
        }

        Divider()

        Button {
            copyToPasteboard(node.targetID)
        } label: {
            Label("Copy ID", systemImage: "doc.on.doc")
        }
    }

    private func isNodeRefreshing(_ node: TopologyNode) -> Bool {
        switch node.kind {
        case .fleet:
            return center.isRefreshing
        case .runtime(let state):
            return center.refreshingIDs.contains(state.id)
        case .machine(let machine):
            return machine.runtimeProfileIDs.contains { center.refreshingIDs.contains($0) }
        case .provider(let descriptor):
            return center.snapshot.profiles.contains {
                $0.providerID == descriptor.id && center.refreshingIDs.contains($0.id)
            }
        case .model(_, let profileID):
            return center.refreshingIDs.contains(profileID)
        case .activeTasks(let state):
            return center.refreshingIDs.contains(state.id)
        }
    }

    private func refresh(node: TopologyNode, snapshot: ResourceInventorySnapshot) {
        switch node.kind {
        case .fleet:
            Task { await center.refreshAll() }
        case .provider(let descriptor):
            let ids = snapshot.profiles.filter { $0.providerID == descriptor.id }.map(\.id)
            Task {
                for id in ids {
                    await center.refresh(id)
                }
            }
        case .machine(let machine):
            var ids = Set(machine.runtimeProfileIDs)
            for p in snapshot.profiles where p.profile.machineID == machine.id {
                ids.insert(p.id)
            }
            let sortedIDs = ids.sorted()
            Task {
                for id in sortedIDs {
                    await center.refresh(id)
                }
            }
        case .runtime(let state):
            Task { await center.refresh(state.id) }
        case .model(_, let profileID):
            Task { await center.refresh(profileID) }
        case .activeTasks(let state):
            Task { await center.refresh(state.id) }
        }
    }

    private func togglePause(node: TopologyNode) {
        if case .runtime(let state) = node.kind {
            center.setPaused(state.id, !state.profile.policy.paused)
        }
    }

    private func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: - Status Legend

    private var statusLegendBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(ResourceStatus.allCases, id: \.self) { status in
                    HStack(spacing: 4) {
                        StatusDot(color: status.color, size: 7)
                        Text(status.label)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Divider()
                    .frame(height: 12)

                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 1)
                        .stroke(.red.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .frame(width: 18, height: 2)
                    Text("Offline / Auth / Quota")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 5) {
                    Capsule()
                        .fill(.orange.opacity(0.85))
                        .frame(width: 18, height: 2)
                    Text("Warning / Stale")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .background(.background.secondary.opacity(0.45))
    }
}

// MARK: - Node Card

private struct TopologyNodeCard: View {
    var node: TopologyNode
    var isSelected: Bool
    var isRefreshing: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: node.symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(node.isBottleneck ? .orange : node.status.color)
                .frame(width: 22, height: 22)
                .accessibilityLabel(node.layer.accessibilityKind)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(node.title)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if node.isStale && node.status != .stale {
                        Image(systemName: "clock.badge.exclamationmark")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                            .accessibilityLabel("Stale data")
                            .help("One or more metrics are stale")
                    }
                }

                if let subtitle = node.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isRefreshing {
                ProgressView()
                    .controlSize(.mini)
            } else if let util = node.utilization {
                UtilizationRing(utilization: util)
            }

            ResourceStatusBadge(status: node.status, compact: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    borderColor,
                    style: node.isStale
                        ? StrokeStyle(lineWidth: isSelected ? 2 : 1.25, dash: [4, 3])
                        : StrokeStyle(lineWidth: isSelected || node.isBottleneck ? 2 : 1)
                )
        )
        .shadow(
            color: node.isBottleneck ? .orange.opacity(0.55) : .clear,
            radius: node.isBottleneck ? 8 : 0
        )
    }

    private var borderColor: Color {
        if isSelected { return .accentColor }
        if node.isBottleneck { return .orange }
        if node.isStale { return .orange.opacity(0.65) }
        return .primary.opacity(0.12)
    }
}

// MARK: - Utilization Ring

private struct UtilizationRing: View {
    var utilization: TopologyUtilization

    private var tint: Color {
        if utilization.fraction >= 0.95 { return .red }
        if utilization.fraction >= 0.75 { return .orange }
        return .accentColor
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(.quaternary, lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: CGFloat(utilization.fraction))
                .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 18, height: 18)
        .accessibilityLabel(utilization.detail)
        .help(utilization.detail)
    }
}

// MARK: - Node Detail Popover

private struct TopologyNodeDetailPopover: View {
    var node: TopologyNode
    var snapshot: ResourceInventorySnapshot
    var onRefresh: () -> Void
    var onTogglePause: () -> Void
    var onCopyID: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: node.symbol)
                    .font(.title3)
                    .foregroundStyle(node.status.color)
                    .accessibilityLabel(node.layer.accessibilityKind)

                VStack(alignment: .leading, spacing: 2) {
                    Text(node.title)
                        .font(.headline)
                        .lineLimit(2)
                    Text(node.layer.accessibilityKind)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()
                ResourceStatusBadge(status: node.status)
            }

            if node.isStale {
                HStack(spacing: 6) {
                    Image(systemName: "clock.badge.exclamationmark")
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text("Data is stale and needs a fresh observation.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            if node.isBottleneck {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text("Bottleneck: resource is saturated or at concurrency limit.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            Divider()

            factsSection

            Divider()

            HStack(spacing: 8) {
                Button {
                    onRefresh()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if case .runtime(let state) = node.kind {
                    let isPaused = state.profile.policy.paused
                    Button {
                        onTogglePause()
                    } label: {
                        Label(
                            isPaused ? "Resume" : "Pause",
                            systemImage: isPaused ? "play.circle" : "pause.circle"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Spacer()

                Button {
                    onCopyID()
                } label: {
                    Label("Copy ID", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    @ViewBuilder
    private var factsSection: some View {
        switch node.kind {
        case .fleet:
            factRow(label: "Profiles", value: "\(snapshot.profiles.count)", provenance: .fleetCalculated)
            factRow(label: "Machines", value: "\(snapshot.machines.count)", provenance: .fleetCalculated)
            factRow(label: "Models", value: "\(snapshot.allModels.count)", provenance: .fleetCalculated)
            factRow(label: "Active tasks", value: "\(snapshot.runningCount)", provenance: .fleetCalculated)
            HStack {
                Text("Snapshot")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                RelativeTime(date: snapshot.generatedAt)
                    .font(.caption)
            }

        case .provider(let descriptor):
            let profiles = snapshot.profiles.filter { $0.providerID == descriptor.id }
            let modelCount = profiles.reduce(0) { $0 + $1.models.count }
            let latestRefresh = profiles.compactMap(\.lastRefresh).max()
            let firstError = profiles.compactMap(\.lastError).first

            factTextRow(label: "Category", value: descriptor.category.label)
            factRow(label: "Profiles", value: "\(profiles.count)", provenance: .fleetCalculated)
            factRow(label: "Models", value: "\(modelCount)", provenance: .fleetCalculated)
            HStack {
                Text("Last refresh")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                RelativeTime(date: latestRefresh)
                    .font(.caption)
            }
            if let error = firstError {
                errorBox(error.message)
            }

        case .machine(let machine):
            if let hw = machine.hardware, !hw.isEmpty {
                factTextRow(label: "Hardware", value: hw)
            }
            let cpuObs = machine.observations.first { $0.metric == ResourceMetricName.cpuUtilization }
            observationRow(label: "CPU", observation: cpuObs, format: { ResourceFormat.percent($0) })

            let memTotal = machine.observations.first { $0.metric == ResourceMetricName.memoryTotal }
            let memAvail = machine.observations.first { $0.metric == ResourceMetricName.memoryAvailable }
            if let total = memTotal, total.provenance != .unsupported, let t = total.value,
               let avail = memAvail, avail.provenance != .unsupported, let a = avail.value {
                factRow(
                    label: "Memory used",
                    value: "\(ResourceFormat.bytes(max(0, t - a))) / \(ResourceFormat.bytes(t))",
                    provenance: total.provenance,
                    isStale: total.isStale(at: snapshot.generatedAt) || avail.isStale(at: snapshot.generatedAt)
                )
            } else {
                factRow(label: "Memory", value: "Not exposed", provenance: .unsupported)
            }

            let linkedProfiles = snapshot.profiles.filter {
                $0.profile.machineID == machine.id || machine.runtimeProfileIDs.contains($0.id)
            }
            let modelsCount = linkedProfiles.reduce(0) { $0 + $1.models.count }
            factRow(label: "Runtimes", value: "\(linkedProfiles.count)", provenance: .fleetCalculated)
            factRow(label: "Models", value: "\(modelsCount)", provenance: .fleetCalculated)
            HStack {
                Text("Last seen")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                RelativeTime(date: machine.lastSeen)
                    .font(.caption)
            }

        case .runtime(let state):
            if let account = state.accountLabel, !account.isEmpty {
                factTextRow(label: "Account", value: account)
            }
            if let endpoint = state.profile.baseURL, !endpoint.isEmpty {
                factTextRow(label: "Endpoint", value: endpoint)
            }
            HStack {
                Text("Last refresh")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                RelativeTime(date: state.lastRefresh)
                    .font(.caption)
            }
            factRow(label: "Models", value: "\(state.models.count)", provenance: .providerReported)
            if let limit = state.concurrencyLimit {
                factRow(
                    label: "Concurrency",
                    value: "\(state.activeReservations) / \(limit)",
                    provenance: state.concurrencyLimitSource ?? .fleetCalculated
                )
            } else {
                factRow(
                    label: "Active tasks",
                    value: "\(state.activeReservations)",
                    provenance: .fleetCalculated
                )
            }
            if let latencyObs = state.observation(ResourceMetricName.latency),
               latencyObs.provenance != .unsupported,
               let ms = latencyObs.value {
                factRow(
                    label: "Latency",
                    value: String(format: "%.0f ms", ms),
                    provenance: latencyObs.provenance,
                    isStale: latencyObs.isStale(at: snapshot.generatedAt)
                )
            }
            if let error = state.lastError {
                errorBox(error.message)
            }

        case .model(let model, let profileID):
            factTextRow(label: "Availability", value: model.availability.label)
            if let ctx = model.contextWindow {
                factRow(label: "Context", value: "\(ResourceFormat.count(Double(ctx))) tokens", provenance: model.capabilityProvenance)
            }
            if let params = model.parameterSize, !params.isEmpty {
                factTextRow(label: "Parameters", value: params)
            }
            if let quant = model.quantization, !quant.isEmpty {
                factTextRow(label: "Quantization", value: quant)
            }
            if let size = model.sizeBytes {
                factRow(label: "Size", value: ResourceFormat.bytes(Double(size)), provenance: .providerReported)
            }
            if !model.capabilities.isEmpty {
                HStack(alignment: .top) {
                    Text("Capabilities")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(model.capabilities.map(\.rawValue).sorted().joined(separator: ", "))
                            .font(.caption)
                            .multilineTextAlignment(.trailing)
                        ProvenanceTag(provenance: model.capabilityProvenance)
                    }
                }
            }
            if let verifiedAt = model.lastVerifiedAt {
                HStack {
                    Text("Last verified")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    RelativeTime(date: verifiedAt)
                        .font(.caption)
                }
            }
            if let profile = snapshot.profiles.first(where: { $0.id == profileID }),
               let error = profile.lastError {
                errorBox(error.message)
            }

        case .activeTasks(let state):
            factRow(label: "Running", value: "\(state.activeReservations)", provenance: .fleetCalculated)
            if let limit = state.concurrencyLimit {
                factRow(
                    label: "Concurrency limit",
                    value: "\(limit)",
                    provenance: state.concurrencyLimitSource ?? .userConfigured
                )
            } else {
                factRow(label: "Concurrency limit", value: "Not exposed", provenance: .unsupported)
            }
            factRow(label: "Models available", value: "\(state.models.count)", provenance: .providerReported)
            HStack {
                Text("Last refresh")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                RelativeTime(date: state.lastRefresh)
                    .font(.caption)
            }
            if let error = state.lastError {
                errorBox(error.message)
            }
        }
    }

    private func factTextRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption)
                .lineLimit(2)
                .multilineTextAlignment(.trailing)
        }
    }

    private func factRow(label: String, value: String, provenance: MetricProvenance, isStale: Bool = false) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            if isStale {
                Image(systemName: "clock.badge.exclamationmark")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .accessibilityLabel("Stale")
            }
            Text(value)
                .font(.caption.monospacedDigit())
            ProvenanceTag(provenance: provenance)
        }
    }

    private func observationRow(
        label: String,
        observation: ResourceObservation?,
        format: (Double) -> String
    ) -> some View {
        if let obs = observation, obs.provenance != .unsupported, let val = obs.value {
            factRow(
                label: label,
                value: format(val),
                provenance: obs.provenance,
                isStale: obs.isStale(at: snapshot.generatedAt)
            )
        } else {
            factRow(label: label, value: "Not exposed", provenance: .unsupported)
        }
    }

    private func errorBox(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.octagon.fill")
                .foregroundStyle(.red)
                .font(.caption)
                .accessibilityHidden(true)
            Text(message)
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Precomputed Deterministic Layout

private enum TopologyLayer: Int, CaseIterable {
    case fleet = 0
    case provider = 1
    case machine = 2
    case runtime = 3
    case model = 4
    case task = 5

    var title: String {
        switch self {
        case .fleet: "Fleet"
        case .provider: "Providers"
        case .machine: "Machines"
        case .runtime: "Runtimes"
        case .model: "Models"
        case .task: "Active Tasks"
        }
    }

    var accessibilityKind: String {
        switch self {
        case .fleet: "Fleet Root"
        case .provider: "Provider"
        case .machine: "Machine"
        case .runtime: "Runtime / Account"
        case .model: "Model"
        case .task: "Active Tasks"
        }
    }
}

private enum TopologyNodeKind: Equatable {
    case fleet
    case provider(ProviderDescriptor)
    case machine(MachineResourceState)
    case runtime(ResourceProfileState)
    case model(ResourceModelRecord, profileID: String)
    case activeTasks(profile: ResourceProfileState)
}

private struct TopologyUtilization: Equatable {
    var fraction: Double
    var label: String
    var provenance: MetricProvenance
    var isStale: Bool
    var detail: String
}

private struct TopologyNode: Identifiable, Equatable {
    var id: String
    var targetID: String
    var layer: TopologyLayer
    var title: String
    var subtitle: String?
    var symbol: String
    var status: ResourceStatus
    var isStale: Bool
    var isBottleneck: Bool
    var utilization: TopologyUtilization?
    var kind: TopologyNodeKind
    var frame: CGRect
}

private enum TopologyEdgeStyle: Equatable {
    case critical
    case warning
    case normal

    static func forStatus(_ status: ResourceStatus) -> TopologyEdgeStyle {
        switch status {
        case .offline, .authRequired, .quotaExhausted:
            .critical
        case .saturated, .rateLimited, .degraded, .stale:
            .warning
        default:
            .normal
        }
    }
}

private struct TopologyEdge: Identifiable, Equatable {
    var id: String
    var fromID: String
    var toID: String
    var fromPoint: CGPoint
    var toPoint: CGPoint
    var style: TopologyEdgeStyle
}

private struct TopologyColumnHeader: Identifiable, Equatable {
    var id: Int
    var title: String
    var count: Int
    var x: CGFloat
    var width: CGFloat
}

private struct TopologyLayout: Equatable {
    var nodes: [TopologyNode]
    var edges: [TopologyEdge]
    var headers: [TopologyColumnHeader]
    var bottlenecks: [TopologyNode]
    var canvasSize: CGSize
    var totalModelCount: Int
    var visibleModelCount: Int

    private static let nodeWidth: CGFloat = 196
    private static let nodeHeight: CGFloat = 58
    private static let columnSpacing: CGFloat = 76
    private static let rowSpacing: CGFloat = 14
    private static let topHeaderSpace: CGFloat = 42
    private static let padding: CGFloat = 24

    static func build(
        from snapshot: ResourceInventorySnapshot,
        showAllModels: Bool,
        now: Date
    ) -> TopologyLayout {
        guard !snapshot.profiles.isEmpty else {
            return TopologyLayout(
                nodes: [],
                edges: [],
                headers: [],
                bottlenecks: [],
                canvasSize: .zero,
                totalModelCount: 0,
                visibleModelCount: 0
            )
        }

        // Lookup maps built without Dictionary(uniqueKeysWithValues:)
        var providerByID: [String: ProviderDescriptor] = [:]
        for p in ProviderCatalog.builtIn {
            providerByID[p.id] = p
        }
        for p in snapshot.providers {
            providerByID[p.id] = p
        }

        var machineByID: [String: MachineResourceState] = [:]
        for m in snapshot.machines {
            machineByID[m.id] = m
        }

        var machineIDForProfile: [String: String] = [:]
        for m in snapshot.machines {
            for pid in m.runtimeProfileIDs {
                machineIDForProfile[pid] = m.id
            }
        }

        let sortedProfiles = snapshot.profiles.sorted { $0.id < $1.id }
        var effectiveStatusByProfileID: [String: ResourceStatus] = [:]
        for p in sortedProfiles {
            effectiveStatusByProfileID[p.id] = p.effectiveStatus(now: now)
        }

        var nodesByLayer: [TopologyLayer: [TopologyNode]] = [:]
        for layer in TopologyLayer.allCases {
            nodesByLayer[layer] = []
        }

        var rawEdges: [(from: String, to: String)] = []
        var seenEdges: Set<String> = []
        func addEdge(_ from: String, _ to: String) {
            let key = "\(from)->\(to)"
            if seenEdges.insert(key).inserted {
                rawEdges.append((from, to))
            }
        }

        // Layer 0: Fleet root
        let allProfileStatuses = sortedProfiles.compactMap { effectiveStatusByProfileID[$0.id] }
        let fleetStatus = summarizeStatus(allProfileStatuses)
        let fleetNode = TopologyNode(
            id: "fleet",
            targetID: "fleet",
            layer: .fleet,
            title: "Fleet",
            subtitle: "\(sortedProfiles.count) runtime\(sortedProfiles.count == 1 ? "" : "s")",
            symbol: "network",
            status: fleetStatus,
            isStale: fleetStatus == .stale,
            isBottleneck: fleetStatus == .saturated,
            utilization: nil,
            kind: .fleet,
            frame: .zero
        )
        nodesByLayer[.fleet]?.append(fleetNode)

        // Layer 1: Distinct providers in use
        var usedProviderIDs: Set<String> = []
        for p in sortedProfiles {
            usedProviderIDs.insert(p.providerID)
        }
        let sortedProviderIDs = usedProviderIDs.sorted()

        for pid in sortedProviderIDs {
            let descriptor = providerByID[pid] ?? ProviderDescriptor(
                id: pid,
                displayName: pid,
                category: .custom,
                symbol: "network",
                auth: .none,
                adapterID: "custom",
                capabilities: []
            )
            let pStates = sortedProfiles.filter { $0.providerID == pid }
            let statuses = pStates.compactMap { effectiveStatusByProfileID[$0.id] }
            let status = summarizeStatus(statuses)
            let nodeID = "provider:\(pid)"

            let node = TopologyNode(
                id: nodeID,
                targetID: pid,
                layer: .provider,
                title: descriptor.displayName,
                subtitle: descriptor.category.label,
                symbol: descriptor.symbol,
                status: status,
                isStale: status == .stale,
                isBottleneck: status == .saturated,
                utilization: nil,
                kind: .provider(descriptor),
                frame: .zero
            )
            nodesByLayer[.provider]?.append(node)
            addEdge("fleet", nodeID)
        }

        // Layer 2: Machines
        let sortedMachines = snapshot.machines.sorted { $0.id < $1.id }
        var linkedMachineIDs: Set<String> = []

        for machine in sortedMachines {
            let cpuObs = machine.observations.first { $0.metric == ResourceMetricName.cpuUtilization }
            var util: TopologyUtilization?
            if let obs = cpuObs, obs.provenance != .unsupported, let val = obs.value {
                let clamped = min(max(val, 0), 1)
                let stale = obs.isStale(at: now)
                util = TopologyUtilization(
                    fraction: clamped,
                    label: ResourceFormat.percent(val),
                    provenance: obs.provenance,
                    isStale: stale,
                    detail: "CPU \(ResourceFormat.percent(val)) (\(obs.provenance.label))\(stale ? " · Stale" : "")"
                )
            }
            let hasStaleObs = machine.observations.contains {
                $0.provenance != .unsupported && $0.isStale(at: now)
            }
            let nodeID = "machine:\(machine.id)"
            let node = TopologyNode(
                id: nodeID,
                targetID: machine.id,
                layer: .machine,
                title: machine.name,
                subtitle: machine.hardware,
                symbol: machine.os.symbol,
                status: machine.status,
                isStale: machine.status == .stale || hasStaleObs,
                isBottleneck: machine.status == .saturated,
                utilization: util,
                kind: .machine(machine),
                frame: .zero
            )
            nodesByLayer[.machine]?.append(node)
        }

        // Layer 3: Runtimes / accounts, Layer 4: Models, Layer 5: Active Tasks
        var totalModels = 0
        var visibleModels = 0

        for profile in sortedProfiles {
            let status = effectiveStatusByProfileID[profile.id] ?? .unknown
            let provider = providerByID[profile.providerID]
            let atConcurrencyLimit: Bool = {
                if let limit = profile.concurrencyLimit, limit > 0 {
                    return profile.activeReservations >= limit
                }
                return false
            }()
            let isBottleneck = status == .saturated || atConcurrencyLimit
            let hasStaleObs = profile.observations.contains {
                $0.provenance != .unsupported && $0.isStale(at: now)
            }
            let isStale = status == .stale || profile.restoredFromCache || hasStaleObs

            var util: TopologyUtilization?
            if let limit = profile.concurrencyLimit, limit > 0 {
                let fraction = min(max(Double(profile.activeReservations) / Double(limit), 0), 1)
                let prov = profile.concurrencyLimitSource ?? .fleetCalculated
                util = TopologyUtilization(
                    fraction: fraction,
                    label: "\(profile.activeReservations)/\(limit)",
                    provenance: prov,
                    isStale: isStale,
                    detail: "Concurrency \(profile.activeReservations)/\(limit) (\(prov.label))"
                )
            }

            let runtimeNodeID = "profile:\(profile.id)"
            let subtitle = profile.accountLabel ?? profile.profile.baseURL ?? provider?.displayName
            let runtimeNode = TopologyNode(
                id: runtimeNodeID,
                targetID: profile.id,
                layer: .runtime,
                title: profile.profile.displayName,
                subtitle: subtitle,
                symbol: provider?.symbol ?? "server.rack",
                status: status,
                isStale: isStale,
                isBottleneck: isBottleneck,
                utilization: util,
                kind: .runtime(profile),
                frame: .zero
            )
            nodesByLayer[.runtime]?.append(runtimeNode)

            // Link Provider → Machine → Runtime, or Provider → Runtime directly
            let resolvedMachineID = profile.profile.machineID ?? machineIDForProfile[profile.id]
            let providerNodeID = "provider:\(profile.providerID)"
            if let mID = resolvedMachineID, machineByID[mID] != nil {
                let machineNodeID = "machine:\(mID)"
                addEdge(providerNodeID, machineNodeID)
                addEdge(machineNodeID, runtimeNodeID)
                linkedMachineIDs.insert(mID)
            } else {
                addEdge(providerNodeID, runtimeNodeID)
            }

            // Models
            let sortedModels = profile.models.sorted { $0.id < $1.id }
            totalModels += sortedModels.count
            let filteredModels = showAllModels
                ? sortedModels
                : sortedModels.filter { $0.availability == .loaded || $0.availability == .executionVerified }
            visibleModels += filteredModels.count

            for model in filteredModels {
                let modelStatus: ResourceStatus = {
                    switch model.availability {
                    case .unavailable: .offline
                    case .incompatible: .unsupported
                    default: status
                    }
                }()
                let modelNodeID = "model:\(model.id)"
                let modelNode = TopologyNode(
                    id: modelNodeID,
                    targetID: model.id,
                    layer: .model,
                    title: model.displayName,
                    subtitle: model.availability.label,
                    symbol: "cpu",
                    status: modelStatus,
                    isStale: modelStatus == .stale,
                    isBottleneck: false,
                    utilization: nil,
                    kind: .model(model, profileID: profile.id),
                    frame: .zero
                )
                nodesByLayer[.model]?.append(modelNode)
                addEdge(runtimeNodeID, modelNodeID)
            }

            // Active tasks
            if profile.activeReservations > 0 {
                let taskNodeID = "tasks:\(profile.id)"
                let taskStatus: ResourceStatus = isBottleneck ? .saturated : .busy
                let taskNode = TopologyNode(
                    id: taskNodeID,
                    targetID: profile.id,
                    layer: .task,
                    title: "\(profile.activeReservations) running",
                    subtitle: profile.profile.displayName,
                    symbol: "bolt.circle.fill",
                    status: taskStatus,
                    isStale: false,
                    isBottleneck: isBottleneck,
                    utilization: nil,
                    kind: .activeTasks(profile: profile),
                    frame: .zero
                )
                nodesByLayer[.task]?.append(taskNode)
                addEdge(runtimeNodeID, taskNodeID)
            }
        }

        // Connect any unlinked machine directly to Fleet root so no machine is orphaned
        for machine in sortedMachines where !linkedMachineIDs.contains(machine.id) {
            addEdge("fleet", "machine:\(machine.id)")
        }

        // Deterministic column layout (compact non-empty columns)
        let activeLayers = TopologyLayer.allCases.filter { !(nodesByLayer[$0]?.isEmpty ?? true) }
        let maxRows = activeLayers.map { nodesByLayer[$0]?.count ?? 0 }.max() ?? 1
        let maxColumnHeight = CGFloat(maxRows) * nodeHeight + CGFloat(max(0, maxRows - 1)) * rowSpacing

        var positionedNodes: [TopologyNode] = []
        var nodeByID: [String: TopologyNode] = [:]
        var headers: [TopologyColumnHeader] = []

        for (colIndex, layer) in activeLayers.enumerated() {
            let layerNodes = (nodesByLayer[layer] ?? []).sorted { $0.id < $1.id }
            let colX = padding + CGFloat(colIndex) * (nodeWidth + columnSpacing)
            let colHeight = CGFloat(layerNodes.count) * nodeHeight
                + CGFloat(max(0, layerNodes.count - 1)) * rowSpacing
            let startY = topHeaderSpace + max(0, (maxColumnHeight - colHeight) / 2)

            headers.append(TopologyColumnHeader(
                id: layer.rawValue,
                title: layer.title,
                count: layerNodes.count,
                x: colX,
                width: nodeWidth
            ))

            for (rowIndex, var node) in layerNodes.enumerated() {
                let y = startY + CGFloat(rowIndex) * (nodeHeight + rowSpacing)
                node.frame = CGRect(x: colX, y: y, width: nodeWidth, height: nodeHeight)
                positionedNodes.append(node)
                nodeByID[node.id] = node
            }
        }

        var positionedEdges: [TopologyEdge] = []
        for (fromID, toID) in rawEdges {
            guard let fromNode = nodeByID[fromID], let toNode = nodeByID[toID] else { continue }
            positionedEdges.append(TopologyEdge(
                id: "\(fromID)->\(toID)",
                fromID: fromID,
                toID: toID,
                fromPoint: CGPoint(x: fromNode.frame.maxX, y: fromNode.frame.midY),
                toPoint: CGPoint(x: toNode.frame.minX, y: toNode.frame.midY),
                style: TopologyEdgeStyle.forStatus(toNode.status)
            ))
        }

        let totalWidth = padding * 2
            + CGFloat(activeLayers.count) * nodeWidth
            + CGFloat(max(0, activeLayers.count - 1)) * columnSpacing
        let totalHeight = topHeaderSpace + maxColumnHeight + padding

        let bottlenecks = positionedNodes.filter { $0.isBottleneck && $0.layer != .fleet && $0.layer != .provider && $0.layer != .task }

        return TopologyLayout(
            nodes: positionedNodes,
            edges: positionedEdges,
            headers: headers,
            bottlenecks: bottlenecks,
            canvasSize: CGSize(width: totalWidth, height: totalHeight),
            totalModelCount: totalModels,
            visibleModelCount: visibleModels
        )
    }

    /// Aggregates child profile effective statuses into a deterministic summary status for Fleet / Provider nodes.
    private static func summarizeStatus(_ statuses: [ResourceStatus]) -> ResourceStatus {
        guard !statuses.isEmpty else { return .unknown }
        if statuses.contains(.busy) { return .busy }
        if statuses.contains(.online) { return .online }
        if statuses.contains(.saturated) { return .saturated }
        if statuses.contains(.rateLimited) { return .rateLimited }
        if statuses.contains(.degraded) { return .degraded }
        if statuses.contains(.stale) { return .stale }
        if statuses.contains(.quotaExhausted) { return .quotaExhausted }
        if statuses.contains(.authRequired) { return .authRequired }
        if statuses.contains(.offline) { return .offline }
        if statuses.allSatisfy({ $0 == .disabled }) { return .disabled }
        if statuses.allSatisfy({ $0 == .unsupported }) { return .unsupported }
        return .unknown
    }
}
