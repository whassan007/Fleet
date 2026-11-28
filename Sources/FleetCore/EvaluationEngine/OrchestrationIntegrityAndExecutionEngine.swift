import Foundation

// MARK: - Phase 18 & 21: Orchestration Integrity Scorecard

public struct OrchestrationIntegrityMetricRow: Codable, Sendable, Equatable, Identifiable {
    public var id: String { metricName }
    public let metricName: String
    public let target: String
    public let baselineValue: String
    public let currentValue: String
    public let passed: Bool

    public init(metricName: String, target: String, baselineValue: String, currentValue: String, passed: Bool) {
        self.metricName = metricName
        self.target = target
        self.baselineValue = baselineValue
        self.currentValue = currentValue
        self.passed = passed
    }
}

public struct OrchestrationIntegrityScorecard: Codable, Sendable, Equatable {
    public let buildCommitSHA: String
    public let configurationFingerprint: String
    public let metrics: [OrchestrationIntegrityMetricRow]

    public init(buildCommitSHA: String, configurationFingerprint: String, metrics: [OrchestrationIntegrityMetricRow]) {
        self.buildCommitSHA = buildCommitSHA
        self.configurationFingerprint = configurationFingerprint
        self.metrics = metrics
    }

    /// Builds the scorecard from a measured integrity run. There is no stored pre-fix baseline,
    /// so `baselineValue` is "n/a" rather than an invented number.
    public static func computed(from run: EndToEndIntegrityRunResult) -> OrchestrationIntegrityScorecard {
        let m = run.dashboardMetrics
        func count(_ name: String, _ value: Int) -> OrchestrationIntegrityMetricRow {
            OrchestrationIntegrityMetricRow(metricName: name, target: "0", baselineValue: "n/a",
                                            currentValue: "\(value)", passed: value == 0)
        }
        func pct(_ name: String, _ value: Double) -> OrchestrationIntegrityMetricRow {
            OrchestrationIntegrityMetricRow(metricName: name, target: "100%", baselineValue: "n/a",
                                            currentValue: String(format: "%.1f%%", value), passed: value >= 100)
        }
        return OrchestrationIntegrityScorecard(
            buildCommitSHA: run.inventory.commitSHA,
            configurationFingerprint: run.envelope.configurationFingerprint,
            metrics: [
                count("Invalid CLI configurations reaching execution", m.invalidCLIConfigsReachingExecution),
                pct("Verified repository identity coverage", m.verifiedRepositoryIdentityCoveragePercent),
                pct("Valid existing-component task paths", m.validExistingComponentTaskPathsPercent),
                pct("Verified evidence references", m.verifiedEvidenceReferencesPercent),
                count("Unsupported claims presented as verified", m.unsupportedClaimsPresentedAsVerified),
                count("Contradictory findings in published reports", m.contradictoryFindingsPublished),
                count("Duplicate final reports", m.duplicateFinalReports),
                count("Completed execution tasks without required evidence", m.completedTasksWithoutRequiredEvidence),
                count("Unapproved fallback invocations", m.unapprovedFallbackInvocations),
                count("Cross-project contamination", m.crossProjectContaminationCount),
                pct("Reproducible quality score calculations", m.reproducibleQualityScoresPercent),
                count("Incorrect error classification in regression tests", m.incorrectErrorClassifications)
            ]
        )
    }
}
