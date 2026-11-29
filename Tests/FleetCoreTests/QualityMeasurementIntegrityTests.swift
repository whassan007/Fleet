import Foundation
import Testing
@testable import FleetCore

@Suite("Quality Measurement Integrity & Lorecraft Regression Tests")
struct QualityMeasurementIntegrityTests {

    private func makeTempGitRepo(name: String, files: [String: String]) throws -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("fleet-qmi-\(UUID().uuidString.prefix(8))", isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        // Minimal valid .git directory with a real 40-char commit SHA
        let gitDir = base.appendingPathComponent(".git/refs/heads", isDirectory: true)
        try FileManager.default.createDirectory(at: gitDir, withIntermediateDirectories: true)
        try Data("ref: refs/heads/main\n".utf8).write(to: base.appendingPathComponent(".git/HEAD"))
        try Data("1111111111111111111111111111111111111111\n".utf8).write(to: gitDir.appendingPathComponent("main"))

        for (rel, content) in files {
            let url = base.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url)
        }
        return base
    }

    private func makeLorecraft49Features(projectID: String, commitSHA: String) -> [FeatureMaturityRecord] {
        // Exact observed Lorecraft distribution:
        // 28 M0-M1 (14 M0, 14 M1), 18 M2-M3 (9 M2, 9 M3), 3 M4, 0 M5 = 49 features total
        let levels: [(FeatureMaturityLevel, Int)] = [
            (.m0Concept, 14),
            (.m1Prototype, 14),
            (.m2Partial, 9),
            (.m3Functional, 9),
            (.m4Validated, 3)
        ]
        var out: [FeatureMaturityRecord] = []
        var idx = 1
        for (lvl, count) in levels {
            for _ in 0..<count {
                let isCrit = idx <= 15
                out.append(FeatureMaturityRecord(
                    id: String(format: "LORE-FEAT-%02d", idx),
                    name: "Lorecraft Feature \(idx)",
                    descriptionAndPurpose: "Lorecraft gameplay/education module \(idx)",
                    implementationLocation: "apps/web/src/feature_\(idx).ts",
                    dependencies: idx > 1 ? ["LORE-FEAT-01"] : [],
                    maturity: lvl,
                    testCoverage: lvl >= .m3Functional ? "Unit specs present" : "No automated tests",
                    knownLimitations: lvl < .m4Validated ? ["Below M4 release requirement"] : [],
                    lastVerifiedAt: Date(),
                    relatedDefects: [],
                    usageFrequency: 0,
                    performanceCharacteristics: "Not benchmarked",
                    riskLevel: isCrit ? "High" : "Medium",
                    businessValue: isCrit ? "Critical" : "High",
                    nextLevelRequirements: "Complete integration & educational validation for M4",
                    projectID: projectID,
                    component: isCrit ? "apps" : "packages",
                    criticality: isCrit ? "Critical" : "High",
                    releaseScope: "main",
                    requiredMaturity: isCrit ? .m4Validated : .m3Functional,
                    supportingEvidence: ["apps/web/src/feature_\(idx).ts"],
                    remainingAcceptanceCriteria: lvl < .m4Validated ? ["Add automated tests and independent M4 verification"] : [],
                    lastVerifiedCommit: commitSHA,
                    acceptanceCriteria: ["Implemented", "Automated tests passing", "Independent M4 verification"],
                    implementationEvidence: ["apps/web/src/feature_\(idx).ts"],
                    testingEvidence: lvl >= .m3Functional ? ["apps/web/tests/feature_\(idx).test.ts"] : [],
                    maturityJustification: "Evaluated as \(lvl.code) from repository implementation & test evidence.",
                    estimatedEffort: lvl <= .m1Prototype ? "Large" : "Medium",
                    expectedImprovementPoints: isCrit ? 4.5 : 2.0
                ))
                idx += 1
            }
        }
        return out
    }

    @Test("Lorecraft Regression Fixture: 49 features (3/49 M4+) with 0 P0/P1 blocks release, exposes math, never reports 98/100 or 100% verified, and generates remediations")
    func testLorecraftExactScenarioRegression() async throws {
        let repo = try makeTempGitRepo(name: "lorecraft-fixture", files: [
            "README.md": "# Lorecraft\nEducational adventure platform.\n",
            "apps/roblox/src/main.ts": "export function startQuest() { return true; }\n",
            "apps/web/src/app.ts": "export const version = '1.0.0';\n",
            "apps/web/tests/app.test.ts": "export function testApp() { return true; }\n"
        ])
        let identity = try CanonicalProjectResolver.resolve(path: repo.path)
        let features = makeLorecraft49Features(projectID: identity.projectID, commitSHA: identity.currentCommitSHA)
        #expect(features.count == 49)

        let engine = OutcomeDrivenQualityEngine(storage: FleetStorage.inMemoryOrFallback())
        let gamingProfile = VersionedProjectQualityProfile.builtInProfiles().first { $0.category == .gamingAndEducationalSoftware }!
        #expect(gamingProfile.totalWeightPercent == 100)
        #expect(gamingProfile.customDimensions.count == 5)
        #expect(gamingProfile.customDimensions.reduce(0) { $0 + $1.weightPercent } > 0)

        let snap = await engine.evaluateProject(
            projectPath: repo.path,
            profile: gamingProfile,
            overrideFeatures: features
        )

        // 1. Must NOT claim 100% evidence coverage or Verified when unscanned dimensions exist
        #expect(snap.overallQualityCard.evidenceCoveragePercent < 80.0)
        #expect(snap.assessmentState != .verified)
        #expect(snap.assessmentState == .partiallyAssessed)
        #expect(snap.auditConfidencePercent < 80.0)

        // 2. Feature maturity must be reproducible from M0-M5 (NOT hardcoded 50% or 98/100)
        let expectedMatScore = try #require(FeatureMaturityScoring.computeWeightedScore(features: features))
        let reportedMatScore = try #require(snap.measurements?.featureMaturity.score)
        #expect(abs(expectedMatScore - reportedMatScore) < 0.01)
        #expect(reportedMatScore < 40.0)
        #expect(snap.featureReadinessCard.totalFeatures == 49)
        #expect(snap.featureReadinessCard.validatedCount == 3)
        #expect(snap.featureReadinessCard.productionReadyCount == 0)
        #expect(snap.featureReadinessCard.incompleteCount == 18)
        #expect(snap.featureReadinessCard.unverifiedOrPrototypeCount == 28)

        // 3. Release MUST be BLOCKED despite 0 P0 / 0 P1 findings
        #expect(snap.criticalBlockersCard.unresolvedP0Count == 0)
        #expect(snap.criticalBlockersCard.unresolvedP1Count == 0)
        #expect(snap.releaseReadinessCard.status == .blocked)
        #expect(snap.releaseGates.contains { $0.kind == .criticalFeatureMaturity && $0.outcome == .failed })

        // 4. Next best actions MUST NOT be empty when release is blocked; must include gate & critical feature remediations
        #expect(!snap.nextBestActions.isEmpty)
        #expect(snap.nextBestActions.contains { $0.sourceKind == .releaseGate && $0.relatedGateKind == .criticalFeatureMaturity && $0.blocksRelease })
        #expect(snap.nextBestActions.contains { $0.sourceKind == .featureMaturity && $0.priority == .p1 && $0.blocksRelease })
        // Do NOT classify immature features as P0
        #expect(!snap.nextBestActions.contains { $0.sourceKind == .featureMaturity && $0.priority == .p0 })

        // 5. Consistency warnings must flag high engineering vs low product maturity divergence & unexecuted dimensions
        #expect(!snap.consistencyWarnings.isEmpty)
        #expect(snap.measurements?.engineeringQuality.calculation.formula.isEmpty == false)
    }

    @Test("Missing evidence remains Unverified (nil score), never silently passing")
    func testMissingEvidenceNeverSilentlyPasses() async throws {
        let repo = try makeTempGitRepo(name: "CleanMinimalRepo", files: [
            "Sources/Core.swift": "public struct Core { public let value = 42 }\n",
            "Tests/CoreTests.swift": "func testCore() {}\n"
        ])
        let engine = OutcomeDrivenQualityEngine(storage: FleetStorage.inMemoryOrFallback())
        let snap = await engine.evaluateProject(projectPath: repo.path)

        // Unscanned dimensions like performance, uxUi, systemArchitecture must remain nil / insufficientEvidence
        let perf = try #require(snap.dimensionRows.first { $0.dimension == .performanceAndScalability })
        #expect(perf.currentVerifiedScore == nil)
        #expect(perf.status == .insufficientEvidence)
        #expect(perf.evidenceCoveragePercent == 0.0)

        let funcDim = try #require(snap.dimensionRows.first { $0.dimension == .functionalCorrectness })
        #expect(funcDim.currentVerifiedScore == nil)
        #expect(funcDim.status == .insufficientEvidence)

        // Regression testing gate must be unverified when tests were only discovered, not executed
        let regGate = try #require(snap.releaseGates.first { $0.kind == .regressionTesting })
        #expect(regGate.outcome == .unverified)
    }

    @Test("Incorrect dimension weights and contradictory dashboard states are caught and downgraded to Inconsistent")
    func testInvalidWeightsAndContradictoryStatesRejected() async throws {
        let repo = try makeTempGitRepo(name: "BadWeightRepo", files: [
            "Sources/App.swift": "public let ok = true\n",
            "Tests/AppTests.swift": "func testOk() {}\n"
        ])
        let badProfile = VersionedProjectQualityProfile(
            id: "bad-weights",
            category: .customDeclarative,
            title: "Broken Weights",
            description: "Sums to 150%",
            dimensionWeights: Dictionary(QualityDimensionID.allCases.map { ($0.rawValue, 10) }, uniquingKeysWith: { _, b in b })
        )
        #expect(badProfile.totalWeightPercent == 150)

        let engine = OutcomeDrivenQualityEngine(storage: FleetStorage.inMemoryOrFallback())
        let snap = await engine.evaluateProject(projectPath: repo.path, profile: badProfile)
        #expect(snap.assessmentState == .inconsistent)
        #expect(snap.integrityValidation?.isValid == false)
        #expect(snap.integrityValidation?.violations.contains { $0.contains("150%") } == true)

        // Direct validator check: Ready release with failed mandatory gate + empty actions -> Inconsistent
        let direct = QualityScoringIntegrityValidator.validate(
            profile: VersionedProjectQualityProfile.builtInProfiles().first!,
            selectedDimensions: Set(QualityDimensionID.allCases),
            dimensionRows: snap.dimensionRows,
            reportedOverallScore: 98.0,
            evidenceCoveragePercent: 100.0,
            auditConfidencePercent: 90.0,
            features: [],
            reportedFeatureMaturityScore: nil,
            releaseGates: [
                MandatoryReleaseGateEvaluation(kind: .criticalFeatureMaturity, outcome: .failed, blocking: true, detail: "46 below M4", evidenceReference: "reg")
            ],
            releaseReadiness: .ready,
            nextBestActions: [],
            inspectedFilesCount: 10,
            modelExecutionFailed: false,
            isStaleForCurrentHead: false
        )
        #expect(!direct.isValid)
        #expect(direct.resultingState == .inconsistent)
        #expect(direct.violations.count >= 2)
    }

    @Test("Failed model execution is marked Failed and never published as Verified")
    func testFailedModelExecution() async throws {
        let repo = try makeTempGitRepo(name: "FailedExecRepo", files: [
            "Sources/Main.swift": "let x = 1\n"
        ])
        let engine = OutcomeDrivenQualityEngine(storage: FleetStorage.inMemoryOrFallback())
        let snap = await engine.evaluateProject(projectPath: repo.path, modelExecutionFailed: true)
        #expect(snap.assessmentState == .failed)
        #expect(snap.overallQualityCard.currentVerifiedScore == nil)
        #expect(snap.iterations.last?.lifecycleStage == .failed)
    }

    @Test("Stale commit evidence is detected when HEAD advances and distinguished from current snapshot")
    func testStaleCommitEvidenceDetection() async throws {
        let repo = try makeTempGitRepo(name: "StaleCommitRepo", files: [
            "Sources/App.swift": "public let v = 1\n",
            "Tests/AppTests.swift": "func testV() {}\n"
        ])
        let engine = OutcomeDrivenQualityEngine(storage: FleetStorage.inMemoryOrFallback())
        let fresh = await engine.evaluateProject(projectPath: repo.path)
        #expect(fresh.isStaleForCurrentHead == false)
        #expect(fresh.provenance.commitSHA.count == 40)

        // Advance git HEAD to a new 40-char commit SHA
        try Data("2222222222222222222222222222222222222222\n".utf8).write(
            to: repo.appendingPathComponent(".git/refs/heads/main")
        )
        let reloaded = try #require(await engine.latestSnapshot(forProjectPath: repo.path))
        #expect(reloaded.isStaleForCurrentHead == true)
        #expect(reloaded.isHistoricalSnapshot == true)
        #expect(reloaded.assessmentState == .stale)
        #expect(reloaded.consistencyWarnings.contains { $0.contains("Stale commit evidence") })
    }

    @Test("Repeated improvement loops without progress are detected as NO PROGRESS / Stalled and trigger stop/replan")
    func testRepeatedImprovementLoopsWithoutProgress() async throws {
        let repo = try makeTempGitRepo(name: "StallLoopRepo", files: [
            "Sources/App.swift": "public let v = 1\n",
            "Tests/AppTests.swift": "func testV() {}\n"
        ])
        let engine = OutcomeDrivenQualityEngine(storage: FleetStorage.inMemoryOrFallback())
        _ = await engine.evaluateProject(projectPath: repo.path, goalText: "Improve quality to 90%")
        let iter2 = await engine.evaluateProject(projectPath: repo.path, goalText: "Improve quality to 90%")
        #expect(iter2.iterations.count == 2)
        #expect(iter2.iterations.last?.lifecycleStage == .noMeasurableProgress)
        #expect(iter2.improvementVelocityCard.hasPlateaued == true)
        #expect(iter2.measurements?.improvementEffectiveness.isStalled == true)
        #expect(iter2.goalProgress.stopReason == .duplicatePromptRejected || iter2.goalProgress.stopReason == .consecutiveNoImprovement)

        // Controlled loop runner must refuse to continue when stalled with zero changes
        let controlled = await engine.runControlledImprovementIteration(
            projectPath: repo.path,
            workerID: "dgx_spark",
            modelUsed: "qwen3-coder:30b",
            changesProduced: [],
            executedTestSummary: nil,
            executedBuildPassed: nil,
            executionSeconds: 2.0,
            costUSD: 0.0
        )
        #expect(controlled.shouldContinue == false)
    }

    @Test("Project deletion cleans all persisted SQLite namespaces and prevents cross-project contamination")
    func testCompleteProjectDeletionAndIsolation() async throws {
        let repoA = try makeTempGitRepo(name: "IsoRepoA", files: [
            "Sources/A.swift": "let api_key = \"sk-live-1234567890abcdef\"\n",
            "Tests/ATests.swift": "func testA() {}\n"
        ])
        let repoB = try makeTempGitRepo(name: "IsoRepoB", files: [
            "Sources/B.swift": "public let safe = true\n",
            "Tests/BTests.swift": "func testB() {}\n"
        ])
        let storage = FleetStorage.inMemoryOrFallback()
        let engine = OutcomeDrivenQualityEngine(storage: storage)

        let snapA = await engine.evaluateProject(projectPath: repoA.path)
        let snapB = await engine.evaluateProject(projectPath: repoB.path)
        #expect(snapA.findings.count >= 1)
        #expect(snapB.findings.isEmpty)

        // Delete Project A and verify zero orphaned SQLite records remain across restarts
        await engine.deleteProjectData(projectID: snapA.provenance.projectID)
        let engine2 = OutcomeDrivenQualityEngine(storage: storage)
        #expect(await engine2.latestSnapshot(forProjectPath: repoA.path) == nil)
        let persistedFindingsA = try storage.loadAll(OutcomeQualityFinding.self, namespace: "odq_findings_\(snapA.provenance.projectID)")
        let persistedItersA = try storage.loadAll(QualityLoopIterationRecord.self, namespace: "odq_iterations_\(snapA.provenance.projectID)")
        #expect(persistedFindingsA.isEmpty)
        #expect(persistedItersA.isEmpty)
        #expect(await engine2.latestSnapshot(forProjectPath: repoB.path) != nil)
    }

    @Test("Duplicate criterion verification entries are rejected by validator")
    func testDuplicateVerificationDetection() {
        let dupCrit = ScoredQualityCriterion(
            id: "CRIT-DUP-01",
            dimensionID: QualityDimensionID.security.rawValue,
            title: "Secret scan",
            measurementMethod: "scan",
            applicableScope: "/tmp",
            weight: 1.0,
            observedResult: "0 findings",
            expectedResult: "0 findings",
            evidenceReference: "scanner",
            verificationStatus: .verifiedPass,
            confidence: 0.9
        )
        let row = QualityDimensionRowSummary(
            dimension: .security,
            weightPercent: 12,
            currentVerifiedScore: 100.0,
            targetScore: 95.0,
            baselineScore: 100.0,
            deltaFromBaseline: 0.0,
            evidenceCoveragePercent: 100.0,
            openCriticalFindingsCount: 0,
            openTotalFindingsCount: 0,
            lastVerifiedAt: Date(),
            status: .targetAchieved,
            recommendedNextAction: "Maintain",
            criteria: [dupCrit, dupCrit],
            historicalScores: [100.0],
            nonApplicableReason: nil
        )
        let report = QualityScoringIntegrityValidator.validate(
            profile: VersionedProjectQualityProfile.builtInProfiles().first!,
            selectedDimensions: [.security],
            dimensionRows: [row],
            reportedOverallScore: 100.0,
            evidenceCoveragePercent: 100.0,
            auditConfidencePercent: 90.0,
            features: [],
            reportedFeatureMaturityScore: nil,
            releaseGates: [],
            releaseReadiness: .ready,
            nextBestActions: [],
            inspectedFilesCount: 1,
            modelExecutionFailed: false,
            isStaleForCurrentHead: false
        )
        #expect(!report.isValid)
        #expect(report.resultingState == .inconsistent)
        #expect(report.violations.contains { $0.contains("duplicate criterion") })
    }
}
