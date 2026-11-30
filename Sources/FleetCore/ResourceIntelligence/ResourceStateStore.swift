import Foundation

/// The authoritative resource state. One actor owns profiles, machines, reservations, usage and decisions,
/// so the scheduler and every screen read the same truth and reservations are atomic.
public actor ResourceStateStore {
    public struct Configuration: Sendable {
        public var localRefresh: TimeInterval = 30
        public var cloudRefresh: TimeInterval = 300
        public var cliRefresh: TimeInterval = 900
        public var maxBackoff: TimeInterval = 900
        public var staleAfter: TimeInterval = 180
        /// Consecutive failures before the breaker opens and the scheduler stops trying the resource.
        public var breakerThreshold = 3
        /// Fleet safety cap when no provider / measured / user limit exists (tagged `.estimated`).
        public var fallbackLocalConcurrency = 2
        public var fallbackCloudConcurrency = 4
        public var historyLimit = 720
        public var usageLimit = 5_000
        public init() {}
    }

    public private(set) var catalog: ProviderCatalog
    private let storage: FleetStorage?
    private let vault: any CredentialVault
    private let config: Configuration
    private let now: @Sendable () -> Date

    private var profiles: [String: ResourceProfileState] = [:]
    private var machines: [String: MachineResourceState] = [:]
    private var reservations: [UUID: Reservation] = [:]
    private var usage: [ResourceUsageRecord] = []
    private var events: [ResourceHealthEvent] = []
    private var decisions: [SchedulingDecision] = []
    private var history: [String: [ResourceSeriesPoint]] = [:]
    private var inFlight: [String: Task<Void, Never>] = [:]
    private var autoRefreshPaused = false
    private var queued = 0

    struct Reservation: Sendable {
        var id: UUID
        var profileID: String
        var modelID: String
        var taskID: String
        var role: WorkloadRole
        var projectID: String?
        var at: Date
    }

    static let nsProfile = "resource.profile.v1"
    static let nsState = "resource.state.v1"
    static let nsUsage = "resource.usage.v1"
    static let nsEvent = "resource.event.v1"
    static let nsDecision = "resource.decision.v1"

    public init(storage: FleetStorage?, vault: any CredentialVault, catalog: ProviderCatalog = ProviderCatalog(),
                configuration: Configuration = Configuration(), now: @escaping @Sendable () -> Date = { Date() }) {
        self.storage = storage
        self.vault = vault
        self.catalog = catalog
        self.config = configuration
        self.now = now
    }

    // MARK: - Persistence

    /// Loads profiles and the last observed state. Restored state is flagged `restoredFromCache`
    /// so it is shown as stale and never scheduled against until a live refresh succeeds.
    public func restore() {
        guard let storage else { return }
        let saved = (try? storage.loadAll(ConnectionProfile.self, namespace: Self.nsProfile)) ?? []
        let cached = (try? storage.loadAll(ResourceProfileState.self, namespace: Self.nsState)) ?? []
        for p in saved {
            var s = cached.first { $0.profile.id == p.id } ?? ResourceProfileState(profile: p, providerID: p.providerID)
            s.profile = p
            s.restoredFromCache = s.lastRefresh != nil
            s.activeReservations = 0
            if !s.restoredFromCache { s.status = .unknown }
            profiles[p.id] = s
        }
        usage = ((try? storage.loadAll(ResourceUsageRecord.self, namespace: Self.nsUsage)) ?? []).sorted { $0.at < $1.at }
        events = ((try? storage.loadAll(ResourceHealthEvent.self, namespace: Self.nsEvent)) ?? []).sorted { $0.at < $1.at }.suffix(500).map { $0 }
        decisions = ((try? storage.loadAll(SchedulingDecision.self, namespace: Self.nsDecision)) ?? []).sorted { $0.at < $1.at }.suffix(200).map { $0 }
    }

    private func persist(profile p: ConnectionProfile) { try? storage?.save(p, namespace: Self.nsProfile, id: p.id) }

    private func persistState(_ id: String) {
        guard let s = profiles[id] else { return }
        var copy = s
        copy.restoredFromCache = false
        try? storage?.save(copy, namespace: Self.nsState, id: id)
    }

    // MARK: - Registration

    /// Mirrors hosts.json runtimes as discovered profiles. User edits to a discovered profile's policy are kept.
    public func syncHosts(_ hosts: [HostConfig], states: [String: HostState] = [:]) {
        var seen: Set<String> = []
        for h in hosts {
            var m = machines[h.id] ?? MachineResourceState(id: h.id, name: h.name, hardware: h.hardware, os: h.os)
            m.name = h.name
            m.hardware = h.hardware
            m.os = h.os
            var runtimeIDs: [String] = []
            let address = h.candidateAddresses(with: states[h.id]).first ?? h.tailscaleName
            for rt in h.enabledRuntimes {
                let id = "\(h.id)-\(rt.kind.rawValue)"
                runtimeIDs.append(id)
                seen.insert(id)
                let providerID = Self.providerID(for: rt.kind)
                let base = rt.baseURL ?? address.map { "http://\($0):\(rt.port)" }
                if var existing = profiles[id] {
                    existing.profile.baseURL = base
                    existing.profile.machineID = h.id
                    profiles[id] = existing
                } else {
                    let p = ConnectionProfile(id: id, providerID: providerID, displayName: "\(rt.kind.displayName) on \(h.name)",
                                              baseURL: base, machineID: h.id, origin: "discovered")
                    profiles[id] = ResourceProfileState(profile: p, providerID: providerID)
                }
                if let p = profiles[id]?.profile { persist(profile: p) }
            }
            m.runtimeProfileIDs = runtimeIDs
            if m.value(ResourceMetricName.memoryTotal) == nil, let o = Self.configuredMemory(h) { m.observations.append(o) }
            machines[h.id] = m
            if let hs = states[h.id] { ingest(host: h, state: hs) }
        }
        // Hosts removed from hosts.json: drop their discovered runtimes (user-added profiles stay).
        for (id, s) in profiles where s.profile.origin == "discovered" && s.profile.machineID != nil && !seen.contains(id) {
            profiles[id] = nil
            try? storage?.delete(namespace: Self.nsProfile, id: id)
        }
        let hostIDs = Set(hosts.map(\.id))
        for id in machines.keys where !hostIDs.contains(id) { machines[id] = nil }
    }

    /// Registers installed coding CLIs (Claude Code, Codex, Antigravity …) the first time they are found.
    public func syncInstalledCLIs() {
        for provider in catalog.providers where provider.category == .codingAgent {
            let id = "cli-\(provider.id)"
            guard profiles[id] == nil, let spec = CodingCLIAdapter.spec(provider.id),
                  CodingCLIAdapter.locateExecutable(spec.executable, hint: nil) != nil else { continue }
            let p = ConnectionProfile(id: id, providerID: provider.id, displayName: provider.displayName,
                                      quotaScope: "subscription-\(provider.id)", origin: "discovered")
            profiles[id] = ResourceProfileState(profile: p, providerID: provider.id)
            persist(profile: p)
        }
    }

    /// `memoryGB` from hosts.json, used only until the machine reports a measured value.
    static func configuredMemory(_ h: HostConfig) -> ResourceObservation? {
        guard let gb = h.memoryGB, gb > 0 else { return nil }
        return ResourceObservation(resourceID: h.id, metric: ResourceMetricName.memoryTotal, value: Double(gb) * 1_073_741_824,
                                   unit: "bytes", provenance: .userConfigured, freshFor: .infinity)
    }

    static func providerID(for kind: RuntimeKind) -> String {
        switch kind {
        case .ollama: "ollama"
        case .lmstudio: "lmstudio"
        case .mlx: "mlx"
        case .llamacpp: "llamacpp"
        case .vllm: "vllm"
        case .openaiCompatible: "openai-compatible"
        }
    }

    /// Feeds measured hardware from Fleet's SSH/local probes into machine observations.
    public func ingest(host: HostConfig, state: HostState) {
        var m = machines[host.id] ?? MachineResourceState(id: host.id, name: host.name, hardware: host.hardware, os: host.os)
        let t = state.metricsUpdated ?? now()
        var obs: [ResourceObservation] = []
        func add(_ metric: String, _ v: Double?, _ unit: String, fresh: TimeInterval = 60) {
            guard let v, v.isFinite else { return }
            obs.append(ResourceObservation(resourceID: host.id, metric: metric, value: v, unit: unit,
                                           provenance: .locallyMeasured, observedAt: t, freshFor: fresh))
        }
        if case .online(let ms, _) = state.reachability {
            obs.append(ResourceObservation(resourceID: host.id, metric: ResourceMetricName.latency, value: ms, unit: "ms",
                                           provenance: .locallyMeasured, observedAt: state.lastProbe ?? now(), freshFor: 120))
        }
        if let met = state.metrics {
            add(ResourceMetricName.cpuUtilization, met.loadFraction, "fraction")
            add(ResourceMetricName.memoryTotal, met.memTotalBytes.map(Double.init), "bytes", fresh: 3_600)
            add(ResourceMetricName.memoryAvailable, met.memAvailableBytes.map(Double.init), "bytes")
            let gpus = met.gpus
            if !gpus.isEmpty {
                let utils = gpus.compactMap(\.utilizationPercent)
                add(ResourceMetricName.gpuUtilization, utils.isEmpty ? nil : utils.reduce(0, +) / Double(utils.count) / 100, "fraction")
                let used = gpus.compactMap(\.memoryUsedMB), total = gpus.compactMap(\.memoryTotalMB)
                add(ResourceMetricName.gpuMemoryUsed, used.isEmpty ? nil : used.reduce(0, +) * 1_048_576, "bytes")
                add(ResourceMetricName.gpuMemoryTotal, total.isEmpty ? nil : total.reduce(0, +) * 1_048_576, "bytes", fresh: 3_600)
                add(ResourceMetricName.temperature, gpus.compactMap(\.temperatureC).max(), "°C")
            }
        }
        if !obs.contains(where: { $0.metric == ResourceMetricName.memoryTotal }), let o = Self.configuredMemory(host) { obs.append(o) }
        m.observations = obs
        let previous = m.status
        switch state.reachability {
        case .online: m.status = .online; m.lastSeen = state.lastSeen ?? now()
        case .offline: m.status = .offline
        case .unknown: m.status = m.lastSeen == nil ? .unknown : .stale
        }
        if m.status == .online, let mem = m.value(ResourceMetricName.memoryAvailable), let tot = m.value(ResourceMetricName.memoryTotal),
           tot > 0, mem / tot < 0.05 {
            m.status = .degraded
        }
        machines[host.id] = m
        for metric in [ResourceMetricName.cpuUtilization, ResourceMetricName.gpuUtilization] {
            appendHistory("\(host.id)|\(metric)", m.value(metric))
        }
        if previous != m.status, previous != .unknown {
            record(event: ResourceHealthEvent(at: now(), resourceID: host.id, from: previous, to: m.status,
                                              detail: m.status == .offline ? "Machine stopped answering probes" : "Machine status changed"))
        }
        // A machine that is offline makes its runtimes ineligible immediately, without waiting for their own refresh.
        if m.status == .offline {
            for id in m.runtimeProfileIDs where profiles[id]?.status.acceptsNewWork == true {
                setStatus(id, .offline, detail: "Host \(host.name) is offline")
            }
        }
    }

    public func upsert(profile: ConnectionProfile, secret: String?) -> Result<Void, ResourceError> {
        if catalog.provider(profile.providerID) == nil {
            return .failure(ResourceError(.unsupported, "Unknown provider \(profile.providerID)"))
        }
        if let url = profile.baseURL, case .failure(let e) = ResourceHTTP.validateEndpoint(url) { return .failure(e) }
        var p = profile
        if let secret, !secret.isEmpty {
            let ref = p.credentialRef ?? "profile-\(p.id)"
            if case .failure(let e) = vault.write(secret, ref: ref) { return .failure(e) }
            p.credentialRef = ref
        }
        if var s = profiles[p.id] {
            s.profile = p
            profiles[p.id] = s
        } else {
            profiles[p.id] = ResourceProfileState(profile: p, providerID: p.providerID)
        }
        persist(profile: p)
        return .success(())
    }

    public func updateSecret(profileID: String, secret: String) -> Result<Void, ResourceError> {
        guard let p = profiles[profileID]?.profile else { return .failure(ResourceError(.notFound, "No such resource")) }
        return upsert(profile: p, secret: secret)
    }

    public func mutate(_ profileID: String, _ change: @Sendable (inout ConnectionProfile) -> Void) {
        guard var s = profiles[profileID] else { return }
        change(&s.profile)
        profiles[profileID] = s
        persist(profile: s.profile)
    }

    /// Removes one profile and its secret. Usage history is kept (it belongs to the project's record).
    public func remove(profileID: String) {
        guard let s = profiles.removeValue(forKey: profileID) else { return }
        if let ref = s.profile.credentialRef { vault.delete(ref) }
        try? storage?.delete(namespace: Self.nsProfile, id: profileID)
        try? storage?.delete(namespace: Self.nsState, id: profileID)
        inFlight[profileID]?.cancel()
        inFlight[profileID] = nil
        for (id, r) in reservations where r.profileID == profileID { reservations[id] = nil }
        for (mid, m) in machines { machines[mid]?.runtimeProfileIDs = m.runtimeProfileIDs.filter { $0 != profileID } }
    }

    public func setAutoRefreshPaused(_ paused: Bool) { autoRefreshPaused = paused }

    // MARK: - Refresh

    private func interval(for s: ResourceProfileState) -> TimeInterval {
        guard let provider = catalog.provider(s.providerID) else { return config.cloudRefresh }
        switch provider.category {
        case .localInference, .remoteInference, .custom, .machine: return config.localRefresh
        case .cloudAPI: return config.cloudRefresh
        case .codingAgent: return config.cliRefresh
        }
    }

    public func refreshAll() async {
        let ids = profiles.values.filter { $0.profile.enabled }.map(\.id)
        await withTaskGroup(of: Void.self) { group in
            for id in ids { group.addTask { await self.refresh(profileID: id) } }
        }
    }

    /// Refreshes profiles whose `nextRefresh` has passed. Called by the background loop.
    public func refreshDue() async {
        guard !autoRefreshPaused else { return }
        let t = now()
        let due = profiles.values.filter { $0.profile.enabled && !$0.profile.policy.paused && ($0.nextRefresh ?? .distantPast) <= t }.map(\.id)
        await withTaskGroup(of: Void.self) { group in
            for id in due { group.addTask { await self.refresh(profileID: id) } }
        }
    }

    /// Deduplicated: concurrent callers for the same profile await the same discovery.
    public func refresh(profileID: String) async {
        if let running = inFlight[profileID] { await running.value; return }
        guard let s = profiles[profileID], let provider = catalog.provider(s.providerID),
              let adapter = catalog.adapter(for: provider) else { return }
        let profile = s.profile
        let cred = ResolvedCredential(secret: profile.credentialRef.flatMap { vault.read($0) })
        let task = Task<Void, Never> {
            let result = await Self.withTimeout(seconds: 20) {
                await adapter.discover(profile: profile, provider: provider, credential: cred)
            } ?? DiscoveryResult(profileID: profile.id, status: .offline, error: ResourceError(.timeout, "Discovery timed out after 20 s"))
            self.apply(result)
        }
        inFlight[profileID] = task
        await task.value
        inFlight[profileID] = nil
    }

    private func apply(_ r: DiscoveryResult) {
        guard var s = profiles[r.profileID] else { return }
        let t = now()
        let before = s.effectiveStatus(now: t, staleAfter: config.staleAfter)
        s.lastRefresh = t
        s.restoredFromCache = false
        s.diagnostics = r.diagnostics
        if r.error == nil || r.status == .online {
            s.status = r.status
            s.lastSuccess = t
            s.consecutiveFailures = 0
            s.lastError = r.error
            if let a = r.accountLabel { s.accountLabel = a }
            // Keep verification evidence across refreshes: a re-listed model stays verified.
            let verified = Dictionary(s.models.map { ($0.modelID, $0) }, uniquingKeysWith: { a, _ in a })
            s.models = r.models.map { m in
                var m = m
                if let old = verified[m.modelID], old.availability == .executionVerified {
                    m.availability = .executionVerified
                    m.lastVerifiedAt = old.lastVerifiedAt
                }
                return m
            }
            s.observations = r.observations
            s.nextRefresh = t.addingTimeInterval(interval(for: s))
        } else {
            // Keep last known models/observations (UI shows them as stale) but record the failure.
            s.consecutiveFailures += 1
            s.lastError = r.error
            s.status = r.status
            if let retry = r.error?.retryAfter, r.status == .rateLimited {
                s.observations.removeAll { $0.metric == ResourceMetricName.rateLimitReset }
                s.observations.append(ResourceObservation(resourceID: s.id, metric: ResourceMetricName.rateLimitReset,
                                                          value: t.addingTimeInterval(retry).timeIntervalSince1970, unit: "epoch",
                                                          provenance: .providerReported, observedAt: t, freshFor: retry))
            }
            let backoff = min(config.maxBackoff, interval(for: s) * pow(2, Double(min(s.consecutiveFailures, 6) - 1)))
            s.nextRefresh = t.addingTimeInterval(min(backoff, r.error?.retryAfter ?? backoff))
        }
        (s.concurrencyLimit, s.concurrencyLimitSource) = concurrencyLimit(for: s)
        profiles[s.id] = s
        let after = s.effectiveStatus(now: t, staleAfter: config.staleAfter)
        if before != after {
            record(event: ResourceHealthEvent(at: t, resourceID: s.id, from: before, to: after,
                                              detail: r.error?.message ?? "Refreshed"))
        }
        appendHistory("\(s.id)|active", Double(s.activeReservations))
        persistState(s.id)
    }

    private func concurrencyLimit(for s: ResourceProfileState) -> (Int?, MetricProvenance?) {
        if let user = s.profile.policy.maxConcurrency { return (user, .userConfigured) }
        let local = catalog.provider(s.providerID).map { $0.category == .localInference || $0.category == .remoteInference } ?? false
        return (local ? config.fallbackLocalConcurrency : config.fallbackCloudConcurrency, .estimated)
    }

    private func setStatus(_ id: String, _ status: ResourceStatus, detail: String) {
        guard var s = profiles[id] else { return }
        let before = s.status
        s.status = status
        profiles[id] = s
        if before != status { record(event: ResourceHealthEvent(at: now(), resourceID: id, from: before, to: status, detail: detail)) }
    }

    private func record(event: ResourceHealthEvent) {
        events.append(event)
        if events.count > 500 { events.removeFirst(events.count - 500) }
        try? storage?.save(event, namespace: Self.nsEvent, id: event.id.uuidString)
    }

    private func appendHistory(_ key: String, _ value: Double?) {
        var series = history[key] ?? []
        series.append(ResourceSeriesPoint(at: now(), value: value))
        if series.count > config.historyLimit { series.removeFirst(series.count - config.historyLimit) }
        history[key] = series
    }

    static func withTimeout<T: Sendable>(seconds: Double, _ op: @escaping @Sendable () async -> T) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await op() }
            group.addTask { try? await Task.sleep(for: .seconds(seconds)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    // MARK: - Wizard helpers

    public func preview(profile: ConnectionProfile, secret: String?) async -> DiscoveryResult {
        guard let provider = catalog.provider(profile.providerID), let adapter = catalog.adapter(for: provider) else {
            return DiscoveryResult(profileID: profile.id, status: .unsupported, error: ResourceError(.unsupported, "Unknown provider"))
        }
        let stored = profile.credentialRef.flatMap { vault.read($0) }
        let cred = ResolvedCredential(secret: (secret?.isEmpty == false ? secret : nil) ?? stored)
        return await Self.withTimeout(seconds: 20) {
            await adapter.discover(profile: profile, provider: provider, credential: cred)
        } ?? DiscoveryResult(profileID: profile.id, status: .offline, error: ResourceError(.timeout, "Timed out after 20 s"))
    }

    public func verifyDraft(profile: ConnectionProfile, secret: String?, modelID: String) async -> ExecutionVerification {
        guard let provider = catalog.provider(profile.providerID), let adapter = catalog.adapter(for: provider) else {
            return ExecutionVerification(profileID: profile.id, modelID: modelID, success: false, error: ResourceError(.unsupported, "Unknown provider"))
        }
        let stored = profile.credentialRef.flatMap { vault.read($0) }
        let cred = ResolvedCredential(secret: (secret?.isEmpty == false ? secret : nil) ?? stored)
        return await adapter.verifyExecution(profile: profile, provider: provider, credential: cred, modelID: modelID)
    }

    /// Explicit 1-token execution test. Marks the model `.executionVerified` on success and records the measurement.
    public func verify(profileID: String, modelID: String) async -> ExecutionVerification {
        guard let s = profiles[profileID] else {
            return ExecutionVerification(profileID: profileID, modelID: modelID, success: false, error: ResourceError(.notFound, "No such resource"))
        }
        let r = await verifyDraft(profile: s.profile, secret: nil, modelID: modelID)
        guard var cur = profiles[profileID] else { return r }
        if let i = cur.models.firstIndex(where: { $0.modelID == modelID }) {
            if r.success {
                cur.models[i].availability = .executionVerified
                cur.models[i].lastVerifiedAt = r.verifiedAt
            } else if r.error?.kind == .notFound || r.error?.kind == .badResponse {
                cur.models[i].availability = .unavailable
            }
        }
        profiles[profileID] = cur
        recordUsage(ResourceUsageRecord(at: r.verifiedAt, profileID: profileID, providerID: cur.providerID, modelID: modelID,
                                        machineID: cur.profile.machineID, durationMS: r.totalMS, timeToFirstTokenMS: r.timeToFirstTokenMS,
                                        outputTokens: r.outputTokens, success: r.success, errorKind: r.error?.kind))
        persistState(profileID)
        return r
    }

    /// Finds local servers and CLIs that are not registered yet. Read-only; nothing is saved.
    public func discoverCandidates() async -> [ConnectionProfile] {
        let registered = Set(profiles.values.compactMap(\.profile.baseURL))
        let probes: [(String, String)] = [("ollama", "http://127.0.0.1:11434"), ("lmstudio", "http://127.0.0.1:1234"),
                                          ("mlx", "http://127.0.0.1:8080"), ("vllm", "http://127.0.0.1:8000"),
                                          ("sglang", "http://127.0.0.1:30000"), ("llamacpp", "http://127.0.0.1:8081")]
        var out: [ConnectionProfile] = []
        for (pid, url) in probes where !registered.contains(url) {
            let p = ConnectionProfile(id: "\(pid)-local-\(UUID().uuidString.prefix(6).lowercased())", providerID: pid,
                                      displayName: "\(catalog.provider(pid)?.displayName ?? pid) (this Mac)", baseURL: url,
                                      machineID: machines.values.first { $0.runtimeProfileIDs.contains { $0.hasPrefix("macbook") } }?.id)
            if await preview(profile: p, secret: nil).status == .online { out.append(p) }
        }
        for provider in catalog.providers where provider.category == .codingAgent && profiles["cli-\(provider.id)"] == nil {
            if let spec = CodingCLIAdapter.spec(provider.id), CodingCLIAdapter.locateExecutable(spec.executable, hint: nil) != nil {
                out.append(ConnectionProfile(id: "cli-\(provider.id)", providerID: provider.id, displayName: provider.displayName,
                                             quotaScope: "subscription-\(provider.id)"))
            }
        }
        return out
    }

    // MARK: - Scheduling

    /// Picks an eligible resource and atomically reserves capacity on it. Actor isolation makes check-and-reserve atomic.
    public func schedule(_ req: SchedulingRequest) -> SchedulingDecision {
        let t = now()
        let input = CapacityScheduler.Input(
            profiles: Array(profiles.values), providers: catalog.providers, machines: machines,
            usage: usage, monthStart: Self.monthStart(t), now: t, staleAfter: config.staleAfter,
            breakerThreshold: config.breakerThreshold)
        var decision = CapacityScheduler.decide(req, input)
        if let pid = decision.chosenProfileID, let mid = decision.chosenModelID, var s = profiles[pid] {
            let r = Reservation(id: UUID(), profileID: pid, modelID: mid, taskID: req.taskID, role: req.role,
                                projectID: req.projectID, at: t)
            reservations[r.id] = r
            s.activeReservations += 1
            profiles[pid] = s
            decision.reservationID = r.id
            appendHistory("\(pid)|active", Double(s.activeReservations))
        } else {
            queued += 1
        }
        decisions.append(decision)
        if decisions.count > 200 { decisions.removeFirst(decisions.count - 200) }
        try? storage?.save(decision, namespace: Self.nsDecision, id: decision.id.uuidString)
        return decision
    }

    /// Atomically reserves a slot on a specific, already-chosen resource (used when a pipeline picks its own
    /// workers). Returns a reason instead of a reservation when the resource cannot take new work.
    public func reserve(profileID: String, modelID: String, taskID: String, role: WorkloadRole,
                        projectID: String? = nil) -> (reservation: UUID?, rejection: String?) {
        guard var s = profiles[profileID] else { return (nil, nil) }   // unmanaged resource: no gate
        let t = now()
        let st = s.effectiveStatus(now: t, staleAfter: config.staleAfter)
        guard st.acceptsNewWork else { return (nil, "\(s.profile.displayName) is \(st.label.lowercased())") }
        if s.consecutiveFailures >= config.breakerThreshold { return (nil, "circuit open on \(s.profile.displayName)") }
        if !s.profile.policy.allows(project: projectID) { return (nil, "\(s.profile.displayName) is restricted to other projects") }
        let limit = s.concurrencyLimit ?? concurrencyLimit(for: s).0 ?? config.fallbackCloudConcurrency
        guard s.activeReservations < limit else { return (nil, "\(s.profile.displayName) is saturated (\(s.activeReservations)/\(limit))") }
        let r = Reservation(id: UUID(), profileID: profileID, modelID: modelID, taskID: taskID, role: role, projectID: projectID, at: t)
        reservations[r.id] = r
        s.activeReservations += 1
        profiles[profileID] = s
        appendHistory("\(profileID)|active", Double(s.activeReservations))
        return (r.id, nil)
    }

    /// Releases a reservation and records the real outcome. Failures feed the breaker and the shared state.
    public func release(reservationID: UUID, outcome: ResourceUsageRecord?) {
        guard let r = reservations.removeValue(forKey: reservationID) else { return }
        if var s = profiles[r.profileID] {
            s.activeReservations = max(0, s.activeReservations - 1)
            if let o = outcome {
                if o.success {
                    s.consecutiveFailures = 0
                    if let i = s.models.firstIndex(where: { $0.modelID == r.modelID }), s.models[i].availability < .executionVerified {
                        s.models[i].availability = .executionVerified
                        s.models[i].lastVerifiedAt = o.at
                    }
                } else if let kind = o.errorKind, kind != .cancelled {
                    s.consecutiveFailures += 1
                    s.lastError = ResourceError(kind, "Task \(r.taskID) failed: \(kind.rawValue)")
                    let implied = kind.impliedStatus
                    if implied != .degraded || s.consecutiveFailures >= config.breakerThreshold {
                        profiles[r.profileID] = s
                        setStatus(r.profileID, implied, detail: "Execution failure: \(kind.rawValue)")
                        s = profiles[r.profileID] ?? s
                    }
                    s.nextRefresh = now()   // re-probe soon so recovery is noticed
                }
            }
            profiles[r.profileID] = s
            appendHistory("\(r.profileID)|active", Double(s.activeReservations))
        }
        if let o = outcome {
            var rec = o
            rec.role = rec.role ?? r.role
            rec.projectID = rec.projectID ?? r.projectID
            recordUsage(rec)
        }
    }

    public func recordUsage(_ rec: ResourceUsageRecord) {
        usage.append(rec)
        if usage.count > config.usageLimit { usage.removeFirst(usage.count - config.usageLimit) }
        try? storage?.save(rec, namespace: Self.nsUsage, id: rec.id.uuidString)
    }

    public func setQueued(_ n: Int) { queued = max(0, n) }

    static func monthStart(_ d: Date) -> Date {
        Calendar.current.dateInterval(of: .month, for: d)?.start ?? d.addingTimeInterval(-30 * 86_400)
    }

    // MARK: - Recommendations

    public func apply(recommendation rec: ResourceRecommendation) {
        guard let action = rec.applyAction else { return }
        let parts = action.split(separator: ":").map(String.init)
        guard parts.count >= 2 else { return }
        switch parts[0] {
        case "pause": mutate(parts[1]) { $0.policy.paused = true }
        case "role" where parts.count == 3:
            if let role = WorkloadRole(rawValue: parts[2]) {
                mutate(parts[1]) { if !$0.policy.roles.contains(role) { $0.policy.roles.append(role) } }
            }
        case "concurrency" where parts.count == 3:
            // Only ever lowers a limit; never raises one.
            if let n = Int(parts[2]) {
                mutate(parts[1]) { p in
                    if p.policy.maxConcurrency.map({ n < $0 }) ?? true { p.policy.maxConcurrency = n }
                }
            }
        default: break
        }
    }

    // MARK: - Snapshot

    public func snapshot() -> ResourceInventorySnapshot {
        let t = now()
        var machineList = Array(machines.values).sorted { $0.id < $1.id }
        // Machine status reflects its runtimes when the host probe hasn't run yet.
        for i in machineList.indices where machineList[i].status == .unknown {
            let rs = machineList[i].runtimeProfileIDs.compactMap { profiles[$0]?.effectiveStatus(now: t, staleAfter: config.staleAfter) }
            if rs.contains(where: \.acceptsNewWork) { machineList[i].status = .online }
            else if !rs.isEmpty, rs.allSatisfy({ $0 == .offline }) { machineList[i].status = .offline }
        }
        let profileList = Array(profiles.values).sorted { ($0.profile.machineID ?? "~", $0.id) < ($1.profile.machineID ?? "~", $1.id) }
        let recs = ResourceRecommendationEngine.recommend(profiles: profileList, machines: machineList, usage: usage,
                                                          events: events, providers: catalog.providers, now: t)
        return ResourceInventorySnapshot(generatedAt: t, providers: catalog.providers, profiles: profileList, machines: machineList,
                                         events: events.suffix(200), decisions: decisions.suffix(50), recommendations: recs,
                                         usage: usage, history: history, autoRefreshPaused: autoRefreshPaused, queuedTasks: queued)
    }

    // Test/inspection hooks
    public func profileState(_ id: String) -> ResourceProfileState? { profiles[id] }
    public func activeReservationCount() -> Int { reservations.count }
    public func setStatusForTesting(_ id: String, _ status: ResourceStatus) {
        guard var s = profiles[id] else { return }
        s.status = status
        s.lastSuccess = now()
        s.restoredFromCache = false
        profiles[id] = s
    }
    public func injectModelsForTesting(_ id: String, _ models: [ResourceModelRecord]) { profiles[id]?.models = models }
}
