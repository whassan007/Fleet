import Foundation

public enum PromptTemplateStyle: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case engineeringGoal = "Full Engineering Goal (/goal)"
    case featureImplementation = "Feature Implementation"
    case bugFixAndAudit = "Bug Fix & Root-Cause Audit"
    case optimizationLoop = "Optimization & Improvement Loop"
    case conciseTask = "Concise Direct Task"
    case architectureAudit = "Comprehensive Architecture Audit (/goal)"

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .engineeringGoal: "flag.checkered.2.crossed"
        case .featureImplementation: "hammer.fill"
        case .bugFixAndAudit: "ladybug.fill"
        case .optimizationLoop: "arrow.triangle.2.circlepath.circle.fill"
        case .conciseTask: "bolt.horizontal.fill"
        case .architectureAudit: "building.columns.fill"
        }
    }

    public var shortTitle: String {
        switch self {
        case .engineeringGoal: "Engineering Goal"
        case .featureImplementation: "Feature Build"
        case .bugFixAndAudit: "Bug Fix & Audit"
        case .optimizationLoop: "Optimization Loop"
        case .conciseTask: "Concise Task"
        case .architectureAudit: "Architecture Audit"
        }
    }

    public var subtitle: String {
        switch self {
        case .engineeringGoal: "Multi-wave /goal spec with strict gates & tests"
        case .featureImplementation: "Scoped architecture, implementation & test plan"
        case .bugFixAndAudit: "Root-cause isolation, fix & regression check"
        case .optimizationLoop: "Iterative benchmark, refine & exit criteria"
        case .conciseTask: "Focused single-pass execution prompt"
        case .architectureAudit: "28-section A01–A16 evidence audit & scorecard"
        }
    }

    public var expectedCraftSeconds: Double {
        switch self {
        case .engineeringGoal: 12.0
        case .featureImplementation: 10.0
        case .bugFixAndAudit: 9.0
        case .optimizationLoop: 10.0
        case .conciseTask: 6.0
        case .architectureAudit: 10.0
        }
    }
}

public enum PromptGenerationPhase: String, Codable, Sendable, CaseIterable {
    case idle = "Idle"
    case preparingContext = "Analyzing Repo Context"
    case connectingModel = "Connecting to Model"
    case streamingDraft = "Streaming Specification"
    case verifyingGates = "Extracting Acceptance Gates"
    case completed = "Ready for Acceptance"
    case accepted = "Accepted"

    public var stepIndex: Int {
        switch self {
        case .idle: 0
        case .preparingContext: 1
        case .connectingModel: 1
        case .streamingDraft: 2
        case .verifyingGates: 3
        case .completed, .accepted: 4
        }
    }
}

public enum PromptDiagnosticCode: String, Codable, Sendable, CaseIterable, Hashable {
    case acceptanceGateDuplicate = "ACCEPTANCE_GATE_DUPLICATE"
    case acceptanceGateConflict = "ACCEPTANCE_GATE_CONFLICT"
    case invalidModelResponse = "INVALID_MODEL_RESPONSE"
    case staleGenerationResponse = "STALE_GENERATION_RESPONSE"
    case invalidWorkflowState = "INVALID_WORKFLOW_STATE"
    case sessionRecoveryRequired = "SESSION_RECOVERY_REQUIRED"
    case projectContextViolation = "PROJECT_CONTEXT_VIOLATION"
    case missingMandatoryGate = "MISSING_MANDATORY_GATE"
}

public struct AcceptanceGateCompositeID: Codable, Sendable, Equatable, Hashable, CustomStringConvertible {
    public var projectID: String
    public var runID: String
    public var gateID: String

    public init(projectID: String, runID: String, gateID: String) {
        self.projectID = projectID
        self.runID = runID
        self.gateID = gateID
    }

    public var description: String { "\(projectID)::\(runID)::\(gateID)" }
}

public struct PromptDiagnosticEvent: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: UUID
    public var timestamp: Date
    public var code: PromptDiagnosticCode
    public var projectID: String
    public var workflowID: String?
    public var generationID: UUID?
    public var component: String
    public var operation: String
    public var canonicalGateID: String?
    public var duplicateCount: Int
    public var providerProvenance: String?
    public var reconciliationDecision: String
    public var resultingStatus: String
    public var requiresUserIntervention: Bool
    public var userFacingMessage: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        code: PromptDiagnosticCode,
        projectID: String,
        workflowID: String? = nil,
        generationID: UUID? = nil,
        component: String,
        operation: String,
        canonicalGateID: String? = nil,
        duplicateCount: Int = 0,
        providerProvenance: String? = nil,
        reconciliationDecision: String,
        resultingStatus: String,
        requiresUserIntervention: Bool,
        userFacingMessage: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.code = code
        self.projectID = projectID
        self.workflowID = workflowID
        self.generationID = generationID
        self.component = component
        self.operation = operation
        self.canonicalGateID = canonicalGateID
        self.duplicateCount = duplicateCount
        self.providerProvenance = providerProvenance
        self.reconciliationDecision = reconciliationDecision
        self.resultingStatus = resultingStatus
        self.requiresUserIntervention = requiresUserIntervention
        self.userFacingMessage = userFacingMessage
    }
}

public enum AcceptanceGateStatus: String, Codable, Sendable, CaseIterable, Hashable {
    case pending
    case passed
    case failed
    case conflicting
    case quarantined
    case invalid
    case unresolved
    case unknown
}

public struct AcceptanceGateEvaluationRecord: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: UUID
    public var providerID: String
    public var status: AcceptanceGateStatus
    public var evidence: String
    public var evaluatedAt: Date

    public init(
        id: UUID = UUID(),
        providerID: String,
        status: AcceptanceGateStatus,
        evidence: String = "",
        evaluatedAt: Date = Date()
    ) {
        self.id = id
        self.providerID = providerID
        self.status = status
        self.evidence = evidence
        self.evaluatedAt = evaluatedAt
    }
}

public struct PromptAcceptanceGate: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: String
    public var canonicalID: String
    public var projectID: String?
    public var runID: String?
    public var title: String
    public var requirementDetail: String
    public var verificationCommand: String?
    public var isMandatory: Bool
    public var status: AcceptanceGateStatus
    public var isAccepted: Bool
    public var conflictingDefinitions: [String]
    public var evaluations: [AcceptanceGateEvaluationRecord]
    public var duplicateCount: Int
    public var provenance: String?

    public func compositeID(defaultProjectID: String = "default", defaultRunID: String = "default") -> AcceptanceGateCompositeID {
        AcceptanceGateCompositeID(
            projectID: (projectID?.isEmpty == false ? projectID! : defaultProjectID),
            runID: (runID?.isEmpty == false ? runID! : defaultRunID),
            gateID: canonicalID
        )
    }

    public var blocksApproval: Bool {
        status == .failed
            || status == .conflicting
            || status == .quarantined
            || status == .invalid
            || status == .unresolved
            || (isMandatory && (status == .unknown || !isAccepted))
            || !conflictingDefinitions.isEmpty
    }

    public init(
        id: String,
        title: String,
        verificationCommand: String? = nil,
        isAccepted: Bool = false,
        canonicalID: String? = nil,
        requirementDetail: String? = nil,
        isMandatory: Bool = true,
        status: AcceptanceGateStatus? = nil,
        conflictingDefinitions: [String] = [],
        evaluations: [AcceptanceGateEvaluationRecord] = [],
        duplicateCount: Int = 1,
        provenance: String? = nil,
        projectID: String? = nil,
        runID: String? = nil
    ) {
        self.id = id
        self.projectID = projectID
        self.runID = runID
        let resolvedDetail = (requirementDetail?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? title
        self.requirementDetail = resolvedDetail
        self.title = title
        self.verificationCommand = verificationCommand
        self.isMandatory = isMandatory
        let resolvedStatus = status ?? (isAccepted ? .passed : .pending)
        self.status = resolvedStatus
        self.isAccepted = (resolvedStatus == .failed || resolvedStatus == .conflicting || resolvedStatus == .quarantined || resolvedStatus == .invalid || resolvedStatus == .unresolved || resolvedStatus == .unknown) ? false : isAccepted
        self.canonicalID = canonicalID ?? PromptArchitectEngine.canonicalGateID(
            title: title,
            requirement: resolvedDetail,
            command: verificationCommand
        )
        self.conflictingDefinitions = conflictingDefinitions
        self.evaluations = evaluations
        self.duplicateCount = max(1, duplicateCount)
        self.provenance = provenance
    }
}

public struct AcceptanceGateReconciliationResult: Codable, Sendable, Equatable {
    public var gates: [PromptAcceptanceGate]
    public var quarantinedGates: [PromptAcceptanceGate]
    public var rejectedCrossProjectGates: [PromptAcceptanceGate]
    public var missingMandatoryGateIDs: [String]
    public var diagnostics: [PromptDiagnosticEvent]
    public var hasUnresolvedConflicts: Bool
    public var hasQuarantinedRecords: Bool
    public var hasProjectContextViolations: Bool
    public var hasValidationErrors: Bool
    public var allMandatoryGatesSatisfied: Bool
    public var canAuthorizeExecution: Bool
    public var bannerMessages: [String]

    public init(
        gates: [PromptAcceptanceGate],
        quarantinedGates: [PromptAcceptanceGate] = [],
        rejectedCrossProjectGates: [PromptAcceptanceGate] = [],
        missingMandatoryGateIDs: [String] = [],
        diagnostics: [PromptDiagnosticEvent] = []
    ) {
        self.gates = gates
        self.quarantinedGates = quarantinedGates
        self.rejectedCrossProjectGates = rejectedCrossProjectGates
        self.missingMandatoryGateIDs = missingMandatoryGateIDs
        self.diagnostics = diagnostics
        self.hasUnresolvedConflicts = gates.contains { $0.status == .conflicting || !$0.conflictingDefinitions.isEmpty }
        self.hasQuarantinedRecords = !quarantinedGates.isEmpty || gates.contains { $0.status == .quarantined || $0.status == .invalid }
        self.hasProjectContextViolations = !rejectedCrossProjectGates.isEmpty
        self.hasValidationErrors = self.hasUnresolvedConflicts || self.hasQuarantinedRecords || self.hasProjectContextViolations || !missingMandatoryGateIDs.isEmpty
        self.allMandatoryGatesSatisfied = !gates.isEmpty
            && !gates.contains { $0.blocksApproval }
            && !self.hasUnresolvedConflicts
            && !self.hasQuarantinedRecords
            && !self.hasProjectContextViolations
            && missingMandatoryGateIDs.isEmpty
        self.canAuthorizeExecution = self.allMandatoryGatesSatisfied
        var seen: Set<String> = []
        var messages: [String] = []
        for d in diagnostics where !d.userFacingMessage.isEmpty {
            if seen.insert(d.userFacingMessage).inserted {
                messages.append(d.userFacingMessage)
            }
        }
        self.bannerMessages = messages
    }
}

public struct PromptExecutionEstimate: Codable, Sendable, Equatable {
    public var estimatedWaves: Int
    public var estimatedSubtasks: Int
    public var estimatedDurationSeconds: Double
    public var quantification: TaskProgressQuantification

    public init(
        estimatedWaves: Int,
        estimatedSubtasks: Int,
        estimatedDurationSeconds: Double,
        quantification: TaskProgressQuantification
    ) {
        self.estimatedWaves = estimatedWaves
        self.estimatedSubtasks = estimatedSubtasks
        self.estimatedDurationSeconds = estimatedDurationSeconds
        self.quantification = quantification
    }
}

public enum PromptGeneratorSource: Codable, Sendable, Equatable, Hashable, Identifiable {
    case localModel(hostID: String, hostName: String, model: String, runtime: RuntimeKind, baseURL: URL, isLoaded: Bool)
    case cloudModel(providerID: String, providerName: String, modelID: String, executablePath: String)

    public var id: String {
        switch self {
        case .localModel(let hostID, _, let model, let rt, _, _): "local-\(hostID)-\(rt.rawValue)-\(model)"
        case .cloudModel(let pid, _, let modelID, _): "cloud-\(pid)-\(modelID)"
        }
    }

    public var displayName: String {
        switch self {
        case .localModel(let hostID, _, let model, let rt, _, let loaded):
            "\(model) @ \(hostID) (\(rt.displayName))\(loaded ? " ●" : "")"
        case .cloudModel(_, let providerName, let modelID, _):
            "\(modelID) (\(providerName))"
        }
    }

    public var isCodex: Bool {
        if case .cloudModel(let pid, _, _, _) = self {
            return pid.lowercased() == "codex"
        }
        return false
    }

    public var priorityRank: Int {
        switch self {
        case .cloudModel(let pid, _, let modelID, _):
            let p = pid.lowercased()
            let m = modelID.lowercased()
            if p == "codex" {
                return m.contains("gpt-6-astra") ? 0 : 1
            }
            if p == "agy" { return 2 }
            if p == "claude" { return 3 }
            return 4
        case .localModel(_, _, _, _, _, let isLoaded):
            return isLoaded ? 5 : 6
        }
    }
}

public struct PromptArchitectEngine: Sendable {
    public init() {}

    public func rankSources(_ sources: [PromptGeneratorSource]) -> [PromptGeneratorSource] {
        sources.sorted { lhs, rhs in
            if lhs.priorityRank != rhs.priorityRank {
                return lhs.priorityRank < rhs.priorityRank
            }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }

    public func selectPrimarySource(
        cloudSources: [PromptGeneratorSource],
        localSources: [PromptGeneratorSource]
    ) -> PromptGeneratorSource? {
        rankSources(cloudSources + localSources).first
    }

    public func buildCodexArguments(modelID: String, prompt: String, repoPath: String? = nil) -> [String] {
        var args = [
            "exec",
            "--skip-git-repo-check",
            "--ephemeral",
            "-s", "read-only",
            "--color", "never",
            "-c", "model_reasoning_effort=\"low\"",
            "-m", modelID,
        ]
        if let repoPath, !repoPath.isEmpty, FileManager.default.fileExists(atPath: repoPath) {
            args.append(contentsOf: ["-C", repoPath])
        }
        args.append(prompt)
        return args
    }

    public func buildMessages(
        roughIdea: String,
        style: PromptTemplateStyle,
        repoContext: ProjectRepositoryContext?
    ) -> [ChatMessage] {
        var repoSection = ""
        if let ctx = repoContext {
            let sampleFiles = ctx.trackedFiles.prefix(25).joined(separator: ", ")
            repoSection = """
            Target Project Repository:
            - Path: \(ctx.repoPath)
            - Branch: \(ctx.gitBranch)
            - Build System: \(ctx.detectedBuildSystem.rawValue)
            - Tracked Files (\(ctx.trackedFiles.count) total): \(sampleFiles)
            - Protected Dirty Files: \(ctx.dirtyHumanFiles.isEmpty ? "none" : ctx.dirtyHumanFiles.joined(separator: ", "))
            """
        }

        let system = """
        You are an expert AI Prompt Architect. Transform the user's rough idea into a clear, actionable, \
        well-structured prompt in the '\(style.rawValue)' style. \
        Do NOT run shell commands, file searches, or external tools; all repository context you need is already supplied below. \
        Respond immediately with ONLY the final ready-to-run prompt text using these markdown sections: \
        ## Objective, ## Repository & Architectural Context, ## Implementation Waves, ## Acceptance Criteria (as `- [ ]` checklist items), and ## Verification & Duration Budget.
        """
        let user = """
        Rough Idea:
        \(roughIdea)

        \(repoSection)
        """
        return [.system(system), .user(user)]
    }

    public func generatePrompt(
        roughIdea: String,
        style: PromptTemplateStyle,
        source: PromptGeneratorSource,
        repoContext: ProjectRepositoryContext?
    ) -> AsyncThrowingStream<String, Error> {
        let messages = buildMessages(roughIdea: roughIdea, style: style, repoContext: repoContext)
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    switch source {
                    case .localModel(_, _, let model, _, let baseURL, _):
                        var raw = ""
                        for try await ev in ChatClient().stream(base: baseURL, model: model, messages: messages, maxTokens: 2048, temperature: 0.3) {
                            if case .content(let chunk) = ev {
                                raw += chunk
                                let cleaned = ChatStreamParser.stripThinking(raw)
                                if !cleaned.isEmpty {
                                    continuation.yield(cleaned)
                                }
                            }
                        }
                        if Task.isCancelled {
                            continuation.finish(throwing: CancellationError())
                            return
                        }
                        if ChatStreamParser.stripThinking(raw).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            continuation.yield(synthesizeStructuredFallbackPrompt(roughIdea: roughIdea, style: style, repoContext: repoContext))
                        }
                        continuation.finish()

                    case .cloudModel(let providerID, _, let modelID, let executablePath):
                        let combinedPrompt = messages.map(\.content).joined(separator: "\n\n")
                        let args: [String] = switch providerID {
                        case "claude", "agy":
                            CanonicalProviderInvocationBuilder.buildCLIArguments(
                                providerID: providerID,
                                modelID: modelID,
                                prompt: combinedPrompt,
                                workingDirectory: repoContext?.repoPath ?? "",
                                requestedEffort: "low",
                                outputFormat: .text
                            )
                        case "codex": buildCodexArguments(modelID: modelID, prompt: combinedPrompt, repoPath: repoContext?.repoPath)
                        default: ["-p", combinedPrompt]
                        }
                        let watchdog = FirstOutputWatchdog()
                        let workDirURL = repoContext.flatMap { (!$0.repoPath.isEmpty && $0.repoPath != "/") ? URL(fileURLWithPath: $0.repoPath) : nil }
                        if FileManager.default.isExecutableFile(atPath: executablePath) {
                            let streamTask = Task {
                                for try await item in ProcessRunner.stream(executablePath, args, timeout: 45, workingDirectory: workDirURL) {
                                    if Task.isCancelled { break }
                                    if case .stdout(let line) = item {
                                        let text = await watchdog.append(line)
                                        continuation.yield(text)
                                    }
                                }
                            }
                            let watchdogTask = Task {
                                try? await Task.sleep(for: .seconds(12))
                                if !Task.isCancelled, await !watchdog.hasReceived {
                                    streamTask.cancel()
                                }
                            }
                            await withTaskCancellationHandler {
                                _ = try? await streamTask.value
                                watchdogTask.cancel()
                            } onCancel: {
                                streamTask.cancel()
                                watchdogTask.cancel()
                            }
                        }
                        if Task.isCancelled {
                            continuation.finish(throwing: CancellationError())
                            return
                        }
                        let out = await watchdog.output
                        if out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            continuation.yield(synthesizeStructuredFallbackPrompt(roughIdea: roughIdea, style: style, repoContext: repoContext))
                        }
                        continuation.finish()
                    }
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    if Task.isCancelled {
                        continuation.finish(throwing: CancellationError())
                    } else {
                        continuation.yield(synthesizeStructuredFallbackPrompt(roughIdea: roughIdea, style: style, repoContext: repoContext))
                        continuation.finish()
                    }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public func synthesizeStructuredFallbackPrompt(
        roughIdea: String,
        style: PromptTemplateStyle,
        repoContext: ProjectRepositoryContext?
    ) -> String {
        if style == .architectureAudit {
            let targetPath = repoContext?.repoPath ?? FileManager.default.currentDirectoryPath
            return ArchitectureAuditEngine().generateAuditPrompt(projectPath: targetPath, repoContext: repoContext)
        }
        let repoName = repoContext.map { URL(fileURLWithPath: $0.repoPath).lastPathComponent } ?? "the active project"
        let branch = repoContext?.gitBranch ?? "main"
        let build = repoContext?.detectedBuildSystem.rawValue ?? "project"
        let testCmd = defaultVerificationCommand(for: repoContext?.detectedBuildSystem)
        let sampleFiles = repoContext?.trackedFiles.prefix(8).joined(separator: ", ") ?? "active workspace files"
        return """
        # \(style.rawValue): \(roughIdea)

        ## Objective
        \(roughIdea)

        ## Repository & Architectural Context
        - Project: \(repoName) (branch: `\(branch)`, build system: `\(build)`)
        - Key Files: \(sampleFiles)

        ## Implementation Waves
        1. **Wave 1 — Inspect & Design**: Audit affected components in `\(repoName)` and preserve existing human edits.
        2. **Wave 2 — Implement**: Apply clean, minimal, reversible changes fulfilling the objective.
        3. **Wave 3 — Verify & Polish**: Run automated tests, check UI/UX states, and confirm zero regressions.

        ## Acceptance Criteria
        - [ ] Core objective delivered cleanly in `\(repoName)` without breaking existing behavior.
        - [ ] Human-modified files and unrelated comments/docstrings remain intact.
        - [ ] UI states include clear progress, duration, and completion/acceptance indicators.
        - [ ] All automated checks pass via `\(testCmd)`.

        ## Verification & Duration Budget
        - Verification Command: `\(testCmd)`
        - Target Execution Budget: ~2–4 min across parallel Fleet workers.
        """
    }

    public static func canonicalGateID(title: String, requirement: String, command: String?) -> String {
        let normTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normReq = requirement.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normCmd = (command ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let signature = "\(normTitle)|\(normReq)|\(normCmd)"
        var hash: UInt64 = 14695981039346656037
        for byte in signature.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(format: "gate-%016llx", hash)
    }

    public static func isAutoPlaceholderID(_ id: String) -> Bool {
        let lower = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.isEmpty || lower == "missing" || lower == "auto" || lower == "unassigned" || lower == "none" {
            return true
        }
        if lower.hasPrefix("gate-") {
            let suffix = lower.dropFirst(5)
            return !suffix.isEmpty && suffix.allSatisfy(\.isNumber)
        }
        return false
    }

    public func reconcileAcceptanceGates(
        incoming: [PromptAcceptanceGate],
        existing: [PromptAcceptanceGate] = [],
        projectID: String = "default",
        workflowID: String? = nil,
        runID: String? = nil,
        generationID: UUID? = nil,
        providerProvenance: String? = nil,
        requiredMandatoryGates: [PromptAcceptanceGate] = []
    ) -> AcceptanceGateReconciliationResult {
        AcceptanceGateValidator.reconcile(
            incoming: incoming,
            existing: existing,
            projectID: projectID,
            workflowID: workflowID,
            runID: runID,
            generationID: generationID,
            providerProvenance: providerProvenance,
            requiredMandatoryGates: requiredMandatoryGates
        )
    }

    public func extractRawAcceptanceGates(
        from promptText: String,
        repoContext: ProjectRepositoryContext? = nil,
        projectID: String? = nil,
        runID: String? = nil
    ) -> [PromptAcceptanceGate] {
        let lines = promptText.split(whereSeparator: \.isNewline).map { String($0).trimmingCharacters(in: .whitespaces) }
        var inAcceptanceSection = false
        var inVerificationBudgetSection = false
        var parsed: [PromptAcceptanceGate] = []

        for line in lines {
            let lower = line.lowercased()
            if line.hasPrefix("#") {
                inVerificationBudgetSection = lower.contains("duration budget") || lower.contains("verification & duration")
                inAcceptanceSection = !inVerificationBudgetSection && (
                    lower.contains("acceptance") || lower.contains("criteria") || lower.contains("gates") || lower.contains("verification")
                )
                continue
            }
            guard inAcceptanceSection else { continue }
            var cleaned = line
            if cleaned.hasPrefix("- [ ] ") || cleaned.hasPrefix("- [x] ") || cleaned.hasPrefix("- [X] ") {
                cleaned = String(cleaned.dropFirst(6))
            } else if cleaned.hasPrefix("- ") || cleaned.hasPrefix("* ") {
                cleaned = String(cleaned.dropFirst(2))
            } else {
                continue
            }
            cleaned = cleaned.trimmingCharacters(in: .whitespaces)
            guard !cleaned.isEmpty else { continue }

            var explicitID: String? = nil
            if cleaned.hasPrefix("["), let closeBracket = cleaned.firstIndex(of: "]") {
                let candidate = String(cleaned[cleaned.index(after: cleaned.startIndex)..<closeBracket]).trimmingCharacters(in: .whitespacesAndNewlines)
                let remainder = String(cleaned[cleaned.index(after: closeBracket)...]).trimmingCharacters(in: .whitespaces)
                if !candidate.isEmpty, !remainder.isEmpty {
                    explicitID = candidate
                    cleaned = remainder
                }
            }

            let cmd = extractBacktickCommand(from: cleaned)
            let isChecked = line.hasPrefix("- [x] ") || line.hasPrefix("- [X] ")
            let canonical = Self.canonicalGateID(title: cleaned, requirement: cleaned, command: cmd)
            let gateID = explicitID ?? canonical
            parsed.append(PromptAcceptanceGate(
                id: gateID,
                title: cleaned,
                verificationCommand: cmd,
                isAccepted: isChecked,
                canonicalID: gateID,
                requirementDetail: cleaned,
                isMandatory: true,
                status: isChecked ? .passed : .pending,
                projectID: projectID,
                runID: runID
            ))
        }

        if !parsed.isEmpty {
            return parsed
        }

        let repoName = repoContext.map { URL(fileURLWithPath: $0.repoPath).lastPathComponent } ?? "workspace"
        let verifyCmd = defaultVerificationCommand(for: repoContext?.detectedBuildSystem)
        return [
            PromptAcceptanceGate(id: "gate-scope-\(repoName)", title: "Changes scoped cleanly to \(repoName)", verificationCommand: "git status --short", projectID: projectID, runID: runID),
            PromptAcceptanceGate(id: "gate-tests-\(verifyCmd)", title: "Automated test suite passes", verificationCommand: verifyCmd, projectID: projectID, runID: runID),
            PromptAcceptanceGate(id: "gate-telemetry-ui", title: "Live duration, progress & completion states verified", verificationCommand: nil, projectID: projectID, runID: runID),
            PromptAcceptanceGate(id: "gate-operator-approval", title: "Operator acceptance confirmed before merge", verificationCommand: nil, projectID: projectID, runID: runID),
        ]
    }

    public func extractAndReconcileAcceptanceGates(
        from promptText: String,
        existing: [PromptAcceptanceGate] = [],
        repoContext: ProjectRepositoryContext? = nil,
        projectID: String = "default",
        workflowID: String? = nil,
        runID: String? = nil,
        generationID: UUID? = nil,
        providerProvenance: String? = nil,
        requiredMandatoryGates: [PromptAcceptanceGate] = []
    ) -> AcceptanceGateReconciliationResult {
        let raw = extractRawAcceptanceGates(from: promptText, repoContext: repoContext, projectID: projectID, runID: runID)
        return reconcileAcceptanceGates(
            incoming: raw,
            existing: existing,
            projectID: projectID,
            workflowID: workflowID,
            runID: runID,
            generationID: generationID,
            providerProvenance: providerProvenance,
            requiredMandatoryGates: requiredMandatoryGates
        )
    }

    public func extractAcceptanceGates(
        from promptText: String,
        repoContext: ProjectRepositoryContext? = nil
    ) -> [PromptAcceptanceGate] {
        let reconciled = extractAndReconcileAcceptanceGates(from: promptText, repoContext: repoContext)
        return Array(reconciled.gates.prefix(64))
    }

    public func estimateExecution(
        for promptText: String,
        style: PromptTemplateStyle,
        activeProgress: Double = 0,
        elapsedSeconds: Double = 0,
        isCompleted: Bool = false
    ) -> PromptExecutionEstimate {
        let wordCount = promptText.split(whereSeparator: \.isWhitespace).count
        let subtasks: Int = switch style {
        case .conciseTask: 2
        case .bugFixAndAudit: 3
        case .featureImplementation: 4
        case .optimizationLoop: 4
        case .engineeringGoal: 5
        case .architectureAudit: 5
        }
        let waves: Int = style == .conciseTask ? 2 : 3
        let flowDuration = max(45.0, Double(subtasks) * 30.0 + Double(min(wordCount, 400)) * 0.15)
        let q = RunningFunctionProgressQuantifier.quantify(
            functionName: "prompt-architect",
            explicitProgress: isCompleted ? 1.0 : (activeProgress > 0 ? activeProgress : nil),
            elapsedSeconds: elapsedSeconds,
            expectedDurationSeconds: style.expectedCraftSeconds,
            isTerminal: isCompleted,
            isPending: !isCompleted && elapsedSeconds <= 0 && activeProgress <= 0
        )
        return PromptExecutionEstimate(
            estimatedWaves: waves,
            estimatedSubtasks: subtasks,
            estimatedDurationSeconds: flowDuration,
            quantification: q
        )
    }

    private func defaultVerificationCommand(for buildSystem: BuildSystemKind?) -> String {
        switch buildSystem {
        case .swiftPackage: "swift test"
        case .node: "npm test"
        case .python: "pytest"
        case .rust: "cargo test"
        case .make: "make test"
        default: "run project test suite"
        }
    }

    private func extractBacktickCommand(from text: String) -> String? {
        guard let first = text.firstIndex(of: "`"),
              let second = text[text.index(after: first)...].firstIndex(of: "`") else {
            return nil
        }
        let cmd = String(text[text.index(after: first)..<second]).trimmingCharacters(in: .whitespaces)
        return cmd.isEmpty ? nil : cmd
    }
}

private actor FirstOutputWatchdog {
    private(set) var hasReceived = false
    private(set) var output = ""
    func append(_ line: String) -> String {
        hasReceived = true
        output += line + "\n"
        return output
    }
}

/// Single authoritative domain validator for acceptance gates, implementing collision handling,
/// cross-project ownership enforcement, mandatory gate preservation, and deterministic ordering.
public struct AcceptanceGateValidator: Sendable {
    public static func reconcile(
        incoming: [PromptAcceptanceGate],
        existing: [PromptAcceptanceGate] = [],
        projectID: String = "default",
        workflowID: String? = nil,
        runID: String? = nil,
        generationID: UUID? = nil,
        providerProvenance: String? = nil,
        requiredMandatoryGates: [PromptAcceptanceGate] = []
    ) -> AcceptanceGateReconciliationResult {
        var existingByCanonical: [String: PromptAcceptanceGate] = [:]
        for g in existing {
            let key = g.canonicalID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { continue }
            existingByCanonical[key] = existingByCanonical[key] ?? g
        }

        var orderedKeys: [String] = []
        var byCanonical: [String: PromptAcceptanceGate] = [:]
        var quarantined: [PromptAcceptanceGate] = []
        var rejectedCrossProject: [PromptAcceptanceGate] = []
        var diagnostics: [PromptDiagnosticEvent] = []

        for rawGate in incoming {
            let trimmedID = rawGate.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedTitle = rawGate.title.trimmingCharacters(in: .whitespacesAndNewlines)

            // Rule 1: Cross-project gate ownership check.
            if let gateProj = rawGate.projectID?.trimmingCharacters(in: .whitespacesAndNewlines),
               !gateProj.isEmpty,
               !projectID.isEmpty,
               projectID != "default",
               gateProj != projectID {
                var foreign = rawGate
                foreign.status = .quarantined
                foreign.isAccepted = false
                rejectedCrossProject.append(foreign)
                quarantined.append(foreign)
                diagnostics.append(PromptDiagnosticEvent(
                    code: .projectContextViolation,
                    projectID: projectID,
                    workflowID: workflowID,
                    generationID: generationID,
                    component: "AcceptanceGateValidator",
                    operation: "reconcile",
                    canonicalGateID: trimmedID.isEmpty ? nil : trimmedID,
                    duplicateCount: 1,
                    providerProvenance: rawGate.provenance ?? providerProvenance,
                    reconciliationDecision: "rejected_cross_project_gate",
                    resultingStatus: AcceptanceGateStatus.quarantined.rawValue,
                    requiresUserIntervention: true,
                    userFacingMessage: "Rejected acceptance gate belonging to another project (\(gateProj))."
                ))
                continue
            }

            // Rule 2: Invalid gate structure (whitespace-only ID, empty title, null bytes, or pre-quarantined/invalid).
            let hasNullByte = rawGate.id.contains("\0") || rawGate.title.contains("\0")
                || rawGate.requirementDetail.contains("\0") || (rawGate.verificationCommand?.contains("\0") ?? false)
            let whitespaceOnlyID = !rawGate.id.isEmpty && trimmedID.isEmpty
            if whitespaceOnlyID || trimmedTitle.isEmpty || hasNullByte || rawGate.status == .quarantined || rawGate.status == .invalid {
                var bad = rawGate
                bad.status = .quarantined
                bad.isAccepted = false
                quarantined.append(bad)
                diagnostics.append(PromptDiagnosticEvent(
                    code: .invalidModelResponse,
                    projectID: projectID,
                    workflowID: workflowID,
                    generationID: generationID,
                    component: "AcceptanceGateValidator",
                    operation: "reconcile",
                    canonicalGateID: trimmedID.isEmpty ? nil : trimmedID,
                    duplicateCount: 1,
                    providerProvenance: rawGate.provenance ?? providerProvenance,
                    reconciliationDecision: "quarantined_invalid_gate",
                    resultingStatus: AcceptanceGateStatus.quarantined.rawValue,
                    requiresUserIntervention: true,
                    userFacingMessage: "Invalid model response isolated."
                ))
                continue
            }

            // Rule 3: Missing or placeholder identifier -> deterministic canonical identity.
            let isMissingOrPlaceholder = rawGate.id.isEmpty || PromptArchitectEngine.isAutoPlaceholderID(trimmedID)
            let derivedCanonical = PromptArchitectEngine.canonicalGateID(
                title: trimmedTitle,
                requirement: rawGate.requirementDetail,
                command: rawGate.verificationCommand
            )
            let effectiveKey = isMissingOrPlaceholder ? derivedCanonical : trimmedID

            var normalized = rawGate
            normalized.id = effectiveKey
            normalized.canonicalID = effectiveKey
            normalized.title = trimmedTitle
            normalized.projectID = rawGate.projectID ?? (projectID == "default" ? nil : projectID)
            normalized.runID = rawGate.runID ?? runID
            normalized.provenance = rawGate.provenance ?? providerProvenance

            if var current = byCanonical[effectiveKey] {
                let normReqA = current.requirementDetail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let normReqB = normalized.requirementDetail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let normCmdA = (current.verificationCommand ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let normCmdB = (normalized.verificationCommand ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

                let sameDefinition =
                    current.title.caseInsensitiveCompare(normalized.title) == .orderedSame
                    && normReqA == normReqB
                    && normCmdA == normCmdB

                current.duplicateCount += max(1, normalized.duplicateCount)
                current.isMandatory = current.isMandatory || normalized.isMandatory

                // Merge evaluation records without losing or duplicating identical provider responses.
                var evalKeys: Set<String> = Set(current.evaluations.map { "\($0.providerID)|\($0.status.rawValue)|\($0.evidence)" })
                for ev in normalized.evaluations {
                    let ek = "\(ev.providerID)|\(ev.status.rawValue)|\(ev.evidence)"
                    if evalKeys.insert(ek).inserted {
                        current.evaluations.append(ev)
                    }
                }

                if sameDefinition {
                    // Rule 5: Conservative mandatory status merge: failed > conflicting > quarantined > invalid > unknown > unresolved > pending > passed
                    let anyFailed = current.status == .failed || normalized.status == .failed
                        || current.evaluations.contains { $0.status == .failed }
                    let anyQuarantined = current.status == .quarantined || normalized.status == .quarantined
                    let anyInvalid = current.status == .invalid || normalized.status == .invalid
                    let anyUnknown = current.status == .unknown || normalized.status == .unknown
                    let anyUnresolved = current.status == .unresolved || normalized.status == .unresolved

                    if anyFailed {
                        current.status = .failed
                        current.isAccepted = false
                    } else if current.status == .conflicting || normalized.status == .conflicting {
                        current.status = .conflicting
                        current.isAccepted = false
                    } else if anyQuarantined {
                        current.status = .quarantined
                        current.isAccepted = false
                    } else if anyInvalid {
                        current.status = .invalid
                        current.isAccepted = false
                    } else if anyUnknown && current.isMandatory {
                        current.status = .unknown
                        current.isAccepted = false
                    } else if anyUnresolved {
                        current.status = .unresolved
                        current.isAccepted = false
                    } else if current.status == .passed || normalized.status == .passed {
                        current.status = .passed
                        current.isAccepted = current.isAccepted || normalized.isAccepted
                    }
                    byCanonical[effectiveKey] = current
                    diagnostics.append(PromptDiagnosticEvent(
                        code: .acceptanceGateDuplicate,
                        projectID: projectID,
                        workflowID: workflowID,
                        generationID: generationID,
                        component: "AcceptanceGateValidator",
                        operation: "reconcile",
                        canonicalGateID: effectiveKey,
                        duplicateCount: current.duplicateCount,
                        providerProvenance: normalized.provenance,
                        reconciliationDecision: "consolidated_identical_duplicate",
                        resultingStatus: current.status.rawValue,
                        requiresUserIntervention: current.status == .failed,
                        userFacingMessage: "Duplicate acceptance criteria consolidated."
                    ))
                } else {
                    // Rule 6: Identical gate ID and conflicting content -> report conflict and block approval.
                    var defs = Set(current.conflictingDefinitions)
                    defs.insert("\(current.title) [\(current.requirementDetail)]" + (current.verificationCommand.map { " (`\($0)`)" } ?? ""))
                    defs.insert("\(normalized.title) [\(normalized.requirementDetail)]" + (normalized.verificationCommand.map { " (`\($0)`)" } ?? ""))
                    current.conflictingDefinitions = defs.sorted()
                    if current.status != .failed {
                        current.status = .conflicting
                    }
                    current.isAccepted = false
                    byCanonical[effectiveKey] = current
                    diagnostics.append(PromptDiagnosticEvent(
                        code: .acceptanceGateConflict,
                        projectID: projectID,
                        workflowID: workflowID,
                        generationID: generationID,
                        component: "AcceptanceGateValidator",
                        operation: "reconcile",
                        canonicalGateID: effectiveKey,
                        duplicateCount: current.duplicateCount,
                        providerProvenance: normalized.provenance,
                        reconciliationDecision: "conflict_detected_approval_blocked",
                        resultingStatus: AcceptanceGateStatus.conflicting.rawValue,
                        requiresUserIntervention: true,
                        userFacingMessage: "Acceptance gate validation failed because conflicting criteria were returned. Your prompt has been preserved. Review the conflict or regenerate the acceptance gates before execution."
                    ))
                }
            } else {
                if let prev = existingByCanonical[effectiveKey] {
                    let matchesDefinition =
                        prev.title.caseInsensitiveCompare(normalized.title) == .orderedSame
                        && prev.requirementDetail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            == normalized.requirementDetail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        && (prev.verificationCommand ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            == (normalized.verificationCommand ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if matchesDefinition {
                        if prev.status == .failed {
                            normalized.status = .failed
                            normalized.isAccepted = false
                        } else if prev.status == .conflicting {
                            normalized.status = .conflicting
                            normalized.conflictingDefinitions = prev.conflictingDefinitions
                            normalized.isAccepted = false
                        } else if prev.isAccepted && normalized.status != .failed && normalized.status != .unknown && normalized.status != .conflicting && normalized.status != .quarantined {
                            normalized.isAccepted = true
                            if normalized.status == .pending {
                                normalized.status = .passed
                            }
                        }
                    }
                }
                if normalized.isMandatory && (normalized.status == .unknown || normalized.status == .unresolved) {
                    normalized.isAccepted = false
                }
                orderedKeys.append(effectiveKey)
                byCanonical[effectiveKey] = normalized
            }
        }

        // Rule 7: Mandatory gate missing or unresolved -> preserve and block approval.
        var missingMandatoryIDs: [String] = []
        for req in requiredMandatoryGates where req.isMandatory {
            let key = req.canonicalID
            if byCanonical[key] == nil {
                var missing = req
                missing.status = .unresolved
                missing.isAccepted = false
                missing.projectID = missing.projectID ?? (projectID == "default" ? nil : projectID)
                missing.runID = missing.runID ?? runID
                orderedKeys.append(key)
                byCanonical[key] = missing
                missingMandatoryIDs.append(key)
                diagnostics.append(PromptDiagnosticEvent(
                    code: .missingMandatoryGate,
                    projectID: projectID,
                    workflowID: workflowID,
                    generationID: generationID,
                    component: "AcceptanceGateValidator",
                    operation: "reconcile",
                    canonicalGateID: key,
                    duplicateCount: 0,
                    providerProvenance: providerProvenance,
                    reconciliationDecision: "preserved_missing_mandatory_gate",
                    resultingStatus: AcceptanceGateStatus.unresolved.rawValue,
                    requiresUserIntervention: true,
                    userFacingMessage: "Mandatory acceptance gate '\(missing.title)' is missing or unresolved."
                ))
            }
        }

        let resolved = orderedKeys.compactMap { byCanonical[$0] }
        return AcceptanceGateReconciliationResult(
            gates: resolved,
            quarantinedGates: quarantined,
            rejectedCrossProjectGates: rejectedCrossProject,
            missingMandatoryGateIDs: missingMandatoryIDs,
            diagnostics: diagnostics
        )
    }
}

public struct PromptComposerSessionSnapshot: Codable, Sendable, Equatable {
    public var projectPath: String
    public var generationID: UUID?
    public var roughIdea: String
    public var generatedPrompt: String
    public var acceptanceGates: [PromptAcceptanceGate]
    public var wasInterruptedDuringGeneration: Bool
    public var isAccepted: Bool
    public var updatedAt: Date

    public init(
        projectPath: String,
        generationID: UUID? = nil,
        roughIdea: String = "",
        generatedPrompt: String = "",
        acceptanceGates: [PromptAcceptanceGate] = [],
        wasInterruptedDuringGeneration: Bool = false,
        isAccepted: Bool = false,
        updatedAt: Date = Date()
    ) {
        self.projectPath = projectPath
        self.generationID = generationID
        self.roughIdea = roughIdea
        self.generatedPrompt = generatedPrompt
        self.acceptanceGates = acceptanceGates
        self.wasInterruptedDuringGeneration = wasInterruptedDuringGeneration
        self.isAccepted = isAccepted
        self.updatedAt = updatedAt
    }
}

public final class PromptSessionRecoveryStore: @unchecked Sendable {
    private let storage: FleetStorage
    private let namespace = "prompt_composer_sessions"

    public init(storage: FleetStorage = FleetStorage.inMemoryOrFallback()) {
        self.storage = storage
    }

    public func save(_ snapshot: PromptComposerSessionSnapshot) {
        let key = Self.storageKey(for: snapshot.projectPath)
        try? storage.save(snapshot, namespace: namespace, id: key)
    }

    public func load(projectPath: String) -> (snapshot: PromptComposerSessionSnapshot?, diagnostic: PromptDiagnosticEvent?) {
        let key = Self.storageKey(for: projectPath)
        guard var snap = try? storage.load(PromptComposerSessionSnapshot.self, namespace: namespace, id: key) else {
            return (nil, nil)
        }
        if !snap.acceptanceGates.isEmpty {
            snap.acceptanceGates = PromptArchitectEngine().reconcileAcceptanceGates(
                incoming: snap.acceptanceGates,
                projectID: projectPath,
                generationID: snap.generationID
            ).gates
        }
        if snap.wasInterruptedDuringGeneration {
            snap.wasInterruptedDuringGeneration = false
            save(snap)
            let diag = PromptDiagnosticEvent(
                code: .sessionRecoveryRequired,
                projectID: projectPath,
                generationID: snap.generationID,
                component: "PromptSessionRecoveryStore",
                operation: "load",
                reconciliationDecision: "restored_interrupted_session",
                resultingStatus: "recovered",
                requiresUserIntervention: false,
                userFacingMessage: "Previous session recovered."
            )
            return (snap, diag)
        }
        return (snap, nil)
    }

    public func clear(projectPath: String) {
        try? storage.delete(namespace: namespace, id: Self.storageKey(for: projectPath))
    }

    private static func storageKey(for projectPath: String) -> String {
        var hash: UInt64 = 14695981039346656037
        for b in projectPath.utf8 {
            hash ^= UInt64(b)
            hash &*= 1099511628211
        }
        return String(format: "session-%016llx", hash)
    }
}

public struct PromptGenerationCorrelationID: Codable, Sendable, Equatable, Hashable {
    public var projectID: String
    public var runID: String
    public var requestID: UUID
    public var contextRevision: UInt64

    public init(
        projectID: String,
        runID: String = "prompt-run-\(UUID().uuidString.prefix(8))",
        requestID: UUID = UUID(),
        contextRevision: UInt64 = 0
    ) {
        self.projectID = projectID
        self.runID = runID
        self.requestID = requestID
        self.contextRevision = contextRevision
    }
}

public actor PromptGenerationCoordinator {
    public private(set) var activeGenerationID: UUID?
    public private(set) var activeCorrelation: PromptGenerationCorrelationID?
    public private(set) var activeProjectPath: String = ""
    public private(set) var activeContextRevision: UInt64 = 0
    public private(set) var staleRejectionCount: Int = 0
    public private(set) var recentDiagnostics: [PromptDiagnosticEvent] = []
    private var cancelledIDs: Set<UUID> = []
    private var lastTextByGeneration: [UUID: String] = [:]

    public init() {}

    @discardableResult
    public func beginGeneration(
        projectPath: String,
        runID: String = "prompt-run-\(UUID().uuidString.prefix(8))",
        contextRevision: UInt64 = 0
    ) -> PromptGenerationCorrelationID {
        if let prev = activeGenerationID {
            cancelledIDs.insert(prev)
        }
        let correlation = PromptGenerationCorrelationID(
            projectID: projectPath,
            runID: runID,
            requestID: UUID(),
            contextRevision: contextRevision
        )
        activeCorrelation = correlation
        activeGenerationID = correlation.requestID
        activeProjectPath = projectPath
        activeContextRevision = contextRevision
        return correlation
    }

    public func beginGeneration(projectPath: String) -> UUID {
        beginGeneration(projectPath: projectPath, contextRevision: activeContextRevision).requestID
    }

    public func cancelGeneration(_ id: UUID) {
        cancelledIDs.insert(id)
        if activeGenerationID == id {
            activeGenerationID = nil
            activeCorrelation = nil
        }
    }

    public func switchProject(to newPath: String, contextRevision: UInt64? = nil) {
        if let prev = activeGenerationID {
            cancelledIDs.insert(prev)
            activeGenerationID = nil
            activeCorrelation = nil
        }
        activeProjectPath = newPath
        activeContextRevision = contextRevision ?? (activeContextRevision &+ 1)
    }

    public enum CallbackDecision: Sendable, Equatable {
        case accept(text: String)
        case ignoreDuplicate
        case rejectStale(PromptDiagnosticEvent)
    }

    public func validateCallback(
        correlation: PromptGenerationCorrelationID,
        currentProjectPath: String,
        currentContextRevision: UInt64,
        text: String
    ) -> CallbackDecision {
        guard !cancelledIDs.contains(correlation.requestID),
              activeGenerationID == correlation.requestID,
              activeProjectPath == correlation.projectID,
              correlation.projectID == currentProjectPath,
              correlation.contextRevision == currentContextRevision,
              activeCorrelation?.runID == correlation.runID else {
            staleRejectionCount += 1
            let diag = PromptDiagnosticEvent(
                code: .staleGenerationResponse,
                projectID: correlation.projectID,
                workflowID: correlation.runID,
                generationID: correlation.requestID,
                component: "PromptGenerationCoordinator",
                operation: "validateCallback",
                reconciliationDecision: "rejected_stale_or_cross_project_callback",
                resultingStatus: "ignored",
                requiresUserIntervention: false,
                userFacingMessage: ""
            )
            recentDiagnostics.append(diag)
            if recentDiagnostics.count > 100 { recentDiagnostics.removeFirst(recentDiagnostics.count - 100) }
            return .rejectStale(diag)
        }
        if lastTextByGeneration[correlation.requestID] == text {
            return .ignoreDuplicate
        }
        lastTextByGeneration[correlation.requestID] = text
        return .accept(text: text)
    }

    public func validateCallback(
        generationID: UUID,
        projectPath: String,
        text: String
    ) -> CallbackDecision {
        guard !cancelledIDs.contains(generationID),
              activeGenerationID == generationID,
              activeProjectPath == projectPath else {
            staleRejectionCount += 1
            let diag = PromptDiagnosticEvent(
                code: .staleGenerationResponse,
                projectID: projectPath,
                generationID: generationID,
                component: "PromptGenerationCoordinator",
                operation: "validateCallback",
                reconciliationDecision: "rejected_stale_or_cross_project_callback",
                resultingStatus: "ignored",
                requiresUserIntervention: false,
                userFacingMessage: ""
            )
            recentDiagnostics.append(diag)
            if recentDiagnostics.count > 100 { recentDiagnostics.removeFirst(recentDiagnostics.count - 100) }
            return .rejectStale(diag)
        }
        if lastTextByGeneration[generationID] == text {
            return .ignoreDuplicate
        }
        lastTextByGeneration[generationID] = text
        return .accept(text: text)
    }
}
