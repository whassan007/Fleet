import FleetCore
import Foundation

/// `fleet objective` — runs an objective through the same ObjectiveLoopRunner the app uses,
/// against a real OpenAI-compatible model endpoint (LM Studio, Ollama, MLX).
///
///   fleet objective --repo <path> --model <id> --base <remote url> [--harness fleet|deepseek]
///                   [--intent <review|plan|implement|verify|remediate|optimize|document>]
///                   [--action <run|loop_and_execute|continue>]
///                   [--max-iterations N] [--max-files N]
///                   [--registered <path,path>] [--no-think] [--json] "<request>"
enum ObjectiveCommand {
    static func run(_ args: [String]) async -> Int32 {
        let configFlags = (try? ConfigStore().load().featureFlags) ?? FleetFeatureFlags()
        var repo = FileManager.default.currentDirectoryPath
        var model = ""
        var base = ""
        var harness = configFlags.deepseekHarness ? "deepseek" : "fleet"
        var maxIterations = 3
        var maxFiles = 12
        var maxTokensOverride: Int? = nil
        var maxCostOverride: Double? = nil
        var maxSecondsOverride: Double? = nil
        var userSuppliedLimits: Set<String> = []
        var allocationMode: BudgetAllocationMode = .adaptive
        var resumeRunID: String? = nil
        var extendLoops = 1
        var registered: [String] = []
        var json = false
        var noThink = false
        var repairPromptOut: String?
        var interactiveRecovery = false
        var explicitIntent: TypedExecutionIntent?
        var explicitAction: ExplicitUIExecutionAction?
        var selectedPattern: OrchestrationPatternKind = .fleetCanonical
        var diagnosePatterns = false
        var words: [String] = []
        var i = 0
        func value() -> String? {
            i += 1
            return i < args.count ? args[i] : nil
        }
        while i < args.count {
            switch args[i] {
            case "--repo": repo = value() ?? repo
            case "--model": model = value() ?? model
            case "--base": base = value() ?? base
            case "--harness": harness = (value() ?? harness).lowercased()
            case "--max-iterations", "--max-loops":
                if let v = Int(value() ?? "") { maxIterations = v; userSuppliedLimits.insert("maxIterations") }
            case "--max-files":
                if let v = Int(value() ?? "") { maxFiles = v; userSuppliedLimits.insert("maxFilesInspected") }
            case "--max-tokens":
                if let v = Int(value() ?? "") { maxTokensOverride = v; userSuppliedLimits.insert("maxTokens") }
            case "--max-cost":
                if let v = Double(value() ?? "") { maxCostOverride = v; userSuppliedLimits.insert("maxFinancialExpenditureUSD") }
            case "--max-seconds":
                if let v = Double(value() ?? "") { maxSecondsOverride = v; userSuppliedLimits.insert("maxSeconds") }
            case "--allocation-mode":
                if let raw = value()?.trimmingCharacters(in: .whitespacesAndNewlines),
                   let parsed = BudgetAllocationMode(rawValue: raw) {
                    allocationMode = parsed
                }
            case "--resume-run": resumeRunID = value()
            case "--extend-loops": extendLoops = max(1, Int(value() ?? "") ?? extendLoops)
            case "--registered": registered = (value() ?? "").split(separator: ",").map(String.init)
            case "--repair-prompt-out": repairPromptOut = value()
            case "--interactive-recovery": interactiveRecovery = true
            case "--pattern":
                if let raw = value()?.trimmingCharacters(in: .whitespacesAndNewlines),
                   let parsed = OrchestrationPatternKind(rawValue: raw) {
                    selectedPattern = parsed
                }
            case "--diagnose-patterns":
                diagnosePatterns = true
            case "--intent":
                if let raw = value()?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
                   let parsed = TypedExecutionIntent(rawValue: raw) {
                    explicitIntent = parsed
                }
            case "--action":
                if let raw = value()?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
                   let parsed = ExplicitUIExecutionAction(rawValue: raw) {
                    explicitAction = parsed
                }
            case "--json": json = true
            case "--no-think": noThink = true
            default: words.append(args[i])
            }
            i += 1
        }
        if diagnosePatterns {
            let registry = PatternRegistry()
            var lines: [String] = ["PATTERNS REGISTERED: \(OrchestrationPatternKind.allCases.count)"]
            for pat in OrchestrationPatternKind.allCases {
                let g = await registry.template(for: pat)
                let errs = g.validateGraph()
                lines.append("- \(pat.patternCode) (\(pat.rawValue)): \(pat.displayName) · nodes=\(g.nodes.count) · valid=\(errs.isEmpty)")
            }
            print(lines.joined(separator: "\n"))
            return 0
        }
        let request = words.joined(separator: " ")
        guard !request.isEmpty, !model.isEmpty, let baseURL = URL(string: base) else {
            FileHandle.standardError.write(Data("usage: fleet objective --repo <path> --model <id> --base <remote url> [--harness fleet|deepseek] [--intent <review|plan|implement|verify|remediate|optimize|document>] [--action <run|loop_and_execute|continue>] \"<request>\"\n".utf8))
            return args.contains("--help") || args.contains("-h") ? 0 : 2
        }
        // Fail closed before any harness runs: this Mac never serves a workload.
        let enrolledHosts = (try? ConfigStore().load().hosts) ?? []
        guard !ControlPlaneIsolation.isControlPlaneEndpoint(baseURL, hosts: enrolledHosts) else {
            stderr("objective: blocked. --base points at the control-plane Mac, which never runs inference. Use a remote worker or enroll one.")
            return 2
        }
        let client = ChatClient()
        let modelID = model
        let disableThinking = noThink
        let useDeepSeekHarness = harness == "deepseek"
        let runtime: ControlPlaneRuntime?
        let deepseekSessionID: String?
        if useDeepSeekHarness {
            let storage = (try? FleetStorage()) ?? .inMemoryOrFallback()
            let cp = ControlPlaneRuntime(storage: storage)
            let created = await cp.deepseekRuntime.createSession(DeepSeekCreateSessionRequest(projectID: repo))
            _ = try? await cp.deepseekRuntime.startGoal(DeepSeekStartGoalRequest(sessionID: created.sessionID, objective: request))
            _ = await cp.runRecoveryService.registerRunStart(
                projectID: repo,
                runID: created.runID,
                originalPrompt: request,
                deepseekSessionID: created.sessionID
            )
            runtime = cp
            deepseekSessionID = created.sessionID
            stderr("objective: DeepSeek harness session \(created.sessionID) (Wazir-mediated)")
        } else {
            runtime = nil
            deepseekSessionID = nil
        }

        let executor: ObjectiveStageExecutor = { req in
            @Sendable func streamStage(endpoint: URL) async throws -> (text: String, tokens: Int, costUSD: Double) {
                guard !ControlPlaneIsolation.isControlPlaneEndpoint(endpoint, hosts: enrolledHosts) else {
                    throw FleetError("blocked: the resolved endpoint is the control-plane Mac")
                }
                var content = "", reasoning = "", tokens = 0
                for try await event in client.stream(base: endpoint, model: modelID, messages: req.messages,
                                                     maxTokens: req.tokenBudget, temperature: 0.2,
                                                     reasoningEffort: disableThinking ? "none" : nil) {
                    switch event {
                    case .content(let s): content += s
                    case .reasoning(let r): reasoning += r
                    case .usage(let p, let c): tokens = p + c
                    }
                }
                let text = ChatStreamParser.stripThinking(content)
                guard !text.isEmpty else {
                    throw FleetError(reasoning.isEmpty ? "model returned no text" : "model spent its budget on reasoning and returned no answer")
                }
                return (text, tokens, 0.0)
            }

            do {
                if let runtime, let sid = deepseekSessionID {
                    let dsReq = DeepSeekModelRequest(
                        sessionID: sid,
                        taskID: req.stageID,
                        requestedModel: modelID,
                        preferredEndpointURL: baseURL.absoluteString,
                        estimatedTokens: max(256, req.tokenBudget),
                        promptTokens: max(128, req.tokenBudget / 2)
                    )
                    let res = try await runtime.deepseekRuntime.requestModel(dsReq) { _, endpointStr, _, _ in
                        let resolvedURL = URL(string: endpointStr) ?? baseURL
                        return try await streamStage(endpoint: resolvedURL)
                    }
                    stderr("  [\(req.role.rawValue) \(req.stageID) dsh-fence=\(res.fencingToken)] \(res.actualTokens) tok")
                    return .success(.init(text: res.outputText, tokens: res.actualTokens, worker: res.selectedWorkerID, model: res.selectedModel))
                } else {
                    let result = try await streamStage(endpoint: baseURL)
                    stderr("  [\(req.role.rawValue) \(req.stageID)] \(result.tokens) tok")
                    return .success(.init(text: result.text, tokens: result.tokens, worker: baseURL.host ?? "local", model: modelID))
                }
            } catch {
                let message = String(describing: error)
                let lower = message.lowercased()
                if ["connect", "refused", "timed out", "offline", "unreachable", "404", "failed to load model", "no models loaded"].contains(where: lower.contains) {
                    return .workerUnavailable(message)
                }
                return .failed(message)
            }
        }
        let hooks = ObjectiveRunHooks(events: { event in
            switch event {
            case .planned(let tasks, let first, let deterministic):
                stderr("plan (\(deterministic ? "deterministic" : "model")) from #\(first): " + tasks.map(\.title).joined(separator: " | "))
            case .log(let stage, let text): stderr("  \(stage): \(text)")
            case .updated(let r):
                if let it = r.latest, r.outcome != .running {
                    stderr("iteration \(it.number): verifier \(it.verification.verdict.rawValue), critic \(it.criticVerdict?.nextAction.rawValue ?? "INVALID") → \(r.outcome.rawValue)")
                }
            }
        })
        let resolvedIntent = explicitIntent ?? (explicitAction == .LOOP_AND_EXECUTE ? .IMPLEMENT : nil)
        let budget = ExecutionBudget(
            maxIterations: maxIterations,
            maxTokens: maxTokensOverride ?? 80_000,
            maxSeconds: maxSecondsOverride ?? 1_200,
            maxFilesInspected: maxFiles,
            maxFinancialExpenditureUSD: maxCostOverride ?? 25.0,
            allocationMode: allocationMode,
            userSuppliedLimits: Array(userSuppliedLimits)
        )
        let ledger: AuthoritativeBudgetLedger
        if let runtime {
            ledger = await runtime.budgetLedger
        } else {
            ledger = AuthoritativeBudgetLedger()
        }
        let config = ObjectiveRunConfiguration(request: request, requestedPath: repo, registeredProjects: registered,
                                               budget: budget, maxSubtasks: 3,
                                               explicitIntent: resolvedIntent,
                                               explicitUIAction: explicitAction,
                                               selectedPattern: selectedPattern,
                                               budgetLedger: ledger,
                                               budgetAllocationMode: allocationMode)
        stderr("objective: starting preflight for \(repo)")
        let record: ObjectiveRunRecord
        if let resumeID = resumeRunID,
           let paused = await ObjectiveLoopStore.defaultStore.allRuns().first(where: { $0.id.hasPrefix(resumeID) }) {
            stderr("objective: resuming paused run \(paused.id) with +\(extendLoops) loop(s)")
            record = await ObjectiveLoopRunner.resume(
                pausedRecord: paused,
                budgetLedger: ledger,
                additionalUserLoops: extendLoops,
                executor: executor,
                hooks: hooks,
                store: .defaultStore
            )
        } else {
            record = await ObjectiveLoopRunner.run(config, executor: executor, hooks: hooks, store: .defaultStore)
        }
        if let runtime, let sid = deepseekSessionID {
            _ = try? await runtime.deepseekRuntime.checkpointSession(sessionID: sid, label: "objective-\(record.outcome.rawValue)")
            _ = try? await runtime.deepseekRuntime.closeSession(sessionID: sid)
        }
        stderr("objective: run finished (\(record.outcome.rawValue))")
        if json {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            enc.dateEncodingStrategy = .iso8601
            if let data = try? enc.encode(record), let s = String(data: data, encoding: .utf8) { print(s) }
        } else {
            print(report(record))
        }
        if record.outcome != .completed && record.outcome != .cancelled {
            let envelope = record.repositoryEnvelope ?? RepositoryContextEnvelope(
                projectID: record.projectKey,
                repositoryID: record.preflight?.profile?.name ?? record.projectKey,
                canonicalRemote: record.executionContext?.sanitizedGitRemoteIdentity ?? record.projectKey,
                repositoryRoot: record.preflight?.resolvedPath ?? repo,
                workerCheckoutPath: record.preflight?.resolvedPath ?? repo,
                branch: record.preflight?.profile?.branch ?? "main",
                commitSHA: record.preflight?.profile?.commit ?? "HEAD",
                executionID: record.id
            )
            let exhaustedReport = record.exhaustedDiagnosticReport ?? DiagnosticRepairPromptBuilder.buildExhaustedReport(
                executionID: record.id,
                gate: .executionIntegrityGate,
                failureClassification: .workerUnavailable,
                exactFailingModule: record.gateRecoveryCards.last?.failingModule ?? "ObjectiveLoopRunner",
                confirmedEvidence: record.blockers.isEmpty ? [record.reason] : record.blockers,
                unconfirmedHypotheses: [],
                repositoryContext: envelope,
                workerAndModelDetails: record.candidateWorkerIDs,
                attemptHistory: [],
                candidateRanking: [],
                recoveryDecisions: record.recoveryLog,
                lastValidCheckpointID: record.deepseekCheckpointID ?? "none",
                recommendedRemediation: ["Inspect blockers and re-run from checkpoint \(record.deepseekCheckpointID ?? "baseline")"]
            )
            let outPath = repairPromptOut ?? FleetStorage.defaultDirectory
                .appendingPathComponent("repair-prompt-\(record.id.prefix(8)).md").path
            try? FileManager.default.createDirectory(
                at: URL(fileURLWithPath: outPath).deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try? Data(exhaustedReport.codingAgentRepairPrompt.utf8).write(to: URL(fileURLWithPath: outPath), options: .atomic)
            stderr("\n[DIAGNOSTIC REPAIR PROMPT WRITTEN] \(outPath)")
            stderr(exhaustedReport.codingAgentRepairPrompt)
            if interactiveRecovery {
                stderr("Continue recovery or pause? [continue/pause]: ")
                _ = readLine()
            }
        }
        return record.outcome == .completed ? 0 : 1
    }

    static func stderr(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }

    static func report(_ r: ObjectiveRunRecord) -> String {
        var out = ["OUTCOME: \(r.outcome.rawValue)", "REASON: \(r.reason)", "REQUEST: \(r.originalRequest)", "TYPE: \(r.kind.displayName)"]
        if let p = r.preflight {
            out.append("REPOSITORY: \(p.resolvedPath)" + (p.recoveredFrom.map { " (recovered from '\($0)')" } ?? ""))
            if let prof = p.profile {
                out.append("COMMIT: \(prof.branch) @ \(prof.commit) · \(prof.trackedFileCount) tracked files")
                out.append("LANGUAGES: \(prof.languageSummary)")
                out.append("TECHNOLOGIES: \(prof.technologies.joined(separator: ", "))")
            }
            for v in p.violations { out.append("PREFLIGHT GATE: \(v.gate.rawValue) — \(v.detail)") }
        }
        if !r.inspectedFiles.isEmpty {
            out.append("INSPECTED (\(r.inspectedFiles.count) of \(max(r.candidateFileCount, r.inspectedFiles.count))): " + r.inspectedFiles.joined(separator: ", "))
        }
        for it in r.iterations {
            out.append("— iteration \(it.number) [\(it.outcome.rawValue)] \(it.reason)")
            out.append("  verifier: \(it.verification.verdict.rawValue); criteria proven: \(it.verification.criteriaSatisfied.map(\.rawValue).joined(separator: ", "))")
            out.append("  critic: \(it.criticVerdict.map { "\($0.nextAction.rawValue) (objective \($0.objectiveStatus))" } ?? "INVALID — \(it.criticInvalidReason ?? "")")")
            for v in it.verification.violations { out.append("  gate: \(v.gate.rawValue) — \(v.detail)") }
            for f in it.verification.verifiedFindings { out.append("  finding: \(f.fingerprint) \(f.summary)") }
            out.append("  progress: \(it.measurableProgress ? "measurable" : "none") · tokens \(it.metrics.tokensUsed)")
        }
        out.append("BLOCKERS: \(r.blockers.isEmpty ? "none" : r.blockers.joined(separator: "; "))")
        out.append("TOKENS: \(r.tokensUsed)")
        if let d = r.finalDeliverable { out.append("\nDELIVERABLE:\n\(d)") }
        return out.joined(separator: "\n")
    }
}
