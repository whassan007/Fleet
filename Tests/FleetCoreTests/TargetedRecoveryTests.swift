import Foundation
import Testing
@testable import FleetCore

/// Bounded recovery after a quarantined deliverable re-runs only the subtasks that need it.
/// Every scenario forces recovery with a synthesizer that cites a file which does not exist.
@Suite("Targeted bounded recovery")
struct TargetedRecoveryTests {
    static let files = ["src/alpha.ts", "lib/beta.ts", "app/gamma.ts"]

    static func finding(_ path: String) -> String {
        "- \(path):1 exports a constant without validating the accepted input range."
    }

    static let groundedDraft = "## Findings\n" + files.map(finding).joined(separator: "\n")

    /// The inspected file a worker was asked to review (one per batch with three files).
    static func reviewedFile(_ r: ObjectiveStageRequest) -> String {
        let prompt = r.messages.map(\.content).joined(separator: "\n")
        return files.first { prompt.contains("=== FILE \($0) ") } ?? "unknown"
    }

    /// The first iteration (initial synthesis and its in-stage correction) cites a missing file.
    static func fleet(worker: @escaping @Sendable (ObjectiveStageRequest, String) -> ObjectiveStageResult) -> ScriptedFleet {
        ScriptedFleet { r, n in
            switch r.role {
            case .worker: return worker(r, reviewedFile(r))
            case .synthesizer:
                return ScriptedFleet.ok(n < 2 ? "- src/ghost.ts:1 leaks a handle on every failed request." : groundedDraft)
            case .critic: return ScriptedFleet.ok(IntegrityFixtures.critic("COMPLETE"))
            case .planner: return ScriptedFleet.ok("Plan")
            }
        }
    }

    static func run(_ fleet: ScriptedFleet) async throws -> ObjectiveRunRecord {
        let repo = try await IntegrityFixtures.makeRepo("targeted-recovery", files: [
            "src/alpha.ts": "export const alpha = 1\n",
            "lib/beta.ts": "export const beta = 2\n",
            "app/gamma.ts": "export const gamma = 3\n",
        ])
        defer { try? FileManager.default.removeItem(atPath: repo) }
        let head = try await ProcessRunner.capture("/usr/bin/git", ["-C", repo, "rev-parse", "--short=8", "HEAD"], timeout: 20)
        let commit = head.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        // Bounded recovery only runs when workers are assigned.
        let worker = WorkerCapabilityDescriptor.classify(
            hostID: "dgx", providerKind: "codex", modelID: "gpt-6-astra", hasLocalCLIExecutable: true,
            synchronizedRepoPath: repo, synchronizedCommitSHA: commit, deepSeekAdapterEnabled: true,
            operatingSystem: "macOS"
        )
        let config = ObjectiveRunConfiguration(
            request: "Do a code review of the repository",
            requestedPath: repo,
            registeredProjects: [repo],
            expectedRepositoryPath: repo,
            assignedWorkers: [worker],
            budget: ExecutionBudget(maxIterations: 4, maxRecoveryAttempts: 2)
        )
        return await ObjectiveLoopRunner.run(config, executor: fleet.executor)
    }

    static func workerCalls(_ fleet: ScriptedFleet) async -> [String: Int] {
        var counts: [String: Int] = [:]
        for r in await fleet.requests where r.role == .worker { counts[r.stageID, default: 0] += 1 }
        return counts
    }

    static func rerunFile(_ fleet: ScriptedFleet) async -> String? {
        await fleet.requests.first { $0.stageID == "w3" }.map(reviewedFile)
    }

    @Test func allValidWorkersAreReusedAndOnlySynthesisRepeats() async throws {
        let fleet = Self.fleet { _, path in ScriptedFleet.ok(Self.finding(path)) }
        let record = try await Self.run(fleet)

        #expect(record.recoveryAttempts == 1)
        #expect(record.boundedRecoveryRecords.count == 1)
        #expect(record.outcome == .completed)
        let calls = await Self.workerCalls(fleet)
        #expect(calls == ["w0": 1, "w1": 1, "w2": 1])
        #expect(await fleet.count(.synthesizer) == 3)
        #expect(record.recoveryLog.contains { $0.contains("reused 3 subtask(s)") && $0.contains("re-running 0: none") })
    }

    @Test func onlyTheFailedSubtaskIsRerun() async throws {
        let fleet = Self.fleet { r, path in
            if path == "lib/beta.ts" && r.stageID != "w3" { return .failed("model crashed") }
            return ScriptedFleet.ok(Self.finding(path))
        }
        let record = try await Self.run(fleet)

        #expect(record.recoveryAttempts == 1)
        #expect(record.outcome == .completed)
        let calls = await Self.workerCalls(fleet)
        #expect(calls == ["w0": 1, "w1": 1, "w2": 1, "w3": 1])
        #expect(await Self.rerunFile(fleet) == "lib/beta.ts")
        #expect(record.recoveryLog.contains { $0.contains("reused 2 subtask(s)") && $0.contains("re-running 1:") })
    }

    @Test func aSubtaskThatReturnedNothingIsRerun() async throws {
        let fleet = Self.fleet { r, path in
            if path == "app/gamma.ts" && r.stageID != "w3" { return ScriptedFleet.ok("  \n") }
            return ScriptedFleet.ok(Self.finding(path))
        }
        let record = try await Self.run(fleet)

        #expect(record.recoveryAttempts == 1)
        let calls = await Self.workerCalls(fleet)
        #expect(calls == ["w0": 1, "w1": 1, "w2": 1, "w3": 1])
        #expect(await Self.rerunFile(fleet) == "app/gamma.ts")
    }

    @Test func aSubtaskThatKeptCitingInvalidReferencesIsRerun() async throws {
        let fleet = Self.fleet { r, path in
            if path == "lib/beta.ts" && r.stageID != "w3" {
                return ScriptedFleet.ok(Self.finding(path) + "\n- lib/missing.ts:4 swallows every thrown error silently.")
            }
            return ScriptedFleet.ok(Self.finding(path))
        }
        let record = try await Self.run(fleet)

        #expect(record.recoveryAttempts == 1)
        #expect(record.outcome == .completed)
        let calls = await Self.workerCalls(fleet)
        #expect(calls["w3"] == 1)
        #expect(calls.count == 4)
        // One dispatch plus one in-stage reference correction for the offending subtask only.
        #expect(calls.values.reduce(0, +) == 5)
        #expect(await Self.rerunFile(fleet) == "lib/beta.ts")
    }

    @Test func reuseStillTerminatesWhenSynthesisNeverImproves() async throws {
        let fleet = ScriptedFleet { r, n in
            switch r.role {
            case .worker: return ScriptedFleet.ok(Self.finding(Self.reviewedFile(r)))
            case .synthesizer: return ScriptedFleet.ok("- src/ghost\(n).ts:1 leaks a handle on every failed request.")
            case .critic: return ScriptedFleet.ok(IntegrityFixtures.critic("COMPLETE"))
            case .planner: return ScriptedFleet.ok("Plan")
            }
        }
        let record = try await Self.run(fleet)

        #expect(record.outcome == .invalid)
        #expect(record.recoveryAttempts == 2)
        #expect(record.mandatoryLifecycleMachine.currentStage == .escalated)
        let calls = await Self.workerCalls(fleet)
        #expect(calls == ["w0": 1, "w1": 1, "w2": 1])
    }
}
