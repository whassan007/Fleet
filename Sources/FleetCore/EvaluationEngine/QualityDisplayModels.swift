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

// MARK: - 3. Evidence-Based Scoring DTOs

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
                mandatorySafetyRules: ["Operational Design Domain safety envelope verified", "Deterministic replay check"]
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

// MARK: - 6. Next Best Action Display DTO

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
    public var relatedGateKind: QualityCheckDisplayKind? = nil
    public var relatedFeatureID: String? = nil
    public var dependencyCount: Int = 0
}

// MARK: - 7. Goal-Oriented Improvement & Visual Loop Observatory DTOs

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
    case targetAchieved = "Quality target and mandatory checks achieved"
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

// MARK: - 8. Quality Check Display Models

public enum QualityReadinessDisplayStatus: String, Codable, Sendable, Equatable {
    case ready = "Ready"
    case conditional = "Conditional"
    case blocked = "Blocked"
    case unverified = "Unverified"
}

public enum QualityCheckDisplayKind: String, Codable, Sendable, CaseIterable, Identifiable {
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

public struct QualityCheckDisplayItem: Codable, Sendable, Equatable, Identifiable {
    public var id: String { kind.rawValue }
    public var kind: QualityCheckDisplayKind
    public var outcome: GateCheckOutcome
    public var blocking: Bool
    public var detail: String
    public var evidenceReference: String

    public init(
        kind: QualityCheckDisplayKind,
        outcome: GateCheckOutcome,
        blocking: Bool,
        detail: String,
        evidenceReference: String
    ) {
        self.kind = kind
        self.outcome = outcome
        self.blocking = blocking
        self.detail = detail
        self.evidenceReference = evidenceReference
    }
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

public struct QualityReadinessDisplayCardData: Codable, Sendable, Equatable {
    public var status: QualityReadinessDisplayStatus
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
    public var readinessDisplayCard: QualityReadinessDisplayCardData
    public var executionEfficiencyCard: ExecutionEfficiencyCardData
    public var dimensionRows: [QualityDimensionRowSummary]
    public var findings: [OutcomeQualityFinding]
    public var features: [FeatureMaturityRecord]
    public var iterations: [QualityLoopIterationRecord]
    public var qualityChecks: [QualityCheckDisplayItem]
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
