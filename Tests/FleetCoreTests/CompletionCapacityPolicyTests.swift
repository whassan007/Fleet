import Foundation
import Testing
@testable import FleetCore

@Suite("Completion capacity: reasoning models get room to answer")
struct CompletionCapacityPolicyTests {
    @Test("A worker's 2048-token answer budget is sent with reasoning room on top")
    func firstAttemptReservesReasoningRoom() {
        let plan = CompletionCapacityPolicy.plan(answerBudget: 2048, runtime: .ollama, afterReasoningExhaustion: false)
        #expect(plan.maxTokens == 8192)
        #expect(plan.maxTokens > 2048)
        #expect(plan.reasoningEffort == nil)
    }

    @Test("Synthesizer budget scales the same way and never exceeds the per-call ceiling")
    func reserveIsCapped() {
        #expect(CompletionCapacityPolicy.plan(answerBudget: 4096, runtime: .mlx, afterReasoningExhaustion: false).maxTokens == 16_384)
        #expect(CompletionCapacityPolicy.plan(answerBudget: 100_000, runtime: .ollama, afterReasoningExhaustion: false).maxTokens
                == CompletionCapacityPolicy.maximumCallTokens)
    }

    @Test("Tiny budgets are raised to the minimum answer size")
    func minimumAnswer() {
        let plan = CompletionCapacityPolicy.plan(answerBudget: 10, runtime: .ollama, afterReasoningExhaustion: false)
        #expect(plan.maxTokens == CompletionCapacityPolicy.minimumAnswerTokens * (1 + CompletionCapacityPolicy.reasoningReserveMultiplier))
    }

    @Test("vLLM keeps the plain answer budget first, since it rejects prompt + max_tokens over the context length")
    func vllmFirstAttemptUnchanged() {
        let plan = CompletionCapacityPolicy.plan(answerBudget: 2048, runtime: .vllm, afterReasoningExhaustion: false)
        #expect(plan.maxTokens == 2048)
        #expect(plan.reasoningEffort == nil)
    }

    @Test("After reasoning exhaustion on Ollama, the same model is retried with reasoning switched off")
    func ollamaRecoveryDisablesReasoning() {
        let plan = CompletionCapacityPolicy.plan(answerBudget: 2048, runtime: .ollama, afterReasoningExhaustion: true)
        #expect(plan.reasoningEffort == "none")
        #expect(plan.maxTokens == 4096)
    }

    @Test("Runtimes that may reject reasoning_effort \"none\" get maximum room instead")
    func otherRuntimesGetMoreRoom() {
        for runtime in [RuntimeKind.mlx, .lmstudio, .llamacpp, .vllm, .openaiCompatible] {
            let plan = CompletionCapacityPolicy.plan(answerBudget: 2048, runtime: runtime, afterReasoningExhaustion: true)
            #expect(plan.reasoningEffort == nil)
            #expect(plan.maxTokens == CompletionCapacityPolicy.maximumCallTokens)
        }
    }

    @Test("The live 'spent its token budget on reasoning' failure is classified as reasoning exhaustion")
    func classifierMatchesLiveMessage() {
        let d = FailureClassifier.classify(taskID: "w0", errorMessage: "Model spent its token budget on reasoning and returned no answer")
        #expect(CompletionCapacityPolicy.isReasoningExhaustion(d.code))
        #expect(d.penalizeIntrinsicModelQuality == false)
    }

    @Test("Request body carries the reserved max_tokens and omits reasoning_effort when nil")
    func requestBodyEncoding() throws {
        let plan = CompletionCapacityPolicy.plan(answerBudget: 2048, runtime: .ollama, afterReasoningExhaustion: false)
        let body = try ChatClient.requestBody(model: "gpt-oss:20b", messages: [.user("hi")], maxTokens: plan.maxTokens,
                                              temperature: 0.4, reasoningEffort: plan.reasoningEffort)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["max_tokens"] as? Int == 8192)
        #expect(json["reasoning_effort"] == nil)

        let retry = CompletionCapacityPolicy.plan(answerBudget: 2048, runtime: .ollama, afterReasoningExhaustion: true)
        let retryBody = try ChatClient.requestBody(model: "gpt-oss:20b", messages: [.user("hi")], maxTokens: retry.maxTokens,
                                                   temperature: 0.4, reasoningEffort: retry.reasoningEffort)
        let retryJSON = try #require(JSONSerialization.jsonObject(with: retryBody) as? [String: Any])
        #expect(retryJSON["reasoning_effort"] as? String == "none")
    }
}
