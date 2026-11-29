import Foundation

// MARK: - Section 3: Authoritative Resource Health Registry

public enum ResourceHealthDimension: String, Codable, Sendable, CaseIterable {
    case machineConnectivity = "machine_connectivity"
    case endpointHealth = "endpoint_health"
    case modelReadiness = "model_readiness"
    case executionHealth = "execution_health"
    case resourceCapacity = "resource_capacity"
    case providerHealth = "provider_health"
}

public enum AuthoritativeResourceState: String, Codable, Sendable, CaseIterable {
    case unknown = "Unknown"
    case checking = "Checking"
    case online = "Online"
    case ready = "Ready"
    case busy = "Busy"
    case saturated = "Saturated"
    case degraded = "Degraded"
    case unreachable = "Unreachable"
    case recovering = "Recovering"
    case offline = "Offline"
    case disabled = "Disabled"

    public var allowsNewDispatch: Bool {
        switch self {
        case .online, .ready, .busy:
            return true
        case .unknown, .checking, .saturated, .degraded, .unreachable, .recovering, .offline, .disabled:
            return false
        }
    }
}

public struct ResourceHealthSnapshot: Codable, Sendable, Equatable, Identifiable {
    public var id: String { machineID }
    public var machineID: String
    public var displayName: String
    public var overallState: AuthoritativeResourceState
    public var dimensionStates: [String: AuthoritativeResourceState]
    public var reason: String
    public var source: String
    public var lastSuccessfulObservationUTC: String?
    public var observedAtUTC: String
    public var observedAtEpoch: TimeInterval
    public var stalenessThresholdSeconds: Double
    public var availableMemoryGB: Double
    public var availableGPUMemoryGB: Double
    public var availableExecutionSlots: Int
    public var activeStreamingRequests: Int
    public var lastActiveStreamTokenEpoch: TimeInterval?

    public var isStale: Bool {
        isStale(at: Date().timeIntervalSince1970)
    }

    public func isStale(at nowEpoch: TimeInterval) -> Bool {
        (nowEpoch - observedAtEpoch) > stalenessThresholdSeconds
    }

    public var isActivelyStreamingRecently: Bool {
        guard activeStreamingRequests > 0, let lastTok = lastActiveStreamTokenEpoch else { return false }
        return (Date().timeIntervalSince1970 - lastTok) < 5.0
    }
}

public final class AuthoritativeResourceHealthRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var snapshots: [String: ResourceHealthSnapshot] = [:]

    public init() {}

    public func updateObservation(
        machineID: String,
        displayName: String? = nil,
        machineConnected: Bool,
        endpointHealthy: Bool,
        modelReady: Bool = true,
        availableMemoryGB: Double = 32.0,
        availableGPUMemoryGB: Double = 32.0,
        availableSlots: Int = 4,
        reason: String,
        source: String = "health_probe",
        stalenessThresholdSeconds: Double = 35.0,
        now: Date = Date()
    ) -> ResourceHealthSnapshot {
        lock.lock()
        defer { lock.unlock() }
        let existing = snapshots[machineID]
        let nowUTC = ExactTimestampFormatter.utcISO8601(now)
        let nowEpoch = now.timeIntervalSince1970
        let activeStreams = existing?.activeStreamingRequests ?? 0
        let lastTok = existing?.lastActiveStreamTokenEpoch
        let streamingRecently = activeStreams > 0 && lastTok.map { (nowEpoch - $0) < 5.0 } == true

        let execState: AuthoritativeResourceState = streamingRecently ? .busy : (machineConnected && endpointHealthy ? .ready : .offline)
        let overall: AuthoritativeResourceState
        if !machineConnected {
            // Rule: failed management probe while tokens are actively streaming -> degraded, do not kill active stream
            overall = streamingRecently ? .degraded : .offline
        } else if !endpointHealthy {
            overall = streamingRecently ? .degraded : .unreachable
        } else if !modelReady {
            overall = .degraded
        } else if availableSlots <= 0 {
            overall = .saturated
        } else if activeStreams > 0 {
            overall = .busy
        } else {
            overall = .ready
        }

        let dims: [String: AuthoritativeResourceState] = [
            ResourceHealthDimension.machineConnectivity.rawValue: machineConnected ? .online : .offline,
            ResourceHealthDimension.endpointHealth.rawValue: endpointHealthy ? .ready : .unreachable,
            ResourceHealthDimension.modelReadiness.rawValue: modelReady ? .ready : .degraded,
            ResourceHealthDimension.executionHealth.rawValue: execState,
            ResourceHealthDimension.resourceCapacity.rawValue: availableSlots > 0 ? .ready : .saturated,
            ResourceHealthDimension.providerHealth.rawValue: (machineConnected && endpointHealthy) ? .online : .offline,
        ]

        let lastSuccess = (machineConnected && endpointHealthy) ? nowUTC : existing?.lastSuccessfulObservationUTC
        let snap = ResourceHealthSnapshot(
            machineID: machineID,
            displayName: displayName ?? existing?.displayName ?? machineID,
            overallState: overall,
            dimensionStates: dims,
            reason: streamingRecently && (!machineConnected || !endpointHealthy)
                ? "Management probe failed while active stream is still receiving tokens."
                : reason,
            source: source,
            lastSuccessfulObservationUTC: lastSuccess,
            observedAtUTC: nowUTC,
            observedAtEpoch: nowEpoch,
            stalenessThresholdSeconds: stalenessThresholdSeconds,
            availableMemoryGB: availableMemoryGB,
            availableGPUMemoryGB: availableGPUMemoryGB,
            availableExecutionSlots: availableSlots,
            activeStreamingRequests: activeStreams,
            lastActiveStreamTokenEpoch: lastTok
        )
        snapshots[machineID] = snap
        return snap
    }

    public func recordStreamActivity(machineID: String, activeCountDelta: Int = 0, tokenReceived: Bool = false, now: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }
        var snap = snapshots[machineID] ?? ResourceHealthSnapshot(
            machineID: machineID,
            displayName: machineID,
            overallState: .ready,
            dimensionStates: [:],
            reason: "Active execution telemetry",
            source: "stream_watchdog",
            lastSuccessfulObservationUTC: ExactTimestampFormatter.utcISO8601(now),
            observedAtUTC: ExactTimestampFormatter.utcISO8601(now),
            observedAtEpoch: now.timeIntervalSince1970,
            stalenessThresholdSeconds: 35.0,
            availableMemoryGB: 32.0,
            availableGPUMemoryGB: 32.0,
            availableExecutionSlots: 4,
            activeStreamingRequests: 0,
            lastActiveStreamTokenEpoch: nil
        )
        snap.activeStreamingRequests = max(0, snap.activeStreamingRequests + activeCountDelta)
        if tokenReceived {
            snap.lastActiveStreamTokenEpoch = now.timeIntervalSince1970
            snap.dimensionStates[ResourceHealthDimension.executionHealth.rawValue] = .busy
        }
        snapshots[machineID] = snap
    }

    public func snapshot(for machineID: String) -> ResourceHealthSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        return snapshots[machineID]
    }

    public func allSnapshots() -> [ResourceHealthSnapshot] {
        lock.lock()
        defer { lock.unlock() }
        return snapshots.values.sorted { $0.machineID < $1.machineID }
    }
}

// MARK: - Section 8: Scoped Circuit Breakers & Failure Isolation

public enum ScopedCircuitBreakerState: Codable, Sendable, Equatable {
    case closed
    case open(untilEpoch: TimeInterval)
    case halfOpen
    case administrativelyDisabled
}

public enum ScopedCircuitBreakerTarget: Hashable, Sendable {
    case machine(String)
    case endpoint(String)
    case model(machineID: String, modelID: String)
    case provider(String)

    public var key: String {
        switch self {
        case .machine(let id): return "machine::\(id)"
        case .endpoint(let id): return "endpoint::\(id)"
        case .model(let m, let mod): return "model::\(m)::\(mod)"
        case .provider(let id): return "provider::\(id)"
        }
    }
}

public final class ScopedCircuitBreakerRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var states: [String: ScopedCircuitBreakerState] = [:]
    private var failureCounts: [String: Int] = [:]
    public let failureThreshold: Int
    public let cooldownSeconds: Double

    public init(failureThreshold: Int = 3, cooldownSeconds: Double = 60.0) {
        self.failureThreshold = max(1, failureThreshold)
        self.cooldownSeconds = max(1.0, cooldownSeconds)
    }

    public func state(for target: ScopedCircuitBreakerTarget, now: Date = Date()) -> ScopedCircuitBreakerState {
        lock.lock()
        defer { lock.unlock() }
        let s = states[target.key] ?? .closed
        if case .open(let until) = s, now.timeIntervalSince1970 >= until {
            states[target.key] = .halfOpen
            return .halfOpen
        }
        return s
    }

    public func isDispatchAllowed(machineID: String, endpointID: String, modelID: String, providerID: String? = nil, now: Date = Date()) -> Bool {
        let targets: [ScopedCircuitBreakerTarget] = [
            .machine(machineID),
            .endpoint(endpointID),
            .model(machineID: machineID, modelID: modelID),
        ] + (providerID.map { [.provider($0)] } ?? [])

        for t in targets {
            switch state(for: t, now: now) {
            case .open, .administrativelyDisabled:
                return false
            case .closed, .halfOpen:
                continue
            }
        }
        return true
    }

    /// Distinguishes model-specific failures from endpoint-wide or machine-wide failures.
    public func recordFailure(
        machineID: String,
        endpointID: String,
        modelID: String,
        isMachineWideOutage: Bool,
        isEndpointWideFailure: Bool,
        isImmediateOpen: Bool = false,
        now: Date = Date()
    ) {
        lock.lock()
        defer { lock.unlock() }
        let target: ScopedCircuitBreakerTarget = if isMachineWideOutage {
            .machine(machineID)
        } else if isEndpointWideFailure {
            .endpoint(endpointID)
        } else {
            .model(machineID: machineID, modelID: modelID)
        }

        let count = failureCounts[target.key, default: 0] + 1
        failureCounts[target.key] = count
        if isImmediateOpen || count >= failureThreshold {
            states[target.key] = .open(untilEpoch: now.timeIntervalSince1970 + cooldownSeconds)
        }
    }

    public func recordSuccess(machineID: String, endpointID: String, modelID: String) {
        lock.lock()
        defer { lock.unlock() }
        for t in [ScopedCircuitBreakerTarget.machine(machineID), .endpoint(endpointID), .model(machineID: machineID, modelID: modelID)] {
            failureCounts[t.key] = 0
            if states[t.key] != .administrativelyDisabled {
                states[t.key] = .closed
            }
        }
    }

    public func disableAdministratively(_ target: ScopedCircuitBreakerTarget) {
        lock.lock()
        defer { lock.unlock() }
        states[target.key] = .administrativelyDisabled
    }
}

// MARK: - Section 4: Health-Aware Scheduling

public struct HealthAwareWorkerCandidate: Sendable, Equatable {
    public var machineID: String
    public var endpointID: String
    public var modelID: String
    public var isCloud: Bool
    public var isModelInstalledAndCompatible: Bool
    public var requiredMemoryGB: Double
    public var contextWindowTokens: Int
    public var supportsRequiredTools: Bool
    public var recentFailureRate: Double

    public init(
        machineID: String,
        endpointID: String,
        modelID: String,
        isCloud: Bool = false,
        isModelInstalledAndCompatible: Bool = true,
        requiredMemoryGB: Double = 8.0,
        contextWindowTokens: Int = 32768,
        supportsRequiredTools: Bool = true,
        recentFailureRate: Double = 0.0
    ) {
        self.machineID = machineID
        self.endpointID = endpointID
        self.modelID = modelID
        self.isCloud = isCloud
        self.isModelInstalledAndCompatible = isModelInstalledAndCompatible
        self.requiredMemoryGB = requiredMemoryGB
        self.contextWindowTokens = contextWindowTokens
        self.supportsRequiredTools = supportsRequiredTools
        self.recentFailureRate = recentFailureRate
    }
}

public struct HealthAwareScheduleDecision: Sendable, Equatable {
    public var selected: HealthAwareWorkerCandidate?
    public var rejectedReasons: [String: String]
    public var isBlocked: Bool
    public var diagnosticMessage: String
}

/// Scope of a worker execution failure or resource-gate rejection for failover exclusion.
public enum FailoverFailureScope: String, Codable, Sendable, Equatable {
    /// Only the specific model/request failed; sibling models on the same provider or host may still be tried.
    case modelSpecific
    /// The cloud provider itself failed (authentication, quota/rate-limit, stale/unavailable CLI); exclude that provider.
    case providerWide
    /// The host is saturated, offline, or unreachable; exclude that host.
    case hostWide
}

/// Minimal candidate descriptor used by pure admission and failover selection helpers.
public struct FailoverWorkerCandidate: Hashable, Sendable {
    public var id: String
    public var model: String
    public var host: String
    public var cloudProviderID: String?
    public var isHeavyweight120B: Bool
    public var priorityScore: Int

    public init(
        id: String,
        model: String,
        host: String,
        cloudProviderID: String? = nil,
        isHeavyweight120B: Bool = false,
        priorityScore: Int = 0
    ) {
        self.id = id
        self.model = model
        self.host = host
        self.cloudProviderID = cloudProviderID
        self.isHeavyweight120B = isHeavyweight120B
        self.priorityScore = priorityScore
    }
}

/// Outcome of evaluating a resource-gate admission result against available failover candidates.
public enum ResourceGateAdmissionDecision: Sendable, Equatable {
    case admitted
    case migrate(to: FailoverWorkerCandidate, failureScope: FailoverFailureScope, rejectionReason: String)
    case block(reason: String, failureScope: FailoverFailureScope)
}

public enum HealthAwareScheduler {
    /// Classifies an execution error or resource-gate rejection into the exclusion scope for failover.
    public static func classifyFailoverScope(
        errorMessage: String,
        isCloudWorker: Bool = false,
        isResourceGateRejection: Bool = false,
        isHostOffline: Bool = false
    ) -> FailoverFailureScope {
        let lower = errorMessage.lowercased()
        let wordTokens = Set(lower.split { !$0.isLetter && !$0.isNumber }.map(String.init))

        let providerStatusCodes: Set<String> = ["401", "402", "403", "429"]
        let providerMarkers = [
            "unauthorized", "forbidden",
            "authentication", "auth failed", "invalid api key", "invalid_api_key", "api key",
            "not logged in", "login required", "sign in", "re-authenticate",
            "token expired", "expired token", "invalid token", "auth token", "oauth", "credentials",
            "quota", "rate limit", "rate_limit", "ratelimit", "too many requests",
            "credit", "billing", "usage limit", "spend limit", "plan limit", "limit exceeded",
            "daily limit", "weekly limit",
            "not executable", "command not found", "cli not found", "binary not found",
            "executable not found", "no such file or directory", "enoent",
            "stale cli", "cli unavailable", "outdated cli", "provider unavailable",
            "upgrade required", "please update",
            "unknown flag", "unknown option", "unrecognized flag", "unrecognized option",
            "exited (126)", "exited (127)", "permission denied"
        ]
        let isStaleOrUnavailableCLI = (lower.contains("stale") || lower.contains("unavailable"))
            && (lower.contains("cli") || lower.contains("provider") || lower.contains("binary"))
        if !providerStatusCodes.isDisjoint(with: wordTokens)
            || providerMarkers.contains(where: { lower.contains($0) })
            || isStaleOrUnavailableCLI {
            return .providerWide
        }

        if isResourceGateRejection {
            return isCloudWorker ? .providerWide : .hostWide
        }

        if isHostOffline {
            return isCloudWorker ? .providerWide : .hostWide
        }

        let hostStatusCodes: Set<String> = ["503", "529"]
        let hostMarkers = [
            "saturated", "saturation", "out of memory", "insufficient memory", "vram",
            "no execution slots", "max concurrent", "concurrency limit", "host busy",
            "overloaded", "connection refused", "could not connect", "cannot connect",
            "unreachable", "offline", "host is down", "no route to host",
            "network is unreachable", "service unavailable", "host unavailable", "endpoint unavailable"
        ]
        if !hostStatusCodes.isDisjoint(with: wordTokens)
            || hostMarkers.contains(where: { lower.contains($0) }) {
            return isCloudWorker ? .providerWide : .hostWide
        }

        return .modelSpecific
    }

    /// Selects the next failover candidate, excluding already-tried workers as well as any
    /// providers or hosts excluded due to provider-wide or host-wide failures.
    /// Same-provider sibling models are preferred only when the failed worker's provider is not excluded.
    public static func selectFailoverCandidate(
        from failed: FailoverWorkerCandidate,
        failureScope: FailoverFailureScope,
        in candidates: [FailoverWorkerCandidate],
        excludingTriedIDs triedIDs: Set<String>,
        excludingProviders: Set<String> = [],
        excludingHosts: Set<String> = [],
        preferHighestScore: Bool = false
    ) -> FailoverWorkerCandidate? {
        var blockedProviders = excludingProviders
        var blockedHosts = excludingHosts
        switch failureScope {
        case .providerWide:
            if let provider = failed.cloudProviderID, !provider.isEmpty {
                blockedProviders.insert(provider)
            }
        case .hostWide:
            if !failed.host.isEmpty {
                blockedHosts.insert(failed.host)
            }
        case .modelSpecific:
            break
        }

        let eligibleAll = candidates.filter { c in
            if triedIDs.contains(c.id) || c.id == failed.id { return false }
            if let provider = c.cloudProviderID, blockedProviders.contains(provider) { return false }
            if blockedHosts.contains(c.host) { return false }
            return true
        }
        guard !eligibleAll.isEmpty else { return nil }

        let nonHeavy = eligibleAll.filter { !$0.isHeavyweight120B }
        let pool = nonHeavy.isEmpty ? eligibleAll : nonHeavy

        if let provider = failed.cloudProviderID, !provider.isEmpty, !blockedProviders.contains(provider) {
            if let sameProvider = pool.first(where: { $0.cloudProviderID == provider }) {
                return sameProvider
            }
        }

        if preferHighestScore {
            let sorted = pool.sorted { $0.priorityScore > $1.priorityScore }
            return sorted.first { $0.host != failed.host } ?? sorted.first
        }
        return pool.first { $0.host != failed.host } ?? pool.first
    }

    /// Stale, degraded and unknown say "not recently confirmed", not "unusable". A CLI is refreshed far
    /// less often than it goes stale, so blocking on these would stop healthy work. Everything else
    /// (offline, sign-in, quota, rate limit, saturation, open circuit, project policy) blocks.
    public static func isBlockingGateRejection(_ reason: String) -> Bool {
        let soft: [ResourceStatus] = [.stale, .degraded, .unknown]
        return !soft.contains { reason.hasSuffix(" is \($0.label.lowercased())") }
    }

    /// Evaluates a resource-gate admission attempt. Never permits running a rejected worker when no alternative exists.
    public static func evaluateResourceGateAdmission(
        worker: FailoverWorkerCandidate,
        rejectionReason: String?,
        candidates: [FailoverWorkerCandidate],
        excludingTriedIDs triedIDs: Set<String>,
        excludingProviders: Set<String> = [],
        excludingHosts: Set<String> = [],
        preferHighestScore: Bool = false
    ) -> ResourceGateAdmissionDecision {
        guard let reason = rejectionReason else {
            return .admitted
        }
        let scope = classifyFailoverScope(
            errorMessage: reason,
            isCloudWorker: worker.cloudProviderID != nil,
            isResourceGateRejection: true,
            isHostOffline: false
        )
        var updatedTried = triedIDs
        updatedTried.insert(worker.id)
        if let next = selectFailoverCandidate(
            from: worker,
            failureScope: scope,
            in: candidates,
            excludingTriedIDs: updatedTried,
            excludingProviders: excludingProviders,
            excludingHosts: excludingHosts,
            preferHighestScore: preferHighestScore
        ) {
            return .migrate(to: next, failureScope: scope, rejectionReason: reason)
        }
        return .block(reason: reason, failureScope: scope)
    }

    public static func selectAndValidateCandidate(
        candidates: [HealthAwareWorkerCandidate],
        healthRegistry: AuthoritativeResourceHealthRegistry,
        circuitBreakers: ScopedCircuitBreakerRegistry,
        minContextTokens: Int = 4096,
        requiresTools: Bool = false,
        preferLocalOverCloud: Bool = true,
        /// Known remaining Fleet budget; nil = no cap configured (never a fabricated default).
        remainingBudgetUSD: Double? = nil,
        now: Date = Date()
    ) -> HealthAwareScheduleDecision {
        var rejected: [String: String] = [:]
        var eligible: [HealthAwareWorkerCandidate] = []

        for c in candidates {
            let key = "\(c.machineID)::\(c.modelID)"
            if let snap = healthRegistry.snapshot(for: c.machineID) {
                if !snap.overallState.allowsNewDispatch {
                    rejected[key] = "Resource state is \(snap.overallState.rawValue): \(snap.reason)"
                    continue
                }
                if snap.availableMemoryGB < c.requiredMemoryGB {
                    rejected[key] = "Insufficient memory (\(snap.availableMemoryGB)GB < \(c.requiredMemoryGB)GB)"
                    continue
                }
                if snap.availableExecutionSlots <= 0 {
                    rejected[key] = "No execution slots available"
                    continue
                }
            }
            if !circuitBreakers.isDispatchAllowed(machineID: c.machineID, endpointID: c.endpointID, modelID: c.modelID, now: now) {
                rejected[key] = "Circuit breaker open or administratively disabled"
                continue
            }
            if !c.isModelInstalledAndCompatible {
                rejected[key] = "Model not installed or incompatible"
                continue
            }
            if c.contextWindowTokens < minContextTokens {
                rejected[key] = "Context window \(c.contextWindowTokens) < required \(minContextTokens)"
                continue
            }
            if requiresTools && !c.supportsRequiredTools {
                rejected[key] = "Missing required tool capabilities"
                continue
            }
            if c.isCloud, let budget = remainingBudgetUSD, budget <= 0 {
                rejected[key] = "Cloud execution budget exhausted"
                continue
            }
            eligible.append(c)
        }

        let sorted = eligible.sorted { lhs, rhs in
            if preferLocalOverCloud && lhs.isCloud != rhs.isCloud {
                return !lhs.isCloud
            }
            return lhs.recentFailureRate < rhs.recentFailureRate
        }

        guard let chosen = sorted.first else {
            return HealthAwareScheduleDecision(
                selected: nil,
                rejectedReasons: rejected,
                isBlocked: true,
                diagnosticMessage: "Blocked: no healthy eligible worker available (\(rejected.count) rejected)."
            )
        }

        return HealthAwareScheduleDecision(
            selected: chosen,
            rejectedReasons: rejected,
            isBlocked: false,
            diagnosticMessage: "Scheduled \(chosen.modelID) @ \(chosen.machineID)"
        )
    }
}

// MARK: - Sections 5 & 6: Execution Watchdogs & Truthful Progress

public enum WatchdogExecutionState: String, Codable, Sendable, CaseIterable {
    case queued = "Queued"
    case connecting = "Connecting"
    case loadingModel = "Loading model"
    case waitingForFirstToken = "Waiting for first token"
    case generating = "Generating response"
    case executingTools = "Executing tools"
    case streamingOutput = "Streaming output"
    case waitingForDependencies = "Waiting for worker"
    /// A batch CLI (e.g. `claude -p`) is running but prints nothing until it finishes.
    case awaitingCLIResult = "Running CLI (no streamed output)"
    case stalled = "Stalled"
    case recovering = "Recovering execution"
    case failed = "Failed"
    case completed = "Completed"
    case verified = "Verified"
}

public struct WatchdogRecoveryPolicy: Codable, Sendable, Equatable {
    public var activeWorkerHealthCheckSeconds: Double = 5.0
    public var idleWorkerHealthCheckSeconds: Double = 30.0
    public var consecutiveFailedHealthChecks: Int = 3
    public var connectionTimeoutSeconds: Double = 10.0
    public var reconnectionGracePeriodSeconds: Double = 20.0
    public var maxSameEndpointRetries: Int = 1
    public var maxAlternativeEndpointAttempts: Int = 3
    public var circuitBreakerCooldownSeconds: Double = 60.0
    public var firstTokenTimeoutSeconds: Double = 15.0
    /// Additional budget granted before first-token timing applies when a model must be cold-loaded.
    public var modelLoadTimeoutSeconds: Double = 60.0
    /// Additional first-token allowance per 1,000 prompt characters to cover prompt prefill.
    public var promptPrefillSecondsPerThousandChars: Double = 2.0
    /// Upper bound on prompt-prefill scaling added to the first-token timeout.
    public var maxPromptPrefillSeconds: Double = 90.0
    public var inactivityTimeoutSeconds: Double = 20.0
    public var maxExecutionDurationSeconds: Double = 300.0

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case activeWorkerHealthCheckSeconds
        case idleWorkerHealthCheckSeconds
        case consecutiveFailedHealthChecks
        case connectionTimeoutSeconds
        case reconnectionGracePeriodSeconds
        case maxSameEndpointRetries
        case maxAlternativeEndpointAttempts
        case circuitBreakerCooldownSeconds
        case firstTokenTimeoutSeconds
        case modelLoadTimeoutSeconds
        case promptPrefillSecondsPerThousandChars
        case maxPromptPrefillSeconds
        case inactivityTimeoutSeconds
        case maxExecutionDurationSeconds
    }

    public init(from decoder: Decoder) throws {
        let defaults = WatchdogRecoveryPolicy()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.activeWorkerHealthCheckSeconds = try c.decodeIfPresent(Double.self, forKey: .activeWorkerHealthCheckSeconds) ?? defaults.activeWorkerHealthCheckSeconds
        self.idleWorkerHealthCheckSeconds = try c.decodeIfPresent(Double.self, forKey: .idleWorkerHealthCheckSeconds) ?? defaults.idleWorkerHealthCheckSeconds
        self.consecutiveFailedHealthChecks = try c.decodeIfPresent(Int.self, forKey: .consecutiveFailedHealthChecks) ?? defaults.consecutiveFailedHealthChecks
        self.connectionTimeoutSeconds = try c.decodeIfPresent(Double.self, forKey: .connectionTimeoutSeconds) ?? defaults.connectionTimeoutSeconds
        self.reconnectionGracePeriodSeconds = try c.decodeIfPresent(Double.self, forKey: .reconnectionGracePeriodSeconds) ?? defaults.reconnectionGracePeriodSeconds
        self.maxSameEndpointRetries = try c.decodeIfPresent(Int.self, forKey: .maxSameEndpointRetries) ?? defaults.maxSameEndpointRetries
        self.maxAlternativeEndpointAttempts = try c.decodeIfPresent(Int.self, forKey: .maxAlternativeEndpointAttempts) ?? defaults.maxAlternativeEndpointAttempts
        self.circuitBreakerCooldownSeconds = try c.decodeIfPresent(Double.self, forKey: .circuitBreakerCooldownSeconds) ?? defaults.circuitBreakerCooldownSeconds
        self.firstTokenTimeoutSeconds = try c.decodeIfPresent(Double.self, forKey: .firstTokenTimeoutSeconds) ?? defaults.firstTokenTimeoutSeconds
        self.modelLoadTimeoutSeconds = try c.decodeIfPresent(Double.self, forKey: .modelLoadTimeoutSeconds) ?? defaults.modelLoadTimeoutSeconds
        self.promptPrefillSecondsPerThousandChars = try c.decodeIfPresent(Double.self, forKey: .promptPrefillSecondsPerThousandChars) ?? defaults.promptPrefillSecondsPerThousandChars
        self.maxPromptPrefillSeconds = try c.decodeIfPresent(Double.self, forKey: .maxPromptPrefillSeconds) ?? defaults.maxPromptPrefillSeconds
        self.inactivityTimeoutSeconds = try c.decodeIfPresent(Double.self, forKey: .inactivityTimeoutSeconds) ?? defaults.inactivityTimeoutSeconds
        self.maxExecutionDurationSeconds = try c.decodeIfPresent(Double.self, forKey: .maxExecutionDurationSeconds) ?? defaults.maxExecutionDurationSeconds
    }

    /// Computes the total allowance before the first token must arrive, accounting for cold model loading
    /// and prompt prefill scaling, bounded by `maxExecutionDurationSeconds`.
    public func effectiveFirstTokenTimeoutSeconds(
        modelAlreadyLoaded: Bool,
        promptCharacterCount: Int
    ) -> Double {
        let loadBudget = modelAlreadyLoaded ? 0.0 : max(0.0, modelLoadTimeoutSeconds)
        let prefillBudget = min(
            max(0.0, maxPromptPrefillSeconds),
            (Double(max(0, promptCharacterCount)) / 1000.0) * max(0.0, promptPrefillSecondsPerThousandChars)
        )
        let total = max(0.0, firstTokenTimeoutSeconds) + loadBudget + prefillBudget
        return min(max(0.0, maxExecutionDurationSeconds), total)
    }
}

public struct ExecutionWatchdogSnapshot: Codable, Sendable, Equatable {
    public var requestID: String
    public var state: WatchdogExecutionState
    public var elapsedSeconds: Double
    public var tokensGenerated: Int
    public var retryCount: Int
    public var lastActivityAgeSeconds: Double
    public var isStalled: Bool

    /// Never fabricates 99% when tokens == 0 or completion is indeterminate.
    public var truthfulStatusLabel: String {
        switch state {
        case .waitingForFirstToken:
            return String(format: "Waiting for first token · %.1fs", elapsedSeconds)
        case .connecting:
            return String(format: "Connecting · %.1fs", elapsedSeconds)
        case .loadingModel:
            return String(format: "Loading model · %.1fs", elapsedSeconds)
        case .generating, .streamingOutput:
            return String(format: "Generating · %d tok · %.1fs", tokensGenerated, elapsedSeconds)
        case .stalled:
            return String(format: "Stalled · %.1fs", elapsedSeconds)
        case .recovering:
            return "Recovering execution · switching worker"
        case .awaitingCLIResult:
            return String(format: "CLI running · awaiting result · %.1fs", elapsedSeconds)
        case .completed:
            return String(format: "Completed · %d tok · %.1fs", tokensGenerated, elapsedSeconds)
        case .verified:
            return String(format: "Verified · %d tok · %.1fs", tokensGenerated, elapsedSeconds)
        default:
            return "\(state.rawValue) · \(String(format: "%.1fs", elapsedSeconds))"
        }
    }

    public static func evaluate(
        requestID: String,
        elapsedSeconds: Double,
        tokensGenerated: Int,
        lastActivityAgeSeconds: Double,
        retryCount: Int,
        endpointReachable: Bool,
        policy: WatchdogRecoveryPolicy = WatchdogRecoveryPolicy(),
        isBatchCLI: Bool = false,
        processAlive: Bool = true,
        modelAlreadyLoaded: Bool = true,
        promptCharacterCount: Int = 0,
        reasoningTokensGenerated: Int = 0
    ) -> ExecutionWatchdogSnapshot {
        let totalActivityTokens = max(0, tokensGenerated) + max(0, reasoningTokensGenerated)
        let effectiveFirstTokenLimit = policy.effectiveFirstTokenTimeoutSeconds(
            modelAlreadyLoaded: modelAlreadyLoaded,
            promptCharacterCount: promptCharacterCount
        )
        let stalled: Bool
        let state: WatchdogExecutionState
        if isBatchCLI {
            // A batch CLI produces no tokens until it exits, so a first-token or inactivity
            // timeout says nothing about its health. Only a dead process or the hard
            // execution limit (enforced by the process runner) is a stall.
            let dead = !processAlive
            let overLimit = elapsedSeconds > policy.maxExecutionDurationSeconds && totalActivityTokens == 0
            stalled = dead || overLimit
            state = stalled ? .stalled : (totalActivityTokens > 0 ? .streamingOutput : .awaitingCLIResult)
        } else if !endpointReachable && totalActivityTokens == 0 && elapsedSeconds > 2.0 {
            stalled = true
            state = .stalled
        } else if totalActivityTokens == 0 && elapsedSeconds > effectiveFirstTokenLimit {
            stalled = true
            state = .stalled
        } else if totalActivityTokens > 0 && lastActivityAgeSeconds > policy.inactivityTimeoutSeconds {
            stalled = true
            state = .stalled
        } else if totalActivityTokens == 0 {
            stalled = false
            let loadBudget = modelAlreadyLoaded ? 0.0 : max(0.0, policy.modelLoadTimeoutSeconds)
            if elapsedSeconds < 1.5 {
                state = .connecting
            } else if !modelAlreadyLoaded && elapsedSeconds <= loadBudget {
                state = .loadingModel
            } else {
                state = .waitingForFirstToken
            }
        } else {
            stalled = false
            state = .generating
        }
        return ExecutionWatchdogSnapshot(
            requestID: requestID,
            state: state,
            elapsedSeconds: elapsedSeconds,
            tokensGenerated: totalActivityTokens,
            retryCount: retryCount,
            lastActivityAgeSeconds: lastActivityAgeSeconds,
            isStalled: stalled
        )
    }
}

// MARK: - Section 7: Stage Checkpoint Preservation & Lease-Guarded Migration

public struct StageCheckpointRecord: Codable, Sendable, Equatable {
    public var stageID: String
    public var leaseID: String
    public var attemptNumber: Int
    public var machineID: String
    public var modelID: String
    public var output: String
    public var hasExternalSideEffects: Bool
    public var sideEffectsReconciled: Bool
    public var completedAtUTC: String
}

public actor StageTaskMigrationCoordinator {
    private var checkpoints: [String: StageCheckpointRecord] = [:]
    private var activeLeases: [String: String] = [:]

    public init() {}

    @discardableResult
    public func issueLease(stageID: String) -> String {
        let lease = UUID().uuidString
        activeLeases[stageID] = lease
        return lease
    }

    public func acceptOutput(
        stageID: String,
        leaseID: String,
        attemptNumber: Int,
        machineID: String,
        modelID: String,
        output: String,
        hasExternalSideEffects: Bool = false,
        sideEffectsReconciled: Bool = true
    ) -> Bool {
        guard activeLeases[stageID] == leaseID else {
            // Reject late response from superseded attempt
            return false
        }
        if hasExternalSideEffects && !sideEffectsReconciled {
            return false
        }
        checkpoints[stageID] = StageCheckpointRecord(
            stageID: stageID,
            leaseID: leaseID,
            attemptNumber: attemptNumber,
            machineID: machineID,
            modelID: modelID,
            output: output,
            hasExternalSideEffects: hasExternalSideEffects,
            sideEffectsReconciled: sideEffectsReconciled,
            completedAtUTC: ExactTimestampFormatter.utcISO8601()
        )
        return true
    }

    public func preservedCheckpoint(for stageID: String) -> StageCheckpointRecord? {
        checkpoints[stageID]
    }

    public func allPreservedStageIDs() -> [String] {
        checkpoints.keys.sorted()
    }
}

// MARK: - Sections 13, 14, 15, 16, 17: Pinned Git Context & Structured Intent Validation

public struct PinnedExecutionGitContext: Codable, Sendable, Equatable {
    public var projectPath: String
    public var repositoryName: String
    public var executionBranch: String
    public var worktreePath: String
    public var baseCommitSHA: String
    public var releaseTag: String?
    public var isTaggedRelease: Bool

    public init(
        projectPath: String,
        repositoryName: String,
        executionBranch: String,
        worktreePath: String,
        baseCommitSHA: String,
        releaseTag: String? = nil,
        isTaggedRelease: Bool = false
    ) {
        self.projectPath = projectPath
        self.repositoryName = repositoryName
        self.executionBranch = executionBranch
        self.worktreePath = worktreePath
        self.baseCommitSHA = baseCommitSHA
        self.releaseTag = releaseTag
        self.isTaggedRelease = isTaggedRelease
    }

    public var releaseStatusLabel: String {
        if let tag = releaseTag, isTaggedRelease {
            return "Release \(tag)"
        }
        return "Untagged dev build (\(executionBranch))"
    }
}

public struct StructuredPlanValidationResult: Sendable, Equatable {
    public var validatedSubtasks: [AgentPrompts.Subtask]
    public var wasGenericPlanReplaced: Bool
    public var diagnosticReason: String?
}

public enum StructuredResponseAndIntentValidator {
    private static let genericBoilerplateTitles: Set<String> = [
        "repository overview",
        "open issues scan",
        "test coverage report",
        "prioritization recommendation"
    ]

    public static func validateSubtasks(
        _ subtasks: [AgentPrompts.Subtask],
        forGoal goal: String,
        limit: Int = 5
    ) -> StructuredPlanValidationResult {
        let normalizedGoal = goal.lowercased()
        let isExplicitRepoAudit = normalizedGoal.contains("repository overview")
            || normalizedGoal.contains("open issues")
            || normalizedGoal.contains("test coverage report")
            || normalizedGoal.contains("prioritiz")

        let genericCount = subtasks.filter { genericBoilerplateTitles.contains($0.title.lowercased()) }.count
        if !subtasks.isEmpty && genericCount >= 3 && !isExplicitRepoAudit {
            // Generic unrelated boilerplate detected; replace with intent-grounded subtasks anchored to the actual goal
            let grounded = AgentPrompts.deterministicDecompose(goal: goal, limit: limit)
            return StructuredPlanValidationResult(
                validatedSubtasks: grounded,
                wasGenericPlanReplaced: true,
                diagnosticReason: "Planner returned generic boilerplate unrelated to user goal; replaced with intent-grounded subtasks."
            )
        }
        return StructuredPlanValidationResult(
            validatedSubtasks: Array(subtasks.prefix(limit)),
            wasGenericPlanReplaced: false,
            diagnosticReason: nil
        )
    }
}
