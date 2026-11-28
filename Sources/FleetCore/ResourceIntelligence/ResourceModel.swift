import Foundation

// MARK: - Provenance

/// Where a resource metric came from. Every metric Fleet shows or schedules against carries one.
public enum MetricProvenance: String, Codable, Sendable, CaseIterable, Hashable {
    /// Returned by the provider's own API or response metadata (e.g. rate-limit headers, /v1/models).
    case providerReported
    /// Measured by Fleet on the machine or by timing a real request.
    case locallyMeasured
    /// Derived by Fleet from its own execution records (e.g. tokens Fleet sent this month).
    case fleetCalculated
    /// A model or heuristic estimate. Must carry a confidence.
    case estimated
    /// Entered by the user as policy (spending cap, concurrency limit). Never treated as provider truth.
    case userConfigured
    /// The provider does not expose this metric. No value is shown.
    case unsupported

    public var label: String {
        switch self {
        case .providerReported: "Provider-reported"
        case .locallyMeasured: "Measured"
        case .fleetCalculated: "Fleet-calculated"
        case .estimated: "Estimated"
        case .userConfigured: "Your setting"
        case .unsupported: "Not exposed"
        }
    }
}

/// One observation of one metric on one resource. Values are optional so "unknown" is never a zero.
public struct ResourceObservation: Codable, Sendable, Hashable, Identifiable {
    public var id: String { "\(resourceID)|\(metric)|\(scope ?? "")" }
    public var resourceID: String
    public var metric: String
    public var value: Double?
    public var text: String?
    public var unit: String
    public var provenance: MetricProvenance
    public var observedAt: Date
    /// How long the observation stays fresh. After that the UI shows it as stale.
    public var freshFor: TimeInterval
    /// 0…1, required for `.estimated`.
    public var confidence: Double?
    /// Account / org / quota pool the value belongs to. Shared pools use the same scope so they count once.
    public var scope: String?

    public init(resourceID: String, metric: String, value: Double? = nil, text: String? = nil, unit: String = "",
                provenance: MetricProvenance, observedAt: Date = Date(), freshFor: TimeInterval = 60,
                confidence: Double? = nil, scope: String? = nil) {
        self.resourceID = resourceID
        self.metric = metric
        self.value = value
        self.text = text
        self.unit = unit
        self.provenance = provenance
        self.observedAt = observedAt
        self.freshFor = freshFor
        self.confidence = confidence
        self.scope = scope
    }

    public func isStale(at now: Date = Date()) -> Bool { now.timeIntervalSince(observedAt) > freshFor }

    public static func unsupported(_ resourceID: String, _ metric: String, scope: String? = nil) -> ResourceObservation {
        ResourceObservation(resourceID: resourceID, metric: metric, text: "Provider does not expose this",
                            provenance: .unsupported, freshFor: .infinity, scope: scope)
    }
}

/// Well-known metric names, so adapters, UI and scheduler agree.
public enum ResourceMetricName {
    public static let cpuUtilization = "cpu.utilization"          // fraction 0…1
    public static let memoryTotal = "memory.total"                // bytes
    public static let memoryAvailable = "memory.available"        // bytes
    public static let gpuUtilization = "gpu.utilization"          // fraction
    public static let gpuMemoryTotal = "gpu.memory.total"         // bytes
    public static let gpuMemoryUsed = "gpu.memory.used"           // bytes
    public static let temperature = "temperature"                 // °C
    public static let latency = "network.latency"                 // ms
    public static let modelCount = "models.count"
    public static let loadedModelCount = "models.loaded"
    public static let requestsRemaining = "ratelimit.requests.remaining"
    public static let requestsLimit = "ratelimit.requests.limit"
    public static let tokensRemaining = "ratelimit.tokens.remaining"
    public static let tokensLimit = "ratelimit.tokens.limit"
    public static let rateLimitReset = "ratelimit.reset"           // epoch seconds
    public static let creditsRemaining = "credits.remaining"       // USD
    public static let creditsTotal = "credits.total"               // USD
    public static let usageThisMonth = "usage.month"               // USD
    public static let fleetTokensToday = "fleet.tokens.today"
    public static let fleetTokensMonth = "fleet.tokens.month"
    public static let fleetCostToday = "fleet.cost.today"          // USD, estimated or billed
    public static let fleetCostMonth = "fleet.cost.month"
    public static let quota = "quota"
    public static let subscriptionPlan = "subscription.plan"
    public static let tokensPerSecond = "perf.tokens_per_second"
    public static let timeToFirstToken = "perf.ttft"               // ms
}

// MARK: - Unified status

/// The one status vocabulary used by every screen and by the scheduler.
public enum ResourceStatus: String, Codable, Sendable, CaseIterable, Hashable {
    case online, busy, saturated, degraded, rateLimited, quotaExhausted, authRequired
    case offline, unsupported, stale, disabled, unknown

    public var label: String {
        switch self {
        case .online: "Online"
        case .busy: "Busy"
        case .saturated: "Saturated"
        case .degraded: "Degraded"
        case .rateLimited: "Rate limited"
        case .quotaExhausted: "Quota exhausted"
        case .authRequired: "Sign-in required"
        case .offline: "Offline"
        case .unsupported: "Unsupported"
        case .stale: "Stale"
        case .disabled: "Disabled"
        case .unknown: "Unknown"
        }
    }

    public var symbol: String {
        switch self {
        case .online: "checkmark.circle.fill"
        case .busy: "circle.dotted.circle"
        case .saturated: "gauge.with.dots.needle.100percent"
        case .degraded: "exclamationmark.triangle.fill"
        case .rateLimited: "hourglass"
        case .quotaExhausted: "xmark.octagon.fill"
        case .authRequired: "key.fill"
        case .offline: "bolt.horizontal.circle"
        case .unsupported: "nosign"
        case .stale: "clock.badge.exclamationmark"
        case .disabled: "pause.circle"
        case .unknown: "questionmark.circle"
        }
    }

    /// Semantic tone the UI maps to a color.
    public var tone: Tone {
        switch self {
        case .online: .good
        case .busy: .info
        case .saturated, .degraded, .rateLimited, .stale: .warning
        case .quotaExhausted, .authRequired, .offline: .bad
        case .unsupported, .disabled, .unknown: .neutral
        }
    }

    public enum Tone: String, Sendable { case good, info, warning, bad, neutral }

    /// Whether the scheduler may place NEW work here. This is the single gate every screen shares.
    public var acceptsNewWork: Bool {
        switch self {
        case .online, .busy: true
        default: false
        }
    }

    public var needsAttention: Bool {
        switch self {
        case .degraded, .rateLimited, .quotaExhausted, .authRequired, .offline, .stale: true
        default: false
        }
    }
}

// MARK: - Resource identity

public enum ProviderCategory: String, Codable, Sendable, CaseIterable, Hashable {
    case cloudAPI, codingAgent, localInference, remoteInference, machine, custom

    public var label: String {
        switch self {
        case .cloudAPI: "Cloud AI provider"
        case .codingAgent: "Coding agent / CLI"
        case .localInference: "Local inference server"
        case .remoteInference: "Remote inference server"
        case .machine: "Machine"
        case .custom: "Custom endpoint"
        }
    }
}

public enum AuthMechanism: String, Codable, Sendable, Hashable {
    case none, apiKey, bearerToken, oauth, cliLogin, ssh
}

/// What an adapter can actually do. Anything missing is shown as "not exposed", never faked.
public enum AdapterCapability: String, Codable, Sendable, CaseIterable, Hashable {
    case discovery, authValidation, accountIdentity, subscriptionInfo, modelEnumeration
    case capabilityDiscovery, usage, quota, rateLimits, billing, hardwareUtilization
    case health, executionVerification, cancellation, connectionTest
}

/// A kind of platform Fleet knows how to talk to (OpenAI, Ollama, Claude Code …).
public struct ProviderDescriptor: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var displayName: String
    public var category: ProviderCategory
    public var symbol: String
    public var auth: AuthMechanism
    public var defaultBaseURL: String?
    /// Adapter implementation that serves this provider (e.g. "openai-compatible", "ollama", "cli").
    public var adapterID: String
    public var capabilities: Set<AdapterCapability>
    public var docsURL: String?
    public var summary: String

    public init(id: String, displayName: String, category: ProviderCategory, symbol: String, auth: AuthMechanism,
                defaultBaseURL: String? = nil, adapterID: String, capabilities: Set<AdapterCapability>,
                docsURL: String? = nil, summary: String = "") {
        self.id = id
        self.displayName = displayName
        self.category = category
        self.symbol = symbol
        self.auth = auth
        self.defaultBaseURL = defaultBaseURL
        self.adapterID = adapterID
        self.capabilities = capabilities
        self.docsURL = docsURL
        self.summary = summary
    }
}

/// One connection the user registered: an account, endpoint or CLI for a provider.
/// Several profiles may share one provider (two OpenAI accounts, three Ollama servers).
public struct ConnectionProfile: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var providerID: String
    public var displayName: String
    public var baseURL: String?
    /// Machine this endpoint runs on, if any (links runtime → machine in the topology).
    public var machineID: String?
    /// Keychain account name for the secret. The secret itself is never stored here.
    public var credentialRef: String?
    /// For CLIs: path to the executable.
    public var executablePath: String?
    /// Quota pool key; profiles in the same org share it so capacity counts once.
    public var quotaScope: String?
    public var enabled: Bool
    public var policy: ResourcePolicy
    public var createdAt: Date
    /// Where this profile came from: "discovered" (hosts.json / CLI scan) or "user".
    public var origin: String

    public init(id: String, providerID: String, displayName: String, baseURL: String? = nil, machineID: String? = nil,
                credentialRef: String? = nil, executablePath: String? = nil, quotaScope: String? = nil,
                enabled: Bool = true, policy: ResourcePolicy = ResourcePolicy(), createdAt: Date = Date(),
                origin: String = "user") {
        self.id = id
        self.providerID = providerID
        self.displayName = displayName
        self.baseURL = baseURL
        self.machineID = machineID
        self.credentialRef = credentialRef
        self.executablePath = executablePath
        self.quotaScope = quotaScope
        self.enabled = enabled
        self.policy = policy
        self.createdAt = createdAt
        self.origin = origin
    }
}

/// User policy for one profile. All optional; nil means "no Fleet-imposed limit".
public struct ResourcePolicy: Codable, Sendable, Hashable {
    public var monthlySpendCapUSD: Double?
    public var maxConcurrency: Int?
    /// Empty = all projects.
    public var allowedProjects: [String]
    public var roles: [WorkloadRole]
    public var fallbackRank: Int?
    /// Data never leaves the local network when true; scheduler enforces it.
    public var localOnly: Bool
    public var paused: Bool

    public init(monthlySpendCapUSD: Double? = nil, maxConcurrency: Int? = nil, allowedProjects: [String] = [],
                roles: [WorkloadRole] = [], fallbackRank: Int? = nil, localOnly: Bool = false, paused: Bool = false) {
        self.monthlySpendCapUSD = monthlySpendCapUSD
        self.maxConcurrency = maxConcurrency
        self.allowedProjects = allowedProjects
        self.roles = roles
        self.fallbackRank = fallbackRank
        self.localOnly = localOnly
        self.paused = paused
    }

    public func allows(project: String?) -> Bool {
        guard !allowedProjects.isEmpty, let project else { return true }
        return allowedProjects.contains(project)
    }
}

public enum WorkloadRole: String, Codable, Sendable, CaseIterable, Hashable {
    case metaOrchestration, planning, coding, codeReview, critique, securityReview, privacyReview
    case architecture, testing, documentation, research, extraction, vision, embeddings

    public var label: String {
        switch self {
        case .metaOrchestration: "Meta-orchestration"
        case .planning: "Planning"
        case .coding: "Coding"
        case .codeReview: "Code review"
        case .critique: "Critique"
        case .securityReview: "Security review"
        case .privacyReview: "Privacy review"
        case .architecture: "Architecture"
        case .testing: "Testing"
        case .documentation: "Documentation"
        case .research: "Research"
        case .extraction: "Structured extraction"
        case .vision: "Vision"
        case .embeddings: "Embeddings"
        }
    }

    /// Capabilities a model needs to serve this role.
    public var requiredCapabilities: Set<ModelCapability> {
        switch self {
        case .vision: [.vision]
        case .embeddings: [.embedding]
        case .extraction: [.structuredOutput]
        case .coding, .codeReview, .testing: [.coding]
        default: []
        }
    }

    /// Roles where a small model is usually enough.
    public var isLightweight: Bool {
        switch self {
        case .documentation, .extraction, .embeddings, .critique: true
        default: false
        }
    }
}

// MARK: - Models

/// How far Fleet has proven a model works. Ordered from weakest to strongest evidence.
public enum ModelAvailability: String, Codable, Sendable, CaseIterable, Hashable, Comparable {
    case unavailable, incompatible, installed, reachable, authenticated, loaded, executionVerified

    private var rank: Int {
        switch self {
        case .unavailable: 0
        case .incompatible: 1
        case .installed: 2
        case .reachable: 3
        case .authenticated: 4
        case .loaded: 5
        case .executionVerified: 6
        }
    }

    public static func < (a: Self, b: Self) -> Bool { a.rank < b.rank }

    public var label: String {
        switch self {
        case .unavailable: "Unavailable"
        case .incompatible: "Incompatible"
        case .installed: "Installed"
        case .reachable: "Listed"
        case .authenticated: "Authenticated"
        case .loaded: "Loaded"
        case .executionVerified: "Verified"
        }
    }
}

public struct ResourceModelRecord: Codable, Sendable, Hashable, Identifiable {
    public var id: String { "\(profileID)::\(modelID)" }
    public var profileID: String
    public var modelID: String
    public var displayName: String
    public var machineID: String?
    public var availability: ModelAvailability
    public var capabilities: Set<ModelCapability>
    /// Where `capabilities` came from: provider metadata, or Fleet's name heuristic.
    public var capabilityProvenance: MetricProvenance
    public var contextWindow: Int?
    public var parameterSize: String?
    public var quantization: String?
    public var sizeBytes: Int64?
    public var lastVerifiedAt: Date?

    public init(profileID: String, modelID: String, displayName: String? = nil, machineID: String? = nil,
                availability: ModelAvailability, capabilities: Set<ModelCapability> = [.generalChat],
                capabilityProvenance: MetricProvenance = .estimated, contextWindow: Int? = nil,
                parameterSize: String? = nil, quantization: String? = nil, sizeBytes: Int64? = nil,
                lastVerifiedAt: Date? = nil) {
        self.profileID = profileID
        self.modelID = modelID
        self.displayName = displayName ?? modelID
        self.machineID = machineID
        self.availability = availability
        self.capabilities = capabilities
        self.capabilityProvenance = capabilityProvenance
        self.contextWindow = contextWindow
        self.parameterSize = parameterSize
        self.quantization = quantization
        self.sizeBytes = sizeBytes
        self.lastVerifiedAt = lastVerifiedAt
    }
}

// MARK: - Adapter results

/// Normalized error kinds so the scheduler reacts the same way to every provider.
public enum ResourceErrorKind: String, Codable, Sendable, Hashable {
    case unreachable, timeout, authFailed, forbidden, rateLimited, quotaExhausted, notFound
    case badResponse, tlsFailure, invalidEndpoint, unsupported, cancelled, unknown

    public var impliedStatus: ResourceStatus {
        switch self {
        case .unreachable, .timeout, .tlsFailure, .invalidEndpoint: .offline
        case .authFailed, .forbidden: .authRequired
        case .rateLimited: .rateLimited
        case .quotaExhausted: .quotaExhausted
        case .unsupported: .unsupported
        case .notFound, .badResponse, .cancelled, .unknown: .degraded
        }
    }
}

public struct ResourceError: Error, Codable, Sendable, Hashable {
    public var kind: ResourceErrorKind
    /// Already redacted; never contains a credential.
    public var message: String
    public var httpStatus: Int?
    public var retryAfter: TimeInterval?

    public init(_ kind: ResourceErrorKind, _ message: String, httpStatus: Int? = nil, retryAfter: TimeInterval? = nil) {
        self.kind = kind
        self.message = CredentialRedactor.redact(message)
        self.httpStatus = httpStatus
        self.retryAfter = retryAfter
    }
}

public struct DiscoveryResult: Sendable {
    public var profileID: String
    public var status: ResourceStatus
    public var accountLabel: String?
    public var models: [ResourceModelRecord]
    public var observations: [ResourceObservation]
    public var error: ResourceError?
    /// Sanitized raw response snippets for Advanced diagnostics.
    public var diagnostics: [String: String]
    public var durationMS: Double

    public init(profileID: String, status: ResourceStatus, accountLabel: String? = nil,
                models: [ResourceModelRecord] = [], observations: [ResourceObservation] = [],
                error: ResourceError? = nil, diagnostics: [String: String] = [:], durationMS: Double = 0) {
        self.profileID = profileID
        self.status = status
        self.accountLabel = accountLabel
        self.models = models
        self.observations = observations
        self.error = error
        self.diagnostics = diagnostics.mapValues { CredentialRedactor.redact($0) }
        self.durationMS = durationMS
    }
}

public struct ExecutionVerification: Codable, Sendable, Hashable {
    public var profileID: String
    public var modelID: String
    public var success: Bool
    public var timeToFirstTokenMS: Double?
    public var totalMS: Double?
    public var outputTokens: Int?
    public var error: ResourceError?
    public var verifiedAt: Date

    public init(profileID: String, modelID: String, success: Bool, timeToFirstTokenMS: Double? = nil,
                totalMS: Double? = nil, outputTokens: Int? = nil, error: ResourceError? = nil, verifiedAt: Date = Date()) {
        self.profileID = profileID
        self.modelID = modelID
        self.success = success
        self.timeToFirstTokenMS = timeToFirstTokenMS
        self.totalMS = totalMS
        self.outputTokens = outputTokens
        self.error = error
        self.verifiedAt = verifiedAt
    }
}

// MARK: - Redaction

public enum CredentialRedactor {
    /// Masks bearer tokens, API keys and key=value secrets in free text.
    public static func redact(_ text: String) -> String {
        var out = text
        let patterns = [
            #"(?i)(bearer\s+)[A-Za-z0-9._\-]{8,}"#,
            #"(?i)((?:api[_-]?key|x-api-key|authorization|token|secret|password)["']?\s*[:=]\s*["']?)[^\s"',}]{6,}"#,
            #"\b(sk|rk|pk|gsk|hf|nvapi|AIza|ghp|gho|xox[abp])[-_A-Za-z0-9]{12,}"#,
        ]
        for p in patterns {
            guard let re = try? NSRegularExpression(pattern: p) else { continue }
            let range = NSRange(out.startIndex..., in: out)
            let template = re.numberOfCaptureGroups > 0 && p.hasPrefix("(?i)") ? "$1••••" : "••••"
            out = re.stringByReplacingMatches(in: out, range: range, withTemplate: template)
        }
        return out
    }
}
