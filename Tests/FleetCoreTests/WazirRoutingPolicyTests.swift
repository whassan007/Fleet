import Foundation
import Testing
@testable import FleetCore

@Suite("Wazir Routing Policy Tests")
struct WazirRoutingPolicyTests {
    private let fixedNow = Date(timeIntervalSince1970: 1_764_370_000)

    @Test("Gemini available gets no priority")
    func geminiAvailableGetsNoPriority() {
        let geminiCloud = WazirRoutingCandidate(
            model: "gemini-4-argon-high",
            hostID: "agy",
            runtime: .openaiCompatible,
            isCloud: true,
            isLoaded: true
        )
        let remoteGPU = WazirRoutingCandidate(
            model: "qwen3-coder:30b",
            hostID: "dgx",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true
        )

        let decision = WazirRoutingPolicy.selectPlanner(
            candidates: [geminiCloud, remoteGPU],
            pin: nil,
            policy: .default,
            now: fixedNow
        )

        #expect(decision.selectedCandidateID == remoteGPU.id)
        #expect(decision.classification == .dynamicallySelected)
        #expect(decision.decisionAuthority == "wazir")
        #expect(decision.harness == "deepseek-harness")
        #expect(decision.rankedAlternatives == [geminiCloud.id])

        // Even when both candidates share identical surface/host/loaded facts, Gemini gets no special boost over a lexically earlier model.
        let geminiSameHost = WazirRoutingCandidate(
            model: "gemini-4-argon-high",
            hostID: "agy",
            runtime: .openaiCompatible,
            isCloud: true,
            isLoaded: true
        )
        let alphaSameHost = WazirRoutingCandidate(
            model: "alpha-planner",
            hostID: "agy",
            runtime: .openaiCompatible,
            isCloud: true,
            isLoaded: true
        )

        let tieDecision = WazirRoutingPolicy.selectPlanner(
            candidates: [geminiSameHost, alphaSameHost],
            pin: nil,
            policy: .default,
            now: fixedNow
        )

        #expect(tieDecision.selectedCandidateID == alphaSameHost.id)
        #expect(tieDecision.classification == .dynamicallySelected)
    }

    @Test("DeepSeek inference model is preferred while deepseek-harness is excluded")
    func deepSeekInferenceModelPreferred() {
        let gemini = WazirRoutingCandidate(
            model: "gemini-4-argon-high",
            hostID: "agy",
            runtime: .openaiCompatible,
            isCloud: true,
            isLoaded: true
        )
        let qwenLoaded = WazirRoutingCandidate(
            model: "qwen3-coder-next",
            hostID: "dgx",
            runtime: .lmstudio,
            isCloud: false,
            isLoaded: true
        )
        let harnessNonModel = WazirRoutingCandidate(
            model: "deepseek-harness",
            hostID: "dgx",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true
        )
        let deepSeekInference = WazirRoutingCandidate(
            model: "deepseek-r1:70b",
            hostID: "jetson",
            runtime: .ollama,
            isCloud: false,
            isLoaded: false
        )

        let decision = WazirRoutingPolicy.selectPlanner(
            candidates: [gemini, qwenLoaded, harnessNonModel, deepSeekInference],
            pin: nil,
            policy: .default,
            now: fixedNow
        )

        #expect(decision.selectedCandidateID == deepSeekInference.id)
        #expect(decision.classification == .policyPreferred)
        #expect(decision.decisionAuthority == "wazir")
        #expect(decision.harness == "deepseek-harness")
        #expect(decision.rationale.lowercased().contains("deepseek"))
        #expect(decision.excludedCandidates.contains { $0.candidateID == harnessNonModel.id })
        #expect(!decision.rankedAlternatives.contains(harnessNonModel.id))
    }

    @Test("DeepSeek absent yields explicit auditable rationale")
    func deepSeekAbsentYieldsExplicitAuditableRationale() {
        let candidateA = WazirRoutingCandidate(
            model: "qwen3-coder:30b",
            hostID: "dgx",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true
        )
        let candidateB = WazirRoutingCandidate(
            model: "claude-opus-5-5-high",
            hostID: "claude-code",
            runtime: .openaiCompatible,
            isCloud: true,
            isLoaded: true
        )

        let decision = WazirRoutingPolicy.selectPlanner(
            candidates: [candidateB, candidateA],
            pin: nil,
            policy: .default,
            now: fixedNow
        )

        #expect(decision.selectedCandidateID == candidateA.id)
        #expect(decision.classification == .dynamicallySelected)
        #expect(decision.rationale.contains("No preferred (DeepSeek inference) model"))
        #expect(decision.rationale.contains(candidateA.model))
    }

    @Test("Control-plane host is never selected, including when it is the only host or pinned")
    func controlPlaneHostNeverSelected() {
        let macbookDeepSeek = WazirRoutingCandidate(
            model: "deepseek-r1:32b",
            hostID: "macbook",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true,
            isControlPlaneHost: true
        )
        let customLocalDeepSeek = WazirRoutingCandidate(
            model: "deepseek-v3",
            hostID: "local-control",
            runtime: .mlx,
            isCloud: false,
            isLoaded: true,
            isControlPlaneHost: true
        )
        let remoteFallback = WazirRoutingCandidate(
            model: "llama-3.3-70b",
            hostID: "dgx",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true,
            isControlPlaneHost: false
        )

        // 1. Control-plane candidates are excluded even if they host DeepSeek inference models.
        let mixedDecision = WazirRoutingPolicy.selectPlanner(
            candidates: [macbookDeepSeek, customLocalDeepSeek, remoteFallback],
            pin: nil,
            policy: .default,
            now: fixedNow
        )
        #expect(mixedDecision.selectedCandidateID == remoteFallback.id)
        #expect(mixedDecision.classification == .dynamicallySelected)
        #expect(mixedDecision.excludedCandidates.count == 2)
        #expect(mixedDecision.excludedCandidates.allSatisfy { $0.reason.lowercased().contains("control-plane") })

        // 2. When control-plane host is the only host, selection is nil with an explanation.
        let onlyControlPlaneDecision = WazirRoutingPolicy.selectPlanner(
            candidates: [macbookDeepSeek],
            pin: nil,
            policy: .default,
            now: fixedNow
        )
        #expect(onlyControlPlaneDecision.selectedCandidateID == nil)
        #expect(onlyControlPlaneDecision.selectedCandidateIDs.isEmpty)
        #expect(onlyControlPlaneDecision.excludedCandidates.count == 1)
        #expect(onlyControlPlaneDecision.excludedCandidates.first?.candidateID == macbookDeepSeek.id)
        #expect(onlyControlPlaneDecision.rationale.lowercased().contains("control-plane"))

        // 3. A user pin cannot override control-plane host exclusion.
        let pinnedControlPlaneWithRemote = WazirRoutingPolicy.selectPlanner(
            candidates: [macbookDeepSeek, remoteFallback],
            pin: macbookDeepSeek.id,
            policy: .default,
            now: fixedNow
        )
        #expect(pinnedControlPlaneWithRemote.selectedCandidateID == remoteFallback.id)
        #expect(pinnedControlPlaneWithRemote.classification == .recoverySelected)
        #expect(pinnedControlPlaneWithRemote.rationale.contains(macbookDeepSeek.id))
        #expect(pinnedControlPlaneWithRemote.excludedCandidates.contains { $0.candidateID == macbookDeepSeek.id })

        let pinnedControlPlaneOnly = WazirRoutingPolicy.selectPlanner(
            candidates: [macbookDeepSeek],
            pin: macbookDeepSeek.id,
            policy: .default,
            now: fixedNow
        )
        #expect(pinnedControlPlaneOnly.selectedCandidateID == nil)
        #expect(pinnedControlPlaneOnly.classification == .recoverySelected)
        #expect(pinnedControlPlaneOnly.rationale.contains(macbookDeepSeek.id))
    }

    @Test("Valid user pin is honoured")
    func userPinHonoured() {
        let deepSeekCandidate = WazirRoutingCandidate(
            model: "deepseek-r1:70b",
            hostID: "dgx",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true
        )
        let pinnedCandidate = WazirRoutingCandidate(
            model: "qwen3-30b-a3b",
            hostID: "rtx",
            runtime: .ollama,
            isCloud: false,
            isLoaded: false
        )

        let decision = WazirRoutingPolicy.selectPlanner(
            candidates: [deepSeekCandidate, pinnedCandidate],
            pin: pinnedCandidate.id,
            policy: .default,
            now: fixedNow
        )

        #expect(decision.selectedCandidateID == pinnedCandidate.id)
        #expect(decision.classification == .userPinned)
        #expect(decision.rationale.contains(pinnedCandidate.model))
        #expect(decision.rankedAlternatives == [deepSeekCandidate.id])
    }

    @Test("Missing pin yields recoverySelected naming the missing pin")
    func missingPinIsRecoverySelected() {
        let availableA = WazirRoutingCandidate(
            model: "deepseek-r1:32b",
            hostID: "dgx",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true
        )
        let availableB = WazirRoutingCandidate(
            model: "qwen3-coder:30b",
            hostID: "jetson",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true
        )
        let missingPin = "studio::mlx::missing-planner-70b"

        let decision = WazirRoutingPolicy.selectPlanner(
            candidates: [availableB, availableA],
            pin: missingPin,
            policy: .default,
            now: fixedNow
        )

        #expect(decision.selectedCandidateID == availableA.id)
        #expect(decision.classification == .recoverySelected)
        #expect(decision.rationale.contains(missingPin))
        #expect(decision.rankedAlternatives == [availableB.id])
    }

    @Test("Determinism under input reordering")
    func determinismUnderInputReordering() {
        let c1 = WazirRoutingCandidate(
            model: "qwen3-coder:30b",
            hostID: "dgx",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true,
            sizeBytes: 20_000_000_000,
            hostMemoryGB: 128,
            measuredQualityScore: 0.91
        )
        let c2 = WazirRoutingCandidate(
            model: "llama-3.3-70b",
            hostID: "jetson",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true,
            sizeBytes: 42_000_000_000,
            hostMemoryGB: 64,
            measuredQualityScore: 0.91
        )
        let c3 = WazirRoutingCandidate(
            model: "gemini-4-argon-high",
            hostID: "agy",
            runtime: .openaiCompatible,
            isCloud: true,
            isLoaded: true
        )
        let c4 = WazirRoutingCandidate(
            model: "mistral-small",
            hostID: "rtx",
            runtime: .lmstudio,
            isCloud: false,
            isLoaded: false,
            sizeBytes: 12_000_000_000,
            hostMemoryGB: 24
        )
        let c5 = WazirRoutingCandidate(
            model: "local-planner",
            hostID: "macbook",
            runtime: .mlx,
            isCloud: false,
            isLoaded: true,
            isControlPlaneHost: true
        )

        let permutations: [[WazirRoutingCandidate]] = [
            [c1, c2, c3, c4, c5],
            [c5, c4, c3, c2, c1],
            [c3, c1, c5, c2, c4],
            [c2, c4, c1, c5, c3],
            [c4, c5, c2, c3, c1]
        ]

        let baselinePlanner = WazirRoutingPolicy.selectPlanner(
            candidates: permutations[0],
            pin: nil,
            policy: .default,
            now: fixedNow
        )
        let baselineWorkers = WazirRoutingPolicy.selectWorkers(
            candidates: permutations[0],
            policy: .default,
            limit: 4,
            now: fixedNow
        )

        for perm in permutations.dropFirst() {
            let plannerDecision = WazirRoutingPolicy.selectPlanner(
                candidates: perm,
                pin: nil,
                policy: .default,
                now: fixedNow
            )
            let workerDecision = WazirRoutingPolicy.selectWorkers(
                candidates: perm,
                policy: .default,
                limit: 4,
                now: fixedNow
            )
            #expect(plannerDecision == baselinePlanner)
            #expect(workerDecision == baselineWorkers)
        }
    }

    @Test("Provider names and model-size substrings do not affect dynamic ranking")
    func providerNamesDoNotAffectDynamicRanking() {
        // Famous provider/model names and "120b" suffix with unknown sizeBytes on a 16 GB host:
        // Size is nil, so it must NOT be guessed as 65 GB from "120b".
        let famousNames: [WazirRoutingCandidate] = [
            WazirRoutingCandidate(
                model: "gemini-4-argon-high",
                hostID: "node-a",
                runtime: .ollama,
                isCloud: false,
                isLoaded: true,
                sizeBytes: nil,
                hostMemoryGB: 16
            ),
            WazirRoutingCandidate(
                model: "claude-opus-5-5-high",
                hostID: "node-a",
                runtime: .ollama,
                isCloud: false,
                isLoaded: true,
                sizeBytes: nil,
                hostMemoryGB: 16
            ),
            WazirRoutingCandidate(
                model: "nemotron-3.5-super",
                hostID: "node-a",
                runtime: .ollama,
                isCloud: false,
                isLoaded: true,
                sizeBytes: nil,
                hostMemoryGB: 16
            ),
            WazirRoutingCandidate(
                model: "qwen3-coder-next",
                hostID: "node-a",
                runtime: .ollama,
                isCloud: false,
                isLoaded: true,
                sizeBytes: nil,
                hostMemoryGB: 16
            ),
            WazirRoutingCandidate(
                model: "aardvark-120b",
                hostID: "node-a",
                runtime: .ollama,
                isCloud: false,
                isLoaded: true,
                sizeBytes: nil,
                hostMemoryGB: 16
            )
        ]

        let decision = WazirRoutingPolicy.selectPlanner(
            candidates: famousNames,
            pin: nil,
            policy: .default,
            now: fixedNow
        )

        // All declared facts are equal, so pure lexical order on host/model/kind selects "aardvark-120b",
        // proving neither provider names nor "120b" size guessing alter the ranking.
        #expect(decision.selectedCandidateID == "node-a::ollama::aardvark-120b")
        #expect(decision.classification == .dynamicallySelected)
        #expect(decision.rankedAlternatives == [
            "node-a::ollama::claude-opus-5-5-high",
            "node-a::ollama::gemini-4-argon-high",
            "node-a::ollama::nemotron-3.5-super",
            "node-a::ollama::qwen3-coder-next"
        ])

        // When measured quality score or declared sizeBytes/hostMemoryGB differ, facts govern ordering.
        let oversizedDeclared = WazirRoutingCandidate(
            model: "aaa-oversized",
            hostID: "node-a",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true,
            sizeBytes: 40_000_000_000,
            hostMemoryGB: 24
        )
        let fittingDeclared = WazirRoutingCandidate(
            model: "zzz-fitting",
            hostID: "node-a",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true,
            sizeBytes: 12_000_000_000,
            hostMemoryGB: 24
        )
        let memoryDecision = WazirRoutingPolicy.selectPlanner(
            candidates: [oversizedDeclared, fittingDeclared],
            pin: nil,
            policy: .default,
            now: fixedNow
        )
        #expect(memoryDecision.selectedCandidateID == fittingDeclared.id)
    }

    @Test("Decision record and policy round-trip through JSON")
    func decisionRecordRoundTripsThroughJSON() throws {
        let macbookCandidate = WazirRoutingCandidate(
            model: "deepseek-r1:14b",
            hostID: "macbook",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true,
            isControlPlaneHost: true
        )
        let dgxPreferred = WazirRoutingCandidate(
            model: "deepseek-r1:70b",
            hostID: "dgx",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true,
            sizeBytes: 42_000_000_000,
            hostMemoryGB: 128,
            measuredQualityScore: 0.96,
            measuredLatencyMs: 420.5
        )
        let jetsonAlt = WazirRoutingCandidate(
            model: "qwen3:30b",
            hostID: "jetson",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true
        )

        let policy = WazirRoutingPolicy(
            preferredPlannerMatchers: WazirRoutingPolicy.defaultPreferredPlannerMatchers,
            cloudAllowed: true,
            hostOrder: ["dgx", "jetson"],
            defaultWorkerLimit: 6,
            policyProvenance: "wazir-test-policy-v1"
        )

        let decision = WazirRoutingPolicy.selectPlanner(
            candidates: [macbookCandidate, dgxPreferred, jetsonAlt],
            pin: nil,
            policy: policy,
            now: fixedNow
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let decoder = JSONDecoder()

        let decisionData = try encoder.encode(decision)
        let decodedDecision = try decoder.decode(WazirRoutingDecision.self, from: decisionData)
        #expect(decodedDecision == decision)
        #expect(decodedDecision.selectedCandidateID == dgxPreferred.id)
        #expect(decodedDecision.classification == .policyPreferred)
        #expect(decodedDecision.decisionAuthority == "wazir")
        #expect(decodedDecision.harness == "deepseek-harness")
        #expect(decodedDecision.policyProvenance == "wazir-test-policy-v1")
        #expect(decodedDecision.timestamp == fixedNow)
        #expect(decodedDecision.rankedAlternatives == [jetsonAlt.id])
        #expect(decodedDecision.excludedCandidates.count == 1)

        let policyData = try encoder.encode(policy)
        let decodedPolicy = try decoder.decode(WazirRoutingPolicy.self, from: policyData)
        #expect(decodedPolicy == policy)
    }

    @Test("Workers spread across hosts round-robin with loaded first and control-plane excluded")
    func workersSpreadAcrossHosts() {
        let macbookLoaded = WazirRoutingCandidate(
            model: "qwen3:14b",
            hostID: "macbook",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true,
            isControlPlaneHost: true
        )
        let dgxUnloaded = WazirRoutingCandidate(
            model: "alpha-unloaded",
            hostID: "dgx",
            runtime: .ollama,
            isCloud: false,
            isLoaded: false
        )
        let dgxLoaded1 = WazirRoutingCandidate(
            model: "beta-loaded-1",
            hostID: "dgx",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true
        )
        let dgxLoaded2 = WazirRoutingCandidate(
            model: "gamma-loaded-2",
            hostID: "dgx",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true
        )
        let jetsonLoaded = WazirRoutingCandidate(
            model: "delta-loaded",
            hostID: "jetson",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true
        )
        let jetsonUnloaded = WazirRoutingCandidate(
            model: "epsilon-unloaded",
            hostID: "jetson",
            runtime: .ollama,
            isCloud: false,
            isLoaded: false
        )
        let rtxLoaded = WazirRoutingCandidate(
            model: "zeta-loaded",
            hostID: "rtx",
            runtime: .ollama,
            isCloud: false,
            isLoaded: true
        )

        let allCandidates = [
            macbookLoaded,
            dgxUnloaded,
            dgxLoaded1,
            dgxLoaded2,
            jetsonLoaded,
            jetsonUnloaded,
            rtxLoaded
        ]

        let workerDecision = WazirRoutingPolicy.selectWorkers(
            candidates: allCandidates,
            policy: .default,
            limit: 5,
            now: fixedNow
        )

        let selectedWorkers = workerDecision.resolveWorkers(in: allCandidates)
        // Idle models on hosts that already have a loaded model are not selected, even with spare limit.
        #expect(selectedWorkers.count == 4)
        #expect(selectedWorkers.allSatisfy { $0.isLoaded })
        #expect(!selectedWorkers.contains { $0.hostID == "macbook" })
        #expect(workerDecision.excludedCandidates.contains { $0.candidateID == macbookLoaded.id })

        // First round picks one loaded worker from each of the 3 non-control-plane hosts (dgx, jetson, rtx)
        let firstRoundHosts = Array(selectedWorkers.prefix(3).map(\.hostID))
        #expect(Set(firstRoundHosts) == Set(["dgx", "jetson", "rtx"]))
        #expect(selectedWorkers.prefix(3).allSatisfy { $0.isLoaded })

        // Within dgx, loaded models ("beta-loaded-1", "gamma-loaded-2") come before unloaded ("alpha-unloaded") even though "alpha" is lexically earlier.
        let dgxSelected = selectedWorkers.filter { $0.hostID == "dgx" }.map(\.model)
        #expect(dgxSelected == ["beta-loaded-1", "gamma-loaded-2"])
    }

    @Test("An idle host is asked to load at most one model")
    func idleHostOffersSingleModel() {
        let candidates = ["a-model", "b-model", "c-model"].map {
            WazirRoutingCandidate(model: $0, hostID: "dgx")
        }
        let decision = WazirRoutingPolicy.selectWorkers(candidates: candidates, limit: 8, now: fixedNow)
        #expect(decision.resolveWorkers(in: candidates).map(\.model) == ["a-model"])
    }
}

struct WazirRoutingPolicyFitAndOwnershipTests {
    private typealias C = WazirRoutingCandidate
    private let gib: Int64 = 1_000_000_000

    private func planner(_ candidates: [C]) -> String? {
        WazirRoutingPolicy.selectPlanner(candidates: candidates).resolvePlanner(in: candidates)?.hostID
    }

    @Test func preferredModelThatCannotFitIsNotSelected() {
        let candidates = [
            C(model: "deepseek-huge", hostID: "small", sizeBytes: 400 * gib, hostMemoryGB: 16),
            C(model: "other", hostID: "big", sizeBytes: 5 * gib, hostMemoryGB: 128),
        ]
        #expect(planner(candidates) == "big")
        #expect(planner([candidates[0]]) == nil)
    }

    @Test func hostNameAloneNeverMarksTheControlPlane() {
        #expect(planner([C(model: "m", hostID: "macbook-render-node", isLoaded: true)]) == "macbook-render-node")
        #expect(planner([C(model: "m", hostID: "desk", isLoaded: true, isControlPlaneHost: true)]) == nil)
    }

    @Test func ownedIdleMachineBeatsMeteredCloud() {
        let candidates = [
            C(model: "cloud", hostID: "provider", isCloud: true, isLoaded: true),
            C(model: "idle", hostID: "gpu", sizeBytes: 18 * gib, hostMemoryGB: 128),
        ]
        #expect(planner(candidates) == "gpu")
        let workers = WazirRoutingPolicy.selectWorkers(candidates: candidates).resolveWorkers(in: candidates)
        #expect(workers.first?.hostID == "gpu")
    }
}
