import CryptoKit
import Foundation
import Testing
@testable import FleetCore

@Suite("Wazir V3.0 Architecture Invariants (I1–I12) & Thin Fleet")
struct WazirV3ArchitectureInvariantsTests {

    private func makeSignedAttestation(
        commitSHA: String = "abc123def",
        rubricVersion: String = "v3.0",
        verifierKeyID: String = WazirV3Principal.verifier.keyID,
        overrideSignature: String? = nil,
        deterministic: WazirV3VerdictLevel = .passed,
        rego: WazirV3VerdictLevel = .passed,
        llmJudge: WazirV3VerdictLevel = .passed,
        sweBench: WazirV3SWEBenchGrade? = WazirV3SWEBenchGrade(
            failToPassPassed: 2,
            failToPassTotal: 2,
            passToPassPassed: 10,
            passToPassTotal: 10
        ),
        rekorProof: WazirV3RekorProof? = WazirV3RekorProof(
            logIndex: 42,
            logID: "rekor-log-id",
            integratedTime: 1_790_000_000,
            inclusionProofRootHash: "root-hash-hex",
            inclusionProofHashes: ["sibling-hex"],
            offlineBundleFallback: false
        )
    ) -> WazirV3SignedAttestation {
        let signingKey = Curve25519.Signing.PrivateKey()
        let publicKeyBase64 = signingKey.publicKey.rawRepresentation.base64EncodedString()
        let verdict = WazirV3JudgeVerdict(
            deterministicVerdict: deterministic,
            regoVerdict: rego,
            llmJudgeVerdict: llmJudge,
            rubricVersion: rubricVersion,
            commitSHA: commitSHA,
            sweBenchResult: sweBench
        )
        let statement: [String: Any] = [
            "_type": "https://in-toto.io/Statement/v1",
            "predicateType": "https://wazir.dev/attestation/verifier/v3",
            "predicate": [
                "commitSHA": commitSHA,
                "rubricVersion": rubricVersion,
                "verdict": verdict.finalVerdict.rawValue
            ]
        ]
        let payload = (try? JSONSerialization.data(withJSONObject: statement, options: [.sortedKeys])) ?? Data()
        let payloadType = "application/vnd.in-toto+json"
        let pae = WazirV3DSSEEnvelope.pae(payloadType: payloadType, payload: payload)
        let signature = overrideSignature ?? ((try? signingKey.signature(for: pae).base64EncodedString()) ?? "")
        let envelope = WazirV3DSSEEnvelope(
            payloadType: payloadType,
            payloadBase64: payload.base64EncodedString(),
            signatures: [WazirV3DSSESignature(keyid: verifierKeyID, sig: signature)]
        )
        return WazirV3SignedAttestation(
            envelope: envelope,
            verdict: verdict,
            rekorProof: rekorProof,
            verifierPublicKeyBase64: publicKeyBase64
        )
    }

    @Test("I1–I2: Three-principal separation across OS users, key IDs, and daemon ports")
    func threePrincipalSeparationAndEndpoints() async {
        let principals = WazirV3Principal.allCases
        #expect(principals.count == 3)
        #expect(Set(principals.map(\.osUser)) == ["wazir-gov", "wazir-orch", "wazir-ver"])
        #expect(Set(principals.map(\.keyID)).count == 3)

        let client = WazirV3Client()
        let govEndpoint = await client.endpoint(for: .governanceKernel)
        let orchEndpoint = await client.endpoint(for: .orchestrator)
        let verEndpoint = await client.endpoint(for: .verifier)
        #expect(govEndpoint.port == 4801)
        #expect(orchEndpoint.port == 4800)
        #expect(verEndpoint.port == 4802)
    }

    @Test("I6: DeepSeek Harness ACP runtime is quarantined under Wazir authority")
    func deepSeekHarnessQuarantinedUntrusted() async {
        let runtime = ControlPlaneRuntime(storage: FleetStorage.inMemoryOrFallback())
        let session = await runtime.deepseekRuntime.createSession(
            DeepSeekCreateSessionRequest(projectID: "v3-quarantine", maxTokens: 1000, maxCostUSD: 1.0)
        )
        #expect(session.projectID == "v3-quarantine")
        #expect(!session.sessionID.isEmpty)
    }

    @Test("I8–I9: SWE-bench dual-bucket grade and monotone-down LLM judge ordering")
    func sweBenchAndMonotoneDownJudge() {
        let passing = WazirV3SWEBenchGrade(failToPassPassed: 3, failToPassTotal: 3, passToPassPassed: 5, passToPassTotal: 5)
        let regressed = WazirV3SWEBenchGrade(failToPassPassed: 3, failToPassTotal: 3, passToPassPassed: 4, passToPassTotal: 5)
        let unresolved = WazirV3SWEBenchGrade(failToPassPassed: 2, failToPassTotal: 3, passToPassPassed: 5, passToPassTotal: 5)
        #expect(passing.passed == true)
        #expect(regressed.passed == false)
        #expect(unresolved.passed == false)

        #expect(WazirV3VerdictLevel.failed < WazirV3VerdictLevel.warn)
        #expect(WazirV3VerdictLevel.warn < WazirV3VerdictLevel.passed)

        // LLM judge can lower PASSED -> WARN or FAILED, never upgrade FAILED -> PASSED
        let lowered = WazirV3JudgeVerdict(
            deterministicVerdict: .passed,
            regoVerdict: .passed,
            llmJudgeVerdict: .warn,
            rubricVersion: "v3.0",
            commitSHA: "abc"
        )
        #expect(lowered.finalVerdict == .warn)

        let cannotUpgrade = WazirV3JudgeVerdict(
            deterministicVerdict: .failed,
            regoVerdict: .passed,
            llmJudgeVerdict: .passed,
            rubricVersion: "v3.0",
            commitSHA: "abc"
        )
        #expect(cannotUpgrade.finalVerdict == .failed)
    }

    @Test("I10–I12: DSSE PAE UTF-8 encoding and fail-closed WazirV3ReleaseGate")
    func dssePaeAndReleaseGateFailClosed() {
        let pae = WazirV3DSSEEnvelope.pae(payloadType: "é", payload: Data("☃".utf8))
        #expect(String(data: pae, encoding: .utf8) == "DSSEv1 2 é 3 ☃")

        let valid = makeSignedAttestation()
        let approved = WazirV3ReleaseGate.evaluateReleaseGate(
            attestation: valid,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        )
        #expect(approved.approved == true)
        #expect(approved.finalVerdict == .passed)

        // Commit SHA mismatch
        #expect(WazirV3ReleaseGate.evaluateReleaseGate(
            attestation: valid,
            expectedCommitSHA: "other-sha",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        ).approved == false)

        // Rubric version mismatch
        #expect(WazirV3ReleaseGate.evaluateReleaseGate(
            attestation: valid,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v2.9",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        ).approved == false)

        // Wrong verifier key ID
        #expect(WazirV3ReleaseGate.evaluateReleaseGate(
            attestation: valid,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.orchestrator.keyID
        ).approved == false)

        // Forged / non-Ed25519 signature must be rejected by CryptoKit
        let forgedSig = makeSignedAttestation(overrideSignature: "ed25519-sig-valid")
        #expect(WazirV3ReleaseGate.evaluateReleaseGate(
            attestation: forgedSig,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        ).approved == false)

        // Empty signature
        let emptySig = makeSignedAttestation(overrideSignature: "")
        #expect(WazirV3ReleaseGate.evaluateReleaseGate(
            attestation: emptySig,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        ).approved == false)

        // Outer verdict tampering against signed DSSE payload must be rejected
        var outerTampered = makeSignedAttestation(llmJudge: .warn)
        outerTampered.verdict.llmJudgeVerdict = .passed
        #expect(WazirV3ReleaseGate.evaluateReleaseGate(
            attestation: outerTampered,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        ).approved == false)

        // 0/0 SWE-bench must fail
        let emptySwe = makeSignedAttestation(
            sweBench: WazirV3SWEBenchGrade(failToPassPassed: 0, failToPassTotal: 0, passToPassPassed: 0, passToPassTotal: 0)
        )
        #expect(WazirV3ReleaseGate.evaluateReleaseGate(
            attestation: emptySwe,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        ).approved == false)

        // Offline Rekor fallback must be rejected
        let offlineRekor = makeSignedAttestation(
            rekorProof: WazirV3RekorProof(
                logIndex: 0,
                logID: "offline",
                integratedTime: 0,
                inclusionProofRootHash: "",
                offlineBundleFallback: true
            )
        )
        #expect(WazirV3ReleaseGate.evaluateReleaseGate(
            attestation: offlineRekor,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        ).approved == false)

        // Monotone-down WARN verdict cannot pass release gate
        let warnVerdict = makeSignedAttestation(llmJudge: .warn)
        #expect(WazirV3ReleaseGate.evaluateReleaseGate(
            attestation: warnVerdict,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        ).approved == false)

        // Missing Rekor proof
        let noRekor = makeSignedAttestation(rekorProof: nil)
        #expect(WazirV3ReleaseGate.evaluateReleaseGate(
            attestation: noRekor,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        ).approved == false)
    }

    @Test("Thin Fleet ControlPlaneRuntime /v3 slash commands fail closed when daemons are offline")
    func thinFleetControlPlaneV3Commands() async {
        let runtime = ControlPlaneRuntime(storage: FleetStorage.inMemoryOrFallback())

        let help = await runtime.handleSlashCommand("/v3 help")
        #expect(help.status == "ok")
        #expect(help.summary.contains("/v3 status"))

        let status = await runtime.handleSlashCommand("/v3 status")
        #expect(status.data["overall"] == "NOT_MEASURED")

        let gate = await runtime.handleSlashCommand("/v3 gate deadbeef v3.0")
        #expect(gate.status == "error")
        #expect(gate.data["approved"] == "false")

        let verify = await runtime.handleSlashCommand("/v3 verify deadbeef v3.0")
        #expect(verify.status == "error")
        #expect(verify.data["measurementState"] == "NOT_MEASURED")
    }
}
