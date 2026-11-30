import Foundation
import Testing
@testable import FleetCore

@Suite("Product Maturity, Behavioral Learning, Startup & Crash Resilience")
struct ProductMaturityAndResilienceTests {
    @Test func qualityDomainsSumTo100AndEvaluateTargets() {
        let totalWeight = ProductQualityDomainID.allCases.reduce(0) { $0 + $1.weightPercent }
        #expect(totalWeight == 100)

        let engine = ProductMaturityEngine()
        let report = engine.evaluateProductMaturity(projectPath: "\(URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path)")
        #expect(report.domainAssessments.count == 10)
        // Honesty: scores and coverage are bounded measurements, never fabricated targets.
        #expect((0.0...100.0).contains(report.overallProductQualityScore))
        #expect((0.0...100.0).contains(report.evidenceCoveragePercent))
        // Fleet's own feature records are declared, not verified, so none can claim M4+.
        #expect(report.m4OrHigherPercent == 0.0)
        #expect(report.meetsTargetAcceptanceCriteria == false)
        #expect(FileManager.default.fileExists(atPath: "\(URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path)/reports/product-maturity/latest/product-maturity-report.json"))
    }

    @Test func featureMaturityRegistryTracksAndFiltersM0ToM5() {
        let reg = FeatureMaturityRegistry()
        let all = reg.allFeatures()
        #expect(all.count >= 10)
        #expect(reg.filtered(minMaturity: .m5ProductionReady).allSatisfy { $0.maturity == .m5ProductionReady })
        let before = reg.allFeatures().first { $0.id == "FEAT-01-PROMPT-STUDIO" }?.usageFrequency ?? 0
        reg.recordUsage(featureID: "FEAT-01-PROMPT-STUDIO")
        let updated = reg.allFeatures().first { $0.id == "FEAT-01-PROMPT-STUDIO" }
        #expect(updated?.usageFrequency == before + 1)
    }

    @Test func behavioralLearningDefaultsToObserveOnlyAndRedactsSecrets() async {
        let store = UserBehavioralLearningStore(storage: FleetStorage.inMemoryOrFallback())
        let mode = await store.currentGovernanceMode()
        #expect(mode == .observeOnly)

        await store.record(UserBehaviorEvent(
            projectID: "/tmp/projA",
            eventType: "run",
            featureID: "FEAT-03-FLOW-ORCHESTRATION",
            metadata: ["api_token": "ghp_secret123", "model": "qwen3-coder-next"]
        ))
        await store.setGovernanceMode(.recommendImprovements)
        let snapA = await store.snapshot(forProjectID: "/tmp/projA")
        let snapB = await store.snapshot(forProjectID: "/tmp/projB")
        #expect(snapA.totalEventsRecorded == 1)
        #expect(snapB.totalEventsRecorded == 0)
        #expect(!snapA.recommendations.isEmpty)

        let exported = await store.exportJSON(forProjectID: "/tmp/projA")
        #expect(!exported.contains("ghp_secret123"))

        await store.deleteAll()
        let afterDelete = await store.snapshot(forProjectID: "/tmp/projA")
        #expect(afterDelete.totalEventsRecorded == 0)
    }

    @Test func startupDegradesGracefullyAndCrashSelfHealingBlocksUnverifiedMerge() async {
        let engine = StartupAndCrashResilienceEngine(storage: FleetStorage.inMemoryOrFallback())
        let health = await engine.evaluateStartup(
            persistentStorageOK: true,
            onlineHosts: 0,
            availableProviders: 2,
            interruptedSessions: 1
        )
        #expect(health.isDegradedMode == true)
        #expect(health.serviceWarnings.count == 1)

        let crash = await engine.recordCrashDiagnostic(
            appVersion: "1.5.0",
            commitSHA: "abc1234",
            reason: "SIGTRAP",
            stackTrace: "frame 0",
            workspace: "\(URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path)",
            runningOperations: ["op-1"],
            logs: ["token=ghp_12345"]
        )
        #expect(crash.sanitizedLogs.first?.contains("ghp_12345") == false)

        let unverifiedHeal = SelfHealingCycleRecord(
            crashID: crash.id,
            hypothesis: "Duplicate key",
            isolatedFixApplied: true,
            independentTestPassed: false
        )
        #expect(unverifiedHeal.approvedForMerge == false)
    }

    @Test func unifiedOperationsDiscoversLaunchProfileAndInspectsPreCommit() {
        let ops = UnifiedOperationsCoordinator()
        let profile = ops.discoverLaunchProfile(projectPath: "\(URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path)", buildSystem: .swiftPackage)
        #expect(profile.id == "macos-bundle")

        let pre = ops.inspectPreCommit(
            projectPath: "\(URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path)",
            branch: "main",
            dirtyFiles: ["README.md", "HANDOFF.md"]
        )
        #expect(pre.changedFiles == ["README.md"])
        #expect(pre.safeToCommit == true)
    }
}
