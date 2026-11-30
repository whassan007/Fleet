import CryptoKit
import Foundation

// MARK: - 1. Canonical Availability, Correlation & 8 Separated Dimensions

public enum CanonicalFieldAvailability: Sendable, Equatable {
    case available(String)
    case unavailable
    case notApplicable
    case redacted
    case notCollected
    case notExposedByProviderAPI

    public var displayValue: String {
        switch self {
        case .available(let value):
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "not_collected" : value
        case .unavailable: return "unavailable"
        case .notApplicable: return "not_applicable"
        case .redacted: return "redacted"
        case .notCollected: return "not_collected"
        case .notExposedByProviderAPI: return "not_exposed_by_provider_api"
        }
    }

    public static func orUnavailable(_ value: String?) -> String {
        guard let v = value?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else {
            return "unavailable"
        }
        return value ?? "unavailable"
    }
}

public struct CanonicalCorrelationIdentity: Codable, Sendable, Equatable {
    public var projectID: String
    public var projectUUID: String
    public var projectName: String
    public var repositoryIdentity: String
    public var canonicalRepositoryPath: String
    public var branchName: String
    public var commitSHA: String
    public var worktreeID: String
    public var runID: String
    public var parentRunID: String?
    public var sessionID: String
    public var iterationID: String
    public var nodeID: String
    public var attemptID: String
    public var plannedWorkerID: String
    public var actualWorkerID: String
    public var plannedModelID: String
    public var actualModelID: String
    public var eventID: String
    public var evidenceIDs: [String]
    public var artifactIDs: [String]

    public init(
        projectID: String = "unavailable",
        projectUUID: String = "unavailable",
        projectName: String = "unavailable",
        repositoryIdentity: String = "unavailable",
        canonicalRepositoryPath: String = "unavailable",
        branchName: String = "unavailable",
        commitSHA: String = "unavailable",
        worktreeID: String = "main",
        runID: String,
        parentRunID: String? = nil,
        sessionID: String = "unavailable",
        iterationID: String = "iter-1",
        nodeID: String = "run",
        attemptID: String = "attempt-1",
        plannedWorkerID: String = "unavailable",
        actualWorkerID: String = "unavailable",
        plannedModelID: String = "unavailable",
        actualModelID: String = "unavailable",
        eventID: String = "",
        evidenceIDs: [String] = [],
        artifactIDs: [String] = []
    ) {
        self.projectID = projectID
        self.projectUUID = projectUUID
        self.projectName = projectName
        self.repositoryIdentity = repositoryIdentity
        self.canonicalRepositoryPath = canonicalRepositoryPath
        self.branchName = branchName
        self.commitSHA = commitSHA
        self.worktreeID = worktreeID
        self.runID = runID
        self.parentRunID = parentRunID
        self.sessionID = sessionID
        self.iterationID = iterationID
        self.nodeID = nodeID
        self.attemptID = attemptID
        self.plannedWorkerID = plannedWorkerID
        self.actualWorkerID = actualWorkerID
        self.plannedModelID = plannedModelID
        self.actualModelID = actualModelID
        self.eventID = eventID
        self.evidenceIDs = evidenceIDs
        self.artifactIDs = artifactIDs
    }
}

/// Strictly separates the 8 canonical execution/verification/acceptance dimensions so they are
/// never collapsed into a single misleading progress or success indicator.
public struct CanonicalSeparatedDimensions: Codable, Sendable, Equatable {
    public var executionCompletion: String
    public var taskCompletion: String
    public var evidenceCompleteness: String
    public var evidenceCompletenessFraction: Double?
    public var validationStatus: String
    public var criticVerdict: String
    public var objectiveAchievement: String
    public var acceptanceStatus: String
    public var releaseReadiness: String

    public init(
        executionCompletion: String,
        taskCompletion: String,
        evidenceCompleteness: String,
        evidenceCompletenessFraction: Double?,
        validationStatus: String,
        criticVerdict: String,
        objectiveAchievement: String,
        acceptanceStatus: String,
        releaseReadiness: String
    ) {
        self.executionCompletion = executionCompletion
        self.taskCompletion = taskCompletion
        self.evidenceCompleteness = evidenceCompleteness
        self.evidenceCompletenessFraction = evidenceCompletenessFraction
        self.validationStatus = validationStatus
        self.criticVerdict = criticVerdict
        self.objectiveAchievement = objectiveAchievement
        self.acceptanceStatus = acceptanceStatus
        self.releaseReadiness = releaseReadiness
    }

    public static func derive(
        record: ObjectiveRunRecord,
        nodes: [CanonicalNodeDiagnosticRecord],
        accepted: Bool = false,
        releaseChecksPassed: Bool? = nil
    ) -> CanonicalSeparatedDimensions {
        let stageNodes = nodes.filter {
            $0.nodeType != .result && $0.nodeType != .prompt && $0.nodeType != .acceptanceGate
        }
        let totalTasks = max(stageNodes.count, record.iterations.isEmpty ? 0 : 1)
        let failedTasks = stageNodes.filter {
            let s = $0.status.lowercased()
            return s == "failed" || s == "blocked"
        }.count
        let finishedTasks = stageNodes.filter {
            let s = $0.status.lowercased()
            return ["completed", "done", "verified", "learned", "skipped", "failed", "blocked"].contains(s)
        }.count

        let execComp: String
        if record.isActive {
            execComp = "IN_PROGRESS (\(finishedTasks)/\(max(1, totalTasks)) stages finished)"
        } else if totalTasks > 0 && finishedTasks >= totalTasks && failedTasks == 0 {
            execComp = "EXECUTED (\(finishedTasks)/\(totalTasks) stages executed)"
        } else if failedTasks > 0 {
            execComp = "EXECUTED_WITH_FAILURES (\(finishedTasks)/\(totalTasks) finished, \(failedTasks) failed)"
        } else {
            execComp = record.outcome.rawValue
        }

        let taskComp = totalTasks == 0
            ? "0 tasks recorded"
            : "\(max(0, finishedTasks - failedTasks))/\(totalTasks) tasks succeeded, \(failedTasks) failed"

        let latestV = record.latest?.verification
        let evFraction = record.latest?.metrics.evidenceCompleteness
        let criteriaSatisfied = latestV?.criteriaSatisfied.count ?? 0
        let criteriaTotal = (latestV?.criteriaSatisfied.count ?? 0) + (latestV?.criteriaOutstanding.count ?? 0)
        let evComp: String = {
            var parts: [String] = []
            if let f = evFraction {
                parts.append(String(format: "%.0f%% (%d/%d criteria proven)", f * 100, criteriaSatisfied, max(1, criteriaTotal)))
            } else {
                parts.append("0% (no supporting evidence)")
            }
            if record.kind == .codeReview {
                let cand = max(record.candidateFileCount, record.inspectedFiles.count)
                let pct = cand > 0 ? (Double(record.inspectedFiles.count) / Double(cand) * 100.0) : 0.0
                parts.append(String(format: "%d/%d source files inspected (%.2f%%)", record.inspectedFiles.count, cand, pct))
            }
            return parts.joined(separator: " · ")
        }()

        let validation: String = {
            if let v = latestV {
                return v.violations.isEmpty ? v.verdict.rawValue : "\(v.verdict.rawValue) (\(v.violations.map(\.gate.rawValue).joined(separator: ", ")))"
            }
            if let pre = record.preflight, !pre.passed {
                return "BLOCKED (preflight: \(pre.violations.map(\.gate.rawValue).joined(separator: ", ")))"
            }
            return record.isActive ? "RUNNING" : "NOT_RUN"
        }()

        let critic = record.criticVerdictSummary.isEmpty || record.criticVerdictSummary == "—"
            ? (record.isActive ? "PENDING" : "NOT_RUN")
            : record.criticVerdictSummary

        let objAch: String = {
            if record.outcome == .completed && latestV?.verdict == .passed && (latestV?.mandatoryGatesPassed ?? false) {
                return "ACHIEVED"
            }
            if record.outcome.isTerminal { return "NOT_ACHIEVED" }
            return "IN_PROGRESS"
        }()

        let acceptance: String = {
            if accepted { return "ACCEPTED" }
            if objAch == "ACHIEVED" && failedTasks == 0 { return "ELIGIBLE" }
            if record.outcome.isTerminal { return "BLOCKED" }
            return "PENDING"
        }()

        let release: String = {
            guard acceptance == "ACCEPTED" || acceptance == "ELIGIBLE" else {
                return acceptance == "BLOCKED" ? "BLOCKED" : "PENDING"
            }
            switch releaseChecksPassed {
            case .some(true): return acceptance == "ACCEPTED" ? "READY" : "ELIGIBLE"
            case .some(false): return "BLOCKED"
            case .none: return "PENDING"
            }
        }()

        return CanonicalSeparatedDimensions(
            executionCompletion: execComp,
            taskCompletion: taskComp,
            evidenceCompleteness: evComp,
            evidenceCompletenessFraction: evFraction,
            validationStatus: validation,
            criticVerdict: critic,
            objectiveAchievement: objAch,
            acceptanceStatus: acceptance,
            releaseReadiness: release
        )
    }
}

// MARK: - 2. Graph Node Types, Context Menu Actions & Full Node Diagnostic Record

public enum CanonicalGraphNodeType: String, Codable, Sendable, CaseIterable {
    case prompt = "prompt"
    case planner = "planner"
    case subtask = "subtask"
    case agent = "agent"
    case subagent = "subagent"
    case reviewer = "reviewer"
    case executor = "executor"
    case synthesizer = "synthesizer"
    case critic = "critic"
    case verifier = "verifier"
    case acceptanceGate = "acceptance_gate"
    case result = "result"
    case retryAndRecovery = "retry_and_recovery"
    case customWorkflowNode = "custom_workflow_node"

    public var displayName: String {
        switch self {
        case .prompt: return "Prompt"
        case .planner: return "Planner"
        case .subtask: return "Subtask"
        case .agent: return "Agent"
        case .subagent: return "Subagent"
        case .reviewer: return "Reviewer"
        case .executor: return "Executor"
        case .synthesizer: return "Synthesizer"
        case .critic: return "Critic"
        case .verifier: return "Verifier"
        case .acceptanceGate: return "Acceptance Gate"
        case .result: return "Result"
        case .retryAndRecovery: return "Retry & Recovery"
        case .customWorkflowNode: return "Custom Workflow Node"
        }
    }

    public static func infer(nodeID: String, title: String, objectiveKind: ObjectiveKind? = nil) -> CanonicalGraphNodeType {
        let lowerID = nodeID.lowercased()
        let lowerTitle = title.lowercased()
        if lowerID == "prompt" || lowerID == "pump" { return .prompt }
        if lowerID == "planner" || lowerTitle.contains("planner") { return .planner }
        if lowerID == "synth" || lowerTitle.contains("synthesizer") || lowerTitle.contains("comparator") { return .synthesizer }
        if lowerID == "critic" || lowerTitle.contains("critic") || lowerTitle.contains("adjudicator") { return .critic }
        if lowerID == "verifier" || lowerTitle.contains("verifier") { return .verifier }
        if lowerID == "acceptance_gate" || lowerID.contains("gate") || lowerTitle.contains("acceptance") { return .acceptanceGate }
        if lowerID == "result" { return .result }
        if lowerID.contains("retry") || lowerID.contains("recover") { return .retryAndRecovery }
        if lowerID.hasPrefix("w") || lowerID.hasPrefix("r") {
            if objectiveKind == .codeReview || lowerTitle.contains("review") { return .reviewer }
            return .subagent
        }
        if lowerID.hasPrefix("step-") { return .executor }
        if lowerTitle.contains("subtask") { return .subtask }
        if lowerTitle.contains("agent") { return .agent }
        return .customWorkflowNode
    }
}

public enum NodeDiagnosticCopyAction: String, Codable, Sendable, CaseIterable, Identifiable {
    case copyAllNodeDetails = "node.copyAllDetails"
    case copyInputPrompt = "node.copyInputPrompt"
    case copyRawModelResponse = "node.copyRawModelResponse"
    case copyParsedOutput = "node.copyParsedOutput"
    case copyNodeLogs = "node.copyNodeLogs"
    case copyEvidence = "node.copyEvidence"
    case copyExecutionMetrics = "node.copyExecutionMetrics"
    case copyErrorDetails = "node.copyErrorDetails"
    case exportNodeAsJSON = "node.exportJSON"
    case inspectUpstreamDependencies = "node.inspectUpstreamDependencies"
    case inspectDownstreamDependencies = "node.inspectDownstreamDependencies"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .copyAllNodeDetails: return "Copy All Node Details"
        case .copyInputPrompt: return "Copy Input Prompt"
        case .copyRawModelResponse: return "Copy Raw Model Response"
        case .copyParsedOutput: return "Copy Parsed Output"
        case .copyNodeLogs: return "Copy Node Logs"
        case .copyEvidence: return "Copy Evidence"
        case .copyExecutionMetrics: return "Copy Execution Metrics"
        case .copyErrorDetails: return "Copy Error Details"
        case .exportNodeAsJSON: return "Export Node as JSON"
        case .inspectUpstreamDependencies: return "Inspect Upstream Dependencies"
        case .inspectDownstreamDependencies: return "Inspect Downstream Dependencies"
        }
    }

    public var systemImage: String {
        switch self {
        case .copyAllNodeDetails: return "doc.on.doc.fill"
        case .copyInputPrompt: return "text.cursor"
        case .copyRawModelResponse: return "chevron.left.forwardslash.chevron.right"
        case .copyParsedOutput: return "doc.plaintext"
        case .copyNodeLogs: return "list.bullet.rectangle"
        case .copyEvidence: return "checkmark.seal"
        case .copyExecutionMetrics: return "speedometer"
        case .copyErrorDetails: return "exclamationmark.triangle"
        case .exportNodeAsJSON: return "curlybraces"
        case .inspectUpstreamDependencies: return "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left"
        case .inspectDownstreamDependencies: return "arrow.down.right.circle"
        }
    }
}

public struct CanonicalNodeCommandRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(startedAtUTC)|\(command)" }
    public var command: String
    public var arguments: [String]
    public var workingDirectory: String
    public var exitCode: Int32
    public var stdout: String
    public var stderr: String
    public var startedAtUTC: String
    public var durationMs: Double

    public init(
        command: String,
        arguments: [String] = [],
        workingDirectory: String = "not_collected",
        exitCode: Int32 = 0,
        stdout: String = "",
        stderr: String = "",
        startedAtUTC: String = ExactTimestampFormatter.utcISO8601(),
        durationMs: Double = 0
    ) {
        self.command = command
        self.arguments = arguments
        self.workingDirectory = workingDirectory
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.startedAtUTC = startedAtUTC
        self.durationMs = durationMs
    }
}

public struct CanonicalNodeToolCallRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(timestampUTC)|\(toolName)" }
    public var toolName: String
    public var argumentsJSON: String
    public var resultText: String
    public var succeeded: Bool
    public var timestampUTC: String

    public init(
        toolName: String,
        argumentsJSON: String = "{}",
        resultText: String = "",
        succeeded: Bool = true,
        timestampUTC: String = ExactTimestampFormatter.utcISO8601()
    ) {
        self.toolName = toolName
        self.argumentsJSON = argumentsJSON
        self.resultText = resultText
        self.succeeded = succeeded
        self.timestampUTC = timestampUTC
    }
}

public struct CanonicalNodeFindingCitation: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(file):\(line.map(String.init) ?? "-"):\(summary.prefix(24))" }
    public var findingID: String
    public var summary: String
    public var file: String
    public var line: Int?
    public var isVerifiedAgainstInspectedSource: Bool
    public var verificationNote: String

    public init(
        findingID: String = UUID().uuidString,
        summary: String,
        file: String,
        line: Int? = nil,
        isVerifiedAgainstInspectedSource: Bool,
        verificationNote: String? = nil
    ) {
        self.findingID = findingID
        self.summary = summary
        self.file = file
        self.line = line
        self.isVerifiedAgainstInspectedSource = isVerifiedAgainstInspectedSource
        self.verificationNote = verificationNote ?? (isVerifiedAgainstInspectedSource ? "VERIFIED_AGAINST_INSPECTED_SOURCE" : "UNVERIFIED")
    }
}

public struct CanonicalNodeAttemptDiagnostic: Codable, Sendable, Equatable, Identifiable {
    public var id: String { attemptID }
    public var attemptNumber: Int
    public var attemptID: String
    public var plannedMachine: String
    public var plannedProvider: String
    public var plannedModel: String
    public var actualMachine: String
    public var actualProvider: String
    public var actualModel: String
    public var runtime: String
    public var startedAtUTC: String
    public var endedAtUTC: String
    public var durationSeconds: Double
    public var inputTokens: Int?
    public var outputTokens: Int?
    public var rawResponse: String
    public var parsedOutput: String
    public var status: String
    public var errorMessage: String?
    public var failureCode: String?

    public init(
        attemptNumber: Int,
        attemptID: String = UUID().uuidString,
        plannedMachine: String = "unavailable",
        plannedProvider: String = "unavailable",
        plannedModel: String = "unavailable",
        actualMachine: String = "unavailable",
        actualProvider: String = "unavailable",
        actualModel: String = "unavailable",
        runtime: String = "unavailable",
        startedAtUTC: String = ExactTimestampFormatter.utcISO8601(),
        endedAtUTC: String = "not_finished",
        durationSeconds: Double = 0,
        inputTokens: Int? = nil,
        outputTokens: Int? = nil,
        rawResponse: String = "not_collected",
        parsedOutput: String = "not_collected",
        status: String = "unknown",
        errorMessage: String? = nil,
        failureCode: String? = nil
    ) {
        self.attemptNumber = attemptNumber
        self.attemptID = attemptID
        self.plannedMachine = plannedMachine
        self.plannedProvider = plannedProvider
        self.plannedModel = plannedModel
        self.actualMachine = actualMachine
        self.actualProvider = actualProvider
        self.actualModel = actualModel
        self.runtime = runtime
        self.startedAtUTC = startedAtUTC
        self.endedAtUTC = endedAtUTC
        self.durationSeconds = durationSeconds
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.rawResponse = rawResponse
        self.parsedOutput = parsedOutput
        self.status = status
        self.errorMessage = errorMessage
        self.failureCode = failureCode
    }
}

public struct CanonicalNodeDiagnosticRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { nodeID }

    // Identity & correlation
    public var nodeID: String
    public var runID: String
    public var projectID: String
    public var projectUUID: String
    public var parentNodeID: String?
    public var iterationID: String
    public var attemptID: String

    // Role & objective
    public var nodeType: CanonicalGraphNodeType
    public var role: String
    public var title: String
    public var assignedObjective: String
    public var status: String

    // Repo & workspace
    public var repository: String
    public var branch: String
    public var commitSHA: String
    public var workingDirectory: String

    // Planned vs actual execution assignment
    public var assignedMachine: String
    public var assignedProvider: String
    public var assignedModel: String
    public var assignedRuntime: String
    public var actualMachine: String
    public var actualProvider: String
    public var actualModel: String
    public var actualRuntime: String
    public var schedulingDecision: String
    public var routingRationale: String

    // Prompts & context
    public var completeInputPrompt: String
    public var injectedProjectContext: String
    public var accessibleSourceReferences: [String]

    // Responses & outputs (raw survives parse failures; private reasoning never fabricated)
    public var rawProviderResponse: String
    public var parsedAndNormalizedOutput: String
    public var privateReasoningStatus: String
    public var structuredFindings: [CanonicalNodeFindingCitation]
    public var citations: [String]

    // Tools, files & commands
    public var toolCalls: [CanonicalNodeToolCallRecord]
    public var filesAccessed: [String]
    public var filesModified: [String]
    public var filesCreated: [String]
    public var commandsExecuted: [CanonicalNodeCommandRecord]

    // Timing & tokens
    public var startTimeUTC: String
    public var endTimeUTC: String
    public var relativeStartSeconds: Double
    public var relativeEndSeconds: Double
    public var durationSeconds: Double
    public var queueTimeSeconds: Double
    public var inputTokens: Int?
    public var outputTokens: Int?
    public var totalTokens: Int
    public var tokensMeasured: Bool
    public var contextWindowTokens: Int?
    public var contextWindowUtilizationPercent: Double?
    public var contextUtilizationNote: String

    // Retries, transitions & validation
    public var retryAttempts: Int
    public var previousFailureDetails: [String]
    public var attemptHistory: [CanonicalNodeAttemptDiagnostic]
    public var stateTransitionHistory: [String]
    public var validationResults: [String]
    public var acceptanceResults: [String]
    public var errors: [String]
    public var warnings: [String]
    public var stackTraces: [String]

    // Graph & evidence
    public var upstreamDependencies: [String]
    public var downstreamDependencies: [String]
    public var associatedEvidenceIDs: [String]
    public var artifactReferences: [String]
    public var logs: [String]

    public init(
        nodeID: String,
        runID: String,
        projectID: String,
        projectUUID: String = "unavailable",
        parentNodeID: String? = nil,
        iterationID: String = "iter-1",
        attemptID: String = "attempt-1",
        nodeType: CanonicalGraphNodeType,
        role: String,
        title: String,
        assignedObjective: String,
        status: String,
        repository: String = "unavailable",
        branch: String = "unavailable",
        commitSHA: String = "unavailable",
        workingDirectory: String = "unavailable",
        assignedMachine: String = "unavailable",
        assignedProvider: String = "unavailable",
        assignedModel: String = "unavailable",
        assignedRuntime: String = "unavailable",
        actualMachine: String = "unavailable",
        actualProvider: String = "unavailable",
        actualModel: String = "unavailable",
        actualRuntime: String = "unavailable",
        schedulingDecision: String = "not_collected",
        routingRationale: String = "not_collected",
        completeInputPrompt: String = "not_collected",
        injectedProjectContext: String = "not_collected",
        accessibleSourceReferences: [String] = [],
        rawProviderResponse: String = "not_collected",
        parsedAndNormalizedOutput: String = "not_collected",
        privateReasoningStatus: String = "not_exposed_by_provider_api",
        structuredFindings: [CanonicalNodeFindingCitation] = [],
        citations: [String] = [],
        toolCalls: [CanonicalNodeToolCallRecord] = [],
        filesAccessed: [String] = [],
        filesModified: [String] = [],
        filesCreated: [String] = [],
        commandsExecuted: [CanonicalNodeCommandRecord] = [],
        startTimeUTC: String = "not_started",
        endTimeUTC: String = "not_finished",
        relativeStartSeconds: Double = 0,
        relativeEndSeconds: Double = 0,
        durationSeconds: Double = 0,
        queueTimeSeconds: Double = 0,
        inputTokens: Int? = nil,
        outputTokens: Int? = nil,
        totalTokens: Int = 0,
        tokensMeasured: Bool = false,
        contextWindowTokens: Int? = nil,
        contextWindowUtilizationPercent: Double? = nil,
        contextUtilizationNote: String = "unavailable",
        retryAttempts: Int = 0,
        previousFailureDetails: [String] = [],
        attemptHistory: [CanonicalNodeAttemptDiagnostic] = [],
        stateTransitionHistory: [String] = [],
        validationResults: [String] = [],
        acceptanceResults: [String] = [],
        errors: [String] = [],
        warnings: [String] = [],
        stackTraces: [String] = [],
        upstreamDependencies: [String] = [],
        downstreamDependencies: [String] = [],
        associatedEvidenceIDs: [String] = [],
        artifactReferences: [String] = [],
        logs: [String] = []
    ) {
        self.nodeID = nodeID
        self.runID = runID
        self.projectID = projectID
        self.projectUUID = projectUUID
        self.parentNodeID = parentNodeID
        self.iterationID = iterationID
        self.attemptID = attemptID
        self.nodeType = nodeType
        self.role = role
        self.title = title
        self.assignedObjective = assignedObjective
        self.status = status
        self.repository = repository
        self.branch = branch
        self.commitSHA = commitSHA
        self.workingDirectory = workingDirectory
        self.assignedMachine = assignedMachine
        self.assignedProvider = assignedProvider
        self.assignedModel = assignedModel
        self.assignedRuntime = assignedRuntime
        self.actualMachine = actualMachine
        self.actualProvider = actualProvider
        self.actualModel = actualModel
        self.actualRuntime = actualRuntime
        self.schedulingDecision = schedulingDecision
        self.routingRationale = routingRationale
        self.completeInputPrompt = completeInputPrompt
        self.injectedProjectContext = injectedProjectContext
        self.accessibleSourceReferences = accessibleSourceReferences
        self.rawProviderResponse = rawProviderResponse
        self.parsedAndNormalizedOutput = parsedAndNormalizedOutput
        self.privateReasoningStatus = privateReasoningStatus
        self.structuredFindings = structuredFindings
        self.citations = citations
        self.toolCalls = toolCalls
        self.filesAccessed = filesAccessed
        self.filesModified = filesModified
        self.filesCreated = filesCreated
        self.commandsExecuted = commandsExecuted
        self.startTimeUTC = startTimeUTC
        self.endTimeUTC = endTimeUTC
        self.relativeStartSeconds = relativeStartSeconds
        self.relativeEndSeconds = relativeEndSeconds
        self.durationSeconds = durationSeconds
        self.queueTimeSeconds = queueTimeSeconds
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.totalTokens = totalTokens
        self.tokensMeasured = tokensMeasured
        self.contextWindowTokens = contextWindowTokens
        self.contextWindowUtilizationPercent = contextWindowUtilizationPercent
        self.contextUtilizationNote = contextUtilizationNote
        self.retryAttempts = retryAttempts
        self.previousFailureDetails = previousFailureDetails
        self.attemptHistory = attemptHistory
        self.stateTransitionHistory = stateTransitionHistory
        self.validationResults = validationResults
        self.acceptanceResults = acceptanceResults
        self.errors = errors
        self.warnings = warnings
        self.stackTraces = stackTraces
        self.upstreamDependencies = upstreamDependencies
        self.downstreamDependencies = downstreamDependencies
        self.associatedEvidenceIDs = associatedEvidenceIDs
        self.artifactReferences = artifactReferences
        self.logs = logs
    }

    /// The node failed or was blocked but nothing recorded why.
    public var isMissingErrorMessage: Bool {
        ["failed", "blocked"].contains(status.lowercased()) && errors.isEmpty
    }

    public func redacted() -> CanonicalNodeDiagnosticRecord {
        var copy = self
        copy.completeInputPrompt = DiagnosticSecretRedactor.redact(completeInputPrompt).redactedText
        copy.injectedProjectContext = DiagnosticSecretRedactor.redact(injectedProjectContext).redactedText
        copy.rawProviderResponse = DiagnosticSecretRedactor.redact(rawProviderResponse).redactedText
        copy.parsedAndNormalizedOutput = DiagnosticSecretRedactor.redact(parsedAndNormalizedOutput).redactedText
        copy.logs = logs.map { DiagnosticSecretRedactor.redact($0).redactedText }
        copy.errors = errors.map { DiagnosticSecretRedactor.redact($0).redactedText }
        copy.warnings = warnings.map { DiagnosticSecretRedactor.redact($0).redactedText }
        copy.stackTraces = stackTraces.map { DiagnosticSecretRedactor.redact($0).redactedText }
        copy.previousFailureDetails = previousFailureDetails.map { DiagnosticSecretRedactor.redact($0).redactedText }
        copy.commandsExecuted = commandsExecuted.map { cmd in
            var c = cmd
            c.command = DiagnosticSecretRedactor.redact(cmd.command).redactedText
            c.arguments = cmd.arguments.map { DiagnosticSecretRedactor.redact($0).redactedText }
            c.stdout = DiagnosticSecretRedactor.redact(cmd.stdout).redactedText
            c.stderr = DiagnosticSecretRedactor.redact(cmd.stderr).redactedText
            return c
        }
        copy.toolCalls = toolCalls.map { tc in
            var t = tc
            t.argumentsJSON = DiagnosticSecretRedactor.redact(tc.argumentsJSON).redactedText
            t.resultText = DiagnosticSecretRedactor.redact(tc.resultText).redactedText
            return t
        }
        copy.attemptHistory = attemptHistory.map { att in
            var a = att
            a.rawResponse = DiagnosticSecretRedactor.redact(att.rawResponse).redactedText
            a.parsedOutput = DiagnosticSecretRedactor.redact(att.parsedOutput).redactedText
            a.errorMessage = att.errorMessage.map { DiagnosticSecretRedactor.redact($0).redactedText }
            return a
        }
        return copy
    }

    public func toJSONString(redact: Bool = true) -> String {
        let target = redact ? self.redacted() : self
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(target), let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    public func toMarkdown(redact: Bool = true) -> String {
        let n = redact ? self.redacted() : self
        let inTok = n.inputTokens.map(String.init) ?? "unavailable"
        let outTok = n.outputTokens.map(String.init) ?? "unavailable"
        let ctxWin = n.contextWindowTokens.map(String.init) ?? "unavailable"
        let ctxPct = n.contextWindowUtilizationPercent.map { String(format: "%.1f%%", $0) } ?? n.contextUtilizationNote
        var lines: [String] = [
            "### Node: \(n.title) (`\(n.nodeID)`)",
            "- **Type / Role**: `\(n.nodeType.displayName)` / `\(n.role)` · **Status**: `\(n.status)`",
            "- **Correlation**: Run `\(n.runID)` · Project `\(n.projectID)` (`\(n.projectUUID)`) · Parent `\(n.parentNodeID ?? "none")` · Iteration `\(n.iterationID)` · Attempt `\(n.attemptID)`",
            "- **Objective**: \(n.assignedObjective)",
            "- **Repository**: `\(n.repository)` · Branch `\(n.branch)` @ `\(n.commitSHA)` · Workdir `\(n.workingDirectory)`",
            "- **Planned Assignment**: Machine `\(n.assignedMachine)` · Provider `\(n.assignedProvider)` · Model `\(n.assignedModel)` · Runtime `\(n.assignedRuntime)`",
            "- **Actual Execution**: Machine `\(n.actualMachine)` · Provider `\(n.actualProvider)` · Model `\(n.actualModel)` · Runtime `\(n.actualRuntime)`",
            "- **Scheduling & Routing**: \(n.schedulingDecision) — \(n.routingRationale)",
            "- **Timing**: \(n.startTimeUTC == "not_started" ? "Start `not recorded` · End `\(n.endTimeUTC)` · Duration not recorded" : "Start `\(n.startTimeUTC)` (+\(String(format: "%.2fs", n.relativeStartSeconds))) · End `\(n.endTimeUTC)` (+\(String(format: "%.2fs", n.relativeEndSeconds))) · Duration \(String(format: "%.2fs", n.durationSeconds))") · Queue \(String(format: "%.2fs", n.queueTimeSeconds))",
            "- **Tokens & Context**: Total \(n.totalTokens) (\(n.tokensMeasured ? "measured" : "estimated")) · Input \(inTok) · Output \(outTok) · Context Window \(ctxWin) · Utilization \(ctxPct)",
            "- **Private Reasoning**: `\(n.privateReasoningStatus)`",
            "- **Upstream Dependencies**: \(n.upstreamDependencies.isEmpty ? "none" : n.upstreamDependencies.joined(separator: ", "))",
            "- **Downstream Dependencies**: \(n.downstreamDependencies.isEmpty ? "none" : n.downstreamDependencies.joined(separator: ", "))",
            "",
            "#### Complete Input Prompt",
            "```",
            n.completeInputPrompt,
            "```",
            "",
            "#### Injected Project Context & Accessible Sources",
            n.injectedProjectContext,
            n.accessibleSourceReferences.isEmpty ? "- Accessible Source References: none" : "- Accessible Source References (\(n.accessibleSourceReferences.count)): " + n.accessibleSourceReferences.joined(separator: ", "),
            "",
            "#### Raw Provider Response",
            "```",
            n.rawProviderResponse,
            "```",
            "",
            "#### Parsed & Normalized Output",
            "```",
            n.parsedAndNormalizedOutput,
            "```"
        ]
        if !n.structuredFindings.isEmpty || !n.citations.isEmpty {
            lines.append("")
            lines.append("#### Findings & Citations")
            for f in n.structuredFindings {
                let loc = f.line.map { "\(f.file):\($0)" } ?? f.file
                lines.append("- [\(f.verificationNote)] `\(loc)` — \(f.summary)")
            }
            if !n.citations.isEmpty {
                lines.append("- Citations: \(n.citations.joined(separator: ", "))")
            }
        }
        if !n.commandsExecuted.isEmpty || !n.toolCalls.isEmpty || !n.filesAccessed.isEmpty || !n.filesModified.isEmpty || !n.filesCreated.isEmpty {
            lines.append("")
            lines.append("#### Files, Commands & Tool Calls")
            lines.append("- Files Accessed: \(n.filesAccessed.isEmpty ? "none" : n.filesAccessed.joined(separator: ", "))")
            lines.append("- Files Modified: \(n.filesModified.isEmpty ? "none" : n.filesModified.joined(separator: ", "))")
            lines.append("- Files Created: \(n.filesCreated.isEmpty ? "none" : n.filesCreated.joined(separator: ", "))")
            for c in n.commandsExecuted {
                lines.append("- Command `\(c.command) \(c.arguments.joined(separator: " "))` (exit \(c.exitCode), \(Int(c.durationMs))ms)")
                if !c.stdout.isEmpty { lines.append("  - stdout: `\(c.stdout.prefix(500))`") }
                if !c.stderr.isEmpty { lines.append("  - stderr: `\(c.stderr.prefix(500))`") }
            }
            for tc in n.toolCalls {
                lines.append("- Tool `\(tc.toolName)` (ok=\(tc.succeeded)): args=`\(tc.argumentsJSON)` result=`\(tc.resultText.prefix(300))`")
            }
        }
        if n.retryAttempts > 0 || !n.previousFailureDetails.isEmpty || !n.stateTransitionHistory.isEmpty || !n.attemptHistory.isEmpty {
            lines.append("")
            lines.append("#### Retries & State Transitions")
            lines.append("- Retry Attempts: \(n.retryAttempts)")
            for f in n.previousFailureDetails { lines.append("  - Failure: \(f)") }
            for a in n.attemptHistory {
                lines.append("  - Attempt \(a.attemptNumber) status=`\(a.status)` error: \(a.errorMessage ?? "not recorded")")
            }
            for st in n.stateTransitionHistory { lines.append("  - Transition: \(st)") }
        }
        if !n.validationResults.isEmpty || !n.acceptanceResults.isEmpty || !n.associatedEvidenceIDs.isEmpty || !n.artifactReferences.isEmpty {
            lines.append("")
            lines.append("#### Validation, Acceptance & Artifacts")
            if !n.validationResults.isEmpty { lines.append("- Validation: \(n.validationResults.joined(separator: "; "))") }
            if !n.acceptanceResults.isEmpty { lines.append("- Acceptance: \(n.acceptanceResults.joined(separator: "; "))") }
            if !n.associatedEvidenceIDs.isEmpty { lines.append("- Evidence IDs: \(n.associatedEvidenceIDs.joined(separator: ", "))") }
            if !n.artifactReferences.isEmpty { lines.append("- Artifacts: \(n.artifactReferences.joined(separator: ", "))") }
        }
        if !n.errors.isEmpty || !n.warnings.isEmpty || !n.stackTraces.isEmpty || n.isMissingErrorMessage {
            lines.append("")
            lines.append("#### Errors, Warnings & Stack Traces")
            for e in n.errors { lines.append("- ERROR: \(e)") }
            if n.isMissingErrorMessage { lines.append("- ERROR: message not recorded") }
            for w in n.warnings { lines.append("- WARNING: \(w)") }
            for st in n.stackTraces { lines.append("```\n\(st)\n```") }
        }
        if !n.logs.isEmpty {
            lines.append("")
            lines.append("#### Node Logs (\(n.logs.count))")
            lines.append("```")
            lines.append(contentsOf: n.logs)
            lines.append("```")
        }
        return lines.joined(separator: "\n")
    }

    public func copyPayload(for action: NodeDiagnosticCopyAction, redact: Bool = true) -> String {
        let n = redact ? self.redacted() : self
        switch action {
        case .copyAllNodeDetails:
            return n.toMarkdown(redact: false)
        case .copyInputPrompt:
            return """
            # Input Prompt — \(n.title) (`\(n.nodeID)`)
            Run: \(n.runID) · Model: \(n.actualModel) @ \(n.actualMachine)

            ## Injected Project Context
            \(n.injectedProjectContext)

            ## Complete Input Prompt
            \(n.completeInputPrompt)
            """
        case .copyRawModelResponse:
            return n.rawProviderResponse
        case .copyParsedOutput:
            return n.parsedAndNormalizedOutput
        case .copyNodeLogs:
            return n.logs.isEmpty ? "No logs recorded for \(n.nodeID)." : n.logs.joined(separator: "\n")
        case .copyEvidence:
            var parts: [String] = []
            parts.append("Evidence IDs: \(n.associatedEvidenceIDs.isEmpty ? "none" : n.associatedEvidenceIDs.joined(separator: ", "))")
            parts.append("Accessible Sources: \(n.accessibleSourceReferences.isEmpty ? "none" : n.accessibleSourceReferences.joined(separator: ", "))")
            parts.append("Validation Results: \(n.validationResults.isEmpty ? "none" : n.validationResults.joined(separator: "; "))")
            parts.append("Acceptance Results: \(n.acceptanceResults.isEmpty ? "none" : n.acceptanceResults.joined(separator: "; "))")
            parts.append("Citations: \(n.citations.isEmpty ? "none" : n.citations.joined(separator: ", "))")
            parts.append("Structured Findings (\(n.structuredFindings.count)):")
            for f in n.structuredFindings {
                parts.append("- [\(f.verificationNote)] \(f.file)\(f.line.map { ":\($0)" } ?? "") — \(f.summary)")
            }
            return parts.joined(separator: "\n")
        case .copyExecutionMetrics:
            return [
                "Node: \(n.title) (\(n.nodeID))",
                "Status: \(n.status)",
                "Planned: \(n.assignedModel) @ \(n.assignedMachine) (\(n.assignedProvider) / \(n.assignedRuntime))",
                "Actual: \(n.actualModel) @ \(n.actualMachine) (\(n.actualProvider) / \(n.actualRuntime))",
                n.startTimeUTC == "not_started" ? "Start: not recorded" : "Start: \(n.startTimeUTC) (+\(String(format: "%.2fs", n.relativeStartSeconds)))",
                "End: \(n.endTimeUTC) (+\(String(format: "%.2fs", n.relativeEndSeconds)))",
                "Duration: \(String(format: "%.2fs", n.durationSeconds))",
                "Queue Time: \(String(format: "%.2fs", n.queueTimeSeconds))",
                "Tokens: \(n.totalTokens) (\(n.tokensMeasured ? "measured" : "estimated")) [in=\(n.inputTokens.map(String.init) ?? "unavailable"), out=\(n.outputTokens.map(String.init) ?? "unavailable")]",
                "Context Window: \(n.contextWindowTokens.map(String.init) ?? "unavailable") · Utilization: \(n.contextWindowUtilizationPercent.map { String(format: "%.1f%%", $0) } ?? n.contextUtilizationNote)",
                "Retries: \(n.retryAttempts)"
            ].joined(separator: "\n")
        case .copyErrorDetails:
            var parts: [String] = [
                "Node: \(n.title) (\(n.nodeID)) · Status: \(n.status)"
            ]
            if n.errors.isEmpty && n.warnings.isEmpty && n.previousFailureDetails.isEmpty && n.stackTraces.isEmpty {
                parts.append("No errors, warnings, or stack traces recorded for this node.")
            } else {
                if !n.errors.isEmpty { parts.append("Errors:\n" + n.errors.map { "- \($0)" }.joined(separator: "\n")) }
                if !n.warnings.isEmpty { parts.append("Warnings:\n" + n.warnings.map { "- \($0)" }.joined(separator: "\n")) }
                if !n.previousFailureDetails.isEmpty { parts.append("Previous Failures:\n" + n.previousFailureDetails.map { "- \($0)" }.joined(separator: "\n")) }
                if !n.stackTraces.isEmpty { parts.append("Stack Traces:\n" + n.stackTraces.joined(separator: "\n")) }
            }
            return parts.joined(separator: "\n\n")
        case .exportNodeAsJSON:
            return n.toJSONString(redact: false)
        case .inspectUpstreamDependencies:
            return n.upstreamDependencies.isEmpty
                ? "Node \(n.nodeID) has no upstream dependencies."
                : "Upstream dependencies of \(n.nodeID):\n" + n.upstreamDependencies.map { "- \($0)" }.joined(separator: "\n")
        case .inspectDownstreamDependencies:
            return n.downstreamDependencies.isEmpty
                ? "Node \(n.nodeID) has no downstream dependencies."
                : "Downstream dependencies of \(n.nodeID):\n" + n.downstreamDependencies.map { "- \($0)" }.joined(separator: "\n")
        }
    }
}

// MARK: - 3. Privacy & Secret Redaction Engine

public struct RedactionAuditSummary: Codable, Sendable, Equatable {
    public var totalRedactions: Int
    public var countsByCategory: [String: Int]

    public init(totalRedactions: Int = 0, countsByCategory: [String: Int] = [:]) {
        self.totalRedactions = totalRedactions
        self.countsByCategory = countsByCategory
    }

    public mutating func merge(_ other: RedactionAuditSummary) {
        totalRedactions += other.totalRedactions
        for (k, v) in other.countsByCategory {
            countsByCategory[k, default: 0] += v
        }
    }
}

public enum DiagnosticSecretRedactor {
    private static let rules: [(category: String, pattern: String, replacement: String)] = [
        ("ssh_private_key", #"(?s)-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----.*?-----END [A-Z0-9 ]*PRIVATE KEY-----"#, "[REDACTED_SSH_PRIVATE_KEY]"),
        ("auth_header", #"(?i)(Authorization\s*[:=]\s*(?:Bearer|Basic|Token)\s+)[^\s"'\r\n]+"#, "$1[REDACTED_AUTH_HEADER]"),
        ("auth_header", #"(?i)(x-api-key\s*[:=]\s*)[^\s"'\r\n]+"#, "$1[REDACTED_AUTH_HEADER]"),
        ("auth_header", #"Bearer\s+[A-Za-z0-9\-._~+/]+=*"#, "Bearer [REDACTED_AUTH_TOKEN]"),
        ("oauth_credential", #"(?i)((?:client_secret|refresh_token|access_token)\s*[:=]\s*)[^\s"',;&\r\n]+"#, "$1[REDACTED_OAUTH_CREDENTIAL]"),
        ("cookie", #"(?i)((?:Cookie|Set-Cookie)\s*:\s*)[^\r\n]+"#, "$1[REDACTED_COOKIE]"),
        ("cookie", #"(?i)(session_id\s*=\s*)[^\s;,"'\r\n]+"#, "$1[REDACTED_COOKIE]"),
        ("password", #"https?://[^:@\s]+:[^@\s]+@"#, "https://[REDACTED_CREDENTIALS]@"),
        ("password", #"(?i)((?:password|passwd|pwd)\s*[:=]\s*)[^\s"',;\r\n]+"#, "$1[REDACTED_PASSWORD]"),
        ("env_secret", #"(?i)\b([A-Z0-9_]*(?:API_KEY|SECRET|TOKEN(?!S\b)|PASSWORD|PRIVATE_KEY|CREDENTIAL)[A-Z0-9_]*\s*=\s*)(?![0-9]+(?:[,;\s]|$))[^\s"'\r\n]+"#, "$1[REDACTED_ENV_SECRET]"),
        ("api_key", #"sk-[A-Za-z0-9_-]{8,}"#, "[REDACTED_API_KEY]"),
        ("api_key", #"AIza[0-9A-Za-z_-]{20,}"#, "[REDACTED_API_KEY]"),
        ("api_key", #"xai-[A-Za-z0-9_-]{12,}"#, "[REDACTED_API_KEY]"),
        ("api_key", #"hf_[A-Za-z0-9]{16,}"#, "[REDACTED_API_KEY]"),
        ("api_key", #"AKIA[0-9A-Z]{16}"#, "[REDACTED_API_KEY]"),
        ("auth_token", #"gh[pous]_[A-Za-z0-9]{16,}"#, "[REDACTED_AUTH_TOKEN]"),
        ("auth_token", #"glpat-[A-Za-z0-9_-]{12,}"#, "[REDACTED_AUTH_TOKEN]"),
        ("auth_token", #"xox[baprs]-[A-Za-z0-9-]{10,}"#, "[REDACTED_AUTH_TOKEN]"),
        ("auth_token", #"eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"#, "[REDACTED_JWT_TOKEN]"),
    ]

    public static func redact(_ raw: String) -> (redactedText: String, summary: RedactionAuditSummary) {
        guard !raw.isEmpty else { return (raw, RedactionAuditSummary()) }
        var text = raw
        var summary = RedactionAuditSummary()
        for rule in rules {
            guard let regex = try? NSRegularExpression(pattern: rule.pattern) else { continue }
            let range = NSRange(text.startIndex..., in: text)
            let count = regex.numberOfMatches(in: text, range: range)
            if count > 0 {
                text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: rule.replacement)
                summary.totalRedactions += count
                summary.countsByCategory[rule.category, default: 0] += count
            }
        }
        return (text, summary)
    }

    public static func containsSecrets(_ text: String) -> Bool {
        let test = redact(text)
        return test.redactedText != text && test.summary.totalRedactions > 0
    }
}

// MARK: - 4. Execution Contradiction Detector

public enum ExecutionContradictionCategory: String, Codable, Sendable, CaseIterable {
    case orchestrationDefect = "orchestration_defect"
    case presentationDefect = "presentation_defect"
    case evidencePipelineDefect = "evidence_pipeline_defect"
    case inconsistentDataContract = "inconsistent_data_contract"
    case architectureConstraintViolation = "architecture_constraint_violation"
}

public struct ExecutionContradictionFinding: Codable, Sendable, Equatable, Identifiable {
    public var id: String { code }
    public var code: String
    public var category: ExecutionContradictionCategory
    public var severity: String
    public var title: String
    public var detail: String
    public var evidence: [String]
    public var fleetSourceLocation: String
    public var remediation: String

    public init(
        code: String,
        category: ExecutionContradictionCategory,
        severity: String,
        title: String,
        detail: String,
        evidence: [String],
        fleetSourceLocation: String,
        remediation: String
    ) {
        self.code = code
        self.category = category
        self.severity = severity
        self.title = title
        self.detail = detail
        self.evidence = evidence
        self.fleetSourceLocation = fleetSourceLocation
        self.remediation = remediation
    }
}

public enum ExecutionContradictionDetector {
    public static func detect(in snapshot: CanonicalExecutionSnapshot) -> [ExecutionContradictionFinding] {
        var findings: [ExecutionContradictionFinding] = []

        // 1. Illegal orchestration transitions (e.g. EXECUTING -> EXECUTING)
        let illegalInLog = snapshot.logs.filter {
            $0.message.contains("Illegal orchestration transition") || $0.message.contains("EXECUTING → EXECUTING") || $0.message.contains("EXECUTING -> EXECUTING")
        }.map(\.message)
        let allIllegal = snapshot.illegalTransitions + illegalInLog
        if !allIllegal.isEmpty {
            findings.append(ExecutionContradictionFinding(
                code: "CONTRADICTION_ILLEGAL_ORCHESTRATION_TRANSITION",
                category: .orchestrationDefect,
                severity: "high",
                title: "Illegal orchestration phase transition recorded",
                detail: "OrchestrationPhaseMachine logged \(allIllegal.count) illegal transition(s), such as repeated EXECUTING → EXECUTING from parallel worker dispatch.",
                evidence: Array(allIllegal.prefix(5)),
                fleetSourceLocation: "Sources/Fleet/Flow/LiveAgentRun.swift:483 & Sources/FleetCore/MetaOrchestration/PlanExecutionContract.swift:47",
                remediation: "Treat idempotent same-phase events cleanly while rejecting genuinely illegal non-adjacent transitions."
            ))
        }

        // 2. Critic reporting FAIL · objective met (or FAIL/BLOCK with objective_status=met, or objective_status=met with insufficient evidence)
        if let critic = snapshot.latestCriticVerdict {
            let objMet = critic.objectiveStatus.lowercased() == "met"
            let actionFail = critic.nextAction == .fail || critic.nextAction == .block
            let evInsuff = critic.evidenceStatus.lowercased() != "sufficient"
            if (actionFail && objMet) || (objMet && evInsuff) || snapshot.criticVerdictSummary.localizedCaseContains("FAIL · objective met") {
                findings.append(ExecutionContradictionFinding(
                    code: "CONTRADICTION_CRITIC_FAIL_WITH_OBJECTIVE_MET",
                    category: .inconsistentDataContract,
                    severity: "high",
                    title: "Critic reported \(critic.nextAction.rawValue) while claiming objective_status=\(critic.objectiveStatus)",
                    detail: "Critic verdict combined next_action=\(critic.nextAction.rawValue) with objective_status=\(critic.objectiveStatus) and evidence_status=\(critic.evidenceStatus). CriticVerdictParser previously only checked contradictions for next_action == COMPLETE.",
                    evidence: ["criticVerdictSummary=\(snapshot.criticVerdictSummary)", "evidence_status=\(critic.evidenceStatus)", "blocking_conditions=\(critic.blockingConditions.joined(separator: ", "))"],
                    fleetSourceLocation: "Sources/FleetCore/MetaOrchestration/ObjectiveVerification.swift:562",
                    remediation: "Enforce CriticVerdictParser consistency checks for FAIL/BLOCK and objective_status == met."
                ))
            }
        } else if snapshot.criticVerdictSummary.localizedCaseContains("FAIL · objective met") {
            findings.append(ExecutionContradictionFinding(
                code: "CONTRADICTION_CRITIC_FAIL_WITH_OBJECTIVE_MET",
                category: .inconsistentDataContract,
                severity: "high",
                title: "Critic verdict summary reports FAIL · objective met",
                detail: "Summary '\(snapshot.criticVerdictSummary)' asserts both failure and met objective.",
                evidence: [snapshot.criticVerdictSummary],
                fleetSourceLocation: "Sources/FleetCore/MetaOrchestration/ObjectiveVerification.swift:562",
                remediation: "Reject contradictory critic payloads during CriticVerdictParser.parse."
            ))
        }

        // 3. Ambiguous loop counters (e.g. 1/8, 1/3, 1/2 simultaneously without semantic distinction)
        if let loops = snapshot.loopCounterInventory, loops.distinctMaxBudgets.count >= 2 {
            findings.append(ExecutionContradictionFinding(
                code: "CONTRADICTION_AMBIGUOUS_LOOP_COUNTERS",
                category: .presentationDefect,
                severity: "medium",
                title: "Multiple conflicting loop budgets displayed without semantic distinction (\(loops.displayTokens.joined(separator: ", ")))",
                detail: "UI simultaneously displayed distinct loop denominators (\(loops.displayTokens.joined(separator: ", "))) across Prompt Evolution, Flow Run Details, and Objective Progress because ObjectiveContract hardcoded budget=2 while Flow used 3 and Prompt Evolution used 8.",
                evidence: loops.displayTokens,
                fleetSourceLocation: "Sources/Fleet/Flow/LiveAgentRun.swift:360 & Sources/Fleet/Views/FlowView.swift:658,834",
                remediation: "Label each counter explicitly (Objective Iteration, Flow Loop Budget, Prompt Evolution Loop) and unify ObjectiveContract maxIterations with Flow."
            ))
        }

        // 4. Execution progress 100% while validation and acceptance remain failed
        let validationFailed = snapshot.dimensions.validationStatus.hasPrefix("FAILED")
            || snapshot.dimensions.validationStatus.hasPrefix("BLOCKED")
            || snapshot.dimensions.validationStatus.hasPrefix("INVALID")
        if let pct = snapshot.reportedUIProgressPercent, pct >= 100, validationFailed || snapshot.dimensions.acceptanceStatus == "BLOCKED" {
            findings.append(ExecutionContradictionFinding(
                code: "CONTRADICTION_100_PERCENT_PROGRESS_ON_FAILED_VALIDATION",
                category: .presentationDefect,
                severity: "high",
                title: "Execution progress reached \(pct)% while validation/acceptance failed",
                detail: "Stage completion reached \(pct)% even though validation is '\(snapshot.dimensions.validationStatus)' and acceptance is '\(snapshot.dimensions.acceptanceStatus)'.",
                evidence: ["reportedUIProgressPercent=\(pct)%", "validation=\(snapshot.dimensions.validationStatus)", "acceptance=\(snapshot.dimensions.acceptanceStatus)"],
                fleetSourceLocation: "Sources/Fleet/Flow/LiveAgentRun.swift:224 & Sources/Fleet/Views/FlowView.swift:697",
                remediation: "Always display Stage Execution separately from Verified Evidence Completeness and Validation Status."
            ))
        }

        // 5. Planner reporting completion while displaying failure-related text
        let plannerNodes = snapshot.nodes.filter { $0.nodeType == .planner }
        for p in plannerNodes {
            let isDone = ["completed", "done", "verified"].contains(p.status.lowercased())
            let hasFailureText = (p.logs + p.errors + [p.parsedAndNormalizedOutput]).contains {
                let l = $0.lowercased()
                return l.contains("illegal") || l.contains("failed") || l.contains("error") || l.contains("blocked")
            }
            if isDone && hasFailureText {
                findings.append(ExecutionContradictionFinding(
                    code: "CONTRADICTION_PLANNER_COMPLETED_WITH_FAILURE_TEXT",
                    category: .orchestrationDefect,
                    severity: "medium",
                    title: "Planner node marked '\(p.status)' while containing failure/error log entries",
                    detail: "Planner node '\(p.nodeID)' was marked \(p.status) during deterministic planning, but subsequent phase transition errors or unassigned stage logs were routed into the planner log.",
                    evidence: Array((p.errors + p.logs.filter { $0.lowercased().contains("illegal") || $0.lowercased().contains("fail") }).prefix(4)),
                    fleetSourceLocation: "Sources/Fleet/Flow/LiveAgentRun.swift:428,435,658",
                    remediation: "Route workflow-level transition errors to workflow/result diagnostics rather than completed planner logs."
                ))
            }
        }

        // 6. Low repository code review coverage (e.g. 16 of 1690 source files)
        if snapshot.objectiveKind == .codeReview, snapshot.candidateFileCount > 0 {
            let ratio = Double(snapshot.inspectedFiles.count) / Double(snapshot.candidateFileCount)
            if snapshot.inspectedFiles.count < snapshot.candidateFileCount && ratio < 0.05 {
                findings.append(ExecutionContradictionFinding(
                    code: "CONTRADICTION_LOW_REPOSITORY_COVERAGE",
                    category: .evidencePipelineDefect,
                    severity: "medium",
                    title: String(format: "Sampled code review inspected only %d of %d source files (%.2f%%)", snapshot.inspectedFiles.count, snapshot.candidateFileCount, ratio * 100),
                    detail: "ExecutionBudget.maxFilesInspected capped SourceEvidenceCollector at \(snapshot.inspectedFiles.count) files out of \(snapshot.candidateFileCount) candidate source files.",
                    evidence: ["inspected=\(snapshot.inspectedFiles.count)", "candidates=\(snapshot.candidateFileCount)"],
                    fleetSourceLocation: "Sources/FleetCore/MetaOrchestration/ObjectiveContract.swift:92,768",
                    remediation: "Label sampled reviews explicitly in reports and surface coverage percentage prominently."
                ))
            }
        }

        // 7. Mandatory gate no_execution_evidence failed (legitimate gate enforcement)
        if snapshot.blockers.contains(where: { $0.contains("no_execution_evidence") }) {
            findings.append(ExecutionContradictionFinding(
                code: "GATE_ENFORCEMENT_NO_EXECUTION_EVIDENCE",
                category: .evidencePipelineDefect,
                severity: "high",
                title: "Mandatory gate 'no_execution_evidence' rejected the deliverable",
                detail: "DeliverableVerifier rejected the deliverable because no finding was grounded against an inspected file with a valid path:line citation and zero findings was not justified. The gate functioned as designed; the defect lies in citation formatting/grounding.",
                evidence: snapshot.blockers.filter { $0.contains("no_execution_evidence") },
                fleetSourceLocation: "Sources/FleetCore/MetaOrchestration/ObjectiveVerification.swift:270",
                remediation: "Fix worker/synthesizer citation formatting and heading-scoped path:line extraction without weakening the mandatory gate."
            ))
        }

        // 8. Findings not citing inspected files (references verified, but 0 grounded findings)
        if let v = snapshot.latestVerification, !v.verifiedReferences.isEmpty, v.verifiedFindings.isEmpty {
            findings.append(ExecutionContradictionFinding(
                code: "CONTRADICTION_FINDINGS_NOT_CITING_INSPECTED_FILES",
                category: .evidencePipelineDefect,
                severity: "high",
                title: "Deliverable referenced \(v.verifiedReferences.count) inspected file(s) but produced 0 grounded findings",
                detail: "Models placed file paths in Markdown headings (e.g. '#### file.ts') and wrote 'path:lines X-Y' or '(lines X-Y)' on bullets, so single-line path:line extraction yielded 0 VerifiedFindings.",
                evidence: ["verifiedReferences=\(v.verifiedReferences.count)", "verifiedFindings=0", "synthesizedFindingCount=\(v.synthesizedFindingCount)"],
                fleetSourceLocation: "Sources/FleetCore/MetaOrchestration/ObjectiveVerification.swift:394-443",
                remediation: "Track active heading file path across Markdown lines and support line-range citations inside verified inspected file sections."
            ))
        }

        // 9. Zero findings not justified
        if let v = snapshot.latestVerification, snapshot.objectiveKind == .codeReview, v.verifiedFindings.isEmpty, !v.justifiedZeroFindings {
            findings.append(ExecutionContradictionFinding(
                code: "CONTRADICTION_ZERO_FINDINGS_NOT_JUSTIFIED",
                category: .evidencePipelineDefect,
                severity: "high",
                title: "Zero verified findings extracted and zero-findings justification is false",
                detail: "Deliverable neither yielded grounded findings nor stated 'no defects found' citing inspected files.",
                evidence: ["verifiedFindings=0", "justifiedZeroFindings=false", "filesInspected=\(v.filesInspected)"],
                fleetSourceLocation: "Sources/FleetCore/MetaOrchestration/ObjectiveVerification.swift:261-271",
                remediation: "Require either grounded path:line findings or an explicit justified zero-findings statement."
            ))
        }

        // 10. MacBook appearing in subagent/worker allocation despite control-plane-only constraint
        let macNodes = snapshot.nodes.filter {
            let m = $0.actualMachine.lowercased()
            let p = $0.assignedMachine.lowercased()
            let isWorkerNode = ![CanonicalGraphNodeType.prompt, .result, .verifier, .acceptanceGate].contains($0.nodeType)
            return isWorkerNode && (m.contains("macbook") || p.contains("macbook"))
        }
        let macSubagentAlloc = snapshot.subagentAllocationsByHost.keys.contains { $0.lowercased().contains("macbook") }
        if !macNodes.isEmpty || macSubagentAlloc {
            findings.append(ExecutionContradictionFinding(
                code: "CONTRADICTION_MACBOOK_CONTROL_PLANE_ALLOCATION",
                category: .architectureConstraintViolation,
                severity: "high",
                title: "MacBook Pro appeared in worker/subagent allocation despite control-plane-only policy",
                detail: "MacBook Pro (24 GB RAM) is restricted to control-plane orchestration only, yet appeared in worker/subagent allocation records.",
                evidence: macNodes.map { "\($0.nodeID): planned=\($0.assignedMachine), actual=\($0.actualMachine)" }
                    + snapshot.subagentAllocationsByHost.filter { $0.key.lowercased().contains("macbook") }.map { "\($0.key)=\($0.value)" },
                fleetSourceLocation: "Sources/Fleet/Views/FlowView.swift:1310,1350 & Sources/Fleet/Flow/LiveAgentRun.swift:260",
                remediation: "Exclude macbook/macbook_pro from WorkerPool worker slots and subagentCountsByHost when remote workers are configured."
            ))
        }

        // 11. Execution identity / lifecycle state desync
        if snapshot.outcome.isTerminal && snapshot.unifiedState == .preflight {
            findings.append(ExecutionContradictionFinding(
                code: "CONTRADICTION_LIFECYCLE_STATE_DESYNC",
                category: .inconsistentDataContract,
                severity: "medium",
                title: "Terminal outcome '\(snapshot.outcome.rawValue)' paired with non-terminal unifiedState '\(snapshot.unifiedState.rawValue)'",
                detail: "Persisted record has terminal outcome '\(snapshot.outcome.rawValue)' while unifiedState remained '\(snapshot.unifiedState.rawValue)'.",
                evidence: ["outcome=\(snapshot.outcome.rawValue)", "unifiedState=\(snapshot.unifiedState.rawValue)"],
                fleetSourceLocation: "Sources/FleetCore/MetaOrchestration/ObjectiveLoopRunner.swift:365",
                remediation: "Derive unifiedState synchronously on every outcome update and finalize."
            ))
        }

        return findings
    }
}

private extension String {
    func localizedCaseContains(_ other: String) -> Bool {
        self.range(of: other, options: [.caseInsensitive]) != nil
    }
}

// MARK: - 5. Canonical Execution Snapshot & Supporting Records

public struct CanonicalLoopCounterInventory: Codable, Sendable, Equatable {
    public var objectiveIteration: String
    public var flowLoopBudget: String?
    public var promptEvolutionLoop: String?
    public var distinctMaxBudgets: [Int]

    public var displayTokens: [String] {
        var out = ["Objective: \(objectiveIteration)"]
        if let f = flowLoopBudget { out.append("Flow: \(f)") }
        if let p = promptEvolutionLoop { out.append("PromptEvolution: \(p)") }
        return out
    }

    public init(objectiveIteration: String, flowLoopBudget: String? = nil, promptEvolutionLoop: String? = nil, distinctMaxBudgets: [Int] = []) {
        self.objectiveIteration = objectiveIteration
        self.flowLoopBudget = flowLoopBudget
        self.promptEvolutionLoop = promptEvolutionLoop
        self.distinctMaxBudgets = distinctMaxBudgets
    }
}

public struct CanonicalExecutionLogEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(sequenceNumber)-\(nodeID)-\(timestampUTC)" }
    public var sequenceNumber: Int
    public var timestampUTC: String
    public var localTimestamp: String
    public var relativeSeconds: Double
    public var nodeID: String
    public var machine: String
    public var model: String
    public var severity: String // info, warning, error, critical
    public var phase: String
    public var message: String

    public init(
        sequenceNumber: Int,
        timestampUTC: String,
        localTimestamp: String,
        relativeSeconds: Double,
        nodeID: String,
        machine: String = "unavailable",
        model: String = "unavailable",
        severity: String = "info",
        phase: String = "execution",
        message: String
    ) {
        self.sequenceNumber = sequenceNumber
        self.timestampUTC = timestampUTC
        self.localTimestamp = localTimestamp
        self.relativeSeconds = relativeSeconds
        self.nodeID = nodeID
        self.machine = machine
        self.model = model
        self.severity = severity
        self.phase = phase
        self.message = message
    }
}

public struct CanonicalExecutionEventRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { eventID }
    public var eventID: String
    public var sequenceNumber: Int
    public var timestampUTC: String
    public var relativeSeconds: Double
    public var projectID: String
    public var runID: String
    public var iterationID: String
    public var nodeID: String
    public var attemptID: String
    public var workerID: String
    public var modelID: String
    public var eventType: String
    public var fromState: String?
    public var toState: String?
    public var detail: String

    public init(
        eventID: String = UUID().uuidString,
        sequenceNumber: Int,
        timestampUTC: String = ExactTimestampFormatter.utcISO8601(),
        relativeSeconds: Double = 0,
        projectID: String,
        runID: String,
        iterationID: String = "iter-1",
        nodeID: String,
        attemptID: String = "attempt-1",
        workerID: String = "unavailable",
        modelID: String = "unavailable",
        eventType: String,
        fromState: String? = nil,
        toState: String? = nil,
        detail: String
    ) {
        self.eventID = eventID
        self.sequenceNumber = sequenceNumber
        self.timestampUTC = timestampUTC
        self.relativeSeconds = relativeSeconds
        self.projectID = projectID
        self.runID = runID
        self.iterationID = iterationID
        self.nodeID = nodeID
        self.attemptID = attemptID
        self.workerID = workerID
        self.modelID = modelID
        self.eventType = eventType
        self.fromState = fromState
        self.toState = toState
        self.detail = detail
    }
}

public struct CanonicalWorkerInventoryEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { workerID }
    public var workerID: String
    public var hostID: String
    public var providerKind: String
    public var modelID: String
    public var capabilityClass: String
    public var isAvailable: Bool
    public var isSelected: Bool
    public var roleAssignment: String
    public var healthNote: String

    public init(
        workerID: String,
        hostID: String,
        providerKind: String,
        modelID: String,
        capabilityClass: String,
        isAvailable: Bool,
        isSelected: Bool,
        roleAssignment: String = "unassigned",
        healthNote: String = "unknown"
    ) {
        self.workerID = workerID
        self.hostID = hostID
        self.providerKind = providerKind
        self.modelID = modelID
        self.capabilityClass = capabilityClass
        self.isAvailable = isAvailable
        self.isSelected = isSelected
        self.roleAssignment = roleAssignment
        self.healthNote = healthNote
    }
}

public struct CanonicalExecutionConfiguration: Codable, Sendable, Equatable {
    public var executionPattern: String
    public var budget: ExecutionBudget
    public var maxSubtasks: Int
    public var sequentialWorkers: Bool
    public var macBookControlPlaneOnly: Bool
    public var configurationFingerprint: String
    public var fleetVersion: String
    public var buildNumber: String
    public var operatingSystem: String
    public var architecture: String
    public var controlPlaneHost: String

    public init(
        executionPattern: String = "Parallel Fan-Out",
        budget: ExecutionBudget = ExecutionBudget(),
        maxSubtasks: Int = 4,
        sequentialWorkers: Bool = false,
        macBookControlPlaneOnly: Bool = true,
        configurationFingerprint: String = "unavailable",
        fleetVersion: String = FleetBuildInfo.version,
        buildNumber: String = FleetBuildInfo.buildNumber,
        operatingSystem: String = ProcessInfo.processInfo.operatingSystemVersionString,
        architecture: String = "arm64",
        controlPlaneHost: String = ProcessInfo.processInfo.hostName
    ) {
        self.executionPattern = executionPattern
        self.budget = budget
        self.maxSubtasks = maxSubtasks
        self.sequentialWorkers = sequentialWorkers
        self.macBookControlPlaneOnly = macBookControlPlaneOnly
        self.configurationFingerprint = configurationFingerprint
        self.fleetVersion = fleetVersion
        self.buildNumber = buildNumber
        self.operatingSystem = operatingSystem
        self.architecture = architecture
        self.controlPlaneHost = controlPlaneHost
    }
}

public struct CanonicalExecutionSnapshot: Codable, Sendable, Equatable, Identifiable {
    public var id: String { runID }
    public var schemaVersion: Int
    public var isSyntheticFixture: Bool
    public var syntheticFixtureLabel: String?
    public var runID: String
    public var correlation: CanonicalCorrelationIdentity
    public var objectiveKind: ObjectiveKind
    public var originalPrompt: String
    public var outcome: IntegrityOutcome
    public var unifiedState: UnifiedExecutionLifecycleState
    public var stopReason: String
    public var reason: String
    public var startedAtUTC: String
    public var updatedAtUTC: String
    public var finishedAtUTC: String?
    public var durationSeconds: Double
    public var isActive: Bool
    public var totalTokens: Int
    public var candidateFileCount: Int
    public var inspectedFiles: [String]
    public var blockers: [String]
    public var recoveryLog: [String]
    public var configuration: CanonicalExecutionConfiguration
    public var availableModels: [String]
    public var selectedModels: [String]
    public var workerInventory: [CanonicalWorkerInventoryEntry]
    public var schedulingDecisions: [String]
    public var subagentAllocationsByHost: [String: Int]
    public var nodes: [CanonicalNodeDiagnosticRecord]
    public var edges: [(from: String, to: String)] {
        var pairs: [(String, String)] = []
        for n in nodes {
            for dep in n.upstreamDependencies {
                pairs.append((dep, n.nodeID))
            }
        }
        return pairs
    }
    public var events: [CanonicalExecutionEventRecord]
    public var logs: [CanonicalExecutionLogEntry]
    public var illegalTransitions: [String]
    public var acceptanceCriteria: [AcceptanceCriterion]
    public var latestVerification: DeliverableVerification?
    public var latestCriticVerdict: CriticVerdict?
    public var criticVerdictSummary: String
    public var verifierVerdictSummary: String
    public var finalDeliverable: String?
    public var dimensions: CanonicalSeparatedDimensions
    public var loopCounterInventory: CanonicalLoopCounterInventory?
    public var reportedUIProgressPercent: Int?
    public var contradictions: [ExecutionContradictionFinding]
    public var missingRecords: [String]
    public var wazirDecisionID: String? = nil
    public var deepseekSessionID: String? = nil
    public var deepseekCheckpointID: String? = nil

    enum CodingKeys: String, CodingKey {
        case schemaVersion, isSyntheticFixture, syntheticFixtureLabel, runID, correlation, objectiveKind
        case originalPrompt, outcome, unifiedState, stopReason, reason, startedAtUTC, updatedAtUTC, finishedAtUTC
        case durationSeconds, isActive, totalTokens, candidateFileCount, inspectedFiles, blockers, recoveryLog
        case configuration, availableModels, selectedModels, workerInventory, schedulingDecisions
        case subagentAllocationsByHost, nodes, events, logs, illegalTransitions, acceptanceCriteria
        case latestVerification, latestCriticVerdict, criticVerdictSummary, verifierVerdictSummary
        case finalDeliverable, dimensions, loopCounterInventory, reportedUIProgressPercent
        case contradictions, missingRecords, wazirDecisionID, deepseekSessionID, deepseekCheckpointID
    }

    public static func build(
        from record: ObjectiveRunRecord,
        liveNodes: [CanonicalNodeDiagnosticRecord] = [],
        availableModels: [String] = [],
        workerInventory: [CanonicalWorkerInventoryEntry] = [],
        configuration: CanonicalExecutionConfiguration = CanonicalExecutionConfiguration(),
        additionalLogs: [CanonicalExecutionLogEntry] = [],
        additionalEvents: [CanonicalExecutionEventRecord] = [],
        illegalTransitions: [String] = [],
        subagentAllocationsByHost: [String: Int] = [:],
        loopCounterInventory: CanonicalLoopCounterInventory? = nil,
        reportedUIProgressPercent: Int? = nil,
        accepted: Bool = false,
        isSyntheticFixture: Bool = false,
        syntheticFixtureLabel: String? = nil
    ) -> CanonicalExecutionSnapshot {
        let now = Date()
        let duration = (record.finishedAt ?? now).timeIntervalSince(record.startedAt)
        let repoPath = record.executionContext?.canonicalRepositoryPath ?? record.contract?.repositoryPath ?? record.preflight?.resolvedPath ?? "unavailable"
        let repoName = record.executionContext?.projectName ?? record.contract?.projectName ?? record.preflight?.profile?.name ?? "unavailable"
        let branch = record.executionContext?.branchName ?? record.contract?.branch ?? record.preflight?.profile?.branch ?? "unavailable"
        let commit = record.executionContext?.commitSHA ?? record.contract?.repositoryCommit ?? record.preflight?.profile?.commit ?? "unavailable"
        let projID = record.executionContext?.projectID ?? record.contract?.projectID ?? record.projectKey
        let projUUID = record.executionContext?.projectUUID ?? record.contract?.projectUUID ?? "unavailable"
        let sessionID = record.executionContext?.sessionID ?? "unavailable"

        let correlation = CanonicalCorrelationIdentity(
            projectID: projID,
            projectUUID: projUUID,
            projectName: repoName,
            repositoryIdentity: record.executionContext?.repositoryIdentity ?? repoPath,
            canonicalRepositoryPath: repoPath,
            branchName: branch,
            commitSHA: commit,
            worktreeID: record.executionContext?.worktreeID ?? "main",
            runID: record.id,
            parentRunID: record.executionContext?.parentExecutionID,
            sessionID: sessionID,
            iterationID: "iter-\(max(1, record.iterations.count))",
            nodeID: "run",
            attemptID: "attempt-\(record.executionContext?.attemptNumber ?? (1 + record.contextRecoveryAttempts))",
            plannedWorkerID: record.plannedWorkerAssignments.values.sorted().first ?? "unavailable",
            actualWorkerID: record.actualWorkerAssignments.values.sorted().first ?? record.latest?.worker ?? "unavailable",
            plannedModelID: "unavailable",
            actualModelID: record.latest?.model ?? "unavailable",
            evidenceIDs: record.inspectedFiles,
            artifactIDs: []
        )

        // Build or reconstruct nodes
        var resolvedNodes: [CanonicalNodeDiagnosticRecord]
        if !liveNodes.isEmpty {
            resolvedNodes = liveNodes
        } else if !record.nodeDiagnostics.isEmpty {
            resolvedNodes = record.nodeDiagnostics
        } else {
            resolvedNodes = reconstructNodes(from: record, correlation: correlation)
        }

        resolvedNodes = resolvedNodes.map { truthful($0, record: record) }

        // Reconcile downstream dependencies symmetrically from upstreamDependencies
        var downstreamMap: [String: [String]] = [:]
        for n in resolvedNodes {
            for up in n.upstreamDependencies {
                downstreamMap[up, default: []].append(n.nodeID)
            }
        }
        for i in resolvedNodes.indices {
            let existing = Set(resolvedNodes[i].downstreamDependencies)
            let computed = Set(downstreamMap[resolvedNodes[i].nodeID] ?? [])
            resolvedNodes[i].downstreamDependencies = Array(existing.union(computed)).sorted()
        }

        // Merge events & logs
        var events = record.executionEvents + additionalEvents
        if events.isEmpty {
            events = synthesizeEvents(from: record, correlation: correlation)
        }
        var logs = additionalLogs
        if logs.isEmpty {
            var seq = 1
            for n in resolvedNodes {
                for l in n.logs {
                    let sev = l.lowercased().contains("error") || l.lowercased().contains("fail") || l.lowercased().contains("illegal") ? "error" : "info"
                    logs.append(CanonicalExecutionLogEntry(
                        sequenceNumber: seq,
                        timestampUTC: n.startTimeUTC == "not_started" ? "not recorded" : n.startTimeUTC,
                        localTimestamp: n.startTimeUTC == "not_started" ? "not recorded" : ExactTimestampFormatter.localDisplay(record.startedAt),
                        relativeSeconds: n.relativeStartSeconds,
                        nodeID: n.nodeID,
                        machine: n.actualMachine,
                        model: n.actualModel,
                        severity: sev,
                        phase: n.role,
                        message: l
                    ))
                    seq += 1
                }
            }
        }

        let dims = CanonicalSeparatedDimensions.derive(record: record, nodes: resolvedNodes, accepted: accepted)
        let selectedModels = Array(Set(resolvedNodes.map(\.actualModel).filter { !$0.isEmpty && $0 != "unavailable" && $0 != "not_applicable" && $0 != "deterministic_partition" })).sorted()
        let availModels = availableModels.isEmpty ? selectedModels : availableModels
        let combinedIllegal = Array(Set(record.illegalTransitions + illegalTransitions))
        var missing: [String] = []
        if record.nodeDiagnostics.isEmpty && liveNodes.isEmpty {
            missing.append("Per-worker raw input prompts and streaming responses were reconstructed from ledger/iteration records (full node telemetry not persisted on legacy run).")
        }
        if workerInventory.isEmpty {
            missing.append("Live fleet worker inventory snapshot was not captured for this historical run.")
        }

        var snap = CanonicalExecutionSnapshot(
            schemaVersion: 1,
            isSyntheticFixture: isSyntheticFixture,
            syntheticFixtureLabel: syntheticFixtureLabel,
            runID: record.id,
            correlation: correlation,
            objectiveKind: record.kind,
            originalPrompt: record.originalRequest,
            outcome: record.outcome,
            unifiedState: record.unifiedState,
            stopReason: record.stopReason?.rawValue ?? "none",
            reason: record.reason,
            startedAtUTC: ExactTimestampFormatter.utcISO8601(record.startedAt),
            updatedAtUTC: ExactTimestampFormatter.utcISO8601(record.updatedAt),
            finishedAtUTC: record.finishedAt.map { ExactTimestampFormatter.utcISO8601($0) },
            durationSeconds: max(0, duration),
            isActive: record.isActive,
            totalTokens: record.tokensUsed,
            candidateFileCount: record.candidateFileCount,
            inspectedFiles: record.inspectedFiles,
            blockers: record.blockers,
            recoveryLog: record.recoveryLog,
            configuration: configuration,
            availableModels: availModels,
            selectedModels: selectedModels,
            workerInventory: workerInventory,
            schedulingDecisions: resolvedNodes.map { "\($0.nodeID): planned=\($0.assignedModel)@\($0.assignedMachine) -> actual=\($0.actualModel)@\($0.actualMachine) (\($0.schedulingDecision))" },
            subagentAllocationsByHost: subagentAllocationsByHost,
            nodes: resolvedNodes,
            events: events,
            logs: logs,
            illegalTransitions: combinedIllegal,
            acceptanceCriteria: record.contract?.acceptanceCriteria ?? [],
            latestVerification: record.latest?.verification,
            latestCriticVerdict: record.latest?.criticVerdict,
            criticVerdictSummary: record.criticVerdictSummary,
            verifierVerdictSummary: record.verifierVerdictSummary,
            finalDeliverable: record.finalDeliverable,
            dimensions: dims,
            loopCounterInventory: loopCounterInventory ?? CanonicalLoopCounterInventory(
                objectiveIteration: "\(max(1, record.iterations.count))/\(record.budgetLedgerSnapshot?.userLoopsAuthorized ?? record.contract?.budget.maxIterations ?? 3)",
                distinctMaxBudgets: [record.budgetLedgerSnapshot?.userLoopsAuthorized ?? record.contract?.budget.maxIterations ?? 3]
            ),
            reportedUIProgressPercent: reportedUIProgressPercent,
            contradictions: [],
            missingRecords: missing
        )
        snap.wazirDecisionID = record.wazirLeaseID
        snap.deepseekSessionID = record.deepseekSessionID
        snap.deepseekCheckpointID = record.deepseekCheckpointID
        snap.contradictions = ExecutionContradictionDetector.detect(in: snap)
        return snap
    }

    /// Provider IDs of the cloud CLIs; their workers carry a placeholder HTTP runtime kind.
    private static let cloudProviderIDs: Set<String> = ["claude", "codex", "agy"]

    private static func truthful(_ node: CanonicalNodeDiagnosticRecord, record: ObjectiveRunRecord) -> CanonicalNodeDiagnosticRecord {
        var n = node
        // Fleet partitions a code review itself: no model, provider or remote host took part.
        if n.nodeID == "planner", record.kind == .codeReview, !record.inspectedFiles.isEmpty, n.totalTokens == 0 {
            n.assignedMachine = "control_plane"
            n.assignedProvider = "fleet"
            n.assignedModel = "deterministic_partition"
            n.assignedRuntime = "control_plane"
            n.actualMachine = "control_plane"
            n.actualProvider = "fleet"
            n.actualModel = "deterministic_partition"
            n.actualRuntime = "control_plane"
            n.schedulingDecision = "deterministic_code_review_partition"
            n.routingRationale = "Deterministic partition by Fleet; no model call"
            n.rawProviderResponse = "not_applicable"
            n.privateReasoningStatus = "not_applicable"
            return n
        }
        // A planned assignment must not borrow the provider/runtime of whoever actually ran it.
        if n.assignedMachine != "unavailable", n.assignedMachine != n.actualMachine {
            if n.assignedProvider == n.actualProvider { n.assignedProvider = "not recorded" }
            if n.assignedRuntime == n.actualRuntime { n.assignedRuntime = "not recorded" }
        }
        if cloudProviderIDs.contains(n.assignedMachine) {
            n.assignedProvider = n.assignedMachine
            n.assignedRuntime = "cloud service (\(n.assignedMachine))"
        }
        if cloudProviderIDs.contains(n.actualMachine) {
            n.actualProvider = n.actualMachine
            n.actualRuntime = "cloud service (\(n.actualMachine))"
        }
        return n
    }

    private static func reconstructNodes(from record: ObjectiveRunRecord, correlation: CanonicalCorrelationIdentity) -> [CanonicalNodeDiagnosticRecord] {
        var nodes: [CanonicalNodeDiagnosticRecord] = []
        let startUTC = ExactTimestampFormatter.utcISO8601(record.startedAt)
        let endUTC = record.finishedAt.map { ExactTimestampFormatter.utcISO8601($0) } ?? "not_finished"
        let totalDur = (record.finishedAt ?? Date()).timeIntervalSince(record.startedAt)

        // 1. Prompt node
        nodes.append(CanonicalNodeDiagnosticRecord(
            nodeID: "prompt",
            runID: record.id,
            projectID: correlation.projectID,
            projectUUID: correlation.projectUUID,
            nodeType: .prompt,
            role: "prompt",
            title: "Prompt",
            assignedObjective: record.originalRequest,
            status: "COMPLETED",
            repository: correlation.canonicalRepositoryPath,
            branch: correlation.branchName,
            commitSHA: correlation.commitSHA,
            workingDirectory: correlation.canonicalRepositoryPath,
            assignedMachine: "control_plane",
            assignedProvider: "user",
            assignedModel: "not_applicable",
            assignedRuntime: "not_applicable",
            actualMachine: "control_plane",
            actualProvider: "user",
            actualModel: "not_applicable",
            actualRuntime: "not_applicable",
            schedulingDecision: "user_originated",
            routingRationale: "Initial user objective",
            completeInputPrompt: record.originalRequest,
            injectedProjectContext: record.contract?.promptHeader ?? "not_collected",
            accessibleSourceReferences: record.inspectedFiles,
            rawProviderResponse: "not_applicable",
            parsedAndNormalizedOutput: record.originalRequest,
            privateReasoningStatus: "not_applicable",
            startTimeUTC: startUTC,
            endTimeUTC: startUTC
        ))

        // 2. Planner node
        nodes.append(CanonicalNodeDiagnosticRecord(
            nodeID: "planner",
            runID: record.id,
            projectID: correlation.projectID,
            projectUUID: correlation.projectUUID,
            parentNodeID: "prompt",
            nodeType: .planner,
            role: "planner",
            title: "Planner",
            assignedObjective: "Preflight, objective contract and task partition",
            status: (record.preflight?.passed ?? false) ? "COMPLETED" : "BLOCKED",
            repository: correlation.canonicalRepositoryPath,
            branch: correlation.branchName,
            commitSHA: correlation.commitSHA,
            workingDirectory: correlation.canonicalRepositoryPath,
            assignedMachine: "control_plane",
            assignedProvider: "fleet",
            assignedModel: record.kind == .codeReview ? "deterministic_partition" : "unavailable",
            assignedRuntime: "control_plane",
            actualMachine: record.kind == .codeReview ? "control_plane" : "unavailable",
            actualProvider: record.kind == .codeReview ? "fleet" : "unavailable",
            actualModel: record.kind == .codeReview ? "deterministic_partition" : "unavailable",
            actualRuntime: record.kind == .codeReview ? "control_plane" : "unavailable",
            schedulingDecision: record.kind == .codeReview ? "deterministic_code_review_partition" : "model_planning",
            routingRationale: "Preflight & source evidence collection",
            completeInputPrompt: record.contract?.promptHeader ?? record.originalRequest,
            injectedProjectContext: (record.preflight?.checks ?? []).joined(separator: "\n"),
            accessibleSourceReferences: record.inspectedFiles,
            rawProviderResponse: "not_collected",
            parsedAndNormalizedOutput: "Inspected \(record.inspectedFiles.count) of \(record.candidateFileCount) candidate files.",
            privateReasoningStatus: "not_applicable",
            commandsExecuted: (record.preflight?.toolEvidence ?? []).map {
                CanonicalNodeCommandRecord(command: $0.command, workingDirectory: correlation.canonicalRepositoryPath, exitCode: $0.exitCode, stdout: "digest:\($0.outputDigest) lines:\($0.lineCount)", startedAtUTC: ExactTimestampFormatter.utcISO8601($0.recordedAt))
            },
            errors: (record.preflight?.violations ?? []).map { "\($0.gate.rawValue): \($0.detail)" },
            upstreamDependencies: ["prompt"],
            logs: record.preflight?.checks ?? []
        ))

        // 3. Reconstruct worker outputs from ledger model hypotheses
        let hypotheses = record.ledger.entries.filter { $0.provenance == .modelHypothesis }
        var workerNodeIDs: [String] = []
        for (idx, entry) in hypotheses.enumerated() {
            let wid = "w\(idx)"
            workerNodeIDs.append(wid)
            nodes.append(CanonicalNodeDiagnosticRecord(
                nodeID: wid,
                runID: record.id,
                projectID: correlation.projectID,
                projectUUID: correlation.projectUUID,
                parentNodeID: "planner",
                iterationID: "iter-\(max(1, entry.iteration))",
                nodeType: record.kind == .codeReview ? .reviewer : .executor,
                role: record.kind == .codeReview ? "reviewer" : "worker",
                title: "Worker Batch \(idx + 1)",
                assignedObjective: "Execute assigned review/work batch #\(idx + 1)",
                status: entry.quarantined ? "FAILED" : "COMPLETED",
                repository: correlation.canonicalRepositoryPath,
                branch: correlation.branchName,
                commitSHA: correlation.commitSHA,
                workingDirectory: correlation.canonicalRepositoryPath,
                actualMachine: record.latest?.worker ?? "unavailable",
                actualModel: record.latest?.model ?? "unavailable",
                schedulingDecision: "reconstructed_from_ledger",
                routingRationale: "Reconstructed from persisted ProjectContextLedger entry \(entry.id)",
                completeInputPrompt: "not_collected (persisted ledger stores output hypothesis only)",
                accessibleSourceReferences: record.inspectedFiles,
                rawProviderResponse: entry.content,
                parsedAndNormalizedOutput: entry.content,
                startTimeUTC: ExactTimestampFormatter.utcISO8601(entry.createdAt),
                errors: entry.quarantineReason.map { [$0] } ?? [],
                upstreamDependencies: ["planner"],
                associatedEvidenceIDs: [entry.id]
            ))
        }

        let synthDeps = workerNodeIDs.isEmpty ? ["planner"] : workerNodeIDs
        let latest = record.latest

        // 4. Synthesizer
        nodes.append(CanonicalNodeDiagnosticRecord(
            nodeID: "synth",
            runID: record.id,
            projectID: correlation.projectID,
            projectUUID: correlation.projectUUID,
            parentNodeID: "planner",
            iterationID: "iter-\(latest?.number ?? 1)",
            nodeType: .synthesizer,
            role: "synthesizer",
            title: "Synthesizer",
            assignedObjective: "Merge worker findings into a grounded deliverable",
            status: latest != nil ? "COMPLETED" : (record.outcome == .failed ? "FAILED" : "NOT_RUN"),
            repository: correlation.canonicalRepositoryPath,
            branch: correlation.branchName,
            commitSHA: correlation.commitSHA,
            workingDirectory: correlation.canonicalRepositoryPath,
            actualMachine: latest?.worker ?? "unavailable",
            actualModel: latest?.model ?? "unavailable",
            schedulingDecision: "synthesizer_stage",
            routingRationale: "Selected best synthesizer in worker pool",
            completeInputPrompt: latest?.promptExcerpt ?? "not_collected",
            accessibleSourceReferences: record.inspectedFiles,
            rawProviderResponse: latest?.deliverableExcerpt ?? "not_collected",
            parsedAndNormalizedOutput: latest?.deliverableExcerpt ?? "not_collected",
            startTimeUTC: latest.map { ExactTimestampFormatter.utcISO8601($0.startedAt) } ?? "not_started",
            endTimeUTC: latest.map { ExactTimestampFormatter.utcISO8601($0.finishedAt) } ?? endUTC,
            durationSeconds: latest?.metrics.durationSeconds ?? 0,
            totalTokens: latest?.metrics.tokensUsed ?? 0,
            upstreamDependencies: synthDeps
        ))

        // 5. Verifier
        let ver = latest?.verification
        nodes.append(CanonicalNodeDiagnosticRecord(
            nodeID: "verifier",
            runID: record.id,
            projectID: correlation.projectID,
            projectUUID: correlation.projectUUID,
            parentNodeID: "synth",
            iterationID: "iter-\(latest?.number ?? 1)",
            nodeType: .verifier,
            role: "verifier",
            title: "Deterministic Verifier",
            assignedObjective: "Verify citations, domain grounding, and mandatory integrity gates",
            status: ver?.verdict.rawValue ?? "NOT_RUN",
            repository: correlation.canonicalRepositoryPath,
            branch: correlation.branchName,
            commitSHA: correlation.commitSHA,
            workingDirectory: correlation.canonicalRepositoryPath,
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
            completeInputPrompt: "DeliverableVerifier.verify(draft, inputs)",
            accessibleSourceReferences: record.inspectedFiles,
            rawProviderResponse: "not_applicable",
            parsedAndNormalizedOutput: record.verifierVerdictSummary,
            privateReasoningStatus: "not_applicable",
            structuredFindings: (ver?.verifiedFindings ?? []).map {
                CanonicalNodeFindingCitation(summary: $0.summary, file: $0.file, line: $0.line, isVerifiedAgainstInspectedSource: true)
            },
            citations: ver?.verifiedReferences ?? [],
            validationResults: (ver?.violations ?? []).map { "\($0.gate.rawValue): \($0.detail)" },
            errors: (ver?.violations ?? []).map { "\($0.gate.rawValue): \($0.detail)" },
            upstreamDependencies: ["synth"],
            associatedEvidenceIDs: latest?.evidence ?? []
        ))

        // 6. Critic
        let criticAction = latest?.criticVerdict?.nextAction.rawValue ?? "NOT_RUN"
        let criticJSON = latest?.criticVerdict.flatMap {
            let e = JSONEncoder()
            e.outputFormatting = [.prettyPrinted, .sortedKeys]
            return (try? e.encode($0)).flatMap { String(data: $0, encoding: .utf8) }
        } ?? (latest?.criticInvalidReason ?? "not_collected")
        nodes.append(CanonicalNodeDiagnosticRecord(
            nodeID: "critic",
            runID: record.id,
            projectID: correlation.projectID,
            projectUUID: correlation.projectUUID,
            parentNodeID: "verifier",
            iterationID: "iter-\(latest?.number ?? 1)",
            nodeType: .critic,
            role: "critic",
            title: "Critic",
            assignedObjective: "Typed verdict against original objective and verified evidence",
            status: criticAction,
            repository: correlation.canonicalRepositoryPath,
            branch: correlation.branchName,
            commitSHA: correlation.commitSHA,
            workingDirectory: correlation.canonicalRepositoryPath,
            actualModel: latest?.actions.first(where: { $0.hasPrefix("critic:") }).map { String($0.dropFirst(7)) } ?? "unavailable",
            schedulingDecision: "critic_adjudication",
            routingRationale: "Independent critic evaluation",
            completeInputPrompt: "not_collected",
            rawProviderResponse: criticJSON,
            parsedAndNormalizedOutput: record.criticVerdictSummary,
            errors: latest?.criticInvalidReason.map { [$0] } ?? [],
            upstreamDependencies: ["verifier"]
        ))

        // 7. Acceptance Gate
        nodes.append(CanonicalNodeDiagnosticRecord(
            nodeID: "acceptance_gate",
            runID: record.id,
            projectID: correlation.projectID,
            projectUUID: correlation.projectUUID,
            parentNodeID: "critic",
            nodeType: .acceptanceGate,
            role: "acceptance_gate",
            title: "Acceptance Gate",
            assignedObjective: "Enforce all mandatory integrity gates and acceptance criteria",
            status: record.outcome == .completed ? "PASSED" : "BLOCKED",
            repository: correlation.canonicalRepositoryPath,
            branch: correlation.branchName,
            commitSHA: correlation.commitSHA,
            workingDirectory: correlation.canonicalRepositoryPath,
            assignedMachine: "control_plane",
            assignedProvider: "deterministic",
            assignedModel: "CompletionAdjudicator",
            assignedRuntime: "FleetCore",
            actualMachine: "control_plane",
            actualProvider: "deterministic",
            actualModel: "CompletionAdjudicator",
            actualRuntime: "FleetCore",
            schedulingDecision: "mandatory_acceptance_gate",
            routingRationale: "Deterministic completion adjudication",
            completeInputPrompt: "CompletionAdjudicator.decide(contract, verification, critic)",
            rawProviderResponse: "not_applicable",
            parsedAndNormalizedOutput: record.reason,
            privateReasoningStatus: "not_applicable",
            acceptanceResults: (record.contract?.acceptanceCriteria ?? []).map { c in
                let ok = ver?.criteriaSatisfied.contains(c.check) ?? false
                return "[\(ok ? "PASS" : "OUTSTANDING")] \(c.check.rawValue): \(c.text)"
            },
            errors: record.blockers,
            upstreamDependencies: ["critic"]
        ))

        // 8. Result
        nodes.append(CanonicalNodeDiagnosticRecord(
            nodeID: "result",
            runID: record.id,
            projectID: correlation.projectID,
            projectUUID: correlation.projectUUID,
            parentNodeID: "acceptance_gate",
            nodeType: .result,
            role: "result",
            title: "Result",
            assignedObjective: "Deliver verified outcome",
            status: record.outcome.rawValue,
            repository: correlation.canonicalRepositoryPath,
            branch: correlation.branchName,
            commitSHA: correlation.commitSHA,
            workingDirectory: correlation.canonicalRepositoryPath,
            actualMachine: "control_plane",
            actualModel: "not_applicable",
            schedulingDecision: "terminal_result",
            routingRationale: "Run finalization",
            rawProviderResponse: "not_applicable",
            parsedAndNormalizedOutput: record.finalDeliverable ?? record.reason,
            privateReasoningStatus: "not_applicable",
            startTimeUTC: endUTC,
            endTimeUTC: endUTC,
            durationSeconds: max(0, totalDur),
            totalTokens: record.tokensUsed,
            errors: record.outcome == .completed ? [] : [record.reason],
            upstreamDependencies: ["acceptance_gate"]
        ))

        return nodes
    }

    private static func synthesizeEvents(from record: ObjectiveRunRecord, correlation: CanonicalCorrelationIdentity) -> [CanonicalExecutionEventRecord] {
        var events: [CanonicalExecutionEventRecord] = []
        var seq = 1
        events.append(CanonicalExecutionEventRecord(
            sequenceNumber: seq,
            timestampUTC: ExactTimestampFormatter.utcISO8601(record.startedAt),
            relativeSeconds: 0,
            projectID: correlation.projectID,
            runID: record.id,
            nodeID: "planner",
            eventType: "PREFLIGHT",
            toState: (record.preflight?.passed ?? false) ? "PASSED" : "FAILED",
            detail: (record.preflight?.checks ?? []).joined(separator: "; ")
        ))
        seq += 1
        for it in record.iterations {
            events.append(CanonicalExecutionEventRecord(
                sequenceNumber: seq,
                timestampUTC: ExactTimestampFormatter.utcISO8601(it.startedAt),
                relativeSeconds: it.startedAt.timeIntervalSince(record.startedAt),
                projectID: correlation.projectID,
                runID: record.id,
                iterationID: "iter-\(it.number)",
                nodeID: "synth",
                workerID: it.worker,
                modelID: it.model,
                eventType: "ITERATION_STARTED",
                toState: "RUNNING",
                detail: "Iteration \(it.number) started"
            ))
            seq += 1
            events.append(CanonicalExecutionEventRecord(
                sequenceNumber: seq,
                timestampUTC: ExactTimestampFormatter.utcISO8601(it.finishedAt),
                relativeSeconds: it.finishedAt.timeIntervalSince(record.startedAt),
                projectID: correlation.projectID,
                runID: record.id,
                iterationID: "iter-\(it.number)",
                nodeID: "acceptance_gate",
                workerID: it.worker,
                modelID: it.model,
                eventType: "ITERATION_FINISHED",
                toState: it.outcome.rawValue,
                detail: it.reason
            ))
            seq += 1
        }
        return events
    }
}

// MARK: - 6. Complete 25-Section Execution Report Generator

public enum CompleteExecutionReportGenerator {
    public static func generateFullReportMarkdown(
        snapshot: CanonicalExecutionSnapshot,
        redactSecrets: Bool = true
    ) -> String {
        func r(_ s: String) -> String {
            redactSecrets ? DiagnosticSecretRedactor.redact(s).redactedText : s
        }

        var out: [String] = []
        out.append("# Fleet Complete Execution Diagnostic Report")
        if snapshot.isSyntheticFixture {
            out.append("> **SYNTHETIC REGRESSION FIXTURE**: \(snapshot.syntheticFixtureLabel ?? "Constructed regression fixture")")
        }
        out.append("")

        // 1. Executive execution summary
        out.append("## 1. Executive Execution Summary")
        out.append("- **Run ID**: `\(snapshot.runID)` · **Unified State**: `\(snapshot.unifiedState.rawValue)` · **Outcome**: `\(snapshot.outcome.rawValue)`")
        out.append("- **Execution Completion**: \(snapshot.dimensions.executionCompletion)")
        out.append("- **Task Completion**: \(snapshot.dimensions.taskCompletion)")
        out.append("- **Evidence Completeness**: \(snapshot.dimensions.evidenceCompleteness)")
        out.append("- **Validation Status**: \(snapshot.dimensions.validationStatus)")
        out.append("- **Critic Verdict**: \(snapshot.dimensions.criticVerdict)")
        out.append("- **Objective Achievement**: \(snapshot.dimensions.objectiveAchievement)")
        out.append("- **Acceptance Status**: \(snapshot.dimensions.acceptanceStatus)")
        out.append("- **Release Readiness**: \(snapshot.dimensions.releaseReadiness)")
        out.append("- **Final Reason**: \(r(snapshot.reason))")
        out.append("")

        // 2. Original objective and user prompt
        out.append("## 2. Original Objective and User Prompt")
        out.append("- **Objective Kind**: `\(snapshot.objectiveKind.rawValue)`")
        out.append("```")
        out.append(r(snapshot.originalPrompt))
        out.append("```")
        out.append("")

        // 3. Project and repository identity
        out.append("## 3. Project and Repository Identity")
        out.append("- **Project Name**: `\(snapshot.correlation.projectName)`")
        out.append("- **Project ID**: `\(snapshot.correlation.projectID)` · **Project UUID**: `\(snapshot.correlation.projectUUID)`")
        out.append("- **Repository Path**: `\(snapshot.correlation.canonicalRepositoryPath)`")
        out.append("- **Repository Identity**: `\(snapshot.correlation.repositoryIdentity)`")
        out.append("- **Branch**: `\(snapshot.correlation.branchName)` · **Commit SHA**: `\(snapshot.correlation.commitSHA)` · **Worktree**: `\(snapshot.correlation.worktreeID)`")
        out.append("")

        // 4. Fleet version and execution environment
        out.append("## 4. Fleet Version and Execution Environment")
        out.append("- **Fleet Version**: `\(snapshot.configuration.fleetVersion)` (build `\(snapshot.configuration.buildNumber)`)")
        out.append("- **Control Plane Host**: `\(snapshot.configuration.controlPlaneHost)` · **OS**: `\(snapshot.configuration.operatingSystem)` · **Arch**: `\(snapshot.configuration.architecture)`")
        out.append("- **MacBook Control-Plane-Only**: `\(snapshot.configuration.macBookControlPlaneOnly)`")
        out.append("")

        // 5. Orchestration configuration
        out.append("## 5. Orchestration Configuration")
        out.append("- **Pattern**: `\(snapshot.configuration.executionPattern)` · **Sequential Workers**: `\(snapshot.configuration.sequentialWorkers)` · **Max Subtasks**: \(snapshot.configuration.maxSubtasks)")
        out.append("- **Config Fingerprint**: `\(snapshot.configuration.configurationFingerprint)`")
        out.append("- **Budget**: maxIterations=\(snapshot.configuration.budget.maxIterations), maxTokens=\(snapshot.configuration.budget.maxTokens), maxSeconds=\(Int(snapshot.configuration.budget.maxSeconds))s, maxFilesInspected=\(snapshot.configuration.budget.maxFilesInspected), maxBytesPerFile=\(snapshot.configuration.budget.maxBytesPerFile)")
        if let loops = snapshot.loopCounterInventory {
            out.append("- **Loop Counters**: \(loops.displayTokens.joined(separator: " · "))")
        }
        out.append("")

        // 6. Available and selected models
        out.append("## 6. Available and Selected Models")
        out.append("- **Available Models**: \(snapshot.availableModels.isEmpty ? "unavailable" : snapshot.availableModels.joined(separator: ", "))")
        out.append("- **Selected Models**: \(snapshot.selectedModels.isEmpty ? "none" : snapshot.selectedModels.joined(separator: ", "))")
        out.append("")

        // 7. Worker inventory and health
        out.append("## 7. Worker Inventory and Health")
        if snapshot.workerInventory.isEmpty {
            out.append("- unavailable (worker inventory snapshot not collected)")
        } else {
            for w in snapshot.workerInventory {
                out.append("- `\(w.workerID)` [host=`\(w.hostID)`, provider=`\(w.providerKind)`, class=`\(w.capabilityClass)`, available=\(w.isAvailable), selected=\(w.isSelected), role=\(w.roleAssignment), health=\(w.healthNote)]")
            }
        }
        out.append("")

        // 8. Scheduling and resource allocation decisions
        out.append("## 8. Scheduling and Resource Allocation Decisions")
        out.append("- **Wazir Decision ID**: \(snapshot.wazirDecisionID ?? DiagnosticTruthLabels.noWazirDecision)")
        out.append("- **DeepSeek Session ID**: \(snapshot.deepseekSessionID ?? DiagnosticTruthLabels.noSession) · **Checkpoint ID**: \(snapshot.deepseekCheckpointID ?? DiagnosticTruthLabels.noSession)")
        if snapshot.schedulingDecisions.isEmpty {
            out.append("- none recorded")
        } else {
            for d in snapshot.schedulingDecisions { out.append("- \(r(d))") }
        }
        if !snapshot.subagentAllocationsByHost.isEmpty {
            out.append("- **Subagent Allocations by Host**: " + snapshot.subagentAllocationsByHost.keys.sorted().map { "\($0)=\(snapshot.subagentAllocationsByHost[$0] ?? 0)" }.joined(separator: ", "))
        }
        out.append("")

        // 9. Complete execution graph and dependencies
        out.append("## 9. Complete Execution Graph and Dependencies")
        for n in snapshot.nodes {
            let up = n.upstreamDependencies.isEmpty ? "root" : n.upstreamDependencies.joined(separator: ", ")
            let down = n.downstreamDependencies.isEmpty ? "leaf" : n.downstreamDependencies.joined(separator: ", ")
            out.append("- `\(n.nodeID)` [\(n.nodeType.displayName)] status=`\(n.status)` · upstream=[\(up)] · downstream=[\(down)]")
        }
        out.append("")

        // 10. Detailed report for every execution node
        out.append("## 10. Detailed Report for Every Execution Node (\(snapshot.nodes.count) nodes)")
        for n in snapshot.nodes {
            out.append(n.toMarkdown(redact: redactSecrets))
            out.append("")
        }

        // 11. All input prompts
        out.append("## 11. All Input Prompts")
        for n in snapshot.nodes where !n.completeInputPrompt.isEmpty && n.completeInputPrompt != "not_applicable" {
            out.append("### Prompt for `\(n.nodeID)` (\(n.title))")
            out.append("```")
            out.append(r(n.completeInputPrompt))
            out.append("```")
        }
        out.append("")

        // 12. All available raw model responses
        out.append("## 12. All Available Raw Model Responses")
        for n in snapshot.nodes where !n.rawProviderResponse.isEmpty && n.rawProviderResponse != "not_applicable" {
            out.append("### Raw Response from `\(n.nodeID)` (\(n.actualModel) @ \(n.actualMachine))")
            out.append("```")
            out.append(r(n.rawProviderResponse))
            out.append("```")
        }
        out.append("")

        // 13. Parsed and synthesized results
        out.append("## 13. Parsed and Synthesized Results")
        if let final = snapshot.finalDeliverable, !final.isEmpty {
            out.append("```")
            out.append(r(final))
            out.append("```")
        } else {
            out.append("- No verified final deliverable produced.")
        }
        out.append("")

        // 14. Chronological execution timeline
        out.append("## 14. Chronological Execution Timeline")
        out.append("- **Started**: `\(snapshot.startedAtUTC)` · **Finished**: `\(snapshot.finishedAtUTC ?? "not_finished")` · **Duration**: \(String(format: "%.2fs", snapshot.durationSeconds))")
        for ev in snapshot.events.sorted(by: { $0.sequenceNumber < $1.sequenceNumber }) {
            out.append("- `#\(ev.sequenceNumber)` `\(ev.timestampUTC)` (+\(String(format: "%.2fs", ev.relativeSeconds))) [\(ev.nodeID)] `\(ev.eventType)` → `\(ev.toState ?? "")`: \(r(ev.detail))")
        }
        out.append("")

        // 15. State transitions
        out.append("## 15. State Transitions")
        let transEvents = snapshot.events.filter { $0.fromState != nil || $0.toState != nil }
        if transEvents.isEmpty {
            out.append("- No explicit state transitions recorded.")
        } else {
            for ev in transEvents {
                out.append("- `\(ev.timestampUTC)` [\(ev.nodeID)] `\(ev.fromState ?? "?")` → `\(ev.toState ?? "?")` (\(r(ev.detail)))")
            }
        }
        if !snapshot.illegalTransitions.isEmpty {
            out.append("- **Illegal Transitions**: \(snapshot.illegalTransitions.joined(separator: "; "))")
        }
        out.append("")

        // 16. All execution logs
        out.append("## 16. All Execution Logs (\(snapshot.logs.count) entries)")
        if snapshot.logs.isEmpty {
            out.append("- No execution logs recorded.")
        } else {
            out.append("```")
            for l in snapshot.logs {
                out.append("[\(l.timestampUTC)] [+\(String(format: "%.2fs", l.relativeSeconds))] [\(l.severity.uppercased())] [\(l.nodeID)] \(r(l.message))")
            }
            out.append("```")
        }
        out.append("")

        // 17. Errors and exceptions
        out.append("## 17. Errors and Exceptions")
        let nodeErrors = snapshot.nodes.flatMap { n in
            (n.isMissingErrorMessage ? ["message not recorded"] : n.errors).map { "[\(n.nodeID)] \($0)" }
        }
        if snapshot.blockers.isEmpty && nodeErrors.isEmpty {
            out.append("- No errors or exceptions recorded.")
        } else {
            for b in snapshot.blockers { out.append("- Blocker: \(r(b))") }
            for e in nodeErrors { out.append("- Node Error: \(r(e))") }
        }
        out.append("")

        // 18. Retry and recovery attempts
        out.append("## 18. Retry and Recovery Attempts")
        let retried = snapshot.nodes.filter { $0.retryAttempts > 0 || !$0.previousFailureDetails.isEmpty }
        if retried.isEmpty && snapshot.recoveryLog.isEmpty {
            out.append("- No retries or recovery attempts recorded.")
        } else {
            for n in retried {
                out.append("- `\(n.nodeID)`: \(n.retryAttempts) retries — \(n.previousFailureDetails.map(r).joined(separator: "; "))")
            }
            for rec in snapshot.recoveryLog { out.append("- Recovery: \(r(rec))") }
        }
        out.append("")

        // 19. Evidence and validation
        out.append("## 19. Evidence and Validation")
        out.append("- **Verifier Summary**: \(snapshot.verifierVerdictSummary)")
        out.append("- **Inspected Files**: \(snapshot.inspectedFiles.count) of \(max(snapshot.candidateFileCount, snapshot.inspectedFiles.count)) candidate source files")
        if !snapshot.inspectedFiles.isEmpty {
            out.append("- Files: \(snapshot.inspectedFiles.joined(separator: ", "))")
        }
        if let v = snapshot.latestVerification {
            out.append("- **Verified References**: \(v.verifiedReferences.count) · **Fabricated**: \(v.fabricatedReferences.count) · **Foreign Project**: \(v.foreignProjectReferences.count)")
            out.append("- **Verified Findings**: \(v.verifiedFindings.count) · **Synthesized**: \(v.synthesizedFindingCount) · **Discrepancy**: \(v.findingCountDiscrepancy) · **Justified Zero Findings**: \(v.justifiedZeroFindings)")
        }
        out.append("")

        // 20. Acceptance criteria
        out.append("## 20. Acceptance Criteria")
        let satisfied = Set(snapshot.latestVerification?.criteriaSatisfied ?? [])
        for c in snapshot.acceptanceCriteria {
            let ok = satisfied.contains(c.check) || (c.check == .objectiveAddressed && snapshot.outcome == .completed)
            out.append("- [\(ok ? "x" : " ")] `\(c.check.rawValue)` (deterministic=\(c.deterministic)): \(c.text)")
        }
        out.append("")

        // 21. Critic evaluation
        out.append("## 21. Critic Evaluation")
        out.append("- **Summary**: \(snapshot.criticVerdictSummary)")
        if let cv = snapshot.latestCriticVerdict {
            out.append("- **objective_status**: `\(cv.objectiveStatus)` · **execution_status**: `\(cv.executionStatus)` · **evidence_status**: `\(cv.evidenceStatus)` · **next_action**: `\(cv.nextAction.rawValue)`")
            if !cv.blockingConditions.isEmpty { out.append("- **Blocking Conditions**: \(cv.blockingConditions.joined(separator: "; "))") }
            if !cv.remediation.isEmpty { out.append("- **Remediation**: \(cv.remediation.joined(separator: "; "))") }
        }
        out.append("")

        // 22. Objective completion assessment
        out.append("## 22. Objective Completion Assessment")
        out.append("- **Objective Achievement**: \(snapshot.dimensions.objectiveAchievement)")
        out.append("- **Acceptance Status**: \(snapshot.dimensions.acceptanceStatus)")
        out.append("- **Release Readiness**: \(snapshot.dimensions.releaseReadiness)")
        out.append("")

        // 23. Contradictions and diagnostic anomalies
        out.append("## 23. Contradictions and Diagnostic Anomalies (\(snapshot.contradictions.count))")
        if snapshot.contradictions.isEmpty {
            out.append("- No execution contradictions detected.")
        } else {
            for c in snapshot.contradictions {
                out.append("- **[\(c.severity.uppercased())] `\(c.code)` (`\(c.category.rawValue)`)**: \(c.title)")
                out.append("  - Detail: \(r(c.detail))")
                out.append("  - Fleet Location: `\(c.fleetSourceLocation)`")
                out.append("  - Remediation: \(c.remediation)")
            }
        }
        if !snapshot.missingRecords.isEmpty {
            out.append("- **Missing / Uncollected Records**: \(snapshot.missingRecords.joined(separator: "; "))")
        }
        out.append("")

        // 24. Resource and performance metrics
        out.append("## 24. Resource and Performance Metrics")
        out.append("- **Total Tokens**: \(snapshot.totalTokens) (\(DiagnosticTruthLabels.tokenScope))")
        out.append("- **Total Duration**: \(String(format: "%.2fs", snapshot.durationSeconds))")
        out.append("- **Nodes Count**: \(snapshot.nodes.count)")
        out.append("")

        // 25. Final outcome and failure classification
        out.append("## 25. Final Outcome and Failure Classification")
        out.append("- **Outcome**: `\(snapshot.outcome.rawValue)`")
        out.append("- **Unified Lifecycle State**: `\(snapshot.unifiedState.rawValue)`")
        out.append("- **Stop Reason**: `\(snapshot.stopReason)`")
        out.append("- **Reason**: \(r(snapshot.reason))")
        return out.joined(separator: "\n")
    }
}

// MARK: - 7. Dedicated Failure Diagnostics Report

public struct DedicatedFailureDiagnosticReport: Codable, Sendable, Equatable {
    public var runID: String
    public var outcome: String
    public var exactFailureMessage: String
    public var errorCode: String
    public var firstRecordedError: String
    public var lastRecordedError: String
    public var firstFailedNode: String
    public var failedAcceptanceCriteria: [String]
    public var relevantStateTransitions: [String]
    public var upstreamDependenciesContributingToFailure: [String]
    public var relevantRawModelResponses: [String: String]
    public var parserAndSchemaValidationErrors: [String]
    public var failedCommandsAndStackTraces: [String]
    public var retryHistory: [String]
    public var repositoryAndCommitIdentity: String
    public var workerAndModelIdentity: String
    public var missingExecutionEvidence: [String]
    public var configurationContradictions: [String]
    public var relevantFleetSourceLocations: [String]
    public var confirmedFailures: [String]
    public var suspectedRootCauses: [String]
}

public enum FailureDiagnosticsGenerator {
    public static func build(from snapshot: CanonicalExecutionSnapshot, redactSecrets: Bool = true) -> DedicatedFailureDiagnosticReport {
        func r(_ s: String) -> String {
            redactSecrets ? DiagnosticSecretRedactor.redact(s).redactedText : s
        }

        let allErrors = snapshot.blockers + snapshot.nodes.flatMap { n in n.errors.map { "[\(n.nodeID)] \($0)" } }
        let firstErr = allErrors.first ?? snapshot.reason
        let lastErr = allErrors.last ?? snapshot.reason
        let firstFailed = snapshot.nodes.first {
            let s = $0.status.lowercased()
            return s == "failed" || s == "blocked" || !$0.errors.isEmpty
        }

        let failedCriteria = (snapshot.latestVerification?.criteriaOutstanding ?? []).map(\.rawValue)
        let transitions = snapshot.events
            .filter { $0.fromState != nil || $0.toState != nil }
            .map { "\($0.timestampUTC) [\($0.nodeID)] \($0.fromState ?? "?") -> \($0.toState ?? "?") (\($0.detail))" }
            + snapshot.illegalTransitions.map { "ILLEGAL: \($0)" }

        let upstream = firstFailed?.upstreamDependencies ?? []
        var rawResponses: [String: String] = [:]
        for n in snapshot.nodes where !n.rawProviderResponse.isEmpty && n.rawProviderResponse != "not_applicable" && n.rawProviderResponse != "not_collected" {
            rawResponses[n.nodeID] = r(String(n.rawProviderResponse.prefix(4000)))
        }

        let parserErrors = snapshot.nodes.compactMap { n -> String? in
            let errs = n.errors.filter { $0.lowercased().contains("json") || $0.lowercased().contains("parse") || $0.lowercased().contains("schema") }
            return errs.isEmpty ? nil : "[\(n.nodeID)] \(errs.joined(separator: "; "))"
        }

        let failedCmds = snapshot.nodes.flatMap { n in
            n.commandsExecuted.filter { $0.exitCode != 0 }.map { "[\(n.nodeID)] `\($0.command)` exit=\($0.exitCode) stderr=\(r($0.stderr))" }
            + n.stackTraces.map { "[\(n.nodeID)] stack=\(r($0))" }
        }

        let retries = snapshot.nodes.filter { $0.retryAttempts > 0 || !$0.previousFailureDetails.isEmpty }
            .map { "\($0.nodeID): \($0.retryAttempts) retries (\(r($0.previousFailureDetails.joined(separator: "; "))))" }
            + snapshot.recoveryLog.map(r)

        let repoIdentity = "\(snapshot.correlation.projectName) (\(snapshot.correlation.canonicalRepositoryPath)) branch=\(snapshot.correlation.branchName) commit=\(snapshot.correlation.commitSHA)"
        let workerIdentity = "planned=\(snapshot.correlation.plannedModelID)@\(snapshot.correlation.plannedWorkerID) · actual=\(snapshot.correlation.actualModelID)@\(snapshot.correlation.actualWorkerID)"

        var missingEv: [String] = []
        if snapshot.inspectedFiles.isEmpty && snapshot.objectiveKind.requiresRepository {
            missingEv.append("Zero source files inspected")
        }
        if let v = snapshot.latestVerification, v.verifiedFindings.isEmpty && !v.justifiedZeroFindings {
            missingEv.append("Zero verified path:line findings extracted and zero findings not justified")
        }
        missingEv.append(contentsOf: snapshot.missingRecords)

        let contradictions = snapshot.contradictions.map { "[\($0.category.rawValue)] \($0.title)" }
        let fleetLocs = Array(Set(snapshot.contradictions.map(\.fleetSourceLocation))).sorted()

        var confirmed: [String] = []
        if snapshot.outcome != .completed {
            confirmed.append("Run terminated with outcome=\(snapshot.outcome.rawValue), stopReason=\(snapshot.stopReason): \(r(snapshot.reason))")
        }
        for b in snapshot.blockers { confirmed.append("Confirmed gate blocker: \(r(b))") }
        for e in allErrors.prefix(5) { confirmed.append("Confirmed error: \(r(e))") }

        var suspected: [String] = []
        for c in snapshot.contradictions where c.category != .evidencePipelineDefect || c.code != "GATE_ENFORCEMENT_NO_EXECUTION_EVIDENCE" {
            suspected.append("Suspected root cause [\(c.category.rawValue)]: \(c.title) — \(c.detail)")
        }
        if suspected.isEmpty && snapshot.outcome != .completed {
            suspected.append("Suspected root cause: Downstream failure triggered by \(r(firstErr))")
        }

        let errCode = snapshot.blockers.first?.split(separator: ":").first.map(String.init)
            ?? "ERR_\(snapshot.outcome.rawValue)"

        return DedicatedFailureDiagnosticReport(
            runID: snapshot.runID,
            outcome: snapshot.outcome.rawValue,
            exactFailureMessage: r(snapshot.reason),
            errorCode: errCode,
            firstRecordedError: r(firstErr),
            lastRecordedError: r(lastErr),
            firstFailedNode: firstFailed.map { "\($0.nodeID) (\($0.title))" } ?? "none",
            failedAcceptanceCriteria: failedCriteria,
            relevantStateTransitions: transitions,
            upstreamDependenciesContributingToFailure: upstream,
            relevantRawModelResponses: rawResponses,
            parserAndSchemaValidationErrors: parserErrors,
            failedCommandsAndStackTraces: failedCmds,
            retryHistory: retries,
            repositoryAndCommitIdentity: repoIdentity,
            workerAndModelIdentity: workerIdentity,
            missingExecutionEvidence: missingEv,
            configurationContradictions: contradictions,
            relevantFleetSourceLocations: fleetLocs,
            confirmedFailures: confirmed,
            suspectedRootCauses: suspected
        )
    }

    public static func generateFailureReportMarkdown(snapshot: CanonicalExecutionSnapshot, redactSecrets: Bool = true) -> String {
        let rep = build(from: snapshot, redactSecrets: redactSecrets)
        var lines: [String] = [
            "# Fleet Failure Diagnostic Report (`\(rep.runID)`)",
            "- **Outcome**: `\(rep.outcome)` · **Error Code**: `\(rep.errorCode)`",
            "- **Exact Failure Message**: \(rep.exactFailureMessage)",
            "- **First Recorded Error**: \(rep.firstRecordedError)",
            "- **Last Recorded Error**: \(rep.lastRecordedError)",
            "- **First Failed Node**: `\(rep.firstFailedNode)`",
            "- **Repository & Commit**: `\(rep.repositoryAndCommitIdentity)`",
            "- **Worker & Model Identity**: `\(rep.workerAndModelIdentity)`",
            "",
            "## Confirmed Failures",
        ]
        if rep.confirmedFailures.isEmpty {
            lines.append("- None (run did not fail)")
        } else {
            for f in rep.confirmedFailures { lines.append("- \(f)") }
        }
        lines.append("")
        lines.append("## Suspected Root Causes (Distinct from Downstream Symptoms)")
        if rep.suspectedRootCauses.isEmpty {
            lines.append("- None identified")
        } else {
            for s in rep.suspectedRootCauses { lines.append("- \(s)") }
        }
        lines.append("")
        lines.append("## Failed Acceptance Criteria")
        lines.append(rep.failedAcceptanceCriteria.isEmpty ? "- None" : rep.failedAcceptanceCriteria.map { "- `\($0)`" }.joined(separator: "\n"))
        lines.append("")
        lines.append("## Relevant State Transitions")
        lines.append(rep.relevantStateTransitions.isEmpty ? "- None" : rep.relevantStateTransitions.map { "- \($0)" }.joined(separator: "\n"))
        lines.append("")
        lines.append("## Upstream Dependencies Contributing to Failure")
        lines.append(rep.upstreamDependenciesContributingToFailure.isEmpty ? "- None" : rep.upstreamDependenciesContributingToFailure.map { "- `\($0)`" }.joined(separator: "\n"))
        lines.append("")
        lines.append("## Parser & Schema Validation Errors")
        lines.append(rep.parserAndSchemaValidationErrors.isEmpty ? "- None" : rep.parserAndSchemaValidationErrors.map { "- \($0)" }.joined(separator: "\n"))
        lines.append("")
        lines.append("## Failed Commands & Stack Traces")
        lines.append(rep.failedCommandsAndStackTraces.isEmpty ? "- None" : rep.failedCommandsAndStackTraces.map { "- \($0)" }.joined(separator: "\n"))
        lines.append("")
        lines.append("## Retry History")
        lines.append(rep.retryHistory.isEmpty ? "- None" : rep.retryHistory.map { "- \($0)" }.joined(separator: "\n"))
        lines.append("")
        lines.append("## Missing Execution Evidence")
        lines.append(rep.missingExecutionEvidence.isEmpty ? "- None" : rep.missingExecutionEvidence.map { "- \($0)" }.joined(separator: "\n"))
        lines.append("")
        lines.append("## Configuration Contradictions & Anomalies")
        lines.append(rep.configurationContradictions.isEmpty ? "- None" : rep.configurationContradictions.map { "- \($0)" }.joined(separator: "\n"))
        lines.append("")
        lines.append("## Relevant Fleet Source-Code Locations")
        lines.append(rep.relevantFleetSourceLocations.isEmpty ? "- None identified" : rep.relevantFleetSourceLocations.map { "- `\($0)`" }.joined(separator: "\n"))
        lines.append("")
        lines.append("## Relevant Raw Model Responses")
        if rep.relevantRawModelResponses.isEmpty {
            lines.append("- None available")
        } else {
            for (nid, text) in rep.relevantRawModelResponses.sorted(by: { $0.key < $1.key }) {
                lines.append("### `\(nid)`")
                lines.append("```")
                lines.append(text)
                lines.append("```")
            }
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - 8. Global Clipboard Payloads

public enum GlobalExecutionCopyKind: String, CaseIterable, Sendable {
    case fullExecutionReport = "Copy Full Execution Report"
    case failureDiagnostics = "Copy Failure Diagnostics"
    case allLogs = "Copy All Logs"
    case allModelResponses = "Copy All Model Responses"
    case allPrompts = "Copy All Prompts"
    case allEvidence = "Copy All Evidence"
    case executionTimeline = "Copy Execution Timeline"
    case executionConfiguration = "Copy Execution Configuration"
}

public enum GlobalExecutionCopyPayloadBuilder {
    public static func build(
        kind: GlobalExecutionCopyKind,
        snapshot: CanonicalExecutionSnapshot,
        redactSecrets: Bool = true
    ) -> (text: String, redactionSummary: RedactionAuditSummary) {
        let raw: String
        switch kind {
        case .fullExecutionReport:
            raw = CompleteExecutionReportGenerator.generateFullReportMarkdown(snapshot: snapshot, redactSecrets: false)
        case .failureDiagnostics:
            raw = FailureDiagnosticsGenerator.generateFailureReportMarkdown(snapshot: snapshot, redactSecrets: false)
        case .allLogs:
            if snapshot.logs.isEmpty {
                raw = "No logs recorded for run \(snapshot.runID)."
            } else {
                raw = snapshot.logs.map { "[\($0.timestampUTC)] [+\(String(format: "%.2fs", $0.relativeSeconds))] [\($0.severity.uppercased())] [\($0.nodeID)] \($0.message)" }.joined(separator: "\n")
            }
        case .allModelResponses:
            let parts = snapshot.nodes.filter { !$0.rawProviderResponse.isEmpty && $0.rawProviderResponse != "not_applicable" }.map {
                "## \($0.title) (`\($0.nodeID)`) — \($0.actualModel) @ \($0.actualMachine)\n\n### Raw Response\n\($0.rawProviderResponse)\n\n### Parsed Output\n\($0.parsedAndNormalizedOutput)"
            }
            raw = parts.isEmpty ? "No model responses recorded for run \(snapshot.runID)." : parts.joined(separator: "\n\n---\n\n")
        case .allPrompts:
            let parts = snapshot.nodes.filter { !$0.completeInputPrompt.isEmpty && $0.completeInputPrompt != "not_applicable" }.map {
                "## \($0.title) (`\($0.nodeID)`)\n\($0.completeInputPrompt)"
            }
            raw = parts.isEmpty ? snapshot.originalPrompt : parts.joined(separator: "\n\n---\n\n")
        case .allEvidence:
            let identity = FleetRuntimeVersionIdentity.current()
            let statusStamp = "\(snapshot.outcome.rawValue.uppercased()) [\(identity.versionIdentifier)]"
            var parts: [String] = [
                "# Execution Evidence (`\(snapshot.runID)`)",
                "- Version Identifier: `\(identity.versionIdentifier)`",
                "- Wazir Decision ID: \(snapshot.wazirDecisionID ?? DiagnosticTruthLabels.noWazirDecision)",
                "- DeepSeek Session ID: \(snapshot.deepseekSessionID ?? DiagnosticTruthLabels.noSession)",
                "- Stamped Status/Crash Code: `\(statusStamp)`",
                "- Evidence Completeness: \(snapshot.dimensions.evidenceCompleteness)",
                "- Verifier: \(snapshot.verifierVerdictSummary)",
                "- Inspected Files (\(snapshot.inspectedFiles.count)/\(max(snapshot.candidateFileCount, snapshot.inspectedFiles.count))):",
            ]
            parts.append(contentsOf: snapshot.inspectedFiles.map { "  - \($0)" })
            if let v = snapshot.latestVerification {
                parts.append("- Verified Findings (\(v.verifiedFindings.count)):")
                for f in v.verifiedFindings {
                    parts.append("  - \(f.file)\(f.line.map { ":\($0)" } ?? ""): \(f.summary)")
                }
                if !v.violations.isEmpty {
                    parts.append("- Gate Violations:")
                    for g in v.violations { parts.append("  - \(g.gate.rawValue): \(g.detail)") }
                }
            }
            raw = parts.joined(separator: "\n")
        case .executionTimeline:
            var parts: [String] = [
                "# Execution Timeline (`\(snapshot.runID)`)",
                "Started: \(snapshot.startedAtUTC) · Finished: \(snapshot.finishedAtUTC ?? "running") · Duration: \(String(format: "%.2fs", snapshot.durationSeconds))"
            ]
            for ev in snapshot.events.sorted(by: { $0.sequenceNumber < $1.sequenceNumber }) {
                parts.append("#\(ev.sequenceNumber)  \(ev.timestampUTC)  (+\(String(format: "%.2fs", ev.relativeSeconds)))  [\(ev.nodeID)]  \(ev.eventType)  \(ev.detail)")
            }
            raw = parts.joined(separator: "\n")
        case .executionConfiguration:
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            let cfgJSON = (try? enc.encode(snapshot.configuration)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            raw = """
            # Execution Configuration (`\(snapshot.runID)`)
            Project: \(snapshot.correlation.projectName) (\(snapshot.correlation.canonicalRepositoryPath))
            Branch: \(snapshot.correlation.branchName) @ \(snapshot.correlation.commitSHA)
            Available Models: \(snapshot.availableModels.joined(separator: ", "))
            Selected Models: \(snapshot.selectedModels.joined(separator: ", "))

            ```json
            \(cfgJSON)
            ```
            """
        }
        if redactSecrets {
            let r = DiagnosticSecretRedactor.redact(raw)
            return (r.redactedText, r.summary)
        }
        return (raw, RedactionAuditSummary())
    }
}

// MARK: - 9. Multi-Format Streaming Export & ZIP Bundle

public enum DiagnosticExportFormat: String, CaseIterable, Sendable {
    case markdown = "md"
    case json = "json"
    case plainText = "txt"
    case jsonl = "jsonl"
    case zipBundle = "zip"
}

public struct DiagnosticBundleFileEntry: Codable, Sendable, Equatable {
    public var relativePath: String
    public var byteCount: Int
    public var sha256: String
}

public struct DiagnosticBundleManifest: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var exportedAtUTC: String
    public var runID: String
    public var projectID: String
    public var projectUUID: String
    public var repositoryPath: String
    public var commitSHA: String
    public var outcome: String
    public var missingRecords: [String]
    public var redactionSummary: RedactionAuditSummary
    public var exportCompletenessPercent: Double
    public var files: [DiagnosticBundleFileEntry]
}

public enum ExecutionDiagnosticBundleExporter {
    public static func export(
        snapshot: CanonicalExecutionSnapshot,
        format: DiagnosticExportFormat,
        to destinationURL: URL,
        redactSecrets: Bool = true
    ) throws -> DiagnosticBundleManifest {
        switch format {
        case .markdown:
            let text = CompleteExecutionReportGenerator.generateFullReportMarkdown(snapshot: snapshot, redactSecrets: redactSecrets)
            try Data(text.utf8).write(to: destinationURL, options: .atomic)
            let red = redactSecrets ? DiagnosticSecretRedactor.redact(CompleteExecutionReportGenerator.generateFullReportMarkdown(snapshot: snapshot, redactSecrets: false)).summary : RedactionAuditSummary()
            return singleFileManifest(snapshot: snapshot, url: destinationURL, redaction: red)
        case .json:
            let json = encodePrettyJSON(snapshot, redactSecrets: redactSecrets)
            try Data(json.text.utf8).write(to: destinationURL, options: .atomic)
            return singleFileManifest(snapshot: snapshot, url: destinationURL, redaction: json.redaction)
        case .plainText:
            let text = CompleteExecutionReportGenerator.generateFullReportMarkdown(snapshot: snapshot, redactSecrets: redactSecrets)
            try Data(text.utf8).write(to: destinationURL, options: .atomic)
            return singleFileManifest(snapshot: snapshot, url: destinationURL, redaction: RedactionAuditSummary())
        case .jsonl:
            let jsonl = buildEventsJSONL(snapshot: snapshot, redactSecrets: redactSecrets)
            try Data(jsonl.text.utf8).write(to: destinationURL, options: .atomic)
            return singleFileManifest(snapshot: snapshot, url: destinationURL, redaction: jsonl.redaction)
        case .zipBundle:
            return try exportZipBundle(snapshot: snapshot, to: destinationURL, redactSecrets: redactSecrets)
        }
    }

    public static func exportZipBundle(
        snapshot: CanonicalExecutionSnapshot,
        to zipURL: URL,
        redactSecrets: Bool = true
    ) throws -> DiagnosticBundleManifest {
        let fm = FileManager.default
        let stagingParent = fm.temporaryDirectory.appendingPathComponent("fleet-export-\(UUID().uuidString)", isDirectory: true)
        let rootDirName = "fleet-run-\(snapshot.runID)"
        let rootDir = stagingParent.appendingPathComponent(rootDirName, isDirectory: true)
        try fm.createDirectory(at: rootDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingParent) }

        let subdirs = ["nodes", "prompts", "responses", "artifacts"]
        for d in subdirs {
            try fm.createDirectory(at: rootDir.appendingPathComponent(d, isDirectory: true), withIntermediateDirectories: true)
        }

        var entries: [DiagnosticBundleFileEntry] = []
        var totalRedactions = RedactionAuditSummary()

        func write(_ relPath: String, content: String) throws {
            let result = redactSecrets ? DiagnosticSecretRedactor.redact(content) : (redactedText: content, summary: RedactionAuditSummary())
            totalRedactions.merge(result.summary)
            let data = Data(result.redactedText.utf8)
            let fileURL = rootDir.appendingPathComponent(relPath)
            try data.write(to: fileURL, options: .atomic)
            entries.append(DiagnosticBundleFileEntry(
                relativePath: relPath,
                byteCount: data.count,
                sha256: PromptHashing.sha256(result.redactedText)
            ))
        }

        // Core reports
        let fullReport = CompleteExecutionReportGenerator.generateFullReportMarkdown(snapshot: snapshot, redactSecrets: false)
        let failureReport = FailureDiagnosticsGenerator.generateFailureReportMarkdown(snapshot: snapshot, redactSecrets: false)
        let summaryMD = """
        # Fleet Execution Summary (`\(snapshot.runID)`)
        - Project: \(snapshot.correlation.projectName) (`\(snapshot.correlation.canonicalRepositoryPath)`)
        - Branch / Commit: `\(snapshot.correlation.branchName)` @ `\(snapshot.correlation.commitSHA)`
        - Outcome: `\(snapshot.outcome.rawValue)` · Unified State: `\(snapshot.unifiedState.rawValue)`
        - Execution: \(snapshot.dimensions.executionCompletion)
        - Evidence: \(snapshot.dimensions.evidenceCompleteness)
        - Validation: \(snapshot.dimensions.validationStatus)
        - Critic: \(snapshot.dimensions.criticVerdict)
        - Objective: \(snapshot.dimensions.objectiveAchievement)
        - Acceptance: \(snapshot.dimensions.acceptanceStatus)
        - Contradictions: \(snapshot.contradictions.count)
        """
        try write("summary.md", content: summaryMD)
        try write("full-report.md", content: fullReport)
        try write("failure-report.md", content: failureReport)

        // JSON artifacts
        try write("execution.json", content: encodePrettyJSON(snapshot, redactSecrets: false).text)
        try write("configuration.json", content: encodePrettyJSON(snapshot.configuration, redactSecrets: false).text)
        try write("graph.json", content: encodePrettyJSON(snapshot.nodes.map { ["id": $0.nodeID, "type": $0.nodeType.rawValue, "status": $0.status, "upstream": $0.upstreamDependencies.joined(separator: ","), "downstream": $0.downstreamDependencies.joined(separator: ",")] }, redactSecrets: false).text)
        try write("workers.json", content: encodePrettyJSON(snapshot.workerInventory, redactSecrets: false).text)
        try write("evidence.json", content: encodePrettyJSON(["inspectedFiles": snapshot.inspectedFiles.joined(separator: ", "), "verifier": snapshot.verifierVerdictSummary], redactSecrets: false).text)
        try write("acceptance.json", content: encodePrettyJSON(snapshot.acceptanceCriteria, redactSecrets: false).text)
        try write("contradictions.json", content: encodePrettyJSON(snapshot.contradictions, redactSecrets: false).text)
        try write("metrics.json", content: encodePrettyJSON(["totalTokens": "\(snapshot.totalTokens)", "totalTokensScope": DiagnosticTruthLabels.tokenScope, "durationSeconds": String(format: "%.2f", snapshot.durationSeconds), "nodeCount": "\(snapshot.nodes.count)"], redactSecrets: false).text)

        // JSONL & plain text streams
        try write("timeline.jsonl", content: buildTimelineJSONL(snapshot: snapshot))
        try write("events.jsonl", content: buildEventsJSONL(snapshot: snapshot, redactSecrets: false).text)
        let logsTxt = snapshot.logs.map { "[\($0.timestampUTC)] [+\(String(format: "%.2fs", $0.relativeSeconds))] [\($0.severity.uppercased())] [\($0.nodeID)] \($0.message)" }.joined(separator: "\n")
        try write("logs.txt", content: logsTxt)

        // Per-node files (streamed individually to avoid concatenating huge prompts/responses in memory)
        for node in snapshot.nodes {
            let safeID = node.nodeID.replacingOccurrences(of: "/", with: "_")
            try write("nodes/\(safeID).json", content: node.toJSONString(redact: false))
            if !node.completeInputPrompt.isEmpty && node.completeInputPrompt != "not_applicable" {
                try write("prompts/\(safeID).txt", content: node.completeInputPrompt)
            }
            if !node.rawProviderResponse.isEmpty && node.rawProviderResponse != "not_applicable" {
                try write("responses/\(safeID).txt", content: node.rawProviderResponse)
            }
            if !node.artifactReferences.isEmpty {
                try write("artifacts/\(safeID)-refs.txt", content: node.artifactReferences.joined(separator: "\n"))
            }
        }

        let expectedCount = 15
        let completeness = min(100.0, Double(entries.count) / Double(expectedCount) * 100.0)
        let manifest = DiagnosticBundleManifest(
            schemaVersion: 1,
            exportedAtUTC: ExactTimestampFormatter.utcISO8601(),
            runID: snapshot.runID,
            projectID: snapshot.correlation.projectID,
            projectUUID: snapshot.correlation.projectUUID,
            repositoryPath: snapshot.correlation.canonicalRepositoryPath,
            commitSHA: snapshot.correlation.commitSHA,
            outcome: snapshot.outcome.rawValue,
            missingRecords: snapshot.missingRecords,
            redactionSummary: totalRedactions,
            exportCompletenessPercent: completeness,
            files: entries
        )
        let manifestJSON = encodePrettyJSON(manifest, redactSecrets: false).text
        try Data(manifestJSON.utf8).write(to: rootDir.appendingPathComponent("manifest.json"), options: .atomic)

        if fm.fileExists(atPath: zipURL.path) {
            try fm.removeItem(at: zipURL)
        }
        try fm.createDirectory(at: zipURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        proc.currentDirectoryURL = stagingParent
        proc.arguments = ["-r", "-q", zipURL.path, rootDirName]
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            throw FleetError("Failed to create ZIP diagnostic bundle at \(zipURL.path) (zip exited \(proc.terminationStatus))")
        }
        return manifest
    }

    private static func singleFileManifest(snapshot: CanonicalExecutionSnapshot, url: URL, redaction: RedactionAuditSummary) -> DiagnosticBundleManifest {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        return DiagnosticBundleManifest(
            schemaVersion: 1,
            exportedAtUTC: ExactTimestampFormatter.utcISO8601(),
            runID: snapshot.runID,
            projectID: snapshot.correlation.projectID,
            projectUUID: snapshot.correlation.projectUUID,
            repositoryPath: snapshot.correlation.canonicalRepositoryPath,
            commitSHA: snapshot.correlation.commitSHA,
            outcome: snapshot.outcome.rawValue,
            missingRecords: snapshot.missingRecords,
            redactionSummary: redaction,
            exportCompletenessPercent: 100.0,
            files: [DiagnosticBundleFileEntry(relativePath: url.lastPathComponent, byteCount: size, sha256: "single_file")]
        )
    }

    private static func encodePrettyJSON<T: Encodable>(_ value: T, redactSecrets: Bool) -> (text: String, redaction: RedactionAuditSummary) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        let raw = (try? enc.encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        if redactSecrets {
            let r = DiagnosticSecretRedactor.redact(raw)
            return (r.redactedText, r.summary)
        }
        return (raw, RedactionAuditSummary())
    }

    private static func buildTimelineJSONL(snapshot: CanonicalExecutionSnapshot) -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return snapshot.nodes.compactMap { n in
            let obj: [String: String] = [
                "nodeID": n.nodeID,
                "title": n.title,
                "status": n.status,
                "startTimeUTC": n.startTimeUTC,
                "endTimeUTC": n.endTimeUTC,
                "durationSeconds": String(format: "%.3f", n.durationSeconds)
            ]
            return (try? enc.encode(obj)).flatMap { String(data: $0, encoding: .utf8) }
        }.joined(separator: "\n")
    }

    private static func buildEventsJSONL(snapshot: CanonicalExecutionSnapshot, redactSecrets: Bool) -> (text: String, redaction: RedactionAuditSummary) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        let raw = snapshot.events.compactMap { ev in
            (try? enc.encode(ev)).flatMap { String(data: $0, encoding: .utf8) }
        }.joined(separator: "\n")
        if redactSecrets {
            let r = DiagnosticSecretRedactor.redact(raw)
            return (r.redactedText, r.summary)
        }
        return (raw, RedactionAuditSummary())
    }
}

// MARK: - 10. Regression Fixture for Lorecraft Execution 18518FB9

public enum LorecraftExecution18518FB9Fixture {
    /// Explicitly labeled synthetic regression fixture reproducing all diagnostic conditions
    /// observed in Lorecraft execution `18518FB9` (persisted runs E33D6245 / C5E589A1).
    public static func makeSnapshot() -> CanonicalExecutionSnapshot {
        let profile = RepositoryProfile(
            path: "/Users/example/Code/lorecraft",
            name: "lorecraft",
            branch: "main",
            commit: "d822f991",
            trackedFileCount: 39412,
            languages: ["TypeScript": 833, "Luau": 809, "JavaScript": 536, "Python": 184],
            technologies: ["typescript", "luau", "javascript", "python", "react", "vitest", "playwright", "cloudflare-workers"],
            buildSystems: ["npm", "cargo"],
            testCommands: ["cargo test"],
            topLevelEntries: ["apps", "src", "packages", "lorecraft-artifacts"]
        )
        let contract = ObjectiveContract(
            originalRequest: "do a code review and suggest changes",
            kind: .codeReview,
            profile: profile,
            budget: ExecutionBudget(maxIterations: 3, maxFilesInspected: 16)
        )
        let inspected = [
            "apps/api/src/ai-characters/index.ts",
            "apps/desktop/src-tauri/src/lib.rs",
            "apps/minecraft/scripts/src/bootstrap/index.ts",
            "apps/minecraft/src/entitlements.ts",
            "apps/native/android/src/lc/quest/lorecraft/MainActivity.java",
            "apps/roblox/src/client/AdventureClient.client.luau",
            "apps/web/src/App.tsx",
            "lorecraft-artifacts/roblox/src/ReplicatedStorage/LoreContent.luau",
            "src/map/contracts.ts",
            "src/map/camera/MapHudControls.tsx",
            "src/map/data/citiesDbClient.ts",
            "src/map/diagnostics/atlasDiagnostics.ts",
            "src/map/era/CompassRoseEraDial.tsx",
            "src/map/geography/canonicalGeography.ts",
            "src/map/labels/CartoucheLabels.tsx",
            "src/map/life/CityLifeEffects.tsx"
        ]
        let verification = DeliverableVerification(
            verdict: .failed,
            violations: [GateViolation(.noExecutionEvidence, "no finding cites an inspected file and zero findings is not justified")],
            citedReferences: [
                "apps/api/src/ai-characters/index.ts",
                "apps/roblox/src/client/AdventureClient.client.luau",
                "src/map/data/citiesDbClient.ts",
                "src/map/life/CityLifeEffects.tsx"
            ],
            verifiedReferences: [
                "apps/api/src/ai-characters/index.ts",
                "apps/roblox/src/client/AdventureClient.client.luau",
                "src/map/data/citiesDbClient.ts",
                "src/map/life/CityLifeEffects.tsx"
            ],
            fabricatedReferences: [],
            foreignProjectReferences: [],
            unsupportedTechnologies: [],
            fabricatedExecutionClaims: [],
            acknowledgedInability: [],
            recurredRejectedClaims: [],
            filesInspected: 16,
            verifiedFindings: [],
            synthesizedFindingCount: 0,
            reconciledFindingCount: 0,
            findingCountDiscrepancy: 0,
            justifiedZeroFindings: false,
            criteriaSatisfied: [.repositoryVerified, .sourceInspected, .noFabricatedReferences, .domainGrounded, .noFabricatedExecution, .deliverableNotPlan],
            criteriaOutstanding: [.findingsGrounded, .objectiveAddressed]
        )
        let criticVerdict = CriticVerdict(
            objectiveStatus: "met",
            executionStatus: "executed",
            evidenceStatus: "insufficient",
            projectContextValid: true,
            acceptanceCriteriaSatisfied: ["repository_verified", "source_inspected", "no_fabricated_references", "domain_grounded", "no_fabricated_execution", "deliverable_not_plan", "objective_addressed"],
            acceptanceCriteriaOutstanding: ["findings_grounded"],
            verifiedFindings: [],
            unsupportedClaims: ["apps/api/src/ai-characters/index.ts: Potential memory leak in cache management"],
            blockingConditions: ["no_execution_evidence"],
            remediation: ["The draft must cite inspected files for each finding or justify why zero findings are appropriate."],
            nextAction: .fail,
            evidenceReferences: []
        )
        let iter = IterationRecord(
            number: 1,
            startedAt: Date().addingTimeInterval(-60),
            finishedAt: Date(),
            promptVersion: "a2d39ed2c1",
            promptExcerpt: "ORIGINAL OBJECTIVE: do a code review and suggest changes",
            worker: "qwen3-coder:30b @ dgx (Ollama)",
            model: "qwen3-coder:30b",
            actions: ["synthesizer:qwen3-coder:30b", "verifier: FAILED", "critic:qwen3-coder:30b"],
            evidence: ["16 files inspected", "4 references verified", "0 grounded findings"],
            metrics: IterationMetrics.from(verification, tokens: 2108, duration: 30.9, objectiveComplete: false, tests: [], previousFindings: []),
            verification: verification,
            criticVerdict: criticVerdict,
            criticInvalidReason: nil,
            rejectedClaims: [],
            outcome: .failed,
            reason: "mandatory gate no_execution_evidence: no finding cites an inspected file and zero findings is not justified",
            deliverableExcerpt: "#### apps/api/src/ai-characters/index.ts\n- Potential memory leak in cache management\n  path:lines 72-75",
            deliverableFingerprint: "c9c5aab97b8a",
            measurableProgress: true,
            criticMisclassified: false
        )
        var record = ObjectiveRunRecord(request: "do a code review and suggest changes", kind: .codeReview)
        record.contract = contract
        record.inspectedFiles = inspected
        record.candidateFileCount = 1690
        record.iterations = [iter]
        record.outcome = .failed
        record.stopReason = .integrityGateFailed
        record.reason = "mandatory gate no_execution_evidence: no finding cites an inspected file and zero findings is not justified"
        record.criticVerdictSummary = "FAIL · objective met"
        record.verifierVerdictSummary = "FAILED · no_execution_evidence"
        record.blockers = ["no_execution_evidence: no finding cites an inspected file and zero findings is not justified"]
        record.tokensUsed = 2108
        record.isActive = false
        record.finishedAt = Date()
        record.unifiedState = .preflight
        record.illegalTransitions = ["Illegal orchestration transition EXECUTING → EXECUTING"]

        let plannerNode = CanonicalNodeDiagnosticRecord(
            nodeID: "planner",
            runID: "18518FB9-SYNTHETIC-FIXTURE",
            projectID: "project-5c1eea4aca79",
            projectUUID: "EDCD9784-EBA5-9E88-1028-DEF97F0D39D9",
            nodeType: .planner,
            role: "planner",
            title: "Planner",
            assignedObjective: "Preflight, objective contract and plan",
            status: "Completed",
            repository: "/Users/example/Code/lorecraft",
            branch: "main",
            commitSHA: "d822f991",
            workingDirectory: "/Users/example/Code/lorecraft",
            assignedMachine: "macbook",
            actualMachine: "macbook",
            errors: ["Illegal orchestration transition EXECUTING → EXECUTING"],
            upstreamDependencies: ["prompt"],
            logs: ["phase -> SCHEDULING", "Illegal orchestration transition EXECUTING → EXECUTING"]
        )

        return CanonicalExecutionSnapshot.build(
            from: record,
            liveNodes: [plannerNode],
            illegalTransitions: ["Illegal orchestration transition EXECUTING → EXECUTING"],
            subagentAllocationsByHost: ["macbook": 1, "dgx": 3, "jetson": 1],
            loopCounterInventory: CanonicalLoopCounterInventory(
                objectiveIteration: "1/2",
                flowLoopBudget: "1/3",
                promptEvolutionLoop: "1/8",
                distinctMaxBudgets: [2, 3, 8]
            ),
            reportedUIProgressPercent: 100,
            isSyntheticFixture: true,
            syntheticFixtureLabel: "Synthetic regression fixture reproducing Lorecraft execution 18518FB9 from persisted runs E33D6245/C5E589A1"
        )
    }
}
