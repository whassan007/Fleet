import Foundation
import Testing
@testable import FleetCore

@Suite("Evidence Association & Transmitted Excerpt Verification Tests")
struct EvidenceAssociationTests {
    private func makeEvidence(
        path: String = "src/a/B.tsx",
        lineCount: Int = 200,
        excerptLineCount: Int = 120
    ) -> SourceEvidence {
        let file = InspectedFile(
            path: path,
            lineCount: lineCount,
            byteCount: 4096,
            sha256: "abc123def4567890",
            excerpt: "1| export function handleRefresh() {}",
            excerptLineCount: excerptLineCount
        )
        return SourceEvidence(
            files: [file],
            candidateFileCount: 1,
            scope: ["src"],
            commit: "12345678"
        )
    }

    @Test("Standalone citation paragraph after or before claim is associated, but never across a heading")
    func standaloneCitationParagraphAssociated() {
        let evidence = makeEvidence(path: "src/a/B.tsx", lineCount: 200, excerptLineCount: 120)

        let afterText = """
        The token refresh handler swallows network errors without notifying the caller.

        `src/a/B.tsx:116`
        """
        let afterResult = DeliverableVerifier.groundedFindingsWithCounts(afterText, evidence: evidence)
        #expect(afterResult.findings.count == 1)
        #expect(afterResult.findings.first?.file == "src/a/B.tsx")
        #expect(afterResult.findings.first?.line == 116)
        #expect(afterResult.findings.first?.summary.contains("token refresh handler") == true)

        let beforeText = """
        `src/a/B.tsx:42`

        The session cache never invalidates stale entries when logout fails midway.
        """
        let beforeResult = DeliverableVerifier.groundedFindingsWithCounts(beforeText, evidence: evidence)
        #expect(beforeResult.findings.count == 1)
        #expect(beforeResult.findings.first?.file == "src/a/B.tsx")
        #expect(beforeResult.findings.first?.line == 42)
        #expect(beforeResult.findings.first?.summary.contains("session cache") == true)

        let acrossHeadingText = """
        The token refresh handler swallows network errors without notifying the caller.

        ## Appendix

        `src/a/B.tsx:116`
        """
        let acrossHeadingResult = DeliverableVerifier.groundedFindingsWithCounts(acrossHeadingText, evidence: evidence)
        #expect(acrossHeadingResult.findings.isEmpty)
    }

    @Test("Citation outside transmitted excerptLineCount range is rejected as a grounded finding without being labeled fabricated")
    func citationOutsideTransmittedRangeRejected() {
        let evidence = makeEvidence(path: "src/a/B.tsx", lineCount: 200, excerptLineCount: 80)
        let profile = RepositoryProfile(
            path: "/tmp/fleet-evidence-test",
            name: "fleet-evidence-test",
            branch: "main",
            commit: "12345678",
            trackedFileCount: 1,
            languages: ["TypeScript": 1],
            technologies: ["typescript"],
            buildSystems: ["npm"],
            testCommands: ["npm test"],
            topLevelEntries: ["src"]
        )
        let contract = ObjectiveContract(
            originalRequest: "Review src/a/B.tsx for defects",
            kind: .codeReview,
            profile: profile,
            reviewScope: ["src"]
        )

        let deliverable = """
        The token refresh handler swallows network errors without notifying the caller.

        `src/a/B.tsx:116`
        """
        let extracted = DeliverableVerifier.groundedFindingsWithCounts(deliverable, evidence: evidence)
        #expect(extracted.findings.isEmpty)

        let verification = DeliverableVerifier.verify(
            deliverable,
            VerificationInputs(contract: contract, profile: profile, evidence: evidence)
        )
        #expect(verification.verifiedFindings.isEmpty)
        #expect(verification.fabricatedReferences.isEmpty)
        #expect(!verification.violations.contains { $0.gate == .fabricatedSourceReferences })
    }

    @Test("Coverage statement is never turned into a finding")
    func coverageStatementNotAFinding() {
        let evidence = makeEvidence(path: "src/a/B.tsx", lineCount: 200, excerptLineCount: 120)

        let directCoverage = """
        Reviewed: `src/a/B.tsx:10` — verified authentication and token refresh flow.
        """
        #expect(DeliverableVerifier.groundedFindingsWithCounts(directCoverage, evidence: evidence).findings.isEmpty)

        let coverageWithStandaloneCitation = """
        Reviewed: authentication and session lifecycle modules across the codebase.

        `src/a/B.tsx:10`
        """
        #expect(DeliverableVerifier.groundedFindingsWithCounts(coverageWithStandaloneCitation, evidence: evidence).findings.isEmpty)

        let claimFollowedByCoverage = """
        The token refresh handler swallows network errors without notifying the caller.
        Reviewed: `src/a/B.tsx:10`
        """
        #expect(DeliverableVerifier.groundedFindingsWithCounts(claimFollowedByCoverage, evidence: evidence).findings.isEmpty)
    }

    @Test("Two findings do not steal each other's citation")
    func twoFindingsDoNotStealEachOthersCitation() {
        let fileB = InspectedFile(
            path: "src/a/B.tsx",
            lineCount: 200,
            byteCount: 4096,
            sha256: "abc123def4567890",
            excerpt: "1| export function handleRefresh() {}",
            excerptLineCount: 120
        )
        let fileC = InspectedFile(
            path: "src/a/C.tsx",
            lineCount: 200,
            byteCount: 4096,
            sha256: "fedcba9876543210",
            excerpt: "1| export function clearSession() {}",
            excerptLineCount: 120
        )
        let evidence = SourceEvidence(
            files: [fileB, fileC],
            candidateFileCount: 2,
            scope: ["src"],
            commit: "12345678"
        )

        let leadingCitationsText = """
        `src/a/B.tsx:24`
        The token refresh handler swallows network errors without notifying the caller.

        `src/a/C.tsx:58`
        The session cache never invalidates stale entries when logout fails midway.
        """
        let leadingResult = DeliverableVerifier.groundedFindingsWithCounts(leadingCitationsText, evidence: evidence)
        #expect(leadingResult.findings.count == 2)
        #expect(leadingResult.findings[0].file == "src/a/B.tsx")
        #expect(leadingResult.findings[0].line == 24)
        #expect(leadingResult.findings[0].summary.contains("token refresh handler"))
        #expect(leadingResult.findings[1].file == "src/a/C.tsx")
        #expect(leadingResult.findings[1].line == 58)
        #expect(leadingResult.findings[1].summary.contains("session cache"))

        let ungroundedPlusGroundedText = """
        The token refresh handler swallows network errors without notifying the caller.
        `src/a/B.tsx:24`

        The session cache never invalidates stale entries when logout fails midway.
        """
        let singleResult = DeliverableVerifier.groundedFindingsWithCounts(ungroundedPlusGroundedText, evidence: evidence)
        #expect(singleResult.findings.count == 1)
        #expect(singleResult.findings[0].file == "src/a/B.tsx")
        #expect(singleResult.findings[0].line == 24)
        #expect(singleResult.findings[0].summary.contains("token refresh handler"))

        let ungroundedFirstThenLeadingCitationSecond = """
        The token refresh handler swallows network errors without notifying the caller.

        `src/a/C.tsx:58`
        The session cache never invalidates stale entries when logout fails midway.
        """
        let secondOnlyResult = DeliverableVerifier.groundedFindingsWithCounts(ungroundedFirstThenLeadingCitationSecond, evidence: evidence)
        #expect(secondOnlyResult.findings.count == 1)
        #expect(secondOnlyResult.findings[0].file == "src/a/C.tsx")
        #expect(secondOnlyResult.findings[0].line == 58)
        #expect(secondOnlyResult.findings[0].summary.contains("session cache"))
    }
}
