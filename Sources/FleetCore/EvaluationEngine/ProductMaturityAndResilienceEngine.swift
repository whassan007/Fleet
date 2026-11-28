import Foundation

// MARK: - Section 3: 10-Domain Product Quality Framework (100% Weight)

public enum ProductQualityDomainID: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case systemArchitecture = "system_architecture"
    case dataArchitectureAndIntegrity = "data_architecture_and_integrity"
    case uxUiAndUsability = "ux_ui_and_usability"
    case performanceAndScalability = "performance_and_scalability"
    case reliabilityAndCrashResilience = "reliability_and_crash_resilience"
    case featureMaturityAndCompleteness = "feature_maturity_and_completeness"
    case securityAndPrivacy = "security_and_privacy"
    case orchestrationAndExecutionQuality = "orchestration_and_execution_quality"
    case learningAndAdaptability = "learning_and_adaptability"
    case documentationAndReleaseEngineering = "documentation_and_release_engineering"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .systemArchitecture: "System architecture"
        case .dataArchitectureAndIntegrity: "Data architecture and integrity"
        case .uxUiAndUsability: "UX/UI and usability"
        case .performanceAndScalability: "Performance and scalability"
        case .reliabilityAndCrashResilience: "Reliability and crash resilience"
        case .featureMaturityAndCompleteness: "Feature maturity and completeness"
        case .securityAndPrivacy: "Security and privacy"
        case .orchestrationAndExecutionQuality: "Orchestration and execution quality"
        case .learningAndAdaptability: "Learning and adaptability"
        case .documentationAndReleaseEngineering: "Documentation and release engineering"
        }
    }

    public var weightPercent: Int {
        switch self {
        case .systemArchitecture: 10
        case .dataArchitectureAndIntegrity: 10
        case .uxUiAndUsability: 15
        case .performanceAndScalability: 10
        case .reliabilityAndCrashResilience: 15
        case .featureMaturityAndCompleteness: 10
        case .securityAndPrivacy: 10
        case .orchestrationAndExecutionQuality: 10
        case .learningAndAdaptability: 5
        case .documentationAndReleaseEngineering: 5
        }
    }
}

public struct ProductQualityDomainAssessment: Codable, Sendable, Equatable, Identifiable {
    public var id: String { domain.rawValue }
    public var domain: ProductQualityDomainID
    public var weightPercent: Int
    public var methodology: String
    public var acceptanceCriteria: [String]
    public var evidenceLinks: [String]
    /// Real measured score (0...100), or `nil` when the domain was not measured.
    public var measuredScore: Double?
    /// Legacy non-optional score accessor; 0 when `measuredScore` is `nil` (never included in aggregate unless `isVerified`).
    public var currentScore: Double
    public var targetScore: Double
    public var historicalScores: [Double]
    public var evidenceCoveragePercent: Double
    public var confidence: String
    public var knownDefects: [String]
    public var recommendedActions: [String]
    public var implementationAgent: String
    public var verificationAgent: String
    public var isVerified: Bool
    public var stageStatus: QualityPipelineStageStatus?

    public init(
        domain: ProductQualityDomainID,
        weightPercent: Int,
        methodology: String,
        acceptanceCriteria: [String],
        evidenceLinks: [String],
        measuredScore: Double? = nil,
        currentScore: Double? = nil,
        targetScore: Double,
        historicalScores: [Double] = [],
        evidenceCoveragePercent: Double = 0,
        confidence: String = "Not measured",
        knownDefects: [String] = [],
        recommendedActions: [String] = [],
        implementationAgent: String = "Not measured",
        verificationAgent: String = "Not measured",
        isVerified: Bool = false,
        stageStatus: QualityPipelineStageStatus? = nil
    ) {
        self.domain = domain
        self.weightPercent = weightPercent
        self.methodology = methodology
        self.acceptanceCriteria = acceptanceCriteria
        self.evidenceLinks = evidenceLinks
        let resolvedMeasured = measuredScore ?? (isVerified ? currentScore : nil)
        self.measuredScore = resolvedMeasured
        self.currentScore = resolvedMeasured ?? currentScore ?? 0.0
        self.targetScore = targetScore
        self.historicalScores = historicalScores
        self.evidenceCoveragePercent = resolvedMeasured != nil && isVerified ? evidenceCoveragePercent : 0.0
        self.confidence = confidence
        self.knownDefects = knownDefects
        self.recommendedActions = recommendedActions
        self.implementationAgent = implementationAgent
        self.verificationAgent = verificationAgent
        self.isVerified = isVerified && resolvedMeasured != nil
        if let stageStatus {
            self.stageStatus = stageStatus
        } else if let score = resolvedMeasured, isVerified {
            self.stageStatus = score >= targetScore ? .passed : (score > 0 ? .warning : .failed)
        } else {
            self.stageStatus = .notMeasured
        }
    }

    public var statusLabel: String {
        guard isVerified, let measuredScore else { return "Not measured" }
        return String(format: "%.1f / 100", measuredScore)
    }

    public var weightedContribution: Double {
        guard isVerified, let measuredScore else { return 0 }
        return measuredScore * Double(weightPercent) / 100.0
    }
}

// MARK: - Section 5: Feature Maturity Registry (M0–M5)

public enum FeatureMaturityLevel: Int, Codable, Sendable, CaseIterable, Hashable, Comparable {
    case m0Concept = 0
    case m1Prototype = 1
    case m2Partial = 2
    case m3Functional = 3
    case m4Validated = 4
    case m5ProductionReady = 5

    public var code: String { "M\(rawValue)" }

    public var title: String {
        switch self {
        case .m0Concept: "M0 · Concept"
        case .m1Prototype: "M1 · Prototype"
        case .m2Partial: "M2 · Partial"
        case .m3Functional: "M3 · Functional"
        case .m4Validated: "M4 · Validated"
        case .m5ProductionReady: "M5 · Production-ready"
        }
    }

    public static func < (lhs: FeatureMaturityLevel, rhs: FeatureMaturityLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public struct FeatureMaturityRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var descriptionAndPurpose: String
    public var implementationLocation: String
    public var dependencies: [String]
    public var maturity: FeatureMaturityLevel
    public var testCoverage: String
    public var knownLimitations: [String]
    /// `nil` until a test or verification probe actually ran and verified this feature.
    public var lastVerifiedAt: Date?
    public var relatedDefects: [String]
    public var usageFrequency: Int
    public var performanceCharacteristics: String
    public var riskLevel: String
    public var businessValue: String
    public var nextLevelRequirements: String
    public var projectID: String = "fleet"
    public var component: String = "Core"
    public var criticality: String = "High"
    public var releaseScope: String = "v1.0"
    public var requiredMaturity: FeatureMaturityLevel = .m4Validated
    public var supportingEvidence: [String] = []
    public var remainingAcceptanceCriteria: [String] = []
    public var lastVerifiedCommit: String = "unverified"

    public init(
        id: String,
        name: String,
        descriptionAndPurpose: String,
        implementationLocation: String,
        dependencies: [String],
        maturity: FeatureMaturityLevel,
        testCoverage: String,
        knownLimitations: [String],
        lastVerifiedAt: Date? = nil,
        relatedDefects: [String],
        usageFrequency: Int = 0,
        performanceCharacteristics: String = "Declared (not measured)",
        riskLevel: String,
        businessValue: String,
        nextLevelRequirements: String,
        projectID: String = "fleet",
        component: String = "Core",
        criticality: String = "High",
        releaseScope: String = "v1.0",
        requiredMaturity: FeatureMaturityLevel = .m4Validated,
        supportingEvidence: [String] = [],
        remainingAcceptanceCriteria: [String] = [],
        lastVerifiedCommit: String = "unverified"
    ) {
        self.id = id
        self.name = name
        self.descriptionAndPurpose = descriptionAndPurpose
        self.implementationLocation = implementationLocation
        self.dependencies = dependencies
        self.maturity = maturity
        self.testCoverage = testCoverage
        self.knownLimitations = knownLimitations
        self.lastVerifiedAt = lastVerifiedAt
        self.relatedDefects = relatedDefects
        self.usageFrequency = usageFrequency
        self.performanceCharacteristics = performanceCharacteristics
        self.riskLevel = riskLevel
        self.businessValue = businessValue
        self.nextLevelRequirements = nextLevelRequirements
        self.projectID = projectID
        self.component = component
        self.criticality = criticality
        self.releaseScope = releaseScope
        self.requiredMaturity = requiredMaturity
        self.supportingEvidence = supportingEvidence
        self.remainingAcceptanceCriteria = remainingAcceptanceCriteria
        self.lastVerifiedCommit = lastVerifiedCommit
    }

    public var isVerifiedByTestRun: Bool {
        lastVerifiedAt != nil
    }

    public var verificationClaimLabel: String {
        lastVerifiedAt != nil ? "Verified" : "Declared, not verified"
    }
}

public final class FeatureMaturityRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var records: [String: FeatureMaturityRecord]
    private var recordsByProject: [String: [String: FeatureMaturityRecord]] = [:]

    public init(records: [FeatureMaturityRecord] = FeatureMaturityRegistry.defaultFeatures()) {
        var map: [String: FeatureMaturityRecord] = [:]
        for record in records {
            map[record.id] = Self.normalizedRecord(record)
        }
        self.records = map
    }

    public func allFeatures() -> [FeatureMaturityRecord] {
        lock.withLock {
            records.values.sorted { $0.id < $1.id }
        }
    }

    /// Registers project-scoped feature maturity records for the given project path.
    public func register(_ features: [FeatureMaturityRecord], forProjectPath projectPath: String) {
        let identity = try? CanonicalProjectResolver.resolve(path: projectPath)
        let canonicalPath = Self.normalizePath(projectPath, identity: identity)
        let projectKey = identity?.projectID ?? canonicalPath
        lock.withLock {
            var projectMap = recordsByProject[projectKey] ?? [:]
            for feature in features {
                var copy = Self.normalizedRecord(feature)
                copy.projectID = projectKey
                projectMap[copy.id] = copy
                records[copy.id] = copy
            }
            recordsByProject[projectKey] = projectMap
            if canonicalPath != projectKey {
                recordsByProject[canonicalPath] = projectMap
            }
        }
    }

    /// Returns registered feature records matching `path`.
    /// The built-in Fleet feature list is returned ONLY when `path` resolves to the Fleet repository itself
    /// (detected via `Package.swift` containing `name: "Fleet"` or the presence of `Sources/FleetCore`),
    /// with unverified claims capped at M3 and labeled `"Declared, not verified"` / `"Declared (not measured)"`.
    /// For any other project without explicitly registered records, returns `[]` (feature maturity is Not measured).
    public func features(forProjectPath path: String) -> [FeatureMaturityRecord] {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if let identity = try? CanonicalProjectResolver.resolve(path: trimmed) {
            return features(forIdentity: identity)
        }
        let canonicalPath = Self.normalizePath(trimmed, identity: nil)
        return lock.withLock {
            if let existing = recordsByProject[canonicalPath] ?? recordsByProject[trimmed] {
                return existing.values.map(Self.normalizedRecord).sorted { $0.id < $1.id }
            }
            let matchingCustom = records.values.filter { rec in
                rec.projectID == canonicalPath || rec.projectID == trimmed
            }
            if !matchingCustom.isEmpty {
                var projectMap: [String: FeatureMaturityRecord] = [:]
                for rec in matchingCustom {
                    projectMap[rec.id] = Self.normalizedRecord(rec)
                }
                recordsByProject[canonicalPath] = projectMap
                return projectMap.values.sorted { $0.id < $1.id }
            }
            guard Self.isFleetRepository(at: canonicalPath) else {
                return []
            }
            let fleetFeatures = records.values.map { rec -> FeatureMaturityRecord in
                var copy = Self.normalizedRecord(rec)
                copy.projectID = canonicalPath
                return copy
            }
            var projectMap: [String: FeatureMaturityRecord] = [:]
            for rec in fleetFeatures {
                projectMap[rec.id] = rec
            }
            recordsByProject[canonicalPath] = projectMap
            return projectMap.values.sorted { $0.id < $1.id }
        }
    }

    public func features(forIdentity identity: CanonicalProjectIdentity) -> [FeatureMaturityRecord] {
        let canonicalPath = identity.canonicalRepositoryPath
        return lock.withLock {
            if let existing = recordsByProject[identity.projectID] ?? recordsByProject[canonicalPath] {
                return existing.values.map(Self.normalizedRecord).sorted { $0.id < $1.id }
            }
            let matchingCustom = records.values.filter { rec in
                rec.projectID == identity.projectID || rec.projectID == canonicalPath
            }
            if !matchingCustom.isEmpty {
                var projectMap: [String: FeatureMaturityRecord] = [:]
                for rec in matchingCustom {
                    var copy = Self.normalizedRecord(rec)
                    copy.projectID = identity.projectID
                    projectMap[copy.id] = copy
                }
                recordsByProject[identity.projectID] = projectMap
                return projectMap.values.sorted { $0.id < $1.id }
            }
            guard Self.isFleetRepository(at: canonicalPath) || identity.isFleetSelfRepository else {
                let discovered = Self.discoverRepositoryComponents(identity: identity)
                var projectMap: [String: FeatureMaturityRecord] = [:]
                for rec in discovered { projectMap[rec.id] = rec }
                recordsByProject[identity.projectID] = projectMap
                return discovered.sorted { $0.id < $1.id }
            }
            let seeded = records.values.map { rec -> FeatureMaturityRecord in
                var copy = Self.normalizedRecord(rec)
                copy.projectID = identity.projectID
                if copy.lastVerifiedAt != nil {
                    copy.lastVerifiedCommit = identity.currentCommitSHA
                } else {
                    copy.lastVerifiedCommit = "unverified"
                }
                return copy
            }
            var projectMap: [String: FeatureMaturityRecord] = [:]
            for rec in seeded {
                projectMap[rec.id] = rec
            }
            recordsByProject[identity.projectID] = projectMap
            return projectMap.values.sorted { $0.id < $1.id }
        }
    }

    public func updateMaturity(
        projectID: String,
        featureID: String,
        to level: FeatureMaturityLevel,
        verifiedCommit: String = "HEAD",
        evidence: [String] = [],
        verifiedAt: Date = Date()
    ) {
        lock.withLock {
            if var map = recordsByProject[projectID], var rec = map[featureID] {
                rec.maturity = level
                rec.lastVerifiedAt = verifiedAt
                rec.lastVerifiedCommit = verifiedCommit
                if !evidence.isEmpty {
                    rec.supportingEvidence = Array(Set(rec.supportingEvidence + evidence)).sorted()
                }
                map[featureID] = rec
                recordsByProject[projectID] = map
            }
            if var rec = records[featureID], rec.projectID == projectID || rec.projectID == "fleet" {
                rec.maturity = level
                rec.lastVerifiedAt = verifiedAt
                rec.lastVerifiedCommit = verifiedCommit
                if !evidence.isEmpty {
                    rec.supportingEvidence = Array(Set(rec.supportingEvidence + evidence)).sorted()
                }
                records[featureID] = rec
            }
        }
    }

    /// Ties a project's registered features to a real test probe that actually executed and passed.
    public func recordVerifiedTestRun(
        forProjectPath projectPath: String,
        testProbe: BuildTestProbeResult,
        featureIDs: Set<String>? = nil,
        verifiedCommit: String = "HEAD",
        verifiedAt: Date = Date()
    ) {
        guard testProbe.kind == .test, testProbe.status == .passed else { return }
        let existing = features(forProjectPath: projectPath)
        guard !existing.isEmpty else { return }
        let identity = try? CanonicalProjectResolver.resolve(path: projectPath)
        let canonicalPath = Self.normalizePath(projectPath, identity: identity)
        let projectKey = identity?.projectID ?? canonicalPath
        let countSummary: String = if let passed = testProbe.testsPassed {
            "\(passed) test(s) passed"
        } else {
            "exit code 0"
        }

        lock.withLock {
            var projectMap = recordsByProject[projectKey] ?? [:]
            for rec in existing {
                if let featureIDs, !featureIDs.contains(rec.id) { continue }
                var updated = rec
                updated.lastVerifiedAt = verifiedAt
                updated.lastVerifiedCommit = verifiedCommit
                updated.testCoverage = "Verified by `\(testProbe.command)` (\(countSummary))"
                if updated.maturity < .m4Validated {
                    updated.maturity = .m4Validated
                }
                updated.supportingEvidence = Array(Set(updated.supportingEvidence + ["\(testProbe.command): \(countSummary)"])).sorted()
                projectMap[updated.id] = updated
                if records[updated.id] != nil {
                    records[updated.id] = updated
                }
            }
            recordsByProject[projectKey] = projectMap
        }
    }

    /// Detects whether `projectPath` is the Fleet repository itself via `Package.swift` containing `name: "Fleet"`
    /// or the presence of `Sources/FleetCore`.
    public static func isFleetRepository(at projectPath: String) -> Bool {
        let trimmed = projectPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let canonicalURL = URL(fileURLWithPath: expanded).resolvingSymlinksInPath().standardizedFileURL
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: canonicalURL.path, isDirectory: &isDir), isDir.boolValue else {
            return false
        }
        var fleetCoreIsDir: ObjCBool = false
        let fleetCorePath = canonicalURL.appendingPathComponent("Sources/FleetCore", isDirectory: true).path
        if fm.fileExists(atPath: fleetCorePath, isDirectory: &fleetCoreIsDir), fleetCoreIsDir.boolValue {
            return true
        }
        let packageSwiftURL = canonicalURL.appendingPathComponent("Package.swift", isDirectory: false)
        if let content = try? String(contentsOf: packageSwiftURL, encoding: .utf8),
           content.contains("name: \"Fleet\"") {
            return true
        }
        return false
    }

    private static func normalizePath(_ rawPath: String, identity: CanonicalProjectIdentity?) -> String {
        if let identity {
            return identity.canonicalRepositoryPath
        }
        let expanded = (rawPath.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// Enforces honesty rules on feature records:
    /// - Unless `lastVerifiedAt != nil` (tied to a test that actually ran), maturity never exceeds M3 (`.m3Functional`).
    /// - Unverified test claims are labeled `"Declared, not verified"`.
    /// - Declared/literal performance strings are labeled `"Declared (not measured)"`.
    private static func normalizedRecord(_ record: FeatureMaturityRecord) -> FeatureMaturityRecord {
        var copy = record
        if copy.lastVerifiedAt == nil {
            if copy.maturity > .m3Functional {
                copy.maturity = .m3Functional
            }
            if !copy.testCoverage.lowercased().contains("declared, not verified") {
                copy.testCoverage = "Declared, not verified (\(copy.testCoverage))"
            }
            copy.lastVerifiedCommit = "unverified"
        }
        let lowerPerf = copy.performanceCharacteristics.lowercased()
        if !lowerPerf.contains("declared (not measured)") && !lowerPerf.contains("not measured") && !lowerPerf.contains("not benchmarked") {
            copy.performanceCharacteristics = "Declared (not measured)"
        }
        return copy
    }

    public static func discoverRepositoryComponents(identity: CanonicalProjectIdentity) -> [FeatureMaturityRecord] {
        if identity.isFleetSelfRepository {
            return defaultFeatures().map { rec in
                var copy = rec
                copy.projectID = identity.projectID
                copy.lastVerifiedCommit = identity.currentCommitSHA
                copy.supportingEvidence = [rec.implementationLocation, rec.testCoverage]
                copy.remainingAcceptanceCriteria = rec.maturity == .m5ProductionReady ? [] : [rec.nextLevelRequirements]
                return copy
            }
        }

        let fm = FileManager.default
        let rootURL = URL(fileURLWithPath: identity.canonicalRepositoryPath)
        let candidateContainers = ["apps", "packages", "Sources", "services", "src", "functions", "tools", "integrations"]
        let sourceExts: Set<String> = ["swift", "ts", "tsx", "js", "jsx", "py", "rs", "go", "java", "kt", "rb"]

        var discovered: [FeatureMaturityRecord] = []
        let now = Date()

        for container in candidateContainers {
            let containerURL = rootURL.appendingPathComponent(container, isDirectory: true)
            guard let children = try? fm.contentsOfDirectory(
                at: containerURL,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            var directSourceFiles = 0
            var directEvidence: [String] = []
            for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let isDir = (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if !isDir {
                    if sourceExts.contains(child.pathExtension.lowercased()) {
                        directSourceFiles += 1
                        if directEvidence.count < 3 {
                            directEvidence.append("\(container)/\(child.lastPathComponent)")
                        }
                    }
                    continue
                }
                let compName = child.lastPathComponent
                let relPath = "\(container)/\(compName)"

                var sourceFiles = 0
                var testFiles = 0
                var hasOperationalConfig = false
                var evidenceSamples: [String] = []

                if let enumerator = fm.enumerator(at: child, includingPropertiesForKeys: [.isRegularFileKey]) {
                    for case let fileURL as URL in enumerator {
                        let p = fileURL.path
                        if p.contains("/node_modules/") || p.contains("/.build/") || p.contains("/dist/") || p.contains("/.git/") {
                            continue
                        }
                        guard (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                        let ext = fileURL.pathExtension.lowercased()
                        let fileName = fileURL.lastPathComponent.lowercased()
                        if sourceExts.contains(ext) {
                            let isTest = p.lowercased().contains("/test") || fileName.contains("test") || fileName.contains("spec")
                            if isTest {
                                testFiles += 1
                            } else {
                                sourceFiles += 1
                            }
                            if evidenceSamples.count < 3 {
                                evidenceSamples.append(p.replacingOccurrences(of: identity.canonicalRepositoryPath + "/", with: ""))
                            }
                        } else if ["package.json", "wrangler.toml", "dockerfile", "cargo.toml", "pyproject.toml"].contains(fileName) {
                            hasOperationalConfig = true
                        }
                    }
                }

                // Never fabricate maturity for empty or non-code directories
                guard sourceFiles > 0 || testFiles > 0 else { continue }
                _ = hasOperationalConfig // config files do not raise maturity without a verified run

                // M0-M5 evidence-based maturity: M5 requires functional, security, reliability, and operational evidence;
                // existence of source files or unit tests alone never awards M5.
                // Folder structure is evidence that code exists, not that it works. Without a
                // test run, maturity is capped at M2; running the project's tests is what earns M3+.
                let maturity: FeatureMaturityLevel
                let nextCriteria: [String]
                if sourceFiles == 0 {
                    maturity = .m1Prototype
                    nextCriteria = ["Implement production module source files"]
                } else if sourceFiles >= 3 {
                    maturity = .m2Partial
                    nextCriteria = testFiles > 0
                        ? ["Run the test suite in a Full assessment to verify this component"]
                        : ["Add automated tests", "Run them in a Full assessment"]
                } else {
                    maturity = .m1Prototype
                    nextCriteria = ["Add automated tests", "Run them in a Full assessment"]
                }

                let featID = "FEAT-\(container.uppercased())-\(compName.uppercased().replacingOccurrences(of: " ", with: "-"))"
                discovered.append(FeatureMaturityRecord(
                    id: featID,
                    name: "\(compName) (\(container))",
                    descriptionAndPurpose: "Repository component discovered at \(relPath) in \(identity.displayName).",
                    implementationLocation: relPath,
                    dependencies: [],
                    maturity: maturity,
                    testCoverage: testFiles > 0 ? "\(testFiles) test/spec file(s) discovered" : "No automated tests discovered",
                    knownLimitations: testFiles == 0 ? ["Lacks automated test coverage"] : [],
                    lastVerifiedAt: now,
                    relatedDefects: [],
                    usageFrequency: 0,
                    performanceCharacteristics: "Not benchmarked",
                    riskLevel: testFiles == 0 ? "High" : "Medium",
                    businessValue: "High",
                    nextLevelRequirements: nextCriteria.joined(separator: "; "),
                    projectID: identity.projectID,
                    component: container,
                    criticality: container == "apps" || container == "Sources" || container == "services" ? "Critical" : "High",
                    releaseScope: identity.activeBranch,
                    requiredMaturity: .m4Validated,
                    supportingEvidence: evidenceSamples,
                    remainingAcceptanceCriteria: nextCriteria,
                    lastVerifiedCommit: identity.currentCommitSHA
                ))
            }

            if directSourceFiles > 0 {
                let featID = "FEAT-\(container.uppercased())-ROOT"
                discovered.append(FeatureMaturityRecord(
                    id: featID,
                    name: "\(identity.displayName) (\(container))",
                    descriptionAndPurpose: "Direct module files discovered in \(container)/ of \(identity.displayName).",
                    implementationLocation: container,
                    dependencies: [],
                    maturity: directSourceFiles >= 3 ? .m2Partial : .m1Prototype,
                    testCoverage: "Inspect Tests/ for \(container) coverage",
                    knownLimitations: [],
                    lastVerifiedAt: now,
                    relatedDefects: [],
                    usageFrequency: 0,
                    performanceCharacteristics: "Not benchmarked",
                    riskLevel: "Medium",
                    businessValue: "High",
                    nextLevelRequirements: "Add independent integration verification for M4",
                    projectID: identity.projectID,
                    component: container,
                    criticality: "Critical",
                    releaseScope: identity.activeBranch,
                    requiredMaturity: .m4Validated,
                    supportingEvidence: directEvidence,
                    remainingAcceptanceCriteria: ["Add independent integration verification for M4"],
                    lastVerifiedCommit: identity.currentCommitSHA
                ))
            }
        }
        return discovered
    }

    public static func discoverProjectFeatures(identity: CanonicalProjectIdentity) -> [FeatureMaturityRecord] {
        guard isFleetRepository(at: identity.canonicalRepositoryPath) || identity.isFleetSelfRepository else {
            return discoverRepositoryComponents(identity: identity)
        }
        return defaultFeatures().map { rec in
            var copy = normalizedRecord(rec)
            copy.projectID = identity.projectID
            copy.lastVerifiedCommit = "unverified"
            copy.supportingEvidence = ["\(rec.implementationLocation) (declared, not verified)"]
            copy.remainingAcceptanceCriteria = [rec.nextLevelRequirements]
            return copy
        }
    }

    public func filtered(
        minMaturity: FeatureMaturityLevel? = nil,
        risk: String? = nil,
        businessValue: String? = nil
    ) -> [FeatureMaturityRecord] {
        allFeatures().filter { f in
            if let minM = minMaturity, f.maturity < minM { return false }
            if let r = risk, !r.isEmpty, f.riskLevel.caseInsensitiveCompare(r) != .orderedSame { return false }
            if let bv = businessValue, !bv.isEmpty, f.businessValue.caseInsensitiveCompare(bv) != .orderedSame { return false }
            return true
        }
    }

    public func recordUsage(featureID: String) {
        lock.withLock {
            if var rec = records[featureID] {
                rec.usageFrequency += 1
                records[featureID] = rec
            }
            for (projKey, var projMap) in recordsByProject {
                if var rec = projMap[featureID] {
                    rec.usageFrequency += 1
                    projMap[featureID] = rec
                    recordsByProject[projKey] = projMap
                }
            }
        }
    }

    public func updateMaturity(featureID: String, to level: FeatureMaturityLevel, verifiedAt: Date = Date()) {
        lock.withLock {
            if var rec = records[featureID] {
                rec.maturity = level
                rec.lastVerifiedAt = verifiedAt
                records[featureID] = rec
            }
            for (projKey, var projMap) in recordsByProject {
                if var rec = projMap[featureID] {
                    rec.maturity = level
                    rec.lastVerifiedAt = verifiedAt
                    projMap[featureID] = rec
                    recordsByProject[projKey] = projMap
                }
            }
        }
    }

    public var m4OrHigherRatioPercent: Double {
        let all = allFeatures()
        guard !all.isEmpty else { return 0 }
        let qualified = all.filter { $0.lastVerifiedAt != nil && $0.maturity >= .m4Validated }.count
        return (Double(qualified) / Double(all.count)) * 100.0
    }

    public func measuredM4OrHigherRatioPercent(forProjectPath projectPath: String) -> Double? {
        let projFeatures = features(forProjectPath: projectPath)
        let verified = projFeatures.filter { $0.lastVerifiedAt != nil }
        guard !projFeatures.isEmpty, !verified.isEmpty else { return nil }
        let qualified = verified.filter { $0.maturity >= .m4Validated }.count
        return (Double(qualified) / Double(projFeatures.count)) * 100.0
    }

    public static func defaultFeatures() -> [FeatureMaturityRecord] {
        [
            FeatureMaturityRecord(
                id: "FEAT-01-PROMPT-STUDIO",
                name: "AI Prompt Architect & Gate Reconciliation",
                descriptionAndPurpose: "Crafts structured prompts with deterministic acceptance gate reconciliation and session recovery.",
                implementationLocation: "Sources/FleetCore/ControlPlane/PromptArchitectEngine.swift",
                dependencies: ["FleetStorage", "RunningFunctionProgressQuantifier"],
                maturity: .m3Functional,
                testCoverage: "Declared, not verified (PromptArchitectTests)",
                knownLimitations: ["Cloud CLI streaming speed depends on external provider latency."],
                lastVerifiedAt: nil,
                relatedDefects: [],
                usageFrequency: 0,
                performanceCharacteristics: "Declared (not measured)",
                riskLevel: "Low",
                businessValue: "High",
                nextLevelRequirements: "Run and pass PromptArchitectTests in a verified test run to promote to M4",
                supportingEvidence: ["Declared, not verified"],
                remainingAcceptanceCriteria: ["Run and pass PromptArchitectTests in a verified test run to promote to M4"],
                lastVerifiedCommit: "unverified"
            ),
            FeatureMaturityRecord(
                id: "FEAT-02-GIT-RECONCILIATION",
                name: "Git Operations & Intelligent Reconciliation",
                descriptionAndPurpose: "Multi-repo discovery, 3-level conflict detection, worktree isolation, and safe merge simulation.",
                implementationLocation: "Sources/FleetCore/GitOperations/",
                dependencies: ["FleetStorage", "GitWorktreeCoordinator"],
                maturity: .m3Functional,
                testCoverage: "Declared, not verified (GitOperationsAcceptanceTests)",
                knownLimitations: ["Submodule nested merges require manual review."],
                lastVerifiedAt: nil,
                relatedDefects: [],
                usageFrequency: 0,
                performanceCharacteristics: "Declared (not measured)",
                riskLevel: "Low",
                businessValue: "High",
                nextLevelRequirements: "Run and pass GitOperationsAcceptanceTests in a verified test run to promote to M4",
                supportingEvidence: ["Declared, not verified"],
                remainingAcceptanceCriteria: ["Run and pass GitOperationsAcceptanceTests in a verified test run to promote to M4"],
                lastVerifiedCommit: "unverified"
            ),
            FeatureMaturityRecord(
                id: "FEAT-03-FLOW-ORCHESTRATION",
                name: "Flow Multi-Agent Pipeline & Canvas",
                descriptionAndPurpose: "Visual planner -> parallel workers -> synthesizer -> critic execution with live progress & stationary completed satellites.",
                implementationLocation: "Sources/Fleet/Flow/LiveAgentRun.swift",
                dependencies: ["ChatClient", "ProcessRunner", "FlowCanvas"],
                maturity: .m3Functional,
                testCoverage: "Declared, not verified (FlowView / LiveAgentRun)",
                knownLimitations: ["Live Flow runs are not yet backed by DurableExecutionStateMachine across app restarts."],
                lastVerifiedAt: nil,
                relatedDefects: ["ARCH-P1-002"],
                usageFrequency: 0,
                performanceCharacteristics: "Declared (not measured)",
                riskLevel: "Medium",
                businessValue: "High",
                nextLevelRequirements: "Persist LiveAgentRun checkpoints into DurableExecutionStateMachine and verify with automated tests",
                supportingEvidence: ["Declared, not verified"],
                remainingAcceptanceCriteria: ["Persist LiveAgentRun checkpoints into DurableExecutionStateMachine and verify with automated tests"],
                lastVerifiedCommit: "unverified"
            ),
            FeatureMaturityRecord(
                id: "FEAT-04-QUALITY-CENTER",
                name: "Unified Quality Center & 12-Profile Assurance",
                descriptionAndPurpose: "Generic versioned audit profiles, independent verification, 10-domain product scorecard, and maturity matrix.",
                implementationLocation: "Sources/FleetCore/EvaluationEngine/",
                dependencies: ["FleetStorage", "ArchitectureAuditEngine"],
                maturity: .m3Functional,
                testCoverage: "Declared, not verified (ComprehensiveQualityAuditTests, GenericAuditAndAssuranceTests, ProductMaturityAndResilienceTests)",
                knownLimitations: ["UI automated XCUITest coverage pending."],
                lastVerifiedAt: nil,
                relatedDefects: [],
                usageFrequency: 0,
                performanceCharacteristics: "Declared (not measured)",
                riskLevel: "Low",
                businessValue: "High",
                nextLevelRequirements: "Run and pass quality evaluation test suites in a verified test run to promote to M4",
                supportingEvidence: ["Declared, not verified"],
                remainingAcceptanceCriteria: ["Run and pass quality evaluation test suites in a verified test run to promote to M4"],
                lastVerifiedCommit: "unverified"
            ),
            FeatureMaturityRecord(
                id: "FEAT-05-ARCHITECTURE-AUDIT",
                name: "1-Click Project Architecture Audit",
                descriptionAndPurpose: "28-section /goal prompt and 34-deliverable architecture audit generator.",
                implementationLocation: "Sources/FleetCore/ProjectIntelligence/ArchitectureAuditEngine.swift",
                dependencies: ["RepositoryIntrospector"],
                maturity: .m3Functional,
                testCoverage: "Declared, not verified (PromptArchitectTests)",
                knownLimitations: ["Scalability metrics >50 agents are projected, not load-tested."],
                lastVerifiedAt: nil,
                relatedDefects: [],
                usageFrequency: 0,
                performanceCharacteristics: "Declared (not measured)",
                riskLevel: "Low",
                businessValue: "High",
                nextLevelRequirements: "Run and pass architecture audit verification tests to promote to M4",
                supportingEvidence: ["Declared, not verified"],
                remainingAcceptanceCriteria: ["Run and pass architecture audit verification tests to promote to M4"],
                lastVerifiedCommit: "unverified"
            ),
            FeatureMaturityRecord(
                id: "FEAT-06-PERSISTENT-LEARNING",
                name: "L1–L3 Learning & Behavioral Intelligence",
                descriptionAndPurpose: "Persistent behavioral memory, holdout validation, policy promotion, and governed user-behavior analytics.",
                implementationLocation: "Sources/FleetCore/MetaOrchestration/AutonomousLearningSystem.swift",
                dependencies: ["FleetStorage"],
                maturity: .m3Functional,
                testCoverage: "Declared, not verified (LearningSystemAuditAndValidationTests, ProductMaturityAndResilienceTests)",
                knownLimitations: ["Live Flow runs need automated post-run observation hook."],
                lastVerifiedAt: nil,
                relatedDefects: [],
                usageFrequency: 0,
                performanceCharacteristics: "Declared (not measured)",
                riskLevel: "Medium",
                businessValue: "High",
                nextLevelRequirements: "Run and pass LearningSystemAuditAndValidationTests in a verified test run to promote to M4",
                supportingEvidence: ["Declared, not verified"],
                remainingAcceptanceCriteria: ["Run and pass LearningSystemAuditAndValidationTests in a verified test run to promote to M4"],
                lastVerifiedCommit: "unverified"
            ),
            FeatureMaturityRecord(
                id: "FEAT-07-UNIFIED-LAUNCH-COMMIT",
                name: "Unified Launch & Pre-Commit Safety Workflows",
                descriptionAndPurpose: "Auto-detects project build/launch profile, checks health, and runs pre-commit safety inspection before commit/release.",
                implementationLocation: "Sources/FleetCore/EvaluationEngine/ProductMaturityAndResilienceEngine.swift",
                dependencies: ["RepositoryIntrospector", "ProcessRunner"],
                maturity: .m3Functional,
                testCoverage: "Declared, not verified (ProductMaturityAndResilienceTests)",
                knownLimitations: ["Custom Docker/web service health probes use HTTP/process defaults."],
                lastVerifiedAt: nil,
                relatedDefects: [],
                usageFrequency: 0,
                performanceCharacteristics: "Declared (not measured)",
                riskLevel: "Low",
                businessValue: "High",
                nextLevelRequirements: "Run and pass launch/pre-commit verification tests to promote to M4",
                supportingEvidence: ["Declared, not verified"],
                remainingAcceptanceCriteria: ["Run and pass launch/pre-commit verification tests to promote to M4"],
                lastVerifiedCommit: "unverified"
            ),
            FeatureMaturityRecord(
                id: "FEAT-08-CRASH-STARTUP-RESILIENCE",
                name: "Graceful Startup & Crash Self-Healing",
                descriptionAndPurpose: "Non-blocking startup with degraded/safe mode, structured crash diagnostics, and 7-stage gated self-healing.",
                implementationLocation: "Sources/FleetCore/EvaluationEngine/ProductMaturityAndResilienceEngine.swift",
                dependencies: ["FleetStorage", "FailureOntologyAndCircuitBreaker"],
                maturity: .m3Functional,
                testCoverage: "Declared, not verified (ProductMaturityAndResilienceTests, FaultTolerantOrchestrationTests)",
                knownLimitations: ["macOS system spindump import requires external OS crash report path."],
                lastVerifiedAt: nil,
                relatedDefects: [],
                usageFrequency: 0,
                performanceCharacteristics: "Declared (not measured)",
                riskLevel: "Low",
                businessValue: "High",
                nextLevelRequirements: "Run and pass FaultTolerantOrchestrationTests in a verified test run to promote to M4",
                supportingEvidence: ["Declared, not verified"],
                remainingAcceptanceCriteria: ["Run and pass FaultTolerantOrchestrationTests in a verified test run to promote to M4"],
                lastVerifiedCommit: "unverified"
            ),
            FeatureMaturityRecord(
                id: "FEAT-09-PROMPT-EVOLUTION",
                name: "Prompt Evolution & Loop Observatory",
                descriptionAndPurpose: "Immutable SHA-256 prompt versioning, 3-mode diff comparison, and loop convergence tracking.",
                implementationLocation: "Sources/FleetCore/ControlPlane/PromptEvolutionAndLoopObservatoryEngine.swift",
                dependencies: ["MainActorPromptEvolutionCoordinator"],
                maturity: .m3Functional,
                testCoverage: "Declared, not verified (PromptEvolutionAndLoopObservabilityTests)",
                knownLimitations: ["Cross-restart timeline export uses JSON snapshots."],
                lastVerifiedAt: nil,
                relatedDefects: [],
                usageFrequency: 0,
                performanceCharacteristics: "Declared (not measured)",
                riskLevel: "Low",
                businessValue: "Medium",
                nextLevelRequirements: "Run and pass PromptEvolutionAndLoopObservabilityTests in a verified test run to promote to M4",
                supportingEvidence: ["Declared, not verified"],
                remainingAcceptanceCriteria: ["Run and pass PromptEvolutionAndLoopObservabilityTests in a verified test run to promote to M4"],
                lastVerifiedCommit: "unverified"
            ),
            FeatureMaturityRecord(
                id: "FEAT-10-ADAPTIVE-CRITIQUE",
                name: "5-Tier Adaptive Multi-Model Critique Cascade",
                descriptionAndPurpose: "Routes critique across 5 capability tiers without hardcoded gpt-oss-120b defaults.",
                implementationLocation: "Sources/FleetCore/EvaluationEngine/AdaptiveCritiqueCascadeEngine.swift",
                dependencies: ["WorkloadFallbackChainEngine"],
                maturity: .m3Functional,
                testCoverage: "Declared, not verified (AdaptiveMultiModelCritiqueTests)",
                knownLimitations: ["Requires ≥2 online models for independent tier escalation."],
                lastVerifiedAt: nil,
                relatedDefects: [],
                usageFrequency: 0,
                performanceCharacteristics: "Declared (not measured)",
                riskLevel: "Low",
                businessValue: "Medium",
                nextLevelRequirements: "Run and pass AdaptiveMultiModelCritiqueTests in a verified test run to promote to M4",
                supportingEvidence: ["Declared, not verified"],
                remainingAcceptanceCriteria: ["Run and pass AdaptiveMultiModelCritiqueTests in a verified test run to promote to M4"],
                lastVerifiedCommit: "unverified"
            ),
        ]
    }
}

// MARK: - Section 11: Privacy-Preserving User Behavioral Learning & Governance

public enum BehavioralGovernanceMode: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case disabled = "Disabled"
    case observeOnly = "Observe Only"
    case recommendImprovements = "Recommend Improvements"
    case applyLowRiskAutomatically = "Apply Low-Risk Automatically"
    case advancedSupervisedAdaptation = "Advanced Supervised Adaptation"

    public var id: String { rawValue }
}

public struct UserBehaviorEvent: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var timestamp: Date
    public var projectID: String
    public var eventType: String
    public var featureID: String
    public var durationSeconds: Double?
    public var outcome: String
    public var metadata: [String: String]

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        projectID: String,
        eventType: String,
        featureID: String,
        durationSeconds: Double? = nil,
        outcome: String = "completed",
        metadata: [String: String] = [:]
    ) {
        self.id = id
        self.timestamp = timestamp
        self.projectID = projectID
        self.eventType = eventType
        self.featureID = featureID
        self.durationSeconds = durationSeconds
        self.outcome = outcome
        self.metadata = Self.redactSensitive(metadata)
    }

    private static func redactSensitive(_ input: [String: String]) -> [String: String] {
        let forbidden = ["token", "secret", "password", "key", "credential", "auth"]
        var out: [String: String] = [:]
        for (k, v) in input {
            let lk = k.lowercased()
            if forbidden.contains(where: lk.contains) || v.contains("sk-") || v.contains("ghp_") {
                out[k] = "[REDACTED]"
            } else {
                out[k] = String(v.prefix(120))
            }
        }
        return out
    }
}

public struct BehavioralPreferenceSnapshot: Codable, Sendable, Equatable {
    public var governanceMode: BehavioralGovernanceMode
    public var totalEventsRecorded: Int
    public var featureUsageCounts: [String: Int]
    public var preferredModels: [String: Int]
    public var abandonedWorkflows: [String: Int]
    public var recommendations: [String]
}

public actor UserBehavioralLearningStore {
    private let storage: FleetStorage
    private let namespace = "user_behavioral_learning"
    private var governanceMode: BehavioralGovernanceMode = .observeOnly
    private var eventsByProject: [String: [UserBehaviorEvent]] = [:]

    public init(storage: FleetStorage = FleetStorage.inMemoryOrFallback()) {
        self.storage = storage
        if let savedMode = try? storage.load(BehavioralGovernanceMode.self, namespace: namespace, id: "governance_mode") {
            self.governanceMode = savedMode
        }
        if let savedEvents = try? storage.load([String: [UserBehaviorEvent]].self, namespace: namespace, id: "events_by_project") {
            self.eventsByProject = savedEvents
        }
    }

    public func currentGovernanceMode() -> BehavioralGovernanceMode {
        governanceMode
    }

    public func setGovernanceMode(_ mode: BehavioralGovernanceMode) {
        governanceMode = mode
        try? storage.save(mode, namespace: namespace, id: "governance_mode")
    }

    public func record(_ event: UserBehaviorEvent) {
        guard governanceMode != .disabled else { return }
        var list = eventsByProject[event.projectID] ?? []
        list.append(event)
        if list.count > 500 { list.removeFirst(list.count - 500) }
        eventsByProject[event.projectID] = list
        try? storage.save(eventsByProject, namespace: namespace, id: "events_by_project")
    }

    public func snapshot(forProjectID projectID: String? = nil) -> BehavioralPreferenceSnapshot {
        let events: [UserBehaviorEvent] = if let pid = projectID {
            eventsByProject[pid] ?? []
        } else {
            eventsByProject.values.flatMap { $0 }
        }
        var usage: [String: Int] = [:]
        var models: [String: Int] = [:]
        var abandoned: [String: Int] = [:]
        for e in events {
            usage[e.featureID, default: 0] += 1
            if let m = e.metadata["model"] { models[m, default: 0] += 1 }
            if e.outcome == "abandoned" { abandoned[e.featureID, default: 0] += 1 }
        }
        var recs: [String] = []
        if governanceMode != .disabled && governanceMode != .observeOnly {
            if let topModel = models.max(by: { $0.value < $1.value })?.key {
                recs.append("Pin '\(topModel)' as quick default based on \(models[topModel] ?? 0) successful uses.")
            }
            if let topAbandoned = abandoned.max(by: { $0.value < $1.value })?.key {
                recs.append("Simplify '\(topAbandoned)' workflow (\(abandoned[topAbandoned] ?? 0) abandonments observed).")
            }
        }
        return BehavioralPreferenceSnapshot(
            governanceMode: governanceMode,
            totalEventsRecorded: events.count,
            featureUsageCounts: usage,
            preferredModels: models,
            abandonedWorkflows: abandoned,
            recommendations: recs
        )
    }

    public func exportJSON(forProjectID projectID: String? = nil) -> String {
        let snap = snapshot(forProjectID: projectID)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(snap), let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    public func reset(projectID: String? = nil) {
        if let pid = projectID {
            eventsByProject[pid] = []
        } else {
            eventsByProject.removeAll()
        }
        try? storage.save(eventsByProject, namespace: namespace, id: "events_by_project")
    }

    public func deleteAll() {
        eventsByProject.removeAll()
        governanceMode = .observeOnly
        try? storage.delete(namespace: namespace, id: "events_by_project")
        try? storage.delete(namespace: namespace, id: "governance_mode")
    }
}

// MARK: - Sections 14–16: Startup, Crash Resilience, Self-Healing & Error Architecture

public enum OperationalErrorSeverity: String, Codable, Sendable, CaseIterable {
    case recoverable
    case degraded
    case blocked
    case critical
}

public struct OperationalErrorExplanation: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var severity: OperationalErrorSeverity
    public var whatHappened: String
    public var failedOperation: String
    public var dataAffected: Bool
    public var recoveryPossible: Bool
    public var attemptedActions: [String]
    public var nextUserAction: String

    public init(
        id: UUID = UUID(),
        severity: OperationalErrorSeverity,
        whatHappened: String,
        failedOperation: String,
        dataAffected: Bool,
        recoveryPossible: Bool,
        attemptedActions: [String],
        nextUserAction: String
    ) {
        self.id = id
        self.severity = severity
        self.whatHappened = whatHappened
        self.failedOperation = failedOperation
        self.dataAffected = dataAffected
        self.recoveryPossible = recoveryPossible
        self.attemptedActions = attemptedActions
        self.nextUserAction = nextUserAction
    }
}

public struct StartupHealthReport: Codable, Sendable, Equatable {
    public var timestamp: Date
    /// Measured UI-ready duration in milliseconds, or `nil` when startup timing was not measured.
    public var uiReadyMilliseconds: Double?
    public var isDegradedMode: Bool
    public var isSafeMode: Bool
    public var persistentStorageAvailable: Bool
    public var onlineHostCount: Int
    public var availableCloudProviders: Int
    public var interruptedSessionsDetected: Int
    public var serviceWarnings: [OperationalErrorExplanation]

    public init(
        timestamp: Date,
        uiReadyMilliseconds: Double? = nil,
        isDegradedMode: Bool,
        isSafeMode: Bool,
        persistentStorageAvailable: Bool,
        onlineHostCount: Int,
        availableCloudProviders: Int,
        interruptedSessionsDetected: Int,
        serviceWarnings: [OperationalErrorExplanation]
    ) {
        self.timestamp = timestamp
        self.uiReadyMilliseconds = uiReadyMilliseconds
        self.isDegradedMode = isDegradedMode
        self.isSafeMode = isSafeMode
        self.persistentStorageAvailable = persistentStorageAvailable
        self.onlineHostCount = onlineHostCount
        self.availableCloudProviders = availableCloudProviders
        self.interruptedSessionsDetected = interruptedSessionsDetected
        self.serviceWarnings = serviceWarnings
    }

    public var uiReadyStatusLabel: String {
        guard let uiReadyMilliseconds else { return "Not measured" }
        return String(format: "%.1f ms", uiReadyMilliseconds)
    }

    public var summaryLabel: String {
        if isSafeMode { return "Safe Mode" }
        if isDegradedMode { return "Degraded (\(serviceWarnings.count) warning(s))" }
        return "Healthy"
    }
}

public struct CrashDiagnosticReport: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var timestamp: Date
    public var appVersion: String
    public var commitSHA: String
    public var osVersion: String
    public var architecture: String
    public var terminationReason: String
    public var stackTraceSummary: String
    public var activeWorkspace: String
    public var runningOperations: [String]
    public var sanitizedLogs: [String]
    public var investigationPrompt: String
}

public struct SelfHealingCycleRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var crashID: String
    public var hypothesis: String
    public var isolatedFixApplied: Bool
    public var independentTestPassed: Bool
    public var approvedForMerge: Bool

    public init(
        id: UUID = UUID(),
        crashID: String,
        hypothesis: String,
        isolatedFixApplied: Bool,
        independentTestPassed: Bool
    ) {
        self.id = id
        self.crashID = crashID
        self.hypothesis = hypothesis
        self.isolatedFixApplied = isolatedFixApplied
        self.independentTestPassed = independentTestPassed
        // Never allow auto-merge of an unverified crash fix
        self.approvedForMerge = isolatedFixApplied && independentTestPassed
    }
}

public actor StartupAndCrashResilienceEngine {
    private let storage: FleetStorage
    private let namespace = "startup_crash_resilience"

    public init(storage: FleetStorage = FleetStorage.inMemoryOrFallback()) {
        self.storage = storage
    }

    public func evaluateStartup(
        persistentStorageOK: Bool,
        onlineHosts: Int,
        availableProviders: Int,
        interruptedSessions: Int,
        safeModeRequested: Bool = false,
        uiReadyMS: Double? = nil
    ) -> StartupHealthReport {
        var warnings: [OperationalErrorExplanation] = []
        if onlineHosts == 0 {
            warnings.append(OperationalErrorExplanation(
                severity: .degraded,
                whatHappened: "No remote inference hosts responded during initial probe.",
                failedOperation: "Startup Host Discovery",
                dataAffected: false,
                recoveryPossible: true,
                attemptedActions: ["Probed configured LAN & Tailscale endpoints", "Retained cached inventory"],
                nextUserAction: "Fleet opened cleanly in degraded mode. Use Refresh (⌘R) or Cloud providers."
            ))
        }
        if !persistentStorageOK {
            warnings.append(OperationalErrorExplanation(
                severity: .degraded,
                whatHappened: "Disk SQLite store could not be opened; running with temporary fallback.",
                failedOperation: "FleetStorage.openAndMigrate",
                dataAffected: false,
                recoveryPossible: true,
                attemptedActions: ["Attempted Application Support SQLite open", "Fell back to temporary storage without deleting user data"],
                nextUserAction: "Check disk permissions in ~/Library/Application Support/Fleet."
            ))
        }
        let report = StartupHealthReport(
            timestamp: Date(),
            uiReadyMilliseconds: uiReadyMS,
            isDegradedMode: !warnings.isEmpty,
            isSafeMode: safeModeRequested,
            persistentStorageAvailable: persistentStorageOK,
            onlineHostCount: onlineHosts,
            availableCloudProviders: availableProviders,
            interruptedSessionsDetected: interruptedSessions,
            serviceWarnings: warnings
        )
        try? storage.save(report, namespace: namespace, id: "last_startup")
        return report
    }

    public func recordCrashDiagnostic(
        appVersion: String,
        commitSHA: String,
        reason: String,
        stackTrace: String,
        workspace: String,
        runningOperations: [String],
        logs: [String]
    ) -> CrashDiagnosticReport {
        let id = "CRASH-\(Int(Date().timeIntervalSince1970))"
        let sanitized = logs.map { line in
            line.replacingOccurrences(of: "ghp_[A-Za-z0-9]+", with: "[REDACTED]", options: .regularExpression)
                .replacingOccurrences(of: "sk-[A-Za-z0-9]+", with: "[REDACTED]", options: .regularExpression)
        }
        let prompt = """
        # /goal Investigate Crash \(id)
        - App Version: \(appVersion) @ \(commitSHA)
        - Workspace: \(workspace)
        - Reason: \(reason)
        - Stack Summary: \(stackTrace.prefix(400))
        """
        let report = CrashDiagnosticReport(
            id: id,
            timestamp: Date(),
            appVersion: appVersion,
            commitSHA: commitSHA,
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            architecture: "arm64",
            terminationReason: reason,
            stackTraceSummary: stackTrace,
            activeWorkspace: workspace,
            runningOperations: runningOperations,
            sanitizedLogs: Array(sanitized.suffix(30)),
            investigationPrompt: prompt
        )
        try? storage.save(report, namespace: namespace, id: "last_crash")
        return report
    }

    public func lastCrashDiagnostic() -> CrashDiagnosticReport? {
        try? storage.load(CrashDiagnosticReport.self, namespace: namespace, id: "last_crash")
    }

    public func clearLastCrashDiagnostic() {
        try? storage.delete(namespace: namespace, id: "last_crash")
    }
}

// MARK: - Section 8: Unified Launch & Pre-Commit Safety Inspection

public struct ProjectLaunchProfile: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var projectPath: String
    public var buildSystem: BuildSystemKind
    public var launchCommand: String
    public var launchArguments: [String]
    public var healthCheckSummary: String

    public init(
        id: String,
        projectPath: String,
        buildSystem: BuildSystemKind,
        launchCommand: String,
        launchArguments: [String],
        healthCheckSummary: String
    ) {
        self.id = id
        self.projectPath = projectPath
        self.buildSystem = buildSystem
        self.launchCommand = launchCommand
        self.launchArguments = launchArguments
        self.healthCheckSummary = healthCheckSummary
    }
}

public struct ProjectLaunchStatus: Codable, Sendable, Equatable {
    public var profile: ProjectLaunchProfile
    public var isRunning: Bool
    public var message: String
    public var launchedAt: Date?

    public init(
        profile: ProjectLaunchProfile,
        isRunning: Bool,
        message: String,
        launchedAt: Date? = nil
    ) {
        self.profile = profile
        self.isRunning = isRunning
        self.message = message
        self.launchedAt = launchedAt
    }
}

public struct PreCommitInspectionReport: Codable, Sendable, Equatable {
    public var branch: String
    public var changedFiles: [String]
    public var humanDirtyFiles: [String]
    public var potentialSecretsDetected: [String]
    public var suggestedCommitMessage: String
    public var safeToCommit: Bool
    public var summary: String
}

public struct UnifiedOperationsCoordinator: Sendable {
    public init() {}

    public func discoverLaunchProfile(projectPath: String, buildSystem: BuildSystemKind) -> ProjectLaunchProfile {
        let fm = FileManager.default
        let bundleScript = URL(fileURLWithPath: projectPath).appendingPathComponent("scripts/bundle.sh").path
        if fm.isExecutableFile(atPath: bundleScript) {
            return ProjectLaunchProfile(
                id: "macos-bundle",
                projectPath: projectPath,
                buildSystem: buildSystem,
                launchCommand: "/bin/bash",
                launchArguments: [bundleScript, "--open"],
                healthCheckSummary: "Builds release app bundle, signs, and verifies launch"
            )
        }
        switch buildSystem {
        case .swiftPackage:
            return ProjectLaunchProfile(id: "swift-run", projectPath: projectPath, buildSystem: buildSystem, launchCommand: "/usr/bin/swift", launchArguments: ["run"], healthCheckSummary: "Builds and runs SwiftPM executable")
        case .node:
            return ProjectLaunchProfile(id: "npm-start", projectPath: projectPath, buildSystem: buildSystem, launchCommand: "/usr/bin/env", launchArguments: ["npm", "start"], healthCheckSummary: "Starts Node.js application")
        case .python:
            return ProjectLaunchProfile(id: "python-app", projectPath: projectPath, buildSystem: buildSystem, launchCommand: "/usr/bin/env", launchArguments: ["python3", "-m", "app"], healthCheckSummary: "Runs Python module entrypoint")
        case .rust:
            return ProjectLaunchProfile(id: "cargo-run", projectPath: projectPath, buildSystem: buildSystem, launchCommand: "/usr/bin/env", launchArguments: ["cargo", "run"], healthCheckSummary: "Builds and runs Cargo binary")
        default:
            return ProjectLaunchProfile(id: "generic-make", projectPath: projectPath, buildSystem: buildSystem, launchCommand: "/usr/bin/make", launchArguments: ["run"], healthCheckSummary: "Executes default Makefile run target")
        }
    }

    public func inspectPreCommit(
        projectPath: String,
        branch: String,
        dirtyFiles: [String]
    ) -> PreCommitInspectionReport {
        let filtered = dirtyFiles.filter { $0 != "HANDOFF.md" }.sorted()
        var secretHits: [String] = []
        for rel in filtered.prefix(30) {
            let full = URL(fileURLWithPath: projectPath).appendingPathComponent(rel)
            if let text = try? String(contentsOf: full, encoding: .utf8) {
                if text.contains("ghp_") || text.contains("sk-live-") || text.contains("AKIA") {
                    secretHits.append(rel)
                }
            }
        }
        let suggested: String = if filtered.isEmpty {
            "chore: workspace clean"
        } else if filtered.contains(where: { $0.contains("Tests/") }) {
            "feat: update implementation and test coverage (\(filtered.count) file(s))"
        } else {
            "chore: update \(filtered.prefix(2).map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: ", "))"
        }
        let safe = !filtered.isEmpty && secretHits.isEmpty
        let summary = secretHits.isEmpty
            ? "\(filtered.count) changed file(s) on `\(branch)` ready for review/commit."
            : "Blocked: potential secret pattern detected in \(secretHits.joined(separator: ", "))."
        return PreCommitInspectionReport(
            branch: branch,
            changedFiles: filtered,
            humanDirtyFiles: filtered,
            potentialSecretsDetected: secretHits,
            suggestedCommitMessage: suggested,
            safeToCommit: safe,
            summary: summary
        )
    }
}

// MARK: - Section 13 & 23: Performance Benchmarks & Product Maturity Programme

public struct PerformanceBenchmarkEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { metricName }
    public var metricName: String
    public var medianMS: Double
    public var p95MS: Double
    public var thresholdMS: Double
    public var passed: Bool
}

public struct ProductMaturityProgrammeReport: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var generatedAt: Date
    public var projectPath: String
    /// Weighted average across measured domains only, or `nil` when no domain was measured.
    public var measuredOverallProductQualityScore: Double?
    public var overallProductQualityScore: Double
    public var evidenceCoveragePercent: Double
    /// Measured M4+ feature percentage, or `nil` when no features were verified by a test run.
    public var measuredM4OrHigherPercent: Double?
    public var m4OrHigherPercent: Double
    public var domainAssessments: [ProductQualityDomainAssessment]
    public var features: [FeatureMaturityRecord]
    public var benchmarks: [PerformanceBenchmarkEntry]
    public var meetsTargetAcceptanceCriteria: Bool
    public var reportDirectoryPath: String

    public init(
        id: String,
        generatedAt: Date,
        projectPath: String,
        measuredOverallProductQualityScore: Double? = nil,
        overallProductQualityScore: Double,
        evidenceCoveragePercent: Double,
        measuredM4OrHigherPercent: Double? = nil,
        m4OrHigherPercent: Double,
        domainAssessments: [ProductQualityDomainAssessment],
        features: [FeatureMaturityRecord],
        benchmarks: [PerformanceBenchmarkEntry],
        meetsTargetAcceptanceCriteria: Bool,
        reportDirectoryPath: String
    ) {
        self.id = id
        self.generatedAt = generatedAt
        self.projectPath = projectPath
        self.measuredOverallProductQualityScore = measuredOverallProductQualityScore
        self.overallProductQualityScore = overallProductQualityScore
        self.evidenceCoveragePercent = evidenceCoveragePercent
        self.measuredM4OrHigherPercent = measuredM4OrHigherPercent
        self.m4OrHigherPercent = m4OrHigherPercent
        self.domainAssessments = domainAssessments
        self.features = features
        self.benchmarks = benchmarks
        self.meetsTargetAcceptanceCriteria = meetsTargetAcceptanceCriteria
        self.reportDirectoryPath = reportDirectoryPath
    }

    public var overallQualityStatusLabel: String {
        guard let measuredOverallProductQualityScore else { return "Not measured" }
        return String(format: "%.1f / 100", measuredOverallProductQualityScore)
    }

    public var featureMaturityStatusLabel: String {
        if features.isEmpty {
            return "Not measured"
        }
        guard let measuredM4OrHigherPercent else {
            return "Declared (not measured)"
        }
        return String(format: "%.1f%% M4+", measuredM4OrHigherPercent)
    }
}

public struct ProductMaturityEngine: Sendable {
    public init() {}

    public func runBenchmarks(storage: FleetStorage) -> [PerformanceBenchmarkEntry] {
        func measure(_ name: String, thresholdMS: Double, iterations: Int = 5, _ block: () -> Void) -> PerformanceBenchmarkEntry {
            let runCount = max(1, iterations)
            var samples: [Double] = []
            for _ in 0..<runCount {
                let t0 = DispatchTime.now().uptimeNanoseconds
                block()
                let t1 = DispatchTime.now().uptimeNanoseconds
                samples.append(Double(t1 - t0) / 1_000_000.0)
            }
            let sorted = samples.sorted()
            let medIndex = sorted.count / 2
            let p95Index = min(max(0, sorted.count - 1), Int(Double(sorted.count) * 0.95))
            let med = sorted.indices.contains(medIndex) ? sorted[medIndex] : 0.0
            let p95 = sorted.indices.contains(p95Index) ? sorted[p95Index] : 0.0
            return PerformanceBenchmarkEntry(metricName: name, medianMS: (med * 100).rounded() / 100, p95MS: (p95 * 100).rounded() / 100, thresholdMS: thresholdMS, passed: p95 <= thresholdMS)
        }

        let archEngine = PromptArchitectEngine()
        let b1 = measure("Prompt Gate Reconciliation (200 gates)", thresholdMS: 50.0) {
            let gates = (0..<200).map { PromptAcceptanceGate(id: "g-\($0)", title: "Gate \($0)", verificationCommand: "swift test") }
            _ = archEngine.reconcileAcceptanceGates(incoming: gates)
        }
        let b2 = measure("SQLite Read/Write Round-Trip", thresholdMS: 25.0) {
            try? storage.save(["bench": "ok"], namespace: "perf_bench", id: "probe")
            let _: [String: String]? = try? storage.load([String: String].self, namespace: "perf_bench", id: "probe")
        }
        let b3 = measure("Feature Maturity Registry Filter", thresholdMS: 10.0) {
            let reg = FeatureMaturityRegistry()
            _ = reg.filtered(minMaturity: .m4Validated)
        }
        return [b1, b2, b3]
    }

    public func evaluateProductMaturity(
        projectPath: String,
        storage: FleetStorage = FleetStorage.inMemoryOrFallback(),
        featureRegistry: FeatureMaturityRegistry = FeatureMaturityRegistry(),
        testProbe: BuildTestProbeResult? = nil
    ) -> ProductMaturityProgrammeReport {
        let resolvedIdentity = try? CanonicalProjectResolver.resolve(path: projectPath)
        let canonicalRepoPath = resolvedIdentity?.canonicalRepositoryPath ?? projectPath
        let isFleetSelf = (resolvedIdentity?.isFleetSelfRepository ?? false) || FeatureMaturityRegistry.isFleetRepository(at: canonicalRepoPath)

        if let testProbe, testProbe.kind == .test, testProbe.status == .passed {
            featureRegistry.recordVerifiedTestRun(
                forProjectPath: canonicalRepoPath,
                testProbe: testProbe,
                verifiedCommit: resolvedIdentity?.currentCommitSHA ?? "HEAD"
            )
        }

        let features = featureRegistry.features(forProjectPath: projectPath)
        let verifiedFeatures = features.filter { $0.lastVerifiedAt != nil }
        let measuredM4Ratio: Double? = {
            guard !features.isEmpty, !verifiedFeatures.isEmpty else { return nil }
            let qualified = verifiedFeatures.filter { $0.maturity >= .m4Validated }.count
            return (Double(qualified) / Double(features.count)) * 100.0
        }()
        let m4Ratio = measuredM4Ratio ?? 0.0

        // In-process FleetCore microbenchmarks measure Fleet's own engine only; never attribute them to other repos.
        let benchmarks: [PerformanceBenchmarkEntry] = isFleetSelf ? runBenchmarks(storage: storage) : []

        let repoName = resolvedIdentity?.displayName ?? URL(fileURLWithPath: projectPath).lastPathComponent
        let domains: [ProductQualityDomainAssessment] = ProductQualityDomainID.allCases.map { dom in
            evaluateDomain(
                dom,
                repoName: repoName,
                canonicalRepoPath: canonicalRepoPath,
                hasValidRepository: resolvedIdentity != nil,
                features: features,
                verifiedFeatures: verifiedFeatures,
                measuredM4Ratio: measuredM4Ratio,
                benchmarks: benchmarks
            )
        }

        let measuredDomains = domains.filter { $0.isVerified && $0.measuredScore != nil }
        let measuredWeightSum = measuredDomains.reduce(0) { $0 + $1.weightPercent }
        let measuredOverall: Double? = {
            guard measuredWeightSum > 0 else { return nil }
            let weightedPoints = measuredDomains.reduce(0.0) { acc, dom in
                acc + (dom.measuredScore ?? 0.0) * Double(dom.weightPercent)
            }
            return ((weightedPoints / Double(measuredWeightSum)) * 10.0).rounded() / 10.0
        }()

        // Evidence coverage is the exact weight-fraction of the 10-domain framework backed by real measurements (never rescaled).
        let totalEvidenceCoverage: Double = domains.reduce(0.0) { acc, dom in
            guard dom.isVerified, dom.measuredScore != nil else { return acc }
            return acc + (dom.evidenceCoveragePercent * Double(dom.weightPercent) / 100.0)
        }
        let roundedCoverage = (totalEvidenceCoverage * 10.0).rounded() / 10.0
        let roundedM4 = (m4Ratio * 10.0).rounded() / 10.0
        let allDomainsMeasured = measuredDomains.count == domains.count
        let meetsTargets: Bool = {
            guard allDomainsMeasured,
                  let overall = measuredOverall,
                  let verifiedM4 = measuredM4Ratio else {
                return false
            }
            return overall >= 85.0 && roundedCoverage >= 90.0 && verifiedM4 >= 90.0
        }()

        let reportDir = URL(fileURLWithPath: canonicalRepoPath).appendingPathComponent("reports/product-maturity/latest", isDirectory: true)
        let report = ProductMaturityProgrammeReport(
            id: "maturity-\(Int(Date().timeIntervalSince1970))",
            generatedAt: Date(),
            projectPath: projectPath,
            measuredOverallProductQualityScore: measuredOverall,
            overallProductQualityScore: measuredOverall ?? 0.0,
            evidenceCoveragePercent: roundedCoverage,
            measuredM4OrHigherPercent: measuredM4Ratio.map { ($0 * 10.0).rounded() / 10.0 },
            m4OrHigherPercent: roundedM4,
            domainAssessments: domains,
            features: features,
            benchmarks: benchmarks,
            meetsTargetAcceptanceCriteria: meetsTargets,
            reportDirectoryPath: reportDir.path
        )

        if resolvedIdentity != nil {
            try? FileManager.default.createDirectory(at: reportDir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(report) {
                try? data.write(to: reportDir.appendingPathComponent("product-maturity-report.json"), options: .atomic)
            }
            if let fData = try? encoder.encode(features) {
                try? fData.write(to: reportDir.appendingPathComponent("feature-maturity-registry.json"), options: .atomic)
            }
            if let bData = try? encoder.encode(benchmarks) {
                try? bData.write(to: reportDir.appendingPathComponent("performance-benchmarks.json"), options: .atomic)
            }
            let overallText = report.overallQualityStatusLabel
            let featureText = report.featureMaturityStatusLabel
            let md = """
            # Product Maturity & Quality Baseline (\(repoName))

            - **Overall Product Quality Score**: **\(overallText)** (\(measuredDomains.count)/\(domains.count) domains measured; Target ≥ 85.0)
            - **Evidence Coverage**: **\(report.evidenceCoveragePercent)%** (Target ≥ 90%)
            - **Core Features at M4+**: **\(featureText)** (Target ≥ 90%)
            - **Meets Release Targets**: **\(report.meetsTargetAcceptanceCriteria ? "YES" : "NO")**

            ## 10-Domain Scorecard
            \(domains.map { "- **\($0.domain.displayName)** (\($0.weightPercent)%): \($0.statusLabel) (Target \($0.targetScore)) — \($0.confidence)" }.joined(separator: "\n"))
            """
            try? Data(md.utf8).write(to: reportDir.appendingPathComponent("product-maturity-summary.md"), options: .atomic)
        }

        return report
    }

    private func evaluateDomain(
        _ domain: ProductQualityDomainID,
        repoName: String,
        canonicalRepoPath: String,
        hasValidRepository: Bool,
        features: [FeatureMaturityRecord],
        verifiedFeatures: [FeatureMaturityRecord],
        measuredM4Ratio: Double?,
        benchmarks: [PerformanceBenchmarkEntry]
    ) -> ProductQualityDomainAssessment {
        switch domain {
        case .performanceAndScalability:
            guard !benchmarks.isEmpty else {
                return notMeasuredDomain(
                    domain,
                    targetScore: 90,
                    reason: "Not measured: no project-specific performance benchmark suite ran for \(repoName).",
                    recommendedAction: "Run an automated performance benchmark suite for \(repoName)."
                )
            }
            let passedCount = benchmarks.filter(\.passed).count
            let score = ((Double(passedCount) / Double(benchmarks.count)) * 1000.0).rounded() / 10.0
            let failedNames = benchmarks.filter { !$0.passed }.map { "\($0.metricName) (p95 \($0.p95MS)ms > \($0.thresholdMS)ms)" }
            return ProductQualityDomainAssessment(
                domain: domain,
                weightPercent: domain.weightPercent,
                methodology: "Executed \(benchmarks.count) in-process microbenchmarks with DispatchTime nanosecond timers",
                acceptanceCriteria: ["All measured microbenchmarks within p95 latency threshold"],
                evidenceLinks: benchmarks.map { "\($0.metricName): median \($0.medianMS)ms, p95 \($0.p95MS)ms (threshold \($0.thresholdMS)ms)" },
                measuredScore: score,
                currentScore: score,
                targetScore: 90,
                historicalScores: [],
                evidenceCoveragePercent: 100.0,
                confidence: "Measured (\(passedCount)/\(benchmarks.count) in-process microbenchmarks passed)",
                knownDefects: failedNames,
                recommendedActions: failedNames.isEmpty ? [] : ["Optimize failing microbenchmarks to meet p95 threshold"],
                implementationAgent: "ProductMaturityEngine",
                verificationAgent: "DispatchTime microbenchmark probe",
                isVerified: true
            )

        case .featureMaturityAndCompleteness:
            guard !features.isEmpty else {
                return notMeasuredDomain(
                    domain,
                    targetScore: 90,
                    reason: "Not measured: no feature maturity records are registered for \(repoName).",
                    recommendedAction: "Register project-specific features and verify them with automated tests."
                )
            }
            guard let measuredM4Ratio, !verifiedFeatures.isEmpty else {
                return ProductQualityDomainAssessment(
                    domain: domain,
                    weightPercent: domain.weightPercent,
                    methodology: "Feature maturity registry check for \(repoName)",
                    acceptanceCriteria: ["≥90% registered features verified at M4+ by an executed test run"],
                    evidenceLinks: features.prefix(5).map(\.implementationLocation),
                    measuredScore: nil,
                    currentScore: 0.0,
                    targetScore: 90,
                    historicalScores: [],
                    evidenceCoveragePercent: 0.0,
                    confidence: "Declared (not measured)",
                    knownDefects: ["\(features.count) feature(s) are declared in the registry, but 0 have been verified by an executed test run."],
                    recommendedActions: ["Run the project test suite so feature maturity claims can be verified."],
                    implementationAgent: "FeatureMaturityRegistry",
                    verificationAgent: "Not measured",
                    isVerified: false,
                    stageStatus: .notMeasured
                )
            }
            let score = (measuredM4Ratio * 10.0).rounded() / 10.0
            let coverage = ((Double(verifiedFeatures.count) / Double(features.count)) * 1000.0).rounded() / 10.0
            let belowM4 = features.filter { $0.lastVerifiedAt == nil || $0.maturity < .m4Validated }
            return ProductQualityDomainAssessment(
                domain: domain,
                weightPercent: domain.weightPercent,
                methodology: "Verified M4+ ratio across \(features.count) registered feature(s)",
                acceptanceCriteria: ["≥90% registered features verified at M4+ by an executed test run"],
                evidenceLinks: verifiedFeatures.prefix(5).map(\.implementationLocation),
                measuredScore: score,
                currentScore: score,
                targetScore: 90,
                historicalScores: [],
                evidenceCoveragePercent: coverage,
                confidence: "Measured (\(verifiedFeatures.count)/\(features.count) feature(s) verified by test execution)",
                knownDefects: belowM4.map { "\($0.id) at \($0.maturity.code) (\($0.verificationClaimLabel))" },
                recommendedActions: belowM4.isEmpty ? [] : ["Verify remaining \(belowM4.count) feature(s) with passing automated tests"],
                implementationAgent: "FeatureMaturityRegistry",
                verificationAgent: "BuildTestProbeResult",
                isVerified: true
            )

        case .documentationAndReleaseEngineering:
            guard hasValidRepository else {
                return notMeasuredDomain(
                    domain,
                    targetScore: 90,
                    reason: "Not measured: repository path '\(canonicalRepoPath)' is not accessible.",
                    recommendedAction: "Provide an accessible repository root."
                )
            }
            let requiredDocs = ["README.md", "CHANGELOG.md", "SECURITY.md", "CONTRIBUTING.md"]
            let rootURL = URL(fileURLWithPath: canonicalRepoPath, isDirectory: true)
            let fm = FileManager.default
            var presentDocs: [String] = []
            var missingDocs: [String] = []
            for doc in requiredDocs {
                let fileURL = rootURL.appendingPathComponent(doc, isDirectory: false)
                if fm.fileExists(atPath: fileURL.path),
                   let attrs = try? fm.attributesOfItem(atPath: fileURL.path),
                   let size = attrs[.size] as? NSNumber,
                   size.intValue > 0 {
                    presentDocs.append(doc)
                } else {
                    missingDocs.append(doc)
                }
            }
            let score = ((Double(presentDocs.count) / Double(requiredDocs.count)) * 1000.0).rounded() / 10.0
            return ProductQualityDomainAssessment(
                domain: domain,
                weightPercent: domain.weightPercent,
                methodology: "Filesystem check of required documentation files (\(requiredDocs.joined(separator: ", ")))",
                acceptanceCriteria: ["Non-empty README.md, CHANGELOG.md, SECURITY.md, and CONTRIBUTING.md present at repository root"],
                evidenceLinks: presentDocs,
                measuredScore: score,
                currentScore: score,
                targetScore: 90,
                historicalScores: [],
                evidenceCoveragePercent: 100.0,
                confidence: "Measured (\(presentDocs.count)/\(requiredDocs.count) required documentation files present)",
                knownDefects: missingDocs.map { "Missing or empty \($0)" },
                recommendedActions: missingDocs.isEmpty ? [] : ["Add non-empty \(missingDocs.joined(separator: ", "))"],
                implementationAgent: "ProductMaturityEngine",
                verificationAgent: "FileManager",
                isVerified: true
            )

        case .systemArchitecture,
             .dataArchitectureAndIntegrity,
             .uxUiAndUsability,
             .reliabilityAndCrashResilience,
             .securityAndPrivacy,
             .orchestrationAndExecutionQuality,
             .learningAndAdaptability:
            return notMeasuredDomain(
                domain,
                targetScore: 90,
                reason: "Not measured: \(domain.displayName.lowercased()) was not checked by an executed verification probe in ProductMaturityEngine.",
                recommendedAction: "Run a full quality assessment pipeline with real build, test, and domain probes for \(repoName)."
            )
        }
    }

    private func notMeasuredDomain(
        _ domain: ProductQualityDomainID,
        targetScore: Double,
        reason: String,
        recommendedAction: String
    ) -> ProductQualityDomainAssessment {
        ProductQualityDomainAssessment(
            domain: domain,
            weightPercent: domain.weightPercent,
            methodology: "Not measured",
            acceptanceCriteria: [],
            evidenceLinks: [],
            measuredScore: nil,
            currentScore: 0.0,
            targetScore: targetScore,
            historicalScores: [],
            evidenceCoveragePercent: 0.0,
            confidence: "Not measured",
            knownDefects: [reason],
            recommendedActions: [recommendedAction],
            implementationAgent: "Not measured",
            verificationAgent: "Not measured",
            isVerified: false,
            stageStatus: .notMeasured
        )
    }
}
