import Foundation
import FleetCore

enum RunCommand {
    static func run(_ args: [String]) async -> Int32 {
        guard let subcommand = args.first, !subcommand.hasPrefix("-") else {
            printUsage()
            return args.contains("--help") || args.contains("-h") ? 0 : 2
        }
        let rest = Array(args.dropFirst())
        var projectPath = FileManager.default.currentDirectoryPath
        var runID: String?
        var gateName = "critic"
        var reason = "manual_cli_reset"
        var json = false
        var executeAfterRestart = false
        var workerBaseURL: String?
        var modelID: String?
        var patternRaw: String?

        var i = 0
        while i < rest.count {
            let arg = rest[i]
            switch arg {
            case "--project", "--repo":
                if i + 1 < rest.count { projectPath = rest[i + 1]; i += 1 }
            case "--run-id":
                if i + 1 < rest.count { runID = rest[i + 1]; i += 1 }
            case "--gate":
                if i + 1 < rest.count { gateName = rest[i + 1]; i += 1 }
            case "--reason":
                if i + 1 < rest.count { reason = rest[i + 1]; i += 1 }
            case "--worker", "--base":
                if i + 1 < rest.count { workerBaseURL = rest[i + 1]; i += 1 }
            case "--model":
                if i + 1 < rest.count { modelID = rest[i + 1]; i += 1 }
            case "--pattern":
                if i + 1 < rest.count { patternRaw = rest[i + 1]; i += 1 }
            case "--execute":
                executeAfterRestart = true
            case "--current", "--failed-gate":
                break
            case "--json":
                json = true
            case "--help", "-h":
                printUsage()
                return 0
            default:
                break
            }
            i += 1
        }

        let storage = (try? FleetStorage()) ?? .inMemoryOrFallback()
        let runtime = ControlPlaneRuntime(storage: storage)
        let store = ObjectiveLoopStore.defaultStore

        let resolvedProject = URL(fileURLWithPath: projectPath).standardizedFileURL.path
        let allRuns = await store.allRuns().filter {
            $0.projectKey == resolvedProject
                || $0.executionContext?.canonicalRepositoryPath == resolvedProject
        }
        let targetRecord: ObjectiveRunRecord? = {
            if let runID {
                return allRuns.first { $0.id == runID } ?? allRuns.first
            }
            return allRuns.first
        }()

        switch subcommand {
        case "status":
            let snapshot = await runtime.runRecoveryService.status(forProject: resolvedProject)
            let effectiveState: String = {
                if let rec = targetRecord {
                    return "\(rec.outcome.rawValue) (recovery=\(snapshot.state.rawValue))"
                }
                return snapshot.state.rawValue
            }()
            if json {
                let payload: [String: Any] = [
                    "projectID": resolvedProject,
                    "runID": targetRecord?.id ?? snapshot.lineage.runID,
                    "rootRunID": targetRecord?.lineage?.rootRunID ?? snapshot.lineage.rootRunID,
                    "executionGeneration": targetRecord?.lineage?.executionGeneration ?? snapshot.lineage.executionGeneration,
                    "state": effectiveState,
                    "recoveryState": snapshot.state.rawValue,
                    "originalPrompt": targetRecord?.originalRequest ?? snapshot.originalPrompt,
                    "archivedAttemptsCount": snapshot.archivedAttemptsCount,
                    "latestResetReportID": snapshot.latestResetReportID ?? ""
                ]
                printJSON(payload)
            } else {
                print("Run Status [\(resolvedProject)]")
                print("  run_id: \(targetRecord?.id ?? snapshot.lineage.runID)")
                print("  generation: \(targetRecord?.lineage?.executionGeneration ?? snapshot.lineage.executionGeneration)")
                print("  state: \(effectiveState)")
                print("  archived_attempts: \(snapshot.archivedAttemptsCount)")
            }
            return 0

        case "retry":
            guard let rec = targetRecord else {
                FileHandle.standardError.write(Data("error: no run found for project \(resolvedProject)\n".utf8))
                return 1
            }
            let gate = ExecutionGateKind(rawValue: gateName) ?? .critic
            let req = RetryFailedGateRequest(
                projectID: resolvedProject,
                runID: runID ?? rec.id,
                gate: gate,
                validatedUpstreamOutputs: [.planner: rec.executionContext?.executionContextHash ?? "validated-upstream"],
                replacementWorkerID: workerBaseURL
            )
            do {
                let outcome = try await runtime.runRecoveryService.executeRetryFailedGate(req)
                if json {
                    printEncodedJSON(outcome)
                } else {
                    print("Retried gate '\(outcome.gate.rawValue)' for run \(outcome.executionID) (attempt \(outcome.attemptID))")
                }
                return 0
            } catch {
                FileHandle.standardError.write(Data("error: retry failed: \(error)\n".utf8))
                return 1
            }

        case "resume":
            guard let rec = targetRecord else {
                FileHandle.standardError.write(Data("error: no run found for project \(resolvedProject)\n".utf8))
                return 1
            }
            let req = ResumeRunRequest(
                projectID: resolvedProject,
                runID: runID ?? rec.id,
                checkpointID: rec.deepseekCheckpointID ?? "latest-checkpoint"
            )
            do {
                let outcome = try await runtime.runRecoveryService.executeResumeRun(req)
                if json {
                    printEncodedJSON(outcome)
                } else {
                    print("Resumed run \(outcome.runID) from checkpoint \(outcome.resumedFromCheckpointID ?? "none")")
                }
                return 0
            } catch {
                FileHandle.standardError.write(Data("error: resume failed: \(error)\n".utf8))
                return 1
            }

        case "reset":
            let resetReq = buildResetRequest(
                projectPath: resolvedProject,
                runID: runID ?? targetRecord?.id,
                record: targetRecord,
                reason: reason
            )
            let outcome = await runtime.runRecoveryService.executeResetRun(resetReq)
            if var rec = targetRecord {
                rec.outcome = .preparing
                rec.isActive = false
                rec.lineage = outcome.lineage
                rec.resetDiagnosticReport = outcome.report
                rec.reason = "Reset to READY (\(outcome.report.reportID))"
                await store.save(rec)
            }
            if json {
                printEncodedJSON(outcome)
            } else {
                print("Reset complete -> \(outcome.finalState.rawValue)")
                print("  previous_run_id: \(outcome.lineage.previousRunID ?? "none")")
                print("  next_run_id: \(outcome.lineage.runID) (gen \(outcome.lineage.executionGeneration))")
                print("  original_prompt: \(outcome.restoredOriginalPrompt)")
                print("  report_id: \(outcome.report.reportID)")
            }
            return outcome.succeeded ? 0 : 1

        case "restart":
            let resetReq = buildResetRequest(
                projectPath: resolvedProject,
                runID: runID ?? targetRecord?.id,
                record: targetRecord,
                reason: reason
            )
            let restartOutcome = await runtime.runRecoveryService.executeRestartRun(resetReq)
            if !executeAfterRestart {
                if json {
                    printEncodedJSON(restartOutcome)
                } else {
                    print("Restart prepared -> \(restartOutcome.newRunState.rawValue)")
                    print("  new_run_id: \(restartOutcome.newLineage.runID) (gen \(restartOutcome.newLineage.executionGeneration))")
                    print("  start_loop: \(restartOutcome.startLoopNumber)")
                    print("  prompt: \(restartOutcome.promptToExecute)")
                }
                return restartOutcome.preflightPassed ? 0 : 1
            }

            guard restartOutcome.preflightPassed else {
                if json {
                    printEncodedJSON(restartOutcome)
                } else {
                    FileHandle.standardError.write(Data("error: restart blocked by preflight: \(restartOutcome.preflightMessage)\n".utf8))
                }
                return 1
            }

            // Execute clean restarted attempt against remote worker using preserved original prompt
            let enrolledHosts = (try? ConfigStore().load().hosts) ?? []
            let fallbackRemoteBase: String? = {
                for host in enrolledHosts where !host.isLocal {
                    guard let rt = host.enabledRuntimes.first else { continue }
                    if let explicit = rt.baseURL, !explicit.isEmpty { return explicit }
                    if let addr = host.candidateAddresses.first { return "http://\(addr):\(rt.port)" }
                }
                return nil
            }()
            guard let resolvedBase = workerBaseURL ?? fallbackRemoteBase, !resolvedBase.isEmpty else {
                FileHandle.standardError.write(Data("error: no remote worker URL provided (--worker <url>) and no remote host configured in hosts.json.\n".utf8))
                return 2
            }
            let resolvedModel = modelID ?? "qwen3.6:35b-a3b-q8_0"
            guard let baseURL = URL(string: resolvedBase) else {
                FileHandle.standardError.write(Data("error: invalid worker URL \(resolvedBase)\n".utf8))
                return 2
            }
            guard !ControlPlaneIsolation.isControlPlaneEndpoint(baseURL, hosts: enrolledHosts) else {
                FileHandle.standardError.write(Data("error: blocked. --worker points at the control-plane Mac, which never runs inference.\n".utf8))
                return 2
            }
            let client = ChatClient()
            let selectedPattern = patternRaw.flatMap(OrchestrationPatternKind.init(rawValue:)) ?? targetRecord?.selectedPattern ?? .fleetCanonical
            let createdSession = await runtime.deepseekRuntime.createSession(
                DeepSeekCreateSessionRequest(
                    sessionID: "ds-\(restartOutcome.newLineage.runID)",
                    projectID: resolvedProject,
                    runID: restartOutcome.newLineage.runID
                )
            )
            _ = try? await runtime.deepseekRuntime.startGoal(
                DeepSeekStartGoalRequest(sessionID: createdSession.sessionID, objective: restartOutcome.promptToExecute)
            )
            let executor: ObjectiveStageExecutor = { req in
                do {
                    let dsReq = DeepSeekModelRequest(
                        sessionID: createdSession.sessionID,
                        taskID: req.stageID,
                        requestedModel: resolvedModel,
                        preferredEndpointURL: baseURL.absoluteString,
                        estimatedTokens: max(256, req.tokenBudget),
                        promptTokens: max(128, req.tokenBudget / 2)
                    )
                    let res = try await runtime.deepseekRuntime.requestModel(dsReq) { _, endpointStr, _, _ in
                        let resolvedURL = URL(string: endpointStr) ?? baseURL
                        var content = "", reasoning = "", tokens = 0
                        for try await event in client.stream(base: resolvedURL, model: resolvedModel, messages: req.messages,
                                                             maxTokens: req.tokenBudget, temperature: 0.2, reasoningEffort: "none") {
                            switch event {
                            case .content(let s): content += s
                            case .reasoning(let r): reasoning += r
                            case .usage(let p, let c): tokens = p + c
                            }
                        }
                        let text = ChatStreamParser.stripThinking(content)
                        guard !text.isEmpty else {
                            throw FleetError(reasoning.isEmpty ? "model returned no text" : "model spent budget on reasoning")
                        }
                        return (text, tokens, 0.0)
                    }
                    return .success(.init(text: res.outputText, tokens: res.actualTokens, worker: res.selectedWorkerID, model: res.selectedModel))
                } catch {
                    let msg = String(describing: error)
                    let lower = msg.lowercased()
                    if ["connect", "refused", "timed out", "offline", "unreachable", "404"].contains(where: lower.contains) {
                        return .workerUnavailable(msg)
                    }
                    return .failed(msg)
                }
            }
            let config = ObjectiveRunConfiguration(
                request: restartOutcome.promptToExecute,
                requestedPath: resolvedProject,
                registeredProjects: [resolvedProject],
                budget: ExecutionBudget(maxIterations: 3, maxFilesInspected: 24, provenance: .systemDefault),
                maxSubtasks: 2,
                explicitUIAction: .RESTART_RUN,
                selectedPattern: selectedPattern
            )
            var restartedRecord = await ObjectiveLoopRunner.run(config, executor: executor, store: store)
            restartedRecord.lineage = restartOutcome.newLineage
            restartedRecord.resetDiagnosticReport = restartOutcome.resetOutcome.report
            restartedRecord.deepseekSessionID = createdSession.sessionID
            await store.save(restartedRecord)
            _ = try? await runtime.deepseekRuntime.closeSession(sessionID: createdSession.sessionID)

            if json {
                struct RestartExecuteEnvelope: Codable {
                    var restart: RunRestartOutcome
                    var executedOutcome: String
                    var executedIterations: Int
                    var executedTokens: Int
                }
                printEncodedJSON(RestartExecuteEnvelope(
                    restart: restartOutcome,
                    executedOutcome: restartedRecord.outcome.rawValue,
                    executedIterations: restartedRecord.iterations.count,
                    executedTokens: restartedRecord.tokensUsed
                ))
            } else {
                print("Restarted & Executed -> \(restartedRecord.outcome.rawValue) (gen \(restartOutcome.newLineage.executionGeneration), iterations=\(restartedRecord.iterations.count))")
            }
            return 0

        default:
            printUsage()
            return 2
        }
    }

    private static func buildResetRequest(
        projectPath: String,
        runID: String?,
        record: ObjectiveRunRecord?,
        reason: String
    ) -> RunResetRequest {
        let prevState: RunExecutionLifecycleState = {
            guard let rec = record else { return .failed }
            switch rec.outcome {
            case .running, .continuing, .preparing: return .running
            case .completed: return .completed
            case .cancelled: return .cancelled
            case .blocked, .awaitingUser: return .blocked
            case .stagnated: return .stalled
            default: return .failed
            }
        }()
        return RunResetRequest(
            projectID: projectPath,
            projectName: URL(fileURLWithPath: projectPath).lastPathComponent,
            repositoryID: URL(fileURLWithPath: projectPath).lastPathComponent,
            repositoryPath: projectPath,
            runID: runID,
            deepseekSessionID: record?.deepseekSessionID,
            previousState: prevState,
            failedStage: record?.outcome == .completed ? nil : "verifier",
            originalPrompt: record?.originalRequest ?? "Manual run reset",
            orchestrationPattern: record?.selectedPattern.rawValue ?? "fleetCanonical",
            operatingMode: record?.effectiveIntent.rawValue ?? "EXECUTE",
            initiator: "fleet_cli",
            reason: reason,
            activeRunRecord: record,
            cumulativeTokens: record?.tokensUsed ?? 0,
            cumulativeCostUSD: 0.0
        )
    }

    private static func printEncodedJSON<T: Encodable>(_ value: T) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(value), let text = String(data: data, encoding: .utf8) {
            print(text)
        }
    }

    private static func printJSON(_ dict: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]),
           let text = String(data: data, encoding: .utf8) {
            print(text)
        }
    }

    private static func printUsage() {
        FileHandle.standardError.write(Data("""
        usage: fleet run <status|retry|resume|reset|restart> [options]
          fleet run status [--project <path>] [--json]
          fleet run retry --failed-gate [--gate <critic|verifier|synthesizer|worker|planner>] [--run-id <id>] [--project <path>] [--json]
          fleet run resume [--run-id <id>] [--project <path>] [--json]
          fleet run reset [--current] [--run-id <id>] [--project <path>] [--reason <text>] [--json]
          fleet run restart [--current] [--run-id <id>] [--project <path>] [--reason <text>] [--execute --worker <url> --model <id>] [--json]
        \n
        """.utf8))
    }
}
