import Foundation
import Testing
@testable import FleetCore

@Suite("Quality Pipeline Honesty, Build/Test Probe & Output Parser Tests")
struct QualityPipelineHonestyTests {

    // MARK: - 1. QualityPipelineRun State & Lifecycle

    @Test("QualityPipelineRun preserves stage order, caps logTail at 40, computes progressFraction, and close() marks remaining stages notMeasured")
    func testQualityPipelineRunLifecycleAndInvariants() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        var run = QualityPipelineRun(
            runID: "run-honesty-1",
            projectName: "SampleProject",
            projectPath: "/tmp/sample-project",
            commitSHA: "abc12345",
            depth: .quick,
            startedAt: start
        )

        let expectedOrder: [QualityPipelineStageID] = [
            .resolveProject,
            .scanRepository,
            .securityAndPrivacy,
            .codeQuality,
            .documentation,
            .build,
            .tests,
            .featureMaturity,
            .releaseGates,
            .scoring,
            .report
        ]
        #expect(run.stages.map(\.id) == expectedOrder)
        #expect(run.stages.allSatisfy { $0.status == .pending })
        #expect(run.completedCount == 0)
        #expect(run.progressFraction == 0.0)
        #expect(run.isFinished == false)
        #expect(run.currentStage == nil)

        run.start(.resolveProject, detail: "Resolving canonical path", at: start.addingTimeInterval(1))
        #expect(run.currentStage?.id == .resolveProject)
        #expect(run.stage(.resolveProject)?.status == .running)
        #expect(run.stage(.resolveProject)?.detail == "Resolving canonical path")
        #expect(run.completedCount == 0)

        run.finish(
            .resolveProject,
            .passed,
            detail: "Resolved repository root",
            evidence: ["/tmp/sample-project", "abc12345"],
            at: start.addingTimeInterval(2)
        )
        #expect(run.stage(.resolveProject)?.status == .passed)
        #expect(run.stage(.resolveProject)?.evidence == ["/tmp/sample-project", "abc12345"])
        #expect(run.completedCount == 1)
        #expect(abs(run.progressFraction - (1.0 / Double(expectedOrder.count))) < 0.0001)

        for lineIndex in 1...55 {
            run.appendLog(.build, "build-log-line-\(lineIndex)")
        }
        let buildTail = run.stage(.build)?.logTail ?? []
        #expect(buildTail.count == QualityPipelineRun.logTailLimit)
        #expect(buildTail.count == 40)
        #expect(buildTail.first == "build-log-line-16")
        #expect(buildTail.last == "build-log-line-55")

        run.finish(.build, .skipped, detail: "Skipped in quick mode", at: start.addingTimeInterval(3))
        run.start(.scanRepository, detail: "Scanning files", at: start.addingTimeInterval(4))

        run.close(at: start.addingTimeInterval(5))
        #expect(run.isFinished == true)
        #expect(run.progressFraction == 1.0)
        #expect(run.completedCount == expectedOrder.count)
        #expect(run.stage(.resolveProject)?.status == .passed)
        #expect(run.stage(.build)?.status == .skipped)
        #expect(run.stage(.scanRepository)?.status == .notMeasured)

        for stageID in expectedOrder where stageID != .resolveProject && stageID != .build {
            #expect(run.stage(stageID)?.status == .notMeasured)
            #expect(run.stage(stageID)?.finishedAt != nil)
        }
    }

    // MARK: - 2. TestOutputParser Formats

    @Test("TestOutputParser parses Swift Testing pass line")
    func testParserSwiftTestingPass() {
        let parsed = TestOutputParser.parse(lines: [
            "◇ Test run started.",
            "✔ Test run with 429 tests in 47 suites passed after 61.772 seconds."
        ])
        #expect(parsed.total == 429)
        #expect(parsed.passed == 429)
        #expect((parsed.failed ?? 0) == 0)
    }

    @Test("TestOutputParser parses Swift Testing fail line")
    func testParserSwiftTestingFail() {
        let summaryOnly = TestOutputParser.parse(lines: [
            "✘ Test run with 373 tests in 42 suites failed after 18.410 seconds with 2 issues."
        ])
        #expect(summaryOnly.total == 373)

        let withFailedTestLines = TestOutputParser.parse(lines: [
            "✘ Test sampleCheck() failed after 0.002 seconds with 1 issue.",
            "✘ Test run with 373 tests in 42 suites failed after 18.410 seconds with 1 issue."
        ])
        #expect(withFailedTestLines.total == 373)
        #expect(withFailedTestLines.failed == 1)
        #expect(withFailedTestLines.passed == 372)
    }

    @Test("TestOutputParser parses XCTest summary line")
    func testParserXCTest() {
        let parsed = TestOutputParser.parse(lines: [
            "Executed 12 tests, with 1 failure (0 unexpected) in 0.5 (0.6) seconds"
        ])
        #expect(parsed.total == 12)
        #expect(parsed.passed == 11)
        #expect(parsed.failed == 1)
    }

    @Test("TestOutputParser parses Vitest summary line")
    func testParserVitest() {
        let parsed = TestOutputParser.parse(lines: [
            " Test Files  3 passed | 1 failed (4)",
            "      Tests  12 passed | 1 failed | 2 skipped (15)"
        ])
        #expect(parsed.total == 15)
        #expect(parsed.passed == 12)
        #expect(parsed.failed == 1)
        #expect(parsed.skipped == 2)
    }

    @Test("TestOutputParser parses Jest summary line")
    func testParserJest() {
        let parsed = TestOutputParser.parse(lines: [
            "Test Suites: 1 failed, 3 passed, 4 total",
            "Tests:       1 failed, 2 skipped, 12 passed, 15 total"
        ])
        #expect(parsed.total == 15)
        #expect(parsed.passed == 12)
        #expect(parsed.failed == 1)
        #expect(parsed.skipped == 2)
    }

    @Test("TestOutputParser parses pytest summary line")
    func testParserPytest() {
        let parsed = TestOutputParser.parse(lines: [
            "===== 12 passed, 1 failed, 2 skipped in 3.2s ====="
        ])
        #expect(parsed.total == 15)
        #expect(parsed.passed == 12)
        #expect(parsed.failed == 1)
        #expect(parsed.skipped == 2)
    }

    @Test("TestOutputParser sums multiple cargo test result lines")
    func testParserCargoMultipleLinesSummed() {
        let parsed = TestOutputParser.parse(lines: [
            "test result: ok. 7 passed; 0 failed; 1 ignored; 0 measured; 0 filtered out; finished in 0.02s",
            "test result: ok. 5 passed; 0 failed; 1 ignored; 0 measured; 0 filtered out; finished in 0.01s"
        ])
        #expect(parsed.passed == 12)
        #expect(parsed.failed == 0)
        #expect(parsed.skipped == 2)
        #expect(parsed.total == 14 || parsed.total == 12)
    }

    @Test("TestOutputParser parses TAP summary lines")
    func testParserTAP() {
        let parsed = TestOutputParser.parse(lines: [
            "TAP version 13",
            "1..13",
            "# tests 13",
            "# pass 12",
            "# fail 1"
        ])
        #expect(parsed.passed == 12)
        #expect(parsed.failed == 1)
        #expect((parsed.total ?? 13) == 13)
    }

    @Test("TestOutputParser parses Mocha summary lines")
    func testParserMocha() {
        let parsed = TestOutputParser.parse(lines: [
            "  12 passing (92ms)",
            "  1 failing"
        ])
        #expect(parsed.passed == 12)
        #expect(parsed.failed == 1)
        #expect((parsed.total ?? 13) == 13)
    }

    @Test("TestOutputParser strips ANSI escape codes before matching")
    func testParserANSIColoredInput() {
        let parsed = TestOutputParser.parse(lines: [
            "\u{001B}[32m✔ Test run with 429 tests in 47 suites passed after 61.772 seconds.\u{001B}[0m"
        ])
        #expect(parsed.total == 429)
        #expect(parsed.passed == 429)
        #expect((parsed.failed ?? 0) == 0)
    }

    @Test("TestOutputParser returns all nil for unrecognised output")
    func testParserUnrecognisedOutputReturnsNil() {
        let parsed = TestOutputParser.parse(lines: [
            "Building for debugging...",
            "[1/2] Compiling ModuleA foo.swift",
            "Build complete! (1.28s)"
        ])
        #expect(parsed.total == nil)
        #expect(parsed.passed == nil)
        #expect(parsed.failed == nil)
        #expect(parsed.skipped == nil)
    }

    // MARK: - 3. RepositoryBuildTestProbe Command Detection

    @Test("RepositoryBuildTestProbe.commands detects Swift Package, Node default vs real scripts, and empty generic directory")
    func testRepositoryBuildTestProbeCommands() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("fleet-probe-cmds-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        // 1. Swift Package with Package.swift
        let swiftDir = root.appendingPathComponent("swift-pkg", isDirectory: true)
        try fm.createDirectory(at: swiftDir, withIntermediateDirectories: true)
        try Data("// swift-tools-version: 6.0\n".utf8).write(to: swiftDir.appendingPathComponent("Package.swift"))

        let swiftCmds = RepositoryBuildTestProbe.commands(for: .swiftPackage, repoRoot: swiftDir.path)
        #expect(swiftCmds.build?.first == "swift")
        #expect(swiftCmds.build?.contains("build") == true)
        #expect(swiftCmds.test?.first == "swift")
        #expect(swiftCmds.test?.contains("test") == true)

        // 2. Node package.json with only the npm default placeholder test script
        let nodeDefaultDir = root.appendingPathComponent("node-default", isDirectory: true)
        try fm.createDirectory(at: nodeDefaultDir, withIntermediateDirectories: true)
        let defaultPkgJSON = """
        {
          "name": "sample-node-default",
          "version": "1.0.0",
          "scripts": {
            "test": "echo \\"Error: no test specified\\" && exit 1"
          }
        }
        """
        try Data(defaultPkgJSON.utf8).write(to: nodeDefaultDir.appendingPathComponent("package.json"))

        let nodeDefaultCmds = RepositoryBuildTestProbe.commands(for: .node, repoRoot: nodeDefaultDir.path)
        #expect(nodeDefaultCmds.build == nil)
        #expect(nodeDefaultCmds.test == nil)

        // 3. Node package.json with real build and test scripts
        let nodeRealDir = root.appendingPathComponent("node-real", isDirectory: true)
        try fm.createDirectory(at: nodeRealDir, withIntermediateDirectories: true)
        let realPkgJSON = """
        {
          "name": "sample-node-real",
          "version": "1.0.0",
          "scripts": {
            "build": "tsc -p tsconfig.json",
            "test": "vitest run"
          }
        }
        """
        try Data(realPkgJSON.utf8).write(to: nodeRealDir.appendingPathComponent("package.json"))

        let nodeRealCmds = RepositoryBuildTestProbe.commands(for: .node, repoRoot: nodeRealDir.path)
        #expect(nodeRealCmds.build == ["npm", "run", "build"])
        #expect(nodeRealCmds.test == ["npm", "test"])

        // 4. Empty generic directory
        let emptyGenericDir = root.appendingPathComponent("empty-generic", isDirectory: true)
        try fm.createDirectory(at: emptyGenericDir, withIntermediateDirectories: true)

        let genericCmds = RepositoryBuildTestProbe.commands(for: .generic, repoRoot: emptyGenericDir.path)
        #expect(genericCmds.build == nil)
        #expect(genericCmds.test == nil)
    }

    // MARK: - 4. Engine Honesty End-to-End

    private func runGit(_ args: [String], in directory: URL) throws {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        proc.arguments = args
        proc.currentDirectoryURL = directory
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try proc.run()
        proc.waitUntilExit()
    }

    @Test("OutcomeDrivenQualityEngine honesty: unmeasured dimensions have no numeric score, quick depth does not pass build/test gates, and < 3 measured dimensions fails scoreIntegrity")
    func testEngineHonestyOnSingleFileTempGitRepository() async throws {
        let fm = FileManager.default
        let repoDir = fm.temporaryDirectory
            .appendingPathComponent("fleet-honesty-repo-\(UUID().uuidString.prefix(8))", isDirectory: true)
        let sourcesDir = repoDir.appendingPathComponent("Sources", isDirectory: true)
        try fm.createDirectory(at: sourcesDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: repoDir) }

        let sourceFile = sourcesDir.appendingPathComponent("Greeter.swift")
        try Data("public struct Greeter {\n    public func greet() -> String { \"hello\" }\n}\n".utf8).write(to: sourceFile)

        try runGit(["init"], in: repoDir)
        try runGit(["config", "user.email", "qa-test@fleet.local"], in: repoDir)
        try runGit(["config", "user.name", "Fleet QA Test"], in: repoDir)
        try runGit(["add", "."], in: repoDir)
        try runGit(["commit", "-m", "Initial single source file commit"], in: repoDir)

        let storage = FleetStorage.inMemoryOrFallback()
        let engine = OutcomeDrivenQualityEngine(storage: storage)

        let snapshot = await engine.evaluateProject(
            projectPath: repoDir.path,
            depth: .quick
        )

        // 1. Dimensions outside the scanner's static coverage must NOT have a fabricated numeric score
        let unmeasuredDimensions: Set<QualityDimensionID> = [
            .systemArchitecture,
            .dataArchitectureAndIntegrity,
            .performanceAndScalability,
            .uxUiAndAccessibility,
            .operationalReadiness,
            .resourceAndCostEfficiency,
            .compatibilityAndPortability
        ]
        for row in snapshot.dimensionRows where unmeasuredDimensions.contains(row.dimension) {
            #expect(row.currentVerifiedScore == nil)
        }

        // 2. buildReproducibility and regressionTesting gates must NOT be .passed in quick depth
        let buildGate = try #require(snapshot.releaseGates.first { $0.kind == .buildReproducibility })
        let regressionGate = try #require(snapshot.releaseGates.first { $0.kind == .regressionTesting })
        #expect(buildGate.outcome != .passed)
        #expect(regressionGate.outcome != .passed)

        // 3. scoreIntegrity must not be trivially valid when fewer than 3 dimensions are measured
        let narrowSnapshot = await engine.evaluateProject(
            projectPath: repoDir.path,
            selectedDimensions: [.security, .privacyAndDataGovernance],
            depth: .quick
        )
        let narrowMeasuredCount = narrowSnapshot.dimensionRows.filter { $0.currentVerifiedScore != nil }.count
        #expect(narrowMeasuredCount < 3)
        #expect(narrowSnapshot.scoreIntegrity.valid == false)
        #expect(!narrowSnapshot.scoreIntegrity.violations.isEmpty)
    }
}
