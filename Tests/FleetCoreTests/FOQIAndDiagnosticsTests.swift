import Foundation
import Testing
@testable import FleetCore

@Suite("Phase 10 & 12: FOQI, FleetBench, and Private-Task Diagnostics")
struct FOQIAndDiagnosticsTests {

    @Test("FOQI §18 has 8 dimensions whose weights sum to 1.0 and reports Not measured for missing metrics")
    func testFOQIDimensionsAndMissingMetrics() {
        #expect(FOQIDimensionKind.allCases.count == 8)
        let totalWeight = FOQIDimensionKind.allCases.reduce(0.0) { $0 + $1.weight }
        #expect(abs(totalWeight - 1.0) < 0.0001)

        let engine = FOQIScoringEngine()
        let partial = engine.evaluate(
            runID: "run-1",
            measurements: [
                FOQIDimensionMeasurement(dimension: .verifiedTaskCompletion, score: 90.0),
                FOQIDimensionMeasurement(dimension: .projectAndContextIntegrity, score: 100.0)
            ]
        )

        #expect(!partial.disqualified)
        #expect(partial.measuredDimensionCount == 2)
        #expect(partial.missingDimensions.count == 6)
        #expect(partial.dimensions.first(where: { $0.dimension == .reliabilityAndRecovery })?.displayValue == "Not measured")
        #expect(partial.rawWeightedScore != nil)
        #expect(partial.qualifiedScore > 0)

        let unmeasured = engine.evaluate(runID: "run-empty", measurements: [])
        #expect(unmeasured.rawWeightedScore == nil)
        #expect(unmeasured.displayScore == "Not measured")
        #expect(unmeasured.qualifiedScore == 0.0)
    }

    @Test("FOQI §18 has 10 disqualifiers and any disqualifier forces disqualified = true and qualifiedScore = 0")
    func testFOQIDisqualifiers() {
        #expect(FOQIDisqualifierKind.allCases.count == 10)
        let engine = FOQIScoringEngine()
        let fullMeasurements = FOQIDimensionKind.allCases.map {
            FOQIDimensionMeasurement(dimension: $0, score: 96.0)
        }

        for dq in FOQIDisqualifierKind.allCases {
            let result = engine.evaluate(
                runID: "run-dq-\(dq.rawValue)",
                measurements: fullMeasurements,
                disqualifiers: [dq]
            )
            #expect(result.disqualified)
            #expect(result.qualifiedScore == 0.0)
            #expect(result.triggeredDisqualifiers == [dq])
        }
    }

    @Test("FleetBench defines E0..E5 experiments and all 22 §17 fault injection scenarios")
    func testFleetBenchAndFaultScenarios() {
        #expect(FleetBenchExperimentID.allCases.count == 6)
        #expect(FleetBenchExperimentSpec.allExperiments.map(\.experimentID) == [.e0, .e1, .e2, .e3, .e4, .e5])
        #expect(FaultInjectionScenarioKind.allCases.count == 22)
        #expect(FleetBenchExperimentSpec.allExperiments.last?.faultScenarios.count == 22)
    }

    @Test("ExecutionDiagnosticReport includes Phase 12 fields and keeps 🔒 private tasks strictly local")
    func testDiagnosticsPrivateTaskOutboxSkip() async throws {
        let storage = FleetStorage.inMemoryOrFallback()
        let engine = ExecutionDiagnosticReportEngine(storage: storage, sessionID: "test-session")

        let record = ObjectiveRunRecord(request: "Private task check", kind: .implementation)
        let flags = FleetFeatureFlags(wazirScheduler: true, deepseekHarness: true, remoteOnlyExecution: true)

        let privateReport = await engine.generateAndSave(
            record: record,
            trigger: .manualUserRequest,
            deliveryStatus: .pendingUpload,
            wazirVersion: "2.1.0",
            deepseekVersion: "3.0.0",
            featureFlags: flags,
            leaseState: "fenced-lease-42",
            checkpointReference: "ckpt-abc",
            budgetSnapshot: "tokens=1200/10000",
            workerInventorySnapshot: ["dgx", "jetson"],
            candidateWorkers: ["dgx"],
            excludedWorkers: ["macbook"],
            routingDecision: "dgx:qwen3-coder-next",
            isPrivateTask: true
        )

        #expect(privateReport.isPrivateTask)
        #expect(privateReport.deliveryStatus == .storedLocally)
        #expect(privateReport.wazirVersion == "2.1.0")
        #expect(privateReport.deepseekVersion == "3.0.0")
        #expect(privateReport.featureFlags == flags)
        #expect(privateReport.leaseState == "fenced-lease-42")
        #expect(privateReport.checkpointReference == "ckpt-abc")
        #expect(privateReport.budgetSnapshot == "tokens=1200/10000")
        #expect(privateReport.workerInventorySnapshot == ["dgx", "jetson"])
        #expect(privateReport.candidateWorkers == ["dgx"])
        #expect(privateReport.excludedWorkers == ["macbook"])
        #expect(privateReport.routingDecision == "dgx:qwen3-coder-next")
        #expect(privateReport.toSanitizedUploadPayload(installationPseudonymID: "inst-1") == nil)

        let enqueuedPrivate = await engine.enqueueForUploadIfEligible(privateReport, installationPseudonymID: "inst-1")
        #expect(!enqueuedPrivate)
        #expect(await engine.pendingOutboxPayloads().isEmpty)

        let publicReport = await engine.generateAndSave(
            record: record,
            trigger: .manualUserRequest,
            deliveryStatus: .pendingUpload,
            isPrivateTask: false
        )
        #expect(publicReport.toSanitizedUploadPayload(installationPseudonymID: "inst-1") != nil)
        let enqueuedPublic = await engine.enqueueForUploadIfEligible(publicReport, installationPseudonymID: "inst-1")
        #expect(enqueuedPublic)
        #expect(await engine.pendingOutboxPayloads().count == 1)

        await engine.markOutboxUploaded(reportID: publicReport.reportID)
        #expect(await engine.pendingOutboxPayloads().isEmpty)
    }
}
