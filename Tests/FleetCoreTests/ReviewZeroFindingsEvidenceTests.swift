import Foundation
import Testing
@testable import FleetCore

/// Run 3582B061: reviewers said "No defects found" (one listed its checked files), the synthesizer
/// collapsed that to a bare "No defects found.", and the `no_execution_evidence` gate failed the run.
@Suite("Code review zero-findings evidence survives workers and synthesis")
struct ReviewZeroFindingsEvidenceTests {
    static let request = "Perform a code review of Lorecraft"
    static let correctionMarker = "did not name any of the files"
    static let coveredClean = """
    No defects found.
    - src/auth.ts: checked token comparison and return paths; no defects
    - src/util.ts: checked clamp bounds; no defects
    - packages/core/src/index.ts: checked exports and id construction; no defects
    """

    private static func file(_ path: String) -> InspectedFile {
        InspectedFile(path: path, lineCount: 3, byteCount: 10, sha256: "x", excerpt: "x", excerptLineCount: 3)
    }

    @Test("A reply naming a batch file counts as coverage, case-insensitively")
    func namesAnyFile() {
        let files = [Self.file("src/Auth.ts"), Self.file("src/util.ts")]
        #expect(ReviewCoverage.namesAnyFile("- src/auth.ts:3 compares with ==", files: files))
        #expect(ReviewCoverage.namesAnyFile("No defects found in SRC/UTIL.TS", files: files))
        #expect(!ReviewCoverage.namesAnyFile("No defects found", files: files))
        #expect(!ReviewCoverage.namesAnyFile("anything", files: [Self.file("")]))
    }

    @Test("The coverage correction lists the worker's own files and asks for per-file results")
    func coverageCorrectionPrompt() {
        let msg = ObjectivePrompts.workerCoverageCorrection(files: [Self.file("src/auth.ts")])
        #expect(msg.role == "user")
        #expect(msg.content.contains(Self.correctionMarker))
        #expect(msg.content.contains("- src/auth.ts (valid lines: 1..3)"))
    }

    @Test("A bare 'No defects found' worker is asked once for coverage, and a bare synthesis falls back to the reviewers' merge")
    func bareWorkerAndBareSynthesisRecover() async throws {
        let repo = try await IntegrityFixtures.lorecraft()
        let fleet = ScriptedFleet { r, _ in
            switch r.role {
            case .critic:
                return ScriptedFleet.ok(IntegrityFixtures.critic("COMPLETE"), model: "critic-model")
            case .synthesizer:
                return ScriptedFleet.ok("No defects found.")
            case .worker:
                let corrected = r.messages.last?.content.contains(Self.correctionMarker) == true
                return ScriptedFleet.ok(corrected ? Self.coveredClean : "No defects found")
            case .planner:
                return ScriptedFleet.ok("x")
            }
        }
        let r = await ObjectiveLoopRunner.run(.init(request: Self.request, requestedPath: repo), executor: fleet.executor)

        let workerRequests = await fleet.requests.filter { $0.role == .worker }
        let corrections = workerRequests.filter { $0.messages.last?.content.contains(Self.correctionMarker) == true }
        #expect(!corrections.isEmpty)
        let firstDispatches = Set(workerRequests.map(\.stageID))
        #expect(corrections.count == firstDispatches.count) // exactly one coverage retry per reviewer

        #expect(r.outcome == .completed)
        #expect(r.latest?.verification.justifiedZeroFindings == true)
        #expect(r.latest?.verification.violations.isEmpty == true)
        #expect(r.finalDeliverable?.contains("src/auth.ts") == true)
    }

    @Test("Reviewers that never name a file still fail the gate: the gate is not weakened")
    func persistentlyBareReviewStillFails() async throws {
        let repo = try await IntegrityFixtures.lorecraft()
        let fleet = ScriptedFleet { r, _ in
            switch r.role {
            case .critic: return ScriptedFleet.ok(IntegrityFixtures.critic("COMPLETE"), model: "critic-model")
            default: return ScriptedFleet.ok("No defects found")
            }
        }
        let r = await ObjectiveLoopRunner.run(.init(request: Self.request, requestedPath: repo), executor: fleet.executor)
        #expect(r.outcome != .completed)
        #expect(r.finalDeliverable == nil)
        #expect(r.latest?.verification.justifiedZeroFindings == false)
        #expect(r.latest?.verification.violations.contains { $0.gate == .noExecutionEvidence } == true)
    }

    @Test("A synthesis that already passes the gate is kept, not replaced by the merge")
    func passingSynthesisIsKept() async throws {
        let repo = try await IntegrityFixtures.lorecraft()
        let synthesis = "No defects found. I checked src/auth.ts, src/util.ts and packages/core/src/index.ts line by line."
        let fleet = ScriptedFleet { r, _ in
            switch r.role {
            case .critic: return ScriptedFleet.ok(IntegrityFixtures.critic("COMPLETE"), model: "critic-model")
            case .synthesizer: return ScriptedFleet.ok(synthesis)
            default: return ScriptedFleet.ok(Self.coveredClean)
            }
        }
        let r = await ObjectiveLoopRunner.run(.init(request: Self.request, requestedPath: repo), executor: fleet.executor)
        #expect(r.outcome == .completed)
        #expect(r.finalDeliverable == synthesis)
        let corrections = await fleet.requests.filter { $0.messages.last?.content.contains(Self.correctionMarker) == true }
        #expect(corrections.isEmpty)
    }
}
