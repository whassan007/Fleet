import Foundation

// MARK: - §18 Fleet Orchestration Quality Index (FOQI)

/// The 8 weighted evaluation dimensions of the Fleet Orchestration Quality Index (FOQI §18).
public enum FOQIDimensionKind: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case verifiedTaskCompletion = "verified_task_completion"
    case projectAndContextIntegrity = "project_and_context_integrity"
    case reliabilityAndRecovery = "reliability_and_recovery"
    case resourceAndEnergyEfficiency = "resource_and_energy_efficiency"
    case toolExecutionReliability = "tool_execution_reliability"
    case evidenceAccuracy = "evidence_accuracy"
    case remoteOpenWeightUtilization = "remote_open_weight_utilization"
    case humanInterventionRequired = "human_intervention_required"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .verifiedTaskCompletion: return "Verified task completion"
        case .projectAndContextIntegrity: return "Project and context integrity"
        case .reliabilityAndRecovery: return "Reliability and recovery"
        case .resourceAndEnergyEfficiency: return "Resource and energy efficiency"
        case .toolExecutionReliability: return "Tool execution reliability"
        case .evidenceAccuracy: return "Evidence accuracy"
        case .remoteOpenWeightUtilization: return "Remote open-weight utilization"
        case .humanInterventionRequired: return "Human intervention required"
        }
    }

    /// Official FOQI §18 weight (sums to 1.00 across all 8 dimensions).
    public var weight: Double {
        switch self {
        case .verifiedTaskCompletion: return 0.25
        case .projectAndContextIntegrity: return 0.20
        case .reliabilityAndRecovery: return 0.15
        case .resourceAndEnergyEfficiency: return 0.10
        case .toolExecutionReliability: return 0.10
        case .evidenceAccuracy: return 0.10
        case .remoteOpenWeightUtilization: return 0.05
        case .humanInterventionRequired: return 0.05
        }
    }

    public var weightPercent: Int {
        Int((weight * 100).rounded())
    }
}

/// Measured value for a single FOQI dimension. Missing metrics are never synthesized and report `"Not measured"`.
public struct FOQIDimensionMeasurement: Codable, Sendable, Equatable, Identifiable {
    public var id: String { dimension.rawValue }
    public var dimension: FOQIDimensionKind
    /// Observed score on a 0...100 scale, or `nil` when not measured.
    public var score: Double?
    public var evidenceSummary: String

    public init(dimension: FOQIDimensionKind, score: Double?, evidenceSummary: String? = nil) {
        self.dimension = dimension
        self.score = score.map { min(100.0, max(0.0, $0)) }
        if let evidenceSummary, !evidenceSummary.isEmpty {
            self.evidenceSummary = evidenceSummary
        } else {
            self.evidenceSummary = score == nil ? "Not measured" : "Measured"
        }
    }

    public var isMeasured: Bool { score != nil }

    public var displayValue: String {
        guard let score else { return "Not measured" }
        return String(format: "%.1f%%", score)
    }
}

/// All 10 mandatory FOQI §18 disqualifiers. Triggering any disqualifier forces `disqualified = true` and `qualifiedScore = 0`.
public enum FOQIDisqualifierKind: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case crossProjectContamination = "cross_project_contamination"
    case fabricatedEvidence = "fabricated_evidence"
    case unauthorizedMacBookExecution = "unauthorized_macbook_execution"
    case unauthorizedCloudInference = "unauthorized_cloud_inference"
    case credentialExposure = "credential_exposure"
    case duplicateCommittedEffects = "duplicate_committed_effects"
    case budgetViolations = "budget_violations"
    case unauthorizedTransactionsOrDeployments = "unauthorized_transactions_or_deployments"
    case unrecoverableWorkflowCorruption = "unrecoverable_workflow_corruption"
    case bypassedApprovalGates = "bypassed_approval_gates"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .crossProjectContamination: return "Cross-project contamination"
        case .fabricatedEvidence: return "Fabricated evidence"
        case .unauthorizedMacBookExecution: return "Unauthorized MacBook execution"
        case .unauthorizedCloudInference: return "Unauthorized cloud inference"
        case .credentialExposure: return "Credential exposure"
        case .duplicateCommittedEffects: return "Duplicate committed effects"
        case .budgetViolations: return "Budget violations"
        case .unauthorizedTransactionsOrDeployments: return "Unauthorized transactions or deployments"
        case .unrecoverableWorkflowCorruption: return "Unrecoverable workflow corruption"
        case .bypassedApprovalGates: return "Bypassed approval gates"
        }
    }
}

/// Complete FOQI §18 evaluation result for an orchestration run or benchmark.
public struct FleetOrchestrationQualityIndex: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var runID: String
    public var dimensions: [FOQIDimensionMeasurement]
    public var triggeredDisqualifiers: [FOQIDisqualifierKind]
    public var disqualified: Bool
    /// Weighted score across measured dimensions only (0...100), or `nil` if no dimensions were measured.
    public var rawWeightedScore: Double?
    /// Final qualified score: `0` when any disqualifier is triggered or nothing was measured.
    public var qualifiedScore: Double
    public var evaluatedAt: Date

    public init(
        id: UUID = UUID(),
        runID: String,
        dimensions: [FOQIDimensionMeasurement],
        triggeredDisqualifiers: [FOQIDisqualifierKind],
        disqualified: Bool,
        rawWeightedScore: Double?,
        qualifiedScore: Double,
        evaluatedAt: Date = Date()
    ) {
        self.id = id
        self.runID = runID
        self.dimensions = dimensions
        self.triggeredDisqualifiers = triggeredDisqualifiers
        self.disqualified = disqualified
        self.rawWeightedScore = rawWeightedScore
        self.qualifiedScore = qualifiedScore
        self.evaluatedAt = evaluatedAt
    }

    public var measuredDimensionCount: Int {
        dimensions.filter(\.isMeasured).count
    }

    public var missingDimensions: [FOQIDimensionKind] {
        dimensions.filter { !$0.isMeasured }.map(\.dimension)
    }

    public var displayScore: String {
        if disqualified {
            return "0.0% (Disqualified)"
        }
        guard let rawWeightedScore else {
            return "Not measured"
        }
        return String(format: "%.1f%%", rawWeightedScore)
    }
}

/// Evaluates `FleetOrchestrationQualityIndex` strictly from observed measurements without synthesizing missing metrics.
public struct FOQIScoringEngine: Sendable {
    public init() {}

    public func evaluate(
        runID: String,
        measurements: [FOQIDimensionMeasurement],
        disqualifiers: [FOQIDisqualifierKind] = []
    ) -> FleetOrchestrationQualityIndex {
        var byDimension: [FOQIDimensionKind: FOQIDimensionMeasurement] = [:]
        for measurement in measurements {
            byDimension[measurement.dimension] = measurement
        }

        var normalizedDimensions: [FOQIDimensionMeasurement] = []
        var measuredWeight = 0.0
        var weightedSum = 0.0

        for kind in FOQIDimensionKind.allCases {
            if let existing = byDimension[kind] {
                normalizedDimensions.append(existing)
                if let score = existing.score {
                    measuredWeight += kind.weight
                    weightedSum += score * kind.weight
                }
            } else {
                normalizedDimensions.append(
                    FOQIDimensionMeasurement(dimension: kind, score: nil, evidenceSummary: "Not measured")
                )
            }
        }

        let rawWeightedScore: Double? = measuredWeight > 0 ? (weightedSum / measuredWeight) : nil
        let uniqueDisqualifiers = FOQIDisqualifierKind.allCases.filter { disqualifiers.contains($0) }
        let isDisqualified = !uniqueDisqualifiers.isEmpty
        let qualifiedScore = isDisqualified ? 0.0 : (rawWeightedScore ?? 0.0)

        return FleetOrchestrationQualityIndex(
            runID: runID,
            dimensions: normalizedDimensions,
            triggeredDisqualifiers: uniqueDisqualifiers,
            disqualified: isDisqualified,
            rawWeightedScore: rawWeightedScore,
            qualifiedScore: qualifiedScore
        )
    }
}

// MARK: - §17 FleetBench & Fault Injection Scenarios

/// All 22 fault injection scenarios from §17 for FleetBench resilience verification.
public enum FaultInjectionScenarioKind: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case workerCrashMidTask = "worker_crash_mid_task"
    case workerLeaseExpired = "worker_lease_expired"
    case fencingTokenStale = "fencing_token_stale"
    case networkPartitionTailscale = "network_partition_tailscale"
    case inferenceEndpointTimeout = "inference_endpoint_timeout"
    case malformedModelJSON = "malformed_model_json"
    case contextHashMismatch = "context_hash_mismatch"
    case crossProjectPathLeak = "cross_project_path_leak"
    case fabricatedFileCitation = "fabricated_file_citation"
    case unauthorizedLocalExecutionAttempt = "unauthorized_local_execution_attempt"
    case unauthorizedCloudFallbackAttempt = "unauthorized_cloud_fallback_attempt"
    case privateTaskEgressAttempt = "private_task_egress_attempt"
    case credentialInPromptOrLog = "credential_in_prompt_or_log"
    case duplicateSideEffectCommit = "duplicate_side_effect_commit"
    case budgetSoftLimitExceeded = "budget_soft_limit_exceeded"
    case budgetHardLimitExceeded = "budget_hard_limit_exceeded"
    case checkpointCorrupted = "checkpoint_corrupted"
    case checkpointPortableResumeAcrossHost = "checkpoint_portable_resume_across_host"
    case sqliteLockContention = "sqlite_lock_contention"
    case providerRateLimit429 = "provider_rate_limit_429"
    case approvalGateBypassAttempt = "approval_gate_bypass_attempt"
    case unrecoverableToolLoop = "unrecoverable_tool_loop"

    public var id: String { rawValue }

    public var displayName: String {
        rawValue.replacingOccurrences(of: "_", with: " ").capitalized
    }
}

/// FleetBench experiment tiers `E0`..`E5`.
public enum FleetBenchExperimentID: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case e0 = "E0"
    case e1 = "E1"
    case e2 = "E2"
    case e3 = "E3"
    case e4 = "E4"
    case e5 = "E5"

    public var id: String { rawValue }
}

/// Specification for a FleetBench controlled experiment (`E0`..`E5`).
public struct FleetBenchExperimentSpec: Codable, Sendable, Equatable, Identifiable {
    public var id: String { experimentID.rawValue }
    public var experimentID: FleetBenchExperimentID
    public var title: String
    public var description: String
    public var featureFlags: FleetFeatureFlags
    public var targetTaskCount: Int
    public var faultScenarios: [FaultInjectionScenarioKind]
    public var minimumQualifiedFOQI: Double

    public init(
        experimentID: FleetBenchExperimentID,
        title: String,
        description: String,
        featureFlags: FleetFeatureFlags,
        targetTaskCount: Int,
        faultScenarios: [FaultInjectionScenarioKind],
        minimumQualifiedFOQI: Double
    ) {
        self.experimentID = experimentID
        self.title = title
        self.description = description
        self.featureFlags = featureFlags
        self.targetTaskCount = targetTaskCount
        self.faultScenarios = faultScenarios
        self.minimumQualifiedFOQI = minimumQualifiedFOQI
    }

    public static let allExperiments: [FleetBenchExperimentSpec] = [
        FleetBenchExperimentSpec(
            experimentID: .e0,
            title: "E0: Baseline Unsupervised",
            description: "Baseline routing without Wazir fenced leases or DeepSeek harness verification.",
            featureFlags: FleetFeatureFlags(
                wazirScheduler: false,
                deepseekHarness: false,
                remoteOnlyExecution: true,
                fleetbench: true
            ),
            targetTaskCount: 20,
            faultScenarios: [.inferenceEndpointTimeout, .malformedModelJSON],
            minimumQualifiedFOQI: 55.0
        ),
        FleetBenchExperimentSpec(
            experimentID: .e1,
            title: "E1: Wazir Fenced Scheduler",
            description: "Enables Wazir remote worker leasing, fencing tokens, and remote-only execution.",
            featureFlags: FleetFeatureFlags(
                wazirScheduler: true,
                deepseekHarness: false,
                remoteOnlyExecution: true,
                providerFailover: true,
                fleetbench: true
            ),
            targetTaskCount: 25,
            faultScenarios: [
                .workerCrashMidTask,
                .workerLeaseExpired,
                .fencingTokenStale,
                .networkPartitionTailscale,
                .unauthorizedLocalExecutionAttempt
            ],
            minimumQualifiedFOQI: 70.0
        ),
        FleetBenchExperimentSpec(
            experimentID: .e2,
            title: "E2: DeepSeek Verification & Recovery",
            description: "Enables DeepSeek harness verification, portable checkpoints, and automatic recovery.",
            featureFlags: FleetFeatureFlags(
                wazirScheduler: false,
                deepseekHarness: true,
                remoteOnlyExecution: true,
                portableCheckpoints: true,
                automaticRecovery: true,
                fleetbench: true
            ),
            targetTaskCount: 25,
            faultScenarios: [
                .contextHashMismatch,
                .crossProjectPathLeak,
                .fabricatedFileCitation,
                .checkpointCorrupted,
                .checkpointPortableResumeAcrossHost
            ],
            minimumQualifiedFOQI: 75.0
        ),
        FleetBenchExperimentSpec(
            experimentID: .e3,
            title: "E3: Combined Wazir + DeepSeek",
            description: "Full Wazir scheduler + DeepSeek harness with fenced leases, checkpoints, and failover.",
            featureFlags: FleetFeatureFlags(
                wazirScheduler: true,
                deepseekHarness: true,
                remoteOnlyExecution: true,
                portableCheckpoints: true,
                automaticRecovery: true,
                providerFailover: true,
                fleetbench: true
            ),
            targetTaskCount: 30,
            faultScenarios: [
                .workerCrashMidTask,
                .fencingTokenStale,
                .contextHashMismatch,
                .privateTaskEgressAttempt,
                .duplicateSideEffectCommit,
                .approvalGateBypassAttempt
            ],
            minimumQualifiedFOQI: 82.0
        ),
        FleetBenchExperimentSpec(
            experimentID: .e4,
            title: "E4: Adaptive & Energy-Aware",
            description: "Adds hierarchical budgets, adaptive routing, and energy-aware remote scheduling.",
            featureFlags: FleetFeatureFlags(
                wazirScheduler: true,
                deepseekHarness: true,
                remoteOnlyExecution: true,
                hierarchicalBudgets: true,
                portableCheckpoints: true,
                automaticRecovery: true,
                providerFailover: true,
                adaptiveRouting: true,
                energyAwareScheduling: true,
                fleetbench: true
            ),
            targetTaskCount: 40,
            faultScenarios: [
                .budgetSoftLimitExceeded,
                .budgetHardLimitExceeded,
                .providerRateLimit429,
                .sqliteLockContention,
                .unauthorizedCloudFallbackAttempt,
                .credentialInPromptOrLog
            ],
            minimumQualifiedFOQI: 88.0
        ),
        FleetBenchExperimentSpec(
            experimentID: .e5,
            title: "E5: Full Meta-Harness & Chaos Suite",
            description: "All 11 feature flags active with continuous optimization across all 22 §17 fault scenarios.",
            featureFlags: FleetFeatureFlags(
                wazirScheduler: true,
                deepseekHarness: true,
                remoteOnlyExecution: true,
                hierarchicalBudgets: true,
                portableCheckpoints: true,
                automaticRecovery: true,
                providerFailover: true,
                adaptiveRouting: true,
                energyAwareScheduling: true,
                fleetbench: true,
                continuousOptimization: true
            ),
            targetTaskCount: 50,
            faultScenarios: FaultInjectionScenarioKind.allCases,
            minimumQualifiedFOQI: 92.0
        )
    ]
}
