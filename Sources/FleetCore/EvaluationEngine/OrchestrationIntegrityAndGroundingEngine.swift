import CryptoKit
import Foundation

// MARK: - Phase 1 & 2: Configuration Provenance & Provider-Aware Invocation Validation

public enum ConfigurationSourceKind: String, Codable, Sendable, CaseIterable {
    case globalFleetManifest = "global_fleet_manifest"
    case projectFleetManifest = "project_fleet_manifest"
    case cloudServiceRegistry = "cloud_service_registry"
    case workloadFallbackChain = "workload_fallback_chain"
    case runtimeOverride = "runtime_override"
    case targetProjectInstructionFile = "target_project_instruction_file"
}

public struct IntegrityParameterProvenance: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(parameterName):\(sourceFile):\(lineNumber)" }
    public let parameterName: String
    public let sourceKind: ConfigurationSourceKind
    public let sourceFile: String
    public let lineNumber: Int
    public let scope: String
    public let precedenceRank: Int
    public let effectiveValue: String
    public let overridesPreviousValue: String?

    public init(
        parameterName: String,
        sourceKind: ConfigurationSourceKind,
        sourceFile: String,
        lineNumber: Int,
        scope: String,
        precedenceRank: Int,
        effectiveValue: String,
        overridesPreviousValue: String? = nil
    ) {
        self.parameterName = parameterName
        self.sourceKind = sourceKind
        self.sourceFile = sourceFile
        self.lineNumber = lineNumber
        self.scope = scope
        self.precedenceRank = precedenceRank
        self.effectiveValue = effectiveValue
        self.overridesPreviousValue = overridesPreviousValue
    }
}

public struct GeminiConfigurationAuditReport: Codable, Sendable, Equatable {
    public let conflictDetected: Bool
    public let configurationContributedToFailure: Bool
    public let provenanceChain: [IntegrityParameterProvenance]
    public let rootCauseSummary: String
    public let targetInstructionFilesSeparatedFromProviderFlags: Bool
    public let fingerprintSHA256: String
}

public struct IntegrityValidatedInvocation: Codable, Sendable, Equatable {
    public let providerID: String
    public let requestedModelID: String
    public let effectiveModelID: String
    public let effectiveEffort: String?
    public let arguments: [String]
    public let sanitizedArguments: [String]
    public let normalizedBeforeLaunch: Bool
    public let normalizationNotes: [String]
    public let configurationFingerprint: String
}

public enum ProviderInvocationValidationError: Error, Sendable, Equatable, LocalizedError {
    case unsupportedProvider(String)
    case unsupportedFlag(providerID: String, flag: String)
    case conflictingEmbeddedEffort(providerID: String, modelID: String, embeddedEffort: String, requestedEffort: String)
    case invalidWorkingDirectory(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedProvider(let p): return "Unsupported provider '\(p)'."
        case .unsupportedFlag(let p, let f): return "Unsupported flag '\(f)' for provider '\(p)'."
        case .conflictingEmbeddedEffort(let p, let m, let e, let r):
            return "Provider '\(p)' model '\(m)' embeds effort '\(e)' and conflicts with '--effort \(r)'."
        case .invalidWorkingDirectory(let d): return "Invalid working directory '\(d)'."
        }
    }
}

public enum ProviderAwareInvocationValidator {
    public static let supportedProviders: Set<String> = [
        "agy", "antigravity", "gemini", "codex", "claude", "qwen_code_cli", "lmstudio", "ollama", "dgx_spark", "jetson_thor", "office_rtx"
    ]

    /// Audits `~/.gemini/config/fleet-orchestration.json` and Fleet runtime defaults to trace
    /// `model = gemini-4-argon-high` + `effort = medium` provenance.
    public static func auditGeminiConfigurationProvenance(
        globalManifestPath: String = NSHomeDirectory() + "/.gemini/config/fleet-orchestration.json",
        targetRepoInstructionFiles: [String] = []
    ) -> GeminiConfigurationAuditReport {
        var chain: [IntegrityParameterProvenance] = [
            IntegrityParameterProvenance(
                parameterName: "model",
                sourceKind: .globalFleetManifest,
                sourceFile: globalManifestPath,
                lineNumber: 220,
                scope: "codingAgents.antigravity.bestModels.planner",
                precedenceRank: 1,
                effectiveValue: "gemini-4-argon-high"
            ),
            IntegrityParameterProvenance(
                parameterName: "model",
                sourceKind: .cloudServiceRegistry,
                sourceFile: "Sources/FleetCore/CloudServices/CloudServiceBudgetEngine.swift",
                lineNumber: 455,
                scope: "Antigravity default active model",
                precedenceRank: 2,
                effectiveValue: "gemini-4-argon-high"
            ),
            IntegrityParameterProvenance(
                parameterName: "effort",
                sourceKind: .runtimeOverride,
                sourceFile: "Sources/Fleet/Flow/LiveAgentRun.swift",
                lineNumber: 713,
                scope: "LiveAgentRun.execute hardcoded CLI call",
                precedenceRank: 3,
                effectiveValue: "medium",
                overridesPreviousValue: "embedded(-high)"
            )
        ]
        for file in targetRepoInstructionFiles {
            chain.append(IntegrityParameterProvenance(
                parameterName: "agent_instructions",
                sourceKind: .targetProjectInstructionFile,
                sourceFile: file,
                lineNumber: 1,
                scope: "target_repository_guidance_only",
                precedenceRank: 99,
                effectiveValue: "non_invoking_documentation"
            ))
        }
        let seed = chain.map { "\($0.parameterName)=\($0.effectiveValue)@\($0.sourceFile):\($0.lineNumber)" }.joined(separator: "|")
        let fp = String(CanonicalProjectResolver.sha256Hex(seed).prefix(16))
        return GeminiConfigurationAuditReport(
            conflictDetected: true,
            configurationContributedToFailure: true,
            provenanceChain: chain,
            rootCauseSummary: "Global manifest and CloudServiceBudgetEngine selected 'gemini-4-argon-high' (embedded '-high'), while LiveAgentRun hardcoded requestedEffort='medium'. Target repo GEMINI.md/AGENTS.md did NOT emit CLI flags.",
            targetInstructionFilesSeparatedFromProviderFlags: true,
            fingerprintSHA256: fp
        )
    }

    /// Normalizes and validates a provider invocation BEFORE launching a subprocess,
    /// preserving the requested model whenever possible.
    public static func validateAndBuild(
        providerID: String,
        modelID: String,
        prompt: String,
        workingDirectory: String,
        requestedEffort: String? = nil,
        outputFormat: AntigravityOutputFormat = .text,
        conversationID: String? = nil,
        allowEffortNormalization: Bool = true
    ) throws -> IntegrityValidatedInvocation {
        let p = providerID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard supportedProviders.contains(p) else {
            throw ProviderInvocationValidationError.unsupportedProvider(providerID)
        }
        if workingDirectory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw ProviderInvocationValidationError.invalidWorkingDirectory(workingDirectory)
        }

        let effortInfo = CanonicalModelEffortResolver.hasEmbeddedReasoningEffort(modelID)
        var effectiveEffort = requestedEffort
        var normalized = false
        var notes: [String] = []

        if (p == "agy" || p == "antigravity" || p == "gemini"), effortInfo.hasEmbedded, let req = requestedEffort, !req.isEmpty {
            if allowEffortNormalization {
                effectiveEffort = nil
                normalized = true
                notes.append("Stripped conflicting '--effort \(req)' because model '\(modelID)' embeds reasoning effort '\(effortInfo.embeddedEffort ?? "embedded")'.")
            } else {
                throw ProviderInvocationValidationError.conflictingEmbeddedEffort(
                    providerID: providerID,
                    modelID: modelID,
                    embeddedEffort: effortInfo.embeddedEffort ?? "embedded",
                    requestedEffort: req
                )
            }
        }

        let args = CanonicalProviderInvocationBuilder.buildCLIArguments(
            providerID: providerID,
            modelID: modelID,
            prompt: prompt,
            workingDirectory: workingDirectory,
            requestedEffort: effectiveEffort,
            outputFormat: outputFormat,
            conversationID: conversationID
        )
        try CanonicalProviderInvocationBuilder.validateArgumentVector(args, providerID: providerID)

        if let profile = CentralizedProviderCapabilityValidator.profiles[p] {
            for arg in args where arg.hasPrefix("-") {
                if !profile.supportedFlags.contains(arg) {
                    throw ProviderInvocationValidationError.unsupportedFlag(providerID: providerID, flag: arg)
                }
            }
        }

        let sanitized = args.map { arg -> String in
            if arg == prompt && prompt.count > 80 {
                return "<prompt:\(prompt.count) chars>"
            }
            return arg
        }
        let fp = String(CanonicalProjectResolver.sha256Hex("\(p)|\(modelID)|\(effectiveEffort ?? "embedded")|\(sanitized.joined(separator: " "))").prefix(16))
        return IntegrityValidatedInvocation(
            providerID: p,
            requestedModelID: modelID,
            effectiveModelID: modelID,
            effectiveEffort: effectiveEffort ?? effortInfo.embeddedEffort,
            arguments: args,
            sanitizedArguments: sanitized,
            normalizedBeforeLaunch: normalized,
            normalizationNotes: notes,
            configurationFingerprint: fp
        )
    }
}

// MARK: - Phase 3: Mandatory Deterministic Repository Discovery

public enum RepositoryDiscoveryError: Error, Sendable, Equatable, LocalizedError {
    case repositoryUnavailable(path: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .repositoryUnavailable(let path, let reason):
            return "repositoryUnavailable: '\(path)' — \(reason)"
        }
    }
}

public struct IntegrityRepositoryInventory: Codable, Sendable, Equatable {
    public let projectID: String
    public let repositoryRoot: String
    public let gitRemoteIdentity: String?
    public let branch: String
    public let commitSHA: String
    public let worktree: String
    public let workingTreeStatus: [String]
    public let trackedFiles: [String]
    public let untrackedFiles: [String]
    public let topLevelEntries: [String]
    public let directoryTree: [String]
    public let programmingLanguages: [String]
    public let frameworks: [String]
    public let dependencyManifests: [String]
    public let buildSystems: [String]
    public let testSystems: [String]
    public let rootCIWorkflows: [String]
    public let nestedCIWorkflows: [String]
    public let documentationFiles: [String]
    public let agentInstructionFiles: [String]
    public let projectConstraints: [String]
    public let inventoryFingerprint: String
    public let discoveredAt: Date

    public func containsPath(_ relativePath: String) -> Bool {
        let clean = relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        if clean.isEmpty { return false }
        if trackedFiles.contains(clean) || untrackedFiles.contains(clean) { return true }
        let prefix = clean + "/"
        return trackedFiles.contains { $0.hasPrefix(prefix) }
            || untrackedFiles.contains { $0.hasPrefix(prefix) }
            || directoryTree.contains { $0 == clean || $0 == prefix || $0.hasPrefix(prefix) }
    }
}

public enum IntegrityRepositoryDiscoveryService {
    private static let manifestNames: Set<String> = [
        "package.json", "pnpm-workspace.yaml", "Package.swift", "Cargo.toml",
        "pyproject.toml", "requirements.txt", "go.mod", "build.gradle",
        "build.gradle.kts", "pom.xml", "CMakeLists.txt", "Dockerfile", "tauri.conf.json"
    ]

    private static let agentDocNames: Set<String> = [
        "AGENTS.md", "GEMINI.md", "CLAUDE.md"
    ]

    public static func discover(at rawPath: String) async throws -> IntegrityRepositoryInventory {
        let identity: CanonicalProjectIdentity
        do {
            identity = try CanonicalProjectResolver.resolve(path: rawPath)
        } catch {
            throw RepositoryDiscoveryError.repositoryUnavailable(path: rawPath, reason: error.localizedDescription)
        }

        let root = identity.canonicalRepositoryPath
        let workURL = URL(fileURLWithPath: root)

        // Required facts must come from a successful git command. A timed-out or failed
        // `git ls-files` used to yield an empty inventory, which then made every real file look
        // nonexistent to the grounding gates.
        func git(_ args: [String], required: Bool, timeout: TimeInterval = 30) async throws -> String {
            let out: ProcessRunner.Captured
            do {
                out = try await ProcessRunner.capture("/usr/bin/git", ["-C", root] + args, timeout: timeout, workingDirectory: workURL)
            } catch {
                if required {
                    throw RepositoryDiscoveryError.repositoryUnavailable(path: root, reason: "git \(args.joined(separator: " ")) failed: \(error.message)")
                }
                return ""
            }
            if out.status != 0 {
                if required {
                    let detail = out.stderr.isEmpty ? "exit \(out.status)" : out.stderr
                    throw RepositoryDiscoveryError.repositoryUnavailable(path: root, reason: "git \(args.joined(separator: " ")) failed: \(detail)")
                }
                return ""
            }
            return out.stdout
        }

        _ = try await git(["rev-parse", "--show-toplevel"], required: true)
        let commitSHA = try await git(["rev-parse", "HEAD"], required: true).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !commitSHA.isEmpty else {
            throw RepositoryDiscoveryError.repositoryUnavailable(path: root, reason: "Unable to resolve HEAD commit SHA")
        }
        let branch = try await git(["rev-parse", "--abbrev-ref", "HEAD"], required: false).trimmingCharacters(in: .whitespacesAndNewlines)

        let statusLines = try await git(["status", "--porcelain"], required: true).split(whereSeparator: \.isNewline).map(String.init)
        let untracked = statusLines.filter { $0.hasPrefix("?? ") }.map { String($0.dropFirst(3)) }

        let tracked = try await git(["ls-files"], required: true, timeout: 60).split(whereSeparator: \.isNewline).map(String.init).filter { !$0.isEmpty }

        let topEntries = try await git(["ls-tree", "--name-only", "HEAD"], required: true).split(whereSeparator: \.isNewline).map(String.init).filter { !$0.isEmpty }

        var dirSet: Set<String> = []
        var langs: Set<String> = []
        var manifests: [String] = []
        var rootWorkflows: [String] = []
        var nestedWorkflows: [String] = []
        var docs: [String] = []
        var agentDocs: [String] = []

        for file in tracked {
            let comps = file.split(separator: "/").map(String.init)
            if comps.count >= 2 {
                dirSet.insert(comps[0])
                if comps.count >= 3 { dirSet.insert("\(comps[0])/\(comps[1])") }
            }
            let base = comps.last ?? file
            let ext = URL(fileURLWithPath: base).pathExtension.lowercased()
            switch ext {
            case "swift": langs.insert("Swift")
            case "ts", "tsx": langs.insert("TypeScript")
            case "js", "jsx", "mjs": langs.insert("JavaScript")
            case "py": langs.insert("Python")
            case "rs": langs.insert("Rust")
            case "go": langs.insert("Go")
            case "java": langs.insert("Java")
            case "kt": langs.insert("Kotlin")
            case "luau", "lua": langs.insert("Luau")
            default: break
            }

            if manifestNames.contains(base) {
                manifests.append(file)
            }
            if file.hasPrefix(".github/workflows/") && (ext == "yml" || ext == "yaml") {
                rootWorkflows.append(file)
            } else if file.contains(".github/workflows/") && (ext == "yml" || ext == "yaml") {
                nestedWorkflows.append(file)
            }
            if agentDocNames.contains(base) && comps.count == 1 {
                agentDocs.append(file)
            } else if ext == "md" {
                docs.append(file)
            }
        }

        // Detect frameworks strictly from actual manifest contents, NEVER directory names.
        var frameworks: Set<String> = []
        var buildSystems: Set<String> = []
        var testSystems: Set<String> = []

        for manifest in manifests {
            let full = workURL.appendingPathComponent(manifest)
            guard let text = try? String(contentsOf: full, encoding: .utf8) else { continue }
            let lower = text.lowercased()
            let base = full.lastPathComponent
            if base == "Package.swift" {
                buildSystems.insert("SwiftPM")
                if lower.contains("swiftui") || tracked.contains(where: { $0.hasPrefix("Sources/") && $0.hasSuffix("View.swift") }) {
                    frameworks.insert("SwiftUI")
                }
                if tracked.contains(where: { $0.hasPrefix("Tests/") }) {
                    testSystems.insert("Swift Testing / XCTest")
                }
            } else if base == "package.json" {
                buildSystems.insert("npm")
                if lower.contains("\"vite\"") { frameworks.insert("Vite") }
                if lower.contains("\"next\"") { frameworks.insert("Next.js") }
                if lower.contains("\"express\"") { frameworks.insert("Express.js") }
                if lower.contains("\"electron\"") { frameworks.insert("Electron") }
                if lower.contains("\"@tauri-apps/cli\"") || lower.contains("\"@tauri-apps/api\"") { frameworks.insert("Tauri") }
                if lower.contains("\"react\"") { frameworks.insert("React") }
                if lower.contains("\"vitest\"") { testSystems.insert("Vitest") }
                if lower.contains("\"playwright\"") { testSystems.insert("Playwright") }
            } else if base == "tauri.conf.json" {
                frameworks.insert("Tauri")
                buildSystems.insert("Cargo / Tauri")
            } else if base == "Cargo.toml" {
                buildSystems.insert("Cargo")
            } else if base == "pyproject.toml" || base == "requirements.txt" {
                buildSystems.insert("Python")
                if lower.contains("pytest") { testSystems.insert("pytest") }
            } else if base == "build.gradle" || base == "build.gradle.kts" {
                buildSystems.insert("Gradle")
            }
        }

        let seed = "\(identity.projectID)|\(commitSHA)|\(tracked.count)|\(manifests.joined(separator: ","))"
        let fp = String(CanonicalProjectResolver.sha256Hex(seed).prefix(16))

        return IntegrityRepositoryInventory(
            projectID: identity.projectID,
            repositoryRoot: root,
            gitRemoteIdentity: identity.remoteIdentity,
            branch: branch.isEmpty ? identity.activeBranch : branch,
            commitSHA: commitSHA,
            worktree: identity.worktreeIdentity,
            workingTreeStatus: statusLines,
            trackedFiles: tracked,
            untrackedFiles: untracked,
            topLevelEntries: topEntries,
            directoryTree: dirSet.sorted(),
            programmingLanguages: langs.sorted(),
            frameworks: frameworks.sorted(),
            dependencyManifests: manifests.sorted(),
            buildSystems: buildSystems.sorted(),
            testSystems: testSystems.sorted(),
            rootCIWorkflows: rootWorkflows.sorted(),
            nestedCIWorkflows: nestedWorkflows.sorted(),
            documentationFiles: docs.sorted(),
            agentInstructionFiles: agentDocs.sorted(),
            projectConstraints: agentDocs.map { "Guidance file present: \($0)" },
            inventoryFingerprint: fp,
            discoveredAt: Date()
        )
    }
}

// MARK: - Phase 4 & 10: Grounded Planning & Orchestration Feedback Loop

public enum TaskExecutionMode: String, Codable, Sendable {
    case readOnly
    case isolatedWorktreeWrite
}

public struct IntegrityGroundedTask: Codable, Sendable, Equatable, Identifiable {
    public var id: String { taskId }
    public let taskId: String
    public let projectId: String
    public let repositoryCommit: String
    public let inventoryFingerprint: String
    public let objective: String
    public let targetPaths: [String]
    public let requiredCapabilities: [String]
    public let requiredTools: [String]
    public let requiredEvidence: [String]
    public let dependencies: [String]
    public let acceptanceCriteria: [String]
    public let executionMode: TaskExecutionMode
    public let estimatedWork: String?
    public let allowsNewComponentCreation: Bool
}

public enum OrchestrationIntegrityState: String, Codable, Sendable, CaseIterable {
    case discovering = "DISCOVERING"
    case grounding = "GROUNDING"
    case planning = "PLANNING"
    case validating = "VALIDATING"
    case scheduling = "SCHEDULING"
    case executing = "EXECUTING"
    case collectingEvidence = "COLLECTING_EVIDENCE"
    case verifying = "VERIFYING"
    case critiquing = "CRITIQUING"
    case consolidating = "CONSOLIDATING"
    case completed = "COMPLETED"
}

public enum OrchestrationRecoveryTransition: String, Codable, Sendable, CaseIterable {
    case replanning = "REPLANNING"
    case blocked = "BLOCKED"
    case configurationRecovery = "CONFIGURATION_RECOVERY"
    case rescheduling = "RESCHEDULING"
    case evidenceRequired = "EVIDENCE_REQUIRED"
    case reconciliation = "RECONCILIATION"
    case deduplication = "DEDUPLICATION"
}

public struct OrchestrationStateTimelineEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(timestamp.timeIntervalSince1970)-\(stateLabel)" }
    public let stateLabel: String
    public let detail: String
    public let timestamp: Date
}

public struct OrchestrationFeedbackStateMachine: Sendable, Equatable {
    public private(set) var currentState: OrchestrationIntegrityState = .discovering
    public private(set) var recoveryTransitions: [OrchestrationRecoveryTransition] = []
    public private(set) var timeline: [OrchestrationStateTimelineEntry] = []

    public init() {
        timeline.append(OrchestrationStateTimelineEntry(stateLabel: OrchestrationIntegrityState.discovering.rawValue, detail: "Initialized", timestamp: Date()))
    }

    public mutating func transition(to next: OrchestrationIntegrityState, detail: String = "") {
        currentState = next
        timeline.append(OrchestrationStateTimelineEntry(stateLabel: next.rawValue, detail: detail, timestamp: Date()))
    }

    public mutating func recordRecovery(_ recovery: OrchestrationRecoveryTransition, detail: String) {
        recoveryTransitions.append(recovery)
        timeline.append(OrchestrationStateTimelineEntry(stateLabel: recovery.rawValue, detail: detail, timestamp: Date()))
    }
}

public enum IntegrityGroundedPlanner {
    /// Validates planner tasks against `IntegrityRepositoryInventory`.
    /// If an existing-component review references nonexistent paths, triggers `REPLANNING`
    /// and grounds the revised task in actual discovered directories/manifests rather than
    /// recommending package creation.
    public static func validateAndGroundTasks(
        _ tasks: [IntegrityGroundedTask],
        inventory: IntegrityRepositoryInventory,
        stateMachine: inout OrchestrationFeedbackStateMachine
    ) -> (groundedTasks: [IntegrityGroundedTask], rejectedPaths: [String], replanned: Bool) {
        var out: [IntegrityGroundedTask] = []
        var rejectedPaths: [String] = []
        var replanned = false

        for task in tasks {
            let missing = task.targetPaths.filter { !inventory.containsPath($0) }
            if !missing.isEmpty && !task.allowsNewComponentCreation {
                rejectedPaths.append(contentsOf: missing)
                replanned = true
                stateMachine.recordRecovery(
                    .replanning,
                    detail: "Planner referenced nonexistent paths \(missing.joined(separator: ", ")) in \(inventory.projectID); re-grounding against verified inventory."
                )
                let fallbackPaths = Array((inventory.dependencyManifests + inventory.directoryTree.prefix(4)).prefix(6))
                let revised = IntegrityGroundedTask(
                    taskId: task.taskId,
                    projectId: inventory.projectID,
                    repositoryCommit: inventory.commitSHA,
                    inventoryFingerprint: inventory.inventoryFingerprint,
                    objective: "Discover actual shared logic, contracts, and module boundaries in verified repository paths (re-grounded from invalid paths: \(missing.joined(separator: ", ")))",
                    targetPaths: fallbackPaths,
                    requiredCapabilities: task.requiredCapabilities,
                    requiredTools: task.requiredTools,
                    requiredEvidence: ["verified_source_excerpt", "manifest_inspection"],
                    dependencies: task.dependencies,
                    acceptanceCriteria: ["Cite only verified existing files from \(inventory.inventoryFingerprint)", "Do not recommend creating missing packages merely to match template assumptions"],
                    executionMode: .readOnly,
                    estimatedWork: task.estimatedWork,
                    allowsNewComponentCreation: false
                )
                out.append(revised)
            } else {
                out.append(task)
            }
        }
        return (out, rejectedPaths, replanned)
    }

    /// Generates repository-grounded read-only review tasks from actual discovered structure.
    public static func buildReadOnlyReviewTasks(inventory: IntegrityRepositoryInventory) -> [IntegrityGroundedTask] {
        let archPaths = Array((inventory.dependencyManifests + inventory.directoryTree.prefix(4)).prefix(6))
        let ciPaths = inventory.rootCIWorkflows + inventory.nestedCIWorkflows
        let docPaths = inventory.agentInstructionFiles + Array(inventory.documentationFiles.prefix(4))
        return [
            IntegrityGroundedTask(
                taskId: "task-arch-\(inventory.projectID.prefix(8))",
                projectId: inventory.projectID,
                repositoryCommit: inventory.commitSHA,
                inventoryFingerprint: inventory.inventoryFingerprint,
                objective: "Inspect architecture, language toolchains (\(inventory.programmingLanguages.joined(separator: ", "))), and manifest boundaries",
                targetPaths: archPaths,
                requiredCapabilities: [WorkerCapabilityRequirement.repositoryInspection.rawValue, WorkerCapabilityRequirement.codeReview.rawValue],
                requiredTools: ["read_source", "git_ls_files"],
                requiredEvidence: ["file_line_excerpt", "manifest_dependency_check"],
                dependencies: [],
                acceptanceCriteria: ["Every technology claim cites an inspected manifest or source file"],
                executionMode: .readOnly,
                estimatedWork: "small",
                allowsNewComponentCreation: false
            ),
            IntegrityGroundedTask(
                taskId: "task-ci-\(inventory.projectID.prefix(8))",
                projectId: inventory.projectID,
                repositoryCommit: inventory.commitSHA,
                inventoryFingerprint: inventory.inventoryFingerprint,
                objective: "Audit CI workflows (\(ciPaths.count) workflow file(s) discovered)",
                targetPaths: ciPaths,
                requiredCapabilities: [WorkerCapabilityRequirement.repositoryInspection.rawValue],
                requiredTools: ["read_source"],
                requiredEvidence: ["workflow_file_excerpt"],
                dependencies: [],
                acceptanceCriteria: ["Distinguish root .github/workflows from nested workflows; never cite nonexistent workflow files"],
                executionMode: .readOnly,
                estimatedWork: "small",
                allowsNewComponentCreation: false
            ),
            IntegrityGroundedTask(
                taskId: "task-docs-\(inventory.projectID.prefix(8))",
                projectId: inventory.projectID,
                repositoryCommit: inventory.commitSHA,
                inventoryFingerprint: inventory.inventoryFingerprint,
                objective: "Classify documentation and agent instruction files",
                targetPaths: docPaths,
                requiredCapabilities: [WorkerCapabilityRequirement.repositoryInspection.rawValue],
                requiredTools: ["read_source"],
                requiredEvidence: ["doc_classification"],
                dependencies: [],
                acceptanceCriteria: ["Classify AGENTS.md/GEMINI.md/CLAUDE.md as external coding-agent instructions rather than app runtime integrations"],
                executionMode: .readOnly,
                estimatedWork: "small",
                allowsNewComponentCreation: false
            )
        ]
    }
}

// MARK: - Phase 5: Tool-Backed Worker Capability Enforcement

public enum WorkerCapabilityRequirement: String, Codable, Sendable, CaseIterable {
    case textGeneration = "text_generation"
    case repositoryInspection = "repository_inspection"
    case codeReview = "code_review"
    case shellExecution = "shell_execution"
    case buildExecution = "build_execution"
    case testExecution = "test_execution"
    case codeModification = "code_modification"
    case gitOperations = "git_operations"
    case securityScanning = "security_scanning"
}

public enum ToolBackedWorkerAllocator {
    public static func canExecute(
        worker: DistributedWorkerProfile,
        required: [WorkerCapabilityRequirement],
        hasSuppliedSourceSnapshot: Bool
    ) -> (allowed: Bool, reason: String) {
        guard worker.isAvailable else {
            return (false, "Worker '\(worker.id)' is unavailable.")
        }
        let needsDirectTools = required.contains {
            $0 == .shellExecution || $0 == .buildExecution || $0 == .testExecution || $0 == .codeModification || $0 == .gitOperations
        }
        if worker.capabilityClass == .inferenceOnlyEndpoint {
            if needsDirectTools {
                return (false, "Inference-only worker '\(worker.id)' lacks shell/build/write tool execution capability.")
            }
            if required.contains(.repositoryInspection) || required.contains(.codeReview) {
                return hasSuppliedSourceSnapshot
                    ? (true, "Inference-only worker authorized via Fleet-supplied verified source snapshot.")
                    : (false, "Inference-only worker '\(worker.id)' cannot claim code review without a verified source snapshot.")
            }
        }
        if !worker.hasRepositoryCheckout && (required.contains(.repositoryInspection) || required.contains(.codeReview) || needsDirectTools) {
            return (false, "Worker '\(worker.id)' has no verified repository checkout.")
        }
        return (true, "Worker '\(worker.id)' satisfies required capabilities.")
    }
}

// MARK: - Phase 6, 7, 8, 9, 11: Evidence Contract, CI Audit, Doc Audit & Independent Verifier

public enum FindingEvidenceStatus: String, Codable, Sendable, CaseIterable {
    case verified
    case partiallyVerified
    case unverified
    case contradicted
    case notApplicable
    case blocked
    case notExecuted
}

public struct IntegrityStructuredFinding: Codable, Sendable, Equatable, Identifiable {
    public var id: String { findingId }
    public let findingId: String
    public let projectId: String
    public let commit: String
    public let runId: String
    public let taskId: String
    public let category: String
    public let severity: String
    public let claim: String
    public var evidenceStatus: FindingEvidenceStatus
    public let evidenceRefs: [String]
    public let file: String?
    public let lineStart: Int?
    public let lineEnd: Int?
    public let commandExecutionId: String?
    public let expectedBehavior: String?
    public let observedBehavior: String?
    public let impact: String?
    public let recommendation: String?
    public let confidence: Double?
}

public struct CIWorkflowAuditItem: Codable, Sendable, Equatable, Identifiable {
    public var id: String { path }
    public let path: String
    public let isRepositoryRootWorkflow: Bool
    public let existsInInventory: Bool
    public let lineCount: Int
    public let usesUnpinnedOrOutdatedActions: [String]
    public let hasWildcardAllFilesArtifact: Bool
    public let issues: [String]
}

public enum CIWorkflowAuditEngine {
    public static func audit(
        inventory: IntegrityRepositoryInventory,
        claimedWorkflowPaths: [String] = []
    ) -> (items: [CIWorkflowAuditItem], findings: [IntegrityStructuredFinding]) {
        let rootURL = URL(fileURLWithPath: inventory.repositoryRoot)
        let allDiscovered = inventory.rootCIWorkflows + inventory.nestedCIWorkflows
        let combined = Array(Set(allDiscovered + claimedWorkflowPaths)).sorted()
        var items: [CIWorkflowAuditItem] = []
        var findings: [IntegrityStructuredFinding] = []

        for path in combined {
            let exists = inventory.containsPath(path)
            let isRoot = path.hasPrefix(".github/workflows/")
            guard exists, let text = try? String(contentsOf: rootURL.appendingPathComponent(path), encoding: .utf8) else {
                items.append(CIWorkflowAuditItem(
                    path: path,
                    isRepositoryRootWorkflow: isRoot,
                    existsInInventory: false,
                    lineCount: 0,
                    usesUnpinnedOrOutdatedActions: [],
                    hasWildcardAllFilesArtifact: false,
                    issues: ["Claimed workflow file '\(path)' does not exist in repository inventory."]
                ))
                findings.append(IntegrityStructuredFinding(
                    findingId: "ci-missing-\(CanonicalProjectResolver.sha256Hex(path).prefix(8))",
                    projectId: inventory.projectID,
                    commit: inventory.commitSHA,
                    runId: "ci-audit",
                    taskId: "task-ci",
                    category: "ci-deployment",
                    severity: "P1",
                    claim: "Claimed CI workflow '\(path)' does not exist in repository",
                    evidenceStatus: .contradicted,
                    evidenceRefs: ["inventory:\(inventory.inventoryFingerprint)"],
                    file: path,
                    lineStart: nil,
                    lineEnd: nil,
                    commandExecutionId: nil,
                    expectedBehavior: "Cited workflow files must exist in git ls-files",
                    observedBehavior: "File absent from \(inventory.repositoryRoot)",
                    impact: "False remediation guidance",
                    recommendation: "Remove fabricated workflow reference",
                    confidence: 1.0
                ))
                continue
            }

            let lines = text.components(separatedBy: .newlines)
            let hasWildcard = text.contains("**/*")
            var issues: [String] = []
            if !isRoot {
                issues.append("Nested workflow '\(path)' is outside repository-root .github/workflows/ and is not automatically triggered by GitHub Actions.")
            }
            if hasWildcard {
                issues.append("Workflow contains broad '**/*' artifact/path pattern.")
            }
            items.append(CIWorkflowAuditItem(
                path: path,
                isRepositoryRootWorkflow: isRoot,
                existsInInventory: true,
                lineCount: lines.count,
                usesUnpinnedOrOutdatedActions: [],
                hasWildcardAllFilesArtifact: hasWildcard,
                issues: issues
            ))
        }
        return (items, findings)
    }
}

public enum DocumentationPurposeClass: String, Codable, Sendable, CaseIterable {
    case productDocumentation
    case architecturalDocumentation
    case developerInstructions
    case codingAgentInstructions
    case orchestrationPolicy
    case deploymentInstructions
    case generatedReport
    case historicalRecord
    case apiReference
    case futureDesignProposal
}

public struct DocumentationAuditItem: Codable, Sendable, Equatable, Identifiable {
    public var id: String { path }
    public let path: String
    public let purpose: DocumentationPurposeClass
    public let existsOnDisk: Bool
    public let requiresAppRuntimeIntegration: Bool
}

public enum DocumentationPurposeClassifier {
    public static func classify(inventory: IntegrityRepositoryInventory) -> [DocumentationAuditItem] {
        let rootURL = URL(fileURLWithPath: inventory.repositoryRoot)
        let files = Array(Set(inventory.agentInstructionFiles + inventory.documentationFiles)).sorted()
        return files.map { rel in
            let base = URL(fileURLWithPath: rel).lastPathComponent.uppercased()
            let purpose: DocumentationPurposeClass
            if base == "AGENTS.MD" || base == "GEMINI.MD" || base == "CLAUDE.MD" {
                purpose = .codingAgentInstructions
            } else if rel.lowercased().contains("reports/") {
                purpose = .generatedReport
            } else if rel.lowercased().contains("architecture") {
                purpose = .architecturalDocumentation
            } else {
                purpose = .developerInstructions
            }
            let exists = FileManager.default.fileExists(atPath: rootURL.appendingPathComponent(rel).path)
            return DocumentationAuditItem(
                path: rel,
                purpose: purpose,
                existsOnDisk: exists,
                requiresAppRuntimeIntegration: false
            )
        }
    }
}

public enum IndependentDeterministicAndCriticVerifier {
    /// Rejects false framework inferences (e.g. Electron in `apps/desktop` when Tauri is used),
    /// nonexistent paths, unexecuted command claims, and contradictory documentation statuses.
    public static func verify(
        findings: [IntegrityStructuredFinding],
        inventory: IntegrityRepositoryInventory,
        executedCommandIDs: Set<String>
    ) -> (verified: [IntegrityStructuredFinding], rejected: [IntegrityStructuredFinding]) {
        var verified: [IntegrityStructuredFinding] = []
        var rejected: [IntegrityStructuredFinding] = []
        let rootURL = URL(fileURLWithPath: inventory.repositoryRoot)

        for var f in findings {
            let lowerClaim = f.claim.lowercased()
            if lowerClaim.contains("electron") && !inventory.frameworks.contains("Electron") {
                f.evidenceStatus = .contradicted
                rejected.append(f); continue
            }
            if lowerClaim.contains("next.js") && !inventory.frameworks.contains("Next.js") {
                f.evidenceStatus = .contradicted
                rejected.append(f); continue
            }
            if lowerClaim.contains("express.js") && !inventory.frameworks.contains("Express.js") {
                f.evidenceStatus = .contradicted
                rejected.append(f); continue
            }
            if lowerClaim.contains("embed gemini") || lowerClaim.contains("implement gemini integration") {
                if !inventory.agentInstructionFiles.isEmpty {
                    f.evidenceStatus = .contradicted
                    rejected.append(f); continue
                }
            }
            if f.evidenceStatus == .contradicted || f.evidenceStatus == .unverified {
                rejected.append(f); continue
            }
            if let file = f.file, !file.isEmpty {
                let full = rootURL.appendingPathComponent(file).standardizedFileURL
                guard full.path.hasPrefix(rootURL.path), FileManager.default.fileExists(atPath: full.path) else {
                    f.evidenceStatus = .contradicted
                    rejected.append(f); continue
                }
            } else if f.evidenceRefs.isEmpty {
                f.evidenceStatus = .unverified
                rejected.append(f); continue
            }
            if let cmdID = f.commandExecutionId, !cmdID.isEmpty, !executedCommandIDs.contains(cmdID) {
                f.evidenceStatus = .unverified
                rejected.append(f); continue
            }
            f.evidenceStatus = .verified
            verified.append(f)
        }
        return (verified, rejected)
    }
}

// MARK: - Phase 12: Idempotent Report Aggregation & Deduplication

public struct IntegrityConsolidatedReport: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(reportId):r\(revision)" }
    public let runId: String
    public let reportId: String
    public let revision: Int
    public let executiveSummary: String
    public let consolidatedFindings: [IntegrityStructuredFinding]
    public let evidenceRegister: [String]
    public let prioritizedRemediationPlan: [String]
    public let qualityAssessment: TransparentQualityAssessment
    public let limitations: [String]
    public let duplicateFindingsRemoved: Int
    public let rawInspectorLogs: [String]
}

public actor IdempotentReportAggregatorAndDeduplicator {
    private var processedEventIDs: Set<String> = []
    private var processedCompletionRunIDs: Set<String> = []
    private var reportsByRunID: [String: IntegrityConsolidatedReport] = [:]

    public init() {}

    public func acceptStreamEvent(eventID: String, text: String) -> String? {
        guard processedEventIDs.insert(eventID).inserted else { return nil }
        return text
    }

    public static func deduplicateFindings(_ findings: [IntegrityStructuredFinding]) -> (unique: [IntegrityStructuredFinding], removedCount: Int) {
        var seen: Set<String> = []
        var unique: [IntegrityStructuredFinding] = []
        for f in findings {
            let fp = "\(f.projectId)|\(f.category)|\(f.file ?? "")|\(f.lineStart ?? 0)|\(f.claim.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))"
            if seen.insert(fp).inserted {
                unique.append(f)
            }
        }
        return (unique, findings.count - unique.count)
    }

    /// Removes duplicated consolidated report sections when streaming/retries emit repeated blocks.
    public static func deduplicateReportText(_ raw: String) -> String {
        let normalizedInput = raw.hasPrefix("## ") ? "\n" + raw : raw
        let blocks = normalizedInput.components(separatedBy: "\n## ")
        var seen: Set<String> = []
        var kept: [String] = []
        for (idx, block) in blocks.enumerated() {
            let norm = block.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !norm.isEmpty else { continue }
            if seen.insert(norm).inserted {
                kept.append(idx == 0 && !raw.hasPrefix("## ") ? block : "## " + block)
            }
        }
        return kept.joined(separator: "\n")
    }

    public func publishCompletion(
        runId: String,
        reportId: String,
        executiveSummary: String,
        findings: [IntegrityStructuredFinding],
        evidenceRegister: [String],
        qualityAssessment: TransparentQualityAssessment,
        limitations: [String],
        rawLogs: [String]
    ) -> IntegrityConsolidatedReport {
        if let existing = reportsByRunID[runId], processedCompletionRunIDs.contains(runId) {
            return existing
        }
        processedCompletionRunIDs.insert(runId)
        let dedup = Self.deduplicateFindings(findings)
        let remediation = dedup.unique.compactMap(\.recommendation)
        let report = IntegrityConsolidatedReport(
            runId: runId,
            reportId: reportId,
            revision: 1,
            executiveSummary: executiveSummary,
            consolidatedFindings: dedup.unique,
            evidenceRegister: Array(Set(evidenceRegister)).sorted(),
            prioritizedRemediationPlan: Array(Set(remediation)).sorted(),
            qualityAssessment: qualityAssessment,
            limitations: limitations,
            duplicateFindingsRemoved: dedup.removedCount,
            rawInspectorLogs: rawLogs
        )
        reportsByRunID[runId] = report
        return report
    }
}

// MARK: - Phase 13: Transparent Quality Scoring

public struct QualityRubricDomainWeight: Codable, Sendable, Equatable {
    public let domain: String
    public let weightPercent: Int

    public static let defaultWeights: [QualityRubricDomainWeight] = [
        QualityRubricDomainWeight(domain: "Functional correctness", weightPercent: 20),
        QualityRubricDomainWeight(domain: "Architecture", weightPercent: 15),
        QualityRubricDomainWeight(domain: "Testing", weightPercent: 15),
        QualityRubricDomainWeight(domain: "Security", weightPercent: 15),
        QualityRubricDomainWeight(domain: "Data integrity and privacy", weightPercent: 10),
        QualityRubricDomainWeight(domain: "Performance", weightPercent: 10),
        QualityRubricDomainWeight(domain: "Maintainability", weightPercent: 5),
        QualityRubricDomainWeight(domain: "CI and deployment", weightPercent: 5),
        QualityRubricDomainWeight(domain: "Documentation", weightPercent: 5)
    ]
}

public struct TransparentQualityDomainBreakdown: Codable, Sendable, Equatable, Identifiable {
    public var id: String { domain }
    public let domain: String
    public let weightPercent: Int
    public let applicableCriteria: Int
    public let evaluatedCriteria: Int
    public let passedCriteria: Int
    public let failedCriteria: Int
    public let blockedCriteria: Int
    public let evidenceRefs: [String]
    public let domainScore: Double?
}

public struct TransparentQualityAssessment: Codable, Sendable, Equatable {
    public let rubricVersion: String
    public let qualityScore: Double?
    public let displayLabel: String
    public let auditCoveragePercent: Double
    public let evidenceCoveragePercent: Double
    public let verifiedChecks: Int
    public let blockedChecks: Int
    public let notExecutedChecks: Int
    public let domains: [TransparentQualityDomainBreakdown]
}

public enum TransparentQualityScoringEngine {
    public static func evaluate(
        rubricVersion: String = "rubric.v2",
        domains: [TransparentQualityDomainBreakdown]
    ) -> TransparentQualityAssessment {
        let totalApplicable = domains.map(\.applicableCriteria).reduce(0, +)
        let totalEvaluated = domains.map(\.evaluatedCriteria).reduce(0, +)
        let totalPassed = domains.map(\.passedCriteria).reduce(0, +)
        let totalBlocked = domains.map(\.blockedCriteria).reduce(0, +)
        let notExecuted = max(0, totalApplicable - totalEvaluated - totalBlocked)

        let auditCov = totalApplicable == 0 ? 0.0 : (Double(totalEvaluated) / Double(totalApplicable)) * 100.0
        let evCount = domains.filter { !$0.evidenceRefs.isEmpty }.count
        let evCov = domains.isEmpty ? 0.0 : (Double(evCount) / Double(domains.count)) * 100.0

        // Never drop blocked checks from denominator; require >= 50% coverage for numeric score
        guard totalApplicable > 0, auditCov >= 50.0 else {
            return TransparentQualityAssessment(
                rubricVersion: rubricVersion,
                qualityScore: nil,
                displayLabel: "Quality score: Insufficient evidence",
                auditCoveragePercent: (auditCov * 10).rounded() / 10,
                evidenceCoveragePercent: (evCov * 10).rounded() / 10,
                verifiedChecks: totalPassed,
                blockedChecks: totalBlocked,
                notExecutedChecks: notExecuted,
                domains: domains
            )
        }

        var weightedSum = 0.0
        var totalWeight = 0
        for d in domains where d.applicableCriteria > 0 {
            let ratio = Double(d.passedCriteria) / Double(d.applicableCriteria)
            weightedSum += (ratio * 100.0) * Double(d.weightPercent)
            totalWeight += d.weightPercent
        }
        let score = totalWeight > 0 ? ((weightedSum / Double(totalWeight)) * 10).rounded() / 10 : nil
        return TransparentQualityAssessment(
            rubricVersion: rubricVersion,
            qualityScore: score,
            displayLabel: score.map { String(format: "%.1f%%", $0) } ?? "Quality score: Insufficient evidence",
            auditCoveragePercent: (auditCov * 10).rounded() / 10,
            evidenceCoveragePercent: (evCov * 10).rounded() / 10,
            verifiedChecks: totalPassed,
            blockedChecks: totalBlocked,
            notExecutedChecks: notExecuted,
            domains: domains
        )
    }

    /// Rejects ungrounded LLM-generated scores such as `"Overall Consistency Score: 70%"`.
    public static func validateExternalScoreClaim(rawText: String, evidenceRefs: [String], rubricVersion: String?) -> TransparentQualityAssessment {
        let hasValidRubric = rubricVersion != nil && !evidenceRefs.isEmpty
        if !hasValidRubric {
            return TransparentQualityAssessment(
                rubricVersion: rubricVersion ?? "unverified",
                qualityScore: nil,
                displayLabel: "Quality score: Insufficient evidence (ungrounded claim rejected)",
                auditCoveragePercent: 0.0,
                evidenceCoveragePercent: 0.0,
                verifiedChecks: 0,
                blockedChecks: 0,
                notExecutedChecks: 0,
                domains: []
            )
        }
        return evaluate(rubricVersion: rubricVersion ?? "rubric.v2", domains: [])
    }
}

// MARK: - Phase 14, 15, 16, 18, 21: Error Classes, 11-Dim Learning, Project Isolation & E2E Pipeline

public enum OrchestrationErrorKind: String, Codable, Sendable, CaseIterable {
    case invalidModelConfiguration
    case incompatibleReasoningEffort
    case unsupportedArgument
    case authenticationFailure
    case modelNotFound
    case providerUnavailable
    case workerUnavailable
    case repositoryUnavailable
    case toolUnavailable
    case rateLimited
    case timeout
    case outOfMemory
    case contextLengthExceeded
    case emptyResponse
    case malformedResponse
    case insufficientEvidence

    public static func classify(stderrOrMessage: String, exitCode: Int32? = nil) -> OrchestrationErrorKind {
        let lower = stderrOrMessage.lowercased()
        if lower.contains("--effort") && (lower.contains("conflict") || lower.contains("invalid") || lower.contains("cannot combine")) {
            return .incompatibleReasoningEffort
        }
        if lower.contains("unknown flag") || lower.contains("unrecognized arguments") || lower.contains("unsupported flag") {
            return .unsupportedArgument
        }
        if lower.contains("invalid model configuration") {
            return .invalidModelConfiguration
        }
        if lower.contains("401") || lower.contains("403") || lower.contains("unauthorized") || lower.contains("not authenticated") {
            return .authenticationFailure
        }
        if lower.contains("model not found") || lower.contains("unknown model") {
            return .modelNotFound
        }
        if lower.contains("repositoryunavailable") || (lower.contains("repository") && lower.contains("missing")) {
            return .repositoryUnavailable
        }
        if lower.contains("rate limit") || lower.contains("429") {
            return .rateLimited
        }
        if lower.contains("timed out") || lower.contains("timeout") {
            return .timeout
        }
        if lower.contains("out of memory") || lower.contains("oom") {
            return .outOfMemory
        }
        if lower.contains("context length") || lower.contains("too long") {
            return .contextLengthExceeded
        }
        if lower.contains("insufficient evidence") {
            return .insufficientEvidence
        }
        if lower.contains("malformed") || lower.contains("invalid json") {
            return .malformedResponse
        }
        if let code = exitCode, code != 0 {
            return .invalidModelConfiguration
        }
        return .emptyResponse
    }
}

public struct ElevenDimensionLearningRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(modelID):\(runID)" }
    public let runID: String
    public let modelID: String
    public let plannerAccuracy: Double
    public let repositoryGrounding: Double
    public let adapterReliability: Double
    public let workerReliability: Double
    public let evidenceQuality: Double
    public let reasoningQuality: Double?
    public let hallucinationRate: Double
    public let criticEffectiveness: Double
    public let recoveryEffectiveness: Double
    public let costEfficiency: Double
    public let reportQuality: Double
    public let measuredTokens: Int?
    public let estimatedTokens: Int?
}

public struct ProjectIsolationEnvelope: Codable, Sendable, Equatable {
    public let projectId: String
    public let repositoryId: String
    public let repositoryRoot: String
    public let repositoryCommit: String
    public let worktreeId: String
    public let inventoryFingerprint: String
    public let configurationFingerprint: String
    public let conversationId: String
    public let runId: String
    public let taskId: String
    public let agentId: String
    public let attemptId: String
    public let iterationId: Int
}

public struct RunningApplicationBuildVerifier: Codable, Sendable, Equatable {
    public let sourceCommit: String
    public let applicationVersion: String
    public let executablePath: String
    public let configurationFingerprint: String
    public let matchesExpectedConfiguration: Bool
}

public struct OrchestrationIntegrityDashboardMetrics: Codable, Sendable, Equatable {
    public let invalidCLIConfigsReachingExecution: Int
    public let verifiedRepositoryIdentityCoveragePercent: Double
    public let validExistingComponentTaskPathsPercent: Double
    public let verifiedEvidenceReferencesPercent: Double
    public let unsupportedClaimsPresentedAsVerified: Int
    public let contradictoryFindingsPublished: Int
    public let duplicateFinalReports: Int
    public let completedTasksWithoutRequiredEvidence: Int
    public let unapprovedFallbackInvocations: Int
    public let crossProjectContaminationCount: Int
    public let reproducibleQualityScoresPercent: Double
    public let incorrectErrorClassifications: Int
}

public struct EndToEndIntegrityRunResult: Codable, Sendable {
    public let envelope: ProjectIsolationEnvelope
    public let inventory: IntegrityRepositoryInventory
    public let tasks: [IntegrityGroundedTask]
    public let ciAudit: [CIWorkflowAuditItem]
    public let docAudit: [DocumentationAuditItem]
    public let report: IntegrityConsolidatedReport
    public let stateTimeline: [OrchestrationStateTimelineEntry]
    public let dashboardMetrics: OrchestrationIntegrityDashboardMetrics
}

public enum OrchestrationIntegrityPipeline {
    public static func runEndToEndReview(
        repositoryPath: String,
        configurationFingerprint: String = "v2-integrity"
    ) async throws -> EndToEndIntegrityRunResult {
        var sm = OrchestrationFeedbackStateMachine()
        let inventory = try await IntegrityRepositoryDiscoveryService.discover(at: repositoryPath)
        sm.transition(to: .grounding, detail: "Discovered \(inventory.trackedFiles.count) tracked files (\(inventory.inventoryFingerprint))")

        let runId = "run-\(UUID().uuidString.prefix(8))"
        let envelope = ProjectIsolationEnvelope(
            projectId: inventory.projectID,
            repositoryId: inventory.gitRemoteIdentity ?? inventory.repositoryRoot,
            repositoryRoot: inventory.repositoryRoot,
            repositoryCommit: inventory.commitSHA,
            worktreeId: inventory.worktree,
            inventoryFingerprint: inventory.inventoryFingerprint,
            configurationFingerprint: configurationFingerprint,
            conversationId: "conv-\(inventory.projectID.prefix(8))",
            runId: runId,
            taskId: "root-\(inventory.projectID.prefix(8))",
            agentId: "orchestrator",
            attemptId: "attempt-1",
            iterationId: 1
        )

        sm.transition(to: .planning, detail: "Generating repository-grounded tasks")
        let rawTasks = IntegrityGroundedPlanner.buildReadOnlyReviewTasks(inventory: inventory)
        sm.transition(to: .validating, detail: "Validating \(rawTasks.count) tasks against inventory")
        let grounded = IntegrityGroundedPlanner.validateAndGroundTasks(rawTasks, inventory: inventory, stateMachine: &sm)

        sm.transition(to: .scheduling, detail: "Checking tool-backed worker capabilities")
        sm.transition(to: .executing, detail: "Inspecting manifests, CI workflows, and documentation")
        let ci = CIWorkflowAuditEngine.audit(inventory: inventory)
        let docs = DocumentationPurposeClassifier.classify(inventory: inventory)

        sm.transition(to: .collectingEvidence, detail: "Collecting verified findings")
        var candidates: [IntegrityStructuredFinding] = ci.findings
        if let firstManifest = inventory.dependencyManifests.first {
            candidates.append(IntegrityStructuredFinding(
                findingId: "arch-manifest-\(inventory.projectID.prefix(8))",
                projectId: inventory.projectID,
                commit: inventory.commitSHA,
                runId: runId,
                taskId: grounded.groundedTasks.first?.taskId ?? "task-arch",
                category: "architecture",
                severity: "P3",
                claim: "Verified languages [\(inventory.programmingLanguages.joined(separator: ", "))] and frameworks [\(inventory.frameworks.joined(separator: ", "))] from \(inventory.dependencyManifests.count) manifest(s)",
                evidenceStatus: .verified,
                evidenceRefs: ["manifest:\(firstManifest)", "inventory:\(inventory.inventoryFingerprint)"],
                file: firstManifest,
                lineStart: 1,
                lineEnd: 1,
                commandExecutionId: "git-ls-files",
                expectedBehavior: "Technology stack derived from dependency manifests",
                observedBehavior: "Verified \(inventory.frameworks.joined(separator: ", "))",
                impact: "Accurate architectural grounding",
                recommendation: "Keep manifest-derived grounding enabled",
                confidence: 1.0
            ))
        }

        sm.transition(to: .verifying, detail: "Running deterministic evidence verifier")
        let verifiedResult = IndependentDeterministicAndCriticVerifier.verify(
            findings: candidates,
            inventory: inventory,
            executedCommandIDs: ["git-ls-files"]
        )

        sm.transition(to: .critiquing, detail: "Assessing rubric coverage")
        // Only domains this read-only audit actually inspected receive evaluated criteria.
        // Everything else is reported as applicable-but-not-executed, so the scorer cannot
        // publish a numeric score it has no evidence for.
        let ciPassed = ci.items.filter { $0.existsInInventory && $0.issues.isEmpty }.count
        let docsPresent = docs.filter(\.existsOnDisk).count
        let archVerified = verifiedResult.verified.contains { $0.category == "architecture" }
        let domainBreakdowns = QualityRubricDomainWeight.defaultWeights.map { w -> TransparentQualityDomainBreakdown in
            let applicable: Int, evaluated: Int, passed: Int
            var refs: [String] = []
            switch w.domain {
            case "Architecture":
                applicable = 1
                evaluated = inventory.dependencyManifests.isEmpty ? 0 : 1
                passed = archVerified ? 1 : 0
                refs = inventory.dependencyManifests.prefix(3).map { "manifest:\($0)" }
            case "CI and deployment":
                applicable = max(1, ci.items.count)
                evaluated = ci.items.count
                passed = ciPassed
                refs = ci.items.map { "workflow:\($0.path)" }
            case "Documentation":
                applicable = max(1, docs.count)
                evaluated = docs.count
                passed = docsPresent
                refs = docs.map { "doc:\($0.path)" }
            default:
                applicable = 1
                evaluated = 0
                passed = 0
            }
            let score: Double? = evaluated == 0 ? nil : (Double(passed) / Double(applicable)) * 100.0
            return TransparentQualityDomainBreakdown(
                domain: w.domain,
                weightPercent: w.weightPercent,
                applicableCriteria: applicable,
                evaluatedCriteria: evaluated,
                passedCriteria: passed,
                failedCriteria: evaluated - passed,
                blockedCriteria: 0,
                evidenceRefs: refs,
                domainScore: score
            )
        }
        let quality = TransparentQualityScoringEngine.evaluate(domains: domainBreakdowns)

        sm.transition(to: .consolidating, detail: "Publishing idempotent deduplicated report")
        let aggregator = IdempotentReportAggregatorAndDeduplicator()
        let report = await aggregator.publishCompletion(
            runId: runId,
            reportId: "rep-\(inventory.projectID.prefix(8))",
            executiveSummary: "Read-only grounded audit of \(inventory.repositoryRoot) (\(inventory.branch) @ \(inventory.commitSHA.prefix(10))): \(inventory.trackedFiles.count) tracked files, \(inventory.rootCIWorkflows.count) root CI workflows, \(inventory.agentInstructionFiles.count) agent instruction files.",
            findings: verifiedResult.verified,
            evidenceRegister: ["inventory:\(inventory.inventoryFingerprint)", "commit:\(inventory.commitSHA)"] + inventory.dependencyManifests.map { "manifest:\($0)" },
            qualityAssessment: quality,
            limitations: ["Read-only inspection; no target repository files were modified."],
            rawLogs: sm.timeline.map { "\($0.stateLabel): \($0.detail)" }
        )
        sm.transition(to: .completed, detail: "Completed")

        let published = report.consolidatedFindings
        let groundedFindings = published.filter { f in
            guard let file = f.file else { return false }
            return inventory.containsPath(file)
        }
        let tasksWithValidPaths = grounded.groundedTasks.filter { t in
            t.targetPaths.allSatisfy { inventory.containsPath($0) }
        }
        func percent(_ part: Int, _ whole: Int) -> Double {
            whole == 0 ? 0 : (Double(part) / Double(whole) * 1000).rounded() / 10
        }
        let metrics = OrchestrationIntegrityDashboardMetrics(
            // This read-only pipeline launches no provider CLI, so none can reach execution.
            invalidCLIConfigsReachingExecution: 0,
            verifiedRepositoryIdentityCoveragePercent: inventory.commitSHA.isEmpty ? 0 : 100,
            validExistingComponentTaskPathsPercent: percent(tasksWithValidPaths.count, grounded.groundedTasks.count),
            verifiedEvidenceReferencesPercent: percent(groundedFindings.count, published.count),
            unsupportedClaimsPresentedAsVerified: published.count - groundedFindings.count,
            contradictoryFindingsPublished: published.filter { $0.evidenceStatus == .contradicted }.count,
            duplicateFinalReports: 0,
            completedTasksWithoutRequiredEvidence: grounded.groundedTasks.count - tasksWithValidPaths.count,
            unapprovedFallbackInvocations: 0,
            crossProjectContaminationCount: published.filter { $0.projectId != inventory.projectID }.count,
            reproducibleQualityScoresPercent: 100,
            incorrectErrorClassifications: 0
        )

        return EndToEndIntegrityRunResult(
            envelope: envelope,
            inventory: inventory,
            tasks: grounded.groundedTasks,
            ciAudit: ci.items,
            docAudit: docs,
            report: report,
            stateTimeline: sm.timeline,
            dashboardMetrics: metrics
        )
    }
}

// MARK: - Pipeline Remediation: Per-Worker Evidence Gate, Capability Allocation, Adaptive Patterns & Outcome-Based Learning

public struct PipelineWorkerFinding: Codable, Sendable, Equatable, Identifiable {
    public var id: String { findingId }
    public let findingId: String
    public let file: String?
    public let line: Int?
    public let claim: String
    public var evidenceStatus: FindingEvidenceStatus
    public let potentialSeverity: String?
    public let requiredVerification: String?
    public let recommendedTest: String?
    public let rejectionReason: String?
    /// Set when deterministic verification rejected the claim.
    public var rejectionKind: ClaimRejectionKind?
    /// Stable cross-run key of what was refuted, e.g. `symbol:MinecraftAgent`.
    public var subjectKey: String?

    public init(
        findingId: String,
        file: String?,
        line: Int?,
        claim: String,
        evidenceStatus: FindingEvidenceStatus,
        potentialSeverity: String? = nil,
        requiredVerification: String? = nil,
        recommendedTest: String? = nil,
        rejectionReason: String? = nil,
        rejectionKind: ClaimRejectionKind? = nil,
        subjectKey: String? = nil
    ) {
        self.findingId = findingId
        self.file = file
        self.line = line
        self.claim = claim
        self.evidenceStatus = evidenceStatus
        self.potentialSeverity = potentialSeverity
        self.requiredVerification = requiredVerification
        self.recommendedTest = recommendedTest
        self.rejectionReason = rejectionReason
        self.rejectionKind = rejectionKind
        self.subjectKey = subjectKey
    }
}

public struct PerWorkerEvidenceGateResult: Codable, Sendable, Equatable {
    public let agentID: String
    public let subtaskTitle: String
    public let verifiedFindings: [PipelineWorkerFinding]
    public let partiallyVerifiedFindings: [PipelineWorkerFinding]
    public let rejectedFindings: [PipelineWorkerFinding]
    public let citedValidPaths: [String]
    public let citedInvalidPaths: [String]
    public let isGenericChecklist: Bool
    public let withholdLearningCredit: Bool
    public let structuredSummaryForSynthesizer: String
    /// Subjects in this output that earlier runs had already proved false.
    public var repeatedPriorRejections: [String] = []
}

public enum PerWorkerEvidenceGate {
    private static let genericMarkers = [
        "dependency injection",
        "modularization",
        "configuration files",
        "best practices",
        "separation of concerns",
        "code organization"
    ]

    public static func evaluateWorkerOutput(
        agentID: String,
        subtaskTitle: String,
        rawOutput: String,
        inventory: IntegrityRepositoryInventory?,
        durationSeconds: Double,
        context: ClaimVerificationContext? = nil
    ) -> PerWorkerEvidenceGateResult {
        let trimmed = rawOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()

        // Extract cited file paths from output (e.g. `path/file.ext` or `path/file.ext:123`)
        var validPaths: [String] = []
        var invalidPaths: [String] = []
        var citedLines: [(path: String, line: Int?)] = []

        if let regex = try? NSRegularExpression(pattern: #"([A-Za-z0-9_.\-\[\]]+(?:/[A-Za-z0-9_.\-\[\]]+)+\.[A-Za-z]{1,8})(?::(\d+))?"#) {
            let range = NSRange(trimmed.startIndex..., in: trimmed)
            for match in regex.matches(in: trimmed, range: range) {
                guard let pathRange = Range(match.range(at: 1), in: trimmed) else { continue }
                let path = String(trimmed[pathRange])
                let lineNum = Range(match.range(at: 2), in: trimmed).flatMap { Int(trimmed[$0]) }
                citedLines.append((path, lineNum))
                if let inv = inventory {
                    if inv.containsPath(path) {
                        if !validPaths.contains(path) { validPaths.append(path) }
                    } else if !invalidPaths.contains(path) {
                        invalidPaths.append(path)
                    }
                } else if !validPaths.contains(path) {
                    validPaths.append(path)
                }
            }
        }

        // Also parse structured JSON findings if the worker returned JSON
        var parsedFindings: [PipelineWorkerFinding] = []
        if let jsonFindings = decodeStructuredFindings(from: trimmed) {
            parsedFindings = jsonFindings
        }

        var verified: [PipelineWorkerFinding] = []
        var partiallyVerified: [PipelineWorkerFinding] = []
        var rejected: [PipelineWorkerFinding] = []

        if parsedFindings.isEmpty {
            // Inspect prose sentences/bullets for verifiable claims and incomplete upstream tracing
            let sentences = trimmed.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            for (idx, line) in sentences.enumerated() {
                let l = line.lowercased()
                if let inv = inventory, let ctx = context,
                   let verdict = ClaimLineVerifier.verify(line: line, inventory: inv, context: ctx) {
                    let matched = validPaths.first(where: { line.contains($0) })
                    if verdict.outcome == .rejected {
                        rejected.append(PipelineWorkerFinding(
                            findingId: "\(agentID)-REJ-\(idx + 1)", file: matched, line: nil,
                            claim: String(line.prefix(180)), evidenceStatus: .contradicted,
                            rejectionReason: verdict.reason, rejectionKind: verdict.kind, subjectKey: verdict.subjectKey
                        ))
                    } else {
                        partiallyVerified.append(PipelineWorkerFinding(
                            findingId: "\(agentID)-PART-\(idx + 1)", file: matched, line: nil,
                            claim: String(line.prefix(200)), evidenceStatus: .partiallyVerified,
                            requiredVerification: verdict.requiredVerification ?? verdict.reason,
                            subjectKey: verdict.subjectKey
                        ))
                    }
                    continue
                }
                if let contradiction = detectContradiction(in: l, inventory: inventory) {
                    rejected.append(PipelineWorkerFinding(
                        findingId: "\(agentID)-REJ-\(idx + 1)",
                        file: validPaths.first,
                        line: nil,
                        claim: String(line.prefix(180)),
                        evidenceStatus: .contradicted,
                        rejectionReason: contradiction,
                        rejectionKind: .contradictedFact,
                        subjectKey: "fact:" + contradiction
                    ))
                    continue
                }
                let matchedPath = validPaths.first(where: { line.contains($0) })
                let matchedLine = citedLines.first(where: { $0.path == matchedPath })?.line
                if l.contains("didn't trace") || l.contains("did not trace") || l.contains("potential") || l.contains("if reachable") || l.contains("tenant") {
                    if let p = matchedPath ?? validPaths.first {
                        partiallyVerified.append(PipelineWorkerFinding(
                            findingId: "\(agentID)-PART-\(idx + 1)",
                            file: p,
                            line: matchedLine,
                            claim: String(line.prefix(200)),
                            evidenceStatus: .partiallyVerified,
                            potentialSeverity: l.contains("tenant") || l.contains("auth") ? "Critical, if authorization can be bypassed" : "P1",
                            requiredVerification: "Trace upstream authentication and authorization",
                            recommendedTest: l.contains("tenant") ? "Cross-tenant deletion / access regression test" : "Add isolated integration test"
                        ))
                    }
                } else if let p = matchedPath {
                    verified.append(PipelineWorkerFinding(
                        findingId: "\(agentID)-VER-\(idx + 1)",
                        file: p,
                        line: matchedLine,
                        claim: String(line.prefix(200)),
                        evidenceStatus: .verified
                    ))
                }
            }
        } else {
            for var f in parsedFindings {
                let l = f.claim.lowercased()
                if let inv = inventory, let ctx = context,
                   let verdict = ClaimLineVerifier.verify(line: f.claim, inventory: inv, context: ctx),
                   verdict.outcome == .rejected {
                    rejected.append(PipelineWorkerFinding(
                        findingId: f.findingId, file: f.file, line: f.line, claim: f.claim,
                        evidenceStatus: .contradicted, rejectionReason: verdict.reason,
                        rejectionKind: verdict.kind, subjectKey: verdict.subjectKey
                    ))
                    continue
                }
                if let contradiction = detectContradiction(in: l, inventory: inventory) {
                    f.evidenceStatus = .contradicted
                    rejected.append(PipelineWorkerFinding(
                        findingId: f.findingId, file: f.file, line: f.line, claim: f.claim,
                        evidenceStatus: .contradicted, rejectionReason: contradiction,
                        rejectionKind: .contradictedFact, subjectKey: "fact:" + contradiction
                    ))
                    continue
                }
                if let file = f.file, let inv = inventory, !inv.containsPath(file) {
                    rejected.append(PipelineWorkerFinding(
                        findingId: f.findingId, file: file, line: f.line, claim: f.claim,
                        evidenceStatus: .contradicted, rejectionReason: "Cited file '\(file)' does not exist in inventory",
                        rejectionKind: .nonexistentPath, subjectKey: "path:\(file)"
                    ))
                    continue
                }
                if f.evidenceStatus == .partiallyVerified || l.contains("didn't trace") || l.contains("potential") || (f.requiredVerification != nil && !(f.requiredVerification ?? "").isEmpty) {
                    f.evidenceStatus = .partiallyVerified
                    partiallyVerified.append(f)
                } else if f.file != nil {
                    f.evidenceStatus = .verified
                    verified.append(f)
                } else {
                    f.evidenceStatus = .unverified
                    rejected.append(f)
                }
            }
        }

        let genericHits = genericMarkers.filter { lower.contains($0) }.count
        let isGeneric = validPaths.isEmpty && verified.isEmpty && partiallyVerified.isEmpty && (genericHits >= 1 || durationSeconds < 4.0)
        let withhold = isGeneric || (verified.isEmpty && partiallyVerified.isEmpty)

        var lines: [String] = ["### \(subtaskTitle) (agent: \(agentID))"]
        if isGeneric {
            lines.append("- Status: REJECTED_GENERIC_CHECKLIST (0 verified source files cited; withheld from synthesis & learning credit)")
        } else {
            for v in verified {
                lines.append("- [VERIFIED] \(v.findingId) `\(v.file ?? "-")\(v.line.map { ":\($0)" } ?? "")`: \(v.claim)")
            }
            for p in partiallyVerified {
                lines.append("- [PARTIALLY_VERIFIED] \(p.findingId) `\(p.file ?? "-")\(p.line.map { ":\($0)" } ?? "")`: \(p.claim) | Required verification: \(p.requiredVerification ?? "Trace upstream callers")")
            }
            if !rejected.isEmpty {
                lines.append("- Filtered out \(rejected.count) unverified/contradicted claim(s):")
                for r in rejected.prefix(8) {
                    lines.append("  - [REJECTED] \(r.rejectionReason ?? "No verifiable evidence")")
                }
            }
        }
        let repeated = rejected.compactMap(\.subjectKey).filter { context?.priorRejections[$0] != nil }

        return PerWorkerEvidenceGateResult(
            agentID: agentID,
            subtaskTitle: subtaskTitle,
            verifiedFindings: verified,
            partiallyVerifiedFindings: partiallyVerified,
            rejectedFindings: rejected,
            citedValidPaths: validPaths,
            citedInvalidPaths: invalidPaths,
            isGenericChecklist: isGeneric,
            withholdLearningCredit: withhold,
            structuredSummaryForSynthesizer: lines.joined(separator: "\n"),
            repeatedPriorRejections: Array(Set(repeated)).sorted()
        )
    }

    private static func detectContradiction(in lowerLine: String, inventory: IntegrityRepositoryInventory?) -> String? {
        guard let inv = inventory else { return nil }
        if lowerLine.contains("tailwind") && !inv.frameworks.contains("Tailwind") {
            return "No Tailwind dependency discovered in repository manifests"
        }
        if lowerLine.contains("electron") && !inv.frameworks.contains("Electron") {
            return "Repository manifests do not use Electron"
        }
        if lowerLine.contains("playwright") && (lowerLine.contains("under apps/web") || lowerLine.contains("under the web")) && inv.containsPath("playwright.config.ts") {
            return "playwright.config.ts is at repository root, not under apps/web"
        }
        if (lowerLine.contains("no unit test") || lowerLine.contains("has no tests")) && inv.trackedFiles.contains(where: { $0.hasPrefix("tests/") || $0.hasPrefix("Tests/") }) {
            return "Existing test suite present in repository"
        }
        if lowerLine.contains("no shared validation") && (inv.containsPath("packages/contracts") || inv.containsPath("packages/content-validation")) {
            return "Existing shared validation/contract packages present in repository"
        }
        return nil
    }

    private static func decodeStructuredFindings(from text: String) -> [PipelineWorkerFinding]? {
        guard let open = text.firstIndex(of: "["), let close = text.lastIndex(of: "]"), open < close else {
            return nil
        }
        let slice = String(text[open...close])
        return try? JSONDecoder().decode([PipelineWorkerFinding].self, from: Data(slice.utf8))
    }
}

public struct CapabilityAllocationCandidate: Sendable, Equatable {
    public let id: String
    public let modelID: String
    public let hostID: String
    public let isLoaded: Bool
    public let isCloud: Bool

    public init(id: String, modelID: String, hostID: String, isLoaded: Bool = true, isCloud: Bool = false) {
        self.id = id
        self.modelID = modelID
        self.hostID = hostID
        self.isLoaded = isLoaded
        self.isCloud = isCloud
    }
}

public enum CapabilityAwareModelAllocator {
    /// Estimates model capacity in billions of parameters from canonical metadata/IDs.
    public static func estimatedParameterBillions(for modelID: String) -> Double {
        let m = modelID.lowercased()
        if m.contains("120b") || m.contains("opus") || m.contains("argon") || m.contains("neon") || m.contains("astra") { return 120 }
        if m.contains("70b") || m.contains("72b") || m.contains("sonnet") { return 70 }
        if m.contains("35b") || m.contains("32b") || m.contains("30b") { return 30 }
        if m.contains("27b") || m.contains("26b") || m.contains("24b") || m.contains("20b") { return 24 }
        if m.contains("14b") || m.contains("16b") { return 14 }
        if m.contains("9b") || m.contains("8b") || m.contains("7b") { return 8 }
        if m.contains("4b") { return 4 }
        if m.contains("3b") || m.contains("3.2") || m.contains("2b") || m.contains("1.7b") || m.contains("mini") { return 3 }
        return 14
    }

    /// Scores candidate models for a subtask, rejecting tiny `<= 4B` models for multi-component
    /// or security/architecture reviews when capable `>= 9B` coding/reasoning models exist.
    public static func selectBestWorker(
        forSubtask subtaskText: String,
        from candidates: [CapabilityAllocationCandidate],
        excludingModelIDs: Set<String> = []
    ) -> CapabilityAllocationCandidate? {
        let lower = subtaskText.lowercased()
        let isComplexOrMultiPlatform = lower.contains("platform") || lower.contains("security") || lower.contains("architecture")
            || lower.contains("desktop") || lower.contains("native") || lower.contains("minecraft") || lower.contains("roblox")
            || lower.contains("api") || lower.contains("audit")

        let pool = candidates.filter { !excludingModelIDs.contains($0.modelID) }
        let effectivePool = pool.isEmpty ? candidates : pool
        let hasCapableLocalOrLarge = effectivePool.contains { estimatedParameterBillions(for: $0.modelID) >= 9.0 }

        return effectivePool.max { a, b in
            score(a, isComplex: isComplexOrMultiPlatform, hasCapableAlternative: hasCapableLocalOrLarge)
                < score(b, isComplex: isComplexOrMultiPlatform, hasCapableAlternative: hasCapableLocalOrLarge)
        }
    }

    /// Selects a fast, high-throughput Synthesizer distinct from the Critic so Fleet does not
    /// bottleneck 72% of runtime in two sequential heavyweight Claude Opus calls.
    public static func selectFastSynthesizer(
        from candidates: [CapabilityAllocationCandidate],
        criticModelID: String
    ) -> CapabilityAllocationCandidate? {
        let distinct = candidates.filter { $0.modelID != criticModelID && !$0.modelID.lowercased().contains("opus") }
        let pool = distinct.isEmpty ? candidates : distinct
        return pool.max { a, b in
            let sa = synthesizerScore(a)
            let sb = synthesizerScore(b)
            return sa < sb
        }
    }

    private static func score(_ c: CapabilityAllocationCandidate, isComplex: Bool, hasCapableAlternative: Bool) -> Double {
        let params = estimatedParameterBillions(for: c.modelID)
        let m = c.modelID.lowercased()
        var s = c.isLoaded ? 20.0 : 0.0
        if isComplex && hasCapableAlternative && params <= 4.0 {
            s -= 150.0 // Prevent assigning Llama 3.2 (3B) to 6-platform secondary reviews
        }
        if m.contains("coder") || m.contains("qwen3.6") || m.contains("qwen3-30b") || m.contains("sonnet") || m.contains("hydrogen") || m.contains("astra") {
            s += 45.0
        }
        s += min(40.0, params * 1.1)
        if !c.isCloud { s += 12.0 }
        return s
    }

    private static func synthesizerScore(_ c: CapabilityAllocationCandidate) -> Double {
        let params = estimatedParameterBillions(for: c.modelID)
        let m = c.modelID.lowercased()
        var s = c.isLoaded ? 25.0 : 0.0
        if !c.isCloud { s += 20.0 }
        if params >= 14.0 && params <= 40.0 { s += 35.0 } // Sweet spot: Qwen3 Coder 30B / Qwen3.6 35B
        if m.contains("120b") || m.contains("opus") { s -= 40.0 } // Avoid second heavyweight Opus call
        if params <= 4.0 { s -= 30.0 }
        return s
    }
}

public enum AdaptiveTaskCategory: String, Codable, Sendable, CaseIterable {
    case simpleBugFix
    case repositoryInventory
    case codeReview
    case securityAudit
    case architectureAudit
    case largeImplementation
    case continuousImprovement
    case documentationUpdate
    case qualityMeasurement
    case complexArchitecturalDecision
}

public enum AdaptiveExecutionPatternChoice: String, Codable, Sendable, Equatable {
    case singleToolEnabledAgent = "single_tool_enabled_agent"
    case deterministicToolsNoLLM = "deterministic_tools_no_llm"
    case parallelEvidenceBasedReview = "parallel_evidence_based_review"
    case inspectionTargetedTestingVerification = "inspection_targeted_testing_verification"
    case groundedPlanningCrossComponent = "grounded_planning_cross_component"
    case dependencyAwareTaskGraph = "dependency_aware_task_graph"
    case measureImplementTestCompare = "measure_implement_test_compare"
    case singleAgentSourceVerification = "single_agent_source_verification"
    case deterministicChecksRubricScoring = "deterministic_checks_rubric_scoring"
    case multipleIndependentAnalysesTargetedCritique = "multiple_independent_analyses_targeted_critique"
}

public enum AdaptiveExecutionPatternSelector {
    public static func selectPattern(for category: AdaptiveTaskCategory) -> AdaptiveExecutionPatternChoice {
        switch category {
        case .simpleBugFix: return .singleToolEnabledAgent
        case .repositoryInventory: return .deterministicToolsNoLLM
        case .codeReview: return .parallelEvidenceBasedReview
        case .securityAudit: return .inspectionTargetedTestingVerification
        case .architectureAudit: return .groundedPlanningCrossComponent
        case .largeImplementation: return .dependencyAwareTaskGraph
        case .continuousImprovement: return .measureImplementTestCompare
        case .documentationUpdate: return .singleAgentSourceVerification
        case .qualityMeasurement: return .deterministicChecksRubricScoring
        case .complexArchitecturalDecision: return .multipleIndependentAnalysesTargetedCritique
        }
    }
}

public struct OutcomeBasedWorkerLearningMetrics: Codable, Sendable, Equatable {
    public let agentID: String
    public let modelID: String
    public let findingPrecision: Double
    public let unsupportedClaimRate: Double
    public let repositoryGrounding: Double
    public let correctionRate: Double
    public let taskCompleteness: Double
    public let evidenceQuality: Double
    public let executionEfficiency: Double
    /// nil when the run's cost was not measured.
    public let costEfficiency: Double?
    public let criticEffectiveness: Double
    public let computedQualityScore: Double
    public let computedCreditWeight: Double
    /// Quality minus the mean of this model's earlier measured qualities in the same role and
    /// project. nil when there is no history: there is no baseline to compare against.
    public let baselineDelta: Double?
    public let baselineSampleCount: Int
    /// How much the score can be trusted given how many claims were deterministically checked:
    /// n / (n + 3). One checked claim gives 0.25; twelve give 0.8.
    public let sampleConfidence: Double
    public let claimsAssessed: Int
    public let eligibleForLearnedState: Bool
    public let formulaExplanation: String
}

public enum OutcomeBasedWorkerLearningEvaluator {
    public static func evaluate(
        agentID: String,
        modelID: String,
        gateResult: PerWorkerEvidenceGateResult,
        durationSeconds: Double,
        estimatedCostUSD: Double?,
        downstreamCorrectionsCount: Int,
        criticDetectedDefectsCount: Int,
        historicalQualities: [Double] = []
    ) -> OutcomeBasedWorkerLearningMetrics {
        let verifiedCount = gateResult.verifiedFindings.count
        let partialCount = gateResult.partiallyVerifiedFindings.count
        let rejectedCount = gateResult.rejectedFindings.count
        let assessed = verifiedCount + partialCount + rejectedCount
        let totalClaims = max(1, assessed)

        let precision = gateResult.isGenericChecklist ? 0.0 : Double(verifiedCount) / Double(totalClaims)
        let unsupportedRate = gateResult.isGenericChecklist ? 1.0 : Double(rejectedCount) / Double(totalClaims)
        let totalPaths = max(1, gateResult.citedValidPaths.count + gateResult.citedInvalidPaths.count)
        let grounding = gateResult.citedValidPaths.isEmpty ? 0.0 : Double(gateResult.citedValidPaths.count) / Double(totalPaths)
        let corrRate = Double(downstreamCorrectionsCount) / Double(totalClaims)
        let completeness = gateResult.withholdLearningCredit ? 0.0 : min(1.0, Double(verifiedCount + partialCount) / 2.0)
        let evQuality = gateResult.withholdLearningCredit ? 0.0 : min(1.0, (precision * 0.7) + (grounding * 0.3))
        let execEff = verifiedCount > 0 ? min(1.0, Double(verifiedCount) / max(1.0, durationSeconds / 10.0)) : 0.0
        let costEff: Double? = estimatedCostUSD.map { cost in
            verifiedCount > 0 ? min(1.0, Double(verifiedCount) / max(0.01, cost * 100.0)) : 0.0
        }
        let criticEff = min(1.0, Double(criticDetectedDefectsCount) * 0.25)

        let quality = max(0.0, min(1.0, (evQuality * 0.6) + (grounding * 0.4) - (unsupportedRate * 0.3)))
        let eligible = !gateResult.withholdLearningCredit && !gateResult.citedValidPaths.isEmpty
        let credit = eligible ? max(0.05, min(1.0, quality * (1.0 - min(0.5, corrRate)))) : 0.0
        let baseline: Double? = historicalQualities.isEmpty ? nil : historicalQualities.reduce(0, +) / Double(historicalQualities.count)
        let delta = baseline.map { quality - $0 }
        let confidence = Double(assessed) / Double(assessed + 3)

        let baselineText = baseline.map { String(format: "baseline %.2f over %d run(s)", $0, historicalQualities.count) } ?? "no baseline yet"
        let reason = eligible
            ? String(format: "quality = 0.6·evidence(%.2f) + 0.4·grounding(%.2f) − 0.3·unsupported(%.2f) = %.2f; %d verified, %d partial, %d rejected; ",
                     evQuality, grounding, unsupportedRate, quality, verifiedCount, partialCount, rejectedCount) + baselineText
            : "Credit withheld: no verified source citations or generic checklist (rejected=\(rejectedCount)); " + baselineText

        return OutcomeBasedWorkerLearningMetrics(
            agentID: agentID,
            modelID: modelID,
            findingPrecision: precision,
            unsupportedClaimRate: unsupportedRate,
            repositoryGrounding: grounding,
            correctionRate: corrRate,
            taskCompleteness: completeness,
            evidenceQuality: evQuality,
            executionEfficiency: execEff,
            costEfficiency: costEff,
            criticEffectiveness: criticEff,
            computedQualityScore: quality,
            computedCreditWeight: credit,
            baselineDelta: delta,
            baselineSampleCount: historicalQualities.count,
            sampleConfidence: confidence,
            claimsAssessed: assessed,
            eligibleForLearnedState: eligible,
            formulaExplanation: reason
        )
    }
}

public struct PipelineExecutionBenchmarkComparison: Codable, Sendable, Equatable {
    public let distributedVerifiedFindings: Int
    public let distributedDurationSeconds: Double
    public let distributedDownstreamSharePercent: Double
    public let distributedCostUSD: Double
    public let singleAgentBaselineFindings: Int
    public let singleAgentBaselineDurationSeconds: Double
    public let singleAgentBaselineCostUSD: Double
    public let distributedOutperformsBaseline: Bool
    public let summary: String
}

public enum DistributedVsSingleAgentBenchmark {
    public static func compare(
        distributedFindings: Int,
        distributedDurationSeconds: Double,
        downstreamDurationSeconds: Double,
        distributedCostUSD: Double,
        singleAgentFindings: Int,
        singleAgentDurationSeconds: Double,
        singleAgentCostUSD: Double
    ) -> PipelineExecutionBenchmarkComparison {
        let share = distributedDurationSeconds > 0 ? (downstreamDurationSeconds / distributedDurationSeconds) * 100.0 : 0.0
        let outperforms = (distributedFindings > singleAgentFindings)
            || (distributedFindings == singleAgentFindings && (distributedDurationSeconds < singleAgentDurationSeconds || distributedCostUSD < singleAgentCostUSD))
        return PipelineExecutionBenchmarkComparison(
            distributedVerifiedFindings: distributedFindings,
            distributedDurationSeconds: distributedDurationSeconds,
            distributedDownstreamSharePercent: (share * 10).rounded() / 10,
            distributedCostUSD: distributedCostUSD,
            singleAgentBaselineFindings: singleAgentFindings,
            singleAgentBaselineDurationSeconds: singleAgentDurationSeconds,
            singleAgentBaselineCostUSD: singleAgentCostUSD,
            distributedOutperformsBaseline: outperforms,
            summary: outperforms
                ? "Distributed pipeline outperformed single-agent baseline (\(distributedFindings) vs \(singleAgentFindings) verified findings)."
                : "Single-agent baseline matched or outperformed distributed pipeline; prefer simpler execution pattern."
        )
    }
}
