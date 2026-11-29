import CryptoKit
import Foundation

// MARK: - Canonical Assessment States (Workstream 4)

public enum QualityAssessmentState: String, Codable, Sendable, CaseIterable, Equatable {
    case notAssessed = "Not Assessed"
    case running = "Running"
    case partiallyAssessed = "Partially Assessed"
    case unverified = "Unverified"
    case inconsistent = "Inconsistent"
    case verified = "Verified"
    case failed = "Failed"
    case stale = "Stale"

    public var isPublishableAsVerified: Bool {
        self == .verified
    }
}

// MARK: - Separated Quality Measurements (Workstream 3)

public struct MetricCalculationBreakdown: Codable, Sendable, Equatable {
    public var formula: String
    public var inputsSummary: [String]
    public var evidenceReferences: [String]
    public var verificationMethodology: String

    public init(
        formula: String,
        inputsSummary: [String] = [],
        evidenceReferences: [String] = [],
        verificationMethodology: String = ""
    ) {
        self.formula = formula
        self.inputsSummary = inputsSummary
        self.evidenceReferences = evidenceReferences
        self.verificationMethodology = verificationMethodology
    }
}

public struct MeasuredMetricSummary: Codable, Sendable, Equatable {
    public var score: Double?
    public var target: Double?
    public var state: QualityAssessmentState
    public var summary: String
    public var calculation: MetricCalculationBreakdown

    public init(
        score: Double?,
        target: Double? = nil,
        state: QualityAssessmentState,
        summary: String,
        calculation: MetricCalculationBreakdown
    ) {
        self.score = score
        self.target = target
        self.state = state
        self.summary = summary
        self.calculation = calculation
    }
}

public struct ImprovementEffectivenessSummary: Codable, Sendable, Equatable {
    public var totalIterations: Int
    public var verifiedProgressIterations: Int
    public var stalledIterations: Int
    public var failedIterations: Int
    public var netVerifiedScoreDelta: Double
    public var verifiedFindingsClosed: Int
    public var featureMaturityPromotions: Int
    public var isStalled: Bool
    public var effectivenessLabel: String
    public var recommendation: String

    public init(
        totalIterations: Int = 0,
        verifiedProgressIterations: Int = 0,
        stalledIterations: Int = 0,
        failedIterations: Int = 0,
        netVerifiedScoreDelta: Double = 0,
        verifiedFindingsClosed: Int = 0,
        featureMaturityPromotions: Int = 0,
        isStalled: Bool = false,
        effectivenessLabel: String = "No iterations yet",
        recommendation: String = "Run baseline assessment to establish verifiable starting state."
    ) {
        self.totalIterations = totalIterations
        self.verifiedProgressIterations = verifiedProgressIterations
        self.stalledIterations = stalledIterations
        self.failedIterations = failedIterations
        self.netVerifiedScoreDelta = netVerifiedScoreDelta
        self.verifiedFindingsClosed = verifiedFindingsClosed
        self.featureMaturityPromotions = featureMaturityPromotions
        self.isStalled = isStalled
        self.effectivenessLabel = effectivenessLabel
        self.recommendation = recommendation
    }
}

public struct SeparatedQualityMeasurements: Codable, Sendable, Equatable {
    public var engineeringQuality: MeasuredMetricSummary
    public var functionalCorrectness: MeasuredMetricSummary
    public var productCompleteness: MeasuredMetricSummary
    public var featureMaturity: MeasuredMetricSummary
    public var evidenceCoverage: MeasuredMetricSummary
    public var auditConfidence: MeasuredMetricSummary
    public var releaseReadiness: QualityReadinessDisplayStatus
    public var improvementEffectiveness: ImprovementEffectivenessSummary

    public init(
        engineeringQuality: MeasuredMetricSummary,
        functionalCorrectness: MeasuredMetricSummary,
        productCompleteness: MeasuredMetricSummary,
        featureMaturity: MeasuredMetricSummary,
        evidenceCoverage: MeasuredMetricSummary,
        auditConfidence: MeasuredMetricSummary,
        releaseReadiness: QualityReadinessDisplayStatus,
        improvementEffectiveness: ImprovementEffectivenessSummary
    ) {
        self.engineeringQuality = engineeringQuality
        self.functionalCorrectness = functionalCorrectness
        self.productCompleteness = productCompleteness
        self.featureMaturity = featureMaturity
        self.evidenceCoverage = evidenceCoverage
        self.auditConfidence = auditConfidence
        self.releaseReadiness = releaseReadiness
        self.improvementEffectiveness = improvementEffectiveness
    }
}

// MARK: - Remediation Action Source & Policy Versioning

public enum RemediationActionSource: String, Codable, Sendable, Equatable {
    case finding = "Finding"
    case releaseGate = "Release Gate"
    case featureMaturity = "Feature Maturity"
    case integrityViolation = "Integrity Violation"
}

public struct ScoringPolicyMigrationInfo: Codable, Sendable, Equatable {
    public var policyVersion: String
    public var previousVersion: String
    public var migrationSummary: String

    public static let v3 = ScoringPolicyMigrationInfo(
        policyVersion: "3.0.0",
        previousVersion: "2.0.0",
        migrationSummary: "v3.0.0 enforces strict evidence-backed scoring: unexecuted dimensions remain Unverified (nil) instead of defaulting to 100%, feature maturity is computed from criticality-weighted M0–M5 criteria rather than a 50% placeholder, evidence coverage is separated from audit confidence, and every failed mandatory release gate generates a prioritized remediation action."
    )
}

// MARK: - Deterministic Feature Maturity Scoring (Workstream 5)

public enum FeatureMaturityScoring {
    /// Documented deterministic point value per maturity level (M0–M5).
    public static func points(for level: FeatureMaturityLevel) -> Double {
        switch level {
        case .m0Concept: 0.0
        case .m1Prototype: 20.0
        case .m2Partial: 40.0
        case .m3Functional: 60.0
        case .m4Validated: 85.0
        case .m5ProductionReady: 100.0
        }
    }

    /// Criticality weight used for reproducible weighted maturity scoring.
    public static func criticalityWeight(for criticality: String) -> Double {
        switch criticality.lowercased() {
        case "critical": 3.0
        case "high": 2.0
        default: 1.0
        }
    }

    public static func isCritical(_ feature: FeatureMaturityRecord) -> Bool {
        feature.criticality.caseInsensitiveCompare("Critical") == .orderedSame
    }

    /// Reproducible criticality-weighted maturity score in [0, 100], or nil if no features exist.
    public static func computeWeightedScore(features: [FeatureMaturityRecord]) -> Double? {
        guard !features.isEmpty else { return nil }
        var numerator = 0.0
        var denominator = 0.0
        for f in features {
            let w = criticalityWeight(for: f.criticality)
            numerator += points(for: f.maturity) * w
            denominator += w
        }
        guard denominator > 0 else { return nil }
        return ((numerator / denominator) * 10.0).rounded() / 10.0
    }

    /// Ratio of features at M4 or higher in [0, 100].
    public static func computeM4PlusRatioPercent(features: [FeatureMaturityRecord]) -> Double {
        guard !features.isEmpty else { return 0.0 }
        let ready = features.filter { $0.maturity >= .m4Validated }.count
        return ((Double(ready) / Double(features.count)) * 1000.0).rounded() / 10.0
    }
}

// MARK: - Deterministic Scoring Integrity Validator (Workstream 4)

public struct QualityIntegrityValidationReport: Codable, Sendable, Equatable {
    public var isValid: Bool
    public var resultingState: QualityAssessmentState
    public var violations: [String]
    public var warnings: [String]
    public var recomputedOverallScore: Double?
    public var normalizedWeightSumPercent: Double

    public init(
        isValid: Bool,
        resultingState: QualityAssessmentState,
        violations: [String] = [],
        warnings: [String] = [],
        recomputedOverallScore: Double? = nil,
        normalizedWeightSumPercent: Double = 0.0
    ) {
        self.isValid = isValid
        self.resultingState = resultingState
        self.violations = violations
        self.warnings = warnings
        self.recomputedOverallScore = recomputedOverallScore
        self.normalizedWeightSumPercent = normalizedWeightSumPercent
    }
}

public enum QualityScoringIntegrityValidator {
    /// Deterministic pre-publication validator enforcing all 12 mandatory scoring integrity rules.
    public static func validate(
        profile: VersionedProjectQualityProfile,
        selectedDimensions: Set<QualityDimensionID>,
        dimensionRows: [QualityDimensionRowSummary],
        reportedOverallScore: Double?,
        evidenceCoveragePercent: Double,
        auditConfidencePercent: Double,
        features: [FeatureMaturityRecord],
        reportedFeatureMaturityScore: Double?,
        releaseGates: [QualityCheckDisplayItem],
        releaseReadiness: QualityReadinessDisplayStatus,
        nextBestActions: [NextBestActionRecommendation],
        inspectedFilesCount: Int,
        modelExecutionFailed: Bool,
        isStaleForCurrentHead: Bool
    ) -> QualityIntegrityValidationReport {
        var violations: [String] = []
        var warnings: [String] = []

        // Rule 1: Profile total weights must sum to 100%.
        let profileTotalWeight = profile.totalWeightPercent
        if profileTotalWeight != 100 {
            violations.append("Profile '\(profile.title)' dimension weights total \(profileTotalWeight)% instead of 100%.")
        }

        // Check normalized weights across selected applicable dimensions.
        let applicableRows = dimensionRows.filter {
            selectedDimensions.contains($0.dimension) && $0.status != .notApplicable
        }
        let rawSelectedWeight = applicableRows.reduce(0) { $0 + $1.weightPercent }
        let assessedRows = applicableRows.filter { $0.currentVerifiedScore != nil }
        let assessedWeight = assessedRows.reduce(0) { $0 + $1.weightPercent }

        var normalizedWeightSum = 0.0
        var recomputedOverall: Double? = nil
        if assessedWeight > 0 {
            var weighted = 0.0
            for row in assessedRows {
                let normW = (Double(row.weightPercent) / Double(assessedWeight)) * 100.0
                normalizedWeightSum += normW
                if let s = row.currentVerifiedScore {
                    weighted += s * (normW / 100.0)
                }
            }
            recomputedOverall = (weighted * 10.0).rounded() / 10.0
            if abs(normalizedWeightSum - 100.0) > 0.05 {
                violations.append("Normalized assessed dimension weights sum to \(String(format: "%.2f", normalizedWeightSum))% instead of 100%.")
            }
        }

        // Rule 2: Overall score must be reproducible from dimension scores and weights.
        if let reported = reportedOverallScore, let recomputed = recomputedOverall {
            if abs(reported - recomputed) > 0.2 {
                violations.append("Overall score \(reported) is not reproducible from dimension scores & weights (expected \(recomputed)).")
            }
        } else if reportedOverallScore != nil && recomputedOverall == nil {
            violations.append("Overall score \(reportedOverallScore!) reported with zero assessed dimensions.")
        }

        // Rules 3 & 4: Missing evidence must remain unknown/unverified; unexecuted checks never receive passing scores.
        for row in applicableRows {
            let unexecutedPass = row.criteria.contains {
                $0.verificationStatus == .verifiedPass && ($0.evidenceReference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || $0.confidence <= 0)
            }
            if unexecutedPass {
                violations.append("Dimension '\(row.dimension.displayName)' contains a passing criterion without verifiable evidence or positive confidence.")
            }
            if row.criteria.isEmpty && row.currentVerifiedScore != nil {
                violations.append("Dimension '\(row.dimension.displayName)' reports a numeric score without executed criteria.")
            }
            let allUnverified = !row.criteria.isEmpty && row.criteria.allSatisfy { $0.verificationStatus == .unverified }
            if allUnverified && row.currentVerifiedScore != nil {
                violations.append("Dimension '\(row.dimension.displayName)' has only unverified criteria but reported a numeric score.")
            }
            // Check duplicate criterion IDs (prevent double-counted verification).
            let uniqueIDs = Set(row.criteria.map(\.id))
            if uniqueIDs.count != row.criteria.count {
                violations.append("Dimension '\(row.dimension.displayName)' contains duplicate criterion verification entries.")
            }
        }

        // Rule 6: Feature maturity score must be reproducible from documented maturity criteria.
        let expectedMaturity = FeatureMaturityScoring.computeWeightedScore(features: features)
        if let repMat = reportedFeatureMaturityScore, let expMat = expectedMaturity, abs(repMat - expMat) > 0.2 {
            violations.append("Feature maturity score \(repMat) does not match reproducible M0–M5 weighted score \(expMat).")
        }

        // Rule 8: Failed mandatory gates must prevent release approval.
        let failedMandatoryGates = releaseGates.filter { $0.blocking && $0.outcome == .failed }
        if !failedMandatoryGates.isEmpty && releaseReadiness == .ready {
            violations.append("Release readiness cannot be Ready while \(failedMandatoryGates.count) mandatory gate(s) failed.")
        }

        // Rule 9: Every failed mandatory gate must generate or reference a remediation action.
        if !failedMandatoryGates.isEmpty && nextBestActions.isEmpty {
            violations.append("Release is blocked by \(failedMandatoryGates.count) failed mandatory gate(s), but zero remediation actions were generated.")
        }
        for gate in failedMandatoryGates {
            let hasAction = nextBestActions.contains {
                $0.blocksRelease && ($0.relatedGateKind == gate.kind || $0.title.localizedCaseInsensitiveContains(gate.kind.rawValue))
            }
            if !hasAction {
                violations.append("Failed mandatory gate '\(gate.kind.rawValue)' has no linked remediation action.")
            }
        }

        // Detect high engineering score vs low product maturity discrepancy (explicit warning, not silent).
        if let eng = reportedOverallScore, eng >= 80.0, !features.isEmpty {
            let m4Ratio = FeatureMaturityScoring.computeM4PlusRatioPercent(features: features)
            if m4Ratio < 50.0 {
                warnings.append(
                    String(format: "Score-maturity divergence: engineering dimensions average %.1f/100, but only %.1f%% of features (%d/%d) are M4+ validated.",
                           eng, m4Ratio, features.filter { $0.maturity >= .m4Validated }.count, features.count)
                )
            }
        }

        let unassessedCount = applicableRows.count - assessedRows.count
        if unassessedCount > 0 && inspectedFilesCount > 0 {
            warnings.append("\(unassessedCount) of \(applicableRows.count) selected quality dimension(s) have no executed verification evidence and remain Unverified.")
        }
        if auditConfidencePercent < 50.0 && inspectedFilesCount > 0 {
            warnings.append(String(format: "Low audit confidence (%.1f%%): run automated tests and deep domain checks to verify unassessed dimensions.", auditConfidencePercent))
        }
        if isStaleForCurrentHead {
            warnings.append("Assessment was produced for an earlier commit or working tree and is Stale for the current HEAD.")
        }

        // Rule 12: Determine authoritative QualityAssessmentState (never publish inconsistent/partial/failed as Verified).
        let state: QualityAssessmentState
        if modelExecutionFailed {
            state = .failed
        } else if !violations.isEmpty {
            state = .inconsistent
        } else if inspectedFilesCount == 0 || applicableRows.isEmpty {
            state = .notAssessed
        } else if isStaleForCurrentHead {
            state = .stale
        } else if assessedRows.isEmpty {
            state = .unverified
        } else if unassessedCount > 0 || evidenceCoveragePercent < 80.0 || releaseGates.contains(where: { $0.blocking && $0.outcome == .unverified }) {
            state = .partiallyAssessed
        } else {
            state = .verified
        }

        _ = rawSelectedWeight
        return QualityIntegrityValidationReport(
            isValid: violations.isEmpty,
            resultingState: state,
            violations: violations,
            warnings: warnings,
            recomputedOverallScore: recomputedOverall,
            normalizedWeightSumPercent: (normalizedWeightSum * 10.0).rounded() / 10.0
        )
    }
}
