import FleetCore
import SwiftUI

/// Draws one frame of the orchestration canvas. Layout is precomputed (`FlowLayoutCache`); this only paints.
///
/// Readability rules: edges are drawn beneath nodes, no blur or glow filters, flat surfaces, text from
/// `FleetTheme.TextRole` (never below 11 pt at 100% zoom), status as icon + text. The only continuous animation
/// is a moving dash along edges into active work.
struct FlowCanvasRenderer {
    var graph: FlowGraph
    var layout: FlowLayout
    var now: Double
    var clock: Double
    var viewport: FlowViewport
    /// Visible item standing for the selection (a node, or the collapsed group that contains it).
    var selectedID: String?
    var hoveredID: String?
    var hoveredHandle: String?
    var textScale: CGFloat

    private let nodesByID: [String: FlowNode]
    private let groupSummaries: [String: FlowGroupSummary]

    init(graph: FlowGraph, layout: FlowLayout, now: Double, clock: Double, viewport: FlowViewport,
         selectedID: String?, hoveredID: String?, hoveredHandle: String?, textScale: CGFloat) {
        self.graph = graph
        self.layout = layout
        self.now = now
        self.clock = clock
        self.viewport = viewport
        self.selectedID = selectedID
        self.hoveredID = hoveredID
        self.hoveredHandle = hoveredHandle
        self.textScale = textScale
        let byID = Dictionary(graph.nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        nodesByID = byID
        groupSummaries = layout.groups.mapValues { FlowGroupSummary(group: $0, nodesByID: byID) }
    }

    func summary(for groupID: String) -> FlowGroupSummary? { groupSummaries[groupID] }

    // MARK: Bounds

    static let loopMarginY: CGFloat = 64
    static let loopMarginX: CGFloat = 240

    /// Layout bounds plus the room feedback-loop arches and badges need outside the graph.
    static func contentBounds(_ layout: FlowLayout, hasLoops: Bool) -> CGRect {
        var b = layout.bounds
        guard hasLoops else { return b }
        if layout.orientation == .horizontal {
            b.origin.y -= loopMarginY; b.size.height += loopMarginY
        } else {
            b.origin.x -= loopMarginX; b.size.width += loopMarginX
        }
        return b
    }

    // MARK: Frame

    func draw(_ ctx: inout GraphicsContext, size: CGSize) {
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(FleetTheme.Surface.canvas))
        drawGrid(&ctx, size: size)

        if graph.nodes.isEmpty {
            ctx.draw(Text("Nothing flowing yet").font(font(.headline)).foregroundStyle(FlowPalette.Ink.tertiary),
                     at: CGPoint(x: size.width / 2, y: size.height / 2))
        }

        var world = ctx
        world.translateBy(x: viewport.pan.width, y: viewport.pan.height)
        world.scaleBy(x: viewport.zoom, y: viewport.zoom)

        // Supervisory Wazir layer & enclosing DeepSeek Harness container behind edges and nodes.
        drawHarnessLayers(&world)

        // Edges first so they always sit beneath node bodies and text.
        for edge in layout.edges { drawEdge(&world, edge) }
        let loops = resolvedLoops()
        for loop in loops { drawLoopLine(&world, loop) }

        drawPump(&world)
        for (id, rect) in layout.rects.sorted(by: { $0.key < $1.key }) {
            if let summary = groupSummaries[id] {
                drawGroup(&world, summary, rect: rect)
            } else if let node = nodesByID[id] {
                drawNode(&world, node, rect: rect)
            }
        }
        for (id, rect) in layout.collapseHandles { drawCollapseChip(&world, id: id, rect: rect) }
        // Loop badges live outside the graph bounds, so drawing them last never covers a node.
        for loop in loops { drawLoopBadge(&world, loop) }
    }

    // MARK: Helpers

    private func font(_ role: FleetTheme.TextRole) -> Font { role.font(scale: textScale) }

    /// Rough characters that fit in `width` for a role (text is also clipped to its card).
    private func chars(_ width: CGFloat, _ role: FleetTheme.TextRole) -> Int {
        let mono = role == .mono || role == .monoSmall
        let size = role.baseSize * min(max(textScale, 0.85), 1.5)
        return max(4, Int(width / (size * (mono ? 0.62 : 0.56))))
    }

    private func text(_ s: String, _ role: FleetTheme.TextRole, _ color: Color, width: CGFloat) -> Text {
        Text(FlowText.clip(s, chars(width, role))).font(font(role)).foregroundStyle(color)
    }

    /// Icon + label, never color alone.
    private func statusText(_ status: FlowStatus, label: String? = nil, role: FleetTheme.TextRole = .bodyEmphasis,
                            width: CGFloat) -> Text {
        let l = FlowText.clip(label ?? status.label, chars(width, role) - 2)
        return Text("\(Image(systemName: status.systemImage)) \(l)").font(font(role)).foregroundStyle(status.color)
    }

    private func appear(_ t: Double?) -> Double {
        guard let t else { return 1 }
        return min(1, max(0, (now - t) / 0.4))
    }

    private func drawGrid(_ ctx: inout GraphicsContext, size: CGSize) {
        var spacing = 28 * viewport.zoom
        while spacing < 16 { spacing *= 2 }  // keep the dot count bounded when zoomed out
        var dots = Path()
        let ox = viewport.pan.width.truncatingRemainder(dividingBy: spacing)
        let oy = viewport.pan.height.truncatingRemainder(dividingBy: spacing)
        for x in stride(from: ox - spacing, to: size.width, by: spacing) {
            for y in stride(from: oy - spacing, to: size.height, by: spacing) {
                dots.addEllipse(in: CGRect(x: x - 0.8, y: y - 0.8, width: 1.6, height: 1.6))
            }
        }
        ctx.fill(dots, with: .color(FlowPalette.Line.grid))
    }

    private static func durationText(_ seconds: Double) -> String {
        let s = max(0, seconds)
        if s < 60 { return String(format: "%.1fs", s) }
        let m = Int(s) / 60, r = Int(s) % 60
        return m < 60 ? String(format: "%dm %02ds", m, r) : String(format: "%dh %02dm", m / 60, m % 60)
    }

    private func duration(_ node: FlowNode) -> String? {
        if node.status.isActive, let s = node.startedAt { return Self.durationText(now - s) }
        if let s = node.startedAt, let e = node.finishedAt { return Self.durationText(e - s) }
        return nil
    }

    // MARK: Edges

    private struct EdgeTarget { var status: FlowStatus; var appear: Double; var isRecovery: Bool }

    private func target(_ id: String) -> EdgeTarget? {
        if let n = nodesByID[id] { return EdgeTarget(status: n.status, appear: appear(n.appearedAt), isRecovery: n.isRecoveryEdge) }
        if let g = groupSummaries[id] {
            return EdgeTarget(status: g.aggregateStatus, appear: appear(g.appearedAt),
                              isRecovery: g.members.contains(where: \.isRecoveryEdge))
        }
        return nil
    }

    private func activation(from id: String) -> (at: Double?, appear: Double) {
        if id == FlowLayout.pumpID { return (graph.sourceActiveAt, 1) }
        if let n = nodesByID[id] { return (n.finishedAt, appear(n.appearedAt)) }
        if let g = groupSummaries[id] { return (g.finishedAt, appear(g.appearedAt)) }
        return (nil, 1)
    }

    private func drawEdge(_ ctx: inout GraphicsContext, _ edge: LayoutEdge) {
        guard let bz = layout.bezier(for: edge), let t = target(edge.to) else { return }
        let src = activation(from: edge.from)
        let a = min(t.appear, src.appear)
        guard a > 0 else { return }
        ctx.opacity = a
        defer { ctx.opacity = 1 }
        let path = bz.path
        let width: CGFloat = 2.25
        if t.isRecovery {
            ctx.stroke(path, with: .color(FlowPalette.Line.recovery.opacity(0.8)),
                       style: StrokeStyle(lineWidth: width, lineCap: .round, dash: [6, 5]))
        } else {
            ctx.stroke(path, with: .color(FlowPalette.Line.track), style: StrokeStyle(lineWidth: width, lineCap: .round))
        }

        var tipColor = FlowPalette.Line.track
        let carries = t.status != .skipped && t.status != .blocked && t.status != .potential
        if let at = src.at, carries, now >= at {
            let fill = CGFloat(min(1, max(0, (now - at) / 0.6)))
            let lit = path.trimmedPath(from: 0, to: fill)
            ctx.stroke(lit, with: .color(t.status.color.opacity(0.85)), style: StrokeStyle(lineWidth: width + 0.5, lineCap: .round))
            if t.status.isActive && graph.isActive {
                // The single continuous animation: a dash travelling into active work.
                ctx.stroke(lit, with: .color(FlowPalette.Line.flowDash),
                           style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 12], dashPhase: CGFloat(-clock * 28)))
            }
            if fill >= 1 { tipColor = t.status.color }
        }
        drawArrowhead(&ctx, at: bz.b, direction: bz.endDirection, color: tipColor)
    }

    private func drawArrowhead(_ ctx: inout GraphicsContext, at tip: CGPoint, direction d: CGVector, color: Color) {
        let len: CGFloat = 8, half: CGFloat = 4.5
        let base = CGPoint(x: tip.x - d.dx * len, y: tip.y - d.dy * len)
        let n = CGVector(dx: -d.dy, dy: d.dx)
        var p = Path()
        p.move(to: tip)
        p.addLine(to: CGPoint(x: base.x + n.dx * half, y: base.y + n.dy * half))
        p.addLine(to: CGPoint(x: base.x - n.dx * half, y: base.y - n.dy * half))
        p.closeSubpath()
        ctx.fill(p, with: .color(color))
    }

    // MARK: Feedback loops

    private struct ResolvedLoop { var edge: FlowFeedbackLoopEdge; var from: CGRect; var to: CGRect }

    private func resolvedLoops() -> [ResolvedLoop] {
        graph.feedbackLoops.compactMap { loop in
            guard let f = layout.visibleID(for: loop.fromID), let t = layout.visibleID(for: loop.toID),
                  let fr = layout.rects[f], let tr = layout.rects[t] else { return nil }
            return ResolvedLoop(edge: loop, from: fr, to: tr)
        }
    }

    private func loopColor(_ e: FlowFeedbackLoopEdge) -> Color { e.isActive ? FlowStatus.replanning.color : FlowStatus.done.color }

    /// Loops run outside the graph (above it, or to its left when vertical) so they never cross node text.
    private func loopPath(_ l: ResolvedLoop) -> (path: Path, badgeAnchor: CGPoint) {
        var p = Path()
        if layout.orientation == .horizontal {
            let y = layout.bounds.minY - 30
            let s = CGPoint(x: l.from.midX, y: l.from.minY), e = CGPoint(x: l.to.midX, y: l.to.minY)
            p.move(to: s); p.addLine(to: CGPoint(x: s.x, y: y)); p.addLine(to: CGPoint(x: e.x, y: y)); p.addLine(to: e)
            return (p, CGPoint(x: (s.x + e.x) / 2, y: y - 16))
        } else {
            let x = layout.bounds.minX - 30
            let s = CGPoint(x: l.from.minX, y: l.from.midY), e = CGPoint(x: l.to.minX, y: l.to.midY)
            p.move(to: s); p.addLine(to: CGPoint(x: x, y: s.y)); p.addLine(to: CGPoint(x: x, y: e.y)); p.addLine(to: e)
            return (p, CGPoint(x: x - 8, y: (s.y + e.y) / 2))
        }
    }

    private func drawLoopLine(_ ctx: inout GraphicsContext, _ l: ResolvedLoop) {
        let col = loopColor(l.edge)
        ctx.stroke(loopPath(l).path, with: .color(col.opacity(0.75)),
                   style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [6, 6],
                                      dashPhase: l.edge.isActive && graph.isActive ? CGFloat(-clock * 28) : 0))
    }

    private func drawLoopBadge(_ ctx: inout GraphicsContext, _ l: ResolvedLoop) {
        let col = loopColor(l.edge)
        let anchor = loopPath(l).badgeAnchor
        let label = Text("\(Image(systemName: "arrow.triangle.2.circlepath")) Loop \(l.edge.iteration) of \(l.edge.maxIterations) → exit gate")
            .font(font(.metadata).weight(.semibold)).foregroundStyle(col)
        let resolved = ctx.resolve(label)
        let size = resolved.measure(in: CGSize(width: 400, height: 60))
        let w = size.width + 20, h = max(22, size.height + 8)
        let rect = layout.orientation == .horizontal
            ? CGRect(x: anchor.x - w / 2, y: anchor.y - h / 2, width: w, height: h)
            : CGRect(x: anchor.x - w, y: anchor.y - h / 2, width: w, height: h)
        let shape = Path(roundedRect: rect, cornerRadius: h / 2)
        ctx.fill(shape, with: .color(FleetTheme.Surface.panel))
        ctx.stroke(shape, with: .color(col.opacity(0.8)), lineWidth: 1)
        ctx.draw(resolved, at: CGPoint(x: rect.midX, y: rect.midY))
    }

    // MARK: Wazir Supervisory Layer & DeepSeek Harness Container

    private func drawHarnessLayers(_ ctx: inout GraphicsContext) {
        if let dsRect = layout.deepseekContainerRect {
            let ds = graph.deepseekContainer ?? DeepSeekCanvasContainerSummary(
                statusLabel: graph.isActive ? "Running" : "Ready",
                runtimeVersion: "0.1.6-alpha.2",
                contractAckSummary: "Contract v2.1",
                adapterIdentity: "DeepSeekHarnessRuntimeAdapter",
                delegatedStagesCount: graph.nodes.filter { !$0.id.hasPrefix("standby-") }.count,
                recoveryStatus: "Standby"
            )
            let containerShape = Path(roundedRect: dsRect, cornerRadius: 12, style: .continuous)
            ctx.fill(containerShape, with: .color(FleetTheme.Surface.panel.opacity(0.32)))
            let isSelected = selectedID == FlowLayout.deepseekID
            ctx.stroke(
                containerShape,
                with: .color(isSelected ? FlowPalette.Line.selection : FlowPalette.Status.running.opacity(0.45)),
                style: StrokeStyle(lineWidth: isSelected ? 2 : 1.2, dash: [6, 4])
            )
            let header = "DEEPSEEK HARNESS (\(ds.runtimeVersion)) · \(ds.statusLabel) · \(ds.contractAckSummary) · \(ds.delegatedStagesCount) stages"
            ctx.draw(
                text(header, .monoSmall, FlowPalette.Ink.secondary, width: dsRect.width - 24),
                at: CGPoint(x: dsRect.minX + 12, y: dsRect.minY + 13),
                anchor: .leading
            )
        }

        if let wzRect = layout.wazirRect {
            let wz = graph.wazirSupervisor ?? WazirCanvasSupervisorSummary(
                statusLabel: graph.isActive ? "Authorizing" : "Ready",
                version: "0.5.0",
                selectedPattern: "Pattern 00: Fleet Canonical",
                iterationLabel: "1/3",
                routingPolicy: "Adaptive",
                budgetLabel: "Bounded",
                decisionSummary: "Per-role authorization active",
                contractHash: "v2.1"
            )
            let wzShape = Path(roundedRect: wzRect, cornerRadius: 10, style: .continuous)
            ctx.fill(wzShape, with: .color(FleetTheme.Surface.raised))
            let isSelected = selectedID == FlowLayout.wazirID
            ctx.stroke(
                wzShape,
                with: .color(isSelected ? FlowPalette.Line.selection : FlowPalette.Status.chosen.opacity(0.8)),
                lineWidth: isSelected ? 2 : 1.4
            )
            let titleLine = "WAZIR META-HARNESS (\(wz.version)) · \(wz.statusLabel) · \(wz.selectedPattern)"
            let subLine = "Iter \(wz.iterationLabel) · Policy: \(wz.routingPolicy) · Budget: \(wz.budgetLabel) · \(wz.decisionSummary)"
            ctx.draw(
                text(titleLine, .bodyEmphasis, FlowPalette.Ink.primary, width: wzRect.width - 24),
                at: CGPoint(x: wzRect.minX + 12, y: wzRect.minY + 19),
                anchor: .leading
            )
            ctx.draw(
                text(subLine, .monoSmall, FlowPalette.Ink.secondary, width: wzRect.width - 24),
                at: CGPoint(x: wzRect.minX + 12, y: wzRect.minY + 39),
                anchor: .leading
            )

            if let dsRect = layout.deepseekContainerRect {
                var authEdge = Path()
                authEdge.move(to: CGPoint(x: wzRect.midX, y: wzRect.maxY))
                authEdge.addLine(to: CGPoint(x: wzRect.midX, y: dsRect.minY))
                ctx.stroke(
                    authEdge,
                    with: .color(FlowPalette.Status.chosen.opacity(0.75)),
                    style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])
                )
                drawArrowhead(&ctx, at: CGPoint(x: wzRect.midX, y: dsRect.minY), direction: CGVector(dx: 0, dy: 1), color: FlowPalette.Status.chosen)
            }
        }
    }

    // MARK: Pump

    private func drawPump(_ ctx: inout GraphicsContext) {
        let c = layout.pump, radius = layout.pumpRadius
        let status: FlowStatus = graph.isActive ? .running : .potential
        let col = status.color
        let disc = Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
        ctx.fill(disc, with: .color(FleetTheme.Surface.raised))
        ctx.stroke(disc, with: .color(col.opacity(0.85)), lineWidth: 2)
        ctx.draw(Text(Image(systemName: graph.isActive ? "drop.fill" : "drop")).font(font(.title)).foregroundStyle(col),
                 at: c)
        if hoveredID == FlowLayout.pumpID {
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - radius - 5, y: c.y - radius - 5, width: radius * 2 + 10, height: radius * 2 + 10)),
                       with: .color(FlowPalette.Line.hover), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
        }
        ctx.draw(text(graph.sourceLabel, .bodyEmphasis, FlowPalette.Ink.primary, width: 180),
                 at: CGPoint(x: c.x, y: c.y + radius + 14))
        if !graph.sourceSubtitle.isEmpty {
            ctx.draw(text(graph.sourceSubtitle, .monoSmall, FlowPalette.Ink.tertiary, width: 180),
                     at: CGPoint(x: c.x, y: c.y + radius + 31))
        }
    }

    // MARK: Cards

    /// Shared card chrome. Returns a context clipped to the card for its content.
    private func drawCard(_ ctx: inout GraphicsContext, rect r: CGRect, status: FlowStatus, accent: Color?,
                          id: String, dashed: Bool) -> GraphicsContext {
        let shape = Path(roundedRect: r, cornerRadius: FleetTheme.Radius.control + 2, style: .continuous)
        ctx.fill(shape, with: .color(FleetTheme.Surface.raised))
        let selected = selectedID == id
        let hovered = hoveredID == id && !selected
        let col = status.color
        let width: CGFloat = status == .failed ? 2 : 1.25
        ctx.stroke(shape, with: .color(col.opacity(dashed ? 0.55 : 0.8)),
                   style: StrokeStyle(lineWidth: width, dash: dashed ? [5, 4] : []))
        if selected {
            ctx.stroke(Path(roundedRect: r.insetBy(dx: -4, dy: -4), cornerRadius: FleetTheme.Radius.control + 6, style: .continuous),
                       with: .color(FlowPalette.Line.selection), lineWidth: 2)
        } else if hovered {
            ctx.stroke(Path(roundedRect: r.insetBy(dx: -3, dy: -3), cornerRadius: FleetTheme.Radius.control + 5, style: .continuous),
                       with: .color(FlowPalette.Line.hover), lineWidth: 1.5)
        }
        var inner = ctx
        inner.clip(to: shape)
        if let accent {
            inner.fill(Path(CGRect(x: r.minX, y: r.minY, width: 4, height: r.height)), with: .color(accent))
        }
        return inner
    }

    private func drawProgress(_ ctx: inout GraphicsContext, rect r: CGRect, fraction: Double?, color: Color) {
        let track = CGRect(x: r.minX + 14, y: r.maxY - 7, width: r.width - 26, height: 3)
        ctx.fill(Path(roundedRect: track, cornerRadius: 1.5), with: .color(FlowPalette.Line.track))
        guard let fraction else { return }
        let f = CGFloat(min(1, max(0, fraction)))
        guard f > 0 else { return }
        ctx.fill(Path(roundedRect: CGRect(x: track.minX, y: track.minY, width: max(3, track.width * f), height: 3), cornerRadius: 1.5),
                 with: .color(color))
    }

    private func drawNode(_ ctx: inout GraphicsContext, _ node: FlowNode, rect r: CGRect) {
        let a = appear(node.appearedAt)
        guard a > 0 else { return }
        ctx.opacity = a * (node.status == .skipped ? 0.6 : 1)
        defer { ctx.opacity = 1 }
        let accent = node.hostKey.isEmpty ? nil : MachinePalette.color(for: node.hostKey)
        var c = drawCard(&ctx, rect: r, status: node.status, accent: accent, id: node.id, dashed: node.status == .potential)
        let left = r.minX + 14, right = r.maxX - 12, w = right - left

        if layout.level == .overview {
            c.draw(text(node.title, .title, FlowPalette.Ink.primary, width: w), at: CGPoint(x: left, y: r.midY - 10), anchor: .leading)
            c.draw(statusText(node.status, width: w), at: CGPoint(x: left, y: r.midY + 12), anchor: .leading)
            return
        }

        // Standard: title + duration, model · machine, status + detail.
        let dur = duration(node)
        let durW: CGFloat = dur == nil ? 0 : 64
        c.draw(text(node.title, .headline, FlowPalette.Ink.primary, width: w - durW), at: CGPoint(x: left, y: r.minY + 18), anchor: .leading)
        if let dur {
            c.draw(Text(dur).font(font(.numeric)).foregroundStyle(node.status.isActive ? node.status.color : FlowPalette.Ink.secondary),
                   at: CGPoint(x: right, y: r.minY + 18), anchor: .trailing)
        }
        let model = node.actualModel.isEmpty ? node.requestedModel : node.actualModel
        let modelLine = [model, node.hostKey].filter { !$0.isEmpty }.joined(separator: " · ")
        c.draw(text(modelLine.isEmpty ? node.subtitle : modelLine, .monoSmall, FlowPalette.Ink.secondary, width: w),
               at: CGPoint(x: left, y: r.minY + 40), anchor: .leading)
        let status = statusText(node.status, width: w)
        if node.detail.isEmpty {
            c.draw(status, at: CGPoint(x: left, y: r.minY + 62), anchor: .leading)
        } else {
            let statusW = min(w * 0.55, CGFloat(node.status.label.count + 3) * 8)
            let detail = text(node.detail, .secondary, FlowPalette.Ink.tertiary, width: max(0, w - statusW))
            c.draw(Text("\(status)  \(detail)"), at: CGPoint(x: left, y: r.minY + 62), anchor: .leading)
        }

        if layout.level == .detailed {
            var usage = [node.tokenLabel, node.spendLabel, node.memoryLabel, node.gpuLabel].filter { !$0.isEmpty }
            if node.spendLabel.isEmpty, let cost = node.costUSD {
                usage.append(String(format: "$%.4f%@", cost, node.costIsMeasured ? "" : " est."))
            }
            c.draw(text(usage.isEmpty ? "No usage reported yet" : usage.joined(separator: " · "), .monoSmall,
                        FlowPalette.Ink.secondary, width: w),
                   at: CGPoint(x: left, y: r.minY + 84), anchor: .leading)

            var work: [String] = [node.forkedSubagents == 1 ? "1 subagent" : "\(node.forkedSubagents) subagents",
                                  "Attempt \(max(node.attemptCount, 1))"]
            if !node.attemptHistory.isEmpty { work.append("\(node.attemptHistory.count) prior") }
            if node.wasSubstituted { work.append("Model substituted") }
            if node.isDeterministicFallback { work.append("Fallback") }
            c.draw(text(work.joined(separator: " · "), .secondary,
                        node.wasSubstituted || node.isDeterministicFallback ? FlowStatus.recovering.color : FlowPalette.Ink.secondary,
                        width: w),
                   at: CGPoint(x: left, y: r.minY + 103), anchor: .leading)

            var meta = [node.runtimeKind, "Verification \(node.verificationStatus)", node.evidenceClassification.capitalized]
                .filter { !$0.isEmpty }
            if !node.executionID.isEmpty { meta.append(String(node.executionID.prefix(8))) }
            c.draw(text(meta.joined(separator: " · "), .metadata, FlowPalette.Ink.tertiary, width: w),
                   at: CGPoint(x: left, y: r.minY + 120), anchor: .leading)
        }

        let fraction: Double? = switch node.status {
        case .done, .evaluated, .verified, .learned: 1
        case .running, .retrying, .recovering, .replanning, .failed: node.progress
        case .potential, .chosen, .queued, .skipped, .blocked: nil
        }
        drawProgress(&c, rect: r, fraction: fraction, color: node.status.color)
    }

    private func drawGroup(_ ctx: inout GraphicsContext, _ g: FlowGroupSummary, rect r: CGRect) {
        let a = appear(g.appearedAt)
        guard a > 0 else { return }
        ctx.opacity = a
        defer { ctx.opacity = 1 }
        let status = g.aggregateStatus
        // Stacked-card signifier: this card stands for several workers.
        for k in [2, 1] {
            let d = CGFloat(k) * 3
            let back = Path(roundedRect: r.offsetBy(dx: d, dy: d), cornerRadius: FleetTheme.Radius.control + 2, style: .continuous)
            ctx.fill(back, with: .color(FleetTheme.Surface.panel))
            ctx.stroke(back, with: .color(FleetTheme.Surface.border), lineWidth: 1)
        }
        let c = drawCard(&ctx, rect: r, status: status, accent: nil, id: g.id, dashed: false)
        let left = r.minX + 14, right = r.maxX - 12, w = right - left
        let chevron = Text(Image(systemName: "chevron.down")).font(font(.secondary)).foregroundStyle(FlowPalette.Ink.secondary)

        if layout.level == .overview {
            c.draw(text(g.workersText, .title, FlowPalette.Ink.primary, width: w - 16), at: CGPoint(x: left, y: r.midY - 10), anchor: .leading)
            c.draw(chevron, at: CGPoint(x: right, y: r.midY - 10), anchor: .trailing)
            c.draw(statusText(status, label: g.aggregateLabel, width: w), at: CGPoint(x: left, y: r.midY + 12), anchor: .leading)
            return
        }

        c.draw(text("\(g.title) · \(g.workersText)", .headline, FlowPalette.Ink.primary, width: w - 18),
               at: CGPoint(x: left, y: r.minY + 18), anchor: .leading)
        c.draw(chevron, at: CGPoint(x: right, y: r.minY + 18), anchor: .trailing)
        // Counts, each tinted by its status and spelled out (the text carries the meaning, not the tint).
        var counts = Text("")
        for (i, part) in g.countParts.enumerated() {
            let sep = i == 0 ? "" : " · "
            counts = Text("\(counts)\(Text(sep).foregroundStyle(FlowPalette.Ink.tertiary))\(Text("\(part.count) \(part.label)").foregroundStyle(part.status.color))")
        }
        c.draw(counts.font(font(.secondary)), at: CGPoint(x: left, y: r.minY + 40), anchor: .leading)
        c.draw(statusText(status, label: g.aggregateLabel, width: w * 0.6), at: CGPoint(x: left, y: r.minY + 62), anchor: .leading)
        c.draw(Text("Click to expand").font(font(.metadata)).foregroundStyle(FlowPalette.Ink.tertiary),
               at: CGPoint(x: right, y: r.minY + 62), anchor: .trailing)
        if layout.level == .detailed {
            let hosts = g.hosts
            c.draw(text(hosts.isEmpty ? "No machine assigned yet" : "On \(hosts.joined(separator: ", "))", .monoSmall,
                        FlowPalette.Ink.secondary, width: w),
                   at: CGPoint(x: left, y: r.minY + 84), anchor: .leading)
            if let started = g.startedAt {
                let end = g.running > 0 ? now : (g.finishedAt ?? now)
                c.draw(text("Elapsed \(Self.durationText(end - started))", .secondary, FlowPalette.Ink.secondary, width: w),
                       at: CGPoint(x: left, y: r.minY + 104), anchor: .leading)
            }
        }

        // Mini status bar: one segment per status bucket.
        let bar = CGRect(x: r.minX + 14, y: r.maxY - 9, width: r.width - 26, height: 4)
        c.fill(Path(roundedRect: bar, cornerRadius: 2), with: .color(FlowPalette.Line.track))
        var x = bar.minX
        for part in g.countParts where g.total > 0 {
            let segW = bar.width * CGFloat(part.count) / CGFloat(g.total)
            c.fill(Path(CGRect(x: x, y: bar.minY, width: segW, height: bar.height)), with: .color(part.status.color))
            x += segW
        }
    }

    private func drawCollapseChip(_ ctx: inout GraphicsContext, id: String, rect r: CGRect) {
        let info = layout.expandedStages[id]
        let label = info.map { "Wave \($0.stage + 1) · \($0.count) workers" } ?? "Group"
        let shape = Path(roundedRect: r, cornerRadius: r.height / 2)
        ctx.fill(shape, with: .color(FleetTheme.Surface.panel))
        ctx.stroke(shape, with: .color(hoveredHandle == id ? FlowPalette.Line.hover : FleetTheme.Surface.border), lineWidth: 1)
        let t = Text("\(Image(systemName: "chevron.up")) \(FlowText.clip(label, chars(r.width - 70, .metadata)))  Collapse")
            .font(font(.metadata)).foregroundStyle(FlowPalette.Ink.secondary)
        var inner = ctx
        inner.clip(to: shape)
        inner.draw(t, at: CGPoint(x: r.midX, y: r.midY))
    }
}
