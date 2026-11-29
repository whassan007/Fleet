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
