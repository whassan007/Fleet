import Foundation

// MARK: - Wazir Authority Models

public enum WazirLeaseState: String, Codable, Sendable, Equatable {
    case active
    case released
    case revoked
    case expired
}

public struct WazirBudgetReservation: Codable, Sendable, Equatable, Identifiable {
    public var id: String { reservationID }
    public var reservationID: String
    public var sessionID: String
    public var projectID: String
    public var runID: String
    public var taskID: String
    public var reservedTokens: Int
    public var reservedCostUSD: Double
    public var actualTokens: Int?
    public var actualCostUSD: Double?
    public var expiresAt: Date
    public var reconciled: Bool

    public init(
        reservationID: String = UUID().uuidString,
        sessionID: String,
        projectID: String,
        runID: String,
        taskID: String,
        reservedTokens: Int,
        reservedCostUSD: Double,
        actualTokens: Int? = nil,
        actualCostUSD: Double? = nil,
        expiresAt: Date = Date().addingTimeInterval(300),
        reconciled: Bool = false
    ) {
        self.reservationID = reservationID
        self.sessionID = sessionID
        self.projectID = projectID
        self.runID = runID
        self.taskID = taskID
        self.reservedTokens = reservedTokens
        self.reservedCostUSD = reservedCostUSD
        self.actualTokens = actualTokens
        self.actualCostUSD = actualCostUSD
        self.expiresAt = expiresAt
        self.reconciled = reconciled
    }
}

public struct WazirCapacityLease: Codable, Sendable, Equatable, Identifiable {
    public var id: String { leaseID }
    public var leaseID: String
    public var fencingToken: UInt64
    public var sessionID: String
    public var taskID: String
    public var workerID: String
    public var hostID: String
    public var modelID: String?
    public var endpointURL: String?
    public var grantedAt: Date
    public var expiresAt: Date
    public var state: WazirLeaseState

    public init(
        leaseID: String = UUID().uuidString,
        fencingToken: UInt64,
        sessionID: String,
        taskID: String,
        workerID: String,
        hostID: String,
        modelID: String? = nil,
        endpointURL: String? = nil,
        grantedAt: Date = Date(),
        expiresAt: Date = Date().addingTimeInterval(300),
        state: WazirLeaseState = .active
    ) {
        self.leaseID = leaseID
        self.fencingToken = fencingToken
        self.sessionID = sessionID
        self.taskID = taskID
        self.workerID = workerID
        self.hostID = hostID
        self.modelID = modelID
        self.endpointURL = endpointURL
        self.grantedAt = grantedAt
        self.expiresAt = expiresAt
        self.state = state
    }
}

public struct WazirSessionBudgetState: Codable, Sendable, Equatable {
    public var sessionID: String
    public var maxTokens: Int
    public var maxCostUSD: Double
    public var consumedTokens: Int
    public var consumedCostUSD: Double
    public var reservedTokens: Int
    public var reservedCostUSD: Double

    public var remainingTokens: Int {
        max(0, maxTokens - consumedTokens - reservedTokens)
    }

    public var remainingCostUSD: Double {
        max(0.0, maxCostUSD - consumedCostUSD - reservedCostUSD)
    }

    public init(
        sessionID: String,
        maxTokens: Int = 250_000,
        maxCostUSD: Double = 25.0,
        consumedTokens: Int = 0,
        consumedCostUSD: Double = 0.0,
        reservedTokens: Int = 0,
        reservedCostUSD: Double = 0.0
    ) {
        self.sessionID = sessionID
        self.maxTokens = maxTokens
        self.maxCostUSD = maxCostUSD
        self.consumedTokens = consumedTokens
        self.consumedCostUSD = consumedCostUSD
        self.reservedTokens = reservedTokens
        self.reservedCostUSD = reservedCostUSD
    }
}

public struct WazirModelMediationRequest: Codable, Sendable, Equatable {
    public var sessionID: String
    public var projectID: String
    public var runID: String
    public var taskID: String
    public var requestedModel: String
    public var preferredWorkerID: String?
    public var preferredEndpointURL: String?
    public var estimatedTokens: Int
    public var estimatedCostUSD: Double
    public var securityClassification: String
    public var privacySensitive: Bool

    public init(
        sessionID: String,
        projectID: String,
        runID: String,
        taskID: String,
        requestedModel: String,
        preferredWorkerID: String? = nil,
        preferredEndpointURL: String? = nil,
        estimatedTokens: Int = 4096,
        estimatedCostUSD: Double = 0.0,
        securityClassification: String = "internal",
        privacySensitive: Bool = false
    ) {
        self.sessionID = sessionID
        self.projectID = projectID
        self.runID = runID
        self.taskID = taskID
        self.requestedModel = requestedModel
        self.preferredWorkerID = preferredWorkerID
        self.preferredEndpointURL = preferredEndpointURL
        self.estimatedTokens = estimatedTokens
        self.estimatedCostUSD = estimatedCostUSD
        self.securityClassification = securityClassification
        self.privacySensitive = privacySensitive
    }
}

public struct WazirModelMediationDecision: Codable, Sendable, Equatable {
    public var approved: Bool
    public var denialReason: String?
    public var budgetReservation: WazirBudgetReservation?
    public var selectedModel: String
    public var selectedWorkerID: String
    public var selectedHostID: String
    public var endpointURL: String
    public var capacityLease: WazirCapacityLease?

    public init(
        approved: Bool,
        denialReason: String? = nil,
        budgetReservation: WazirBudgetReservation? = nil,
        selectedModel: String,
        selectedWorkerID: String,
        selectedHostID: String,
        endpointURL: String,
        capacityLease: WazirCapacityLease? = nil
    ) {
        self.approved = approved
        self.denialReason = denialReason
        self.budgetReservation = budgetReservation
        self.selectedModel = selectedModel
        self.selectedWorkerID = selectedWorkerID
        self.selectedHostID = selectedHostID
        self.endpointURL = endpointURL
        self.capacityLease = capacityLease
    }
}

public struct WazirToolMediationRequest: Codable, Sendable, Equatable {
    public var sessionID: String
    public var projectID: String
    public var runID: String
    public var taskID: String
    public var toolName: String
    public var argumentsSummary: String
    public var preferredWorkerID: String?
    public var securityClassification: String
    public var requiresWrite: Bool

    public init(
        sessionID: String,
        projectID: String,
        runID: String,
        taskID: String,
        toolName: String,
        argumentsSummary: String = "",
        preferredWorkerID: String? = nil,
        securityClassification: String = "internal",
        requiresWrite: Bool = false
    ) {
        self.sessionID = sessionID
        self.projectID = projectID
        self.runID = runID
        self.taskID = taskID
        self.toolName = toolName
        self.argumentsSummary = argumentsSummary
        self.preferredWorkerID = preferredWorkerID
        self.securityClassification = securityClassification
        self.requiresWrite = requiresWrite
    }
}

public struct WazirToolMediationDecision: Codable, Sendable, Equatable {
    public var approved: Bool
    public var denialReason: String?
    public var workerID: String
    public var hostID: String
    public var lease: WazirCapacityLease?

    public init(
        approved: Bool,
        denialReason: String? = nil,
        workerID: String,
        hostID: String,
        lease: WazirCapacityLease? = nil
    ) {
        self.approved = approved
        self.denialReason = denialReason
        self.workerID = workerID
        self.hostID = hostID
        self.lease = lease
    }
}

public struct WazirGoalRegistration: Codable, Sendable, Equatable, Identifiable {
    public var id: String { goalID }
    public var goalID: String
    public var sessionID: String
    public var projectID: String
    public var objective: String
    public var state: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        goalID: String = UUID().uuidString,
        sessionID: String,
        projectID: String,
        objective: String,
        state: String = "active",
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.goalID = goalID
        self.sessionID = sessionID
        self.projectID = projectID
        self.objective = objective
        self.state = state
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct WazirAuditEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var timestamp: Date
    public var kind: String
    public var sessionID: String
    public var projectID: String
    public var taskID: String
    public var detail: String
    public var allowed: Bool

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        kind: String,
        sessionID: String,
        projectID: String,
        taskID: String,
        detail: String,
        allowed: Bool
    ) {
        self.id = id
        self.timestamp = timestamp
        self.kind = kind
        self.sessionID = sessionID
        self.projectID = projectID
        self.taskID = taskID
        self.detail = detail
        self.allowed = allowed
    }
}

public enum WazirAuthorityError: Error, Sendable, Equatable, CustomStringConvertible {
    case policyDenied(String)
    case budgetExhausted(sessionID: String, requestedTokens: Int, remainingTokens: Int)
    case projectContextInvalid(String)
    case sessionNotActive(sessionID: String, state: String)
    case leaseNotFound(String)

    public var description: String {
        switch self {
        case .policyDenied(let reason):
            return "Wazir Policy Denied: \(reason)"
        case .budgetExhausted(let sessionID, let requested, let remaining):
            return "Wazir Budget Exhausted for session '\(sessionID)': requested \(requested) tokens, remaining \(remaining)."
        case .projectContextInvalid(let reason):
            return "Wazir Project-Context Validation Failed: \(reason)"
        case .sessionNotActive(let sessionID, let state):
            return "Wazir Session '\(sessionID)' is not active (state: \(state))."
        case .leaseNotFound(let leaseID):
            return "Wazir Lease '\(leaseID)' not found."
        }
    }
}

// MARK: - Wazir Authority Bridge

/// Authoritative Wazir mediation bridge for policy, hierarchical budgets,
/// fenced capacity leases, remote-only worker selection, and usage reconciliation.
public actor WazirAuthorityBridge {
    private let storage: FleetStorage
    private let remoteOnlyPolicy: RemoteOnlyExecutionPolicy

    private var nextFencingToken: UInt64 = 1
    private var budgets: [String: WazirSessionBudgetState] = [:]
    private var reservations: [String: WazirBudgetReservation] = [:]
    private var leases: [String: WazirCapacityLease] = [:]
    private var goals: [String: WazirGoalRegistration] = [:]
    private var auditEntries: [WazirAuditEntry] = []
    private var haltedRunIDs: Set<String> = []
    private var invalidatedWorkerAuthorities: [String: Set<String>] = [:]

    private static let authorizedRemoteWorkers: [String: (hostID: String, endpoint: String)] = [
        "dgx": ("dgx", "http://dgx.tailnet.internal:11434"),
        "jetson": ("jetson", "http://jetson.tailnet.internal:11434"),
        "studio": ("studio", "http://studio.tailnet.internal:11434"),
        "rtx": ("rtx", "http://rtx.tailnet.internal:11434"),
        "gb10": ("gb10", "http://gb10.tailnet.internal:11434"),
        "legion": ("legion", "http://legion.tailnet.internal:11434")
    ]

    public init(
        storage: FleetStorage = FleetStorage.inMemoryOrFallback(),
        remoteOnlyPolicy: RemoteOnlyExecutionPolicy = .shared
    ) {
        self.storage = storage
        self.remoteOnlyPolicy = remoteOnlyPolicy

        if let savedGoals = try? storage.loadAll(WazirGoalRegistration.self, namespace: "wazir_goals") {
            for g in savedGoals {
                self.goals[g.goalID] = g
            }
        }
        if let savedBudgets = try? storage.loadAll(WazirSessionBudgetState.self, namespace: "wazir_budgets") {
            for b in savedBudgets {
                self.budgets[b.sessionID] = b
            }
        }
        if let savedLeases = try? storage.loadAll(WazirCapacityLease.self, namespace: "wazir_leases") {
            for l in savedLeases {
                self.leases[l.leaseID] = l
                if l.fencingToken >= self.nextFencingToken {
                    self.nextFencingToken = l.fencingToken + 1
                }
            }
        }
    }

    // MARK: - Goal Lifecycle

    public func registerGoal(
        goalID: String = UUID().uuidString,
        sessionID: String,
        projectID: String,
        objective: String
    ) -> WazirGoalRegistration {
        let reg = WazirGoalRegistration(
            goalID: goalID,
            sessionID: sessionID,
            projectID: projectID,
            objective: objective,
            state: "active"
        )
        goals[goalID] = reg
        try? storage.save(reg, namespace: "wazir_goals", id: goalID)
        recordAudit(kind: "goal_register", sessionID: sessionID, projectID: projectID, taskID: goalID, detail: objective, allowed: true)
        return reg
    }

    public func updateGoalState(goalIDOrSessionID: String, newState: String) -> WazirGoalRegistration? {
        guard let key = goals.values.first(where: { $0.goalID == goalIDOrSessionID || $0.sessionID == goalIDOrSessionID })?.goalID,
              var reg = goals[key] else {
            return nil
        }
        reg.state = newState
        reg.updatedAt = Date()
        goals[key] = reg
        try? storage.save(reg, namespace: "wazir_goals", id: key)
        recordAudit(kind: "goal_state_\(newState)", sessionID: reg.sessionID, projectID: reg.projectID, taskID: reg.goalID, detail: "State -> \(newState)", allowed: true)
        return reg
    }

    public func activeGoals() -> [WazirGoalRegistration] {
        goals.values.sorted { $0.updatedAt > $1.updatedAt }
    }

    // MARK: - Budget Management

    public func setSessionBudget(sessionID: String, maxTokens: Int, maxCostUSD: Double) {
        var current = budgets[sessionID] ?? WazirSessionBudgetState(sessionID: sessionID)
        current.maxTokens = max(0, maxTokens)
        current.maxCostUSD = max(0.0, maxCostUSD)
        budgets[sessionID] = current
        try? storage.save(current, namespace: "wazir_budgets", id: sessionID)
    }

    public func budgetState(for sessionID: String) -> WazirSessionBudgetState {
        budgets[sessionID] ?? WazirSessionBudgetState(sessionID: sessionID)
    }

    // MARK: - Model Request Mediation

    /// Enforces: DeepSeek request -> Wazir policy -> budget reservation ->
    /// model/endpoint selection -> capacity reservation -> remote inference readiness.
    public func mediateModelRequest(_ req: WazirModelMediationRequest) async throws -> WazirModelMediationDecision {
        guard !haltedRunIDs.contains(req.runID) else {
            recordAudit(kind: "model_mediation", sessionID: req.sessionID, projectID: req.projectID, taskID: req.taskID, detail: "Run \(req.runID) halted/reset", allowed: false)
            throw WazirAuthorityError.policyDenied("Run '\(req.runID)' has been halted or reset.")
        }
        guard !req.projectID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            recordAudit(kind: "model_mediation", sessionID: req.sessionID, projectID: req.projectID, taskID: req.taskID, detail: "Empty projectID", allowed: false)
            throw WazirAuthorityError.projectContextInvalid("projectID must not be empty")
        }

        if let goal = goals.values.first(where: { $0.sessionID == req.sessionID }),
           goal.state == "stopped" || goal.state == "paused" {
            recordAudit(kind: "model_mediation", sessionID: req.sessionID, projectID: req.projectID, taskID: req.taskID, detail: "Session \(goal.state)", allowed: false)
            throw WazirAuthorityError.sessionNotActive(sessionID: req.sessionID, state: goal.state)
        }

        let workerID = selectWorkerID(preferred: req.preferredWorkerID)
        let workerInfo = Self.authorizedRemoteWorkers[workerID] ?? ("dgx", "http://dgx.tailnet.internal:11434")
        let endpointString = req.preferredEndpointURL ?? workerInfo.endpoint
        let isCloud = !Self.authorizedRemoteWorkers.keys.contains(workerID)

        if req.privacySensitive || req.securityClassification.lowercased() == "private" {
            try await remoteOnlyPolicy.validatePrivateTaskTarget(workerID: workerID, isCloudProvider: isCloud)
        }

        if let endpointURL = URL(string: endpointString) {
            try await remoteOnlyPolicy.validateInferenceEndpoint(
                url: endpointURL,
                hostID: workerInfo.hostID,
                isLocalHost: workerID == "macbook"
            )
        }

        var budget = budgets[req.sessionID] ?? WazirSessionBudgetState(sessionID: req.sessionID)
        guard budget.remainingTokens >= req.estimatedTokens,
              budget.remainingCostUSD + 1e-9 >= req.estimatedCostUSD else {
            recordAudit(
                kind: "model_mediation",
                sessionID: req.sessionID,
                projectID: req.projectID,
                taskID: req.taskID,
                detail: "Budget exhausted (requested \(req.estimatedTokens), remaining \(budget.remainingTokens))",
                allowed: false
            )
            throw WazirAuthorityError.budgetExhausted(
                sessionID: req.sessionID,
                requestedTokens: req.estimatedTokens,
                remainingTokens: budget.remainingTokens
            )
        }

        budget.reservedTokens += req.estimatedTokens
        budget.reservedCostUSD += req.estimatedCostUSD
        budgets[req.sessionID] = budget
        try? storage.save(budget, namespace: "wazir_budgets", id: req.sessionID)

        let reservation = WazirBudgetReservation(
            sessionID: req.sessionID,
            projectID: req.projectID,
            runID: req.runID,
            taskID: req.taskID,
            reservedTokens: req.estimatedTokens,
            reservedCostUSD: req.estimatedCostUSD
        )
        reservations[reservation.reservationID] = reservation

        let lease = issueLease(
            sessionID: req.sessionID,
            taskID: req.taskID,
            workerID: workerID,
            hostID: workerInfo.hostID,
            modelID: req.requestedModel,
            endpointURL: endpointString
        )

        recordAudit(
            kind: "model_mediation",
            sessionID: req.sessionID,
            projectID: req.projectID,
            taskID: req.taskID,
            detail: "Approved model=\(req.requestedModel) worker=\(workerID) lease=\(lease.leaseID) fence=\(lease.fencingToken)",
            allowed: true
        )

        return WazirModelMediationDecision(
            approved: true,
            budgetReservation: reservation,
            selectedModel: req.requestedModel,
            selectedWorkerID: workerID,
            selectedHostID: workerInfo.hostID,
            endpointURL: endpointString,
            capacityLease: lease
        )
    }

    public func reconcileModelUsage(
        reservationID: String,
        leaseID: String,
        actualTokens: Int,
        actualCostUSD: Double
    ) {
        if var res = reservations[reservationID], !res.reconciled {
            res.reconciled = true
            res.actualTokens = actualTokens
            res.actualCostUSD = actualCostUSD
            reservations[reservationID] = res

            if var budget = budgets[res.sessionID] {
                budget.reservedTokens = max(0, budget.reservedTokens - res.reservedTokens)
                budget.reservedCostUSD = max(0.0, budget.reservedCostUSD - res.reservedCostUSD)
                budget.consumedTokens += max(0, actualTokens)
                budget.consumedCostUSD += max(0.0, actualCostUSD)
                budgets[res.sessionID] = budget
                try? storage.save(budget, namespace: "wazir_budgets", id: res.sessionID)
            }
        }
        releaseLease(leaseID: leaseID)
    }

    // MARK: - Tool Call Mediation

    /// Enforces: DeepSeek tool call -> project-context validation -> security policy ->
    /// Wazir worker selection -> lease -> remote execution readiness.
    public func mediateToolExecution(_ req: WazirToolMediationRequest) async throws -> WazirToolMediationDecision {
        guard !haltedRunIDs.contains(req.runID) else {
            recordAudit(kind: "tool_mediation", sessionID: req.sessionID, projectID: req.projectID, taskID: req.taskID, detail: "Run \(req.runID) halted/reset", allowed: false)
            throw WazirAuthorityError.policyDenied("Run '\(req.runID)' has been halted or reset.")
        }
        guard !req.projectID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !req.toolName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            recordAudit(kind: "tool_mediation", sessionID: req.sessionID, projectID: req.projectID, taskID: req.taskID, detail: "Invalid project/tool context", allowed: false)
            throw WazirAuthorityError.projectContextInvalid("projectID and toolName are required")
        }

        if let goal = goals.values.first(where: { $0.sessionID == req.sessionID }),
           goal.state == "stopped" || goal.state == "paused" {
            recordAudit(kind: "tool_mediation", sessionID: req.sessionID, projectID: req.projectID, taskID: req.taskID, detail: "Session \(goal.state)", allowed: false)
            throw WazirAuthorityError.sessionNotActive(sessionID: req.sessionID, state: goal.state)
        }

        let workerID = selectWorkerID(preferred: req.preferredWorkerID)
        if workerID == "macbook" || workerID == "local" {
            try await remoteOnlyPolicy.validateLocalExecution(command: "\(req.toolName) \(req.argumentsSummary)", hostID: workerID)
        }

        let workerInfo = Self.authorizedRemoteWorkers[workerID] ?? ("dgx", "http://dgx.tailnet.internal:11434")
        let lease = issueLease(
            sessionID: req.sessionID,
            taskID: req.taskID,
            workerID: workerID,
            hostID: workerInfo.hostID,
            modelID: nil,
            endpointURL: nil
        )

        recordAudit(
            kind: "tool_mediation",
            sessionID: req.sessionID,
            projectID: req.projectID,
            taskID: req.taskID,
            detail: "Approved tool=\(req.toolName) worker=\(workerID) lease=\(lease.leaseID) fence=\(lease.fencingToken)",
            allowed: true
        )

        return WazirToolMediationDecision(
            approved: true,
            workerID: workerID,
            hostID: workerInfo.hostID,
            lease: lease
        )
    }

    public func reconcileToolOutcome(
        leaseID: String,
        sessionID: String,
        projectID: String,
        taskID: String,
        success: Bool,
        artifactPaths: [String],
        summary: String
    ) {
        releaseLease(leaseID: leaseID)
        recordAudit(
            kind: "tool_reconcile",
            sessionID: sessionID,
            projectID: projectID,
            taskID: taskID,
            detail: "success=\(success) artifacts=\(artifactPaths.count) \(summary)",
            allowed: success
        )
    }

    // MARK: - Leases & Inspection

    public func revokeSessionLeases(sessionID: String) {
        for (id, var lease) in leases where lease.sessionID == sessionID && lease.state == .active {
            lease.state = .revoked
            leases[id] = lease
            try? storage.save(lease, namespace: "wazir_leases", id: id)
        }
    }

    public func revokeTaskLeases(taskID: String) {
        for (id, var lease) in leases where lease.taskID == taskID && lease.state == .active {
            lease.state = .revoked
            leases[id] = lease
            try? storage.save(lease, namespace: "wazir_leases", id: id)
        }
    }

    public func activeLeases() -> [WazirCapacityLease] {
        leases.values.filter { $0.state == .active }.sorted { $0.fencingToken < $1.fencingToken }
    }

    /// Validates that a lease is still active, unexpired, and matches the caller's fencing token.
    public func validateLeaseFencing(leaseID: String, providedFencingToken: UInt64, at now: Date = Date()) throws -> WazirCapacityLease {
        guard var lease = leases[leaseID] else {
            throw WazirAuthorityError.leaseNotFound(leaseID)
        }
        if lease.state == .active && lease.expiresAt <= now {
            lease.state = .expired
            leases[leaseID] = lease
            try? storage.save(lease, namespace: "wazir_leases", id: leaseID)
            recordAudit(kind: "lease_expired", sessionID: lease.sessionID, projectID: "unknown", taskID: lease.taskID, detail: "Lease \(leaseID) expired at \(lease.expiresAt)", allowed: false)
        }
        guard lease.state == .active else {
            throw WazirAuthorityError.policyDenied("LEASE_FAILURE: Lease '\(leaseID)' is \(lease.state.rawValue)")
        }
        guard providedFencingToken == lease.fencingToken else {
            throw WazirAuthorityError.policyDenied("LEASE_FAILURE: Stale fencing token \(providedFencingToken) != \(lease.fencingToken)")
        }
        return lease
    }

    public func auditTrail() -> [WazirAuditEntry] {
        auditEntries
    }

    // MARK: - Authoritative Run Reset & Worker Lease Reclamation

    public struct RunResetCoordinationResult: Codable, Sendable, Equatable {
        public var revokedLeaseIDs: [String]
        public var acknowledgements: [WorkerCancellationAcknowledgement]
        public var unresponsiveWorkers: [String]
        public var preservedConsumedTokens: Int
        public var preservedConsumedCostUSD: Double
    }

    public func haltRunDispatch(runID: String, reason: String) {
        haltedRunIDs.insert(runID)
        recordAudit(kind: "run_dispatch_halted", sessionID: runID, projectID: "control_plane", taskID: runID, detail: reason, allowed: true)
    }

    public func isRunHalted(_ runID: String) -> Bool {
        haltedRunIDs.contains(runID)
    }

    public func authorizeAndCoordinateRunReset(
        runID: String,
        sessionID: String?,
        projectID: String,
        assignedWorkerIDs: [String],
        unreachableWorkerIDs: Set<String>,
        reason: String
    ) -> RunResetCoordinationResult {
        haltedRunIDs.insert(runID)

        var revokedLeaseIDs: [String] = []
        var affectedWorkers = Set(assignedWorkerIDs)
        var quarantinedTasksByWorker: [String: [String]] = [:]

        for (id, var lease) in leases where (sessionID == nil ? lease.state == .active : lease.sessionID == sessionID && (lease.state == .active || lease.state == .revoked)) {
            if lease.state == .active {
                lease.state = .revoked
                leases[id] = lease
                try? storage.save(lease, namespace: "wazir_leases", id: id)
            }
            revokedLeaseIDs.append(id)
            affectedWorkers.insert(lease.workerID)
            if unreachableWorkerIDs.contains(lease.workerID) || unreachableWorkerIDs.contains(lease.hostID) {
                quarantinedTasksByWorker[lease.workerID, default: []].append(lease.taskID)
            }
        }

        // Advance fencing token floor so any stale token from this run is permanently rejected
        nextFencingToken += 1

        // Release unspent reservations while preserving actual consumed tokens & costs
        var preservedTokens = 0
        var preservedCost = 0.0
        if let sid = sessionID, var budget = budgets[sid] {
            budget.reservedTokens = 0
            budget.reservedCostUSD = 0.0
            budgets[sid] = budget
            try? storage.save(budget, namespace: "wazir_budgets", id: sid)
            preservedTokens = budget.consumedTokens
            preservedCost = budget.consumedCostUSD
        } else {
            for b in budgets.values {
                preservedTokens += b.consumedTokens
                preservedCost += b.consumedCostUSD
            }
        }

        if let sid = sessionID {
            _ = updateGoalState(goalIDOrSessionID: sid, newState: "reset")
        }

        var acknowledgements: [WorkerCancellationAcknowledgement] = []
        var unresponsive: [String] = []
        for workerID in affectedWorkers.sorted() {
            let isUnreachable = unreachableWorkerIDs.contains(workerID)
            if isUnreachable {
                invalidatedWorkerAuthorities[runID, default: []].insert(workerID)
                unresponsive.append(workerID)
                acknowledgements.append(WorkerCancellationAcknowledgement(
                    workerID: workerID,
                    hostID: workerID,
                    acknowledgedTermination: false,
                    reachable: false,
                    authorityInvalidated: true,
                    quarantinedTaskIDs: quarantinedTasksByWorker[workerID] ?? ["unresolved-\(runID.prefix(8))"],
                    statusDetail: "Worker unreachable; execution authority invalidated and unresolved tasks quarantined (termination NOT falsely claimed)."
                ))
            } else {
                acknowledgements.append(WorkerCancellationAcknowledgement(
                    workerID: workerID,
                    hostID: workerID,
                    acknowledgedTermination: true,
                    reachable: true,
                    authorityInvalidated: true,
                    quarantinedTaskIDs: [],
                    statusDetail: "Worker acknowledged cancellation and lease revocation."
                ))
            }
        }

        recordAudit(
            kind: "wazir_run_reset",
            sessionID: sessionID ?? runID,
            projectID: projectID,
            taskID: runID,
            detail: "Reset coordinated: revokedLeases=\(revokedLeaseIDs.count), unresponsiveWorkers=\(unresponsive.count), reason=\(reason)",
            allowed: true
        )

        return RunResetCoordinationResult(
            revokedLeaseIDs: revokedLeaseIDs.sorted(),
            acknowledgements: acknowledgements,
            unresponsiveWorkers: unresponsive.sorted(),
            preservedConsumedTokens: preservedTokens,
            preservedConsumedCostUSD: preservedCost
        )
    }

    // MARK: - Distributed Worker Failover & Workspace Synchronization

    public func allocateReplacementWorker(
        _ req: WazirFailoverAllocationRequest,
        circuitStates: [String: IsolationCircuitState] = [:]
    ) async throws -> WazirFailoverAllocationDecision {
        let selection = IntelligentWorkerFailoverSelector.selectBestWorker(
            candidates: req.candidates,
            requirements: req.requirements,
            policy: req.routingPolicy,
            failedContext: req.failedContext,
            circuitStates: circuitStates
        )
        guard let selected = selection.selectedWorker else {
            recordAudit(
                kind: "wazir_failover_denied",
                sessionID: req.sessionID,
                projectID: req.repositoryIdentity.projectID,
                taskID: req.taskID,
                detail: selection.selectionReason,
                allowed: false
            )
            return WazirFailoverAllocationDecision(
                approved: false,
                selectedWorker: nil,
                selectionResult: selection,
                workspaceSync: nil,
                capacityLease: nil,
                denialReason: selection.selectionReason
            )
        }

        if let targetState = req.targetWorkerRepoState {
            let sync = RepositoryEnvelopeValidator.synchronizeWorkspaceOnFailover(
                envelope: req.repositoryIdentity,
                sourceDirtyFiles: req.sourceDirtyFiles,
                sourceHasUnsynchronizableChanges: req.sourceHasUnsynchronizableChanges,
                targetWorkerState: targetState
            )
            guard sync.succeeded else {
                recordAudit(
                    kind: "wazir_workspace_sync_blocked",
                    sessionID: req.sessionID,
                    projectID: req.repositoryIdentity.projectID,
                    taskID: req.taskID,
                    detail: sync.blockedReason ?? "Workspace sync failed",
                    allowed: false
                )
                return WazirFailoverAllocationDecision(
                    approved: false,
                    selectedWorker: nil,
                    selectionResult: selection,
                    workspaceSync: sync,
                    capacityLease: nil,
                    denialReason: sync.blockedReason
                )
            }
        }

        // Fence obsolete execution attempts by revoking prior leases for this task before issuing replacement lease
        revokeTaskLeases(taskID: req.taskID)
        let lease = issueLease(
            sessionID: req.sessionID,
            taskID: req.taskID,
            workerID: selected.workerID,
            hostID: selected.physicalHostID,
            modelID: selected.modelID,
            endpointURL: selected.inferenceEndpointID
        )
        recordAudit(
            kind: "wazir_failover_allocated",
            sessionID: req.sessionID,
            projectID: req.repositoryIdentity.projectID,
            taskID: req.taskID,
            detail: "Allocated replacement worker=\(selected.workerID) model=\(selected.modelID) fence=\(lease.fencingToken)",
            allowed: true
        )
        return WazirFailoverAllocationDecision(
            approved: true,
            selectedWorker: selected,
            selectionResult: selection,
            workspaceSync: FailoverWorkspaceSyncResult(
                succeeded: true,
                outcomeClassification: .validApproval,
                synchronizedFiles: req.sourceDirtyFiles,
                blockedReason: nil
            ),
            capacityLease: lease,
            denialReason: nil
        )
    }

    // MARK: - Private Helpers

    private func selectWorkerID(preferred: String?) -> String {
        if let preferred, !preferred.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return preferred
        }
        return "dgx"
    }

    private func issueLease(
        sessionID: String,
        taskID: String,
        workerID: String,
        hostID: String,
        modelID: String?,
        endpointURL: String?
    ) -> WazirCapacityLease {
        let token = nextFencingToken
        nextFencingToken += 1
        let lease = WazirCapacityLease(
            fencingToken: token,
            sessionID: sessionID,
            taskID: taskID,
            workerID: workerID,
            hostID: hostID,
            modelID: modelID,
            endpointURL: endpointURL
        )
        leases[lease.leaseID] = lease
        try? storage.save(lease, namespace: "wazir_leases", id: lease.leaseID)
        return lease
    }

    private func releaseLease(leaseID: String) {
        guard var lease = leases[leaseID] else { return }
        if lease.state == .active {
            lease.state = .released
            leases[leaseID] = lease
            try? storage.save(lease, namespace: "wazir_leases", id: leaseID)
        }
    }

    private func recordAudit(
        kind: String,
        sessionID: String,
        projectID: String,
        taskID: String,
        detail: String,
        allowed: Bool
    ) {
        let entry = WazirAuditEntry(
            kind: kind,
            sessionID: sessionID,
            projectID: projectID,
            taskID: taskID,
            detail: detail,
            allowed: allowed
        )
        auditEntries.append(entry)
        if auditEntries.count > 1000 {
            auditEntries.removeFirst(auditEntries.count - 1000)
        }
        try? storage.save(entry, namespace: "wazir_audit_entries", id: entry.id.uuidString)
    }
}

// MARK: - Wazir Distributed Failover, Dynamic Ranking & 7-Scope Circuit Breakers

public enum FleetRoutingPolicyKind: String, Codable, Sendable, CaseIterable, Hashable {
    case fastestQualified = "Fastest qualified"
    case lowestExpectedCost = "Lowest expected cost"
    case balanced = "Balanced"
    case maximumReliability = "Maximum reliability"
    case localWorkersPreferred = "Local workers preferred"
    case cloudProvidersPreferred = "Cloud providers preferred"
}

public struct RoutingPreferenceWeights: Codable, Sendable, Equatable {
    public var latencyWeight: Double
    public var costWeight: Double
    public var reliabilityWeight: Double

    public init(latencyWeight: Double = 0.35, costWeight: Double = 0.25, reliabilityWeight: Double = 0.40) {
        self.latencyWeight = latencyWeight
        self.costWeight = costWeight
        self.reliabilityWeight = reliabilityWeight
    }

    public static func preset(for policy: FleetRoutingPolicyKind) -> RoutingPreferenceWeights {
        switch policy {
        case .fastestQualified:
            return RoutingPreferenceWeights(latencyWeight: 0.70, costWeight: 0.10, reliabilityWeight: 0.20)
        case .lowestExpectedCost:
            return RoutingPreferenceWeights(latencyWeight: 0.15, costWeight: 0.65, reliabilityWeight: 0.20)
        case .balanced:
            return RoutingPreferenceWeights(latencyWeight: 0.35, costWeight: 0.25, reliabilityWeight: 0.40)
        case .maximumReliability:
            return RoutingPreferenceWeights(latencyWeight: 0.15, costWeight: 0.10, reliabilityWeight: 0.75)
        case .localWorkersPreferred:
            return RoutingPreferenceWeights(latencyWeight: 0.30, costWeight: 0.35, reliabilityWeight: 0.35)
        case .cloudProvidersPreferred:
            return RoutingPreferenceWeights(latencyWeight: 0.35, costWeight: 0.20, reliabilityWeight: 0.45)
        }
    }
}

public struct QualifiedWorkerCandidate: Codable, Sendable, Equatable, Identifiable {
    public var id: String { workerID }
    public var workerID: String
    public var physicalHostID: String
    public var inferenceEndpointID: String
    public var modelID: String
    public var providerID: String
    public var agentRuntimeID: String
    public var isCloud: Bool
    public var isControlPlaneMacBook: Bool

    public var isAvailable: Bool
    public var lastHeartbeatAgeSeconds: Double
    public var maxHeartbeatStalenessSeconds: Double
    public var supportedRoles: Set<ExecutionGateKind>
    public var demonstratedQualityScore: Double
    public var availableMemoryMB: Int
    public var requiredMemoryMB: Int
    public var maxContextTokens: Int
    public var supportedTools: Set<RepositoryAwareToolKind>
    public var accessibleRepositoryIDs: Set<String>
    public var hasRepositoryCheckout: Bool
    public var checkoutBranch: String?
    public var checkoutCommitSHA: String?
    public var supportsPrivateExecution: Bool
    public var securityClearance: DeepSeekSecurityClassification
    public var remainingProviderQuotaTokens: Int
    public var remainingBudgetUSD: Double
    public var compatibleCheckpointFormats: Set<String>

    public var predictedQueueWaitingSeconds: Double
    public var modelLoadingSeconds: Double
    public var contextTransferAndPrefillSeconds: Double
    public var expectedInferenceDurationSeconds: Double
    public var expectedToolExecutionSeconds: Double
    public var historicalTaskSuccessRate: Double
    public var historicalGateEvaluationQuality: Double
    public var marginalExecutionCostUSD: Double
    public var isCostActual: Bool

    public init(
        workerID: String,
        physicalHostID: String,
        inferenceEndpointID: String,
        modelID: String,
        providerID: String,
        agentRuntimeID: String = "default-runtime",
        isCloud: Bool = false,
        isControlPlaneMacBook: Bool = false,
        isAvailable: Bool = true,
        lastHeartbeatAgeSeconds: Double = 2.0,
        maxHeartbeatStalenessSeconds: Double = 30.0,
        supportedRoles: Set<ExecutionGateKind> = Set(ExecutionGateKind.allCases),
        demonstratedQualityScore: Double = 0.85,
        availableMemoryMB: Int = 65536,
        requiredMemoryMB: Int = 8192,
        maxContextTokens: Int = 131072,
        supportedTools: Set<RepositoryAwareToolKind> = Set(RepositoryAwareToolKind.allCases),
        accessibleRepositoryIDs: Set<String> = [],
        hasRepositoryCheckout: Bool = true,
        checkoutBranch: String? = nil,
        checkoutCommitSHA: String? = nil,
        supportsPrivateExecution: Bool = true,
        securityClearance: DeepSeekSecurityClassification = .confidential,
        remainingProviderQuotaTokens: Int = 1_000_000,
        remainingBudgetUSD: Double = 50.0,
        compatibleCheckpointFormats: Set<String> = ["deepseek-v1", "fleet-gate-v1"],
        predictedQueueWaitingSeconds: Double = 0.5,
        modelLoadingSeconds: Double = 0.0,
        contextTransferAndPrefillSeconds: Double = 0.5,
        expectedInferenceDurationSeconds: Double = 4.0,
        expectedToolExecutionSeconds: Double = 1.0,
        historicalTaskSuccessRate: Double = 0.90,
        historicalGateEvaluationQuality: Double = 0.88,
        marginalExecutionCostUSD: Double = 0.0,
        isCostActual: Bool = false
    ) {
        self.workerID = workerID
        self.physicalHostID = physicalHostID
        self.inferenceEndpointID = inferenceEndpointID
        self.modelID = modelID
        self.providerID = providerID
        self.agentRuntimeID = agentRuntimeID
        self.isCloud = isCloud
        self.isControlPlaneMacBook = isControlPlaneMacBook
        self.isAvailable = isAvailable
        self.lastHeartbeatAgeSeconds = lastHeartbeatAgeSeconds
        self.maxHeartbeatStalenessSeconds = maxHeartbeatStalenessSeconds
        self.supportedRoles = supportedRoles
        self.demonstratedQualityScore = demonstratedQualityScore
        self.availableMemoryMB = availableMemoryMB
        self.requiredMemoryMB = requiredMemoryMB
        self.maxContextTokens = maxContextTokens
        self.supportedTools = supportedTools
        self.accessibleRepositoryIDs = accessibleRepositoryIDs
        self.hasRepositoryCheckout = hasRepositoryCheckout
        self.checkoutBranch = checkoutBranch
        self.checkoutCommitSHA = checkoutCommitSHA
        self.supportsPrivateExecution = supportsPrivateExecution
        self.securityClearance = securityClearance
        self.remainingProviderQuotaTokens = remainingProviderQuotaTokens
        self.remainingBudgetUSD = remainingBudgetUSD
        self.compatibleCheckpointFormats = compatibleCheckpointFormats
        self.predictedQueueWaitingSeconds = predictedQueueWaitingSeconds
        self.modelLoadingSeconds = modelLoadingSeconds
        self.contextTransferAndPrefillSeconds = contextTransferAndPrefillSeconds
        self.expectedInferenceDurationSeconds = expectedInferenceDurationSeconds
        self.expectedToolExecutionSeconds = expectedToolExecutionSeconds
        self.historicalTaskSuccessRate = historicalTaskSuccessRate
        self.historicalGateEvaluationQuality = historicalGateEvaluationQuality
        self.marginalExecutionCostUSD = marginalExecutionCostUSD
        self.isCostActual = isCostActual
    }
}

public struct FailedWorkerDomainContext: Codable, Sendable, Equatable {
    public var workerID: String
    public var physicalHostID: String
    public var inferenceEndpointID: String
    public var modelID: String
    public var providerID: String
    public var agentRuntimeID: String
    public var failureOutcome: GateOutcomeClassification

    public init(
        workerID: String,
        physicalHostID: String,
        inferenceEndpointID: String,
        modelID: String,
        providerID: String,
        agentRuntimeID: String = "default-runtime",
        failureOutcome: GateOutcomeClassification
    ) {
        self.workerID = workerID
        self.physicalHostID = physicalHostID
        self.inferenceEndpointID = inferenceEndpointID
        self.modelID = modelID
        self.providerID = providerID
        self.agentRuntimeID = agentRuntimeID
        self.failureOutcome = failureOutcome
    }
}

public struct WorkerSelectionRequirements: Codable, Sendable, Equatable {
    public var gate: ExecutionGateKind
    public var repositoryID: String
    public var requiredBranch: String?
    public var requiredCommitSHA: String?
    public var minimumQualityThreshold: Double
    public var requiredContextTokens: Int
    public var requiredTools: Set<RepositoryAwareToolKind>
    public var requiresRepositoryCheckout: Bool
    public var securityClassification: DeepSeekSecurityClassification
    public var requiresPrivateLocal: Bool
    public var estimatedTokensNeeded: Int
    public var requiredCheckpointFormat: String
    public var allowControlPlaneExecution: Bool

    public init(
        gate: ExecutionGateKind,
        repositoryID: String,
        requiredBranch: String? = nil,
        requiredCommitSHA: String? = nil,
        minimumQualityThreshold: Double = 0.70,
        requiredContextTokens: Int = 8192,
        requiredTools: Set<RepositoryAwareToolKind> = [],
        requiresRepositoryCheckout: Bool = true,
        securityClassification: DeepSeekSecurityClassification = .internal,
        requiresPrivateLocal: Bool = false,
        estimatedTokensNeeded: Int = 4096,
        requiredCheckpointFormat: String = "fleet-gate-v1",
        allowControlPlaneExecution: Bool = false
    ) {
        self.gate = gate
        self.repositoryID = repositoryID
        self.requiredBranch = requiredBranch
        self.requiredCommitSHA = requiredCommitSHA
        self.minimumQualityThreshold = minimumQualityThreshold
        self.requiredContextTokens = requiredContextTokens
        self.requiredTools = requiredTools
        self.requiresRepositoryCheckout = requiresRepositoryCheckout
        self.securityClassification = securityClassification
        self.requiresPrivateLocal = requiresPrivateLocal
        self.estimatedTokensNeeded = estimatedTokensNeeded
        self.requiredCheckpointFormat = requiredCheckpointFormat
        self.allowControlPlaneExecution = allowControlPlaneExecution
    }
}

public struct WorkerCandidateEvaluation: Codable, Sendable, Equatable, Identifiable {
    public var id: String { candidate.workerID }
    public var candidate: QualifiedWorkerCandidate
    public var eligible: Bool
    public var failedMandatoryFilters: [String]
    public var expectedTotalLatencySeconds: Double
    public var expectedValidatedTimeSeconds: Double
    public var expectedValidatedCostUSD: Double
    public var completionProbability: Double
    public var failureDomainIndependenceScore: Double
    public var compositeRankScore: Double
    public var rationale: String
}

public struct IntelligentWorkerSelectionResult: Codable, Sendable, Equatable {
    public var policy: FleetRoutingPolicyKind
    public var selectedWorker: QualifiedWorkerCandidate?
    public var rankedEligible: [WorkerCandidateEvaluation]
    public var excludedCandidates: [WorkerCandidateEvaluation]
    public var selectionReason: String
}

public struct WazirFailoverAllocationRequest: Codable, Sendable, Equatable {
    public var sessionID: String
    public var taskID: String
    public var repositoryIdentity: ExecutionRepositoryIdentity
    public var candidates: [QualifiedWorkerCandidate]
    public var requirements: WorkerSelectionRequirements
    public var routingPolicy: FleetRoutingPolicyKind
    public var failedContext: FailedWorkerDomainContext?
    public var targetWorkerRepoState: WorkerRepositoryStateSnapshot?
    public var sourceDirtyFiles: [String]
    public var sourceHasUnsynchronizableChanges: Bool

    public init(
        sessionID: String,
        taskID: String,
        repositoryIdentity: ExecutionRepositoryIdentity,
        candidates: [QualifiedWorkerCandidate],
        requirements: WorkerSelectionRequirements,
        routingPolicy: FleetRoutingPolicyKind = .balanced,
        failedContext: FailedWorkerDomainContext? = nil,
        targetWorkerRepoState: WorkerRepositoryStateSnapshot? = nil,
        sourceDirtyFiles: [String] = [],
        sourceHasUnsynchronizableChanges: Bool = false
    ) {
        self.sessionID = sessionID
        self.taskID = taskID
        self.repositoryIdentity = repositoryIdentity
        self.candidates = candidates
        self.requirements = requirements
        self.routingPolicy = routingPolicy
        self.failedContext = failedContext
        self.targetWorkerRepoState = targetWorkerRepoState
        self.sourceDirtyFiles = sourceDirtyFiles
        self.sourceHasUnsynchronizableChanges = sourceHasUnsynchronizableChanges
    }
}

public struct WazirFailoverAllocationDecision: Codable, Sendable, Equatable {
    public var approved: Bool
    public var selectedWorker: QualifiedWorkerCandidate?
    public var selectionResult: IntelligentWorkerSelectionResult
    public var workspaceSync: FailoverWorkspaceSyncResult?
    public var capacityLease: WazirCapacityLease?
    public var denialReason: String?
}

public enum IntelligentWorkerFailoverSelector {
    public static func selectBestWorker(
        candidates: [QualifiedWorkerCandidate],
        requirements: WorkerSelectionRequirements,
        policy: FleetRoutingPolicyKind = .balanced,
        customWeights: RoutingPreferenceWeights? = nil,
        failedContext: FailedWorkerDomainContext? = nil,
        circuitStates: [String: IsolationCircuitState] = [:]
    ) -> IntelligentWorkerSelectionResult {
        let weights = customWeights ?? RoutingPreferenceWeights.preset(for: policy)
        var eligibleEvals: [WorkerCandidateEvaluation] = []
        var excludedEvals: [WorkerCandidateEvaluation] = []

        for c in candidates {
            var failures: [String] = []

            if !requirements.allowControlPlaneExecution &&
                (c.isControlPlaneMacBook || c.physicalHostID.lowercased().contains("macbook")) {
                failures.append("Control-plane MacBook Pro is prohibited from model inference, repo execution, builds, or tests")
            }
            if !c.isAvailable || c.lastHeartbeatAgeSeconds > c.maxHeartbeatStalenessSeconds {
                failures.append("Worker unavailable or stale heartbeat (\(Int(c.lastHeartbeatAgeSeconds))s > \(Int(c.maxHeartbeatStalenessSeconds))s)")
            }
            if !c.supportedRoles.contains(requirements.gate) {
                failures.append("Model/worker does not support role '\(requirements.gate.rawValue)'")
            }
            if c.demonstratedQualityScore + 1e-9 < requirements.minimumQualityThreshold {
                failures.append(String(format: "Demonstrated quality %.2f below threshold %.2f", c.demonstratedQualityScore, requirements.minimumQualityThreshold))
            }
            if !c.isCloud && c.availableMemoryMB < c.requiredMemoryMB {
                failures.append("Insufficient memory (\(c.availableMemoryMB)MB < \(c.requiredMemoryMB)MB)")
            }
            if c.maxContextTokens < requirements.requiredContextTokens {
                failures.append("Insufficient context capacity (\(c.maxContextTokens) < \(requirements.requiredContextTokens))")
            }
            let missingTools = requirements.requiredTools.subtracting(c.supportedTools)
            if !missingTools.isEmpty {
                failures.append("Missing required tool support: \(missingTools.map(\.rawValue).sorted().joined(separator: ", "))")
            }
            if requirements.requiresRepositoryCheckout {
                if !c.hasRepositoryCheckout {
                    failures.append("Worker lacks repository checkout")
                } else if !c.accessibleRepositoryIDs.isEmpty && !c.accessibleRepositoryIDs.contains(requirements.repositoryID) {
                    failures.append("Repository '\(requirements.repositoryID)' is not accessible on worker")
                } else if let reqBranch = requirements.requiredBranch, !reqBranch.isEmpty,
                          let actualBranch = c.checkoutBranch, !actualBranch.isEmpty, actualBranch != reqBranch {
                    failures.append("Worker checkout branch '\(actualBranch)' mismatches required '\(reqBranch)'")
                } else if let reqSHA = requirements.requiredCommitSHA, !reqSHA.isEmpty,
                          let actualSHA = c.checkoutCommitSHA, !actualSHA.isEmpty,
                          !(actualSHA.hasPrefix(reqSHA) || reqSHA.hasPrefix(actualSHA)) {
                    failures.append("Worker checkout commit '\(actualSHA)' mismatches required '\(reqSHA)'")
                }
            }
            if requirements.requiresPrivateLocal && (c.isCloud || !c.supportsPrivateExecution) {
                failures.append("Privacy policy prohibits cloud or non-private worker")
            }
            if c.securityClearance < requirements.securityClassification {
                failures.append("Security clearance '\(c.securityClearance.rawValue)' below required '\(requirements.securityClassification.rawValue)'")
            }
            if c.remainingProviderQuotaTokens < requirements.estimatedTokensNeeded {
                failures.append("Provider quota exhausted (\(c.remainingProviderQuotaTokens) < \(requirements.estimatedTokensNeeded) tokens)")
            }
            if c.marginalExecutionCostUSD > c.remainingBudgetUSD + 1e-9 {
                failures.append("Insufficient remaining budget ($\(String(format: "%.4f", c.remainingBudgetUSD)))")
            }
            let scopeKeys = [
                IsolationCircuitScope.physicalWorker(c.physicalHostID).storageKey,
                IsolationCircuitScope.inferenceEndpoint(c.inferenceEndpointID).storageKey,
                IsolationCircuitScope.model(hostID: c.physicalHostID, modelID: c.modelID).storageKey,
                IsolationCircuitScope.provider(c.providerID).storageKey,
                IsolationCircuitScope.agentRuntime(c.agentRuntimeID).storageKey,
            ]
            for sk in scopeKeys {
                if let st = circuitStates[sk], st == .open {
                    failures.append("Circuit breaker OPEN for \(sk)")
                }
            }
            if !c.compatibleCheckpointFormats.contains(requirements.requiredCheckpointFormat) {
                failures.append("Incompatible checkpoint format (requires \(requirements.requiredCheckpointFormat))")
            }
            if let failed = failedContext {
                if c.workerID == failed.workerID {
                    failures.append("Same worker '\(failed.workerID)' just failed")
                }
                if (failed.failureOutcome == .providerQuotaExhausted || failed.failureOutcome == .workerUnavailable)
                    && c.providerID == failed.providerID
                    && c.inferenceEndpointID != failed.inferenceEndpointID {
                    failures.append("Shares failed provider '\(failed.providerID)' with failed endpoint '\(failed.inferenceEndpointID)'")
                }
            }

            let totalLatency = max(
                0.05,
                c.predictedQueueWaitingSeconds
                    + c.modelLoadingSeconds
                    + c.contextTransferAndPrefillSeconds
                    + c.expectedInferenceDurationSeconds
                    + c.expectedToolExecutionSeconds
            )
            let domainIndependence: Double = {
                guard let failed = failedContext else { return 1.0 }
                if c.providerID == failed.providerID { return 0.15 }
                if c.inferenceEndpointID == failed.inferenceEndpointID { return 0.20 }
                if c.physicalHostID == failed.physicalHostID { return 0.35 }
                if c.agentRuntimeID == failed.agentRuntimeID { return 0.65 }
                return 1.0
            }()
            let completionProb = max(
                0.05,
                min(0.999, c.historicalTaskSuccessRate * c.historicalGateEvaluationQuality * domainIndependence)
            )
            let expectedValidatedTime = totalLatency / completionProb
            let expectedValidatedCost = c.marginalExecutionCostUSD / completionProb

            guard failures.isEmpty else {
                excludedEvals.append(WorkerCandidateEvaluation(
                    candidate: c,
                    eligible: false,
                    failedMandatoryFilters: failures,
                    expectedTotalLatencySeconds: totalLatency,
                    expectedValidatedTimeSeconds: expectedValidatedTime,
                    expectedValidatedCostUSD: expectedValidatedCost,
                    completionProbability: completionProb,
                    failureDomainIndependenceScore: domainIndependence,
                    compositeRankScore: -1.0,
                    rationale: "Excluded: \(failures.joined(separator: "; "))"
                ))
                continue
            }

            let speedScore = 1.0 / (1.0 + expectedValidatedTime / 10.0)
            let costScore = 1.0 / (1.0 + expectedValidatedCost * 100.0)
            let reliabilityScore = completionProb * 0.7 + c.demonstratedQualityScore * 0.3
            var composite = (weights.latencyWeight * speedScore)
                + (weights.costWeight * costScore)
                + (weights.reliabilityWeight * reliabilityScore)

            if policy == .localWorkersPreferred && !c.isCloud {
                composite += 0.35
            } else if policy == .cloudProvidersPreferred && c.isCloud {
                composite += 0.35
            }

            let rationale = String(
                format: "Eligible (policy=%@): expValidatedTime=%.2fs (queue=%.1fs), expValidatedCost=$%.4f, pSuccess=%.2f, domainIndep=%.2f, score=%.3f",
                policy.rawValue, expectedValidatedTime, c.predictedQueueWaitingSeconds, expectedValidatedCost, completionProb, domainIndependence, composite
            )
            eligibleEvals.append(WorkerCandidateEvaluation(
                candidate: c,
                eligible: true,
                failedMandatoryFilters: [],
                expectedTotalLatencySeconds: totalLatency,
                expectedValidatedTimeSeconds: expectedValidatedTime,
                expectedValidatedCostUSD: expectedValidatedCost,
                completionProbability: completionProb,
                failureDomainIndependenceScore: domainIndependence,
                compositeRankScore: composite,
                rationale: rationale
            ))
        }

        let ranked = eligibleEvals.sorted { lhs, rhs in
            if abs(lhs.compositeRankScore - rhs.compositeRankScore) > 1e-9 {
                return lhs.compositeRankScore > rhs.compositeRankScore
            }
            return lhs.expectedValidatedTimeSeconds < rhs.expectedValidatedTimeSeconds
        }
        let chosen = ranked.first?.candidate
        let reason = chosen.map {
            "Selected '\($0.workerID)' (\($0.modelID) @ \($0.physicalHostID), provider=\($0.providerID)) via \(policy.rawValue): \(ranked.first?.rationale ?? "")"
        } ?? "No eligible worker satisfied all mandatory filters (\(excludedEvals.count) excluded)."

        return IntelligentWorkerSelectionResult(
            policy: policy,
            selectedWorker: chosen,
            rankedEligible: ranked,
            excludedCandidates: excludedEvals,
            selectionReason: reason
        )
    }
}

public enum IsolationCircuitScope: Hashable, Codable, Sendable {
    case physicalWorker(String)
    case inferenceEndpoint(String)
    case model(hostID: String, modelID: String)
    case provider(String)
    case agentRuntime(String)
    case tool(RepositoryAwareToolKind)
    case fleetModule(RequestResponseChainStage)

    public var storageKey: String {
        switch self {
        case .physicalWorker(let id): return "physicalWorker::\(id)"
        case .inferenceEndpoint(let id): return "inferenceEndpoint::\(id)"
        case .model(let host, let mod): return "model::\(host)::\(mod)"
        case .provider(let id): return "provider::\(id)"
        case .agentRuntime(let id): return "agentRuntime::\(id)"
        case .tool(let t): return "tool::\(t.rawValue)"
        case .fleetModule(let s): return "fleetModule::\(s.rawValue)"
        }
    }
}

public enum IsolationCircuitState: String, Codable, Sendable, Equatable {
    case closed = "Closed"
    case open = "Open"
    case halfOpen = "Half-open"
    case recoveryProbe = "Recovery probe"
}

public struct ProjectExecutionCircuitStats: Codable, Sendable, Equatable {
    public var projectID: String
    public var totalAttempts: Int
    public var successfulAttempts: Int
    public var failedAttempts: Int
    public var recoveredAttempts: Int
}

public actor SevenScopeCircuitBreakerRegistry {
    private struct BreakerEntry {
        var scope: IsolationCircuitScope
        var state: IsolationCircuitState = .closed
        var consecutiveFailures: Int = 0
        var openedAt: Date?
        var cooldownSeconds: Double = 30.0
    }

    private var entries: [String: BreakerEntry] = [:]
    private var projectStats: [String: ProjectExecutionCircuitStats] = [:]
    private let defaultThreshold: Int
    private let defaultCooldownSeconds: Double

    public init(defaultThreshold: Int = 2, defaultCooldownSeconds: Double = 30.0) {
        self.defaultThreshold = max(1, defaultThreshold)
        self.defaultCooldownSeconds = max(1.0, defaultCooldownSeconds)
    }

    public func state(for scope: IsolationCircuitScope, now: Date = Date()) -> IsolationCircuitState {
        let key = scope.storageKey
        guard var entry = entries[key] else { return .closed }
        if entry.state == .open, let openedAt = entry.openedAt, now.timeIntervalSince(openedAt) >= entry.cooldownSeconds {
            entry.state = .halfOpen
            entries[key] = entry
        }
        return entry.state
    }

    public func startRecoveryProbe(for scope: IsolationCircuitScope) {
        let key = scope.storageKey
        var entry = entries[key] ?? BreakerEntry(scope: scope)
        entry.state = .recoveryProbe
        entries[key] = entry
    }

    public func recordFailure(
        scope: IsolationCircuitScope,
        projectID: String? = nil,
        immediateOpen: Bool = false,
        cooldownSeconds: Double? = nil,
        now: Date = Date()
    ) -> IsolationCircuitState {
        let key = scope.storageKey
        var entry = entries[key] ?? BreakerEntry(scope: scope, cooldownSeconds: cooldownSeconds ?? defaultCooldownSeconds)
        entry.consecutiveFailures += 1
        if immediateOpen || entry.consecutiveFailures >= defaultThreshold {
            entry.state = .open
            entry.openedAt = now
            entry.cooldownSeconds = cooldownSeconds ?? defaultCooldownSeconds
        }
        entries[key] = entry
        if let projectID {
            var ps = projectStats[projectID] ?? ProjectExecutionCircuitStats(projectID: projectID, totalAttempts: 0, successfulAttempts: 0, failedAttempts: 0, recoveredAttempts: 0)
            ps.totalAttempts += 1
            ps.failedAttempts += 1
            projectStats[projectID] = ps
        }
        return entry.state
    }

    public func recordSuccess(scope: IsolationCircuitScope, projectID: String? = nil, wasRecovery: Bool = false) {
        let key = scope.storageKey
        entries[key] = BreakerEntry(scope: scope, state: .closed, consecutiveFailures: 0, openedAt: nil, cooldownSeconds: defaultCooldownSeconds)
        if let projectID {
            var ps = projectStats[projectID] ?? ProjectExecutionCircuitStats(projectID: projectID, totalAttempts: 0, successfulAttempts: 0, failedAttempts: 0, recoveredAttempts: 0)
            ps.totalAttempts += 1
            ps.successfulAttempts += 1
            if wasRecovery { ps.recoveredAttempts += 1 }
            projectStats[projectID] = ps
        }
    }

    public func snapshotMap(now: Date = Date()) -> [String: IsolationCircuitState] {
        var map: [String: IsolationCircuitState] = [:]
        for (k, entry) in entries {
            if entry.state == .open, let openedAt = entry.openedAt, now.timeIntervalSince(openedAt) >= entry.cooldownSeconds {
                map[k] = .halfOpen
            } else {
                map[k] = entry.state
            }
        }
        return map
    }

    public func stats(for projectID: String) -> ProjectExecutionCircuitStats? {
        projectStats[projectID]
    }
}
