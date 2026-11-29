import Foundation

// MARK: - Candidate

/// Pure, declared/measured facts about a model endpoint considered for planning or worker execution.
/// Contains no UI state and performs no model-name capability or size guessing.
public struct WazirRoutingCandidate: Sendable, Codable, Equatable, Hashable, Identifiable {
    public var id: String
    public var model: String
    public var hostID: String
    public var runtime: RuntimeKind
    public var isCloud: Bool
    public var isLoaded: Bool
    public var sizeBytes: Int64?
    public var hostMemoryGB: Int?
    public var isControlPlaneHost: Bool
    public var measuredQualityScore: Double?
    public var measuredLatencyMs: Double?

    public var runtimeKind: RuntimeKind {
        get { runtime }
        set { runtime = newValue }
    }

    public var latency: Double? {
        get { measuredLatencyMs }
        set { measuredLatencyMs = newValue }
    }

    public init(
        id: String? = nil,
        model: String,
        hostID: String,
        runtime: RuntimeKind = .ollama,
        isCloud: Bool = false,
        isLoaded: Bool = false,
        sizeBytes: Int64? = nil,
        hostMemoryGB: Int? = nil,
        isControlPlaneHost: Bool = false,
        measuredQualityScore: Double? = nil,
        measuredLatencyMs: Double? = nil
    ) {
        self.model = model
        self.hostID = hostID
        self.runtime = runtime
        self.isCloud = isCloud
        self.isLoaded = isLoaded
        self.sizeBytes = sizeBytes
        self.hostMemoryGB = hostMemoryGB
        self.isControlPlaneHost = isControlPlaneHost
        self.measuredQualityScore = measuredQualityScore
        self.measuredLatencyMs = measuredLatencyMs
        self.id = id ?? Self.canonicalID(hostID: hostID, runtime: runtime, model: model)
    }

    public static func canonicalID(hostID: String, runtime: RuntimeKind, model: String) -> String {
        "\(hostID)::\(runtime.rawValue)::\(model)"
    }

    /// True unless both `sizeBytes` and `hostMemoryGB` are declared and `sizeBytes` exceeds host memory.
    /// Unknown model sizes are never guessed from model names.
    public var fitsHostMemory: Bool {
        guard let sizeBytes, let hostMemoryGB, hostMemoryGB > 0 else {
            return true
        }
        let hostBytes = Int64(hostMemoryGB) * 1_000_000_000
        return sizeBytes <= hostBytes
    }
}

// MARK: - Policy

/// Pure data matcher for preferred planning inference models.
public struct WazirPreferredModelMatcher: Codable, Sendable, Equatable, Hashable {
    public var modelIDContains: String

    public init(modelIDContains: String) {
        self.modelIDContains = modelIDContains
    }

    public func matches(_ modelID: String) -> Bool {
        let token = modelIDContains.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !token.isEmpty else { return false }
        let normalizedModel = modelID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !WazirRoutingPolicy.isHarnessIdentifier(normalizedModel) else {
            return false
        }
        return normalizedModel.contains(token)
    }
}

/// Pure, deterministic routing policy shared by GUI and CLI under Wazir authority.
public struct WazirRoutingPolicy: Codable, Sendable, Equatable, Hashable {
    public static let decisionAuthority = "wazir"
    public static let harnessIdentifier = "deepseek-harness"
    public static let defaultPolicyProvenance = "wazir-routing-policy-v1"

    /// Default planning preference expressed as policy data in one place: DeepSeek inference models only.
    public static let defaultPreferredPlannerMatchers: [WazirPreferredModelMatcher] = [
        WazirPreferredModelMatcher(modelIDContains: "deepseek")
    ]

    public static let `default` = WazirRoutingPolicy()

    public var preferredPlannerMatchers: [WazirPreferredModelMatcher]
    public var cloudAllowed: Bool
    public var hostOrder: [String]
    public var defaultWorkerLimit: Int
    public var policyProvenance: String
    public var id: String
    public var version: String
    public var owner: String
    public var purpose: String
    /// When true, an eligible machine you own is chosen before a metered cloud provider.
    public var preferOwnedHardware: Bool

    public init(
        preferredPlannerMatchers: [WazirPreferredModelMatcher] = WazirRoutingPolicy.defaultPreferredPlannerMatchers,
        cloudAllowed: Bool = true,
        hostOrder: [String] = [],
        defaultWorkerLimit: Int = 8,
        policyProvenance: String = WazirRoutingPolicy.defaultPolicyProvenance,
        id: String = "wazir.routing.default",
        version: String = "1.1.0",
        owner: String = "wazir",
        purpose: String = "Planner and worker selection shared by GUI and CLI",
        preferOwnedHardware: Bool = true
    ) {
        self.id = id
        self.version = version
        self.owner = owner
        self.purpose = purpose
        self.preferOwnedHardware = preferOwnedHardware
        self.preferredPlannerMatchers = preferredPlannerMatchers
        self.cloudAllowed = cloudAllowed
        self.hostOrder = hostOrder
        self.defaultWorkerLimit = max(1, defaultWorkerLimit)
        self.policyProvenance = policyProvenance
    }

    public static func isHarnessIdentifier(_ modelID: String) -> Bool {
        let normalized = modelID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized == harnessIdentifier || normalized.contains(harnessIdentifier)
    }

    /// True if the model matches any configured planning preference matcher and is not the DeepSeek execution harness.
    public func isPreferredPlannerModel(_ modelID: String) -> Bool {
        guard !Self.isHarnessIdentifier(modelID) else { return false }
        return preferredPlannerMatchers.contains { $0.matches(modelID) }
    }

    /// Index of the first matching preference rule, or `nil` if the model is not policy-preferred.
    public func preferredMatcherIndex(for modelID: String) -> Int? {
        guard !Self.isHarnessIdentifier(modelID) else { return nil }
        return preferredPlannerMatchers.firstIndex { $0.matches(modelID) }
    }
}

// MARK: - Decision Record

public enum WazirRoutingClassification: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case userPinned
    case policyPreferred
    case dynamicallySelected
    case recoverySelected

    public var displayTitle: String {
        switch self {
        case .userPinned: return "User Pinned"
        case .policyPreferred: return "Policy Preferred"
        case .dynamicallySelected: return "Dynamically Selected"
        case .recoverySelected: return "Recovery Selected"
        }
    }
}

public struct WazirExcludedCandidate: Codable, Sendable, Equatable, Hashable {
    public var candidateID: String
    public var model: String
    public var hostID: String
    public var reason: String

    public init(candidateID: String, model: String, hostID: String, reason: String) {
        self.candidateID = candidateID
        self.model = model
        self.hostID = hostID
        self.reason = reason
    }
}

public struct WazirRoutingDecision: Codable, Sendable, Equatable, Hashable {
    public var selectedCandidateID: String?
    public var selectedCandidateIDs: [String]
    public var classification: WazirRoutingClassification
    public var decisionAuthority: String
    public var harness: String
    public var rationale: String
    public var rankedAlternatives: [String]
    public var excludedCandidates: [WazirExcludedCandidate]
    public var policyProvenance: String
    public var timestamp: Date

    public init(
        selectedCandidateID: String?,
        selectedCandidateIDs: [String]? = nil,
        classification: WazirRoutingClassification,
        decisionAuthority: String = WazirRoutingPolicy.decisionAuthority,
        harness: String = WazirRoutingPolicy.harnessIdentifier,
        rationale: String,
        rankedAlternatives: [String],
        excludedCandidates: [WazirExcludedCandidate],
        policyProvenance: String,
        timestamp: Date
    ) {
        self.selectedCandidateID = selectedCandidateID
        if let selectedCandidateIDs {
            self.selectedCandidateIDs = selectedCandidateIDs
        } else if let selectedCandidateID {
            self.selectedCandidateIDs = [selectedCandidateID]
        } else {
            self.selectedCandidateIDs = []
        }
        self.classification = classification
        self.decisionAuthority = decisionAuthority
        self.harness = harness
        self.rationale = rationale
        self.rankedAlternatives = rankedAlternatives
        self.excludedCandidates = excludedCandidates
        self.policyProvenance = policyProvenance
        self.timestamp = timestamp
    }

    public func resolvePlanner(in candidates: [WazirRoutingCandidate]) -> WazirRoutingCandidate? {
        guard let selectedCandidateID else { return nil }
        return candidates.first { $0.id == selectedCandidateID }
    }

    public func resolveWorkers(in candidates: [WazirRoutingCandidate]) -> [WazirRoutingCandidate] {
        var byID: [String: WazirRoutingCandidate] = [:]
        for candidate in candidates where byID[candidate.id] == nil {
            byID[candidate.id] = candidate
        }
        return selectedCandidateIDs.compactMap { byID[$0] }
    }
}

// MARK: - Selection Engine

extension WazirRoutingPolicy {
    /// Instance convenience wrapper for `WazirRoutingPolicy.selectPlanner`.
    public func selectPlanner(
        candidates: [WazirRoutingCandidate],
        pin: String? = nil,
        now: Date = Date()
    ) -> WazirRoutingDecision {
        Self.selectPlanner(candidates: candidates, pin: pin, policy: self, now: now)
    }

    /// Instance convenience wrapper for `WazirRoutingPolicy.selectWorkers`.
    public func selectWorkers(
        candidates: [WazirRoutingCandidate],
        limit: Int? = nil,
        now: Date = Date()
    ) -> WazirRoutingDecision {
        Self.selectWorkers(candidates: candidates, policy: self, limit: limit, now: now)
    }

    /// Selects a planner candidate deterministically under Wazir routing authority.
    ///
    /// Rules:
    /// 1. Control-plane host candidates (`isControlPlaneHost`, set from `HostConfig.isLocal`) and `deepseek-harness` are always excluded.
    /// 2. A valid user pin wins (`userPinned`). An unavailable or excluded pin yields `recoverySelected` naming the missing pin.
    /// 3. Otherwise a policy-preferred model match wins (`policyPreferred`).
    /// 4. When no preferred model is available, selects dynamically using only measured/declared facts and states explicitly in
    ///    `rationale` that no preferred (DeepSeek inference) model was available.
    public static func selectPlanner(
        candidates: [WazirRoutingCandidate],
        pin: String? = nil,
        policy: WazirRoutingPolicy = .default,
        now: Date = Date()
    ) -> WazirRoutingDecision {
        let normalizedCandidates = deduplicatedAndCanonicalized(candidates)
        let (eligible, excluded) = partitionCandidates(normalizedCandidates, policy: policy)
        let dynamicallyRanked = eligible.sorted { isBetterDynamicCandidate($0, $1, policy: policy) }

        let trimmedPin = pin?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let activePin = trimmedPin, !activePin.isEmpty {
            if let pinnedCandidate = matchPin(activePin, in: dynamicallyRanked) {
                let alternatives = dynamicallyRanked.filter { $0.id != pinnedCandidate.id }.map(\.id)
                let rationale = "User-pinned planner '\(pinnedCandidate.model)' on host '\(pinnedCandidate.hostID)' (\(pinnedCandidate.id)) is eligible and selected."
                return WazirRoutingDecision(
                    selectedCandidateID: pinnedCandidate.id,
                    classification: .userPinned,
                    rationale: rationale,
                    rankedAlternatives: alternatives,
                    excludedCandidates: excluded,
                    policyProvenance: policy.policyProvenance,
                    timestamp: now
                )
            }

            // Pin is unavailable or excluded (e.g., pinned to control-plane host).
            let excludedMatch = excluded.first {
                $0.candidateID.caseInsensitiveCompare(activePin) == .orderedSame
                    || $0.model.caseInsensitiveCompare(activePin) == .orderedSame
                    || "\($0.model)@\($0.hostID)".caseInsensitiveCompare(activePin) == .orderedSame
            }
            let pinFailureDetail: String = if let excludedMatch {
                "Pinned planner '\(activePin)' was excluded (\(excludedMatch.reason))"
            } else {
                "Pinned planner '\(activePin)' is unavailable in the active candidate inventory"
            }

            let recoveryPool = orderWithPolicyPreferenceFirst(dynamicallyRanked, policy: policy)
            if let recovered = recoveryPool.first {
                let alternatives = Array(recoveryPool.dropFirst().map(\.id))
                let recoveryKind = policy.isPreferredPlannerModel(recovered.model)
                    ? "policy-preferred fallback"
                    : "dynamic fallback (no preferred DeepSeek inference model available)"
                let rationale = "\(pinFailureDetail); recovered by selecting \(recoveryKind) '\(recovered.model)' on host '\(recovered.hostID)' (\(recovered.id))."
                return WazirRoutingDecision(
                    selectedCandidateID: recovered.id,
                    classification: .recoverySelected,
                    rationale: rationale,
                    rankedAlternatives: alternatives,
                    excludedCandidates: excluded,
                    policyProvenance: policy.policyProvenance,
                    timestamp: now
                )
            } else {
                let rationale = "\(pinFailureDetail), and no eligible non-control-plane candidates remain."
                return WazirRoutingDecision(
                    selectedCandidateID: nil,
                    classification: .recoverySelected,
                    rationale: rationale,
                    rankedAlternatives: [],
                    excludedCandidates: excluded,
                    policyProvenance: policy.policyProvenance,
                    timestamp: now
                )
            }
        }

        // No user pin: check ordered policy-preferred matchers first.
        for matcher in policy.preferredPlannerMatchers {
            let matches = dynamicallyRanked.filter { matcher.matches($0.model) }
            if let preferred = matches.first {
                let remaining = orderWithPolicyPreferenceFirst(dynamicallyRanked, policy: policy)
                    .filter { $0.id != preferred.id }
                    .map(\.id)
                let rationale = "Selected policy-preferred model '\(preferred.model)' on host '\(preferred.hostID)' (\(preferred.id)) matching preference '\(matcher.modelIDContains)'."
                return WazirRoutingDecision(
                    selectedCandidateID: preferred.id,
                    classification: .policyPreferred,
                    rationale: rationale,
                    rankedAlternatives: remaining,
                    excludedCandidates: excluded,
                    policyProvenance: policy.policyProvenance,
                    timestamp: now
                )
            }
        }

        // No policy-preferred model is available: select dynamically and report explicitly.
        let matcherPatterns = policy.preferredPlannerMatchers.map(\.modelIDContains).joined(separator: ", ")
        let preferenceClause = "No preferred (DeepSeek inference) model matching policy [\(matcherPatterns)] was available"

        if let dynamicWinner = dynamicallyRanked.first {
            let alternatives = Array(dynamicallyRanked.dropFirst().map(\.id))
            let facts = describeDynamicFacts(for: dynamicWinner, policy: policy)
            let rationale = "\(preferenceClause); dynamically selected '\(dynamicWinner.model)' on host '\(dynamicWinner.hostID)' (\(dynamicWinner.id)) using declared facts (\(facts))."
            return WazirRoutingDecision(
                selectedCandidateID: dynamicWinner.id,
                classification: .dynamicallySelected,
                rationale: rationale,
                rankedAlternatives: alternatives,
                excludedCandidates: excluded,
                policyProvenance: policy.policyProvenance,
                timestamp: now
            )
        } else {
            let exclusionNote = excluded.isEmpty
                ? "candidate inventory was empty"
                : "all \(excluded.count) candidate(s) were excluded (\(excluded.map { "\($0.candidateID): \($0.reason)" }.joined(separator: "; ")))"
            let rationale = "\(preferenceClause), and no eligible planner could be selected because \(exclusionNote)."
            return WazirRoutingDecision(
                selectedCandidateID: nil,
                classification: .dynamicallySelected,
                rationale: rationale,
                rankedAlternatives: [],
                excludedCandidates: excluded,
                policyProvenance: policy.policyProvenance,
                timestamp: now
            )
        }
    }

    /// Selects parallel workers round-robin across non-control-plane hosts: each host's loaded models, else one idle model.
    public static func selectWorkers(
        candidates: [WazirRoutingCandidate],
        policy: WazirRoutingPolicy = .default,
        limit: Int? = nil,
        now: Date = Date()
    ) -> WazirRoutingDecision {
        let effectiveLimit = max(0, limit ?? policy.defaultWorkerLimit)
        let normalizedCandidates = deduplicatedAndCanonicalized(candidates)
        let (eligible, excluded) = partitionCandidates(normalizedCandidates, policy: policy)

        guard effectiveLimit > 0, !eligible.isEmpty else {
            let reason: String = if effectiveLimit == 0 {
                "Worker limit was 0; selected no workers."
            } else if excluded.isEmpty {
                "No worker candidates were available."
            } else {
                "No eligible workers remain after excluding \(excluded.count) candidate(s) (\(excluded.map { "\($0.candidateID): \($0.reason)" }.joined(separator: "; ")))."
            }
            return WazirRoutingDecision(
                selectedCandidateID: nil,
                selectedCandidateIDs: [],
                classification: .dynamicallySelected,
                rationale: reason,
                rankedAlternatives: [],
                excludedCandidates: excluded,
                policyProvenance: policy.policyProvenance,
                timestamp: now
            )
        }

        // Group eligible candidates by canonical hostID, sorting each host's models with loaded first, then dynamic facts.
        // A host offers its loaded models, or at most one idle model, so a fan-out never makes one machine load several.
        var byHost: [String: [WazirRoutingCandidate]] = [:]
        for candidate in eligible {
            byHost[candidate.hostID, default: []].append(candidate)
        }

        var hostBuckets: [(hostID: String, models: [WazirRoutingCandidate])] = []
        for (hostID, models) in byHost {
            let sortedModels = models.sorted { isBetterWorkerCandidate($0, $1, policy: policy) }
            let loaded = sortedModels.filter(\.isLoaded)
            hostBuckets.append((hostID: hostID, models: loaded.isEmpty ? Array(sortedModels.prefix(1)) : loaded))
        }

        hostBuckets.sort { lhs, rhs in
            guard let firstL = lhs.models.first, let firstR = rhs.models.first else {
                return lhs.hostID.lowercased() < rhs.hostID.lowercased()
            }
            return isBetterHostLead(firstL, firstR, policy: policy)
        }

        var allRoundRobin: [WazirRoutingCandidate] = []
        var round = 0
        while true {
            var addedInRound = false
            for bucket in hostBuckets where round < bucket.models.count {
                allRoundRobin.append(bucket.models[round])
                addedInRound = true
            }
            if !addedInRound { break }
            round += 1
        }

        let selected = Array(allRoundRobin.prefix(effectiveLimit))
        let overflow = Array(allRoundRobin.dropFirst(effectiveLimit))
        let distinctHosts = Set(selected.map(\.hostID)).count
        let rationale = "Selected \(selected.count) worker(s) across \(distinctHosts) host(s) round-robin (loaded first, limit \(effectiveLimit)): \(selected.map(\.id).joined(separator: ", "))."

        return WazirRoutingDecision(
            selectedCandidateID: selected.first?.id,
            selectedCandidateIDs: selected.map(\.id),
            classification: .dynamicallySelected,
            rationale: rationale,
            rankedAlternatives: overflow.map(\.id),
            excludedCandidates: excluded,
            policyProvenance: policy.policyProvenance,
            timestamp: now
        )
    }

    // MARK: - Internal Deterministic Helpers

    private static func deduplicatedAndCanonicalized(_ candidates: [WazirRoutingCandidate]) -> [WazirRoutingCandidate] {
        // Pre-sort by canonical key so even duplicate-ID inputs resolve identically regardless of input order.
        let sorted = candidates.sorted { lhs, rhs in
            if lhs.id != rhs.id { return lhs.id < rhs.id }
            if lhs.isControlPlaneHost != rhs.isControlPlaneHost { return lhs.isControlPlaneHost && !rhs.isControlPlaneHost }
            if lhs.isLoaded != rhs.isLoaded { return lhs.isLoaded && !rhs.isLoaded }
            if (lhs.measuredQualityScore ?? -1) != (rhs.measuredQualityScore ?? -1) {
                return (lhs.measuredQualityScore ?? -1) > (rhs.measuredQualityScore ?? -1)
            }
            return (lhs.sizeBytes ?? -1) < (rhs.sizeBytes ?? -1)
        }
        var seen: Set<String> = []
        var result: [WazirRoutingCandidate] = []
        for candidate in sorted where !seen.contains(candidate.id) {
            seen.insert(candidate.id)
            result.append(candidate)
        }
        return result
    }

    private static func partitionCandidates(
        _ candidates: [WazirRoutingCandidate],
        policy: WazirRoutingPolicy
    ) -> (eligible: [WazirRoutingCandidate], excluded: [WazirExcludedCandidate]) {
        var eligible: [WazirRoutingCandidate] = []
        var excluded: [WazirExcludedCandidate] = []

        for candidate in candidates {
            if isHarnessIdentifier(candidate.model) {
                excluded.append(WazirExcludedCandidate(
                    candidateID: candidate.id,
                    model: candidate.model,
                    hostID: candidate.hostID,
                    reason: "'\(harnessIdentifier)' is an execution harness, not an inference model, and cannot be a candidate."
                ))
                continue
            }

            if candidate.isControlPlaneHost {
                excluded.append(WazirExcludedCandidate(
                    candidateID: candidate.id,
                    model: candidate.model,
                    hostID: candidate.hostID,
                    reason: "Control-plane host '\(candidate.hostID)' is reserved for orchestration and never executes model workloads."
                ))
                continue
            }

            // A resident model demonstrably fits; an unknown size is never guessed.
            if !candidate.isCloud && !candidate.isLoaded && !candidate.fitsHostMemory {
                excluded.append(WazirExcludedCandidate(
                    candidateID: candidate.id,
                    model: candidate.model,
                    hostID: candidate.hostID,
                    reason: "Declared model size exceeds the memory of host '\(candidate.hostID)'."
                ))
                continue
            }

            if candidate.isCloud && !policy.cloudAllowed {
                excluded.append(WazirExcludedCandidate(
                    candidateID: candidate.id,
                    model: candidate.model,
                    hostID: candidate.hostID,
                    reason: "Cloud candidate on '\(candidate.hostID)' is excluded because policy disables cloud routing (cloudAllowed=false)."
                ))
                continue
            }

            eligible.append(candidate)
        }

        excluded.sort { lhs, rhs in
            if lhs.candidateID != rhs.candidateID { return lhs.candidateID < rhs.candidateID }
            return lhs.reason < rhs.reason
        }
        return (eligible, excluded)
    }

    /// Strict total ordering using only declared/measured facts:
    /// 1. Measured quality score (if any)
    /// 2. Loaded state (`isLoaded`)
    /// 3. Fits host memory (when `sizeBytes` and `hostMemoryGB` are both declared; never guessed from model name)
    /// 4. Remote GPU before cloud (`!isCloud` before `isCloud`)
    /// 5. Policy host order (`policy.hostOrder`)
    /// 6. Measured latency (lower is better when both are present)
    /// 7. Stable lexical tie-break on host / model / runtime kind
    private static func isBetterDynamicCandidate(
        _ lhs: WazirRoutingCandidate,
        _ rhs: WazirRoutingCandidate,
        policy: WazirRoutingPolicy
    ) -> Bool {
        let lhsQuality = lhs.measuredQualityScore ?? -.infinity
        let rhsQuality = rhs.measuredQualityScore ?? -.infinity
        if lhsQuality != rhsQuality {
            return lhsQuality > rhsQuality
        }

        if policy.preferOwnedHardware && lhs.isCloud != rhs.isCloud {
            return !lhs.isCloud
        }

        if lhs.isLoaded != rhs.isLoaded {
            return lhs.isLoaded && !rhs.isLoaded
        }

        if lhs.fitsHostMemory != rhs.fitsHostMemory {
            return lhs.fitsHostMemory && !rhs.fitsHostMemory
        }

        if lhs.isCloud != rhs.isCloud {
            return !lhs.isCloud && rhs.isCloud
        }

        let lhsHostRank = hostOrderRank(lhs.hostID, in: policy.hostOrder)
        let rhsHostRank = hostOrderRank(rhs.hostID, in: policy.hostOrder)
        if lhsHostRank != rhsHostRank {
            return lhsHostRank < rhsHostRank
        }

        if let lhsLat = lhs.measuredLatencyMs, let rhsLat = rhs.measuredLatencyMs, lhsLat != rhsLat {
            return lhsLat < rhsLat
        }

        return lexicalPrecedes(lhs, rhs)
    }

    /// Worker ordering within a host: loaded first, then fits memory, measured quality, remote GPU before cloud, lexical tie-break.
    private static func isBetterWorkerCandidate(
        _ lhs: WazirRoutingCandidate,
        _ rhs: WazirRoutingCandidate,
        policy: WazirRoutingPolicy
    ) -> Bool {
        if lhs.isLoaded != rhs.isLoaded {
            return lhs.isLoaded && !rhs.isLoaded
        }
        if lhs.fitsHostMemory != rhs.fitsHostMemory {
            return lhs.fitsHostMemory && !rhs.fitsHostMemory
        }
        let lhsQuality = lhs.measuredQualityScore ?? -.infinity
        let rhsQuality = rhs.measuredQualityScore ?? -.infinity
        if lhsQuality != rhsQuality {
            return lhsQuality > rhsQuality
        }
        if lhs.isCloud != rhs.isCloud {
            return !lhs.isCloud && rhs.isCloud
        }
        if let lhsLat = lhs.measuredLatencyMs, let rhsLat = rhs.measuredLatencyMs, lhsLat != rhsLat {
            return lhsLat < rhsLat
        }
        return lexicalPrecedes(lhs, rhs)
    }

    /// Host ordering for round-robin worker spread: hosts with a loaded model first, remote GPU before cloud, policy host order, then dynamic/lexical tie-break.
    private static func isBetterHostLead(
        _ lhs: WazirRoutingCandidate,
        _ rhs: WazirRoutingCandidate,
        policy: WazirRoutingPolicy
    ) -> Bool {
        if policy.preferOwnedHardware && lhs.isCloud != rhs.isCloud {
            return !lhs.isCloud
        }
        if lhs.isLoaded != rhs.isLoaded {
            return lhs.isLoaded && !rhs.isLoaded
        }
        if lhs.fitsHostMemory != rhs.fitsHostMemory {
            return lhs.fitsHostMemory && !rhs.fitsHostMemory
        }
        if lhs.isCloud != rhs.isCloud {
            return !lhs.isCloud && rhs.isCloud
        }
        let lhsHostRank = hostOrderRank(lhs.hostID, in: policy.hostOrder)
        let rhsHostRank = hostOrderRank(rhs.hostID, in: policy.hostOrder)
        if lhsHostRank != rhsHostRank {
            return lhsHostRank < rhsHostRank
        }
        return isBetterWorkerCandidate(lhs, rhs, policy: policy)
    }

    private static func hostOrderRank(_ hostID: String, in hostOrder: [String]) -> Int {
        let lower = hostID.lowercased()
        for (index, entry) in hostOrder.enumerated() where entry.lowercased() == lower {
            return index
        }
        return Int.max
    }

    private static func lexicalPrecedes(_ lhs: WazirRoutingCandidate, _ rhs: WazirRoutingCandidate) -> Bool {
        let lhsHost = lhs.hostID.lowercased()
        let rhsHost = rhs.hostID.lowercased()
        if lhsHost != rhsHost { return lhsHost < rhsHost }

        let lhsModel = lhs.model.lowercased()
        let rhsModel = rhs.model.lowercased()
        if lhsModel != rhsModel { return lhsModel < rhsModel }

        let lhsKind = lhs.runtime.rawValue.lowercased()
        let rhsKind = rhs.runtime.rawValue.lowercased()
        if lhsKind != rhsKind { return lhsKind < rhsKind }

        if lhs.hostID != rhs.hostID { return lhs.hostID < rhs.hostID }
        if lhs.model != rhs.model { return lhs.model < rhs.model }
        if lhs.runtime.rawValue != rhs.runtime.rawValue { return lhs.runtime.rawValue < rhs.runtime.rawValue }
        return lhs.id < rhs.id
    }

    private static func orderWithPolicyPreferenceFirst(
        _ dynamicallyRanked: [WazirRoutingCandidate],
        policy: WazirRoutingPolicy
    ) -> [WazirRoutingCandidate] {
        var preferred: [WazirRoutingCandidate] = []
        var seen: Set<String> = []
        for matcher in policy.preferredPlannerMatchers {
            for candidate in dynamicallyRanked where matcher.matches(candidate.model) && !seen.contains(candidate.id) {
                seen.insert(candidate.id)
                preferred.append(candidate)
            }
        }
        let remaining = dynamicallyRanked.filter { !seen.contains($0.id) }
        return preferred + remaining
    }

    private static func matchPin(
        _ pin: String,
        in dynamicallyRanked: [WazirRoutingCandidate]
    ) -> WazirRoutingCandidate? {
        if let exactID = dynamicallyRanked.first(where: { $0.id == pin }) {
            return exactID
        }
        if let caseInsensitiveID = dynamicallyRanked.first(where: { $0.id.caseInsensitiveCompare(pin) == .orderedSame }) {
            return caseInsensitiveID
        }
        if let modelAtHost = dynamicallyRanked.first(where: {
            "\($0.model)@\($0.hostID)".caseInsensitiveCompare(pin) == .orderedSame
                || "\($0.hostID)/\($0.model)".caseInsensitiveCompare(pin) == .orderedSame
        }) {
            return modelAtHost
        }
        return dynamicallyRanked.first { $0.model.caseInsensitiveCompare(pin) == .orderedSame }
    }

    private static func describeDynamicFacts(
        for candidate: WazirRoutingCandidate,
        policy: WazirRoutingPolicy
    ) -> String {
        var parts: [String] = []
        if let q = candidate.measuredQualityScore {
            parts.append(String(format: "quality=%.3f", q))
        }
        parts.append(candidate.isLoaded ? "loaded=true" : "loaded=false")
        parts.append(candidate.fitsHostMemory ? "fitsMemory=true" : "fitsMemory=false")
        parts.append(candidate.isCloud ? "surface=cloud" : "surface=remoteGPU")
        let hostRank = hostOrderRank(candidate.hostID, in: policy.hostOrder)
        if hostRank != Int.max {
            parts.append("hostOrder=\(hostRank)")
        }
        if let lat = candidate.measuredLatencyMs {
            parts.append(String(format: "latencyMs=%.1f", lat))
        }
        return parts.joined(separator: ", ")
    }
}
