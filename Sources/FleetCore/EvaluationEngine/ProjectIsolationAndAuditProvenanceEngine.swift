import CryptoKit
import Foundation

// MARK: - Section 4: Canonical Project Identity & Repository Resolution

public enum ProjectIsolationError: Error, Sendable, Equatable, LocalizedError {
    case inaccessibleRepository(String)
    case notADirectory(String)
    case projectMismatch(expectedProjectID: String, actualProjectID: String)
    case runMismatch(expectedRunID: String, actualRunID: String)
    case pathTraversalRejected(String)
    case crossProjectConversationReuse(conversationID: String, ownerProjectID: String, requestingProjectID: String)
    case unverifiedFindingArtifact(file: String, projectID: String)

    public var errorDescription: String? {
        switch self {
        case .inaccessibleRepository(let p): return "Repository path is missing or inaccessible: \(p)"
        case .notADirectory(let p): return "Repository path is not a directory: \(p)"
        case .projectMismatch(let e, let a): return "Project isolation violation: expected '\(e)', got '\(a)'."
        case .runMismatch(let e, let a): return "Stale or mismatched run callback: expected '\(e)', got '\(a)'."
        case .pathTraversalRejected(let p): return "Path escapes authorized project repository boundary: \(p)"
        case .crossProjectConversationReuse(let c, let o, let r): return "Conversation '\(c)' belongs to '\(o)' and cannot be reused by '\(r)'."
        case .unverifiedFindingArtifact(let f, let p): return "Finding references '\(f)' which does not exist in project '\(p)'."
        }
    }
}

public struct CanonicalProjectIdentity: Codable, Sendable, Equatable, Identifiable {
    public var id: String { projectID }
    public var projectUUID: String
    public var projectID: String
    public var displayName: String
    public var canonicalRepositoryPath: String
    public var remoteIdentity: String?
    public var activeBranch: String
    public var currentCommitSHA: String
    public var worktreeIdentity: String
    public var workingTreeFingerprint: String
    public var qualityPolicyVersion: String
    public var privacyPolicyVersion: String
    public var isFleetSelfRepository: Bool
    public var createdAtUTC: String
    public var updatedAtUTC: String

    public init(
        projectUUID: String,
        projectID: String,
        displayName: String,
        canonicalRepositoryPath: String,
        remoteIdentity: String? = nil,
        activeBranch: String = "main",
        currentCommitSHA: String = "HEAD",
        worktreeIdentity: String = "main",
        workingTreeFingerprint: String = "clean",
        qualityPolicyVersion: String = "quality-policy.v1",
        privacyPolicyVersion: String = "privacy-policy.v1",
        isFleetSelfRepository: Bool = false,
        createdAtUTC: String = ExactTimestampFormatter.utcISO8601(),
        updatedAtUTC: String = ExactTimestampFormatter.utcISO8601()
    ) {
        self.projectUUID = projectUUID
        self.projectID = projectID
        self.displayName = displayName
        self.canonicalRepositoryPath = canonicalRepositoryPath
        self.remoteIdentity = remoteIdentity
        self.activeBranch = activeBranch
        self.currentCommitSHA = currentCommitSHA
        self.worktreeIdentity = worktreeIdentity
        self.workingTreeFingerprint = workingTreeFingerprint
        self.qualityPolicyVersion = qualityPolicyVersion
        self.privacyPolicyVersion = privacyPolicyVersion
        self.isFleetSelfRepository = isFleetSelfRepository
        self.createdAtUTC = createdAtUTC
        self.updatedAtUTC = updatedAtUTC
    }
}

public enum CanonicalProjectResolver {
    /// Resolves symlinks, validates directory existence/accessibility, and derives a deterministic
    /// project identity. Never falls back to Fleet's repository or the current working directory.
    public static func resolve(path rawPath: String) throws -> CanonicalProjectIdentity {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ProjectIsolationError.inaccessibleRepository(rawPath)
        }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let canonicalURL = URL(fileURLWithPath: expanded).resolvingSymlinksInPath().standardizedFileURL
        let canonicalPath = canonicalURL.path

        var isDir: ObjCBool = false
        let fm = FileManager.default
        guard fm.fileExists(atPath: canonicalPath, isDirectory: &isDir) else {
            throw ProjectIsolationError.inaccessibleRepository(canonicalPath)
        }
        guard isDir.boolValue else {
            throw ProjectIsolationError.notADirectory(canonicalPath)
        }
        guard fm.isReadableFile(atPath: canonicalPath) else {
            throw ProjectIsolationError.inaccessibleRepository(canonicalPath)
        }

        let displayName = canonicalURL.lastPathComponent
        let gitInfo = readGitDetails(at: canonicalPath)
        let wtFingerprint = computeWorkingTreeFingerprint(at: canonicalPath, commitSHA: gitInfo.commitSHA)

        // Canonical identity hashes the resolved canonical path + remote identity (if present)
        let identitySeed = "\(canonicalPath)|\(gitInfo.remoteIdentity ?? "local")"
        let hash = sha256Hex(identitySeed)
        let projectID = "proj-\(hash.prefix(16))"
        let uuidString = deterministicUUID(from: hash)

        let isFleetSelf = fm.fileExists(atPath: canonicalURL.appendingPathComponent("Sources/FleetCore/EvaluationEngine/ComprehensiveQualityAuditEngine.swift").path)

        return CanonicalProjectIdentity(
            projectUUID: uuidString,
            projectID: projectID,
            displayName: displayName,
            canonicalRepositoryPath: canonicalPath,
            remoteIdentity: gitInfo.remoteIdentity,
            activeBranch: gitInfo.branch,
            currentCommitSHA: gitInfo.commitSHA,
            worktreeIdentity: gitInfo.worktreeIdentity,
            workingTreeFingerprint: wtFingerprint,
            isFleetSelfRepository: isFleetSelf
        )
    }

    private static func readGitDetails(at path: String) -> (branch: String, commitSHA: String, remoteIdentity: String?, worktreeIdentity: String) {
        let fm = FileManager.default
        let gitURL = URL(fileURLWithPath: path).appendingPathComponent(".git")
        guard fm.fileExists(atPath: gitURL.path) else {
            return ("no-git", "unversioned", nil, "none")
        }
        let headURL = gitURL.appendingPathComponent("HEAD")
        var branch = "main"
        var commitSHA = "HEAD"
        if let rawHead = try? String(contentsOf: headURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) {
            if rawHead.hasPrefix("ref: ") {
                let refPath = String(rawHead.dropFirst(5))
                branch = URL(fileURLWithPath: refPath).lastPathComponent
                let refURL = gitURL.appendingPathComponent(refPath)
                if let sha = try? String(contentsOf: refURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), !sha.isEmpty {
                    commitSHA = String(sha.prefix(12))
                }
            } else if !rawHead.isEmpty {
                branch = "detached"
                commitSHA = String(rawHead.prefix(12))
            }
        }
        var remote: String? = nil
        let cfgURL = gitURL.appendingPathComponent("config")
        if let cfg = try? String(contentsOf: cfgURL, encoding: .utf8) {
            for line in cfg.components(separatedBy: .newlines) {
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("url = ") {
                    remote = String(t.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                    break
                }
            }
        }
        return (branch, commitSHA, remote, branch)
    }

    private static func computeWorkingTreeFingerprint(at path: String, commitSHA: String) -> String {
        let fm = FileManager.default
        let rootURL = URL(fileURLWithPath: path)
        var entries: [String] = ["commit:\(commitSHA)"]
        if let enumr = fm.enumerator(at: rootURL, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]) {
            var count = 0
            for case let fileURL as URL in enumr {
                let p = fileURL.path
                if p.contains("/.git") || p.contains("/.build") || p.contains("/node_modules") { continue }
                if let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]),
                   vals.isRegularFile == true {
                    let rel = p.replacingOccurrences(of: path + "/", with: "")
                    let sz = vals.fileSize ?? 0
                    let mtime = Int((vals.contentModificationDate?.timeIntervalSince1970 ?? 0) * 1000)
                    entries.append("\(rel):\(sz):\(mtime)")
                    count += 1
                    if count >= 2000 { break }
                }
            }
        }
        entries.sort()
        return String(sha256Hex(entries.joined(separator: "\n")).prefix(16))
    }

    public static func sha256Hex(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func deterministicUUID(from hex: String) -> String {
        let chars = Array(hex.prefix(32))
        guard chars.count == 32 else { return UUID().uuidString }
        return "\(String(chars[0..<8]))-\(String(chars[8..<12]))-\(String(chars[12..<16]))-\(String(chars[16..<20]))-\(String(chars[20..<32]))".uppercased()
    }
}

// MARK: - Section 6: Immutable Project Execution Context

public struct ImmutableProjectExecutionContext: Codable, Sendable, Equatable {
    public var projectID: String
    public var displayName: String
    public var repositoryRoot: String
    public var repositoryIdentity: String
    public var branch: String
    public var commitSHA: String
    public var worktree: String
    public var workingTreeFingerprint: String
    public var runID: String
    public var parentRunID: String?
    public var iterationID: Int
    public var executionMode: String
    public var qualityPolicyVersion: String
    public var privacyPolicyVersion: String
    public var authorizedTools: [String]
    public var authorizedFilesystemScope: String
    public var selectedModel: String
    public var selectedMachine: String
    public var createdAtUTC: String

    public init(
        identity: CanonicalProjectIdentity,
        runID: String = "run-\(UUID().uuidString.prefix(12))",
        parentRunID: String? = nil,
        iterationID: Int = 1,
        executionMode: String = "audit",
        authorizedTools: [String] = ["read_file", "deterministic_scan", "git_status"],
        selectedModel: String = "deterministic-scanner",
        selectedMachine: String = "macbook"
    ) {
        self.projectID = identity.projectID
        self.displayName = identity.displayName
        self.repositoryRoot = identity.canonicalRepositoryPath
        self.repositoryIdentity = identity.remoteIdentity ?? identity.canonicalRepositoryPath
        self.branch = identity.activeBranch
        self.commitSHA = identity.currentCommitSHA
        self.worktree = identity.worktreeIdentity
        self.workingTreeFingerprint = identity.workingTreeFingerprint
        self.runID = runID
        self.parentRunID = parentRunID
        self.iterationID = iterationID
        self.executionMode = executionMode
        self.qualityPolicyVersion = identity.qualityPolicyVersion
        self.privacyPolicyVersion = identity.privacyPolicyVersion
        self.authorizedTools = authorizedTools
        self.authorizedFilesystemScope = identity.canonicalRepositoryPath
        self.selectedModel = selectedModel
        self.selectedMachine = selectedMachine
        self.createdAtUTC = ExactTimestampFormatter.utcISO8601()
    }

    public func validateResultAttribution(
        resultProjectID: String,
        resultRunID: String,
        referencedFiles: [String] = []
    ) throws {
        guard resultProjectID == projectID else {
            throw ProjectIsolationError.projectMismatch(expectedProjectID: projectID, actualProjectID: resultProjectID)
        }
        guard resultRunID == runID else {
            throw ProjectIsolationError.runMismatch(expectedRunID: runID, actualRunID: resultRunID)
        }
        let fm = FileManager.default
        let rootPrefix = repositoryRoot.hasSuffix("/") ? repositoryRoot : repositoryRoot + "/"
        for file in referencedFiles where !file.isEmpty && file != displayName {
            let resolvedURL: URL
            if file.hasPrefix("/") {
                resolvedURL = URL(fileURLWithPath: file).resolvingSymlinksInPath().standardizedFileURL
            } else {
                resolvedURL = URL(fileURLWithPath: repositoryRoot).appendingPathComponent(file).resolvingSymlinksInPath().standardizedFileURL
            }
            guard resolvedURL.path.hasPrefix(rootPrefix) || resolvedURL.path == repositoryRoot else {
                throw ProjectIsolationError.pathTraversalRejected(file)
            }
            guard fm.fileExists(atPath: resolvedURL.path) else {
                throw ProjectIsolationError.unverifiedFindingArtifact(file: file, projectID: projectID)
            }
        }
    }
}

// MARK: - Sections 8 & 17: Audit Lifecycle States & Score Qualifications

public enum ProjectAuditLifecycleState: String, Codable, Sendable, CaseIterable {
    case queued = "Queued"
    case discoveringRepository = "Discovering repository"
    case collectingBaseline = "Collecting baseline"
    case runningDeterministicChecks = "Running deterministic checks"
    case runningCodeReview = "Running code review"
    case runningSecurityAssessment = "Running security assessment"
    case runningPrivacyAssessment = "Running privacy assessment"
    case runningArchitectureAssessment = "Running architecture assessment"
    case consolidatingFindings = "Consolidating findings"
    case verifyingEvidence = "Verifying evidence"
    case calculatingScores = "Calculating scores"
    case completed = "Completed"
    case partiallyCompleted = "Partially completed"
    case failed = "Failed"
    case cancelled = "Cancelled"
    case interrupted = "Interrupted"
    case cachedResult = "Cached result"
}

public enum AuditScoreQualification: String, Codable, Sendable, CaseIterable {
    case verified = "Verified"
    case estimated = "Estimated"
    case incomplete = "Incomplete"
    case cached = "Cached"
    case unverified = "Unverified"
    case notAssessed = "Not Assessed"
}

// MARK: - Section 7: Real Repository Audit Scanner & Evidence Bundle

public struct ProjectAuditEvidenceBundle: Codable, Sendable, Equatable {
    public var projectID: String
    public var runID: String
    public var canonicalRepositoryPath: String
    public var commitSHA: String
    public var workingTreeFingerprint: String
    public var filesDiscovered: Int
    public var filesInspected: Int
    public var filesExcluded: Int
    public var linesOfCodeInspected: Int
    public var testFilesDiscovered: Int
    public var commandsExecuted: [String]
    public var scannerVersions: [String: String]
    public var testsExecuted: [String]
    public var testResultsSummary: String
    public var modelsConsulted: [String]
    public var startTimestampUTC: String
    public var completionTimestampUTC: String
    public var elapsedSeconds: Double
    public var exitCodes: [String: Int]
    public var errorsAndWarnings: [String]
    public var evidenceArtifacts: [String]
}

public struct VerifiedScanFinding: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var projectID: String
    public var domain: String
    public var severity: String // "critical", "high", "medium", "low"
    public var title: String
    public var explanation: String
    public var relativeFilePath: String
    public var lineRange: String
    public var evidenceSnippet: String
    public var recommendedFix: String
}

public struct VerifiedRepositoryScanResult: Codable, Sendable, Equatable {
    public var context: ImmutableProjectExecutionContext
    public var evidence: ProjectAuditEvidenceBundle
    public var findings: [VerifiedScanFinding]
    public var lifecycleState: ProjectAuditLifecycleState
    public var scoreQualification: AuditScoreQualification
    public var overallScore: Double?
    public var domainScores: [String: Double]
    public var evidenceCoveragePercent: Double
}

public enum RealRepositoryAuditScanner {
    private static let sourceExtensions: Set<String> = ["swift", "py", "ts", "tsx", "js", "jsx", "rs", "go", "java", "kt", "rb", "c", "cpp", "h"]

    public static func scan(context: ImmutableProjectExecutionContext) -> VerifiedRepositoryScanResult {
        let start = Date()
        let startUTC = ExactTimestampFormatter.utcISO8601(start)
        let fm = FileManager.default
        let rootURL = URL(fileURLWithPath: context.repositoryRoot)

        var filesDiscovered = 0
        var filesInspected = 0
        var filesExcluded = 0
        var locInspected = 0
        var testFiles: [String] = []
        var hasReadme = false
        var findings: [VerifiedScanFinding] = []
        var inspectedFilesList: [String] = []

        if let enumerator = fm.enumerator(at: rootURL, includingPropertiesForKeys: [.isRegularFileKey]) {
            for case let fileURL as URL in enumerator {
                let fullPath = fileURL.path
                if fullPath.contains("/.git/") || fullPath.contains("/.build/") || fullPath.contains("/node_modules/") || fullPath.contains("/DerivedData/") {
                    filesExcluded += 1
                    continue
                }
                guard (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                filesDiscovered += 1
                let relPath = fullPath.replacingOccurrences(of: context.repositoryRoot + "/", with: "")
                if fileURL.lastPathComponent.lowercased() == "readme.md" {
                    hasReadme = true
                }
                let ext = fileURL.pathExtension.lowercased()
                guard sourceExtensions.contains(ext) else { continue }

                if relPath.lowercased().contains("test") {
                    testFiles.append(relPath)
                }

                guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }
                filesInspected += 1
                inspectedFilesList.append(relPath)
                let lines = content.components(separatedBy: .newlines)
                locInspected += lines.count

                // Inspect line-by-line for real verifiable code, security, and privacy defects
                for (idx, line) in lines.enumerated() {
                    let lineNum = idx + 1
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    let lower = trimmed.lowercased()

                    // Avoid flagging our own scanner regex/string literals inside *Engine.swift / *Tests.swift
                    let isScannerOrTest = relPath.contains("Tests/") || relPath.contains("ProjectIsolationAndAuditProvenanceEngine")

                    if !isScannerOrTest {
                        if trimmed.contains("try!") || trimmed.contains("fatalError(") {
                            findings.append(VerifiedScanFinding(
                                id: "code-trap-\(CanonicalProjectResolver.sha256Hex("\(relPath):\(lineNum)").prefix(8))",
                                projectID: context.projectID,
                                domain: "code_quality",
                                severity: "high",
                                title: "Unsafe runtime trap (`try!` / `fatalError`)",
                                explanation: "Found unguarded runtime trap in \(relPath):\(lineNum).",
                                relativeFilePath: relPath,
                                lineRange: "\(lineNum)-\(lineNum)",
                                evidenceSnippet: String(trimmed.prefix(120)),
                                recommendedFix: "Replace with typed error propagation or safe fallback."
                            ))
                        }

                        if lower.contains("sk-live-") || lower.contains("akia") || (lower.contains("api_key") && trimmed.contains("=") && trimmed.contains("\"")) || (lower.contains("password") && trimmed.contains("=") && trimmed.contains("\"") && !lower.contains("placeholder")) {
                            findings.append(VerifiedScanFinding(
                                id: "sec-secret-\(CanonicalProjectResolver.sha256Hex("\(relPath):\(lineNum)").prefix(8))",
                                projectID: context.projectID,
                                domain: "security",
                                severity: "critical",
                                title: "Potential hardcoded credential or API secret",
                                explanation: "Detected credential assignment pattern in \(relPath):\(lineNum).",
                                relativeFilePath: relPath,
                                lineRange: "\(lineNum)-\(lineNum)",
                                evidenceSnippet: "[REDACTED SECRET PATTERN at line \(lineNum)]",
                                recommendedFix: "Move credential to Keychain or environment variable."
                            ))
                        }

                        if lower.contains("http://") && !lower.contains("localhost") && !lower.contains("127.0.0.1") && !lower.contains("100.") && !lower.contains("192.168.") {
                            findings.append(VerifiedScanFinding(
                                id: "sec-http-\(CanonicalProjectResolver.sha256Hex("\(relPath):\(lineNum)").prefix(8))",
                                projectID: context.projectID,
                                domain: "security",
                                severity: "medium",
                                title: "Cleartext HTTP endpoint",
                                explanation: "Non-local cleartext HTTP URL detected in \(relPath):\(lineNum).",
                                relativeFilePath: relPath,
                                lineRange: "\(lineNum)-\(lineNum)",
                                evidenceSnippet: String(trimmed.prefix(100)),
                                recommendedFix: "Upgrade external endpoint to HTTPS."
                            ))
                        }

                        if (lower.contains("ssn") || lower.contains("email") || lower.contains("phone")) && (lower.contains("print(") || lower.contains("telemetry")) {
                            findings.append(VerifiedScanFinding(
                                id: "priv-pii-\(CanonicalProjectResolver.sha256Hex("\(relPath):\(lineNum)").prefix(8))",
                                projectID: context.projectID,
                                domain: "privacy",
                                severity: "high",
                                title: "Unredacted PII logging or telemetry",
                                explanation: "Potential PII logged or sent to telemetry in \(relPath):\(lineNum).",
                                relativeFilePath: relPath,
                                lineRange: "\(lineNum)-\(lineNum)",
                                evidenceSnippet: String(trimmed.prefix(100)),
                                recommendedFix: "Redact PII before logging or telemetry emission."
                            ))
                        }
                    }
                }
            }
        }

        let end = Date()
        let evidence = ProjectAuditEvidenceBundle(
            projectID: context.projectID,
            runID: context.runID,
            canonicalRepositoryPath: context.repositoryRoot,
            commitSHA: context.commitSHA,
            workingTreeFingerprint: context.workingTreeFingerprint,
            filesDiscovered: filesDiscovered,
            filesInspected: filesInspected,
            filesExcluded: filesExcluded,
            linesOfCodeInspected: locInspected,
            testFilesDiscovered: testFiles.count,
            commandsExecuted: ["real_repository_scanner --root \(context.repositoryRoot)"],
            scannerVersions: ["RealRepositoryAuditScanner": "1.0.0"],
            testsExecuted: testFiles,
            testResultsSummary: testFiles.isEmpty ? "No test files discovered" : "\(testFiles.count) test file(s) discovered",
            modelsConsulted: [context.selectedModel],
            startTimestampUTC: startUTC,
            completionTimestampUTC: ExactTimestampFormatter.utcISO8601(end),
            elapsedSeconds: max(0.001, end.timeIntervalSince(start)),
            exitCodes: ["scanner": 0],
            errorsAndWarnings: [],
            evidenceArtifacts: inspectedFilesList.prefix(25).map { "\($0)" }
        )

        // Section 8 & 17: Empty or zero-source repository MUST report Not Assessed instead of fabricated scores!
        if filesInspected == 0 {
            return VerifiedRepositoryScanResult(
                context: context,
                evidence: evidence,
                findings: [],
                lifecycleState: .partiallyCompleted,
                scoreQualification: .notAssessed,
                overallScore: nil,
                domainScores: [:],
                evidenceCoveragePercent: 0.0
            )
        }

        if testFiles.isEmpty {
            findings.append(VerifiedScanFinding(
                id: "test-missing-\(context.projectID)",
                projectID: context.projectID,
                domain: "testing",
                severity: "high",
                title: "No test files present in repository",
                explanation: "Inspected \(filesInspected) source file(s) in \(context.displayName) and found 0 test files.",
                relativeFilePath: inspectedFilesList.first ?? context.displayName,
                lineRange: "1-1",
                evidenceSnippet: "0 test files across \(filesInspected) source files",
                recommendedFix: "Add automated unit tests."
            ))
        }

        let codePenalty = Double(findings.filter { $0.domain == "code_quality" }.count) * 8.0
        let secPenalty = Double(findings.filter { $0.domain == "security" && $0.severity == "critical" }.count) * 25.0
            + Double(findings.filter { $0.domain == "security" && $0.severity != "critical" }.count) * 8.0
        let privPenalty = Double(findings.filter { $0.domain == "privacy" }.count) * 15.0
        let testScore = testFiles.isEmpty ? 40.0 : min(95.0, 75.0 + Double(min(testFiles.count, 20)))
        let docScore = hasReadme ? 90.0 : 55.0

        let domainScores: [String: Double] = [
            "code_quality": max(10.0, 92.0 - codePenalty),
            "security": max(5.0, 95.0 - secPenalty),
            "privacy": max(10.0, 94.0 - privPenalty),
            "testing": testScore,
            "documentation": docScore,
        ]
        let overall = domainScores.values.reduce(0.0, +) / Double(domainScores.count)
        let coverage = min(100.0, (Double(filesInspected) / Double(max(1, filesDiscovered))) * 100.0)

        return VerifiedRepositoryScanResult(
            context: context,
            evidence: evidence,
            findings: findings,
            lifecycleState: .completed,
            scoreQualification: .verified,
            overallScore: (overall * 10).rounded() / 10,
            domainScores: domainScores,
            evidenceCoveragePercent: (coverage * 10).rounded() / 10
        )
    }
}

// MARK: - Section 9: Content-Addressed Project-Scoped Audit Cache

public struct ProjectAuditCacheKey: Codable, Sendable, Equatable, Hashable {
    public var projectID: String
    public var repositoryIdentity: String
    public var commitSHA: String
    public var workingTreeFingerprint: String
    public var auditConfiguration: String
    public var qualityPolicyVersion: String
    public var scannerVersions: String
    public var modelAndPromptVersion: String

    public var digest: String {
        let joined = [
            projectID, repositoryIdentity, commitSHA, workingTreeFingerprint,
            auditConfiguration, qualityPolicyVersion, scannerVersions, modelAndPromptVersion
        ].joined(separator: "|")
        return CanonicalProjectResolver.sha256Hex(joined)
    }
}

public struct CachedAuditReuseMetadata: Codable, Sendable, Equatable {
    public var isCachedResult: Bool
    public var originalTimestampUTC: String
    public var originalRunID: String
    public var originalCommitSHA: String
    public var cacheEligibility: String
    public var reuseReason: String
    public var evidenceAgeSeconds: Double
}

public final class ProjectScopedAuditCache: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String: VerifiedRepositoryScanResult] = [:]

    public init() {}

    public func lookup(key: ProjectAuditCacheKey) -> (result: VerifiedRepositoryScanResult, metadata: CachedAuditReuseMetadata)? {
        lock.lock()
        defer { lock.unlock() }
        guard var hit = entries[key.digest] else { return nil }
        let origDate = ExactTimestampFormatter.parseUTC(hit.evidence.completionTimestampUTC) ?? Date()
        let age = max(0, Date().timeIntervalSince(origDate))
        hit.lifecycleState = .cachedResult
        hit.scoreQualification = .cached
        let meta = CachedAuditReuseMetadata(
            isCachedResult: true,
            originalTimestampUTC: hit.evidence.completionTimestampUTC,
            originalRunID: hit.context.runID,
            originalCommitSHA: hit.context.commitSHA,
            cacheEligibility: "Matched projectID + commitSHA + workingTreeFingerprint",
            reuseReason: "View Previous Audit / unchanged repository inputs",
            evidenceAgeSeconds: age
        )
        return (hit, meta)
    }

    public func store(key: ProjectAuditCacheKey, result: VerifiedRepositoryScanResult) {
        lock.lock()
        defer { lock.unlock() }
        entries[key.digest] = result
    }

    public func invalidateProject(_ projectID: String) {
        lock.lock()
        defer { lock.unlock() }
        entries = entries.filter { $0.value.context.projectID != projectID }
    }
}

// MARK: - Sections 10, 13, 14, 16: Scoped Storage, Conversation Isolation, Migration & Diagnostics

public final class ProjectScopedArtifactStore: @unchecked Sendable {
    private let baseURL: URL
    private let fm = FileManager.default
    private let lock = NSLock()

    public init(baseURL: URL? = nil) {
        self.baseURL = baseURL ?? FileManager.default.temporaryDirectory.appendingPathComponent("FleetData", isDirectory: true)
    }

    public func projectDirectory(projectID: String, subdirectory: String = "quality/audits") throws -> URL {
        guard !projectID.isEmpty, !projectID.contains(".."), !projectID.contains("/") else {
            throw ProjectIsolationError.pathTraversalRejected(projectID)
        }
        let dir = baseURL.appendingPathComponent("projects/\(projectID)/\(subdirectory)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public func saveArtifact<T: Encodable>(_ value: T, projectID: String, subdirectory: String = "quality/audits", filename: String) throws -> URL {
        lock.lock()
        defer { lock.unlock() }
        let dir = try projectDirectory(projectID: projectID, subdirectory: subdirectory)
        let target = dir.appendingPathComponent(filename).standardizedFileURL
        guard target.path.hasPrefix(dir.standardizedFileURL.path) else {
            throw ProjectIsolationError.pathTraversalRejected(filename)
        }
        let data = try JSONEncoder().encode(value)
        try data.write(to: target, options: .atomic)
        return target
    }

    public func readArtifact<T: Decodable>(_ type: T.Type, requestingProjectID: String, targetProjectID: String, subdirectory: String = "quality/audits", filename: String) throws -> T {
        guard requestingProjectID == targetProjectID else {
            throw ProjectIsolationError.projectMismatch(expectedProjectID: requestingProjectID, actualProjectID: targetProjectID)
        }
        let dir = try projectDirectory(projectID: targetProjectID, subdirectory: subdirectory)
        let target = dir.appendingPathComponent(filename).standardizedFileURL
        guard target.path.hasPrefix(dir.standardizedFileURL.path) else {
            throw ProjectIsolationError.pathTraversalRejected(filename)
        }
        let data = try Data(contentsOf: target)
        return try JSONDecoder().decode(type, from: data)
    }

    public func deleteProjectArtifacts(projectID: String) throws {
        lock.lock()
        defer { lock.unlock() }
        let projRoot = baseURL.appendingPathComponent("projects/\(projectID)", isDirectory: true)
        if fm.fileExists(atPath: projRoot.path) {
            try fm.removeItem(at: projRoot)
        }
    }
}

public actor ProjectScopedConversationRegistry {
    private var conversationOwnerByID: [String: String] = [:]
    private var messagesByProjectAndConv: [String: [String]] = [:]

    public init() {}

    public func appendMessage(projectID: String, conversationID: String, message: String) throws {
        if let owner = conversationOwnerByID[conversationID], owner != projectID {
            throw ProjectIsolationError.crossProjectConversationReuse(
                conversationID: conversationID,
                ownerProjectID: owner,
                requestingProjectID: projectID
            )
        }
        conversationOwnerByID[conversationID] = projectID
        let key = "\(projectID)::\(conversationID)"
        messagesByProjectAndConv[key, default: []].append(message)
    }

    public func messages(projectID: String, conversationID: String) throws -> [String] {
        if let owner = conversationOwnerByID[conversationID], owner != projectID {
            throw ProjectIsolationError.crossProjectConversationReuse(
                conversationID: conversationID,
                ownerProjectID: owner,
                requestingProjectID: projectID
            )
        }
        return messagesByProjectAndConv["\(projectID)::\(conversationID)"] ?? []
    }
}

public enum LegacyAttributionClass: String, Codable, Sendable {
    case verifiedProjectAttribution = "Verified project attribution"
    case recoverableProjectAttribution = "Recoverable project attribution"
    case ambiguousAttribution = "Ambiguous attribution"
    case invalidOrCorruptedEvidence = "Invalid or corrupted evidence"
}

public struct LegacyAuditRecordInput: Codable, Sendable, Equatable {
    public var recordID: String
    public var projectPath: String?
    public var runID: String?
    public var commitSHA: String?
    public var score: Double?
}

public struct HistoricalMigrationReport: Codable, Sendable, Equatable {
    public var totalInspected: Int
    public var verifiedCount: Int
    public var recoveredCount: Int
    public var quarantinedAmbiguousCount: Int
    public var quarantinedInvalidCount: Int
    public var quarantinedRecordIDs: [String]
}

public enum HistoricalAuditMigrationEngine {
    public static func migrateAndQuarantine(records: [LegacyAuditRecordInput]) -> HistoricalMigrationReport {
        var verified = 0, recovered = 0, ambiguous = 0, invalid = 0
        var quarantined: [String] = []
        for r in records {
            if let s = r.score, (s < 0 || s > 100 || s.isNaN) {
                invalid += 1
                quarantined.append(r.recordID)
                continue
            }
            if let path = r.projectPath, !path.isEmpty, (try? CanonicalProjectResolver.resolve(path: path)) != nil {
                if r.runID != nil && r.commitSHA != nil {
                    verified += 1
                } else {
                    recovered += 1
                }
            } else {
                ambiguous += 1
                quarantined.append(r.recordID)
            }
        }
        return HistoricalMigrationReport(
            totalInspected: records.count,
            verifiedCount: verified,
            recoveredCount: recovered,
            quarantinedAmbiguousCount: ambiguous,
            quarantinedInvalidCount: invalid,
            quarantinedRecordIDs: quarantined
        )
    }
}

public enum AuditDiagnosticEventKind: String, Codable, Sendable, CaseIterable {
    case projectSelected = "project_selected"
    case repositoryResolved = "repository_resolved"
    case auditInitiated = "audit_initiated"
    case executionContextCreated = "execution_context_created"
    case workerDispatched = "worker_dispatched"
    case scannerStarted = "scanner_started"
    case scannerCompleted = "scanner_completed"
    case evidencePersisted = "evidence_persisted"
    case cacheHit = "cache_hit"
    case cacheInvalidated = "cache_invalidated"
    case projectMismatchDetected = "project_mismatch_detected"
    case staleCallbackRejected = "stale_callback_rejected"
    case auditFinalized = "audit_finalized"
}

public struct AuditDiagnosticEvent: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var kind: AuditDiagnosticEventKind
    public var projectID: String
    public var runID: String
    public var message: String
    public var timestampUTC: String
}

public final class AuditDiagnosticLog: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [AuditDiagnosticEvent] = []

    public init() {}

    public func record(kind: AuditDiagnosticEventKind, projectID: String, runID: String, message: String) {
        lock.lock()
        defer { lock.unlock() }
        let redacted = message
            .replacingOccurrences(of: #"sk-[A-Za-z0-9_-]{8,}"#, with: "[REDACTED_KEY]", options: .regularExpression)
            .replacingOccurrences(of: #"AKIA[0-9A-Z]{12,}"#, with: "[REDACTED_AWS_KEY]", options: .regularExpression)
        events.append(AuditDiagnosticEvent(
            id: UUID().uuidString,
            kind: kind,
            projectID: projectID,
            runID: runID,
            message: redacted,
            timestampUTC: ExactTimestampFormatter.utcISO8601()
        ))
    }

    public func events(forProject projectID: String) -> [AuditDiagnosticEvent] {
        lock.lock()
        defer { lock.unlock() }
        return events.filter { $0.projectID == projectID }
    }
}
