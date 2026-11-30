import Foundation

// MARK: - 1. Separated Budget Dimensions & Governance Enums

/// Twelve independently governed budget dimensions across Fleet, Wazir, and DeepSeek.
/// An internal retry, model failure, or critic rejection must never silently consume
/// a user-requested orchestration loop, while all actual resource consumption is accounted for.
public enum BudgetDimension: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case userOrchestrationLoops = "user_orchestration_loops"
    case internalReasoningIterations = "internal_reasoning_iterations"
    case qualityImprovementIterations = "quality_improvement_iterations"
    case recoveryRetries = "recovery_retries"
    case workerFailover = "worker_failover"
    case inputOutputTokens = "input_output_tokens"
    case contextWindows = "context_windows"
    case wallClockExecutionTime = "wall_clock_execution_time"
    case financialExpenditure = "financial_expenditure"
    case gpuComputeUtilization = "gpu_compute_utilization"
    case concurrentAgents = "concurrent_agents"
    case toolExecution = "tool_execution"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .userOrchestrationLoops: "User Orchestration Loops"
        case .internalReasoningIterations: "Internal Reasoning Iterations"
        case .qualityImprovementIterations: "Quality Improvement Iterations"
        case .recoveryRetries: "Recovery Retries"
        case .workerFailover: "Worker Failover"
        case .inputOutputTokens: "Input & Output Tokens"
        case .contextWindows: "Context Windows"
        case .wallClockExecutionTime: "Wall-Clock Execution Time"
        case .financialExpenditure: "Financial Expenditure"
        case .gpuComputeUtilization: "GPU & Compute Utilization"
        case .concurrentAgents: "Concurrent Agents"
        case .toolExecution: "Tool Execution"
        }
    }

    public var unit: String {
        switch self {
        case .userOrchestrationLoops: "loops"
        case .internalReasoningIterations, .qualityImprovementIterations: "iterations"
        case .recoveryRetries: "retries"
        case .workerFailover: "failovers"
        case .inputOutputTokens, .contextWindows: "tokens"
        case .wallClockExecutionTime: "seconds"
        case .financialExpenditure: "USD"
        case .gpuComputeUtilization: "%"
        case .concurrentAgents: "agents"
        case .toolExecution: "calls"
        }
    }

    /// Only internal reasoning and quality improvement iterations may run in no-preset-ceiling mode;
    /// physical resources, time, tokens, and financial expenditure always require finite hard ceilings.
    public var supportsUnrestrictedIterationCeiling: Bool {
        self == .internalReasoningIterations || self == .qualityImprovementIterations
    }

    public var isIntegerQuantity: Bool {
        switch self {
        case .financialExpenditure, .wallClockExecutionTime, .gpuComputeUtilization:
            return false
        default:
            return true
        }
    }

    public func format(_ value: Double, isUnrestricted: Bool = false) -> String {
        if isUnrestricted || value.isInfinite { return "Unrestricted" }
        switch self {
        case .financialExpenditure:
            return String(format: "$%.4f", value)
        case .wallClockExecutionTime:
            if value >= 60 {
                return String(format: "%.1fm", value / 60.0)
            }
            return String(format: "%.0fs", value)
        case .gpuComputeUtilization:
            return String(format: "%.0f%%", value)
        case .inputOutputTokens, .contextWindows:
            if value >= 1000 {
                return String(format: "%.1fk", value / 1000.0)
            }
            return "\(Int(value.rounded()))"
        default:
            return "\(Int(value.rounded()))"
        }
    }
}

public enum BudgetGovernanceScope: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case global
    case project
    case run
    case loop
    case stage
    case agent

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .global: "Global"
        case .project: "Project"
        case .run: "Run"
        case .loop: "Loop"
        case .stage: "Stage"
        case .agent: "Agent"
        }
    }

    /// Ancestor order from narrowest to broadest for atomic hierarchical checks.
    public var ancestorChain: [BudgetGovernanceScope] {
        switch self {
        case .agent: [.agent, .stage, .loop, .run, .project, .global]
        case .stage: [.stage, .loop, .run, .project, .global]
        case .loop: [.loop, .run, .project, .global]
        case .run: [.run, .project, .global]
        case .project: [.project, .global]
        case .global: [.global]
        }
    }
}

public enum BudgetConfigurationProvenance: String, Codable, Sendable, CaseIterable, Hashable {
    case userExplicit = "user_explicit"
    case wazirAdaptive = "wazir_adaptive"
    case projectPolicy = "project_policy"
    case globalPolicy = "global_policy"
    case learnedHistorical = "learned_historical"
    case providerReported = "provider_reported"
    case systemDefault = "system_default"
    case unmeasured = "unmeasured"

    public var displayName: String {
        switch self {
        case .userExplicit: "User Explicit"
        case .wazirAdaptive: "Wazir Adaptive"
        case .projectPolicy: "Project Policy"
        case .globalPolicy: "Global Policy"
        case .learnedHistorical: "Learned Historical"
        case .providerReported: "Provider Reported"
        case .systemDefault: "Compiled Default"
        case .unmeasured: "Not Measured"
        }
    }
}

public enum BudgetLimitKind: String, Codable, Sendable, CaseIterable, Hashable {
    case hard
    case soft

    public var displayName: String { rawValue.uppercased() }
}

public enum BudgetAuthorityLayer: String, Codable, Sendable, CaseIterable, Hashable {
    case wazir = "Wazir"
    case userOperator = "UserOperator"
    case deepseekRuntime = "DeepSeekRuntime"
    case fleetPolicy = "FleetPolicy"
    case workerDenied = "WorkerUnauthorized"
}

public enum BudgetAllocationMode: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case adaptive = "adaptive"
    case manual = "manual"
    case noPresetIterationCeiling = "no_preset_iteration_ceiling"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .adaptive: "Adaptive (Wazir)"
        case .manual: "Manual"
        case .noPresetIterationCeiling: "No Preset Iteration Ceiling"
        }
    }
}

public enum BudgetGovernanceTerminalDisposition: String, Codable, Sendable, CaseIterable, Equatable {
    case running = "RUNNING"
    case completedVerified = "COMPLETED_VERIFIED"
    case pausedBudgetExhausted = "PAUSED_BUDGET_EXHAUSTED"
    case stoppedBudgetExhausted = "STOPPED_BUDGET_EXHAUSTED"
    case failedExecution = "FAILED_EXECUTION"

    public var isExhausted: Bool {
        self == .pausedBudgetExhausted || self == .stoppedBudgetExhausted
    }
}

public enum BudgetGovernanceError: Error, Codable, Sendable, Equatable, CustomStringConvertible {
    case entryNotFound(budgetID: String)
    case budgetExceeded(dimension: BudgetDimension, scope: BudgetGovernanceScope, scopeID: String, requested: Double, remaining: Double, limitKind: BudgetLimitKind)
    case unauthorizedEscalation(authority: BudgetAuthorityLayer, reason: String)
    case hardCeilingExceeded(dimension: BudgetDimension, requested: Double, hardCeiling: Double)
    case unrestrictedNotAllowedForDimension(dimension: BudgetDimension)
    case invalidAllocation(reason: String)
    case checkpointNotFound(runID: String, checkpointID: String)
    case learningCannotModifyHardLimit(dimension: BudgetDimension)

    public var description: String {
        switch self {
        case .entryNotFound(let id):
            return "Budget ledger entry '\(id)' not found."
        case .budgetExceeded(let dim, let scope, let scopeID, let req, let rem, let kind):
            return "Budget exceeded [\(kind.displayName)] on \(dim.displayName) (\(scope.displayName): \(scopeID)): requested \(dim.format(req)), remaining \(dim.format(rem))."
        case .unauthorizedEscalation(let auth, let reason):
            return "Unauthorized budget escalation by \(auth.rawValue): \(reason)"
        case .hardCeilingExceeded(let dim, let req, let ceiling):
            return "Hard ceiling exceeded for \(dim.displayName): requested \(dim.format(req)) > hard ceiling \(dim.format(ceiling))."
        case .unrestrictedNotAllowedForDimension(let dim):
            return "Unrestricted ceiling is prohibited for \(dim.displayName); financial and physical resources must remain bounded."
        case .invalidAllocation(let reason):
            return "Invalid budget allocation: \(reason)"
        case .checkpointNotFound(let runID, let cpID):
            return "Budget ledger checkpoint '\(cpID)' not found for run '\(runID)'."
        case .learningCannotModifyHardLimit(let dim):
            return "Learning Center is prohibited from modifying hard policy limits on \(dim.displayName)."
        }
    }
}

// MARK: - 2. Ledger Models & Modification History

public struct BudgetScopeContext: Codable, Sendable, Equatable, Hashable {
    public var projectID: String
    public var runID: String?
    public var loopID: String?
    public var stageID: String?
    public var agentID: String?

    public init(
        projectID: String,
        runID: String? = nil,
        loopID: String? = nil,
        stageID: String? = nil,
        agentID: String? = nil
    ) {
        self.projectID = projectID
        self.runID = runID
        self.loopID = loopID
        self.stageID = stageID
        self.agentID = agentID
    }

    public func identifier(for scope: BudgetGovernanceScope) -> String? {
        switch scope {
        case .global: return "global"
        case .project: return projectID.isEmpty ? nil : projectID
        case .run: return runID
        case .loop: return loopID
        case .stage: return stageID
        case .agent: return agentID
        }
    }

    public func budgetID(scope: BudgetGovernanceScope, dimension: BudgetDimension) -> String? {
        guard let scopeID = identifier(for: scope) else { return nil }
        switch scope {
        case .global:
            return "global::\(dimension.rawValue)"
        case .project:
            return "project:\(scopeID)::\(dimension.rawValue)"
        case .run:
            return "run:\(projectID):\(scopeID)::\(dimension.rawValue)"
        case .loop:
            return "loop:\(projectID):\(runID ?? "-"):\(scopeID)::\(dimension.rawValue)"
        case .stage:
            return "stage:\(projectID):\(runID ?? "-"):\(loopID ?? "-"):\(scopeID)::\(dimension.rawValue)"
        case .agent:
            return "agent:\(projectID):\(runID ?? "-"):\(loopID ?? "-"):\(stageID ?? "-"):\(scopeID)::\(dimension.rawValue)"
        }
    }
}

public struct BudgetModificationRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var timestampUTC: String
    public var authority: BudgetAuthorityLayer
    public var action: String
    public var previousAllocation: Double
    public var newAllocation: Double
    public var delta: Double
    public var reason: String

    public init(
        id: String = UUID().uuidString,
        timestampUTC: String = ExactTimestampFormatter.utcISO8601(),
        authority: BudgetAuthorityLayer,
        action: String,
        previousAllocation: Double,
        newAllocation: Double,
        reason: String
    ) {
        self.id = id
        self.timestampUTC = timestampUTC
        self.authority = authority
        self.action = action
        self.previousAllocation = previousAllocation
        self.newAllocation = newAllocation
        self.delta = newAllocation - previousAllocation
        self.reason = reason
    }
}

public struct BudgetLedgerEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { budgetID }
    public var budgetID: String
    public var scope: BudgetGovernanceScope
    public var dimension: BudgetDimension
    public var originalAllocation: Double
    public var currentAuthorizedAllocation: Double
    public var reservedResources: Double
    public var actualConsumption: Double
    public var isUnrestrictedIterationCeiling: Bool
    public var configurationProvenance: BudgetConfigurationProvenance
    public var limitKind: BudgetLimitKind
    public var hardCeiling: Double
    public var modificationHistory: [BudgetModificationRecord]
    public var responsibleAuthority: BudgetAuthorityLayer
    public var projectID: String
    public var runID: String?
    public var loopID: String?
    public var stageID: String?
    public var agentID: String?
    public var isMeasured: Bool
    public var updatedAtUTC: String

    public var remainingAllocation: Double {
        if isUnrestrictedIterationCeiling && dimension.supportsUnrestrictedIterationCeiling {
            return .infinity
        }
        return max(0.0, currentAuthorizedAllocation - actualConsumption - reservedResources)
    }

    public var utilizationFraction: Double {
        if isUnrestrictedIterationCeiling && dimension.supportsUnrestrictedIterationCeiling {
            return 0.0
        }
        guard currentAuthorizedAllocation > 0 else { return 0.0 }
        return min(1.0, (actualConsumption + reservedResources) / currentAuthorizedAllocation)
    }

    public var isNearExhaustionWarning: Bool {
        !(isUnrestrictedIterationCeiling && dimension.supportsUnrestrictedIterationCeiling)
            && currentAuthorizedAllocation > 0
            && utilizationFraction >= 0.80
    }

    public var isExhausted: Bool {
        !(isUnrestrictedIterationCeiling && dimension.supportsUnrestrictedIterationCeiling)
            && remainingAllocation <= 1e-9
    }

    public init(
        budgetID: String,
        scope: BudgetGovernanceScope,
        dimension: BudgetDimension,
        originalAllocation: Double,
        currentAuthorizedAllocation: Double? = nil,
        reservedResources: Double = 0.0,
        actualConsumption: Double = 0.0,
        isUnrestrictedIterationCeiling: Bool = false,
        configurationProvenance: BudgetConfigurationProvenance,
        limitKind: BudgetLimitKind,
        hardCeiling: Double? = nil,
        modificationHistory: [BudgetModificationRecord] = [],
        responsibleAuthority: BudgetAuthorityLayer,
        projectID: String,
        runID: String? = nil,
        loopID: String? = nil,
        stageID: String? = nil,
        agentID: String? = nil,
        isMeasured: Bool = true,
        updatedAtUTC: String = ExactTimestampFormatter.utcISO8601()
    ) {
        self.budgetID = budgetID
        self.scope = scope
        self.dimension = dimension
        let orig = max(0.0, originalAllocation)
        let curr = max(0.0, currentAuthorizedAllocation ?? orig)
        self.originalAllocation = orig
        self.currentAuthorizedAllocation = curr
        self.reservedResources = max(0.0, reservedResources)
        self.actualConsumption = max(0.0, actualConsumption)
        self.isUnrestrictedIterationCeiling = isUnrestrictedIterationCeiling && dimension.supportsUnrestrictedIterationCeiling
        self.configurationProvenance = configurationProvenance
        self.limitKind = limitKind
        self.hardCeiling = max(curr, hardCeiling ?? curr)
        self.modificationHistory = modificationHistory
        self.responsibleAuthority = responsibleAuthority
        self.projectID = projectID
        self.runID = runID
        self.loopID = loopID
        self.stageID = stageID
        self.agentID = agentID
        self.isMeasured = isMeasured
        self.updatedAtUTC = updatedAtUTC
    }
}

public struct BudgetReservationReceipt: Codable, Sendable, Equatable, Identifiable {
    public var id: String { reservationID }
    public var reservationID: String
    public var idempotencyKey: String
    public var dimension: BudgetDimension
    public var scopeContext: BudgetScopeContext
    public var affectedBudgetIDs: [String]
    public var reservedAmount: Double
    public var settledAmount: Double?
    public var releasedAmount: Double?
    public var settled: Bool
    public var createdAtUTC: String
    public var settledAtUTC: String?
}

public struct AuthoritativeRunBudgetSnapshot: Codable, Sendable, Equatable {
    public var runID: String
    public var projectID: String
    public var allocationMode: BudgetAllocationMode
    public var terminalDisposition: BudgetGovernanceTerminalDisposition
    public var entries: [BudgetLedgerEntry]
    public var capturedAtUTC: String
    public var estimatedRemainingCostUSD: Double?
    public var estimatedRemainingSeconds: Double?
    public var warnings: [String]

    public func entry(dimension: BudgetDimension, scope: BudgetGovernanceScope = .run) -> BudgetLedgerEntry? {
        entries.first { $0.dimension == dimension && $0.scope == scope }
    }

    public var userLoopsUsed: Int {
        Int((entry(dimension: .userOrchestrationLoops)?.actualConsumption ?? 0).rounded())
    }

    public var userLoopsAuthorized: Int {
        Int((entry(dimension: .userOrchestrationLoops)?.currentAuthorizedAllocation ?? 0).rounded())
    }

    public var internalIterationsUsed: Int {
        Int((entry(dimension: .internalReasoningIterations)?.actualConsumption ?? 0).rounded())
    }

    public var internalIterationsAuthorized: Int {
        let e = entry(dimension: .internalReasoningIterations)
        if e?.isUnrestrictedIterationCeiling == true { return Int.max }
        return Int((e?.currentAuthorizedAllocation ?? 0).rounded())
    }

    public var qualityIterationsUsed: Int {
        Int((entry(dimension: .qualityImprovementIterations)?.actualConsumption ?? 0).rounded())
    }

    public var recoveryRetriesUsed: Int {
        Int((entry(dimension: .recoveryRetries)?.actualConsumption ?? 0).rounded())
    }

    public var workerFailoversUsed: Int {
        Int((entry(dimension: .workerFailover)?.actualConsumption ?? 0).rounded())
    }

    public var totalTokensConsumed: Int {
        Int((entry(dimension: .inputOutputTokens)?.actualConsumption ?? 0).rounded())
    }

    public var totalTokensAuthorized: Int {
        Int((entry(dimension: .inputOutputTokens)?.currentAuthorizedAllocation ?? 0).rounded())
    }

    public var summaryLine: String {
        let loops = "loops \(userLoopsUsed)/\(userLoopsAuthorized)"
        let internalLabel = (entry(dimension: .internalReasoningIterations)?.isUnrestrictedIterationCeiling == true)
            ? "internal \(internalIterationsUsed)/unrestricted"
            : "internal \(internalIterationsUsed)/\(internalIterationsAuthorized)"
        let tok = "tokens \(totalTokensConsumed)/\(totalTokensAuthorized)"
        let retries = "retries \(recoveryRetriesUsed) · failovers \(workerFailoversUsed)"
        return "\(loops) · \(internalLabel) · \(tok) · \(retries)"
    }
}

public struct BudgetLedgerCheckpointSnapshot: Codable, Sendable, Equatable {
    public var checkpointID: String
    public var runID: String
    public var projectID: String
    public var entries: [BudgetLedgerEntry]
    public var reservations: [String: BudgetReservationReceipt]
    public var settledIdempotencyKeys: Set<String>
    public var savedAtUTC: String
}

private struct AuthoritativeBudgetLedgerPersistedState: Codable, Sendable {
    var entries: [String: BudgetLedgerEntry]
    var reservations: [String: BudgetReservationReceipt]
    var settledIdempotencyKeys: Set<String>
    var checkpoints: [String: BudgetLedgerCheckpointSnapshot]
    var allocationModesByRun: [String: BudgetAllocationMode]
    var dispositionsByRun: [String: BudgetGovernanceTerminalDisposition]
}

// MARK: - 3. Authoritative Budget Ledger Actor

/// Wazir's persisted, thread-safe, auditable budget ledger across all 12 separated dimensions
/// and 6 hierarchical scopes (global, project, run, loop, stage, agent).
public actor AuthoritativeBudgetLedger {
    public static let storageNamespace = "wazir_authoritative_budget_ledger"
    private static let stateID = "authoritative_ledger_v1"

    private let storage: FleetStorage
    private var entries: [String: BudgetLedgerEntry] = [:]
    private var reservations: [String: BudgetReservationReceipt] = [:]
    private var settledIdempotencyKeys: Set<String> = []
    private var checkpoints: [String: BudgetLedgerCheckpointSnapshot] = [:]
    private var allocationModesByRun: [String: BudgetAllocationMode] = [:]
    private var dispositionsByRun: [String: BudgetGovernanceTerminalDisposition] = [:]

    public init(storage: FleetStorage = FleetStorage.inMemoryOrFallback()) {
        self.storage = storage
        if let loaded = try? storage.load(
            AuthoritativeBudgetLedgerPersistedState.self,
            namespace: Self.storageNamespace,
            id: Self.stateID
        ) {
            self.entries = loaded.entries
            self.reservations = loaded.reservations
            self.settledIdempotencyKeys = loaded.settledIdempotencyKeys
            self.checkpoints = loaded.checkpoints
            self.allocationModesByRun = loaded.allocationModesByRun
            self.dispositionsByRun = loaded.dispositionsByRun
        }
    }

    // MARK: Registration & Envelope Management

    public func registerAllocation(
        scope: BudgetGovernanceScope,
        scopeContext: BudgetScopeContext,
        dimension: BudgetDimension,
        allocation: Double,
        hardCeiling: Double? = nil,
        limitKind: BudgetLimitKind,
        provenance: BudgetConfigurationProvenance,
        authority: BudgetAuthorityLayer,
        isUnrestrictedIterationCeiling: Bool = false,
        isMeasured: Bool = true,
        reason: String = "Initial allocation"
    ) throws -> BudgetLedgerEntry {
        guard authority == .wazir || authority == .userOperator || authority == .fleetPolicy else {
            throw BudgetGovernanceError.unauthorizedEscalation(
                authority: authority,
                reason: "Only Wazir, UserOperator, or FleetPolicy may register allocations."
            )
        }
        if isUnrestrictedIterationCeiling && !dimension.supportsUnrestrictedIterationCeiling {
            throw BudgetGovernanceError.unrestrictedNotAllowedForDimension(dimension: dimension)
        }
        guard let budgetID = scopeContext.budgetID(scope: scope, dimension: dimension) else {
            throw BudgetGovernanceError.invalidAllocation(reason: "Missing scope identifier for \(scope.rawValue).")
        }
        guard allocation.isFinite && allocation >= 0 else {
            throw BudgetGovernanceError.invalidAllocation(reason: "Allocation must be finite and non-negative.")
        }

        let mod = BudgetModificationRecord(
            authority: authority,
            action: "initial_allocation",
            previousAllocation: 0,
            newAllocation: allocation,
            reason: reason
        )
        let entry = BudgetLedgerEntry(
            budgetID: budgetID,
            scope: scope,
            dimension: dimension,
            originalAllocation: allocation,
            currentAuthorizedAllocation: allocation,
            isUnrestrictedIterationCeiling: isUnrestrictedIterationCeiling,
            configurationProvenance: provenance,
            limitKind: limitKind,
            hardCeiling: hardCeiling ?? allocation,
            modificationHistory: [mod],
            responsibleAuthority: authority,
            projectID: scopeContext.projectID,
            runID: scopeContext.runID,
            loopID: scopeContext.loopID,
            stageID: scopeContext.stageID,
            agentID: scopeContext.agentID,
            isMeasured: isMeasured
        )
        entries[budgetID] = entry
        try persist()
        return entry
    }

    public func registerRunEnvelope(_ envelope: AuthorizedRunBudgetEnvelope) throws {
        allocationModesByRun[envelope.runID] = envelope.allocationMode
        dispositionsByRun[envelope.runID] = .running
        for entry in envelope.entries {
            entries[entry.budgetID] = entry
        }
        try persist()
    }

    public func setTerminalDisposition(runID: String, disposition: BudgetGovernanceTerminalDisposition) throws {
        dispositionsByRun[runID] = disposition
        try persist()
    }

    public func entry(budgetID: String) -> BudgetLedgerEntry? {
        entries[budgetID]
    }

    public func entries(
        projectID: String? = nil,
        runID: String? = nil,
        scope: BudgetGovernanceScope? = nil
    ) -> [BudgetLedgerEntry] {
        entries.values.filter { e in
            if let projectID, e.projectID != projectID && e.scope != .global { return false }
            if let runID, e.runID != runID { return false }
            if let scope, e.scope != scope { return false }
            return true
        }
        .sorted { lhs, rhs in
            if lhs.scope != rhs.scope { return lhs.scope.rawValue < rhs.scope.rawValue }
            return lhs.dimension.rawValue < rhs.dimension.rawValue
        }
    }

    public func runSnapshot(
        runID: String,
        projectID: String = "",
        estimatedRemainingCostUSD: Double? = nil,
        estimatedRemainingSeconds: Double? = nil
    ) -> AuthoritativeRunBudgetSnapshot {
        let runEntries = entries(projectID: projectID.isEmpty ? nil : projectID, runID: runID)
        let warnings = runEntries.compactMap { e -> String? in
            if e.isExhausted {
                return "\(e.dimension.displayName) exhausted (\(e.dimension.format(e.actualConsumption))/\(e.dimension.format(e.currentAuthorizedAllocation, isUnrestricted: e.isUnrestrictedIterationCeiling)))"
            }
            if e.isNearExhaustionWarning {
                return "\(e.dimension.displayName) at \(Int((e.utilizationFraction * 100).rounded()))%"
            }
            return nil
        }
        return AuthoritativeRunBudgetSnapshot(
            runID: runID,
            projectID: projectID.isEmpty ? (runEntries.first?.projectID ?? "unknown") : projectID,
            allocationMode: allocationModesByRun[runID] ?? .adaptive,
            terminalDisposition: dispositionsByRun[runID] ?? .running,
            entries: runEntries,
            capturedAtUTC: ExactTimestampFormatter.utcISO8601(),
            estimatedRemainingCostUSD: estimatedRemainingCostUSD,
            estimatedRemainingSeconds: estimatedRemainingSeconds,
            warnings: warnings
        )
    }

    // MARK: Atomic Reservation & Idempotent Accounting

    public func reserve(
        dimension: BudgetDimension,
        scope: BudgetGovernanceScope,
        scopeContext: BudgetScopeContext,
        amount: Double,
        idempotencyKey: String
    ) throws -> BudgetReservationReceipt {
        if let existing = reservations.values.first(where: { $0.idempotencyKey == idempotencyKey }) {
            return existing
        }
        let requested = max(0.0, amount)
        var targetIDs: [String] = []
        for ancestor in scope.ancestorChain {
            if let bid = scopeContext.budgetID(scope: ancestor, dimension: dimension),
               let entry = entries[bid] {
                if !(entry.isUnrestrictedIterationCeiling && dimension.supportsUnrestrictedIterationCeiling) {
                    if requested > entry.remainingAllocation + 1e-9 {
                        throw BudgetGovernanceError.budgetExceeded(
                            dimension: dimension,
                            scope: ancestor,
                            scopeID: scopeContext.identifier(for: ancestor) ?? "unknown",
                            requested: requested,
                            remaining: entry.remainingAllocation,
                            limitKind: entry.limitKind
                        )
                    }
                }
                targetIDs.append(bid)
            }
        }

        let nowUTC = ExactTimestampFormatter.utcISO8601()
        for bid in targetIDs {
            if var e = entries[bid] {
                e.reservedResources += requested
                e.updatedAtUTC = nowUTC
                entries[bid] = e
            }
        }

        let receipt = BudgetReservationReceipt(
            reservationID: UUID().uuidString,
            idempotencyKey: idempotencyKey,
            dimension: dimension,
            scopeContext: scopeContext,
            affectedBudgetIDs: targetIDs,
            reservedAmount: requested,
            settledAmount: nil,
            releasedAmount: nil,
            settled: false,
            createdAtUTC: nowUTC,
            settledAtUTC: nil
        )
        reservations[receipt.reservationID] = receipt
        try persist()
        return receipt
    }

    @discardableResult
    public func settleReservation(
        reservationID: String,
        actualAmount: Double,
        isMeasured: Bool = true
    ) throws -> BudgetReservationReceipt {
        guard var receipt = reservations[reservationID] else {
            throw BudgetGovernanceError.entryNotFound(budgetID: reservationID)
        }
        if receipt.settled {
            return receipt
        }
        let actual = max(0.0, actualAmount)
        let released = max(0.0, receipt.reservedAmount - actual)
        let nowUTC = ExactTimestampFormatter.utcISO8601()

        for bid in receipt.affectedBudgetIDs {
            if var e = entries[bid] {
                e.reservedResources = max(0.0, e.reservedResources - receipt.reservedAmount)
                e.actualConsumption += actual
                e.isMeasured = e.isMeasured && isMeasured
                e.updatedAtUTC = nowUTC
                entries[bid] = e
            }
        }

        receipt.settled = true
        receipt.settledAmount = actual
        receipt.releasedAmount = released
        receipt.settledAtUTC = nowUTC
        reservations[reservationID] = receipt
        settledIdempotencyKeys.insert(receipt.idempotencyKey)
        try persist()
        return receipt
    }

    /// Idempotent direct consumption accounting (e.g., for completed loops, retries, tokens, tool calls).
    /// Enforces hard limits and never double-counts identical `idempotencyKey`.
    public func consume(
        dimension: BudgetDimension,
        scope: BudgetGovernanceScope,
        scopeContext: BudgetScopeContext,
        amount: Double,
        idempotencyKey: String,
        isMeasured: Bool = true,
        enforceLimit: Bool = true
    ) throws {
        if settledIdempotencyKeys.contains(idempotencyKey) {
            return
        }
        let delta = max(0.0, amount)
        var targetIDs: [String] = []
        for ancestor in scope.ancestorChain {
            if let bid = scopeContext.budgetID(scope: ancestor, dimension: dimension),
               let entry = entries[bid] {
                if enforceLimit && !(entry.isUnrestrictedIterationCeiling && dimension.supportsUnrestrictedIterationCeiling) {
                    if delta > entry.remainingAllocation + 1e-9 {
                        throw BudgetGovernanceError.budgetExceeded(
                            dimension: dimension,
                            scope: ancestor,
                            scopeID: scopeContext.identifier(for: ancestor) ?? "unknown",
                            requested: delta,
                            remaining: entry.remainingAllocation,
                            limitKind: entry.limitKind
                        )
                    }
                }
                targetIDs.append(bid)
            }
        }
        let nowUTC = ExactTimestampFormatter.utcISO8601()
        for bid in targetIDs {
            if var e = entries[bid] {
                e.actualConsumption += delta
                e.isMeasured = e.isMeasured && isMeasured
                e.updatedAtUTC = nowUTC
                entries[bid] = e
            }
        }
        settledIdempotencyKeys.insert(idempotencyKey)
        try persist()
    }

    /// Records internal retry, failover, or quality iteration WITHOUT consuming a user orchestration loop.
    public func recordInternalEvent(
        dimension: BudgetDimension,
        scopeContext: BudgetScopeContext,
        count: Double = 1.0,
        tokens: Int = 0,
        wallClockSeconds: Double = 0.0,
        costUSD: Double = 0.0,
        costMeasured: Bool = false,
        idempotencyKey: String
    ) throws {
        precondition(dimension != .userOrchestrationLoops, "Use consume(.userOrchestrationLoops) for user loops.")
        try consume(
            dimension: dimension,
            scope: .run,
            scopeContext: scopeContext,
            amount: count,
            idempotencyKey: "\(idempotencyKey)::\(dimension.rawValue)",
            isMeasured: true,
            enforceLimit: false
        )
        if tokens > 0 {
            try consume(
                dimension: .inputOutputTokens,
                scope: .run,
                scopeContext: scopeContext,
                amount: Double(tokens),
                idempotencyKey: "\(idempotencyKey)::tokens",
                isMeasured: true,
                enforceLimit: false
            )
        }
        if wallClockSeconds > 0 {
            try consume(
                dimension: .wallClockExecutionTime,
                scope: .run,
                scopeContext: scopeContext,
                amount: wallClockSeconds,
                idempotencyKey: "\(idempotencyKey)::time",
                isMeasured: true,
                enforceLimit: false
            )
        }
        if costUSD > 0 {
            try consume(
                dimension: .financialExpenditure,
                scope: .run,
                scopeContext: scopeContext,
                amount: costUSD,
                idempotencyKey: "\(idempotencyKey)::cost",
                isMeasured: costMeasured,
                enforceLimit: false
            )
        }
    }

    // MARK: Authorized Extensions & Redistribution

    /// Authorizes an extension to an entry's `currentAuthorizedAllocation`.
    /// Workers and unauthorized layers are strictly denied; Wazir cannot exceed `hardCeiling` or mutate `.hard` limits.
    public func requestExtension(
        budgetID: String,
        additionalAmount: Double,
        authority: BudgetAuthorityLayer,
        reason: String,
        raiseHardCeilingIfUser: Bool = false
    ) throws -> BudgetLedgerEntry {
        guard var entry = entries[budgetID] else {
            throw BudgetGovernanceError.entryNotFound(budgetID: budgetID)
        }
        guard additionalAmount > 0, additionalAmount.isFinite else {
            throw BudgetGovernanceError.invalidAllocation(reason: "Extension amount must be positive and finite.")
        }
        switch authority {
        case .workerDenied:
            throw BudgetGovernanceError.unauthorizedEscalation(
                authority: authority,
                reason: "Workers can never override or extend Fleet's authorized budget policy."
            )
        case .deepseekRuntime:
            throw BudgetGovernanceError.unauthorizedEscalation(
                authority: authority,
                reason: "DeepSeek runtime executes within authorized budget and must request extensions via Wazir."
            )
        case .wazir, .fleetPolicy:
            if entry.limitKind == .hard {
                throw BudgetGovernanceError.unauthorizedEscalation(
                    authority: authority,
                    reason: "Automatic Wazir extension cannot override a HARD limit on \(entry.dimension.displayName)."
                )
            }
            let proposed = entry.currentAuthorizedAllocation + additionalAmount
            if proposed > entry.hardCeiling + 1e-9 {
                throw BudgetGovernanceError.hardCeilingExceeded(
                    dimension: entry.dimension,
                    requested: proposed,
                    hardCeiling: entry.hardCeiling
                )
            }
            let prev = entry.currentAuthorizedAllocation
            entry.currentAuthorizedAllocation = proposed
            entry.modificationHistory.append(BudgetModificationRecord(
                authority: authority,
                action: "wazir_adaptive_extension",
                previousAllocation: prev,
                newAllocation: proposed,
                reason: reason
            ))
            entry.responsibleAuthority = authority
            entry.updatedAtUTC = ExactTimestampFormatter.utcISO8601()
            entries[budgetID] = entry
            try persist()
            return entry
        case .userOperator:
            let prev = entry.currentAuthorizedAllocation
            let proposed = prev + additionalAmount
            if proposed > entry.hardCeiling {
                if raiseHardCeilingIfUser {
                    entry.hardCeiling = proposed
                } else {
                    throw BudgetGovernanceError.hardCeilingExceeded(
                        dimension: entry.dimension,
                        requested: proposed,
                        hardCeiling: entry.hardCeiling
                    )
                }
            }
            entry.currentAuthorizedAllocation = proposed
            entry.modificationHistory.append(BudgetModificationRecord(
                authority: .userOperator,
                action: "manual_user_extension",
                previousAllocation: prev,
                newAllocation: proposed,
                reason: reason
            ))
            entry.responsibleAuthority = .userOperator
            entry.updatedAtUTC = ExactTimestampFormatter.utcISO8601()
            entries[budgetID] = entry
            try persist()
            return entry
        }
    }

    /// Updates an entry's authorized allocation from the UI/CLI with full audit history.
    public func setAuthorizedLimit(
        budgetID: String,
        newAllocation: Double,
        limitKind: BudgetLimitKind? = nil,
        authority: BudgetAuthorityLayer = .userOperator,
        reason: String
    ) throws -> BudgetLedgerEntry {
        guard authority == .userOperator || authority == .wazir else {
            throw BudgetGovernanceError.unauthorizedEscalation(
                authority: authority,
                reason: "Only UserOperator or Wazir may modify authorized limits."
            )
        }
        guard var entry = entries[budgetID] else {
            throw BudgetGovernanceError.entryNotFound(budgetID: budgetID)
        }
        guard newAllocation >= entry.actualConsumption, newAllocation.isFinite else {
            throw BudgetGovernanceError.invalidAllocation(
                reason: "New allocation (\(newAllocation)) cannot be less than already consumed (\(entry.actualConsumption))."
            )
        }
        let prev = entry.currentAuthorizedAllocation
        entry.currentAuthorizedAllocation = newAllocation
        if newAllocation > entry.hardCeiling && authority == .userOperator {
            entry.hardCeiling = newAllocation
        } else if newAllocation > entry.hardCeiling {
            throw BudgetGovernanceError.hardCeilingExceeded(
                dimension: entry.dimension,
                requested: newAllocation,
                hardCeiling: entry.hardCeiling
            )
        }
        if let limitKind { entry.limitKind = limitKind }
        entry.configurationProvenance = authority == .userOperator ? .userExplicit : .wazirAdaptive
        entry.responsibleAuthority = authority
        entry.modificationHistory.append(BudgetModificationRecord(
            authority: authority,
            action: "edit_authorized_limit",
            previousAllocation: prev,
            newAllocation: newAllocation,
            reason: reason
        ))
        entry.updatedAtUTC = ExactTimestampFormatter.utcISO8601()
        entries[budgetID] = entry
        try persist()
        return entry
    }

    /// Wazir-managed redistribution of unused slack between two entries of the same dimension within a run.
    @discardableResult
    public func redistributeWithinRun(
        runID: String,
        dimension: BudgetDimension,
        fromBudgetID: String,
        toBudgetID: String,
        amount: Double,
        authority: BudgetAuthorityLayer = .wazir,
        reason: String
    ) throws -> (source: BudgetLedgerEntry, target: BudgetLedgerEntry) {
        guard authority == .wazir || authority == .userOperator else {
            throw BudgetGovernanceError.unauthorizedEscalation(
                authority: authority,
                reason: "Only Wazir or UserOperator may redistribute budget."
            )
        }
        guard var src = entries[fromBudgetID], var dst = entries[toBudgetID] else {
            throw BudgetGovernanceError.entryNotFound(budgetID: fromBudgetID)
        }
        guard src.runID == runID, dst.runID == runID, src.dimension == dimension, dst.dimension == dimension else {
            throw BudgetGovernanceError.invalidAllocation(reason: "Redistribution requires matching runID and dimension.")
        }
        let transferable = min(max(0, amount), src.remainingAllocation)
        guard transferable > 0 else {
            throw BudgetGovernanceError.invalidAllocation(reason: "No remaining slack available in '\(fromBudgetID)'.")
        }
        if dst.currentAuthorizedAllocation + transferable > dst.hardCeiling && authority != .userOperator {
            throw BudgetGovernanceError.hardCeilingExceeded(
                dimension: dimension,
                requested: dst.currentAuthorizedAllocation + transferable,
                hardCeiling: dst.hardCeiling
            )
        }
        let srcPrev = src.currentAuthorizedAllocation
        let dstPrev = dst.currentAuthorizedAllocation
        src.currentAuthorizedAllocation -= transferable
        dst.currentAuthorizedAllocation += transferable
        if dst.currentAuthorizedAllocation > dst.hardCeiling { dst.hardCeiling = dst.currentAuthorizedAllocation }
        let nowUTC = ExactTimestampFormatter.utcISO8601()
        src.modificationHistory.append(BudgetModificationRecord(
            authority: authority,
            action: "redistribute_out",
            previousAllocation: srcPrev,
            newAllocation: src.currentAuthorizedAllocation,
            reason: reason
        ))
        dst.modificationHistory.append(BudgetModificationRecord(
            authority: authority,
            action: "redistribute_in",
            previousAllocation: dstPrev,
            newAllocation: dst.currentAuthorizedAllocation,
            reason: reason
        ))
        src.updatedAtUTC = nowUTC
        dst.updatedAtUTC = nowUTC
        entries[fromBudgetID] = src
        entries[toBudgetID] = dst
        try persist()
        return (src, dst)
    }

    // MARK: Checkpoint & Restore

    @discardableResult
    public func saveCheckpointSnapshot(runID: String, projectID: String, checkpointID: String) throws -> BudgetLedgerCheckpointSnapshot {
        let runEntries = entries(projectID: projectID, runID: runID)
        let runReservations = reservations.filter { $0.value.scopeContext.runID == runID }
        let snap = BudgetLedgerCheckpointSnapshot(
            checkpointID: checkpointID,
            runID: runID,
            projectID: projectID,
            entries: runEntries,
            reservations: runReservations,
            settledIdempotencyKeys: settledIdempotencyKeys,
            savedAtUTC: ExactTimestampFormatter.utcISO8601()
        )
        checkpoints["\(runID)::\(checkpointID)"] = snap
        try persist()
        return snap
    }

    public func restoreCheckpointSnapshot(runID: String, checkpointID: String) throws -> BudgetLedgerCheckpointSnapshot {
        guard let snap = checkpoints["\(runID)::\(checkpointID)"] else {
            throw BudgetGovernanceError.checkpointNotFound(runID: runID, checkpointID: checkpointID)
        }
        for e in snap.entries {
            entries[e.budgetID] = e
        }
        for (k, v) in snap.reservations {
            reservations[k] = v
        }
        settledIdempotencyKeys.formUnion(snap.settledIdempotencyKeys)
        dispositionsByRun[runID] = .running
        try persist()
        return snap
    }

    private func persist() throws {
        let state = AuthoritativeBudgetLedgerPersistedState(
            entries: entries,
            reservations: reservations,
            settledIdempotencyKeys: settledIdempotencyKeys,
            checkpoints: checkpoints,
            allocationModesByRun: allocationModesByRun,
            dispositionsByRun: dispositionsByRun
        )
        try storage.save(state, namespace: Self.storageNamespace, id: Self.stateID)
    }
}

// MARK: - 4. Adaptive Budget Allocation & Feasibility Validator

public struct WazirBudgetAllocationInputs: Sendable {
    public var projectID: String
    public var runID: String
    public var taskComplexityScore: Double
    public var selectedPattern: OrchestrationPatternKind
    public var userRequestedLoops: Int
    public var allocationMode: BudgetAllocationMode
    public var availableWorkers: [WazirWorkerCandidate]
    public var measuredModelCapabilityScore: Double?
    public var historicalProfile: LearnedProjectBudgetProfile?
    public var measuredThroughputTokensPerSec: Double?
    public var availableMemoryGB: Int
    public var providerCostCeilingUSD: Double?
    public var providerRemainingQuotaUSD: Double?
    public var qualityConvergenceRate: Double?
    public var acceptanceCriteriaCount: Int
    public var requiresRemoteExecution: Bool
    public var manualTokenLimit: Int?
    public var manualTimeLimitSeconds: Double?
    public var manualCostLimitUSD: Double?
    public var manualInternalIterationsPerLoop: Int?

    public init(
        projectID: String,
        runID: String,
        taskComplexityScore: Double = 0.5,
        selectedPattern: OrchestrationPatternKind = .fleetCanonical,
        userRequestedLoops: Int = 3,
        allocationMode: BudgetAllocationMode = .adaptive,
        availableWorkers: [WazirWorkerCandidate] = [],
        measuredModelCapabilityScore: Double? = nil,
        historicalProfile: LearnedProjectBudgetProfile? = nil,
        measuredThroughputTokensPerSec: Double? = nil,
        availableMemoryGB: Int = 64,
        providerCostCeilingUSD: Double? = nil,
        providerRemainingQuotaUSD: Double? = nil,
        qualityConvergenceRate: Double? = nil,
        acceptanceCriteriaCount: Int = 6,
        requiresRemoteExecution: Bool = true,
        manualTokenLimit: Int? = nil,
        manualTimeLimitSeconds: Double? = nil,
        manualCostLimitUSD: Double? = nil,
        manualInternalIterationsPerLoop: Int? = nil
    ) {
        self.projectID = projectID
        self.runID = runID
        self.taskComplexityScore = max(0.1, min(1.0, taskComplexityScore))
        self.selectedPattern = selectedPattern
        self.userRequestedLoops = max(1, userRequestedLoops)
        self.allocationMode = allocationMode
        self.availableWorkers = availableWorkers
        self.measuredModelCapabilityScore = measuredModelCapabilityScore
        self.historicalProfile = historicalProfile
        self.measuredThroughputTokensPerSec = measuredThroughputTokensPerSec
        self.availableMemoryGB = max(1, availableMemoryGB)
        self.providerCostCeilingUSD = providerCostCeilingUSD
        self.providerRemainingQuotaUSD = providerRemainingQuotaUSD
        self.qualityConvergenceRate = qualityConvergenceRate
        self.acceptanceCriteriaCount = max(1, acceptanceCriteriaCount)
        self.requiresRemoteExecution = requiresRemoteExecution
        self.manualTokenLimit = manualTokenLimit
        self.manualTimeLimitSeconds = manualTimeLimitSeconds
        self.manualCostLimitUSD = manualCostLimitUSD
        self.manualInternalIterationsPerLoop = manualInternalIterationsPerLoop
    }
}

public struct BudgetIncompatibility: Codable, Sendable, Equatable, Identifiable {
    public var id: String { code }
    public var code: String
    public var dimension: BudgetDimension?
    public var message: String
    public var remediation: String
}

public struct BudgetFeasibilityReport: Codable, Sendable, Equatable {
    public var isFeasible: Bool
    public var incompatibilities: [BudgetIncompatibility]
    public var estimatedTokens: Int
    public var estimatedDurationSeconds: Double
    public var estimatedCostUSD: Double?
    public var costIsMeasuredOrKnown: Bool
}

public struct AuthorizedRunBudgetEnvelope: Codable, Sendable, Equatable {
    public var runID: String
    public var projectID: String
    public var allocationMode: BudgetAllocationMode
    public var entries: [BudgetLedgerEntry]
    public var feasibility: BudgetFeasibilityReport
    public var rationale: String

    public func limit(for dimension: BudgetDimension) -> Double {
        entries.first { $0.dimension == dimension && $0.scope == .run }?.currentAuthorizedAllocation ?? 0
    }
}

public enum WazirBudgetFeasibilityValidator {
    public static func validate(
        inputs: WazirBudgetAllocationInputs,
        proposedEntries: [BudgetLedgerEntry]
    ) -> BudgetFeasibilityReport {
        var issues: [BudgetIncompatibility] = []
        let remoteEligible = inputs.availableWorkers.filter { !$0.isControlPlaneHost && $0.isOnline && $0.policyAllowed }
        if inputs.requiresRemoteExecution && !inputs.availableWorkers.isEmpty && remoteEligible.isEmpty {
            issues.append(BudgetIncompatibility(
                code: "NO_ELIGIBLE_REMOTE_WORKERS",
                dimension: .concurrentAgents,
                message: "No online, policy-allowed remote workers available (MacBook Pro is reserved for control-plane orchestration).",
                remediation: "Bring a remote node online (DGX, Jetson, Studio, RTX) or authorize a cloud provider."
            ))
        }

        let tokenLimit = proposedEntries.first { $0.dimension == .inputOutputTokens }?.currentAuthorizedAllocation ?? 0
        let minTokensNeeded = Double(inputs.userRequestedLoops * max(4096, inputs.acceptanceCriteriaCount * 1024))
        if tokenLimit > 0 && tokenLimit < minTokensNeeded {
            issues.append(BudgetIncompatibility(
                code: "TOKEN_BUDGET_BELOW_MINIMUM",
                dimension: .inputOutputTokens,
                message: "Authorized token budget (\(Int(tokenLimit))) is below estimated minimum (\(Int(minTokensNeeded))) for \(inputs.userRequestedLoops) loop(s).",
                remediation: "Increase token allocation or reduce requested loops."
            ))
        }

        let costLimit = proposedEntries.first { $0.dimension == .financialExpenditure }?.currentAuthorizedAllocation ?? 0
        if let quota = inputs.providerRemainingQuotaUSD, quota > 0, costLimit > quota {
            issues.append(BudgetIncompatibility(
                code: "PROVIDER_QUOTA_EXCEEDED",
                dimension: .financialExpenditure,
                message: String(format: "Requested spend ceiling $%.2f exceeds provider remaining quota $%.2f.", costLimit, quota),
                remediation: "Lower financial ceiling or prefer zero-cost local remote GPU workers."
            ))
        }

        let ctxLimit = proposedEntries.first { $0.dimension == .contextWindows }?.currentAuthorizedAllocation ?? 0
        if ctxLimit < 8192 {
            issues.append(BudgetIncompatibility(
                code: "CONTEXT_WINDOW_TOO_SMALL",
                dimension: .contextWindows,
                message: "Context window (\(Int(ctxLimit)) tokens) is too small to hold repository evidence and critic verdict.",
                remediation: "Select a model or budget with >= 8192 context tokens."
            ))
        }

        let estTokens = Int(minTokensNeeded * (1.0 + inputs.taskComplexityScore))
        let throughput = max(10.0, inputs.measuredThroughputTokensPerSec ?? 45.0)
        let estSeconds = Double(estTokens) / throughput
        let knownCostRates = remoteEligible.map(\.estimatedCostPer1kTokensUSD).filter { $0 > 0 }
        let estCost: Double? = remoteEligible.isEmpty ? nil : (knownCostRates.isEmpty ? 0.0 : (Double(estTokens) / 1000.0) * (knownCostRates.reduce(0, +) / Double(knownCostRates.count)))

        return BudgetFeasibilityReport(
            isFeasible: issues.isEmpty,
            incompatibilities: issues,
            estimatedTokens: estTokens,
            estimatedDurationSeconds: estSeconds,
            estimatedCostUSD: estCost,
            costIsMeasuredOrKnown: estCost != nil
        )
    }
}

public enum WazirAdaptiveBudgetAllocator {
    public static func allocate(_ inputs: WazirBudgetAllocationInputs) -> AuthorizedRunBudgetEnvelope {
        let ctx = BudgetScopeContext(projectID: inputs.projectID, runID: inputs.runID)
        let isUnrestricted = inputs.allocationMode == .noPresetIterationCeiling
        let provenance: BudgetConfigurationProvenance = switch inputs.allocationMode {
        case .manual: .userExplicit
        case .adaptive: inputs.historicalProfile != nil ? .learnedHistorical : .wazirAdaptive
        case .noPresetIterationCeiling: .wazirAdaptive
        }

        let patternFactor: Double = switch inputs.selectedPattern {
        case .modelCompetition, .peerReview, .hierarchicalAgents, .metaOptimization: 1.5
        case .evaluatorOptimizer, .dependencyDAG, .fanOutFanIn: 1.25
        default: 1.0
        }
        let complexityFactor = 0.8 + inputs.taskComplexityScore * 0.8
        let capFactor = inputs.measuredModelCapabilityScore.map { $0 < 0.65 ? 1.25 : 1.0 } ?? 1.0
        let throughputFactor = inputs.measuredThroughputTokensPerSec.map { $0 < 25.0 ? 1.4 : 1.0 } ?? 1.0

        let userLoops = Double(inputs.userRequestedLoops)
        let baseInternalPerLoop = Double(inputs.manualInternalIterationsPerLoop
            ?? inputs.historicalProfile?.recommendedSoftInternalIterations
            ?? 2)
        let softInternal = max(2.0, userLoops * baseInternalPerLoop)
        let hardInternal = max(softInternal * 2.0, userLoops * 6.0)

        let softQuality = max(2.0, ceil(userLoops * baseInternalPerLoop * patternFactor))
        let hardQuality = max(softQuality * 2.0, userLoops * 6.0)

        let retries = max(3.0, userLoops * 2.0)
        let failovers = max(4.0, Double(max(2, inputs.availableWorkers.count)))

        let adaptiveTokens = Double(inputs.historicalProfile?.recommendedSoftTokenAllocation ?? 80_000)
            * (userLoops / 3.0) * patternFactor * complexityFactor * capFactor
        let totalTokens = Double(inputs.manualTokenLimit ?? Int(max(40_000, adaptiveTokens).rounded()))
        let hardTokens = max(totalTokens, totalTokens * 1.5)

        let contextWindow = inputs.availableMemoryGB >= 64 ? 128_000.0 : 32_000.0
        let wallClock = inputs.manualTimeLimitSeconds
            ?? max(600.0, 600.0 * userLoops * complexityFactor * throughputFactor)
        let hardWallClock = max(wallClock, wallClock * 1.5)

        let hasPaidCloud = inputs.availableWorkers.contains { $0.estimatedCostPer1kTokensUSD > 0 }
        let defaultCost = hasPaidCloud ? 25.0 : 0.0
        let financialCap = inputs.manualCostLimitUSD
            ?? inputs.providerCostCeilingUSD
            ?? defaultCost
        let boundedFinancial = inputs.providerRemainingQuotaUSD.map { min(financialCap, $0) } ?? financialCap

        let maxConcurrent = Double(min(8, max(2, inputs.availableWorkers.filter { !$0.isControlPlaneHost && $0.isOnline }.count)))
        let toolCalls = max(32.0, Double(inputs.acceptanceCriteriaCount) * 8.0 * userLoops)

        func makeEntry(
            _ dim: BudgetDimension,
            _ alloc: Double,
            hardCeiling: Double,
            limitKind: BudgetLimitKind,
            unrestricted: Bool = false,
            measured: Bool = true
        ) -> BudgetLedgerEntry {
            let bid = ctx.budgetID(scope: .run, dimension: dim) ?? "run:\(inputs.projectID):\(inputs.runID)::\(dim.rawValue)"
            return BudgetLedgerEntry(
                budgetID: bid,
                scope: .run,
                dimension: dim,
                originalAllocation: alloc,
                currentAuthorizedAllocation: alloc,
                isUnrestrictedIterationCeiling: unrestricted && dim.supportsUnrestrictedIterationCeiling,
                configurationProvenance: provenance,
                limitKind: limitKind,
                hardCeiling: hardCeiling,
                modificationHistory: [
                    BudgetModificationRecord(
                        authority: inputs.allocationMode == .manual ? .userOperator : .wazir,
                        action: "wazir_allocate",
                        previousAllocation: 0,
                        newAllocation: alloc,
                        reason: "Mode=\(inputs.allocationMode.rawValue), pattern=\(inputs.selectedPattern.patternCode), complexity=\(String(format: "%.2f", inputs.taskComplexityScore))"
                    )
                ],
                responsibleAuthority: inputs.allocationMode == .manual ? .userOperator : .wazir,
                projectID: inputs.projectID,
                runID: inputs.runID,
                isMeasured: measured
            )
        }

        let entries: [BudgetLedgerEntry] = [
            makeEntry(.userOrchestrationLoops, userLoops, hardCeiling: userLoops, limitKind: .hard),
            makeEntry(.internalReasoningIterations, softInternal, hardCeiling: hardInternal, limitKind: isUnrestricted ? .soft : .soft, unrestricted: isUnrestricted),
            makeEntry(.qualityImprovementIterations, softQuality, hardCeiling: hardQuality, limitKind: .soft, unrestricted: isUnrestricted),
            makeEntry(.recoveryRetries, retries, hardCeiling: retries * 2.0, limitKind: .soft),
            makeEntry(.workerFailover, failovers, hardCeiling: failovers * 2.0, limitKind: .soft),
            makeEntry(.inputOutputTokens, totalTokens, hardCeiling: hardTokens, limitKind: .hard),
            makeEntry(.contextWindows, contextWindow, hardCeiling: contextWindow, limitKind: .hard),
            makeEntry(.wallClockExecutionTime, wallClock, hardCeiling: hardWallClock, limitKind: .hard),
            makeEntry(.financialExpenditure, max(0.0, boundedFinancial), hardCeiling: max(0.0, boundedFinancial), limitKind: .hard, measured: hasPaidCloud || inputs.manualCostLimitUSD != nil),
            makeEntry(.gpuComputeUtilization, 95.0, hardCeiling: 100.0, limitKind: .hard),
            makeEntry(.concurrentAgents, maxConcurrent, hardCeiling: max(maxConcurrent, 8.0), limitKind: .hard),
            makeEntry(.toolExecution, toolCalls, hardCeiling: toolCalls * 2.0, limitKind: .soft),
        ]

        let feasibility = WazirBudgetFeasibilityValidator.validate(inputs: inputs, proposedEntries: entries)
        return AuthorizedRunBudgetEnvelope(
            runID: inputs.runID,
            projectID: inputs.projectID,
            allocationMode: inputs.allocationMode,
            entries: entries,
            feasibility: feasibility,
            rationale: "Wazir allocated \(entries.count) separated budget dimensions (\(inputs.allocationMode.displayName)) for \(inputs.userRequestedLoops) user loop(s) on \(inputs.selectedPattern.patternCode)."
        )
    }
}

// MARK: - 5. DeepSeek Minimum Work Estimator & Wazir Graceful Exhaustion Coordinator

public struct MinimumAdditionalWorkEstimate: Codable, Sendable, Equatable {
    public var outstandingCriteriaCount: Int
    public var unresolvedRemediationCount: Int
    public var estimatedAdditionalInternalIterations: Int
    public var estimatedAdditionalTokens: Int
    public var estimatedAdditionalSeconds: Double
    public var estimatedAdditionalCostUSD: Double?
    public var isConverging: Bool
    public var rationale: String
}

public enum DeepSeekMinimumWorkEstimator {
    public static func estimate(
        outstandingCriteriaCount: Int,
        remediationItems: [String],
        recentProgressFlags: [Bool],
        averageTokensPerIteration: Int,
        averageSecondsPerIteration: Double,
        averageCostPerIterationUSD: Double?
    ) -> MinimumAdditionalWorkEstimate {
        let converging = recentProgressFlags.isEmpty || recentProgressFlags.suffix(2).contains(true)
        let workItems = max(1, max(outstandingCriteriaCount, remediationItems.count))
        let estIterations = converging ? min(3, max(1, (workItems + 1) / 2)) : 1
        let baseTokens = max(2048, averageTokensPerIteration)
        let baseSeconds = max(15.0, averageSecondsPerIteration)
        return MinimumAdditionalWorkEstimate(
            outstandingCriteriaCount: outstandingCriteriaCount,
            unresolvedRemediationCount: remediationItems.count,
            estimatedAdditionalInternalIterations: estIterations,
            estimatedAdditionalTokens: estIterations * baseTokens,
            estimatedAdditionalSeconds: Double(estIterations) * baseSeconds,
            estimatedAdditionalCostUSD: averageCostPerIterationUSD.map { Double(estIterations) * $0 },
            isConverging: converging,
            rationale: converging
                ? "Quality is converging; DeepSeek estimates \(estIterations) additional internal iteration(s) to resolve \(workItems) remaining item(s)."
                : "Quality iterations are non-converging (no measurable progress); automatic extension is not justified."
        )
    }
}

public enum GracefulExhaustionOutcome: Sendable, Equatable {
    case alreadyComplete
    case extendedByWazir(dimension: BudgetDimension, newAuthorizedLimit: Double, reason: String)
    case pausedAwaitingUser(estimate: MinimumAdditionalWorkEstimate, checkpointID: String, reason: String)
}

public enum WazirGracefulExhaustionCoordinator {
    /// Evaluates completion first, then attempts redistribution, DeepSeek minimum-work estimation,
    /// Wazir policy-bounded soft extension, or checkpoint+pause preserving all deliverables.
    public static func evaluate(
        runID: String,
        projectID: String,
        exhaustedDimension: BudgetDimension,
        allMandatoryCriteriaSatisfied: Bool,
        outstandingCriteriaCount: Int,
        remediationItems: [String],
        recentProgressFlags: [Bool],
        averageTokensPerIteration: Int,
        averageSecondsPerIteration: Double,
        averageCostPerIterationUSD: Double?,
        ledger: AuthoritativeBudgetLedger,
        checkpointID: String
    ) async throws -> GracefulExhaustionOutcome {
        if allMandatoryCriteriaSatisfied && remediationItems.isEmpty {
            return .alreadyComplete
        }

        let estimate = DeepSeekMinimumWorkEstimator.estimate(
            outstandingCriteriaCount: outstandingCriteriaCount,
            remediationItems: remediationItems,
            recentProgressFlags: recentProgressFlags,
            averageTokensPerIteration: averageTokensPerIteration,
            averageSecondsPerIteration: averageSecondsPerIteration,
            averageCostPerIterationUSD: averageCostPerIterationUSD
        )

        let scopeCtx = BudgetScopeContext(projectID: projectID, runID: runID)
        if let bid = scopeCtx.budgetID(scope: .run, dimension: exhaustedDimension),
           let entry = await ledger.entry(budgetID: bid),
           entry.limitKind == .soft,
           estimate.isConverging {
            let needed: Double = switch exhaustedDimension {
            case .internalReasoningIterations, .qualityImprovementIterations:
                Double(estimate.estimatedAdditionalInternalIterations)
            case .inputOutputTokens:
                Double(estimate.estimatedAdditionalTokens)
            case .wallClockExecutionTime:
                estimate.estimatedAdditionalSeconds
            default:
                1.0
            }
            if entry.currentAuthorizedAllocation + needed <= entry.hardCeiling + 1e-9 {
                let updated = try await ledger.requestExtension(
                    budgetID: bid,
                    additionalAmount: needed,
                    authority: .wazir,
                    reason: "Wazir authorized soft extension: \(estimate.rationale)"
                )
                return .extendedByWazir(
                    dimension: exhaustedDimension,
                    newAuthorizedLimit: updated.currentAuthorizedAllocation,
                    reason: estimate.rationale
                )
            }
        }

        _ = try await ledger.saveCheckpointSnapshot(runID: runID, projectID: projectID, checkpointID: checkpointID)
        try await ledger.setTerminalDisposition(runID: runID, disposition: .pausedBudgetExhausted)
        let reason = "\(exhaustedDimension.displayName) exhausted; checkpoint '\(checkpointID)' saved and deliverables preserved."
        return .pausedAwaitingUser(estimate: estimate, checkpointID: checkpointID, reason: reason)
    }
}

// MARK: - 6. Project-Isolated Budget Learning Optimizer

public struct BudgetExecutionOutcomeRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var projectID: String
    public var runID: String
    public var pattern: OrchestrationPatternKind
    public var estimatedTokens: Int
    public var actualTokens: Int
    public var estimatedSeconds: Double
    public var actualSeconds: Double
    public var internalIterationsUsed: Int
    public var criteriaVerified: Int
    public var recoveryAttempts: Int
    public var recoverySuccesses: Int
    public var failovers: Int
    public var failoverSuccesses: Int
    public var converged: Bool
    public var recordedAtUTC: String

    public init(
        id: String = UUID().uuidString,
        projectID: String,
        runID: String,
        pattern: OrchestrationPatternKind,
        estimatedTokens: Int,
        actualTokens: Int,
        estimatedSeconds: Double,
        actualSeconds: Double,
        internalIterationsUsed: Int,
        criteriaVerified: Int,
        recoveryAttempts: Int = 0,
        recoverySuccesses: Int = 0,
        failovers: Int = 0,
        failoverSuccesses: Int = 0,
        converged: Bool,
        recordedAtUTC: String = ExactTimestampFormatter.utcISO8601()
    ) {
        self.id = id
        self.projectID = projectID
        self.runID = runID
        self.pattern = pattern
        self.estimatedTokens = max(1, estimatedTokens)
        self.actualTokens = max(0, actualTokens)
        self.estimatedSeconds = max(1.0, estimatedSeconds)
        self.actualSeconds = max(0.0, actualSeconds)
        self.internalIterationsUsed = max(1, internalIterationsUsed)
        self.criteriaVerified = max(0, criteriaVerified)
        self.recoveryAttempts = max(0, recoveryAttempts)
        self.recoverySuccesses = max(0, recoverySuccesses)
        self.failovers = max(0, failovers)
        self.failoverSuccesses = max(0, failoverSuccesses)
        self.converged = converged
        self.recordedAtUTC = recordedAtUTC
    }
}

public struct LearnedProjectBudgetProfile: Codable, Sendable, Equatable {
    public var projectID: String
    public var sampleCount: Int
    public var estimationAccuracy: Double
    public var costEfficiencyTokensPerVerifiedCriterion: Double
    public var qualityImprovementPerIteration: Double
    public var retryEffectivenessRate: Double
    public var failoverEffectivenessRate: Double
    public var convergenceRate: Double
    public var recommendedSoftInternalIterations: Int
    public var recommendedSoftTokenAllocation: Int
    public var updatedAtUTC: String
}

/// Project-isolated learning optimizer for budget allocations.
/// Strictly forbidden from modifying hard policy limits without user authorization.
public actor BudgetLearningOptimizer {
    public static let storageNamespace = "wazir_budget_learning_profiles"
    private let storage: FleetStorage
    private var recordsByProject: [String: [BudgetExecutionOutcomeRecord]] = [:]

    public init(storage: FleetStorage = FleetStorage.inMemoryOrFallback()) {
        self.storage = storage
        if let loaded = try? storage.loadAll(BudgetExecutionOutcomeRecord.self, namespace: Self.storageNamespace) {
            for r in loaded {
                recordsByProject[r.projectID, default: []].append(r)
            }
        }
    }

    public func recordOutcome(_ outcome: BudgetExecutionOutcomeRecord) throws {
        recordsByProject[outcome.projectID, default: []].append(outcome)
        try storage.save(outcome, namespace: Self.storageNamespace, id: outcome.id)
    }

    public func records(forProject projectID: String) -> [BudgetExecutionOutcomeRecord] {
        recordsByProject[projectID] ?? []
    }

    public func learnedProfile(forProject projectID: String) -> LearnedProjectBudgetProfile? {
        let recs = recordsByProject[projectID] ?? []
        guard !recs.isEmpty else { return nil }
        let n = Double(recs.count)
        let accuracies = recs.map { r -> Double in
            let tokErr = abs(Double(r.actualTokens - r.estimatedTokens)) / Double(max(1, r.estimatedTokens))
            return max(0.0, min(1.0, 1.0 - tokErr))
        }
        let estAcc = accuracies.reduce(0.0, +) / n
        let totalVerified = recs.map(\.criteriaVerified).reduce(0, +)
        let totalTokens = recs.map(\.actualTokens).reduce(0, +)
        let tokPerCrit = totalVerified > 0 ? Double(totalTokens) / Double(totalVerified) : Double(totalTokens)
        let totalIter = recs.map(\.internalIterationsUsed).reduce(0, +)
        let qualPerIter = totalIter > 0 ? Double(totalVerified) / Double(totalIter) : 0.0
        let totalRetryAtt = recs.map(\.recoveryAttempts).reduce(0, +)
        let totalRetrySucc = recs.map(\.recoverySuccesses).reduce(0, +)
        let retryEff = totalRetryAtt > 0 ? Double(totalRetrySucc) / Double(totalRetryAtt) : 1.0
        let totalFailovers = recs.map(\.failovers).reduce(0, +)
        let totalFailoverSucc = recs.map(\.failoverSuccesses).reduce(0, +)
        let failoverEff = totalFailovers > 0 ? Double(totalFailoverSucc) / Double(totalFailovers) : 1.0
        let convRate = Double(recs.filter(\.converged).count) / n
        let avgIter = Int(ceil(Double(totalIter) / n))
        let avgTokens = Int(ceil(Double(totalTokens) / n))

        return LearnedProjectBudgetProfile(
            projectID: projectID,
            sampleCount: recs.count,
            estimationAccuracy: estAcc,
            costEfficiencyTokensPerVerifiedCriterion: tokPerCrit,
            qualityImprovementPerIteration: qualPerIter,
            retryEffectivenessRate: retryEff,
            failoverEffectivenessRate: failoverEff,
            convergenceRate: convRate,
            recommendedSoftInternalIterations: max(2, min(6, avgIter)),
            recommendedSoftTokenAllocation: max(40_000, min(250_000, avgTokens)),
            updatedAtUTC: ExactTimestampFormatter.utcISO8601()
        )
    }

    public func attemptModifyHardLimit(dimension: BudgetDimension) throws {
        throw BudgetGovernanceError.learningCannotModifyHardLimit(dimension: dimension)
    }
}
