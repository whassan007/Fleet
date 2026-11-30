import FleetCore
import Foundation
import Observation

/// Main-actor façade over `ResourceStateStore`. Every screen (Resources page, sidebar, Flow, model pickers)
/// reads `snapshot` from here, so they all agree with what the scheduler sees.
@MainActor
@Observable
final class ResourceCenter {
    private(set) var snapshot: ResourceInventorySnapshot = .empty
    private(set) var isRefreshing = false
    private(set) var refreshingIDs: Set<String> = []
    private(set) var lastRefreshError: String?
    var strategy: SchedulingStrategy = .balanced
    private(set) var dismissedRecommendationIDs: Set<String> = []

    let store: ResourceStateStore
    private var loopTask: Task<Void, Never>?

    init(store: ResourceStateStore) {
        self.store = store
    }

    // MARK: Lifecycle

    /// Restores persisted profiles (marked stale until re-observed), syncs hosts.json, then starts the refresh loop.
    func start(hosts: [HostConfig]) {
        guard loopTask == nil else { return }
        loopTask = Task { [weak self] in
            guard let self else { return }
            await self.store.restore()
            await self.store.syncHosts(hosts)
            await self.store.syncInstalledCLIs()
            await self.publish()
            await self.refreshAll()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                if Task.isCancelled { break }
                await self.store.refreshDue()
                await self.publish()
            }
        }
    }

    func syncHosts(_ hosts: [HostConfig]) {
        Task { await store.syncHosts(hosts); await publish() }
    }

    /// Feeds the app's host probes (reachability + SSH hardware metrics) into the shared state.
    func ingest(hosts: [HostConfig], states: [String: HostState]) async {
        await store.syncHosts(hosts, states: states)
        await publish()
    }

    func publish() async {
        let snap = await store.snapshot()
        snapshot = snap
    }

    // MARK: Refresh

    func refreshAll() async {
        isRefreshing = true
        await store.refreshAll()
        await publish()
        isRefreshing = false
    }

    func refresh(_ profileID: String) async {
        refreshingIDs.insert(profileID)
        await store.refresh(profileID: profileID)
        await publish()
        refreshingIDs.remove(profileID)
    }

    func setAutoRefreshPaused(_ paused: Bool) {
        Task { await store.setAutoRefreshPaused(paused); await publish() }
    }

    // MARK: Connections

    /// Wizard step 3: discover without saving anything.
    func previewDiscovery(_ profile: ConnectionProfile, secret: String?) async -> DiscoveryResult {
        await store.preview(profile: profile, secret: secret)
    }

    /// Wizard step 4 / card action: 1-token execution test. Callers must get user approval first for paid providers.
    func verify(profileID: String, modelID: String) async -> ExecutionVerification {
        let r = await store.verify(profileID: profileID, modelID: modelID)
        await publish()
        return r
    }

    func verifyDraft(_ profile: ConnectionProfile, secret: String?, modelID: String) async -> ExecutionVerification {
        await store.verifyDraft(profile: profile, secret: secret, modelID: modelID)
    }

    /// Wizard step 5: persists the profile, stores the secret in the Keychain, refreshes immediately.
    @discardableResult
    func activate(_ profile: ConnectionProfile, secret: String?) async -> Result<Void, ResourceError> {
        let r = await store.upsert(profile: profile, secret: secret)
        await store.refresh(profileID: profile.id)
        await publish()
        return r
    }

    func update(_ profile: ConnectionProfile) {
        Task { _ = await store.upsert(profile: profile, secret: nil); await publish() }
    }

    func updateSecret(profileID: String, secret: String) async -> Result<Void, ResourceError> {
        let r = await store.updateSecret(profileID: profileID, secret: secret)
        await store.refresh(profileID: profileID)
        await publish()
        return r
    }

    func setEnabled(_ profileID: String, _ enabled: Bool) {
        Task { await store.mutate(profileID) { $0.enabled = enabled }; await publish() }
    }

    func setPaused(_ profileID: String, _ paused: Bool) {
        Task { await store.mutate(profileID) { $0.policy.paused = paused }; await publish() }
    }

    /// Removes the profile and its Keychain secret. Execution history and other accounts are kept.
    func remove(_ profileID: String) {
        Task { await store.remove(profileID: profileID); await publish() }
    }

    /// Scans for local servers and installed CLIs that are not registered yet. Nothing is saved.
    func discoverCandidates() async -> [ConnectionProfile] {
        await store.discoverCandidates()
    }

    // MARK: Scheduling (used by Flow / orchestration)

    func schedule(_ request: SchedulingRequest) async -> SchedulingDecision {
        let d = await store.schedule(request)
        await publish()
        return d
    }

    func release(_ reservationID: UUID, outcome: ResourceUsageRecord?) {
        Task { await store.release(reservationID: reservationID, outcome: outcome); await publish() }
    }

    // MARK: Recommendations

    func applyRecommendation(_ rec: ResourceRecommendation) {
        Task { await store.apply(recommendation: rec); await publish() }
    }

    func dismissRecommendation(_ id: String) {
        dismissedRecommendationIDs.insert(id)
    }

    var visibleRecommendations: [ResourceRecommendation] {
        snapshot.recommendations.filter { !dismissedRecommendationIDs.contains($0.id) }
    }

    // MARK: Convenience lookups shared by every screen

    func state(forHost hostID: String) -> MachineResourceState? { snapshot.machines.first { $0.id == hostID } }

    func profiles(onHost hostID: String) -> [ResourceProfileState] {
        snapshot.profiles.filter { $0.profile.machineID == hostID }
    }

    /// The status the sidebar, Flow and scheduler all use for a machine.
    func status(forHost hostID: String) -> ResourceStatus {
        state(forHost: hostID)?.status ?? .unknown
    }
}
