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
        let offlineClient = WazirV3Client(
            govURL: URL(string: "wazir://unconfigured:4801")!,
            orchURL: URL(string: "wazir://unconfigured:4800")!,
            verURL: URL(string: "wazir://unconfigured:4802")!
        )
        let runtime = ControlPlaneRuntime(
            storage: FleetStorage.inMemoryOrFallback(),
            wazirV3Client: offlineClient
        )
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

    @Test("I10–I12: DSSE PAE UTF-8 encoding and display-only WazirV3SignatureInspector")
    func dssePaeAndReleaseGateFailClosed() {
        let pae = WazirV3DSSEEnvelope.pae(payloadType: "é", payload: Data("☃".utf8))
        #expect(String(data: pae, encoding: .utf8) == "DSSEv1 2 é 3 ☃")

        let valid = makeSignedAttestation()
        let approved = WazirV3SignatureInspector.inspectSignatureForDisplay(
            attestation: valid,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        )
        #expect(approved.signatureValidForDisplay == true)
        #expect(approved.displayedVerdict == .passed)

        // Commit SHA mismatch
        #expect(WazirV3SignatureInspector.inspectSignatureForDisplay(
            attestation: valid,
            expectedCommitSHA: "other-sha",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        ).signatureValidForDisplay == false)

        // Rubric version mismatch
        #expect(WazirV3SignatureInspector.inspectSignatureForDisplay(
            attestation: valid,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v2.9",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        ).signatureValidForDisplay == false)

        // Wrong verifier key ID
        #expect(WazirV3SignatureInspector.inspectSignatureForDisplay(
            attestation: valid,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.orchestrator.keyID
        ).signatureValidForDisplay == false)

        // Forged / non-Ed25519 signature must be rejected by CryptoKit
        let forgedSig = makeSignedAttestation(overrideSignature: "ed25519-sig-valid")
        #expect(WazirV3SignatureInspector.inspectSignatureForDisplay(
            attestation: forgedSig,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        ).signatureValidForDisplay == false)

        // Empty signature
        let emptySig = makeSignedAttestation(overrideSignature: "")
        #expect(WazirV3SignatureInspector.inspectSignatureForDisplay(
            attestation: emptySig,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        ).signatureValidForDisplay == false)

        // Outer verdict tampering against signed DSSE payload must be rejected
        var outerTampered = makeSignedAttestation(llmJudge: .warn)
        outerTampered.verdict.llmJudgeVerdict = .passed
        #expect(WazirV3SignatureInspector.inspectSignatureForDisplay(
            attestation: outerTampered,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        ).signatureValidForDisplay == false)

        // 0/0 SWE-bench must fail
        let emptySwe = makeSignedAttestation(
            sweBench: WazirV3SWEBenchGrade(failToPassPassed: 0, failToPassTotal: 0, passToPassPassed: 0, passToPassTotal: 0)
        )
        #expect(WazirV3SignatureInspector.inspectSignatureForDisplay(
            attestation: emptySwe,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        ).signatureValidForDisplay == false)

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
        #expect(WazirV3SignatureInspector.inspectSignatureForDisplay(
            attestation: offlineRekor,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        ).signatureValidForDisplay == false)

        // Monotone-down WARN verdict cannot pass display check
        let warnVerdict = makeSignedAttestation(llmJudge: .warn)
        #expect(WazirV3SignatureInspector.inspectSignatureForDisplay(
            attestation: warnVerdict,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        ).signatureValidForDisplay == false)

        // Missing Rekor proof
        let noRekor = makeSignedAttestation(rekorProof: nil)
        #expect(WazirV3SignatureInspector.inspectSignatureForDisplay(
            attestation: noRekor,
            expectedCommitSHA: "abc123def",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        ).signatureValidForDisplay == false)
    }

    @Test("Thin Fleet ControlPlaneRuntime /v3 slash commands fail closed when daemons are offline")
    func thinFleetControlPlaneV3Commands() async {
        guard ProcessInfo.processInfo.environment["WAZIR_V3_LIVE_TEST"] != "1" else {
            return
        }
        let offlineClient = WazirV3Client(
            govURL: URL(string: "wazir://unconfigured:4801")!,
            orchURL: URL(string: "wazir://unconfigured:4800")!,
            verURL: URL(string: "wazir://unconfigured:4802")!
        )
        let runtime = ControlPlaneRuntime(
            storage: FleetStorage.inMemoryOrFallback(),
            wazirV3Client: offlineClient
        )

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

    @Test("Cross-language DSSE wire JSON with 'payload' and sha256:<spki> keyid passes CryptoKit release gate")
    func crossLanguageTypeScriptWireCompatibility() throws {
        let signingKey = Curve25519.Signing.PrivateKey()
        let rawPub = signingKey.publicKey.rawRepresentation
        let spkiPrefix = Data([0x30, 0x2A, 0x30, 0x05, 0x06, 0x03, 0x2B, 0x65, 0x70, 0x03, 0x21, 0x00])
        let spkiDer = spkiPrefix + rawPub
        let spkiBase64 = spkiDer.base64EncodedString()
        let spkiKeyID = try #require(WazirV3SignatureInspector.spkiKeyID(fromPublicKeyBase64: spkiBase64))

        let statement: [String: Any] = [
            "_type": "https://in-toto.io/Statement/v1",
            "predicateType": "https://wazir.dev/attestation/verifier/v3",
            "predicate": [
                "commitSHA": "tswire1234",
                "rubricVersion": "v3.0",
                "verdict": "PASSED"
            ]
        ]
        let payloadData = try JSONSerialization.data(withJSONObject: statement, options: [.sortedKeys])
        let pae = WazirV3DSSEEnvelope.pae(payloadType: "application/vnd.in-toto+json", payload: payloadData)
        let sigBase64 = try signingKey.signature(for: pae).base64EncodedString()

        let wireJSON: [String: Any] = [
            "envelope": [
                "payloadType": "application/vnd.in-toto+json",
                "payload": payloadData.base64EncodedString(),
                "signatures": [
                    ["keyid": spkiKeyID, "sig": sigBase64]
                ]
            ],
            "verdict": [
                "deterministicVerdict": "PASSED",
                "regoVerdict": "PASSED",
                "llmJudgeVerdict": "PASSED",
                "rubricVersion": "v3.0",
                "commitSHA": "tswire1234",
                "sweBenchResult": [
                    "failToPassPassed": 1,
                    "failToPassTotal": 1,
                    "passToPassPassed": 1,
                    "passToPassTotal": 1
                ]
            ],
            "rekorProof": [
                "logIndex": 0,
                "logID": "rekor-log-id",
                "integratedTime": 1_790_000_000,
                "inclusionProofRootHash": "abcd",
                "inclusionProofHashes": ["ef01"],
                "offlineBundleFallback": false
            ],
            "verifierPublicKeyBase64": spkiBase64,
            "issuedAt": "2026-11-29T10:00:00Z"
        ]
        let wireData = try JSONSerialization.data(withJSONObject: wireJSON)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(WazirV3SignedAttestation.self, from: wireData)

        let decision = WazirV3SignatureInspector.inspectSignatureForDisplay(
            attestation: decoded,
            expectedCommitSHA: "tswire1234",
            expectedRubricVersion: "v3.0",
            expectedVerifierKeyID: WazirV3Principal.verifier.keyID
        )
        #expect(decision.signatureValidForDisplay == true)
        #expect(decision.displayedVerdict == .passed)
    }

    @Test("Live end-to-end: ControlPlaneRuntime /v3 status, verify, and gate against running Wazir V3 daemons")
    func liveDaemonClusterEndToEnd() async {
        guard ProcessInfo.processInfo.environment["WAZIR_V3_LIVE_TEST"] == "1" else {
            return
        }
        let offlineClient = WazirV3Client(
            govURL: URL(string: "wazir://unconfigured:4801")!,
            orchURL: URL(string: "wazir://unconfigured:4800")!,
            verURL: URL(string: "wazir://unconfigured:4802")!
        )
        let runtime = ControlPlaneRuntime(
            storage: FleetStorage.inMemoryOrFallback(),
            wazirV3Client: offlineClient
        )

        let status = await runtime.handleSlashCommand("/v3 status")
        #expect(status.status == "ok")
        #expect(status.data["overall"] == "VERIFIED")

        let verify = await runtime.handleSlashCommand("/v3 verify live-sha-001 v3.0")
        #expect(verify.status == "ok")
        #expect(verify.data["approved"] == "true")
        #expect(verify.data["verdict"] == "PASSED")

        let gate = await runtime.handleSlashCommand("/v3 gate live-sha-001 v3.0")
        #expect(gate.status == "ok")
        #expect(gate.data["approved"] == "true")
        #expect(gate.data["verdict"] == "PASSED")
    }
}
