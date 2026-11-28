import Foundation

public enum PromptTemplateStyle: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case engineeringGoal = "Full Engineering Goal (/goal)"
    case featureImplementation = "Feature Implementation"
    case bugFixAndAudit = "Bug Fix & Root-Cause Audit"
    case optimizationLoop = "Optimization & Improvement Loop"
    case conciseTask = "Concise Direct Task"

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .engineeringGoal: "flag.checkered.2.crossed"
        case .featureImplementation: "hammer.fill"
        case .bugFixAndAudit: "ladybug.fill"
        case .optimizationLoop: "arrow.triangle.2.circlepath.circle.fill"
        case .conciseTask: "bolt.horizontal.fill"
        }
    }

    public var shortTitle: String {
        switch self {
        case .engineeringGoal: "Engineering Goal"
        case .featureImplementation: "Feature Build"
        case .bugFixAndAudit: "Bug Fix & Audit"
        case .optimizationLoop: "Optimization Loop"
        case .conciseTask: "Concise Task"
        }
    }

    public var subtitle: String {
        switch self {
        case .engineeringGoal: "Multi-wave /goal spec with strict gates & tests"
        case .featureImplementation: "Scoped architecture, implementation & test plan"
        case .bugFixAndAudit: "Root-cause isolation, fix & regression check"
        case .optimizationLoop: "Iterative benchmark, refine & exit criteria"
        case .conciseTask: "Focused single-pass execution prompt"
        }
    }

    public var expectedCraftSeconds: Double {
        switch self {
        case .engineeringGoal: 12.0
        case .featureImplementation: 10.0
        case .bugFixAndAudit: 9.0
        case .optimizationLoop: 10.0
        case .conciseTask: 6.0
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

public struct PromptAcceptanceGate: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: String
    public var title: String
    public var verificationCommand: String?
    public var isAccepted: Bool

    public init(id: String, title: String, verificationCommand: String? = nil, isAccepted: Bool = false) {
        self.id = id
        self.title = title
        self.verificationCommand = verificationCommand
        self.isAccepted = isAccepted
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
                        if ChatStreamParser.stripThinking(raw).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            continuation.yield(synthesizeStructuredFallbackPrompt(roughIdea: roughIdea, style: style, repoContext: repoContext))
                        }
                        continuation.finish()

                    case .cloudModel(let providerID, _, let modelID, let executablePath):
                        let combinedPrompt = messages.map(\.content).joined(separator: "\n\n")
                        let args: [String] = switch providerID {
                        case "claude": ["-p", combinedPrompt, "--model", modelID]
                        case "codex": buildCodexArguments(modelID: modelID, prompt: combinedPrompt, repoPath: repoContext?.repoPath)
                        case "agy": ["--disable-slash-commands", "--effort", "low", "-p", combinedPrompt]
                        default: ["-p", combinedPrompt]
                        }
                        let watchdog = FirstOutputWatchdog()
                        if FileManager.default.isExecutableFile(atPath: executablePath) {
                            let streamTask = Task {
                                for try await item in ProcessRunner.stream(executablePath, args, timeout: 45) {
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
                            _ = try? await streamTask.value
                            watchdogTask.cancel()
                        }
                        let out = await watchdog.output
                        if out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            continuation.yield(synthesizeStructuredFallbackPrompt(roughIdea: roughIdea, style: style, repoContext: repoContext))
                        }
                        continuation.finish()
                    }
                } catch {
                    continuation.yield(synthesizeStructuredFallbackPrompt(roughIdea: roughIdea, style: style, repoContext: repoContext))
                    continuation.finish()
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

    public func extractAcceptanceGates(
        from promptText: String,
        repoContext: ProjectRepositoryContext? = nil
    ) -> [PromptAcceptanceGate] {
        let lines = promptText.split(whereSeparator: \.isNewline).map { String($0).trimmingCharacters(in: .whitespaces) }
        var inAcceptanceSection = false
        var parsed: [PromptAcceptanceGate] = []

        for line in lines {
            let lower = line.lowercased()
            if line.hasPrefix("#") {
                inAcceptanceSection = lower.contains("acceptance") || lower.contains("verification") || lower.contains("criteria") || lower.contains("gates")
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

            let cmd = extractBacktickCommand(from: cleaned)
            parsed.append(PromptAcceptanceGate(
                id: "gate-\(parsed.count + 1)",
                title: cleaned,
                verificationCommand: cmd,
                isAccepted: line.hasPrefix("- [x] ") || line.hasPrefix("- [X] ")
            ))
        }

        if !parsed.isEmpty {
            return Array(parsed.prefix(6))
        }

        let repoName = repoContext.map { URL(fileURLWithPath: $0.repoPath).lastPathComponent } ?? "workspace"
        let verifyCmd = defaultVerificationCommand(for: repoContext?.detectedBuildSystem)
        return [
            PromptAcceptanceGate(id: "gate-1", title: "Changes scoped cleanly to \(repoName)", verificationCommand: "git status --short"),
            PromptAcceptanceGate(id: "gate-2", title: "Automated test suite passes", verificationCommand: verifyCmd),
            PromptAcceptanceGate(id: "gate-3", title: "Live duration, progress & completion states verified", verificationCommand: nil),
            PromptAcceptanceGate(id: "gate-4", title: "Operator acceptance confirmed before merge", verificationCommand: nil),
        ]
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
