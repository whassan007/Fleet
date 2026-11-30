import Foundation
import Testing
@testable import FleetCore

@Suite("Canvas collision resolver")
struct FlowCollisionResolverTests {
    private func inputs(_ count: Int, stages: Int) -> [LayoutNodeInput] {
        (0..<count).map { i in
            let stage = i % max(stages, 1)
            return LayoutNodeInput(id: "n\(i)", stage: stage, deps: stage == 0 ? [] : ["n\(i - 1)"])
        }
    }

    @Test func freeRectIsUnchanged() {
        let desired = LayoutRect(x: 500, y: 500, width: 100, height: 50)
        let obstacles = [LayoutRect(x: 0, y: 0, width: 100, height: 50)]
        #expect(FlowCollisionResolver.nearestFree(desired, avoiding: obstacles) == desired)
    }

    @Test func overlappingRectIsNudgedToNearestSide() {
        let obstacle = LayoutRect(x: 0, y: 0, width: 200, height: 100)
        let desired = LayoutRect(x: 150, y: 10, width: 200, height: 100)   // overlaps the right part
        let r = FlowCollisionResolver.nearestFree(desired, avoiding: [obstacle], spacing: 12)
        #expect(!r.intersects(obstacle, spacing: 12))
        #expect(r.y == desired.y)          // moved horizontally, the shortest way out
        #expect(r.x > obstacle.maxX)
    }

    @Test func draggingAnyNodeOntoAnyOtherNeverOverlaps() {
        for level in SemanticZoomLevel.allCases {
            for orientation in [GraphOrientation.horizontal, .vertical] {
                let layout = FlowGraphLayoutEngine.layout(nodes: inputs(24, stages: 3), level: level,
                                                          maxVisiblePerStage: 64, orientation: orientation)
                let ids = layout.rects.keys.sorted()
                for (k, dragged) in ids.enumerated() {
                    let target = ids[(k + 5) % ids.count]
                    guard let t = layout.rects[target], let d = layout.rects[dragged] else { continue }
                    let fixed = layout.rects.filter { $0.key != dragged }.map(\.value) + [layout.source]
                    let desired = LayoutRect(x: t.x + 7, y: t.y + 5, width: d.width, height: d.height)
                    let placed = FlowCollisionResolver.resolve(fixed: fixed, movable: [dragged: desired])
                    let all = fixed + Array(placed.values)
                    #expect(!FlowCollisionResolver.hasOverlap(all), "\(level) \(orientation) \(dragged)→\(target)")
                }
            }
        }
    }

    @Test func manyMovableItemsStackedOnOnePointAllSeparate() {
        let size = SemanticZoomLevel.standard.nodeSize
        var movable: [String: LayoutRect] = [:]
        for i in 0..<64 { movable["m\(i)"] = LayoutRect(x: 0, y: 0, width: size.width, height: size.height) }
        let placed = FlowCollisionResolver.resolve(fixed: [], movable: movable)
        #expect(placed.count == 64)
        #expect(!FlowCollisionResolver.hasOverlap(Array(placed.values)))
    }

    @Test func engineLayoutHasNoCollisionsFrom1To64Workers() {
        for n in 1...64 {
            for level in SemanticZoomLevel.allCases {
                for orientation in [GraphOrientation.horizontal, .vertical] {
                    for cap in [3, 64] {
                        let r = FlowGraphLayoutEngine.layout(nodes: inputs(n, stages: max(1, n / 8)), level: level,
                                                             maxVisiblePerStage: cap, orientation: orientation)
                        #expect(!r.hasCollisions, "n=\(n) \(level) \(orientation) cap=\(cap)")
                    }
                }
            }
        }
    }
}
