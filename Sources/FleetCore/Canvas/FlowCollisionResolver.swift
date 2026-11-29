import Foundation

/// Keeps manually positioned canvas items from overlapping.
///
/// `FlowGraphLayoutEngine` guarantees a collision-free automatic layout. When the user drags an item, its desired
/// rect can land on another item; this resolver moves it to the nearest free position instead. It is purely
/// visual: the execution graph is never consulted or changed.
public enum FlowCollisionResolver {
    /// Resolves every movable rect against the fixed rects and against movable rects already placed.
    /// Movable items are placed in ascending ID order, so the result is deterministic.
    /// - Returns: final rects for the movable items (fixed rects are unchanged and not returned).
    public static func resolve(fixed: [LayoutRect], movable: [String: LayoutRect],
                               spacing: Double = 12) -> [String: LayoutRect] {
        var placed = fixed
        var result: [String: LayoutRect] = [:]
        for id in movable.keys.sorted() {
            guard let desired = movable[id] else { continue }
            let r = nearestFree(desired, avoiding: placed, spacing: spacing)
            result[id] = r
            placed.append(r)
        }
        return result
    }

    /// The free position closest to `desired` (same size) that keeps at least `spacing` from every obstacle.
    /// Always terminates: if no snap position next to an obstacle is free, a position beyond all obstacles is used.
    public static func nearestFree(_ desired: LayoutRect, avoiding obstacles: [LayoutRect],
                                   spacing: Double = 12) -> LayoutRect {
        let gap = spacing + 0.5   // small epsilon so snapped edges are strictly clear
        func isFree(_ r: LayoutRect) -> Bool { !obstacles.contains { r.intersects($0, spacing: spacing) } }
        guard desired.width.isFinite, desired.height.isFinite, desired.x.isFinite, desired.y.isFinite else { return desired }
        if isFree(desired) { return desired }

        var candidates: [LayoutRect] = []
        candidates.reserveCapacity(obstacles.count * 4 + 4)
        for o in obstacles {
            candidates.append(moved(desired, x: o.maxX + gap))                       // right of o
            candidates.append(moved(desired, x: o.minX - gap - desired.width))       // left of o
            candidates.append(moved(desired, y: o.maxY + gap))                       // below o
            candidates.append(moved(desired, y: o.minY - gap - desired.height))      // above o
        }
        // Guaranteed-free fallbacks beyond every obstacle.
        if !obstacles.isEmpty {
            let minX = obstacles.map(\.minX).min() ?? 0, maxX = obstacles.map(\.maxX).max() ?? 0
            let minY = obstacles.map(\.minY).min() ?? 0, maxY = obstacles.map(\.maxY).max() ?? 0
            candidates.append(moved(desired, y: maxY + gap))
            candidates.append(moved(desired, y: minY - gap - desired.height))
            candidates.append(moved(desired, x: maxX + gap))
            candidates.append(moved(desired, x: minX - gap - desired.width))
        }

        var best: LayoutRect?
        var bestDistance = Double.infinity
        for c in candidates where isFree(c) {
            let d = hypot(c.x - desired.x, c.y - desired.y)
            if d < bestDistance { bestDistance = d; best = c }
        }
        return best ?? desired
    }

    /// True when any two of the rects overlap (touching edges do not count).
    public static func hasOverlap(_ rects: [LayoutRect]) -> Bool {
        for i in rects.indices {
            for j in rects.indices where j > i && rects[i].intersects(rects[j]) { return true }
        }
        return false
    }

    private static func moved(_ r: LayoutRect, x: Double? = nil, y: Double? = nil) -> LayoutRect {
        LayoutRect(x: x ?? r.x, y: y ?? r.y, width: r.width, height: r.height)
    }
}
