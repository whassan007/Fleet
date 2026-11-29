import Testing
@testable import FleetCore

struct ReviewRegressionTests {
    @Test func onlyHardGateStatesBlock() {
        for soft in ["Claude is stale", "ollama on x is degraded", "y is unknown"] {
            #expect(!HealthAwareScheduler.isBlockingGateRejection(soft), "\(soft)")
        }
        for hard in ["x is offline", "x is sign-in required", "x is rate limited", "circuit open on x",
                     "x is saturated (2/2)", "x is restricted to other projects"] {
            #expect(HealthAwareScheduler.isBlockingGateRejection(hard), "\(hard)")
        }
    }

    @Test func introductionDoesNotTakeTheFirstCitation() {
        let file = InspectedFile(path: "src/a.ts", lineCount: 50, byteCount: 100, sha256: "a", excerpt: "x", excerptLineCount: 50)
        let other = InspectedFile(path: "src/b.ts", lineCount: 50, byteCount: 100, sha256: "b", excerpt: "x", excerptLineCount: 50)
        let evidence = SourceEvidence(files: [file, other], candidateFileCount: 2, scope: ["src"], commit: "1234567")
        let text = """
        I found the following problems during review:
        `src/a.ts:10`
        Missing null check crashes the whole server.
        `src/b.ts:20`
        Unbounded cache grows memory without any limit.
        """
        let found = DeliverableVerifier.groundedFindingsWithCounts(text, evidence: evidence).findings
        #expect(found.first { $0.file == "src/a.ts" }?.summary.contains("Missing null check") == true)
        #expect(!found.contains { $0.summary.hasPrefix("I found") })
    }
}
