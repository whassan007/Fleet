import Foundation

/// What a canvas node shows. Changes the content, not just the scale.
public enum SemanticZoomLevel: String, Codable, Sendable, CaseIterable, Comparable {
    /// Stage name and execution status.
    case overview
    /// Model, machine, status and duration.
    case standard
    /// Tokens, subtasks, retries and execution metadata.
    case detailed

    public static func forZoom(_ zoom: Double) -> SemanticZoomLevel {
        guard zoom.isFinite else { return .standard }
        if zoom < 0.7 { return .overview }
        if zoom < 1.3 { return .standard }
        return .detailed
    }

    /// World-space node size for this level. Layout spacing is derived from it, so no level can overlap.
    public var nodeSize: LayoutSize {
        switch self {
        case .overview: LayoutSize(width: 168, height: 52)
        case .standard: LayoutSize(width: 220, height: 92)
        case .detailed: LayoutSize(width: 248, height: 136)
        }
    }

    private var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    public static func < (a: SemanticZoomLevel, b: SemanticZoomLevel) -> Bool { a.rank < b.rank }
}

public struct LayoutSize: Equatable, Sendable, Codable {
    public var width: Double
    public var height: Double
    public init(width: Double, height: Double) { self.width = width; self.height = height }
}

public struct LayoutRect: Equatable, Sendable, Codable {
    public var x: Double, y: Double, width: Double, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    public var minX: Double { x }
    public var minY: Double { y }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
    public func intersects(_ o: LayoutRect, spacing: Double = 0) -> Bool {
        minX < o.maxX + spacing && o.minX < maxX + spacing && minY < o.maxY + spacing && o.minY < maxY + spacing
    }
    public func union(_ o: LayoutRect) -> LayoutRect {
        let x0 = min(minX, o.minX), y0 = min(minY, o.minY)
        return LayoutRect(x: x0, y: y0, width: max(maxX, o.maxX) - x0, height: max(maxY, o.maxY) - y0)
    }
}

public enum GraphOrientation: String, Codable, Sendable { case horizontal, vertical }

/// Input node: only the structural facts the layout needs. The execution graph itself is never modified.
public struct LayoutNodeInput: Equatable, Sendable {
    public var id: String
    public var stage: Int
    public var deps: [String]
    public init(id: String, stage: Int, deps: [String] = []) { self.id = id; self.stage = stage; self.deps = deps }
}

/// A visual group standing in for several parallel workers of one stage.
public struct LayoutGroup: Equatable, Sendable {
    public var id: String
    public var stage: Int
    public var memberIDs: [String]
}

public struct GraphLayoutResult: Equatable, Sendable {
    public var orientation: GraphOrientation
    public var level: SemanticZoomLevel
    /// Visible items (nodes and group placeholders) → world rects.
    public var rects: [String: LayoutRect]
    /// Collapsed groups; members are not drawn individually.
    public var groups: [LayoutGroup]
    /// Visual edges between visible items (deps re-targeted onto groups, de-duplicated).
    public var edges: [LayoutEdge]
    public var source: LayoutRect
    public var bounds: LayoutRect

    /// Visible item that represents `nodeID` (the node itself or its collapsed group).
    public func visibleID(for nodeID: String) -> String? {
        if rects[nodeID] != nil { return nodeID }
        return groups.first { $0.memberIDs.contains(nodeID) }?.id
    }

    /// True when any two visible items overlap (including the source).
    public var hasCollisions: Bool {
        let all = Array(rects.values) + [source]
        for i in all.indices { for j in all.indices where j > i { if all[i].intersects(all[j]) { return true } } }
        return false
    }
}

public struct LayoutEdge: Equatable, Sendable, Hashable {
    public var from: String
    public var to: String
}

public enum FlowGraphLayoutEngine {
    public static let sourceID = "__pump__"
    public static let groupPrefix = "group:"
    public static let sourceSize = LayoutSize(width: 76, height: 76)

    public static func groupID(stage: Int) -> String { "\(groupPrefix)stage-\(stage)" }

    /// - Parameters:
    ///   - maxVisiblePerStage: stages with more nodes are collapsed into one group unless expanded.
    ///   - expandedGroups: group IDs the user expanded.
    ///   - viewport: when given and `orientation` is nil, picks the orientation that fits it best.
    public static func layout(nodes: [LayoutNodeInput], level: SemanticZoomLevel = .standard,
                              maxVisiblePerStage: Int = 6, expandedGroups: Set<String> = [],
                              orientation: GraphOrientation? = nil, viewport: LayoutSize? = nil) -> GraphLayoutResult {
        if let orientation {
            return build(nodes: nodes, level: level, maxVisible: maxVisiblePerStage, expanded: expandedGroups, orientation: orientation)
        }
        let h = build(nodes: nodes, level: level, maxVisible: maxVisiblePerStage, expanded: expandedGroups, orientation: .horizontal)
        guard let viewport, viewport.width > 0, viewport.height > 0 else { return h }
        let v = build(nodes: nodes, level: level, maxVisible: maxVisiblePerStage, expanded: expandedGroups, orientation: .vertical)
        // Prefer horizontal (reads left→right like the pipeline) unless vertical fits markedly larger.
        return fitScale(v.bounds, in: viewport) > fitScale(h.bounds, in: viewport) * 1.25 ? v : h
    }

    private static func build(nodes: [LayoutNodeInput], level: SemanticZoomLevel, maxVisible: Int,
                              expanded: Set<String>, orientation: GraphOrientation) -> GraphLayoutResult {
        let size = level.nodeSize
        let laneGap: Double = level == .overview ? 18 : 24      // between siblings in one stage
        let stageGap: Double = level == .overview ? 64 : 96     // between stages (room for edges)

        // Unique IDs only; later duplicates are ignored rather than trapping.
        var seen = Set<String>()
        let unique = nodes.filter { seen.insert($0.id).inserted }
        let byStage = Dictionary(grouping: unique, by: { max($0.stage, 0) })
        let stages = byStage.keys.sorted()

        var visibleByStage: [Int: [String]] = [:]
        var groups: [LayoutGroup] = []
        var alias: [String: String] = [:]
        let cap = max(maxVisible, 1)
        for s in stages {
            let members = byStage[s, default: []].map(\.id)
            let gid = groupID(stage: s)
            if members.count > cap, !expanded.contains(gid) {
                groups.append(LayoutGroup(id: gid, stage: s, memberIDs: members))
                for m in members { alias[m] = gid }
                visibleByStage[s] = [gid]
            } else {
                visibleByStage[s] = members
            }
        }

        // Cross-axis extent of each stage; stages are centred on the same axis.
        var rects: [String: LayoutRect] = [:]
        let along = orientation == .horizontal ? size.width : size.height
        let across = orientation == .horizontal ? size.height : size.width
        var cursor = (orientation == .horizontal ? sourceSize.width : sourceSize.height) + stageGap
        for s in stages {
            let ids = visibleByStage[s, default: []]
            let total = Double(ids.count) * across + Double(max(ids.count - 1, 0)) * laneGap
            var c = -total / 2
            for id in ids {
                rects[id] = orientation == .horizontal
                    ? LayoutRect(x: cursor, y: c, width: size.width, height: size.height)
                    : LayoutRect(x: c, y: cursor, width: size.width, height: size.height)
                c += across + laneGap
            }
            cursor += along + stageGap
        }
        let source = orientation == .horizontal
            ? LayoutRect(x: 0, y: -sourceSize.height / 2, width: sourceSize.width, height: sourceSize.height)
            : LayoutRect(x: -sourceSize.width / 2, y: 0, width: sourceSize.width, height: sourceSize.height)

        var edgeSet: [LayoutEdge] = []
        var seenEdges = Set<LayoutEdge>()
        for n in unique {
            let to = alias[n.id] ?? n.id
            let froms = n.deps.isEmpty ? [sourceID] : n.deps.map { alias[$0] ?? $0 }
            for f in froms where f != to && (f == sourceID || rects[f] != nil) {
                let e = LayoutEdge(from: f, to: to)
                if seenEdges.insert(e).inserted { edgeSet.append(e) }
            }
        }

        let bounds = rects.values.reduce(source) { $0.union($1) }
        return GraphLayoutResult(orientation: orientation, level: level, rects: rects, groups: groups,
                                 edges: edgeSet, source: source, bounds: bounds)
    }

    private static func fitScale(_ r: LayoutRect, in v: LayoutSize, padding: Double = 40) -> Double {
        let w = max(r.width, 1), h = max(r.height, 1)
        return min((v.width - padding * 2) / w, (v.height - padding * 2) / h)
    }

    /// Zoom and pan (screen = world * zoom + pan) that fit `rect` inside a viewport.
    public static func fit(_ rect: LayoutRect, in viewport: LayoutSize, padding: Double = 40,
                           zoomRange: ClosedRange<Double> = 0.4...1.6) -> (zoom: Double, panX: Double, panY: Double) {
        guard viewport.width > 0, viewport.height > 0 else { return (1, 0, 0) }
        let z = min(max(fitScale(rect, in: viewport, padding: padding), zoomRange.lowerBound), zoomRange.upperBound)
        return (z, viewport.width / 2 - rect.midX * z, viewport.height / 2 - rect.midY * z)
    }
}
