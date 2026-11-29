import Foundation
import Testing
@testable import FleetCore

@Suite("Wazir & DeepSeek Qualification Tests")
struct WazirDeepSeekQualificationTests {

    private func makeTempStorageDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fleet-wazir-qual-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeContext(
        taskID: String = "task-1",
        runID: String = "run-1",
        parentTaskID: String? = nil,
        classification: WazirSecurityClassification = .internalStandard
    ) -> WazirImmutableContext {
        WazirImmutableContext(
            projectID: "proj-fleet",
            repositoryID: "repo-fleet",
            repositoryFingerprint: "fp-abc123",
            repositoryRoot: "/Users/wael/Code/Fleet-wazir-deepseek",
            branch: "main",
            commitSHA: "deadbeef12345678",
            worktreeID: "wt-main",
            runID: runID,
            taskID: taskID,
            parentTaskID: parentTaskID,
            contextVersion: "v1.0",
            instructionVersion: "inst-1.0",
            securityClassification: classification,
            policyVersion: "policy-2026.11"
        )
    }

    private func makeNode(
        workerID: String,
        physicalNodeID: String? = nil,
        hostAliases: [String] = [],
        os: String = "linux",
        arch: String = "arm64",
        isLocal: Bool = false,
        isUnifiedMemory: Bool = false,
        isCloudProvider: Bool = false,
        totalMemoryMB: Double = 65536,
        availableMemoryMB: Double = 49152,
        totalVRAMMB: Double = 24576,
        availableVRAMMB: Double = 20480,
        powerWatts: Double? = 120,
        tdpWattsFallback: Double = 150,
        lifecycleState: WazirNodeLifecycleState = .available,
        authorizationStatus: WazirAuthorizationStatus = .authorized,
        freshAt: Date = Date()
    ) -> WazirLiveNodeRecord {
        WazirLiveNodeRecord(
            physicalNodeID: physicalNodeID ?? workerID,
            hostAliases: hostAliases,
            workerID: workerID,
            operatingSystem: os,
            architecture: arch,
            hardwareIdentity: "\(workerID)-hw",
            authorizationStatus: authorizationStatus,
            lastHeartbeat: freshAt,
            nodeHealth: .healthy,
            workerHealth: .healthy,
            endpointHealth: .healthy,
            gpuInventory: [
                WazirGPUDevice(
                    index: 0,
                    name: "\(workerID)-gpu",
                    totalVRAMMB: totalVRAMMB,
                    availableVRAMMB: availableVRAMMB,
                    isUnified: isUnifiedMemory
                )
            ],
            totalMemoryMB: totalMemoryMB,
            availableMemoryMB: availableMemoryMB,
            totalVRAMMB: totalVRAMMB,
            availableVRAMMB: availableVRAMMB,
            reservedMemoryMB: 0,
            reservedVRAMMB: 0,
            loadedModels: ["qwen3-coder:30b"],
            availableModels: ["qwen3-coder:30b", "deepseek-r1:32b"],
            inferenceCapacity: 4,
            executionCapacity: 4,
            queueDepth: 0,
            activeLeases: 0,
            thermalState: .nominal,
            powerConsumptionWatts: powerWatts,
            networkLatencyMs: 2.5,
            lastSuccessfulProbe: freshAt,
            telemetryTimestamp: freshAt,
            lifecycleState: lifecycleState,
            isLocal: isLocal,
            isUnifiedMemory: isUnifiedMemory,
            isCloudProvider: isCloudProvider,
            tdpWattsFallback: tdpWattsFallback
        )
    }

    // MARK: - 1. FleetFeatureFlags

    @Test("1. FleetFeatureFlags JSON backward-compatibility, all 11 flags, and safe baseline rollback")
    func featureFlagsBackwardCompatibilityAndRollback() throws {
        // Empty JSON decodes with safe defaults
        let emptyDecoded = try JSONDecoder().decode(FleetFeatureFlags.self, from: Data("{}".utf8))
        #expect(emptyDecoded.wazirScheduler == false)
        #expect(emptyDecoded.deepseekHarness == false)
        #expect(emptyDecoded.remoteOnlyExecution == true)
        #expect(emptyDecoded.hierarchicalBudgets == false)
        #expect(emptyDecoded.portableCheckpoints == false)
        #expect(emptyDecoded.automaticRecovery == false)
        #expect(emptyDecoded.providerFailover == true)
        #expect(emptyDecoded.adaptiveRouting == false)
        #expect(emptyDecoded.energyAwareScheduling == false)
        #expect(emptyDecoded.fleetbench == false)
        #expect(emptyDecoded.continuousOptimization == false)

        // Partial JSON preserves specified flags and defaults remaining ones
        let partialJSON = Data(#"{"wazir_scheduler": true, "energy_aware_scheduling": true}"#.utf8)
        let partialDecoded = try JSONDecoder().decode(FleetFeatureFlags.self, from: partialJSON)
        #expect(partialDecoded.wazirScheduler == true)
        #expect(partialDecoded.energyAwareScheduling == true)
        #expect(partialDecoded.remoteOnlyExecution == true)
        #expect(partialDecoded.providerFailover == true)
        #expect(partialDecoded.deepseekHarness == false)

        // All 11 flags round-trip via JSON
        var allEnabled = FleetFeatureFlags(
            wazirScheduler: true,
            deepseekHarness: true,
            remoteOnlyExecution: false,
            hierarchicalBudgets: true,
            portableCheckpoints: true,
            automaticRecovery: true,
            providerFailover: false,
            adaptiveRouting: true,
            energyAwareScheduling: true,
            fleetbench: true,
            continuousOptimization: true
        )
        let encoded = try JSONEncoder().encode(allEnabled)
        let roundTripped = try JSONDecoder().decode(FleetFeatureFlags.self, from: encoded)
        #expect(roundTripped == allEnabled)

        // Rollback disables experimental flags and never re-enables MacBook local runtimes
        allEnabled.rollbackToSafeBaseline()
        #expect(allEnabled.wazirScheduler == false)
        #expect(allEnabled.deepseekHarness == false)
        #expect(allEnabled.remoteOnlyExecution == true)
        #expect(allEnabled.hierarchicalBudgets == false)
        #expect(allEnabled.portableCheckpoints == false)
        #expect(allEnabled.automaticRecovery == false)
        #expect(allEnabled.adaptiveRouting == false)
        #expect(allEnabled.energyAwareScheduling == false)
        #expect(allEnabled.fleetbench == false)
        #expect(allEnabled.continuousOptimization == false)

        // Legacy FleetConfig without featureFlags defaults to remoteOnlyExecution == true and disables local MacBook runtimes
        let legacyConfigJSON = Data(#"""
        {
          "hosts": [
            {
              "id": "macbook",
              "name": "MacBook Pro",
              "os": "macos",
              "isLocal": true,
              "runtimes": [{"kind": "ollama", "port": 11434, "enabled": true}]
            },
            {
              "id": "dgx",
              "name": "DGX Spark",
              "os": "linux",
              "lanIP": "192.168.1.50",
              "isLocal": false,
              "runtimes": [{"kind": "ollama", "port": 11434, "enabled": true}]
            }
          ]
        }
        """#.utf8)
        let legacyConfig = try JSONDecoder().decode(FleetConfig.self, from: legacyConfigJSON)
        #expect(legacyConfig.featureFlags.remoteOnlyExecution == true)
        #expect(legacyConfig.host(id: "macbook")?.enabledRuntimes.isEmpty == true)
        #expect(legacyConfig.host(id: "dgx")?.enabledRuntimes.count == 1)
    }

    // MARK: - 2. RemoteOnlyExecutionPolicy

    @Test("2. RemoteOnlyExecutionPolicy blocks loopback/macbook inference and local shell execution, permits remote workers, and records audit events")
    func remoteOnlyExecutionPolicyEnforcementAndAudit() async throws {
        let dir = try makeTempStorageDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let storage = try FleetStorage(location: .directory(dir))
        let policy = RemoteOnlyExecutionPolicy(storage: storage, remoteOnlyEnabled: true)

        // Blocks 127.0.0.1:11434
        await #expect(throws: RemoteExecutionPolicyViolation.self) {
            try await policy.validateInferenceEndpoint(url: URL(string: "http://127.0.0.1:11434/api/generate")!)
        }

        // Blocks localhost:1234
        await #expect(throws: RemoteExecutionPolicyViolation.self) {
            try await policy.validateInferenceEndpoint(url: URL(string: "http://localhost:1234/v1/chat/completions")!)
        }

        // Blocks macbook host even with non-loopback IP
        await #expect(throws: RemoteExecutionPolicyViolation.self) {
            try await policy.validateInferenceEndpoint(url: URL(string: "http://192.168.1.225:11434")!, hostID: "macbook")
        }

        // Blocks local shell workload execution
        await #expect(throws: RemoteExecutionPolicyViolation.self) {
            try await policy.validateLocalExecution(command: "python3 run_eval.py", hostID: "macbook")
        }

        // Permits remote workers (dgx, jetson, studio, rtx)
        for worker in ["dgx", "jetson", "studio", "rtx"] {
            try await policy.validateInferenceEndpoint(
                url: URL(string: "http://100.100.10.20:11434/api/generate")!,
                hostID: worker,
                isLocalHost: false
            )
            try await policy.validatePrivateTaskTarget(workerID: worker, isCloudProvider: false)
        }

        // Verify audit events in memory and persisted in FleetStorage
        let inMemoryEvents = await policy.allAuditEvents()
        #expect(inMemoryEvents.count == 8)
        #expect(inMemoryEvents.filter { !$0.allowed }.count == 4)
        #expect(inMemoryEvents.filter { $0.allowed }.count == 4)

        let persistedEvents = try storage.loadAll(RemoteOnlyAuditEvent.self, namespace: "remote_only_audit_events")
        #expect(persistedEvents.count == 8)
        #expect(persistedEvents.contains { $0.operationKind == "local_shell_workload" && !$0.allowed })
        #expect(persistedEvents.contains { $0.operationKind == "private_task_egress" && $0.target == "dgx" && $0.allowed })
    }

    // MARK: - 3. WazirLiveResourceRegistry

    @Test("3. WazirLiveResourceRegistry validates all fields, 12 lifecycle states, unified vs discrete memory, and <=30s dead-worker exclusion")
    func liveResourceRegistryFieldsStatesMemoryAndFreshness() async throws {
        // 12 lifecycle states
        #expect(WazirNodeLifecycleState.allCases.count == 12)
        let expectedStates: Set<String> = [
            "UNKNOWN", "DISCOVERED", "UNAUTHORIZED", "CONNECTING",
            "AVAILABLE", "BUSY", "SATURATED", "DEGRADED",
            "DRAINING", "OFFLINE", "QUARANTINED", "RECOVERING"
        ]
        #expect(Set(WazirNodeLifecycleState.allCases.map(\.rawValue)) == expectedStates)

        // All 27+ §11 fields serialize and deserialize cleanly
        let now = Date()
        var unifiedNode = makeNode(
            workerID: "dgx-spark",
            physicalNodeID: "dgx",
            hostAliases: ["dgx.ts.net", "100.64.0.12"],
            os: "linux",
            arch: "arm64",
            isUnifiedMemory: true,
            totalMemoryMB: 131072,
            availableMemoryMB: 100000,
            totalVRAMMB: 131072,
            availableVRAMMB: 100000,
            powerWatts: 140,
            freshAt: now
        )
        unifiedNode.reservedMemoryMB = 8000
        unifiedNode.reservedVRAMMB = 4000

        let encoded = try JSONEncoder().encode(unifiedNode)
        let jsonObj = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let requiredKeys = [
            "physical_node_id", "host_aliases", "worker_id", "operating_system",
            "architecture", "hardware_identity", "authorization_status",
            "last_heartbeat", "node_health", "worker_health", "endpoint_health",
            "gpu_inventory", "total_memory", "available_memory", "total_vram",
            "available_vram", "reserved_memory", "reserved_vram",
            "loaded_models", "available_models", "inference_capacity",
            "execution_capacity", "queue_depth", "active_leases",
            "thermal_state", "power_consumption", "network_latency",
            "last_successful_probe", "telemetry_timestamp"
        ]
        for key in requiredKeys {
            #expect(jsonObj[key] != nil, "Missing §11 field \(key)")
        }

        // Unified memory accounting: no double-counting
        let unifiedMem = unifiedNode.memoryAccounting()
        #expect(unifiedMem.isUnifiedMemory == true)
        #expect(unifiedMem.effectiveTotalPoolMB == 131072)
        #expect(unifiedMem.effectiveAvailableSystemMB == 88000)
        #expect(unifiedMem.effectiveAvailableVRAMMB == 88000)

        // Discrete memory accounting: separate pools
        var discreteNode = makeNode(
            workerID: "rtx",
            os: "windows",
            arch: "x86_64",
            isUnifiedMemory: false,
            totalMemoryMB: 65536,
            availableMemoryMB: 50000,
            totalVRAMMB: 24576,
            availableVRAMMB: 20000,
            freshAt: now
        )
        discreteNode.reservedMemoryMB = 4000
        discreteNode.reservedVRAMMB = 2000
        let discreteMem = discreteNode.memoryAccounting()
        #expect(discreteMem.isUnifiedMemory == false)
        #expect(discreteMem.effectiveTotalPoolMB == 65536 + 24576)
        #expect(discreteMem.effectiveAvailableSystemMB == 46000)
        #expect(discreteMem.effectiveAvailableVRAMMB == 18000)

        // Dead-worker exclusion <= 30s from pollIntervalSeconds = 10
        let registry = WazirLiveResourceRegistry(pollIntervalSeconds: 10.0)
        let exclusionThreshold = await registry.deadWorkerExclusionSeconds
        #expect(exclusionThreshold == 30.0)
        #expect(exclusionThreshold <= 30.0)

        let freshNode = makeNode(workerID: "dgx", freshAt: now.addingTimeInterval(-25))
        let staleNode = makeNode(workerID: "jetson", freshAt: now.addingTimeInterval(-31))
        await registry.registerOrUpdate(freshNode)
        await registry.registerOrUpdate(staleNode)

        let live = await registry.liveNodes(at: now)
        #expect(live.map(\.workerID) == ["dgx"])

        let swept = await registry.sweepStaleNodes(at: now)
        #expect(swept == ["jetson"])
        let sweptNode = await registry.node(workerID: "jetson")
        #expect(sweptNode?.lifecycleState == .offline)
    }

    // MARK: - 4. WazirSchedulerAuthority

    @Test("4. WazirSchedulerAuthority excludes macbook, restricts 🔒 private tasks to LAN/Tailscale open-weight workers, prefers lower Wh/task, and emits decision record")
    func schedulerAuthorityExclusionsEnergyAndDecisionRecord() async throws {
        let now = Date()
        let registry = WazirLiveResourceRegistry(pollIntervalSeconds: 10.0)

        let macbook = makeNode(
            workerID: "macbook",
            os: "macos",
            arch: "arm64",
            isLocal: true,
            isUnifiedMemory: true,
            powerWatts: 18,
            freshAt: now
        )
        let cloudWorker = makeNode(
            workerID: "cloud-opus",
            os: "linux",
            arch: "x86_64",
            isLocal: false,
            isCloudProvider: true,
            powerWatts: 30,
            freshAt: now
        )
        let dgx = makeNode(
            workerID: "dgx",
            os: "linux",
            arch: "arm64",
            isLocal: false,
            isUnifiedMemory: true,
            isCloudProvider: false,
            powerWatts: 240,
            freshAt: now
        )
        let jetson = makeNode(
            workerID: "jetson",
            os: "linux",
            arch: "arm64",
            isLocal: false,
            isUnifiedMemory: true,
            isCloudProvider: false,
            powerWatts: 60,
            freshAt: now
        )

        for node in [macbook, cloudWorker, dgx, jetson] {
            await registry.registerOrUpdate(node)
        }

        let scheduler = WazirSchedulerAuthority(registry: registry)
        let request = WazirSchedulingRequest(
            context: makeContext(taskID: "task-priv-1", classification: .internalStandard),
            taskPromptText: "🔒 Confidential private-only inference",
            workloadKind: .inference,
            requiredMemoryMB: 8192,
            requiredVRAMMB: 8192,
            estimatedDurationSeconds: 120,
            worstCaseTokens: 4000
        )

        let decision = try await scheduler.schedule(request, at: now)
        #expect(decision.selection == "jetson")
        #expect(decision.inputs.securityClassification == .privateRestricted)
        #expect(decision.candidates.count == 4)
        #expect(decision.exclusions.contains { $0.workerID == "macbook" && $0.ruleCode == "C19_LOCAL_CONTROL_PLANE" })
        #expect(decision.exclusions.contains { $0.workerID == "cloud-opus" && $0.ruleCode == "C13_PRIVATE_EGRESS_DENIED" })
        #expect(decision.energyEstimateWh == 60.0 * (120.0 / 3600.0))
        #expect(!decision.rationale.isEmpty)

        let decisions = await scheduler.allDecisions()
        #expect(decisions.count == 1)
        #expect(decisions.first?.id == decision.id)
    }

    // MARK: - 5. WazirHierarchicalBudgetLedger

    @Test("5. WazirHierarchicalBudgetLedger enforces atomic pre-dispatch reservation, rejects over-budget concurrent dispatch, carries forward resumed task usage, and labels UNKNOWN/UNSUPPORTED quotas")
    func hierarchicalBudgetLedgerReservationCarryForwardAndCostClass() async throws {
        let dir = try makeTempStorageDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let storage1 = try FleetStorage(location: .directory(dir))
        let ledger1 = WazirHierarchicalBudgetLedger(storage: storage1)

        try await ledger1.setCap(level: .parentAgent, id: "parent-1", maxTokens: 1000)
        try await ledger1.setCap(level: .subagent, id: "sub-1", maxTokens: 1000)
        try await ledger1.setCap(level: .retry, id: "retry-0", maxTokens: 800)

        let scope1 = WazirBudgetScope(
            run: "run-1",
            parentAgent: "parent-1",
            subagent: "sub-1",
            task: "task-resume-1",
            retry: "retry-0"
        )
        let res1 = try await ledger1.reservePreDispatch(scope: scope1, worstCaseTokens: 600, costClass: .estimated)
        #expect(await ledger1.reservedTokens(level: .parentAgent, id: "parent-1") == 600)

        // Concurrent over-budget dispatch must be rejected atomically without mutating reserved tokens
        let scope2 = WazirBudgetScope(
            run: "run-1",
            parentAgent: "parent-1",
            subagent: "sub-2",
            task: "task-concurrent-2",
            retry: "retry-0"
        )
        await #expect(throws: WazirRegistryAuthorityError.self) {
            _ = try await ledger1.reservePreDispatch(scope: scope2, worstCaseTokens: 500, costClass: .estimated)
        }
        #expect(await ledger1.reservedTokens(level: .parentAgent, id: "parent-1") == 600)
        #expect(await ledger1.reservedTokens(level: .subagent, id: "sub-2") == 0)

        // Settle first reservation with actual usage
        let settled = try await ledger1.settleReservation(
            reservationID: res1.id,
            usage: WazirTokenUsageRecord(inputTokens: 200, outputTokens: 150, actualTokens: 350),
            costClass: .actual
        )
        #expect(settled.reservedTokens == 600)
        #expect(settled.actualTokens == 350)
        #expect(settled.releasedTokens == 250)
        #expect(await ledger1.consumedTokens(level: .parentAgent, id: "parent-1") == 350)
        #expect(await ledger1.reservedTokens(level: .parentAgent, id: "parent-1") == 0)

        // UNKNOWN and UNSUPPORTED cost classes are preserved
        let unknownRes = try await ledger1.reservePreDispatch(
            scope: WazirBudgetScope(task: "task-unknown"),
            worstCaseTokens: 100,
            costClass: .unknown
        )
        #expect(unknownRes.costClass == .unknown)
        let unsupportedRes = try await ledger1.reservePreDispatch(
            scope: WazirBudgetScope(task: "task-unsupported"),
            worstCaseTokens: 50,
            costClass: .unsupported
        )
        #expect(unsupportedRes.costClass == .unsupported)

        // Restart persistence: carried-forward consumed tokens survive FleetStorage reload
        let storage2 = try FleetStorage(location: .directory(dir))
        let ledger2 = WazirHierarchicalBudgetLedger(storage: storage2)
        #expect(await ledger2.carriedForwardTokens(taskID: "task-resume-1") == 350)
    }

    // MARK: - 6. WazirDurableLeaseAndRecoveryCoordinator

    @Test("6. WazirDurableLeaseAndRecoveryCoordinator persists monotonic fencingToken, rejects stale/expired leases, blocks Windows/RTX -> Jetson arm64 checkpoints, and blocks unknown-outcome replay until reconciled")
    func durableLeaseFencingPortabilityAndRecovery() async throws {
        let dir = try makeTempStorageDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = Date()

        let storage1 = try FleetStorage(location: .directory(dir))
        let coord1 = WazirDurableLeaseAndRecoveryCoordinator(storage: storage1)

        let lease1 = try await coord1.acquireLease(workerID: "dgx", taskID: "task-a", runID: "run-1", ttlSeconds: 60, at: now)
        let lease2 = try await coord1.acquireLease(workerID: "dgx", taskID: "task-b", runID: "run-1", ttlSeconds: 60, at: now)
        #expect(lease1.fencingToken == 1)
        #expect(lease2.fencingToken == 2)

        // Restore across FleetStorage restart
        let storage2 = try FleetStorage(location: .directory(dir))
        let coord2 = WazirDurableLeaseAndRecoveryCoordinator(storage: storage2)
        #expect(await coord2.currentMaxFencingToken() == 2)

        let lease3 = try await coord2.acquireLease(workerID: "jetson", taskID: "task-c", runID: "run-1", ttlSeconds: 30, at: now)
        #expect(lease3.fencingToken == 3)

        // Stale fencing token rejected
        await #expect(throws: WazirRegistryAuthorityError.self) {
            try await coord2.validateLease(leaseID: lease3.id, fencingToken: 1, workerID: "jetson", at: now)
        }

        // Wrong worker rejected
        await #expect(throws: WazirRegistryAuthorityError.self) {
            try await coord2.validateLease(leaseID: lease3.id, fencingToken: lease3.fencingToken, workerID: "dgx", at: now)
        }

        // Expired lease rejected
        await #expect(throws: WazirRegistryAuthorityError.self) {
            try await coord2.validateLease(
                leaseID: lease3.id,
                fencingToken: lease3.fencingToken,
                workerID: "jetson",
                at: now.addingTimeInterval(31)
            )
        }

        // C09 Non-portable checkpoint handoff: Windows/x86_64 RTX -> Jetson linux/arm64 blocked
        let rtxCheckpoint = WazirPortableCheckpoint(
            taskID: "task-ckpt",
            runID: "run-1",
            os: "windows",
            architecture: "x86_64",
            requiredToolchain: ["cuda-12"],
            fencingToken: lease3.fencingToken,
            payloadDigest: "sha256:abc"
        )
        let jetsonNode = makeNode(workerID: "jetson", os: "linux", arch: "arm64", freshAt: now)
        await #expect(throws: WazirRegistryAuthorityError.self) {
            try await coord2.validateCheckpointHandoff(rtxCheckpoint, targetNode: jetsonNode, availableToolchains: ["cuda-12"])
        }

        // Matching OS/arch/toolchain succeeds
        let armCheckpoint = WazirPortableCheckpoint(
            taskID: "task-ckpt",
            runID: "run-1",
            os: "linux",
            architecture: "arm64",
            requiredToolchain: ["ollama"],
            fencingToken: lease3.fencingToken,
            payloadDigest: "sha256:def"
        )
        try await coord2.validateCheckpointHandoff(armCheckpoint, targetNode: jetsonNode, availableToolchains: ["ollama"])

        // C11 Unknown-outcome blocks replay until reconciled
        try await coord2.recordUnknownOutcome(taskID: "task-unknown-1", leaseID: lease3.id, reason: "network partition", at: now)
        await #expect(throws: WazirRegistryAuthorityError.self) {
            _ = try await coord2.acquireLease(workerID: "dgx", taskID: "task-unknown-1", runID: "run-1", at: now)
        }

        try await coord2.reconcileUnknownOutcome(
            taskID: "task-unknown-1",
            reconciledBy: "operator",
            outcomeNote: "Confirmed no side effects"
        )
        let recoveredLease = try await coord2.acquireLease(workerID: "dgx", taskID: "task-unknown-1", runID: "run-1", at: now)
        #expect(recoveredLease.fencingToken == 4)
    }

    // MARK: - 7. WazirSecurityAndContextGate

    @Test("7. WazirSecurityAndContextGate detects 🔒 privacy, fails closed on .unknown, and validates 14-field immutable context")
    func securityAndContextGateValidation() throws {
        #expect(WazirSecurityAndContextGate.detectPrivateClassification(text: "🔒 Sensitive code") == .privateRestricted)
        #expect(WazirSecurityAndContextGate.detectPrivateClassification(text: "[PRIVATE] internal audit") == .privateRestricted)
        #expect(WazirSecurityAndContextGate.detectPrivateClassification(text: "", explicitClassification: nil) == .unknown)
        #expect(WazirSecurityAndContextGate.detectPrivateClassification(text: "🔒 Secret", explicitClassification: .unknown) == .unknown)

        #expect(throws: WazirRegistryAuthorityError.unknownSecurityClassification) {
            try WazirSecurityAndContextGate.validateClassification(.unknown)
        }

        // Valid 14-field context passes
        let validContext = makeContext(parentTaskID: "parent-0", classification: .privateRestricted)
        try WazirSecurityAndContextGate.validateContext(validContext)

        // Unknown classification in context fails closed
        let unknownContext = makeContext(classification: .unknown)
        #expect(throws: WazirRegistryAuthorityError.unknownSecurityClassification) {
            try WazirSecurityAndContextGate.validateContext(unknownContext)
        }

        // Missing/blank required field fails validation
        var invalidContext = validContext
        invalidContext.repositoryFingerprint = "   "
        #expect(throws: WazirRegistryAuthorityError.self) {
            try WazirSecurityAndContextGate.validateContext(invalidContext)
        }
    }

    // MARK: - 8. WazirExecutionLedgerStore

    @Test("8. WazirExecutionLedgerStore persists all 17 fields across FleetStorage restart and exports valid JSON")
    func executionLedgerPersistenceAndJSONExport() async throws {
        let dir = try makeTempStorageDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let created = Date(timeIntervalSince1970: 1_700_000_000)
        let updated = Date(timeIntervalSince1970: 1_700_000_120)
        let entry = WazirExecutionLedgerEntry(
            entryID: "entry-001",
            runID: "run-99",
            taskID: "task-42",
            parentTaskID: "task-41",
            projectID: "proj-fleet",
            title: "Run Wazir qualification suite",
            state: .verified,
            assignedWorkerID: "jetson",
            fencingToken: 7,
            securityClassification: .privateRestricted,
            policyVersion: "policy-2026.11",
            failureClass: .none,
            verificationEvidence: ["swift test passed", "exit=0"],
            decisionRecordID: "dec-123",
            estimatedEnergyWh: 2.0,
            createdAt: created,
            updatedAt: updated
        )

        let storage1 = try FleetStorage(location: .directory(dir))
        let store1 = WazirExecutionLedgerStore(storage: storage1)
        try await store1.upsert(entry)

        // Reload from new FleetStorage instance
        let storage2 = try FleetStorage(location: .directory(dir))
        let store2 = WazirExecutionLedgerStore(storage: storage2)
        let reloaded = await store2.entry(entryID: "entry-001")
        #expect(reloaded == entry)

        // Export valid JSON containing all 17 fields
        let jsonData = try await store2.exportJSON(prettyPrinted: true)
        let jsonString = try await store2.exportJSONString(prettyPrinted: true)
        #expect(!jsonString.isEmpty)

        let rawArray = try #require(JSONSerialization.jsonObject(with: jsonData) as? [[String: Any]])
        #expect(rawArray.count == 1)
        let first = try #require(rawArray.first)

        // Verify JSON decodes back to WazirExecutionLedgerEntry cleanly
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decodedEntries = try decoder.decode([WazirExecutionLedgerEntry].self, from: jsonData)
        #expect(decodedEntries == [entry])
        #expect(first["entry_id"] as? String == "entry-001")
        #expect(first["assigned_worker_id"] as? String == "jetson")
        #expect(first["fencing_token"] as? Int == 7)
        #expect(first["security_classification"] as? String == "PRIVATE")
    }
}
