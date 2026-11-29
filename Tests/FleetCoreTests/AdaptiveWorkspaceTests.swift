import Foundation
import Testing
@testable import FleetCore

@Suite("Adaptive workspace layout policy")
struct WorkspaceLayoutPolicyTests {
    /// The acceptance matrix from the UX goal: (width, height, expected profile).
    static let matrix: [(Double, Double, DisplayProfile)] = [
        (1024, 700, .compact), (1280, 800, .laptop), (1440, 900, .laptop), (1512, 982, .desktop),
        (1920, 1080, .desktop), (2560, 1440, .ultrawide), (3440, 1440, .ultrawide),
    ]

    @Test func profilesMatchAcceptanceMatrix() {
        for (w, h, expected) in Self.matrix {
            #expect(WorkspaceLayoutPolicy.resolve(width: w, height: h).profile == expected, "\(w)x\(h)")
        }
    }

    @Test func breakpointsAreInclusiveLowerBounds() {
        #expect(DisplayProfile.forWidth(1099.9) == .compact)
        #expect(DisplayProfile.forWidth(1100) == .laptop)
        #expect(DisplayProfile.forWidth(1499) == .laptop)
        #expect(DisplayProfile.forWidth(1500) == .desktop)
        #expect(DisplayProfile.forWidth(2200) == .ultrawide)
        #expect(DisplayProfile.forWidth(.nan) == .compact)
        #expect(DisplayProfile.forWidth(-5) == .compact)
    }

    @Test func laptopKeepsInspectorClosedAndCanvasAtLeast70Percent() {
        for (w, h) in [(1280.0, 800.0), (1440.0, 900.0)] {
            let layout = WorkspaceLayoutPolicy.resolve(width: w, height: h)
            let prefs = WorkspaceAppearancePreferences()
            #expect(!prefs.isInspectorVisible(in: layout))
            let canvas = WorkspaceLayoutPolicy.canvasWidth(windowWidth: w, layout: layout,
                                                           sidebarVisible: prefs.isSidebarVisible(in: layout), sidebarWidth: 240,
                                                           inspectorVisible: prefs.isInspectorVisible(in: layout), inspectorWidth: 340)
            #expect(canvas / w >= 0.70, "\(w): \(canvas / w)")
            #expect(canvas / w >= layout.minimumCanvasFraction)
        }
    }

    @Test func compactNeverDocksTheInspector() {
        let layout = WorkspaceLayoutPolicy.resolve(width: 1024, height: 700)
        #expect(layout.inspectorPresentation == .overlay)
        #expect(layout.navigation == .iconOnly)
        #expect(layout.toolbar == .minimal)
        #expect(layout.isHeightConstrained)
    }

    @Test func heightIsConsideredIndependently() {
        #expect(WorkspaceLayoutPolicy.resolve(width: 1920, height: 700).isHeightConstrained)
        #expect(!WorkspaceLayoutPolicy.resolve(width: 1920, height: 1080).isHeightConstrained)
        #expect(WorkspaceLayoutPolicy.resolve(width: 1920, height: 700).profile == .desktop)
    }

    @Test func largerTextBehavesLikeANarrowerWindow() {
        #expect(WorkspaceLayoutPolicy.resolve(width: 1600, height: 1000, textScale: 1).profile == .desktop)
        #expect(WorkspaceLayoutPolicy.resolve(width: 1600, height: 1000, textScale: 1.25).profile == .laptop)
    }

    @Test func focusModeHidesNavigationAndInspector() {
        let layout = WorkspaceLayoutPolicy.resolve(width: 2560, height: 1440, mode: .focus)
        #expect(layout.isFocus)
        #expect(layout.navigation == .hidden)
        var prefs = WorkspaceAppearancePreferences()
        prefs.sidebarVisible = true
        #expect(!prefs.isSidebarVisible(in: layout))
        #expect(!prefs.isInspectorVisible(in: layout))
    }

    @Test func forcedControlRoomOnSmallWindowDoesNotDockInspector() {
        let layout = WorkspaceLayoutPolicy.resolve(width: 1024, height: 700, mode: .controlRoom)
        #expect(layout.profile == .ultrawide)
        #expect(layout.inspectorPresentation == .overlay)
    }

    @Test func explicitModesMapToProfiles() {
        #expect(WorkspaceLayoutPolicy.resolve(width: 3000, height: 1400, mode: .comfortable).profile == .laptop)
        #expect(WorkspaceLayoutPolicy.resolve(width: 1200, height: 800, mode: .standard).profile == .desktop)
    }

    @Test func clampHandlesMissingAndNonFiniteValues() {
        #expect(WorkspaceLayoutPolicy.clamp(nil, to: 200...300, default: 250) == 250)
        #expect(WorkspaceLayoutPolicy.clamp(.infinity, to: 200...300) == 200)
        #expect(WorkspaceLayoutPolicy.clamp(900, to: 200...300) == 300)
    }
}

@Suite("Workspace preferences persistence")
struct WorkspacePreferencesTests {
    @Test func roundTripsAndSanitizes() {
        var p = WorkspaceAppearancePreferences()
        p.layoutMode = .controlRoom
        p.sidebarWidth = 260
        p.inspectorWidth = .infinity
        p.textScale = 9
        p.bottomTab = .loops
        p.bottomState = .collapsed
        let back = WorkspaceAppearancePreferences.decode(p.encoded())
        #expect(back.layoutMode == .controlRoom)
        #expect(back.sidebarWidth == 260)
        #expect(back.inspectorWidth == nil)
        #expect(back.textScale == WorkspaceAppearancePreferences.textScaleRange.upperBound)
        #expect(back.bottomTab == .loops)
        #expect(back.bottomState == .collapsed)
    }

    @Test func corruptDataYieldsValidDefaults() {
        #expect(WorkspaceAppearancePreferences.decode(Data("{not json".utf8)) == WorkspaceAppearancePreferences())
        #expect(WorkspaceAppearancePreferences.decode(nil) == WorkspaceAppearancePreferences())
        #expect(ProjectWorkspaceStateStore.decode(Data("[]".utf8)) == ProjectWorkspaceStateStore())
    }

    @Test func resetRestoresDefaults() {
        var p = WorkspaceAppearancePreferences()
        p.layoutMode = .focus
        p.sidebarVisible = false
        p.reset()
        #expect(p == WorkspaceAppearancePreferences())
    }

    @Test func projectStateDoesNotLeakAcrossProjects() {
        var store = ProjectWorkspaceStateStore()
        var a = store.state(for: "/repo/a")
        a.promptDraft = "draft for A"
        a.selectedNodeID = "w1"
        store.update(a)
        let b = store.state(for: "/repo/b")
        #expect(b.promptDraft.isEmpty)
        #expect(b.selectedNodeID == nil)
        let restored = ProjectWorkspaceStateStore.decode(store.encoded())
        #expect(restored.state(for: "/repo/a").promptDraft == "draft for A")
    }
}

@Suite("Flow graph layout engine")
struct FlowGraphLayoutEngineTests {
    static func fanOut(_ n: Int) -> [LayoutNodeInput] {
        var nodes = [LayoutNodeInput(id: "plan", stage: 0)]
        for i in 0..<n { nodes.append(LayoutNodeInput(id: "w\(i)", stage: 1, deps: ["plan"])) }
        nodes.append(LayoutNodeInput(id: "synth", stage: 2, deps: (0..<n).map { "w\($0)" }))
        nodes.append(LayoutNodeInput(id: "result", stage: 3, deps: ["synth"]))
        return nodes
    }

    @Test func noCollisionsAtAnySizeOrZoomLevel() {
        for n in [1, 3, 8, 24, 64] {
            for level in SemanticZoomLevel.allCases {
                for orientation in [GraphOrientation.horizontal, .vertical] {
                    let r = FlowGraphLayoutEngine.layout(nodes: Self.fanOut(n), level: level, maxVisiblePerStage: 100,
                                                         orientation: orientation)
                    #expect(!r.hasCollisions, "n=\(n) \(level) \(orientation)")
                    #expect(r.rects.count == n + 3)
                }
            }
        }
    }

    @Test func largeFanOutCollapsesIntoExpandableGroup() {
        let r = FlowGraphLayoutEngine.layout(nodes: Self.fanOut(12), maxVisiblePerStage: 4)
        let gid = FlowGraphLayoutEngine.groupID(stage: 1)
        #expect(r.groups.map(\.id) == [gid])
        #expect(r.groups.first?.memberIDs.count == 12)
        #expect(r.rects[gid] != nil)
        #expect(r.rects["w0"] == nil)
        #expect(r.visibleID(for: "w7") == gid)
        // Edges are re-targeted onto the group and de-duplicated.
        #expect(r.edges.contains(LayoutEdge(from: "plan", to: gid)))
        #expect(r.edges.contains(LayoutEdge(from: gid, to: "synth")))
        #expect(r.edges.filter { $0.to == "synth" }.count == 1)

        let expanded = FlowGraphLayoutEngine.layout(nodes: Self.fanOut(12), maxVisiblePerStage: 4, expandedGroups: [gid])
        #expect(expanded.groups.isEmpty)
        #expect(expanded.rects["w11"] != nil)
        #expect(!expanded.hasCollisions)
    }

    @Test func layoutDoesNotMutateInputGraph() {
        let input = Self.fanOut(10)
        let copy = input
        _ = FlowGraphLayoutEngine.layout(nodes: input, maxVisiblePerStage: 3)
        #expect(input == copy)
    }

    @Test func duplicateIDsDoNotTrap() {
        let nodes = [LayoutNodeInput(id: "a", stage: 0), LayoutNodeInput(id: "a", stage: 1), LayoutNodeInput(id: "b", stage: 1, deps: ["a", "missing"])]
        let r = FlowGraphLayoutEngine.layout(nodes: nodes)
        #expect(r.rects.count == 2)
        #expect(!r.edges.contains { $0.from == "missing" })
    }

    @Test func orientationAdaptsToViewport() {
        let deepChain = (0..<8).map { LayoutNodeInput(id: "s\($0)", stage: $0, deps: $0 == 0 ? [] : ["s\($0 - 1)"]) }
        let tall = FlowGraphLayoutEngine.layout(nodes: deepChain, viewport: LayoutSize(width: 500, height: 2000))
        #expect(tall.orientation == .vertical)
        let wide = FlowGraphLayoutEngine.layout(nodes: deepChain, viewport: LayoutSize(width: 2000, height: 600))
        #expect(wide.orientation == .horizontal)
    }

    @Test func fitToViewKeepsContentInsideViewport() {
        let r = FlowGraphLayoutEngine.layout(nodes: Self.fanOut(6))
        let vp = LayoutSize(width: 1000, height: 600)
        let fit = FlowGraphLayoutEngine.fit(r.bounds, in: vp)
        let minX = r.bounds.minX * fit.zoom + fit.panX, maxX = r.bounds.maxX * fit.zoom + fit.panX
        let minY = r.bounds.minY * fit.zoom + fit.panY, maxY = r.bounds.maxY * fit.zoom + fit.panY
        #expect(minX >= -0.5 && maxX <= vp.width + 0.5)
        #expect(minY >= -0.5 && maxY <= vp.height + 0.5)
    }

    /// Layout runs on the main actor when the graph changes; a 64-worker fan-out must stay well under a frame.
    @Test func layoutOf64WorkersIsFast() {
        let nodes = Self.fanOut(64)
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for _ in 0..<20 { _ = FlowGraphLayoutEngine.layout(nodes: nodes, maxVisiblePerStage: 100, viewport: LayoutSize(width: 1200, height: 700)) }
        }
        #expect(elapsed / 20 < .milliseconds(8), "\(elapsed / 20) per layout")
    }

    @Test func semanticZoomThresholds() {
        #expect(SemanticZoomLevel.forZoom(0.5) == .overview)
        #expect(SemanticZoomLevel.forZoom(1) == .standard)
        #expect(SemanticZoomLevel.forZoom(1.6) == .detailed)
        #expect(SemanticZoomLevel.overview.nodeSize.height < SemanticZoomLevel.detailed.nodeSize.height)
    }
}

@Suite("Canonical run status")
struct RunStatusSummaryTests {
    static func verification(_ verdict: VerifierVerdict, outstanding: [AcceptanceCheck] = []) -> DeliverableVerification {
        DeliverableVerification(verdict: verdict, violations: verdict == .passed ? [] : [.init(.zeroFilesInspected, "none")],
                                citedReferences: [], verifiedReferences: [], fabricatedReferences: [], foreignProjectReferences: [],
                                unsupportedTechnologies: [], fabricatedExecutionClaims: [], acknowledgedInability: [],
                                recurredRejectedClaims: [], filesInspected: 3, verifiedFindings: [], justifiedZeroFindings: true,
                                criteriaSatisfied: [], criteriaOutstanding: outstanding)
    }

    /// The contradiction from the goal: 8/8 completed, 0 failed stages, but validation failed.
    @Test func completedExecutionWithFailedValidationIsNotSuccess() {
        let s = RunStatusSummary.derive(stagesTotal: 8, stagesCompleted: 8, stagesFailed: 0, isExecuting: false,
                                        outcome: .failed, verification: Self.verification(.failed, outstanding: [.sourceInspected]),
                                        accepted: false)
        #expect(s.executionLabel == "8/8 stages completed")
        #expect(s.executionFraction == 1)
        #expect(s.validation == .failed)
        #expect(s.objective == .notAchieved)
        #expect(s.acceptance == .blocked)
        #expect(s.release == .blocked)
        #expect(!s.canAccept)
        #expect(s.blockingReason != nil)
        #expect(s.technicalDetails.contains { $0.contains("source_inspected") })
    }

    @Test func completedOutcomeWithoutPassingValidationCannotBeAccepted() {
        let s = RunStatusSummary.derive(stagesTotal: 4, stagesCompleted: 4, stagesFailed: 0, isExecuting: false,
                                        outcome: .completed, verification: Self.verification(.blocked), accepted: false)
        #expect(s.objective == .notAchieved)
        #expect(s.acceptance == .blocked)
    }

    @Test func passingRunIsEligibleThenReleaseNeedsChecks() {
        let s = RunStatusSummary.derive(stagesTotal: 4, stagesCompleted: 4, stagesFailed: 0, isExecuting: false,
                                        outcome: .completed, verification: Self.verification(.passed), accepted: false)
        #expect(s.objective == .achieved)
        #expect(s.acceptance == .eligible)
        #expect(s.release == .pending)
        let accepted = RunStatusSummary.derive(stagesTotal: 4, stagesCompleted: 4, stagesFailed: 0, isExecuting: false,
                                               outcome: .completed, verification: Self.verification(.passed), accepted: true,
                                               releaseChecksPassed: true)
        #expect(accepted.release == .eligible)
    }

    @Test func runningRunIsPendingNotSuccess() {
        let s = RunStatusSummary.derive(stagesTotal: 6, stagesCompleted: 3, stagesFailed: 0, isExecuting: true,
                                        outcome: .running, verification: nil, accepted: false)
        #expect(s.validation == .running)
        #expect(s.objective == .inProgress)
        #expect(s.acceptance == .pending)
    }

    @Test func failedStageBlocksAcceptanceEvenIfVerifierPassed() {
        let s = RunStatusSummary.derive(stagesTotal: 5, stagesCompleted: 4, stagesFailed: 1, isExecuting: false,
                                        outcome: .completed, verification: Self.verification(.passed), accepted: false)
        #expect(s.acceptance == .blocked)
        #expect(s.executionLabel == "4/5 stages completed, 1 failed")
    }

    @Test func inconsistentCountsAreClamped() {
        let s = RunStatusSummary.derive(stagesTotal: 3, stagesCompleted: 9, stagesFailed: 2, isExecuting: false,
                                        outcome: nil, verification: nil, accepted: false)
        #expect(s.stagesCompleted + s.stagesFailed <= s.stagesTotal)
    }
}

@Suite("UX layout quality audit")
struct UXLayoutQualityAuditTests {
    @Test func untestedCriteriaAreNotScored() {
        let r = UXLayoutQualityReport(evidence: [
            .componentOverlap: [UXEvidence(kind: .automatedTest, reference: "noCollisions", passed: true)],
            .layoutPersistence: [UXEvidence(kind: .automatedTest, reference: "roundTrip", passed: true),
                                 UXEvidence(kind: .screenshot, reference: "restore.png", passed: false)],
        ])
        #expect(r.verifiedCount == 1)
        #expect(r.failedCount == 1)
        #expect(r.untestedCount == UXCriterionID.allCases.count - 2)
        #expect(r.measuredScore == 75)
        #expect(r.coverage == 0.2)
    }

    @Test func noEvidenceMeansNoScore() {
        let r = UXLayoutQualityReport(evidence: [:])
        #expect(r.measuredScore == nil)
        #expect(r.coverage == 0)
    }
}
