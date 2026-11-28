import Foundation

/// Credentials handed to an adapter for one call. Never persisted by adapters, never logged.
public struct ResolvedCredential: Sendable {
    public var secret: String?
    public init(secret: String?) { self.secret = secret }
    public static let none = ResolvedCredential(secret: nil)
}

/// The single interface every platform integration implements.
/// Adapters must declare what they support and return `.unsupported` observations for the rest.
public protocol ResourceProviderAdapter: Sendable {
    /// Matches `ProviderDescriptor.adapterID`.
    var adapterID: String { get }
    /// Capabilities this adapter can provide for the given provider.
    func capabilities(for provider: ProviderDescriptor) -> Set<AdapterCapability>
    /// Cheap discovery: reachability, auth, models, quota/rate-limit metadata. Must not run inference.
    func discover(profile: ConnectionProfile, provider: ProviderDescriptor, credential: ResolvedCredential) async -> DiscoveryResult
    /// Optional, explicit low-cost execution test (1 output token). Only run on user request or activation.
    func verifyExecution(profile: ConnectionProfile, provider: ProviderDescriptor, credential: ResolvedCredential,
                         modelID: String) async -> ExecutionVerification
}

/// Registry of platforms and the adapters that serve them. Adding a provider is data, not code:
/// any OpenAI-compatible service is a new `ProviderDescriptor` with `adapterID: "openai-compatible"`.
public struct ProviderCatalog: Sendable {
    public private(set) var providers: [ProviderDescriptor]
    private var adapters: [String: any ResourceProviderAdapter]

    public init(providers: [ProviderDescriptor] = ProviderCatalog.builtIn,
                adapters: [any ResourceProviderAdapter] = ProviderCatalog.defaultAdapters) {
        self.providers = providers
        var map: [String: any ResourceProviderAdapter] = [:]
        for a in adapters { map[a.adapterID] = a }   // last wins; never traps on duplicates
        self.adapters = map
    }

    public func provider(_ id: String) -> ProviderDescriptor? { providers.first { $0.id == id } }
    public func adapter(for provider: ProviderDescriptor) -> (any ResourceProviderAdapter)? { adapters[provider.adapterID] }

    public mutating func register(_ provider: ProviderDescriptor) {
        providers.removeAll { $0.id == provider.id }
        providers.append(provider)
    }

    public mutating func register(adapter: any ResourceProviderAdapter) { adapters[adapter.adapterID] = adapter }

    public static let defaultAdapters: [any ResourceProviderAdapter] = [
        OpenAICompatibleAdapter(), OllamaAdapter(), AnthropicAdapter(), GeminiAPIAdapter(), CodingCLIAdapter(),
    ]

    // MARK: Built-in platforms

    private static let httpCaps: Set<AdapterCapability> = [.discovery, .authValidation, .modelEnumeration, .health,
                                                            .rateLimits, .executionVerification, .connectionTest]
    private static let localCaps: Set<AdapterCapability> = [.discovery, .modelEnumeration, .health,
                                                             .executionVerification, .connectionTest]

    public static let builtIn: [ProviderDescriptor] = [
        // Local / self-hosted inference
        .init(id: "ollama", displayName: "Ollama", category: .localInference, symbol: "cube.box", auth: .none,
              defaultBaseURL: "http://127.0.0.1:11434", adapterID: "ollama", capabilities: localCaps.union([.capabilityDiscovery]),
              docsURL: "https://github.com/ollama/ollama/blob/main/docs/api.md", summary: "Local models via Ollama"),
        .init(id: "lmstudio", displayName: "LM Studio", category: .localInference, symbol: "square.stack.3d.up", auth: .none,
              defaultBaseURL: "http://127.0.0.1:1234", adapterID: "openai-compatible", capabilities: localCaps,
              docsURL: "https://lmstudio.ai/docs/app/api", summary: "LM Studio's OpenAI-compatible server"),
        .init(id: "mlx", displayName: "MLX (mlx_lm.server)", category: .localInference, symbol: "apple.logo", auth: .none,
              defaultBaseURL: "http://127.0.0.1:8080", adapterID: "openai-compatible", capabilities: localCaps,
              summary: "Apple-silicon MLX server"),
        .init(id: "vllm", displayName: "vLLM", category: .remoteInference, symbol: "bolt.horizontal", auth: .bearerToken,
              defaultBaseURL: "http://127.0.0.1:8000", adapterID: "openai-compatible", capabilities: localCaps,
              docsURL: "https://docs.vllm.ai/en/latest/serving/openai_compatible_server.html"),
        .init(id: "llamacpp", displayName: "llama.cpp server", category: .localInference, symbol: "hare", auth: .none,
              defaultBaseURL: "http://127.0.0.1:8080", adapterID: "openai-compatible", capabilities: localCaps),
        .init(id: "sglang", displayName: "SGLang", category: .remoteInference, symbol: "arrow.triangle.branch", auth: .none,
              defaultBaseURL: "http://127.0.0.1:30000", adapterID: "openai-compatible", capabilities: localCaps),
        .init(id: "openai-compatible", displayName: "OpenAI-compatible endpoint", category: .custom, symbol: "link",
              auth: .bearerToken, adapterID: "openai-compatible", capabilities: httpCaps,
              summary: "Any server that speaks /v1/models and /v1/chat/completions"),
        // Cloud APIs
        .init(id: "openai", displayName: "OpenAI API", category: .cloudAPI, symbol: "sparkle", auth: .apiKey,
              defaultBaseURL: "https://api.openai.com", adapterID: "openai-compatible", capabilities: httpCaps,
              docsURL: "https://platform.openai.com/docs/guides/rate-limits"),
        .init(id: "anthropic", displayName: "Anthropic API", category: .cloudAPI, symbol: "a.circle", auth: .apiKey,
              defaultBaseURL: "https://api.anthropic.com", adapterID: "anthropic", capabilities: httpCaps,
              docsURL: "https://docs.anthropic.com/en/api/rate-limits"),
        .init(id: "gemini", displayName: "Google Gemini API", category: .cloudAPI, symbol: "g.circle", auth: .apiKey,
              defaultBaseURL: "https://generativelanguage.googleapis.com", adapterID: "gemini",
              capabilities: [.discovery, .authValidation, .modelEnumeration, .capabilityDiscovery, .executionVerification, .connectionTest],
              docsURL: "https://ai.google.dev/api/models"),
        .init(id: "openrouter", displayName: "OpenRouter", category: .cloudAPI, symbol: "arrow.triangle.swap", auth: .apiKey,
              defaultBaseURL: "https://openrouter.ai/api", adapterID: "openai-compatible",
              capabilities: httpCaps.union([.quota, .usage, .accountIdentity]),
              docsURL: "https://openrouter.ai/docs/api-reference/limits"),
        .init(id: "deepseek", displayName: "DeepSeek", category: .cloudAPI, symbol: "water.waves", auth: .apiKey,
              defaultBaseURL: "https://api.deepseek.com", adapterID: "openai-compatible", capabilities: httpCaps.union([.billing]),
              docsURL: "https://api-docs.deepseek.com/api/get-user-balance"),
        .init(id: "groq", displayName: "Groq", category: .cloudAPI, symbol: "speedometer", auth: .apiKey,
              defaultBaseURL: "https://api.groq.com/openai", adapterID: "openai-compatible", capabilities: httpCaps,
              docsURL: "https://console.groq.com/docs/rate-limits"),
        .init(id: "together", displayName: "Together AI", category: .cloudAPI, symbol: "person.3", auth: .apiKey,
              defaultBaseURL: "https://api.together.xyz", adapterID: "openai-compatible", capabilities: httpCaps),
        .init(id: "mistral", displayName: "Mistral AI", category: .cloudAPI, symbol: "wind", auth: .apiKey,
              defaultBaseURL: "https://api.mistral.ai", adapterID: "openai-compatible", capabilities: httpCaps),
        .init(id: "nvidia-nim", displayName: "NVIDIA NIM", category: .cloudAPI, symbol: "cpu", auth: .apiKey,
              defaultBaseURL: "https://integrate.api.nvidia.com", adapterID: "openai-compatible", capabilities: httpCaps),
        .init(id: "qwen", displayName: "Qwen (DashScope)", category: .cloudAPI, symbol: "q.circle", auth: .apiKey,
              defaultBaseURL: "https://dashscope-intl.aliyuncs.com/compatible-mode", adapterID: "openai-compatible", capabilities: httpCaps),
        .init(id: "huggingface", displayName: "Hugging Face Inference", category: .cloudAPI, symbol: "face.smiling", auth: .apiKey,
              defaultBaseURL: "https://router.huggingface.co", adapterID: "openai-compatible", capabilities: httpCaps),
        // Coding agents (subscription CLIs): quota is not exposed programmatically.
        .init(id: "claude-code", displayName: "Claude Code", category: .codingAgent, symbol: "terminal", auth: .cliLogin,
              adapterID: "cli", capabilities: [.discovery, .authValidation, .usage, .health, .connectionTest],
              summary: "Subscription CLI. Usage shown is what Fleet and the local CLI recorded, not a provider quota."),
        .init(id: "codex", displayName: "OpenAI Codex CLI", category: .codingAgent, symbol: "terminal", auth: .cliLogin,
              adapterID: "cli", capabilities: [.discovery, .authValidation, .modelEnumeration, .health, .connectionTest]),
        .init(id: "antigravity", displayName: "Google Antigravity", category: .codingAgent, symbol: "terminal", auth: .cliLogin,
              adapterID: "cli", capabilities: [.discovery, .authValidation, .health, .connectionTest]),
        .init(id: "qwen-code", displayName: "Qwen Code", category: .codingAgent, symbol: "terminal", auth: .cliLogin,
              adapterID: "cli", capabilities: [.discovery, .authValidation, .health, .connectionTest]),
        .init(id: "gemini-cli", displayName: "Gemini CLI", category: .codingAgent, symbol: "terminal", auth: .cliLogin,
              adapterID: "cli", capabilities: [.discovery, .authValidation, .health, .connectionTest]),
        // Machines
        .init(id: "ssh-machine", displayName: "SSH machine", category: .machine, symbol: "desktopcomputer", auth: .ssh,
              adapterID: "machine", capabilities: [.discovery, .health, .hardwareUtilization],
              summary: "A machine Fleet reaches over SSH for hardware metrics"),
    ]
}

/// Normalizes HTTP failures into `ResourceError`.
public enum ResourceHTTP {
    public static func classify(status: Int, body: String, headers: [String: String]) -> ResourceError {
        let retry = RateLimitHeaders.retryAfter(headers)
        let lower = body.lowercased()
        switch status {
        case 401: return ResourceError(.authFailed, "Authentication rejected (HTTP 401)", httpStatus: status)
        case 403: return ResourceError(.forbidden, "Access forbidden (HTTP 403)", httpStatus: status)
        case 404: return ResourceError(.notFound, "Endpoint not found (HTTP 404)", httpStatus: status)
        case 402: return ResourceError(.quotaExhausted, "Payment required / credits exhausted (HTTP 402)", httpStatus: status)
        case 429:
            if lower.contains("quota") || lower.contains("insufficient") || lower.contains("billing") {
                return ResourceError(.quotaExhausted, "Quota exhausted (HTTP 429)", httpStatus: status, retryAfter: retry)
            }
            return ResourceError(.rateLimited, "Rate limited (HTTP 429)", httpStatus: status, retryAfter: retry)
        default:
            return ResourceError(.badResponse, "HTTP \(status): \(String(body.prefix(200)))", httpStatus: status)
        }
    }

    public static func classify(_ error: Error) -> ResourceError {
        if let e = error as? URLError {
            switch e.code {
            case .timedOut: return ResourceError(.timeout, "Timed out")
            case .cancelled: return ResourceError(.cancelled, "Cancelled")
            case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid,
                 .serverCertificateHasUnknownRoot, .secureConnectionFailed, .clientCertificateRejected:
                return ResourceError(.tlsFailure, "TLS validation failed — Fleet will not bypass it")
            case .cannotFindHost, .cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet, .dnsLookupFailed:
                return ResourceError(.unreachable, "Cannot connect (\(e.code.rawValue))")
            default: return ResourceError(.unknown, e.localizedDescription)
            }
        }
        if error is CancellationError { return ResourceError(.cancelled, "Cancelled") }
        return ResourceError(.unknown, String(describing: error))
    }

    /// Rejects endpoints that are not http(s) or that embed credentials in the URL.
    public static func validateEndpoint(_ raw: String?) -> Result<URL, ResourceError> {
        guard let raw, let url = URL(string: raw.trimmingCharacters(in: .whitespaces)),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            return .failure(ResourceError(.invalidEndpoint, "Endpoint must be an http(s) URL with a host"))
        }
        if url.user != nil || url.password != nil {
            return .failure(ResourceError(.invalidEndpoint, "Put credentials in the key field, not the URL"))
        }
        return .success(url)
    }

    /// Plain-HTTP is only allowed to private / loopback / tailnet hosts; public hosts must use TLS.
    public static func isPrivateHost(_ host: String) -> Bool {
        let h = host.lowercased()
        if h == "localhost" || h.hasSuffix(".local") || h.hasSuffix(".lan") || h.hasSuffix(".ts.net") || !h.contains(".") { return true }
        let parts = h.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        switch (parts[0], parts[1]) {
        case (10, _), (127, _), (192, 168): return true
        case (172, let b) where (16...31).contains(b): return true
        case (100, let b) where (64...127).contains(b): return true   // CGNAT / Tailscale
        default: return false
        }
    }

    public static func lowercasedHeaders(_ resp: HTTPURLResponse) -> [String: String] {
        var out: [String: String] = [:]
        for (k, v) in resp.allHeaderFields {
            out[String(describing: k).lowercased()] = String(describing: v)
        }
        return out
    }
}

/// Parses documented rate-limit headers (OpenAI-style `x-ratelimit-*`, Anthropic `anthropic-ratelimit-*`, `retry-after`).
public enum RateLimitHeaders {
    public static func observations(_ headers: [String: String], resourceID: String, scope: String?, now: Date = Date()) -> [ResourceObservation] {
        var out: [ResourceObservation] = []
        func add(_ metric: String, _ keys: [String], unit: String) {
            for k in keys {
                if let raw = headers[k], let v = Double(raw.trimmingCharacters(in: .whitespaces)) {
                    out.append(ResourceObservation(resourceID: resourceID, metric: metric, value: v, unit: unit,
                                                   provenance: .providerReported, observedAt: now, freshFor: 120, scope: scope))
                    return
                }
            }
        }
        add(ResourceMetricName.requestsRemaining, ["x-ratelimit-remaining-requests", "anthropic-ratelimit-requests-remaining", "x-ratelimit-remaining"], unit: "requests")
        add(ResourceMetricName.requestsLimit, ["x-ratelimit-limit-requests", "anthropic-ratelimit-requests-limit", "x-ratelimit-limit"], unit: "requests")
        add(ResourceMetricName.tokensRemaining, ["x-ratelimit-remaining-tokens", "anthropic-ratelimit-tokens-remaining"], unit: "tokens")
        add(ResourceMetricName.tokensLimit, ["x-ratelimit-limit-tokens", "anthropic-ratelimit-tokens-limit"], unit: "tokens")
        if let reset = resetDate(headers, now: now) {
            out.append(ResourceObservation(resourceID: resourceID, metric: ResourceMetricName.rateLimitReset,
                                           value: reset.timeIntervalSince1970, unit: "epoch", provenance: .providerReported,
                                           observedAt: now, freshFor: max(30, reset.timeIntervalSince(now)), scope: scope))
        }
        return out
    }

    public static func retryAfter(_ headers: [String: String]) -> TimeInterval? {
        guard let raw = headers["retry-after"] else { return nil }
        return Double(raw.trimmingCharacters(in: .whitespaces))
    }

    /// Accepts RFC 3339 timestamps (Anthropic), OpenAI duration strings ("6m0s", "1.5s", "20ms"), or plain seconds.
    public static func resetDate(_ headers: [String: String], now: Date = Date()) -> Date? {
        let keys = ["anthropic-ratelimit-requests-reset", "anthropic-ratelimit-tokens-reset",
                    "x-ratelimit-reset-requests", "x-ratelimit-reset-tokens", "x-ratelimit-reset"]
        for k in keys {
            guard let raw = headers[k]?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { continue }
            if let d = ISO8601DateFormatter().date(from: raw) { return d }
            if let secs = parseDuration(raw) { return now.addingTimeInterval(secs) }
        }
        if let retry = retryAfter(headers) { return now.addingTimeInterval(retry) }
        return nil
    }

    public static func parseDuration(_ s: String) -> TimeInterval? {
        if let v = Double(s) {
            // Values that look like epoch seconds are absolute.
            return v > 1_000_000_000 ? v - Date().timeIntervalSince1970 : v
        }
        var total = 0.0, num = "", i = s.startIndex, matched = false
        while i < s.endIndex {
            let c = s[i]
            if c.isNumber || c == "." { num.append(c); i = s.index(after: i); continue }
            var unit = String(c)
            let next = s.index(after: i)
            if c == "m", next < s.endIndex, s[next] == "s" { unit = "ms"; i = next }
            guard let v = Double(num) else { return nil }
            switch unit {
            case "h": total += v * 3600
            case "m": total += v * 60
            case "s": total += v
            case "ms": total += v / 1000
            default: return nil
            }
            matched = true
            num = ""
            i = s.index(after: i)
        }
        return matched && num.isEmpty ? total : nil
    }
}
