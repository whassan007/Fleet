import Foundation

/// Pure eligibility + scoring. `ResourceStateStore.schedule` calls it inside the actor and reserves the winner.
public enum CapacityScheduler {
    public struct Input: Sendable {
        public var profiles: [ResourceProfileState]
        public var providers: [ProviderDescriptor]
        public var machines: [String: MachineResourceState]
        public var usage: [ResourceUsageRecord]
        public var monthStart: Date
        public var now: Date
        public var staleAfter: TimeInterval
        public var breakerThreshold: Int
        public var fallbackLocalConcurrency = 2
        public var fallbackCloudConcurrency = 4
    }

    struct Stats { var n = 0; var ok = 0; var tps: [Double] = []; var ttft: [Double] = [] }

    public static func decide(_ req: SchedulingRequest, _ input: Input) -> SchedulingDecision {
        let providers = Dictionary(input.providers.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let needed = req.requiredCapabilities.union(req.role.requiredCapabilities)
        // Shared quota pools: one exhausted/limited member blocks the whole scope so capacity is not double-counted.
        var blockedScopes: [String: String] = [:]
        for p in input.profiles {
            let st = p.effectiveStatus(now: input.now, staleAfter: input.staleAfter)
            if let scope = p.profile.quotaScope, st == .quotaExhausted || st == .rateLimited {
                blockedScopes[scope] = "Shared quota \(scope) is \(st.label.lowercased()) on \(p.profile.displayName)"
            }
        }
        var stats: [String: Stats] = [:]
        for u in input.usage {
            let key = "\(u.profileID)::\(u.modelID)::\(u.role?.rawValue ?? "-")"
            var s = stats[key] ?? Stats()
            s.n += 1
            if u.success { s.ok += 1 }
            if u.success, let out = u.outputTokens, let ms = u.durationMS, ms > 0, out > 1 { s.tps.append(Double(out) / (ms / 1000)) }
            if let t = u.timeToFirstTokenMS { s.ttft.append(t) }
            stats[key] = s
        }
        var scores: [SchedulingCandidateScore] = []
        var best: (score: Double, profile: ResourceProfileState, model: ResourceModelRecord, factors: [String: Double])?

        for p in input.profiles {
            func reject(_ why: String, model: String = "—") {
                scores.append(SchedulingCandidateScore(profileID: p.id, modelID: model, score: 0, factors: [:], rejectedReason: why))
            }
            guard let provider = providers[p.providerID] else { reject("Unknown provider"); continue }
            if provider.category == .machine { continue }
            if req.excludedProfileIDs.contains(p.id) { reject("Excluded by request (already tried)"); continue }
            let status = p.effectiveStatus(now: input.now, staleAfter: input.staleAfter)
            guard status.acceptsNewWork else { reject("Status is \(status.label)"); continue }
            if p.consecutiveFailures >= input.breakerThreshold { reject("Circuit open after \(p.consecutiveFailures) failures"); continue }
            if let mid = p.profile.machineID, let m = input.machines[mid], m.status == .offline { reject("Host \(m.name) is offline"); continue }
            if !p.profile.policy.allows(project: req.projectID) { reject("Restricted to other projects"); continue }
            let isLocal = provider.category == .localInference || provider.category == .remoteInference
                || (provider.category == .custom && p.profile.baseURL.flatMap { URL(string: $0)?.host }.map(ResourceHTTP.isPrivateHost) == true)
            if req.localOnly && !isLocal { reject("Task requires local-only execution"); continue }
            if !p.profile.policy.roles.isEmpty && !p.profile.policy.roles.contains(req.role) { reject("Assigned to other roles"); continue }
            if let scope = p.profile.quotaScope, let why = blockedScopes[scope] { reject(why); continue }
            if let credits = p.observation(ResourceMetricName.creditsRemaining)?.value, credits <= 0 { reject("Provider reports no credits left"); continue }
            if let rem = p.observation(ResourceMetricName.requestsRemaining)?.value, rem <= 0,
               let reset = p.observation(ResourceMetricName.rateLimitReset)?.value, Date(timeIntervalSince1970: reset) > input.now {
                reject("Rate limit resets \(Date(timeIntervalSince1970: reset).formatted(date: .omitted, time: .standard))"); continue
            }
            if let cap = p.profile.policy.monthlySpendCapUSD {
                let spent = input.usage.filter { $0.profileID == p.id && $0.at >= input.monthStart }.reduce(0) { $0 + ($1.costUSD ?? 0) }
                if spent >= cap { reject(String(format: "Spend cap $%.2f reached ($%.2f known)", cap, spent)); continue }
            }
            let limit = p.concurrencyLimit ?? (isLocal ? input.fallbackLocalConcurrency : input.fallbackCloudConcurrency)
            if p.activeReservations >= limit { reject("Saturated (\(p.activeReservations)/\(limit) slots busy)"); continue }

            var models = p.models.filter { $0.availability >= .installed }
            if models.isEmpty && provider.category == .codingAgent {
                models = [ResourceModelRecord(profileID: p.id, modelID: "default", availability: .authenticated,
                                              capabilities: [.generalChat, .coding, .reasoning, .toolCalling])]
            }
            if models.isEmpty { reject("No usable models"); continue }
            for m in models {
                if !needed.isSubset(of: m.capabilities) {
                    reject("Missing \(needed.subtracting(m.capabilities).map(\.rawValue).sorted().joined(separator: ", "))", model: m.modelID); continue
                }
                if let minCtx = req.minContextTokens, let ctx = m.contextWindow, ctx < minCtx {
                    reject("Context \(ctx) < \(minCtx)", model: m.modelID); continue
                }
                if m.capabilities == [.embedding] && req.role != .embeddings { continue }
                // Memory fit: a model larger than the machine's measured memory cannot load.
                if m.availability < .loaded, let size = m.sizeBytes, let mid = p.profile.machineID,
                   let total = input.machines[mid]?.value(ResourceMetricName.memoryTotal), Double(size) > total * 0.9 {
                    reject("Needs \(ByteCountFormatter.string(fromByteCount: size, countStyle: .memory)); machine has \(ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .memory))", model: m.modelID); continue
                }
                let s = stats["\(p.id)::\(m.modelID)::\(req.role.rawValue)"] ?? Stats()
                var f: [String: Double] = [:]
                f["cost"] = isLocal ? 1.0 : (provider.category == .codingAgent ? 0.6 : 0.35)
                f["load"] = 1 - Double(p.activeReservations) / Double(max(limit, 1))
                f["readiness"] = m.availability == .executionVerified ? 1 : (m.availability == .loaded ? 0.85 : 0.45)
                // Bayesian success rate; with few samples it stays near 0.5 so one lucky run doesn't dominate.
                f["reliability"] = (Double(s.ok) + 1) / (Double(s.n) + 2)
                let medianTPS = s.tps.sorted().dropFirst(s.tps.count / 2).first
                f["speed"] = medianTPS.map { min(1, $0 / 60) } ?? 0.5
                let size = parameterBillions(m)
                f["capability"] = size.map { min(1, log2(max($0, 1)) / log2(400)) } ?? (isLocal ? 0.4 : 0.8)
                if req.role.isLightweight, let size { f["rightSize"] = size <= 14 ? 1 : max(0.2, 14 / size) }
                if let ctx = m.contextWindow, let minCtx = req.minContextTokens { f["context"] = ctx >= minCtx ? 1 : 0 }
                let w = weights(req.strategy)
                var score = 0.0
                for (k, v) in f { score += (w[k] ?? 0.1) * v }
                if req.preferredProfileIDs.contains(p.id) { score += 0.3; f["preferred"] = 1 }
                if let rank = p.profile.policy.fallbackRank { score -= Double(rank) * 0.02 }
                scores.append(SchedulingCandidateScore(profileID: p.id, modelID: m.modelID, score: score, factors: f, rejectedReason: nil))
                if best == nil || score > best!.score { best = (score, p, m, f) }
            }
        }
        scores.sort { ($0.rejectedReason == nil ? 1 : 0, $0.score) > ($1.rejectedReason == nil ? 1 : 0, $1.score) }
        guard let win = best else {
            let reasons = Set(scores.compactMap(\.rejectedReason)).sorted().prefix(4).joined(separator: "; ")
            return SchedulingDecision(at: input.now, taskID: req.taskID, role: req.role, strategy: req.strategy,
                                      chosenProfileID: nil, chosenModelID: nil, reservationID: nil,
                                      explanation: "No eligible resource for \(req.role.label). " + (reasons.isEmpty ? "No resources registered." : reasons),
                                      candidates: Array(scores.prefix(40)))
        }
        let s = stats["\(win.profile.id)::\(win.model.modelID)::\(req.role.rawValue)"] ?? Stats()
        var why = ["\(req.strategy.label)", win.model.availability.label.lowercased(),
                   "\(win.profile.activeReservations)/\(win.profile.concurrencyLimit.map(String.init) ?? "?") busy"]
        why.append(s.n > 0 ? "\(s.ok)/\(s.n) past \(req.role.label.lowercased()) runs succeeded" : "no history for this role yet")
        if (win.factors["cost"] ?? 0) >= 1 { why.append("local, no incremental cost") }
        let rejected = scores.filter { $0.rejectedReason != nil }.count
        return SchedulingDecision(at: input.now, taskID: req.taskID, role: req.role, strategy: req.strategy,
                                  chosenProfileID: win.profile.id, chosenModelID: win.model.modelID, reservationID: nil,
                                  explanation: "Chose \(win.model.displayName) on \(win.profile.profile.displayName) (score \(String(format: "%.2f", win.score))): "
                                    + why.joined(separator: ", ") + ". \(rejected) candidate(s) rejected.",
                                  candidates: Array(scores.prefix(40)))
    }

    static func weights(_ s: SchedulingStrategy) -> [String: Double] {
        switch s {
        case .costOptimized: ["cost": 0.45, "load": 0.1, "readiness": 0.1, "reliability": 0.15, "speed": 0.05, "capability": 0.05, "rightSize": 0.1, "context": 0.05]
        case .performanceOptimized: ["cost": 0.05, "load": 0.2, "readiness": 0.2, "reliability": 0.15, "speed": 0.3, "capability": 0.05, "rightSize": 0.05, "context": 0.05]
        case .qualityOptimized: ["cost": 0.0, "load": 0.05, "readiness": 0.1, "reliability": 0.3, "speed": 0.05, "capability": 0.45, "rightSize": 0.0, "context": 0.05]
        case .balanced: ["cost": 0.2, "load": 0.15, "readiness": 0.15, "reliability": 0.2, "speed": 0.1, "capability": 0.15, "rightSize": 0.1, "context": 0.05]
        }
    }

    /// Parses "30B", "35b-a3b", "7.6B" from model metadata or id. Returns nil when unknown.
    static func parameterBillions(_ m: ResourceModelRecord) -> Double? {
        for text in [m.parameterSize, m.modelID].compactMap({ $0?.lowercased() }) {
            guard let re = try? NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)\s*b\b"#) else { return nil }
            let range = NSRange(text.startIndex..., in: text)
            if let match = re.firstMatch(in: text, range: range), let r = Range(match.range(at: 1), in: text), let v = Double(text[r]) {
                return v
            }
        }
        return nil
    }
}

/// Rule-based, evidence-backed recommendations. Every rule requires a minimum sample size and states its evidence.
public enum ResourceRecommendationEngine {
    public static func recommend(profiles: [ResourceProfileState], machines: [MachineResourceState], usage: [ResourceUsageRecord],
                                 events: [ResourceHealthEvent], providers: [ProviderDescriptor], now: Date) -> [ResourceRecommendation] {
        var out: [ResourceRecommendation] = []
        let week = now.addingTimeInterval(-7 * 86_400)
        let recent = usage.filter { $0.at >= week }
        let byProfile = Dictionary(grouping: recent, by: \.profileID)
        let cat = Dictionary(providers.map { ($0.id, $0.category) }, uniquingKeysWith: { a, _ in a })

        for p in profiles {
            let rows = byProfile[p.id] ?? []
            let fails = rows.filter { !$0.success }
            if rows.count >= 5, Double(fails.count) / Double(rows.count) >= 0.4 {
                out.append(ResourceRecommendation(
                    id: "failing-\(p.id)", kind: .failingProvider, title: "\(p.profile.displayName) fails often",
                    problem: "\(fails.count) of \(rows.count) executions failed in the last 7 days.",
                    evidence: Dictionary(grouping: fails, by: { $0.errorKind?.rawValue ?? "unknown" }).map { "\($0.value.count)× \($0.key)" }.sorted(),
                    proposedChange: "Pause this resource so the scheduler routes to healthier ones.",
                    expectedImpact: "Fewer retries and faster time to successful completion.",
                    confidence: min(0.95, 0.5 + Double(rows.count) / 40), sampleSize: rows.count,
                    risks: "Less capacity while paused. Resume any time.", resourceIDs: [p.id], applyAction: "pause:\(p.id)"))
            }
            let limited = rows.filter { $0.errorKind == .rateLimited }.count
                + events.filter { $0.resourceID == p.id && $0.to == .rateLimited && $0.at >= week }.count
            if limited >= 3 {
                let lower = max(1, (p.concurrencyLimit ?? 2) - 1)
                out.append(ResourceRecommendation(
                    id: "ratelimit-\(p.id)", kind: .recurringRateLimits, title: "Recurring rate limits on \(p.profile.displayName)",
                    problem: "Hit rate limits \(limited) times this week.",
                    evidence: ["\(limited) rate-limit responses or status changes since \(week.formatted(date: .abbreviated, time: .omitted))"],
                    proposedChange: "Lower Fleet's concurrency limit to \(lower).", expectedImpact: "Fewer 429 responses and retries.",
                    confidence: min(0.9, 0.4 + Double(limited) / 20), sampleSize: limited,
                    risks: "Lower throughput on this resource.", resourceIDs: [p.id], applyAction: "concurrency:\(p.id):\(lower)"))
            }
            let authFails = events.filter { $0.resourceID == p.id && $0.to == .authRequired && $0.at >= week }.count
            if authFails >= 2 {
                out.append(ResourceRecommendation(
                    id: "auth-\(p.id)", kind: .authFailures, title: "Repeated sign-in failures: \(p.profile.displayName)",
                    problem: "Authentication failed \(authFails) times this week.", evidence: ["\(authFails) transitions to Sign-in required"],
                    proposedChange: "Re-enter or rotate the credential (Manage credentials).", expectedImpact: "Restores this resource.",
                    confidence: 0.8, sampleSize: authFails, risks: "None.", resourceIDs: [p.id]))
            }
            if cat[p.providerID] == .codingAgent, p.lastSuccess != nil, rows.isEmpty,
               usage.filter({ $0.profileID == p.id && $0.at >= now.addingTimeInterval(-30 * 86_400) }).isEmpty,
               usage.count >= 20 {
                out.append(ResourceRecommendation(
                    id: "unused-\(p.id)", kind: .unusedSubscription, title: "\(p.profile.displayName) is unused by Fleet",
                    problem: "Signed in, but Fleet sent it no work in 30 days while running \(usage.count) other executions.",
                    evidence: ["0 Fleet executions in 30 days"], proposedChange: "Assign it a role (e.g. code review) or review whether you still need it.",
                    expectedImpact: "Uses capacity you already pay for.", confidence: 0.6, sampleSize: usage.count,
                    risks: "Fleet cannot see usage outside Fleet; you may use it directly.", resourceIDs: [p.id],
                    applyAction: "role:\(p.id):codeReview"))
            }
        }
        for m in machines {
            if let avail = m.value(ResourceMetricName.memoryAvailable), let total = m.value(ResourceMetricName.memoryTotal), total > 0, avail / total < 0.08 {
                out.append(ResourceRecommendation(
                    id: "mem-\(m.id)", kind: .memoryPressure, title: "Memory pressure on \(m.name)",
                    problem: "Only \(Int(avail / total * 100))% memory free (measured).",
                    evidence: ["\(ByteCountFormatter.string(fromByteCount: Int64(avail), countStyle: .memory)) free of \(ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .memory))"],
                    proposedChange: "Unload idle models or lower concurrency on this machine's runtimes.", expectedImpact: "Avoids out-of-memory failures.",
                    confidence: 0.75, sampleSize: 1, risks: "Unloading means a cold start next time.", resourceIDs: [m.id]))
            }
            let localRuns = recent.filter { $0.machineID == m.id }.count
            let loaded = profiles.filter { m.runtimeProfileIDs.contains($0.id) }.flatMap(\.models).filter { $0.availability >= .loaded }
            if m.status == .online, localRuns == 0, !loaded.isEmpty, recent.count >= 10,
               recent.filter({ cat[$0.providerID] == .cloudAPI || cat[$0.providerID] == .codingAgent }).count >= 5 {
                out.append(ResourceRecommendation(
                    id: "idle-\(m.id)", kind: .localAlternative, title: "\(m.name) is idle while cloud work runs",
                    problem: "\(loaded.count) model(s) loaded but no Fleet work in 7 days; cloud handled \(recent.count) runs.",
                    evidence: loaded.prefix(3).map { "Loaded: \($0.displayName)" }, proposedChange: "Prefer Cost optimized or assign documentation/extraction roles to this machine.",
                    expectedImpact: "Lower cloud usage for lightweight tasks.", confidence: 0.55, sampleSize: recent.count,
                    risks: "Local models may be weaker for complex coding.", resourceIDs: [m.id]))
            }
        }
        // Duplicate model installs across runtimes of the same machine.
        for m in machines {
            let models = profiles.filter { m.runtimeProfileIDs.contains($0.id) }.flatMap(\.models)
            let byName = Dictionary(grouping: models, by: { normalize($0.modelID) }).filter { Set($0.value.map(\.profileID)).count > 1 }
            if byName.count >= 2 {
                out.append(ResourceRecommendation(
                    id: "dupes-\(m.id)", kind: .duplicateModels, title: "Duplicate models on \(m.name)",
                    problem: "\(byName.count) models are installed in more than one runtime.", evidence: byName.keys.sorted().prefix(5).map { $0 },
                    proposedChange: "Keep one copy per model to free disk space (Fleet will not delete anything).",
                    expectedImpact: "Disk space.", confidence: 0.5, sampleSize: byName.count,
                    risks: "Names are matched heuristically; quantizations may differ.", resourceIDs: [m.id]))
            }
        }
        // Lightweight work sent to cloud when local succeeds at similar rates.
        let docCloud = recent.filter { ($0.role?.isLightweight ?? false) && cat[$0.providerID] != .localInference && cat[$0.providerID] != .remoteInference }
        let docLocal = recent.filter { ($0.role?.isLightweight ?? false) && (cat[$0.providerID] == .localInference || cat[$0.providerID] == .remoteInference) }
        if docCloud.count >= 5, docLocal.count >= 5 {
            let rc = Double(docCloud.filter(\.success).count) / Double(docCloud.count)
            let rl = Double(docLocal.filter(\.success).count) / Double(docLocal.count)
            if rl >= rc - 0.05 {
                let saved = docCloud.compactMap(\.costUSD).reduce(0, +)
                out.append(ResourceRecommendation(
                    id: "cheaper-lightweight", kind: .cheaperAlternative, title: "Local models handle lightweight tasks as well",
                    problem: "Documentation/extraction/critique ran \(docCloud.count)× on paid resources.",
                    evidence: [String(format: "Local success %.0f%% (n=%d) vs paid %.0f%% (n=%d)", rl * 100, docLocal.count, rc * 100, docCloud.count)],
                    proposedChange: "Use Cost optimized strategy for lightweight roles.", expectedImpact: "Lower spend with similar success.",
                    estimatedSavingsUSD: saved > 0 ? saved : nil, confidence: min(0.85, 0.4 + Double(docLocal.count + docCloud.count) / 60),
                    sampleSize: docLocal.count + docCloud.count, risks: "Success ≠ quality; check Quality scores.", resourceIDs: []))
            }
        }
        return out.sorted { $0.confidence > $1.confidence }
    }

    static func normalize(_ id: String) -> String {
        let base = id.lowercased().split(separator: "/").last.map(String.init) ?? id.lowercased()
        return base.replacingOccurrences(of: ":", with: "-").replacingOccurrences(of: "_", with: "-")
    }
}
