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

    private var sessions: [String: DeepSeekSessionRecord] = [:]
    private var checkpoints: [String: [DeepSeekCheckpoint]] = [:]
    private var events: [String: [DeepSeekHarnessEvent]] = [:]
    private var eventContinuations: [String: [UUID: AsyncStream<DeepSeekHarnessEvent>.Continuation]] = [:]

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
        if let checkpointID {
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
}
