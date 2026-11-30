import Foundation
import Testing
@testable import FleetCore

@Suite("Diagnostic Report Truthfulness")
struct DiagnosticTruthfulnessTests {
    private func reviewRecord() -> ObjectiveRunRecord {
        var record = ObjectiveRunRecord(request: "Audit the code", kind: .codeReview)
        record.inspectedFiles = ["Sources/A.swift"]
        return record
    }

    private func node(_ id: String, status: String = "Done", assignedMachine: String = "unavailable",
                      assignedProvider: String = "unavailable", assignedRuntime: String = "unavailable",
                      actualMachine: String = "unavailable", actualProvider: String = "unavailable",
                      actualModel: String = "unavailable", actualRuntime: String = "unavailable") -> CanonicalNodeDiagnosticRecord {
        CanonicalNodeDiagnosticRecord(
            nodeID: id, runID: "run", projectID: "p", nodeType: id == "planner" ? .planner : .executor,
            role: id, title: id, assignedObjective: "work", status: status,
            assignedMachine: assignedMachine, assignedProvider: assignedProvider, assignedRuntime: assignedRuntime,
            actualMachine: actualMachine, actualProvider: actualProvider, actualModel: actualModel, actualRuntime: actualRuntime)
    }

    @Test("A deterministic review partition is not attributed to a model")
    func deterministicPlannerAttribution() throws {
        let live = node("planner", actualMachine: "host-a", actualProvider: "host-a", actualModel: "some-model", actualRuntime: "Ollama")
        let snap = CanonicalExecutionSnapshot.build(from: reviewRecord(), liveNodes: [live])
        let planner = try #require(snap.nodes.first)
        #expect(planner.actualModel == "deterministic_partition")
        #expect(planner.actualMachine == "control_plane")
        #expect(!snap.selectedModels.contains("some-model"))

        let item = DiagnosticWorkerDiagnosticItem(
            stageID: "planner", workerID: "some-model @ host-a", provider: "host-a", model: "some-model",
            capabilityClass: "inference_only_model", available: true, routingDecision: "primary",
            routingRationale: "Selected by WorkerPool", latencyMs: 5, tokensUsed: 0)
        let report = ExecutionDiagnosticReportEngine.buildReport(record: reviewRecord(), trigger: .manualUserRequest, workerDiagnostics: [item])
        let worker = try #require(report.modelAndResourceDiagnostics.workers.first)
        #expect(worker.model == "deterministic_partition")
        #expect(!report.versionIdentity.decisionModelSummary.contains("some-model"))
    }

    @Test("A missing start time is reported as not recorded")
    func missingStartTime() {
        let text = node("verifier").toMarkdown()
        #expect(text.contains("Start `not recorded`"))
        #expect(!text.contains("not_started"))
    }

    @Test("A planned cloud assignment keeps its own provider and runtime")
    func plannedCloudAssignment() throws {
        let live = node("w0", assignedMachine: "claude", assignedProvider: "host-b", assignedRuntime: "Ollama",
                        actualMachine: "host-b", actualProvider: "host-b", actualRuntime: "Ollama")
        let snap = CanonicalExecutionSnapshot.build(from: reviewRecord(), liveNodes: [live])
        let worker = try #require(snap.nodes.first)
        #expect(worker.assignedProvider == "claude")
        #expect(worker.assignedRuntime == "cloud service (claude)")
        #expect(worker.actualRuntime == "Ollama")
    }

    @Test("A failure without a message says so")
    func missingErrorMessage() {
        let live = node("w0", status: "Failed")
        let snap = CanonicalExecutionSnapshot.build(from: reviewRecord(), liveNodes: [live])
        let report = CompleteExecutionReportGenerator.generateFullReportMarkdown(snapshot: snap)
        #expect(report.contains("[w0] message not recorded"))
        #expect(report.contains("ERROR: message not recorded"))
    }

    @Test("Token totals state their scope and absent authority is not implied")
    func tokenScopeAndAuthority() {
        let record = reviewRecord()
        let full = CompleteExecutionReportGenerator.generateFullReportMarkdown(snapshot: CanonicalExecutionSnapshot.build(from: record))
        #expect(full.contains(DiagnosticTruthLabels.tokenScope))
        #expect(full.contains("**Wazir Decision ID**: not recorded (authority unverified)"))

        let diagnostic = ExecutionDiagnosticReportEngine.buildReport(record: record, trigger: .manualUserRequest)
        let text = diagnostic.toHumanReadableMarkdown()
        #expect(text.contains(DiagnosticTruthLabels.tokenScope))
        #expect(text.contains("not recorded (authority unverified)"))
        #expect(!text.contains("(Authoritative)"))
        #expect(diagnostic.wazirDecisionID == nil)
        #expect(diagnostic.wazirVersion == "unknown")
    }

    @Test("Recorded decision identifiers are reported")
    func recordedIdentifiers() {
        var record = reviewRecord()
        record.wazirLeaseID = "lease-123"
        record.deepseekSessionID = "session-456"
        let snap = CanonicalExecutionSnapshot.build(from: record)
        let full = CompleteExecutionReportGenerator.generateFullReportMarkdown(snapshot: snap, redactSecrets: false)
        #expect(full.contains("lease-123"))
        #expect(full.contains("session-456"))
    }

    @Test("The version comes from the bundle and is never invented")
    func versionSource() {
        #expect(FleetBuildInfo.value("CFBundleShortVersionString", in: ["CFBundleShortVersionString": "1.9.0"]) == "1.9.0")
        #expect(FleetBuildInfo.value("CFBundleShortVersionString", in: nil) == "unknown")
        #expect(CanonicalExecutionConfiguration().fleetVersion == FleetBuildInfo.version)
    }
}
