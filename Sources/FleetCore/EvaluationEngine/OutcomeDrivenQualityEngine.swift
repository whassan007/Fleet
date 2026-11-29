import CryptoKit
import Foundation

// MARK: - 1. Quality Dimensions (15 Generic Configurable Dimensions, 100% Default Weight)

public enum QualityDimensionID: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case functionalCorrectness = "functional_correctness"
    case security = "security"
    case systemArchitecture = "system_architecture"
    case reliabilityAndResilience = "reliability_and_resilience"
    case dataArchitectureAndIntegrity = "data_architecture_and_integrity"
    case testingAndVerification = "testing_and_verification"
    case codeQualityAndMaintainability = "code_quality_and_maintainability"
    case performanceAndScalability = "performance_and_scalability"
    case privacyAndDataGovernance = "privacy_and_data_governance"
    case uxUiAndAccessibility = "ux_ui_and_accessibility"
    case featureMaturity = "feature_maturity"
    case operationalReadiness = "operational_readiness"
    case resourceAndCostEfficiency = "resource_and_cost_efficiency"
    case documentationAndDeveloperExperience = "documentation_and_developer_experience"
    case compatibilityAndPortability = "compatibility_and_portability"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .functionalCorrectness: "Functional Correctness"
        case .security: "Security"
        case .systemArchitecture: "System Architecture"
        case .reliabilityAndResilience: "Reliability & Resilience"
        case .dataArchitectureAndIntegrity: "Data Architecture & Integrity"
        case .testingAndVerification: "Testing & Verification"
        case .codeQualityAndMaintainability: "Code Quality & Maintainability"
        case .performanceAndScalability: "Performance & Scalability"
        case .privacyAndDataGovernance: "Privacy & Data Governance"
        case .uxUiAndAccessibility: "UX/UI & Accessibility"
        case .featureMaturity: "Feature Maturity"
        case .operationalReadiness: "Operational Readiness"
        case .resourceAndCostEfficiency: "Resource & Cost Efficiency"
        case .documentationAndDeveloperExperience: "Documentation & Developer Experience"
        case .compatibilityAndPortability: "Compatibility & Portability"
        }
    }

    public var shortName: String {
        switch self {
        case .functionalCorrectness: "Functional Correctness"
        case .security: "Security"
        case .systemArchitecture: "System Architecture"
        case .reliabilityAndResilience: "Reliability"
        case .dataArchitectureAndIntegrity: "Data Integrity"
        case .testingAndVerification: "Testing"
        case .codeQualityAndMaintainability: "Code Quality"
        case .performanceAndScalability: "Performance"
        case .privacyAndDataGovernance: "Privacy"
        case .uxUiAndAccessibility: "UX/UI"
        case .featureMaturity: "Feature Maturity"
        case .operationalReadiness: "Ops Readiness"
        case .resourceAndCostEfficiency: "Cost Efficiency"
        case .documentationAndDeveloperExperience: "Documentation"
        case .compatibilityAndPortability: "Compatibility"
        }
    }

    public var defaultWeightPercent: Int {
        switch self {
        case .functionalCorrectness: 15
        case .security: 12
        case .systemArchitecture: 10
        case .reliabilityAndResilience: 10
        case .dataArchitectureAndIntegrity: 8
        case .testingAndVerification: 8
        case .codeQualityAndMaintainability: 7
        case .performanceAndScalability: 6
        case .privacyAndDataGovernance: 5
        case .uxUiAndAccessibility: 5
        case .featureMaturity: 4
        case .operationalReadiness: 4
        case .resourceAndCostEfficiency: 2
        case .documentationAndDeveloperExperience: 2
        case .compatibilityAndPortability: 2
        }
    }

    public var defaultTargetScore: Double {
        switch self {
        case .security, .privacyAndDataGovernance: 95.0
        case .functionalCorrectness, .reliabilityAndResilience, .dataArchitectureAndIntegrity: 90.0
        default: 85.0
        }
    }
}

public struct CustomQualityDimension: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var description: String
    public var weightPercent: Int
    public var targetScore: Double

    public init(id: String, name: String, description: String, weightPercent: Int, targetScore: Double = 85.0) {
        self.id = id
        self.name = name
        self.description = description
        self.weightPercent = weightPercent
        self.targetScore = targetScore
    }
}

public struct NonApplicableDimensionJustification: Codable, Sendable, Equatable, Identifiable {
    public var id: String { dimensionID }
    public var dimensionID: String
    public var justification: String
    public var approvedBy: String
    public var recordedAt: Date
}

public enum DimensionSemanticStatus: String, Codable, Sendable, Equatable {
    case targetAchieved = "Target Achieved"
    case belowTarget = "Below Target"
    case criticalFailureOrRegression = "Critical Failure / Regression"
    case insufficientEvidence = "Insufficient Evidence"
    case executing = "Executing"
    case notApplicable = "Not Applicable"
}

// MARK: - 2. Independent Execution Modes & Scopes

public enum QualityExecutionMode: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case auditOnly = "Audit Only"
    case auditAndRecommend = "Audit & Recommend"
    case auditRemediateAndVerify = "Audit, Remediate & Verify"
    case targetedRemediation = "Targeted Remediation"
    case continuousQualityImprovement = "Continuous Quality Improvement"
    case regressionVerification = "Regression Verification"
    case preReleaseVerification = "Pre-Release Verification"

    public var id: String { rawValue }
}

public enum QualityExecutionScopeKind: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case entireRepository = "Entire repository"
    case currentBranch = "Current branch"
    case changesSinceBaseline = "Changes since baseline"
    case selectedDirectories = "Selected directories"
    case selectedComponents = "Selected components"
    case selectedFeatures = "Selected features"
    case selectedFindings = "Selected findings"
    case selectedRelease = "Selected release"

    public var id: String { rawValue }
}

public struct QualityExecutionScope: Codable, Sendable, Equatable {
    public var kind: QualityExecutionScopeKind
    public var targetPathsOrIDs: [String]
    public var baselineCommitSHA: String?
    public var releaseTag: String?

    public init(
        kind: QualityExecutionScopeKind = .entireRepository,
        targetPathsOrIDs: [String] = [],
        baselineCommitSHA: String? = nil,
        releaseTag: String? = nil
    ) {
        self.kind = kind
        self.targetPathsOrIDs = targetPathsOrIDs
        self.baselineCommitSHA = baselineCommitSHA
        self.releaseTag = releaseTag
    }

    public var summaryLabel: String {
        if targetPathsOrIDs.isEmpty {
            return kind.rawValue
        }
        return "\(kind.rawValue): \(targetPathsOrIDs.prefix(2).joined(separator: ", "))"
    }
}

// MARK: - 3. Evidence-Based Scoring & Integrity Guard

public enum CriterionVerificationStatus: String, Codable, Sendable, CaseIterable, Equatable {
    case verifiedPass = "Verified Pass"
    case verifiedFailure = "Verified Failure"
    case partiallyVerified = "Partially Verified"
    case unverified = "Unverified"
    case notApplicable = "Not Applicable"

    public var verifiedFraction: Double {
        switch self {
        case .verifiedPass: 1.0
        case .partiallyVerified: 0.5
        case .verifiedFailure, .unverified, .notApplicable: 0.0
        }
    }
}

public struct ScoredQualityCriterion: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var dimensionID: String
    public var title: String
    public var measurementMethod: String
    public var applicableScope: String
    public var weight: Double
    public var observedResult: String
    public var expectedResult: String
    public var evidenceReference: String
    public var verificationStatus: CriterionVerificationStatus
    public var confidence: Double
    public var timestamp: Date

    public init(
        id: String,
        dimensionID: String,
        title: String,
        measurementMethod: String,
        applicableScope: String,
        weight: Double,
        observedResult: String,
        expectedResult: String,
        evidenceReference: String,
        verificationStatus: CriterionVerificationStatus,
        confidence: Double,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.dimensionID = dimensionID
        self.title = title
        self.measurementMethod = measurementMethod
        self.applicableScope = applicableScope
        self.weight = weight
        self.observedResult = observedResult
        self.expectedResult = expectedResult
        self.evidenceReference = evidenceReference
        self.verificationStatus = verificationStatus
        self.confidence = confidence
        self.timestamp = timestamp
    }
}

public struct ScoreIntegrityCheckResult: Codable, Sendable, Equatable {
    public var valid: Bool
    public var violations: [String]
}

public enum ScoreIntegrityGuard {
    public static func validateNoArtificialInflation(
        previousCriteria: [ScoredQualityCriterion],
        currentCriteria: [ScoredQualityCriterion],
        previousScope: QualityExecutionScopeKind,
        currentScope: QualityExecutionScopeKind,
        previousBaselineScore: Double?,
        currentBaselineScore: Double?,
        weightsModifiedWithGovernance: Bool
    ) -> ScoreIntegrityCheckResult {
        var violations: [String] = []
        let prevFailed = Set(previousCriteria.filter { $0.verificationStatus == .verifiedFailure }.map(\.id))
        let currNA = Set(currentCriteria.filter { $0.verificationStatus == .notApplicable }.map(\.id))
        let excludedFailed = prevFailed.intersection(currNA)
        if !excludedFailed.isEmpty {
            violations.append("Previously failed criteria cannot be excluded as Not Applicable without remediation: \(excludedFailed.sorted().joined(separator: ", ")).")
        }
        if previousScope == .entireRepository && (currentScope == .selectedDirectories || currentScope == .selectedComponents) {
            violations.append("Narrowed scope (\(currentScope.rawValue)) is not comparable with Full Repository baseline.")
        }
        if let pBase = previousBaselineScore, let cBase = currentBaselineScore, abs(pBase - cBase) > 0.01 {
            violations.append("Baseline score changed (\(pBase) -> \(cBase)); historical comparison marked non-comparable.")
        }
        if !weightsModifiedWithGovernance {
            let prevWeights = Dictionary(previousCriteria.map { ($0.id, $0.weight) }, uniquingKeysWith: { _, latest in latest })
            for c in currentCriteria {
                if let pw = prevWeights[c.id], abs(pw - c.weight) > 0.01 {
                    violations.append("Criterion weight for '\(c.id)' modified without governance record.")
                    break
                }
            }
        }
        return ScoreIntegrityCheckResult(valid: violations.isEmpty, violations: violations)
    }
}

// MARK: - 4. Generic Project Quality Profiles

public enum ProjectQualityProfileCategory: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case genericSoftware = "Generic Software"
    case aiAndAgenticSystems = "AI & Agentic Systems"
    case gamingAndEducationalSoftware = "Gaming & Educational Software"
    case roboticsAndSimulation = "Robotics & Simulation"
    case financialAndTradingSoftware = "Financial & Trading Software"
    case customDeclarative = "Custom Declarative Profile"

    public var id: String { rawValue }
}

public struct VersionedProjectQualityProfile: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var category: ProjectQualityProfileCategory
    public var version: String
    public var scoringVersion: String
    public var policyMigration: ScoringPolicyMigrationInfo = .v3
    public var title: String
    public var description: String
    public var dimensionWeights: [String: Int]
    public var dimensionTargets: [String: Double]
    public var customDimensions: [CustomQualityDimension]
    public var nonApplicableJustifications: [NonApplicableDimensionJustification]
    public var mandatorySafetyRules: [String]
    public var isRecommendedOnly: Bool

    public init(
        id: String,
        category: ProjectQualityProfileCategory,
        version: String = "3.0.0",
        scoringVersion: String = "3.0.0",
        policyMigration: ScoringPolicyMigrationInfo = .v3,
        title: String,
        description: String,
        dimensionWeights: [String: Int]? = nil,
        dimensionTargets: [String: Double]? = nil,
        customDimensions: [CustomQualityDimension] = [],
        nonApplicableJustifications: [NonApplicableDimensionJustification] = [],
        mandatorySafetyRules: [String] = [],
        isRecommendedOnly: Bool = false
    ) {
        self.id = id
        self.category = category
        self.version = version
        self.scoringVersion = scoringVersion
        self.policyMigration = policyMigration
        self.title = title
        self.description = description
        self.dimensionWeights = dimensionWeights ?? Dictionary(
            QualityDimensionID.allCases.map { ($0.rawValue, $0.defaultWeightPercent) },
            uniquingKeysWith: { _, latest in latest }
        )
        self.dimensionTargets = dimensionTargets ?? Dictionary(
            QualityDimensionID.allCases.map { ($0.rawValue, $0.defaultTargetScore) },
            uniquingKeysWith: { _, latest in latest }
        )
        self.customDimensions = customDimensions
        self.nonApplicableJustifications = nonApplicableJustifications
        self.mandatorySafetyRules = mandatorySafetyRules
        self.isRecommendedOnly = isRecommendedOnly
    }

    public var totalWeightPercent: Int {
        let std = QualityDimensionID.allCases.reduce(0) { $0 + (dimensionWeights[$1.rawValue] ?? 0) }
        let custom = customDimensions.reduce(0) { $0 + $1.weightPercent }
        return std + custom
    }

    public static func builtInProfiles() -> [VersionedProjectQualityProfile] {
        // Gaming & Educational weights: 84% core + 16% domain-specific = 100%
        let gamingEduCoreWeights: [String: Int] = [
            QualityDimensionID.functionalCorrectness.rawValue: 12,
            QualityDimensionID.security.rawValue: 10,
            QualityDimensionID.systemArchitecture.rawValue: 8,
            QualityDimensionID.reliabilityAndResilience.rawValue: 8,
            QualityDimensionID.dataArchitectureAndIntegrity.rawValue: 6,
            QualityDimensionID.testingAndVerification.rawValue: 7,
            QualityDimensionID.codeQualityAndMaintainability.rawValue: 6,
            QualityDimensionID.performanceAndScalability.rawValue: 6,
            QualityDimensionID.privacyAndDataGovernance.rawValue: 5,
            QualityDimensionID.uxUiAndAccessibility.rawValue: 5,
            QualityDimensionID.featureMaturity.rawValue: 5,
            QualityDimensionID.operationalReadiness.rawValue: 2,
            QualityDimensionID.resourceAndCostEfficiency.rawValue: 1,
            QualityDimensionID.documentationAndDeveloperExperience.rawValue: 1,
            QualityDimensionID.compatibilityAndPortability.rawValue: 2
        ]
        return [
            VersionedProjectQualityProfile(
                id: "profile-generic-software",
                category: .genericSoftware,
                title: "Generic Software",
                description: "Standard 15-dimension quality engineering baseline for applications, libraries, and services.",
                mandatorySafetyRules: ["Zero unresolved P0 findings", "Build & unit verification"]
            ),
            VersionedProjectQualityProfile(
                id: "profile-ai-agentic",
                category: .aiAndAgenticSystems,
                title: "AI & Agentic Systems",
                description: "Adds orchestration correctness, model routing accuracy, agent reliability, evaluation integrity, learning effectiveness, and model drift.",
                customDimensions: [
                    CustomQualityDimension(id: "ai_orchestration_correctness", name: "Orchestration & Routing Accuracy", description: "Provider-neutral routing, capability validation, and fallback integrity.", weightPercent: 0, targetScore: 90),
                    CustomQualityDimension(id: "ai_eval_learning_drift", name: "Evaluation Integrity & Model Drift", description: "Anti-self-approval critique and held-out learning verification.", weightPercent: 0, targetScore: 88)
                ],
                mandatorySafetyRules: ["Independent verifier required (no self-approval)", "Prompt/CLI capability validation before dispatch"]
            ),
            VersionedProjectQualityProfile(
                id: "profile-gaming-educational",
                category: .gamingAndEducationalSoftware,
                title: "Gaming & Educational Software",
                description: "Normalized 100% profile adding educational effectiveness, gameplay completeness, content quality, engagement, and cross-platform readiness.",
                dimensionWeights: gamingEduCoreWeights,
                customDimensions: [
                    CustomQualityDimension(id: "educational_effectiveness", name: "Educational Effectiveness", description: "Verified curriculum alignment, pedagogical progression, historical provenance, and child safety.", weightPercent: 4, targetScore: 92),
                    CustomQualityDimension(id: "gameplay_completeness", name: "Gameplay Completeness", description: "Core loops, progression state, reward/save integrity, and end-to-end playability.", weightPercent: 4, targetScore: 88),
                    CustomQualityDimension(id: "content_quality", name: "Content Quality", description: "Asset completeness, localization, narrative accuracy, and content moderation.", weightPercent: 3, targetScore: 88),
                    CustomQualityDimension(id: "engagement", name: "Engagement & Accessibility", description: "Onboarding clarity, feedback loops, difficulty pacing, and age-appropriate UX.", weightPercent: 2, targetScore: 85),
                    CustomQualityDimension(id: "platform_readiness", name: "Platform Readiness", description: "Build/runtime parity across web, desktop, mobile, Roblox, and Minecraft targets.", weightPercent: 3, targetScore: 88)
                ],
                mandatorySafetyRules: ["Child safety & content moderation checks", "Cross-platform schema integrity", "Critical gameplay & educational features >= M4"]
            ),
            VersionedProjectQualityProfile(
                id: "profile-robotics-sim",
                category: .roboticsAndSimulation,
                title: "Robotics & Simulation",
                description: "Adds safety envelopes, simulation fidelity, deterministic replay, control reliability, scenario coverage, hardware integration, and ODD coverage.",
                customDimensions: [
                    CustomQualityDimension(id: "sim_deterministic_replay", name: "Simulation Fidelity & Deterministic Replay", description: "Bitwise/seed-reproducible scenario replay and ODD boundary checks.", weightPercent: 0, targetScore: 95)
                ],
                mandatorySafetyRules: ["Operational Design Domain safety envelope verified", "Deterministic replay gate"]
            ),
            VersionedProjectQualityProfile(
                id: "profile-financial-trading",
                category: .financialAndTradingSoftware,
                title: "Financial & Trading Software",
                description: "Adds data freshness, transaction integrity, execution correctness, risk management, financial reconciliation, and market connectivity.",
                customDimensions: [
                    CustomQualityDimension(id: "fin_reconciliation_risk", name: "Transaction Integrity & Reconciliation", description: "Idempotent ledger reconciliation and risk limit enforcement.", weightPercent: 0, targetScore: 98)
                ],
                mandatorySafetyRules: ["Zero reconciliation drift", "Hard risk-limit circuit breakers verified"]
            )
        ]
    }
}

// MARK: - 5. Persistent Findings Registry & Lifecycle

public enum OutcomeFindingSeverity: String, Codable, Sendable, CaseIterable, Hashable {
    case p0 = "P0"
    case p1 = "P1"
    case p2 = "P2"
    case p3 = "P3"

    public var sortRank: Int {
        switch self {
        case .p0: 0
        case .p1: 1
        case .p2: 2
        case .p3: 3
        }
    }
}

public enum OutcomeFindingLifecycleState: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case discovered = "Discovered"
    case confirmed = "Confirmed"
    case prioritized = "Prioritized"
    case remediationInProgress = "Remediation in progress"
    case pendingVerification = "Pending verification"
    case verifiedResolved = "Verified resolved"
    case unverified = "Unverified"
    case blocked = "Blocked"
    case reopened = "Reopened"
    case deferred = "Deferred"
    case acceptedRisk = "Accepted risk"
    case falsePositive = "False positive"

    public var id: String { rawValue }

    public var isOpenOrActive: Bool {
        switch self {
        case .discovered, .confirmed, .prioritized, .remediationInProgress, .pendingVerification, .unverified, .blocked, .reopened:
            return true
        case .verifiedResolved, .deferred, .acceptedRisk, .falsePositive:
            return false
        }
    }

    public static var primaryKanbanColumns: [OutcomeFindingLifecycleState] {
        [.discovered, .confirmed, .prioritized, .remediationInProgress, .pendingVerification, .verifiedResolved]
    }
}

public struct IndependentFindingVerification: Codable, Sendable, Equatable {
    public var verifierAgentOrModel: String
    public var authorAgentOrModel: String
    public var commandOrTestExecuted: String
    public var evidenceSummary: String
    public var passed: Bool
    public var verifiedAt: Date

    public init(
        verifierAgentOrModel: String,
        authorAgentOrModel: String,
        commandOrTestExecuted: String,
        evidenceSummary: String,
        passed: Bool,
        verifiedAt: Date = Date()
    ) {
        self.verifierAgentOrModel = verifierAgentOrModel
        self.authorAgentOrModel = authorAgentOrModel
        self.commandOrTestExecuted = commandOrTestExecuted
        self.evidenceSummary = evidenceSummary
        self.passed = passed
        self.verifiedAt = verifiedAt
    }
}

public struct OutcomeQualityFinding: Codable, Sendable, Equatable, Identifiable {
    public var id: String { canonicalFindingID }
    public var canonicalFindingID: String
    public var projectID: String
    public var title: String
    public var explanation: String
    public var severity: OutcomeFindingSeverity
    public var primaryDimension: QualityDimensionID
    public var secondaryDimensions: [QualityDimensionID]
    public var component: String
    public var filePath: String
    public var lineRange: String
    public var status: OutcomeFindingLifecycleState
    public var owner: String
    public var evidenceReferences: [String]
    public var firstObservedAt: Date
    public var lastObservedAt: Date
    public var associatedCommits: [String]
    public var recommendedFix: String
    public var blocksRelease: Bool
    public var isNewlyIntroduced: Bool
    public var verification: IndependentFindingVerification?
    public var deferralOrRiskRationale: String?

    public static func makeCanonicalID(projectID: String, ruleID: String, filePath: String, title: String) -> String {
        let seed = "\(projectID.lowercased())|\(ruleID.lowercased())|\(filePath.lowercased())|\(title.lowercased())"
        let digest = SHA256.hash(data: Data(seed.utf8))
        return "OFND-" + digest.prefix(6).map { String(format: "%02X", $0) }.joined()
    }
}

// MARK: - 6. Next Best Action Prioritization Engine

public struct NextBestActionRecommendation: Codable, Sendable, Equatable, Identifiable {
    public var id: String { findingID }
    public var findingID: String
    public var title: String
    public var impactLabel: String
    public var effortLabel: String
    public var priority: OutcomeFindingSeverity
    public var expectedOutcome: String
    public var rationale: String
    public var estimatedScoreGainPoints: Double
    public var isEstimatedUntilVerified: Bool
    public var blocksRelease: Bool
    public var primaryDimension: QualityDimensionID
    public var rankScore: Double
    public var sourceKind: RemediationActionSource = .finding
    public var relatedGateKind: MandatoryReleaseGateKind? = nil
    public var relatedFeatureID: String? = nil
    public var dependencyCount: Int = 0
}

public enum NextBestActionEngine {
    public static func rank(findings: [OutcomeQualityFinding]) -> [NextBestActionRecommendation] {
        rank(findings: findings, releaseGates: [], features: [])
    }

    public static func rank(
        findings: [OutcomeQualityFinding],
        releaseGates: [MandatoryReleaseGateEvaluation],
        features: [FeatureMaturityRecord]
    ) -> [NextBestActionRecommendation] {
        var actions: [NextBestActionRecommendation] = []

        // 1. Open findings
        let active = findings.filter { $0.status.isOpenOrActive }
        for f in active {
            let sevWeight: Double = switch f.severity {
            case .p0: 1000.0
            case .p1: 420.0
            case .p2: 140.0
            case .p3: 40.0
            }
            let releaseBonus: Double = f.blocksRelease ? 550.0 : 0.0
            let safetyBonus: Double = (f.primaryDimension == .security || f.primaryDimension == .privacyAndDataGovernance) ? 160.0 : 0.0
            let reopenedBonus: Double = f.status == .reopened ? 80.0 : 0.0
            let expectedGain: Double = switch f.severity {
            case .p0: 6.5
            case .p1: 3.0
            case .p2: 1.2
            case .p3: 0.4
            }
            let effortLabel: String = f.filePath.contains(",") ? "Large" : (f.severity == .p0 ? "Medium" : "Low")
            let impactLabel: String = f.blocksRelease ? "Critical" : (f.severity == .p0 || f.severity == .p1 ? "High" : "Medium")
            let rank = sevWeight + releaseBonus + safetyBonus + reopenedBonus + expectedGain * 10.0

            actions.append(NextBestActionRecommendation(
                findingID: f.canonicalFindingID,
                title: f.title,
                impactLabel: impactLabel,
                effortLabel: effortLabel,
                priority: f.severity,
                expectedOutcome: f.blocksRelease
                    ? "Removal of one \(f.severity.rawValue) release blocker (est. +\(String(format: "%.1f", expectedGain)) pts once verified)."
                    : "Estimated +\(String(format: "%.1f", expectedGain)) pts in \(f.primaryDimension.shortName) once independently verified.",
                rationale: "\(f.severity.rawValue)\(f.blocksRelease ? " release-blocking" : "") finding in \(f.primaryDimension.displayName) at \(f.filePath):\(f.lineRange).",
                estimatedScoreGainPoints: expectedGain,
                isEstimatedUntilVerified: true,
                blocksRelease: f.blocksRelease,
                primaryDimension: f.primaryDimension,
                rankScore: rank,
                sourceKind: .finding
            ))
        }

        // 2. Failed mandatory release gates (Workstream 4: every failed gate MUST have a remediation action)
        for gate in releaseGates where gate.blocking && gate.outcome == .failed {
            let dim: QualityDimensionID = switch gate.kind {
            case .functionalCorrectness: .functionalCorrectness
            case .criticalSecurityFindings, .projectSpecificSafety: .security
            case .privacyViolations: .privacyAndDataGovernance
            case .dataIntegrityAndIsolation: .dataArchitectureAndIntegrity
            case .regressionTesting: .testingAndVerification
            case .buildReproducibility, .deploymentReadiness, .rollbackCapability: .operationalReadiness
            case .criticalFeatureMaturity: .featureMaturity
            }
            let priority: OutcomeFindingSeverity = (gate.kind == .criticalSecurityFindings || gate.kind == .privacyViolations || gate.kind == .projectSpecificSafety) ? .p0 : .p1
            let safetyBonus: Double = priority == .p0 ? 250.0 : 0.0
            let expectedGain = gate.kind == .criticalFeatureMaturity ? 8.0 : 5.0
            let gateActionID = "GATE-\(gate.kind.rawValue.uppercased().replacingOccurrences(of: " ", with: "-"))"
            actions.append(NextBestActionRecommendation(
                findingID: gateActionID,
                title: "Resolve mandatory release gate: \(gate.kind.rawValue)",
                impactLabel: "Release-Blocking",
                effortLabel: gate.kind == .criticalFeatureMaturity ? "Large" : "Medium",
                priority: priority,
                expectedOutcome: "Unblocks mandatory release gate '\(gate.kind.rawValue)' once verified.",
                rationale: "\(gate.detail) (Evidence: \(gate.evidenceReference)).",
                estimatedScoreGainPoints: expectedGain,
                isEstimatedUntilVerified: true,
                blocksRelease: true,
                primaryDimension: dim,
                rankScore: 900.0 + safetyBonus + expectedGain * 10.0,
                sourceKind: .releaseGate,
                relatedGateKind: gate.kind
            ))
        }

        // 3. Immature critical (and high-impact) features below required maturity (Workstream 5)
        // Note: Do NOT classify every immature feature as P0; apply severity by actual release & impact.
        let immatureFeatures = features.filter { $0.maturity < $0.requiredMaturity }
        for f in immatureFeatures {
            let isCrit = FeatureMaturityScoring.isCritical(f)
            let gapLevels = f.requiredMaturity.rawValue - f.maturity.rawValue
            let sev: OutcomeFindingSeverity = isCrit ? .p1 : (gapLevels >= 3 ? .p2 : .p3)
            let releaseBlocking = isCrit && f.maturity < .m4Validated
            let effortPenalty: Double = switch f.estimatedEffort.lowercased() {
            case "small", "low": 25.0
            case "medium": 10.0
            default: 0.0
            }
            let depBonus = Double(min(f.dependencies.count, 5)) * 15.0
            let rank = (releaseBlocking ? 650.0 : 180.0)
                + Double(gapLevels) * 25.0
                + depBonus
                + effortPenalty
                + f.expectedImprovementPoints * 12.0
            let nextReqs = f.remainingAcceptanceCriteria.isEmpty ? f.nextLevelRequirements : f.remainingAcceptanceCriteria.joined(separator: "; ")
            actions.append(NextBestActionRecommendation(
                findingID: "FEAT-REM-\(f.id)",
                title: "Advance \(f.name) from \(f.maturity.code) to \(f.requiredMaturity.code)",
                impactLabel: releaseBlocking ? "Release-Blocking" : (isCrit ? "High" : "Medium"),
                effortLabel: f.estimatedEffort,
                priority: sev,
                expectedOutcome: "Promotes \(f.criticality.lowercased()) feature \(f.name) to \(f.requiredMaturity.code) (est. +\(String(format: "%.1f", f.expectedImprovementPoints)) pts maturity).",
                rationale: "Currently \(f.maturity.title) at \(f.implementationLocation); required \(f.requiredMaturity.code). Remaining: \(nextReqs)",
                estimatedScoreGainPoints: f.expectedImprovementPoints,
                isEstimatedUntilVerified: true,
                blocksRelease: releaseBlocking,
                primaryDimension: .featureMaturity,
                rankScore: rank,
                sourceKind: .featureMaturity,
                relatedGateKind: releaseBlocking ? .criticalFeatureMaturity : nil,
                relatedFeatureID: f.id,
                dependencyCount: f.dependencies.count
            ))
        }

        return actions.sorted {
            if $0.blocksRelease != $1.blocksRelease {
                return $0.blocksRelease && !$1.blocksRelease
            }
            if $0.priority.sortRank != $1.priority.sortRank {
                return $0.priority.sortRank < $1.priority.sortRank
            }
            if $0.rankScore != $1.rankScore {
                return $0.rankScore > $1.rankScore
            }
            return $0.findingID < $1.findingID
        }
    }
}

// MARK: - 7. Goal-Oriented Improvement & Visual Loop Observatory

public enum QualityLoopLifecycleStage: String, Codable, Sendable, Equatable {
    case promptGenerated = "PROMPT GENERATED"
    case executionAccepted = "EXECUTION ACCEPTED"
    case executionStarted = "EXECUTION STARTED"
    case changesProduced = "CHANGES PRODUCED"
    case verificationCompleted = "VERIFICATION COMPLETED"
    case improvementConfirmed = "VERIFIED"
    case noMeasurableProgress = "NO PROGRESS"
    case improvementRejected = "REJECTED"
    case executionBlocked = "BLOCKED"
    case failed = "FAILED"
}

public enum QualityLoopConvergenceReason: String, Codable, Sendable, Equatable {
    case targetAchieved = "Quality target and mandatory gates achieved"
    case criticalRegression = "Critical regression detected — loop halted for review"
    case consecutiveNoImprovement = "Consecutive iterations produced no verified improvement"
    case recurringDefect = "Same finding repeatedly reappeared"
    case infrastructureUnavailable = "Required infrastructure unavailable"
    case insufficientEvidence = "Verification evidence insufficient"
    case budgetExhausted = "Execution budget exhausted"
    case duplicatePromptRejected = "Substantially identical prompt without new benefit rationale"
    case humanApprovalRequired = "Human approval required before proceeding"
}

public struct QualityImprovementGoal: Codable, Sendable, Equatable {
    public var description: String
    public var targetOverallScore: Double
    public var dimensionTargets: [String: Double]
    public var eliminateAllP0: Bool
    public var minimumCriticalFeatureMaturity: FeatureMaturityLevel
    public var maxIterations: Int
    public var maxCostUSD: Double

    public static func parse(_ raw: String) -> QualityImprovementGoal {
        let lower = raw.lowercased()
        var overallTarget = 85.0
        if let match = lower.range(of: #"(?:overall|quality)[^\d]{0,16}(\d{2,3})"#, options: .regularExpression) {
            let sub = String(lower[match])
            if let numMatch = sub.range(of: #"\d{2,3}"#, options: .regularExpression),
               let val = Double(sub[numMatch]), val >= 50, val <= 100 {
                overallTarget = val
            }
        }
        var dimTargets = Dictionary(
            QualityDimensionID.allCases.map { ($0.rawValue, $0.defaultTargetScore) },
            uniquingKeysWith: { _, latest in latest }
        )
        for dim in QualityDimensionID.allCases {
            let key = dim.shortName.lowercased()
            if let range = lower.range(of: key) {
                let tail = String(lower[range.upperBound...]).prefix(20)
                if let numRange = tail.range(of: #"\d{2,3}"#, options: .regularExpression),
                   let val = Double(tail[numRange]), val >= 50, val <= 100 {
                    dimTargets[dim.rawValue] = val
                }
            }
        }
        let minMaturity: FeatureMaturityLevel = lower.contains("m5") ? .m5ProductionReady : .m4Validated
        return QualityImprovementGoal(
            description: raw,
            targetOverallScore: overallTarget,
            dimensionTargets: dimTargets,
            eliminateAllP0: true,
            minimumCriticalFeatureMaturity: minMaturity,
            maxIterations: 8,
            maxCostUSD: 15.0
        )
    }
}

public struct QualityGoalProgressState: Codable, Sendable, Equatable {
    public var goal: QualityImprovementGoal
    public var baselineScore: Double?
    public var targetScore: Double
    public var currentVerifiedMeasurement: Double?
    public var remainingGap: Double?
    public var completedMilestones: [String]
    public var outstandingBlockers: [String]
    public var iterationsCompleted: Int
    public var totalCostUSD: Double
    public var totalExecutionSeconds: Double
    public var stopReason: QualityLoopConvergenceReason?
    public var nextRecommendedAction: String
}

public struct QualityLoopIterationRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(projectID)-iter-\(loopNumber)" }
    public var loopNumber: Int
    public var projectID: String
    public var branch: String
    public var commitSHA: String
    public var worktreeFingerprint: String
    public var auditProfileVersion: String
    public var promptVersion: String
    public var promptContentHash: String
    public var promptSummary: String
    public var modelUsed: String
    public var machineUsed: String
    public var startedAt: Date
    public var completedAt: Date
    public var lifecycleStage: QualityLoopLifecycleStage
    public var previousScore: Double?
    public var newScore: Double?
    public var verifiedImprovementDelta: Double
    public var baselineFindingsCount: Int
    public var findingsResolved: Int
    public var newFindings: Int
    public var regressions: Int
    public var testsPassed: Int
    public var testsFailed: Int
    public var changesImplemented: [String]
    public var verificationEvidence: [String]
    public var executionCostUSD: Double
    public var executionSeconds: Double
}

public struct QualityIterationDiffComparison: Codable, Sendable, Equatable {
    public var leftIteration: Int
    public var rightIteration: Int
    public var promptChanged: Bool
    public var promptDeltaSummary: String
    public var scoreDelta: Double
    public var resolvedDelta: Int
    public var newFindingsDelta: Int
    public var testsPassedDelta: Int
    public var changedFilesUnion: [String]
}

// MARK: - 8. Release Readiness & Mandatory Gates

public enum ReleaseReadinessStatus: String, Codable, Sendable, Equatable {
    case ready = "Ready"
    case conditional = "Conditional"
    case blocked = "Blocked"
    case unverified = "Unverified"
}

public enum MandatoryReleaseGateKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case functionalCorrectness = "Functional correctness"
    case criticalSecurityFindings = "Critical security findings"
    case privacyViolations = "Privacy violations"
    case dataIntegrityAndIsolation = "Data integrity & project isolation"
    case regressionTesting = "Regression testing"
    case buildReproducibility = "Build reproducibility"
    case deploymentReadiness = "Deployment readiness"
    case rollbackCapability = "Rollback capability"
    case criticalFeatureMaturity = "Critical feature maturity"
    case projectSpecificSafety = "Project-specific safety requirements"

    public var id: String { rawValue }
}

public enum GateCheckOutcome: String, Codable, Sendable, Equatable {
    case passed = "Passed"
    case failed = "Failed"
    case unverified = "Unverified"
}

public struct MandatoryReleaseGateEvaluation: Codable, Sendable, Equatable, Identifiable {
    public var id: String { kind.rawValue }
    public var kind: MandatoryReleaseGateKind
    public var outcome: GateCheckOutcome
    public var blocking: Bool
    public var detail: String
    public var evidenceReference: String
}

// MARK: - 9. Six Executive Outcome Cards, Dimension Rows, Trends & Snapshot

public struct ProjectProvenanceEnvelope: Codable, Sendable, Equatable {
    public var projectID: String
    public var repositoryID: String
    public var repositoryRoot: String
    public var branch: String
    public var commitSHA: String
    public var worktreeFingerprint: String
    public var auditProfileVersion: String
    public var auditRunID: String
    public var executionID: String
    public var timestamp: Date
    public var startedAt: Date = Date()
    public var completedAt: Date = Date()
    public var modelUsed: String = "deterministic-scanner"
    public var providerUsed: String = "local"
    public var executionWorker: String = "macbook"
    public var scoringPolicyVersion: String = ScoringPolicyMigrationInfo.v3.policyVersion
    public var selectedDimensions: [String] = []
    public var iterationID: Int = 0
}

public struct OverallQualityCardData: Codable, Sendable, Equatable {
    public var currentVerifiedScore: Double?
    public var baselineScore: Double?
    public var targetScore: Double
    public var changeSinceBaseline: Double?
    public var evidenceCoveragePercent: Double
    public var lastVerifiedAt: Date?
    public var verificationStatusLabel: String
}

public struct CriticalBlockersCardData: Codable, Sendable, Equatable {
    public var unresolvedP0Count: Int
    public var unresolvedP1Count: Int
    public var newlyIntroducedCount: Int
    public var resolvedBlockersCount: Int
    public var releaseBlockingConditions: [String]
}

public struct ImprovementVelocityCardData: Codable, Sendable, Equatable {
    public var pointsPerIteration: Double
    public var totalChangeSinceBaseline: Double
    public var findingResolutionRatePercent: Double
    public var recentRegressionsCount: Int
    public var iterationsCompleted: Int
    public var hasPlateaued: Bool
}

public struct FeatureReadinessCardData: Codable, Sendable, Equatable {
    public var totalFeatures: Int
    public var productionReadyCount: Int // M5
    public var validatedCount: Int       // M4
    public var incompleteCount: Int      // M2-M3
    public var unverifiedOrPrototypeCount: Int // M0-M1
    public var readinessPercent: Double
}

public struct ReleaseReadinessCardData: Codable, Sendable, Equatable {
    public var status: ReleaseReadinessStatus
    public var failedGateCount: Int
    public var unverifiedGateCount: Int
    public var blockingGateNames: [String]
}

public struct ExecutionEfficiencyCardData: Codable, Sendable, Equatable {
    public var totalExecutionSeconds: Double
    public var totalCostUSD: Double
    public var totalTokens: Int
    public var failedExecutionsCount: Int
    public var verifiedOutcomesCount: Int
    public var verifiedOutcomesPerHour: Double
}

public struct QualityDimensionRowSummary: Codable, Sendable, Equatable, Identifiable {
    public var id: String { dimension.rawValue }
    public var dimension: QualityDimensionID
    public var weightPercent: Int
    public var currentVerifiedScore: Double?
    public var targetScore: Double
    public var baselineScore: Double?
    public var deltaFromBaseline: Double?
    public var evidenceCoveragePercent: Double
    public var openCriticalFindingsCount: Int
    public var openTotalFindingsCount: Int
    public var lastVerifiedAt: Date?
    public var status: DimensionSemanticStatus
    public var recommendedNextAction: String
    public var criteria: [ScoredQualityCriterion]
    public var historicalScores: [Double]
    public var nonApplicableReason: String?
}

public struct QualityTrendSeriesPoint: Codable, Sendable, Equatable, Identifiable {
    public var id: String { runID }
    public var runID: String
    public var iterationNumber: Int
    public var timestamp: Date
    public var overallScore: Double
    public var targetScore: Double
    public var dimensionScores: [String: Double]
    public var criticalFindingsCount: Int
    public var resolvedFindingsCount: Int
    public var newlyIntroducedDefectsCount: Int
    public var featureReadinessPercent: Double
    public var evidenceCoveragePercent: Double
    public var executionCostUSD: Double
    public var verifiedImprovementDelta: Double
    public var isCompatibleWithPrevious: Bool
    public var baselineOrRubricChangeNote: String?
}

public struct LearningOutcomeSummary: Codable, Sendable, Equatable {
    public var topRemediationStrategies: [String]
    public var topModelsByDimension: [String: String]
    public var regressionProneAgents: [String]
    public var recurringDefectsCount: Int
    public var userAcceptedCount: Int
    public var userDeferredOrRejectedCount: Int
    public var failureRateReductionPercent: Double
}

public struct DistributedDispatchPreflightResult: Codable, Sendable, Equatable {
    public var canDispatch: Bool
    public var selectedMachine: String
    public var selectedModel: String
    public var fallbackApplied: Bool
    public var blockedReason: String?
    public var checksCompleted: [String]
}

public struct OutcomeQualityCommandCenterSnapshot: Codable, Sendable, Equatable {
    public var provenance: ProjectProvenanceEnvelope
    public var projectDisplayName: String
    public var executionMode: QualityExecutionMode
    public var executionScope: QualityExecutionScope
    public var profile: VersionedProjectQualityProfile
    public var recommendedProfileCategory: ProjectQualityProfileCategory
    public var overallQualityCard: OverallQualityCardData
    public var criticalBlockersCard: CriticalBlockersCardData
    public var improvementVelocityCard: ImprovementVelocityCardData
    public var featureReadinessCard: FeatureReadinessCardData
    public var releaseReadinessCard: ReleaseReadinessCardData
    public var executionEfficiencyCard: ExecutionEfficiencyCardData
    public var dimensionRows: [QualityDimensionRowSummary]
    public var findings: [OutcomeQualityFinding]
    public var features: [FeatureMaturityRecord]
    public var iterations: [QualityLoopIterationRecord]
    public var releaseGates: [MandatoryReleaseGateEvaluation]
    public var trendHistory: [QualityTrendSeriesPoint]
    public var nextBestActions: [NextBestActionRecommendation]
    public var goalProgress: QualityGoalProgressState
    public var learningOutcomes: LearningOutcomeSummary
    public var inspectedFilesCount: Int
    public var excludedFilesCount: Int
    public var uninspectedAreas: [String]
    public var scoreIntegrity: ScoreIntegrityCheckResult
    public var assessmentState: QualityAssessmentState = .notAssessed
    public var measurements: SeparatedQualityMeasurements? = nil
    public var integrityValidation: QualityIntegrityValidationReport? = nil
    public var consistencyWarnings: [String] = []
    public var auditConfidencePercent: Double = 0.0
    public var policyMigration: ScoringPolicyMigrationInfo = .v3
    public var isStaleForCurrentHead: Bool = false
    public var isHistoricalSnapshot: Bool = false
    public var buildResult: BuildTestProbeResult? = nil
    public var testResult: BuildTestProbeResult? = nil
    public var pipeline: QualityPipelineRun? = nil
}

// MARK: - 10. OutcomeDrivenQualityEngine Actor

public actor OutcomeDrivenQualityEngine {
    private let storage: FleetStorage
    private var snapshotsByProject: [String: OutcomeQualityCommandCenterSnapshot] = [:]
    private var findingsByProject: [String: [String: OutcomeQualityFinding]] = [:]
    private var iterationsByProject: [String: [QualityLoopIterationRecord]] = [:]
    private var trendsByProject: [String: [QualityTrendSeriesPoint]] = [:]
    private var profilesByProject: [String: VersionedProjectQualityProfile] = [:]

    public init(storage: FleetStorage = FleetStorage.inMemoryOrFallback()) {
        self.storage = storage
    }

    public func recommendProfile(for identity: CanonicalProjectIdentity) -> ProjectQualityProfileCategory {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: identity.canonicalRepositoryPath)
        if identity.isFleetSelfRepository
            || fm.fileExists(atPath: root.appendingPathComponent("Sources/FleetCore/MetaOrchestration").path) {
            return .aiAndAgenticSystems
        }
        if fm.fileExists(atPath: root.appendingPathComponent("apps/roblox").path)
            || fm.fileExists(atPath: root.appendingPathComponent("apps/minecraft").path)
            || fm.fileExists(atPath: root.appendingPathComponent("packages/game-domain").path) {
            return .gamingAndEducationalSoftware
        }
        if fm.fileExists(atPath: root.appendingPathComponent("ros2_ws").path)
            || fm.fileExists(atPath: root.appendingPathComponent("simulation").path) {
            return .roboticsAndSimulation
        }
        if fm.fileExists(atPath: root.appendingPathComponent("ledger").path)
            || fm.fileExists(atPath: root.appendingPathComponent("trading").path) {
            return .financialAndTradingSoftware
        }
        return .genericSoftware
    }

    public func latestSnapshot(forProjectPath projectPath: String) -> OutcomeQualityCommandCenterSnapshot? {
        guard let identity = try? CanonicalProjectResolver.resolve(path: projectPath) else { return nil }
        loadProjectIfNeeded(projectID: identity.projectID)
        guard var snap = snapshotsByProject[identity.projectID] else { return nil }
        let commitMoved = snap.provenance.commitSHA != identity.currentCommitSHA
            || snap.provenance.worktreeFingerprint != identity.workingTreeFingerprint
            || snap.provenance.branch != identity.activeBranch
        if commitMoved {
            snap.isStaleForCurrentHead = true
            snap.isHistoricalSnapshot = true
            snap.assessmentState = .stale
            snap.overallQualityCard.verificationStatusLabel = QualityAssessmentState.stale.rawValue
            let staleMsg = "Stale commit evidence: snapshot was captured for \(snap.provenance.branch)@\(snap.provenance.commitSHA.prefix(12)), but HEAD is now \(identity.activeBranch)@\(identity.currentCommitSHA.prefix(12))."
            if !snap.consistencyWarnings.contains(staleMsg) {
                snap.consistencyWarnings.insert(staleMsg, at: 0)
            }
        }
        return snap
    }

    public func deleteProjectData(projectID: String) {
        snapshotsByProject.removeValue(forKey: projectID)
        findingsByProject.removeValue(forKey: projectID)
        iterationsByProject.removeValue(forKey: projectID)
        trendsByProject.removeValue(forKey: projectID)
        profilesByProject.removeValue(forKey: projectID)
        try? storage.delete(namespace: "odq_snapshots", id: projectID)
        try? storage.deleteAll(namespace: "odq_findings_\(projectID)")
        try? storage.deleteAll(namespace: "odq_iterations_\(projectID)")
        try? storage.deleteAll(namespace: "odq_trends_\(projectID)")
    }

    public func validateDistributedDispatchPreflight(
        identity: CanonicalProjectIdentity,
        preferredMachine: String,
        onlineMachines: [String],
        preferredModel: String,
        privacyPolicy: ProjectPrivacyExecutionPolicy,
        isLocalExecution: Bool
    ) -> DistributedDispatchPreflightResult {
        var checks: [String] = ["repo_access:\(identity.canonicalRepositoryPath)", "privacy:\(privacyPolicy.rawValue)"]
        if !isLocalExecution && privacyPolicy == .localExecutionOnly {
            return DistributedDispatchPreflightResult(
                canDispatch: false,
                selectedMachine: preferredMachine,
                selectedModel: preferredModel,
                fallbackApplied: false,
                blockedReason: "Project privacy policy restricts execution to local machines only.",
                checksCompleted: checks
            )
        }
        if onlineMachines.contains(preferredMachine) {
            checks.append("machine_online:\(preferredMachine)")
            return DistributedDispatchPreflightResult(
                canDispatch: true,
                selectedMachine: preferredMachine,
                selectedModel: preferredModel,
                fallbackApplied: false,
                blockedReason: nil,
                checksCompleted: checks
            )
        }
        if let fallback = onlineMachines.first {
            checks.append("fallback_machine:\(fallback)")
            return DistributedDispatchPreflightResult(
                canDispatch: true,
                selectedMachine: fallback,
                selectedModel: "qwen/qwen3-coder-next",
                fallbackApplied: true,
                blockedReason: nil,
                checksCompleted: checks
            )
        }
        return DistributedDispatchPreflightResult(
            canDispatch: false,
            selectedMachine: preferredMachine,
            selectedModel: preferredModel,
            fallbackApplied: false,
            blockedReason: "No online execution machine available; deterministic local scanner only.",
            checksCompleted: checks
        )
    }

    public func evaluateProject(
        projectPath: String,
        selectedDimensions: Set<QualityDimensionID> = Set(QualityDimensionID.allCases),
        executionMode: QualityExecutionMode = .auditAndRecommend,
        scope: QualityExecutionScope = QualityExecutionScope(),
        profile: VersionedProjectQualityProfile? = nil,
        goalText: String = "Improve overall quality to 85%, eliminate all P0 findings, and bring all critical features to M4 or higher.",
        featureRegistry: FeatureMaturityRegistry = FeatureMaturityRegistry(),
        nonApplicableJustifications: [NonApplicableDimensionJustification] = [],
        executionCostUSD: Double = 0.0,
        executionSeconds: Double? = nil,
        modelUsed: String = "deterministic-scanner",
        providerUsed: String = "local",
        machineUsed: String = "macbook",
        tokensUsed: Int = 0,
        modelExecutionFailed: Bool = false,
        executedTestSummary: (passed: Int, failed: Int, command: String)? = nil,
        executedBuildPassed: Bool? = nil,
        overrideFeatures: [FeatureMaturityRecord]? = nil,
        recordIteration: Bool = true
    ) async -> OutcomeQualityCommandCenterSnapshot {
        let start = Date()
        let identity = try? CanonicalProjectResolver.resolve(path: projectPath)
        let projectID = identity?.projectID ?? "proj-\(CanonicalProjectResolver.sha256Hex(projectPath).prefix(16))"
        let repoRoot = identity?.canonicalRepositoryPath ?? projectPath
        let displayName = identity?.displayName ?? URL(fileURLWithPath: projectPath).lastPathComponent
        let branch = identity?.activeBranch ?? "unknown"
        let commitSHA = identity?.currentCommitSHA ?? "HEAD"
        let wtFingerprint = identity?.workingTreeFingerprint ?? "unknown"

        loadProjectIfNeeded(projectID: projectID)
        let previousSnapshot = snapshotsByProject[projectID]

        let recommendedCat = identity.map { recommendProfile(for: $0) } ?? .genericSoftware
        let defaultGeneric = VersionedProjectQualityProfile(
            id: "profile-generic-software",
            category: .genericSoftware,
            title: "Generic Software",
            description: "Standard 15-dimension quality engineering baseline."
        )
        let activeProfile = profile ?? profilesByProject[projectID] ?? VersionedProjectQualityProfile.builtInProfiles().first { $0.category == .genericSoftware } ?? defaultGeneric
        profilesByProject[projectID] = activeProfile

        let nextIterID = (iterationsByProject[projectID]?.map(\.loopNumber).max() ?? 0) + 1
        let runID = "odq-\(projectID.prefix(10))-\(UUID().uuidString.prefix(8))"
        let execID = "exec-\(UUID().uuidString.prefix(8))"

        // Run real repository inspection scoped strictly to `repoRoot`
        let scanResult: VerifiedRepositoryScanResult? = modelExecutionFailed ? nil : identity.map { idn in
            let ctx = ImmutableProjectExecutionContext(
                identity: idn,
                runID: runID,
                iterationID: nextIterID,
                executionMode: executionMode.rawValue,
                selectedModel: modelUsed,
                selectedMachine: machineUsed
            )
            return RealRepositoryAuditScanner.scan(context: ctx)
        }

        // Reconcile persistent findings by stable canonical ID without duplicating
        var existingFindings = findingsByProject[projectID] ?? [:]
        var newlyIntroducedIDs: Set<String> = []
        var transitionedToPendingVerification = 0
        if let scanResult {
            var scannedIDs: Set<String> = []
            for vf in scanResult.findings {
                let dim = mapDomainToDimension(vf.domain, ruleID: vf.ruleID)
                let sev = mapSeverity(vf.severity)
                let cid = OutcomeQualityFinding.makeCanonicalID(
                    projectID: projectID,
                    ruleID: vf.ruleID,
                    filePath: vf.relativeFilePath,
                    title: vf.title
                )
                scannedIDs.insert(cid)
                if var prev = existingFindings[cid] {
                    prev.lastObservedAt = start
                    if !prev.associatedCommits.contains(commitSHA) {
                        prev.associatedCommits.append(commitSHA)
                    }
                    if prev.status == .verifiedResolved {
                        prev.status = .reopened
                    }
                    prev.isNewlyIntroduced = false
                    existingFindings[cid] = prev
                } else {
                    newlyIntroducedIDs.insert(cid)
                    existingFindings[cid] = OutcomeQualityFinding(
                        canonicalFindingID: cid,
                        projectID: projectID,
                        title: vf.title,
                        explanation: vf.explanation,
                        severity: sev,
                        primaryDimension: dim,
                        secondaryDimensions: dim == .security ? [.operationalReadiness] : [],
                        component: vf.relativeFilePath.split(separator: "/").first.map(String.init) ?? displayName,
                        filePath: vf.relativeFilePath,
                        lineRange: vf.lineRange,
                        status: .confirmed,
                        owner: "unassigned",
                        evidenceReferences: [vf.evidenceSnippet],
                        firstObservedAt: start,
                        lastObservedAt: start,
                        associatedCommits: [commitSHA],
                        recommendedFix: vf.recommendedFix,
                        blocksRelease: sev == .p0 || (sev == .p1 && dim == .security),
                        isNewlyIntroduced: true,
                        verification: nil,
                        deferralOrRiskRationale: nil
                    )
                }
            }
            // Reconcile findings no longer detected on a full repository scan so fixed findings do not remain stuck open forever.
            if scope.kind == .entireRepository || scope.kind == .currentBranch {
                for (cid, var f) in existingFindings where !scannedIDs.contains(cid) {
                    if f.status == .confirmed || f.status == .discovered || f.status == .prioritized || f.status == .remediationInProgress {
                        f.status = .pendingVerification
                        f.lastObservedAt = start
                        f.isNewlyIntroduced = false
                        existingFindings[cid] = f
                        transitionedToPendingVerification += 1
                    }
                }
            }
        }
        findingsByProject[projectID] = existingFindings
        for f in existingFindings.values {
            try? storage.save(f, namespace: "odq_findings_\(projectID)", id: f.canonicalFindingID)
        }

        let allFindings = Array(existingFindings.values).sorted {
            if $0.severity.sortRank != $1.severity.sortRank {
                return $0.severity.sortRank < $1.severity.sortRank
            }
            return $0.canonicalFindingID < $1.canonicalFindingID
        }

        // Discover project-specific features (never Fleet features for external repos)
        let projectFeatures: [FeatureMaturityRecord] = overrideFeatures
            ?? (identity.map { featureRegistry.features(forIdentity: $0) } ?? [])
        let m5Count = projectFeatures.filter { $0.maturity == .m5ProductionReady }.count
        let m4Count = projectFeatures.filter { $0.maturity == .m4Validated }.count
        let m23Count = projectFeatures.filter { $0.maturity == .m2Partial || $0.maturity == .m3Functional }.count
        let m01Count = projectFeatures.filter { $0.maturity == .m0Concept || $0.maturity == .m1Prototype }.count
        let featureReadinessPct = FeatureMaturityScoring.computeM4PlusRatioPercent(features: projectFeatures)
        let reproducibleFeatureMaturityScore = FeatureMaturityScoring.computeWeightedScore(features: projectFeatures)

        let filesInspected = scanResult?.evidence.filesInspected ?? 0
        let filesExcluded = scanResult?.evidence.filesExcluded ?? 0
        let testFilesCount = scanResult?.evidence.testFilesDiscovered ?? 0
        let isEmptyOrInaccessible = filesInspected == 0 || identity == nil || modelExecutionFailed

        let naMap = Dictionary(nonApplicableJustifications.map { ($0.dimensionID, $0) }, uniquingKeysWith: { _, latest in latest })
        let prevTrends = trendsByProject[projectID] ?? []

        // Score all 15 dimensions strictly from executed, verifiable evidence (unexecuted dimensions remain Unverified / nil).
        var dimensionRows: [QualityDimensionRowSummary] = []
        var weightedSum = 0.0
        var assessedWeightSum = 0
        var totalApplicableWeightSum = 0
        var weightedEvidenceCovSum = 0.0
        var weightedConfidenceSum = 0.0
        var allCriteria: [ScoredQualityCriterion] = []
        var assessedDimensionCount = 0

        for dim in QualityDimensionID.allCases {
            let weight = activeProfile.dimensionWeights[dim.rawValue] ?? dim.defaultWeightPercent
            let target = activeProfile.dimensionTargets[dim.rawValue] ?? dim.defaultTargetScore
            let dimFindings = allFindings.filter { $0.primaryDimension == dim && $0.status.isOpenOrActive }
            let critCount = dimFindings.filter { $0.severity == .p0 }.count
            let prevDimScores = prevTrends.compactMap { $0.dimensionScores[dim.rawValue] }
            let baseDimScore = prevDimScores.first

            if let na = naMap[dim.rawValue] {
                dimensionRows.append(QualityDimensionRowSummary(
                    dimension: dim,
                    weightPercent: weight,
                    currentVerifiedScore: nil,
                    targetScore: target,
                    baselineScore: baseDimScore,
                    deltaFromBaseline: nil,
                    evidenceCoveragePercent: 0,
                    openCriticalFindingsCount: critCount,
                    openTotalFindingsCount: dimFindings.count,
                    lastVerifiedAt: start,
                    status: .notApplicable,
                    recommendedNextAction: "Excluded: \(na.justification)",
                    criteria: [],
                    historicalScores: prevDimScores,
                    nonApplicableReason: na.justification
                ))
                continue
            }

            guard !isEmptyOrInaccessible, selectedDimensions.contains(dim) else {
                dimensionRows.append(QualityDimensionRowSummary(
                    dimension: dim,
                    weightPercent: weight,
                    currentVerifiedScore: nil,
                    targetScore: target,
                    baselineScore: baseDimScore,
                    deltaFromBaseline: nil,
                    evidenceCoveragePercent: 0,
                    openCriticalFindingsCount: critCount,
                    openTotalFindingsCount: dimFindings.count,
                    lastVerifiedAt: nil,
                    status: .insufficientEvidence,
                    recommendedNextAction: modelExecutionFailed
                        ? "Audit execution failed — re-run with healthy worker."
                        : (isEmptyOrInaccessible ? "Repository has 0 inspectable source files." : "Select dimension to audit."),
                    criteria: [],
                    historicalScores: prevDimScores,
                    nonApplicableReason: nil
                ))
                continue
            }

            totalApplicableWeightSum += weight
            let rawCriteria = buildCriteria(
                dimension: dim,
                repoRoot: repoRoot,
                filesInspected: filesInspected,
                testFilesCount: testFilesCount,
                dimFindings: dimFindings,
                features: projectFeatures,
                scanEvidenceCov: scanResult?.evidenceCoveragePercent ?? 0,
                executedTestSummary: executedTestSummary,
                timestamp: start
            )
            // Deduplicate criteria by ID so duplicate verification entries can never double-count.
            var seenCritIDs: Set<String> = []
            let criteria = rawCriteria.filter { seenCritIDs.insert($0.id).inserted }
            allCriteria.append(contentsOf: criteria)

            let critWeightSum = max(0.0001, criteria.reduce(0.0) { $0 + $1.weight })
            let verifiedCriteria = criteria.filter { $0.verificationStatus != .unverified && $0.verificationStatus != .notApplicable }
            let verifiedCriteriaWeight = verifiedCriteria.reduce(0.0) { $0 + $1.weight }
            let dimEvCov = ((verifiedCriteriaWeight / critWeightSum) * 100.0).rounded(toPlaces: 1)
            let dimConfidence = ((criteria.reduce(0.0) { $0 + ($1.weight * $1.confidence) } / critWeightSum) * 100.0).rounded(toPlaces: 1)

            weightedEvidenceCovSum += dimEvCov * Double(weight)
            weightedConfidenceSum += dimConfidence * Double(weight)

            // Mandatory rule: missing evidence / unexecuted checks MUST remain Unverified (nil score), NEVER passing!
            guard !verifiedCriteria.isEmpty else {
                dimensionRows.append(QualityDimensionRowSummary(
                    dimension: dim,
                    weightPercent: weight,
                    currentVerifiedScore: nil,
                    targetScore: target,
                    baselineScore: baseDimScore,
                    deltaFromBaseline: nil,
                    evidenceCoveragePercent: 0.0,
                    openCriticalFindingsCount: critCount,
                    openTotalFindingsCount: dimFindings.count,
                    lastVerifiedAt: nil,
                    status: .insufficientEvidence,
                    recommendedNextAction: "No verification check executed for \(dim.displayName) — run dedicated assessment.",
                    criteria: criteria,
                    historicalScores: prevDimScores,
                    nonApplicableReason: nil
                ))
                continue
            }

            let dimScore: Double
            if dim == .featureMaturity, let matScore = reproducibleFeatureMaturityScore {
                dimScore = matScore
            } else {
                let earnedWeight = verifiedCriteria.reduce(0.0) { $0 + ($1.weight * $1.verificationStatus.verifiedFraction) }
                let rawDimScore = (earnedWeight / max(0.0001, verifiedCriteriaWeight)) * 100.0
                let p1Count = dimFindings.filter { $0.severity == .p1 }.count
                let p2Count = dimFindings.filter { $0.severity == .p2 }.count
                let penalty = Double(critCount * 18 + p1Count * 7 + p2Count * 2)
                dimScore = max(0.0, min(100.0, (rawDimScore - penalty).rounded(toPlaces: 1)))
            }

            weightedSum += dimScore * Double(weight)
            assessedWeightSum += weight
            assessedDimensionCount += 1

            let delta = baseDimScore.map { (dimScore - $0).rounded(toPlaces: 1) }
            let status: DimensionSemanticStatus
            if critCount > 0 || (delta ?? 0) < -3.0 {
                status = .criticalFailureOrRegression
            } else if dimEvCov < 40.0 {
                status = .insufficientEvidence
            } else if dimScore >= target {
                status = .targetAchieved
            } else {
                status = .belowTarget
            }

            let nextAction = dimFindings.first.map { "Resolve \($0.severity.rawValue): \($0.title)" }
                ?? (dimScore >= target ? "Maintain verified target (\(Int(target))%)" : "Collect verification evidence & close \(Int((target - dimScore).rounded())) pt gap")

            dimensionRows.append(QualityDimensionRowSummary(
                dimension: dim,
                weightPercent: weight,
                currentVerifiedScore: dimScore,
                targetScore: target,
                baselineScore: baseDimScore ?? dimScore,
                deltaFromBaseline: delta ?? 0.0,
                evidenceCoveragePercent: dimEvCov,
                openCriticalFindingsCount: critCount,
                openTotalFindingsCount: dimFindings.count,
                lastVerifiedAt: start,
                status: status,
                recommendedNextAction: nextAction,
                criteria: criteria,
                historicalScores: prevDimScores + [dimScore],
                nonApplicableReason: nil
            ))
        }

        let overallScore: Double? = (!isEmptyOrInaccessible && assessedWeightSum > 0)
            ? ((weightedSum / Double(assessedWeightSum)) * 10).rounded() / 10
            : nil
        let parsedGoal = QualityImprovementGoal.parse(goalText)
        let targetOverall = parsedGoal.targetOverallScore
        let baselineOverall = prevTrends.first?.overallScore ?? overallScore
        let changeSinceBaseline = (overallScore != nil && baselineOverall != nil)
            ? ((overallScore! - baselineOverall!) * 10).rounded() / 10
            : nil
        // Evidence coverage and audit confidence are weight-normalized across ALL selected applicable dimensions (including unexecuted ones!).
        let meanEvCov = totalApplicableWeightSum > 0
            ? ((weightedEvidenceCovSum / Double(totalApplicableWeightSum)) * 10).rounded() / 10
            : 0.0
        let auditConfidencePct = totalApplicableWeightSum > 0
            ? ((weightedConfidenceSum / Double(totalApplicableWeightSum)) * 10).rounded() / 10
            : 0.0

        // Summarize 10 quality dimensions for display independently of aggregate score
        let gates = summarizeQualityDimensionsForDisplay(
            findings: allFindings,
            features: projectFeatures,
            filesInspected: filesInspected,
            testFilesCount: testFilesCount,
            executedTestSummary: executedTestSummary,
            executedBuildPassed: executedBuildPassed,
            evidenceCoverage: meanEvCov,
            hasRegression: prevTrends.last.flatMap { last in overallScore.map { $0 < last.overallScore - 2.0 } } ?? false
        )
        let failedGates = gates.filter { $0.outcome == .failed && $0.blocking }
        let unverifiedGates = gates.filter { $0.outcome == .unverified }
        let releaseStatus: ReleaseReadinessStatus = if isEmptyOrInaccessible {
            .unverified
        } else if !failedGates.isEmpty {
            .blocked
        } else if !unverifiedGates.isEmpty {
            .conditional
        } else {
            .ready
        }

        let unresolvedP0 = allFindings.filter { $0.status.isOpenOrActive && $0.severity == .p0 }.count
        let unresolvedP1 = allFindings.filter { $0.status.isOpenOrActive && $0.severity == .p1 }.count
        let resolvedCount = allFindings.filter { $0.status == .verifiedResolved }.count
        let newCount = allFindings.filter { $0.isNewlyIntroduced && $0.status.isOpenOrActive }.count

        // Rank open findings + failed mandatory release gates + immature critical/high features
        let nextBest = NextBestActionEngine.rank(findings: allFindings, releaseGates: gates, features: projectFeatures)
        let completedAt = Date()
        let elapsed = executionSeconds ?? max(0.05, completedAt.timeIntervalSince(start))

        let provenance = ProjectProvenanceEnvelope(
            projectID: projectID,
            repositoryID: identity?.remoteIdentity ?? repoRoot,
            repositoryRoot: repoRoot,
            branch: branch,
            commitSHA: commitSHA,
            worktreeFingerprint: wtFingerprint,
            auditProfileVersion: "\(activeProfile.id)@\(activeProfile.version)",
            auditRunID: runID,
            executionID: execID,
            timestamp: completedAt,
            startedAt: start,
            completedAt: completedAt,
            modelUsed: modelUsed,
            providerUsed: providerUsed,
            executionWorker: machineUsed,
            scoringPolicyVersion: activeProfile.scoringVersion,
            selectedDimensions: selectedDimensions.map(\.rawValue).sorted(),
            iterationID: nextIterID
        )

        // Deterministic anti-inflation guard against previous snapshot
        var scoreIntegrity: ScoreIntegrityCheckResult
        if let prev = previousSnapshot {
            let prevCriteria = prev.dimensionRows.flatMap(\.criteria)
            scoreIntegrity = ScoreIntegrityGuard.validateNoArtificialInflation(
                previousCriteria: prevCriteria,
                currentCriteria: allCriteria,
                previousScope: prev.executionScope.kind,
                currentScope: scope.kind,
                previousBaselineScore: prev.overallQualityCard.baselineScore,
                currentBaselineScore: baselineOverall,
                weightsModifiedWithGovernance: prev.profile.version != activeProfile.version
            )
        } else {
            scoreIntegrity = ScoreIntegrityCheckResult(valid: true, violations: [])
        }
        let measuredDimensionsCount = dimensionRows.filter { $0.currentVerifiedScore != nil }.count
        if overallScore != nil && measuredDimensionsCount < 3 {
            var v = scoreIntegrity.violations
            v.append("Low coverage: overall score computed from \(measuredDimensionsCount) measured dimension(s) (minimum 3 required).")
            scoreIntegrity = ScoreIntegrityCheckResult(valid: false, violations: v)
        }

        // Pre-publication deterministic scoring integrity validation (Workstream 4)
        var integrityReport = QualityScoringIntegrityValidator.validate(
            profile: activeProfile,
            selectedDimensions: selectedDimensions,
            dimensionRows: dimensionRows,
            reportedOverallScore: overallScore,
            evidenceCoveragePercent: meanEvCov,
            auditConfidencePercent: auditConfidencePct,
            features: projectFeatures,
            reportedFeatureMaturityScore: reproducibleFeatureMaturityScore,
            releaseGates: gates,
            releaseReadiness: releaseStatus,
            nextBestActions: nextBest,
            inspectedFilesCount: filesInspected,
            modelExecutionFailed: modelExecutionFailed,
            isStaleForCurrentHead: false
        )
        if !scoreIntegrity.valid {
            integrityReport.violations.append(contentsOf: scoreIntegrity.violations)
            integrityReport.isValid = false
            integrityReport.resultingState = .inconsistent
        }
        let assessmentState = integrityReport.resultingState
        let consistencyWarnings = integrityReport.violations + integrityReport.warnings

        // Record iteration & trend point ONLY if repository was actually inspected (or failed model run recorded honestly)
        var iterations = iterationsByProject[projectID] ?? []
        var trends = prevTrends

        if recordIteration && (!isEmptyOrInaccessible || modelExecutionFailed) {
            let iterNum = (iterations.map(\.loopNumber).max() ?? 0) + 1
            let prevScore = iterations.last?.newScore
            let prevResolved = iterations.last?.findingsResolved ?? 0
            let newlyResolvedThisIter = max(0, resolvedCount - prevResolved)
            let delta = (prevScore != nil && overallScore != nil)
                ? (((overallScore! - prevScore!) * 10).rounded() / 10)
                : 0.0
            let promptHash = CanonicalProjectResolver.sha256Hex(goalText)
            let stage: QualityLoopLifecycleStage
            if modelExecutionFailed {
                stage = .failed
            } else if delta < -0.5 {
                stage = .improvementRejected
            } else if delta > 0.0 || newlyResolvedThisIter > 0 || (iterations.isEmpty && overallScore != nil) {
                stage = .improvementConfirmed
            } else {
                // Zero improvement and zero verified findings closed MUST NOT be classified as VERIFIED!
                stage = .noMeasurableProgress
            }

            let iterRecord = QualityLoopIterationRecord(
                loopNumber: iterNum,
                projectID: projectID,
                branch: branch,
                commitSHA: commitSHA,
                worktreeFingerprint: wtFingerprint,
                auditProfileVersion: activeProfile.version,
                promptVersion: String(format: "v%03d", iterNum),
                promptContentHash: String(promptHash.prefix(12)),
                promptSummary: goalText,
                modelUsed: modelUsed,
                machineUsed: machineUsed,
                startedAt: start,
                completedAt: completedAt,
                lifecycleStage: stage,
                previousScore: prevScore,
                newScore: overallScore,
                verifiedImprovementDelta: delta,
                baselineFindingsCount: allFindings.count,
                findingsResolved: resolvedCount,
                newFindings: newCount,
                regressions: delta < -1.0 ? 1 : 0,
                testsPassed: executedTestSummary?.passed ?? 0,
                testsFailed: executedTestSummary?.failed ?? 0,
                changesImplemented: scope.targetPathsOrIDs.isEmpty
                    ? ["Inspected \(filesInspected) files (\(transitionedToPendingVerification) finding(s) pending re-verification)"]
                    : scope.targetPathsOrIDs,
                verificationEvidence: [
                    "RealRepositoryAuditScanner (\(filesInspected) files, \(assessedDimensionCount)/\(selectedDimensions.count) dimensions assessed)",
                    "Mandatory gates: \(gates.filter { $0.outcome == .passed }.count)/\(gates.count) passed, \(failedGates.count) failed, \(unverifiedGates.count) unverified"
                ],
                executionCostUSD: executionCostUSD,
                executionSeconds: elapsed
            )
            iterations.append(iterRecord)
            iterationsByProject[projectID] = iterations
            try? storage.save(iterRecord, namespace: "odq_iterations_\(projectID)", id: iterRecord.id)

            if let verifiedScore = overallScore {
                let dimScoreMap = Dictionary(
                    dimensionRows.compactMap { row -> (String, Double)? in
                        guard let s = row.currentVerifiedScore else { return nil }
                        return (row.dimension.rawValue, s)
                    },
                    uniquingKeysWith: { _, latest in latest }
                )
                let trendPt = QualityTrendSeriesPoint(
                    runID: runID,
                    iterationNumber: iterNum,
                    timestamp: completedAt,
                    overallScore: verifiedScore,
                    targetScore: targetOverall,
                    dimensionScores: dimScoreMap,
                    criticalFindingsCount: unresolvedP0 + unresolvedP1,
                    resolvedFindingsCount: resolvedCount,
                    newlyIntroducedDefectsCount: newCount,
                    featureReadinessPercent: featureReadinessPct,
                    evidenceCoveragePercent: meanEvCov,
                    executionCostUSD: executionCostUSD,
                    verifiedImprovementDelta: delta,
                    isCompatibleWithPrevious: scoreIntegrity.valid,
                    baselineOrRubricChangeNote: scoreIntegrity.valid ? nil : scoreIntegrity.violations.first
                )
                trends.append(trendPt)
                trendsByProject[projectID] = trends
                try? storage.save(trendPt, namespace: "odq_trends_\(projectID)", id: trendPt.runID)
            }
        }

        let totalExecSeconds = iterations.reduce(0.0) { $0 + $1.executionSeconds }
        let totalCostUSD = iterations.reduce(0.0) { $0 + $1.executionCostUSD }
        let verifiedProgressIters = iterations.filter { $0.lifecycleStage == .improvementConfirmed && ($0.verifiedImprovementDelta > 0 || $0.findingsResolved > 0) }.count
        let stalledIters = iterations.filter { $0.lifecycleStage == .noMeasurableProgress }.count
        let failedIters = iterations.filter { $0.lifecycleStage == .improvementRejected || $0.lifecycleStage == .executionBlocked || $0.lifecycleStage == .failed }.count
        let verifiedOutcomes = verifiedProgressIters + resolvedCount
        let outcomesPerHour = totalExecSeconds > 0 ? ((Double(verifiedOutcomes) / (totalExecSeconds / 3600.0)) * 10).rounded() / 10 : 0.0
        let totalDefectsSeen = max(1, allFindings.count)
        let resolutionRatePct = ((Double(resolvedCount) / Double(totalDefectsSeen)) * 100.0).rounded(toPlaces: 1)

        // Detect stalled or repetitive loops (2+ consecutive no-progress iterations or duplicate prompt with no progress)
        let lastTwo = Array(iterations.suffix(2))
        let duplicatePromptStall = lastTwo.count == 2
            && lastTwo[0].promptContentHash == lastTwo[1].promptContentHash
            && lastTwo[1].lifecycleStage == .noMeasurableProgress
        let consecutiveNoProgress = lastTwo.count == 2
            && lastTwo.allSatisfy { $0.lifecycleStage == .noMeasurableProgress || abs($0.verifiedImprovementDelta) < 0.1 }
        let plateaued = consecutiveNoProgress || duplicatePromptStall

        let stopReason: QualityLoopConvergenceReason? = {
            if modelExecutionFailed {
                return .infrastructureUnavailable
            }
            if let score = overallScore, score >= targetOverall && unresolvedP0 == 0 && releaseStatus == .ready && assessmentState == .verified {
                return .targetAchieved
            }
            if iterations.last?.regressions ?? 0 > 0 {
                return .criticalRegression
            }
            if duplicatePromptStall {
                return .duplicatePromptRejected
            }
            if plateaued {
                return .consecutiveNoImprovement
            }
            if isEmptyOrInaccessible {
                return .insufficientEvidence
            }
            return nil
        }()

        // Build separated, reproducible quality measurements (Workstream 3)
        let separatedMeasurements = buildSeparatedMeasurements(
            dimensionRows: dimensionRows,
            selectedDimensions: selectedDimensions,
            overallScore: overallScore,
            targetOverall: targetOverall,
            reproducibleFeatureMaturityScore: reproducibleFeatureMaturityScore,
            featureReadinessPct: featureReadinessPct,
            features: projectFeatures,
            evidenceCoveragePct: meanEvCov,
            auditConfidencePct: auditConfidencePct,
            releaseStatus: releaseStatus,
            assessmentState: assessmentState,
            iterations: iterations,
            verifiedProgressIters: verifiedProgressIters,
            stalledIters: stalledIters,
            failedIters: failedIters,
            changeSinceBaseline: changeSinceBaseline ?? 0,
            resolvedCount: resolvedCount,
            plateaued: plateaued,
            nextBestAction: nextBest.first,
            executedTestSummary: executedTestSummary
        )

        // Derive learning outcomes from real observed iterations & findings (no hardcoded models/strategies)
        let observedModels = Dictionary(
            iterations.map { ($0.modelUsed, $0.verifiedImprovementDelta) },
            uniquingKeysWith: { max($0, $1) }
        )
        let topModelsMap: [String: String] = observedModels.isEmpty ? [:] : ["observed_best": observedModels.max(by: { $0.value < $1.value })?.key ?? modelUsed]
        let observedStrategies: [String] = resolvedCount > 0
            ? ["Verified finding remediation (\(resolvedCount) closed)"]
            : (nextBest.first.map { ["Prioritize \($0.sourceKind.rawValue): \($0.title)"] } ?? [])

        let snapshot = OutcomeQualityCommandCenterSnapshot(
            provenance: provenance,
            projectDisplayName: displayName,
            executionMode: executionMode,
            executionScope: scope,
            profile: activeProfile,
            recommendedProfileCategory: recommendedCat,
            overallQualityCard: OverallQualityCardData(
                currentVerifiedScore: overallScore,
                baselineScore: baselineOverall,
                targetScore: targetOverall,
                changeSinceBaseline: changeSinceBaseline,
                evidenceCoveragePercent: meanEvCov,
                lastVerifiedAt: assessmentState == .verified || assessmentState == .partiallyAssessed ? completedAt : nil,
                verificationStatusLabel: assessmentState.rawValue
            ),
            criticalBlockersCard: CriticalBlockersCardData(
                unresolvedP0Count: unresolvedP0,
                unresolvedP1Count: unresolvedP1,
                newlyIntroducedCount: newCount,
                resolvedBlockersCount: resolvedCount,
                releaseBlockingConditions: failedGates.map { "\($0.kind.rawValue): \($0.detail)" }
            ),
            improvementVelocityCard: ImprovementVelocityCardData(
                pointsPerIteration: iterations.isEmpty ? 0 : ((changeSinceBaseline ?? 0) / Double(iterations.count)).rounded(toPlaces: 1),
                totalChangeSinceBaseline: changeSinceBaseline ?? 0,
                findingResolutionRatePercent: resolutionRatePct,
                recentRegressionsCount: iterations.suffix(3).reduce(0) { $0 + $1.regressions },
                iterationsCompleted: iterations.count,
                hasPlateaued: plateaued
            ),
            featureReadinessCard: FeatureReadinessCardData(
                totalFeatures: projectFeatures.count,
                productionReadyCount: m5Count,
                validatedCount: m4Count,
                incompleteCount: m23Count,
                unverifiedOrPrototypeCount: m01Count,
                readinessPercent: featureReadinessPct.rounded(toPlaces: 1)
            ),
            releaseReadinessCard: ReleaseReadinessCardData(
                status: releaseStatus,
                failedGateCount: failedGates.count,
                unverifiedGateCount: unverifiedGates.count,
                blockingGateNames: failedGates.map(\.kind.rawValue)
            ),
            executionEfficiencyCard: ExecutionEfficiencyCardData(
                totalExecutionSeconds: totalExecSeconds,
                totalCostUSD: totalCostUSD,
                totalTokens: tokensUsed,
                failedExecutionsCount: failedIters,
                verifiedOutcomesCount: verifiedOutcomes,
                verifiedOutcomesPerHour: outcomesPerHour
            ),
            dimensionRows: dimensionRows,
            findings: allFindings,
            features: projectFeatures,
            iterations: iterations,
            releaseGates: gates,
            trendHistory: trends,
            nextBestActions: nextBest,
            goalProgress: QualityGoalProgressState(
                goal: parsedGoal,
                baselineScore: baselineOverall,
                targetScore: targetOverall,
                currentVerifiedMeasurement: overallScore,
                remainingGap: overallScore.map { max(0, (targetOverall - $0).rounded(toPlaces: 1)) },
                completedMilestones: [
                    unresolvedP0 == 0 && !isEmptyOrInaccessible ? "Zero P0 code findings" : nil,
                    meanEvCov >= 70.0 ? "Evidence coverage ≥ 70%" : nil,
                    releaseStatus == .ready ? "All mandatory release gates passed" : nil
                ].compactMap { $0 },
                outstandingBlockers: failedGates.map { "\($0.kind.rawValue): \($0.detail)" },
                iterationsCompleted: iterations.count,
                totalCostUSD: totalCostUSD,
                totalExecutionSeconds: totalExecSeconds,
                stopReason: stopReason,
                nextRecommendedAction: nextBest.first?.title ?? (releaseStatus == .ready ? "Maintain verified quality baseline" : "Investigate unverified release gates")
            ),
            learningOutcomes: LearningOutcomeSummary(
                topRemediationStrategies: observedStrategies,
                topModelsByDimension: topModelsMap,
                regressionProneAgents: iterations.filter { $0.regressions > 0 }.map(\.modelUsed),
                recurringDefectsCount: allFindings.filter { $0.status == .reopened }.count,
                userAcceptedCount: allFindings.filter { $0.status == .acceptedRisk }.count,
                userDeferredOrRejectedCount: allFindings.filter { $0.status == .deferred || $0.status == .falsePositive }.count,
                failureRateReductionPercent: resolvedCount > 0 ? resolutionRatePct : 0.0
            ),
            inspectedFilesCount: filesInspected,
            excludedFilesCount: filesExcluded,
            uninspectedAreas: scanResult?.evidence.scopeBreakdown.filter { $0.key != AuditFileScopeCategory.authoredSourceCode.rawValue }.map { "\($0.key): \($0.value) file(s)" } ?? ["Repository inaccessible"],
            scoreIntegrity: scoreIntegrity,
            assessmentState: assessmentState,
            measurements: separatedMeasurements,
            integrityValidation: integrityReport,
            consistencyWarnings: consistencyWarnings,
            auditConfidencePercent: auditConfidencePct,
            policyMigration: activeProfile.policyMigration,
            isStaleForCurrentHead: false,
            isHistoricalSnapshot: false
        )

        snapshotsByProject[projectID] = snapshot
        try? storage.save(snapshot, namespace: "odq_snapshots", id: projectID)
        return snapshot
    }

    /// Critical invariant: a completed prompt or agent execution without verified improvement never increases the quality score.
    public func recordUnverifiedExecutionAttempt(
        projectPath: String,
        promptSummary: String,
        modelUsed: String,
        machineUsed: String,
        changesProduced: [String],
        verifiedImprovement: Bool,
        executionSeconds: Double,
        costUSD: Double
    ) async -> OutcomeQualityCommandCenterSnapshot {
        let existing = latestSnapshot(forProjectPath: projectPath)
        guard let identity = try? CanonicalProjectResolver.resolve(path: projectPath) else {
            return await evaluateProject(projectPath: projectPath, executionCostUSD: costUSD, executionSeconds: executionSeconds, modelUsed: modelUsed, machineUsed: machineUsed)
        }
        loadProjectIfNeeded(projectID: identity.projectID)
        let prevScore = existing?.overallQualityCard.currentVerifiedScore

        if !verifiedImprovement {
            let iterNum = (iterationsByProject[identity.projectID]?.map(\.loopNumber).max() ?? 0) + 1
            let rejectedIter = QualityLoopIterationRecord(
                loopNumber: iterNum,
                projectID: identity.projectID,
                branch: identity.activeBranch,
                commitSHA: identity.currentCommitSHA,
                worktreeFingerprint: identity.workingTreeFingerprint,
                auditProfileVersion: existing?.profile.version ?? "2.0.0",
                promptVersion: String(format: "v%03d", iterNum),
                promptContentHash: String(CanonicalProjectResolver.sha256Hex(promptSummary).prefix(12)),
                promptSummary: promptSummary,
                modelUsed: modelUsed,
                machineUsed: machineUsed,
                startedAt: Date().addingTimeInterval(-executionSeconds),
                completedAt: Date(),
                lifecycleStage: .improvementRejected,
                previousScore: prevScore,
                newScore: prevScore, // Score must NOT increase without verified improvement
                verifiedImprovementDelta: 0.0,
                baselineFindingsCount: existing?.findings.count ?? 0,
                findingsResolved: 0,
                newFindings: 0,
                regressions: 0,
                testsPassed: 0,
                testsFailed: 0,
                changesImplemented: changesProduced,
                verificationEvidence: ["Execution completed without independent verification — score unchanged"],
                executionCostUSD: costUSD,
                executionSeconds: executionSeconds
            )
            iterationsByProject[identity.projectID, default: []].append(rejectedIter)
            try? storage.save(rejectedIter, namespace: "odq_iterations_\(identity.projectID)", id: rejectedIter.id)
        }

        return await evaluateProject(
            projectPath: projectPath,
            executionCostUSD: costUSD,
            executionSeconds: executionSeconds,
            modelUsed: modelUsed,
            machineUsed: machineUsed,
            recordIteration: verifiedImprovement
        )
    }

    public func transitionFinding(
        projectPath: String,
        findingID: String,
        to newState: OutcomeFindingLifecycleState,
        verification: IndependentFindingVerification? = nil,
        rationale: String? = nil
    ) throws -> OutcomeQualityFinding {
        guard let identity = try? CanonicalProjectResolver.resolve(path: projectPath) else {
            throw FleetError("Cannot resolve project at \(projectPath)")
        }
        loadProjectIfNeeded(projectID: identity.projectID)
        guard var finding = findingsByProject[identity.projectID]?[findingID] else {
            throw FleetError("Finding '\(findingID)' not found in project \(identity.displayName).")
        }

        if newState == .verifiedResolved {
            guard let ver = verification, ver.passed else {
                throw FleetError("Cannot mark finding resolved without passing independent verification evidence.")
            }
            if ver.authorAgentOrModel.caseInsensitiveCompare(ver.verifierAgentOrModel) == .orderedSame {
                throw FleetError("Self-verification rejected: verifier '\(ver.verifierAgentOrModel)' must be independent of '\(ver.authorAgentOrModel)'.")
            }
            finding.verification = ver
            finding.evidenceReferences.append(ver.evidenceSummary)
            finding.isNewlyIntroduced = false
        }
        if let rationale, !rationale.isEmpty {
            finding.deferralOrRiskRationale = rationale
        }
        finding.status = newState
        finding.lastObservedAt = Date()
        findingsByProject[identity.projectID, default: [:]][findingID] = finding
        try? storage.save(finding, namespace: "odq_findings_\(identity.projectID)", id: findingID)
        return finding
    }

    public func compareIterations(projectPath: String, leftLoop: Int, rightLoop: Int) -> QualityIterationDiffComparison? {
        guard let identity = try? CanonicalProjectResolver.resolve(path: projectPath) else { return nil }
        loadProjectIfNeeded(projectID: identity.projectID)
        let list = iterationsByProject[identity.projectID] ?? []
        guard let left = list.first(where: { $0.loopNumber == leftLoop }),
              let right = list.first(where: { $0.loopNumber == rightLoop }) else {
            return nil
        }
        let promptChanged = left.promptContentHash != right.promptContentHash
        return QualityIterationDiffComparison(
            leftIteration: left.loopNumber,
            rightIteration: right.loopNumber,
            promptChanged: promptChanged,
            promptDeltaSummary: promptChanged ? "Prompt changed (\(left.promptVersion) -> \(right.promptVersion))" : "Identical prompt hash (\(left.promptContentHash))",
            scoreDelta: ((right.newScore ?? 0) - (left.newScore ?? 0)).rounded(toPlaces: 1),
            resolvedDelta: right.findingsResolved - left.findingsResolved,
            newFindingsDelta: right.newFindings - left.newFindings,
            testsPassedDelta: right.testsPassed - left.testsPassed,
            changedFilesUnion: Array(Set(left.changesImplemented + right.changesImplemented)).sorted()
        )
    }

    // MARK: - Helpers

    private func loadProjectIfNeeded(projectID: String) {
        if findingsByProject[projectID] == nil {
            let loaded = (try? storage.loadAll(OutcomeQualityFinding.self, namespace: "odq_findings_\(projectID)")) ?? []
            findingsByProject[projectID] = Dictionary(loaded.map { ($0.canonicalFindingID, $0) }, uniquingKeysWith: { _, latest in latest })
        }
        if iterationsByProject[projectID] == nil {
            let loaded = (try? storage.loadAll(QualityLoopIterationRecord.self, namespace: "odq_iterations_\(projectID)")) ?? []
            iterationsByProject[projectID] = loaded.sorted { $0.loopNumber < $1.loopNumber }
        }
        if trendsByProject[projectID] == nil {
            let loaded = (try? storage.loadAll(QualityTrendSeriesPoint.self, namespace: "odq_trends_\(projectID)")) ?? []
            trendsByProject[projectID] = loaded.sorted { $0.iterationNumber < $1.iterationNumber }
        }
        if snapshotsByProject[projectID] == nil {
            if let snap = try? storage.load(OutcomeQualityCommandCenterSnapshot.self, namespace: "odq_snapshots", id: projectID) {
                snapshotsByProject[projectID] = snap
            }
        }
    }

    private func mapDomainToDimension(_ domain: String, ruleID: String) -> QualityDimensionID {
        if ruleID == "swift-runtime-trap" { return .reliabilityAndResilience }
        switch domain {
        case "security": return .security
        case "privacy": return .privacyAndDataGovernance
        case "testing": return .testingAndVerification
        case "documentation": return .documentationAndDeveloperExperience
        default: return .codeQualityAndMaintainability
        }
    }

    private func mapSeverity(_ sev: String) -> OutcomeFindingSeverity {
        switch sev.lowercased() {
        case "critical": return .p0
        case "high": return .p1
        case "medium": return .p2
        default: return .p3
        }
    }

    private func buildCriteria(
        dimension: QualityDimensionID,
        repoRoot: String,
        filesInspected: Int,
        testFilesCount: Int,
        dimFindings: [OutcomeQualityFinding],
        features: [FeatureMaturityRecord],
        scanEvidenceCov: Double,
        executedTestSummary: (passed: Int, failed: Int, command: String)?,
        timestamp: Date
    ) -> [ScoredQualityCriterion] {
        let baseStatus: CriterionVerificationStatus = dimFindings.contains { $0.severity == .p0 } ? .verifiedFailure : (dimFindings.isEmpty ? .verifiedPass : .partiallyVerified)
        switch dimension {
        case .testingAndVerification:
            if let exec = executedTestSummary {
                let total = exec.passed + exec.failed
                let status: CriterionVerificationStatus = total == 0 ? .unverified : (exec.failed == 0 ? .verifiedPass : .verifiedFailure)
                return [
                    ScoredQualityCriterion(
                        id: "CRIT-TEST-EXEC-01",
                        dimensionID: dimension.rawValue,
                        title: "Automated test suite execution",
                        measurementMethod: "executed_test_runner",
                        applicableScope: repoRoot,
                        weight: 1.0,
                        observedResult: "\(exec.passed) passed, \(exec.failed) failed (\(exec.command))",
                        expectedResult: "All tests passing (0 failed)",
                        evidenceReference: exec.command,
                        verificationStatus: status,
                        confidence: total > 0 ? 0.95 : 0.0,
                        timestamp: timestamp
                    )
                ]
            }
            return [
                ScoredQualityCriterion(
                    id: "CRIT-TEST-01",
                    dimensionID: dimension.rawValue,
                    title: "Automated test suite presence (execution not verified)",
                    measurementMethod: "deterministic_repository_scan",
                    applicableScope: repoRoot,
                    weight: 1.0,
                    observedResult: "\(testFilesCount) test file(s) discovered; tests not yet executed",
                    expectedResult: ">= 1 test file discovered and executed",
                    evidenceReference: "RealRepositoryAuditScanner (discovery only)",
                    verificationStatus: testFilesCount > 0 ? .partiallyVerified : .verifiedFailure,
                    confidence: testFilesCount > 0 ? 0.45 : 0.90,
                    timestamp: timestamp
                )
            ]

        case .functionalCorrectness:
            if let exec = executedTestSummary, (exec.passed + exec.failed) > 0 {
                let status: CriterionVerificationStatus = (exec.failed == 0 && dimFindings.isEmpty) ? .verifiedPass : .verifiedFailure
                return [
                    ScoredQualityCriterion(
                        id: "CRIT-FUNC-EXEC-01",
                        dimensionID: dimension.rawValue,
                        title: "Functional test execution & defect check",
                        measurementMethod: "executed_test_runner",
                        applicableScope: repoRoot,
                        weight: 1.0,
                        observedResult: "\(exec.passed) passed, \(exec.failed) failed, \(dimFindings.count) finding(s)",
                        expectedResult: "0 failed tests and 0 P0 findings",
                        evidenceReference: exec.command,
                        verificationStatus: status,
                        confidence: 0.90,
                        timestamp: timestamp
                    )
                ]
            }
            // No functional tests executed — MUST remain Unverified, never silently pass!
            return [
                ScoredQualityCriterion(
                    id: "CRIT-FUNC-UNV-01",
                    dimensionID: dimension.rawValue,
                    title: "Functional correctness verification",
                    measurementMethod: "unexecuted",
                    applicableScope: repoRoot,
                    weight: 1.0,
                    observedResult: "No functional test execution evidence recorded",
                    expectedResult: "Executed functional & integration test suite",
                    evidenceReference: "No check executed",
                    verificationStatus: .unverified,
                    confidence: 0.0,
                    timestamp: timestamp
                )
            ]

        case .featureMaturity:
            let m4Plus = features.filter { $0.maturity >= .m4Validated }.count
            let critTotal = features.filter { FeatureMaturityScoring.isCritical($0) }.count
            let critReady = features.filter { FeatureMaturityScoring.isCritical($0) && $0.maturity >= .m4Validated }.count
            let fStatus: CriterionVerificationStatus = features.isEmpty
                ? .unverified
                : (critReady == critTotal && m4Plus == features.count ? .verifiedPass : (m4Plus > 0 ? .partiallyVerified : .verifiedFailure))
            return [
                ScoredQualityCriterion(
                    id: "CRIT-FEAT-01",
                    dimensionID: dimension.rawValue,
                    title: "Evidence-based M0–M5 feature maturity",
                    measurementMethod: "feature_maturity_registry",
                    applicableScope: repoRoot,
                    weight: 1.0,
                    observedResult: "\(m4Plus)/\(features.count) at M4+ (\(critReady)/\(critTotal) critical M4+)",
                    expectedResult: "All critical features >= M4",
                    evidenceReference: "FeatureMaturityRegistry (M0–M5 criteria)",
                    verificationStatus: fStatus,
                    confidence: features.isEmpty ? 0.0 : 0.85,
                    timestamp: timestamp
                )
            ]

        case .security, .privacyAndDataGovernance, .codeQualityAndMaintainability, .reliabilityAndResilience, .documentationAndDeveloperExperience:
            // Only dimensions actually inspected by RealRepositoryAuditScanner receive deterministic scores.
            return [
                ScoredQualityCriterion(
                    id: "CRIT-\(dimension.rawValue.prefix(6).uppercased())-01",
                    dimensionID: dimension.rawValue,
                    title: "\(dimension.displayName) deterministic scan",
                    measurementMethod: "static_and_structural_scan",
                    applicableScope: repoRoot,
                    weight: 1.0,
                    observedResult: "\(filesInspected) file(s) inspected, \(dimFindings.count) active finding(s)",
                    expectedResult: "0 P0/P1 findings",
                    evidenceReference: "RealRepositoryAuditScanner (cov \(Int(scanEvidenceCov))%)",
                    verificationStatus: baseStatus,
                    confidence: 0.75,
                    timestamp: timestamp
                )
            ]

        case .systemArchitecture, .dataArchitectureAndIntegrity, .performanceAndScalability,
             .uxUiAndAccessibility, .operationalReadiness, .resourceAndCostEfficiency, .compatibilityAndPortability:
            // Mandatory integrity rule: unscanned dimensions MUST remain Unverified (nil score), NEVER silently default to 100%!
            if !dimFindings.isEmpty {
                return [
                    ScoredQualityCriterion(
                        id: "CRIT-\(dimension.rawValue.prefix(6).uppercased())-FND",
                        dimensionID: dimension.rawValue,
                        title: "\(dimension.displayName) reported findings",
                        measurementMethod: "finding_registry",
                        applicableScope: repoRoot,
                        weight: 1.0,
                        observedResult: "\(dimFindings.count) open finding(s)",
                        expectedResult: "0 P0/P1 findings",
                        evidenceReference: "OutcomeQualityFinding registry",
                        verificationStatus: baseStatus,
                        confidence: 0.65,
                        timestamp: timestamp
                    )
                ]
            }
            return [
                ScoredQualityCriterion(
                    id: "CRIT-\(dimension.rawValue.prefix(6).uppercased())-UNV",
                    dimensionID: dimension.rawValue,
                    title: "\(dimension.displayName) verification",
                    measurementMethod: "unexecuted",
                    applicableScope: repoRoot,
                    weight: 1.0,
                    observedResult: "No dedicated \(dimension.displayName.lowercased()) check executed in this run",
                    expectedResult: "Executed \(dimension.displayName.lowercased()) verification evidence",
                    evidenceReference: "No check executed",
                    verificationStatus: .unverified,
                    confidence: 0.0,
                    timestamp: timestamp
                )
            ]
        }
    }

    private func summarizeQualityDimensionsForDisplay(
        findings: [OutcomeQualityFinding],
        features: [FeatureMaturityRecord],
        filesInspected: Int,
        testFilesCount: Int,
        executedTestSummary: (passed: Int, failed: Int, command: String)?,
        executedBuildPassed: Bool?,
        evidenceCoverage: Double,
        hasRegression: Bool
    ) -> [MandatoryReleaseGateEvaluation] {
        let open = findings.filter { $0.status.isOpenOrActive }
        let p0Count = open.filter { $0.severity == .p0 }.count
        let critSec = open.filter { $0.primaryDimension == .security && ($0.severity == .p0 || $0.severity == .p1) }
        let critPriv = open.filter { $0.primaryDimension == .privacyAndDataGovernance && ($0.severity == .p0 || $0.severity == .p1) }
        let critData = open.filter { $0.primaryDimension == .dataArchitectureAndIntegrity && $0.severity == .p0 }
        let unvalidatedCritFeatures = features.filter { FeatureMaturityScoring.isCritical($0) && $0.maturity < .m4Validated }

        let functionalOutcome: GateCheckOutcome
        let functionalDetail: String
        if filesInspected == 0 {
            functionalOutcome = .unverified
            functionalDetail = "Repository not inspected"
        } else if p0Count > 0 {
            functionalOutcome = .failed
            functionalDetail = "\(p0Count) P0 finding(s) open"
        } else if let exec = executedTestSummary {
            functionalOutcome = exec.failed == 0 && exec.passed > 0 ? .passed : .failed
            functionalDetail = "\(exec.passed) passed, \(exec.failed) failed (\(exec.command))"
        } else {
            functionalOutcome = .unverified
            functionalDetail = "0 P0 static findings, but functional test suite not yet executed"
        }

        let regressionOutcome: GateCheckOutcome
        let regressionDetail: String
        let regressionEvidence: String
        if let exec = executedTestSummary {
            if exec.failed > 0 || hasRegression {
                regressionOutcome = .failed
                regressionDetail = "\(exec.failed) test failure(s) detected (\(exec.command))"
            } else if exec.passed > 0 {
                regressionOutcome = .passed
                regressionDetail = "\(exec.passed) test(s) executed & passed, 0 regressions"
            } else {
                regressionOutcome = .unverified
                regressionDetail = "Test command ran 0 tests"
            }
            regressionEvidence = exec.command
        } else if testFilesCount == 0 {
            regressionOutcome = .failed
            regressionDetail = "No automated test files detected"
            regressionEvidence = "Repository test discovery"
        } else {
            // Discovering test files alone does NOT pass regression testing!
            regressionOutcome = .unverified
            regressionDetail = "\(testFilesCount) test file(s) discovered, but test execution has not been verified"
            regressionEvidence = "Repository test discovery (unexecuted)"
        }

        let buildOutcome: GateCheckOutcome
        let buildDetail: String
        if let built = executedBuildPassed {
            buildOutcome = built ? .passed : .failed
            buildDetail = built ? "Build command succeeded" : "Build command failed"
        } else {
            buildOutcome = .unverified
            buildDetail = "Build not executed in this audit run"
        }

        return [
            MandatoryReleaseGateEvaluation(kind: .functionalCorrectness, outcome: functionalOutcome, blocking: true, detail: functionalDetail, evidenceReference: executedTestSummary?.command ?? "OutcomeQualityFinding registry"),
            MandatoryReleaseGateEvaluation(kind: .criticalSecurityFindings, outcome: filesInspected == 0 ? .unverified : (critSec.isEmpty ? .passed : .failed), blocking: true, detail: critSec.isEmpty ? "0 P0/P1 security findings" : "\(critSec.count) critical/high security finding(s)", evidenceReference: "SecretExposureTriageEngine"),
            MandatoryReleaseGateEvaluation(kind: .privacyViolations, outcome: filesInspected == 0 ? .unverified : (critPriv.isEmpty ? .passed : .failed), blocking: true, detail: critPriv.isEmpty ? "0 privacy violations" : "\(critPriv.count) privacy violation(s)", evidenceReference: "RealRepositoryAuditScanner"),
            MandatoryReleaseGateEvaluation(kind: .dataIntegrityAndIsolation, outcome: filesInspected == 0 ? .unverified : (critData.isEmpty ? .passed : .failed), blocking: true, detail: critData.isEmpty ? "Project isolation & data integrity verified" : "\(critData.count) data integrity blocker(s)", evidenceReference: "CanonicalProjectResolver"),
            MandatoryReleaseGateEvaluation(kind: .regressionTesting, outcome: regressionOutcome, blocking: true, detail: regressionDetail, evidenceReference: regressionEvidence),
            MandatoryReleaseGateEvaluation(kind: .buildReproducibility, outcome: buildOutcome, blocking: true, detail: buildDetail, evidenceReference: executedBuildPassed != nil ? "Build execution" : "Unverified"),
            MandatoryReleaseGateEvaluation(kind: .deploymentReadiness, outcome: evidenceCoverage >= 70.0 ? .passed : .unverified, blocking: false, detail: String(format: "Evidence coverage %.1f%% (threshold 70%%)", evidenceCoverage), evidenceReference: "Criteria verification"),
            MandatoryReleaseGateEvaluation(kind: .rollbackCapability, outcome: filesInspected > 0 ? .passed : .unverified, blocking: false, detail: "Git commit & worktree fingerprint recorded", evidenceReference: "Git provenance"),
            MandatoryReleaseGateEvaluation(kind: .criticalFeatureMaturity, outcome: features.isEmpty ? .unverified : (unvalidatedCritFeatures.isEmpty ? .passed : .failed), blocking: true, detail: unvalidatedCritFeatures.isEmpty ? "All critical features >= M4" : "\(unvalidatedCritFeatures.count) critical feature(s) below M4", evidenceReference: "FeatureMaturityRegistry"),
            MandatoryReleaseGateEvaluation(kind: .projectSpecificSafety, outcome: filesInspected == 0 ? .unverified : (p0Count == 0 ? .passed : .failed), blocking: true, detail: p0Count == 0 ? "0 P0 safety/security findings" : "Blocked by \(p0Count) open P0 finding(s)", evidenceReference: "VersionedProjectQualityProfile")
        ]
    }

    private func buildSeparatedMeasurements(
        dimensionRows: [QualityDimensionRowSummary],
        selectedDimensions: Set<QualityDimensionID>,
        overallScore: Double?,
        targetOverall: Double,
        reproducibleFeatureMaturityScore: Double?,
        featureReadinessPct: Double,
        features: [FeatureMaturityRecord],
        evidenceCoveragePct: Double,
        auditConfidencePct: Double,
        releaseStatus: ReleaseReadinessStatus,
        assessmentState: QualityAssessmentState,
        iterations: [QualityLoopIterationRecord],
        verifiedProgressIters: Int,
        stalledIters: Int,
        failedIters: Int,
        changeSinceBaseline: Double,
        resolvedCount: Int,
        plateaued: Bool,
        nextBestAction: NextBestActionRecommendation?,
        executedTestSummary: (passed: Int, failed: Int, command: String)?
    ) -> SeparatedQualityMeasurements {
        let engDimensions: Set<QualityDimensionID> = [
            .security, .codeQualityAndMaintainability, .reliabilityAndResilience,
            .privacyAndDataGovernance, .documentationAndDeveloperExperience,
            .testingAndVerification, .systemArchitecture, .dataArchitectureAndIntegrity,
            .performanceAndScalability, .operationalReadiness, .resourceAndCostEfficiency,
            .compatibilityAndPortability
        ]
        let assessedEngRows = dimensionRows.filter { engDimensions.contains($0.dimension) && $0.currentVerifiedScore != nil }
        let engWeightSum = assessedEngRows.reduce(0) { $0 + $1.weightPercent }
        let engScore: Double? = engWeightSum > 0
            ? ((assessedEngRows.reduce(0.0) { $0 + (($1.currentVerifiedScore ?? 0) * Double($1.weightPercent)) } / Double(engWeightSum)) * 10.0).rounded() / 10.0
            : nil
        let engMetric = MeasuredMetricSummary(
            score: engScore,
            target: targetOverall,
            state: engScore == nil ? .unverified : (assessedEngRows.count < engDimensions.intersection(selectedDimensions).count ? .partiallyAssessed : .verified),
            summary: engScore.map { String(format: "%.1f/100 across %d assessed engineering dimension(s)", $0, assessedEngRows.count) } ?? "No engineering dimensions assessed",
            calculation: MetricCalculationBreakdown(
                formula: "Σ(dim_score × dim_weight) / Σ(assessed_eng_weights)",
                inputsSummary: assessedEngRows.map { "\($0.dimension.shortName): \(String(format: "%.1f", $0.currentVerifiedScore ?? 0)) (w=\($0.weightPercent)%)" },
                evidenceReferences: ["RealRepositoryAuditScanner", "OutcomeQualityFinding registry"],
                verificationMethodology: "Normalized weighted average over strictly assessed engineering dimensions only; unexecuted dimensions excluded from denominator and tracked in Evidence Coverage."
            )
        )

        let funcRow = dimensionRows.first { $0.dimension == .functionalCorrectness }
        let funcMetric = MeasuredMetricSummary(
            score: funcRow?.currentVerifiedScore,
            target: funcRow?.targetScore ?? 90.0,
            state: funcRow?.currentVerifiedScore == nil ? .unverified : .verified,
            summary: executedTestSummary.map { "\($0.passed) passed / \($0.failed) failed" } ?? "Unverified — no functional tests executed",
            calculation: MetricCalculationBreakdown(
                formula: "Executed functional tests pass rate minus P0/P1 penalties",
                inputsSummary: funcRow?.criteria.map { "\($0.title): \($0.observedResult)" } ?? ["No criteria executed"],
                evidenceReferences: [executedTestSummary?.command ?? "No test execution recorded"],
                verificationMethodology: "Requires real test execution; test-file discovery alone never awards functional pass."
            )
        )

        let m4Plus = features.filter { $0.maturity >= .m4Validated }.count
        let critTotal = features.filter { FeatureMaturityScoring.isCritical($0) }.count
        let critReady = features.filter { FeatureMaturityScoring.isCritical($0) && $0.maturity >= .m4Validated }.count
        let productCompletenessScore: Double? = features.isEmpty ? nil : ((featureReadinessPct * 0.6 + (reproducibleFeatureMaturityScore ?? 0) * 0.4) * 10.0).rounded() / 10.0
        let productMetric = MeasuredMetricSummary(
            score: productCompletenessScore,
            target: 85.0,
            state: features.isEmpty ? .notAssessed : (critReady == critTotal ? .verified : .partiallyAssessed),
            summary: features.isEmpty ? "No features discovered" : "\(m4Plus)/\(features.count) features M4+ (\(critReady)/\(critTotal) critical M4+)",
            calculation: MetricCalculationBreakdown(
                formula: "0.6 × (M4+_count / total_features × 100) + 0.4 × weighted_feature_maturity_score",
                inputsSummary: [
                    "M4+ ratio: \(String(format: "%.1f", featureReadinessPct))% (\(m4Plus)/\(features.count))",
                    "Critical features M4+: \(critReady)/\(critTotal)",
                    "Weighted maturity: \(reproducibleFeatureMaturityScore.map { String(format: "%.1f", $0) } ?? "—")"
                ],
                evidenceReferences: ["FeatureMaturityRegistry"],
                verificationMethodology: "Combines M4+ production-readiness ratio with criticality-weighted M0–M5 maturity."
            )
        )

        let maturityMetric = MeasuredMetricSummary(
            score: reproducibleFeatureMaturityScore,
            target: 85.0,
            state: features.isEmpty ? .notAssessed : .verified,
            summary: features.isEmpty ? "No features registered" : String(format: "%.1f/100 weighted (M4+: %.1f%%)", reproducibleFeatureMaturityScore ?? 0, featureReadinessPct),
            calculation: MetricCalculationBreakdown(
                formula: "Σ(M_points × criticality_weight) / Σ(criticality_weight), M0=0 M1=20 M2=40 M3=60 M4=85 M5=100; Critical=3x High=2x Standard=1x",
                inputsSummary: [
                    "M5: \(features.filter { $0.maturity == .m5ProductionReady }.count)",
                    "M4: \(features.filter { $0.maturity == .m4Validated }.count)",
                    "M2–M3: \(features.filter { $0.maturity == .m2Partial || $0.maturity == .m3Functional }.count)",
                    "M0–M1: \(features.filter { $0.maturity == .m0Concept || $0.maturity == .m1Prototype }.count)"
                ],
                evidenceReferences: ["FeatureMaturityRegistry (commit-keyed)"],
                verificationMethodology: "Deterministic criticality-weighted average over documented M0–M5 criteria."
            )
        )

        let assessedCount = dimensionRows.filter { $0.currentVerifiedScore != nil }.count
        let evCovMetric = MeasuredMetricSummary(
            score: evidenceCoveragePct,
            target: 80.0,
            state: evidenceCoveragePct >= 80.0 ? .verified : (evidenceCoveragePct > 0 ? .partiallyAssessed : .unverified),
            summary: "\(assessedCount)/\(selectedDimensions.count) selected dimension(s) with executed evidence",
            calculation: MetricCalculationBreakdown(
                formula: "Σ(dimension_evidence_coverage × dim_weight) / Σ(selected_applicable_weights)",
                inputsSummary: dimensionRows.filter { selectedDimensions.contains($0.dimension) }.map {
                    "\($0.dimension.shortName): \(Int($0.evidenceCoveragePercent))% (w=\($0.weightPercent)%)"
                },
                evidenceReferences: ["ScoredQualityCriterion verification statuses"],
                verificationMethodology: "Measures what share of selected weighted criteria actually executed checks; distinct from pass rate and confidence."
            )
        )

        let confMetric = MeasuredMetricSummary(
            score: auditConfidencePct,
            target: 80.0,
            state: auditConfidencePct >= 75.0 ? .verified : (auditConfidencePct > 0 ? .partiallyAssessed : .unverified),
            summary: String(format: "%.1f%% weighted confidence · State: %@", auditConfidencePct, assessmentState.rawValue),
            calculation: MetricCalculationBreakdown(
                formula: "Σ(criterion_confidence × dim_weight) / Σ(selected_applicable_weights)",
                inputsSummary: [
                    "Assessed dimensions: \(assessedCount)/\(selectedDimensions.count)",
                    "Unexecuted dimensions contribute 0.0 confidence",
                    "Test discovery without execution capped at 0.45 confidence"
                ],
                evidenceReferences: ["QualityScoringIntegrityValidator"],
                verificationMethodology: "Penalizes unexecuted dimensions and discovery-only checks; distinct from evidence coverage."
            )
        )

        let impLabel: String
        if iterations.isEmpty {
            impLabel = "No iterations yet"
        } else if plateaued {
            impLabel = "Stalled (\(stalledIters) no-progress loop(s))"
        } else if verifiedProgressIters > 0 {
            impLabel = "Effective (\(verifiedProgressIters)/\(iterations.count) verified progress)"
        } else {
            impLabel = "Ineffective (0 verified progress across \(iterations.count) loop(s))"
        }

        let impSummary = ImprovementEffectivenessSummary(
            totalIterations: iterations.count,
            verifiedProgressIterations: verifiedProgressIters,
            stalledIterations: stalledIters,
            failedIterations: failedIters,
            netVerifiedScoreDelta: changeSinceBaseline,
            verifiedFindingsClosed: resolvedCount,
            featureMaturityPromotions: 0,
            isStalled: plateaued,
            effectivenessLabel: impLabel,
            recommendation: plateaued
                ? "Loop stalled with no measurable progress — stop repeating identical audits and execute top prioritized remediation: \(nextBestAction?.title ?? "Replan verification strategy")."
                : (nextBestAction.map { "Next highest-impact action: \($0.title)" } ?? "Baseline healthy.")
        )

        _ = overallScore
        return SeparatedQualityMeasurements(
            engineeringQuality: engMetric,
            functionalCorrectness: funcMetric,
            productCompleteness: productMetric,
            featureMaturity: maturityMetric,
            evidenceCoverage: evCovMetric,
            auditConfidence: confMetric,
            releaseReadiness: releaseStatus,
            improvementEffectiveness: impSummary
        )
    }

    /// 10-step controlled autonomous improvement iteration (Workstream 6):
    /// Detects stalled/repetitive loops and refuses to classify no-progress runs as successful.
    public func runControlledImprovementIteration(
        projectPath: String,
        workerID: String,
        modelUsed: String,
        worktreePath: String? = nil,
        changesProduced: [String],
        executedTestSummary: (passed: Int, failed: Int, command: String)?,
        executedBuildPassed: Bool?,
        executionSeconds: Double,
        costUSD: Double,
        tokensUsed: Int = 0
    ) async -> (snapshot: OutcomeQualityCommandCenterSnapshot, shouldContinue: Bool, rationale: String) {
        let baseline = latestSnapshot(forProjectPath: projectPath)
        let topAction = baseline?.nextBestActions.first
        let goalSummary = topAction.map { "Remediate [\($0.sourceKind.rawValue)] \($0.title) in worktree \(worktreePath ?? "isolated")" }
            ?? "Verify quality baseline and unresolved gates"

        let updated = await evaluateProject(
            projectPath: projectPath,
            executionMode: .continuousQualityImprovement,
            goalText: goalSummary,
            executionCostUSD: costUSD,
            executionSeconds: executionSeconds,
            modelUsed: modelUsed,
            machineUsed: workerID,
            tokensUsed: tokensUsed,
            executedTestSummary: executedTestSummary,
            executedBuildPassed: executedBuildPassed,
            recordIteration: true
        )

        let lastStage = updated.iterations.last?.lifecycleStage ?? .noMeasurableProgress
        let stalled = updated.goalProgress.stopReason == .consecutiveNoImprovement
            || updated.goalProgress.stopReason == .duplicatePromptRejected
            || updated.improvementVelocityCard.hasPlateaued

        if updated.goalProgress.stopReason == .targetAchieved {
            return (updated, false, "Target quality and all mandatory release gates verified.")
        }
        if stalled || lastStage == .failed {
            return (updated, false, "Stopped/replan required: \(updated.goalProgress.stopReason?.rawValue ?? lastStage.rawValue) — no measurable progress established.")
        }
        if changesProduced.isEmpty && lastStage == .noMeasurableProgress {
            return (updated, false, "Stopped: iteration produced zero code changes and zero verified improvement.")
        }
        return (updated, true, "Iteration recorded (\(lastStage.rawValue)); next action: \(updated.nextBestActions.first?.title ?? "Verify gates").")
    }
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let divisor = pow(10.0, Double(places))
        return (self * divisor).rounded() / divisor
    }
}
