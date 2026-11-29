import Foundation

// MARK: - Shared HTTP helper

struct AdapterHTTP: Sendable {
    let session: URLSession
    init(timeout: TimeInterval = 8) {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = max(timeout * 2, 20)
        cfg.waitsForConnectivity = false
        cfg.httpCookieStorage = nil          // never reuse browser/session cookies
        cfg.httpShouldSetCookies = false
        cfg.urlCache = nil
        session = URLSession(configuration: cfg)   // default TLS validation; no bypass delegate
    }

    struct Response: Sendable { var status: Int; var body: Data; var headers: [String: String]; var ms: Double }

    func request(_ url: URL, method: String = "GET", headers: [String: String] = [:], body: Data? = nil) async -> Result<Response, ResourceError> {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.httpBody = body
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if body != nil { req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let t0 = Date()
        do {
            let (data, resp) = try await session.data(for: req)
            let http = resp as? HTTPURLResponse
            return .success(Response(status: http?.statusCode ?? 0, body: data,
                                     headers: http.map(ResourceHTTP.lowercasedHeaders) ?? [:],
                                     ms: Date().timeIntervalSince(t0) * 1000))
        } catch {
            return .failure(ResourceHTTP.classify(error))
        }
    }
}

func joinURL(_ base: URL, _ path: String) -> URL {
    var s = base.absoluteString
    while s.hasSuffix("/") { s.removeLast() }
    // Avoid /v1/v1 when the user pasted a base that already ends in /v1.
    var p = path
    if s.hasSuffix("/v1"), p.hasPrefix("/v1/") { p = String(p.dropFirst(3)) }
    return URL(string: s + p) ?? base
}

func jsonObject(_ data: Data) -> [String: Any]? { (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] }

func snippet(_ data: Data, limit: Int = 1_500) -> String {
    String(decoding: data.prefix(limit), as: UTF8.self)
}

/// Name-based capability guess. Always tagged `.estimated` so the UI never presents it as provider metadata.
enum CapabilityHeuristics {
    /// Pipeline components (text encoders, VAEs, bare transformers) that some servers list but cannot chat.
    static func isComponentOnly(_ n: String) -> Bool {
        let leaf = n.split(separator: "/").last.map(String.init) ?? n
        return ["text_encoder", "text-encoder", "vae", "transformer", "tokenizer", "unet", "scheduler"].contains(leaf)
            || leaf.hasSuffix("_encoder") || leaf.hasSuffix("-vae")
    }

    static func guess(_ id: String) -> Set<ModelCapability> {
        let n = id.lowercased()
        if n.contains("embed") || n.contains("bge") || n.contains("nomic") { return [.embedding] }
        if isComponentOnly(n) { return [] }
        var c: Set<ModelCapability> = [.generalChat]
        if n.contains("coder") || n.contains("devstral") || n.contains("codestral") || n.contains("codellama") || n.contains("codegemma") { c.insert(.coding) }
        if n.contains("vl") || n.contains("vision") || n.contains("omni") || n.contains("llava") || n.contains("gemma3") || n.contains("gemma4") { c.insert(.vision) }
        if n.contains("r1") || n.contains("reason") || n.contains("think") || n.contains("gpt-oss") || n.contains("qwen3") { c.insert(.reasoning) }
        if n.contains("qwen") || n.contains("llama-3") || n.contains("llama3") || n.contains("mistral") || n.contains("gpt") || n.contains("claude") || n.contains("gemini") {
            c.insert(.toolCalling); c.insert(.structuredOutput)
        }
        return c
    }
}

private func authHeaders(_ provider: ProviderDescriptor, _ cred: ResolvedCredential) -> [String: String] {
    guard let s = cred.secret, !s.isEmpty else { return [:] }
    switch provider.adapterID {
    case "anthropic": return ["x-api-key": s, "anthropic-version": "2023-06-01"]
    case "gemini": return ["x-goog-api-key": s]
    default: return ["Authorization": "Bearer \(s)"]
    }
}

private func baseURL(_ profile: ConnectionProfile, _ provider: ProviderDescriptor) -> Result<URL, ResourceError> {
    let r = ResourceHTTP.validateEndpoint(profile.baseURL ?? provider.defaultBaseURL)
    if case .success(let url) = r, url.scheme == "http", let host = url.host, !ResourceHTTP.isPrivateHost(host) {
        return .failure(ResourceError(.invalidEndpoint, "Plain HTTP is only allowed for local or private-network hosts; use https"))
    }
    return r
}

private func failure(_ profile: ConnectionProfile, _ e: ResourceError, ms: Double = 0, diag: [String: String] = [:]) -> DiscoveryResult {
    DiscoveryResult(profileID: profile.id, status: e.kind.impliedStatus, error: e, diagnostics: diag, durationMS: ms)
}

private func latencyObservation(_ profile: ConnectionProfile, _ ms: Double) -> ResourceObservation {
    ResourceObservation(resourceID: profile.id, metric: ResourceMetricName.latency, value: ms, unit: "ms",
                        provenance: .locallyMeasured, freshFor: 120)
}

// MARK: - OpenAI-compatible (OpenAI, LM Studio, MLX, vLLM, llama.cpp, SGLang, OpenRouter, Groq, …)

public struct OpenAICompatibleAdapter: ResourceProviderAdapter {
    public let adapterID = "openai-compatible"
    public init() {}

    public func capabilities(for provider: ProviderDescriptor) -> Set<AdapterCapability> { provider.capabilities }

    public func discover(profile: ConnectionProfile, provider: ProviderDescriptor, credential: ResolvedCredential) async -> DiscoveryResult {
        let base: URL
        switch baseURL(profile, provider) { case .success(let u): base = u; case .failure(let e): return failure(profile, e) }
        if provider.auth == .apiKey, (credential.secret ?? "").isEmpty {
            return DiscoveryResult(profileID: profile.id, status: .authRequired,
                                   error: ResourceError(.authFailed, "No API key stored for this account"))
        }
        let http = AdapterHTTP()
        let headers = authHeaders(provider, credential)
        let res = await http.request(joinURL(base, "/v1/models"), headers: headers)
        guard case .success(let r) = res else {
            if case .failure(let e) = res { return failure(profile, e) }
            return failure(profile, ResourceError(.unknown, "No response"))
        }
        var diag = ["GET /v1/models": "HTTP \(r.status) · \(Int(r.ms)) ms\n" + snippet(r.body)]
        guard (200..<300).contains(r.status) else {
            return failure(profile, ResourceHTTP.classify(status: r.status, body: snippet(r.body, limit: 300), headers: r.headers), ms: r.ms, diag: diag)
        }
        let items = (jsonObject(r.body)?["data"] as? [[String: Any]]) ?? []
        // LM Studio's native API tells us which models are actually loaded.
        var loaded: Set<String> = []
        var lmMeta: [String: [String: Any]] = [:]
        if provider.id == "lmstudio", case .success(let v0) = await http.request(joinURL(base, "/api/v0/models")),
           (200..<300).contains(v0.status), let arr = jsonObject(v0.body)?["data"] as? [[String: Any]] {
            for m in arr {
                guard let id = m["id"] as? String else { continue }
                lmMeta[id] = m
                if (m["state"] as? String) == "loaded" { loaded.insert(id) }
            }
            diag["GET /api/v0/models"] = "HTTP \(v0.status) · \(loaded.count) loaded"
        }
        let scope = profile.quotaScope ?? profile.id
        let isLocal = provider.category == .localInference || provider.category == .remoteInference
        let models: [ResourceModelRecord] = items.compactMap { m in
            guard let id = m["id"] as? String else { return nil }
            let meta = lmMeta[id]
            let ctx = (m["context_length"] as? Int) ?? (meta?["max_context_length"] as? Int)
                ?? (m["max_model_len"] as? Int) ?? ((m["top_provider"] as? [String: Any])?["context_length"] as? Int)
            var caps = CapabilityHeuristics.guess(id)
            var capSource: MetricProvenance = .estimated
            if let type = meta?["type"] as? String {
                capSource = .providerReported
                if type == "embeddings" { caps = [.embedding] }
                if type == "vlm" { caps.insert(.vision) }
            }
            if let arch = m["architecture"] as? [String: Any], let mods = arch["input_modalities"] as? [String] {
                capSource = .providerReported
                if mods.contains("image") { caps.insert(.vision) }
            }
            let availability: ModelAvailability = caps.isEmpty ? .incompatible
                : loaded.contains(id) ? .loaded : (provider.auth == .apiKey ? .authenticated : .reachable)
            return ResourceModelRecord(profileID: profile.id, modelID: id, machineID: profile.machineID,
                                       availability: availability, capabilities: caps, capabilityProvenance: capSource,
                                       contextWindow: ctx, quantization: meta?["quantization"] as? String)
        }
        var obs = [latencyObservation(profile, r.ms),
                   ResourceObservation(resourceID: profile.id, metric: ResourceMetricName.modelCount, value: Double(models.count),
                                       unit: "models", provenance: .providerReported, freshFor: 600)]
        if !loaded.isEmpty || provider.id == "lmstudio" {
            obs.append(ResourceObservation(resourceID: profile.id, metric: ResourceMetricName.loadedModelCount, value: Double(loaded.count),
                                           unit: "models", provenance: .providerReported, freshFor: 120))
        }
        obs += RateLimitHeaders.observations(r.headers, resourceID: profile.id, scope: scope)
        var account: String?
        // Documented quota/credit endpoints only.
        if provider.id == "openrouter", case .success(let k) = await http.request(joinURL(base, "/v1/key"), headers: headers),
           (200..<300).contains(k.status), let d = jsonObject(k.body)?["data"] as? [String: Any] {
            account = d["label"] as? String
            if let usage = d["usage"] as? Double {
                obs.append(ResourceObservation(resourceID: profile.id, metric: ResourceMetricName.usageThisMonth, value: usage, unit: "USD",
                                               provenance: .providerReported, freshFor: 300, scope: scope))
            }
            if let limit = d["limit"] as? Double {
                obs.append(ResourceObservation(resourceID: profile.id, metric: ResourceMetricName.creditsTotal, value: limit, unit: "USD",
                                               provenance: .providerReported, freshFor: 300, scope: scope))
            }
            if let rem = d["limit_remaining"] as? Double {
                obs.append(ResourceObservation(resourceID: profile.id, metric: ResourceMetricName.creditsRemaining, value: rem, unit: "USD",
                                               provenance: .providerReported, freshFor: 300, scope: scope))
            }
            diag["GET /api/v1/key"] = "HTTP \(k.status)"
        } else if provider.id == "deepseek", case .success(let b) = await http.request(joinURL(base, "/user/balance"), headers: headers),
                  (200..<300).contains(b.status), let infos = jsonObject(b.body)?["balance_infos"] as? [[String: Any]] {
            for info in infos where (info["currency"] as? String) == "USD" {
                if let total = Double(info["total_balance"] as? String ?? "") {
                    obs.append(ResourceObservation(resourceID: profile.id, metric: ResourceMetricName.creditsRemaining, value: total,
                                                   unit: "USD", provenance: .providerReported, freshFor: 3_600, scope: scope))
                }
            }
            diag["GET /user/balance"] = "HTTP \(b.status)"
        } else if !isLocal {
            obs.append(.unsupported(profile.id, ResourceMetricName.quota, scope: scope))
        }
        return DiscoveryResult(profileID: profile.id, status: .online, accountLabel: account, models: models,
                               observations: obs, diagnostics: diag, durationMS: r.ms)
    }

    public func verifyExecution(profile: ConnectionProfile, provider: ProviderDescriptor, credential: ResolvedCredential,
                                modelID: String) async -> ExecutionVerification {
        let base: URL
        switch baseURL(profile, provider) {
        case .success(let u): base = u
        case .failure(let e): return ExecutionVerification(profileID: profile.id, modelID: modelID, success: false, error: e)
        }
        let body = try? JSONSerialization.data(withJSONObject: [
            "model": modelID, "max_tokens": 1, "temperature": 0,
            "messages": [["role": "user", "content": "Reply with OK."]],
        ])
        let r = await AdapterHTTP(timeout: 60).request(joinURL(base, "/v1/chat/completions"), method: "POST",
                                                        headers: authHeaders(provider, credential), body: body)
        switch r {
        case .failure(let e): return ExecutionVerification(profileID: profile.id, modelID: modelID, success: false, error: e)
        case .success(let resp):
            guard (200..<300).contains(resp.status), let obj = jsonObject(resp.body), obj["choices"] != nil else {
                return ExecutionVerification(profileID: profile.id, modelID: modelID, success: false, totalMS: resp.ms,
                                          error: ResourceHTTP.classify(status: resp.status, body: snippet(resp.body, limit: 300), headers: resp.headers))
            }
            let out = (obj["usage"] as? [String: Any])?["completion_tokens"] as? Int
            return ExecutionVerification(profileID: profile.id, modelID: modelID, success: true, timeToFirstTokenMS: resp.ms,
                                      totalMS: resp.ms, outputTokens: out)
        }
    }
}

// MARK: - Ollama

public struct OllamaAdapter: ResourceProviderAdapter {
    public let adapterID = "ollama"
    public init() {}
    public func capabilities(for provider: ProviderDescriptor) -> Set<AdapterCapability> { provider.capabilities }

    public func discover(profile: ConnectionProfile, provider: ProviderDescriptor, credential: ResolvedCredential) async -> DiscoveryResult {
        let base: URL
        switch baseURL(profile, provider) { case .success(let u): base = u; case .failure(let e): return failure(profile, e) }
        let http = AdapterHTTP()
        let tagsRes = await http.request(joinURL(base, "/api/tags"))
        guard case .success(let tags) = tagsRes else {
            if case .failure(let e) = tagsRes { return failure(profile, e) }
            return failure(profile, ResourceError(.unknown, "No response"))
        }
        var diag = ["GET /api/tags": "HTTP \(tags.status) · \(Int(tags.ms)) ms\n" + snippet(tags.body)]
        guard (200..<300).contains(tags.status) else {
            return failure(profile, ResourceHTTP.classify(status: tags.status, body: snippet(tags.body, limit: 300), headers: tags.headers), ms: tags.ms, diag: diag)
        }
        var loaded: [String: [String: Any]] = [:]
        if case .success(let ps) = await http.request(joinURL(base, "/api/ps")), (200..<300).contains(ps.status) {
            for m in (jsonObject(ps.body)?["models"] as? [[String: Any]]) ?? [] {
                if let n = m["name"] as? String { loaded[n] = m }
            }
            diag["GET /api/ps"] = "HTTP \(ps.status) · \(loaded.count) loaded"
        }
        var version: String?
        if case .success(let v) = await http.request(joinURL(base, "/api/version")), (200..<300).contains(v.status) {
            version = jsonObject(v.body)?["version"] as? String
        }
        let items = (jsonObject(tags.body)?["models"] as? [[String: Any]]) ?? []
        let models: [ResourceModelRecord] = items.compactMap { m in
            guard let name = m["name"] as? String else { return nil }
            let details = m["details"] as? [String: Any]
            let ps = loaded[name]
            return ResourceModelRecord(profileID: profile.id, modelID: name, machineID: profile.machineID,
                                       availability: ps != nil ? .loaded : .installed,
                                       capabilities: CapabilityHeuristics.guess(name), capabilityProvenance: .estimated,
                                       contextWindow: ps?["context_length"] as? Int,
                                       parameterSize: details?["parameter_size"] as? String,
                                       quantization: details?["quantization_level"] as? String,
                                       sizeBytes: (m["size"] as? NSNumber)?.int64Value)
        }
        let vram = loaded.values.reduce(Int64(0)) { $0 + ((($1["size_vram"] as? NSNumber)?.int64Value) ?? 0) }
        var obs = [latencyObservation(profile, tags.ms),
                   ResourceObservation(resourceID: profile.id, metric: ResourceMetricName.modelCount, value: Double(models.count),
                                       unit: "models", provenance: .providerReported, freshFor: 600),
                   ResourceObservation(resourceID: profile.id, metric: ResourceMetricName.loadedModelCount, value: Double(loaded.count),
                                       unit: "models", provenance: .providerReported, freshFor: 120)]
        if !loaded.isEmpty {
            obs.append(ResourceObservation(resourceID: profile.id, metric: ResourceMetricName.gpuMemoryUsed, value: Double(vram),
                                           unit: "bytes", provenance: .providerReported, freshFor: 120))
        }
        if let version { diag["version"] = version }
        return DiscoveryResult(profileID: profile.id, status: .online, accountLabel: version.map { "Ollama \($0)" },
                               models: models, observations: obs, diagnostics: diag, durationMS: tags.ms)
    }

    public func verifyExecution(profile: ConnectionProfile, provider: ProviderDescriptor, credential: ResolvedCredential,
                                modelID: String) async -> ExecutionVerification {
        // Ollama serves the OpenAI-compatible route at /v1 too.
        await OpenAICompatibleAdapter().verifyExecution(profile: profile, provider: provider, credential: credential, modelID: modelID)
    }
}

// MARK: - Anthropic API

public struct AnthropicAdapter: ResourceProviderAdapter {
    public let adapterID = "anthropic"
    public init() {}
    public func capabilities(for provider: ProviderDescriptor) -> Set<AdapterCapability> { provider.capabilities }

    public func discover(profile: ConnectionProfile, provider: ProviderDescriptor, credential: ResolvedCredential) async -> DiscoveryResult {
        guard let secret = credential.secret, !secret.isEmpty else {
            return DiscoveryResult(profileID: profile.id, status: .authRequired, error: ResourceError(.authFailed, "No API key stored"))
        }
        let base: URL
        switch baseURL(profile, provider) { case .success(let u): base = u; case .failure(let e): return failure(profile, e) }
        let r = await AdapterHTTP().request(joinURL(base, "/v1/models?limit=100"), headers: authHeaders(provider, credential))
        guard case .success(let resp) = r else {
            if case .failure(let e) = r { return failure(profile, e) }
            return failure(profile, ResourceError(.unknown, "No response"))
        }
        let diag = ["GET /v1/models": "HTTP \(resp.status) · \(Int(resp.ms)) ms\n" + snippet(resp.body)]
        guard (200..<300).contains(resp.status) else {
            return failure(profile, ResourceHTTP.classify(status: resp.status, body: snippet(resp.body, limit: 300), headers: resp.headers), ms: resp.ms, diag: diag)
        }
        let items = (jsonObject(resp.body)?["data"] as? [[String: Any]]) ?? []
        let models = items.compactMap { m -> ResourceModelRecord? in
            guard let id = m["id"] as? String else { return nil }
            return ResourceModelRecord(profileID: profile.id, modelID: id, displayName: m["display_name"] as? String,
                                       availability: .authenticated,
                                       capabilities: [.generalChat, .coding, .reasoning, .toolCalling, .structuredOutput, .vision],
                                       capabilityProvenance: .estimated)
        }
        let scope = profile.quotaScope ?? profile.id
        var obs = [latencyObservation(profile, resp.ms)] + RateLimitHeaders.observations(resp.headers, resourceID: profile.id, scope: scope)
        // Usage & cost reports need an Admin key; a standard key cannot read them.
        obs.append(.unsupported(profile.id, ResourceMetricName.quota, scope: scope))
        return DiscoveryResult(profileID: profile.id, status: .online, models: models, observations: obs,
                               diagnostics: diag, durationMS: resp.ms)
    }

    public func verifyExecution(profile: ConnectionProfile, provider: ProviderDescriptor, credential: ResolvedCredential,
                                modelID: String) async -> ExecutionVerification {
        guard case .success(let base) = baseURL(profile, provider) else {
            return ExecutionVerification(profileID: profile.id, modelID: modelID, success: false, error: ResourceError(.invalidEndpoint, "Bad endpoint"))
        }
        let body = try? JSONSerialization.data(withJSONObject: [
            "model": modelID, "max_tokens": 1, "messages": [["role": "user", "content": "Reply with OK."]],
        ])
        let r = await AdapterHTTP(timeout: 60).request(joinURL(base, "/v1/messages"), method: "POST",
                                                        headers: authHeaders(provider, credential), body: body)
        switch r {
        case .failure(let e): return ExecutionVerification(profileID: profile.id, modelID: modelID, success: false, error: e)
        case .success(let resp):
            let ok = (200..<300).contains(resp.status)
            return ExecutionVerification(profileID: profile.id, modelID: modelID, success: ok, timeToFirstTokenMS: ok ? resp.ms : nil,
                                      totalMS: resp.ms, outputTokens: ok ? 1 : nil,
                                      error: ok ? nil : ResourceHTTP.classify(status: resp.status, body: snippet(resp.body, limit: 300), headers: resp.headers))
        }
    }
}

// MARK: - Gemini API

public struct GeminiAPIAdapter: ResourceProviderAdapter {
    public let adapterID = "gemini"
    public init() {}
    public func capabilities(for provider: ProviderDescriptor) -> Set<AdapterCapability> { provider.capabilities }

    public func discover(profile: ConnectionProfile, provider: ProviderDescriptor, credential: ResolvedCredential) async -> DiscoveryResult {
        guard let secret = credential.secret, !secret.isEmpty else {
            return DiscoveryResult(profileID: profile.id, status: .authRequired, error: ResourceError(.authFailed, "No API key stored"))
        }
        let base: URL
        switch baseURL(profile, provider) { case .success(let u): base = u; case .failure(let e): return failure(profile, e) }
        let r = await AdapterHTTP().request(joinURL(base, "/v1beta/models?pageSize=200"), headers: authHeaders(provider, credential))
        guard case .success(let resp) = r else {
            if case .failure(let e) = r { return failure(profile, e) }
            return failure(profile, ResourceError(.unknown, "No response"))
        }
        let diag = ["GET /v1beta/models": "HTTP \(resp.status) · \(Int(resp.ms)) ms"]
        guard (200..<300).contains(resp.status) else {
            return failure(profile, ResourceHTTP.classify(status: resp.status, body: snippet(resp.body, limit: 300), headers: resp.headers), ms: resp.ms, diag: diag)
        }
        let items = (jsonObject(resp.body)?["models"] as? [[String: Any]]) ?? []
        let models = items.compactMap { m -> ResourceModelRecord? in
            guard let name = m["name"] as? String else { return nil }
            let methods = (m["supportedGenerationMethods"] as? [String]) ?? []
            var caps: Set<ModelCapability> = []
            if methods.contains("generateContent") { caps.formUnion([.generalChat, .coding, .toolCalling, .structuredOutput, .vision]) }
            if methods.contains("embedContent") { caps.insert(.embedding) }
            return ResourceModelRecord(profileID: profile.id, modelID: name.replacingOccurrences(of: "models/", with: ""),
                                       displayName: m["displayName"] as? String, availability: .authenticated,
                                       capabilities: caps.isEmpty ? [.generalChat] : caps, capabilityProvenance: .providerReported,
                                       contextWindow: m["inputTokenLimit"] as? Int)
        }
        let obs = [latencyObservation(profile, resp.ms), .unsupported(profile.id, ResourceMetricName.quota, scope: profile.quotaScope)]
        return DiscoveryResult(profileID: profile.id, status: .online, models: models, observations: obs, diagnostics: diag, durationMS: resp.ms)
    }

    public func verifyExecution(profile: ConnectionProfile, provider: ProviderDescriptor, credential: ResolvedCredential,
                                modelID: String) async -> ExecutionVerification {
        guard case .success(let base) = baseURL(profile, provider) else {
            return ExecutionVerification(profileID: profile.id, modelID: modelID, success: false, error: ResourceError(.invalidEndpoint, "Bad endpoint"))
        }
        let body = try? JSONSerialization.data(withJSONObject: [
            "contents": [["parts": [["text": "Reply with OK."]]]], "generationConfig": ["maxOutputTokens": 1],
        ])
        let r = await AdapterHTTP(timeout: 60).request(joinURL(base, "/v1beta/models/\(modelID):generateContent"), method: "POST",
                                                        headers: authHeaders(provider, credential), body: body)
        switch r {
        case .failure(let e): return ExecutionVerification(profileID: profile.id, modelID: modelID, success: false, error: e)
        case .success(let resp):
            let ok = (200..<300).contains(resp.status)
            return ExecutionVerification(profileID: profile.id, modelID: modelID, success: ok, totalMS: resp.ms,
                                      error: ok ? nil : ResourceHTTP.classify(status: resp.status, body: snippet(resp.body, limit: 300), headers: resp.headers))
        }
    }
}

// MARK: - Coding-agent CLIs

/// Detects subscription CLIs (Claude Code, Codex, Antigravity, Qwen Code, Gemini CLI).
/// These do not expose quota programmatically; Fleet reports only what it can observe locally.
public struct CodingCLIAdapter: ResourceProviderAdapter {
    public let adapterID = "cli"
    public init() {}
    public func capabilities(for provider: ProviderDescriptor) -> Set<AdapterCapability> { provider.capabilities }

    struct Spec: Sendable { var executable: String; var authFiles: [String]; var usageNote: String }

    static func spec(_ providerID: String) -> Spec? {
        switch providerID {
        case "claude-code": Spec(executable: "claude", authFiles: ["~/.claude/.credentials.json", "~/.claude.json"],
                                 usageNote: "Claude subscription limits are not exposed by a documented API.")
        case "codex": Spec(executable: "codex", authFiles: ["~/.codex/auth.json"],
                           usageNote: "ChatGPT plan limits are not exposed by a documented API.")
        case "antigravity": Spec(executable: "agy", authFiles: ["~/.gemini/antigravity-cli", "~/.gemini/settings.json"],
                                 usageNote: "Antigravity plan limits are not exposed by a documented API.")
        case "qwen-code": Spec(executable: "qwen", authFiles: ["~/.qwen/oauth_creds.json", "~/.qwen/settings.json"],
                               usageNote: "Qwen Code limits are not exposed by a documented API.")
        case "gemini-cli": Spec(executable: "gemini", authFiles: ["~/.gemini/oauth_creds.json"],
                                usageNote: "Gemini CLI limits are not exposed by a documented API.")
        default: nil
        }
    }

    static func expand(_ p: String) -> String { (p as NSString).expandingTildeInPath }

    public static func locateExecutable(_ name: String, hint: String?) -> String? {
        var candidates: [String] = []
        if let hint, !hint.isEmpty { candidates.append(expand(hint)) }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        candidates += ["\(home)/.local/bin/\(name)", "/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)", "\(home)/.npm-global/bin/\(name)"]
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            candidates += path.split(separator: ":").map { "\($0)/\(name)" }
        }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    public func discover(profile: ConnectionProfile, provider: ProviderDescriptor, credential: ResolvedCredential) async -> DiscoveryResult {
        guard let spec = Self.spec(provider.id) else {
            return DiscoveryResult(profileID: profile.id, status: .unsupported, error: ResourceError(.unsupported, "Unknown CLI"))
        }
        guard let exe = Self.locateExecutable(spec.executable, hint: profile.executablePath) else {
            return DiscoveryResult(profileID: profile.id, status: .offline,
                                   error: ResourceError(.notFound, "`\(spec.executable)` is not installed or not on PATH"))
        }
        let authFile = spec.authFiles.map(Self.expand).first { FileManager.default.fileExists(atPath: $0) }
        var obs: [ResourceObservation] = [
            .unsupported(profile.id, ResourceMetricName.quota, scope: profile.quotaScope),
            ResourceObservation(resourceID: profile.id, metric: ResourceMetricName.subscriptionPlan, text: spec.usageNote,
                                provenance: .unsupported, freshFor: .infinity),
        ]
        var models: [ResourceModelRecord] = []
        // Claude Code keeps local token counters; they are Fleet-calculated usage, not a quota.
        if provider.id == "claude-code",
           let data = FileManager.default.contents(atPath: Self.expand("~/.claude/stats-cache.json")),
           let usage = jsonObject(data)?["modelUsage"] as? [String: [String: Any]] {
            var total = 0.0
            for (model, u) in usage.sorted(by: { $0.key < $1.key }) {
                total += ((u["inputTokens"] as? Double) ?? 0) + ((u["outputTokens"] as? Double) ?? 0)
                models.append(ResourceModelRecord(profileID: profile.id, modelID: model, availability: .authenticated,
                                                  capabilities: [.generalChat, .coding, .reasoning, .toolCalling],
                                                  capabilityProvenance: .estimated))
            }
            obs.append(ResourceObservation(resourceID: profile.id, metric: ResourceMetricName.fleetTokensMonth, value: total,
                                           unit: "tokens", provenance: .fleetCalculated, freshFor: 3_600))
        }
        if provider.id == "codex",
           let data = FileManager.default.contents(atPath: Self.expand("~/.codex/models_cache.json")),
           let list = (jsonObject(data)?["models"] as? [[String: Any]]) {
            for m in list {
                guard let slug = (m["slug"] as? String) ?? (m["id"] as? String) else { continue }
                models.append(ResourceModelRecord(profileID: profile.id, modelID: slug, availability: .authenticated,
                                                  capabilities: [.generalChat, .coding, .reasoning, .toolCalling],
                                                  capabilityProvenance: .providerReported))
            }
        }
        let status: ResourceStatus = authFile == nil ? .authRequired : .online
        return DiscoveryResult(profileID: profile.id, status: status,
                               accountLabel: authFile == nil ? "Not signed in" : "Signed in via CLI",
                               models: models, observations: obs,
                               error: authFile == nil ? ResourceError(.authFailed, "Run `\(spec.executable)` once to sign in") : nil,
                               diagnostics: ["executable": exe, "authFile": authFile.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "none"])
    }

    public func verifyExecution(profile: ConnectionProfile, provider: ProviderDescriptor, credential: ResolvedCredential,
                                modelID: String) async -> ExecutionVerification {
        // Running a CLI agent consumes subscription quota; Fleet does not do it implicitly.
        ExecutionVerification(profileID: profile.id, modelID: modelID, success: false,
                           error: ResourceError(.unsupported, "CLI agents are verified by running a real task, not a probe"))
    }
}
