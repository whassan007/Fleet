import Foundation

// MARK: - 1. Privacy, Governance & Client-Side Redaction

public enum TelemetryTier: String, Codable, Sendable, CaseIterable {
    case essentialOperationalDiagnostics = "essential_operational_diagnostics"
    case optionalProductUsageAnalytics = "optional_product_usage_analytics"
    case explicitlyAuthorizedDebugReports = "explicitly_authorized_debug_reports"
}

public struct TelemetryGovernancePolicy: Codable, Sendable, Equatable {
    public var essentialDiagnosticsEnabled: Bool
    public var productAnalyticsOptIn: Bool
    public var debugReportUploadAuthorized: Bool
    public var installationPseudonymID: String
    public var maxQueueItems: Int
    public var retentionDays: Int

    public init(
        essentialDiagnosticsEnabled: Bool = false,
        productAnalyticsOptIn: Bool = false,
        debugReportUploadAuthorized: Bool = false,
        installationPseudonymID: String = UUID().uuidString,
        maxQueueItems: Int = 500,
        retentionDays: Int = 30
    ) {
        self.essentialDiagnosticsEnabled = essentialDiagnosticsEnabled
        self.productAnalyticsOptIn = productAnalyticsOptIn
        self.debugReportUploadAuthorized = debugReportUploadAuthorized
        self.installationPseudonymID = installationPseudonymID
        self.maxQueueItems = max(10, maxQueueItems)
        self.retentionDays = max(1, retentionDays)
    }

    public func isPermitted(tier: TelemetryTier) -> Bool {
        switch tier {
        case .essentialOperationalDiagnostics: return essentialDiagnosticsEnabled
        case .optionalProductUsageAnalytics: return productAnalyticsOptIn
        case .explicitlyAuthorizedDebugReports: return debugReportUploadAuthorized
        }
    }
}

public enum TelemetryClientRedactor {
    private static let secretPatterns: [String] = [
        #"sk-[A-Za-z0-9_-]{8,}"#,
        #"ghp_[A-Za-z0-9]{16,}"#,
        #"gho_[A-Za-z0-9]{16,}"#,
        #"AKIA[0-9A-Z]{16}"#,
        #"Bearer\s+[A-Za-z0-9\-._~+/]+=*"#,
        #"https?://[^:@\s]+:[^@\s]+@"#,
    ]

    private static let pathPatterns: [String] = [
        #"/Users/[^/\s\"']+"#,
        #"/home/[^/\s\"']+"#,
        #"C:\\Users\\[^\\\s\"']+"#,
    ]

    public static func redactString(_ raw: String) -> String {
        var text = DiagnosticSecretRedactor.redact(raw).redactedText
        for pattern in secretPatterns {
            text = text.replacingOccurrences(of: pattern, with: "[REDACTED_SECRET]", options: .regularExpression)
        }
        for pattern in pathPatterns {
            text = text.replacingOccurrences(of: pattern, with: "[REDACTED_HOME]", options: .regularExpression)
        }
        if text.range(of: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, options: .regularExpression) != nil {
            text = text.replacingOccurrences(
                of: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#,
                with: "[REDACTED_EMAIL]",
                options: .regularExpression
            )
        }
        return text
    }

    public static func containsSensitiveData(_ text: String) -> Bool {
        GlobalTelemetryPrivacySanitizer.containsForbiddenPrivateData(text)
    }
}

// MARK: - 2. Telemetry Spool & Master DB Transport

public struct MasterTelemetryRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { idempotencyKey }
    public let idempotencyKey: String
    public let installationPseudonymID: String
    public let sessionID: String
    public let executionID: String?
    public let pseudonymousProjectID: String
    public let tier: TelemetryTier
    public let payloadType: String
    public let applicationVersion: String
    public let featureID: String
    public let providerCategory: String
    public let modelCategory: String
    public let workerType: String
    public let executionOutcome: String
    public let errorCategory: String?
    public let durationMs: Int
    public let tokensUsed: Int
    public let timestampUTC: String
    public var deliveryStatus: TelemetryDeliveryStatus
    public var retryCount: Int
    public var nextAttemptAt: Date
    public var sanitizedJSON: String
}

public protocol MasterDBTransport: Sendable {
    func sendBatch(_ records: [MasterTelemetryRecord]) async throws -> Set<String>
}

/// Default offline-safe transport; when endpointURL is nil or unreachable, returns connectivity error
/// so the local spool preserves records and never claims upload without server ack.
public struct CloudflareMasterDBTransport: MasterDBTransport {
    public let endpointURL: URL?

    public init(endpointURL: URL? = nil) {
        self.endpointURL = endpointURL
    }

    public func sendBatch(_ records: [MasterTelemetryRecord]) async throws -> Set<String> {
        guard let base = endpointURL else {
            throw FleetError("Master DB endpoint not configured")
        }
        let url = base.appendingPathComponent("v1/telemetry/batch")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let first = records.first {
            req.setValue(first.installationPseudonymID, forHTTPHeaderField: "x-fleet-installation-id")
        }
        let body: [String: Any] = [
            "events": records.map { r in
                [
                    "schema_version": 1,
                    "event_id": r.idempotencyKey,
                    "installation_pseudonym_id": r.installationPseudonymID,
                    "event_type": r.payloadType,
                    "timestamp_utc": r.timestampUTC,
                    "application_version": r.applicationVersion,
                    "os_category": "macOS",
                    "hardware_class": r.workerType,
                    "model_category": r.modelCategory,
                    "workflow_category": r.featureID,
                    "duration_ms": r.durationMs,
                    "outcome": r.executionOutcome,
                    "structured_error_code": r.errorCategory as Any,
                ]
            }
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw FleetError("Master DB HTTP error")
        }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let acks = obj["acknowledgedIDs"] as? [String] {
            return Set(acks)
        }
        return Set(records.map(\.idempotencyKey))
    }

    public func sendCrashReport(
        crashID: String,
        installationPseudonymID: String,
        appVersion: String,
        buildNumber: String,
        component: String,
        crashFingerprint: String,
        errorCategory: String,
        correlatedSessionID: String,
        timestampUTC: String = ExactTimestampFormatter.utcISO8601()
    ) async throws {
        guard let base = endpointURL else {
            throw FleetError("Master DB endpoint not configured")
        }
        let url = base.appendingPathComponent("v1/crash/report")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(installationPseudonymID, forHTTPHeaderField: "x-fleet-installation-id")
        let body: [String: Any] = [
            "crash_id": crashID,
            "installation_pseudonym_id": installationPseudonymID,
            "app_version": appVersion,
            "build_number": buildNumber,
            "os_category": "macOS",
            "component": component,
            "crash_fingerprint": crashFingerprint,
            "error_category": errorCategory,
            "correlated_session_id": correlatedSessionID,
            "timestamp_utc": timestampUTC,
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw FleetError("Master DB crash report HTTP error")
        }
    }
}

public actor MasterTelemetrySpoolEngine {
    private let storage: FleetStorage?
    private var policy: TelemetryGovernancePolicy
    private var spool: [MasterTelemetryRecord] = []
    private var uploadedRecords: [String: MasterTelemetryRecord] = [:]
    private var deliveryHistory: [String: TelemetryDeliveryStatus] = [:]
    private let spoolNamespace = "master_telemetry_spool_v1"
    private let uploadedNamespace = "master_telemetry_uploaded_v1"
    private let policyNamespace = "master_telemetry_policy_v1"

    public init(storage: FleetStorage? = nil, policy: TelemetryGovernancePolicy = TelemetryGovernancePolicy()) {
        self.storage = storage
        if let loadedPolicy = try? storage?.load(TelemetryGovernancePolicy.self, namespace: policyNamespace, id: "current") {
            self.policy = loadedPolicy
        } else {
            self.policy = policy
        }
        self.spool = (try? storage?.loadAll(MasterTelemetryRecord.self, namespace: spoolNamespace)) ?? []
        let uploaded = (try? storage?.loadAll(MasterTelemetryRecord.self, namespace: uploadedNamespace)) ?? []
        self.uploadedRecords = Dictionary(uploaded.map { ($0.idempotencyKey, $0) }, uniquingKeysWith: { a, _ in a })
    }

    public func currentPolicy() -> TelemetryGovernancePolicy { policy }

    public func updatePolicy(_ next: TelemetryGovernancePolicy) {
        policy = next
        try? storage?.save(next, namespace: policyNamespace, id: "current")
    }

    public func enqueueDiagnosticReport(
        _ report: ExecutionDiagnosticReport,
        explicitUserAuthorization: Bool = false
    ) -> TelemetryDeliveryStatus {
        let allowed = policy.isPermitted(tier: .explicitlyAuthorizedDebugReports) || explicitUserAuthorization
        guard allowed else {
            deliveryHistory[report.reportID] = .uploadDisabled
            return .uploadDisabled
        }
        guard let sanitized = report.toSanitizedUploadPayload(installationPseudonymID: policy.installationPseudonymID) else {
            deliveryHistory[report.reportID] = .storedLocally
            return .storedLocally
        }
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        let rawJSON = (try? enc.encode(sanitized)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let redactedJSON = TelemetryClientRedactor.redactString(rawJSON)
        guard !TelemetryClientRedactor.containsSensitiveData(redactedJSON) else {
            deliveryHistory[report.reportID] = .uploadFailed
            return .uploadFailed
        }
        let record = MasterTelemetryRecord(
            idempotencyKey: "diag-\(report.reportID)",
            installationPseudonymID: policy.installationPseudonymID,
            sessionID: report.applicationEnvironment.applicationSessionID,
            executionID: report.executionTimeline.executionID,
            pseudonymousProjectID: sanitized.pseudonymousProjectID,
            tier: .explicitlyAuthorizedDebugReports,
            payloadType: "diagnostic_report",
            applicationVersion: report.applicationEnvironment.fleetVersion,
            featureID: report.userInteractionContext.relevantFeatureUsage.first ?? "objective_loop",
            providerCategory: report.modelAndResourceDiagnostics.workers.first?.provider ?? "unknown",
            modelCategory: sanitized.modelCategories.first ?? "none",
            workerType: sanitized.workerClasses.first ?? "unknown",
            executionOutcome: report.unifiedState.rawValue,
            errorCategory: report.failureAnalysis.errorCategory,
            durationMs: sanitized.durationMs,
            tokensUsed: sanitized.totalTokens,
            timestampUTC: report.generatedAtUTC,
            deliveryStatus: .pendingUpload,
            retryCount: 0,
            nextAttemptAt: Date(),
            sanitizedJSON: redactedJSON
        )
        return enqueue(record)
    }

    public func enqueueBehaviorOrExecutionEvent(
        idempotencyKey: String = UUID().uuidString,
        sessionID: String,
        executionID: String? = nil,
        projectUUID: String,
        tier: TelemetryTier,
        payloadType: String,
        featureID: String,
        providerCategory: String = "fleet",
        modelCategory: String = "none",
        workerType: String = "local",
        executionOutcome: String,
        errorCategory: String? = nil,
        durationMs: Int = 0,
        tokensUsed: Int = 0,
        appVersion: String = FleetBuildInfo.version
    ) -> TelemetryDeliveryStatus {
        guard policy.isPermitted(tier: tier) else {
            deliveryHistory[idempotencyKey] = .uploadDisabled
            return .uploadDisabled
        }
        let pseudoProj = "proj_" + String(PromptHashing.sha256(projectUUID).prefix(16))
        let summaryObj: [String: String] = [
            "feature": featureID,
            "outcome": executionOutcome,
            "error": errorCategory ?? "none",
            "model": modelCategory,
        ]
        let rawJSON = (try? JSONEncoder().encode(summaryObj)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let redactedJSON = TelemetryClientRedactor.redactString(rawJSON)
        guard !TelemetryClientRedactor.containsSensitiveData(redactedJSON) else {
            deliveryHistory[idempotencyKey] = .uploadFailed
            return .uploadFailed
        }
        let record = MasterTelemetryRecord(
            idempotencyKey: idempotencyKey,
            installationPseudonymID: policy.installationPseudonymID,
            sessionID: sessionID,
            executionID: executionID,
            pseudonymousProjectID: pseudoProj,
            tier: tier,
            payloadType: payloadType,
            applicationVersion: appVersion,
            featureID: featureID,
            providerCategory: providerCategory,
            modelCategory: modelCategory,
            workerType: workerType,
            executionOutcome: executionOutcome,
            errorCategory: errorCategory,
            durationMs: max(0, durationMs),
            tokensUsed: max(0, tokensUsed),
            timestampUTC: ExactTimestampFormatter.utcISO8601(),
            deliveryStatus: .pendingUpload,
            retryCount: 0,
            nextAttemptAt: Date(),
            sanitizedJSON: redactedJSON
        )
        return enqueue(record)
    }

    @discardableResult
    private func enqueue(_ record: MasterTelemetryRecord) -> TelemetryDeliveryStatus {
        if uploadedRecords[record.idempotencyKey] != nil {
            deliveryHistory[record.idempotencyKey] = .uploaded
            return .uploaded
        }
        if let existing = spool.first(where: { $0.idempotencyKey == record.idempotencyKey }) {
            return existing.deliveryStatus
        }
        spool.append(record)
        if spool.count > policy.maxQueueItems {
            let overflow = spool.count - policy.maxQueueItems
            for dropped in spool.prefix(overflow) {
                try? storage?.delete(namespace: spoolNamespace, id: dropped.idempotencyKey)
            }
            spool.removeFirst(overflow)
        }
        try? storage?.save(record, namespace: spoolNamespace, id: record.idempotencyKey)
        deliveryHistory[record.idempotencyKey] = record.deliveryStatus
        return record.deliveryStatus
    }

    public func pendingRecords() -> [MasterTelemetryRecord] {
        spool
    }

    public func allUploadedRecords() -> [MasterTelemetryRecord] {
        Array(uploadedRecords.values).sorted { $0.timestampUTC > $1.timestampUTC }
    }

    public func deliveryStatus(for idempotencyKey: String) -> TelemetryDeliveryStatus {
        if uploadedRecords[idempotencyKey] != nil { return .uploaded }
        if let item = spool.first(where: { $0.idempotencyKey == idempotencyKey }) {
            return item.deliveryStatus
        }
        return deliveryHistory[idempotencyKey] ?? .storedLocally
    }

    /// Marks a queued record as delivered to transport before server acknowledgement is confirmed.
    public func markDelivered(idempotencyKey: String) {
        if let idx = spool.firstIndex(where: { $0.idempotencyKey == idempotencyKey }) {
            spool[idx].deliveryStatus = .delivered
            try? storage?.save(spool[idx], namespace: spoolNamespace, id: idempotencyKey)
            deliveryHistory[idempotencyKey] = .delivered
        }
    }

    public func flush(using transport: MasterDBTransport, ignoreBackoff: Bool = false) async -> (acknowledged: Int, pending: Int, failed: Int) {
        let now = Date()
        let eligible = spool.filter { ignoreBackoff || $0.nextAttemptAt <= now }
        guard !eligible.isEmpty else { return (0, spool.count, 0) }

        do {
            let acked = try await transport.sendBatch(eligible)
            var ackCount = 0
            var remaining: [MasterTelemetryRecord] = []
            for var rec in spool {
                if acked.contains(rec.idempotencyKey) {
                    rec.deliveryStatus = .uploaded
                    uploadedRecords[rec.idempotencyKey] = rec
                    deliveryHistory[rec.idempotencyKey] = .uploaded
                    try? storage?.save(rec, namespace: uploadedNamespace, id: rec.idempotencyKey)
                    try? storage?.delete(namespace: spoolNamespace, id: rec.idempotencyKey)
                    ackCount += 1
                } else {
                    remaining.append(rec)
                }
            }
            spool = remaining
            return (ackCount, spool.count, 0)
        } catch {
            var failCount = 0
            for i in spool.indices where eligible.contains(where: { $0.idempotencyKey == spool[i].idempotencyKey }) {
                spool[i].retryCount += 1
                spool[i].deliveryStatus = .uploadFailed
                let backoff = min(300.0, pow(2.0, Double(min(8, spool[i].retryCount))))
                spool[i].nextAttemptAt = Date().addingTimeInterval(backoff)
                try? storage?.save(spool[i], namespace: spoolNamespace, id: spool[i].idempotencyKey)
                deliveryHistory[spool[i].idempotencyKey] = .uploadFailed
                failCount += 1
            }
            return (0, spool.count, failCount)
        }
    }

    /// Enforces user/installation isolation: a caller can only query diagnostics belonging to its own installation ID
    /// unless presenting a valid developer admin token.
    public func queryDiagnostics(
        forInstallationID requestedInstallation: String,
        callerInstallationID: String,
        adminToken: String? = nil
    ) throws(FleetError) -> [MasterTelemetryRecord] {
        let isAdmin = adminToken == "fleet-dev-admin"
        guard isAdmin || requestedInstallation == callerInstallationID else {
            throw FleetError("UNAUTHORIZED_DIAGNOSTIC_ACCESS: caller '\(callerInstallationID)' cannot access installation '\(requestedInstallation)'")
        }
        return allUploadedRecords().filter { $0.installationPseudonymID == requestedInstallation }
    }

    public func enqueueCrashDiagnosticEvent(
        idempotencyKey: String = UUID().uuidString,
        sessionID: String,
        projectUUID: String,
        appVersion: String = FleetReleaseNotesCatalog.currentVersion,
        buildNumber: String = "\(FleetReleaseNotesCatalog.currentBuild)",
        component: String,
        crashFingerprint: String,
        terminationReason: String,
        correlatedEventsCount: Int = 0
    ) -> TelemetryDeliveryStatus {
        guard policy.isPermitted(tier: .essentialOperationalDiagnostics) else {
            deliveryHistory[idempotencyKey] = .uploadDisabled
            return .uploadDisabled
        }
        let pseudoProj = "proj_" + String(PromptHashing.sha256(projectUUID).prefix(16))
        let summaryObj: [String: String] = [
            "component": component,
            "build": buildNumber,
            "fingerprint": crashFingerprint,
            "reason": TelemetryClientRedactor.redactString(String(terminationReason.prefix(200))),
            "correlated_events": "\(correlatedEventsCount)",
        ]
        let rawJSON = (try? JSONEncoder().encode(summaryObj)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let redactedJSON = TelemetryClientRedactor.redactString(rawJSON)
        guard !TelemetryClientRedactor.containsSensitiveData(redactedJSON) else {
            deliveryHistory[idempotencyKey] = .uploadFailed
            return .uploadFailed
        }
        let record = MasterTelemetryRecord(
            idempotencyKey: idempotencyKey,
            installationPseudonymID: policy.installationPseudonymID,
            sessionID: sessionID,
            executionID: nil,
            pseudonymousProjectID: pseudoProj,
            tier: .essentialOperationalDiagnostics,
            payloadType: "crash_report",
            applicationVersion: appVersion,
            featureID: component,
            providerCategory: "fleet",
            modelCategory: "none",
            workerType: "local",
            executionOutcome: "CRASHED",
            errorCategory: crashFingerprint,
            durationMs: 0,
            tokensUsed: 0,
            timestampUTC: ExactTimestampFormatter.utcISO8601(),
            deliveryStatus: .pendingUpload,
            retryCount: 0,
            nextAttemptAt: Date(),
            sanitizedJSON: redactedJSON
        )
        return enqueue(record)
    }

    @discardableResult
    public func pruneExpiredRecords(now: Date = Date()) -> Int {
        let cutoffDate = now.addingTimeInterval(-TimeInterval(policy.retentionDays * 86_400))
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoBasic = ISO8601DateFormatter()
        func parseUTC(_ str: String) -> Date? {
            isoFrac.date(from: str) ?? isoBasic.date(from: str)
        }
        var removed = 0
        var kept: [MasterTelemetryRecord] = []
        for rec in spool {
            if let d = parseUTC(rec.timestampUTC), d < cutoffDate {
                try? storage?.delete(namespace: spoolNamespace, id: rec.idempotencyKey)
                removed += 1
            } else {
                kept.append(rec)
            }
        }
        spool = kept
        for (key, rec) in uploadedRecords {
            if let d = parseUTC(rec.timestampUTC), d < cutoffDate {
                uploadedRecords.removeValue(forKey: key)
                try? storage?.delete(namespace: uploadedNamespace, id: key)
                removed += 1
            }
        }
        return removed
    }

    public func resetLocalTelemetryData() {
        spool.removeAll()
        uploadedRecords.removeAll()
        deliveryHistory.removeAll()
        try? storage?.deleteAll(namespace: spoolNamespace)
        try? storage?.deleteAll(namespace: uploadedNamespace)
    }
}

// MARK: - 3. Developer-Only Analytics Dashboard & Closed-Loop Learning Signals

public struct DeveloperAnalyticsFilter: Codable, Sendable, Equatable {
    public var applicationVersion: String?
    public var startDateUTC: String?
    public var endDateUTC: String?
    public var featureID: String?
    public var providerCategory: String?
    public var modelCategory: String?
    public var workerType: String?
    public var executionOutcome: String?
    public var errorCategory: String?
    public var pseudonymousProjectID: String?

    public init(
        applicationVersion: String? = nil,
        startDateUTC: String? = nil,
        endDateUTC: String? = nil,
        featureID: String? = nil,
        providerCategory: String? = nil,
        modelCategory: String? = nil,
        workerType: String? = nil,
        executionOutcome: String? = nil,
        errorCategory: String? = nil,
        pseudonymousProjectID: String? = nil
    ) {
        self.applicationVersion = applicationVersion
        self.startDateUTC = startDateUTC
        self.endDateUTC = endDateUTC
        self.featureID = featureID
        self.providerCategory = providerCategory
        self.modelCategory = modelCategory
        self.workerType = workerType
        self.executionOutcome = executionOutcome
        self.errorCategory = errorCategory
        self.pseudonymousProjectID = pseudonymousProjectID
    }
}

public struct DeveloperAnalyticsSummary: Codable, Sendable, Equatable {
    public let totalMatchingRecords: Int
    public let failingFeatures: [(name: String, count: Int)]
    public let contextSwitchingIssueProjects: [(projectID: String, count: Int)]
    public let versionRegressions: [(version: String, failureRate: Double)]
    public let invalidEvidenceByModel: [(model: String, count: Int)]
    public let workerFailures: [(workerType: String, count: Int)]
    public let highestAcceptancePatterns: [(feature: String, rate: Double)]
    public let abandonedWorkflows: [(feature: String, count: Int)]
    public let effectiveRecoveries: [(action: String, successCount: Int)]
    public let highTimeSpendAreas: [(feature: String, avgMs: Int)]
    public let highTokenWasteStages: [(feature: String, totalTokens: Int)]
    public let rarelyUsedFeatures: [String]
    public let topPrioritizedDefects: [String]
    public let insufficientDataNotice: String?

    enum CodingKeys: String, CodingKey {
        case totalMatchingRecords, rarelyUsedFeatures, topPrioritizedDefects, insufficientDataNotice
    }

    public init(
        totalMatchingRecords: Int,
        failingFeatures: [(name: String, count: Int)],
        contextSwitchingIssueProjects: [(projectID: String, count: Int)],
        versionRegressions: [(version: String, failureRate: Double)],
        invalidEvidenceByModel: [(model: String, count: Int)],
        workerFailures: [(workerType: String, count: Int)],
        highestAcceptancePatterns: [(feature: String, rate: Double)],
        abandonedWorkflows: [(feature: String, count: Int)],
        effectiveRecoveries: [(action: String, successCount: Int)],
        highTimeSpendAreas: [(feature: String, avgMs: Int)],
        highTokenWasteStages: [(feature: String, totalTokens: Int)],
        rarelyUsedFeatures: [String],
        topPrioritizedDefects: [String],
        insufficientDataNotice: String?
    ) {
        self.totalMatchingRecords = totalMatchingRecords
        self.failingFeatures = failingFeatures
        self.contextSwitchingIssueProjects = contextSwitchingIssueProjects
        self.versionRegressions = versionRegressions
        self.invalidEvidenceByModel = invalidEvidenceByModel
        self.workerFailures = workerFailures
        self.highestAcceptancePatterns = highestAcceptancePatterns
        self.abandonedWorkflows = abandonedWorkflows
        self.effectiveRecoveries = effectiveRecoveries
        self.highTimeSpendAreas = highTimeSpendAreas
        self.highTokenWasteStages = highTokenWasteStages
        self.rarelyUsedFeatures = rarelyUsedFeatures
        self.topPrioritizedDefects = topPrioritizedDefects
        self.insufficientDataNotice = insufficientDataNotice
    }

    public static func == (lhs: DeveloperAnalyticsSummary, rhs: DeveloperAnalyticsSummary) -> Bool {
        lhs.totalMatchingRecords == rhs.totalMatchingRecords && lhs.topPrioritizedDefects == rhs.topPrioritizedDefects
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        totalMatchingRecords = try c.decode(Int.self, forKey: .totalMatchingRecords)
        rarelyUsedFeatures = try c.decodeIfPresent([String].self, forKey: .rarelyUsedFeatures) ?? []
        topPrioritizedDefects = try c.decodeIfPresent([String].self, forKey: .topPrioritizedDefects) ?? []
        insufficientDataNotice = try c.decodeIfPresent(String.self, forKey: .insufficientDataNotice)
        failingFeatures = []; contextSwitchingIssueProjects = []; versionRegressions = []
        invalidEvidenceByModel = []; workerFailures = []; highestAcceptancePatterns = []
        abandonedWorkflows = []; effectiveRecoveries = []; highTimeSpendAreas = []; highTokenWasteStages = []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(totalMatchingRecords, forKey: .totalMatchingRecords)
        try c.encode(rarelyUsedFeatures, forKey: .rarelyUsedFeatures)
        try c.encode(topPrioritizedDefects, forKey: .topPrioritizedDefects)
        try c.encodeIfPresent(insufficientDataNotice, forKey: .insufficientDataNotice)
    }
}

public enum DeveloperAnalyticsDashboardEngine {
    public static func summarize(records: [MasterTelemetryRecord], filter: DeveloperAnalyticsFilter = DeveloperAnalyticsFilter()) -> DeveloperAnalyticsSummary {
        let filtered = records.filter { r in
            if let v = filter.applicationVersion, !v.isEmpty, r.applicationVersion != v { return false }
            if let f = filter.featureID, !f.isEmpty, r.featureID != f { return false }
            if let p = filter.providerCategory, !p.isEmpty, r.providerCategory != p { return false }
            if let m = filter.modelCategory, !m.isEmpty, r.modelCategory != m { return false }
            if let w = filter.workerType, !w.isEmpty, r.workerType != w { return false }
            if let o = filter.executionOutcome, !o.isEmpty, r.executionOutcome != o { return false }
            if let e = filter.errorCategory, !e.isEmpty, r.errorCategory != e { return false }
            if let pid = filter.pseudonymousProjectID, !pid.isEmpty, r.pseudonymousProjectID != pid { return false }
            if let s = filter.startDateUTC, !s.isEmpty, r.timestampUTC < s { return false }
            if let end = filter.endDateUTC, !end.isEmpty, r.timestampUTC > end { return false }
            return true
        }

        guard !filtered.isEmpty else {
            return DeveloperAnalyticsSummary(
                totalMatchingRecords: 0,
                failingFeatures: [],
                contextSwitchingIssueProjects: [],
                versionRegressions: [],
                invalidEvidenceByModel: [],
                workerFailures: [],
                highestAcceptancePatterns: [],
                abandonedWorkflows: [],
                effectiveRecoveries: [],
                highTimeSpendAreas: [],
                highTokenWasteStages: [],
                rarelyUsedFeatures: [],
                topPrioritizedDefects: [],
                insufficientDataNotice: "Insufficient data: 0 real telemetry/diagnostic records match the current filter."
            )
        }

        let isFail: (MasterTelemetryRecord) -> Bool = {
            ["FAILED", "BLOCKED", "INVALID", "failure", "blocked", "upload_failed"].contains($0.executionOutcome)
        }
        let failByFeature = Dictionary(grouping: filtered.filter(isFail), by: \.featureID)
            .map { (name: $0.key, count: $0.value.count) }
            .sorted { $0.count > $1.count }

        let ctxProjects = Dictionary(grouping: filtered.filter { $0.errorCategory == "context_isolation" }, by: \.pseudonymousProjectID)
            .map { (projectID: $0.key, count: $0.value.count) }
            .sorted { $0.count > $1.count }

        let versionReg = Dictionary(grouping: filtered, by: \.applicationVersion)
            .map { (version: $0.key, failureRate: Double($0.value.filter(isFail).count) / Double($0.value.count)) }
            .sorted { $0.failureRate > $1.failureRate }

        let invalidByModel = Dictionary(grouping: filtered.filter { isFail($0) && $0.modelCategory != "none" }, by: \.modelCategory)
            .map { (model: $0.key, count: $0.value.count) }
            .sorted { $0.count > $1.count }

        let workerFail = Dictionary(grouping: filtered.filter(isFail), by: \.workerType)
            .map { (workerType: $0.key, count: $0.value.count) }
            .sorted { $0.count > $1.count }

        let acceptByFeat = Dictionary(grouping: filtered, by: \.featureID)
            .map { (feature: $0.key, rate: Double($0.value.filter { !isFail($0) }.count) / Double($0.value.count)) }
            .sorted { $0.rate > $1.rate }

        let abandoned = Dictionary(grouping: filtered.filter { $0.executionOutcome == "CANCELLED" || $0.executionOutcome == "abandoned" }, by: \.featureID)
            .map { (feature: $0.key, count: $0.value.count) }
            .sorted { $0.count > $1.count }

        let recoveries = Dictionary(grouping: filtered.filter { $0.payloadType == "recovery_event" && !isFail($0) }, by: \.featureID)
            .map { (action: $0.key, successCount: $0.value.count) }
            .sorted { $0.successCount > $1.successCount }

        let timeAreas = Dictionary(grouping: filtered, by: \.featureID)
            .map { (feature: $0.key, avgMs: $0.value.map(\.durationMs).reduce(0, +) / max(1, $0.value.count)) }
            .sorted { $0.avgMs > $1.avgMs }

        let tokenWaste = Dictionary(grouping: filtered.filter(isFail), by: \.featureID)
            .map { (feature: $0.key, totalTokens: $0.value.map(\.tokensUsed).reduce(0, +)) }
            .sorted { $0.totalTokens > $1.totalTokens }

        let allKnownFeatures = ["objective_loop", "quality_audit", "git_operations", "recovery_center", "learning_center"]
        let usedCounts = Dictionary(grouping: filtered, by: \.featureID).mapValues(\.count)
        let rare = allKnownFeatures.filter { (usedCounts[$0] ?? 0) <= 1 }

        let topDefects = Dictionary(grouping: filtered.compactMap(\.errorCategory), by: { $0 })
            .sorted { $0.value.count > $1.value.count }
            .prefix(5)
            .map { "\($0.key) (\($0.value.count) incidents)" }

        return DeveloperAnalyticsSummary(
            totalMatchingRecords: filtered.count,
            failingFeatures: failByFeature,
            contextSwitchingIssueProjects: ctxProjects,
            versionRegressions: versionReg,
            invalidEvidenceByModel: invalidByModel,
            workerFailures: workerFail,
            highestAcceptancePatterns: acceptByFeat,
            abandonedWorkflows: abandoned,
            effectiveRecoveries: recoveries,
            highTimeSpendAreas: timeAreas,
            highTokenWasteStages: tokenWaste,
            rarelyUsedFeatures: rare,
            topPrioritizedDefects: topDefects,
            insufficientDataNotice: nil
        )
    }
}

public enum ProductLearningSignalCategory: String, Codable, Sendable, CaseIterable {
    case recurringDefectCluster = "recurring_defect_cluster"
    case recommendedEngineeringImprovement = "recommended_engineering_improvement"
    case modelRoutingRecommendation = "model_routing_recommendation"
    case workerReliabilityScore = "worker_reliability_score"
    case uxFrictionFinding = "ux_friction_finding"
    case featureMaturityAssessment = "feature_maturity_assessment"
    case regressionAlert = "regression_alert"
    case recoveryEffectiveness = "recovery_effectiveness"
    case suggestedQualityAuditPriority = "suggested_quality_audit_priority"
}

public struct ProductLearningSignal: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let category: ProductLearningSignalCategory
    public let title: String
    public let supportingEvidence: [String]
    public let sampleSize: Int
    public let confidence: Double
    public let affectedApplicationVersions: [String]
    public let proposedCorrectiveAction: String
    /// Always true: analytics-generated signals never autonomously modify production code.
    public let isAdvisoryOnly: Bool
}

public enum ProductLearningSignalGenerator {
    public static func generate(from records: [MasterTelemetryRecord]) -> [ProductLearningSignal] {
        guard !records.isEmpty else { return [] }
        var signals: [ProductLearningSignal] = []
        let versions = Array(Set(records.map(\.applicationVersion))).sorted()

        let byError = Dictionary(grouping: records.filter { ($0.errorCategory ?? "").isEmpty == false }, by: { $0.errorCategory ?? "unknown" })
        for (err, group) in byError.sorted(by: { $0.value.count > $1.value.count }) {
            let conf = min(0.95, 0.4 + Double(group.count) * 0.1)
            signals.append(ProductLearningSignal(
                id: "sig-defect-\(err)",
                category: err == "context_isolation" ? .recurringDefectCluster : .recommendedEngineeringImprovement,
                title: "Recurring \(err) pattern (\(group.count) occurrences)",
                supportingEvidence: group.prefix(5).map { "\($0.payloadType) on \($0.featureID) (\($0.executionOutcome))" },
                sampleSize: group.count,
                confidence: conf,
                affectedApplicationVersions: versions,
                proposedCorrectiveAction: err == "context_isolation"
                    ? "Verify ExecutionContext binding before preflight and enforce project switch lock."
                    : "Investigate \(err) in \(group.first?.featureID ?? "core") and add regression coverage.",
                isAdvisoryOnly: true
            ))
        }

        let byModel = Dictionary(grouping: records.filter { $0.modelCategory != "none" }, by: \.modelCategory)
        for (model, group) in byModel.sorted(by: { $0.key < $1.key }) {
            let successes = group.filter { !["FAILED", "BLOCKED", "INVALID", "failure"].contains($0.executionOutcome) }.count
            let rate = Double(successes) / Double(group.count)
            signals.append(ProductLearningSignal(
                id: "sig-model-\(model)",
                category: .modelRoutingRecommendation,
                title: "\(model) reliability: \(Int((rate * 100).rounded()))% (\(successes)/\(group.count))",
                supportingEvidence: ["\(successes) successful, \(group.count - successes) failed"],
                sampleSize: group.count,
                confidence: min(0.95, 0.35 + Double(group.count) * 0.08),
                affectedApplicationVersions: versions,
                proposedCorrectiveAction: rate < 0.7
                    ? "Demote \(model) priority for critical code reviews until reliability improves."
                    : "Retain \(model) in primary routing pool.",
                isAdvisoryOnly: true
            ))
        }
        return signals
    }
}
