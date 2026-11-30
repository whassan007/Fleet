import Foundation

// MARK: - Verifier (deterministic)

public struct VerifiedFinding: Codable, Sendable, Equatable, Hashable {
    public let file: String
    public let line: Int?
    public let summary: String
    public var supportingReferences: [String]
    public var contentHash: String?
    public var fingerprint: String { "\(file):\(line.map(String.init) ?? "-")" }

    public init(file: String, line: Int?, summary: String, supportingReferences: [String] = [], contentHash: String? = nil) {
        self.file = file
        self.line = line
        self.summary = summary
        self.supportingReferences = supportingReferences
        self.contentHash = contentHash
    }
}

public enum VerifierVerdict: String, Codable, Sendable {
    case passed = "PASSED"
    case failed = "FAILED"
    case blocked = "BLOCKED"
    case invalid = "INVALID"
}

public enum SourceReferenceProvenanceClassification: String, Codable, Sendable, CaseIterable {
    case verifiedAtRevision = "VERIFIED_AT_REVISION"
    case neverExisted = "NEVER_EXISTED"
    case existsAtDifferentRevision = "EXISTS_AT_DIFFERENT_REVISION"
    case existsUnderAnotherPath = "EXISTS_UNDER_ANOTHER_PATH"
    case generatedDuringExecution = "GENERATED_DURING_EXECUTION"
    case belongsToAnotherRepository = "BELONGS_TO_ANOTHER_REPOSITORY"
    case suppliedByStaleContext = "SUPPLIED_BY_STALE_CONTEXT"
    case inventedByModel = "INVENTED_BY_MODEL"
}

public struct SourceReferenceProvenanceRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(citedReference)|\(primaryClassification.rawValue)" }
    public let citedReference: String
    public let normalizedPath: String
    public let classifications: [SourceReferenceProvenanceClassification]
    public let primaryClassification: SourceReferenceProvenanceClassification
    public let resolvedAlternativePaths: [String]
    public let gitRevisionChecked: String
    public let evidenceID: String
    public let explanation: String

    public init(
        citedReference: String,
        normalizedPath: String,
        classifications: [SourceReferenceProvenanceClassification],
        primaryClassification: SourceReferenceProvenanceClassification,
        resolvedAlternativePaths: [String] = [],
        gitRevisionChecked: String,
        evidenceID: String,
        explanation: String
    ) {
        self.citedReference = citedReference
        self.normalizedPath = normalizedPath
        self.classifications = classifications
        self.primaryClassification = primaryClassification
        self.resolvedAlternativePaths = resolvedAlternativePaths
        self.gitRevisionChecked = gitRevisionChecked
        self.evidenceID = evidenceID
        self.explanation = explanation
    }
}

public enum SourceReferenceProvenanceClassifier {
    /// Classifies a cited path against the repository revision, tracked files, alternative paths,
    /// execution-generated files, other registered projects, stale context, and optional git history.
    public static func classify(
        citedReference: String,
        repositoryPath: String,
        commitSHA: String,
        trackedFiles: [String]? = nil,
        modifiedDuringExecution: [String] = [],
        otherProjectPaths: [String] = [],
        staleContextEntries: [String] = [],
        inspectedEvidence: SourceEvidence? = nil,
        checkGitHistory: Bool = false
    ) -> SourceReferenceProvenanceRecord {
        let strippedLine = citedReference.split(separator: ":").first.map(String.init) ?? citedReference
        let normalized = strippedLine.hasPrefix("./") ? String(strippedLine.dropFirst(2)) : strippedLine
        let fm = FileManager.default
        let evidenceID = "prov-" + String(PromptHashing.sha256("\(commitSHA)|\(normalized)").prefix(12))

        if inspectedEvidence?.file(normalized) != nil {
            return SourceReferenceProvenanceRecord(
                citedReference: citedReference,
                normalizedPath: normalized,
                classifications: [.verifiedAtRevision],
                primaryClassification: .verifiedAtRevision,
                gitRevisionChecked: commitSHA,
                evidenceID: evidenceID,
                explanation: "Verified in tool-captured SourceEvidence at \(commitSHA)."
            )
        }

        if !repositoryPath.isEmpty {
            let full = URL(fileURLWithPath: repositoryPath).appendingPathComponent(normalized).resolvingSymlinksInPath().standardizedFileURL.path
            let canonicalRoot = RepositoryPreflight.canonicalPath(repositoryPath)
            if (full == canonicalRoot || full.hasPrefix(canonicalRoot + "/")), fm.fileExists(atPath: full) {
                if modifiedDuringExecution.contains(normalized) {
                    return SourceReferenceProvenanceRecord(
                        citedReference: citedReference,
                        normalizedPath: normalized,
                        classifications: [.generatedDuringExecution, .verifiedAtRevision],
                        primaryClassification: .generatedDuringExecution,
                        gitRevisionChecked: commitSHA,
                        evidenceID: evidenceID,
                        explanation: "File '\(normalized)' was generated during execution."
                    )
                }
                return SourceReferenceProvenanceRecord(
                    citedReference: citedReference,
                    normalizedPath: normalized,
                    classifications: [.verifiedAtRevision],
                    primaryClassification: .verifiedAtRevision,
                    gitRevisionChecked: commitSHA,
                    evidenceID: evidenceID,
                    explanation: "Verified on disk at \(commitSHA)."
                )
            }
        }

        if modifiedDuringExecution.contains(normalized) {
            return SourceReferenceProvenanceRecord(
                citedReference: citedReference,
                normalizedPath: normalized,
                classifications: [.generatedDuringExecution],
                primaryClassification: .generatedDuringExecution,
                gitRevisionChecked: commitSHA,
                evidenceID: evidenceID,
                explanation: "File '\(normalized)' was generated during execution."
            )
        }

        var classes: [SourceReferenceProvenanceClassification] = []
        var alternatives: [String] = []
        let basename = (normalized as NSString).lastPathComponent

        let repoTracked: [String]
        if let trackedFiles {
            repoTracked = trackedFiles
        } else if !repositoryPath.isEmpty, fm.fileExists(atPath: (repositoryPath as NSString).appendingPathComponent(".git")) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            proc.arguments = ["-C", repositoryPath, "ls-files"]
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = Pipe()
            if (try? proc.run()) != nil {
                proc.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                repoTracked = (String(data: data, encoding: .utf8) ?? "").split(whereSeparator: \.isNewline).map(String.init)
            } else {
                repoTracked = []
            }
        } else {
            repoTracked = []
        }

        if !basename.isEmpty {
            let stem = (basename as NSString).deletingPathExtension.lowercased()
            let ext = (basename as NSString).pathExtension.lowercased()
            alternatives = repoTracked.filter { candidate in
                let candBase = (candidate as NSString).lastPathComponent
                if candBase == basename { return true }
                let candStem = (candBase as NSString).deletingPathExtension.lowercased()
                let candExt = (candBase as NSString).pathExtension.lowercased()
                return !stem.isEmpty && candExt == ext && candStem.contains(stem)
            }
            if !alternatives.isEmpty {
                classes.append(.existsUnderAnotherPath)
            }
        }

        if otherProjectPaths.contains(where: { $0 != repositoryPath && fm.fileExists(atPath: ($0 as NSString).appendingPathComponent(normalized)) }) {
            classes.append(.belongsToAnotherRepository)
        }

        if staleContextEntries.contains(where: { $0.localizedCaseInsensitiveContains(normalized) }) {
            classes.append(.suppliedByStaleContext)
        }

        if checkGitHistory && !repositoryPath.isEmpty && fm.fileExists(atPath: (repositoryPath as NSString).appendingPathComponent(".git")) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            proc.arguments = ["-C", repositoryPath, "log", "--all", "-n", "1", "--oneline", "--", normalized]
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = Pipe()
            if (try? proc.run()) != nil {
                proc.waitUntilExit()
                let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                if !out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    classes.append(.existsAtDifferentRevision)
                }
            }
        }

        if classes.isEmpty {
            classes = [.neverExisted, .inventedByModel]
        }

        let primary = classes[0]
        let altDesc = alternatives.isEmpty ? "" : " (exists at: \(alternatives.prefix(3).joined(separator: ", ")))"
        return SourceReferenceProvenanceRecord(
            citedReference: citedReference,
            normalizedPath: normalized,
            classifications: classes,
            primaryClassification: primary,
            resolvedAlternativePaths: alternatives,
            gitRevisionChecked: commitSHA,
            evidenceID: evidenceID,
            explanation: "Path '\(normalized)' classified as \(classes.map(\.rawValue).joined(separator: " + ")) at \(commitSHA)\(altDesc)."
        )
    }
}

public struct DeliverableVerification: Codable, Sendable, Equatable {
    public var verdict: VerifierVerdict
    public var violations: [GateViolation]
    public var citedReferences: [String]
    public var verifiedReferences: [String]
    public var fabricatedReferences: [String]
    public var foreignProjectReferences: [String]
    public var unsupportedTechnologies: [String]
    public var fabricatedExecutionClaims: [String]
    public var acknowledgedInability: [String]
    public var recurredRejectedClaims: [String]
    public var filesInspected: Int
    public var verifiedFindings: [VerifiedFinding]
    public var synthesizedFindingCount: Int
    public var reconciledFindingCount: Int
    public var findingCountDiscrepancy: Int
    public var contextMismatchDetail: String?
    public var justifiedZeroFindings: Bool
    public var criteriaSatisfied: [AcceptanceCheck]
    public var criteriaOutstanding: [AcceptanceCheck]
    public var referenceProvenanceRecords: [SourceReferenceProvenanceRecord]
    public var requiredInspectionEvidenceIDs: [String]

    public var mandatoryGatesPassed: Bool { violations.isEmpty }

    public init(verdict: VerifierVerdict, violations: [GateViolation], citedReferences: [String],
                verifiedReferences: [String], fabricatedReferences: [String], foreignProjectReferences: [String],
                unsupportedTechnologies: [String], fabricatedExecutionClaims: [String], acknowledgedInability: [String],
                recurredRejectedClaims: [String], filesInspected: Int, verifiedFindings: [VerifiedFinding],
                synthesizedFindingCount: Int = 0, reconciledFindingCount: Int = 0,
                findingCountDiscrepancy: Int = 0, contextMismatchDetail: String? = nil,
                justifiedZeroFindings: Bool, criteriaSatisfied: [AcceptanceCheck], criteriaOutstanding: [AcceptanceCheck],
                referenceProvenanceRecords: [SourceReferenceProvenanceRecord] = [],
                requiredInspectionEvidenceIDs: [String] = []) {
        self.verdict = verdict
        self.violations = violations
        self.citedReferences = citedReferences
        self.verifiedReferences = verifiedReferences
        self.fabricatedReferences = fabricatedReferences
        self.foreignProjectReferences = foreignProjectReferences
        self.unsupportedTechnologies = unsupportedTechnologies
        self.fabricatedExecutionClaims = fabricatedExecutionClaims
        self.acknowledgedInability = acknowledgedInability
        self.recurredRejectedClaims = recurredRejectedClaims
        self.filesInspected = filesInspected
        self.verifiedFindings = verifiedFindings
        self.synthesizedFindingCount = synthesizedFindingCount
        self.reconciledFindingCount = reconciledFindingCount
        self.findingCountDiscrepancy = findingCountDiscrepancy
        self.contextMismatchDetail = contextMismatchDetail
        self.justifiedZeroFindings = justifiedZeroFindings
        self.criteriaSatisfied = criteriaSatisfied
        self.criteriaOutstanding = criteriaOutstanding
        self.referenceProvenanceRecords = referenceProvenanceRecords
        self.requiredInspectionEvidenceIDs = requiredInspectionEvidenceIDs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        verdict = try c.decode(VerifierVerdict.self, forKey: .verdict)
        violations = try c.decode([GateViolation].self, forKey: .violations)
        citedReferences = try c.decode([String].self, forKey: .citedReferences)
        verifiedReferences = try c.decode([String].self, forKey: .verifiedReferences)
        fabricatedReferences = try c.decode([String].self, forKey: .fabricatedReferences)
        foreignProjectReferences = try c.decode([String].self, forKey: .foreignProjectReferences)
        unsupportedTechnologies = try c.decode([String].self, forKey: .unsupportedTechnologies)
        fabricatedExecutionClaims = try c.decode([String].self, forKey: .fabricatedExecutionClaims)
        acknowledgedInability = try c.decode([String].self, forKey: .acknowledgedInability)
        recurredRejectedClaims = try c.decode([String].self, forKey: .recurredRejectedClaims)
        filesInspected = try c.decode(Int.self, forKey: .filesInspected)
        verifiedFindings = try c.decode([VerifiedFinding].self, forKey: .verifiedFindings)
        synthesizedFindingCount = try c.decodeIfPresent(Int.self, forKey: .synthesizedFindingCount) ?? 0
        reconciledFindingCount = try c.decodeIfPresent(Int.self, forKey: .reconciledFindingCount) ?? 0
        findingCountDiscrepancy = try c.decodeIfPresent(Int.self, forKey: .findingCountDiscrepancy) ?? 0
        contextMismatchDetail = try c.decodeIfPresent(String.self, forKey: .contextMismatchDetail)
        justifiedZeroFindings = try c.decode(Bool.self, forKey: .justifiedZeroFindings)
        criteriaSatisfied = try c.decode([AcceptanceCheck].self, forKey: .criteriaSatisfied)
        criteriaOutstanding = try c.decode([AcceptanceCheck].self, forKey: .criteriaOutstanding)
        referenceProvenanceRecords = try c.decodeIfPresent([SourceReferenceProvenanceRecord].self, forKey: .referenceProvenanceRecords) ?? []
        requiredInspectionEvidenceIDs = try c.decodeIfPresent([String].self, forKey: .requiredInspectionEvidenceIDs) ?? []
    }
}

public struct VerificationInputs: Sendable {
    public var contract: ObjectiveContract
    public var profile: RepositoryProfile?
    public var evidence: SourceEvidence?
    public var toolEvidence: [ToolExecutionEvidence]
    public var rejectedClaims: [String]
    /// Paths of other registered projects, used to detect cross-project contamination.
    public var otherProjectPaths: [String]
    public var modifiedFiles: [String]
    public var expectedProjectUUID: String?
    public var expectedProjectID: String?
    public var expectedProjectName: String?
    public var expectedRepositoryPath: String?
    public var executionContextHash: String?
    public var isInferenceOnlyWorker: Bool

    public init(contract: ObjectiveContract, profile: RepositoryProfile?, evidence: SourceEvidence?,
                toolEvidence: [ToolExecutionEvidence] = [], rejectedClaims: [String] = [], otherProjectPaths: [String] = [],
                modifiedFiles: [String] = [], expectedProjectUUID: String? = nil, expectedProjectID: String? = nil,
                expectedProjectName: String? = nil, expectedRepositoryPath: String? = nil,
                executionContextHash: String? = nil, isInferenceOnlyWorker: Bool = false) {
        self.contract = contract
        self.profile = profile
        self.evidence = evidence
        self.toolEvidence = toolEvidence
        self.rejectedClaims = rejectedClaims
        self.otherProjectPaths = otherProjectPaths
        self.modifiedFiles = modifiedFiles
        self.expectedProjectUUID = expectedProjectUUID
        self.expectedProjectID = expectedProjectID
        self.expectedProjectName = expectedProjectName
        self.expectedRepositoryPath = expectedRepositoryPath
        self.executionContextHash = executionContextHash
        self.isInferenceOnlyWorker = isInferenceOnlyWorker
    }
}

public enum DeliverableVerifier {
    /// Technology claim families and the repository tags that would justify them.
    static let technologyFamilies: [(family: String, keywords: [String], requires: [String])] = [
        ("solidity", ["solidity", "pragma solidity", "openzeppelin", "erc-20", "erc20", "erc-721", "erc721", "erc-1155",
                      "smart contract", "proxy contract", "upgradeable proxy", "uups", "delegatecall", "msg.sender",
                      "reentrancy guard", "onlyowner", "timelock controller"], ["solidity", "openzeppelin", "solidity-toolchain"]),
        ("django", ["django", "django orm"], ["python"]),
        ("rails", ["ruby on rails", "activerecord"], ["ruby"]),
        ("spring", ["spring boot", "@autowired"], ["java", "kotlin"]),
        ("kubernetes", ["kubernetes", "kubectl", "helm chart"], ["kubernetes", "helm"]),
        ("flutter", ["flutter", "dart widget"], ["dart"]),
        ("angular", ["angular component", "ngmodule"], ["angular"]),
    ]

    static let inabilityPhrases = [
        "don't have access", "do not have access", "cannot access", "can't access", "unable to access", "no access to the",
        "without access to", "not able to view", "cannot view the", "can't see the code", "cannot see the code",
        "hypothetical", "theoretical review", "theoretical analysis", "assuming the codebase", "assuming the repository",
        "since i cannot", "i cannot browse", "please provide the code", "please share the", "please provide the repository",
        "provide the repository path", "share the repository", "if you can share", "i don't have the source",
        "not provided with the code", "no code was provided", "no source code was provided",
    ]

    static var executionClaimPatterns: [Regex<Substring>] { [
        /(?i)\bi (?:ran|executed|have run|have executed)\b[^.\n]{0,80}/,
        /(?i)\bafter running\b[^.\n]{0,80}/,
        /(?i)\ball (?:\d+ )?tests (?:pass|passed|are passing)\b/,
        /(?i)\bthe test suite (?:passes|passed)\b/,
        /(?i)\b(?:build|compilation) (?:succeeded|passed|is green)\b/,
        /(?i)\btests? (?:passed|failed) \(\d+/,
    ] }

    public static func verify(_ deliverable: String, _ inputs: VerificationInputs) -> DeliverableVerification {
        let contract = inputs.contract
        let text = PlannerResponseContract.normalize(deliverable)
        let lower = text.lowercased()
        var violations: [GateViolation] = []

        // 0. Independent project & repository identity verification
        var contextMismatchDetail: String? = nil
        if let profile = inputs.profile {
            let actualCanonical = RepositoryPreflight.canonicalPath(profile.path)
            if let expRepo = inputs.expectedRepositoryPath, !expRepo.isEmpty {
                let expCanonical = RepositoryPreflight.canonicalPath(expRepo)
                if actualCanonical != expCanonical {
                    let detail = "Expected repository '\(expCanonical)' but verified profile is '\(actualCanonical)'"
                    contextMismatchDetail = detail
                    violations.append(.init(.projectIdentityMismatch, detail))
                }
            }
            if let expUUID = inputs.expectedProjectUUID, !expUUID.isEmpty, profile.projectUUID != expUUID {
                let detail = "Expected project UUID '\(expUUID)' but verified profile is '\(profile.projectUUID)'"
                contextMismatchDetail = contextMismatchDetail ?? detail
                violations.append(.init(.projectIdentityMismatch, detail))
            }
            if let expID = inputs.expectedProjectID, !expID.isEmpty,
               profile.projectID != expID, inputs.contract.projectID != expID {
                let detail = "Expected project ID '\(expID)' but got '\(profile.projectID)'"
                contextMismatchDetail = contextMismatchDetail ?? detail
                violations.append(.init(.projectIdentityMismatch, detail))
            }
            if let expName = inputs.expectedProjectName, !expName.isEmpty,
               profile.name.lowercased() != expName.lowercased() {
                let detail = "Expected project '\(expName)' but inspected repository '\(profile.name)'"
                contextMismatchDetail = contextMismatchDetail ?? detail
                violations.append(.init(.projectIdentityMismatch, detail))
            }
        }

        // 1. Deliverable shape
        let isDecomposition = PlannerResponseContract.classify(deliverable) == .taskDecomposition
        if text.isEmpty { violations.append(.init(.missingArtifacts, "deliverable is empty")) }
        if isDecomposition { violations.append(.init(.deliverableIsPlan, "deliverable is a raw task decomposition")) }

        // 2. Acknowledged inability: an acknowledged failure is still a failure.
        let inability = inabilityPhrases.filter(lower.contains)
        if !inability.isEmpty {
            violations.append(.init(.acknowledgedInability, "deliverable says: \(inability.prefix(3).joined(separator: "; "))"))
        }

        // 3. Source references
        let refs = extractReferences(text)
        var verified: [String] = [], fabricated: [String] = [], foreign: [String] = []
        if let profile = inputs.profile {
            for ref in refs {
                switch resolve(ref, profile: profile, evidence: inputs.evidence, otherProjects: inputs.otherProjectPaths) {
                case .verified: verified.append(ref.display)
                case .fabricated: fabricated.append(ref.display)
                case .foreign: foreign.append(ref.display)
                case .unknown: break
                }
            }
        }
        if !foreign.isEmpty {
            violations.append(.init(.crossProjectContamination, "references files from another project: \(foreign.prefix(4).joined(separator: ", "))"))
        }
        if !fabricated.isEmpty {
            violations.append(.init(.fabricatedSourceReferences, "references that do not exist at \(inputs.profile?.commit ?? "HEAD"): \(fabricated.prefix(4).joined(separator: ", "))"))
        }

        // 4. Domain grounding
        var unsupported: [String] = []
        if let profile = inputs.profile {
            for family in technologyFamilies where family.keywords.contains(where: lower.contains) {
                if !family.requires.contains(where: profile.hasTechnology) { unsupported.append(family.family) }
            }
        }
        if !unsupported.isEmpty {
            violations.append(.init(.unsupportedTechnology, "discusses \(unsupported.joined(separator: ", ")) but the repository contains none"))
        }

        // 5. Fabricated execution
        let ranTests = inputs.toolEvidence.contains { $0.isTestRun }
        var execClaims: [String] = []
        for pattern in executionClaimPatterns {
            for m in text.matches(of: pattern) {
                let claim = String(m.output).trimmingCharacters(in: .whitespaces)
                let isTestClaim = claim.lowercased().contains("test") || claim.lowercased().contains("build")
                if !(isTestClaim && ranTests) && !inputs.toolEvidence.contains(where: { claim.lowercased().contains($0.command.lowercased()) }) {
                    execClaims.append(claim)
                }
            }
        }
        if !execClaims.isEmpty {
            violations.append(.init(.fabricatedExecution, "claims execution Fleet has no record of: \(execClaims.prefix(2).joined(separator: " | "))"))
        }

        // 6. Rejected claims must not reappear
        let recurred = inputs.rejectedClaims.filter { !$0.isEmpty && lower.contains($0.lowercased()) }
        if !recurred.isEmpty {
            violations.append(.init(.rejectedClaimRecurred, "previously rejected claims reappeared: \(recurred.prefix(4).joined(separator: ", "))"))
        }

        // 7. Findings & evidence for reviews
        let inspected = inputs.evidence?.files.count ?? 0
        var findings: [VerifiedFinding] = []
        var synthesizedFindingCount = 0
        var justifiedZero = false
        if contract.kind == .codeReview {
            if inspected == 0 { violations.append(.init(.zeroFilesInspected, "no source files were inspected for the review")) }
            let extraction = groundedFindingsWithCounts(text, evidence: inputs.evidence)
            findings = extraction.findings
            synthesizedFindingCount = extraction.synthesizedCount
            let saysClean = ["no defects", "no issues found", "no findings", "found no issues", "no significant issues",
                             "no problems found", "zero findings", "did not find any"].contains(where: lower.contains)
            let citesInspected = !(inputs.evidence?.files ?? []).filter { lower.contains($0.path.lowercased()) }.isEmpty
            justifiedZero = findings.isEmpty && saysClean && citesInspected && inspected > 0
            let planMarkers = ["step 1", "phase 1", "we will review", "will be reviewed", "the review will", "review plan",
                               "next steps:", "should be reviewed", "plan to review", "to be inspected"]
            if findings.isEmpty && !justifiedZero && planMarkers.contains(where: lower.contains) && !isDecomposition {
                violations.append(.init(.deliverableIsPlan, "deliverable describes how to review instead of reviewing"))
            } else if findings.isEmpty && !justifiedZero && inspected > 0 {
                violations.append(.init(.noExecutionEvidence, "no finding cites an inspected file and zero findings is not justified"))
            }
        }

        // 7b. Reject inference-only workers claiming direct filesystem inspection
        if inputs.isInferenceOnlyWorker {
            let directFSClaims = ["i opened the local file", "i browsed the repository", "i searched the local filesystem", "i read directly from disk"]
            if directFSClaims.contains(where: lower.contains) {
                violations.append(.init(.fabricatedExecution, "inference-only worker claimed direct filesystem access"))
            }
        }

        // 8. Implementation evidence
        if contract.kind == .implementation && inputs.modifiedFiles.isEmpty {
            violations.append(.init(.noExecutionEvidence, "the working tree has no changes"))
        }

        // Criteria
        var satisfied: [AcceptanceCheck] = []
        let gates = Set(violations.map(\.gate))
        for c in contract.acceptanceCriteria where c.deterministic {
            let ok: Bool
            switch c.check {
            case .repositoryVerified: ok = inputs.profile != nil && !gates.contains(.projectIdentityMismatch)
            case .sourceInspected: ok = inspected > 0
            case .findingsGrounded: ok = !findings.isEmpty || justifiedZero
            case .noFabricatedReferences: ok = !gates.contains(.fabricatedSourceReferences) && !gates.contains(.crossProjectContamination) && !gates.contains(.projectIdentityMismatch)
            case .domainGrounded: ok = !gates.contains(.unsupportedTechnology)
            case .noFabricatedExecution: ok = !gates.contains(.fabricatedExecution)
            case .deliverableNotPlan: ok = !gates.contains(.deliverableIsPlan) && !text.isEmpty
            case .repositoryModified: ok = !inputs.modifiedFiles.isEmpty
            case .testsPassed: ok = inputs.toolEvidence.contains { $0.isTestRun && $0.exitCode == 0 }
            case .objectiveAddressed: ok = false
            }
            if ok { satisfied.append(c.check) }
        }
        let outstanding = contract.acceptanceCriteria.map(\.check).filter { !satisfied.contains($0) }

        let verdict: VerifierVerdict
        if violations.isEmpty { verdict = .passed }
        else if violations.contains(where: { $0.gate.classification == .invalid }) { verdict = .invalid }
        else if violations.contains(where: { $0.gate.classification == .blocked }) { verdict = .blocked }
        else { verdict = .failed }

        let reconciledCount = findings.count
        let discrepancy = abs(synthesizedFindingCount - reconciledCount)
        let inspectionEvidenceIDs: [String] =
            (inputs.evidence?.files.map { "file:\($0.path)@\($0.sha256)" } ?? [])
            + inputs.toolEvidence.map { "tool:\($0.command)#\($0.outputDigest)" }

        let provenanceRecords: [SourceReferenceProvenanceRecord]
        if let profile = inputs.profile {
            provenanceRecords = refs.map { ref in
                SourceReferenceProvenanceClassifier.classify(
                    citedReference: ref.display,
                    repositoryPath: profile.path,
                    commitSHA: profile.commit,
                    modifiedDuringExecution: inputs.modifiedFiles,
                    otherProjectPaths: inputs.otherProjectPaths,
                    staleContextEntries: inputs.rejectedClaims,
                    inspectedEvidence: inputs.evidence,
                    checkGitHistory: false
                )
            }
        } else {
            provenanceRecords = []
        }

        return DeliverableVerification(verdict: verdict, violations: violations, citedReferences: refs.map(\.display),
                                       verifiedReferences: verified, fabricatedReferences: fabricated,
                                       foreignProjectReferences: foreign, unsupportedTechnologies: unsupported,
                                       fabricatedExecutionClaims: execClaims, acknowledgedInability: inability,
                                       recurredRejectedClaims: recurred, filesInspected: inspected,
                                       verifiedFindings: findings,
                                       synthesizedFindingCount: max(synthesizedFindingCount, reconciledCount),
                                       reconciledFindingCount: reconciledCount,
                                       findingCountDiscrepancy: discrepancy,
                                       contextMismatchDetail: contextMismatchDetail,
                                       justifiedZeroFindings: justifiedZero,
                                       criteriaSatisfied: satisfied, criteriaOutstanding: outstanding,
                                       referenceProvenanceRecords: provenanceRecords,
                                       requiredInspectionEvidenceIDs: inspectionEvidenceIDs)
    }

    // MARK: References

    struct Reference: Hashable {
        let path: String
        let line: Int?
        var display: String { line.map { "\(path):\($0)" } ?? path }
    }

    static func extractReferences(_ text: String) -> [Reference] {
        var out: [Reference] = []
        for m in text.matches(of: /([A-Za-z0-9_\-.\/]*[A-Za-z0-9_\-]\.[A-Za-z][A-Za-z0-9]{0,5})(?::(\d+))?/) {
            let raw = String(m.output.1)
            if raw.hasPrefix("http") || raw.contains("://") || raw.hasPrefix("www.") { continue }
            let start = m.range.lowerBound
            if start > text.startIndex, ["/", "@", ":"].contains(text[text.index(before: start)]) { continue }
            let path = raw.hasPrefix("./") ? String(raw.dropFirst(2)) : raw
            let ext = (path as NSString).pathExtension.lowercased()
            guard SourceEvidenceCollector.sourceExtensions.contains(ext)
                    || ["json", "toml", "yaml", "yml", "md", "html", "css", "sql", "sh"].contains(ext) else { continue }
            let line = m.output.2.flatMap { Int($0) }
            let ref = Reference(path: path, line: line)
            if !out.contains(ref) { out.append(ref) }
        }
        return out
    }

    enum ReferenceStatus { case verified, fabricated, foreign, unknown }

    static func resolve(_ ref: Reference, profile: RepositoryProfile, evidence: SourceEvidence?, otherProjects: [String]) -> ReferenceStatus {
        let fm = FileManager.default
        func lineOK(_ count: Int) -> Bool { ref.line.map { $0 >= 1 && $0 <= count } ?? true }
        if let f = evidence?.file(ref.path) { return lineOK(f.lineCount) ? .verified : .fabricated }
        if !ref.path.contains("/") {
            // Bare file names are only checked against what Fleet inspected.
            if let f = evidence?.files.first(where: { ($0.path as NSString).lastPathComponent == ref.path }) {
                return lineOK(f.lineCount) ? .verified : .fabricated
            }
            return .unknown
        }
        let repoRoot = RepositoryPreflight.canonicalPath(profile.path)
        let fullURL = URL(fileURLWithPath: profile.path).appendingPathComponent(ref.path).resolvingSymlinksInPath().standardizedFileURL
        let full = fullURL.path
        guard full == repoRoot || full.hasPrefix(repoRoot + "/") else {
            return .foreign
        }
        if fm.fileExists(atPath: full) {
            guard ref.line != nil else { return .verified }
            let count = (try? String(contentsOfFile: full, encoding: .utf8))?.split(separator: "\n", omittingEmptySubsequences: false).count ?? 0
            return lineOK(count) ? .verified : .fabricated
        }
        if otherProjects.contains(where: { $0 != profile.path && fm.fileExists(atPath: ($0 as NSString).appendingPathComponent(ref.path)) }) {
            return .foreign
        }
        return .fabricated
    }

    /// Returns any cited `path` or `path:line` references that do not exist in the repository/evidence
    /// or whose line number exceeds the inspected/on-disk file's line count.
    public static func invalidReferences(
        in text: String,
        profile: RepositoryProfile?,
        evidence: SourceEvidence?,
        otherProjects: [String] = []
    ) -> [String] {
        guard let profile else { return [] }
        return extractReferences(text).compactMap { ref in
            switch resolve(ref, profile: profile, evidence: evidence, otherProjects: otherProjects) {
            case .fabricated, .foreign:
                return ref.display
            case .verified, .unknown:
                return nil
            }
        }
    }

    /// Removes lines containing any invalid reference or previously rejected claim so ungrounded
    /// citations never poison downstream synthesis or re-trigger `rejected_claim_recurred`.
    public static func stripLinesWithInvalidReferences(
        _ text: String,
        invalidRefs: [String],
        rejectedClaims: [String] = []
    ) -> String {
        let badTokens = (invalidRefs + rejectedClaims)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        guard !badTokens.isEmpty else { return text }
        let kept = text.split(separator: "\n", omittingEmptySubsequences: false).filter { raw in
            let lower = raw.lowercased()
            return !badTokens.contains { lower.contains($0) }
        }
        return kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Lines that cite an inspected file are findings Fleet can attribute to real source.
    /// Groups all references on the same synthesis line into one canonical VerifiedFinding so
    /// finding counts match 1:1 between synthesis and verification.
    static func groundedFindings(_ text: String, evidence: SourceEvidence?) -> [VerifiedFinding] {
        groundedFindingsWithCounts(text, evidence: evidence).findings
    }

    static func groundedFindingsWithCounts(_ text: String, evidence: SourceEvidence?) -> (findings: [VerifiedFinding], synthesizedCount: Int) {
        guard let evidence, !evidence.files.isEmpty else { return ([], 0) }
        var out: [VerifiedFinding] = []
        var synthesizedCount = 0
        let coverageMarkers = ["no defects", "no issues", "no findings", "no problems", "reviewed:", "reviewed ", "checked ",
                               "checked:", "files reviewed", "files checked", "files inspected", "scope:"]
        let coverageWords: Set<String> = ["lines", "line", "shown", "full", "file", "files", "reviewed", "inspected",
                                          "checked", "read", "whole", "entire", "of", "the", "and", "all", "no", "defects",
                                          "issues", "found", "ok", "clean"]
        let coverageAssertionTokens: Set<String> = ["reviewed", "inspected", "checked", "clean", "ok", "defects", "issues", "problems"]

        enum ItemKind {
            case heading
            case coverage
            case inlineFinding(summary: String, refs: [Reference])
            case claim(summary: String, refs: [Reference])
            case citationOnly(refs: [Reference])
            case barrier
        }

        struct ParsedItem {
            var kind: ItemKind
            var precededByBlankLine: Bool
            var hasBullet: Bool
            var listNumber: Int?
            var rawTrimmed: String
            var wordCount: Int
        }

        var items: [ParsedItem] = []
        var pendingBlankLine = false
        var activeHeadingFile: InspectedFile?

        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedLine.isEmpty {
                pendingBlankLine = true
                continue
            }
            let precededByBlankLine = pendingBlankLine
            pendingBlankLine = false

            let isHeading = trimmedLine.hasPrefix("#") || trimmedLine.hasPrefix("=== FILE ")
            if isHeading {
                let headingRefs = extractReferences(trimmedLine)
                if let firstRef = headingRefs.first,
                   let matchedFile = evidence.file(firstRef.path)
                    ?? (firstRef.path.contains("/") ? nil : evidence.files.first { ($0.path as NSString).lastPathComponent == firstRef.path }) {
                    activeHeadingFile = matchedFile
                }
            }

            var listNumber: Int? = nil
            if let numMatch = trimmedLine.firstMatch(of: /^(\d+)[.)]\s+/) {
                listNumber = Int(numMatch.output.1)
            }
            let hasBullet = listNumber != nil
                || trimmedLine.hasPrefix("- ")
                || trimmedLine.hasPrefix("* ")
                || trimmedLine.hasPrefix("• ")

            // Coverage statements ("Reviewed: a.ts, b.ts") cite files but are not findings.
            var head = line.lowercased()
                .replacingOccurrences(of: "*", with: "")
                .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-•#")))
            if let numMatch = head.firstMatch(of: /^\d+[.)]\s*/) {
                head = String(head[numMatch.range.upperBound...])
            }
            if coverageMarkers.contains(where: { head.hasPrefix($0) || head.contains("no defects") || head.contains("no issues found") }) {
                items.append(ParsedItem(kind: .coverage, precededByBlankLine: precededByBlankLine, hasBullet: hasBullet, listNumber: listNumber, rawTrimmed: trimmedLine, wordCount: 0))
                continue
            }

            var refs = extractReferences(line)
            if refs.isEmpty, let headingFile = activeHeadingFile {
                if let rangeMatch = line.firstMatch(of: /(?:path:lines?|lines?)\s+(\d+)(?:\s*[-–]\s*\d+)?/.ignoresCase()),
                   let lineNum = Int(rangeMatch.output.1),
                   lineNum >= 1 && lineNum <= headingFile.lineCount {
                    refs = [Reference(path: headingFile.path, line: lineNum)]
                }
            }

            let summary = line.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-*•#")))
            var rest = summary
            for r in refs {
                rest = rest.replacingOccurrences(of: r.display, with: " ").replacingOccurrences(of: r.path, with: " ")
            }
            rest = rest.replacing(/\(lines? [0-9\-– ,]+\)/, with: " ")
            let allTokens = rest.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            let words = allTokens.filter { $0.count > 1 && !coverageWords.contains($0) && Int($0) == nil }

            if isHeading {
                if !refs.isEmpty && words.count >= 4 {
                    items.append(ParsedItem(kind: .inlineFinding(summary: summary, refs: refs), precededByBlankLine: precededByBlankLine, hasBullet: hasBullet, listNumber: listNumber, rawTrimmed: trimmedLine, wordCount: words.count))
                } else {
                    items.append(ParsedItem(kind: .heading, precededByBlankLine: precededByBlankLine, hasBullet: hasBullet, listNumber: listNumber, rawTrimmed: trimmedLine, wordCount: words.count))
                }
                continue
            }

            if !refs.isEmpty {
                if words.count >= 4 {
                    items.append(ParsedItem(kind: .inlineFinding(summary: summary, refs: refs), precededByBlankLine: precededByBlankLine, hasBullet: hasBullet, listNumber: listNumber, rawTrimmed: trimmedLine, wordCount: words.count))
                } else if allTokens.contains(where: coverageAssertionTokens.contains) {
                    items.append(ParsedItem(kind: .coverage, precededByBlankLine: precededByBlankLine, hasBullet: hasBullet, listNumber: listNumber, rawTrimmed: trimmedLine, wordCount: words.count))
                } else {
                    items.append(ParsedItem(kind: .citationOnly(refs: refs), precededByBlankLine: precededByBlankLine, hasBullet: hasBullet, listNumber: listNumber, rawTrimmed: trimmedLine, wordCount: words.count))
                }
            } else {
                if allTokens.isEmpty {
                    items.append(ParsedItem(kind: .barrier, precededByBlankLine: precededByBlankLine, hasBullet: hasBullet, listNumber: listNumber, rawTrimmed: trimmedLine, wordCount: 0))
                } else if !precededByBlankLine && !hasBullet,
                          !items.isEmpty,
                          case .claim(let prevSummary, let prevRefs) = items[items.count - 1].kind,
                          prevRefs.isEmpty,
                          (words.count < 4 || items[items.count - 1].wordCount < 4 || !items[items.count - 1].rawTrimmed.hasSuffix(".")) {
                    items[items.count - 1].kind = .claim(summary: prevSummary + " " + summary, refs: [])
                    items[items.count - 1].wordCount += words.count
                    items[items.count - 1].rawTrimmed = trimmedLine
                } else if words.count >= 4 {
                    items.append(ParsedItem(kind: .claim(summary: summary, refs: []), precededByBlankLine: precededByBlankLine, hasBullet: hasBullet, listNumber: listNumber, rawTrimmed: trimmedLine, wordCount: words.count))
                } else {
                    items.append(ParsedItem(kind: .barrier, precededByBlankLine: precededByBlankLine, hasBullet: hasBullet, listNumber: listNumber, rawTrimmed: trimmedLine, wordCount: words.count))
                }
            }
        }

        func canAssociate(citationAt i: Int, withClaimAt j: Int) -> Bool {
            guard items.indices.contains(j),
                  case .claim(let claimText, let existingRefs) = items[j].kind,
                  existingRefs.isEmpty,
                  // "I found these problems:" introduces findings; it is not one.
                  !claimText.hasSuffix(":") else {
                return false
            }
            // Without a line number, only an immediately adjacent citation is specific enough.
            if case .citationOnly(let refs) = items[i].kind, refs.allSatisfy({ $0.line == nil }),
               items[max(i, j)].precededByBlankLine {
                return false
            }
            if let cNum = items[i].listNumber, let clNum = items[j].listNumber, cNum != clNum {
                return false
            }
            if j < i, items[i].listNumber != nil, items[j].listNumber == nil {
                return false
            }
            if j > i, items[j].listNumber != nil, items[i].listNumber == nil {
                return false
            }
            return true
        }

        for i in items.indices {
            guard case .citationOnly(let citRefs) = items[i].kind else { continue }
            let canPrev = canAssociate(citationAt: i, withClaimAt: i - 1)
            let canNext = canAssociate(citationAt: i, withClaimAt: i + 1)
            let targetIndex: Int?
            if canPrev && canNext {
                let prevSeparatedByBlank = items[i].precededByBlankLine && !items[i + 1].precededByBlankLine
                let nextIsSameBulletBody = items[i - 1].hasBullet && items[i].hasBullet && !items[i + 1].hasBullet && !items[i + 1].precededByBlankLine
                targetIndex = (prevSeparatedByBlank || nextIsSameBulletBody) ? (i + 1) : (i - 1)
            } else if canPrev {
                targetIndex = i - 1
            } else if canNext {
                targetIndex = i + 1
            } else {
                targetIndex = nil
            }
            if let target = targetIndex, case .claim(let claimSummary, _) = items[target].kind {
                items[target].kind = .claim(summary: claimSummary, refs: citRefs)
            }
        }

        for item in items {
            let candidate: (summary: String, refs: [Reference])
            switch item.kind {
            case .inlineFinding(let summary, let refs):
                candidate = (summary, refs)
            case .claim(let summary, let refs) where !refs.isEmpty:
                candidate = (summary, refs)
            default:
                continue
            }
            synthesizedCount += 1

            var validRefs: [(file: InspectedFile, ref: Reference)] = []
            for ref in candidate.refs {
                let file = evidence.file(ref.path)
                    ?? (ref.path.contains("/") ? nil : evidence.files.first { ($0.path as NSString).lastPathComponent == ref.path })
                if let file {
                    let transmittedLineCount = min(file.excerptLineCount, file.lineCount)
                    if ref.line.map({ $0 >= 1 && $0 <= transmittedLineCount }) ?? true {
                        validRefs.append((file, ref))
                    }
                }
            }
            guard let primary = validRefs.first else { continue }
            let supporting = validRefs.dropFirst().map { $0.ref.display }
            let f = VerifiedFinding(
                file: primary.file.path,
                line: primary.ref.line,
                summary: String(candidate.summary.prefix(240)),
                supportingReferences: supporting,
                contentHash: primary.file.sha256
            )
            if !out.contains(where: { $0.fingerprint == f.fingerprint }) {
                out.append(f)
            }
        }
        return (out, synthesizedCount)
    }
}

// MARK: - Critic contract

public enum CriticNextAction: String, Codable, Sendable, CaseIterable {
    case complete = "COMPLETE"
    case `continue` = "CONTINUE"
    case retryExecution = "RETRY_EXECUTION"
    case rerouteWorker = "REROUTE_WORKER"
    case recoverContext = "RECOVER_CONTEXT"
    case requestUserInput = "REQUEST_USER_INPUT"
    case block = "BLOCK"
    case fail = "FAIL"
}

public struct CriticVerdict: Codable, Sendable, Equatable {
    public var objectiveStatus: String
    public var executionStatus: String
    public var evidenceStatus: String
    public var projectContextValid: Bool
    public var acceptanceCriteriaSatisfied: [String]
    public var acceptanceCriteriaOutstanding: [String]
    public var verifiedFindings: [String]
    public var unsupportedClaims: [String]
    public var blockingConditions: [String]
    public var remediation: [String]
    public var nextAction: CriticNextAction
    public var evidenceReferences: [String]
    public var revisedAnswer: String?

    enum CodingKeys: String, CodingKey {
        case objectiveStatus = "objective_status", executionStatus = "execution_status", evidenceStatus = "evidence_status"
        case projectContextValid = "project_context_valid"
        case acceptanceCriteriaSatisfied = "acceptance_criteria_satisfied"
        case acceptanceCriteriaOutstanding = "acceptance_criteria_outstanding"
        case verifiedFindings = "verified_findings", unsupportedClaims = "unsupported_claims"
        case blockingConditions = "blocking_conditions", remediation = "remediation", nextAction = "next_action"
        case evidenceReferences = "evidence_references", revisedAnswer = "revised_answer"
    }

    public init(objectiveStatus: String, executionStatus: String, evidenceStatus: String, projectContextValid: Bool,
                acceptanceCriteriaSatisfied: [String] = [], acceptanceCriteriaOutstanding: [String] = [],
                verifiedFindings: [String] = [], unsupportedClaims: [String] = [], blockingConditions: [String] = [],
                remediation: [String] = [], nextAction: CriticNextAction, evidenceReferences: [String] = [],
                revisedAnswer: String? = nil) {
        self.objectiveStatus = objectiveStatus
        self.executionStatus = executionStatus
        self.evidenceStatus = evidenceStatus
        self.projectContextValid = projectContextValid
        self.acceptanceCriteriaSatisfied = acceptanceCriteriaSatisfied
        self.acceptanceCriteriaOutstanding = acceptanceCriteriaOutstanding
        self.verifiedFindings = verifiedFindings
        self.unsupportedClaims = unsupportedClaims
        self.blockingConditions = blockingConditions
        self.remediation = remediation
        self.nextAction = nextAction
        self.evidenceReferences = evidenceReferences
        self.revisedAnswer = revisedAnswer
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        objectiveStatus = try c.decode(String.self, forKey: .objectiveStatus)
        executionStatus = try c.decode(String.self, forKey: .executionStatus)
        evidenceStatus = try c.decode(String.self, forKey: .evidenceStatus)
        projectContextValid = try c.decode(Bool.self, forKey: .projectContextValid)
        /// Lists may arrive as a single string; that is normalized, never treated as approval.
        func list(_ key: CodingKeys) throws -> [String] {
            if let a = try? c.decodeIfPresent([String].self, forKey: key) { return a ?? [] }
            if let one = try c.decodeIfPresent(String.self, forKey: key) {
                let t = one.trimmingCharacters(in: .whitespacesAndNewlines)
                return t.isEmpty || t.lowercased() == "none" ? [] : [t]
            }
            return []
        }
        acceptanceCriteriaSatisfied = try list(.acceptanceCriteriaSatisfied)
        acceptanceCriteriaOutstanding = try list(.acceptanceCriteriaOutstanding)
        verifiedFindings = try list(.verifiedFindings)
        unsupportedClaims = try list(.unsupportedClaims)
        blockingConditions = try list(.blockingConditions)
        remediation = try list(.remediation)
        nextAction = try c.decode(CriticNextAction.self, forKey: .nextAction)
        evidenceReferences = try list(.evidenceReferences)
        revisedAnswer = try c.decodeIfPresent(String.self, forKey: .revisedAnswer)
    }
}

public enum CriticParseResult: Codable, Sendable, Equatable {
    case valid(CriticVerdict)
    case invalid(reason: String)

    public var verdict: CriticVerdict? { if case .valid(let v) = self { v } else { nil } }
    public var invalidReason: String? { if case .invalid(let r) = self { r } else { nil } }
}

public enum CriticVerdictParser {
    static let objectiveStatuses: Set<String> = ["met", "partially_met", "unmet"]
    static let executionStatuses: Set<String> = ["executed", "partial", "not_executed", "failed"]
    static let evidenceStatuses: Set<String> = ["sufficient", "insufficient", "absent"]

    public static func parse(_ raw: String) -> CriticParseResult {
        let text = PlannerResponseContract.normalize(raw)
        let candidates = AgentPrompts.extractBalancedJSON(in: text, openChar: "{", closeChar: "}")
            .sorted { $0.count > $1.count }
        guard !candidates.isEmpty else { return .invalid(reason: "critic reply contains no JSON verdict") }
        var lastError = "critic JSON does not match the verdict schema"
        for candidate in candidates {
            do {
                let v = try JSONDecoder().decode(CriticVerdict.self, from: Data(candidate.utf8))
                if let problem = consistencyProblem(v) { lastError = problem; continue }
                return .valid(v)
            } catch {
                lastError = "critic JSON does not match the verdict schema (\(String(describing: error).prefix(120)))"
            }
        }
        return .invalid(reason: lastError)
    }

    static func consistencyProblem(_ v: CriticVerdict) -> String? {
        let o = v.objectiveStatus.lowercased(), e = v.executionStatus.lowercased(), ev = v.evidenceStatus.lowercased()
        guard objectiveStatuses.contains(o) else { return "objective_status '\(v.objectiveStatus)' is not one of met|partially_met|unmet" }
        guard executionStatuses.contains(e) else { return "execution_status '\(v.executionStatus)' is not allowed" }
        guard evidenceStatuses.contains(ev) else { return "evidence_status '\(v.evidenceStatus)' is not allowed" }
        if v.nextAction == .complete {
            if o != "met" { return "COMPLETE with objective_status \(o) is contradictory" }
            if e != "executed" { return "COMPLETE without execution is contradictory" }
            if ev != "sufficient" { return "COMPLETE without sufficient evidence is contradictory" }
            if !v.acceptanceCriteriaOutstanding.isEmpty || !v.blockingConditions.isEmpty {
                return "COMPLETE with outstanding criteria or blockers is contradictory"
            }
            if !v.projectContextValid { return "COMPLETE with invalid project context is contradictory" }
        }
        if (v.nextAction == .fail || v.nextAction == .block) && o == "met" {
            return "\(v.nextAction.rawValue) with objective_status 'met' is contradictory"
        }
        if o == "met" && (ev == "insufficient" || ev == "absent") {
            return "objective_status 'met' with evidence_status '\(v.evidenceStatus)' is contradictory"
        }
        return nil
    }
}

// MARK: - Metrics

public struct IterationMetrics: Codable, Sendable, Equatable {
    public var criteriaCompleted: Int
    public var criteriaRemaining: Int
    public var filesInspected: Int
    public var verifiedFindings: Int
    public var findingsResolved: Int
    public var testsExecuted: Int
    public var testsPassed: Int
    public var testsFailed: Int
    public var regressions: Int
    public var fabricatedReferences: Int
    public var unsupportedTechnologies: Int
    public var objectiveComplete: Bool
    public var tokensUsed: Int
    public var durationSeconds: Double
    public var blockers: [String]

    /// Share of acceptance criteria proven by Fleet. Nil when there is no supporting evidence at all,
    /// so the UI never shows a manufactured score.
    public var evidenceCompleteness: Double? {
        let total = criteriaCompleted + criteriaRemaining
        guard total > 0, filesInspected > 0 || testsExecuted > 0 || criteriaCompleted > 0 else { return nil }
        return Double(criteriaCompleted) / Double(total)
    }

    public static func from(_ v: DeliverableVerification, tokens: Int, duration: Double, objectiveComplete: Bool,
                            tests: [ToolExecutionEvidence], previousFindings: Set<String>) -> IterationMetrics {
        let current = Set(v.verifiedFindings.map(\.fingerprint))
        let testRuns = tests.filter(\.isTestRun)
        let extraComplete = (objectiveComplete && !v.criteriaSatisfied.contains(.objectiveAddressed)) ? 1 : 0
        let extraRemaining = (objectiveComplete && v.criteriaOutstanding.contains(.objectiveAddressed)) ? 1 : 0
        return IterationMetrics(criteriaCompleted: v.criteriaSatisfied.count + extraComplete,
                                criteriaRemaining: max(0, v.criteriaOutstanding.count - extraRemaining),
                                filesInspected: v.filesInspected, verifiedFindings: current.count,
                                findingsResolved: 0, testsExecuted: testRuns.count,
                                testsPassed: testRuns.filter { $0.exitCode == 0 }.count,
                                testsFailed: testRuns.filter { $0.exitCode != 0 }.count,
                                regressions: 0, // filled by the session from test deltas between iterations
                                fabricatedReferences: v.fabricatedReferences.count + v.foreignProjectReferences.count,
                                unsupportedTechnologies: v.unsupportedTechnologies.count, objectiveComplete: objectiveComplete,
                                tokensUsed: tokens, durationSeconds: duration, blockers: v.violations.map(\.gate.rawValue))
    }
}

public enum ProgressComparator {
    /// Substantive progress only: criteria, verified findings, tests, fewer blockers or fabrications.
    /// Wording, length and prompt structure never count.
    public static func hasMeasurableProgress(from prev: IterationMetrics, to cur: IterationMetrics, newFindings: Int) -> Bool {
        if cur.objectiveComplete && !prev.objectiveComplete { return true }
        if cur.criteriaCompleted > prev.criteriaCompleted { return true }
        if newFindings > 0 { return true }
        if cur.findingsResolved > prev.findingsResolved { return true }
        if cur.testsPassed > prev.testsPassed || cur.testsFailed < prev.testsFailed { return true }
        if cur.blockers.count < prev.blockers.count { return true }
        if cur.fabricatedReferences < prev.fabricatedReferences || cur.unsupportedTechnologies < prev.unsupportedTechnologies { return true }
        return false
    }
}

public enum TextSimilarity {
    static func shingles(_ text: String) -> Set<String> {
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard words.count >= 3 else { return Set(words) }
        return Set((0...(words.count - 3)).map { words[$0..<$0 + 3].joined(separator: " ") })
    }

    public static func jaccard(_ a: String, _ b: String) -> Double {
        let sa = shingles(a), sb = shingles(b)
        guard !sa.isEmpty || !sb.isEmpty else { return 1 }
        return Double(sa.intersection(sb).count) / Double(sa.union(sb).count)
    }
}

// MARK: - Iteration record & termination

public struct IterationRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(number)" }
    public var number: Int
    public var startedAt: Date
    public var finishedAt: Date
    public var promptVersion: String
    public var promptExcerpt: String
    public var worker: String
    public var model: String
    public var actions: [String]
    public var evidence: [String]
    public var metrics: IterationMetrics
    public var verification: DeliverableVerification
    public var criticVerdict: CriticVerdict?
    public var criticInvalidReason: String?
    public var rejectedClaims: [String]
    public var outcome: IntegrityOutcome
    public var reason: String
    public var deliverableExcerpt: String
    public var deliverableFingerprint: String
    public var measurableProgress: Bool
    public var criticMisclassified: Bool
}

public enum LoopStopReason: String, Codable, Sendable {
    case objectiveComplete = "objective_complete"
    case prerequisiteMissing = "prerequisite_missing"
    case blockerPersisted = "blocker_persisted"
    case invalidAssumptionsRecurred = "invalid_assumptions_recurred"
    case noMeasurableProgress = "no_measurable_progress"
    case repeatedOutput = "repeated_output"
    case iterationBudgetExhausted = "iteration_budget_exhausted"
    case pausedBudgetExhausted = "paused_budget_exhausted"
    case stoppedBudgetExhausted = "stopped_budget_exhausted"
    case tokenBudgetExhausted = "token_budget_exhausted"
    case timeBudgetExhausted = "time_budget_exhausted"
    case userAuthorizationRequired = "user_authorization_required"
    case integrityGateFailed = "integrity_gate_failed"
    case cancelled
}

public enum LoopTerminationEngine {
    /// Decides whether another iteration may run. Returns nil when it may.
    public static func evaluate(history: [IterationRecord], budget: ExecutionBudget, tokensUsed: Int,
                                elapsedSeconds: Double) -> (LoopStopReason, IntegrityOutcome, String)? {
        guard let last = history.last else { return nil }
        if last.outcome == .completed { return (.objectiveComplete, .completed, "objective verified complete") }
        if tokensUsed >= budget.maxTokens {
            return (.tokenBudgetExhausted, .blocked, "token budget exhausted (\(tokensUsed)/\(budget.maxTokens))")
        }
        if elapsedSeconds >= budget.maxSeconds {
            return (.timeBudgetExhausted, .blocked, String(format: "time budget exhausted (%.0fs/%.0fs)", elapsedSeconds, budget.maxSeconds))
        }
        if history.count >= 2 {
            let prev = history[history.count - 2]
            let sameBlockers = !last.metrics.blockers.isEmpty && last.metrics.blockers == prev.metrics.blockers
            if sameBlockers && history.count >= budget.maxSameBlockerRepeats {
                let tail = history.suffix(budget.maxSameBlockerRepeats)
                if tail.allSatisfy({ $0.metrics.blockers == last.metrics.blockers }) {
                    return (.blockerPersisted, .failed, "same blocker persisted: \(last.metrics.blockers.joined(separator: ", "))")
                }
            }
            if !last.verification.recurredRejectedClaims.isEmpty {
                return (.invalidAssumptionsRecurred, .invalid, "rejected assumptions recurred: \(last.verification.recurredRejectedClaims.prefix(3).joined(separator: ", "))")
            }
            if !last.measurableProgress && TextSimilarity.jaccard(last.deliverableExcerpt, prev.deliverableExcerpt) >= 0.9 {
                return (.repeatedOutput, .stagnated, "output repeated without measurable progress")
            }
            let tail = history.dropFirst().suffix(budget.maxNoProgressIterations)
            if tail.count >= budget.maxNoProgressIterations && tail.allSatisfy({ !$0.measurableProgress }) {
                return (.noMeasurableProgress, .stagnated, "no measurable progress across \(budget.maxNoProgressIterations) consecutive iterations")
            }
        }
        if history.count >= budget.maxIterations {
            return (.iterationBudgetExhausted, .failed, "iteration budget exhausted (\(history.count)/\(budget.maxIterations)) before verified completion")
        }
        return nil
    }
}

// MARK: - Adjudication

public struct IterationDecision: Codable, Sendable, Equatable {
    public var outcome: IntegrityOutcome
    public var nextAction: CriticNextAction
    public var reason: String
    public var criticAccepted: Bool
    public var criticMisclassified: Bool
}

public enum CompletionAdjudicator {
    /// Deterministic verification is authoritative; the critic can only add remaining work or
    /// confirm completion once every mandatory gate and deterministic criterion has passed.
    public static func decide(contract: ObjectiveContract, verification: DeliverableVerification,
                              critic: CriticParseResult) -> IterationDecision {
        let criticSaysComplete = critic.verdict?.nextAction == .complete
        if let first = verification.violations.first {
            let outcome = first.gate.classification
            return IterationDecision(outcome: outcome, nextAction: outcome == .blocked ? .block : .fail,
                                     reason: "mandatory gate \(first.gate.rawValue): \(first.detail)",
                                     criticAccepted: false, criticMisclassified: criticSaysComplete)
        }
        guard let v = critic.verdict else {
            return IterationDecision(outcome: .continuing, nextAction: .continue,
                                     reason: "critic verdict invalid and not treated as approval: \(critic.invalidReason ?? "unknown")",
                                     criticAccepted: false, criticMisclassified: false)
        }
        if !v.projectContextValid {
            return IterationDecision(outcome: .recovering, nextAction: .recoverContext,
                                     reason: v.blockingConditions.first ?? "critic reports invalid project context",
                                     criticAccepted: true, criticMisclassified: false)
        }
        let deterministicOutstanding = verification.criteriaOutstanding.filter { $0 != .objectiveAddressed }
        switch v.nextAction {
        case .complete:
            if !deterministicOutstanding.isEmpty {
                return IterationDecision(outcome: .continuing, nextAction: .continue,
                                         reason: "critic said COMPLETE but criteria are unproven: \(deterministicOutstanding.map(\.rawValue).joined(separator: ", "))",
                                         criticAccepted: false, criticMisclassified: true)
            }
            return IterationDecision(outcome: .completed, nextAction: .complete, reason: "verified complete: all gates passed and critic confirmed",
                                     criticAccepted: true, criticMisclassified: false)
        case .continue, .retryExecution, .rerouteWorker:
            return IterationDecision(outcome: .continuing, nextAction: v.nextAction,
                                     reason: v.remediation.first.map { "critic requested more work: \($0)" } ?? "critic requested another iteration",
                                     criticAccepted: true, criticMisclassified: false)
        case .recoverContext:
            return IterationDecision(outcome: .recovering, nextAction: .recoverContext, reason: "critic reports invalid project context",
                                     criticAccepted: true, criticMisclassified: false)
        case .requestUserInput:
            // Only a genuine need for the user (authorization, credentials, a decision) stops the loop;
            // "more work is needed" is remaining work, not user input.
            let needsUser = (v.blockingConditions + v.remediation).contains { text in
                ["authoriz", "permission", "approv", "credential", "password", "token", "which ", "choose", "clarif", "confirm", "decide"]
                    .contains { text.lowercased().contains($0) }
            }
            if !needsUser {
                return IterationDecision(outcome: .continuing, nextAction: .continue,
                                         reason: "critic asked for input but described remaining work: \(v.remediation.first ?? v.blockingConditions.first ?? "")",
                                         criticAccepted: true, criticMisclassified: false)
            }
            return IterationDecision(outcome: .awaitingUser, nextAction: .requestUserInput,
                                     reason: v.blockingConditions.first ?? "critic needs user input", criticAccepted: true, criticMisclassified: false)
        case .block:
            return IterationDecision(outcome: .blocked, nextAction: .block, reason: v.blockingConditions.first ?? "critic blocked the run",
                                     criticAccepted: true, criticMisclassified: false)
        case .fail:
            return IterationDecision(outcome: .failed, nextAction: .fail, reason: v.blockingConditions.first ?? "critic failed the run",
                                     criticAccepted: true, criticMisclassified: false)
        }
    }
}

// MARK: - Context ledger

public enum ContextProvenance: String, Codable, Sendable, CaseIterable {
    case verifiedRepositoryFact = "verified_repository_fact"
    case userInstruction = "user_instruction"
    case modelHypothesis = "model_hypothesis"
    case executionEvidence = "execution_evidence"
    case unverifiedAssertion = "unverified_assertion"
    case rejectedFinding = "rejected_finding"

    public var isAuthoritative: Bool { self == .verifiedRepositoryFact || self == .userInstruction || self == .executionEvidence }
}

public struct ContextEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let projectID: String
    public let runID: String
    public let iteration: Int
    public let provenance: ContextProvenance
    public let content: String
    public let createdAt: Date
    public var quarantined: Bool
    public var quarantineReason: String?
}

/// Per-project store of context with provenance. Only verified entries become authoritative.
public struct ProjectContextLedger: Codable, Sendable, Equatable {
    public let projectID: String
    public private(set) var entries: [ContextEntry] = []

    public init(projectID: String) { self.projectID = projectID }

    @discardableResult
    public mutating func record(_ content: String, provenance: ContextProvenance, runID: String, iteration: Int,
                                projectID owner: String) throws(FleetError) -> ContextEntry {
        guard owner == projectID else {
            throw FleetError("cross-project contamination: context for \(owner) cannot enter ledger \(projectID)")
        }
        let e = ContextEntry(id: UUID().uuidString, projectID: owner, runID: runID, iteration: iteration,
                             provenance: provenance, content: content, createdAt: Date(), quarantined: false, quarantineReason: nil)
        entries.append(e)
        return e
    }

    /// Only verified facts, user instructions and execution evidence, never quarantined.
    public var authoritativeContext: [ContextEntry] {
        entries.filter { $0.provenance.isAuthoritative && !$0.quarantined }
    }

    public var rejectedClaims: [String] {
        var seen = Set<String>()
        return entries.filter { $0.provenance == .rejectedFinding }.map(\.content).filter { seen.insert($0.lowercased()).inserted }
    }

    /// Quarantines a run's outputs without deleting them; rejected findings stay active so they cannot return.
    public mutating func quarantine(runID: String, reason: String) {
        for i in entries.indices where entries[i].runID == runID && entries[i].provenance != .rejectedFinding
            && entries[i].provenance != .userInstruction {
            entries[i].quarantined = true
            entries[i].quarantineReason = reason
        }
    }

    public var quarantinedCount: Int { entries.filter(\.quarantined).count }
}

// MARK: - Learning eligibility

public enum FailureAttribution: String, Codable, Sendable, CaseIterable {
    case none
    case modelReasoning = "model_reasoning"
    case missingContext = "missing_context"
    case toolExecution = "tool_execution"
    case workerInfrastructure = "worker_infrastructure"
    case repositoryAccess = "repository_access"
    case orchestrationDefect = "orchestration_defect"
    case criticMisclassification = "critic_misclassification"
}

public enum LearningEligibilityPolicy {
    public static func attribute(outcome: IntegrityOutcome, violations: [GateViolation], criticMisclassified: Bool) -> FailureAttribution {
        if outcome == .completed { return .none }
        let gates = Set(violations.map(\.gate))
        if gates.contains(where: { [.repositoryNotFound, .repositoryInaccessible, .workingDirectoryIncorrect, .permissionFailure, .commitMismatch, .projectIdentityMismatch].contains($0) }) {
            return .repositoryAccess
        }
        if gates.contains(.workerUnavailable) { return .workerInfrastructure }
        if gates.contains(.toolsUnavailable) { return .toolExecution }
        if gates.contains(.zeroFilesInspected) || gates.contains(.crossProjectContamination) { return .orchestrationDefect }
        if gates.contains(.acknowledgedInability) { return .missingContext }
        if criticMisclassified { return .criticMisclassification }
        if !gates.isEmpty { return .modelReasoning }
        return .modelReasoning
    }

    /// Only verified, completed runs may become positive examples or credit a model.
    public static func isPositiveExample(outcome: IntegrityOutcome, verification: DeliverableVerification?) -> Bool {
        outcome == .completed && verification?.verdict == .passed
    }
}

/// Project-isolated, verification-based model performance, used to order workers.
public struct VerifiedRoutingHistory: Codable, Sendable, Equatable {
    public struct Stats: Codable, Sendable, Equatable {
        public var verifiedSuccesses = 0
        public var failures = 0
        public var criticMisclassifications = 0
        public var rate: Double { Double(verifiedSuccesses + 1) / Double(verifiedSuccesses + failures + 2) }
    }
    public let projectID: String
    public private(set) var byModel: [String: Stats] = [:]

    public init(projectID: String) { self.projectID = projectID }

    public mutating func record(model: String, role: String, outcome: IntegrityOutcome, attribution: FailureAttribution) {
        var s = byModel[model] ?? Stats()
        if outcome == .completed { s.verifiedSuccesses += 1 }
        else if role == "critic" && attribution == .criticMisclassification { s.criticMisclassifications += 1; s.failures += 1 }
        else if [.modelReasoning, .criticMisclassification].contains(attribution) { s.failures += 1 }
        // Infrastructure, repository and orchestration failures are not the model's fault.
        byModel[model] = s
    }

    public func rate(_ model: String) -> Double { byModel[model]?.rate ?? 0.5 }
}
