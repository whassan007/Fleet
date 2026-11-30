import Foundation

/// How much output room a single model call gets, and whether the model may reason first.
///
/// A stage's token budget (2048 for a worker, 4096 for the synthesizer, ...) is the size of the
/// *answer* the stage asks for. OpenAI-compatible servers count reasoning tokens against
/// `max_tokens` too, so sending the answer budget alone as `max_tokens` lets a reasoning model
/// (gpt-oss, gemma4, qwen3 thinking, deepseek-r1, ...) spend the whole allowance thinking and
/// return no answer. That surfaced as `reasoningBudgetExhausted` even though no user ever set a
/// per-call budget.
///
/// This policy:
/// - reserves room for reasoning on top of the answer budget on every call, and
/// - after a `reasoningBudgetExhausted` failure, retries the *same* model once with reasoning
///   switched off (`reasoning_effort: "none"`, which Ollama's `/v1/chat/completions` honours)
///   instead of failing over to another model that hits the same cap.
///
/// `max_tokens` is only an upper bound: non-reasoning models stop when their answer is done, so
/// the reserve costs nothing for them.
public enum CompletionCapacityPolicy {
    public struct Plan: Equatable, Sendable {
        public var maxTokens: Int
        /// `nil` leaves the server's default; omitted from the request body when nil.
        public var reasoningEffort: String?

        public init(maxTokens: Int, reasoningEffort: String?) {
            self.maxTokens = maxTokens
            self.reasoningEffort = reasoningEffort
        }
    }

    /// Smallest answer budget ever sent.
    public static let minimumAnswerTokens = 256
    /// Reasoning allowance as a multiple of the answer budget (2048 answer -> 8192 total).
    public static let reasoningReserveMultiplier = 3
    /// Upper bound on any single call.
    public static let maximumCallTokens = 32_768

    /// Runtimes whose `/v1/chat/completions` accepts `reasoning_effort: "none"` to switch thinking off.
    /// Others (MLX, LM Studio, llama.cpp, vLLM, generic OpenAI-compatible) may reject unknown values,
    /// so they get more room instead.
    public static func supportsDisablingReasoning(_ runtime: RuntimeKind) -> Bool {
        runtime == .ollama
    }

    /// Runtimes that reject a request whose prompt plus `max_tokens` exceeds the model's context
    /// length (vLLM does). They keep the plain answer budget on the first attempt.
    public static func rejectsOversizedCompletion(_ runtime: RuntimeKind) -> Bool {
        runtime == .vllm
    }

    /// - Parameters:
    ///   - answerBudget: the stage's requested answer size.
    ///   - runtime: the worker's runtime.
    ///   - afterReasoningExhaustion: true when this same model already spent its allowance on reasoning
    ///     in this stage.
    public static func plan(answerBudget: Int, runtime: RuntimeKind, afterReasoningExhaustion: Bool) -> Plan {
        let answer = max(minimumAnswerTokens, answerBudget)
        let withReserve = min(maximumCallTokens, answer * (1 + reasoningReserveMultiplier))

        guard afterReasoningExhaustion else {
            return Plan(maxTokens: rejectsOversizedCompletion(runtime) ? answer : withReserve, reasoningEffort: nil)
        }
        if supportsDisablingReasoning(runtime) {
            // Thinking off: the answer budget plus slack is enough.
            return Plan(maxTokens: min(maximumCallTokens, answer * 2), reasoningEffort: "none")
        }
        // Cannot switch thinking off here: give it as much room as allowed.
        return Plan(maxTokens: maximumCallTokens, reasoningEffort: nil)
    }

    /// True when a stage failure means the model reasoned through its whole allowance and gave no answer.
    public static func isReasoningExhaustion(_ code: FailureCode) -> Bool {
        code == .reasoningBudgetExhausted
    }
}
