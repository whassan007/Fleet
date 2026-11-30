import Foundation

// MARK: - DeepSeek Harness Models (Phase 3, C21–C28)

public enum DeepSeekSecurityClassification: String, Codable, Sendable, Equatable, CaseIterable, Comparable {
    case publicOpen = "public"
    case `internal` = "internal"
    case confidential = "confidential"
    case `private` = "private"
    case restricted = "restricted"

    private var rank: Int {
        switch self {
        case .publicOpen: return 0
        case .internal: return 1
        case .confidential: return 2
        case .private: return 3
        case .restricted: return 4
        }
    }

    public static func < (lhs: DeepSeekSecurityClassification, rhs: DeepSeekSecurityClassification) -> Bool {
        lhs.rank < rhs.rank
    }

    /// Subagents can never widen permissions (i.e. lower classification rank than parent).
    public func constrained(byParent parent: DeepSeekSecurityClassification) -> DeepSeekSecurityClassification {
        self.rank >= parent.rank ? self : parent
    }
}

public enum DeepSeekSessionState: String, Codable, Sendable, Equatable {
    case created
    case running
    case paused
    case stalled
    case resetting
    case ready
    case resetFailed = "reset_failed"
    case completed
    case cancelled
    case failed
    case closed
}

public enum DeepSeekTaskState: String, Codable, Sendable, Equatable {
    case pending
    case running
    case completed
    case cancelled
    case failed
}

public struct DeepSeekTaskRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { taskID }
    public var taskID: String
    public var parentTaskID: String?
    public var sessionID: String
    public var childSessionID: String?
    public var kind: String
    public var state: DeepSeekTaskState
    public var securityClassification: DeepSeekSecurityClassification
    public var retryCount: Int
    public var deadline: Date?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        taskID: String = UUID().uuidString,
        parentTaskID: String? = nil,
        sessionID: String,
        childSessionID: String? = nil,
        kind: String,
        state: DeepSeekTaskState = .pending,
        securityClassification: DeepSeekSecurityClassification = .internal,
        retryCount: Int = 0,
        deadline: Date? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.taskID = taskID
        self.parentTaskID = parentTaskID
        self.sessionID = sessionID
        self.childSessionID = childSessionID
        self.kind = kind
        self.state = state
        self.securityClassification = securityClassification
        self.retryCount = retryCount
        self.deadline = deadline
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct DeepSeekSessionRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { sessionID }
    public var sessionID: String
    public var projectID: String
    public var runID: String
    public var parentSessionID: String?
    public var parentTaskID: String?
    public var goalID: String?
    public var objective: String?
    public var state: DeepSeekSessionState
    public var securityClassification: DeepSeekSecurityClassification
    public var maxTokens: Int
    public var consumedTokens: Int
    public var maxCostUSD: Double
    public var consumedCostUSD: Double
    public var contextTokensUsed: Int
    public var contextWindowLimit: Int
    public var compactionCount: Int
    public var lastCompactedAt: Date?
    public var retryAttemptsTotal: Int
    public var deadline: Date?
    public var tasks: [DeepSeekTaskRecord]
    public var childSessionIDs: [String]
    public var createdAt: Date
    public var updatedAt: Date

    public var remainingTokens: Int { max(0, maxTokens - consumedTokens) }
    public var remainingCostUSD: Double { max(0.0, maxCostUSD - consumedCostUSD) }

    public init(
        sessionID: String = UUID().uuidString,
        projectID: String,
        runID: String = UUID().uuidString,
        parentSessionID: String? = nil,
        parentTaskID: String? = nil,
        goalID: String? = nil,
        objective: String? = nil,
        state: DeepSeekSessionState = .created,
        securityClassification: DeepSeekSecurityClassification = .internal,
        maxTokens: Int = 250_000,
        consumedTokens: Int = 0,
        maxCostUSD: Double = 25.0,
        consumedCostUSD: Double = 0.0,
        contextTokensUsed: Int = 0,
        contextWindowLimit: Int = 128_000,
        compactionCount: Int = 0,
        lastCompactedAt: Date? = nil,
        retryAttemptsTotal: Int = 0,
        deadline: Date? = nil,
        tasks: [DeepSeekTaskRecord] = [],
        childSessionIDs: [String] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.sessionID = sessionID
        self.projectID = projectID
        self.runID = runID
        self.parentSessionID = parentSessionID
        self.parentTaskID = parentTaskID
        self.goalID = goalID
        self.objective = objective
        self.state = state
        self.securityClassification = securityClassification
        self.maxTokens = maxTokens
        self.consumedTokens = consumedTokens
        self.maxCostUSD = maxCostUSD
        self.consumedCostUSD = consumedCostUSD
        self.contextTokensUsed = contextTokensUsed
        self.contextWindowLimit = contextWindowLimit
        self.compactionCount = compactionCount
        self.lastCompactedAt = lastCompactedAt
        self.retryAttemptsTotal = retryAttemptsTotal
        self.deadline = deadline
        self.tasks = tasks
        self.childSessionIDs = childSessionIDs
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct DeepSeekCheckpoint: Codable, Sendable, Equatable, Identifiable {
    public var id: String { checkpointID }
    public var checkpointID: String
    public var sessionID: String
    public var projectID: String
    public var runID: String
    public var sequenceNumber: Int
    public var label: String
    public var sessionSnapshot: DeepSeekSessionRecord
    public var createdAt: Date

    public init(
        checkpointID: String = UUID().uuidString,
        sessionID: String,
        projectID: String,
        runID: String,
        sequenceNumber: Int,
        label: String,
        sessionSnapshot: DeepSeekSessionRecord,
        createdAt: Date = Date()
    ) {
        self.checkpointID = checkpointID
        self.sessionID = sessionID
        self.projectID = projectID
        self.runID = runID
        self.sequenceNumber = sequenceNumber
        self.label = label
        self.sessionSnapshot = sessionSnapshot
        self.createdAt = createdAt
    }
}

public enum DeepSeekEventKind: String, Codable, Sendable, Equatable {
    case sessionCreated
    case goalStarted
    case modelRequested
    case modelCompleted
    case modelRetried
    case toolRequested
    case toolCompleted
    case subagentSpawned
    case contextCompacted
    case checkpointSaved
    case sessionRestored
    case sessionPaused
    case sessionResumed
    case taskCancelled
    case sessionClosed
    case runResetting
    case runResetCompleted
    case runResetFailed
    case runRestarted
    case gateRetried
    case staleResponseFenced
}

public struct DeepSeekHarnessEvent: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var timestamp: Date
    public var sessionID: String
    public var taskID: String?
    public var kind: DeepSeekEventKind
    public var summary: String
    public var metadata: [String: String]

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        sessionID: String,
        taskID: String? = nil,
        kind: DeepSeekEventKind,
        summary: String,
        metadata: [String: String] = [:]
    ) {
        self.id = id
        self.timestamp = timestamp
        self.sessionID = sessionID
        self.taskID = taskID
        self.kind = kind
        self.summary = summary
        self.metadata = metadata
    }
}

// MARK: - §10 Request / Response Contracts

public struct DeepSeekCreateSessionRequest: Codable, Sendable, Equatable {
    public var sessionID: String?
    public var projectID: String
    public var runID: String?
    public var securityClassification: DeepSeekSecurityClassification
    public var maxTokens: Int
    public var maxCostUSD: Double
    public var contextWindowLimit: Int
    public var deadline: Date?

    public init(
        sessionID: String? = nil,
        projectID: String,
        runID: String? = nil,
        securityClassification: DeepSeekSecurityClassification = .internal,
        maxTokens: Int = 250_000,
        maxCostUSD: Double = 25.0,
        contextWindowLimit: Int = 128_000,
        deadline: Date? = nil
    ) {
        self.sessionID = sessionID
        self.projectID = projectID
        self.runID = runID
        self.securityClassification = securityClassification
        self.maxTokens = maxTokens
        self.maxCostUSD = maxCostUSD
        self.contextWindowLimit = contextWindowLimit
        self.deadline = deadline
    }
}

public struct DeepSeekStartGoalRequest: Codable, Sendable, Equatable {
    public var sessionID: String
    public var goalID: String?
    public var objective: String

    public init(sessionID: String, goalID: String? = nil, objective: String) {
        self.sessionID = sessionID
        self.goalID = goalID
        self.objective = objective
    }
}

public struct DeepSeekModelRequest: Codable, Sendable, Equatable {
    public var sessionID: String
    public var taskID: String
    public var requestedModel: String
    public var preferredWorkerID: String?
    public var preferredEndpointURL: String?
    public var estimatedTokens: Int
    public var estimatedCostUSD: Double
    public var promptTokens: Int
    public var maxRetries: Int

    public init(
        sessionID: String,
        taskID: String = UUID().uuidString,
        requestedModel: String,
        preferredWorkerID: String? = nil,
        preferredEndpointURL: String? = nil,
        estimatedTokens: Int = 4096,
        estimatedCostUSD: Double = 0.0,
        promptTokens: Int = 1024,
        maxRetries: Int = 3
    ) {
        self.sessionID = sessionID
        self.taskID = taskID
        self.requestedModel = requestedModel
        self.preferredWorkerID = preferredWorkerID
        self.preferredEndpointURL = preferredEndpointURL
        self.estimatedTokens = estimatedTokens
        self.estimatedCostUSD = estimatedCostUSD
        self.promptTokens = promptTokens
        self.maxRetries = maxRetries
    }
}

public struct DeepSeekModelResponse: Codable, Sendable, Equatable {
    public var taskID: String
    public var selectedModel: String
    public var selectedWorkerID: String
    public var endpointURL: String
    public var fencingToken: UInt64
    public var actualTokens: Int
    public var actualCostUSD: Double
    public var attempts: Int
    public var outputText: String

    public init(
        taskID: String,
        selectedModel: String,
        selectedWorkerID: String,
        endpointURL: String,
        fencingToken: UInt64,
        actualTokens: Int,
        actualCostUSD: Double,
        attempts: Int,
        outputText: String
    ) {
        self.taskID = taskID
        self.selectedModel = selectedModel
        self.selectedWorkerID = selectedWorkerID
        self.endpointURL = endpointURL
        self.fencingToken = fencingToken
        self.actualTokens = actualTokens
        self.actualCostUSD = actualCostUSD
        self.attempts = attempts
        self.outputText = outputText
    }
}

public struct DeepSeekExecutionRequest: Codable, Sendable, Equatable {
    public var sessionID: String
    public var taskID: String
    public var toolName: String
    public var argumentsSummary: String
    public var preferredWorkerID: String?
    public var requiresWrite: Bool

    public init(
        sessionID: String,
        taskID: String = UUID().uuidString,
        toolName: String,
        argumentsSummary: String = "",
        preferredWorkerID: String? = nil,
        requiresWrite: Bool = false
    ) {
        self.sessionID = sessionID
        self.taskID = taskID
        self.toolName = toolName
        self.argumentsSummary = argumentsSummary
        self.preferredWorkerID = preferredWorkerID
        self.requiresWrite = requiresWrite
    }
}

public struct DeepSeekExecutionResponse: Codable, Sendable, Equatable {
    public var taskID: String
    public var toolName: String
    public var workerID: String
    public var fencingToken: UInt64
    public var success: Bool
    public var artifactPaths: [String]
    public var summary: String

    public init(
        taskID: String,
        toolName: String,
        workerID: String,
        fencingToken: UInt64,
        success: Bool,
        artifactPaths: [String] = [],
        summary: String
    ) {
        self.taskID = taskID
        self.toolName = toolName
        self.workerID = workerID
        self.fencingToken = fencingToken
        self.success = success
        self.artifactPaths = artifactPaths
        self.summary = summary
    }
}

public struct DeepSeekSubagentRequest: Codable, Sendable, Equatable {
    public var parentSessionID: String
    public var parentTaskID: String
    public var objective: String
    public var requestedClassification: DeepSeekSecurityClassification
    public var requestedTokenSlice: Int
    public var requestedCostSliceUSD: Double
    public var requestedDeadline: Date?

    public init(
        parentSessionID: String,
        parentTaskID: String,
        objective: String,
        requestedClassification: DeepSeekSecurityClassification = .internal,
        requestedTokenSlice: Int = 32_000,
        requestedCostSliceUSD: Double = 5.0,
        requestedDeadline: Date? = nil
    ) {
        self.parentSessionID = parentSessionID
        self.parentTaskID = parentTaskID
        self.objective = objective
        self.requestedClassification = requestedClassification
        self.requestedTokenSlice = requestedTokenSlice
        self.requestedCostSliceUSD = requestedCostSliceUSD
        self.requestedDeadline = requestedDeadline
    }
}

public struct DeepSeekSessionStatus: Codable, Sendable, Equatable {
    public var sessionID: String
    public var projectID: String
    public var runID: String
    public var state: DeepSeekSessionState
    public var remainingTokens: Int
    public var remainingCostUSD: Double
    public var contextTokensUsed: Int
    public var contextWindowLimit: Int
    public var compactionCount: Int
    public var activeTaskCount: Int
    public var childSessionCount: Int
    public var checkpointCount: Int

    public init(
        sessionID: String,
        projectID: String,
        runID: String,
        state: DeepSeekSessionState,
        remainingTokens: Int,
        remainingCostUSD: Double,
        contextTokensUsed: Int,
        contextWindowLimit: Int,
        compactionCount: Int,
        activeTaskCount: Int,
        childSessionCount: Int,
        checkpointCount: Int
    ) {
        self.sessionID = sessionID
        self.projectID = projectID
        self.runID = runID
        self.state = state
        self.remainingTokens = remainingTokens
        self.remainingCostUSD = remainingCostUSD
        self.contextTokensUsed = contextTokensUsed
        self.contextWindowLimit = contextWindowLimit
        self.compactionCount = compactionCount
        self.activeTaskCount = activeTaskCount
        self.childSessionCount = childSessionCount
        self.checkpointCount = checkpointCount
    }
}

public enum DeepSeekHarnessError: Error, Sendable, Equatable, CustomStringConvertible {
    case sessionNotFound(String)
    case sessionClosedOrCancelled(String, DeepSeekSessionState)
    case checkpointNotFound(String)
    case deadlineExceeded(String)
    case transientProviderError(String)
    case nonRetryableProviderError(String)
    case retryBudgetExhausted(attempts: Int, lastError: String)

    public var description: String {
        switch self {
        case .sessionNotFound(let id):
            return "DeepSeek session '\(id)' not found."
        case .sessionClosedOrCancelled(let id, let state):
            return "DeepSeek session '\(id)' is \(state.rawValue)."
        case .checkpointNotFound(let id):
            return "DeepSeek checkpoint '\(id)' not found."
        case .deadlineExceeded(let id):
            return "DeepSeek session '\(id)' exceeded its deadline."
        case .transientProviderError(let msg):
            return "Transient provider error: \(msg)"
        case .nonRetryableProviderError(let msg):
            return "Non-retryable provider error: \(msg)"
        case .retryBudgetExhausted(let attempts, let lastError):
            return "Provider retries exhausted after \(attempts) attempt(s): \(lastError)"
        }
    }
}

// MARK: - Provider & Tool Callbacks

public typealias DeepSeekRemoteModelHandler = @Sendable (
    _ model: String,
    _ endpointURL: String,
    _ fencingToken: UInt64,
    _ attempt: Int
) async throws -> (text: String, tokens: Int, costUSD: Double)

public typealias DeepSeekRemoteToolHandler = @Sendable (
    _ toolName: String,
    _ argumentsSummary: String,
    _ workerID: String,
    _ fencingToken: UInt64
) async throws -> (success: Bool, artifactPaths: [String], summary: String)

// MARK: - DeepSeekHarnessRuntimeAdapter

/// Phase 3 DeepSeek Harness runtime adapter implementing the §10 logical interface
/// with mandatory Wazir mediation, subagent inheritance, context compaction (C24),
/// bounded provider-aware retries (C25), durable persistence (C26), and
/// cancellation propagation (C28).
public actor DeepSeekHarnessRuntimeAdapter {
    private let storage: FleetStorage
    private let wazirAuthority: WazirAuthorityBridge
    private let remoteOnlyPolicy: RemoteOnlyExecutionPolicy
    public let contractCoordinator = DeepSeekContractRuntimeCoordinator()

    private var sessions: [String: DeepSeekSessionRecord] = [:]
    private var checkpoints: [String: [DeepSeekCheckpoint]] = [:]
    private var portableCheckpoints: [String: [DeepSeekPortableCheckpointContract]] = [:]
    private var scopedContexts: [String: DeepSeekAgentScopedContext] = [:]
    private var unifiedTrace: [String: [UnifiedExecutionTraceEvent]] = [:]
    private var events: [String: [DeepSeekHarnessEvent]] = [:]
    private var eventContinuations: [String: [UUID: AsyncStream<DeepSeekHarnessEvent>.Continuation]] = [:]
    private var invalidatedCheckpointIDs: Set<String> = []
    private var resetSessionIDs: Set<String> = []
    private var activeRunGenerations: [String: (runID: String, executionGeneration: Int, rootRunID: String)] = [:]
    private var fencedRunIDs: Set<String> = []
    private var crashedSessionIDs: Set<String> = []

    public init(
        storage: FleetStorage = FleetStorage.inMemoryOrFallback(),
        wazirAuthority: WazirAuthorityBridge,
        remoteOnlyPolicy: RemoteOnlyExecutionPolicy = .shared
    ) {
        self.storage = storage
        self.wazirAuthority = wazirAuthority
        self.remoteOnlyPolicy = remoteOnlyPolicy

        if let savedSessions = try? storage.loadAll(DeepSeekSessionRecord.self, namespace: "deepseek_sessions") {
            for session in savedSessions {
                self.sessions[session.sessionID] = session
            }
        }
        if let savedCheckpoints = try? storage.loadAll(DeepSeekCheckpoint.self, namespace: "deepseek_checkpoints") {
            for cp in savedCheckpoints {
                self.checkpoints[cp.sessionID, default: []].append(cp)
            }
            for key in self.checkpoints.keys {
                self.checkpoints[key]?.sort { $0.sequenceNumber < $1.sequenceNumber }
            }
        }
        if let savedEvents = try? storage.loadAll(DeepSeekHarnessEvent.self, namespace: "deepseek_events") {
            for ev in savedEvents {
                self.events[ev.sessionID, default: []].append(ev)
            }
            for key in self.events.keys {
                self.events[key]?.sort { $0.timestamp < $1.timestamp }
            }
        }
    }

    // MARK: - §10 Logical Interface

    public func createSession(_ req: DeepSeekCreateSessionRequest) async -> DeepSeekSessionRecord {
        let sid = req.sessionID ?? UUID().uuidString
        let rid = req.runID ?? UUID().uuidString
        let session = DeepSeekSessionRecord(
            sessionID: sid,
            projectID: req.projectID,
            runID: rid,
            state: .created,
            securityClassification: req.securityClassification,
            maxTokens: max(1, req.maxTokens),
            maxCostUSD: max(0.0, req.maxCostUSD),
            contextWindowLimit: max(4096, req.contextWindowLimit),
            deadline: req.deadline
        )
        sessions[sid] = session
        persistSession(session)
        await wazirAuthority.setSessionBudget(sessionID: sid, maxTokens: session.maxTokens, maxCostUSD: session.maxCostUSD)
        emitEvent(sessionID: sid, kind: .sessionCreated, summary: "Session created for project \(req.projectID)")
        return session
    }

    public func startGoal(_ req: DeepSeekStartGoalRequest) async throws -> DeepSeekSessionRecord {
        guard var session = sessions[req.sessionID] else {
            throw DeepSeekHarnessError.sessionNotFound(req.sessionID)
        }
        guard session.state != .cancelled && session.state != .closed else {
            throw DeepSeekHarnessError.sessionClosedOrCancelled(req.sessionID, session.state)
        }
        let goalID = req.goalID ?? UUID().uuidString
        _ = await wazirAuthority.registerGoal(
            goalID: goalID,
            sessionID: session.sessionID,
            projectID: session.projectID,
            objective: req.objective
        )
        session.goalID = goalID
        session.objective = req.objective
        session.state = .running
        session.updatedAt = Date()
        sessions[req.sessionID] = session
        persistSession(session)
        emitEvent(sessionID: req.sessionID, kind: .goalStarted, summary: "Goal started: \(req.objective)", metadata: ["goalID": goalID])
        return session
    }

    /// Mandatory Wazir mediation:
    /// DeepSeek request -> Wazir policy -> budget reservation -> model/endpoint selection ->
    /// capacity reservation -> remote inference (with C25 bounded retries) -> usage reconciliation.
    public func requestModel(
        _ req: DeepSeekModelRequest,
        remoteHandler: DeepSeekRemoteModelHandler? = nil
    ) async throws -> DeepSeekModelResponse {
        guard var session = sessions[req.sessionID] else {
            throw DeepSeekHarnessError.sessionNotFound(req.sessionID)
        }
        guard !crashedSessionIDs.contains(req.sessionID) else {
            throw DeepSeekHarnessError.sessionClosedOrCancelled(req.sessionID, .failed)
        }
        guard !fencedRunIDs.contains(session.runID), !resetSessionIDs.contains(req.sessionID) else {
            throw DeepSeekHarnessError.sessionClosedOrCancelled(req.sessionID, .cancelled)
        }
        guard session.state == .running || session.state == .created else {
            throw DeepSeekHarnessError.sessionClosedOrCancelled(req.sessionID, session.state)
        }
        if let deadline = session.deadline, Date() > deadline {
            throw DeepSeekHarnessError.deadlineExceeded(req.sessionID)
        }

        // C24: Context window compaction check before model dispatch
        compactContextIfNeeded(session: &session, incomingTokens: req.promptTokens)

        let task = DeepSeekTaskRecord(
            taskID: req.taskID,
            sessionID: session.sessionID,
            kind: "model:\(req.requestedModel)",
            state: .running,
            securityClassification: session.securityClassification,
            deadline: session.deadline
        )
        upsertTask(task, in: &session)
        sessions[session.sessionID] = session
        persistSession(session)

        emitEvent(sessionID: session.sessionID, taskID: req.taskID, kind: .modelRequested, summary: "Requesting model \(req.requestedModel)")

        let wazirReq = WazirModelMediationRequest(
            sessionID: session.sessionID,
            projectID: session.projectID,
            runID: session.runID,
            taskID: req.taskID,
            requestedModel: req.requestedModel,
            preferredWorkerID: req.preferredWorkerID,
            preferredEndpointURL: req.preferredEndpointURL,
            estimatedTokens: req.estimatedTokens,
            estimatedCostUSD: req.estimatedCostUSD,
            securityClassification: session.securityClassification.rawValue,
            privacySensitive: session.securityClassification >= .private
        )

        let decision = try await wazirAuthority.mediateModelRequest(wazirReq)
        guard let reservation = decision.budgetReservation, let lease = decision.capacityLease else {
            throw DeepSeekHarnessError.nonRetryableProviderError("Wazir mediation returned no reservation or lease")
        }

        let maxAttempts = max(1, min(req.maxRetries, 5))
        var attempts = 0
        var lastErrorDescription = ""

        while attempts < maxAttempts {
            attempts += 1
            if Task.isCancelled || sessions[req.sessionID]?.state == .cancelled {
                await wazirAuthority.reconcileModelUsage(reservationID: reservation.reservationID, leaseID: lease.leaseID, actualTokens: 0, actualCostUSD: 0)
                throw DeepSeekHarnessError.sessionClosedOrCancelled(req.sessionID, .cancelled)
            }

            do {
                let result: (text: String, tokens: Int, costUSD: Double)
                if let remoteHandler {
                    result = try await remoteHandler(decision.selectedModel, decision.endpointURL, lease.fencingToken, attempts)
                } else {
                    result = (
                        text: "[Wazir-mediated \(decision.selectedModel) @ \(decision.selectedWorkerID) fence=\(lease.fencingToken)]",
                        tokens: min(req.estimatedTokens, max(1, req.promptTokens + 128)),
                        costUSD: req.estimatedCostUSD
                    )
                }

                await wazirAuthority.reconcileModelUsage(
                    reservationID: reservation.reservationID,
                    leaseID: lease.leaseID,
                    actualTokens: result.tokens,
                    actualCostUSD: result.costUSD
                )

                var refreshed = sessions[req.sessionID] ?? session
                refreshed.consumedTokens += result.tokens
                refreshed.consumedCostUSD += result.costUSD
                refreshed.contextTokensUsed += req.promptTokens + result.tokens
                refreshed.retryAttemptsTotal += max(0, attempts - 1)
                refreshed.updatedAt = Date()
                var completedTask = task
                completedTask.state = .completed
                completedTask.retryCount = attempts - 1
                completedTask.updatedAt = Date()
                upsertTask(completedTask, in: &refreshed)
                sessions[req.sessionID] = refreshed
                persistSession(refreshed)

                emitEvent(
                    sessionID: req.sessionID,
                    taskID: req.taskID,
                    kind: .modelCompleted,
                    summary: "Model \(decision.selectedModel) completed in \(attempts) attempt(s) (\(result.tokens) tok)",
                    metadata: ["worker": decision.selectedWorkerID, "fencingToken": "\(lease.fencingToken)"]
                )

                return DeepSeekModelResponse(
                    taskID: req.taskID,
                    selectedModel: decision.selectedModel,
                    selectedWorkerID: decision.selectedWorkerID,
                    endpointURL: decision.endpointURL,
                    fencingToken: lease.fencingToken,
                    actualTokens: result.tokens,
                    actualCostUSD: result.costUSD,
                    attempts: attempts,
                    outputText: result.text
                )
            } catch {
                lastErrorDescription = String(describing: error)
                if !isRetryableProviderError(error) || attempts >= maxAttempts {
                    await wazirAuthority.reconcileModelUsage(reservationID: reservation.reservationID, leaseID: lease.leaseID, actualTokens: 0, actualCostUSD: 0)
                    var failedSession = sessions[req.sessionID] ?? session
                    var failedTask = task
                    failedTask.state = .failed
                    failedTask.retryCount = attempts - 1
                    failedTask.updatedAt = Date()
                    upsertTask(failedTask, in: &failedSession)
                    failedSession.retryAttemptsTotal += max(0, attempts - 1)
                    sessions[req.sessionID] = failedSession
                    persistSession(failedSession)
                    if !isRetryableProviderError(error) {
                        throw error
                    }
                    throw DeepSeekHarnessError.retryBudgetExhausted(attempts: attempts, lastError: lastErrorDescription)
                }

                emitEvent(
                    sessionID: req.sessionID,
                    taskID: req.taskID,
                    kind: .modelRetried,
                    summary: "Retrying model \(decision.selectedModel) (attempt \(attempts)/\(maxAttempts)): \(lastErrorDescription)"
                )
                let delayNs = UInt64(min(1_000_000_000, 50_000_000 * (1 << (attempts - 1))))
                try? await Task.sleep(nanoseconds: delayNs)
            }
        }

        throw DeepSeekHarnessError.retryBudgetExhausted(attempts: attempts, lastError: lastErrorDescription)
    }

    /// Mandatory Wazir mediation:
    /// DeepSeek tool call -> project-context validation -> security policy ->
    /// Wazir worker selection -> lease -> remote execution -> artifacts/evidence -> outcome reconciliation.
    public func requestExecution(
        _ req: DeepSeekExecutionRequest,
        remoteHandler: DeepSeekRemoteToolHandler? = nil
    ) async throws -> DeepSeekExecutionResponse {
        guard var session = sessions[req.sessionID] else {
            throw DeepSeekHarnessError.sessionNotFound(req.sessionID)
        }
        guard !crashedSessionIDs.contains(req.sessionID) else {
            throw DeepSeekHarnessError.sessionClosedOrCancelled(req.sessionID, .failed)
        }
        guard !fencedRunIDs.contains(session.runID), !resetSessionIDs.contains(req.sessionID) else {
            throw DeepSeekHarnessError.sessionClosedOrCancelled(req.sessionID, .cancelled)
        }
        guard session.state == .running || session.state == .created else {
            throw DeepSeekHarnessError.sessionClosedOrCancelled(req.sessionID, session.state)
        }
        if let deadline = session.deadline, Date() > deadline {
            throw DeepSeekHarnessError.deadlineExceeded(req.sessionID)
        }

        let task = DeepSeekTaskRecord(
            taskID: req.taskID,
            sessionID: session.sessionID,
            kind: "tool:\(req.toolName)",
            state: .running,
            securityClassification: session.securityClassification,
            deadline: session.deadline
        )
        upsertTask(task, in: &session)
        sessions[session.sessionID] = session
        persistSession(session)

        emitEvent(sessionID: req.sessionID, taskID: req.taskID, kind: .toolRequested, summary: "Tool requested: \(req.toolName)")

        let wazirReq = WazirToolMediationRequest(
            sessionID: session.sessionID,
            projectID: session.projectID,
            runID: session.runID,
            taskID: req.taskID,
            toolName: req.toolName,
            argumentsSummary: req.argumentsSummary,
            preferredWorkerID: req.preferredWorkerID,
            securityClassification: session.securityClassification.rawValue,
            requiresWrite: req.requiresWrite
        )

        let decision = try await wazirAuthority.mediateToolExecution(wazirReq)
        guard let lease = decision.lease else {
            throw DeepSeekHarnessError.nonRetryableProviderError("Wazir tool mediation returned no lease")
        }

        let outcome: (success: Bool, artifactPaths: [String], summary: String)
        if let remoteHandler {
            outcome = try await remoteHandler(req.toolName, req.argumentsSummary, decision.workerID, lease.fencingToken)
        } else {
            outcome = (
                success: true,
                artifactPaths: [],
                summary: "[Wazir-leased tool \(req.toolName) on \(decision.workerID) fence=\(lease.fencingToken)]"
            )
        }

        await wazirAuthority.reconcileToolOutcome(
            leaseID: lease.leaseID,
            sessionID: session.sessionID,
            projectID: session.projectID,
            taskID: req.taskID,
            success: outcome.success,
            artifactPaths: outcome.artifactPaths,
            summary: outcome.summary
        )

        var refreshed = sessions[req.sessionID] ?? session
        var updatedTask = task
        updatedTask.state = outcome.success ? .completed : .failed
        updatedTask.updatedAt = Date()
        upsertTask(updatedTask, in: &refreshed)
        refreshed.updatedAt = Date()
        sessions[req.sessionID] = refreshed
        persistSession(refreshed)

        emitEvent(
            sessionID: req.sessionID,
            taskID: req.taskID,
            kind: .toolCompleted,
            summary: "Tool \(req.toolName) finished (success=\(outcome.success))",
            metadata: ["worker": decision.workerID, "fencingToken": "\(lease.fencingToken)"]
        )

        return DeepSeekExecutionResponse(
            taskID: req.taskID,
            toolName: req.toolName,
            workerID: decision.workerID,
            fencingToken: lease.fencingToken,
            success: outcome.success,
            artifactPaths: outcome.artifactPaths,
            summary: outcome.summary
        )
    }

    /// Enforces subagent inheritance:
    /// `project_id`, `run_id`, `parent_task_id`, `security_classification` (never widened),
    /// remaining budget slice (never reset), deadline (capped to parent), cancellation cascade.
    public func requestSubagent(_ req: DeepSeekSubagentRequest) async throws -> DeepSeekSessionRecord {
        guard var parent = sessions[req.parentSessionID] else {
            throw DeepSeekHarnessError.sessionNotFound(req.parentSessionID)
        }
        guard parent.state == .running || parent.state == .created else {
            throw DeepSeekHarnessError.sessionClosedOrCancelled(req.parentSessionID, parent.state)
        }

        let effectiveClassification = req.requestedClassification.constrained(byParent: parent.securityClassification)
        let slicedTokens = min(max(0, req.requestedTokenSlice), parent.remainingTokens)
        let slicedCost = min(max(0.0, req.requestedCostSliceUSD), parent.remainingCostUSD)
        let effectiveDeadline: Date? = switch (parent.deadline, req.requestedDeadline) {
        case (.some(let p), .some(let r)): min(p, r)
        case (.some(let p), .none): p
        case (.none, .some(let r)): r
        case (.none, .none): nil
        }

        let childSessionID = UUID().uuidString
        let child = DeepSeekSessionRecord(
            sessionID: childSessionID,
            projectID: parent.projectID,
            runID: parent.runID,
            parentSessionID: parent.sessionID,
            parentTaskID: req.parentTaskID,
            objective: req.objective,
            state: .running,
            securityClassification: effectiveClassification,
            maxTokens: slicedTokens,
            consumedTokens: 0,
            maxCostUSD: slicedCost,
            consumedCostUSD: 0.0,
            contextWindowLimit: parent.contextWindowLimit,
            deadline: effectiveDeadline
        )
        sessions[childSessionID] = child
        persistSession(child)
        await wazirAuthority.setSessionBudget(sessionID: childSessionID, maxTokens: slicedTokens, maxCostUSD: slicedCost)

        let linkTask = DeepSeekTaskRecord(
            taskID: UUID().uuidString,
            parentTaskID: req.parentTaskID,
            sessionID: parent.sessionID,
            childSessionID: childSessionID,
            kind: "subagent:\(req.objective)",
            state: .running,
            securityClassification: effectiveClassification,
            deadline: effectiveDeadline
        )
        parent.tasks.append(linkTask)
        parent.childSessionIDs.append(childSessionID)
        parent.updatedAt = Date()
        sessions[parent.sessionID] = parent
        persistSession(parent)

        emitEvent(
            sessionID: parent.sessionID,
            taskID: req.parentTaskID,
            kind: .subagentSpawned,
            summary: "Spawned subagent \(childSessionID) (classification=\(effectiveClassification.rawValue), slice=\(slicedTokens) tok)",
            metadata: ["childSessionID": childSessionID]
        )
        return child
    }

    public func streamEvents(sessionID: String) -> AsyncStream<DeepSeekHarnessEvent> {
        let existing = events[sessionID] ?? []
        let subID = UUID()
        return AsyncStream { continuation in
            for ev in existing {
                continuation.yield(ev)
            }
            eventContinuations[sessionID, default: [:]][subID] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeEventContinuation(sessionID: sessionID, id: subID) }
            }
        }
    }

    /// C28: Cancellation propagation across tasks, Wazir leases, and child subagent sessions.
    public func cancelTask(sessionID: String, taskID: String? = nil, reason: String = "Cancelled by control plane") async throws -> DeepSeekSessionRecord {
        guard var session = sessions[sessionID] else {
            throw DeepSeekHarnessError.sessionNotFound(sessionID)
        }

        if let taskID {
            var cancelledChildSessions: [String] = []
            for idx in session.tasks.indices {
                if session.tasks[idx].taskID == taskID || session.tasks[idx].parentTaskID == taskID {
                    session.tasks[idx].state = .cancelled
                    session.tasks[idx].updatedAt = Date()
                    await wazirAuthority.revokeTaskLeases(taskID: session.tasks[idx].taskID)
                    if let childSID = session.tasks[idx].childSessionID {
                        cancelledChildSessions.append(childSID)
                    }
                }
            }
            session.updatedAt = Date()
            sessions[sessionID] = session
            persistSession(session)
            emitEvent(sessionID: sessionID, taskID: taskID, kind: .taskCancelled, summary: reason)

            for childSID in cancelledChildSessions {
                _ = try? await cancelTask(sessionID: childSID, taskID: nil, reason: "Parent task \(taskID) cancelled")
            }
            return session
        }

        session.state = .cancelled
        session.updatedAt = Date()
        for idx in session.tasks.indices where session.tasks[idx].state == .pending || session.tasks[idx].state == .running {
            session.tasks[idx].state = .cancelled
            session.tasks[idx].updatedAt = Date()
        }
        sessions[sessionID] = session
        persistSession(session)
        await wazirAuthority.revokeSessionLeases(sessionID: sessionID)
        _ = await wazirAuthority.updateGoalState(goalIDOrSessionID: sessionID, newState: "stopped")
        emitEvent(sessionID: sessionID, kind: .taskCancelled, summary: reason)

        for childSID in session.childSessionIDs {
            _ = try? await cancelTask(sessionID: childSID, taskID: nil, reason: "Parent session \(sessionID) cancelled")
        }
        return session
    }

    public func checkpointSession(sessionID: String, label: String = "manual") throws -> DeepSeekCheckpoint {
        guard let session = sessions[sessionID] else {
            throw DeepSeekHarnessError.sessionNotFound(sessionID)
        }
        let seq = (checkpoints[sessionID]?.last?.sequenceNumber ?? 0) + 1
        let cp = DeepSeekCheckpoint(
            sessionID: sessionID,
            projectID: session.projectID,
            runID: session.runID,
            sequenceNumber: seq,
            label: label,
            sessionSnapshot: session
        )
        checkpoints[sessionID, default: []].append(cp)
        try? storage.save(cp, namespace: "deepseek_checkpoints", id: cp.checkpointID)
        emitEvent(sessionID: sessionID, kind: .checkpointSaved, summary: "Checkpoint #\(seq) saved (\(label))", metadata: ["checkpointID": cp.checkpointID])
        return cp
    }

    /// C26: Durable session reconstruction from `FleetStorage`.
    public func restoreSession(sessionID: String, checkpointID: String? = nil) async throws -> DeepSeekSessionRecord {
        if resetSessionIDs.contains(sessionID) {
            throw DeepSeekHarnessError.sessionClosedOrCancelled(sessionID, .cancelled)
        }
        if let checkpointID {
            if invalidatedCheckpointIDs.contains(checkpointID) {
                throw DeepSeekHarnessError.checkpointNotFound(checkpointID)
            }
            let cp = checkpoints[sessionID]?.first(where: { $0.checkpointID == checkpointID })
                ?? (try? storage.load(DeepSeekCheckpoint.self, namespace: "deepseek_checkpoints", id: checkpointID))
            guard let cp else {
                throw DeepSeekHarnessError.checkpointNotFound(checkpointID)
            }
            var restored = cp.sessionSnapshot
            restored.updatedAt = Date()
            sessions[sessionID] = restored
            persistSession(restored)
            await wazirAuthority.setSessionBudget(sessionID: sessionID, maxTokens: restored.maxTokens, maxCostUSD: restored.maxCostUSD)
            emitEvent(sessionID: sessionID, kind: .sessionRestored, summary: "Session restored from checkpoint \(checkpointID)")
            return restored
        }

        if let loaded = try? storage.load(DeepSeekSessionRecord.self, namespace: "deepseek_sessions", id: sessionID) {
            sessions[sessionID] = loaded
            await wazirAuthority.setSessionBudget(sessionID: sessionID, maxTokens: loaded.maxTokens, maxCostUSD: loaded.maxCostUSD)
            emitEvent(sessionID: sessionID, kind: .sessionRestored, summary: "Session reconstructed from FleetStorage")
            return loaded
        }

        if let inMem = sessions[sessionID] {
            return inMem
        }
        throw DeepSeekHarnessError.sessionNotFound(sessionID)
    }

    public func queryStatus(sessionID: String) throws -> DeepSeekSessionStatus {
        guard let session = sessions[sessionID] else {
            throw DeepSeekHarnessError.sessionNotFound(sessionID)
        }
        return DeepSeekSessionStatus(
            sessionID: session.sessionID,
            projectID: session.projectID,
            runID: session.runID,
            state: session.state,
            remainingTokens: session.remainingTokens,
            remainingCostUSD: session.remainingCostUSD,
            contextTokensUsed: session.contextTokensUsed,
            contextWindowLimit: session.contextWindowLimit,
            compactionCount: session.compactionCount,
            activeTaskCount: session.tasks.filter { $0.state == .running || $0.state == .pending }.count,
            childSessionCount: session.childSessionIDs.count,
            checkpointCount: checkpoints[sessionID]?.count ?? 0
        )
    }

    public func closeSession(sessionID: String) async throws -> DeepSeekSessionRecord {
        guard var session = sessions[sessionID] else {
            throw DeepSeekHarnessError.sessionNotFound(sessionID)
        }
        session.state = .closed
        session.updatedAt = Date()
        sessions[sessionID] = session
        persistSession(session)
        await wazirAuthority.revokeSessionLeases(sessionID: sessionID)
        _ = await wazirAuthority.updateGoalState(goalIDOrSessionID: sessionID, newState: "completed")
        emitEvent(sessionID: sessionID, kind: .sessionClosed, summary: "Session closed")
        finishEventStreams(sessionID: sessionID)
        return session
    }

    // MARK: - Control Plane Helpers (Pause / Resume / Inspection)

    public func pauseSession(sessionID: String) async throws -> DeepSeekSessionRecord {
        guard var session = sessions[sessionID] else {
            throw DeepSeekHarnessError.sessionNotFound(sessionID)
        }
        session.state = .paused
        session.updatedAt = Date()
        sessions[sessionID] = session
        persistSession(session)
        _ = await wazirAuthority.updateGoalState(goalIDOrSessionID: sessionID, newState: "paused")
        emitEvent(sessionID: sessionID, kind: .sessionPaused, summary: "Session paused")
        return session
    }

    public func resumeSession(sessionID: String) async throws -> DeepSeekSessionRecord {
        guard var session = sessions[sessionID] else {
            throw DeepSeekHarnessError.sessionNotFound(sessionID)
        }
        guard session.state == .paused else {
            return session
        }
        session.state = .running
        session.updatedAt = Date()
        sessions[sessionID] = session
        persistSession(session)
        _ = await wazirAuthority.updateGoalState(goalIDOrSessionID: sessionID, newState: "active")
        emitEvent(sessionID: sessionID, kind: .sessionResumed, summary: "Session resumed")
        return session
    }

    public func allSessions() -> [DeepSeekSessionRecord] {
        sessions.values.sorted { $0.updatedAt > $1.updatedAt }
    }

    public func checkpoints(for sessionID: String) -> [DeepSeekCheckpoint] {
        checkpoints[sessionID] ?? []
    }

    public func recordedEvents(for sessionID: String) -> [DeepSeekHarnessEvent] {
        events[sessionID] ?? []
    }

    // MARK: - Private Helpers (C24 Compaction, C25 Retry Classification, Persistence)

    private func compactContextIfNeeded(session: inout DeepSeekSessionRecord, incomingTokens: Int) {
        let threshold = Int(Double(session.contextWindowLimit) * 0.85)
        guard session.contextTokensUsed + incomingTokens >= threshold else { return }
        let previous = session.contextTokensUsed
        // Compact older turns down to 40% of window while preserving pinned goal & checkpoint state.
        session.contextTokensUsed = max(1024, Int(Double(session.contextWindowLimit) * 0.40))
        session.compactionCount += 1
        session.lastCompactedAt = Date()
        emitEvent(
            sessionID: session.sessionID,
            kind: .contextCompacted,
            summary: "Context compacted (#\(session.compactionCount)): \(previous) -> \(session.contextTokensUsed) tokens"
        )
    }

    private func isRetryableProviderError(_ error: Error) -> Bool {
        if case DeepSeekHarnessError.transientProviderError = error {
            return true
        }
        if error is WazirAuthorityError || error is RemoteExecutionPolicyViolation || error is DeepSeekHarnessError {
            return false
        }
        let msg = String(describing: error).lowercased()
        let transientTokens = ["timeout", "timed out", "429", "rate limit", "502", "503", "504", "connection reset", "temporarily unavailable"]
        return transientTokens.contains(where: msg.contains)
    }

    private func upsertTask(_ task: DeepSeekTaskRecord, in session: inout DeepSeekSessionRecord) {
        if let idx = session.tasks.firstIndex(where: { $0.taskID == task.taskID }) {
            session.tasks[idx] = task
        } else {
            session.tasks.append(task)
        }
    }

    private func persistSession(_ session: DeepSeekSessionRecord) {
        try? storage.save(session, namespace: "deepseek_sessions", id: session.sessionID)
    }

    private func emitEvent(
        sessionID: String,
        taskID: String? = nil,
        kind: DeepSeekEventKind,
        summary: String,
        metadata: [String: String] = [:]
    ) {
        let event = DeepSeekHarnessEvent(
            sessionID: sessionID,
            taskID: taskID,
            kind: kind,
            summary: summary,
            metadata: metadata
        )
        events[sessionID, default: []].append(event)
        try? storage.save(event, namespace: "deepseek_events", id: event.id.uuidString)
        if let continuations = eventContinuations[sessionID] {
            for continuation in continuations.values {
                continuation.yield(event)
            }
        }
    }

    private func removeEventContinuation(sessionID: String, id: UUID) {
        eventContinuations[sessionID]?[id] = nil
    }

    private func finishEventStreams(sessionID: String) {
        if let continuations = eventContinuations.removeValue(forKey: sessionID) {
            for continuation in continuations.values {
                continuation.finish()
            }
        }
    }

    // MARK: - Verified DeepSeek Harness Plugin Hooks (dsh-v0.1.6-alpha.2)

    public func registerAgentContext(_ ctx: DeepSeekAgentScopedContext) {
        scopedContexts[ctx.agentID] = ctx
    }

    public func agentContext(for agentID: String) -> DeepSeekAgentScopedContext? {
        scopedContexts[agentID]
    }

    /// `agent/pre-step`: validates active session, fencing token, and immutable repository identity before step admission.
    public func handleAgentPreStep(
        sessionID: String,
        agentID: String,
        expectedFencingToken: UInt64,
        activeFencingToken: UInt64
    ) -> (allowed: Bool, reason: String?) {
        guard let session = sessions[sessionID],
              !crashedSessionIDs.contains(sessionID),
              !fencedRunIDs.contains(session.runID),
              !resetSessionIDs.contains(sessionID),
              session.state == .running || session.state == .created else {
            return (false, "Session '\(sessionID)' is not active or has been fenced/reset")
        }
        guard expectedFencingToken == activeFencingToken else {
            return (false, "Stale fencing token \(expectedFencingToken) != \(activeFencingToken)")
        }
        if let agentCtx = scopedContexts[agentID], agentCtx.repositoryIdentity.commitSHA.isEmpty {
            return (false, "Agent-scoped context missing immutable commitSHA")
        }
        return (true, nil)
    }

    /// `agent/assistant-stream`: validates dense chunk sequence and distinguishes valid tool-only responses from empty responses.
    public func handleAssistantStream(
        sessionID: String,
        gate: ExecutionGateKind,
        textByteCount: Int,
        toolCallCount: Int,
        chunkIndices: [Int],
        finishReason: String?
    ) -> (outcome: GateOutcomeClassification, isValidToolOnly: Bool, lostChunks: Bool) {
        let expected = Array(0..<chunkIndices.count)
        let lostChunks = !chunkIndices.isEmpty && chunkIndices != expected
        if lostChunks {
            return (.emptyResponse, false, true)
        }
        if textByteCount == 0 && toolCallCount > 0 {
            // Valid tool-only response must NEVER be treated as an empty response
            return (.validApproval, true, false)
        }
        if textByteCount == 0 {
            return (.emptyResponse, false, false)
        }
        if finishReason == "length" && textByteCount < 4 {
            return (.emptyResponse, false, false)
        }
        return (.validApproval, false, false)
    }

    /// `agent/request-error`: traces module boundary evidence, performs bounded local retry when eligible,
    /// blocks LLM rerouting on shared Fleet module defects, and escalates to Wazir for distributed worker failover.
    public func handleAgentRequestError(
        sessionID: String,
        taskID: String,
        gate: ExecutionGateKind,
        agentID: String,
        attemptID: String,
        boundaryTrace: [RequestResponseBoundaryEvidence],
        failoverRequest: WazirFailoverAllocationRequest? = nil,
        circuitStates: [String: IsolationCircuitState] = [:]
    ) async throws -> DeepSeekRequestErrorRecoveryResult {
        let analysis = EmptyResponseRootCauseAnalyzer.analyze(trace: boundaryTrace)
        let lastEv = boundaryTrace.last
        let shouldEscalateToWazir = analysis.shouldRerouteToAlternativeLLM

        var wazirDecision: WazirFailoverAllocationDecision? = nil
        if shouldEscalateToWazir, let req = failoverRequest {
            wazirDecision = try await wazirAuthority.allocateReplacementWorker(req, circuitStates: circuitStates)
        }

        let recoveryAction = wazirDecision?.approved == true
            ? "wazir_failover:\(wazirDecision?.selectedWorker?.workerID ?? "none")"
            : (analysis.isSharedFleetModuleFailure ? "halt_shared_module_defect:\(analysis.earliestFailingModuleName)" : "local_or_exhausted")

        let traceEvent = UnifiedExecutionTraceEvent(
            executionID: lastEv?.executionID ?? sessionID,
            projectID: lastEv?.projectID ?? (sessions[sessionID]?.projectID ?? "unknown"),
            repositoryID: lastEv?.repositoryID ?? "unknown",
            gateID: gate.rawValue,
            agentID: agentID,
            attemptID: attemptID,
            workerID: wazirDecision?.selectedWorker?.workerID ?? (lastEv?.workerID ?? "unknown"),
            modelID: wazirDecision?.selectedWorker?.modelID ?? (lastEv?.modelID ?? "unknown"),
            providerID: wazirDecision?.selectedWorker?.providerID ?? (lastEv?.providerID ?? "unknown"),
            componentAndModuleIdentity: analysis.earliestFailingModuleName,
            timestampUTC: ExactTimestampFormatter.utcISO8601(),
            inputByteCount: lastEv?.inputByteCount ?? 0,
            outputByteCount: lastEv?.outputByteCount ?? 0,
            errorClassification: analysis.rootCause.rawValue,
            recoveryDecision: recoveryAction,
            costUSD: 0.0,
            isActualCost: false,
            durationSeconds: 0.0,
            checkpointReference: checkpoints[sessionID]?.last?.checkpointID ?? "none"
        )
        unifiedTrace[sessionID, default: []].append(traceEvent)
        emitEvent(
            sessionID: sessionID,
            taskID: taskID,
            kind: .modelRetried,
            summary: "DeepSeek agent/request-error RCA: \(analysis.rootCause.rawValue) -> \(recoveryAction)",
            metadata: ["failingModule": analysis.earliestFailingModuleName, "gate": gate.rawValue]
        )

        return DeepSeekRequestErrorRecoveryResult(
            analysis: analysis,
            escalatedToWazir: wazirDecision != nil,
            wazirDecision: wazirDecision,
            traceEvent: traceEvent
        )
    }

    /// `agent/turn-stopping`: enforces gate evaluation semantics (valid rejections never bypass/substitute critics).
    public func handleAgentTurnStopping(
        sessionID: String,
        gate: ExecutionGateKind,
        outcome: GateOutcomeClassification,
        emptyAnalysis: EmptyResponseDiagnosticAnalysis? = nil
    ) -> GateOutcomeDecision {
        let decision = AdaptiveGateDecisionEngine.evaluate(
            gate: gate,
            outcome: outcome,
            emptyResponseAnalysis: emptyAnalysis
        )
        emitEvent(
            sessionID: sessionID,
            kind: .checkpointSaved,
            summary: "DeepSeek agent/turn-stopping [\(gate.rawValue)]: \(outcome.rawValue) -> \(decision.requiredBehavior.rawValue)"
        )
        return decision
    }

    /// `tools/pre-execute` / `ctx.tools.guard`: enforces immutable repository identity at the filesystem/command boundary.
    public func handleToolsPreExecute(
        sessionID: String,
        tool: RepositoryAwareToolKind,
        targetPath: String,
        requiresWrite: Bool,
        claimedRepositoryRoot: String? = nil,
        claimedBranch: String? = nil,
        claimedCommitSHA: String? = nil,
        envelope: ExecutionRepositoryIdentity,
        otherRegisteredProjectRoots: [String] = []
    ) -> ToolContextValidationResult {
        let res = RepositoryEnvelopeValidator.validateToolInvocation(
            tool: tool,
            targetPath: targetPath,
            requiresWrite: requiresWrite,
            claimedRepositoryRoot: claimedRepositoryRoot,
            claimedBranch: claimedBranch,
            claimedCommitSHA: claimedCommitSHA,
            envelope: envelope,
            otherRegisteredProjectRoots: otherRegisteredProjectRoots
        )
        emitEvent(
            sessionID: sessionID,
            kind: .toolRequested,
            summary: "tools/pre-execute \(tool.rawValue) -> allowed=\(res.allowed)",
            metadata: ["targetPath": targetPath]
        )
        return res
    }

    /// `tools/post-execute`: records tool completion and emits correlated trace event.
    public func handleToolsPostExecute(
        sessionID: String,
        gate: ExecutionGateKind,
        agentID: String,
        attemptID: String,
        workerID: String,
        tool: RepositoryAwareToolKind,
        success: Bool,
        outputBytes: Int,
        envelope: ExecutionRepositoryIdentity
    ) {
        let ev = UnifiedExecutionTraceEvent(
            executionID: envelope.executionID,
            projectID: envelope.projectID,
            repositoryID: envelope.repositoryID,
            gateID: gate.rawValue,
            agentID: agentID,
            attemptID: attemptID,
            workerID: workerID,
            modelID: "tool:\(tool.rawValue)",
            providerID: "deepseek-tools",
            componentAndModuleIdentity: "tools/post-execute:\(tool.rawValue)",
            timestampUTC: ExactTimestampFormatter.utcISO8601(),
            inputByteCount: 0,
            outputByteCount: outputBytes,
            errorClassification: success ? "NONE" : GateOutcomeClassification.toolFailure.rawValue,
            recoveryDecision: success ? "tool_completed" : "tool_failed",
            costUSD: 0.0,
            isActualCost: true,
            durationSeconds: 0.0,
            checkpointReference: checkpoints[sessionID]?.last?.checkpointID ?? "none"
        )
        unifiedTrace[sessionID, default: []].append(ev)
        emitEvent(sessionID: sessionID, kind: .toolCompleted, summary: "tools/post-execute \(tool.rawValue) success=\(success)")
    }

    // MARK: - Explicit Portable Checkpoint Contract (Cross-Machine Failover)

    public func exportPortableCheckpoint(
        sessionID: String,
        repositoryIdentity: ExecutionRepositoryIdentity,
        completedGateOutputs: [ExecutionGateKind: String],
        reconciledIdempotencyKeys: [String: String],
        fencingToken: UInt64
    ) throws -> DeepSeekPortableCheckpointContract {
        guard let session = sessions[sessionID] else {
            throw DeepSeekHarnessError.sessionNotFound(sessionID)
        }
        let cp = DeepSeekPortableCheckpointContract(
            checkpointID: "pcp-\(UUID().uuidString.prefix(12))",
            sessionID: sessionID,
            repositoryIdentity: repositoryIdentity,
            sessionSnapshot: session,
            completedGateOutputs: completedGateOutputs,
            reconciledIdempotencyKeys: reconciledIdempotencyKeys,
            fencingToken: fencingToken,
            traceEvents: unifiedTrace[sessionID] ?? []
        )
        portableCheckpoints[sessionID, default: []].append(cp)
        try? storage.save(cp, namespace: "deepseek_portable_checkpoints", id: cp.checkpointID)
        emitEvent(sessionID: sessionID, kind: .checkpointSaved, summary: "Exported portable checkpoint \(cp.checkpointID)")
        return cp
    }

    public func restorePortableCheckpoint(_ cp: DeepSeekPortableCheckpointContract) -> DeepSeekSessionRecord {
        var restored = cp.sessionSnapshot
        restored.state = .running
        restored.updatedAt = Date()
        sessions[cp.sessionID] = restored
        unifiedTrace[cp.sessionID] = cp.traceEvents
        emitEvent(sessionID: cp.sessionID, kind: .sessionRestored, summary: "Restored portable checkpoint \(cp.checkpointID)")
        return restored
    }

    public func unifiedTraceEvents(for sessionID: String) -> [UnifiedExecutionTraceEvent] {
        unifiedTrace[sessionID] ?? []
    }

    // MARK: - Authoritative Run Reset Reclamation & Checkpoint Invalidation

    public struct SessionResetResult: Sendable, Equatable {
        public var cancelledTaskIDs: [String]
        public var cancelledChildSessionIDs: [String]
        public var invalidatedCheckpointIDs: [String]
        public var clearedAgentContextIDs: [String]
    }

    public func invalidateSessionAndCheckpointsForReset(
        sessionID: String,
        runID: String,
        reason: String
    ) async -> SessionResetResult {
        resetSessionIDs.insert(sessionID)
        var cancelledTaskIDs: [String] = []
        var cancelledChildSessions: [String] = []

        if var session = sessions[sessionID] {
            session.state = .cancelled
            session.updatedAt = Date()
            for idx in session.tasks.indices {
                if session.tasks[idx].state == .pending || session.tasks[idx].state == .running {
                    session.tasks[idx].state = .cancelled
                    session.tasks[idx].updatedAt = Date()
                    cancelledTaskIDs.append(session.tasks[idx].taskID)
                }
            }
            sessions[sessionID] = session
            persistSession(session)
            cancelledChildSessions = session.childSessionIDs
            emitEvent(sessionID: sessionID, kind: .taskCancelled, summary: "Reset invalidated session \(sessionID) (run \(runID)): \(reason)")
            finishEventStreams(sessionID: sessionID)
        }

        await wazirAuthority.revokeSessionLeases(sessionID: sessionID)

        for childSID in cancelledChildSessions {
            let childRes = await invalidateSessionAndCheckpointsForReset(sessionID: childSID, runID: runID, reason: "Parent session \(sessionID) reset: \(reason)")
            cancelledTaskIDs.append(contentsOf: childRes.cancelledTaskIDs)
            cancelledChildSessions.append(contentsOf: childRes.cancelledChildSessionIDs)
        }

        var invalidatedCPs: [String] = []
        for cp in checkpoints[sessionID] ?? [] {
            invalidatedCheckpointIDs.insert(cp.checkpointID)
            invalidatedCPs.append(cp.checkpointID)
        }
        for pcp in portableCheckpoints[sessionID] ?? [] {
            invalidatedCheckpointIDs.insert(pcp.checkpointID)
            invalidatedCPs.append(pcp.checkpointID)
        }

        let contextKeysToClear = scopedContexts.values.filter { $0.sessionID == sessionID }.map(\.agentID)
        for key in contextKeysToClear {
            scopedContexts.removeValue(forKey: key)
        }

        return SessionResetResult(
            cancelledTaskIDs: cancelledTaskIDs,
            cancelledChildSessionIDs: cancelledChildSessions,
            invalidatedCheckpointIDs: invalidatedCPs,
            clearedAgentContextIDs: contextKeysToClear
        )
    }

    public func isCheckpointInvalidated(_ checkpointID: String) -> Bool {
        invalidatedCheckpointIDs.contains(checkpointID)
    }

    // MARK: - Primary Authoritative Reset & Recovery Orchestration (DeepSeek Harness)

    public struct AuthoritativeHarnessResetResult: Codable, Sendable, Equatable {
        public var runID: String
        public var sessionID: String?
        public var projectID: String
        public var nextRunID: String
        public var rootRunID: String
        public var previousGeneration: Int
        public var nextGeneration: Int
        public var resetTimestampUTC: String
        public var cancelledTaskIDs: [String]
        public var cancelledChildSessionIDs: [String]
        public var invalidatedCheckpointIDs: [String]
        public var clearedAgentContextIDs: [String]
        public var wazirCoordination: WazirAuthorityBridge.RunResetCoordinationResult
        public var harnessCrashedFallbackUsed: Bool
        public var succeeded: Bool
        public var failureReason: String?

        public init(
            runID: String,
            sessionID: String? = nil,
            projectID: String,
            nextRunID: String,
            rootRunID: String,
            previousGeneration: Int,
            nextGeneration: Int,
            resetTimestampUTC: String,
            cancelledTaskIDs: [String] = [],
            cancelledChildSessionIDs: [String] = [],
            invalidatedCheckpointIDs: [String] = [],
            clearedAgentContextIDs: [String] = [],
            wazirCoordination: WazirAuthorityBridge.RunResetCoordinationResult,
            harnessCrashedFallbackUsed: Bool = false,
            succeeded: Bool = true,
            failureReason: String? = nil
        ) {
            self.runID = runID
            self.sessionID = sessionID
            self.projectID = projectID
            self.nextRunID = nextRunID
            self.rootRunID = rootRunID
            self.previousGeneration = previousGeneration
            self.nextGeneration = nextGeneration
            self.resetTimestampUTC = resetTimestampUTC
            self.cancelledTaskIDs = cancelledTaskIDs
            self.cancelledChildSessionIDs = cancelledChildSessionIDs
            self.invalidatedCheckpointIDs = invalidatedCheckpointIDs
            self.clearedAgentContextIDs = clearedAgentContextIDs
            self.wazirCoordination = wazirCoordination
            self.harnessCrashedFallbackUsed = harnessCrashedFallbackUsed
            self.succeeded = succeeded
            self.failureReason = failureReason
        }
    }

    public func simulateHarnessCrash(sessionID: String) {
        crashedSessionIDs.insert(sessionID)
        if var session = sessions[sessionID] {
            session.state = .failed
            session.updatedAt = Date()
            sessions[sessionID] = session
            persistSession(session)
        }
    }

    public func isSessionCrashed(_ sessionID: String) -> Bool {
        crashedSessionIDs.contains(sessionID)
    }

    public func isRunFenced(_ runID: String) -> Bool {
        fencedRunIDs.contains(runID)
    }

    public func validateRunAndGenerationFence(
        projectID: String,
        runID: String,
        executionGeneration: Int
    ) -> (allowed: Bool, reason: String?) {
        if fencedRunIDs.contains(runID) {
            return (false, "Run '\(runID)' is fenced after authoritative reset")
        }
        if let active = activeRunGenerations[projectID] {
            if runID != active.runID || executionGeneration < active.executionGeneration {
                return (false, "Stale run/generation (\(runID) gen \(executionGeneration)) rejected; active is \(active.runID) gen \(active.executionGeneration)")
            }
        }
        return (true, nil)
    }

    /// DeepSeek Harness primary reset orchestration:
    /// 1) Halts dispatch in Wazir; 2) transitions session to RESETTING; 3) cancels active & child tasks;
    /// 4) revokes Wazir worker leases & bumps fencing token; 5) invalidates checkpoints & agent contexts;
    /// 6) fences old runID/generation and mints next lineage generation; 7) transitions to READY (or RESET_FAILED).
    /// If the session crashed inside DeepSeek Harness, falls back deterministically to Wazir authority.
    public func executeAuthoritativeReset(
        runID: String,
        sessionID: String?,
        projectID: String,
        rootRunID: String?,
        currentGeneration: Int,
        assignedWorkerIDs: [String] = [],
        unreachableWorkerIDs: [String] = [],
        reason: String
    ) async -> AuthoritativeHarnessResetResult {
        let nowUTC = ExactTimestampFormatter.utcISO8601()
        let resolvedRootRunID = rootRunID ?? activeRunGenerations[projectID]?.rootRunID ?? runID
        let nextGeneration = max(currentGeneration, activeRunGenerations[projectID]?.executionGeneration ?? 1) + 1
        let nextRunID = "\(resolvedRootRunID)-gen\(nextGeneration)-\(UUID().uuidString.prefix(8).lowercased())"

        // Step 1: Stop new task dispatch in Wazir & fence the previous runID
        await wazirAuthority.haltRunDispatch(runID: runID, reason: reason)
        fencedRunIDs.insert(runID)

        let sid = sessionID ?? sessions.values.first(where: { $0.runID == runID })?.sessionID
        let harnessCrashed = sid.map { crashedSessionIDs.contains($0) } ?? false

        if let sid, !harnessCrashed, var session = sessions[sid] {
            session.state = .resetting
            session.updatedAt = Date()
            sessions[sid] = session
            persistSession(session)
            emitEvent(
                sessionID: sid,
                kind: .runResetting,
                summary: "DeepSeek Harness resetting run \(runID) -> gen \(nextGeneration): \(reason)"
            )
        }

        var sessionReset = SessionResetResult(
            cancelledTaskIDs: [],
            cancelledChildSessionIDs: [],
            invalidatedCheckpointIDs: [],
            clearedAgentContextIDs: []
        )

        if let sid, !harnessCrashed {
            sessionReset = await invalidateSessionAndCheckpointsForReset(
                sessionID: sid,
                runID: runID,
                reason: reason
            )
        } else if let sid {
            // Crash fail-safe path: clear local tables & mark session reset without assuming live agent loop
            resetSessionIDs.insert(sid)
            for cp in checkpoints[sid] ?? [] {
                invalidatedCheckpointIDs.insert(cp.checkpointID)
                sessionReset.invalidatedCheckpointIDs.append(cp.checkpointID)
            }
            for pcp in portableCheckpoints[sid] ?? [] {
                invalidatedCheckpointIDs.insert(pcp.checkpointID)
                sessionReset.invalidatedCheckpointIDs.append(pcp.checkpointID)
            }
            let keys = scopedContexts.values.filter { $0.sessionID == sid }.map(\.agentID)
            for key in keys {
                scopedContexts.removeValue(forKey: key)
            }
            sessionReset.clearedAgentContextIDs = keys
            crashedSessionIDs.remove(sid)
        }

        // Step 4 & 11: Authorize and coordinate lease revocation + worker quarantine via Wazir
        let wazirCoord = await wazirAuthority.authorizeAndCoordinateRunReset(
            runID: runID,
            sessionID: sid,
            projectID: projectID,
            assignedWorkerIDs: assignedWorkerIDs,
            unreachableWorkerIDs: Set(unreachableWorkerIDs),
            reason: reason
        )

        activeRunGenerations[projectID] = (
            runID: nextRunID,
            executionGeneration: nextGeneration,
            rootRunID: resolvedRootRunID
        )

        if let sid, var session = sessions[sid] {
            session.state = .ready
            session.contextTokensUsed = 0
            session.updatedAt = Date()
            sessions[sid] = session
            persistSession(session)
            emitEvent(
                sessionID: sid,
                kind: .runResetCompleted,
                summary: "DeepSeek Harness reset completed -> READY (nextRunID=\(nextRunID), gen=\(nextGeneration))"
            )
        }

        return AuthoritativeHarnessResetResult(
            runID: runID,
            sessionID: sid,
            projectID: projectID,
            nextRunID: nextRunID,
            rootRunID: resolvedRootRunID,
            previousGeneration: currentGeneration,
            nextGeneration: nextGeneration,
            resetTimestampUTC: nowUTC,
            cancelledTaskIDs: sessionReset.cancelledTaskIDs,
            cancelledChildSessionIDs: sessionReset.cancelledChildSessionIDs,
            invalidatedCheckpointIDs: sessionReset.invalidatedCheckpointIDs,
            clearedAgentContextIDs: sessionReset.clearedAgentContextIDs,
            wazirCoordination: wazirCoord,
            harnessCrashedFallbackUsed: harnessCrashed,
            succeeded: true,
            failureReason: nil
        )
    }

    public func recoverCrashedHarnessSession(
        sessionID: String,
        runID: String,
        projectID: String,
        assignedWorkerIDs: [String] = [],
        unreachableWorkerIDs: [String] = [],
        reason: String
    ) async -> AuthoritativeHarnessResetResult {
        simulateHarnessCrash(sessionID: sessionID)
        return await executeAuthoritativeReset(
            runID: runID,
            sessionID: sessionID,
            projectID: projectID,
            rootRunID: nil,
            currentGeneration: activeRunGenerations[projectID]?.executionGeneration ?? 1,
            assignedWorkerIDs: assignedWorkerIDs,
            unreachableWorkerIDs: unreachableWorkerIDs,
            reason: reason
        )
    }

    public func executeAuthoritativeRestart(
        runID: String,
        sessionID: String?,
        projectID: String,
        rootRunID: String?,
        currentGeneration: Int,
        originalPrompt: String,
        assignedWorkerIDs: [String] = [],
        unreachableWorkerIDs: [String] = [],
        reason: String
    ) async -> (reset: AuthoritativeHarnessResetResult, newSession: DeepSeekSessionRecord) {
        let resetResult = await executeAuthoritativeReset(
            runID: runID,
            sessionID: sessionID,
            projectID: projectID,
            rootRunID: rootRunID,
            currentGeneration: currentGeneration,
            assignedWorkerIDs: assignedWorkerIDs,
            unreachableWorkerIDs: unreachableWorkerIDs,
            reason: reason
        )
        let freshSession = await createSession(DeepSeekCreateSessionRequest(
            sessionID: "ds-\(resetResult.nextRunID)",
            projectID: projectID,
            runID: resetResult.nextRunID
        ))
        emitEvent(
            sessionID: freshSession.sessionID,
            kind: .runRestarted,
            summary: "DeepSeek Harness restarted clean execution \(resetResult.nextRunID) (gen \(resetResult.nextGeneration)) from original prompt"
        )
        return (resetResult, freshSession)
    }
}

// MARK: - DeepSeek Harness Delegated Recovery, Boundary RCA, Repository Context & Unified Trace Contracts

public typealias ExecutionRepositoryIdentity = RepositoryContextEnvelope

public struct DeepSeekAgentScopedContext: Codable, Sendable, Equatable {
    public var agentID: String
    public var sessionID: String
    public var gate: ExecutionGateKind
    public var repositoryIdentity: ExecutionRepositoryIdentity
    public var restrictedTools: Set<RepositoryAwareToolKind>
    public var providerID: String
    public var modelID: String
    public var workerID: String
    public var fencingToken: UInt64

    public init(
        agentID: String,
        sessionID: String,
        gate: ExecutionGateKind,
        repositoryIdentity: ExecutionRepositoryIdentity,
        restrictedTools: Set<RepositoryAwareToolKind>,
        providerID: String,
        modelID: String,
        workerID: String,
        fencingToken: UInt64
    ) {
        self.agentID = agentID
        self.sessionID = sessionID
        self.gate = gate
        self.repositoryIdentity = repositoryIdentity
        self.restrictedTools = restrictedTools
        self.providerID = providerID
        self.modelID = modelID
        self.workerID = workerID
        self.fencingToken = fencingToken
    }
}

public struct DeepSeekPortableCheckpointContract: Codable, Sendable, Equatable, Identifiable {
    public var id: String { checkpointID }
    public var checkpointID: String
    public var sessionID: String
    public var repositoryIdentity: ExecutionRepositoryIdentity
    public var sessionSnapshot: DeepSeekSessionRecord
    public var completedGateOutputs: [ExecutionGateKind: String]
    public var reconciledIdempotencyKeys: [String: String]
    public var fencingToken: UInt64
    public var traceEvents: [UnifiedExecutionTraceEvent]
    public var createdAt: Date

    public init(
        checkpointID: String,
        sessionID: String,
        repositoryIdentity: ExecutionRepositoryIdentity,
        sessionSnapshot: DeepSeekSessionRecord,
        completedGateOutputs: [ExecutionGateKind: String],
        reconciledIdempotencyKeys: [String: String],
        fencingToken: UInt64,
        traceEvents: [UnifiedExecutionTraceEvent],
        createdAt: Date = Date()
    ) {
        self.checkpointID = checkpointID
        self.sessionID = sessionID
        self.repositoryIdentity = repositoryIdentity
        self.sessionSnapshot = sessionSnapshot
        self.completedGateOutputs = completedGateOutputs
        self.reconciledIdempotencyKeys = reconciledIdempotencyKeys
        self.fencingToken = fencingToken
        self.traceEvents = traceEvents
        self.createdAt = createdAt
    }
}

public struct UnifiedExecutionTraceEvent: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(executionID)::\(attemptID)::\(timestampUTC)::\(componentAndModuleIdentity)" }
    public var executionID: String
    public var projectID: String
    public var repositoryID: String
    public var gateID: String
    public var agentID: String
    public var attemptID: String
    public var workerID: String
    public var modelID: String
    public var providerID: String
    public var componentAndModuleIdentity: String
    public var timestampUTC: String
    public var inputByteCount: Int
    public var outputByteCount: Int
    public var errorClassification: String
    public var recoveryDecision: String
    public var costUSD: Double
    public var isActualCost: Bool
    public var durationSeconds: Double
    public var checkpointReference: String
}

public struct DeepSeekRequestErrorRecoveryResult: Codable, Sendable, Equatable {
    public var analysis: EmptyResponseDiagnosticAnalysis
    public var escalatedToWazir: Bool
    public var wazirDecision: WazirFailoverAllocationDecision?
    public var traceEvent: UnifiedExecutionTraceEvent
}

// MARK: - Section 2: Adaptive Gate Recovery (11 Gates & 11 Outcomes)

public enum ExecutionGateKind: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case planner = "Planner"
    case critic = "Critic"
    case codeReviewer = "Code Reviewer"
    case securityReviewer = "Security Reviewer"
    case privacyReviewer = "Privacy Reviewer"
    case deliverableVerifier = "Deliverable Verifier"
    case repositoryContextValidator = "Repository Context Validator"
    case testValidator = "Test Validator"
    case synchronizationGate = "Synchronization Gate"
    case executionIntegrityGate = "Execution Integrity Gate"
    case releaseAndMergeGate = "Release and Merge Gate"

    public var id: String { rawValue }
}

public enum GateOutcomeClassification: String, Codable, Sendable, CaseIterable, Hashable {
    case validApproval = "Valid approval"
    case validRejection = "Valid rejection"
    case emptyResponse = "Empty response"
    case invalidResponseSchema = "Invalid response schema"
    case workerUnavailable = "Worker unavailable"
    case modelTimeout = "Model timeout"
    case providerQuotaExhausted = "Provider quota exhausted"
    case toolFailure = "Tool failure"
    case repositoryMismatch = "Repository mismatch"
    case synchronizationFailure = "Synchronization failure"
    case fabricatedEvidence = "Fabricated evidence"
}

public enum GateRecoveryRequiredBehavior: String, Codable, Sendable, Equatable {
    case continueExecution = "Continue execution"
    case returnWorkForRemediation = "Return work for remediation"
    case diagnosePipelineAndRecover = "Diagnose response pipeline and recover"
    case validateAdapterAndRetryOrReroute = "Validate adapter and retry or reroute"
    case selectAlternativeWorker = "Select alternative worker"
    case recoverUsingCheckpointAndAlternateWorker = "Recover using checkpoint and alternate worker"
    case switchEligibleProvider = "Switch eligible provider"
    case diagnoseAndRecoverToolInvocation = "Diagnose and recover affected tool invocation"
    case blockAndRevalidateRepositoryContext = "Block execution and revalidate context"
    case reconcileExecutionState = "Reconcile execution state"
    case rejectDeliverableAndRequireCorrection = "Reject deliverable and require correction"
}

public struct GateOutcomeDecision: Codable, Sendable, Equatable {
    public var gate: ExecutionGateKind
    public var outcome: GateOutcomeClassification
    public var requiredBehavior: GateRecoveryRequiredBehavior
    public var isGateApproved: Bool
    public var isRecoverableByWorkerFailover: Bool
    public var allowWorkerSubstitution: Bool
    public var rationale: String

    public init(
        gate: ExecutionGateKind,
        outcome: GateOutcomeClassification,
        requiredBehavior: GateRecoveryRequiredBehavior,
        isGateApproved: Bool,
        isRecoverableByWorkerFailover: Bool,
        allowWorkerSubstitution: Bool,
        rationale: String
    ) {
        self.gate = gate
        self.outcome = outcome
        self.requiredBehavior = requiredBehavior
        self.isGateApproved = isGateApproved
        self.isRecoverableByWorkerFailover = isRecoverableByWorkerFailover
        self.allowWorkerSubstitution = allowWorkerSubstitution
        self.rationale = rationale
    }
}

public enum AdaptiveGateDecisionEngine {
    /// Evaluates a gate outcome strictly enforcing:
    /// 1. A failed gate invocation is NEVER interpreted as gate approval.
    /// 2. A valid rejection NEVER triggers critic substitution to obtain a favorable verdict.
    public static func evaluate(
        gate: ExecutionGateKind,
        outcome: GateOutcomeClassification,
        emptyResponseAnalysis: EmptyResponseDiagnosticAnalysis? = nil
    ) -> GateOutcomeDecision {
        switch outcome {
        case .validApproval:
            return GateOutcomeDecision(
                gate: gate,
                outcome: outcome,
                requiredBehavior: .continueExecution,
                isGateApproved: true,
                isRecoverableByWorkerFailover: false,
                allowWorkerSubstitution: false,
                rationale: "\(gate.rawValue) passed with valid approval."
            )
        case .validRejection:
            return GateOutcomeDecision(
                gate: gate,
                outcome: outcome,
                requiredBehavior: .returnWorkForRemediation,
                isGateApproved: false,
                isRecoverableByWorkerFailover: false,
                allowWorkerSubstitution: false,
                rationale: "\(gate.rawValue) returned a valid rejection; returning work for remediation without critic substitution."
            )
        case .emptyResponse:
            let allowReroute = emptyResponseAnalysis?.shouldRerouteToAlternativeLLM ?? true
            return GateOutcomeDecision(
                gate: gate,
                outcome: outcome,
                requiredBehavior: .diagnosePipelineAndRecover,
                isGateApproved: false,
                isRecoverableByWorkerFailover: allowReroute,
                allowWorkerSubstitution: allowReroute,
                rationale: allowReroute
                    ? "\(gate.rawValue) returned an empty response; diagnosed pipeline and authorizing worker failover."
                    : "\(gate.rawValue) empty response originated in shared Fleet module (\(emptyResponseAnalysis?.earliestFailingModuleName ?? "shared")); blocking LLM reroute."
            )
        case .invalidResponseSchema:
            return GateOutcomeDecision(
                gate: gate,
                outcome: outcome,
                requiredBehavior: .validateAdapterAndRetryOrReroute,
                isGateApproved: false,
                isRecoverableByWorkerFailover: true,
                allowWorkerSubstitution: true,
                rationale: "\(gate.rawValue) produced invalid response schema; validate adapter and retry or reroute."
            )
        case .workerUnavailable:
            return GateOutcomeDecision(
                gate: gate,
                outcome: outcome,
                requiredBehavior: .selectAlternativeWorker,
                isGateApproved: false,
                isRecoverableByWorkerFailover: true,
                allowWorkerSubstitution: true,
                rationale: "Assigned worker unavailable for \(gate.rawValue); selecting qualified alternative worker."
            )
        case .modelTimeout:
            return GateOutcomeDecision(
                gate: gate,
                outcome: outcome,
                requiredBehavior: .recoverUsingCheckpointAndAlternateWorker,
                isGateApproved: false,
                isRecoverableByWorkerFailover: true,
                allowWorkerSubstitution: true,
                rationale: "\(gate.rawValue) timed out; recovering from checkpoint with alternate worker."
            )
        case .providerQuotaExhausted:
            return GateOutcomeDecision(
                gate: gate,
                outcome: outcome,
                requiredBehavior: .switchEligibleProvider,
                isGateApproved: false,
                isRecoverableByWorkerFailover: true,
                allowWorkerSubstitution: true,
                rationale: "Provider quota exhausted during \(gate.rawValue); switching to eligible independent provider."
            )
        case .toolFailure:
            return GateOutcomeDecision(
                gate: gate,
                outcome: outcome,
                requiredBehavior: .diagnoseAndRecoverToolInvocation,
                isGateApproved: false,
                isRecoverableByWorkerFailover: true,
                allowWorkerSubstitution: true,
                rationale: "Tool invocation failed during \(gate.rawValue); diagnosing and recovering affected tool invocation."
            )
        case .repositoryMismatch:
            return GateOutcomeDecision(
                gate: gate,
                outcome: outcome,
                requiredBehavior: .blockAndRevalidateRepositoryContext,
                isGateApproved: false,
                isRecoverableByWorkerFailover: false,
                allowWorkerSubstitution: false,
                rationale: "Repository mismatch detected at \(gate.rawValue); blocking execution and requiring context revalidation."
            )
        case .synchronizationFailure:
            return GateOutcomeDecision(
                gate: gate,
                outcome: outcome,
                requiredBehavior: .reconcileExecutionState,
                isGateApproved: false,
                isRecoverableByWorkerFailover: false,
                allowWorkerSubstitution: false,
                rationale: "Synchronization failure at \(gate.rawValue); reconciling execution state before any retry."
            )
        case .fabricatedEvidence:
            return GateOutcomeDecision(
                gate: gate,
                outcome: outcome,
                requiredBehavior: .rejectDeliverableAndRequireCorrection,
                isGateApproved: false,
                isRecoverableByWorkerFailover: true,
                allowWorkerSubstitution: false,
                rationale: "Fabricated evidence detected at \(gate.rawValue); rejecting deliverable and requiring grounded correction."
            )
        }
    }
}


// MARK: - Section 4: Empty Response Root Cause Analysis (14 Stages, 22 Fields)

public enum RequestResponseChainStage: String, Codable, Sendable, CaseIterable, Hashable {
    case userPrompt = "User prompt"
    case projectContext = "Project context"
    case planner = "Planner"
    case promptBuilder = "Prompt builder"
    case router = "Router"
    case workerAdapter = "Worker adapter"
    case model = "Model"
    case toolExecution = "Tool execution"
    case streamingTransport = "Streaming transport"
    case responseParser = "Response parser"
    case schemaValidator = "Schema validator"
    case gateEvaluator = "Gate evaluator"
    case persistence = "Persistence"
    case ui = "UI"

    public var isSharedFleetModule: Bool {
        switch self {
        case .projectContext, .promptBuilder, .responseParser, .schemaValidator, .gateEvaluator, .persistence, .ui:
            return true
        case .userPrompt, .planner, .router, .workerAdapter, .model, .toolExecution, .streamingTransport:
            return false
        }
    }
}

public struct RequestResponseBoundaryEvidence: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(attemptID)::\(stage.rawValue)" }
    public var executionID: String
    public var projectID: String
    public var repositoryID: String
    public var taskID: String
    public var gateID: String
    public var attemptID: String
    public var parentAttemptID: String?
    public var workerID: String
    public var providerID: String
    public var modelID: String
    public var stage: RequestResponseChainStage
    public var moduleName: String
    public var moduleVersion: String
    public var inputByteCount: Int
    public var outputByteCount: Int
    public var inputTokenCount: Int?
    public var outputTokenCount: Int?
    public var requestTimestamp: Date
    public var responseTimestamp: Date
    public var streamChunkCount: Int
    public var modelFinishReason: String?
    public var httpOrTransportStatus: Int?
    public var toolCallCount: Int
    public var parserStatus: String
    public var validationStatus: String
    public var persistenceStatus: String

    public init(
        executionID: String,
        projectID: String,
        repositoryID: String,
        taskID: String,
        gateID: String,
        attemptID: String,
        parentAttemptID: String? = nil,
        workerID: String,
        providerID: String,
        modelID: String,
        stage: RequestResponseChainStage,
        moduleName: String,
        moduleVersion: String = "1.0.0",
        inputByteCount: Int,
        outputByteCount: Int,
        inputTokenCount: Int? = nil,
        outputTokenCount: Int? = nil,
        requestTimestamp: Date = Date(),
        responseTimestamp: Date = Date(),
        streamChunkCount: Int = 0,
        modelFinishReason: String? = nil,
        httpOrTransportStatus: Int? = nil,
        toolCallCount: Int = 0,
        parserStatus: String = "ok",
        validationStatus: String = "ok",
        persistenceStatus: String = "ok"
    ) {
        self.executionID = executionID
        self.projectID = projectID
        self.repositoryID = repositoryID
        self.taskID = taskID
        self.gateID = gateID
        self.attemptID = attemptID
        self.parentAttemptID = parentAttemptID
        self.workerID = workerID
        self.providerID = providerID
        self.modelID = modelID
        self.stage = stage
        self.moduleName = moduleName
        self.moduleVersion = moduleVersion
        self.inputByteCount = inputByteCount
        self.outputByteCount = outputByteCount
        self.inputTokenCount = inputTokenCount
        self.outputTokenCount = outputTokenCount
        self.requestTimestamp = requestTimestamp
        self.responseTimestamp = responseTimestamp
        self.streamChunkCount = streamChunkCount
        self.modelFinishReason = modelFinishReason
        self.httpOrTransportStatus = httpOrTransportStatus
        self.toolCallCount = toolCallCount
        self.parserStatus = parserStatus
        self.validationStatus = validationStatus
        self.persistenceStatus = persistenceStatus
    }
}

public enum EmptyResponseRootCause: String, Codable, Sendable, CaseIterable, Hashable {
    case promptBuilderProducedEmptyPrompt = "PROMPT_BUILDER_EMPTY_PROMPT"
    case routerDidNotDispatchRequest = "ROUTER_DID_NOT_DISPATCH"
    case providerReturnedEmptyCompletion = "PROVIDER_RETURNED_EMPTY_COMPLETION"
    case modelReturnedToolCallsWithoutText = "MODEL_RETURNED_TOOL_CALLS_WITHOUT_TEXT"
    case modelExhaustedOutputBudget = "MODEL_EXHAUSTED_OUTPUT_BUDGET"
    case streamingTransportLostChunks = "STREAMING_TRANSPORT_LOST_CHUNKS"
    case adapterDiscardedValidOutput = "ADAPTER_DISCARDED_VALID_OUTPUT"
    case parserRejectedOrRemovedResponse = "PARSER_REJECTED_OR_REMOVED_RESPONSE"
    case validatorRejectedNonemptyResponse = "VALIDATOR_REJECTED_NONEMPTY_RESPONSE"
    case persistenceFailed = "PERSISTENCE_FAILED"
    case uiFailedToDisplayStoredOutput = "UI_FAILED_TO_DISPLAY_STORED_OUTPUT"
    case unknown = "UNKNOWN"
}

public struct EmptyResponseDiagnosticAnalysis: Codable, Sendable, Equatable {
    public var rootCause: EmptyResponseRootCause
    public var earliestFailingStage: RequestResponseChainStage?
    public var earliestFailingModuleName: String
    public var isSharedFleetModuleFailure: Bool
    public var shouldRerouteToAlternativeLLM: Bool
    public var missingInstrumentationStages: [RequestResponseChainStage]
    public var confirmedEvidenceSummary: [String]
    public var explanation: String
}

public enum EmptyResponseRootCauseAnalyzer {
    public static func analyze(trace: [RequestResponseBoundaryEvidence]) -> EmptyResponseDiagnosticAnalysis {
        let byStage = Dictionary(trace.map { ($0.stage, $0) }, uniquingKeysWith: { _, latest in latest })
        let coreRequiredStages: [RequestResponseChainStage] = [
            .promptBuilder, .router, .workerAdapter, .model, .streamingTransport, .responseParser, .schemaValidator, .persistence
        ]
        let missing = coreRequiredStages.filter { byStage[$0] == nil }

        for stage in RequestResponseChainStage.allCases {
            guard let ev = byStage[stage] else { continue }
            let parserLower = ev.parserStatus.lowercased()
            let validLower = ev.validationStatus.lowercased()
            let persistLower = ev.persistenceStatus.lowercased()
            let finishLower = (ev.modelFinishReason ?? "").lowercased()

            switch stage {
            case .promptBuilder:
                if ev.outputByteCount == 0 {
                    return result(.promptBuilderProducedEmptyPrompt, stage: stage, ev: ev, missing: missing,
                                  detail: "Prompt builder '\(ev.moduleName)' produced 0 output bytes from \(ev.inputByteCount) input bytes.")
                }
            case .router:
                if ev.outputByteCount == 0 || parserLower.contains("not_dispatched") {
                    return result(.routerDidNotDispatchRequest, stage: stage, ev: ev, missing: missing,
                                  detail: "Router '\(ev.moduleName)' did not dispatch request (outputBytes=\(ev.outputByteCount), status=\(ev.parserStatus)).")
                }
            case .model:
                if ev.outputByteCount == 0 && ev.toolCallCount > 0 {
                    return result(.modelReturnedToolCallsWithoutText, stage: stage, ev: ev, missing: missing,
                                  detail: "Model '\(ev.modelID)' returned \(ev.toolCallCount) tool call(s) with 0 text bytes.")
                }
                if ev.outputByteCount == 0 && (finishLower == "length" || finishLower == "max_tokens" || finishLower == "reasoning_budget_exhausted") {
                    return result(.modelExhaustedOutputBudget, stage: stage, ev: ev, missing: missing,
                                  detail: "Model '\(ev.modelID)' exhausted output/reasoning budget (finishReason=\(ev.modelFinishReason ?? "unknown")).")
                }
                if ev.outputByteCount == 0 && ev.toolCallCount == 0 && (ev.httpOrTransportStatus == 200 || ev.httpOrTransportStatus == nil) {
                    return result(.providerReturnedEmptyCompletion, stage: stage, ev: ev, missing: missing,
                                  detail: "Provider '\(ev.providerID)' returned HTTP \(ev.httpOrTransportStatus ?? 200) with empty completion (0 bytes, 0 tool calls).")
                }
            case .streamingTransport:
                if (ev.inputByteCount > 0 && ev.outputByteCount == 0)
                    || parserLower.contains("chunks_lost")
                    || parserLower.contains("truncated")
                    || (ev.httpOrTransportStatus == 206) {
                    return result(.streamingTransportLostChunks, stage: stage, ev: ev, missing: missing,
                                  detail: "Streaming transport lost chunks (inputBytes=\(ev.inputByteCount), outputBytes=\(ev.outputByteCount), chunks=\(ev.streamChunkCount)).")
                }
            case .workerAdapter:
                if ev.inputByteCount > 0 && ev.outputByteCount == 0 {
                    return result(.adapterDiscardedValidOutput, stage: stage, ev: ev, missing: missing,
                                  detail: "Worker adapter '\(ev.moduleName)' received \(ev.inputByteCount) bytes but emitted 0 bytes.")
                }
            case .responseParser:
                if (ev.inputByteCount > 0 && ev.outputByteCount == 0) || parserLower.contains("rejected") || parserLower.contains("discarded") || parserLower.contains("error") {
                    return result(.parserRejectedOrRemovedResponse, stage: stage, ev: ev, missing: missing,
                                  detail: "Shared response parser '\(ev.moduleName)' rejected/removed valid response (\(ev.inputByteCount)B -> \(ev.outputByteCount)B, status=\(ev.parserStatus)).")
                }
            case .schemaValidator:
                if (ev.inputByteCount > 0 && ev.outputByteCount == 0) || validLower.contains("rejected") || validLower.contains("failed") {
                    return result(.validatorRejectedNonemptyResponse, stage: stage, ev: ev, missing: missing,
                                  detail: "Schema validator '\(ev.moduleName)' rejected nonempty response (\(ev.inputByteCount)B, status=\(ev.validationStatus)).")
                }
            case .persistence:
                if (ev.inputByteCount > 0 && ev.outputByteCount == 0) || persistLower.contains("failed") || persistLower.contains("error") {
                    return result(.persistenceFailed, stage: stage, ev: ev, missing: missing,
                                  detail: "Persistence module '\(ev.moduleName)' failed to store response (status=\(ev.persistenceStatus)).")
                }
            case .ui:
                if ev.inputByteCount > 0 && ev.outputByteCount == 0 {
                    return result(.uiFailedToDisplayStoredOutput, stage: stage, ev: ev, missing: missing,
                                  detail: "UI module '\(ev.moduleName)' failed to display \(ev.inputByteCount) stored bytes.")
                }
            case .userPrompt, .projectContext, .planner, .toolExecution, .gateEvaluator:
                if ev.inputByteCount > 0 && ev.outputByteCount == 0 {
                    let cause: EmptyResponseRootCause = stage.isSharedFleetModule ? .validatorRejectedNonemptyResponse : .unknown
                    return result(cause, stage: stage, ev: ev, missing: missing,
                                  detail: "Stage '\(stage.rawValue)' (\(ev.moduleName)) dropped payload (\(ev.inputByteCount)B -> 0B).")
                }
            }
        }

        return EmptyResponseDiagnosticAnalysis(
            rootCause: .unknown,
            earliestFailingStage: nil,
            earliestFailingModuleName: "UNKNOWN",
            isSharedFleetModuleFailure: false,
            shouldRerouteToAlternativeLLM: false,
            missingInstrumentationStages: missing,
            confirmedEvidenceSummary: trace.map { "\($0.stage.rawValue): in=\($0.inputByteCount)B out=\($0.outputByteCount)B" },
            explanation: missing.isEmpty
                ? "Available boundary evidence did not isolate a failing module; classified as UNKNOWN without fabrication."
                : "Insufficient boundary evidence to isolate failing module (missing stages: \(missing.map(\.rawValue).joined(separator: ", ")))."
        )
    }

    private static func result(
        _ cause: EmptyResponseRootCause,
        stage: RequestResponseChainStage,
        ev: RequestResponseBoundaryEvidence,
        missing: [RequestResponseChainStage],
        detail: String
    ) -> EmptyResponseDiagnosticAnalysis {
        let isShared = stage.isSharedFleetModule
        let allowLLMRetry: Bool = switch cause {
        case .promptBuilderProducedEmptyPrompt, .parserRejectedOrRemovedResponse, .validatorRejectedNonemptyResponse,
             .persistenceFailed, .uiFailedToDisplayStoredOutput:
            false
        default:
            !isShared
        }
        return EmptyResponseDiagnosticAnalysis(
            rootCause: cause,
            earliestFailingStage: stage,
            earliestFailingModuleName: "\(ev.moduleName) (\(ev.moduleVersion))",
            isSharedFleetModuleFailure: isShared,
            shouldRerouteToAlternativeLLM: allowLLMRetry,
            missingInstrumentationStages: missing,
            confirmedEvidenceSummary: [detail],
            explanation: detail
        )
    }
}

// MARK: - Section 5 & 6: Mandatory Repository Context Envelope & Tool Awareness

public enum DirtyWorktreePolicy: String, Codable, Sendable, CaseIterable, Hashable {
    case requireClean = "require_clean"
    case allowPermittedArtifacts = "allow_permitted_artifacts"
    case synchronizeAuthorizedChanges = "synchronize_authorized_changes"
    case blockOnUnsynchronizableChanges = "block_on_unsynchronizable_changes"
}

public enum RepositoryAwareToolKind: String, Codable, Sendable, CaseIterable, Hashable {
    case fileSearchAndRetrieval = "file_search_and_retrieval"
    case gitOperations = "git_operations"
    case shellExecution = "shell_execution"
    case codeEditing = "code_editing"
    case codeReview = "code_review"
    case securityScanning = "security_scanning"
    case buildsAndTests = "builds_and_tests"
    case documentationGeneration = "documentation_generation"
    case commitAndMergeOperations = "commit_and_merge_operations"
}

public struct RepositoryContextEnvelope: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(executionID):v\(contextVersion)" }
    public let projectID: String
    public let repositoryID: String
    public let canonicalRemote: String
    public let repositoryRoot: String
    public let workerCheckoutPath: String
    public let branch: String
    public let commitSHA: String
    public let worktreeID: String
    public let workspaceRevision: String
    public let dirtyWorktreePolicy: DirtyWorktreePolicy
    public let executionID: String
    public let contextVersion: Int
    public let authorizedToolScope: Set<RepositoryAwareToolKind>
    public let permittedWritePaths: [String]

    enum CodingKeys: String, CodingKey {
        case projectID = "project_id"
        case repositoryID = "repository_id"
        case canonicalRemote = "canonical_remote"
        case repositoryRoot = "repository_root"
        case workerCheckoutPath = "worker_checkout_path"
        case branch
        case commitSHA = "commit_sha"
        case worktreeID = "worktree_id"
        case workspaceRevision = "workspace_revision"
        case dirtyWorktreePolicy = "dirty_worktree_policy"
        case executionID = "execution_id"
        case contextVersion = "context_version"
        case authorizedToolScope = "authorized_tool_scope"
        case permittedWritePaths = "permitted_write_paths"
    }

    public init(
        projectID: String,
        repositoryID: String,
        canonicalRemote: String,
        repositoryRoot: String,
        workerCheckoutPath: String,
        branch: String,
        commitSHA: String,
        worktreeID: String = "primary",
        workspaceRevision: String? = nil,
        dirtyWorktreePolicy: DirtyWorktreePolicy = .allowPermittedArtifacts,
        executionID: String,
        contextVersion: Int = 1,
        authorizedToolScope: Set<RepositoryAwareToolKind> = Set(RepositoryAwareToolKind.allCases),
        permittedWritePaths: [String] = []
    ) {
        self.projectID = projectID
        self.repositoryID = repositoryID
        self.canonicalRemote = canonicalRemote
        self.repositoryRoot = repositoryRoot
        self.workerCheckoutPath = workerCheckoutPath
        self.branch = branch
        self.commitSHA = commitSHA
        self.worktreeID = worktreeID
        self.workspaceRevision = workspaceRevision ?? commitSHA
        self.dirtyWorktreePolicy = dirtyWorktreePolicy
        self.executionID = executionID
        self.contextVersion = contextVersion
        self.authorizedToolScope = authorizedToolScope
        self.permittedWritePaths = permittedWritePaths
    }

    public init(from context: ExecutionContext, workerCheckoutPath: String? = nil, dirtyWorktreePolicy: DirtyWorktreePolicy = .allowPermittedArtifacts, authorizedToolScope: Set<RepositoryAwareToolKind> = Set(RepositoryAwareToolKind.allCases), permittedWritePaths: [String] = []) {
        self.init(
            projectID: context.projectID,
            repositoryID: context.repositoryIdentity,
            canonicalRemote: context.sanitizedGitRemoteIdentity ?? context.repositoryIdentity,
            repositoryRoot: context.canonicalRepositoryPath,
            workerCheckoutPath: workerCheckoutPath ?? context.canonicalRepositoryPath,
            branch: context.branchName,
            commitSHA: context.commitSHA,
            worktreeID: context.worktreeID,
            workspaceRevision: context.workingTreeSnapshotIdentity,
            dirtyWorktreePolicy: dirtyWorktreePolicy,
            executionID: context.executionID,
            contextVersion: context.schemaVersion,
            authorizedToolScope: authorizedToolScope,
            permittedWritePaths: permittedWritePaths
        )
    }
}

public struct WorkerRepositoryStateSnapshot: Codable, Sendable, Equatable {
    public var workerID: String
    public var actualRepositoryRoot: String
    public var actualCanonicalRemote: String
    public var actualBranch: String
    public var actualCommitSHA: String
    public var actualWorktreeID: String
    public var actualWorkspaceRevision: String
    public var hasAccessPermissions: Bool
    public var presentFilesAndDirectories: Set<String>
    public var availableTools: Set<RepositoryAwareToolKind>
    public var uncommittedFiles: [String]
    public var hasUncommittedConflictsOrBinaryLocks: Bool

    public init(
        workerID: String,
        actualRepositoryRoot: String,
        actualCanonicalRemote: String,
        actualBranch: String,
        actualCommitSHA: String,
        actualWorktreeID: String = "primary",
        actualWorkspaceRevision: String? = nil,
        hasAccessPermissions: Bool = true,
        presentFilesAndDirectories: Set<String> = [],
        availableTools: Set<RepositoryAwareToolKind> = Set(RepositoryAwareToolKind.allCases),
        uncommittedFiles: [String] = [],
        hasUncommittedConflictsOrBinaryLocks: Bool = false
    ) {
        self.workerID = workerID
        self.actualRepositoryRoot = actualRepositoryRoot
        self.actualCanonicalRemote = actualCanonicalRemote
        self.actualBranch = actualBranch
        self.actualCommitSHA = actualCommitSHA
        self.actualWorktreeID = actualWorktreeID
        self.actualWorkspaceRevision = actualWorkspaceRevision ?? actualCommitSHA
        self.hasAccessPermissions = hasAccessPermissions
        self.presentFilesAndDirectories = presentFilesAndDirectories
        self.availableTools = availableTools
        self.uncommittedFiles = uncommittedFiles
        self.hasUncommittedConflictsOrBinaryLocks = hasUncommittedConflictsOrBinaryLocks
    }
}

public struct EnvelopePreflightResult: Codable, Sendable, Equatable {
    public var passed: Bool
    public var violations: [String]
    public var outcomeClassification: GateOutcomeClassification
    public var verifiedCheckoutDirectory: String?
}

public struct FailoverWorkspaceSyncResult: Codable, Sendable, Equatable {
    public var succeeded: Bool
    public var outcomeClassification: GateOutcomeClassification
    public var synchronizedFiles: [String]
    public var blockedReason: String?
}

public struct ToolContextValidationResult: Codable, Sendable, Equatable {
    public var allowed: Bool
    public var outcomeClassification: GateOutcomeClassification
    public var verifiedWorkingDirectory: String?
    public var rejectionReason: String?
}

public enum RepositoryEnvelopeValidator {
    private static func normalizePath(_ p: String) -> String {
        URL(fileURLWithPath: p).standardizedFileURL.resolvingSymlinksInPath().path
    }

    public static func validatePreflight(
        envelope: RepositoryContextEnvelope,
        workerState: WorkerRepositoryStateSnapshot,
        requiredFiles: [String] = [],
        requiredTools: Set<RepositoryAwareToolKind> = [],
        activeUIProjectID: String? = nil
    ) -> EnvelopePreflightResult {
        // Note: activeUIProjectID is intentionally ignored for execution binding;
        // repository context remains bound to `envelope` even when the user switches projects in Fleet UI.
        _ = activeUIProjectID
        var violations: [String] = []

        let expectedCheckout = normalizePath(envelope.workerCheckoutPath)
        let actualRoot = normalizePath(workerState.actualRepositoryRoot)
        if actualRoot != expectedCheckout {
            violations.append("Repository checkout mismatch: actual '\(actualRoot)' != expected '\(expectedCheckout)'")
        }
        if !envelope.canonicalRemote.isEmpty && !workerState.actualCanonicalRemote.isEmpty
            && workerState.actualCanonicalRemote != envelope.canonicalRemote {
            violations.append("Canonical remote mismatch: '\(workerState.actualCanonicalRemote)' != '\(envelope.canonicalRemote)'")
        }
        if workerState.actualBranch != envelope.branch {
            violations.append("Branch mismatch: '\(workerState.actualBranch)' != '\(envelope.branch)'")
        }
        if !(workerState.actualCommitSHA.hasPrefix(envelope.commitSHA) || envelope.commitSHA.hasPrefix(workerState.actualCommitSHA)) {
            violations.append("Commit SHA mismatch: '\(workerState.actualCommitSHA)' != '\(envelope.commitSHA)'")
        }
        if workerState.actualWorktreeID != envelope.worktreeID {
            violations.append("Worktree ID mismatch: '\(workerState.actualWorktreeID)' != '\(envelope.worktreeID)'")
        }
        if workerState.actualWorkspaceRevision != envelope.workspaceRevision {
            violations.append("Workspace revision mismatch: '\(workerState.actualWorkspaceRevision)' != '\(envelope.workspaceRevision)'")
        }
        if !workerState.hasAccessPermissions {
            violations.append("Worker '\(workerState.workerID)' lacks filesystem access permissions for '\(expectedCheckout)'")
        }
        for file in requiredFiles where !workerState.presentFilesAndDirectories.contains(file) {
            violations.append("Required file or directory missing in verified checkout: '\(file)'")
        }
        let missingTools = requiredTools.subtracting(workerState.availableTools)
        if !missingTools.isEmpty {
            violations.append("Missing expected tools: \(missingTools.map(\.rawValue).sorted().joined(separator: ", "))")
        }

        return EnvelopePreflightResult(
            passed: violations.isEmpty,
            violations: violations,
            outcomeClassification: violations.isEmpty ? .validApproval : .repositoryMismatch,
            verifiedCheckoutDirectory: violations.isEmpty ? expectedCheckout : nil
        )
    }

    public static func synchronizeWorkspaceOnFailover(
        envelope: RepositoryContextEnvelope,
        sourceDirtyFiles: [String],
        sourceHasUnsynchronizableChanges: Bool,
        targetWorkerState: WorkerRepositoryStateSnapshot
    ) -> FailoverWorkspaceSyncResult {
        if sourceHasUnsynchronizableChanges || targetWorkerState.hasUncommittedConflictsOrBinaryLocks {
            return FailoverWorkspaceSyncResult(
                succeeded: false,
                outcomeClassification: .synchronizationFailure,
                synchronizedFiles: [],
                blockedReason: "Uncommitted workspace changes cannot be synchronized safely across workers (conflicts/binary locks or unportable state)."
            )
        }
        if !sourceDirtyFiles.isEmpty && (envelope.dirtyWorktreePolicy == .requireClean || envelope.dirtyWorktreePolicy == .blockOnUnsynchronizableChanges) {
            return FailoverWorkspaceSyncResult(
                succeeded: false,
                outcomeClassification: .synchronizationFailure,
                synchronizedFiles: [],
                blockedReason: "Dirty worktree policy '\(envelope.dirtyWorktreePolicy.rawValue)' prohibits synchronizing uncommitted files: \(sourceDirtyFiles.joined(separator: ", "))."
            )
        }
        let disallowed = sourceDirtyFiles.filter { file in
            !envelope.permittedWritePaths.isEmpty && !envelope.permittedWritePaths.contains(where: { file.hasPrefix($0) })
        }
        if !disallowed.isEmpty {
            return FailoverWorkspaceSyncResult(
                succeeded: false,
                outcomeClassification: .synchronizationFailure,
                synchronizedFiles: [],
                blockedReason: "Uncommitted files outside permitted write paths cannot be synchronized: \(disallowed.joined(separator: ", "))."
            )
        }
        return FailoverWorkspaceSyncResult(
            succeeded: true,
            outcomeClassification: .validApproval,
            synchronizedFiles: sourceDirtyFiles,
            blockedReason: nil
        )
    }

    public static func validateToolInvocation(
        tool: RepositoryAwareToolKind,
        targetPath: String,
        requiresWrite: Bool,
        claimedRepositoryRoot: String? = nil,
        claimedBranch: String? = nil,
        claimedCommitSHA: String? = nil,
        envelope: RepositoryContextEnvelope,
        otherRegisteredProjectRoots: [String] = []
    ) -> ToolContextValidationResult {
        guard envelope.authorizedToolScope.contains(tool) else {
            return ToolContextValidationResult(
                allowed: false,
                outcomeClassification: .toolFailure,
                verifiedWorkingDirectory: nil,
                rejectionReason: "Tool '\(tool.rawValue)' is outside authorized_tool_scope for execution \(envelope.executionID)."
            )
        }

        let canonicalCheckout = normalizePath(envelope.workerCheckoutPath)
        let canonicalRepoRoot = normalizePath(envelope.repositoryRoot)
        if let claimedRoot = claimedRepositoryRoot {
            let normClaimed = normalizePath(claimedRoot)
            if normClaimed != canonicalCheckout && normClaimed != canonicalRepoRoot {
                return ToolContextValidationResult(
                    allowed: false,
                    outcomeClassification: .repositoryMismatch,
                    verifiedWorkingDirectory: nil,
                    rejectionReason: "Tool claimed repository root '\(normClaimed)' does not match envelope '\(canonicalCheckout)'."
                )
            }
        }
        if let claimedBranch, claimedBranch != envelope.branch {
            return ToolContextValidationResult(
                allowed: false,
                outcomeClassification: .repositoryMismatch,
                verifiedWorkingDirectory: nil,
                rejectionReason: "Tool claimed branch '\(claimedBranch)' does not match envelope '\(envelope.branch)'."
            )
        }
        if let claimedSHA = claimedCommitSHA,
           !(claimedSHA.hasPrefix(envelope.commitSHA) || envelope.commitSHA.hasPrefix(claimedSHA)) {
            return ToolContextValidationResult(
                allowed: false,
                outcomeClassification: .repositoryMismatch,
                verifiedWorkingDirectory: nil,
                rejectionReason: "Tool claimed commit '\(claimedSHA)' does not match envelope '\(envelope.commitSHA)'."
            )
        }

        let resolvedTarget: String = if targetPath.hasPrefix("/") {
            normalizePath(targetPath)
        } else {
            normalizePath(URL(fileURLWithPath: canonicalCheckout).appendingPathComponent(targetPath).path)
        }

        for foreignRoot in otherRegisteredProjectRoots {
            let normForeign = normalizePath(foreignRoot)
            if normForeign != canonicalCheckout && normForeign != canonicalRepoRoot &&
                (resolvedTarget == normForeign || resolvedTarget.hasPrefix(normForeign + "/")) {
                return ToolContextValidationResult(
                    allowed: false,
                    outcomeClassification: .repositoryMismatch,
                    verifiedWorkingDirectory: nil,
                    rejectionReason: "Cross-project access blocked: '\(resolvedTarget)' belongs to another registered project '\(normForeign)'."
                )
            }
        }

        let insideCheckout = resolvedTarget == canonicalCheckout || resolvedTarget.hasPrefix(canonicalCheckout + "/")
        let insideRoot = resolvedTarget == canonicalRepoRoot || resolvedTarget.hasPrefix(canonicalRepoRoot + "/")
        guard insideCheckout || insideRoot else {
            return ToolContextValidationResult(
                allowed: false,
                outcomeClassification: .repositoryMismatch,
                verifiedWorkingDirectory: nil,
                rejectionReason: "Path '\(resolvedTarget)' escapes verified repository envelope '\(canonicalCheckout)'."
            )
        }

        if requiresWrite && !envelope.permittedWritePaths.isEmpty {
            let relPath = resolvedTarget
                .replacingOccurrences(of: canonicalCheckout + "/", with: "")
                .replacingOccurrences(of: canonicalRepoRoot + "/", with: "")
            let permitted = envelope.permittedWritePaths.contains { prefix in
                relPath == prefix || relPath.hasPrefix(prefix)
            }
            if !permitted {
                return ToolContextValidationResult(
                    allowed: false,
                    outcomeClassification: .toolFailure,
                    verifiedWorkingDirectory: nil,
                    rejectionReason: "Write to '\(relPath)' is outside permitted_write_paths."
                )
            }
        }

        return ToolContextValidationResult(
            allowed: true,
            outcomeClassification: .validApproval,
            verifiedWorkingDirectory: canonicalCheckout,
            rejectionReason: nil
        )
    }
}

// MARK: - Section 7: Checkpoint-Based Recovery State Machine & Idempotency

public enum DurableGateExecutionState: String, Codable, Sendable, CaseIterable, Hashable {
    case pending = "PENDING"
    case preflight = "PREFLIGHT"
    case dispatched = "DISPATCHED"
    case running = "RUNNING"
    case validating = "VALIDATING"
    case passed = "PASSED"

    // Recovery states
    case failureDetected = "FAILURE_DETECTED"
    case diagnosing = "DIAGNOSING"
    case selectingAlternative = "SELECTING_ALTERNATIVE"
    case synchronizingContext = "SYNCHRONIZING_CONTEXT"
    case retrying = "RETRYING"
    case recovered = "RECOVERED"
    case recoveryExhausted = "RECOVERY_EXHAUSTED"
    case paused = "PAUSED"
}

public struct GateAttemptLineageRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { attemptID }
    public var attemptID: String
    public var parentAttemptID: String?
    public var attemptNumber: Int
    public var gate: ExecutionGateKind
    public var workerID: String
    public var providerID: String
    public var modelID: String
    public var fencingToken: UInt64
    public var idempotencyKey: String
    public var state: DurableGateExecutionState
    public var outcome: GateOutcomeClassification?
    public var failingModule: String?
    public var recoveryDecision: String?
    public var startedAt: Date
    public var finishedAt: Date?
    public var durationSeconds: Double
    public var costUSD: Double
    public var isActualCost: Bool
    public var isSuperseded: Bool

    public init(
        attemptID: String = UUID().uuidString,
        parentAttemptID: String? = nil,
        attemptNumber: Int,
        gate: ExecutionGateKind,
        workerID: String,
        providerID: String,
        modelID: String,
        fencingToken: UInt64,
        idempotencyKey: String,
        state: DurableGateExecutionState = .pending,
        outcome: GateOutcomeClassification? = nil,
        failingModule: String? = nil,
        recoveryDecision: String? = nil,
        startedAt: Date = Date(),
        finishedAt: Date? = nil,
        durationSeconds: Double = 0,
        costUSD: Double = 0,
        isActualCost: Bool = false,
        isSuperseded: Bool = false
    ) {
        self.attemptID = attemptID
        self.parentAttemptID = parentAttemptID
        self.attemptNumber = attemptNumber
        self.gate = gate
        self.workerID = workerID
        self.providerID = providerID
        self.modelID = modelID
        self.fencingToken = fencingToken
        self.idempotencyKey = idempotencyKey
        self.state = state
        self.outcome = outcome
        self.failingModule = failingModule
        self.recoveryDecision = recoveryDecision
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.durationSeconds = durationSeconds
        self.costUSD = costUSD
        self.isActualCost = isActualCost
        self.isSuperseded = isSuperseded
    }
}

public struct GateRetryBudgetConfiguration: Codable, Sendable, Equatable {
    public var defaultMaxAttemptsPerGate: Int
    public var maxAttemptsByProject: [String: Int]
    public var maxAttemptsByGate: [ExecutionGateKind: Int]
    public var maxAttemptsByFailureClass: [GateOutcomeClassification: Int]
    public var maxRecoveryCostUSD: Double
    public var maxRecoveryTimeSeconds: Double

    public init(
        defaultMaxAttemptsPerGate: Int = 3,
        maxAttemptsByProject: [String: Int] = [:],
        maxAttemptsByGate: [ExecutionGateKind: Int] = [:],
        maxAttemptsByFailureClass: [GateOutcomeClassification: Int] = [:],
        maxRecoveryCostUSD: Double = 10.0,
        maxRecoveryTimeSeconds: Double = 300.0
    ) {
        self.defaultMaxAttemptsPerGate = max(1, defaultMaxAttemptsPerGate)
        self.maxAttemptsByProject = maxAttemptsByProject
        self.maxAttemptsByGate = maxAttemptsByGate
        self.maxAttemptsByFailureClass = maxAttemptsByFailureClass
        self.maxRecoveryCostUSD = maxRecoveryCostUSD
        self.maxRecoveryTimeSeconds = maxRecoveryTimeSeconds
    }

    public func maxAttempts(projectID: String, gate: ExecutionGateKind, failureClass: GateOutcomeClassification) -> Int {
        if failureClass == .validRejection || failureClass == .repositoryMismatch {
            return 1
        }
        if let f = maxAttemptsByFailureClass[failureClass] { return max(1, f) }
        if let g = maxAttemptsByGate[gate] { return max(1, g) }
        if let p = maxAttemptsByProject[projectID] { return max(1, p) }
        return defaultMaxAttemptsPerGate
    }
}

public struct SideEffectOperationRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { idempotencyKey }
    public var idempotencyKey: String
    public var executionID: String
    public var gate: ExecutionGateKind
    public var tool: RepositoryAwareToolKind
    public var targetPath: String
    public var expectedContentHash: String
    public var committedOnWorker: Bool
    public var acknowledgmentReceived: Bool
    public var reconciled: Bool
}

public struct CheckpointGateStateTransition: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(sequence)-\(gate.rawValue)-\(toState.rawValue)" }
    public var sequence: Int
    public var gate: ExecutionGateKind
    public var attemptID: String
    public var fromState: DurableGateExecutionState
    public var toState: DurableGateExecutionState
    public var reason: String
    public var timestampUTC: String
}

public actor CheckpointGateRecoveryEngine {
    private var gateStates: [String: DurableGateExecutionState] = [:]
    private var completedGateOutputs: [String: String] = [:]
    private var activeFenceByGateKey: [String: UInt64] = [:]
    private var attemptsByGateKey: [String: [GateAttemptLineageRecord]] = [:]
    private var sideEffectsByKey: [String: SideEffectOperationRecord] = [:]
    private var transitionsByExecID: [String: [CheckpointGateStateTransition]] = [:]
    private var rejectedStaleAttempts: [String] = []
    private var invalidatedExecutionIDs: Set<String> = []
    private var nextFence: UInt64 = 1

    public init() {}

    private func gateKey(_ executionID: String, _ gate: ExecutionGateKind) -> String {
        "\(executionID)::\(gate.rawValue)"
    }

    public func currentState(executionID: String, gate: ExecutionGateKind) -> DurableGateExecutionState {
        gateStates[gateKey(executionID, gate)] ?? .pending
    }

    public func preservedCheckpointOutput(executionID: String, gate: ExecutionGateKind) -> String? {
        completedGateOutputs[gateKey(executionID, gate)]
    }

    public func transitionGate(
        executionID: String,
        gate: ExecutionGateKind,
        attemptID: String,
        to nextState: DurableGateExecutionState,
        reason: String
    ) {
        let key = gateKey(executionID, gate)
        let prev = gateStates[key] ?? .pending
        gateStates[key] = nextState
        let seq = (transitionsByExecID[executionID]?.count ?? 0) + 1
        transitionsByExecID[executionID, default: []].append(
            CheckpointGateStateTransition(
                sequence: seq,
                gate: gate,
                attemptID: attemptID,
                fromState: prev,
                toState: nextState,
                reason: reason,
                timestampUTC: ExactTimestampFormatter.utcISO8601()
            )
        )
    }

    public func dispatchAttempt(
        executionID: String,
        gate: ExecutionGateKind,
        parentAttemptID: String? = nil,
        workerID: String,
        providerID: String,
        modelID: String,
        idempotencyKey: String? = nil
    ) -> GateAttemptLineageRecord {
        let key = gateKey(executionID, gate)
        // Supersede any prior in-flight attempts on this gate
        if var list = attemptsByGateKey[key] {
            for idx in list.indices where !list[idx].isSuperseded && list[idx].outcome == nil {
                list[idx].isSuperseded = true
            }
            attemptsByGateKey[key] = list
        }

        let fence = nextFence
        nextFence += 1
        activeFenceByGateKey[key] = fence

        let attemptNum = (attemptsByGateKey[key]?.count ?? 0) + 1
        let attemptID = "\(executionID)-\(gate.rawValue.replacingOccurrences(of: " ", with: "_"))-\(attemptNum)"
        let idem = idempotencyKey ?? "\(executionID)::\(gate.rawValue)::\(attemptNum)"
        let rec = GateAttemptLineageRecord(
            attemptID: attemptID,
            parentAttemptID: parentAttemptID,
            attemptNumber: attemptNum,
            gate: gate,
            workerID: workerID,
            providerID: providerID,
            modelID: modelID,
            fencingToken: fence,
            idempotencyKey: idem,
            state: .dispatched
        )
        attemptsByGateKey[key, default: []].append(rec)
        transitionGate(executionID: executionID, gate: gate, attemptID: attemptID, to: .dispatched, reason: "Dispatched attempt #\(attemptNum) to \(workerID) (fence=\(fence))")
        return rec
    }

    /// Commits a gate output only if the fencing token matches the authoritative active lease.
    /// Rejects late responses from obsolete or superseded attempts.
    public func acceptGateOutput(
        executionID: String,
        gate: ExecutionGateKind,
        attemptID: String,
        fencingToken: UInt64,
        output: String,
        durationSeconds: Double,
        costUSD: Double,
        isActualCost: Bool
    ) -> (accepted: Bool, reason: String) {
        if invalidatedExecutionIDs.contains(executionID) {
            let msg = "Rejected late gate output '\(attemptID)' for reset execution '\(executionID)'."
            rejectedStaleAttempts.append(msg)
            return (false, msg)
        }
        let key = gateKey(executionID, gate)
        guard let activeFence = activeFenceByGateKey[key], activeFence == fencingToken else {
            let msg = "Rejected stale attempt '\(attemptID)' for \(gate.rawValue): fence \(fencingToken) != active \(activeFenceByGateKey[key] ?? 0)"
            rejectedStaleAttempts.append(msg)
            return (false, msg)
        }
        if var list = attemptsByGateKey[key], let idx = list.firstIndex(where: { $0.attemptID == attemptID }) {
            guard !list[idx].isSuperseded else {
                let msg = "Rejected superseded attempt '\(attemptID)' for \(gate.rawValue)"
                rejectedStaleAttempts.append(msg)
                return (false, msg)
            }
            list[idx].outcome = .validApproval
            list[idx].state = .passed
            list[idx].finishedAt = Date()
            list[idx].durationSeconds = durationSeconds
            list[idx].costUSD = costUSD
            list[idx].isActualCost = isActualCost
            attemptsByGateKey[key] = list
        }
        completedGateOutputs[key] = output
        transitionGate(executionID: executionID, gate: gate, attemptID: attemptID, to: .passed, reason: "Gate output verified and checkpointed")
        return (true, "Accepted and checkpointed")
    }

    public func recordSideEffectIntent(
        idempotencyKey: String,
        executionID: String,
        gate: ExecutionGateKind,
        tool: RepositoryAwareToolKind,
        targetPath: String,
        expectedContentHash: String
    ) -> (shouldExecute: Bool, existingRecord: SideEffectOperationRecord?) {
        if let existing = sideEffectsByKey[idempotencyKey], existing.committedOnWorker || existing.reconciled {
            return (false, existing)
        }
        let rec = SideEffectOperationRecord(
            idempotencyKey: idempotencyKey,
            executionID: executionID,
            gate: gate,
            tool: tool,
            targetPath: targetPath,
            expectedContentHash: expectedContentHash,
            committedOnWorker: false,
            acknowledgmentReceived: false,
            reconciled: false
        )
        sideEffectsByKey[idempotencyKey] = rec
        return (true, nil)
    }

    /// Reconciles an ambiguous write outcome (e.g. write succeeded on worker/disk, acknowledgment lost)
    /// before deciding whether to retry.
    public func reconcileAmbiguousWrite(
        idempotencyKey: String,
        actualContentHashOnDisk: String?
    ) -> (alreadyCommitted: Bool, shouldRetryWrite: Bool) {
        guard var rec = sideEffectsByKey[idempotencyKey] else {
            return (false, true)
        }
        if let diskHash = actualContentHashOnDisk, diskHash == rec.expectedContentHash {
            rec.committedOnWorker = true
            rec.reconciled = true
            sideEffectsByKey[idempotencyKey] = rec
            return (true, false)
        }
        return (false, !rec.committedOnWorker)
    }

    public func attemptHistory(executionID: String, gate: ExecutionGateKind) -> [GateAttemptLineageRecord] {
        attemptsByGateKey[gateKey(executionID, gate)] ?? []
    }

    public func transitionTimeline(executionID: String) -> [CheckpointGateStateTransition] {
        transitionsByExecID[executionID] ?? []
    }

    public func staleRejections() -> [String] {
        rejectedStaleAttempts
    }

    public func invalidateExecutionContextForReset(
        executionID: String
    ) -> (clearedGates: [String], invalidatedCheckpoints: [String], newFenceFloor: UInt64) {
        invalidatedExecutionIDs.insert(executionID)
        let prefix = "\(executionID)::"
        var clearedGates: [String] = []
        var invalidatedCheckpoints: [String] = []

        for key in Array(gateStates.keys) where key.hasPrefix(prefix) {
            gateStates.removeValue(forKey: key)
            clearedGates.append(key)
        }
        for key in Array(completedGateOutputs.keys) where key.hasPrefix(prefix) {
            completedGateOutputs.removeValue(forKey: key)
            invalidatedCheckpoints.append("gate-cp:\(key)")
        }
        for key in Array(activeFenceByGateKey.keys) where key.hasPrefix(prefix) {
            activeFenceByGateKey.removeValue(forKey: key)
        }
        for key in Array(attemptsByGateKey.keys) where key.hasPrefix(prefix) {
            if var list = attemptsByGateKey[key] {
                for idx in list.indices {
                    list[idx].isSuperseded = true
                }
                attemptsByGateKey[key] = list
            }
        }
        nextFence += 1
        return (clearedGates.sorted(), invalidatedCheckpoints.sorted(), nextFence)
    }
}

extension DeepSeekHarnessRuntimeAdapter {
    public func acknowledgeContract(_ contract: DeepSeekExecutionContractV2_1) async throws -> DeepSeekContractAcknowledgment {
        try await contractCoordinator.acknowledge(contract)
    }

    public func executeAuthorizedStage(
        contract: DeepSeekExecutionContractV2_1,
        idempotencyKey: String,
        fencingToken: UInt64,
        invoker: @Sendable (WazirRoleAssignment) async throws -> (model: String, provider: String, host: String, output: String, tokens: Int)
    ) async throws -> DeepSeekStageExecutionReceipt {
        try await contractCoordinator.executeAuthorizedStage(
            contract: contract,
            idempotencyKey: idempotencyKey,
            fencingToken: fencingToken,
            invoker: invoker
        )
    }
}

