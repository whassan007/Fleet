import FleetCore
import SwiftUI

// MARK: - Interactive Topology Graph & Commit DAG & Conflict Heatmaps (Sections 5, 6, 9)

struct GitTopologyGraphCanvas: View {
    @Environment(\.workspaceTextScale) private var textScale
    var snapshot: RepositoryTopologySnapshot
    @Binding var selectedNodeID: String?
    @State private var pan: CGSize = .zero
    @State private var zoom: CGFloat = 1.0
    @State private var dragStartPan: CGSize = .zero

    var body: some View {
        let titleFont = FleetTheme.TextRole.bodyEmphasis.font(scale: textScale)
        let subtitleFont = FleetTheme.TextRole.monoSmall.font(scale: textScale)

        return GeometryReader { geo in
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(FleetTheme.Surface.canvas))
                ctx.translateBy(x: pan.width, y: pan.height)
                ctx.scaleBy(x: zoom, y: zoom)

                let positions = computePositions(size: size)
                for edge in snapshot.edges {
                    guard let from = positions[edge.sourceID], let to = positions[edge.targetID] else { continue }
                    var path = Path()
                    path.move(to: CGPoint(x: from.midX, y: from.midY))
                    path.addLine(to: CGPoint(x: to.midX, y: to.midY))
                    let color: Color = edge.isProposed ? FleetTheme.Status.simulated.color : FleetTheme.Status.running.color.opacity(0.65)
                    let style = edge.isProposed
                        ? StrokeStyle(lineWidth: 2, dash: [6, 4])
                        : StrokeStyle(lineWidth: 1.8)
                    ctx.stroke(path, with: .color(color), style: style)
                }

                for node in snapshot.nodes {
                    guard let rect = positions[node.id] else { continue }
                    let selected = selectedNodeID == node.id
                    let borderColor: Color = nodeColor(for: node)
                    let shape = Path(roundedRect: rect, cornerRadius: FleetTheme.Radius.control)
                    ctx.fill(shape, with: .color(FleetTheme.Surface.raised))
                    ctx.stroke(shape, with: .color(selected ? .white : borderColor), lineWidth: selected ? 2.2 : 1.4)

                    ctx.draw(
                        Text(node.label).font(titleFont).foregroundColor(.white),
                        at: CGPoint(x: rect.minX + 10, y: rect.minY + 18),
                        anchor: .leading
                    )
                    ctx.draw(
                        Text(node.subtitle).font(subtitleFont).foregroundColor(.white.opacity(0.7)),
                        at: CGPoint(x: rect.minX + 10, y: rect.minY + 37),
                        anchor: .leading
                    )
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if hypot(v.translation.width, v.translation.height) > 3 {
                            pan = CGSize(width: dragStartPan.width + v.translation.width, height: dragStartPan.height + v.translation.height)
                        }
                    }
                    .onEnded { v in
                        dragStartPan = pan
                        if hypot(v.translation.width, v.translation.height) <= 3 {
                            let world = CGPoint(x: (v.startLocation.x - pan.width) / zoom, y: (v.startLocation.y - pan.height) / zoom)
                            let positions = computePositions(size: geo.size)
                            selectedNodeID = positions.first(where: { $0.value.contains(world) })?.key
                        }
                    }
            )
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: FleetTheme.Spacing.xs) {
                    Button { zoom = max(0.5, zoom - 0.15) } label: { Image(systemName: "minus") }
                        .controlSize(.small)
                        .help("Zoom out")
                        .accessibilityLabel("Zoom out topology")
                    Text("\(Int(zoom * 100))%").workspaceFont(.numeric)
                    Button { zoom = min(2.0, zoom + 0.15) } label: { Image(systemName: "plus") }
                        .controlSize(.small)
                        .help("Zoom in")
                        .accessibilityLabel("Zoom in topology")
                    Button("Reset") { zoom = 1.0; pan = .zero; dragStartPan = .zero }
                        .controlSize(.small)
                        .help("Reset topology zoom and pan")
                        .accessibilityLabel("Reset topology view")
                }
                .padding(FleetTheme.Spacing.s)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                .padding(FleetTheme.Spacing.m)
            }
            .accessibilityLabel("Repository topology graph with \(snapshot.nodes.count) nodes")
        }
    }

    private func computePositions(size: CGSize) -> [String: CGRect] {
        var out: [String: CGRect] = [:]
        let cols = max(1, min(4, Int(max(size.width, 240) / 228)))
        for (idx, n) in snapshot.nodes.enumerated() {
            let col = idx % cols
            let row = idx / cols
            let x = 24 + CGFloat(col) * 224
            let y = 24 + CGFloat(row) * 80
            out[n.id] = CGRect(x: x, y: y, width: 204, height: 54)
        }
        return out
    }

    private func nodeColor(for node: TopologyGraphNode) -> Color {
        if node.isProtected { return FleetTheme.Status.ok.color }
        switch node.syncState {
        case .synchronized: return FleetTheme.Status.ok.color
        case .ahead, .behind: return FleetTheme.Status.running.color
        case .diverged, .squashedSubtree: return FleetTheme.Status.warning.color
        case .unverified: return FleetTheme.Status.neutral.color
        }
    }
}

struct CommitDAGListView: View {
    var commits: [GitCommitNode]
    @Binding var selectedSHAs: Set<String>
    var onAddSelectedToCanvas: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            AdaptiveActionRow {
                Text("Commit DAG (\(commits.count) loaded)").workspaceFont(.headline)
                if !selectedSHAs.isEmpty {
                    Button("Transfer \(selectedSHAs.count) to Reconciliation Canvas") {
                        onAddSelectedToCanvas()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .help("Add selected commits as integration candidates")
                }
            }
            List(commits) { c in
                HStack(spacing: FleetTheme.Spacing.s) {
                    Toggle("Select commit \(c.shortSHA)", isOn: Binding(
                        get: { selectedSHAs.contains(c.sha) },
                        set: { on in if on { selectedSHAs.insert(c.sha) } else { selectedSHAs.remove(c.sha) } }
                    ))
                    .labelsHidden()
                    Image(systemName: c.isRevert ? "arrow.uturn.backward.circle.fill" : (c.isMergeCommit ? "arrow.triangle.merge" : "circle.fill"))
                        .foregroundStyle(c.isRevert ? FleetTheme.Status.failure.color : (c.isMergeCommit ? FleetTheme.Status.simulated.color : FleetTheme.Status.running.color))
                        .accessibilityLabel(c.isRevert ? "Revert commit" : (c.isMergeCommit ? "Merge commit" : "Commit"))
                    Text(c.shortSHA).workspaceFont(.monoSmall).foregroundStyle(.secondary)
                    Text(c.subject).workspaceFont(.body).lineLimit(1)
                    Spacer()
                    AdaptiveActionRow(spacing: FleetTheme.Spacing.xs) {
                        ForEach(c.branchRefs.prefix(2), id: \.self) { ref in
                            StatusBadge(ref, status: .ok, systemImage: "arrow.triangle.branch")
                        }
                        ForEach(c.tags.prefix(2), id: \.self) { tag in
                            StatusBadge(tag, status: .warning, systemImage: "tag")
                        }
                        Text(c.authorName).workspaceFont(.secondary).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(FleetTheme.Spacing.m)
    }
}

struct ConflictHeatmapAndDiffView: View {
    var report: ConflictAnalysisReport?

    var body: some View {
        if let report {
            ScrollView {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
                    SectionCard(title: "Cross-Branch Conflict Heatmap", systemImage: "square.grid.3x3") {
                        if report.branchHeatmap.isEmpty {
                            Text("Select at least 2 candidates to compute pairwise conflict matrix.")
                                .workspaceFont(.secondary)
                                .foregroundStyle(.secondary)
                        } else {
                            VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                                ForEach(report.branchHeatmap) { cell in
                                    AdaptiveActionRow {
                                        Text("\(cell.branchA) ↔ \(cell.branchB)").workspaceFont(.mono)
                                        StatusBadge("\(cell.overlappingFileCount) overlap", status: .running, systemImage: "doc.on.doc")
                                        StatusBadge("\(cell.confirmedConflictCount) L1", status: cell.confirmedConflictCount > 0 ? .failure : .ok)
                                        StatusBadge("\(cell.structuralConflictCount) L2", status: cell.structuralConflictCount > 0 ? .warning : .ok)
                                        StatusBadge("\(cell.semanticHypothesisCount) L3", status: cell.semanticHypothesisCount > 0 ? .simulated : .neutral)
                                    }
                                    .padding(FleetTheme.Spacing.s)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                                }
                            }
                        }
                    }

                    SectionCard(title: "Three-Way Diff Preview (\(report.threeWayDiffs.count))", systemImage: "doc.text.magnifyingglass") {
                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                            ForEach(report.threeWayDiffs, id: \.filePath) { diff in
                                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                                    HStack {
                                        Text(diff.filePath).workspaceFont(.mono)
                                        Spacer()
                                        StatusBadge(
                                            diff.hasConflictMarkers ? "Conflict Markers" : "Clean Merge",
                                            status: diff.hasConflictMarkers ? .failure : .ok
                                        )
                                    }
                                    Text(diff.mergedPreview.prefix(600))
                                        .workspaceFont(.monoSmall)
                                        .padding(FleetTheme.Spacing.s)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(FleetTheme.Surface.panel.opacity(0.35), in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                                }
                                .padding(FleetTheme.Spacing.s)
                                .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                            }
                        }
                    }
                }
                .padding(FleetTheme.Spacing.m)
            }
        } else {
            ContentUnavailableView(
                "No Conflict Analysis Yet",
                systemImage: "exclamationmark.triangle",
                description: Text("Run Analyze on the Reconciliation Canvas.")
            )
        }
    }
}
