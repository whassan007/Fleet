import Foundation

// MARK: - Objective kind

public enum ObjectiveKind: String, Codable, Sendable, CaseIterable {
    case codeReview = "code_review"
    case implementation
    case research
    case planning
    case general

    public var requiresRepository: Bool { self == .codeReview || self == .implementation }
    public var displayName: String {
        switch self {
        case .codeReview: "Code review"
        case .implementation: "Implementation"
        case .research: "Research"
        case .planning: "Planning"
        case .general: "General"
        }
    }
}

public enum ObjectiveKindClassifier {
    public static func classify(_ request: String, mentionsRegisteredProject: Bool = false) -> ObjectiveKind {
        let lower = request.lowercased()
        if mentionsRegisteredProject, lower.firstMatch(of: /\b(review|audit)\b/) != nil { return .codeReview }
        let reviewSignals = ["code review", "review the code", "review the repo", "review the codebase", "review this repo",
                             "security review", "audit the code", "audit the repo", "perform a review",
                             "review of the", "review the project", "code audit", "review repository"]
        if reviewSignals.contains(where: lower.contains)
            || lower.firstMatch(of: /\breview\b.*\b(repo|repository|codebase|code|project|package|module|source)\b/) != nil {
            return .codeReview
        }
        switch ObjectiveIntentClassifier.classify(request) {
        case .repositoryImplementation: return .implementation
        case .research, .recommendation: return .research
        case .plan: return lower.contains("plan") ? .planning : .general
        }
    }
}

// MARK: - Contract

public enum AcceptanceCheck: String, Codable, Sendable, CaseIterable {
    case repositoryVerified = "repository_verified"
    case sourceInspected = "source_inspected"
    case findingsGrounded = "findings_grounded"
    case noFabricatedReferences = "no_fabricated_references"
    case domainGrounded = "domain_grounded"
    case noFabricatedExecution = "no_fabricated_execution"
    case deliverableNotPlan = "deliverable_not_plan"
    case objectiveAddressed = "objective_addressed"
    case repositoryModified = "repository_modified"
    case testsPassed = "tests_passed"
}

public struct AcceptanceCriterion: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String { check.rawValue }
    public let check: AcceptanceCheck
    public let text: String
    /// Satisfied only by Fleet's own deterministic checks; the critic cannot satisfy it.
    public let deterministic: Bool

    public init(_ check: AcceptanceCheck, _ text: String, deterministic: Bool = true) {
        self.check = check
        self.text = text
        self.deterministic = deterministic
    }
}

public enum AuthorizedOperation: String, Codable, Sendable, CaseIterable {
    case readRepository = "read_repository"
    case runReadOnlyCommands = "run_read_only_commands"
    case modifyFiles = "modify_files"
    case runTests = "run_tests"
    case commit
}

/// Execution limits for one objective. The default values in `init` are compiled into Fleet; no user,
/// policy or Wazir chose them, so a budget built without further information is labelled `.systemDefault`.
public struct ExecutionBudget: Codable, Sendable, Equatable {
    public var maxIterations: Int
    public var userOrchestrationLoops: Int
    public var internalReasoningIterations: Int
    public var qualityImprovementIterations: Int
    public var hardMaxQualityIterations: Int
    public var maxTokens: Int
    public var maxContextWindowTokens: Int
    public var maxSeconds: Double
    public var maxNoProgressIterations: Int
    public var maxSameBlockerRepeats: Int
    public var maxRecoveryAttempts: Int
    public var maxWorkerFailovers: Int
    public var maxFilesInspected: Int
    public var maxBytesPerFile: Int
    public var maxFinancialExpenditureUSD: Double
    public var maxGPUUtilizationPercent: Double
    public var maxConcurrentAgents: Int
    public var maxToolExecutions: Int
    public var allocationMode: BudgetAllocationMode
    public var provenance: BudgetConfigurationProvenance
    /// Names of the limit properties the user supplied. Every other limit of such a budget is a compiled default.
    public var userSuppliedLimits: [String]

    public init(maxIterations: Int = 3, maxTokens: Int = 80_000, maxSeconds: Double = 1_200,
                maxNoProgressIterations: Int = 2, maxSameBlockerRepeats: Int = 2, maxRecoveryAttempts: Int = 1,
                maxFilesInspected: Int = 16, maxBytesPerFile: Int = 5_000,
                userOrchestrationLoops: Int? = nil,
                internalReasoningIterations: Int = 2,
                qualityImprovementIterations: Int = 2,
                hardMaxQualityIterations: Int = 12,
                maxContextWindowTokens: Int = 128_000,
                maxWorkerFailovers: Int = 4,
                maxFinancialExpenditureUSD: Double = 25.0,
                maxGPUUtilizationPercent: Double = 95.0,
                maxConcurrentAgents: Int = 6,
                maxToolExecutions: Int = 64,
                allocationMode: BudgetAllocationMode = .adaptive,
                provenance: BudgetConfigurationProvenance? = nil,
                userSuppliedLimits: [String] = []) {
        let loops = max(1, userOrchestrationLoops ?? maxIterations)
        self.maxIterations = loops
        self.userOrchestrationLoops = loops
        self.internalReasoningIterations = max(1, internalReasoningIterations)
        self.qualityImprovementIterations = max(1, qualityImprovementIterations)
        self.hardMaxQualityIterations = max(loops, hardMaxQualityIterations)
        self.maxTokens = max(1, maxTokens)
        self.maxContextWindowTokens = max(4096, maxContextWindowTokens)
        self.maxSeconds = max(1, maxSeconds)
        self.maxNoProgressIterations = max(1, maxNoProgressIterations)
        self.maxSameBlockerRepeats = max(1, maxSameBlockerRepeats)
        self.maxRecoveryAttempts = max(0, maxRecoveryAttempts)
        self.maxWorkerFailovers = max(0, maxWorkerFailovers)
        self.maxFilesInspected = max(1, maxFilesInspected)
        self.maxBytesPerFile = max(256, maxBytesPerFile)
        self.maxFinancialExpenditureUSD = max(0.0, maxFinancialExpenditureUSD)
        self.maxGPUUtilizationPercent = min(100.0, max(1.0, maxGPUUtilizationPercent))
        self.maxConcurrentAgents = max(1, maxConcurrentAgents)
        self.maxToolExecutions = max(1, maxToolExecutions)
        self.allocationMode = allocationMode
        self.provenance = provenance ?? (userSuppliedLimits.isEmpty ? .systemDefault : .userExplicit)
        self.userSuppliedLimits = userSuppliedLimits.sorted()
    }

    /// Source of a single limit. `provenance` alone only says that at least one limit was user-supplied.
    public func provenance(ofLimit name: String) -> BudgetConfigurationProvenance {
        if userSuppliedLimits.isEmpty { return provenance }
        return userSuppliedLimits.contains(name) ? .userExplicit : .systemDefault
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedMaxIt = max(1, try c.decodeIfPresent(Int.self, forKey: .maxIterations) ?? 3)
        self.maxIterations = decodedMaxIt
        self.userOrchestrationLoops = max(1, try c.decodeIfPresent(Int.self, forKey: .userOrchestrationLoops) ?? decodedMaxIt)
        self.internalReasoningIterations = max(1, try c.decodeIfPresent(Int.self, forKey: .internalReasoningIterations) ?? 2)
        self.qualityImprovementIterations = max(1, try c.decodeIfPresent(Int.self, forKey: .qualityImprovementIterations) ?? 2)
        self.hardMaxQualityIterations = max(self.userOrchestrationLoops, try c.decodeIfPresent(Int.self, forKey: .hardMaxQualityIterations) ?? 12)
        self.maxTokens = max(1, try c.decodeIfPresent(Int.self, forKey: .maxTokens) ?? 80_000)
        self.maxContextWindowTokens = max(4096, try c.decodeIfPresent(Int.self, forKey: .maxContextWindowTokens) ?? 128_000)
        self.maxSeconds = max(1, try c.decodeIfPresent(Double.self, forKey: .maxSeconds) ?? 1_200)
        self.maxNoProgressIterations = max(1, try c.decodeIfPresent(Int.self, forKey: .maxNoProgressIterations) ?? 2)
        self.maxSameBlockerRepeats = max(1, try c.decodeIfPresent(Int.self, forKey: .maxSameBlockerRepeats) ?? 2)
        self.maxRecoveryAttempts = max(0, try c.decodeIfPresent(Int.self, forKey: .maxRecoveryAttempts) ?? 1)
        self.maxWorkerFailovers = max(0, try c.decodeIfPresent(Int.self, forKey: .maxWorkerFailovers) ?? 4)
        self.maxFilesInspected = max(1, try c.decodeIfPresent(Int.self, forKey: .maxFilesInspected) ?? 16)
        self.maxBytesPerFile = max(256, try c.decodeIfPresent(Int.self, forKey: .maxBytesPerFile) ?? 5_000)
        self.maxFinancialExpenditureUSD = max(0.0, try c.decodeIfPresent(Double.self, forKey: .maxFinancialExpenditureUSD) ?? 25.0)
        self.maxGPUUtilizationPercent = min(100.0, max(1.0, try c.decodeIfPresent(Double.self, forKey: .maxGPUUtilizationPercent) ?? 95.0))
        self.maxConcurrentAgents = max(1, try c.decodeIfPresent(Int.self, forKey: .maxConcurrentAgents) ?? 6)
        self.maxToolExecutions = max(1, try c.decodeIfPresent(Int.self, forKey: .maxToolExecutions) ?? 64)
        self.allocationMode = try c.decodeIfPresent(BudgetAllocationMode.self, forKey: .allocationMode) ?? .adaptive
        // Data written without a provenance does not say who chose the limits.
        self.provenance = try c.decodeIfPresent(BudgetConfigurationProvenance.self, forKey: .provenance) ?? .unmeasured
        self.userSuppliedLimits = try c.decodeIfPresent([String].self, forKey: .userSuppliedLimits) ?? []
    }
}

/// The immutable statement of what the user asked for. Every iteration is judged against it.
/// Generated prompts, agent reports and critic output can never replace it.
public struct ObjectiveContract: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let originalRequest: String
    public let kind: ObjectiveKind
    public let projectUUID: String
    public let projectID: String
    public let projectName: String
    public let repositoryPath: String
    public let repositoryCommit: String
    public let branch: String
    public let executionContextHash: String
    public let reviewScope: [String]
    public let deliverables: [String]
    public let acceptanceCriteria: [AcceptanceCriterion]
    public let requiredCapabilities: [String]
    public let requiredEvidence: [String]
    public let authorizedOperations: [AuthorizedOperation]
    public let completionConditions: [String]
    public let budget: ExecutionBudget
    public let createdAt: Date
    /// SHA-256 of the request, repository and commit; any change produces a different contract.
    public let fingerprint: String

    public init(originalRequest: String, kind: ObjectiveKind, profile: RepositoryProfile?, reviewScope: [String] = [],
                authorizedOperations: [AuthorizedOperation]? = nil, budget: ExecutionBudget = ExecutionBudget(),
                executionContext: ExecutionContext? = nil,
                createdAt: Date = Date()) {
        self.id = UUID().uuidString
        self.originalRequest = originalRequest
        self.kind = kind
        self.projectUUID = executionContext?.projectUUID ?? profile?.projectUUID ?? "no-project-uuid"
        self.projectID = executionContext?.projectID ?? profile?.projectID ?? "no-project"
        self.projectName = executionContext?.projectName ?? profile?.name ?? "—"
        self.repositoryPath = executionContext?.canonicalRepositoryPath ?? profile?.path ?? ""
        self.repositoryCommit = executionContext?.commitSHA ?? profile?.commit ?? ""
        self.branch = executionContext?.branchName ?? profile?.branch ?? ""
        self.executionContextHash = executionContext?.executionContextHash ?? ""
        self.reviewScope = reviewScope
        self.budget = budget
        self.createdAt = createdAt
        let ops: [AuthorizedOperation] = authorizedOperations ?? (kind == .implementation
            ? [.readRepository, .runReadOnlyCommands, .modifyFiles, .runTests]
            : [.readRepository, .runReadOnlyCommands])
        self.authorizedOperations = ops

        var criteria: [AcceptanceCriterion] = []
        var deliverables: [String] = []
        var capabilities: [String] = ["chat_completion"]
        var evidence: [String] = []
        switch kind {
        case .codeReview:
            deliverables = ["Code review findings that cite inspected files (path:line), or a justified zero-findings result"]
            capabilities += ["repository_read"]
            evidence = ["verified repository identity and commit", "list of inspected files with content hashes",
                        "findings referencing inspected files"]
            criteria = [
                .init(.repositoryVerified, "The selected repository exists, is accessible and matches the requested project"),
                .init(.sourceInspected, "Fleet read real source files from the review scope"),
                .init(.findingsGrounded, "Every finding cites an inspected file, or zero findings is justified against inspected files"),
                .init(.noFabricatedReferences, "No referenced file or line is fabricated or from another project"),
                .init(.domainGrounded, "Technologies discussed are present in the repository"),
                .init(.noFabricatedExecution, "No claims of commands or tests that Fleet did not run"),
                .init(.deliverableNotPlan, "The deliverable is a review, not a plan for doing one"),
                .init(.objectiveAddressed, "The critic confirms the review answers the request", deterministic: false),
            ]
        case .implementation:
            deliverables = ["Repository changes that implement the request, with build and test evidence"]
            capabilities += ["repository_read", "repository_write", "test_execution"]
            evidence = ["git diff of modified files", "build and test results"]
            criteria = [
                .init(.repositoryVerified, "The selected repository exists, is accessible and matches the requested project"),
                .init(.noFabricatedReferences, "No referenced file is fabricated or from another project"),
                .init(.noFabricatedExecution, "No claims of commands or tests that Fleet did not run"),
                .init(.deliverableNotPlan, "The deliverable is the implementation, not a description of it"),
                .init(.repositoryModified, "The working tree contains changes"),
                .init(.testsPassed, "Fleet ran the test command and it passed"),
                .init(.objectiveAddressed, "The critic confirms the change does what was asked", deterministic: false),
            ]
        case .research, .planning, .general:
            deliverables = [kind == .planning ? "A plan that answers the request" : "An answer to the request"]
            criteria = [
                .init(.deliverableNotPlan, "The deliverable is the answer, not an internal task breakdown"),
                .init(.noFabricatedExecution, "No claims of commands or tests that Fleet did not run"),
                .init(.objectiveAddressed, "The critic confirms the answer addresses the request", deterministic: false),
            ]
            if profile != nil {
                criteria.insert(.init(.noFabricatedReferences, "No referenced file is fabricated or from another project"), at: 1)
            }
        }
        self.deliverables = deliverables
        self.acceptanceCriteria = criteria
        self.requiredCapabilities = capabilities
        self.requiredEvidence = evidence
        self.completionConditions = [
            "All deterministic acceptance criteria pass",
            "No mandatory integrity gate fails",
            "A schema-valid critic verdict returns COMPLETE",
        ]
        self.fingerprint = PromptHashing.sha256([originalRequest, profile?.path ?? "", profile?.commit ?? ""].joined(separator: "\u{1F}"))
    }

    public var requiresRepository: Bool { kind.requiresRepository }

    public var promptHeader: String {
        var lines = ["ORIGINAL OBJECTIVE (authoritative, do not reinterpret): \(originalRequest)",
                     "Objective type: \(kind.displayName)"]
        if !repositoryPath.isEmpty {
            lines.append("Project: \(projectName) · branch \(branch) @ \(repositoryCommit)")
        }
        if !reviewScope.isEmpty { lines.append("Scope: \(reviewScope.joined(separator: ", "))") }
        lines.append("Deliverable: \(deliverables.joined(separator: "; "))")
        return lines.joined(separator: "\n")
    }
}

// MARK: - Mandatory gates

public enum IntegrityGate: String, Codable, Sendable, CaseIterable {
    case repositoryNotFound = "repository_not_found"
    case repositoryInaccessible = "repository_inaccessible"
    case workingDirectoryIncorrect = "working_directory_incorrect"
    case projectIdentityMismatch = "project_identity_mismatch"
    case commitMismatch = "commit_mismatch"
    case workerUnavailable = "worker_unavailable"
    case toolsUnavailable = "tools_unavailable"
    case noExecutionEvidence = "no_execution_evidence"
    case zeroFilesInspected = "zero_files_inspected"
    case crossProjectContamination = "cross_project_contamination"
    case fabricatedSourceReferences = "fabricated_source_references"
    case missingArtifacts = "missing_artifacts"
    case permissionFailure = "permission_failure"
    case unsupportedTechnology = "unsupported_technology"
    case fabricatedExecution = "fabricated_execution"
    case deliverableIsPlan = "deliverable_is_plan"
    case acknowledgedInability = "acknowledged_inability"
    case rejectedClaimRecurred = "rejected_claim_recurred"
    case budgetExhausted = "budget_exhausted"

    public var classification: IntegrityOutcome {
        switch self {
        case .repositoryNotFound, .repositoryInaccessible, .workingDirectoryIncorrect, .workerUnavailable,
             .toolsUnavailable, .permissionFailure, .budgetExhausted:
            return .blocked
        case .projectIdentityMismatch, .commitMismatch, .crossProjectContamination, .fabricatedSourceReferences,
             .unsupportedTechnology, .fabricatedExecution, .rejectedClaimRecurred:
            return .invalid
        case .noExecutionEvidence, .zeroFilesInspected, .missingArtifacts, .deliverableIsPlan, .acknowledgedInability:
            return .failed
        }
    }

    /// Infrastructure failures that go to bounded recovery instead of the improvement loop.
    public var isRecoverableInfrastructure: Bool {
        switch self {
        case .repositoryNotFound, .repositoryInaccessible, .workingDirectoryIncorrect, .workerUnavailable: true
        default: false
        }
    }
}

public struct GateViolation: Codable, Sendable, Equatable, Hashable {
    public let gate: IntegrityGate
    public let detail: String
    public init(_ gate: IntegrityGate, _ detail: String) {
        self.gate = gate
        self.detail = detail
    }
}

public enum IntegrityOutcome: String, Codable, Sendable, CaseIterable {
    case preparing = "PREPARING"
    case running = "RUNNING"
    case continuing = "CONTINUE"
    case recovering = "RECOVERING"
    case completed = "COMPLETED"
    case pausedBudgetExhausted = "PAUSED_BUDGET_EXHAUSTED"
    case stoppedBudgetExhausted = "STOPPED_BUDGET_EXHAUSTED"
    case blocked = "BLOCKED"
    case failed = "FAILED"
    case invalid = "INVALID"
    case stagnated = "STAGNATED"
    case awaitingUser = "AWAITING_USER"
    case interrupted = "INTERRUPTED"
    case cancelled = "CANCELLED"

    public var isTerminal: Bool {
        switch self {
        case .completed, .pausedBudgetExhausted, .stoppedBudgetExhausted, .blocked, .failed, .invalid, .stagnated, .awaitingUser, .cancelled, .interrupted: true
        case .preparing, .running, .continuing, .recovering: false
        }
    }
}

// MARK: - Repository profile & preflight

public struct RepositoryProfile: Codable, Sendable, Equatable {
    public var path: String
    public var name: String
    public var branch: String
    public var commit: String
    public var trackedFileCount: Int
    /// Language → tracked file count, from file extensions.
    public var languages: [String: Int]
    /// Lower-case technology tags proven by files or manifests (e.g. "typescript", "vitest", "solidity").
    public var technologies: [String]
    public var buildSystems: [String]
    public var testCommands: [String]
    public var topLevelEntries: [String]
    public var remoteIdentity: String?
    public var worktreeID: String

    public var projectID: String { "project-" + String(PromptHashing.sha256(path).prefix(12)) }
    public var projectUUID: String {
        if let canonical = try? CanonicalProjectResolver.resolve(path: path) {
            return canonical.projectUUID
        }
        return "uuid-" + String(PromptHashing.sha256(path).prefix(16))
    }

    public init(path: String, name: String, branch: String, commit: String, trackedFileCount: Int,
                languages: [String: Int], technologies: [String], buildSystems: [String], testCommands: [String],
                topLevelEntries: [String], remoteIdentity: String? = nil, worktreeID: String = "main") {
        self.path = path
        self.name = name
        self.branch = branch
        self.commit = commit
        self.trackedFileCount = trackedFileCount
        self.languages = languages
        self.technologies = technologies
        self.buildSystems = buildSystems
        self.testCommands = testCommands
        self.topLevelEntries = topLevelEntries
        self.remoteIdentity = remoteIdentity
        self.worktreeID = worktreeID
    }

    public func hasTechnology(_ tag: String) -> Bool { technologies.contains(tag) }

    public var languageSummary: String {
        languages.sorted { $0.value > $1.value }.prefix(6).map { "\($0.key) (\($0.value))" }.joined(separator: ", ")
    }
}

public struct ToolExecutionEvidence: Codable, Sendable, Equatable, Hashable {
    public let command: String
    public let exitCode: Int32
    public let outputDigest: String
    public let lineCount: Int
    public let recordedAt: Date

    public init(command: String, exitCode: Int32, output: String, recordedAt: Date = Date()) {
        self.command = command
        self.exitCode = exitCode
        self.outputDigest = String(PromptHashing.sha256(output).prefix(16))
        self.lineCount = output.split(whereSeparator: \.isNewline).count
        self.recordedAt = recordedAt
    }

    public var isTestRun: Bool {
        let c = command.lowercased()
        return ["swift test", "npm test", "npm run test", "pnpm test", "yarn test", "vitest", "jest", "pytest",
                "cargo test", "go test", "xcodebuild test"].contains(where: c.contains)
    }
}

public struct PreflightResult: Codable, Sendable, Equatable {
    public var requestedPath: String
    public var resolvedPath: String
    public var recoveredFrom: String?
    public var profile: RepositoryProfile?
    public var executionContext: ExecutionContext?
    public var violations: [GateViolation]
    public var toolEvidence: [ToolExecutionEvidence]
    public var checks: [String]
    public var handshakeEvidences: [WorkerPreflightHandshakeEvidence]

    public var passed: Bool { violations.isEmpty && profile != nil }

    public init(requestedPath: String, resolvedPath: String, recoveredFrom: String? = nil,
                profile: RepositoryProfile? = nil, executionContext: ExecutionContext? = nil,
                violations: [GateViolation] = [], toolEvidence: [ToolExecutionEvidence] = [],
                checks: [String] = [], handshakeEvidences: [WorkerPreflightHandshakeEvidence] = []) {
        self.requestedPath = requestedPath
        self.resolvedPath = resolvedPath
        self.recoveredFrom = recoveredFrom
        self.profile = profile
        self.executionContext = executionContext
        self.violations = violations
        self.toolEvidence = toolEvidence
        self.checks = checks
        self.handshakeEvidences = handshakeEvidences
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        requestedPath = try c.decode(String.self, forKey: .requestedPath)
        resolvedPath = try c.decode(String.self, forKey: .resolvedPath)
        recoveredFrom = try c.decodeIfPresent(String.self, forKey: .recoveredFrom)
        profile = try c.decodeIfPresent(RepositoryProfile.self, forKey: .profile)
        executionContext = try c.decodeIfPresent(ExecutionContext.self, forKey: .executionContext)
        violations = try c.decodeIfPresent([GateViolation].self, forKey: .violations) ?? []
        toolEvidence = try c.decodeIfPresent([ToolExecutionEvidence].self, forKey: .toolEvidence) ?? []
        checks = try c.decodeIfPresent([String].self, forKey: .checks) ?? []
        handshakeEvidences = try c.decodeIfPresent([WorkerPreflightHandshakeEvidence].self, forKey: .handshakeEvidences) ?? []
    }
}

public enum RepositoryPreflight {
    static let skippedDirectories: Set<String> = ["node_modules", ".git", ".build", "build", "dist", "DerivedData", "vendor",
                                                  "generated", "test-results", "artifacts", "coverage", ".next", "Pods"]

    /// Names of registered projects mentioned as whole words in the request, longest first.
    public static func mentionedProjects(in request: String, registeredProjects: [String]) -> [String] {
        let lower = request.lowercased()
        func isWordChar(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "-" || c == "_" }
        let hits = registeredProjects.filter { path in
            let name = (path as NSString).lastPathComponent.lowercased()
            guard name.count >= 3 else { return false }
            var searchStart = lower.startIndex
            while let r = lower.range(of: name, range: searchStart..<lower.endIndex) {
                let beforeOK = r.lowerBound == lower.startIndex || !isWordChar(lower[lower.index(before: r.lowerBound)])
                let afterOK = r.upperBound == lower.endIndex || !isWordChar(lower[r.upperBound])
                if beforeOK && afterOK { return true }
                searchStart = r.upperBound
            }
            return false
        }
        return hits.sorted { ($0 as NSString).lastPathComponent.count > ($1 as NSString).lastPathComponent.count }
    }

    static func isUsableRepository(_ path: String) -> Bool {
        let p = path.trimmingCharacters(in: .whitespaces)
        guard !p.isEmpty, p != "/", p != NSHomeDirectory() else { return false }
        return FileManager.default.fileExists(atPath: (p as NSString).appendingPathComponent(".git"))
    }

    public static func canonicalPath(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let expanded = (trimmed as NSString).expandingTildeInPath
        var resolved = URL(fileURLWithPath: expanded).resolvingSymlinksInPath().standardizedFileURL.path
        while resolved.count > 1, resolved.hasSuffix("/") { resolved.removeLast() }
        return resolved
    }

    /// Resolves the repository for a request. Recovery is bounded to Fleet's own registered projects:
    /// it never searches the disk or trusts a path a model suggested.
    /// When an explicit expected project is selected, it never silently falls back to another project.
    public static func resolve(request: String, requestedPath: String, registeredProjects: [String],
                               expectedRepositoryPath: String? = nil)
        -> (path: String, recoveredFrom: String?, identityConflict: String?) {
        let canonicalExpected = expectedRepositoryPath.map(canonicalPath) ?? ""
        let canonicalRequested = canonicalPath(requestedPath)
        if !canonicalExpected.isEmpty {
            if !canonicalRequested.isEmpty, canonicalRequested != canonicalExpected {
                return (requestedPath, nil, "Selected repository '\(canonicalExpected)' does not match requested working directory '\(canonicalRequested)'")
            }
            if isUsableRepository(canonicalExpected) {
                return (canonicalExpected, nil, nil)
            }
            return (canonicalExpected, nil, "Selected repository '\(canonicalExpected)' is missing or inaccessible")
        }

        let mentioned = mentionedProjects(in: request, registeredProjects: registeredProjects)
        let requestedName = (requestedPath as NSString).lastPathComponent.lowercased()
        if let named = mentioned.first {
            let namedName = (named as NSString).lastPathComponent.lowercased()
            if isUsableRepository(requestedPath), requestedName == namedName { return (requestedPath, nil, nil) }
            if isUsableRepository(named) { return (named, requestedPath, nil) }
            return (requestedPath, nil, "request names \((named as NSString).lastPathComponent) but it is not accessible")
        }
        return (requestedPath, nil, nil)
    }

    public static func run(request: String, requestedPath: String, registeredProjects: [String] = [],
                           expectedProjectUUID: String? = nil, expectedProjectID: String? = nil,
                           expectedProjectName: String? = nil, expectedRepositoryPath: String? = nil,
                           expectedBranch: String? = nil, expectedCommit: String? = nil,
                           assignedWorkers: [WorkerCapabilityDescriptor] = [],
                           executionContext: ExecutionContext? = nil,
                           requireRepository: Bool) async -> PreflightResult {
        let effExpectedRepo = executionContext?.canonicalRepositoryPath ?? expectedRepositoryPath
        let effExpectedUUID = executionContext?.projectUUID ?? expectedProjectUUID
        let effExpectedID = executionContext?.projectID ?? expectedProjectID
        let effExpectedName = executionContext?.projectName ?? expectedProjectName
        let effExpectedBranch = executionContext?.branchName ?? expectedBranch
        let effExpectedCommit = executionContext?.commitSHA ?? expectedCommit

        let resolution = resolve(request: request, requestedPath: requestedPath, registeredProjects: registeredProjects,
                                 expectedRepositoryPath: effExpectedRepo)
        let path = resolution.path
        var result = PreflightResult(requestedPath: requestedPath, resolvedPath: path, recoveredFrom: resolution.recoveredFrom,
                                     profile: nil, executionContext: nil, violations: [], toolEvidence: [], checks: [])
        if let from = resolution.recoveredFrom {
            result.checks.append("recovered repository from registered project (was \(from.isEmpty ? "empty" : from))")
        }
        if let conflict = resolution.identityConflict {
            let gate: IntegrityGate = (effExpectedRepo != nil && !canonicalPath(requestedPath).isEmpty && canonicalPath(requestedPath) != canonicalPath(effExpectedRepo ?? ""))
                ? .projectIdentityMismatch
                : .repositoryInaccessible
            result.violations.append(.init(gate, conflict))
            return result
        }
        let fm = FileManager.default
        let trimmed = canonicalPath(path)
        if trimmed.isEmpty || trimmed == "/" || trimmed == canonicalPath(NSHomeDirectory()) {
            if requireRepository {
                result.violations.append(.init(.workingDirectoryIncorrect,
                                               "working directory is '\(trimmed.isEmpty ? "(empty)" : trimmed)', not a project repository"))
            }
            return result
        }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: trimmed, isDirectory: &isDir), isDir.boolValue else {
            if requireRepository { result.violations.append(.init(.repositoryNotFound, "no directory at \(trimmed)")) }
            return result
        }
        guard fm.isReadableFile(atPath: trimmed) else {
            if requireRepository { result.violations.append(.init(.permissionFailure, "\(trimmed) is not readable")) }
            return result
        }
        guard fm.fileExists(atPath: (trimmed as NSString).appendingPathComponent(".git")) else {
            if requireRepository { result.violations.append(.init(.repositoryInaccessible, "\(trimmed) is not a git working tree")) }
            return result
        }
        guard fm.isExecutableFile(atPath: "/usr/bin/git") else {
            result.violations.append(.init(.toolsUnavailable, "/usr/bin/git is not available"))
            return result
        }

        func git(_ args: [String]) async -> (String, Int32) {
            do {
                let out = try await ProcessRunner.capture("/usr/bin/git", ["-C", trimmed] + args, timeout: 20)
                result.toolEvidence.append(.init(command: "git " + args.joined(separator: " "), exitCode: out.status, output: out.stdout))
                return (out.stdout, out.status)
            } catch {
                return ("", -1)
            }
        }
        let (topOut, topStatus) = await git(["rev-parse", "--show-toplevel"])
        let topCanonical = canonicalPath(topOut.trimmingCharacters(in: .whitespacesAndNewlines))
        if topStatus != 0 || topCanonical.isEmpty || topCanonical != trimmed {
            result.violations.append(.init(.repositoryInaccessible, "git top-level '\(topCanonical)' does not match '\(trimmed)'"))
            return result
        }

        let (commitOut, commitStatus) = await git(["rev-parse", "--short=8", "HEAD"])
        guard commitStatus == 0 else {
            result.violations.append(.init(.repositoryInaccessible, "git could not read HEAD in \(trimmed)"))
            return result
        }
        let commit = commitOut.trimmingCharacters(in: .whitespacesAndNewlines)
        if let effExpectedCommit, !effExpectedCommit.isEmpty, effExpectedCommit != "HEAD",
           !commit.hasPrefix(effExpectedCommit), !effExpectedCommit.hasPrefix(commit) {
            result.violations.append(.init(.commitMismatch, "expected commit \(effExpectedCommit), repository is at \(commit)"))
        }
        let branch = (await git(["rev-parse", "--abbrev-ref", "HEAD"])).0.trimmingCharacters(in: .whitespacesAndNewlines)
        if let effExpectedBranch, !effExpectedBranch.isEmpty, branch != effExpectedBranch {
            result.violations.append(.init(.projectIdentityMismatch, "expected branch '\(effExpectedBranch)', repository is on '\(branch)'"))
        }
        let remoteRaw = (await git(["remote", "get-url", "origin"])).0.trimmingCharacters(in: .whitespacesAndNewlines)
        let sanitizedRemote = ExecutionContext.sanitizeGitRemote(remoteRaw)

        let identity = try? CanonicalProjectResolver.resolve(path: trimmed)
        if let effExpectedUUID, !effExpectedUUID.isEmpty, let actualUUID = identity?.projectUUID, actualUUID != effExpectedUUID {
            result.violations.append(.init(.projectIdentityMismatch, "expected project UUID '\(effExpectedUUID)', resolved '\(actualUUID)'"))
        }
        if let effExpectedID, !effExpectedID.isEmpty, let actualID = identity?.projectID, actualID != effExpectedID {
            result.violations.append(.init(.projectIdentityMismatch, "expected project ID '\(effExpectedID)', resolved '\(actualID)'"))
        }
        if let effExpectedName, !effExpectedName.isEmpty {
            let actualName = (trimmed as NSString).lastPathComponent
            if actualName.lowercased() != effExpectedName.lowercased() {
                result.violations.append(.init(.projectIdentityMismatch, "expected project '\(effExpectedName)', resolved '\(actualName)'"))
            }
        }

        let files = (await git(["ls-files"])).0.split(whereSeparator: \.isNewline).map(String.init)
        var prof = profile(path: trimmed, branch: branch, commit: commit, trackedFiles: files)
        prof.remoteIdentity = sanitizedRemote
        prof.worktreeID = identity?.worktreeIdentity ?? "main"

        let resolvedCtx: ExecutionContext
        if let existing = executionContext,
           canonicalPath(existing.canonicalRepositoryPath) == trimmed,
           existing.projectUUID == (identity?.projectUUID ?? existing.projectUUID) {
            resolvedCtx = existing
        } else if let identity {
            resolvedCtx = ExecutionContext(
                identity: identity,
                executionID: executionContext?.executionID ?? UUID().uuidString,
                parentExecutionID: executionContext?.parentExecutionID,
                sessionID: executionContext?.sessionID ?? UUID().uuidString,
                accountID: executionContext?.accountID ?? "anon-local",
                originalObjective: request,
                promptRevision: executionContext?.promptRevision ?? 1,
                loopNumber: executionContext?.loopNumber ?? 1,
                attemptNumber: executionContext?.attemptNumber ?? 1
            )
        } else {
            resolvedCtx = ExecutionContext(
                projectUUID: "uuid-" + String(PromptHashing.sha256(trimmed).prefix(16)),
                projectID: prof.projectID,
                projectName: prof.name,
                repositoryIdentity: sanitizedRemote ?? trimmed,
                canonicalRepositoryPath: trimmed,
                sanitizedGitRemoteIdentity: sanitizedRemote,
                branchName: prof.branch,
                commitSHA: prof.commit,
                workspaceID: "ws-" + String(PromptHashing.sha256(trimmed).prefix(12)),
                worktreeID: prof.worktreeID,
                workingTreeSnapshotIdentity: prof.commit,
                originalObjective: request
            )
        }

        var assignmentRejectionReasons: [String] = []
        var eligibleAssignmentCount = 0
        for worker in assignedWorkers {
            let access = WorkerContextPropagationGate.validateWorkerAccess(context: resolvedCtx, worker: worker)
            if !access.isValid {
                result.violations.append(.init(.repositoryInaccessible, access.violations.joined(separator: "; ")))
            }
            if requireRepository {
                let assignment = AgenticExecutionAssignmentGate.validateAssignment(
                    requiresRepository: true,
                    worker: worker,
                    deepSeekAdapterAvailable: worker.capabilityProfile.usesDeepSeekExternalExecutionAdapter
                )
                if !assignment.allowed {
                    if let reason = assignment.rejectionReason {
                        assignmentRejectionReasons.append(reason)
                    }
                } else {
                    eligibleAssignmentCount += 1
                    let workerWorktree: String? = switch worker.capabilityKind {
                    case .localRepositoryAgent:
                        trimmed
                    case .remoteSynchronizedRepositoryWorker:
                        worker.synchronizedRepositoryPath
                    case .inferenceOnlyModel:
                        worker.synchronizedRepositoryPath ?? trimmed
                    }
                    let hsReq = WorkerPreflightHandshakeRequest(
                        executionID: resolvedCtx.executionID,
                        workerID: worker.workerID,
                        workerOperatingSystem: worker.operatingSystem,
                        projectUUID: resolvedCtx.projectUUID,
                        projectID: resolvedCtx.projectID,
                        repositoryIdentity: resolvedCtx.repositoryIdentity,
                        controlPlaneRepositoryPath: resolvedCtx.canonicalRepositoryPath,
                        workerWorktreePath: workerWorktree,
                        expectedGitRevision: resolvedCtx.commitSHA,
                        reportedGitRevision: worker.synchronizedCommitSHA ?? resolvedCtx.commitSHA,
                        authorizedFilesystemAccess: worker.capabilityProfile.supportsRepositoryInspection,
                        functionalCommandExecution: worker.capabilityProfile.supportsCommandExecution,
                        functionalToolResultDelivery: worker.capabilityProfile.supportsToolInvocationAndResultProcessing,
                        evidenceCollectionCapable: worker.capabilityProfile.supportsIndependentVerification
                    )
                    let hsEvidence = WorkerRuntimeCapabilityHandshake.verify(hsReq)
                    result.handshakeEvidences.append(hsEvidence)
                    if !hsEvidence.passed {
                        let gate: IntegrityGate = switch hsEvidence.failureClassification {
                        case .repositoryRevisionMismatch: .commitMismatch
                        case .harnessToolUnavailable, .toolExecutionFailure: .toolsUnavailable
                        case .orchestrationPolicyViolation: .permissionFailure
                        default: .repositoryInaccessible
                        }
                        result.violations.append(.init(gate, hsEvidence.failureReasons.joined(separator: "; ")))
                    }
                }
            }
        }
        if requireRepository && !assignedWorkers.isEmpty && eligibleAssignmentCount == 0 {
            for reason in assignmentRejectionReasons {
                result.violations.append(.init(.toolsUnavailable, reason))
            }
        }

        let cacheKey = ProjectIsolationKeyBuilder.cacheKey(context: resolvedCtx, namespace: "preflight", promptText: request)
        result.checks.append("git HEAD \(commit) on \(branch), \(files.count) tracked files")
        result.checks.append("project UUID \(resolvedCtx.projectUUID) · context \(resolvedCtx.executionContextHash.prefix(12)) · cache \(cacheKey.prefix(10))")
        result.profile = prof
        result.executionContext = resolvedCtx
        return result
    }

    // MARK: Profiling

    static let languageByExtension: [String: String] = [
        "swift": "Swift", "ts": "TypeScript", "tsx": "TypeScript", "js": "JavaScript", "jsx": "JavaScript",
        "mjs": "JavaScript", "cjs": "JavaScript", "py": "Python", "rs": "Rust", "go": "Go", "sol": "Solidity",
        "luau": "Luau", "lua": "Lua", "java": "Java", "kt": "Kotlin", "rb": "Ruby", "cs": "C#", "cpp": "C++",
        "cc": "C++", "c": "C", "h": "C/C++ header", "m": "Objective-C", "php": "PHP", "sql": "SQL", "vue": "Vue",
        "svelte": "Svelte", "dart": "Dart", "scala": "Scala", "sh": "Shell",
    ]

    static func profile(path: String, branch: String, commit: String, trackedFiles: [String]) -> RepositoryProfile {
        var languages: [String: Int] = [:]
        var tags = Set<String>()
        var buildSystems: [String] = []
        var testCommands: [String] = []
        for file in trackedFiles {
            let ext = (file as NSString).pathExtension.lowercased()
            if let lang = languageByExtension[ext] {
                languages[lang, default: 0] += 1
                tags.insert(lang.lowercased())
            }
        }
        let names = Set(trackedFiles.map { ($0 as NSString).lastPathComponent.lowercased() })
        let manifestTags: [(String, String)] = [
            ("package.swift", "swiftpm"), ("cargo.toml", "cargo"), ("go.mod", "go-modules"), ("pyproject.toml", "python-packaging"),
            ("requirements.txt", "python-packaging"), ("foundry.toml", "foundry"), ("hardhat.config.ts", "hardhat"),
            ("hardhat.config.js", "hardhat"), ("wrangler.toml", "cloudflare-workers"), ("wrangler.jsonc", "cloudflare-workers"),
            ("dockerfile", "docker"), ("playwright.config.ts", "playwright"), ("vitest.config.ts", "vitest"),
            ("jest.config.js", "jest"), ("tsconfig.json", "typescript"), ("tsconfig.base.json", "typescript"),
            ("default.project.json", "roblox"), ("podfile", "cocoapods"), ("gemfile", "ruby-bundler"),
        ]
        for (file, tag) in manifestTags where names.contains(file) { tags.insert(tag) }
        if tags.contains("solidity") || tags.contains("foundry") || tags.contains("hardhat") { tags.insert("solidity-toolchain") }

        let fm = FileManager.default
        let packageJSONs = trackedFiles.filter { ($0 as NSString).lastPathComponent == "package.json" }
            .sorted { $0.split(separator: "/").count < $1.split(separator: "/").count }.prefix(40)
        for rel in packageJSONs {
            let full = (path as NSString).appendingPathComponent(rel)
            guard let data = fm.contents(atPath: full),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            var deps: [String] = []
            for key in ["dependencies", "devDependencies", "peerDependencies"] {
                if let d = obj[key] as? [String: Any] { deps += d.keys }
            }
            for dep in deps {
                let d = dep.lowercased()
                let known: [(String, String)] = [
                    ("react", "react"), ("next", "nextjs"), ("vue", "vue"), ("svelte", "svelte"), ("express", "express"),
                    ("vitest", "vitest"), ("jest", "jest"), ("@playwright/test", "playwright"), ("three", "threejs"),
                    ("@openzeppelin/contracts", "openzeppelin"), ("hardhat", "hardhat"), ("ethers", "ethers"),
                    ("wagmi", "ethers"), ("viem", "ethers"), ("wrangler", "cloudflare-workers"), ("zod", "zod"),
                    ("@angular/core", "angular"), ("prisma", "prisma"), ("electron", "electron"),
                ]
                for (name, tag) in known where d == name { tags.insert(tag) }
            }
            if rel == "package.json" {
                buildSystems.append("npm")
                if let scripts = obj["scripts"] as? [String: Any], scripts["test"] != nil { testCommands.append("npm test") }
            }
        }
        if tags.contains("openzeppelin") || tags.contains("hardhat") { tags.insert("solidity-toolchain") }
        if names.contains("package.swift") { buildSystems.append("swiftpm"); testCommands.append("swift test") }
        if names.contains("cargo.toml") { buildSystems.append("cargo"); testCommands.append("cargo test") }
        if names.contains("go.mod") { buildSystems.append("go"); testCommands.append("go test ./...") }
        if names.contains("pyproject.toml") { buildSystems.append("python"); testCommands.append("pytest") }

        let top = ((try? fm.contentsOfDirectory(atPath: path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
        return RepositoryProfile(path: path, name: (path as NSString).lastPathComponent, branch: branch.isEmpty ? "unknown" : branch,
                                 commit: commit, trackedFileCount: trackedFiles.count, languages: languages,
                                 technologies: tags.sorted(), buildSystems: buildSystems, testCommands: testCommands,
                                 topLevelEntries: Array(top.prefix(60)))
    }

    /// Strips looped/appended continuation context so preflight scope/intent inspection
    /// only evaluates the primary objective text.
    public static func primaryObjectiveText(from request: String) -> String {
        let markers = [
            "\nContinue this objective",
            "\nPrevious result",
            "\nFiles inspected:",
            "\nProvenance: review=",
            "\nOriginalReviewProvenance:",
            "\nStructuredRemediationTasks",
            "\nObjectiveSummary:",
            "\nSummary:",
            "\nFindings ("
        ]
        var earliest = request.endIndex
        for marker in markers {
            if let range = request.range(of: marker, options: [.caseInsensitive]) {
                if range.lowerBound < earliest {
                    earliest = range.lowerBound
                }
            }
        }
        return String(request[..<earliest]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Extracts file paths listed in looped `Files inspected:` / `Files reviewed:` / `Files checked:`
    /// or `Previous result` / `Continue this objective` tails so continuation review runs can
    /// exclude already-inspected files and inspect the next batch.
    public static func previouslyInspectedFiles(in request: String) -> Set<String> {
        let sectionMarkers = [
            "Files inspected:",
            "Files reviewed:",
            "Files checked:",
            "Previous result",
            "Continue this objective"
        ]
        var earliest: String.Index?
        for marker in sectionMarkers {
            if let range = request.range(of: marker, options: [.caseInsensitive]) {
                if earliest == nil || range.lowerBound < earliest! {
                    earliest = range.lowerBound
                }
            }
        }
        guard let start = earliest else { return [] }
        let tail = String(request[start...])
        return Set(DeliverableVerifier.extractReferences(tail).map(\.path))
    }

    /// Directories named in the request that exist in the repository; empty means the whole repository.
    public static func reviewScope(for request: String, in profile: RepositoryProfile) -> [String] {
        let primary = primaryObjectiveText(from: request)
        let repoRoot = RepositoryPreflight.canonicalPath(profile.path)
        let trailingPunctuation = CharacterSet(charactersIn: ".,:;)]}\"'`")
        var scope: [String] = []
        for match in primary.matches(of: /[A-Za-z0-9_\-.]+(?:\/[A-Za-z0-9_\-.]+)+\/?/) {
            let rawToken = String(match.output).trimmingCharacters(in: trailingPunctuation)
            let hadTrailingSlash = rawToken.hasSuffix("/")
            let rel = rawToken.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !rel.isEmpty else { continue }
            if !hadTrailingSlash, !(rel as NSString).pathExtension.isEmpty {
                continue
            }
            var isDir: ObjCBool = false
            let full = (profile.path as NSString).appendingPathComponent(rel)
            if FileManager.default.fileExists(atPath: full, isDirectory: &isDir), isDir.boolValue {
                let canonicalRel: String
                if let canonicalFull = try? URL(fileURLWithPath: full).resourceValues(forKeys: [.canonicalPathKey]).canonicalPath,
                   canonicalFull.hasPrefix(repoRoot + "/") {
                    canonicalRel = String(canonicalFull.dropFirst(repoRoot.count + 1))
                } else {
                    canonicalRel = rel
                }
                if !scope.contains(canonicalRel) {
                    scope.append(canonicalRel)
                }
            }
        }
        return scope
    }
}

// MARK: - Source evidence (deterministic executor)

public struct InspectedFile: Codable, Sendable, Equatable, Hashable {
    public let path: String
    public let lineCount: Int
    public let byteCount: Int
    public let sha256: String
    public let excerpt: String
    public let excerptLineCount: Int
}

public struct SourceEvidence: Codable, Sendable, Equatable {
    public var files: [InspectedFile]
    public var candidateFileCount: Int
    public var scope: [String]
    public var commit: String

    public var inspectedPaths: Set<String> { Set(files.map(\.path)) }
    public func file(_ path: String) -> InspectedFile? { files.first { $0.path == path } }

    /// What was actually covered. Discovered, read, transmitted and verified are different claims.
    /// Pass `verifiedPaths` only from a real verification step; without it verification is unreported.
    public func coverageSummary(verifiedPaths: Set<String>? = nil) -> SourceCoverageSummary {
        var full = 0, truncated = 0, untransmitted = 0, sent = 0, total = 0
        for f in files {
            let lines = min(f.excerptLineCount, f.lineCount)
            sent += lines
            total += f.lineCount
            if lines >= f.lineCount { full += 1 }
            else if lines > 0 { truncated += 1 }
            else { untransmitted += 1 }
        }
        return SourceCoverageSummary(candidateFiles: candidateFileCount, filesRead: files.count,
                                     filesFullyTransmitted: full, filesTruncated: truncated,
                                     filesNotTransmitted: untransmitted, linesTransmitted: sent, totalLinesRead: total,
                                     filesVerified: verifiedPaths.map { inspectedPaths.intersection($0).count })
    }
}

public struct SourceCoverageSummary: Codable, Sendable, Equatable {
    public let candidateFiles: Int
    public let filesRead: Int
    public let filesFullyTransmitted: Int
    public let filesTruncated: Int
    /// Read, but not one line fitted the per-file byte limit.
    public let filesNotTransmitted: Int
    public let linesTransmitted: Int
    /// Lines in the files read, not in all candidate files.
    public let totalLinesRead: Int
    /// nil when no verification result was supplied.
    public let filesVerified: Int?

    public var summaryLine: String {
        "\(candidateFiles) candidate files discovered, \(filesRead) read; transmitted: \(filesFullyTransmitted) fully, "
            + "\(filesTruncated) truncated, \(filesNotTransmitted) not at all; "
            + "\(linesTransmitted) of \(totalLinesRead) lines in read files; "
            + (filesVerified.map { "\($0) files verified" } ?? "verification not reported")
    }
}

public enum SourceEvidenceCollector {
    static let sourceExtensions: Set<String> = ["swift", "ts", "tsx", "js", "jsx", "mjs", "cjs", "py", "rs", "go", "sol", "luau", "lua",
                                                "java", "kt", "rb", "cs", "cpp", "cc", "c", "h", "m", "php", "vue", "svelte",
                                                "dart", "scala"]

    /// Reads real files from the repository at the profiled commit. Bounded by the contract budget.
    public static func collect(profile: RepositoryProfile, scope: [String], budget: ExecutionBudget,
                               excluding: Set<String> = []) async -> (SourceEvidence, ToolExecutionEvidence?) {
        let listing = try? await ProcessRunner.capture("/usr/bin/git", ["-C", profile.path, "ls-files"], timeout: 20)
        let tracked = listing?.stdout.split(whereSeparator: \.isNewline).map(String.init) ?? []
        let tool = listing.map { ToolExecutionEvidence(command: "git ls-files", exitCode: $0.status, output: $0.stdout) }
        let lowerScopes = scope.map { $0.lowercased() }
        let candidates = tracked.filter { rel in
            let ext = (rel as NSString).pathExtension.lowercased()
            guard sourceExtensions.contains(ext), !rel.contains(".min."), !excluding.contains(rel) else { return false }
            let parts = rel.split(separator: "/").map(String.init)
            if parts.dropLast().contains(where: { RepositoryPreflight.skippedDirectories.contains($0) }) { return false }
            if !lowerScopes.isEmpty {
                let lowerRel = rel.lowercased()
                if !lowerScopes.contains(where: { lowerRel == $0 || lowerRel.hasPrefix($0 + "/") }) { return false }
            }
            return true
        }
        // Prefer production source over tests and scripts, then spread across directories.
        func priority(_ rel: String) -> Int {
            let l = rel.lowercased()
            if l.contains("/src/") || l.hasPrefix("src/") || l.hasPrefix("sources/") || l.contains("/sources/") { return 0 }
            if l.contains("test") || l.contains("spec") { return 2 }
            if l.hasPrefix("scripts/") || l.hasPrefix("tools/") { return 3 }
            return 1
        }
        var buckets: [String: [String]] = [:]
        for rel in candidates.sorted() {
            let parts = rel.split(separator: "/")
            let key = parts.prefix(min(3, max(1, parts.count - 1))).joined(separator: "/") + "#\(priority(rel))"
            buckets[key, default: []].append(rel)
        }
        let orderedKeys = buckets.keys.sorted { a, b in
            let pa = Int(a.split(separator: "#").last ?? "9") ?? 9, pb = Int(b.split(separator: "#").last ?? "9") ?? 9
            return pa == pb ? a < b : pa < pb
        }
        var picked: [String] = []
        var round = 0
        while picked.count < budget.maxFilesInspected {
            var added = false
            for key in orderedKeys {
                guard let list = buckets[key], round < list.count else { continue }
                picked.append(list[round])
                added = true
                if picked.count >= budget.maxFilesInspected { break }
            }
            if !added { break }
            round += 1
        }
        var files: [InspectedFile] = []
        for rel in picked {
            let full = (profile.path as NSString).appendingPathComponent(rel)
            guard let data = FileManager.default.contents(atPath: full), data.count <= 400_000,
                  let text = String(data: data, encoding: .utf8) else { continue }
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            var excerptLines: [Substring] = []
            var bytes = 0
            for line in lines {
                bytes += line.utf8.count + 1
                if bytes > budget.maxBytesPerFile { break }
                excerptLines.append(line)
            }
            let numbered = excerptLines.enumerated().map { "\($0.offset + 1)| \($0.element)" }.joined(separator: "\n")
            files.append(InspectedFile(path: rel, lineCount: lines.count, byteCount: data.count,
                                       sha256: String(PromptHashing.sha256(text).prefix(16)), excerpt: numbered,
                                       excerptLineCount: excerptLines.count))
        }
        return (SourceEvidence(files: files, candidateFileCount: candidates.count, scope: scope, commit: profile.commit), tool)
    }
}
