import Foundation
import Testing
@testable import FleetCore

@Suite("Watchdog, Resource Gate Admission & Scoped Failover")
struct WatchdogAdmissionTests {

    // MARK: - Defect 1: Watchdog policy & evaluation

    @Test("WatchdogRecoveryPolicy decodes legacy JSON missing new keys with defaults")
    func policyCodableToleratesMissingKeys() throws {
        let legacyJSON = """
        {
          "firstTokenTimeoutSeconds": 18.0,
          "inactivityTimeoutSeconds": 25.0
        }
        """
        let data = Data(legacyJSON.utf8)
        let decoded = try JSONDecoder().decode(WatchdogRecoveryPolicy.self, from: data)
        let defaults = WatchdogRecoveryPolicy()

        #expect(decoded.firstTokenTimeoutSeconds == 18.0)
        #expect(decoded.inactivityTimeoutSeconds == 25.0)
        #expect(decoded.modelLoadTimeoutSeconds == defaults.modelLoadTimeoutSeconds)
        #expect(decoded.promptPrefillSecondsPerThousandChars == defaults.promptPrefillSecondsPerThousandChars)
        #expect(decoded.maxPromptPrefillSeconds == defaults.maxPromptPrefillSeconds)
        #expect(decoded.maxExecutionDurationSeconds == defaults.maxExecutionDurationSeconds)

        let emptyDecoded = try JSONDecoder().decode(WatchdogRecoveryPolicy.self, from: Data("{}".utf8))
        #expect(emptyDecoded == defaults)

        var custom = WatchdogRecoveryPolicy()
        custom.modelLoadTimeoutSeconds = 90.0
        custom.promptPrefillSecondsPerThousandChars = 3.5
        custom.maxPromptPrefillSeconds = 120.0
        let encoded = try JSONEncoder().encode(custom)
        let roundTripped = try JSONDecoder().decode(WatchdogRecoveryPolicy.self, from: encoded)
        #expect(roundTripped == custom)
    }

    @Test("Cold model load grants model-loading budget before first-token timeout applies")
    func coldModelLoadBudget() {
        var policy = WatchdogRecoveryPolicy()
        policy.firstTokenTimeoutSeconds = 15.0
        policy.modelLoadTimeoutSeconds = 60.0

        let loadingSnap = ExecutionWatchdogSnapshot.evaluate(
            requestID: "req-load",
            elapsedSeconds: 30.0,
            tokensGenerated: 0,
            lastActivityAgeSeconds: 30.0,
            retryCount: 0,
            endpointReachable: true,
            policy: policy,
            modelAlreadyLoaded: false,
            promptCharacterCount: 0
        )
        #expect(!loadingSnap.isStalled)
        #expect(loadingSnap.state == .loadingModel)

        let waitingSnap = ExecutionWatchdogSnapshot.evaluate(
            requestID: "req-load",
            elapsedSeconds: 70.0,
            tokensGenerated: 0,
            lastActivityAgeSeconds: 70.0,
            retryCount: 0,
            endpointReachable: true,
            policy: policy,
            modelAlreadyLoaded: false,
            promptCharacterCount: 0
        )
        #expect(!waitingSnap.isStalled)
        #expect(waitingSnap.state == .waitingForFirstToken)

        let stalledSnap = ExecutionWatchdogSnapshot.evaluate(
            requestID: "req-load",
            elapsedSeconds: 76.0,
            tokensGenerated: 0,
            lastActivityAgeSeconds: 76.0,
            retryCount: 0,
            endpointReachable: true,
            policy: policy,
            modelAlreadyLoaded: false,
            promptCharacterCount: 0
        )
        #expect(stalledSnap.isStalled)
        #expect(stalledSnap.state == .stalled)

        // Already-loaded model with empty prompt still stalls after firstTokenTimeoutSeconds.
        let loadedStalled = ExecutionWatchdogSnapshot.evaluate(
            requestID: "req-loaded",
            elapsedSeconds: 16.0,
            tokensGenerated: 0,
            lastActivityAgeSeconds: 16.0,
            retryCount: 0,
            endpointReachable: true,
            policy: policy,
            modelAlreadyLoaded: true,
            promptCharacterCount: 0
        )
        #expect(loadedStalled.isStalled)
        #expect(loadedStalled.state == .stalled)
    }

    @Test("First-token allowance scales with prompt size up to maxPromptPrefillSeconds")
    func promptPrefillScaling() {
        var policy = WatchdogRecoveryPolicy()
        policy.firstTokenTimeoutSeconds = 15.0
        policy.promptPrefillSecondsPerThousandChars = 2.0
        policy.maxPromptPrefillSeconds = 50.0

        // 20k chars => 15s + 40s = 55s allowance
        let okSnap = ExecutionWatchdogSnapshot.evaluate(
            requestID: "req-prefill",
            elapsedSeconds: 45.0,
            tokensGenerated: 0,
            lastActivityAgeSeconds: 45.0,
            retryCount: 0,
            endpointReachable: true,
            policy: policy,
            modelAlreadyLoaded: true,
            promptCharacterCount: 20_000
        )
        #expect(!okSnap.isStalled)
        #expect(okSnap.state == .waitingForFirstToken)

        let overSnap = ExecutionWatchdogSnapshot.evaluate(
            requestID: "req-prefill",
            elapsedSeconds: 56.0,
            tokensGenerated: 0,
            lastActivityAgeSeconds: 56.0,
            retryCount: 0,
            endpointReachable: true,
            policy: policy,
            modelAlreadyLoaded: true,
            promptCharacterCount: 20_000
        )
        #expect(overSnap.isStalled)

        // Huge prompt is capped by maxPromptPrefillSeconds (15s + 50s = 65s)
        let cappedEffective = policy.effectiveFirstTokenTimeoutSeconds(
            modelAlreadyLoaded: true,
            promptCharacterCount: 500_000
        )
        #expect(cappedEffective == 65.0)
    }

    @Test("Reasoning tokens count as activity and prevent false first-token stalls")
    func reasoningTokensCountAsActivity() {
        let policy = WatchdogRecoveryPolicy()

        let activeReasoning = ExecutionWatchdogSnapshot.evaluate(
            requestID: "req-reason",
            elapsedSeconds: 40.0,
            tokensGenerated: 0,
            lastActivityAgeSeconds: 1.0,
            retryCount: 0,
            endpointReachable: true,
            policy: policy,
            modelAlreadyLoaded: true,
            promptCharacterCount: 500,
            reasoningTokensGenerated: 32
        )
        #expect(!activeReasoning.isStalled)
        #expect(activeReasoning.state == .generating)
        #expect(activeReasoning.tokensGenerated == 32)

        // Reasoning stream going quiet past inactivityTimeoutSeconds still stalls.
        let stalledReasoning = ExecutionWatchdogSnapshot.evaluate(
            requestID: "req-reason",
            elapsedSeconds: 65.0,
            tokensGenerated: 0,
            lastActivityAgeSeconds: 25.0,
            retryCount: 0,
            endpointReachable: true,
            policy: policy,
            modelAlreadyLoaded: true,
            promptCharacterCount: 500,
            reasoningTokensGenerated: 32
        )
        #expect(stalledReasoning.isStalled)
        #expect(stalledReasoning.state == .stalled)
    }

    @Test("Dead endpoint is still detected quickly even during cold load and large prefill")
    func deadEndpointDetectedQuickly() {
        let policy = WatchdogRecoveryPolicy()
        let deadSnap = ExecutionWatchdogSnapshot.evaluate(
            requestID: "req-dead",
            elapsedSeconds: 2.5,
            tokensGenerated: 0,
            lastActivityAgeSeconds: 2.5,
            retryCount: 0,
            endpointReachable: false,
            policy: policy,
            modelAlreadyLoaded: false,
            promptCharacterCount: 50_000
        )
        #expect(deadSnap.isStalled)
        #expect(deadSnap.state == .stalled)
    }

    // MARK: - Defect 2: Resource-gate admission

    @Test("Resource-gate rejection migrates to another host or blocks without running anyway")
    func resourceGateAdmissionMigratesOrBlocks() {
        let dgxA = FailoverWorkerCandidate(id: "dgx-a", model: "qwen3-coder:30b", host: "dgx_spark")
        let dgxB = FailoverWorkerCandidate(id: "dgx-b", model: "qwen3.6:35b", host: "dgx_spark")
        let jetson = FailoverWorkerCandidate(id: "jetson-a", model: "qwen3.6:35b", host: "jetson_thor")

        // Admitted when no rejection reason.
        let admitted = HealthAwareScheduler.evaluateResourceGateAdmission(
            worker: dgxA,
            rejectionReason: nil,
            candidates: [dgxA, dgxB, jetson],
            excludingTriedIDs: []
        )
        #expect(admitted == .admitted)

        // Rejected on saturated host migrates to another host, skipping sibling on same host.
        let migrated = HealthAwareScheduler.evaluateResourceGateAdmission(
            worker: dgxA,
            rejectionReason: "Host saturated: 4/4 slots in use",
            candidates: [dgxA, dgxB, jetson],
            excludingTriedIDs: []
        )
        #expect(migrated == .migrate(to: jetson, failureScope: .hostWide, rejectionReason: "Host saturated: 4/4 slots in use"))

        // When only same-host sibling remains, must block instead of running anyway or picking same host.
        let blocked = HealthAwareScheduler.evaluateResourceGateAdmission(
            worker: dgxA,
            rejectionReason: "Host saturated: 4/4 slots in use",
            candidates: [dgxA, dgxB],
            excludingTriedIDs: []
        )
        #expect(blocked == .block(reason: "Host saturated: 4/4 slots in use", failureScope: .hostWide))
    }

    // MARK: - Defect 3: Scoped failover classification & selection

    @Test("Failure scope classifier distinguishes provider-wide, host-wide, and model-specific errors")
    func failureScopeClassification() {
        #expect(HealthAwareScheduler.classifyFailoverScope(errorMessage: "HTTP 401 Unauthorized: invalid API key", isCloudWorker: true) == .providerWide)
        #expect(HealthAwareScheduler.classifyFailoverScope(errorMessage: "Error 429: rate limit exceeded", isCloudWorker: true) == .providerWide)
        #expect(HealthAwareScheduler.classifyFailoverScope(errorMessage: "Monthly quota exhausted", isCloudWorker: true) == .providerWide)
        #expect(HealthAwareScheduler.classifyFailoverScope(errorMessage: "Cloud CLI claude is not executable at /usr/local/bin/claude", isCloudWorker: true) == .providerWide)
        #expect(HealthAwareScheduler.classifyFailoverScope(errorMessage: "Cloud CLI codex exited (127): command not found", isCloudWorker: true) == .providerWide)
        #expect(HealthAwareScheduler.classifyFailoverScope(errorMessage: "Stale CLI detected; upgrade required", isCloudWorker: true) == .providerWide)

        #expect(HealthAwareScheduler.classifyFailoverScope(errorMessage: "Host saturated: no execution slots", isCloudWorker: false, isResourceGateRejection: true) == .hostWide)
        #expect(HealthAwareScheduler.classifyFailoverScope(errorMessage: "Connection refused", isCloudWorker: false) == .hostWide)
        #expect(HealthAwareScheduler.classifyFailoverScope(errorMessage: "any error", isCloudWorker: false, isHostOffline: true) == .hostWide)

        #expect(HealthAwareScheduler.classifyFailoverScope(errorMessage: "Model returned no answer text", isCloudWorker: true) == .modelSpecific)
        #expect(HealthAwareScheduler.classifyFailoverScope(errorMessage: "Model spent its token budget on reasoning and returned no answer", isCloudWorker: true) == .modelSpecific)
        #expect(HealthAwareScheduler.classifyFailoverScope(errorMessage: "HTTP 404: model 'foo' not found", isCloudWorker: true) == .modelSpecific)
        #expect(HealthAwareScheduler.classifyFailoverScope(errorMessage: "maximum context length 4010 exceeded", isCloudWorker: true) == .modelSpecific)
    }

    @Test("Provider-level failure excludes same cloud provider; model-specific failure still prefers sibling")
    func failoverProviderExclusionVsModelSpecific() {
        let claudeOpus = FailoverWorkerCandidate(id: "c-opus", model: "claude-opus", host: "claude", cloudProviderID: "claude")
        let claudeSonnet = FailoverWorkerCandidate(id: "c-sonnet", model: "claude-sonnet", host: "claude", cloudProviderID: "claude")
        let codexAstra = FailoverWorkerCandidate(id: "x-astra", model: "gpt-6-astra", host: "codex", cloudProviderID: "codex")
        let localQwen = FailoverWorkerCandidate(id: "dgx-qwen", model: "qwen3-coder:30b", host: "dgx_spark")
        let pool = [claudeOpus, claudeSonnet, codexAstra, localQwen]

        // Provider-level auth/quota/CLI failure must skip claudeSonnet and jump to codexAstra.
        let afterProviderFailure = HealthAwareScheduler.selectFailoverCandidate(
            from: claudeOpus,
            failureScope: .providerWide,
            in: pool,
            excludingTriedIDs: [claudeOpus.id]
        )
        #expect(afterProviderFailure == codexAstra)

        // If only sibling models of the failed provider exist, failover returns nil.
        let noCrossProvider = HealthAwareScheduler.selectFailoverCandidate(
            from: claudeOpus,
            failureScope: .providerWide,
            in: [claudeOpus, claudeSonnet],
            excludingTriedIDs: [claudeOpus.id]
        )
        #expect(noCrossProvider == nil)

        // Model-specific failure may still try a sibling model on the same cloud provider.
        let afterModelFailure = HealthAwareScheduler.selectFailoverCandidate(
            from: claudeOpus,
            failureScope: .modelSpecific,
            in: pool,
            excludingTriedIDs: [claudeOpus.id]
        )
        #expect(afterModelFailure == claudeSonnet)

        // Accumulated provider exclusion persists across a subsequent model-specific failure on another provider.
        let afterSecondFailure = HealthAwareScheduler.selectFailoverCandidate(
            from: codexAstra,
            failureScope: .modelSpecific,
            in: pool,
            excludingTriedIDs: [claudeOpus.id, codexAstra.id],
            excludingProviders: ["claude"]
        )
        #expect(afterSecondFailure == localQwen)
    }

    @Test("Host-wide exclusion skips all models on saturated host")
    func failoverHostExclusion() {
        let dgxCoder = FailoverWorkerCandidate(id: "dgx-1", model: "qwen3-coder:30b", host: "dgx_spark")
        let dgxVision = FailoverWorkerCandidate(id: "dgx-2", model: "qwen3.6:35b", host: "dgx_spark")
        let jetson = FailoverWorkerCandidate(id: "jetson-1", model: "qwen3.6:35b", host: "jetson_thor")

        let next = HealthAwareScheduler.selectFailoverCandidate(
            from: dgxCoder,
            failureScope: .hostWide,
            in: [dgxCoder, dgxVision, jetson],
            excludingTriedIDs: [dgxCoder.id]
        )
        #expect(next == jetson)

        let noneLeft = HealthAwareScheduler.selectFailoverCandidate(
            from: dgxCoder,
            failureScope: .hostWide,
            in: [dgxCoder, dgxVision],
            excludingTriedIDs: [dgxCoder.id]
        )
        #expect(noneLeft == nil)
    }
}
