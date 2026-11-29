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

    @Test("Lorecraft Regression Fixture: 49 features (3/49 M4+) weighted maturity score is reproducible and never reports 98/100")
    func testLorecraftExactScenarioRegression() throws {
        let features = makeLorecraft49Features(projectID: "lorecraft-fixture", commitSHA: "1111111111111111111111111111111111111111")
        #expect(features.count == 49)

        let gamingProfile = VersionedProjectQualityProfile.builtInProfiles().first { $0.category == .gamingAndEducationalSoftware }!
        #expect(gamingProfile.totalWeightPercent == 100)
        #expect(gamingProfile.customDimensions.count == 5)
        #expect(gamingProfile.customDimensions.reduce(0) { $0 + $1.weightPercent } > 0)

        let expectedMatScore = try #require(FeatureMaturityScoring.computeWeightedScore(features: features))
        #expect(expectedMatScore < 40.0)
        #expect(FeatureMaturityScoring.computeM4PlusRatioPercent(features: features) < 10.0)
    }

    @Test("Incorrect dimension weights and contradictory dashboard states are caught and downgraded to Inconsistent")
    func testInvalidWeightsAndContradictoryStatesRejected() {
        let badProfile = VersionedProjectQualityProfile(
            id: "bad-weights",
            category: .customDeclarative,
            title: "Broken Weights",
            description: "Sums to 150%",
            dimensionWeights: Dictionary(QualityDimensionID.allCases.map { ($0.rawValue, 10) }, uniquingKeysWith: { _, b in b })
        )
        #expect(badProfile.totalWeightPercent == 150)

        let badWeightReport = QualityScoringIntegrityValidator.validate(
            profile: badProfile,
            selectedDimensions: Set(QualityDimensionID.allCases),
            dimensionRows: [],
            reportedOverallScore: nil,
            evidenceCoveragePercent: 0.0,
            auditConfidencePercent: 0.0,
            features: [],
            reportedFeatureMaturityScore: nil,
            releaseGates: [],
            releaseReadiness: .unverified,
            nextBestActions: [],
            inspectedFilesCount: 2,
            modelExecutionFailed: false,
            isStaleForCurrentHead: false
        )
        #expect(!badWeightReport.isValid)
        #expect(badWeightReport.resultingState == .inconsistent)
        #expect(badWeightReport.violations.contains { $0.contains("150%") })

        // Direct validator check: Ready status with failed mandatory check + empty actions -> Inconsistent
        let direct = QualityScoringIntegrityValidator.validate(
            profile: VersionedProjectQualityProfile.builtInProfiles().first!,
            selectedDimensions: Set(QualityDimensionID.allCases),
            dimensionRows: [],
            reportedOverallScore: 98.0,
            evidenceCoveragePercent: 100.0,
            auditConfidencePercent: 90.0,
            features: [],
            reportedFeatureMaturityScore: nil,
            releaseGates: [
                QualityCheckDisplayItem(kind: .criticalFeatureMaturity, outcome: .failed, blocking: true, detail: "46 below M4", evidenceReference: "reg")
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
