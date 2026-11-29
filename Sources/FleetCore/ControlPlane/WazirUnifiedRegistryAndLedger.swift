import Foundation

// MARK: - Authority Errors

/// Errors raised by the Wazir Unified Registry, Scheduler, Budget, Lease, Security, and Execution Ledger subsystem.
public enum WazirRegistryAuthorityError: Error, Codable, Sendable, Equatable, CustomStringConvertible {
    case invalidImmutableContext(reason: String)
    case unknownSecurityClassification
    case privateTaskCloudEgressDenied(workerID: String)
    case noEligibleWorker(reasons: [String])
    case budgetExceeded(level: WazirBudgetHierarchyLevel, scopeID: String, requested: Int, available: Int)
    case reservationNotFound(id: String)
    case staleFencingToken(provided: UInt64, currentMax: UInt64)
    case leaseNotFoundOrExpired(leaseID: String)
    case leaseWorkerMismatch(leaseID: String, expected: String, actual: String)
    case nonPortableCheckpoint(reason: String)
    case unknownOutcomeReplayBlocked(taskID: String)
    case ledgerEntryNotFound(entryID: String)

    public var description: String {
        switch self {
        case .invalidImmutableContext(let reason):
            return "Wazir C14 Context Validation Failed: \(reason)"
        case .unknownSecurityClassification:
            return "Wazir C13 Security Gate: Unknown security classification fails closed."
        case .privateTaskCloudEgressDenied(let workerID):
            return "Wazir C13 Privacy Gate: 🔒 Private task denied egress to non-authorized/cloud worker '\(workerID)'."
        case .noEligibleWorker(let reasons):
            return "Wazir C02/C03 Scheduler: No eligible worker available (\(reasons.joined(separator: "; ")))."
        case .budgetExceeded(let level, let scopeID, let requested, let available):
            return "Wazir C04-C06 Budget Ledger: \(level.rawValue) '\(scopeID)' budget exceeded (requested \(requested) tokens, available \(available))."
        case .reservationNotFound(let id):
            return "Wazir Budget Ledger: Reservation '\(id)' not found."
        case .staleFencingToken(let provided, let currentMax):
            return "Wazir C07-C08 Fencing Gate: Stale fencing token \(provided) < current \(currentMax)."
        case .leaseNotFoundOrExpired(let leaseID):
            return "Wazir C07-C08 Lease Gate: Lease '\(leaseID)' not found or expired."
        case .leaseWorkerMismatch(let leaseID, let expected, let actual):
            return "Wazir C07-C08 Lease Gate: Lease '\(leaseID)' belongs to '\(expected)', not '\(actual)'."
        case .nonPortableCheckpoint(let reason):
            return "Wazir C09 Portability Gate: \(reason)"
        case .unknownOutcomeReplayBlocked(let taskID):
            return "Wazir C11 Recovery Gate: Task '\(taskID)' has an unknown outcome and is blocked from replay until reconciled."
        case .ledgerEntryNotFound(let entryID):
            return "Wazir §26 Execution Ledger: Entry '\(entryID)' not found."
        }
    }
}

// MARK: - 1. C01 & Phase 4 Unified Live Resource Registry

/// §11 12 lifecycle states for a Wazir worker node.
public enum WazirNodeLifecycleState: String, Codable, Sendable, CaseIterable, Equatable {
    case unknown = "UNKNOWN"
    case discovered = "DISCOVERED"
    case unauthorized = "UNAUTHORIZED"
    case connecting = "CONNECTING"
    case available = "AVAILABLE"
    case busy = "BUSY"
    case saturated = "SATURATED"
    case degraded = "DEGRADED"
    case draining = "DRAINING"
    case offline = "OFFLINE"
    case quarantined = "QUARANTINED"
    case recovering = "RECOVERING"
}

public enum WazirAuthorizationStatus: String, Codable, Sendable, CaseIterable, Equatable {
    case authorized = "AUTHORIZED"
    case unauthorized = "UNAUTHORIZED"
    case pending = "PENDING"
    case revoked = "REVOKED"
    case unknown = "UNKNOWN"
}

public enum WazirHealthStatus: String, Codable, Sendable, CaseIterable, Equatable {
    case healthy = "HEALTHY"
    case degraded = "DEGRADED"
    case unhealthy = "UNHEALTHY"
    case unknown = "UNKNOWN"
}

public enum WazirThermalState: String, Codable, Sendable, CaseIterable, Equatable {
    case nominal = "NOMINAL"
    case fair = "FAIR"
    case serious = "SERIOUS"
    case critical = "CRITICAL"
    case unknown = "UNKNOWN"
}

public struct WazirGPUDevice: Codable, Sendable, Equatable {
    public var index: Int
    public var name: String
    public var totalVRAMMB: Double
    public var availableVRAMMB: Double
    public var isUnified: Bool

    enum CodingKeys: String, CodingKey {
        case index
        case name
        case totalVRAMMB = "total_vram_mb"
        case availableVRAMMB = "available_vram_mb"
        case isUnified = "is_unified"
    }

    public init(index: Int, name: String, totalVRAMMB: Double, availableVRAMMB: Double, isUnified: Bool) {
        self.index = index
        self.name = name
        self.totalVRAMMB = totalVRAMMB
        self.availableVRAMMB = availableVRAMMB
        self.isUnified = isUnified
    }
}

/// Unified vs discrete memory accounting without double-counting unified memory pools.
public struct WazirMemoryAccountingSummary: Codable, Sendable, Equatable {
    public var isUnifiedMemory: Bool
    public var effectiveTotalPoolMB: Double
    public var effectiveAvailableSystemMB: Double
    public var effectiveAvailableVRAMMB: Double

    public init(
        isUnifiedMemory: Bool,
        effectiveTotalPoolMB: Double,
        effectiveAvailableSystemMB: Double,
        effectiveAvailableVRAMMB: Double
    ) {
        self.isUnifiedMemory = isUnifiedMemory
        self.effectiveTotalPoolMB = effectiveTotalPoolMB
        self.effectiveAvailableSystemMB = effectiveAvailableSystemMB
        self.effectiveAvailableVRAMMB = effectiveAvailableVRAMMB
    }
}

/// §11 Unified Live Resource Registry record containing all 29 §11 telemetry & identity fields.
public struct WazirLiveNodeRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { workerID }

    // §11 Identity & Authorization
    public var physicalNodeID: String
    public var hostAliases: [String]
    public var workerID: String
    public var operatingSystem: String
    public var architecture: String
    public var hardwareIdentity: String
    public var authorizationStatus: WazirAuthorizationStatus

    // §11 Health & Heartbeats
    public var lastHeartbeat: Date?
    public var nodeHealth: WazirHealthStatus
    public var workerHealth: WazirHealthStatus
    public var endpointHealth: WazirHealthStatus

    // §11 Compute & Memory Inventory
    public var gpuInventory: [WazirGPUDevice]
    public var totalMemoryMB: Double
    public var availableMemoryMB: Double
    public var totalVRAMMB: Double
    public var availableVRAMMB: Double
    public var reservedMemoryMB: Double
    public var reservedVRAMMB: Double

    // §11 Models & Capacity
    public var loadedModels: [String]
    public var availableModels: [String]
    public var inferenceCapacity: Int
    public var executionCapacity: Int
    public var queueDepth: Int
    public var activeLeases: Int

    // §11 Telemetry & Probes
    public var thermalState: WazirThermalState
    public var powerConsumptionWatts: Double?
    public var networkLatencyMs: Double?
    public var lastSuccessfulProbe: Date?
    public var telemetryTimestamp: Date

    // Authority Metadata
    public var lifecycleState: WazirNodeLifecycleState
    public var isLocal: Bool
    public var isUnifiedMemory: Bool
    public var isCloudProvider: Bool
    public var tdpWattsFallback: Double

    enum CodingKeys: String, CodingKey {
        case physicalNodeID = "physical_node_id"
        case hostAliases = "host_aliases"
        case workerID = "worker_id"
        case operatingSystem = "operating_system"
        case architecture
        case hardwareIdentity = "hardware_identity"
        case authorizationStatus = "authorization_status"
        case lastHeartbeat = "last_heartbeat"
        case nodeHealth = "node_health"
        case workerHealth = "worker_health"
        case endpointHealth = "endpoint_health"
        case gpuInventory = "gpu_inventory"
        case totalMemoryMB = "total_memory"
        case availableMemoryMB = "available_memory"
        case totalVRAMMB = "total_vram"
        case availableVRAMMB = "available_vram"
        case reservedMemoryMB = "reserved_memory"
        case reservedVRAMMB = "reserved_vram"
        case loadedModels = "loaded_models"
        case availableModels = "available_models"
        case inferenceCapacity = "inference_capacity"
        case executionCapacity = "execution_capacity"
        case queueDepth = "queue_depth"
        case activeLeases = "active_leases"
        case thermalState = "thermal_state"
        case powerConsumptionWatts = "power_consumption"
        case networkLatencyMs = "network_latency"
        case lastSuccessfulProbe = "last_successful_probe"
        case telemetryTimestamp = "telemetry_timestamp"
        case lifecycleState = "lifecycle_state"
        case isLocal = "is_local"
        case isUnifiedMemory = "is_unified_memory"
        case isCloudProvider = "is_cloud_provider"
        case tdpWattsFallback = "tdp_watts_fallback"
    }

    public init(
        physicalNodeID: String,
        hostAliases: [String] = [],
        workerID: String,
        operatingSystem: String,
        architecture: String,
        hardwareIdentity: String,
        authorizationStatus: WazirAuthorizationStatus = .authorized,
        lastHeartbeat: Date? = Date(),
        nodeHealth: WazirHealthStatus = .healthy,
        workerHealth: WazirHealthStatus = .healthy,
        endpointHealth: WazirHealthStatus = .healthy,
        gpuInventory: [WazirGPUDevice] = [],
        totalMemoryMB: Double,
        availableMemoryMB: Double,
        totalVRAMMB: Double,
        availableVRAMMB: Double,
        reservedMemoryMB: Double = 0,
        reservedVRAMMB: Double = 0,
        loadedModels: [String] = [],
        availableModels: [String] = [],
        inferenceCapacity: Int = 1,
        executionCapacity: Int = 1,
        queueDepth: Int = 0,
        activeLeases: Int = 0,
        thermalState: WazirThermalState = .nominal,
        powerConsumptionWatts: Double? = nil,
        networkLatencyMs: Double? = nil,
        lastSuccessfulProbe: Date? = Date(),
        telemetryTimestamp: Date = Date(),
        lifecycleState: WazirNodeLifecycleState = .available,
        isLocal: Bool = false,
        isUnifiedMemory: Bool = false,
        isCloudProvider: Bool = false,
        tdpWattsFallback: Double = 150.0
    ) {
        self.physicalNodeID = physicalNodeID
        self.hostAliases = hostAliases
        self.workerID = workerID
        self.operatingSystem = operatingSystem
        self.architecture = architecture
        self.hardwareIdentity = hardwareIdentity
        self.authorizationStatus = authorizationStatus
        self.lastHeartbeat = lastHeartbeat
        self.nodeHealth = nodeHealth
        self.workerHealth = workerHealth
        self.endpointHealth = endpointHealth
        self.gpuInventory = gpuInventory
        self.totalMemoryMB = totalMemoryMB
        self.availableMemoryMB = availableMemoryMB
        self.totalVRAMMB = totalVRAMMB
        self.availableVRAMMB = availableVRAMMB
        self.reservedMemoryMB = reservedMemoryMB
        self.reservedVRAMMB = reservedVRAMMB
        self.loadedModels = loadedModels
        self.availableModels = availableModels
        self.inferenceCapacity = inferenceCapacity
        self.executionCapacity = executionCapacity
        self.queueDepth = queueDepth
        self.activeLeases = activeLeases
        self.thermalState = thermalState
        self.powerConsumptionWatts = powerConsumptionWatts
        self.networkLatencyMs = networkLatencyMs
        self.lastSuccessfulProbe = lastSuccessfulProbe
        self.telemetryTimestamp = telemetryTimestamp
        self.lifecycleState = lifecycleState
        self.isLocal = isLocal
        self.isUnifiedMemory = isUnifiedMemory
        self.isCloudProvider = isCloudProvider
        self.tdpWattsFallback = tdpWattsFallback
    }

    /// Computes unified vs discrete memory accounting without double-counting unified pools.
    public func memoryAccounting() -> WazirMemoryAccountingSummary {
        if isUnifiedMemory {
            let sharedPoolTotal = max(totalMemoryMB, totalVRAMMB)
            let sharedAvailableBase = min(
                availableMemoryMB,
                availableVRAMMB > 0 ? availableVRAMMB : availableMemoryMB
            )
            let combinedReserved = reservedMemoryMB + reservedVRAMMB
            let effectiveAvailable = max(0, sharedAvailableBase - combinedReserved)
            return WazirMemoryAccountingSummary(
                isUnifiedMemory: true,
                effectiveTotalPoolMB: sharedPoolTotal,
                effectiveAvailableSystemMB: effectiveAvailable,
                effectiveAvailableVRAMMB: effectiveAvailable
            )
        } else {
            let effectiveSystem = max(0, availableMemoryMB - reservedMemoryMB)
            let effectiveVRAM = max(0, availableVRAMMB - reservedVRAMMB)
            return WazirMemoryAccountingSummary(
                isUnifiedMemory: false,
                effectiveTotalPoolMB: totalMemoryMB + totalVRAMMB,
                effectiveAvailableSystemMB: effectiveSystem,
                effectiveAvailableVRAMMB: effectiveVRAM
            )
        }
    }

    /// Latest freshness anchor across heartbeat, probe, and telemetry timestamps.
    public var freshnessAnchor: Date {
        let candidates = [lastHeartbeat, lastSuccessfulProbe, telemetryTimestamp].compactMap { $0 }
        return candidates.max() ?? telemetryTimestamp
    }
}

/// Authoritative live resource registry enforcing freshness thresholds and memory accounting.
public actor WazirLiveResourceRegistry {
    public let pollIntervalSeconds: Double
    private var nodesByWorkerID: [String: WazirLiveNodeRecord] = [:]

    /// Dead-worker exclusion threshold derived from `pollIntervalSeconds` (default 10s -> 30s), capped at <= 30s.
    public var deadWorkerExclusionSeconds: Double {
        let derived = max(pollIntervalSeconds, pollIntervalSeconds * 3.0)
        return min(30.0, derived)
    }

    public init(pollIntervalSeconds: Double = 10.0) {
        self.pollIntervalSeconds = max(1.0, pollIntervalSeconds)
    }

    public func registerOrUpdate(_ node: WazirLiveNodeRecord) {
        nodesByWorkerID[node.workerID] = node
    }

    public func node(workerID: String) -> WazirLiveNodeRecord? {
        nodesByWorkerID[workerID]
    }

    public func allNodes() -> [WazirLiveNodeRecord] {
        Array(nodesByWorkerID.values).sorted { $0.workerID < $1.workerID }
    }

    public func isFresh(_ node: WazirLiveNodeRecord, at now: Date = Date()) -> Bool {
        let age = now.timeIntervalSince(node.freshnessAnchor)
        return age >= -5.0 && age <= deadWorkerExclusionSeconds
    }

    /// Returns only live, fresh nodes (excluding dead/stale workers > `deadWorkerExclusionSeconds`).
    public func liveNodes(at now: Date = Date()) -> [WazirLiveNodeRecord] {
        allNodes().filter { isFresh($0, at: now) && $0.lifecycleState != .offline }
    }

    /// Marks stale workers as `OFFLINE` when their freshness exceeds `deadWorkerExclusionSeconds`.
    @discardableResult
    public func sweepStaleNodes(at now: Date = Date()) -> [String] {
        var markedOffline: [String] = []
        for (workerID, var node) in nodesByWorkerID {
            if !isFresh(node, at: now) && node.lifecycleState != .offline {
                node.lifecycleState = .offline
                nodesByWorkerID[workerID] = node
                markedOffline.append(workerID)
            }
        }
        return markedOffline.sorted()
    }

    public func reserveCapacity(
        workerID: String,
        memoryMB: Double,
        vramMB: Double,
        leases: Int = 1
    ) {
        guard var node = nodesByWorkerID[workerID] else { return }
        node.reservedMemoryMB += max(0, memoryMB)
        node.reservedVRAMMB += max(0, vramMB)
        node.activeLeases += max(0, leases)
        nodesByWorkerID[workerID] = node
    }

    public func releaseCapacity(
        workerID: String,
        memoryMB: Double,
        vramMB: Double,
        leases: Int = 1
    ) {
        guard var node = nodesByWorkerID[workerID] else { return }
        node.reservedMemoryMB = max(0, node.reservedMemoryMB - max(0, memoryMB))
        node.reservedVRAMMB = max(0, node.reservedVRAMMB - max(0, vramMB))
        node.activeLeases = max(0, node.activeLeases - max(0, leases))
        nodesByWorkerID[workerID] = node
    }
}

// MARK: - 2. C12, C13, C14 Security & Context Gate

public enum WazirSecurityClassification: String, Codable, Sendable, CaseIterable, Equatable {
    case publicOpen = "PUBLIC"
    case internalStandard = "INTERNAL"
    case privateRestricted = "PRIVATE"
    case unknown = "UNKNOWN"
}

/// §15 All 14 immutable context fields required prior to dispatch.
public struct WazirImmutableContext: Codable, Sendable, Equatable {
    public var projectID: String
    public var repositoryID: String
    public var repositoryFingerprint: String
    public var repositoryRoot: String
    public var branch: String
    public var commitSHA: String
    public var worktreeID: String
    public var runID: String
    public var taskID: String
    public var parentTaskID: String?
    public var contextVersion: String
    public var instructionVersion: String
    public var securityClassification: WazirSecurityClassification
    public var policyVersion: String

    enum CodingKeys: String, CodingKey {
        case projectID = "project_id"
        case repositoryID = "repository_id"
        case repositoryFingerprint = "repository_fingerprint"
        case repositoryRoot = "repository_root"
        case branch
        case commitSHA = "commit_sha"
        case worktreeID = "worktree_id"
        case runID = "run_id"
        case taskID = "task_id"
        case parentTaskID = "parent_task_id"
        case contextVersion = "context_version"
        case instructionVersion = "instruction_version"
        case securityClassification = "security_classification"
        case policyVersion = "policy_version"
    }

    public init(
        projectID: String,
        repositoryID: String,
        repositoryFingerprint: String,
        repositoryRoot: String,
        branch: String,
        commitSHA: String,
        worktreeID: String,
        runID: String,
        taskID: String,
        parentTaskID: String? = nil,
        contextVersion: String,
        instructionVersion: String,
        securityClassification: WazirSecurityClassification,
        policyVersion: String
    ) {
        self.projectID = projectID
        self.repositoryID = repositoryID
        self.repositoryFingerprint = repositoryFingerprint
        self.repositoryRoot = repositoryRoot
        self.branch = branch
        self.commitSHA = commitSHA
        self.worktreeID = worktreeID
        self.runID = runID
        self.taskID = taskID
        self.parentTaskID = parentTaskID
        self.contextVersion = contextVersion
        self.instructionVersion = instructionVersion
        self.securityClassification = securityClassification
        self.policyVersion = policyVersion
    }
}

/// Enforces C12, C13, C14 immutable context integrity and 🔒 private-task egress rules.
public enum WazirSecurityAndContextGate {
    public static let authorizedPrivateClusterIDs: Set<String> = ["dgx", "jetson", "studio", "rtx"]

    /// Automatic 🔒 detection helper. Fails closed by returning `.unknown` if explicit classification is `.unknown`
    /// or if both `text` is empty and `explicitClassification` is nil.
    public static func detectPrivateClassification(
        text: String,
        explicitClassification: WazirSecurityClassification? = nil
    ) -> WazirSecurityClassification {
        if explicitClassification == .unknown {
            return .unknown
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        let hasLockEmoji = text.contains("🔒")
        let privateKeywords = [
            "[private]",
            "confidential",
            "strictly private",
            "private-only",
            "local-only open-weight",
            "no cloud egress"
        ]
        if hasLockEmoji || privateKeywords.contains(where: { lower.contains($0) }) {
            return .privateRestricted
        }

        if let explicitClassification {
            return explicitClassification
        }
        if trimmed.isEmpty {
            return .unknown
        }
        return .internalStandard
    }

    public static func validateClassification(_ classification: WazirSecurityClassification) throws {
        if classification == .unknown {
            throw WazirRegistryAuthorityError.unknownSecurityClassification
        }
    }

    public static func validateContext(_ context: WazirImmutableContext) throws {
        try validateClassification(context.securityClassification)

        let requiredFields: [(String, String)] = [
            ("project_id", context.projectID),
            ("repository_id", context.repositoryID),
            ("repository_fingerprint", context.repositoryFingerprint),
            ("repository_root", context.repositoryRoot),
            ("branch", context.branch),
            ("commit_sha", context.commitSHA),
            ("worktree_id", context.worktreeID),
            ("run_id", context.runID),
            ("task_id", context.taskID),
            ("context_version", context.contextVersion),
            ("instruction_version", context.instructionVersion),
            ("policy_version", context.policyVersion)
        ]

        for (name, value) in requiredFields {
            if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw WazirRegistryAuthorityError.invalidImmutableContext(reason: "Missing required field '\(name)'.")
            }
        }
    }

    public static func isAuthorizedPrivateWorker(_ node: WazirLiveNodeRecord) -> Bool {
        guard !node.isLocal, !node.isCloudProvider else { return false }
        let identifiers = ([node.workerID, node.physicalNodeID] + node.hostAliases).map { $0.lowercased() }
        return identifiers.contains { candidate in
            authorizedPrivateClusterIDs.contains { cluster in
                candidate == cluster || candidate.hasPrefix("\(cluster)-") || candidate.hasPrefix("\(cluster)_")
            }
        }
    }
}

// MARK: - 3. C02, C03, C15, C18, C20 Scheduler Authority

public enum WazirWorkloadKind: String, Codable, Sendable, Equatable {
    case inference = "INFERENCE"
    case execution = "EXECUTION"
}

public struct WazirSchedulingRequest: Codable, Sendable, Equatable {
    public var context: WazirImmutableContext
    public var taskPromptText: String
    public var workloadKind: WazirWorkloadKind
    public var requiredOS: String?
    public var requiredArchitecture: String?
    public var requiredModel: String?
    public var requiredMemoryMB: Double
    public var requiredVRAMMB: Double
    public var estimatedDurationSeconds: Double
    public var worstCaseTokens: Int

    public init(
        context: WazirImmutableContext,
        taskPromptText: String = "",
        workloadKind: WazirWorkloadKind = .inference,
        requiredOS: String? = nil,
        requiredArchitecture: String? = nil,
        requiredModel: String? = nil,
        requiredMemoryMB: Double = 0,
        requiredVRAMMB: Double = 0,
        estimatedDurationSeconds: Double = 60.0,
        worstCaseTokens: Int = 0
    ) {
        self.context = context
        self.taskPromptText = taskPromptText
        self.workloadKind = workloadKind
        self.requiredOS = requiredOS
        self.requiredArchitecture = requiredArchitecture
        self.requiredModel = requiredModel
        self.requiredMemoryMB = requiredMemoryMB
        self.requiredVRAMMB = requiredVRAMMB
        self.estimatedDurationSeconds = estimatedDurationSeconds
        self.worstCaseTokens = worstCaseTokens
    }
}

public struct WazirDecisionInputs: Codable, Sendable, Equatable {
    public var taskID: String
    public var runID: String
    public var securityClassification: WazirSecurityClassification
    public var requiredOS: String?
    public var requiredArchitecture: String?
    public var requiredMemoryMB: Double
    public var requiredVRAMMB: Double
    public var estimatedDurationSeconds: Double
    public var policyVersion: String

    enum CodingKeys: String, CodingKey {
        case taskID = "task_id"
        case runID = "run_id"
        case securityClassification = "security_classification"
        case requiredOS = "required_os"
        case requiredArchitecture = "required_architecture"
        case requiredMemoryMB = "required_memory_mb"
        case requiredVRAMMB = "required_vram_mb"
        case estimatedDurationSeconds = "estimated_duration_seconds"
        case policyVersion = "policy_version"
    }
}

public struct WazirCandidateExclusion: Codable, Sendable, Equatable {
    public var workerID: String
    public var ruleCode: String
    public var reason: String

    enum CodingKeys: String, CodingKey {
        case workerID = "worker_id"
        case ruleCode = "rule_code"
        case reason
    }
}

public struct WazirDecisionReservations: Codable, Sendable, Equatable {
    public var memoryMB: Double
    public var vramMB: Double
    public var budgetTokens: Int
    public var fencingToken: UInt64?

    enum CodingKeys: String, CodingKey {
        case memoryMB = "memory_mb"
        case vramMB = "vram_mb"
        case budgetTokens = "budget_tokens"
        case fencingToken = "fencing_token"
    }
}

/// C20 Explainable scheduling decision record.
public struct WazirExplainableDecisionRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var inputs: WazirDecisionInputs
    public var candidates: [String]
    public var exclusions: [WazirCandidateExclusion]
    public var reservations: WazirDecisionReservations
    public var selection: String?
    public var policyVersion: String
    public var rationale: String
    public var energyEstimateWh: Double?
    public var decidedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case inputs
        case candidates
        case exclusions
        case reservations
        case selection
        case policyVersion = "policy_version"
        case rationale
        case energyEstimateWh = "energy_estimate_wh"
        case decidedAt = "decided_at"
    }
}

/// Authoritative scheduler enforcing C02, C03, C15, C18 (energy-aware), and C20 (explainable decisions).
public actor WazirSchedulerAuthority {
    private let registry: WazirLiveResourceRegistry
    private var decisionLog: [WazirExplainableDecisionRecord] = []

    public init(registry: WazirLiveResourceRegistry) {
        self.registry = registry
    }

    public func allDecisions() -> [WazirExplainableDecisionRecord] {
        decisionLog
    }

    /// C18 Energy estimate in Wh from measured `power_consumption` or `tdpWattsFallback`.
    public static func estimatedEnergyWh(for node: WazirLiveNodeRecord, durationSeconds: Double) -> Double {
        let watts: Double
        if let measured = node.powerConsumptionWatts, measured > 0 {
            watts = measured
        } else {
            watts = max(1.0, node.tdpWattsFallback)
        }
        return watts * (max(0.0, durationSeconds) / 3600.0)
    }

    /// Schedules a task against live workers, enforcing all C02/C03/C13/C15/C18/C20 rules.
    public func schedule(
        _ request: WazirSchedulingRequest,
        at now: Date = Date()
    ) async throws -> WazirExplainableDecisionRecord {
        try WazirSecurityAndContextGate.validateContext(request.context)
        let effectiveClassification = WazirSecurityAndContextGate.detectPrivateClassification(
            text: request.taskPromptText,
            explicitClassification: request.context.securityClassification
        )
        try WazirSecurityAndContextGate.validateClassification(effectiveClassification)

        let nodes = await registry.allNodes()
        var exclusions: [WazirCandidateExclusion] = []
        var eligible: [(node: WazirLiveNodeRecord, energyWh: Double)] = []

        for node in nodes {
            if let exclusion = await evaluateExclusion(node: node, request: request, classification: effectiveClassification, at: now) {
                exclusions.append(exclusion)
                continue
            }
            let energy = Self.estimatedEnergyWh(for: node, durationSeconds: request.estimatedDurationSeconds)
            eligible.append((node, energy))
        }

        let inputs = WazirDecisionInputs(
            taskID: request.context.taskID,
            runID: request.context.runID,
            securityClassification: effectiveClassification,
            requiredOS: request.requiredOS,
            requiredArchitecture: request.requiredArchitecture,
            requiredMemoryMB: request.requiredMemoryMB,
            requiredVRAMMB: request.requiredVRAMMB,
            estimatedDurationSeconds: request.estimatedDurationSeconds,
            policyVersion: request.context.policyVersion
        )

        eligible.sort { lhs, rhs in
            if abs(lhs.energyWh - rhs.energyWh) > 1e-6 {
                return lhs.energyWh < rhs.energyWh
            }
            if lhs.node.queueDepth != rhs.node.queueDepth {
                return lhs.node.queueDepth < rhs.node.queueDepth
            }
            let lhsLatency = lhs.node.networkLatencyMs ?? Double.greatestFiniteMagnitude
            let rhsLatency = rhs.node.networkLatencyMs ?? Double.greatestFiniteMagnitude
            if lhsLatency != rhsLatency {
                return lhsLatency < rhsLatency
            }
            return lhs.node.workerID < rhs.node.workerID
        }

        guard let winner = eligible.first else {
            let record = WazirExplainableDecisionRecord(
                id: UUID().uuidString,
                inputs: inputs,
                candidates: nodes.map(\.workerID),
                exclusions: exclusions,
                reservations: WazirDecisionReservations(
                    memoryMB: 0,
                    vramMB: 0,
                    budgetTokens: 0,
                    fencingToken: nil
                ),
                selection: nil,
                policyVersion: request.context.policyVersion,
                rationale: "No eligible worker satisfied all C02/C03/C13/C15 constraints.",
                energyEstimateWh: nil,
                decidedAt: now
            )
            decisionLog.append(record)
            throw WazirRegistryAuthorityError.noEligibleWorker(reasons: exclusions.map { "\($0.workerID): \($0.reason)" })
        }

        await registry.reserveCapacity(
            workerID: winner.node.workerID,
            memoryMB: request.requiredMemoryMB,
            vramMB: request.requiredVRAMMB,
            leases: 1
        )

        let record = WazirExplainableDecisionRecord(
            id: UUID().uuidString,
            inputs: inputs,
            candidates: nodes.map(\.workerID),
            exclusions: exclusions,
            reservations: WazirDecisionReservations(
                memoryMB: request.requiredMemoryMB,
                vramMB: request.requiredVRAMMB,
                budgetTokens: request.worstCaseTokens,
                fencingToken: nil
            ),
            selection: winner.node.workerID,
            policyVersion: request.context.policyVersion,
            rationale: String(
                format: "Selected '%@' with lowest estimated energy %.4f Wh/task (queueDepth=%d, classification=%@).",
                winner.node.workerID,
                winner.energyWh,
                winner.node.queueDepth,
                effectiveClassification.rawValue
            ),
            energyEstimateWh: winner.energyWh,
            decidedAt: now
        )
        decisionLog.append(record)
        return record
    }

    private func evaluateExclusion(
        node: WazirLiveNodeRecord,
        request: WazirSchedulingRequest,
        classification: WazirSecurityClassification,
        at now: Date
    ) async -> WazirCandidateExclusion? {
        let lowerID = node.workerID.lowercased()
        let lowerAliases = node.hostAliases.map { $0.lowercased() }
        if node.isLocal || lowerID == "macbook" || lowerAliases.contains("macbook") || lowerAliases.contains("localhost") || lowerAliases.contains("127.0.0.1") {
            return WazirCandidateExclusion(workerID: node.workerID, ruleCode: "C19_LOCAL_CONTROL_PLANE", reason: "Local control-plane MacBook excluded from worker execution.")
        }

        if node.authorizationStatus != .authorized {
            return WazirCandidateExclusion(workerID: node.workerID, ruleCode: "C02_UNAUTHORIZED", reason: "Worker authorization status is \(node.authorizationStatus.rawValue).")
        }

        let isFresh = await registry.isFresh(node, at: now)
        if !isFresh {
            return WazirCandidateExclusion(workerID: node.workerID, ruleCode: "C01_STALE_TELEMETRY", reason: "Worker telemetry exceeded dead-worker exclusion threshold.")
        }

        let schedulableStates: Set<WazirNodeLifecycleState> = [.available, .busy, .degraded]
        if !schedulableStates.contains(node.lifecycleState) {
            return WazirCandidateExclusion(workerID: node.workerID, ruleCode: "C02_LIFECYCLE_STATE", reason: "Worker lifecycle state is \(node.lifecycleState.rawValue).")
        }

        if classification == .privateRestricted && !WazirSecurityAndContextGate.isAuthorizedPrivateWorker(node) {
            return WazirCandidateExclusion(workerID: node.workerID, ruleCode: "C13_PRIVATE_EGRESS_DENIED", reason: "🔒 Private task requires authorized LAN/Tailscale open-weight worker (dgx, jetson, studio, rtx).")
        }

        if let reqOS = request.requiredOS, reqOS.caseInsensitiveCompare(node.operatingSystem) != .orderedSame {
            return WazirCandidateExclusion(workerID: node.workerID, ruleCode: "C09_OS_MISMATCH", reason: "Required OS '\(reqOS)' does not match '\(node.operatingSystem)'.")
        }

        if let reqArch = request.requiredArchitecture, reqArch.caseInsensitiveCompare(node.architecture) != .orderedSame {
            return WazirCandidateExclusion(workerID: node.workerID, ruleCode: "C09_ARCH_MISMATCH", reason: "Required arch '\(reqArch)' does not match '\(node.architecture)'.")
        }

        if let reqModel = request.requiredModel {
            let hasModel = node.loadedModels.contains(reqModel) || node.availableModels.contains(reqModel)
            if !hasModel {
                return WazirCandidateExclusion(workerID: node.workerID, ruleCode: "C02_MODEL_UNAVAILABLE", reason: "Required model '\(reqModel)' not available on worker.")
            }
        }

        let accounting = node.memoryAccounting()
        if accounting.effectiveAvailableSystemMB < request.requiredMemoryMB {
            return WazirCandidateExclusion(workerID: node.workerID, ruleCode: "C02_UNDER_CAPACITY_MEMORY", reason: "Available memory \(accounting.effectiveAvailableSystemMB) MB < required \(request.requiredMemoryMB) MB.")
        }
        if accounting.effectiveAvailableVRAMMB < request.requiredVRAMMB {
            return WazirCandidateExclusion(workerID: node.workerID, ruleCode: "C02_UNDER_CAPACITY_VRAM", reason: "Available VRAM \(accounting.effectiveAvailableVRAMMB) MB < required \(request.requiredVRAMMB) MB.")
        }

        let capacityLimit = request.workloadKind == .inference ? node.inferenceCapacity : node.executionCapacity
        if node.activeLeases >= capacityLimit {
            return WazirCandidateExclusion(workerID: node.workerID, ruleCode: "C02_CAPACITY_SATURATED", reason: "Active leases (\(node.activeLeases)) >= capacity (\(capacityLimit)).")
        }

        return nil
    }
}

// MARK: - 4. C04, C05, C06 Hierarchical Budget Ledger

/// 10-level budget hierarchy.
public enum WazirBudgetHierarchyLevel: String, Codable, Sendable, CaseIterable, Equatable {
    case organization = "organization"
    case provider = "provider"
    case account = "account"
    case project = "project"
    case run = "run"
    case parentAgent = "parent_agent"
    case subagent = "subagent"
    case task = "task"
    case request = "request"
    case retry = "retry"
}

/// 5 cost classes for token accounting.
public enum WazirCostClass: String, Codable, Sendable, CaseIterable, Equatable {
    case actual = "ACTUAL"
    case estimated = "ESTIMATED"
    case unknown = "UNKNOWN"
    case unsupported = "UNSUPPORTED"
    case unmeasurable = "UNMEASURABLE"
}

/// All 12 token accounting fields.
public struct WazirTokenUsageRecord: Codable, Sendable, Equatable {
    public var inputTokens: Int
    public var outputTokens: Int
    public var cachedInputTokens: Int
    public var cacheWriteTokens: Int
    public var reasoningTokensIfReported: Int?
    public var retryTokens: Int
    public var reservedTokens: Int
    public var actualTokens: Int
    public var releasedTokens: Int
    public var totalTokens: Int
    public var usageSource: String
    public var usageConfidence: Double

    enum CodingKeys: String, CodingKey {
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cachedInputTokens = "cached_input_tokens"
        case cacheWriteTokens = "cache_write_tokens"
        case reasoningTokensIfReported = "reasoning_tokens_if_reported"
        case retryTokens = "retry_tokens"
        case reservedTokens = "reserved_tokens"
        case actualTokens = "actual_tokens"
        case releasedTokens = "released_tokens"
        case totalTokens = "total_tokens"
        case usageSource = "usage_source"
        case usageConfidence = "usage_confidence"
    }

    public init(
        inputTokens: Int = 0,
        outputTokens: Int = 0,
        cachedInputTokens: Int = 0,
        cacheWriteTokens: Int = 0,
        reasoningTokensIfReported: Int? = nil,
        retryTokens: Int = 0,
        reservedTokens: Int = 0,
        actualTokens: Int = 0,
        releasedTokens: Int = 0,
        totalTokens: Int? = nil,
        usageSource: String = "runtime",
        usageConfidence: Double = 1.0
    ) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cachedInputTokens = cachedInputTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.reasoningTokensIfReported = reasoningTokensIfReported
        self.retryTokens = retryTokens
        self.reservedTokens = reservedTokens
        self.actualTokens = actualTokens
        self.releasedTokens = releasedTokens
        self.totalTokens = totalTokens ?? (inputTokens + outputTokens + retryTokens + (reasoningTokensIfReported ?? 0))
        self.usageSource = usageSource
        self.usageConfidence = usageConfidence
    }
}

public struct WazirBudgetScope: Codable, Sendable, Equatable {
    public var bindings: [WazirBudgetHierarchyLevel: String]

    public init(bindings: [WazirBudgetHierarchyLevel: String]) {
        self.bindings = bindings
    }

    public init(
        organization: String? = nil,
        provider: String? = nil,
        account: String? = nil,
        project: String? = nil,
        run: String? = nil,
        parentAgent: String? = nil,
        subagent: String? = nil,
        task: String? = nil,
        request: String? = nil,
        retry: String? = nil
    ) {
        var map: [WazirBudgetHierarchyLevel: String] = [:]
        if let organization { map[.organization] = organization }
        if let provider { map[.provider] = provider }
        if let account { map[.account] = account }
        if let project { map[.project] = project }
        if let run { map[.run] = run }
        if let parentAgent { map[.parentAgent] = parentAgent }
        if let subagent { map[.subagent] = subagent }
        if let task { map[.task] = task }
        if let request { map[.request] = request }
        if let retry { map[.retry] = retry }
        self.bindings = map
    }

    public func scopedPairs() -> [(level: WazirBudgetHierarchyLevel, id: String)] {
        WazirBudgetHierarchyLevel.allCases.compactMap { level in
            guard let id = bindings[level], !id.isEmpty else { return nil }
            return (level, id)
        }
    }
}

public struct WazirHierarchicalBudgetReservation: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var scope: WazirBudgetScope
    public var reservedTokens: Int
    public var costClass: WazirCostClass
    public var settled: Bool
    public var createdAt: Date

    public init(
        id: String = UUID().uuidString,
        scope: WazirBudgetScope,
        reservedTokens: Int,
        costClass: WazirCostClass,
        settled: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.scope = scope
        self.reservedTokens = reservedTokens
        self.costClass = costClass
        self.settled = settled
        self.createdAt = createdAt
    }
}

private struct WazirBudgetLedgerSnapshot: Codable, Sendable {
    var caps: [String: Int]
    var consumed: [String: Int]
    var reserved: [String: Int]
    var reservations: [String: WazirHierarchicalBudgetReservation]
    var taskCarryForward: [String: Int]
}

/// Persisted hierarchical budget ledger enforcing atomic pre-dispatch worst-case reservations (C04-C06).
public actor WazirHierarchicalBudgetLedger {
    public static let storageNamespace = "wazir_budget_ledger"
    private static let snapshotRecordID = "ledger_state"

    private let storage: FleetStorage
    private var caps: [String: Int] = [:]
    private var consumed: [String: Int] = [:]
    private var reserved: [String: Int] = [:]
    private var reservations: [String: WazirHierarchicalBudgetReservation] = [:]
    private var taskCarryForward: [String: Int] = [:]

    public init(storage: FleetStorage) {
        self.storage = storage
        if let loaded = try? storage.load(
            WazirBudgetLedgerSnapshot.self,
            namespace: Self.storageNamespace,
            id: Self.snapshotRecordID
        ) {
            self.caps = loaded.caps
            self.consumed = loaded.consumed
            self.reserved = loaded.reserved
            self.reservations = loaded.reservations
            self.taskCarryForward = loaded.taskCarryForward
        }
    }

    private func compositeKey(level: WazirBudgetHierarchyLevel, id: String) -> String {
        "\(level.rawValue)::\(id)"
    }

    public func setCap(level: WazirBudgetHierarchyLevel, id: String, maxTokens: Int) throws {
        caps[compositeKey(level: level, id: id)] = max(0, maxTokens)
        try persist()
    }

    public func consumedTokens(level: WazirBudgetHierarchyLevel, id: String) -> Int {
        consumed[compositeKey(level: level, id: id)] ?? 0
    }

    public func reservedTokens(level: WazirBudgetHierarchyLevel, id: String) -> Int {
        reserved[compositeKey(level: level, id: id)] ?? 0
    }

    /// Atomically checks all hierarchy levels in `scope` and reserves `worstCaseTokens` if none exceed their cap.
    public func reservePreDispatch(
        scope: WazirBudgetScope,
        worstCaseTokens: Int,
        costClass: WazirCostClass = .estimated
    ) throws -> WazirHierarchicalBudgetReservation {
        let requested = max(0, worstCaseTokens)
        let pairs = scope.scopedPairs()

        for pair in pairs {
            let key = compositeKey(level: pair.level, id: pair.id)
            if let cap = caps[key] {
                let used = (consumed[key] ?? 0) + (reserved[key] ?? 0)
                let available = max(0, cap - used)
                if requested > available {
                    throw WazirRegistryAuthorityError.budgetExceeded(
                        level: pair.level,
                        scopeID: pair.id,
                        requested: requested,
                        available: available
                    )
                }
            }
        }

        for pair in pairs {
            let key = compositeKey(level: pair.level, id: pair.id)
            reserved[key, default: 0] += requested
        }

        let reservation = WazirHierarchicalBudgetReservation(
            scope: scope,
            reservedTokens: requested,
            costClass: costClass
        )
        reservations[reservation.id] = reservation
        try persist()
        return reservation
    }

    /// Settles a pre-dispatch reservation with actual token usage and releases unused reservation.
    @discardableResult
    public func settleReservation(
        reservationID: String,
        usage: WazirTokenUsageRecord,
        costClass: WazirCostClass = .actual
    ) throws -> WazirTokenUsageRecord {
        guard var reservation = reservations[reservationID] else {
            throw WazirRegistryAuthorityError.reservationNotFound(id: reservationID)
        }
        guard !reservation.settled else {
            return usage
        }

        let actual = max(0, usage.actualTokens > 0 ? usage.actualTokens : usage.totalTokens)
        let released = max(0, reservation.reservedTokens - actual)

        for pair in reservation.scope.scopedPairs() {
            let key = compositeKey(level: pair.level, id: pair.id)
            reserved[key] = max(0, (reserved[key] ?? 0) - reservation.reservedTokens)
            consumed[key, default: 0] += actual
        }

        if let taskID = reservation.scope.bindings[.task] {
            taskCarryForward[taskID, default: 0] += actual
        }

        reservation.settled = true
        reservation.costClass = costClass
        reservations[reservationID] = reservation
        try persist()

        var settledUsage = usage
        settledUsage.reservedTokens = reservation.reservedTokens
        settledUsage.actualTokens = actual
        settledUsage.releasedTokens = released
        return settledUsage
    }

    /// Returns carried-forward consumed budget for a resumed task.
    public func carriedForwardTokens(taskID: String) -> Int {
        taskCarryForward[taskID] ?? 0
    }

    private func persist() throws {
        let snapshot = WazirBudgetLedgerSnapshot(
            caps: caps,
            consumed: consumed,
            reserved: reserved,
            reservations: reservations,
            taskCarryForward: taskCarryForward
        )
        try storage.save(snapshot, namespace: Self.storageNamespace, id: Self.snapshotRecordID)
    }
}

// MARK: - 5. C07, C08, C09, C10, C11 Durable Lease & Recovery Coordinator

/// §12 All 15 failure classes.
public enum WazirFailureClass: String, Codable, Sendable, CaseIterable, Equatable {
    case workerCrash = "WORKER_CRASH"
    case leaseExpired = "LEASE_EXPIRED"
    case fencingTokenStale = "FENCING_TOKEN_STALE"
    case networkPartition = "NETWORK_PARTITION"
    case heartbeatTimeout = "HEARTBEAT_TIMEOUT"
    case inferenceEndpointError = "INFERENCE_ENDPOINT_ERROR"
    case outOfMemory = "OUT_OF_MEMORY"
    case outOfVRAM = "OUT_OF_VRAM"
    case thermalThrottle = "THERMAL_THROTTLE"
    case budgetExceeded = "BUDGET_EXCEEDED"
    case policyViolation = "POLICY_VIOLATION"
    case contextMismatch = "CONTEXT_MISMATCH"
    case nonPortableCheckpoint = "NON_PORTABLE_CHECKPOINT"
    case toolchainMissing = "TOOLCHAIN_MISSING"
    case unknownOutcome = "UNKNOWN_OUTCOME"
}

public enum WazirDurableLeaseState: String, Codable, Sendable, Equatable {
    case active = "ACTIVE"
    case released = "RELEASED"
    case expired = "EXPIRED"
    case fencedOut = "FENCED_OUT"
}

public struct WazirDurableLease: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var workerID: String
    public var taskID: String
    public var runID: String
    public var fencingToken: UInt64
    public var state: WazirDurableLeaseState
    public var acquiredAt: Date
    public var expiresAt: Date

    public init(
        id: String = UUID().uuidString,
        workerID: String,
        taskID: String,
        runID: String,
        fencingToken: UInt64,
        state: WazirDurableLeaseState = .active,
        acquiredAt: Date = Date(),
        expiresAt: Date
    ) {
        self.id = id
        self.workerID = workerID
        self.taskID = taskID
        self.runID = runID
        self.fencingToken = fencingToken
        self.state = state
        self.acquiredAt = acquiredAt
        self.expiresAt = expiresAt
    }
}

public struct WazirPortableCheckpoint: Codable, Sendable, Equatable {
    public var checkpointID: String
    public var taskID: String
    public var runID: String
    public var os: String
    public var architecture: String
    public var requiredToolchain: [String]
    public var fencingToken: UInt64
    public var payloadDigest: String
    public var createdAt: Date

    public init(
        checkpointID: String = UUID().uuidString,
        taskID: String,
        runID: String,
        os: String,
        architecture: String,
        requiredToolchain: [String] = [],
        fencingToken: UInt64,
        payloadDigest: String,
        createdAt: Date = Date()
    ) {
        self.checkpointID = checkpointID
        self.taskID = taskID
        self.runID = runID
        self.os = os
        self.architecture = architecture
        self.requiredToolchain = requiredToolchain
        self.fencingToken = fencingToken
        self.payloadDigest = payloadDigest
        self.createdAt = createdAt
    }
}

public struct WazirUnknownOutcomeRecord: Codable, Sendable, Equatable {
    public var taskID: String
    public var leaseID: String?
    public var reason: String
    public var recordedAt: Date
    public var reconciled: Bool
    public var reconciledBy: String?
    public var outcomeNote: String?
}

private struct WazirLeaseStoreSnapshot: Codable, Sendable {
    var maxFencingToken: UInt64
    var leases: [String: WazirDurableLease]
    var unknownOutcomes: [String: WazirUnknownOutcomeRecord]
}

/// Manages monotonic persistent fencing tokens, durable leases, checkpoint portability, and C11 replay blocking.
public actor WazirDurableLeaseAndRecoveryCoordinator {
    public static let storageNamespace = "wazir_durable_leases"
    private static let snapshotRecordID = "lease_coordinator_state"

    private let storage: FleetStorage
    private var maxFencingToken: UInt64 = 0
    private var leases: [String: WazirDurableLease] = [:]
    private var unknownOutcomes: [String: WazirUnknownOutcomeRecord] = [:]

    public init(storage: FleetStorage) {
        self.storage = storage
        if let loaded = try? storage.load(
            WazirLeaseStoreSnapshot.self,
            namespace: Self.storageNamespace,
            id: Self.snapshotRecordID
        ) {
            let maxFromLeases = loaded.leases.values.map(\.fencingToken).max() ?? 0
            self.maxFencingToken = max(loaded.maxFencingToken, maxFromLeases)
            self.leases = loaded.leases
            self.unknownOutcomes = loaded.unknownOutcomes
        }
    }

    public func currentMaxFencingToken() -> UInt64 {
        maxFencingToken
    }

    public func acquireLease(
        workerID: String,
        taskID: String,
        runID: String,
        ttlSeconds: TimeInterval = 60.0,
        at now: Date = Date()
    ) throws -> WazirDurableLease {
        try ensureReplayAllowed(taskID: taskID)

        maxFencingToken &+= 1
        let lease = WazirDurableLease(
            workerID: workerID,
            taskID: taskID,
            runID: runID,
            fencingToken: maxFencingToken,
            state: .active,
            acquiredAt: now,
            expiresAt: now.addingTimeInterval(max(1.0, ttlSeconds))
        )
        leases[lease.id] = lease
        try persist()
        return lease
    }

    public func validateLease(
        leaseID: String,
        fencingToken: UInt64,
        workerID: String,
        at now: Date = Date()
    ) throws {
        guard var lease = leases[leaseID] else {
            throw WazirRegistryAuthorityError.leaseNotFoundOrExpired(leaseID: leaseID)
        }
        if lease.workerID != workerID {
            throw WazirRegistryAuthorityError.leaseWorkerMismatch(leaseID: leaseID, expected: lease.workerID, actual: workerID)
        }
        if fencingToken < lease.fencingToken || (fencingToken < maxFencingToken && lease.fencingToken != fencingToken) {
            throw WazirRegistryAuthorityError.staleFencingToken(provided: fencingToken, currentMax: maxFencingToken)
        }
        if fencingToken != lease.fencingToken {
            throw WazirRegistryAuthorityError.staleFencingToken(provided: fencingToken, currentMax: lease.fencingToken)
        }
        if lease.state != .active || lease.expiresAt <= now {
            if lease.state == .active && lease.expiresAt <= now {
                lease.state = .expired
                leases[leaseID] = lease
                try? persist()
            }
            throw WazirRegistryAuthorityError.leaseNotFoundOrExpired(leaseID: leaseID)
        }
    }

    public func releaseLease(leaseID: String, fencingToken: UInt64, workerID: String, at now: Date = Date()) throws {
        try validateLease(leaseID: leaseID, fencingToken: fencingToken, workerID: workerID, at: now)
        if var lease = leases[leaseID] {
            lease.state = .released
            leases[leaseID] = lease
            try persist()
        }
    }

    /// C09 Portable checkpoint validation blocking non-portable cross-machine handoff.
    public func validateCheckpointHandoff(
        _ checkpoint: WazirPortableCheckpoint,
        targetNode: WazirLiveNodeRecord,
        availableToolchains: Set<String> = []
    ) throws {
        if checkpoint.os.caseInsensitiveCompare(targetNode.operatingSystem) != .orderedSame {
            throw WazirRegistryAuthorityError.nonPortableCheckpoint(
                reason: "Checkpoint OS '\(checkpoint.os)' cannot hand off to target '\(targetNode.workerID)' (\(targetNode.operatingSystem))."
            )
        }
        if checkpoint.architecture.caseInsensitiveCompare(targetNode.architecture) != .orderedSame {
            throw WazirRegistryAuthorityError.nonPortableCheckpoint(
                reason: "Checkpoint architecture '\(checkpoint.architecture)' cannot hand off to target '\(targetNode.workerID)' (\(targetNode.architecture))."
            )
        }
        for tool in checkpoint.requiredToolchain where !availableToolchains.contains(tool) {
            throw WazirRegistryAuthorityError.nonPortableCheckpoint(
                reason: "Required toolchain '\(tool)' is missing on target '\(targetNode.workerID)'."
            )
        }
    }

    /// C11 Records an unknown-outcome failure, blocking automatic replay until reconciled.
    public func recordUnknownOutcome(taskID: String, leaseID: String?, reason: String, at now: Date = Date()) throws {
        unknownOutcomes[taskID] = WazirUnknownOutcomeRecord(
            taskID: taskID,
            leaseID: leaseID,
            reason: reason,
            recordedAt: now,
            reconciled: false,
            reconciledBy: nil,
            outcomeNote: nil
        )
        try persist()
    }

    public func ensureReplayAllowed(taskID: String) throws {
        if let record = unknownOutcomes[taskID], !record.reconciled {
            throw WazirRegistryAuthorityError.unknownOutcomeReplayBlocked(taskID: taskID)
        }
    }

    public func reconcileUnknownOutcome(taskID: String, reconciledBy: String, outcomeNote: String) throws {
        guard var record = unknownOutcomes[taskID] else { return }
        record.reconciled = true
        record.reconciledBy = reconciledBy
        record.outcomeNote = outcomeNote
        unknownOutcomes[taskID] = record
        try persist()
    }

    private func persist() throws {
        let snapshot = WazirLeaseStoreSnapshot(
            maxFencingToken: maxFencingToken,
            leases: leases,
            unknownOutcomes: unknownOutcomes
        )
        try storage.save(snapshot, namespace: Self.storageNamespace, id: Self.snapshotRecordID)
    }
}

// MARK: - 6. §26 Execution Ledger

/// §26 All 10 execution ledger states.
public enum WazirExecutionLedgerState: String, Codable, Sendable, CaseIterable, Equatable {
    case planned = "PLANNED"
    case running = "RUNNING"
    case waitingForWorker = "WAITING_FOR_WORKER"
    case waitingForApproval = "WAITING_FOR_APPROVAL"
    case blocked = "BLOCKED"
    case implementedUnverified = "IMPLEMENTED-UNVERIFIED"
    case verified = "VERIFIED"
    case failed = "FAILED"
    case deferred = "DEFERRED"
    case merged = "MERGED"
}

/// §26 Execution ledger entry with all 17 fields.
public struct WazirExecutionLedgerEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { entryID }

    public var entryID: String
    public var runID: String
    public var taskID: String
    public var parentTaskID: String?
    public var projectID: String
    public var title: String
    public var state: WazirExecutionLedgerState
    public var assignedWorkerID: String?
    public var fencingToken: UInt64?
    public var securityClassification: WazirSecurityClassification
    public var policyVersion: String
    public var failureClass: WazirFailureClass?
    public var verificationEvidence: [String]
    public var decisionRecordID: String?
    public var estimatedEnergyWh: Double?
    public var createdAt: Date
    public var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case entryID = "entry_id"
        case runID = "run_id"
        case taskID = "task_id"
        case parentTaskID = "parent_task_id"
        case projectID = "project_id"
        case title
        case state
        case assignedWorkerID = "assigned_worker_id"
        case fencingToken = "fencing_token"
        case securityClassification = "security_classification"
        case policyVersion = "policy_version"
        case failureClass = "failure_class"
        case verificationEvidence = "verification_evidence"
        case decisionRecordID = "decision_record_id"
        case estimatedEnergyWh = "estimated_energy_wh"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(
        entryID: String = UUID().uuidString,
        runID: String,
        taskID: String,
        parentTaskID: String? = nil,
        projectID: String,
        title: String,
        state: WazirExecutionLedgerState = .planned,
        assignedWorkerID: String? = nil,
        fencingToken: UInt64? = nil,
        securityClassification: WazirSecurityClassification,
        policyVersion: String,
        failureClass: WazirFailureClass? = nil,
        verificationEvidence: [String] = [],
        decisionRecordID: String? = nil,
        estimatedEnergyWh: Double? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.entryID = entryID
        self.runID = runID
        self.taskID = taskID
        self.parentTaskID = parentTaskID
        self.projectID = projectID
        self.title = title
        self.state = state
        self.assignedWorkerID = assignedWorkerID
        self.fencingToken = fencingToken
        self.securityClassification = securityClassification
        self.policyVersion = policyVersion
        self.failureClass = failureClass
        self.verificationEvidence = verificationEvidence
        self.decisionRecordID = decisionRecordID
        self.estimatedEnergyWh = estimatedEnergyWh
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// Persisted §26 Execution Ledger Store with JSON export.
public actor WazirExecutionLedgerStore {
    public static let storageNamespace = "wazir_execution_ledger"

    private let storage: FleetStorage
    private var entriesByID: [String: WazirExecutionLedgerEntry] = [:]

    public init(storage: FleetStorage) {
        self.storage = storage
        let loaded = (try? storage.loadAll(WazirExecutionLedgerEntry.self, namespace: Self.storageNamespace)) ?? []
        for entry in loaded {
            entriesByID[entry.entryID] = entry
        }
    }

    public func upsert(_ entry: WazirExecutionLedgerEntry) throws {
        entriesByID[entry.entryID] = entry
        try storage.save(entry, namespace: Self.storageNamespace, id: entry.entryID)
    }

    public func updateState(
        entryID: String,
        state: WazirExecutionLedgerState,
        failureClass: WazirFailureClass? = nil,
        verificationEvidence: [String]? = nil,
        at now: Date = Date()
    ) throws -> WazirExecutionLedgerEntry {
        guard var entry = entriesByID[entryID] else {
            throw WazirRegistryAuthorityError.ledgerEntryNotFound(entryID: entryID)
        }
        entry.state = state
        if let failureClass {
            entry.failureClass = failureClass
        }
        if let verificationEvidence {
            entry.verificationEvidence = verificationEvidence
        }
        entry.updatedAt = now
        try upsert(entry)
        return entry
    }

    public func entry(entryID: String) -> WazirExecutionLedgerEntry? {
        entriesByID[entryID]
    }

    public func allEntries() -> [WazirExecutionLedgerEntry] {
        Array(entriesByID.values).sorted { $0.createdAt < $1.createdAt }
    }

    public func exportJSON(prettyPrinted: Bool = true) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if prettyPrinted {
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        }
        return try encoder.encode(allEntries())
    }

    public func exportJSONString(prettyPrinted: Bool = true) throws -> String {
        let data = try exportJSON(prettyPrinted: prettyPrinted)
        return String(data: data, encoding: .utf8) ?? "[]"
    }
}
