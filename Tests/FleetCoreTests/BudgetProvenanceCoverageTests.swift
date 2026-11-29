import Foundation
import Testing
@testable import FleetCore

@Suite("Budget provenance and source coverage")
struct BudgetProvenanceCoverageTests {
    private func inspected(_ path: String, lines: Int, sent: Int) -> InspectedFile {
        InspectedFile(path: path, lineCount: lines, byteCount: lines, sha256: "abc", excerpt: "", excerptLineCount: sent)
    }

    @Test func untouchedDefaultsAreCompiledDefaults() {
        let budget = ExecutionBudget()
        #expect(budget.provenance == BudgetConfigurationProvenance.systemDefault)
        #expect(budget.provenance(ofLimit: "maxFilesInspected") == BudgetConfigurationProvenance.systemDefault)
        #expect(budget.userSuppliedLimits.isEmpty)
    }

    @Test func userSuppliedLimitsAreLabelledPerLimit() {
        let budget = ExecutionBudget(maxIterations: 2, userSuppliedLimits: ["maxIterations"])
        #expect(budget.provenance == BudgetConfigurationProvenance.userExplicit)
        #expect(budget.provenance(ofLimit: "maxIterations") == BudgetConfigurationProvenance.userExplicit)
        #expect(budget.provenance(ofLimit: "maxBytesPerFile") == BudgetConfigurationProvenance.systemDefault)
        #expect(budget.maxIterations == 2)
        #expect(budget.maxBytesPerFile == 5_000)
    }

    @Test func oldDataDecodesWithoutInventingAProvenance() throws {
        let old = try JSONDecoder().decode(ExecutionBudget.self, from: Data(#"{"maxIterations":2}"#.utf8))
        #expect(old.maxIterations == 2)
        #expect(old.provenance == BudgetConfigurationProvenance.unmeasured)
        #expect(old.userSuppliedLimits.isEmpty)

        let labelled = try JSONDecoder().decode(ExecutionBudget.self, from: Data(#"{"provenance":"wazir_adaptive"}"#.utf8))
        #expect(labelled.provenance == BudgetConfigurationProvenance.wazirAdaptive)
    }

    @Test func provenanceSurvivesRoundTrip() throws {
        let budget = ExecutionBudget(maxFilesInspected: 24, userSuppliedLimits: ["maxFilesInspected"])
        let decoded = try JSONDecoder().decode(ExecutionBudget.self, from: JSONEncoder().encode(budget))
        #expect(decoded == budget)
    }

    @Test func coverageSeparatesReadTransmittedAndVerified() {
        let evidence = SourceEvidence(files: [inspected("a.swift", lines: 745, sent: 124),
                                              inspected("b.swift", lines: 10, sent: 10),
                                              inspected("c.swift", lines: 3, sent: 0)],
                                      candidateFileCount: 40, scope: [], commit: "abc")
        let coverage = evidence.coverageSummary()
        #expect(coverage.candidateFiles == 40)
        #expect(coverage.filesRead == 3)
        #expect(coverage.filesFullyTransmitted == 1)
        #expect(coverage.filesTruncated == 1)
        #expect(coverage.filesNotTransmitted == 1)
        #expect(coverage.linesTransmitted == 134)
        #expect(coverage.totalLinesRead == 758)
        #expect(coverage.filesVerified == nil)
        #expect(coverage.summaryLine.contains("verification not reported"))

        let verified = evidence.coverageSummary(verifiedPaths: ["b.swift", "not-read.swift"])
        #expect(verified.filesVerified == 1)
    }
}
