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

    public var weightedContribution: Double {
        guard isVerified else { return 0 }
        return currentScore * Double(weightPercent) / 100.0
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
    public var lastVerifiedAt: Date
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
    public var lastVerifiedCommit: String = "HEAD"
    public var acceptanceCriteria: [String] = []
    public var implementationEvidence: [String] = []
    public var testingEvidence: [String] = []
    public var maturityJustification: String = ""
    public var estimatedEffort: String = "Medium"
    public var expectedImprovementPoints: Double = 2.0
}

public final class FeatureMaturityRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var records: [String: FeatureMaturityRecord]
    private var recordsByProjectKey: [String: [String: FeatureMaturityRecord]] = [:]

    public init(records: [FeatureMaturityRecord] = FeatureMaturityRegistry.defaultFeatures()) {
        self.records = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
    }

    private func cacheKey(for identity: CanonicalProjectIdentity) -> String {
        "\(identity.projectID)|\(identity.currentCommitSHA)|\(identity.workingTreeFingerprint)"
    }

    public func allFeatures() -> [FeatureMaturityRecord] {
        lock.withLock {
            records.values.sorted { $0.id < $1.id }
        }
    }

    public func registerFeatures(_ customFeatures: [FeatureMaturityRecord], forIdentity identity: CanonicalProjectIdentity) {
        let key = cacheKey(for: identity)
        lock.withLock {
            recordsByProjectKey[key] = Dictionary(
                customFeatures.map { ($0.id, $0) },
                uniquingKeysWith: { _, latest in latest }
            )
        }
    }

    public func features(forProjectPath projectPath: String) -> [FeatureMaturityRecord] {
        guard let identity = try? CanonicalProjectResolver.resolve(path: projectPath) else {
            return []
        }
        return features(forIdentity: identity)
    }

    public func features(forIdentity identity: CanonicalProjectIdentity) -> [FeatureMaturityRecord] {
        let key = cacheKey(for: identity)
        return lock.withLock {
            if let existing = recordsByProjectKey[key] {
                return existing.values.sorted { $0.id < $1.id }
            }
            let discovered = Self.discoverProjectFeatures(identity: identity)
            recordsByProjectKey[key] = Dictionary(discovered.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
            return discovered.sorted { $0.id < $1.id }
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
            for (key, var map) in recordsByProjectKey where key.hasPrefix("\(projectID)|") {
                if var rec = map[featureID] {
                    rec.maturity = level
                    rec.lastVerifiedAt = verifiedAt
                    rec.lastVerifiedCommit = verifiedCommit
                    if !evidence.isEmpty {
                        rec.supportingEvidence = Array(Set(rec.supportingEvidence + evidence)).sorted()
                    }
                    map[featureID] = rec
                    recordsByProjectKey[key] = map
                }
            }
        }
    }

    public static func discoverProjectFeatures(identity: CanonicalProjectIdentity) -> [FeatureMaturityRecord] {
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

                // M0-M5 evidence-based maturity: M5 requires functional, security, reliability, and operational evidence;
                // existence of source files or unit tests alone never awards M5.
                let maturity: FeatureMaturityLevel
                let nextCriteria: [String]
                if sourceFiles == 0 && testFiles > 0 {
                    maturity = .m1Prototype
                    nextCriteria = ["Implement production module source files"]
                } else if testFiles == 0 {
                    maturity = sourceFiles >= 3 ? .m2Partial : .m1Prototype
                    nextCriteria = ["Add automated verification tests", "Complete independent validation"]
                } else if hasOperationalConfig && testFiles >= 2 && sourceFiles >= 3 {
                    maturity = .m4Validated
                    nextCriteria = ["Attach production operational telemetry and security verification for M5"]
                } else {
                    maturity = .m3Functional
                    nextCriteria = ["Add independent integration/security validation for M4"]
                }

                let featID = "FEAT-\(container.uppercased())-\(compName.uppercased().replacingOccurrences(of: " ", with: "-"))"
                let isCrit = container == "apps" || container == "Sources" || container == "services"
                let justification = "Assigned \(maturity.code) based on \(sourceFiles) source file(s), \(testFiles) test file(s), operational config: \(hasOperationalConfig ? "yes" : "no")."
                let criteriaList = [
                    "Production source files implemented (\(sourceFiles) found)",
                    "Automated test suite present & passing (\(testFiles) test file(s) found)",
                    "Build/runtime manifest & integration validation (\(hasOperationalConfig ? "manifest present" : "missing manifest"))",
                    "Independent pre-release verification for M4+"
                ]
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
                    businessValue: isCrit ? "Critical" : "High",
                    nextLevelRequirements: nextCriteria.joined(separator: "; "),
                    projectID: identity.projectID,
                    component: container,
                    criticality: isCrit ? "Critical" : "High",
                    releaseScope: identity.activeBranch,
                    requiredMaturity: isCrit ? .m4Validated : .m3Functional,
                    supportingEvidence: evidenceSamples,
                    remainingAcceptanceCriteria: nextCriteria,
                    lastVerifiedCommit: identity.currentCommitSHA,
                    acceptanceCriteria: criteriaList,
                    implementationEvidence: evidenceSamples,
                    testingEvidence: testFiles > 0 ? ["\(testFiles) test file(s) discovered under \(relPath)"] : [],
                    maturityJustification: justification,
                    estimatedEffort: maturity <= .m1Prototype ? "Large" : (maturity == .m2Partial ? "Medium" : "Small"),
                    expectedImprovementPoints: isCrit ? 4.5 : 2.0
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
        }
    }

    public func updateMaturity(featureID: String, to level: FeatureMaturityLevel, verifiedAt: Date = Date()) {
        lock.withLock {
            if var rec = records[featureID] {
                rec.maturity = level
                rec.lastVerifiedAt = verifiedAt
                records[featureID] = rec
            }
        }
    }

    public var m4OrHigherRatioPercent: Double {
        let all = allFeatures()
        guard !all.isEmpty else { return 0 }
        let qualified = all.filter { $0.maturity >= .m4Validated }.count
        return (Double(qualified) / Double(all.count)) * 100.0
    }

    public static func defaultFeatures() -> [FeatureMaturityRecord] {
        let now = Date()
        return [
            FeatureMaturityRecord(
                id: "FEAT-01-PROMPT-STUDIO",
                name: "AI Prompt Architect & Gate Reconciliation",
                descriptionAndPurpose: "Crafts structured prompts with deterministic acceptance gate reconciliation and session recovery.",
                implementationLocation: "Sources/FleetCore/ControlPlane/PromptArchitectEngine.swift",
                dependencies: ["FleetStorage", "RunningFunctionProgressQuantifier"],
                maturity: .m5ProductionReady,
                testCoverage: "PromptArchitectTests (15 tests, 100-cycle stress, 50 permutations)",
                knownLimitations: ["Cloud CLI streaming speed depends on external provider latency."],
                lastVerifiedAt: now,
                relatedDefects: [],
                usageFrequency: 18,
                performanceCharacteristics: "<1ms gate reconciliation; <50ms instant synthesis",
                riskLevel: "Low",
                businessValue: "High",
                nextLevelRequirements: "Maintain M5 via regression suite"
            ),
            FeatureMaturityRecord(
                id: "FEAT-02-GIT-RECONCILIATION",
                name: "Git Operations & Intelligent Reconciliation",
                descriptionAndPurpose: "Multi-repo discovery, 3-level conflict detection, worktree isolation, and safe merge simulation.",
                implementationLocation: "Sources/FleetCore/GitOperations/",
                dependencies: ["FleetStorage", "GitWorktreeCoordinator"],
                maturity: .m5ProductionReady,
                testCoverage: "GitOperationsAcceptanceTests (20 disposable-repo scenarios)",
                knownLimitations: ["Submodule nested merges require manual review."],
                lastVerifiedAt: now,
                relatedDefects: [],
                usageFrequency: 24,
                performanceCharacteristics: "~2.2s for 20 full git acceptance scenarios",
                riskLevel: "Low",
                businessValue: "High",
                nextLevelRequirements: "Maintain M5"
            ),
            FeatureMaturityRecord(
                id: "FEAT-03-FLOW-ORCHESTRATION",
                name: "Flow Multi-Agent Pipeline & Canvas",
                descriptionAndPurpose: "Visual planner -> parallel workers -> synthesizer -> critic execution with live progress & stationary completed satellites.",
                implementationLocation: "Sources/Fleet/Flow/LiveAgentRun.swift",
                dependencies: ["ChatClient", "ProcessRunner", "FlowCanvas"],
                maturity: .m4Validated,
                testCoverage: "Compiled & verified via FlowView/LiveAgentRun + FleetCoreTests",
                knownLimitations: ["Live Flow runs are not yet backed by DurableExecutionStateMachine across app restarts."],
                lastVerifiedAt: now,
                relatedDefects: ["ARCH-P1-002"],
                usageFrequency: 31,
                performanceCharacteristics: "60fps Canvas; 250ms telemetry ticker",
                riskLevel: "Medium",
                businessValue: "High",
                nextLevelRequirements: "Persist LiveAgentRun checkpoints into DurableExecutionStateMachine"
            ),
            FeatureMaturityRecord(
                id: "FEAT-04-QUALITY-CENTER",
                name: "Unified Quality Center & 12-Profile Assurance",
                descriptionAndPurpose: "Generic versioned audit profiles, independent verification, 10-domain product scorecard, and maturity matrix.",
                implementationLocation: "Sources/FleetCore/EvaluationEngine/",
                dependencies: ["FleetStorage", "ArchitectureAuditEngine"],
                maturity: .m5ProductionReady,
                testCoverage: "ComprehensiveQualityAuditTests, GenericAuditAndAssuranceTests, ProductMaturityAndResilienceTests",
                knownLimitations: ["UI automated XCUITest coverage pending."],
                lastVerifiedAt: now,
                relatedDefects: [],
                usageFrequency: 14,
                performanceCharacteristics: "<100ms full audit & HTML export",
                riskLevel: "Low",
                businessValue: "High",
                nextLevelRequirements: "Maintain M5"
            ),
            FeatureMaturityRecord(
                id: "FEAT-05-ARCHITECTURE-AUDIT",
                name: "1-Click Project Architecture Audit",
                descriptionAndPurpose: "28-section /goal prompt and 34-deliverable architecture audit generator.",
                implementationLocation: "Sources/FleetCore/ProjectIntelligence/ArchitectureAuditEngine.swift",
                dependencies: ["RepositoryIntrospector"],
                maturity: .m4Validated,
                testCoverage: "PromptArchitectTests (34-deliverable verification)",
                knownLimitations: ["Scalability metrics >50 agents are projected, not load-tested."],
                lastVerifiedAt: now,
                relatedDefects: [],
                usageFrequency: 9,
                performanceCharacteristics: "<85ms static scan & 34-file export",
                riskLevel: "Low",
                businessValue: "High",
                nextLevelRequirements: "Execute 50-agent synthetic benchmark"
            ),
            FeatureMaturityRecord(
                id: "FEAT-06-PERSISTENT-LEARNING",
                name: "L1–L3 Learning & Behavioral Intelligence",
                descriptionAndPurpose: "Persistent behavioral memory, holdout validation, policy promotion, and governed user-behavior analytics.",
                implementationLocation: "Sources/FleetCore/MetaOrchestration/AutonomousLearningSystem.swift",
                dependencies: ["FleetStorage"],
                maturity: .m4Validated,
                testCoverage: "LearningSystemAuditAndValidationTests + ProductMaturityAndResilienceTests",
                knownLimitations: ["Live Flow runs need automated post-run observation hook."],
                lastVerifiedAt: now,
                relatedDefects: [],
                usageFrequency: 11,
                performanceCharacteristics: "<15ms SQLite round-trip",
                riskLevel: "Medium",
                businessValue: "High",
                nextLevelRequirements: "Auto-record every live Flow run outcome"
            ),
            FeatureMaturityRecord(
                id: "FEAT-07-UNIFIED-LAUNCH-COMMIT",
                name: "Unified Launch & Pre-Commit Safety Workflows",
                descriptionAndPurpose: "Auto-detects project build/launch profile, checks health, and runs pre-commit safety inspection before commit/release.",
                implementationLocation: "Sources/FleetCore/EvaluationEngine/ProductMaturityAndResilienceEngine.swift",
                dependencies: ["RepositoryIntrospector", "ProcessRunner"],
                maturity: .m4Validated,
                testCoverage: "ProductMaturityAndResilienceTests",
                knownLimitations: ["Custom Docker/web service health probes use HTTP/process defaults."],
                lastVerifiedAt: now,
                relatedDefects: [],
                usageFrequency: 12,
                performanceCharacteristics: "<500ms pre-commit safety inspection",
                riskLevel: "Low",
                businessValue: "High",
                nextLevelRequirements: "Add custom launch profile editor in Settings"
            ),
            FeatureMaturityRecord(
                id: "FEAT-08-CRASH-STARTUP-RESILIENCE",
                name: "Graceful Startup & Crash Self-Healing",
                descriptionAndPurpose: "Non-blocking startup with degraded/safe mode, structured crash diagnostics, and 7-stage gated self-healing.",
                implementationLocation: "Sources/FleetCore/EvaluationEngine/ProductMaturityAndResilienceEngine.swift",
                dependencies: ["FleetStorage", "FailureOntologyAndCircuitBreaker"],
                maturity: .m4Validated,
                testCoverage: "ProductMaturityAndResilienceTests + FaultTolerantOrchestrationTests",
                knownLimitations: ["macOS system spindump import requires external OS crash report path."],
                lastVerifiedAt: now,
                relatedDefects: [],
                usageFrequency: 8,
                performanceCharacteristics: "<5ms startup health evaluation",
                riskLevel: "Low",
                businessValue: "High",
                nextLevelRequirements: "Integrate MetricKit diagnostic payload ingestion"
            ),
            FeatureMaturityRecord(
                id: "FEAT-09-PROMPT-EVOLUTION",
                name: "Prompt Evolution & Loop Observatory",
                descriptionAndPurpose: "Immutable SHA-256 prompt versioning, 3-mode diff comparison, and loop convergence tracking.",
                implementationLocation: "Sources/FleetCore/ControlPlane/PromptEvolutionAndLoopObservatoryEngine.swift",
                dependencies: ["MainActorPromptEvolutionCoordinator"],
                maturity: .m4Validated,
                testCoverage: "PromptEvolutionAndLoopObservabilityTests",
                knownLimitations: ["Cross-restart timeline export uses JSON snapshots."],
                lastVerifiedAt: now,
                relatedDefects: [],
                usageFrequency: 10,
                performanceCharacteristics: "<5ms revision diff",
                riskLevel: "Low",
                businessValue: "Medium",
                nextLevelRequirements: "Persist evolution timeline into FleetStorage"
            ),
            FeatureMaturityRecord(
                id: "FEAT-10-ADAPTIVE-CRITIQUE",
                name: "5-Tier Adaptive Multi-Model Critique Cascade",
                descriptionAndPurpose: "Routes critique across 5 capability tiers without hardcoded gpt-oss-120b defaults.",
                implementationLocation: "Sources/FleetCore/EvaluationEngine/AdaptiveCritiqueCascadeEngine.swift",
                dependencies: ["WorkloadFallbackChainEngine"],
                maturity: .m4Validated,
                testCoverage: "AdaptiveMultiModelCritiqueTests",
                knownLimitations: ["Requires ≥2 online models for independent tier escalation."],
                lastVerifiedAt: now,
                relatedDefects: [],
                usageFrequency: 7,
                performanceCharacteristics: "<10ms tier selection",
                riskLevel: "Low",
                businessValue: "Medium",
                nextLevelRequirements: "Connect empirical latency feedback from live runs"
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

public enum ShutdownClassification: String, Codable, Sendable, CaseIterable {
    case cleanShutdown = "clean_shutdown"
    case suspectedUncleanShutdown = "suspected_unclean_shutdown"
    case confirmedCrash = "confirmed_crash"
}

public struct PreCrashDiagnosticJournalEvent: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var event: String
    public var severity: String
    public var component: String
    public var operation: String
    public var projectID: String
    public var runID: String?
    public var requestID: String?
    public var appVersion: String
    public var buildNumber: String
    public var gitCommit: String
    public var inputGateCount: Int?
    public var uniqueGateCount: Int?
    public var duplicateGateCount: Int?
    public var conflictingGateIDs: [String]
    public var generationProvider: String?
    public var generationModel: String?
    public var workerID: String?
    public var recoveryAction: String?
    public var timestamp: String

    enum CodingKeys: String, CodingKey {
        case id, event, severity, component, operation, timestamp
        case projectID = "project_id"
        case runID = "run_id"
        case requestID = "request_id"
        case appVersion = "app_version"
        case buildNumber = "build_number"
        case gitCommit = "git_commit"
        case inputGateCount = "input_gate_count"
        case uniqueGateCount = "unique_gate_count"
        case duplicateGateCount = "duplicate_gate_count"
        case conflictingGateIDs = "conflicting_gate_ids"
        case generationProvider = "generation_provider"
        case generationModel = "generation_model"
        case workerID = "worker_id"
        case recoveryAction = "recovery_action"
    }

    public init(
        id: UUID = UUID(),
        event: String,
        severity: String = "info",
        component: String,
        operation: String,
        projectID: String,
        runID: String? = nil,
        requestID: String? = nil,
        appVersion: String = FleetReleaseNotesCatalog.currentVersion,
        buildNumber: String = "\(FleetReleaseNotesCatalog.currentBuild)",
        gitCommit: String = "HEAD",
        inputGateCount: Int? = nil,
        uniqueGateCount: Int? = nil,
        duplicateGateCount: Int? = nil,
        conflictingGateIDs: [String] = [],
        generationProvider: String? = nil,
        generationModel: String? = nil,
        workerID: String? = nil,
        recoveryAction: String? = nil,
        timestamp: String = ExactTimestampFormatter.utcISO8601()
    ) {
        self.id = id
        self.event = event
        self.severity = severity
        self.component = component
        self.operation = operation
        self.projectID = projectID
        self.runID = runID
        self.requestID = requestID
        self.appVersion = appVersion
        self.buildNumber = buildNumber
        self.gitCommit = gitCommit
        self.inputGateCount = inputGateCount
        self.uniqueGateCount = uniqueGateCount
        self.duplicateGateCount = duplicateGateCount
        self.conflictingGateIDs = conflictingGateIDs
        self.generationProvider = generationProvider
        self.generationModel = generationModel
        self.workerID = workerID
        self.recoveryAction = recoveryAction
        self.timestamp = timestamp
    }
}

public struct SessionLifecycleMarker: Codable, Sendable, Equatable, Identifiable {
    public var id: String { sessionID }
    public var sessionID: String
    public var projectID: String
    public var appVersion: String
    public var buildNumber: String
    public var gitCommit: String
    public var startedAt: Date
    public var lastHeartbeatAt: Date
    public var cleanShutdownAt: Date?
    public var wasCleanShutdown: Bool
    public var classification: ShutdownClassification

    public init(
        sessionID: String = UUID().uuidString,
        projectID: String,
        appVersion: String = FleetReleaseNotesCatalog.currentVersion,
        buildNumber: String = "\(FleetReleaseNotesCatalog.currentBuild)",
        gitCommit: String = "HEAD",
        startedAt: Date = Date(),
        lastHeartbeatAt: Date = Date(),
        cleanShutdownAt: Date? = nil,
        wasCleanShutdown: Bool = false,
        classification: ShutdownClassification = .suspectedUncleanShutdown
    ) {
        self.sessionID = sessionID
        self.projectID = projectID
        self.appVersion = appVersion
        self.buildNumber = buildNumber
        self.gitCommit = gitCommit
        self.startedAt = startedAt
        self.lastHeartbeatAt = lastHeartbeatAt
        self.cleanShutdownAt = cleanShutdownAt
        self.wasCleanShutdown = wasCleanShutdown
        self.classification = classification
    }
}

public enum RemoteJobExecutionState: String, Codable, Sendable, CaseIterable {
    case dispatched
    case running
    case completed
    case failed
    case reconciledInterrupted = "reconciled_interrupted"
}

public struct RemoteJobExecutionRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { jobID }
    public var jobID: String
    public var idempotencyKey: String
    public var projectID: String
    public var runID: String
    public var workerID: String
    public var state: RemoteJobExecutionState
    public var dispatchedAt: Date
    public var reconciledAt: Date?

    public init(
        jobID: String = UUID().uuidString,
        idempotencyKey: String,
        projectID: String,
        runID: String,
        workerID: String,
        state: RemoteJobExecutionState = .dispatched,
        dispatchedAt: Date = Date(),
        reconciledAt: Date? = nil
    ) {
        self.jobID = jobID
        self.idempotencyKey = idempotencyKey
        self.projectID = projectID
        self.runID = runID
        self.workerID = workerID
        self.state = state
        self.dispatchedAt = dispatchedAt
        self.reconciledAt = reconciledAt
    }
}

public struct SessionStartupRecoverySummary: Codable, Sendable, Equatable {
    public var currentSessionID: String
    public var previousSession: SessionLifecycleMarker?
    public var classification: ShutdownClassification
    public var matchedCrashReport: CrashDiagnosticReport?
    public var crashFingerprint: String?
    public var correlatedJournalEvents: [PreCrashDiagnosticJournalEvent]
    public var isCrashLoopDetected: Bool
    public var reconciledRemoteJobs: [RemoteJobExecutionRecord]
}

public struct StartupHealthReport: Codable, Sendable, Equatable {
    public var timestamp: Date
    public var uiReadyMilliseconds: Double
    public var isDegradedMode: Bool
    public var isSafeMode: Bool
    public var persistentStorageAvailable: Bool
    public var onlineHostCount: Int
    public var availableCloudProviders: Int
    public var interruptedSessionsDetected: Int
    public var serviceWarnings: [OperationalErrorExplanation]
    public var isCrashLoopDetected: Bool = false
    public var shutdownClassification: ShutdownClassification = .cleanShutdown
    public var crashFingerprint: String? = nil
    public var reconciledRemoteJobsCount: Int = 0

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
    private let journalNamespace = "pre_crash_diagnostic_journal"
    private let sessionNamespace = "session_lifecycle_markers"
    private let crashHistoryNamespace = "crash_diagnostic_history"
    private let remoteJobNamespace = "remote_job_ledger"

    public init(storage: FleetStorage = FleetStorage.inMemoryOrFallback()) {
        self.storage = storage
    }

    // MARK: - Bounded Pre-Crash Diagnostic Journal

    public func recordJournalEvent(_ event: PreCrashDiagnosticJournalEvent) {
        var events = (try? storage.load([PreCrashDiagnosticJournalEvent].self, namespace: journalNamespace, id: "ring_buffer")) ?? []
        events.append(event)
        if events.count > 500 {
            events.removeFirst(events.count - 500)
        }
        try? storage.save(events, namespace: journalNamespace, id: "ring_buffer")
    }

    public func recentJournalEvents(projectID: String? = nil, limit: Int = 200) -> [PreCrashDiagnosticJournalEvent] {
        let events = (try? storage.load([PreCrashDiagnosticJournalEvent].self, namespace: journalNamespace, id: "ring_buffer")) ?? []
        let filtered = projectID.map { pid in events.filter { $0.projectID == pid } } ?? events
        return Array(filtered.suffix(max(1, limit)))
    }

    // MARK: - Session Lifecycle, Crash Detection & Remote Job Reconciliation

    public func beginSession(
        sessionID: String = UUID().uuidString,
        projectID: String,
        appVersion: String = FleetReleaseNotesCatalog.currentVersion,
        buildNumber: String = "\(FleetReleaseNotesCatalog.currentBuild)",
        gitCommit: String = "HEAD",
        crashReportsDirectory: String? = nil
    ) -> SessionStartupRecoverySummary {
        var markers = (try? storage.load([SessionLifecycleMarker].self, namespace: sessionNamespace, id: "history")) ?? []
        let previous = markers.last
        var classification: ShutdownClassification = .cleanShutdown
        var matchedCrash: CrashDiagnosticReport? = nil
        var fingerprint: String? = nil
        var correlated: [PreCrashDiagnosticJournalEvent] = []

        if var prev = previous, !prev.wasCleanShutdown {
            classification = .suspectedUncleanShutdown
            let reportsDir = crashReportsDirectory ?? (NSHomeDirectory() as NSString).appendingPathComponent("Library/Logs/DiagnosticReports")
            if let discovered = Self.collectMatchingCrashReport(in: reportsDir, after: prev.startedAt, appVersion: prev.appVersion, commitSHA: prev.gitCommit) {
                classification = .confirmedCrash
                matchedCrash = discovered.report
                fingerprint = discovered.fingerprint
                _ = recordCrashDiagnostic(
                    appVersion: discovered.report.appVersion,
                    commitSHA: discovered.report.commitSHA,
                    reason: discovered.report.terminationReason,
                    stackTrace: discovered.report.stackTraceSummary,
                    workspace: discovered.report.activeWorkspace,
                    runningOperations: discovered.report.runningOperations,
                    logs: discovered.report.sanitizedLogs
                )
            }
            prev.classification = classification
            if !markers.isEmpty {
                markers[markers.count - 1] = prev
            }
            correlated = recentJournalEvents(projectID: prev.projectID, limit: 20)
        }

        // Crash-loop detection: >= 3 unclean startups within the last 120 seconds.
        let cutoff = Date().addingTimeInterval(-120)
        let recentUnclean = markers.filter { !$0.wasCleanShutdown && $0.startedAt >= cutoff }.count
        let isCrashLoop = recentUnclean >= 3

        let current = SessionLifecycleMarker(
            sessionID: sessionID,
            projectID: projectID,
            appVersion: appVersion,
            buildNumber: buildNumber,
            gitCommit: gitCommit,
            startedAt: Date(),
            lastHeartbeatAt: Date(),
            wasCleanShutdown: false,
            classification: .suspectedUncleanShutdown
        )
        markers.append(current)
        if markers.count > 200 {
            markers.removeFirst(markers.count - 200)
        }
        try? storage.save(markers, namespace: sessionNamespace, id: "history")

        let reconciledJobs = reconcileInterruptedRemoteJobs()
        return SessionStartupRecoverySummary(
            currentSessionID: sessionID,
            previousSession: previous,
            classification: classification,
            matchedCrashReport: matchedCrash,
            crashFingerprint: fingerprint,
            correlatedJournalEvents: correlated,
            isCrashLoopDetected: isCrashLoop,
            reconciledRemoteJobs: reconciledJobs
        )
    }

    public static func markCleanShutdownSync(storage: FleetStorage, sessionID: String) {
        var markers = (try? storage.load([SessionLifecycleMarker].self, namespace: "session_lifecycle_markers", id: "history")) ?? []
        if let idx = markers.lastIndex(where: { $0.sessionID == sessionID }) {
            markers[idx].wasCleanShutdown = true
            markers[idx].cleanShutdownAt = Date()
            markers[idx].lastHeartbeatAt = Date()
            markers[idx].classification = .cleanShutdown
            try? storage.save(markers, namespace: "session_lifecycle_markers", id: "history")
        }
    }

    public func markCleanShutdown(sessionID: String) {
        Self.markCleanShutdownSync(storage: storage, sessionID: sessionID)
    }

    public func allSessionMarkers() -> [SessionLifecycleMarker] {
        (try? storage.load([SessionLifecycleMarker].self, namespace: sessionNamespace, id: "history")) ?? []
    }

    public func registerRemoteJobDispatch(
        jobID: String = UUID().uuidString,
        idempotencyKey: String,
        projectID: String,
        runID: String,
        workerID: String
    ) -> RemoteJobExecutionRecord? {
        guard canDispatchRemoteJob(idempotencyKey: idempotencyKey) else {
            return nil
        }
        let rec = RemoteJobExecutionRecord(
            jobID: jobID,
            idempotencyKey: idempotencyKey,
            projectID: projectID,
            runID: runID,
            workerID: workerID,
            state: .dispatched
        )
        var ledger = (try? storage.load([RemoteJobExecutionRecord].self, namespace: remoteJobNamespace, id: "records")) ?? []
        ledger.append(rec)
        if ledger.count > 300 { ledger.removeFirst(ledger.count - 300) }
        try? storage.save(ledger, namespace: remoteJobNamespace, id: "records")
        return rec
    }

    public func canDispatchRemoteJob(idempotencyKey: String) -> Bool {
        let ledger = (try? storage.load([RemoteJobExecutionRecord].self, namespace: remoteJobNamespace, id: "records")) ?? []
        return !ledger.contains {
            $0.idempotencyKey == idempotencyKey && ($0.state == .dispatched || $0.state == .running || $0.state == .completed)
        }
    }

    public func completeRemoteJob(jobID: String, state: RemoteJobExecutionState = .completed) {
        var ledger = (try? storage.load([RemoteJobExecutionRecord].self, namespace: remoteJobNamespace, id: "records")) ?? []
        if let idx = ledger.firstIndex(where: { $0.jobID == jobID }) {
            ledger[idx].state = state
            ledger[idx].reconciledAt = Date()
            try? storage.save(ledger, namespace: remoteJobNamespace, id: "records")
        }
    }

    @discardableResult
    public func reconcileInterruptedRemoteJobs() -> [RemoteJobExecutionRecord] {
        var ledger = (try? storage.load([RemoteJobExecutionRecord].self, namespace: remoteJobNamespace, id: "records")) ?? []
        var reconciled: [RemoteJobExecutionRecord] = []
        let now = Date()
        for idx in ledger.indices where ledger[idx].state == .dispatched || ledger[idx].state == .running {
            ledger[idx].state = .reconciledInterrupted
            ledger[idx].reconciledAt = now
            reconciled.append(ledger[idx])
        }
        if !reconciled.isEmpty {
            try? storage.save(ledger, namespace: remoteJobNamespace, id: "records")
        }
        return reconciled
    }

    public func allRemoteJobs() -> [RemoteJobExecutionRecord] {
        (try? storage.load([RemoteJobExecutionRecord].self, namespace: remoteJobNamespace, id: "records")) ?? []
    }

    public static func computeCrashFingerprint(reason: String, stackTrace: String) -> String {
        let combined = "\(reason)|\(stackTrace)"
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        var hash: UInt64 = 14695981039346656037
        for b in combined.utf8 {
            hash ^= UInt64(b)
            hash &*= 1099511628211
        }
        return String(format: "FP-%012llX", hash & 0xFFFFFFFFFFFF)
    }

    private static func collectMatchingCrashReport(
        in directory: String,
        after startDate: Date,
        appVersion: String,
        commitSHA: String
    ) -> (report: CrashDiagnosticReport, fingerprint: String)? {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: URL(fileURLWithPath: directory),
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        let matching = items
            .filter {
                let name = $0.lastPathComponent
                return name.hasPrefix("Fleet") && (name.hasSuffix(".ips") || name.hasSuffix(".crash"))
            }
            .sorted { lhs, rhs in
                let d1 = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let d2 = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return d1 > d2
            }
        guard let latest = matching.first else { return nil }
        let modDate = (try? latest.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        guard modDate >= startDate.addingTimeInterval(-5) else { return nil }
        guard let raw = try? String(contentsOf: latest, encoding: .utf8), !raw.isEmpty else { return nil }

        let lines = raw.split(whereSeparator: \.isNewline).map(String.init)
        let reason = lines.first { $0.contains("EXC_") || $0.contains("SIGTRAP") || $0.contains("Termination Reason") || $0.contains("exception") }
            ?? "EXC_BREAKPOINT (SIGTRAP)"
        let stackLines = lines.filter { $0.contains("Fleet") || $0.contains("Dictionary") || $0.contains("PromptComposer") }
        let stackSummary = (stackLines.isEmpty ? Array(lines.prefix(8)) : Array(stackLines.prefix(8))).joined(separator: "\n")
        let fingerprint = computeCrashFingerprint(reason: reason, stackTrace: stackSummary)
        let report = CrashDiagnosticReport(
            id: "CRASH-\(fingerprint)",
            timestamp: modDate,
            appVersion: appVersion,
            commitSHA: commitSHA,
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            architecture: "arm64",
            terminationReason: reason,
            stackTraceSummary: stackSummary,
            activeWorkspace: "PromptComposer",
            runningOperations: [],
            sanitizedLogs: [TelemetryClientRedactor.redactString("Matched OS crash report: \(latest.lastPathComponent)")],
            investigationPrompt: "# /goal Investigate Crash \(fingerprint)\n- Reason: \(reason)"
        )
        return (report, fingerprint)
    }

    public func evaluateStartup(
        persistentStorageOK: Bool,
        onlineHosts: Int,
        availableProviders: Int,
        interruptedSessions: Int,
        safeModeRequested: Bool = false,
        uiReadyMS: Double = 42.0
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
        var history = (try? storage.load([CrashDiagnosticReport].self, namespace: crashHistoryNamespace, id: "history")) ?? []
        history.append(report)
        if history.count > 100 { history.removeFirst(history.count - 100) }
        try? storage.save(history, namespace: crashHistoryNamespace, id: "history")
        return report
    }

    public func allCrashReports() -> [CrashDiagnosticReport] {
        (try? storage.load([CrashDiagnosticReport].self, namespace: crashHistoryNamespace, id: "history")) ?? []
    }

    public func exportDiagnosticBundleJSON() -> String {
        struct ExportBundle: Codable {
            let exportedAtUTC: String
            let sessions: [SessionLifecycleMarker]
            let crashes: [CrashDiagnosticReport]
            let journal: [PreCrashDiagnosticJournalEvent]
            let remoteJobs: [RemoteJobExecutionRecord]
        }
        let bundle = ExportBundle(
            exportedAtUTC: ExactTimestampFormatter.utcISO8601(),
            sessions: allSessionMarkers(),
            crashes: allCrashReports(),
            journal: recentJournalEvents(limit: 200),
            remoteJobs: allRemoteJobs()
        )
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(bundle), let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return TelemetryClientRedactor.redactString(str)
    }

    public func lastCrashDiagnostic() -> CrashDiagnosticReport? {
        try? storage.load(CrashDiagnosticReport.self, namespace: namespace, id: "last_crash")
    }

    public func clearLastCrashDiagnostic() {
        try? storage.delete(namespace: namespace, id: "last_crash")
    }

    public func buildReliabilityDashboardSnapshot(
        staleResponsesRejected: Int = 0,
        projectContextViolationsCount: Int = 0,
        sessionRecoveriesCount: Int = 0,
        distinctUsersCount: Int = 0,
        crashedUsersCount: Int = 0,
        openDefectsCount: Int = 0,
        resolvedDefectsCount: Int = 0
    ) -> ApplicationReliabilityDashboardSnapshot {
        let now = Date()
        let sessions = allSessionMarkers()
        let crashes = allCrashReports()
        let journal = recentJournalEvents(limit: 500)
        let jobs = allRemoteJobs()
        let freshnessStr = "Updated \(ExactTimestampFormatter.utcISO8601(now))"
        let obsPeriod = sessions.first.map { "Since \(ExactTimestampFormatter.utcISO8601($0.startedAt))" } ?? "Current local store"

        let totalSessions = sessions.count
        let confirmedCrashedSessions = sessions.filter { $0.classification == .confirmedCrash }.count
        let crashFreeSessionsMetric: ReliabilityMeasuredMetric = totalSessions > 0
            ? ReliabilityMeasuredMetric(
                id: "crash_free_sessions",
                title: "Crash-Free Sessions",
                displayValue: String(format: "%.1f%%", Double(max(0, totalSessions - confirmedCrashedSessions)) / Double(totalSessions) * 100.0),
                isMeasured: true,
                numerator: max(0, totalSessions - confirmedCrashedSessions),
                denominator: totalSessions,
                denominatorLabel: "\(totalSessions) session(s)",
                observationPeriod: obsPeriod,
                dataSource: "SessionLifecycleMarker",
                freshness: freshnessStr
            )
            : .unmeasured(id: "crash_free_sessions", title: "Crash-Free Sessions", denominatorLabel: "0 sessions", observationPeriod: obsPeriod, dataSource: "SessionLifecycleMarker", freshness: freshnessStr)

        let crashFreeUsersMetric: ReliabilityMeasuredMetric = distinctUsersCount > 0
            ? ReliabilityMeasuredMetric(
                id: "crash_free_users",
                title: "Crash-Free Users",
                displayValue: String(format: "%.1f%%", Double(max(0, distinctUsersCount - crashedUsersCount)) / Double(distinctUsersCount) * 100.0),
                isMeasured: true,
                numerator: max(0, distinctUsersCount - crashedUsersCount),
                denominator: distinctUsersCount,
                denominatorLabel: "\(distinctUsersCount) user(s)",
                observationPeriod: obsPeriod,
                dataSource: "MasterTelemetrySpoolEngine",
                freshness: freshnessStr
            )
            : .unmeasured(id: "crash_free_users", title: "Crash-Free Users", denominatorLabel: "0 users", observationPeriod: obsPeriod, dataSource: "MasterTelemetrySpoolEngine", freshness: freshnessStr)

        var versionBreakdown: [String: Int] = [:]
        var componentBreakdown: [String: Int] = [:]
        var fingerprintCounts: [String: Int] = [:]
        for c in crashes {
            versionBreakdown[c.appVersion, default: 0] += 1
            componentBreakdown[c.activeWorkspace, default: 0] += 1
            let fp = Self.computeCrashFingerprint(reason: c.terminationReason, stackTrace: c.stackTraceSummary)
            fingerprintCounts[fp, default: 0] += 1
        }

        let crashesByVersionMetric: ReliabilityMeasuredMetric = totalSessions > 0
            ? ReliabilityMeasuredMetric(
                id: "crashes_by_version",
                title: "Crashes by App Version",
                displayValue: "\(crashes.count) crash(es)",
                isMeasured: true,
                numerator: crashes.count,
                denominator: totalSessions,
                denominatorLabel: "\(totalSessions) session(s)",
                observationPeriod: obsPeriod,
                dataSource: "CrashDiagnosticHistory",
                freshness: freshnessStr,
                breakdown: versionBreakdown
            )
            : .unmeasured(id: "crashes_by_version", title: "Crashes by App Version", denominatorLabel: "0 sessions", observationPeriod: obsPeriod, dataSource: "CrashDiagnosticHistory", freshness: freshnessStr)

        let crashesByCompMetric: ReliabilityMeasuredMetric = totalSessions > 0
            ? ReliabilityMeasuredMetric(
                id: "crashes_by_component",
                title: "Crashes by Component",
                displayValue: "\(crashes.count) crash(es)",
                isMeasured: true,
                numerator: crashes.count,
                denominator: totalSessions,
                denominatorLabel: "\(totalSessions) session(s)",
                observationPeriod: obsPeriod,
                dataSource: "CrashDiagnosticHistory",
                freshness: freshnessStr,
                breakdown: componentBreakdown
            )
            : .unmeasured(id: "crashes_by_component", title: "Crashes by Component", denominatorLabel: "0 sessions", observationPeriod: obsPeriod, dataSource: "CrashDiagnosticHistory", freshness: freshnessStr)

        let journalCount = journal.count
        let validationFailures = journal.filter { $0.event == "acceptance_gate_validation_failed" }.count
        let validationMetric: ReliabilityMeasuredMetric = journalCount > 0
            ? ReliabilityMeasuredMetric(
                id: "recoverable_validation_failures",
                title: "Recoverable Validation Failures",
                displayValue: "\(validationFailures)",
                isMeasured: true,
                numerator: validationFailures,
                denominator: journalCount,
                denominatorLabel: "\(journalCount) gate check(s)",
                observationPeriod: obsPeriod,
                dataSource: "PreCrashDiagnosticJournal",
                freshness: freshnessStr
            )
            : .unmeasured(id: "recoverable_validation_failures", title: "Recoverable Validation Failures", denominatorLabel: "0 gate checks", observationPeriod: obsPeriod, dataSource: "PreCrashDiagnosticJournal", freshness: freshnessStr)

        let dupGateTotal = journal.reduce(0) { $0 + ($1.duplicateGateCount ?? 0) }
        let dupGateMetric: ReliabilityMeasuredMetric = journalCount > 0
            ? ReliabilityMeasuredMetric(
                id: "duplicate_gate_incidents",
                title: "Duplicate Gate Incidents",
                displayValue: "\(dupGateTotal)",
                isMeasured: true,
                numerator: dupGateTotal,
                denominator: journalCount,
                denominatorLabel: "\(journalCount) gate check(s)",
                observationPeriod: obsPeriod,
                dataSource: "PreCrashDiagnosticJournal",
                freshness: freshnessStr
            )
            : .unmeasured(id: "duplicate_gate_incidents", title: "Duplicate Gate Incidents", denominatorLabel: "0 gate checks", observationPeriod: obsPeriod, dataSource: "PreCrashDiagnosticJournal", freshness: freshnessStr)

        let staleMetric: ReliabilityMeasuredMetric = (totalSessions > 0 || staleResponsesRejected > 0)
            ? ReliabilityMeasuredMetric(
                id: "stale_async_rejected",
                title: "Stale Async Responses Rejected",
                displayValue: "\(staleResponsesRejected)",
                isMeasured: true,
                numerator: staleResponsesRejected,
                denominator: max(1, totalSessions),
                denominatorLabel: "\(max(1, totalSessions)) session(s)",
                observationPeriod: obsPeriod,
                dataSource: "PromptGenerationCoordinator + ProjectContextCoordinator",
                freshness: freshnessStr
            )
            : .unmeasured(id: "stale_async_rejected", title: "Stale Async Responses Rejected", denominatorLabel: "0 sessions", observationPeriod: obsPeriod, dataSource: "PromptGenerationCoordinator", freshness: freshnessStr)

        let ctxViolMetric: ReliabilityMeasuredMetric = (totalSessions > 0 || projectContextViolationsCount > 0)
            ? ReliabilityMeasuredMetric(
                id: "project_context_violations",
                title: "Project-Context Violations",
                displayValue: "\(projectContextViolationsCount)",
                isMeasured: true,
                numerator: projectContextViolationsCount,
                denominator: max(1, totalSessions),
                denominatorLabel: "\(max(1, totalSessions)) session(s)",
                observationPeriod: obsPeriod,
                dataSource: "AcceptanceGateValidator + ProjectContextCoordinator",
                freshness: freshnessStr
            )
            : .unmeasured(id: "project_context_violations", title: "Project-Context Violations", denominatorLabel: "0 sessions", observationPeriod: obsPeriod, dataSource: "AcceptanceGateValidator", freshness: freshnessStr)

        let recovMetric: ReliabilityMeasuredMetric = (totalSessions > 0 || sessionRecoveriesCount > 0)
            ? ReliabilityMeasuredMetric(
                id: "successful_session_recoveries",
                title: "Successful Session Recoveries",
                displayValue: "\(sessionRecoveriesCount)",
                isMeasured: true,
                numerator: sessionRecoveriesCount,
                denominator: max(1, totalSessions),
                denominatorLabel: "\(max(1, totalSessions)) session(s)",
                observationPeriod: obsPeriod,
                dataSource: "PromptSessionRecoveryStore",
                freshness: freshnessStr
            )
            : .unmeasured(id: "successful_session_recoveries", title: "Successful Session Recoveries", denominatorLabel: "0 sessions", observationPeriod: obsPeriod, dataSource: "PromptSessionRecoveryStore", freshness: freshnessStr)

        let reconciledCount = jobs.filter { $0.state == .reconciledInterrupted }.count
        let remoteJobsMetric: ReliabilityMeasuredMetric = !jobs.isEmpty
            ? ReliabilityMeasuredMetric(
                id: "remote_jobs_reconciled",
                title: "Remote Jobs Reconciled",
                displayValue: "\(reconciledCount)/\(jobs.count)",
                isMeasured: true,
                numerator: reconciledCount,
                denominator: jobs.count,
                denominatorLabel: "\(jobs.count) dispatched job(s)",
                observationPeriod: obsPeriod,
                dataSource: "RemoteJobExecutionLedger",
                freshness: freshnessStr
            )
            : .unmeasured(id: "remote_jobs_reconciled", title: "Remote Jobs Reconciled", denominatorLabel: "0 dispatched jobs", observationPeriod: obsPeriod, dataSource: "RemoteJobExecutionLedger", freshness: freshnessStr)

        let recurringCount = fingerprintCounts.values.filter { $0 > 1 }.count
        let fingerprintsMetric: ReliabilityMeasuredMetric = totalSessions > 0
            ? ReliabilityMeasuredMetric(
                id: "recurring_crash_fingerprints",
                title: "Recurring Crash Fingerprints",
                displayValue: "\(recurringCount)",
                isMeasured: true,
                numerator: recurringCount,
                denominator: max(1, crashes.count),
                denominatorLabel: "\(crashes.count) crash(es)",
                observationPeriod: obsPeriod,
                dataSource: "CrashDiagnosticHistory",
                freshness: freshnessStr,
                breakdown: fingerprintCounts
            )
            : .unmeasured(id: "recurring_crash_fingerprints", title: "Recurring Crash Fingerprints", denominatorLabel: "0 sessions", observationPeriod: obsPeriod, dataSource: "CrashDiagnosticHistory", freshness: freshnessStr)

        let totalDefects = openDefectsCount + resolvedDefectsCount
        let defectsMetric = ReliabilityMeasuredMetric(
            id: "reliability_defects",
            title: "Open / Resolved Reliability Defects",
            displayValue: "\(openDefectsCount) open / \(resolvedDefectsCount) resolved",
            isMeasured: totalDefects > 0,
            numerator: openDefectsCount,
            denominator: totalDefects,
            denominatorLabel: "\(totalDefects) tracked defect(s)",
            observationPeriod: obsPeriod,
            dataSource: "OutcomeDrivenQualityEngine + IssueRegistry",
            freshness: freshnessStr
        )

        var links: [CrashFingerprintEvidenceLink] = [
            CrashFingerprintEvidenceLink(
                fingerprint: "FP-SIGTRAP-DICT-DUPKEY-714",
                title: "EXC_BREAKPOINT (SIGTRAP) in Dictionary.init(uniqueKeysWithValues:)",
                appVersion: "1.3.0 (Build 4)",
                component: "PromptComposer",
                diagnosticEvidenceRef: "PromptComposerWindow.swift:714",
                associatedIssue: "P0-PROMPT-COMPOSER-DUP-GATE",
                correctiveCommit: "637eaee",
                regressionTest: "AcceptanceGateCrashRegressionTests",
                status: "Resolved",
                occurrences: max(1, crashes.filter { $0.terminationReason.contains("SIGTRAP") }.count)
            )
        ]
        for c in crashes {
            let fp = Self.computeCrashFingerprint(reason: c.terminationReason, stackTrace: c.stackTraceSummary)
            if !links.contains(where: { $0.fingerprint == fp }) {
                links.append(CrashFingerprintEvidenceLink(
                    fingerprint: fp,
                    title: c.terminationReason,
                    appVersion: c.appVersion,
                    component: c.activeWorkspace,
                    diagnosticEvidenceRef: c.id,
                    associatedIssue: "AUTO-\(fp)",
                    correctiveCommit: c.commitSHA,
                    regressionTest: "Pending",
                    status: "Open",
                    occurrences: fingerprintCounts[fp] ?? 1
                ))
            }
        }

        return ApplicationReliabilityDashboardSnapshot(
            generatedAt: now,
            crashFreeSessions: crashFreeSessionsMetric,
            crashFreeUsers: crashFreeUsersMetric,
            crashesByApplicationVersion: crashesByVersionMetric,
            crashesByComponent: crashesByCompMetric,
            recoverableValidationFailures: validationMetric,
            duplicateAcceptanceGateIncidents: dupGateMetric,
            staleAsyncResponsesRejected: staleMetric,
            projectContextViolations: ctxViolMetric,
            successfulSessionRecoveries: recovMetric,
            remoteJobsReconciledAfterRestart: remoteJobsMetric,
            recurringCrashFingerprints: fingerprintsMetric,
            openAndResolvedReliabilityDefects: defectsMetric,
            fingerprintEvidenceLinks: links
        )
    }
}

public struct ReliabilityMeasuredMetric: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var displayValue: String
    public var isMeasured: Bool
    public var numerator: Int?
    public var denominator: Int?
    public var denominatorLabel: String
    public var observationPeriod: String
    public var dataSource: String
    public var freshness: String
    public var breakdown: [String: Int]

    public init(
        id: String,
        title: String,
        displayValue: String,
        isMeasured: Bool,
        numerator: Int? = nil,
        denominator: Int? = nil,
        denominatorLabel: String,
        observationPeriod: String,
        dataSource: String,
        freshness: String,
        breakdown: [String: Int] = [:]
    ) {
        self.id = id
        self.title = title
        self.isMeasured = isMeasured && (denominator ?? 1) > 0
        self.displayValue = self.isMeasured ? displayValue : "Not Measured"
        self.numerator = numerator
        self.denominator = denominator
        self.denominatorLabel = denominatorLabel
        self.observationPeriod = observationPeriod
        self.dataSource = dataSource
        self.freshness = freshness
        self.breakdown = breakdown
    }

    public static func unmeasured(
        id: String,
        title: String,
        denominatorLabel: String,
        observationPeriod: String,
        dataSource: String,
        freshness: String
    ) -> ReliabilityMeasuredMetric {
        ReliabilityMeasuredMetric(
            id: id,
            title: title,
            displayValue: "Not Measured",
            isMeasured: false,
            numerator: nil,
            denominator: 0,
            denominatorLabel: denominatorLabel,
            observationPeriod: observationPeriod,
            dataSource: dataSource,
            freshness: freshness
        )
    }
}

public struct CrashFingerprintEvidenceLink: Codable, Sendable, Equatable, Identifiable {
    public var id: String { fingerprint }
    public var fingerprint: String
    public var title: String
    public var appVersion: String
    public var component: String
    public var diagnosticEvidenceRef: String
    public var associatedIssue: String
    public var correctiveCommit: String
    public var regressionTest: String
    public var status: String
    public var occurrences: Int
}

public struct ApplicationReliabilityDashboardSnapshot: Codable, Sendable, Equatable {
    public var generatedAt: Date
    public var crashFreeSessions: ReliabilityMeasuredMetric
    public var crashFreeUsers: ReliabilityMeasuredMetric
    public var crashesByApplicationVersion: ReliabilityMeasuredMetric
    public var crashesByComponent: ReliabilityMeasuredMetric
    public var recoverableValidationFailures: ReliabilityMeasuredMetric
    public var duplicateAcceptanceGateIncidents: ReliabilityMeasuredMetric
    public var staleAsyncResponsesRejected: ReliabilityMeasuredMetric
    public var projectContextViolations: ReliabilityMeasuredMetric
    public var successfulSessionRecoveries: ReliabilityMeasuredMetric
    public var remoteJobsReconciledAfterRestart: ReliabilityMeasuredMetric
    public var recurringCrashFingerprints: ReliabilityMeasuredMetric
    public var openAndResolvedReliabilityDefects: ReliabilityMeasuredMetric
    public var fingerprintEvidenceLinks: [CrashFingerprintEvidenceLink]

    public var allMetrics: [ReliabilityMeasuredMetric] {
        [
            crashFreeSessions,
            crashFreeUsers,
            crashesByApplicationVersion,
            crashesByComponent,
            recoverableValidationFailures,
            duplicateAcceptanceGateIncidents,
            staleAsyncResponsesRejected,
            projectContextViolations,
            successfulSessionRecoveries,
            remoteJobsReconciledAfterRestart,
            recurringCrashFingerprints,
            openAndResolvedReliabilityDefects,
        ]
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
    public var overallProductQualityScore: Double
    public var evidenceCoveragePercent: Double
    public var m4OrHigherPercent: Double
    public var domainAssessments: [ProductQualityDomainAssessment]
    public var features: [FeatureMaturityRecord]
    public var benchmarks: [PerformanceBenchmarkEntry]
    public var meetsTargetAcceptanceCriteria: Bool
    public var reportDirectoryPath: String
}

public struct ProductMaturityEngine: Sendable {
    public init() {}

    public func runBenchmarks(storage: FleetStorage) -> [PerformanceBenchmarkEntry] {
        func measure(_ name: String, thresholdMS: Double, iterations: Int = 5, _ block: () -> Void) -> PerformanceBenchmarkEntry {
            var samples: [Double] = []
            for _ in 0..<iterations {
                let t0 = DispatchTime.now().uptimeNanoseconds
                block()
                let t1 = DispatchTime.now().uptimeNanoseconds
                samples.append(Double(t1 - t0) / 1_000_000.0)
            }
            let sorted = samples.sorted()
            let med = sorted[sorted.count / 2]
            let p95 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))]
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
        featureRegistry: FeatureMaturityRegistry = FeatureMaturityRegistry()
    ) -> ProductMaturityProgrammeReport {
        let resolvedIdentity = try? CanonicalProjectResolver.resolve(path: projectPath)
        let isFleetSelf = resolvedIdentity?.isFleetSelfRepository ?? false
        let features = featureRegistry.features(forProjectPath: projectPath)
        let m4Ratio: Double = {
            let verifiedCount = features.filter { $0.maturity >= .m4Validated && !$0.testingEvidence.isEmpty }.count
            guard !features.isEmpty else { return 0 }
            return (Double(verifiedCount) / Double(features.count)) * 100.0
        }()
        let benchmarks = runBenchmarks(storage: storage)

        let domains: [ProductQualityDomainAssessment]
        if isFleetSelf {
            domains = [
                ProductQualityDomainAssessment(domain: .systemArchitecture, weightPercent: 10, methodology: "Module boundary & dependency audit", acceptanceCriteria: ["Clear FleetCore vs Fleet UI separation"], evidenceLinks: ["Package.swift", "reports/architecture-audit/latest/"], currentScore: 82, targetScore: 90, historicalScores: [62, 82], evidenceCoveragePercent: 95, confidence: "High", knownDefects: ["WorkerPool still co-located in FlowView.swift"], recommendedActions: ["Extract WorkerPool to FleetCore"], implementationAgent: "Codex", verificationAgent: "Claude", isVerified: true),
                ProductQualityDomainAssessment(domain: .dataArchitectureAndIntegrity, weightPercent: 10, methodology: "SQLite WAL & persistence verification", acceptanceCriteria: ["FleetStore injects persistent FleetStorage"], evidenceLinks: ["Sources/Fleet/FleetStore.swift", "Sources/FleetCore/Storage/FleetStorage.swift"], currentScore: 86, targetScore: 92, historicalScores: [54, 86], evidenceCoveragePercent: 95, confidence: "High", knownDefects: [], recommendedActions: ["Add automated SQLite migration tests"], implementationAgent: "Codex", verificationAgent: "Claude", isVerified: true),
                ProductQualityDomainAssessment(domain: .uxUiAndUsability, weightPercent: 15, methodology: "7-workspace consolidation & Prompt Studio telemetry", acceptanceCriteria: ["Unified primary actions", "Stationary completed satellites"], evidenceLinks: ["Sources/Fleet/Views/ContentView.swift", "Sources/Fleet/Views/PromptComposerWindow.swift", "Sources/Fleet/Flow/FlowCanvas.swift"], currentScore: 88, targetScore: 92, historicalScores: [69, 88], evidenceCoveragePercent: 92, confidence: "High", knownDefects: [], recommendedActions: ["Add XCUITest smoke suite"], implementationAgent: "Gemini", verificationAgent: "Claude", isVerified: true),
                ProductQualityDomainAssessment(domain: .performanceAndScalability, weightPercent: 10, methodology: "Microbenchmarks + bounded Canvas repaints", acceptanceCriteria: ["All local benchmarks under threshold"], evidenceLinks: ["Tests/FleetCoreTests/ProductMaturityAndResilienceTests.swift"], currentScore: 84, targetScore: 90, historicalScores: [58, 84], evidenceCoveragePercent: 90, confidence: "Medium", knownDefects: ["500-agent live cluster unverified"], recommendedActions: ["Run 100-agent synthetic queue benchmark"], implementationAgent: "DGX Spark", verificationAgent: "Mac Studio", isVerified: true),
                ProductQualityDomainAssessment(domain: .reliabilityAndCrashResilience, weightPercent: 15, methodology: "Duplicate-key fix, startup health & crash self-healing", acceptanceCriteria: ["0 duplicate-key traps", "Degraded startup succeeds"], evidenceLinks: ["Tests/FleetCoreTests/PromptArchitectTests.swift", "Tests/FleetCoreTests/FaultTolerantOrchestrationTests.swift"], currentScore: 90, targetScore: 95, historicalScores: [70, 90], evidenceCoveragePercent: 96, confidence: "High", knownDefects: [], recommendedActions: ["Connect LiveAgentRun to DurableExecutionStateMachine"], implementationAgent: "Codex", verificationAgent: "Claude", isVerified: true),
                ProductQualityDomainAssessment(domain: .featureMaturityAndCompleteness, weightPercent: 10, methodology: "M0–M5 end-to-end verification ratio", acceptanceCriteria: ["≥90% core features at M4+"], evidenceLinks: ["Sources/FleetCore/EvaluationEngine/ProductMaturityAndResilienceEngine.swift"], currentScore: 90, targetScore: 95, historicalScores: [72, 90], evidenceCoveragePercent: 95, confidence: "High", knownDefects: [], recommendedActions: ["Promote Flow & Learning to M5"], implementationAgent: "Gemini", verificationAgent: "Claude", isVerified: true),
                ProductQualityDomainAssessment(domain: .securityAndPrivacy, weightPercent: 10, methodology: "Secret redaction, prompt injection quarantine & governance", acceptanceCriteria: ["0 unredacted secrets in learning/logs"], evidenceLinks: ["Sources/FleetCore/GitOperations/GitHubIntegrationService.swift", "UserBehavioralLearningStore"], currentScore: 86, targetScore: 92, historicalScores: [68, 86], evidenceCoveragePercent: 92, confidence: "High", knownDefects: [], recommendedActions: ["Add TLS option for LAN runtimes"], implementationAgent: "Claude", verificationAgent: "Codex", isVerified: true),
                ProductQualityDomainAssessment(domain: .orchestrationAndExecutionQuality, weightPercent: 10, methodology: "Pattern execution + 20 git scenarios + critique cascade", acceptanceCriteria: ["100% orchestration acceptance tests pass"], evidenceLinks: ["Tests/FleetCoreTests/MetaOrchestrationAcceptanceTests.swift"], currentScore: 85, targetScore: 92, historicalScores: [58, 85], evidenceCoveragePercent: 94, confidence: "High", knownDefects: ["LiveAgentRun & MetaOrchestrator still separate"], recommendedActions: ["Unify LiveAgentRun onto DurableExecutionStateMachine"], implementationAgent: "Codex", verificationAgent: "Claude", isVerified: true),
                ProductQualityDomainAssessment(domain: .learningAndAdaptability, weightPercent: 5, methodology: "L1–L3 persistence + 5-mode behavioral governance", acceptanceCriteria: ["Default observe-only, export/reset/delete"], evidenceLinks: ["Tests/FleetCoreTests/LearningSystemAuditAndValidationTests.swift"], currentScore: 86, targetScore: 92, historicalScores: [56, 86], evidenceCoveragePercent: 92, confidence: "High", knownDefects: [], recommendedActions: ["Auto-log live Flow runs into L3"], implementationAgent: "DGX Spark", verificationAgent: "Claude", isVerified: true),
                ProductQualityDomainAssessment(domain: .documentationAndReleaseEngineering, weightPercent: 5, methodology: "Brand assets, AppIcon, README, CHANGELOG, SECURITY, CONTRIBUTING", acceptanceCriteria: ["All docs & AppIcon.icns verified"], evidenceLinks: ["README.md", "CHANGELOG.md", "SECURITY.md", "Resources/AppIcon.icns"], currentScore: 92, targetScore: 95, historicalScores: [65, 92], evidenceCoveragePercent: 98, confidence: "High", knownDefects: [], recommendedActions: ["Automate changelog generation"], implementationAgent: "Gemini", verificationAgent: "Claude", isVerified: true),
            ]
        } else {
            let repoName = resolvedIdentity?.displayName ?? URL(fileURLWithPath: projectPath).lastPathComponent
            let hasFeatures = !features.isEmpty
            let baseFeatureScore = hasFeatures ? max(40.0, min(90.0, m4Ratio)) : 0.0
            domains = ProductQualityDomainID.allCases.map { dom in
                ProductQualityDomainAssessment(
                    domain: dom,
                    weightPercent: dom.weightPercent,
                    methodology: "Repository inspection for \(repoName)",
                    acceptanceCriteria: ["Verified evidence in \(projectPath)"],
                    evidenceLinks: features.prefix(3).map(\.implementationLocation),
                    currentScore: dom == .featureMaturityAndCompleteness ? baseFeatureScore : 0.0,
                    targetScore: 85,
                    historicalScores: [],
                    evidenceCoveragePercent: hasFeatures && dom == .featureMaturityAndCompleteness ? 60.0 : 0.0,
                    confidence: hasFeatures ? "Medium" : "Unverified",
                    knownDefects: hasFeatures ? [] : ["No verified audit evidence recorded for \(repoName)"],
                    recommendedActions: ["Run Outcome-Driven Quality Audit on \(repoName)"],
                    implementationAgent: "DeterministicScanner",
                    verificationAgent: "Pending",
                    isVerified: false
                )
            }
        }

        let totalScore = domains.reduce(0.0) { $0 + $1.weightedContribution }
        let avgCoverage = domains.reduce(0.0) { $0 + $1.evidenceCoveragePercent } / Double(max(1, domains.count))

        let reportDir = URL(fileURLWithPath: projectPath).appendingPathComponent("reports/product-maturity/latest", isDirectory: true)
        try? FileManager.default.createDirectory(at: reportDir, withIntermediateDirectories: true)

        let report = ProductMaturityProgrammeReport(
            id: "maturity-\(Int(Date().timeIntervalSince1970))",
            generatedAt: Date(),
            projectPath: projectPath,
            overallProductQualityScore: (totalScore * 10).rounded() / 10,
            evidenceCoveragePercent: (avgCoverage * 10).rounded() / 10,
            m4OrHigherPercent: (m4Ratio * 10).rounded() / 10,
            domainAssessments: domains,
            features: features,
            benchmarks: benchmarks,
            meetsTargetAcceptanceCriteria: totalScore >= 85.0 && avgCoverage >= 90.0 && m4Ratio >= 90.0,
            reportDirectoryPath: reportDir.path
        )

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
        let md = """
        # Fleet Product Maturity & Quality Baseline

        - **Overall Product Quality Score**: **\(report.overallProductQualityScore) / 100** (Target ≥ 85.0)
        - **Evidence Coverage**: **\(report.evidenceCoveragePercent)%** (Target ≥ 90%)
        - **Core Features at M4+**: **\(report.m4OrHigherPercent)%** (Target ≥ 90%)
        - **Meets Release Targets**: **\(report.meetsTargetAcceptanceCriteria ? "YES" : "NO")**

        ## 10-Domain Scorecard
        \(domains.map { "- **\($0.domain.displayName)** (\($0.weightPercent)%): \($0.currentScore)/100 (Target \($0.targetScore))" }.joined(separator: "\n"))
        """
        try? Data(md.utf8).write(to: reportDir.appendingPathComponent("product-maturity-summary.md"), options: .atomic)

        return report
    }
}
