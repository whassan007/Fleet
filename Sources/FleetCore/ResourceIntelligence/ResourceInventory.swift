import Foundation

/// Live state of one connection profile, as every screen and the scheduler see it.
public struct ResourceProfileState: Codable, Sendable, Hashable, Identifiable {
    public var id: String { profile.id }
    public var profile: ConnectionProfile
    public var providerID: String
    public var status: ResourceStatus
    public var accountLabel: String?
    public var models: [ResourceModelRecord]
    public var observations: [ResourceObservation]
    public var lastError: ResourceError?
    public var lastRefresh: Date?
    public var lastSuccess: Date?
    public var nextRefresh: Date?
    public var consecutiveFailures: Int
    public var activeReservations: Int
    /// Effective concurrency limit: min(provider limit, measured capacity, user policy). nil = unknown.
    public var concurrencyLimit: Int?
    public var concurrencyLimitSource: MetricProvenance?
    public var diagnostics: [String: String]
    /// True when this state came from disk and has not been re-observed since launch.
    public var restoredFromCache: Bool

    public init(profile: ConnectionProfile, providerID: String, status: ResourceStatus = .unknown,
                accountLabel: String? = nil, models: [ResourceModelRecord] = [], observations: [ResourceObservation] = [],
                lastError: ResourceError? = nil, lastRefresh: Date? = nil, lastSuccess: Date? = nil, nextRefresh: Date? = nil,
                consecutiveFailures: Int = 0, activeReservations: Int = 0, concurrencyLimit: Int? = nil,
                concurrencyLimitSource: MetricProvenance? = nil, diagnostics: [String: String] = [:],
                restoredFromCache: Bool = false) {
        self.profile = profile
        self.providerID = providerID
        self.status = status
        self.accountLabel = accountLabel
        self.models = models
        self.observations = observations
        self.lastError = lastError
        self.lastRefresh = lastRefresh
        self.lastSuccess = lastSuccess
        self.nextRefresh = nextRefresh
        self.consecutiveFailures = consecutiveFailures
        self.activeReservations = activeReservations
        self.concurrencyLimit = concurrencyLimit
        self.concurrencyLimitSource = concurrencyLimitSource
        self.diagnostics = diagnostics
        self.restoredFromCache = restoredFromCache
    }

    public func observation(_ metric: String) -> ResourceObservation? { observations.first { $0.metric == metric } }

    /// Status after applying freshness: a successful-but-old observation is `.stale`, not `.online`.
    public func effectiveStatus(now: Date = Date(), staleAfter: TimeInterval = 180) -> ResourceStatus {
        if !profile.enabled || profile.policy.paused { return .disabled }
        if restoredFromCache { return .stale }
        if status.acceptsNewWork, let last = lastSuccess, now.timeIntervalSince(last) > staleAfter { return .stale }
        if status.acceptsNewWork, let limit = concurrencyLimit, activeReservations >= limit { return .saturated }
        if status == .online, activeReservations > 0 { return .busy }
        if status == .rateLimited, let reset = observation(ResourceMetricName.rateLimitReset)?.value,
           Date(timeIntervalSince1970: reset) < now { return .online }
        return status
    }
}

/// Hardware facts for one machine, each with provenance.
public struct MachineResourceState: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var hardware: String?
    public var os: HostOS
    public var status: ResourceStatus
    public var observations: [ResourceObservation]
    public var lastSeen: Date?
    public var runtimeProfileIDs: [String]

    public init(id: String, name: String, hardware: String? = nil, os: HostOS, status: ResourceStatus = .unknown,
                observations: [ResourceObservation] = [], lastSeen: Date? = nil, runtimeProfileIDs: [String] = []) {
        self.id = id
        self.name = name
        self.hardware = hardware
        self.os = os
        self.status = status
        self.observations = observations
        self.lastSeen = lastSeen
        self.runtimeProfileIDs = runtimeProfileIDs
    }

    public func value(_ metric: String) -> Double? { observations.first { $0.metric == metric }?.value }
}

/// A time-series point. `value == nil` is a gap (no observation), never zero.
public struct ResourceSeriesPoint: Codable, Sendable, Hashable {
    public var at: Date
    public var value: Double?
    public init(at: Date, value: Double?) { self.at = at; self.value = value }
}

public struct ResourceHealthEvent: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var at: Date
    public var resourceID: String
    public var from: ResourceStatus
    public var to: ResourceStatus
    public var detail: String

    public init(id: UUID = UUID(), at: Date = Date(), resourceID: String, from: ResourceStatus, to: ResourceStatus, detail: String) {
        self.id = id
        self.at = at
        self.resourceID = resourceID
        self.from = from
        self.to = to
        self.detail = detail
    }
}

/// Immutable snapshot the UI renders. Produced by `ResourceStateStore.snapshot()`.
public struct ResourceInventorySnapshot: Sendable, Equatable {
    public var generatedAt: Date
    public var providers: [ProviderDescriptor]
    public var profiles: [ResourceProfileState]
    public var machines: [MachineResourceState]
    public var events: [ResourceHealthEvent]
    public var decisions: [SchedulingDecision]
    public var recommendations: [ResourceRecommendation]
    /// Fleet-recorded usage by profile (`fleetCalculated`).
    public var usage: [ResourceUsageRecord]
    public var history: [String: [ResourceSeriesPoint]]   // key: "resourceID|metric"
    public var autoRefreshPaused: Bool
    public var queuedTasks: Int

    public init(generatedAt: Date = Date(), providers: [ProviderDescriptor] = [], profiles: [ResourceProfileState] = [],
                machines: [MachineResourceState] = [], events: [ResourceHealthEvent] = [], decisions: [SchedulingDecision] = [],
                recommendations: [ResourceRecommendation] = [], usage: [ResourceUsageRecord] = [],
                history: [String: [ResourceSeriesPoint]] = [:], autoRefreshPaused: Bool = false, queuedTasks: Int = 0) {
        self.generatedAt = generatedAt
        self.providers = providers
        self.profiles = profiles
        self.machines = machines
        self.events = events
        self.decisions = decisions
        self.recommendations = recommendations
        self.usage = usage
        self.history = history
        self.autoRefreshPaused = autoRefreshPaused
        self.queuedTasks = queuedTasks
    }

    public static let empty = ResourceInventorySnapshot()

    public func provider(for profile: ResourceProfileState) -> ProviderDescriptor? {
        providers.first { $0.id == profile.providerID }
    }

    public var allModels: [ResourceModelRecord] { profiles.flatMap(\.models) }
    public var onlineProfiles: [ResourceProfileState] { profiles.filter { $0.effectiveStatus(now: generatedAt).acceptsNewWork } }
    public var attention: [ResourceProfileState] { profiles.filter { $0.effectiveStatus(now: generatedAt).needsAttention } }
    public var runningCount: Int { profiles.reduce(0) { $0 + $1.activeReservations } }

    /// Known spend from records whose cost is billed or estimated; returns nil when nothing is known.
    public func knownSpend(since: Date) -> (amount: Double, includesEstimates: Bool)? {
        let rows = usage.filter { $0.at >= since && $0.costUSD != nil }
        guard !rows.isEmpty else { return nil }
        return (rows.reduce(0) { $0 + ($1.costUSD ?? 0) }, rows.contains { $0.costProvenance == .estimated })
    }
}

/// One execution outcome Fleet recorded (feeds usage, learning and recommendations).
public struct ResourceUsageRecord: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var at: Date
    public var profileID: String
    public var providerID: String
    public var modelID: String
    public var machineID: String?
    public var role: WorkloadRole?
    public var projectID: String?
    public var durationMS: Double?
    public var timeToFirstTokenMS: Double?
    public var inputTokens: Int?
    public var outputTokens: Int?
    public var costUSD: Double?
    public var costProvenance: MetricProvenance?
    public var retries: Int
    public var success: Bool
    public var errorKind: ResourceErrorKind?
    public var qualityScore: Double?
    public var userAccepted: Bool?

    public init(id: UUID = UUID(), at: Date = Date(), profileID: String, providerID: String, modelID: String,
                machineID: String? = nil, role: WorkloadRole? = nil, projectID: String? = nil, durationMS: Double? = nil,
                timeToFirstTokenMS: Double? = nil, inputTokens: Int? = nil, outputTokens: Int? = nil, costUSD: Double? = nil,
                costProvenance: MetricProvenance? = nil, retries: Int = 0, success: Bool, errorKind: ResourceErrorKind? = nil,
                qualityScore: Double? = nil, userAccepted: Bool? = nil) {
        self.id = id
        self.at = at
        self.profileID = profileID
        self.providerID = providerID
        self.modelID = modelID
        self.machineID = machineID
        self.role = role
        self.projectID = projectID
        self.durationMS = durationMS
        self.timeToFirstTokenMS = timeToFirstTokenMS
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.costUSD = costUSD
        self.costProvenance = costProvenance
        self.retries = retries
        self.success = success
        self.errorKind = errorKind
        self.qualityScore = qualityScore
        self.userAccepted = userAccepted
    }
}

/// Evidence-backed recommendation. Applying one never cancels subscriptions, deletes models,
/// installs software, raises spend caps or loosens security policy.
public struct ResourceRecommendation: Codable, Sendable, Hashable, Identifiable {
    public enum Kind: String, Codable, Sendable { case idleResource, failingProvider, recurringRateLimits, cheaperAlternative,
                                                  localAlternative, memoryPressure, authFailures, queueBottleneck, unusedSubscription,
                                                  duplicateModels, highConcurrency }
    public var id: String
    public var kind: Kind
    public var title: String
    public var problem: String
    public var evidence: [String]
    public var proposedChange: String
    public var expectedImpact: String
    public var estimatedSavingsUSD: Double?
    public var confidence: Double
    public var sampleSize: Int
    public var risks: String
    public var resourceIDs: [String]
    /// Safe, reversible action the Apply button performs, if any (e.g. "pause:<profileID>", "role:<profileID>:documentation").
    public var applyAction: String?

    public init(id: String, kind: Kind, title: String, problem: String, evidence: [String], proposedChange: String,
                expectedImpact: String, estimatedSavingsUSD: Double? = nil, confidence: Double, sampleSize: Int,
                risks: String, resourceIDs: [String], applyAction: String? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.problem = problem
        self.evidence = evidence
        self.proposedChange = proposedChange
        self.expectedImpact = expectedImpact
        self.estimatedSavingsUSD = estimatedSavingsUSD
        self.confidence = confidence
        self.sampleSize = sampleSize
        self.risks = risks
        self.resourceIDs = resourceIDs
        self.applyAction = applyAction
    }
}

// MARK: - Scheduling contract

public enum SchedulingStrategy: String, Codable, Sendable, CaseIterable, Hashable {
    case costOptimized, performanceOptimized, qualityOptimized, balanced

    public var label: String {
        switch self {
        case .costOptimized: "Cost optimized"
        case .performanceOptimized: "Performance optimized"
        case .qualityOptimized: "Quality optimized"
        case .balanced: "Balanced"
        }
    }
}

public struct SchedulingRequest: Sendable, Hashable {
    public var taskID: String
    public var role: WorkloadRole
    public var projectID: String?
    public var requiredCapabilities: Set<ModelCapability>
    public var minContextTokens: Int?
    public var estimatedInputTokens: Int
    public var estimatedOutputTokens: Int
    public var strategy: SchedulingStrategy
    public var localOnly: Bool
    public var preferredProfileIDs: [String]
    public var excludedProfileIDs: [String]

    public init(taskID: String, role: WorkloadRole, projectID: String? = nil, requiredCapabilities: Set<ModelCapability> = [],
                minContextTokens: Int? = nil, estimatedInputTokens: Int = 2_000, estimatedOutputTokens: Int = 1_000,
                strategy: SchedulingStrategy = .balanced, localOnly: Bool = false, preferredProfileIDs: [String] = [],
                excludedProfileIDs: [String] = []) {
        self.taskID = taskID
        self.role = role
        self.projectID = projectID
        self.requiredCapabilities = requiredCapabilities
        self.minContextTokens = minContextTokens
        self.estimatedInputTokens = estimatedInputTokens
        self.estimatedOutputTokens = estimatedOutputTokens
        self.strategy = strategy
        self.localOnly = localOnly
        self.preferredProfileIDs = preferredProfileIDs
        self.excludedProfileIDs = excludedProfileIDs
    }
}

public struct SchedulingCandidateScore: Codable, Sendable, Hashable {
    public var profileID: String
    public var modelID: String
    public var score: Double
    public var factors: [String: Double]
    public var rejectedReason: String?
}

public struct SchedulingDecision: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var at: Date
    public var taskID: String
    public var role: WorkloadRole
    public var strategy: SchedulingStrategy
    public var chosenProfileID: String?
    public var chosenModelID: String?
    public var reservationID: UUID?
    public var explanation: String
    public var candidates: [SchedulingCandidateScore]

    public init(id: UUID = UUID(), at: Date = Date(), taskID: String, role: WorkloadRole, strategy: SchedulingStrategy,
                chosenProfileID: String?, chosenModelID: String?, reservationID: UUID?, explanation: String,
                candidates: [SchedulingCandidateScore]) {
        self.id = id
        self.at = at
        self.taskID = taskID
        self.role = role
        self.strategy = strategy
        self.chosenProfileID = chosenProfileID
        self.chosenModelID = chosenModelID
        self.reservationID = reservationID
        self.explanation = explanation
        self.candidates = candidates
    }
}
