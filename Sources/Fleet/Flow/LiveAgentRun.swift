import FleetCore
import Foundation
import Observation

/// A candidate machine or cloud service shown in standby grey before the orchestrator chooses.
struct PotentialMachineBox: Equatable, Sendable {
    var id: String
    var name: String
    var modelLabel: String
    var memoryLabel: String
    var memoryFraction: Double?
    var gpuLabel: String
    var spendLabel: String
    var forkedSubagents: Int = 0
}

/// A chat-capable model on an online machine or frontier cloud CLI.
struct FleetWorker: Equatable, Hashable, Sendable {
    var model: String
    var host: String
    var kind: RuntimeKind
    var base: URL
    var isLoaded: Bool
    var sizeBytes: Int64? = nil
    var cloudProviderID: String? = nil
    var cloudExecutablePath: String? = nil
    var isCloud: Bool { cloudProviderID != nil }
    var label: String { isCloud ? "\(model) @ \(host)" : "\(model) @ \(host) (\(kind.displayName))" }
}

/// Shared surface of the simulated and live agent runs, so the Flow page can show either.
@MainActor
protocol AgentRunModel: AnyObject {
    var graph: FlowGraph { get }
    var time: Double { get }
    var isRunning: Bool { get }
    var totalTokens: Int { get }
    var retries: Int { get }
    var executionPattern: FlowExecutionPattern { get set }
    var maxLoopIterations: Int { get set }
    var currentLoopIteration: Int { get }
    var canExitLoopEarly: Bool { get }
    var progressQuantification: TaskProgressQuantification { get }
    func requestLoopExit()
    func agent(_ id: String?) -> AgentSimulation.Agent?
    func stop()
}

extension AgentSimulation: AgentRunModel {}

/// Real planner → parallel workers → synthesizer → critic run. Every agent is a streamed
/// chat completion against a model on the fleet; a failed agent fails over once to a model
/// on a different machine.
@MainActor
@Observable
final class LiveAgentRun: AgentRunModel {
    typealias Agent = AgentSimulation.Agent

    enum Stage: Equatable { case idle, planning, review, running, finished }

    private(set) var agents: [Agent] = []
    private(set) var isRunning = false
    private(set) var stage: Stage = .idle
    /// When on, the run pauses after planning so the plan can be inspected and reassigned.
    var reviewPlan = false
    var executionPattern: FlowExecutionPattern = .parallelFanOut
    var selectedPattern: OrchestrationPatternKind = .fleetCanonical
    var maxLoopIterations: Int = 3
    var budgetAllocationMode: BudgetAllocationMode = .adaptive
    var budgetLedger: AuthoritativeBudgetLedger?
    var budgetLearningOptimizer: BudgetLearningOptimizer?
    private(set) var lastBudgetFeasibility: BudgetFeasibilityReport?
    private(set) var currentLoopIteration: Int = 1
    private(set) var loopExitRequested: Bool = false
    private(set) var isResultAccepted: Bool = false
    private var approval: CheckedContinuation<Bool, Never>?
    private(set) var finalAnswer: String?
    private(set) var problem: String?
    /// Authoritative orchestration phase; a run is complete only after execution and verification.
    private(set) var phases = OrchestrationPhaseMachine()
    private(set) var repository: RepositoryContextSnapshot?
    private(set) var activeExecutionContext: ProjectExecutionContext?
    private(set) var canonicalExecutionContext: ExecutionContext?
    private(set) var latestDiagnosticReport: ExecutionDiagnosticReport?
    var diagnosticEngine: ExecutionDiagnosticReportEngine?
    var telemetryEngine: MasterTelemetrySpoolEngine?
    private(set) var authoritativeState = AuthoritativeWorkflowRunState(projectId: "default", runId: "idle")
    private(set) var separatedArtifacts = SeparatedRunArtifacts()
    private(set) var configurationProvenance: ConfigurationProvenanceReport?
    private(set) var buildIdentity: RunningApplicationBuildVerifier?
    private var eventSequenceByNode: [String: Int] = [:]
    /// Authoritative objective-loop state shown in the Objective Progress panel.
    private(set) var objectiveRecord: ObjectiveRunRecord?
    var registeredProjects: [String] = []
    var objectiveStore: ObjectiveLoopStore?
    private var workerPool: [FleetWorker] = []
    private var workerRotation: [FleetWorker] = []
    private var stageWorkers: [String: FleetWorker] = [:]
    /// Accepting is only possible for a verified, completed objective.
    var canAcceptResult: Bool { objectiveRecord?.outcome == .completed && !isRunning }
    private(set) var projectPath: String = FileManager.default.currentDirectoryPath
    private(set) var workflowID: UUID?
    var timeoutConfig = ProviderTimeoutConfiguration()
    private(set) var runVerificationStatus: RunExecutionVerificationStatus = .verificationPending
    let recoverySupervisor = RecoverySupervisor()

    // Authoritative Manual Run Reset & Clean Restart lineage and UI state
    private(set) var resetState: RunExecutionLifecycleState = .ready
    private(set) var resetStepAcknowledgements: [ResetStepAcknowledgement] = []
    private(set) var lastResetTimestampUTC: String?
    private(set) var lastResetReport: ResetDiagnosticReport?
    private(set) var archivedAttempts: [ArchivedExecutionAttemptRecord] = []
    private(set) var executionGeneration: Int = 1
    private(set) var currentRunID: String = UUID().uuidString
    private(set) var previousRunID: String?
    private(set) var rootRunID: String = UUID().uuidString
    let learningLedger = SeparatedProviderLearningLedger()
    let healthRegistry = AuthoritativeResourceHealthRegistry()
    let circuitBreakers = ScopedCircuitBreakerRegistry()
    let migrationCoordinator = StageTaskMigrationCoordinator()
    var watchdogPolicy = WatchdogRecoveryPolicy()
    /// Rejected claims and measured worker quality, persisted across runs and app launches.
    let claimLedger = ClaimCorrectionLedger(fileURL: ClaimCorrectionLedger.defaultFileURL)
    /// Deterministic verification summary for the last run, shown in the Inspector.
    private(set) var evidenceSummary: String?
    var pinnedGitContext: PinnedExecutionGitContext?
    private(set) var fallbackCount: Int = 0
    private(set) var explicitIntent: TypedExecutionIntent?
    private(set) var explicitUIAction: ExplicitUIExecutionAction?
    private(set) var remediationTasks: [StructuredRemediationTask] = []
    private(set) var originalReviewPromptProvenance: OriginalReviewPromptProvenance?
    var isHostOnlineProvider: ((String) -> Bool)?
    /// Shared resource gate: atomic reservations + real outcome recording (Resources page / Learning).
    var resourceGate: ResourceExecutionGate?
    private var startDate: Date?
    private var endTime: Double?
    private var runTask: Task<Void, Never>?
    private let client = ChatClient()

    var time: Double {
        guard let startDate else { return 0 }
        return endTime ?? Date().timeIntervalSince(startDate)
    }
    var canExitLoopEarly: Bool {
        isRunning && executionPattern == .loopAndExit && !loopExitRequested
    }

    func requestLoopExit() {
        loopExitRequested = true
        log("critic", "early loop exit requested by operator")
    }

    func acceptResult() {
        guard canAcceptResult else {
            log("result", "acceptance refused: the objective is not verified complete")
            return
        }
        isResultAccepted = true
        log("result", "result accepted by operator")
    }

    var graph: FlowGraph {
        let loops: [FlowFeedbackLoopEdge] = if executionPattern == .loopAndExit, agent("synth") != nil, agent("critic") != nil {
            [FlowFeedbackLoopEdge(fromID: "critic", toID: "synth", iteration: currentLoopIteration, maxIterations: maxLoopIterations, isActive: isRunning && !loopExitRequested)]
        } else {
            []
        }
        let rec = objectiveRecord
        let patLabel = rec.map { "\($0.selectedPattern.patternCode): \($0.selectedPattern.displayName)" }
            ?? "Pattern 00: Fleet Canonical Execution"
        let wzSummary = WazirCanvasSupervisorSummary(
            statusLabel: isRunning ? "Authorizing" : (rec?.outcome.rawValue.uppercased() ?? "Ready"),
            version: "0.5.0",
            selectedPattern: patLabel,
            iterationLabel: "\(currentLoopIteration)/\(maxLoopIterations)",
            routingPolicy: "Adaptive (Control-Plane-Only)",
            budgetLabel: rec?.budgetSnapshotSummary ?? "tokens 0/80000",
            decisionSummary: rec?.wazirRoutingDecision ?? "Awaiting role authorization",
            contractHash: rec?.deepseekContractHash ?? "pending"
        )
        let dsSummary = DeepSeekCanvasContainerSummary(
            statusLabel: isRunning ? "Executing" : (rec?.outcome.rawValue.uppercased() ?? "Ready"),
            runtimeVersion: "0.1.6-alpha.2",
            contractAckSummary: rec?.deepseekContractAckSummary ?? "Contract v2.1",
            adapterIdentity: "DeepSeekHarnessRuntimeAdapter",
            delegatedStagesCount: agents.filter { !$0.node.id.hasPrefix("standby-") }.count,
            recoveryStatus: (rec?.recoveryAttempts ?? 0) > 0 ? "Recovered (\(rec?.recoveryAttempts ?? 0))" : "Healthy"
        )
        return FlowGraph(nodes: agents.map(\.node), sourceLabel: "Prompt",
                         sourceSubtitle: agent("planner")?.worker?.label ?? "Unassigned",
                         sourceActiveAt: stage == .idle ? nil : 0, isActive: isRunning && stage != .review,
                         feedbackLoops: loops,
                         wazirSupervisor: wzSummary,
                         deepseekContainer: dsSummary)
    }

    /// Before a run: shows the planner block on the chosen machine AND all potential
    /// fleet machines in standby grey until the orchestrator/planner selects them.
    func preview(planner: FleetWorker?, potentialMachines: [PotentialMachineBox] = []) {
        guard !isRunning else { return }
        agents = []
        stage = .idle
        finalAnswer = nil
        problem = nil
        isResultAccepted = false
        startDate = nil
        endTime = nil
        if let planner {
            addAgent(id: "planner", title: "Planner", wave: 0, deps: [],
                     task: "Break the prompt into parallel subtasks", worker: planner)
            agents[0].node.status = .chosen
            agents[0].node.appearedAt = nil
            agents[0].node.machineID = planner.host
            agents[0].node.forkedSubagents = 1
        }
        for m in potentialMachines {
            let pid = "standby-\(m.id)"
            var node = FlowNode(
                id: pid,
                title: m.name,
                subtitle: m.modelLabel,
                wave: 1,
                deps: planner != nil ? ["planner"] : [],
                status: .potential,
                progress: nil,
                detail: "Awaiting orchestrator",
                appearedAt: nil,
                machineID: m.id,
                memoryLabel: m.memoryLabel,
                memoryFraction: m.memoryFraction,
                gpuLabel: m.gpuLabel,
                tokenLabel: "0 tok",
                spendLabel: m.spendLabel,
                forkedSubagents: m.id == planner?.host ? 1 : 0
            )
            node.appearedAt = nil
            agents.append(Agent(node: node, task: "Standby candidate machine", duration: 0, tokenRate: 0))
        }
    }

    /// Moves a block that hasn't started yet to another model.
    func reassign(_ id: String, to worker: FleetWorker) {
        update(id) {
            guard $0.node.status == .queued else { return }
            $0.worker = worker
            $0.node.subtitle = worker.label
            if stage != .idle { $0.log.append(stamp("assigned to \(worker.label)")) }
        }
    }

    func canReassign(_ id: String?) -> Bool {
        guard let a = agent(id), id != "result" else { return false }
        return a.node.status == .queued
    }

    /// Releases the run after the plan review.
    func approve() {
        approval?.resume(returning: true)
        approval = nil
    }
    var totalTokens: Int { agents.reduce(0) { $0 + $1.tokens } }
    var retries: Int { agents.reduce(0) { $0 + $1.attempt - 1 } }
    func agent(_ id: String?) -> Agent? { agents.first { $0.node.id == id } }

    var progressQuantification: TaskProgressQuantification {
        let activeAgents = agents.filter { !$0.node.id.hasPrefix("standby-") && $0.node.id != "result" }
        if (phases.phase == .completed || (stage == .finished && objectiveRecord?.outcome == .completed)) && !activeAgents.isEmpty {
            return TaskProgressQuantification(
                fractionComplete: 1.0,
                elapsedSeconds: time,
                remainingSeconds: 0,
                confidence: .measured
            )
        }
        if stage == .finished && !activeAgents.isEmpty {
            let succeeded = activeAgents.filter { $0.node.status.isTerminalSuccess }.count
            let frac = min(0.95, Double(succeeded) / Double(activeAgents.count))
            return TaskProgressQuantification(
                fractionComplete: frac,
                elapsedSeconds: time,
                remainingSeconds: 0,
                confidence: .measured
            )
        }
        if phases.phase == .planning || phases.phase == .validating || phases.phase == .replanning {
            return TaskProgressQuantification(
                percentComplete: 0,
                remainingMinutes: 1,
                elapsedSeconds: time,
                confidence: .estimated
            )
        }
        let inputs = activeAgents.map { a in
            let expected: Double = switch a.node.id {
            case "planner": 45.0
            case "synth": 75.0
            case "critic": 60.0
            default: 90.0
            }
            return DAGNodeProgressInput(
                id: a.node.id,
                wave: a.node.wave,
                isTerminal: a.node.status.isTerminal,
                isActive: a.node.status.isActive,
                progress: a.node.progress,
                elapsedSeconds: a.node.startedAt.map { max(0, time - $0) } ?? 0,
                expectedDurationSeconds: expected
            )
        }
        return RunningFunctionProgressQuantifier.quantifyDAG(nodes: inputs)
    }

    var subagentCountsByHost: [String: Int] {
        var counts: [String: Int] = [:]
        for a in agents where a.node.id != "result" && !a.node.id.hasPrefix("standby-") {
            let host = a.worker?.host ?? a.node.machineID
            let lower = host.lowercased()
            if !host.isEmpty && !lower.contains("macbook") {
                counts[host, default: 0] += 1
            }
        }
        return counts
    }

    private func refreshForkedSubagentCounts() {
        let counts = subagentCountsByHost
        for i in agents.indices {
            let host = agents[i].worker?.host ?? agents[i].node.machineID
            agents[i].node.machineID = host
            agents[i].node.forkedSubagents = counts[host] ?? 0
        }
    }

    func start(prompt: String, planner: FleetWorker, workers: [FleetWorker],
               projectPath: String = FileManager.default.currentDirectoryPath,
               executionContext: ExecutionContext? = nil,
               explicitIntent: TypedExecutionIntent? = nil,
               explicitUIAction: ExplicitUIExecutionAction? = nil,
               remediationTasks: [StructuredRemediationTask] = [],
               originalReviewPromptProvenance: OriginalReviewPromptProvenance? = nil) {
        stop()
        agents = []
        finalAnswer = nil
        problem = nil
        phases = OrchestrationPhaseMachine()
        repository = nil
        objectiveRecord = nil
        latestDiagnosticReport = nil
        endTime = nil
        currentLoopIteration = 1
        fallbackCount = 0
        loopExitRequested = false
        isResultAccepted = false
        self.explicitIntent = explicitIntent
        self.explicitUIAction = explicitUIAction
        self.remediationTasks = remediationTasks
        self.originalReviewPromptProvenance = originalReviewPromptProvenance
        let resolvedContext: ExecutionContext?
        if let executionContext {
            resolvedContext = executionContext
            self.projectPath = executionContext.canonicalRepositoryPath
        } else if let identity = try? CanonicalProjectResolver.resolve(path: projectPath) {
            resolvedContext = ExecutionContext(identity: identity, originalObjective: prompt)
            self.projectPath = identity.canonicalRepositoryPath
        } else {
            resolvedContext = nil
            self.projectPath = projectPath
        }
        self.canonicalExecutionContext = resolvedContext
        let runUUID = UUID(uuidString: resolvedContext?.executionID ?? "") ?? UUID()
        self.workflowID = runUUID
        self.eventSequenceByNode = [:]
        self.separatedArtifacts = SeparatedRunArtifacts()
        self.authoritativeState = AuthoritativeWorkflowRunState(
            projectId: URL(fileURLWithPath: projectPath).lastPathComponent,
            runId: runUUID.uuidString
        )
        evidenceSummary = nil
        startDate = Date()
        isRunning = true
        stage = .planning
        runTask = Task { [weak self] in
            await self?.run(goal: prompt, planner: planner, workers: workers)
            self?.finish()
        }
    }

    func stop() {
        approval?.resume(returning: false)
        approval = nil
        runTask?.cancel()
        runTask = nil
        if isRunning {
            if !phases.phase.isTerminal { try? phases.transition(to: .cancelled) }
            finish()
        }
    }

    private func finish() {
        guard isRunning else { return }
        isRunning = false
        stage = .finished
        endTime = startDate.map { Date().timeIntervalSince($0) }
        for i in agents.indices where agents[i].node.status == .queued || agents[i].node.status.isActive {
            agents[i].node.status = .skipped
            agents[i].log.append(stamp("stopped"))
        }
    }

    // MARK: Pipeline

    private func run(goal: String, planner lead: FleetWorker, workers pool: [FleetWorker]) async {
        let workers = pool.isEmpty ? [lead] : pool
        workerPool = workers
        let critic = Self.selectBestCritic(from: workers, planner: lead)
        let synthesizer = Self.selectBestSynthesizer(from: workers, planner: lead)
        stageWorkers = ["synth": synthesizer, "critic": critic]
        let others = workers.filter { $0 != lead }
        workerRotation = others.isEmpty ? [lead] : others

        addAgent(id: "planner", title: "Planner", wave: 0, deps: [], task: "Preflight, objective contract and plan", worker: lead)
        log("planner", "preflight: resolving and verifying the target repository")
        refreshForkedSubagentCounts()

        let budget = ExecutionBudget(
            maxIterations: max(1, maxLoopIterations),
            allocationMode: budgetAllocationMode,
            userSuppliedLimits: budgetAllocationMode == .manual ? ["maxIterations"] : []
        )
        let eligiblePool = workers.filter { w in
            let lowerHost = w.host.lowercased()
            return !(lowerHost.contains("macbook") && w.cloudExecutablePath == nil)
        }
        let workerDescriptors = eligiblePool.map { w in
            WorkerCapabilityDescriptor.classify(
                hostID: w.host,
                providerKind: w.cloudProviderID ?? w.kind.rawValue,
                modelID: w.model,
                hasLocalCLIExecutable: w.cloudExecutablePath != nil,
                synchronizedRepoPath: w.cloudExecutablePath != nil ? projectPath : nil,
                synchronizedCommitSHA: canonicalExecutionContext?.commitSHA,
                deepSeekAdapterEnabled: true
            )
        }
        let config = ObjectiveRunConfiguration(
            request: goal,
            requestedPath: projectPath,
            registeredProjects: registeredProjects,
            expectedProjectUUID: canonicalExecutionContext?.projectUUID,
            expectedProjectID: canonicalExecutionContext?.projectID,
            expectedProjectName: canonicalExecutionContext?.projectName,
            expectedRepositoryPath: canonicalExecutionContext?.canonicalRepositoryPath ?? projectPath,
            expectedBranch: canonicalExecutionContext?.branchName,
            executionContext: canonicalExecutionContext,
            assignedWorkers: workerDescriptors,
            budget: budget,
            maxSubtasks: min(5, max(3, workers.count)),
            sequentialWorkers: executionPattern == .sequentialChain,
            explicitIntent: explicitIntent,
            explicitUIAction: explicitUIAction,
            remediationTasks: remediationTasks,
            selectedPattern: selectedPattern,
            budgetLedger: budgetLedger,
            budgetAllocationMode: budgetAllocationMode
        )
        let wantsReview = reviewPlan
        let onEvent: @Sendable (ObjectiveRunEvent) async -> Void = { [weak self] event in
            await self?.handle(event)
        }
        var approve: (@Sendable ([AgentPrompts.Subtask]) async -> Bool)?
        if wantsReview {
            approve = { [weak self] _ in
                guard let self else { return false }
                return await self.awaitPlanApproval()
            }
        }
        let observe: @Sendable (ObjectiveContract) async -> (modifiedFiles: [String], tools: [ToolExecutionEvidence]) = { contract in
            await LiveAgentRun.observeWorkingTree(contract)
        }
        let shouldStop: @Sendable () async -> Bool = { [weak self] in
            guard let self else { return true }
            return await self.isStopRequested
        }
        let executor: ObjectiveStageExecutor = { [weak self] request in
            guard let self else { return .cancelled }
            return await self.runStage(request)
        }
        let hooks = ObjectiveRunHooks(events: onEvent, approvePlan: approve, collectExecutionEvidence: observe, shouldStop: shouldStop)
        let record = await ObjectiveLoopRunner.run(config, executor: executor, hooks: hooks, store: objectiveStore)
        guard !Task.isCancelled else { return }
        applyFinal(record)
    }

    // MARK: Objective loop bridge

    private var isStopRequested: Bool { Task.isCancelled || loopExitRequested || !isRunning }

    private func awaitPlanApproval() async -> Bool {
        stage = .review
        log("planner", "waiting for you to review the plan")
        let go = await withCheckedContinuation { approval = $0 }
        if go { log("planner", "plan approved") }
        stage = .running
        return go && !Task.isCancelled
    }

    private func handle(_ event: ObjectiveRunEvent) {
        switch event {
        case .log(let stageID, let text):
            if agent(stageID) != nil {
                log(stageID, text)
            } else if agent("result") != nil && agent("planner")?.node.status.isTerminalSuccess == true {
                log("result", "\(stageID): \(text)")
            } else {
                log("planner", "\(stageID): \(text)")
            }
        case .planned(let subtasks, let firstIndex, let deterministic):
            if firstIndex == 0 {
                advance(.validating)
                advance(.scheduling)
                update("planner") {
                    if deterministic {
                        $0.node.status = .done
                        $0.node.progress = 1
                        $0.node.finishedAt = time
                        $0.node.detail = "Fleet read the source; \(subtasks.count) review batches"
                        $0.output = subtasks.map { "• \($0.title): \($0.task)" }.joined(separator: "\n")
                    }
                }
            }
            let sequential = executionPattern == .sequentialChain
            for (offset, s) in subtasks.enumerated() {
                let i = firstIndex + offset
                let id = "w\(i)"
                guard agent(id) == nil else { continue }
                let deps = (sequential && i > 0) ? ["w\(i - 1)"] : ["planner"]
                let title = executionPattern == .competingModels ? "Candidate \(i + 1)" : s.title
                addAgent(id: id, title: title, wave: sequential ? 1 + i : 1, deps: deps, task: s.task,
                         worker: workerRotation[i % max(1, workerRotation.count)])
            }
            let workerIDs = agents.map(\.node.id).filter { $0.hasPrefix("w") && Int($0.dropFirst()) != nil }
            let synthWave = sequential ? 1 + workerIDs.count : 2
            if agent("synth") == nil {
                addAgent(id: "synth", title: executionPattern == .competingModels ? "Comparator" : "Synthesizer",
                         wave: synthWave, deps: workerIDs, task: "Merge the findings into a deliverable", worker: stageWorkers["synth"])
                addAgent(id: "critic", title: executionPattern == .competingModels ? "Adjudicator" : "Critic",
                         wave: synthWave + 1, deps: ["synth"], task: "Typed verdict against the original objective", worker: stageWorkers["critic"])
                addAgent(id: "result", title: "Result", wave: synthWave + 2, deps: ["critic"], task: "Verified deliverable", worker: nil)
            } else {
                update("synth") { $0.node.deps = workerIDs }
            }
            refreshForkedSubagentCounts()
        case .updated(let record):
            let previousIterations = objectiveRecord?.iterations.count ?? 0
            objectiveRecord = record
            if record.iterations.count > previousIterations, let it = record.latest {
                advance(.verifying)
                advance(.critiquing)
                currentLoopIteration = it.number
                log("critic", "iteration \(it.number): verifier \(it.verification.verdict.rawValue), critic \(it.criticVerdict?.nextAction.rawValue ?? "INVALID") → \(it.outcome.rawValue): \(it.reason)")
            }
            if record.outcome == .recovering { log("planner", record.reason) }
        }
    }

    private func runStage(_ request: ObjectiveStageRequest) async -> ObjectiveStageResult {
        if Task.isCancelled || !isRunning { return .cancelled }
        let id = request.stageID
        if request.role != .planner {
            if stage == .planning { stage = .running }
            if request.role == .worker { advance(.executing) }
        }
        guard agent(id) != nil else { return .failed("no block for stage \(id)") }
        if let text = await execute(id, request.messages, budget: request.tokenBudget, workers: workerPool) {
            let a = agent(id)
            return .success(.init(text: text, tokens: a?.tokens ?? 0, worker: a?.worker?.label ?? "fleet",
                                  model: a?.worker?.model ?? "unknown"))
        }
        if Task.isCancelled || !isRunning { return .cancelled }
        let a = agent(id)
        let detail = a?.node.detail ?? "failed"
        let lastError = a?.node.attemptHistory.last ?? detail
        let infra = detail.hasPrefix("Blocked") || ["connect", "timed out", "offline", "unreachable", "refused"]
            .contains { lastError.lowercased().contains($0) }
        return infra ? .workerUnavailable(lastError) : .failed(lastError)
    }

    /// Fleet's own observation of the working tree; models cannot supply this evidence.
    nonisolated private static func observeWorkingTree(_ contract: ObjectiveContract) async -> (modifiedFiles: [String], tools: [ToolExecutionEvidence]) {
        guard contract.kind == .implementation, !contract.repositoryPath.isEmpty,
              let out = try? await ProcessRunner.capture("/usr/bin/git", ["-C", contract.repositoryPath, "status", "--porcelain"], timeout: 10)
        else { return ([], []) }
        let files = out.stdout.split(whereSeparator: \.isNewline).map { String($0.dropFirst(3)) }
        return (files, [])
    }

    private func applyFinal(_ record: ObjectiveRunRecord) {
        objectiveRecord = record
        let positive = LearningEligibilityPolicy.isPositiveExample(outcome: record.outcome, verification: record.latest?.verification)
        // Credit assignment only from verified outcomes; nothing is learned from failed or unverified runs.
        let creditInputs: [AgentCreditAssignmentEngine.AgentTraceInput] = agents.compactMap { a in
            guard a.node.id != "result", !a.node.id.hasPrefix("standby-") else { return nil }
            let role: OrchestrationRole = switch a.node.id {
            case "planner": .planner
            case "synth": .synthesizer
            case "critic": .critic
            default: .executor
            }
            return AgentCreditAssignmentEngine.AgentTraceInput(
                agentID: a.node.id, role: role, modelID: a.worker?.model ?? "fleet", output: a.output,
                quality: a.node.status == .failed || !positive ? 0.2 : 0.85,
                durationSeconds: max(0.2, (a.node.finishedAt ?? time) - (a.node.startedAt ?? 0)),
                introducedError: a.node.status == .failed)
        }
        let score = record.latest?.metrics.evidenceCompleteness ?? 0
        let credits = AgentCreditAssignmentEngine.evaluateContributions(traces: creditInputs, finalOutput: record.finalDeliverable ?? "",
                                                                       finalScore: score)
        for c in credits {
            update(c.agentID) {
                if positive, $0.node.status == .done { $0.node.status = .learned }
                $0.node.agentContributionScore = c.netCreditWeight
                $0.node.baselineImprovementDelta = c.ablationImpactDelta
            }
        }
        let summary = "\(record.outcome.rawValue): \(record.reason)"
        let resultStatus: FlowStatus = switch record.outcome {
        case .completed: .verified
        case .blocked, .pausedBudgetExhausted, .stoppedBudgetExhausted: .blocked
        case .stagnated, .continuing, .awaitingUser: .recovering
        default: .failed
        }
        let resultTitle = record.outcome == .completed ? "Verified deliverable" : (record.outcome == .pausedBudgetExhausted ? "Paused (Checkpoint Saved)" : "Unverified deliverable")
        if agent("result") == nil {
            addAgent(id: "result", title: "Result", wave: 2, deps: ["planner"], task: resultTitle, worker: nil)
        }
        update("result") {
            $0.node.status = resultStatus
            $0.node.startedAt = time
            $0.node.finishedAt = time
            $0.node.progress = record.outcome == .completed ? 1 : 0
            $0.node.verificationStatus = record.outcome.rawValue
            $0.node.detail = summary
            $0.output = record.finalDeliverable ?? ""
            $0.log.append(stamp(summary))
        }
        if let optimizer = budgetLearningOptimizer, let snap = record.budgetLedgerSnapshot {
            let outcomeRec = BudgetExecutionOutcomeRecord(
                projectID: record.projectKey,
                runID: record.id,
                pattern: record.selectedPattern,
                estimatedTokens: max(1, snap.totalTokensAuthorized),
                actualTokens: record.tokensUsed,
                estimatedSeconds: record.contract?.budget.maxSeconds ?? 1200,
                actualSeconds: max(1.0, time),
                internalIterationsUsed: max(1, snap.internalIterationsUsed),
                criteriaVerified: record.latest?.verification.criteriaSatisfied.count ?? 0,
                recoveryAttempts: record.recoveryAttempts,
                recoverySuccesses: record.outcome == .completed ? record.recoveryAttempts : 0,
                failovers: snap.workerFailoversUsed,
                failoverSuccesses: record.outcome == .completed ? snap.workerFailoversUsed : 0,
                converged: record.outcome == .completed
            )
            Task { try? await optimizer.recordOutcome(outcomeRec) }
        }
        if record.outcome == .completed {
            runVerificationStatus = .verifiedSuccess(evidence: record.latest?.evidence ?? [])
            finalAnswer = record.finalDeliverable
            advance(.completed)
        } else if record.outcome == .pausedBudgetExhausted {
            runVerificationStatus = .executionBlocked(reason: summary)
            finalAnswer = record.finalDeliverable
            problem = "Paused — \(summary)"
            if !phases.phase.isTerminal, phases.phase != .recovering { try? phases.transition(to: .recovering) }
        } else {
            runVerificationStatus = .executionBlocked(reason: summary)
            if [.blocked, .failed, .invalid, .cancelled, .interrupted, .stoppedBudgetExhausted].contains(record.outcome) || record.finalDeliverable == nil {
                if record.outcome == .blocked || record.outcome == .invalid || record.outcome == .failed {
                    let targetStageID = record.iterations.isEmpty ? "planner" : "critic"
                    update(targetStageID) {
                        $0.node.status = record.outcome == .blocked ? .blocked : .failed
                        $0.node.detail = summary
                        $0.log.append(stamp("marked \(record.outcome.rawValue.lowercased()): \(summary)"))
                    }
                    if targetStageID != "planner" {
                        update("planner") {
                            if $0.node.status.isActive || $0.node.status == .queued || $0.node.status == .chosen { $0.node.status = .failed }
                        }
                    }
                }
                fail(record.outcome == .cancelled ? "Cancelled." : summary)
            } else {
                // Gates passed but completion was not verified: show it, never as an accepted result.
                finalAnswer = record.finalDeliverable
                problem = "Not verified complete — \(summary)"
                if !phases.phase.isTerminal, phases.phase != .recovering { try? phases.transition(to: .recovering) }
            }
        }
        autoGenerateDiagnosticReportIfNeeded(for: record)
    }

    func resumePausedRun(additionalUserLoops: Int = 1, additionalTokens: Int = 40_000, additionalSeconds: Double = 600) {
        guard let paused = objectiveRecord, paused.outcome == .pausedBudgetExhausted, !isRunning else { return }
        let ledger = budgetLedger ?? AuthoritativeBudgetLedger()
        isRunning = true
        stage = .running
        problem = nil
        let executor: ObjectiveStageExecutor = { [weak self] request in
            guard let self else { return .cancelled }
            return await self.runStage(request)
        }
        let hooks = ObjectiveRunHooks(
            events: { [weak self] event in await self?.handle(event) },
            collectExecutionEvidence: { contract in await LiveAgentRun.observeWorkingTree(contract) },
            shouldStop: { [weak self] in await self?.isStopRequested ?? true }
        )
        runTask = Task { [weak self] in
            let resumed = await ObjectiveLoopRunner.resume(
                pausedRecord: paused,
                budgetLedger: ledger,
                additionalUserLoops: additionalUserLoops,
                additionalTokens: additionalTokens,
                additionalSeconds: additionalSeconds,
                executor: executor,
                hooks: hooks,
                store: self?.objectiveStore
            )
            guard !Task.isCancelled else { return }
            self?.applyFinal(resumed)
            self?.finish()
        }
    }

    func stopAndPreservePausedRun() {
        guard var paused = objectiveRecord, paused.outcome == .pausedBudgetExhausted else { return }
        paused.outcome = .stoppedBudgetExhausted
        paused.stopReason = .stoppedBudgetExhausted
        paused.budgetTerminalDisposition = .stoppedBudgetExhausted
        paused.reason = "Stopped by user after budget exhaustion; deliverables and evidence preserved."
        paused.updatedAt = Date()
        objectiveRecord = paused
        if let ledger = budgetLedger {
            let runID = paused.id
            Task { try? await ledger.setTerminalDisposition(runID: runID, disposition: .stoppedBudgetExhausted) }
        }
        if let store = objectiveStore {
            let recToSave = paused
            Task { await store.save(recToSave) }
        }
        problem = paused.reason
    }

    @discardableResult
    func generateManualDebugReport(trigger: ExecutionDiagnosticTrigger = .manualUserRequest) -> ExecutionDiagnosticReport? {
        guard let record = objectiveRecord else { return nil }
        let workerDiags: [DiagnosticWorkerDiagnosticItem] = agents.compactMap { a -> DiagnosticWorkerDiagnosticItem? in
            guard !a.node.id.hasPrefix("standby-"), a.node.id != "result" else { return nil }
            return DiagnosticWorkerDiagnosticItem(
                stageID: a.node.id,
                workerID: a.worker?.label ?? a.node.machineID,
                provider: a.worker?.cloudProviderID ?? a.worker?.kind.rawValue ?? "local",
                model: a.worker?.model ?? a.node.actualModel,
                capabilityClass: a.worker?.cloudExecutablePath != nil ? "local_repository_agent" : "inference_only_model",
                available: a.node.status != .blocked,
                routingDecision: a.node.wasSubstituted ? "fallback" : "primary",
                routingRationale: a.node.fallbackReason.isEmpty ? "Selected by WorkerPool" : a.node.fallbackReason,
                latencyMs: ((a.node.finishedAt ?? time) - (a.node.startedAt ?? 0)) * 1000.0,
                tokensUsed: a.tokens,
                estimatedCostUSD: a.node.costUSD,
                actualCostUSD: a.node.costIsMeasured ? a.node.costUSD : nil,
                attempt: a.attempt,
                timedOut: a.node.failureCategory == "timeout",
                fallbackReason: a.node.fallbackReason.isEmpty ? nil : a.node.fallbackReason
            )
        }
        let report = ExecutionDiagnosticReportEngine.buildReport(
            record: record,
            trigger: trigger,
            expectedProjectUUID: canonicalExecutionContext?.projectUUID,
            expectedProjectName: canonicalExecutionContext?.projectName,
            expectedRepositoryPath: canonicalExecutionContext?.canonicalRepositoryPath ?? projectPath,
            workerDiagnostics: workerDiags,
            leaseState: record.wazirLeaseState,
            checkpointReference: record.deepseekCheckpointID,
            budgetSnapshot: record.budgetSnapshotSummary,
            candidateWorkers: record.candidateWorkerIDs,
            excludedWorkers: Array(record.excludedWorkerReasons.keys).sorted(),
            routingDecision: record.wazirRoutingDecision
        )
        latestDiagnosticReport = report
        if let engine = diagnosticEngine {
            Task { await engine.save(report) }
        }
        return report
    }

    private func autoGenerateDiagnosticReportIfNeeded(for record: ObjectiveRunRecord) {
        let trigger: ExecutionDiagnosticTrigger?
        if record.latest?.verification.violations.contains(where: { [.projectIdentityMismatch, .crossProjectContamination].contains($0.gate) }) == true
            || record.preflight?.violations.contains(where: { [.projectIdentityMismatch, .workingDirectoryIncorrect].contains($0.gate) }) == true {
            trigger = .invalidProjectContext
        } else if record.outcome == .blocked && !(record.preflight?.passed ?? true) {
            trigger = .preflightFailed
        } else if record.outcome == .blocked {
            trigger = .criticBlockedResult
        } else if record.outcome == .failed || record.outcome == .invalid || record.outcome == .stagnated {
            trigger = .executionFailed
        } else if record.outcome == .interrupted {
            trigger = .applicationCrashed
        } else if (record.latest?.verification.findingCountDiscrepancy ?? 0) > 0 {
            trigger = .verificationContradictsEvidence
        } else if record.recoveryAttempts > 0 || record.contextRecoveryAttempts > 0 {
            trigger = .repeatedRetries
        } else {
            trigger = nil
        }
        guard let trigger else { return }
        _ = generateManualDebugReport(trigger: trigger)
    }

    // MARK: Contract enforcement

    private func advance(_ next: OrchestrationPhase) {
        do {
            try phases.transition(to: next)
            authoritativeState.setWorkflowPhase(next)
            log("planner", "phase → \(next.rawValue)")
        } catch {
            log("planner", error.message)
        }
    }

    private func fail(_ message: String) {
        problem = message
        if !phases.phase.isTerminal {
            try? phases.transition(to: .failed)
            authoritativeState.setWorkflowPhase(.failed)
        }
    }

    private func emitStateEvent(nodeID: String, state: AuthoritativeNodeLifecycleState, attempt: Int = 1, detail: String = "") {
        let seq = (eventSequenceByNode[nodeID] ?? 0) + 1
        eventSequenceByNode[nodeID] = seq
        let evt = AuthoritativeExecutionEvent(
            projectId: authoritativeState.projectId,
            runId: authoritativeState.runId,
            taskId: nodeID,
            nodeId: nodeID,
            attemptId: "attempt-\(attempt)",
            iterationId: currentLoopIteration,
            sequenceNumber: seq,
            state: state,
            detail: detail
        )
        _ = authoritativeState.ingest(evt)
    }

    /// Why a parsed plan cannot be scheduled, or nil if it can.
    private func planIssue(_ subtasks: [AgentPrompts.Subtask], planText: String) -> String? {
        if subtasks.isEmpty { return "no subtasks could be parsed from the reply" }
        if let repository {
            let text = subtasks.map { "\($0.title) \($0.task)" }.joined(separator: "\n")
            let unknown = repository.ungroundedPaths(in: text)
            if !unknown.isEmpty {
                return "it references paths that do not exist in the repository: \(unknown.prefix(5).joined(separator: ", "))"
            }
        }
        return nil
    }

    /// Runs a stage whose output must be a deliverable. If the model replies with another task
    /// breakdown it is asked once to do the work; a second plan-shaped reply counts as a failure.
    private func executeDeliverable(_ id: String, _ messages: [ChatMessage], budget: Int,
                                    workers: [FleetWorker]) async -> String? {
        guard let first = await execute(id, messages, budget: budget, workers: workers) else { return nil }
        guard PlannerResponseContract.classify(first) == .taskDecomposition else { return first }
        log(id, "reply was a task breakdown, not a result; asking for the work itself")
        let retry = messages + [ChatMessage(role: "assistant", content: first), AgentPrompts.executeNotPlanCorrection()]
        guard let second = await execute(id, retry, budget: budget, workers: workers),
              PlannerResponseContract.classify(second) == .answer else {
            update(id) {
                $0.node.status = .failed
                $0.node.detail = "Returned a plan instead of a result"
                $0.log.append(stamp("rejected: output was a task decomposition"))
            }
            return nil
        }
        return second
    }

    /// Runs one agent with up to 4-hop failover along the fleet/workload fallback chain.
    /// Returns the answer text, or nil if all attempts failed or the run was cancelled.
    private func execute(_ id: String, _ messages: [ChatMessage], budget: Int,
                         workers: [FleetWorker]) async -> String? {
        guard var worker = agent(id)?.worker else { return nil }
        var tried: [FleetWorker] = []
        var excludedProviders: Set<String> = []
        var excludedHosts: Set<String> = []
        let maxAttempts = min(4, max(2, workers.count))
        let leaseID = await migrationCoordinator.issueLease(stageID: id)
        let promptCharacterCount = messages.reduce(0) { $0 + $1.content.count }

        // Workers that already spent a whole allowance on reasoning in this stage; their next call
        // gets reasoning switched off (or more room) instead of a failover to a model with the same cap.
        var reasoningRecoveryKeys: Set<String> = []
        var sameWorkerRetries = 0
        var lastWasSameWorkerRetry = false
        var attemptCounter = 0
        while attemptCounter < maxAttempts + sameWorkerRetries {
            attemptCounter += 1
            let attempt = attemptCounter
            let attemptLimit = maxAttempts + sameWorkerRetries
            let isSameWorkerRetry = lastWasSameWorkerRetry
            lastWasSameWorkerRetry = false
            if Task.isCancelled { return nil }

            // Pre-dispatch health & circuit-breaker revalidation
            let hostOnline = isHostOnlineProvider?(worker.host) ?? true
            let circuitAllowed = circuitBreakers.isDispatchAllowed(
                machineID: worker.host,
                endpointID: worker.base.absoluteString,
                modelID: worker.model,
                providerID: worker.cloudProviderID
            )
            if !hostOnline || !circuitAllowed {
                tried.append(worker)
                let providerBreakerOpen: Bool = worker.cloudProviderID.map { pid in
                    switch circuitBreakers.state(for: .provider(pid)) {
                    case .open, .administrativelyDisabled: true
                    case .closed, .halfOpen: false
                    }
                } ?? false
                let preflightScope: FailoverFailureScope = if providerBreakerOpen {
                    .providerWide
                } else if !hostOnline {
                    worker.isCloud ? .providerWide : .hostWide
                } else {
                    .modelSpecific
                }
                recordExclusion(for: worker, scope: preflightScope, excludedProviders: &excludedProviders, excludedHosts: &excludedHosts)
                if let healthyFallback = failover(
                    from: worker,
                    failureScope: preflightScope,
                    excluding: tried,
                    excludingProviders: excludedProviders,
                    excludingHosts: excludedHosts,
                    in: workers,
                    forAgentID: id
                ) {
                    fallbackCount += 1
                    log(id, "skipped unavailable \(worker.label) before dispatch; migrated to \(healthyFallback.label)")
                    worker = healthyFallback
                } else {
                    update(id) {
                        $0.node.status = .failed
                        $0.node.detail = "Blocked: \(worker.host) offline and no healthy fallback"
                        $0.log.append(stamp("blocked: no healthy worker available"))
                    }
                    return nil
                }
            }

            // Atomic capacity reservation on the shared resource state; saturated/unavailable → fail over or block.
            var reservation: UUID?
            if let gate = resourceGate {
                var r = await gate.acquire(worker: worker, agentID: id)
                // Saturation with nowhere else to go means queue, not run anyway and not fail at once.
                // The wait is bounded by the same limit as one execution.
                var waitedSeconds = 0.0
                // Slot holders and earlier waiters may each use a full execution.
                let capacityWaitLimit = watchdogPolicy.maxExecutionDurationSeconds * 4 * Double(max(1, agents.count))
                while let why = r.rejection, why.contains("saturated"), waitedSeconds < capacityWaitLimit {
                    // Saturation is temporary: take any free alternative, but exclude nothing.
                    var probed: [FleetWorker] = [worker]
                    while let candidate = failover(from: worker, excluding: tried + probed, excludingProviders: excludedProviders,
                                                   excludingHosts: excludedHosts, in: workers, forAgentID: id) {
                        probed.append(candidate)
                        let offer = await gate.acquire(worker: candidate, agentID: id)
                        if offer.rejection == nil {
                            log(id, "resource gate: \(why); migrated to \(candidate.label)")
                            fallbackCount += 1
                            worker = candidate
                            r = offer
                            break
                        }
                    }
                    if r.rejection == nil { break }
                    update(id) {
                        $0.node.status = .recovering
                        $0.node.detail = "Waiting for capacity: \(why)"
                    }
                    do { try await Task.sleep(for: .seconds(2)) } catch { return nil }
                    waitedSeconds += 2
                    r = await gate.acquire(worker: worker, agentID: id)
                }
                var blockingRejection = r.rejection
                if let why = r.rejection, !HealthAwareScheduler.isBlockingGateRejection(why) {
                    log(id, "resource gate: \(why); not a hard failure, proceeding without a reservation")
                    blockingRejection = nil
                }
                let gateResult = evaluateGateAdmission(
                    worker: worker,
                    rejectionReason: blockingRejection,
                    excluding: tried,
                    excludingProviders: excludedProviders,
                    excludingHosts: excludedHosts,
                    in: workers,
                    forAgentID: id
                )
                switch gateResult.decision {
                case .admitted:
                    reservation = r.reservation
                case .migrate(_, let scope, let why):
                    tried.append(worker)
                    recordExclusion(for: worker, scope: scope, excludedProviders: &excludedProviders, excludedHosts: &excludedHosts)
                    if let next = gateResult.nextWorker, attempt < attemptLimit {
                        fallbackCount += 1
                        log(id, "resource gate: \(why); migrated to \(next.label)")
                        worker = next
                        continue
                    }
                    update(id) {
                        $0.node.status = .blocked
                        $0.node.detail = "Blocked: \(why)"
                        $0.node.attemptHistory.append("Attempt \(attempt) (\(worker.label)): Blocked by resource gate: \(why)")
                        $0.node.finishedAt = time
                        $0.log.append(stamp("blocked by resource gate: \(why)"))
                    }
                    return nil
                case .block(let why, let scope):
                    tried.append(worker)
                    recordExclusion(for: worker, scope: scope, excludedProviders: &excludedProviders, excludedHosts: &excludedHosts)
                    update(id) {
                        $0.node.status = .blocked
                        $0.node.detail = "Blocked: \(why)"
                        $0.node.attemptHistory.append("Attempt \(attempt) (\(worker.label)): Blocked by resource gate: \(why)")
                        $0.node.finishedAt = time
                        $0.log.append(stamp("blocked by resource gate: \(why)"))
                    }
                    return nil
                }
            }
            let reservationForAttempt = reservation
            var attemptOutcome: (ok: Bool, error: String?, tokens: Int) = (false, "cancelled", 0)
            let attemptStarted = Date()
            let attemptWorker = worker
            defer {
                resourceGate?.finish(reservationForAttempt, worker: attemptWorker, agentID: id, success: attemptOutcome.ok,
                                     error: attemptOutcome.error, durationMS: Date().timeIntervalSince(attemptStarted) * 1000,
                                     outputTokens: attemptOutcome.tokens)
            }

            tried.append(worker)
            if attempt > 1 && !isSameWorkerRetry { fallbackCount += 1 }
            healthRegistry.recordStreamActivity(machineID: worker.host, activeCountDelta: 1, tokenReceived: false)
            defer {
                healthRegistry.recordStreamActivity(machineID: worker.host, activeCountDelta: -1, tokenReceived: false)
            }

            let formattedPrompt = messages.map { "[\($0.role.uppercased())]\n\($0.content)" }.joined(separator: "\n\n")
            update(id) {
                $0.attempt = attempt
                $0.worker = worker
                $0.inputPrompt = formattedPrompt
                if $0.plannedWorkerLabel.isEmpty {
                    $0.plannedWorkerLabel = worker.label
                    $0.plannedModel = worker.model
                    $0.plannedMachine = worker.host
                }
                $0.executionStartedAt = $0.executionStartedAt ?? Date()
                $0.node.subtitle = worker.label
                $0.node.machineID = worker.host
                $0.node.providerID = worker.cloudProviderID ?? worker.host
                $0.node.actualModel = worker.model
                if $0.node.requestedModel.isEmpty { $0.node.requestedModel = worker.model }
                $0.node.attemptCount = attempt
                if attempt > 1 && $0.node.requestedModel != worker.model {
                    $0.node.substitutionLineage.append("Attempt \(attempt): \(worker.label)")
                }
                $0.node.status = attempt == 1 ? .running : .retrying
                $0.node.startedAt = $0.node.startedAt ?? time
                $0.node.progress = nil
                $0.node.detail = "Connecting · 0.0s"
                $0.tokens = 0
                $0.output = ""
                $0.rawResponse = ""
                $0.log.append(stamp(attempt == 1 ? "started on \(worker.label)" : "retrying on \(worker.label)"))
            }
            refreshForkedSubagentCounts()
            let began = Date()
            let role: OrchestrationRole = switch id {
            case "planner": .planner
            case "synth": .synthesizer
            case "critic": .critic
            default: .executor
            }
            do {
                let stallWatchdogFlag = WatchdogStallSignal()
                let activity = StreamActivityClock()
                let currentWorker = worker
                let isBatchCLI = worker.cloudExecutablePath != nil && worker.cloudProviderID != nil
                var policy = watchdogPolicy
                if isBatchCLI { policy.maxExecutionDurationSeconds = timeoutConfig.standardCodingTaskSeconds }

                // The stream runs in its own task so the watchdog can actually abort a stalled
                // request (which then fails over) instead of only repainting the node.
                let consumer: Task<StreamResult, Error>
                if let execPath = worker.cloudExecutablePath, let provider = worker.cloudProviderID {
                    let combinedPrompt = messages.map(\.content).joined(separator: "\n\n")
                    let effortInfo = CanonicalModelEffortResolver.hasEmbeddedReasoningEffort(worker.model)
                    let args = CanonicalProviderInvocationBuilder.buildCLIArguments(
                        providerID: provider,
                        modelID: worker.model,
                        prompt: combinedPrompt,
                        workingDirectory: projectPath,
                        requestedEffort: effortInfo.hasEmbedded ? nil : "medium",
                        outputFormat: .text
                    )
                    try CanonicalProviderInvocationBuilder.validateArgumentVector(args, providerID: provider)
                    let workDirURL = (activeExecutionContext?.repositoryPath ?? projectPath)
                    let resolvedWorkURL: URL? = (!workDirURL.isEmpty && workDirURL != "/") ? URL(fileURLWithPath: workDirURL) : nil
                    guard FileManager.default.isExecutableFile(atPath: execPath) else {
                        throw FleetError("Cloud CLI \(provider) is not executable at \(execPath)")
                    }
                    let timeout = timeoutConfig.standardCodingTaskSeconds
                    consumer = Task { @MainActor [weak self] () throws -> StreamResult in
                        var r = StreamResult()
                        var stderrLines: [String] = []
                        var exitCode: Int32 = 0
                        var lastPaint = Date.distantPast
                        for try await item in ProcessRunner.stream(execPath, args, timeout: timeout, workingDirectory: resolvedWorkURL,
                                                                   onProcessStarted: { pid in activity.setProcess(pid) }) {
                            switch item {
                            case .stdout(let line):
                                let words = max(1, line.split(whereSeparator: \.isWhitespace).count)
                                r.content += line + "\n"
                                r.chunks += words
                                activity.recordContentTokens(words)
                                if Date().timeIntervalSince(lastPaint) > 0.066, let self {
                                    lastPaint = Date()
                                    let n = r.chunks, text = r.content
                                    let q = RunningFunctionProgressQuantifier.quantifyTokenStream(
                                        agentID: id, role: role, tokensGenerated: n, tokenBudget: budget,
                                        elapsedSeconds: Date().timeIntervalSince(began)
                                    )
                                    self.update(id) {
                                        $0.tokens = n
                                        $0.output = text
                                        $0.rawResponse = text
                                        $0.node.progress = q.fractionComplete
                                        $0.node.detail = "\(q.formatted) · \(n) tok"
                                    }
                                }
                            case .stderr(let err):
                                activity.touch()
                                stderrLines.append(err)
                            case .exit(let code):
                                activity.touch()
                                exitCode = code
                            }
                        }
                        activity.setProcess(nil)
                        if r.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            let errDetail = stderrLines.suffix(4).joined(separator: " | ")
                            if exitCode != 0 {
                                throw FleetError("Cloud CLI \(provider) exited (\(exitCode)): \(errDetail.isEmpty ? "non-zero exit" : errDetail)")
                            }
                            throw FleetError("Cloud CLI \(provider) exited (0) with empty response\(errDetail.isEmpty ? "" : ": \(errDetail)")")
                        }
                        return r
                    }
                } else {
                    let client = self.client
                    let base = worker.base, model = worker.model, host = worker.host
                    let capacity = CompletionCapacityPolicy.plan(
                        answerBudget: budget,
                        runtime: worker.kind,
                        afterReasoningExhaustion: reasoningRecoveryKeys.contains(Self.workerKey(worker))
                    )
                    consumer = Task { @MainActor [weak self] () throws -> StreamResult in
                        var r = StreamResult()
                        var lastPaint = Date.distantPast
                        for try await event in client.stream(base: base, model: model, messages: messages,
                                                             maxTokens: capacity.maxTokens, reasoningEffort: capacity.reasoningEffort) {
                            self?.healthRegistry.recordStreamActivity(machineID: host, tokenReceived: true)
                            switch event {
                            case .content(let s):
                                r.content += s
                                r.chunks += 1
                                activity.recordContentTokens(1)
                            case .reasoning(let x):
                                r.reasoning += x
                                r.chunks += 1
                                activity.recordReasoningTokens(1)
                            case .usage(_, let completion):
                                r.sawUsage = true
                                r.chunks = completion
                                activity.touch()
                            }
                            // Repaint at most ~15×/s; token streams can be much faster.
                            if Date().timeIntervalSince(lastPaint) > 0.066 || r.sawUsage, let self {
                                lastPaint = Date()
                                let n = r.chunks, text = r.content
                                let elapsed = Date().timeIntervalSince(began)
                                self.update(id) {
                                    $0.tokens = n
                                    $0.output = text
                                    $0.rawResponse = text
                                    $0.node.progress = nil
                                    $0.node.detail = String(format: "Generating · %d tok · %.1fs", n, elapsed)
                                }
                            }
                        }
                        return r
                    }
                }

                let tickerTask = Task { @MainActor [weak self] in
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .milliseconds(250))
                        guard !Task.isCancelled, let self else { break }
                        let currentAgent = self.agent(id)
                        guard currentAgent?.node.status.isActive == true else { continue }
                        let contentTokens = activity.contentTokens
                        let reasoningTokens = activity.reasoningTokens
                        let elapsed = Date().timeIntervalSince(began)
                        let stillOnline = self.isHostOnlineProvider?(currentWorker.host) ?? true
                        let snap = ExecutionWatchdogSnapshot.evaluate(
                            requestID: id,
                            elapsedSeconds: elapsed,
                            tokensGenerated: contentTokens,
                            lastActivityAgeSeconds: activity.age,
                            retryCount: attempt - 1,
                            endpointReachable: stillOnline,
                            policy: policy,
                            isBatchCLI: isBatchCLI,
                            processAlive: activity.processAlive,
                            modelAlreadyLoaded: currentWorker.isLoaded,
                            promptCharacterCount: promptCharacterCount,
                            reasoningTokensGenerated: reasoningTokens
                        )
                        if snap.isStalled {
                            stallWatchdogFlag.markStalled(reason: "Watchdog: \(snap.truthfulStatusLabel) on \(currentWorker.label) (no output for \(Int(activity.age))s)")
                            self.update(id) { $0.node.detail = snap.truthfulStatusLabel }
                            consumer.cancel()
                            break
                        }
                        // Streaming nodes repaint themselves while tokens flow; only label the waits.
                        if contentTokens == 0 && reasoningTokens == 0 {
                            self.update(id) {
                                $0.node.progress = nil
                                $0.node.detail = snap.truthfulStatusLabel
                            }
                        }
                    }
                }
                defer { tickerTask.cancel() }

                let streamed: StreamResult
                do {
                    streamed = try await withTaskCancellationHandler {
                        try await consumer.value
                    } onCancel: {
                        consumer.cancel()
                    }
                } catch {
                    if let stallMsg = stallWatchdogFlag.stallReason { throw FleetError(stallMsg) }
                    throw error
                }
                if let stallMsg = stallWatchdogFlag.stallReason { throw FleetError(stallMsg) }
                let content = streamed.content, reasoningContent = streamed.reasoning
                let chunks = streamed.chunks
                let answer = ChatStreamParser.stripThinking(content)
                update(id) {
                    $0.rawResponse = content
                }
                if answer.isEmpty {
                    // Reasoning is never promoted to a deliverable; fail over instead.
                    throw FleetError(reasoningContent.isEmpty
                        ? "Model returned no answer text"
                        : "Model spent its token budget on reasoning and returned no answer")
                }
                let secs = max(0.1, Date().timeIntervalSince(began))
                let n = chunks
                circuitBreakers.recordSuccess(machineID: worker.host, endpointID: worker.base.absoluteString, modelID: worker.model)
                attemptOutcome = (true, nil, n)
                _ = await migrationCoordinator.acceptOutput(
                    stageID: id,
                    leaseID: leaseID,
                    attemptNumber: attempt,
                    machineID: worker.host,
                    modelID: worker.model,
                    output: answer
                )
                update(id) {
                    $0.tokens = n
                    $0.output = answer
                    $0.rawResponse = content
                    $0.executionFinishedAt = Date()
                    $0.node.status = .done
                    $0.node.progress = 1
                    $0.node.finishedAt = time
                    $0.node.detail = String(format: "✓ %.1fs · %.1fk tok · %.0f t/s", secs, Double(n) / 1000, Double(n) / secs)
                    $0.log.append(stamp(String(format: "finished, %d tokens in %.1fs", n, secs)))
                }
                return answer
            } catch {
                if Task.isCancelled { return nil }
                let message = (error as? FleetError)?.message ?? error.localizedDescription
                attemptOutcome = (false, message, 0)
                let diagnosis = FailureClassifier.classify(taskID: id, errorMessage: message)
                // Reasoning used the whole allowance: the model and host are fine, so retry the same
                // model once with reasoning off / more room rather than failing over (which only moves
                // the problem to another reasoning model) or tripping its circuit breaker.
                if CompletionCapacityPolicy.isReasoningExhaustion(diagnosis.code), !worker.isCloud,
                   reasoningRecoveryKeys.insert(Self.workerKey(worker)).inserted {
                    sameWorkerRetries += 1
                    lastWasSameWorkerRetry = true
                    let next = CompletionCapacityPolicy.plan(answerBudget: budget, runtime: worker.kind, afterReasoningExhaustion: true)
                    let how = next.reasoningEffort == "none" ? "reasoning off" : "\(next.maxTokens)-token allowance"
                    update(id) {
                        $0.node.status = .recovering
                        $0.node.detail = "recovering"
                        $0.node.failureCategory = diagnosis.code.rawValue
                        $0.node.recoveryStrategy = diagnosis.recommendedIntervention.rawValue
                        $0.node.attemptHistory.append("Attempt \(attempt) (\(worker.label)): \(message)")
                        $0.log.append(stamp("failed [\(diagnosis.code.rawValue)]: \(message); retrying same model with \(how)"))
                    }
                    continue
                }
                let isMachineOutage = !(isHostOnlineProvider?(worker.host) ?? true)
                let failureScope = HealthAwareScheduler.classifyFailoverScope(
                    errorMessage: message,
                    isCloudWorker: worker.isCloud,
                    isResourceGateRejection: false,
                    isHostOffline: isMachineOutage
                )
                recordExclusion(for: worker, scope: failureScope, excludedProviders: &excludedProviders, excludedHosts: &excludedHosts)
                circuitBreakers.recordFailure(
                    machineID: worker.host,
                    endpointID: worker.base.absoluteString,
                    modelID: worker.model,
                    isMachineWideOutage: isMachineOutage,
                    isEndpointWideFailure: message.lowercased().contains("connect") || message.lowercased().contains("timed out")
                )
                let nextWorker: FleetWorker? = attempt < attemptLimit
                    ? failover(
                        from: worker,
                        failureScope: failureScope,
                        excluding: tried,
                        excludingProviders: excludedProviders,
                        excludingHosts: excludedHosts,
                        in: workers,
                        forAgentID: id
                    )
                    : nil
                update(id) {
                    $0.node.status = nextWorker != nil ? .recovering : .failed
                    $0.node.detail = nextWorker != nil ? "recovering" : "failed"
                    $0.node.failureCategory = diagnosis.code.rawValue
                    $0.node.recoveryStrategy = diagnosis.recommendedIntervention.rawValue
                    $0.node.attemptHistory.append("Attempt \(attempt) (\(worker.label)): \(message)")
                    $0.failedAt = time
                    $0.log.append(stamp("failed [\(diagnosis.code.rawValue)]: \(message)"))
                }
                guard let next = nextWorker else { break }
                try? await Task.sleep(for: .seconds(1.0))
                worker = next
            }
        }
        update(id) { $0.node.finishedAt = time }
        return nil
    }

    private static func workerKey(_ w: FleetWorker) -> String {
        "\(w.host)::\(w.kind.rawValue)::\(w.base.absoluteString)::\(w.model)::\(w.cloudProviderID ?? "")"
    }

    private static func failoverCandidate(
        for w: FleetWorker,
        id: String,
        scoreForAgentID agentID: String
    ) -> FailoverWorkerCandidate {
        let needsScore = agentID == "critic" || agentID == "synth" || agentID == "planner"
        return FailoverWorkerCandidate(
            id: id,
            model: w.model,
            host: w.host,
            cloudProviderID: w.cloudProviderID,
            isHeavyweight120B: GPTOSSVariantResolution.resolve(w.model).isHeavyweight120B,
            priorityScore: needsScore ? criticScore(w) : 0
        )
    }

    private func recordExclusion(
        for worker: FleetWorker,
        scope: FailoverFailureScope,
        excludedProviders: inout Set<String>,
        excludedHosts: inout Set<String>
    ) {
        switch scope {
        case .providerWide:
            if let provider = worker.cloudProviderID, !provider.isEmpty {
                excludedProviders.insert(provider)
            }
        case .hostWide:
            if !worker.host.isEmpty {
                excludedHosts.insert(worker.host)
            }
        case .modelSpecific:
            break
        }
    }

    private func evaluateGateAdmission(
        worker: FleetWorker,
        rejectionReason: String?,
        excluding tried: [FleetWorker],
        excludingProviders: Set<String>,
        excludingHosts: Set<String>,
        in workers: [FleetWorker],
        forAgentID id: String
    ) -> (decision: ResourceGateAdmissionDecision, nextWorker: FleetWorker?) {
        let preferScore = id == "critic" || id == "synth" || id == "planner"
        let current = Self.failoverCandidate(for: worker, id: Self.workerKey(worker), scoreForAgentID: id)
        let candidates = workers.map { Self.failoverCandidate(for: $0, id: Self.workerKey($0), scoreForAgentID: id) }
        let decision = HealthAwareScheduler.evaluateResourceGateAdmission(
            worker: current,
            rejectionReason: rejectionReason,
            candidates: candidates,
            excludingTriedIDs: Set(tried.map(Self.workerKey)),
            excludingProviders: excludingProviders,
            excludingHosts: excludingHosts,
            preferHighestScore: preferScore
        )
        if case .migrate(let chosen, _, _) = decision {
            return (decision, workers.first { Self.workerKey($0) == chosen.id })
        }
        return (decision, nil)
    }

    /// Prefers same-provider alternatives only for model-specific failures; excludes the entire provider
    /// after provider-level failures and excludes the entire host after host saturation/offline rejections.
    private func failover(
        from w: FleetWorker,
        failureScope: FailoverFailureScope = .modelSpecific,
        excluding tried: [FleetWorker],
        excludingProviders: Set<String> = [],
        excludingHosts: Set<String> = [],
        in workers: [FleetWorker],
        forAgentID id: String
    ) -> FleetWorker? {
        let preferScore = id == "critic" || id == "synth" || id == "planner"
        let current = Self.failoverCandidate(for: w, id: Self.workerKey(w), scoreForAgentID: id)
        let candidates = workers.map { Self.failoverCandidate(for: $0, id: Self.workerKey($0), scoreForAgentID: id) }
        guard let chosen = HealthAwareScheduler.selectFailoverCandidate(
            from: current,
            failureScope: failureScope,
            in: candidates,
            excludingTriedIDs: Set(tried.map(Self.workerKey)),
            excludingProviders: excludingProviders,
            excludingHosts: excludingHosts,
            preferHighestScore: preferScore
        ) else {
            return nil
        }
        return workers.first { Self.workerKey($0) == chosen.id }
    }

    static func selectBestCritic(
        from workers: [FleetWorker],
        planner: FleetWorker,
        tier: CritiqueTier = .l2PrimaryReasoning,
        gptOSSPolicy: GPTOSSUsagePolicy = .arbitrationOnly
    ) -> FleetWorker {
        let nonPlanner = workers.filter { $0 != planner }
        let pool = nonPlanner.isEmpty ? workers : nonPlanner
        return pool.max {
            criticScore($0, tier: tier, plannerModel: planner.model, gptOSSPolicy: gptOSSPolicy) <
            criticScore($1, tier: tier, plannerModel: planner.model, gptOSSPolicy: gptOSSPolicy)
        } ?? planner
    }

    static func selectBestSynthesizer(from workers: [FleetWorker], planner: FleetWorker) -> FleetWorker {
        let pool = workers.isEmpty ? [planner] : workers
        return pool.max {
            criticScore($0, tier: .l2PrimaryReasoning, plannerModel: planner.model, gptOSSPolicy: .arbitrationOnly) <
            criticScore($1, tier: .l2PrimaryReasoning, plannerModel: planner.model, gptOSSPolicy: .arbitrationOnly)
        } ?? planner
    }

    static func criticScore(
        _ w: FleetWorker,
        tier: CritiqueTier = .l2PrimaryReasoning,
        plannerModel: String? = nil,
        gptOSSPolicy: GPTOSSUsagePolicy = .arbitrationOnly
    ) -> Int {
        var score = 0
        let h = w.host.lowercased()
        let m = w.model.lowercased()
        if w.isLoaded { score += 45 }

        // Hardware residency preference: Jetson for efficient Nemotron critique, Studio/DGX/RTX for independent reasoning
        if h.contains("jetson") { score += 48 }
        else if h.contains("studio") { score += 42 }
        else if h.contains("dgx") { score += 40 }
        else if h.contains("rtx") && !h.contains("legion") { score += 35 }
        else if h.contains("legion") { score += 24 }
        else if h.contains("claude") || h.contains("agy") || h.contains("codex") { score += 26 }
        else if h.contains("macbook") { score -= 25 }

        // Enforce GPTOSSUsagePolicy: gpt-oss-120b is reserved for L4 arbitration by default
        let gptRes = GPTOSSVariantResolution.resolve(w.model)
        if gptRes.isHeavyweight120B {
            switch gptOSSPolicy {
            case .disabled:
                score -= 200
            case .arbitrationOnly:
                score += (tier == .l4HeavyweightArbitration) ? 55 : -120
            case .criticalTasksOnly:
                score += (tier >= .l3IndependentCrossModel) ? 40 : -90
            case .unrestricted:
                score += 45
            }
        } else if m.contains("nemotron-3.5") || m.contains("nemotron-3-nano") || m.contains("qwen3-30b-a3b") {
            score += 50
        } else if m.contains("nemotron-nano-4b") || m.contains("qwen3-8b") || m.contains("qwen3-4b") || m.contains("gemma") || m.contains("lfm") {
            score += (tier == .l1Lightweight) ? 46 : 30
        } else if m.contains("gpt-oss-20b") || m.contains("35b") || m.contains("30b") || m.contains("sonnet") {
            score += 36
        } else if m.contains("qwen3-coder-next") || m.contains("opus") || m.contains("argon") || m.contains("neon") || m.contains("astra") {
            score += 38
        } else if m.contains("7b") || m.contains("8b") || m.contains("9b") || m.contains("4b") {
            score += (tier == .l1Lightweight) ? 28 : 12
        }

        // Reward model-family independence relative to planner/executor
        if let pm = plannerModel?.lowercased(), !pm.isEmpty {
            let sameFamily = (pm.contains("qwen") && m.contains("qwen"))
                || (pm.contains("nemotron") && m.contains("nemotron"))
                || (pm.contains("gpt-oss") && m.contains("gpt-oss"))
            score += sameFamily ? -15 : 15
        }
        return score
    }

    // MARK: State helpers

    private func addAgent(id: String, title: String, wave: Int, deps: [String], task: String, worker: FleetWorker?) {
        var node = FlowNode(id: id, title: title, subtitle: worker?.label ?? "fleet", wave: wave, deps: deps,
                            status: .queued, progress: 0, detail: "", appearedAt: time)
        node.requestedModel = worker?.model ?? ""
        node.actualModel = worker?.model ?? ""
        node.providerID = worker?.cloudProviderID ?? worker?.host ?? ""
        var a = Agent(node: node, task: task, duration: 0, tokenRate: 0)
        a.worker = worker
        a.plannedWorkerLabel = worker?.label ?? "fleet"
        a.plannedModel = worker?.model ?? "unavailable"
        a.plannedMachine = worker?.host ?? "unavailable"
        a.queueStartedAt = Date()
        agents.append(a)
    }

    private func update(_ id: String, _ body: (inout Agent) -> Void) {
        guard let i = agents.firstIndex(where: { $0.node.id == id }) else { return }
        body(&agents[i])
    }

    func skipOptionalNode(_ id: String) {
        update(id) {
            $0.node.status = .skipped
            $0.node.detail = "Skipped by operator"
            $0.log.append(stamp("skipped by operator"))
        }
    }

    private func log(_ id: String, _ text: String) { update(id) { $0.log.append(stamp(text)) } }
    private func stamp(_ s: String) -> String { String(format: "%5.1fs  ", time) + s }

    // MARK: Canonical Observability Snapshot

    func canonicalSnapshot(
        availableModels: [FleetWorker] = [],
        allHosts: [(HostConfig, HostState)] = [],
        promptEvolutionLoopLabel: String? = nil,
        promptEvolutionMaxBudget: Int? = nil,
        accepted: Bool? = nil
    ) -> CanonicalExecutionSnapshot {
        let baseRecord: ObjectiveRunRecord
        if let existing = objectiveRecord {
            baseRecord = existing
        } else {
            var synthetic = ObjectiveRunRecord(
                request: problem ?? agents.first?.task ?? "Active Flow Execution",
                kind: ObjectiveKindClassifier.classify(agents.first?.task ?? ""),
                executionContext: canonicalExecutionContext
            )
            synthetic.outcome = isRunning ? .running : (finalAnswer != nil ? .completed : (problem != nil ? .failed : .preparing))
            synthetic.reason = problem ?? (isRunning ? "Running" : "Idle")
            synthetic.finalDeliverable = finalAnswer
            synthetic.tokensUsed = totalTokens
            synthetic.startedAt = startDate ?? Date()
            synthetic.finishedAt = isRunning ? nil : Date()
            synthetic.isActive = isRunning
            baseRecord = synthetic
        }

        let runID = baseRecord.id
        let projID = canonicalExecutionContext?.projectID ?? baseRecord.projectKey
        let projUUID = canonicalExecutionContext?.projectUUID ?? baseRecord.contract?.projectUUID ?? "unavailable"
        let repoPath = canonicalExecutionContext?.canonicalRepositoryPath ?? projectPath
        let branch = canonicalExecutionContext?.branchName ?? pinnedGitContext?.executionBranch ?? "unavailable"
        let commit = canonicalExecutionContext?.commitSHA ?? pinnedGitContext?.baseCommitSHA ?? "unavailable"
        let runStart = baseRecord.startedAt

        var liveNodes: [CanonicalNodeDiagnosticRecord] = []
        // Prompt root node
        liveNodes.append(CanonicalNodeDiagnosticRecord(
            nodeID: "prompt",
            runID: runID,
            projectID: projID,
            projectUUID: projUUID,
            nodeType: .prompt,
            role: "prompt",
            title: "Prompt",
            assignedObjective: baseRecord.originalRequest,
            status: "COMPLETED",
            repository: repoPath,
            branch: branch,
            commitSHA: commit,
            workingDirectory: repoPath,
            assignedMachine: "control_plane",
            assignedProvider: "user",
            assignedModel: "not_applicable",
            assignedRuntime: "not_applicable",
            actualMachine: "control_plane",
            actualProvider: "user",
            actualModel: "not_applicable",
            actualRuntime: "not_applicable",
            schedulingDecision: "user_originated",
            routingRationale: "Initial prompt input",
            completeInputPrompt: baseRecord.originalRequest,
            injectedProjectContext: baseRecord.contract?.promptHeader ?? "not_collected",
            accessibleSourceReferences: baseRecord.inspectedFiles,
            rawProviderResponse: "not_applicable",
            parsedAndNormalizedOutput: baseRecord.originalRequest,
            privateReasoningStatus: "not_applicable",
            startTimeUTC: ExactTimestampFormatter.utcISO8601(runStart),
            endTimeUTC: ExactTimestampFormatter.utcISO8601(runStart)
        ))

        for a in agents where !a.node.id.hasPrefix("standby-") {
            let n = a.node
            let nType = CanonicalGraphNodeType.infer(nodeID: n.id, title: n.title, objectiveKind: baseRecord.kind)
            let qSec = (a.executionStartedAt != nil && a.queueStartedAt != nil)
                ? max(0, a.executionStartedAt!.timeIntervalSince(a.queueStartedAt!))
                : 0
            let durSec = max(0, (n.finishedAt ?? time) - (n.startedAt ?? time))
            let startUTC = a.executionStartedAt.map { ExactTimestampFormatter.utcISO8601($0) }
                ?? n.startedAt.map { ExactTimestampFormatter.utcISO8601(runStart.addingTimeInterval($0)) }
                ?? "not_started"
            let endUTC = a.executionFinishedAt.map { ExactTimestampFormatter.utcISO8601($0) }
                ?? n.finishedAt.map { ExactTimestampFormatter.utcISO8601(runStart.addingTimeInterval($0)) }
                ?? "not_finished"

            liveNodes.append(CanonicalNodeDiagnosticRecord(
                nodeID: n.id,
                runID: runID,
                projectID: projID,
                projectUUID: projUUID,
                parentNodeID: n.deps.first ?? "prompt",
                iterationID: "iter-\(currentLoopIteration)",
                attemptID: "attempt-\(a.attempt)",
                nodeType: nType,
                role: nType.rawValue,
                title: n.title,
                assignedObjective: a.task,
                status: n.status.label,
                repository: repoPath,
                branch: branch,
                commitSHA: commit,
                workingDirectory: repoPath,
                assignedMachine: a.plannedMachine.isEmpty ? (a.worker?.host ?? "unavailable") : a.plannedMachine,
                assignedProvider: n.providerID.isEmpty ? "unavailable" : n.providerID,
                assignedModel: a.plannedModel.isEmpty ? (n.requestedModel.isEmpty ? "unavailable" : n.requestedModel) : a.plannedModel,
                assignedRuntime: a.worker?.kind.displayName ?? "unavailable",
                actualMachine: a.worker?.host ?? (n.machineID.isEmpty ? "unavailable" : n.machineID),
                actualProvider: a.worker?.cloudProviderID ?? a.worker?.host ?? (n.providerID.isEmpty ? "unavailable" : n.providerID),
                actualModel: a.worker?.model ?? (n.actualModel.isEmpty ? "unavailable" : n.actualModel),
                actualRuntime: a.worker?.kind.displayName ?? (n.runtimeKind.isEmpty ? "unavailable" : n.runtimeKind),
                schedulingDecision: n.wasSubstituted ? "fallback_reroute" : "primary_assignment",
                routingRationale: n.fallbackReason.isEmpty ? "Selected by WorkerPool" : n.fallbackReason,
                completeInputPrompt: a.inputPrompt.isEmpty ? a.task : a.inputPrompt,
                injectedProjectContext: baseRecord.contract?.promptHeader ?? "not_collected",
                accessibleSourceReferences: baseRecord.inspectedFiles,
                rawProviderResponse: a.rawResponse.isEmpty ? (a.output.isEmpty ? "not_collected" : a.output) : a.rawResponse,
                parsedAndNormalizedOutput: a.output.isEmpty ? n.detail : a.output,
                privateReasoningStatus: "not_exposed_by_provider_api",
                commandsExecuted: a.commandsExecuted,
                startTimeUTC: startUTC,
                endTimeUTC: endUTC,
                relativeStartSeconds: n.startedAt ?? 0,
                relativeEndSeconds: n.finishedAt ?? time,
                durationSeconds: durSec,
                queueTimeSeconds: qSec,
                totalTokens: a.tokens,
                tokensMeasured: n.tokensAreMeasured,
                retryAttempts: max(0, a.attempt - 1),
                previousFailureDetails: n.attemptHistory,
                stateTransitionHistory: n.substitutionLineage,
                validationResults: n.verificationLabel.isEmpty ? [] : [n.verificationLabel],
                errors: (n.status == .failed || n.status == .blocked || !n.failureCategory.isEmpty)
                    ? ([n.failureCategory, n.detail].filter { !$0.isEmpty })
                    : [],
                upstreamDependencies: n.deps.isEmpty ? ["prompt"] : n.deps,
                artifactReferences: n.artifacts,
                logs: a.log
            ))
        }

        // Ensure Verifier & Acceptance Gate nodes are always represented
        if !liveNodes.contains(where: { $0.nodeID == "verifier" }) {
            let ver = baseRecord.latest?.verification
            liveNodes.append(CanonicalNodeDiagnosticRecord(
                nodeID: "verifier",
                runID: runID,
                projectID: projID,
                projectUUID: projUUID,
                parentNodeID: "synth",
                nodeType: .verifier,
                role: "verifier",
                title: "Deterministic Verifier",
                assignedObjective: "Verify citations, domain grounding, and mandatory integrity gates",
                status: ver?.verdict.rawValue ?? "Pending",
                repository: repoPath,
                branch: branch,
                commitSHA: commit,
                workingDirectory: repoPath,
                assignedMachine: "control_plane",
                assignedProvider: "deterministic",
                assignedModel: "DeliverableVerifier",
                assignedRuntime: "FleetCore",
                actualMachine: "control_plane",
                actualProvider: "deterministic",
                actualModel: "DeliverableVerifier",
                actualRuntime: "FleetCore",
                schedulingDecision: "deterministic_gate",
                routingRationale: "Authoritative deterministic verification",
                rawProviderResponse: "not_applicable",
                parsedAndNormalizedOutput: baseRecord.verifierVerdictSummary,
                privateReasoningStatus: "not_applicable",
                structuredFindings: (ver?.verifiedFindings ?? []).map {
                    CanonicalNodeFindingCitation(summary: $0.summary, file: $0.file, line: $0.line, isVerifiedAgainstInspectedSource: true)
                },
                citations: ver?.verifiedReferences ?? [],
                validationResults: (ver?.violations ?? []).map { "\($0.gate.rawValue): \($0.detail)" },
                errors: (ver?.violations ?? []).map { "\($0.gate.rawValue): \($0.detail)" },
                upstreamDependencies: ["synth"]
            ))
        }

        let hostInventory: [CanonicalWorkerInventoryEntry] = allHosts.flatMap { cfg, hs in
            hs.allModels.map { kind, m in
                CanonicalWorkerInventoryEntry(
                    workerID: "\(m.name)@\(cfg.id)",
                    hostID: cfg.id,
                    providerKind: kind.rawValue,
                    modelID: m.name,
                    capabilityClass: cfg.isLocal ? "control_plane_local" : "remote_inference",
                    isAvailable: hs.reachability.isOnline,
                    isSelected: workerPool.contains { $0.host == cfg.id && $0.model == m.name },
                    roleAssignment: cfg.isLocal ? "control_plane_only" : "worker",
                    healthNote: hs.reachability.isOnline ? "online" : "offline"
                )
            }
        }

        let cfg = CanonicalExecutionConfiguration(
            executionPattern: executionPattern.rawValue,
            budget: baseRecord.contract?.budget ?? ExecutionBudget(maxIterations: max(1, maxLoopIterations)),
            maxSubtasks: min(5, max(3, workerPool.count)),
            sequentialWorkers: executionPattern == .sequentialChain,
            macBookControlPlaneOnly: true,
            configurationFingerprint: configurationProvenance?.configurationFingerprint ?? "unavailable"
        )

        let objMax = baseRecord.contract?.budget.maxIterations ?? max(1, maxLoopIterations)
        var budgets = [objMax, maxLoopIterations]
        if let pMax = promptEvolutionMaxBudget { budgets.append(pMax) }
        let loopInv = CanonicalLoopCounterInventory(
            objectiveIteration: "\(max(1, baseRecord.iterations.count))/\(objMax)",
            flowLoopBudget: "\(currentLoopIteration)/\(maxLoopIterations)",
            promptEvolutionLoop: promptEvolutionLoopLabel,
            distinctMaxBudgets: Array(Set(budgets)).sorted()
        )

        return CanonicalExecutionSnapshot.build(
            from: baseRecord,
            liveNodes: liveNodes,
            availableModels: availableModels.map(\.label),
            workerInventory: hostInventory,
            configuration: cfg,
            illegalTransitions: phases.illegalTransitions,
            subagentAllocationsByHost: subagentCountsByHost,
            loopCounterInventory: loopInv,
            reportedUIProgressPercent: progressQuantification.percentComplete,
            accepted: accepted ?? isResultAccepted
        )
    }

    func beginResetting() {
        resetState = .resetting
        resetStepAcknowledgements = []
        stop()
    }

    func recordResetStepAcknowledgement(_ ack: ResetStepAcknowledgement) {
        resetStepAcknowledgements.append(ack)
    }

    func resetToReady(
        restoredPrompt: String,
        lineage: ExecutionLineageMetadata,
        report: ResetDiagnosticReport,
        archivedAttempts: [ArchivedExecutionAttemptRecord]
    ) {
        stop()
        agents = []
        stage = .idle
        isRunning = false
        currentLoopIteration = 1
        loopExitRequested = false
        isResultAccepted = false
        finalAnswer = nil
        problem = nil
        phases = OrchestrationPhaseMachine()
        objectiveRecord = nil
        activeExecutionContext = nil
        canonicalExecutionContext = nil
        eventSequenceByNode = [:]
        stageWorkers = [:]
        separatedArtifacts = SeparatedRunArtifacts()
        runVerificationStatus = .verificationPending

        executionGeneration = lineage.executionGeneration
        currentRunID = lineage.runID
        previousRunID = lineage.previousRunID
        rootRunID = lineage.rootRunID
        lastResetTimestampUTC = lineage.resetTimestampUTC
        lastResetReport = report
        self.archivedAttempts = archivedAttempts
        resetState = .ready
        authoritativeState = AuthoritativeWorkflowRunState(projectId: projectPath, runId: lineage.runID)
        _ = restoredPrompt
    }
}

/// What a stage's stream produced.
private struct StreamResult: Sendable {
    var content = ""
    var reasoning = ""
    var chunks = 0
    var sawUsage = false
}

/// Last time a stream produced anything, and whether its subprocess is still alive. Written
/// from the stream task and process callbacks, read by the watchdog.
private final class StreamActivityClock: @unchecked Sendable {
    private let lock = NSLock()
    private var last = Date()
    private var pid: Int32?
    private var _contentTokens = 0
    private var _reasoningTokens = 0

    func touch() { lock.withLock { last = Date() } }
    func recordContentTokens(_ count: Int) {
        lock.withLock {
            last = Date()
            _contentTokens += max(0, count)
        }
    }
    func recordReasoningTokens(_ count: Int) {
        lock.withLock {
            last = Date()
            _reasoningTokens += max(0, count)
        }
    }
    var contentTokens: Int { lock.withLock { _contentTokens } }
    var reasoningTokens: Int { lock.withLock { _reasoningTokens } }
    var age: TimeInterval { lock.withLock { Date().timeIntervalSince(last) } }
    func setProcess(_ pid: Int32?) { lock.withLock { self.pid = pid } }
    /// True unless we know the process id and the process is gone.
    var processAlive: Bool {
        guard let pid = lock.withLock({ pid }) else { return true }
        return kill(pid, 0) == 0
    }
}

private final class WatchdogStallSignal: @unchecked Sendable {
    private let lock = NSLock()
    private var reason: String?

    var stallReason: String? {
        lock.lock()
        defer { lock.unlock() }
        return reason
    }

    func markStalled(reason: String) {
        lock.lock()
        defer { lock.unlock() }
        self.reason = reason
    }
}
