import Foundation
import Testing
@testable import FleetCore

@Suite("Project Switch Transition Headline & Canonical Path Tests")
struct ProjectSwitchHeadlineTests {

    @Test("Initial open at launch or without prior active path reports 'Opening lorecraft'")
    func testInitialOpenHeadline() {
        let initialFromNone = ProjectSwitchTransitionState(
            sourceProjectID: "none",
            sourceProjectName: "None",
            sourcePath: "",
            destinationProjectName: "lorecraft",
            destinationPath: "/tmp/lorecraft",
            targetGenerationID: 1,
            currentStage: .switchRequested
        )
        #expect(initialFromNone.isInitialOpen == true)
        #expect(initialFromNone.headline == "Opening lorecraft")

        let initialWithEmptySourcePath = ProjectSwitchTransitionState(
            sourceProjectID: "proj-existing",
            sourceProjectName: "lorecraft",
            sourcePath: "   ",
            destinationProjectName: "lorecraft",
            destinationPath: "/tmp/lorecraft",
            targetGenerationID: 2,
            currentStage: .switchRequested
        )
        #expect(initialWithEmptySourcePath.isInitialOpen == true)
        #expect(initialWithEmptySourcePath.headline == "Opening lorecraft")
    }

    @Test("Same project path with trailing slash, parent dot-dot segment, or symlink is treated as initial open")
    func testCanonicalPathEquivalenceWithTrailingSlashDotDotAndSymlink() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("fleet-headline-\(UUID().uuidString.prefix(8))", isDirectory: true)
        let realParent = root.appendingPathComponent("real", isDirectory: true)
        let realRepo = realParent.appendingPathComponent("lorecraft", isDirectory: true)
        let symlinkRepo = root.appendingPathComponent("lorecraft-link")

        try fm.createDirectory(at: realRepo, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createSymbolicLink(at: symlinkRepo, withDestinationURL: realRepo)

        let canonicalReal = ProjectSwitchTransitionState.canonicalProjectPath(realRepo.path)
        let trailingSlashPath = realRepo.path + "///"
        let dotDotPath = realParent.path + "/../real/lorecraft/"
        let symlinkPath = symlinkRepo.path

        #expect(ProjectSwitchTransitionState.canonicalProjectPath("") == "")
        #expect(ProjectSwitchTransitionState.canonicalProjectPath(trailingSlashPath) == canonicalReal)
        #expect(ProjectSwitchTransitionState.canonicalProjectPath(dotDotPath) == canonicalReal)
        #expect(ProjectSwitchTransitionState.canonicalProjectPath(symlinkPath) == canonicalReal)

        for variantPath in [trailingSlashPath, dotDotPath, symlinkPath] {
            let state = ProjectSwitchTransitionState(
                sourceProjectID: "proj-lorecraft",
                sourceProjectName: "lorecraft",
                sourcePath: realRepo.path,
                destinationProjectID: "proj-lorecraft",
                destinationProjectName: "lorecraft",
                destinationPath: variantPath,
                targetGenerationID: 3,
                currentStage: .switchRequested
            )
            #expect(state.isInitialOpen == true)
            #expect(state.headline == "Opening lorecraft")
        }
    }

    @Test("Different source and destination projects report 'Switching from A to B'")
    func testDifferentProjectsSwitchHeadline() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("fleet-headline-diff-\(UUID().uuidString.prefix(8))", isDirectory: true)
        let repoA = root.appendingPathComponent("A", isDirectory: true)
        let repoB = root.appendingPathComponent("B", isDirectory: true)
        try fm.createDirectory(at: repoA, withIntermediateDirectories: true)
        try fm.createDirectory(at: repoB, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let transition = ProjectSwitchTransitionState(
            sourceProjectID: "proj-a",
            sourceProjectName: "A",
            sourcePath: repoA.path,
            destinationProjectID: "proj-b",
            destinationProjectName: "B",
            destinationPath: repoB.path,
            targetGenerationID: 4,
            currentStage: .switchRequested
        )
        #expect(transition.isInitialOpen == false)
        #expect(transition.headline == "Switching from A to B")
    }
}
