import CryptoKit
import Foundation

// MARK: - Wazir V3.0 Principals

/// Security principals separating governance, orchestration, and verification in Wazir V3.0.
public enum WazirV3Principal: String, Codable, Sendable, CaseIterable, Equatable, Hashable {
    case governanceKernel = "wazir-gov"
    case orchestrator = "wazir-orch"
    case verifier = "wazir-ver"

    /// OS-level service user identity for privilege separation.
    public var osUser: String {
        rawValue
    }

    /// Canonical signing key identifier for DSSE envelope verification.
    public var keyID: String {
        switch self {
        case .governanceKernel:
            return "wazir-v3-gov-key"
        case .orchestrator:
            return "wazir-v3-orch-key"
        case .verifier:
            return "wazir-v3-ver-key"
        }
    }

    /// Human-readable control-plane role description.
    public var role: String {
        switch self {
        case .governanceKernel:
            return "Governance Kernel"
        case .orchestrator:
            return "Orchestrator"
        case .verifier:
            return "Independent Verifier"
        }
    }
}

// MARK: - DSSE Envelope & Pre-Authentication Encoding

/// Single signature entry inside a Dead Simple Signing Envelope (DSSE).
public struct WazirV3DSSESignature: Codable, Sendable, Equatable, Hashable {
    public var keyid: String
    public var sig: String

    public init(keyid: String, sig: String) {
        self.keyid = keyid
        self.sig = sig
    }
}

/// DSSEv1 signed payload envelope for Wazir V3.0 attestations.
/// Accepts either `"payloadBase64"` or standard DSSE `"payload"` when decoding JSON.
public struct WazirV3DSSEEnvelope: Codable, Sendable, Equatable, Hashable {
    public var payloadType: String
    public var payloadBase64: String
    public var signatures: [WazirV3DSSESignature]

    private enum CodingKeys: String, CodingKey {
        case payloadType
        case payloadBase64
        case payload
        case signatures
    }

    public init(
        payloadType: String,
        payloadBase64: String,
        signatures: [WazirV3DSSESignature] = []
    ) {
        self.payloadType = payloadType
        self.payloadBase64 = payloadBase64
        self.signatures = signatures
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.payloadType = try container.decode(String.self, forKey: .payloadType)
        if let b64 = try container.decodeIfPresent(String.self, forKey: .payloadBase64), !b64.isEmpty {
            self.payloadBase64 = b64
        } else {
            self.payloadBase64 = try container.decode(String.self, forKey: .payload)
        }
        self.signatures = try container.decodeIfPresent([WazirV3DSSESignature].self, forKey: .signatures) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(payloadType, forKey: .payloadType)
        try container.encode(payloadBase64, forKey: .payloadBase64)
        try container.encode(signatures, forKey: .signatures)
    }

    /// Computes DSSEv1 Pre-Authentication Encoding (PAE):
    /// `"DSSEv1" SP len(type) SP type SP len(body) SP body`.
    public static func pae(payloadType: String, payload: Data) -> Data {
        let typeBytes = Data(payloadType.utf8)
        let header = "DSSEv1 \(typeBytes.count) "
        var encoded = Data(header.utf8)
        encoded.append(typeBytes)
        encoded.append(contentsOf: " \(payload.count) ".utf8)
        encoded.append(payload)
        return encoded
    }

    /// Decodes `payloadBase64` and returns its DSSEv1 PAE bytes, or `nil` if invalid base64.
    public func decodedPAE() -> Data? {
        guard let payloadData = Data(base64Encoded: payloadBase64) else {
            return nil
        }
        return Self.pae(payloadType: payloadType, payload: payloadData)
    }
}

// MARK: - Rekor Transparency Log Proof

/// Sigstore/Rekor inclusion proof or offline bundle fallback metadata.
public struct WazirV3RekorProof: Codable, Sendable, Equatable, Hashable {
    public var logIndex: Int64
    public var logID: String
    public var integratedTime: Int64
    public var inclusionProofRootHash: String
    public var inclusionProofHashes: [String]
    public var offlineBundleFallback: Bool

    public init(
        logIndex: Int64,
        logID: String,
        integratedTime: Int64,
        inclusionProofRootHash: String,
        inclusionProofHashes: [String] = [],
        offlineBundleFallback: Bool = false
    ) {
        self.logIndex = logIndex
        self.logID = logID
        self.integratedTime = integratedTime
        self.inclusionProofRootHash = inclusionProofRootHash
        self.inclusionProofHashes = inclusionProofHashes
        self.offlineBundleFallback = offlineBundleFallback
    }
}

// MARK: - Verifier Verdicts & SWE-Bench Grading

/// Monotone-down verdict level: `failed < warn < passed`.
/// Using `min(a, b)` guarantees a stricter verdict can never be upgraded.
public enum WazirV3VerdictLevel: String, Codable, Sendable, Comparable, CaseIterable, Equatable, Hashable {
    case failed = "FAILED"
    case warn = "WARN"
    case passed = "PASSED"

    private var rank: Int {
        switch self {
        case .failed: return 0
        case .warn: return 1
        case .passed: return 2
        }
    }

    public static func < (lhs: WazirV3VerdictLevel, rhs: WazirV3VerdictLevel) -> Bool {
        lhs.rank < rhs.rank
    }
}

/// Dual-bucket SWE-bench evaluation grade (`fail_to_pass` and `pass_to_pass`).
public struct WazirV3SWEBenchGrade: Codable, Sendable, Equatable, Hashable {
    public var failToPassPassed: Int
    public var failToPassTotal: Int
    public var passToPassPassed: Int
    public var passToPassTotal: Int

    /// True iff at least one `failToPass` test exists and all `failToPass` + `passToPass` tests pass.
    public var passed: Bool {
        failToPassTotal > 0
            && passToPassTotal >= 0
            && failToPassPassed == failToPassTotal
            && passToPassPassed == passToPassTotal
    }

    public init(
        failToPassPassed: Int,
        failToPassTotal: Int,
        passToPassPassed: Int,
        passToPassTotal: Int
    ) {
        self.failToPassPassed = failToPassPassed
        self.failToPassTotal = failToPassTotal
        self.passToPassPassed = passToPassPassed
        self.passToPassTotal = passToPassTotal
    }
}

/// Multi-stage judge verdict with monotone-down final aggregation.
public struct WazirV3JudgeVerdict: Codable, Sendable, Equatable, Hashable {
    public var deterministicVerdict: WazirV3VerdictLevel
    public var regoVerdict: WazirV3VerdictLevel
    public var llmJudgeVerdict: WazirV3VerdictLevel
    public var rubricVersion: String
    public var commitSHA: String
    public var sweBenchResult: WazirV3SWEBenchGrade?

    /// Monotone-down aggregate across deterministic, Rego policy, and LLM judge stages.
    public var finalVerdict: WazirV3VerdictLevel {
        min(deterministicVerdict, min(regoVerdict, llmJudgeVerdict))
    }

    public init(
        deterministicVerdict: WazirV3VerdictLevel,
        regoVerdict: WazirV3VerdictLevel,
        llmJudgeVerdict: WazirV3VerdictLevel,
        rubricVersion: String,
        commitSHA: String,
        sweBenchResult: WazirV3SWEBenchGrade? = nil
    ) {
        self.deterministicVerdict = deterministicVerdict
        self.regoVerdict = regoVerdict
        self.llmJudgeVerdict = llmJudgeVerdict
        self.rubricVersion = rubricVersion
        self.commitSHA = commitSHA
        self.sweBenchResult = sweBenchResult
    }
}

// MARK: - Signed Attestation & Release Gate

/// Complete Wazir V3.0 signed verification attestation.
public struct WazirV3SignedAttestation: Codable, Sendable, Equatable, Hashable {
    public var envelope: WazirV3DSSEEnvelope
    public var verdict: WazirV3JudgeVerdict
    public var rekorProof: WazirV3RekorProof?
    public var verifierPublicKeyBase64: String?
    public var issuedAt: Date

    public init(
        envelope: WazirV3DSSEEnvelope,
        verdict: WazirV3JudgeVerdict,
        rekorProof: WazirV3RekorProof? = nil,
        verifierPublicKeyBase64: String? = nil,
        issuedAt: Date = Date()
    ) {
        self.envelope = envelope
        self.verdict = verdict
        self.rekorProof = rekorProof
        self.verifierPublicKeyBase64 = verifierPublicKeyBase64
        self.issuedAt = issuedAt
    }
}

/// Display-only signature and envelope inspection status returned by `WazirV3SignatureInspector`.
/// Fleet presents only; Wazir holds all release-gate authority.
public struct WazirV3SignatureDisplayStatus: Codable, Sendable, Equatable, Hashable {
    public var signatureValidForDisplay: Bool
    public var displaySummary: String
    public var displayedVerdict: WazirV3VerdictLevel
    public var inspectedAt: Date

    public init(
        signatureValidForDisplay: Bool,
        displaySummary: String,
        displayedVerdict: WazirV3VerdictLevel,
        inspectedAt: Date = Date()
    ) {
        self.signatureValidForDisplay = signatureValidForDisplay
        self.displaySummary = displaySummary
        self.displayedVerdict = displayedVerdict
        self.inspectedAt = inspectedAt
    }
}

/// Display-only DSSE/Ed25519 signature inspector for Wazir V3.0 attestations.
public enum WazirV3SignatureInspector {
    /// ASN.1 DER SubjectPublicKeyInfo prefix for Ed25519 (12 bytes).
    private static let ed25519SpkiPrefix = Data([0x30, 0x2A, 0x30, 0x05, 0x06, 0x03, 0x2B, 0x65, 0x70, 0x03, 0x21, 0x00])

    /// Computes Wazir V3.0 `sha256:<hex>` SPKI key identifier from a raw 32-byte or 44-byte SPKI Ed25519 public key.
    public static func spkiKeyID(fromPublicKeyBase64 publicKeyBase64: String) -> String? {
        guard let keyData = Data(base64Encoded: publicKeyBase64) else {
            return nil
        }
        let spkiData: Data
        if keyData.count == 44 {
            spkiData = keyData
        } else if keyData.count == 32 {
            var combined = ed25519SpkiPrefix
            combined.append(keyData)
            spkiData = combined
        } else {
            return nil
        }
        let digest = SHA256.hash(data: spkiData)
        return "sha256:" + digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func verifyEd25519Signature(
        publicKeyBase64: String,
        message: Data,
        signatureBase64: String
    ) -> Bool {
        guard let keyData = Data(base64Encoded: publicKeyBase64),
              let sigData = Data(base64Encoded: signatureBase64) else {
            return false
        }
        // Support either raw 32-byte Ed25519 key or 44-byte SPKI DER (12-byte header + 32-byte key).
        let rawKeyData: Data
        if keyData.count == 32 {
            rawKeyData = keyData
        } else if keyData.count == 44 {
            rawKeyData = keyData.suffix(32)
        } else {
            return false
        }
        guard let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: rawKeyData) else {
            return false
        }
        return publicKey.isValidSignature(sigData, for: message)
    }

    public static func inspectSignatureForDisplay(
        attestation: WazirV3SignedAttestation,
        expectedCommitSHA: String,
        expectedRubricVersion: String,
        expectedVerifierKeyID: String,
        expectedVerifierPublicKeyBase64: String? = nil
    ) -> WazirV3SignatureDisplayStatus {
        let verdict = attestation.verdict
        let finalVerdict = verdict.finalVerdict

        guard !expectedCommitSHA.isEmpty, verdict.commitSHA == expectedCommitSHA else {
            return WazirV3SignatureDisplayStatus(
                signatureValidForDisplay: false,
                displaySummary: "Commit SHA mismatch: expected '\(expectedCommitSHA)', got '\(verdict.commitSHA)'.",
                displayedVerdict: finalVerdict
            )
        }

        guard !expectedRubricVersion.isEmpty, verdict.rubricVersion == expectedRubricVersion else {
            return WazirV3SignatureDisplayStatus(
                signatureValidForDisplay: false,
                displaySummary: "Rubric version mismatch: expected '\(expectedRubricVersion)', got '\(verdict.rubricVersion)'.",
                displayedVerdict: finalVerdict
            )
        }

        guard attestation.envelope.payloadType == "application/vnd.in-toto+json" else {
            return WazirV3SignatureDisplayStatus(
                signatureValidForDisplay: false,
                displaySummary: "DSSE payloadType must be 'application/vnd.in-toto+json', got '\(attestation.envelope.payloadType)'.",
                displayedVerdict: finalVerdict
            )
        }

        guard !attestation.envelope.payloadBase64.isEmpty,
              let payloadData = Data(base64Encoded: attestation.envelope.payloadBase64),
              let pae = attestation.envelope.decodedPAE() else {
            return WazirV3SignatureDisplayStatus(
                signatureValidForDisplay: false,
                displaySummary: "DSSE envelope payload is empty or invalid base64.",
                displayedVerdict: finalVerdict
            )
        }

        guard let payloadJSON = (try? JSONSerialization.jsonObject(with: payloadData)) as? [String: Any],
              let statementType = payloadJSON["_type"] as? String,
              statementType == "https://in-toto.io/Statement/v1",
              let predicate = payloadJSON["predicate"] as? [String: Any],
              let signedCommit = predicate["commitSHA"] as? String,
              let signedRubric = predicate["rubricVersion"] as? String,
              let signedVerdict = predicate["verdict"] as? String else {
            return WazirV3SignatureDisplayStatus(
                signatureValidForDisplay: false,
                displaySummary: "Signed DSSE in-toto v1 payload is missing required Statement/v1 or predicate fields.",
                displayedVerdict: finalVerdict
            )
        }

        guard signedCommit == expectedCommitSHA,
              signedRubric == expectedRubricVersion,
              signedVerdict == finalVerdict.rawValue else {
            return WazirV3SignatureDisplayStatus(
                signatureValidForDisplay: false,
                displaySummary: "Signed DSSE payload predicate does not match outer verdict or expected commit/rubric.",
                displayedVerdict: finalVerdict
            )
        }

        guard let publicKeyBase64 = expectedVerifierPublicKeyBase64 ?? attestation.verifierPublicKeyBase64,
              !publicKeyBase64.isEmpty else {
            return WazirV3SignatureDisplayStatus(
                signatureValidForDisplay: false,
                displaySummary: "Missing Ed25519 verifier public key for DSSE signature inspection.",
                displayedVerdict: finalVerdict
            )
        }

        let expectedSpkiKeyID = spkiKeyID(fromPublicKeyBase64: publicKeyBase64)
        let hasValidSignature = attestation.envelope.signatures.contains {
            ($0.keyid == expectedVerifierKeyID || (expectedSpkiKeyID != nil && $0.keyid == expectedSpkiKeyID))
                && !$0.sig.isEmpty
                && verifyEd25519Signature(publicKeyBase64: publicKeyBase64, message: pae, signatureBase64: $0.sig)
        }
        guard hasValidSignature else {
            return WazirV3SignatureDisplayStatus(
                signatureValidForDisplay: false,
                displaySummary: "Invalid or missing Ed25519 DSSE signature for verifier key '\(expectedVerifierKeyID)'.",
                displayedVerdict: finalVerdict
            )
        }

        guard finalVerdict == .passed else {
            return WazirV3SignatureDisplayStatus(
                signatureValidForDisplay: false,
                displaySummary: "Wazir verdict '\(finalVerdict.rawValue)' is not PASSED.",
                displayedVerdict: finalVerdict
            )
        }

        guard let sweBench = verdict.sweBenchResult, sweBench.passed else {
            return WazirV3SignatureDisplayStatus(
                signatureValidForDisplay: false,
                displaySummary: "SWE-bench grade missing or failed (requires >= 1 FAIL_TO_PASS test and zero PASS_TO_PASS regressions).",
                displayedVerdict: finalVerdict
            )
        }

        guard let rekorProof = attestation.rekorProof else {
            return WazirV3SignatureDisplayStatus(
                signatureValidForDisplay: false,
                displaySummary: "Missing Rekor transparency proof.",
                displayedVerdict: finalVerdict
            )
        }

        guard !rekorProof.offlineBundleFallback else {
            return WazirV3SignatureDisplayStatus(
                signatureValidForDisplay: false,
                displaySummary: "Offline Rekor bundle fallback cannot be displayed as online-verified.",
                displayedVerdict: finalVerdict
            )
        }

        guard rekorProof.logIndex >= 0,
              rekorProof.integratedTime > 0,
              !rekorProof.logID.isEmpty,
              !rekorProof.inclusionProofRootHash.isEmpty else {
            return WazirV3SignatureDisplayStatus(
                signatureValidForDisplay: false,
                displaySummary: "Incomplete Rekor inclusion proof metadata.",
                displayedVerdict: finalVerdict
            )
        }

        return WazirV3SignatureDisplayStatus(
            signatureValidForDisplay: true,
            displaySummary: "Signature & Rekor proof verified for display on commit \(expectedCommitSHA) under rubric \(expectedRubricVersion) (Rekor logIndex \(rekorProof.logIndex)).",
            displayedVerdict: finalVerdict
        )
    }
}

// MARK: - Wazir V3.0 Client Actor

/// Health snapshot for a single Wazir V3.0 control-plane daemon.
public struct WazirV3DaemonHealth: Codable, Sendable, Equatable, Hashable {
    public var principal: WazirV3Principal
    public var endpoint: String
    public var measurementState: InfrastructureMeasurementState
    public var online: Bool
    public var httpStatusCode: Int?
    public var detail: String
    public var checkedAt: Date

    public init(
        principal: WazirV3Principal,
        endpoint: String,
        measurementState: InfrastructureMeasurementState,
        online: Bool,
        httpStatusCode: Int? = nil,
        detail: String,
        checkedAt: Date = Date()
    ) {
        self.principal = principal
        self.endpoint = endpoint
        self.measurementState = measurementState
        self.online = online
        self.httpStatusCode = httpStatusCode
        self.detail = detail
        self.checkedAt = checkedAt
    }
}

/// Aggregated health snapshot across all three Wazir V3.0 daemons.
public struct WazirV3ClusterStatus: Codable, Sendable, Equatable, Hashable {
    public var governanceKernel: WazirV3DaemonHealth
    public var orchestrator: WazirV3DaemonHealth
    public var verifier: WazirV3DaemonHealth
    public var overallState: InfrastructureMeasurementState
    public var checkedAt: Date

    public init(
        governanceKernel: WazirV3DaemonHealth,
        orchestrator: WazirV3DaemonHealth,
        verifier: WazirV3DaemonHealth,
        overallState: InfrastructureMeasurementState,
        checkedAt: Date = Date()
    ) {
        self.governanceKernel = governanceKernel
        self.orchestrator = orchestrator
        self.verifier = verifier
        self.overallState = overallState
        self.checkedAt = checkedAt
    }
}

/// Result of fetching or requesting a signed attestation from `wazir-ver`.
public struct WazirV3AttestationFetchResult: Codable, Sendable, Equatable, Hashable {
    public var measurementState: InfrastructureMeasurementState
    public var attestation: WazirV3SignedAttestation?
    public var detail: String

    public init(
        measurementState: InfrastructureMeasurementState,
        attestation: WazirV3SignedAttestation? = nil,
        detail: String
    ) {
        self.measurementState = measurementState
        self.attestation = attestation
        self.detail = detail
    }
}

private struct WazirV3VerifyRequestPayload: Codable, Sendable {
    let commitSHA: String
}

/// HTTP client actor for Wazir V3.0 (`wazir-gov`, `wazir-orch`, `wazir-ver`).
/// Gracefully reports `.notMeasured` when daemons are offline rather than throwing or fabricating verdicts.
/// Resolves endpoints from `WAZIR_GOV_URL` / `WAZIR_ORCH_URL` / `WAZIR_VER_URL` or `~/.wazir/v3-endpoints.json`.
public actor WazirV3Client {
    private static func configuredEndpoint(envKey: String, configKey: String, defaultPort: Int) -> URL {
        if let raw = ProcessInfo.processInfo.environment[envKey],
           !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let url = URL(string: raw) {
            return url
        }
        let configURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".wazir")
            .appendingPathComponent("v3-endpoints.json")
        if let data = try? Data(contentsOf: configURL),
           let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: String],
           let raw = dict[configKey],
           let url = URL(string: raw) {
            return url
        }
        var components = URLComponents()
        components.scheme = "wazir"
        components.host = "unconfigured"
        components.port = defaultPort
        return components.url ?? URL(fileURLWithPath: "/")
    }

    public static var defaultGovURL: URL {
        configuredEndpoint(envKey: "WAZIR_GOV_URL", configKey: "gov", defaultPort: 4801)
    }
    public static var defaultOrchURL: URL {
        configuredEndpoint(envKey: "WAZIR_ORCH_URL", configKey: "orch", defaultPort: 4800)
    }
    public static var defaultVerURL: URL {
        configuredEndpoint(envKey: "WAZIR_VER_URL", configKey: "ver", defaultPort: 4802)
    }

    public let govURL: URL
    public let orchURL: URL
    public let verURL: URL
    public let timeoutSeconds: TimeInterval

    private let session: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    public init(
        govURL: URL = WazirV3Client.defaultGovURL,
        orchURL: URL = WazirV3Client.defaultOrchURL,
        verURL: URL = WazirV3Client.defaultVerURL,
        timeoutSeconds: TimeInterval = 2.0,
        session: URLSession? = nil
    ) {
        self.govURL = govURL
        self.orchURL = orchURL
        self.verURL = verURL
        self.timeoutSeconds = timeoutSeconds

        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = timeoutSeconds
            config.timeoutIntervalForResource = timeoutSeconds
            self.session = URLSession(configuration: config)
        }

        let jsonDecoder = JSONDecoder()
        jsonDecoder.dateDecodingStrategy = .iso8601
        self.decoder = jsonDecoder

        let jsonEncoder = JSONEncoder()
        jsonEncoder.dateEncodingStrategy = .iso8601
        self.encoder = jsonEncoder
    }

    public func endpoint(for principal: WazirV3Principal) -> URL {
        switch principal {
        case .governanceKernel:
            return govURL
        case .orchestrator:
            return orchURL
        case .verifier:
            return verURL
        }
    }

    /// Probes `<endpoint>/health` for the given principal. Reports `.notMeasured` when offline.
    private func resolvedOperatorToken() -> String? {
        if let envToken = ProcessInfo.processInfo.environment["WAZIR_OPERATOR_TOKEN"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !envToken.isEmpty {
            return envToken
        }
        let tokenURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".wazir")
            .appendingPathComponent("operator.token")
        guard let raw = try? String(contentsOf: tokenURL, encoding: .utf8) else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func attachOperatorToken(to request: inout URLRequest) {
        if let token = resolvedOperatorToken() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
    }

    public func checkHealth(for principal: WazirV3Principal) async -> WazirV3DaemonHealth {
        let baseURL = endpoint(for: principal)
        let healthURL = baseURL.appendingPathComponent("health")
        var request = URLRequest(url: healthURL)
        request.httpMethod = "GET"
        attachOperatorToken(to: &request)
        request.timeoutInterval = timeoutSeconds

        do {
            let (_, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                return WazirV3DaemonHealth(
                    principal: principal,
                    endpoint: baseURL.absoluteString,
                    measurementState: .notMeasured,
                    online: false,
                    detail: "Non-HTTP response from \(principal.osUser)."
                )
            }
            if (200..<300).contains(httpResponse.statusCode) {
                return WazirV3DaemonHealth(
                    principal: principal,
                    endpoint: baseURL.absoluteString,
                    measurementState: .verified,
                    online: true,
                    httpStatusCode: httpResponse.statusCode,
                    detail: "\(principal.osUser) healthy (HTTP \(httpResponse.statusCode))."
                )
            }
            return WazirV3DaemonHealth(
                principal: principal,
                endpoint: baseURL.absoluteString,
                measurementState: .failed,
                online: true,
                httpStatusCode: httpResponse.statusCode,
                detail: "\(principal.osUser) returned HTTP \(httpResponse.statusCode)."
            )
        } catch {
            return WazirV3DaemonHealth(
                principal: principal,
                endpoint: baseURL.absoluteString,
                measurementState: .notMeasured,
                online: false,
                detail: "\(principal.osUser) offline or unreachable: \(error.localizedDescription)"
            )
        }
    }

    /// Probes all three Wazir V3.0 daemons concurrently.
    public func checkClusterStatus() async -> WazirV3ClusterStatus {
        async let gov = checkHealth(for: .governanceKernel)
        async let orch = checkHealth(for: .orchestrator)
        async let ver = checkHealth(for: .verifier)

        let govHealth = await gov
        let orchHealth = await orch
        let verHealth = await ver

        let states = [govHealth.measurementState, orchHealth.measurementState, verHealth.measurementState]
        let overall: InfrastructureMeasurementState
        if states.allSatisfy({ $0 == .verified }) {
            overall = .verified
        } else if states.contains(.failed) {
            overall = .failed
        } else {
            overall = .notMeasured
        }

        return WazirV3ClusterStatus(
            governanceKernel: govHealth,
            orchestrator: orchHealth,
            verifier: verHealth,
            overallState: overall
        )
    }

    /// Fetches a signed attestation for `commitSHA` from `wazir-ver`.
    /// Returns `.notMeasured` when `wazir-ver` is offline.
    public func fetchAttestation(commitSHA: String) async -> WazirV3AttestationFetchResult {
        let url = verURL
            .appendingPathComponent("v3")
            .appendingPathComponent("attestations")
            .appendingPathComponent(commitSHA)

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        attachOperatorToken(to: &request)
        request.timeoutInterval = timeoutSeconds

        return await performAttestationRequest(request, operationName: "fetch attestation")
    }

    /// Submits a verification request to `wazir-ver` for `commitSHA` and `rubricVersion`.
    /// Returns `.notMeasured` when `wazir-ver` is offline.
    public func submitVerificationRequest(
        commitSHA: String,
        rubricVersion: String
    ) async -> WazirV3AttestationFetchResult {
        let url = verURL
            .appendingPathComponent("v3")
            .appendingPathComponent("verify")

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        attachOperatorToken(to: &request)
        request.timeoutInterval = timeoutSeconds

        do {
            request.httpBody = try encoder.encode(
                WazirV3VerifyRequestPayload(commitSHA: commitSHA)
            )
        } catch {
            return WazirV3AttestationFetchResult(
                measurementState: .failed,
                detail: "Failed to encode verification request: \(error.localizedDescription)"
            )
        }

        return await performAttestationRequest(request, operationName: "submit verification")
    }

    private func performAttestationRequest(
        _ request: URLRequest,
        operationName: String
    ) async -> WazirV3AttestationFetchResult {
        do {
            let (data, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                return WazirV3AttestationFetchResult(
                    measurementState: .notMeasured,
                    detail: "Non-HTTP response during \(operationName)."
                )
            }
            guard (200..<300).contains(httpResponse.statusCode) else {
                return WazirV3AttestationFetchResult(
                    measurementState: .failed,
                    detail: "wazir-ver returned HTTP \(httpResponse.statusCode) during \(operationName)."
                )
            }
            let attestation = try decoder.decode(WazirV3SignedAttestation.self, from: data)
            return WazirV3AttestationFetchResult(
                measurementState: .verified,
                attestation: attestation,
                detail: "Attestation received from wazir-ver."
            )
        } catch is DecodingError {
            return WazirV3AttestationFetchResult(
                measurementState: .failed,
                detail: "Invalid attestation JSON returned by wazir-ver during \(operationName)."
            )
        } catch {
            return WazirV3AttestationFetchResult(
                measurementState: .notMeasured,
                detail: "wazir-ver offline or unreachable during \(operationName): \(error.localizedDescription)"
            )
        }
    }
}
