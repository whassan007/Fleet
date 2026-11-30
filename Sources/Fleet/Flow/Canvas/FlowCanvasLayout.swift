import FleetCore
import SwiftUI

extension CGRect {
    init(_ r: LayoutRect) { self.init(x: r.x, y: r.y, width: r.width, height: r.height) }
}

extension LayoutRect {
    init(_ r: CGRect) { self.init(x: Double(r.minX), y: Double(r.minY), width: Double(r.width), height: Double(r.height)) }
}

// MARK: - Layout

/// Canvas geometry in world coordinates (independent of the view size). Positions come from
/// `FlowGraphLayoutEngine`; the user's drag offsets are applied on top and resolved so nothing overlaps.
struct FlowLayout {
    /// Visible items → world rects: nodes and collapsed group cards (IDs prefixed `group:`).
    var rects: [String: CGRect] = [:]
    var pump: CGPoint
    let pumpRadius: CGFloat = CGFloat(FlowGraphLayoutEngine.sourceSize.width / 2)
    var orientation: GraphOrientation = .horizontal
    var level: SemanticZoomLevel = .standard
    /// Collapsed groups by group ID.
    var groups: [String: LayoutGroup] = [:]
    /// Expanded groups (more members than the cap, but opened by the user): group ID → its "collapse" chip.
    var collapseHandles: [String: CGRect] = [:]
    /// Expanded group ID → (stage, member count), for the chip's label.
    var expandedStages: [String: (stage: Int, count: Int)] = [:]
    /// Visual edges between visible items; deps into collapsed groups are re-targeted onto the group.
    var edges: [LayoutEdge] = []
    /// Everything drawn, including the pump label and group chips. Used for fit-to-view.
    var bounds: CGRect = .zero
    var wazirRect: CGRect? = nil
    var deepseekContainerRect: CGRect? = nil
    private var memberToGroup: [String: String] = [:]

    static let pumpID = FlowGraphLayoutEngine.sourceID
    static let wazirID = "harness:wazir"
    static let deepseekID = "harness:deepseek"
    /// Minimum clearance kept between a dragged item and any other item.
    static let dragClearance: Double = 12

    /// Legacy entry point: standard detail, no grouping.
    init(nodes: [FlowNode], size: CGSize) {
        self.init(nodes: nodes, size: size, offsets: [:])
    }

    /// Applies the user's manual drags on top of the automatic layout (standard detail, no grouping).
    init(nodes: [FlowNode], size: CGSize, offsets: [String: CGSize]) {
        let base = Self.engineLayout(nodes: nodes, size: size, level: .standard, maxVisiblePerStage: .max, expandedGroups: [])
        self.init(base: base, nodes: nodes, offsets: offsets, maxVisiblePerStage: .max, expandedGroups: [])
    }

    init(nodes: [FlowNode], size: CGSize, level: SemanticZoomLevel, maxVisiblePerStage: Int,
         expandedGroups: Set<String>, offsets: [String: CGSize]) {
        let base = Self.engineLayout(nodes: nodes, size: size, level: level, maxVisiblePerStage: maxVisiblePerStage,
                                     expandedGroups: expandedGroups)
        self.init(base: base, nodes: nodes, offsets: offsets, maxVisiblePerStage: maxVisiblePerStage,
                  expandedGroups: expandedGroups)
    }

    static func engineLayout(nodes: [FlowNode], size: CGSize, level: SemanticZoomLevel, maxVisiblePerStage: Int,
                             expandedGroups: Set<String>) -> GraphLayoutResult {
        FlowGraphLayoutEngine.layout(
            nodes: nodes.map { LayoutNodeInput(id: $0.id, stage: $0.wave, deps: $0.deps) },
            level: level, maxVisiblePerStage: maxVisiblePerStage, expandedGroups: expandedGroups,
            viewport: size.width > 0 && size.height > 0 ? LayoutSize(width: Double(size.width), height: Double(size.height)) : nil)
    }

    /// Builds the canvas geometry from an engine result. The engine result itself is never mutated.
    init(base: GraphLayoutResult, nodes: [FlowNode], offsets: [String: CGSize], maxVisiblePerStage: Int,
         expandedGroups: Set<String>) {
        orientation = base.orientation
        level = base.level
        edges = base.edges
        for g in base.groups {
            groups[g.id] = g
            for m in g.memberIDs { memberToGroup[m] = g.id }
        }

        // Chips for expanded groups sit outside the stage, on the cross-axis side, where nothing else is placed.
        var byStage: [Int: [String]] = [:]
        var seen = Set<String>()
        for n in nodes where seen.insert(n.id).inserted { byStage[max(n.wave, 0), default: []].append(n.id) }
        for (stage, ids) in byStage {
            let gid = FlowGraphLayoutEngine.groupID(stage: stage)
            // Only stages above the cap that the user expanded get a collapse chip.
            guard ids.count > max(maxVisiblePerStage, 1), expandedGroups.contains(gid), base.rects[gid] == nil else { continue }
            let memberRects = ids.compactMap { base.rects[$0] }
            guard let first = memberRects.first else { continue }
            let span = memberRects.dropFirst().reduce(first) { $0.union($1) }
            let chip: LayoutRect = base.orientation == .horizontal
                ? LayoutRect(x: span.x, y: span.minY - 34, width: span.width, height: 26)
                : LayoutRect(x: span.minX - 150, y: span.midY - 13, width: 138, height: 26)
            collapseHandles[gid] = CGRect(chip)
            expandedStages[gid] = (stage, ids.count)
        }

        let source = base.source
        var placedPump = source
        if let o = offsets[Self.pumpID] {
            placedPump = LayoutRect(x: source.x + Double(o.width), y: source.y + Double(o.height),
                                    width: source.width, height: source.height)
        }

        // Fixed items: everything without a drag offset. Dragged items are nudged clear of them and of each other.
        var fixed: [LayoutRect] = Array(collapseHandles.values.map { LayoutRect($0) })
        var movable: [String: LayoutRect] = [:]
        for (id, r) in base.rects {
            if let o = offsets[id], o != .zero {
                movable[id] = LayoutRect(x: r.x + Double(o.width), y: r.y + Double(o.height), width: r.width, height: r.height)
            } else {
                fixed.append(r)
                rects[id] = CGRect(r)
            }
        }
        if offsets[Self.pumpID] != nil, offsets[Self.pumpID] != .zero {
            movable[Self.pumpID] = placedPump
        } else {
            fixed.append(source)
        }
        let resolved = FlowCollisionResolver.resolve(fixed: fixed, movable: movable, spacing: Self.dragClearance)
        for (id, r) in resolved {
            if id == Self.pumpID { placedPump = r } else { rects[id] = CGRect(r) }
        }
        pump = CGPoint(x: placedPump.midX, y: placedPump.midY)

        // Bounds include the pump's caption (drawn beneath it) and the chips.
        let pumpCaption = CGRect(x: pump.x - 90, y: pump.y - pumpRadius, width: 180, height: pumpRadius * 2 + 44)
        var coreBounds = rects.values.reduce(pumpCaption) { $0.union($1) }
        for chip in collapseHandles.values { coreBounds = coreBounds.union(chip) }

        if !rects.isEmpty {
            let dsRect = coreBounds.insetBy(dx: -24, dy: -28)
            deepseekContainerRect = dsRect
            let wWidth = max(460, min(dsRect.width, 720))
            let wzRect = CGRect(x: dsRect.midX - wWidth / 2, y: dsRect.minY - 82, width: wWidth, height: 58)
            wazirRect = wzRect
            bounds = dsRect.union(wzRect)
        } else {
            bounds = coreBounds
        }
    }

    // MARK: Lookup

    /// The visible item standing for `nodeID`: the node itself, or the collapsed group that contains it.
    func visibleID(for nodeID: String?) -> String? {
        guard let nodeID else { return nil }
        if rects[nodeID] != nil || nodeID == Self.pumpID { return nodeID }
        return memberToGroup[nodeID]
    }

    func isGroup(_ id: String?) -> Bool { id.map { groups[$0] != nil } ?? false }

    // MARK: Hit testing

    func hit(_ p: CGPoint) -> String? {
        if hypot(p.x - pump.x, p.y - pump.y) <= pumpRadius + 6 { return Self.pumpID }
        if let wz = wazirRect, wz.insetBy(dx: -4, dy: -4).contains(p) { return Self.wazirID }
        // Nearest centre wins where the 6 pt hit slop of neighbours overlaps.
        if let nodeHit = rects.filter({ $0.value.insetBy(dx: -6, dy: -6).contains(p) })
            .min(by: { hypot($0.value.midX - p.x, $0.value.midY - p.y) < hypot($1.value.midX - p.x, $1.value.midY - p.y) })?
            .key {
            return nodeHit
        }
        if let ds = deepseekContainerRect {
            let header = CGRect(x: ds.minX, y: ds.minY, width: ds.width, height: 28)
            if header.contains(p) { return Self.deepseekID }
        }
        return nil
    }

    func hitCollapseHandle(_ p: CGPoint) -> String? {
        collapseHandles.first { $0.value.insetBy(dx: -4, dy: -4).contains(p) }?.key
    }

    /// Edge under `p` (pump edges excluded). `nodes` is kept for source compatibility.
    func hitEdge(_ p: CGPoint, nodes: [FlowNode]) -> (fromID: String, toID: String)? {
        for e in edges where e.from != Self.pumpID {
            guard let bz = bezier(for: e) else { continue }
            if bz.distance(to: p) <= 10 { return (e.from, e.to) }
        }
        return nil
    }

    // MARK: Edge geometry

    /// Port where edges leave an item.
    func outlet(_ id: String) -> CGPoint? {
        if id == Self.pumpID {
            return orientation == .horizontal ? CGPoint(x: pump.x + pumpRadius, y: pump.y) : CGPoint(x: pump.x, y: pump.y + pumpRadius)
        }
        guard let r = rects[id] else { return nil }
        return orientation == .horizontal ? CGPoint(x: r.maxX, y: r.midY) : CGPoint(x: r.midX, y: r.maxY)
    }

    /// Port where edges enter an item.
    func inlet(_ id: String) -> CGPoint? {
        guard let r = rects[id] else { return nil }
        return orientation == .horizontal ? CGPoint(x: r.minX, y: r.midY) : CGPoint(x: r.midX, y: r.minY)
    }

    func bezier(for e: LayoutEdge) -> FlowBezier? {
        guard let a = outlet(e.from), let b = inlet(e.to) else { return nil }
        return FlowBezier(a, b, orientation: orientation)
    }
}

// MARK: - Bezier

struct FlowBezier {
    let a, c1, c2, b: CGPoint

    init(_ a: CGPoint, _ b: CGPoint, orientation: GraphOrientation = .horizontal) {
        self.a = a; self.b = b
        switch orientation {
        case .horizontal:
            let dx = max(40, (b.x - a.x) * 0.5)
            c1 = CGPoint(x: a.x + dx, y: a.y)
            c2 = CGPoint(x: b.x - dx, y: b.y)
        case .vertical:
            let dy = max(40, (b.y - a.y) * 0.5)
            c1 = CGPoint(x: a.x, y: a.y + dy)
            c2 = CGPoint(x: b.x, y: b.y - dy)
        }
    }

    var path: Path { var p = Path(); p.move(to: a); p.addCurve(to: b, control1: c1, control2: c2); return p }

    func point(_ t: CGFloat) -> CGPoint {
        let u = 1 - t
        return CGPoint(x: u*u*u*a.x + 3*u*u*t*c1.x + 3*u*t*t*c2.x + t*t*t*b.x,
                       y: u*u*u*a.y + 3*u*u*t*c1.y + 3*u*t*t*c2.y + t*t*t*b.y)
    }

    /// Unit tangent at the end, for arrowheads.
    var endDirection: CGVector {
        let dx = b.x - c2.x, dy = b.y - c2.y
        let len = max(hypot(dx, dy), 0.001)
        return CGVector(dx: dx / len, dy: dy / len)
    }

    func distance(to p: CGPoint, samples: Int = 24) -> CGFloat {
        var best = CGFloat.infinity
        for i in 0...samples {
            let q = point(CGFloat(i) / CGFloat(samples))
            best = min(best, hypot(q.x - p.x, q.y - p.y))
        }
        return best
    }
}

// MARK: - Cache

/// Memoises the layout so the per-frame `TimelineView` redraw does not recompute it. The engine runs only when
/// the structure (node IDs, stages, deps), semantic level, grouping or orientation bucket changes; drag offsets
/// re-resolve collisions against the cached engine result.
@MainActor
final class FlowLayoutCache {
    struct StructureKey: Equatable {
        var nodes: [LayoutNodeInput]
        var level: SemanticZoomLevel
        var maxVisible: Int
        var expanded: Set<String>
        /// Canvas size rounded to 64 pt; only used to choose the orientation.
        var sizeBucketW: Int
        var sizeBucketH: Int
    }

    private var structureKey: StructureKey?
    private var base: GraphLayoutResult?
    private var offsetsKey: [String: CGSize]?
    private var resolved: FlowLayout?
    private(set) var engineRuns = 0

    func layout(nodes: [FlowNode], size: CGSize, level: SemanticZoomLevel, maxVisible: Int,
                expanded: Set<String>, offsets: [String: CGSize]) -> FlowLayout {
        let bucketW = Int((size.width / 64).rounded()), bucketH = Int((size.height / 64).rounded())
        let key = StructureKey(nodes: nodes.map { LayoutNodeInput(id: $0.id, stage: $0.wave, deps: $0.deps) },
                               level: level, maxVisible: maxVisible, expanded: expanded,
                               sizeBucketW: bucketW, sizeBucketH: bucketH)
        if key != structureKey || base == nil {
            let bucketSize = CGSize(width: CGFloat(bucketW) * 64, height: CGFloat(bucketH) * 64)
            base = FlowLayout.engineLayout(nodes: nodes, size: bucketSize, level: level, maxVisiblePerStage: maxVisible,
                                           expandedGroups: expanded)
            structureKey = key
            resolved = nil
            engineRuns += 1
        }
        if let resolved, offsetsKey == offsets { return resolved }
        guard let base else { return FlowLayout(nodes: nodes, size: size, offsets: offsets) }
        let layout = FlowLayout(base: base, nodes: nodes, offsets: offsets, maxVisiblePerStage: maxVisible,
                                expandedGroups: expanded)
        resolved = layout
        offsetsKey = offsets
        return layout
    }

    /// Uncached layout at another level (fit-to-view and level-change anchoring only; not per frame).
    func layout(at level: SemanticZoomLevel, nodes: [FlowNode], size: CGSize, maxVisible: Int,
                expanded: Set<String>, offsets: [String: CGSize]) -> FlowLayout {
        let bucket = CGSize(width: (size.width / 64).rounded() * 64, height: (size.height / 64).rounded() * 64)
        return FlowLayout(nodes: nodes, size: bucket, level: level, maxVisiblePerStage: maxVisible,
                          expandedGroups: expanded, offsets: offsets)
    }
}
