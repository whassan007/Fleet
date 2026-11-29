import Foundation

/// Serializable summary written alongside `index.html` as `summary.json`.
public struct QualityAssessmentReportSummary: Codable, Sendable, Equatable {
    public var projectID: String
    public var projectDisplayName: String
    public var repositoryRoot: String
    public var branch: String
    public var commitSHA: String
    public var runID: String
    public var depth: QualityAssessmentDepth
    public var generatedAt: Date
    public var readinessDisplay: QualityReadinessDisplayStatus
    public var overallScore: Double?
    public var targetScore: Double
    public var baselineScore: Double?
    public var evidenceCoveragePercent: Double
    public var measuredDimensionsCount: Int
    public var totalDimensionsCount: Int
    public var unresolvedP0Count: Int
    public var unresolvedP1Count: Int
    public var openFindingsCount: Int
    public var totalFindingsCount: Int
    public var passedGatesCount: Int
    public var failedGatesCount: Int
    public var unverifiedGatesCount: Int
    public var inspectedFilesCount: Int
    public var excludedFilesCount: Int
    public var dimensionScores: [String: Double]
    public var unmeasuredDimensions: [String]
    public var pipeline: QualityPipelineRun

    public init(
        snapshot: OutcomeQualityCommandCenterSnapshot,
        pipeline: QualityPipelineRun,
        projectID: String
    ) {
        self.projectID = projectID
        self.projectDisplayName = snapshot.projectDisplayName.isEmpty
            ? (pipeline.projectName.isEmpty ? projectID : pipeline.projectName)
            : snapshot.projectDisplayName
        self.repositoryRoot = snapshot.provenance.repositoryRoot.isEmpty
            ? pipeline.projectPath
            : snapshot.provenance.repositoryRoot
        self.branch = snapshot.provenance.branch.isEmpty ? "unknown" : snapshot.provenance.branch
        let sha = !pipeline.commitSHA.isEmpty ? pipeline.commitSHA : snapshot.provenance.commitSHA
        self.commitSHA = sha.isEmpty ? "unknown" : sha
        self.runID = !pipeline.runID.isEmpty ? pipeline.runID : snapshot.provenance.auditRunID
        self.depth = pipeline.depth
        self.generatedAt = pipeline.finishedAt ?? pipeline.startedAt
        self.readinessDisplay = snapshot.readinessDisplayCard.status
        self.overallScore = snapshot.overallQualityCard.currentVerifiedScore
        self.targetScore = snapshot.overallQualityCard.targetScore
        self.baselineScore = snapshot.overallQualityCard.baselineScore
        self.evidenceCoveragePercent = snapshot.overallQualityCard.evidenceCoveragePercent

        var measuredScores: [String: Double] = [:]
        var unmeasured: [String] = []
        for row in snapshot.dimensionRows {
            if let score = row.currentVerifiedScore {
                measuredScores[row.dimension.rawValue] = score
            } else {
                unmeasured.append(row.dimension.rawValue)
            }
        }
        self.measuredDimensionsCount = measuredScores.count
        self.totalDimensionsCount = snapshot.dimensionRows.count
        self.dimensionScores = measuredScores
        self.unmeasuredDimensions = unmeasured

        self.unresolvedP0Count = snapshot.criticalBlockersCard.unresolvedP0Count
        self.unresolvedP1Count = snapshot.criticalBlockersCard.unresolvedP1Count
        self.openFindingsCount = snapshot.findings.filter { $0.status.isOpenOrActive }.count
        self.totalFindingsCount = snapshot.findings.count
        self.passedGatesCount = snapshot.qualityChecks.filter { $0.outcome == .passed }.count
        self.failedGatesCount = snapshot.qualityChecks.filter { $0.outcome == .failed }.count
        self.unverifiedGatesCount = snapshot.qualityChecks.filter { $0.outcome == .unverified }.count
        self.inspectedFilesCount = snapshot.inspectedFilesCount
        self.excludedFilesCount = snapshot.excludedFilesCount
        self.pipeline = pipeline
    }

    private enum CodingKeys: String, CodingKey {
        case projectID
        case projectDisplayName
        case repositoryRoot
        case branch
        case commitSHA
        case runID
        case depth
        case generatedAt
        case readinessDisplay
        case overallScore
        case targetScore
        case baselineScore
        case evidenceCoveragePercent
        case measuredDimensionsCount
        case totalDimensionsCount
        case unresolvedP0Count
        case unresolvedP1Count
        case openFindingsCount
        case totalFindingsCount
        case passedGatesCount
        case failedGatesCount
        case unverifiedGatesCount
        case inspectedFilesCount
        case excludedFilesCount
        case dimensionScores
        case unmeasuredDimensions
        case pipeline
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(projectID, forKey: .projectID)
        try container.encode(projectDisplayName, forKey: .projectDisplayName)
        try container.encode(repositoryRoot, forKey: .repositoryRoot)
        try container.encode(branch, forKey: .branch)
        try container.encode(commitSHA, forKey: .commitSHA)
        try container.encode(runID, forKey: .runID)
        try container.encode(depth, forKey: .depth)
        try container.encode(generatedAt, forKey: .generatedAt)
        try container.encode(readinessDisplay, forKey: .readinessDisplay)
        try container.encode(overallScore, forKey: .overallScore)
        try container.encode(targetScore, forKey: .targetScore)
        try container.encode(baselineScore, forKey: .baselineScore)
        try container.encode(evidenceCoveragePercent, forKey: .evidenceCoveragePercent)
        try container.encode(measuredDimensionsCount, forKey: .measuredDimensionsCount)
        try container.encode(totalDimensionsCount, forKey: .totalDimensionsCount)
        try container.encode(unresolvedP0Count, forKey: .unresolvedP0Count)
        try container.encode(unresolvedP1Count, forKey: .unresolvedP1Count)
        try container.encode(openFindingsCount, forKey: .openFindingsCount)
        try container.encode(totalFindingsCount, forKey: .totalFindingsCount)
        try container.encode(passedGatesCount, forKey: .passedGatesCount)
        try container.encode(failedGatesCount, forKey: .failedGatesCount)
        try container.encode(unverifiedGatesCount, forKey: .unverifiedGatesCount)
        try container.encode(inspectedFilesCount, forKey: .inspectedFilesCount)
        try container.encode(excludedFilesCount, forKey: .excludedFilesCount)
        try container.encode(dimensionScores, forKey: .dimensionScores)
        try container.encode(unmeasuredDimensions, forKey: .unmeasuredDimensions)
        try container.encode(pipeline, forKey: .pipeline)
    }
}

/// Generates self-contained HTML quality assessment reports and persists run artifacts on disk.
public enum QualityAssessmentReportWriter {

    /// Root directory for all quality reports (`<FleetStorage.defaultDirectory>/reports`).
    public static func reportsRoot() -> URL {
        FleetStorage.defaultDirectory.appendingPathComponent("reports", isDirectory: true)
    }

    /// Writes `<root>/<sanitized projectID>/quality/<yyyy-MM-dd-HHmmss>-<shortSHA>/index.html`
    /// and `summary.json`, then atomically replaces `<root>/<sanitized projectID>/quality/latest/`
    /// with a copy. Returns the timestamped `index.html` URL.
    @discardableResult
    public static func write(
        snapshot: OutcomeQualityCommandCenterSnapshot,
        pipeline: QualityPipelineRun,
        projectID: String,
        rootDirectory: URL = QualityAssessmentReportWriter.reportsRoot()
    ) throws -> URL {
        let fm = FileManager.default
        let sanitizedProject = sanitizeProjectID(
            projectID,
            fallback: sanitizeProjectID(snapshot.provenance.projectID, fallback: "project")
        )
        let runDate = pipeline.finishedAt ?? pipeline.startedAt
        let timestampToken = formatDirectoryTimestamp(runDate)
        let rawSHA = !pipeline.commitSHA.isEmpty ? pipeline.commitSHA : snapshot.provenance.commitSHA
        let shortSHA = sanitizeShortSHA(rawSHA)
        let folderName = "\(timestampToken)-\(shortSHA)"

        let qualityDir = rootDirectory
            .appendingPathComponent(sanitizedProject, isDirectory: true)
            .appendingPathComponent("quality", isDirectory: true)
        let runDir = qualityDir.appendingPathComponent(folderName, isDirectory: true)

        try fm.createDirectory(at: runDir, withIntermediateDirectories: true)

        var reportPipeline = pipeline
        let indexURL = runDir.appendingPathComponent("index.html", isDirectory: false)
        let summaryURL = runDir.appendingPathComponent("summary.json", isDirectory: false)
        if reportPipeline.reportPath == nil {
            reportPipeline.reportPath = indexURL.path
        }

        let htmlContent = html(snapshot: snapshot, pipeline: reportPipeline)
        guard let htmlData = htmlContent.data(using: .utf8) else {
            throw FleetError("Failed to encode HTML report as UTF-8 data.")
        }

        let summary = QualityAssessmentReportSummary(
            snapshot: snapshot,
            pipeline: reportPipeline,
            projectID: sanitizedProject
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let summaryData = try encoder.encode(summary)

        try htmlData.write(to: indexURL, options: .atomic)
        try summaryData.write(to: summaryURL, options: .atomic)

        // Atomically replace <root>/<sanitized projectID>/quality/latest/ by writing a temporary directory first.
        let tempLatestDir = qualityDir.appendingPathComponent(".latest-tmp-\(UUID().uuidString)", isDirectory: true)
        defer {
            if fm.fileExists(atPath: tempLatestDir.path) {
                try? fm.removeItem(at: tempLatestDir)
            }
        }
        try fm.createDirectory(at: tempLatestDir, withIntermediateDirectories: true)
        try htmlData.write(to: tempLatestDir.appendingPathComponent("index.html", isDirectory: false), options: .atomic)
        try summaryData.write(to: tempLatestDir.appendingPathComponent("summary.json", isDirectory: false), options: .atomic)

        let latestDir = qualityDir.appendingPathComponent("latest", isDirectory: true)
        if fm.fileExists(atPath: latestDir.path) {
            do {
                _ = try fm.replaceItemAt(latestDir, withItemAt: tempLatestDir)
            } catch {
                try? fm.removeItem(at: latestDir)
                try fm.moveItem(at: tempLatestDir, to: latestDir)
            }
        } else {
            try fm.moveItem(at: tempLatestDir, to: latestDir)
        }

        return indexURL
    }

    // MARK: - Self-Contained HTML Generator

    /// Builds a self-contained HTML5 quality report with inline CSS, light/dark support,
    /// mobile-responsive layout, and collapsible `<details>` sections (zero external network or JS).
    public static func html(
        snapshot: OutcomeQualityCommandCenterSnapshot,
        pipeline: QualityPipelineRun
    ) -> String {
        let projectTitle = !snapshot.projectDisplayName.isEmpty
            ? snapshot.projectDisplayName
            : (!pipeline.projectName.isEmpty ? pipeline.projectName : snapshot.provenance.projectID)
        let projectID = !snapshot.provenance.projectID.isEmpty ? snapshot.provenance.projectID : "unknown-project"
        let repoPath = !snapshot.provenance.repositoryRoot.isEmpty
            ? snapshot.provenance.repositoryRoot
            : pipeline.projectPath
        let branch = !snapshot.provenance.branch.isEmpty ? snapshot.provenance.branch : "unknown"
        let commitSHA = !pipeline.commitSHA.isEmpty
            ? pipeline.commitSHA
            : (!snapshot.provenance.commitSHA.isEmpty ? snapshot.provenance.commitSHA : "unknown")
        let shortCommit = String(commitSHA.prefix(12))
        let depthTitle = pipeline.depth == .full ? "Full" : "Quick"
        let depthSubtitle = pipeline.depth == .full
            ? "Static repository scans + real build & automated tests"
            : "Static repository scans only (build & tests skipped)"
        let runStartedText = formatDisplayTimestamp(pipeline.startedAt)
        let runDurationText = formatRunDuration(from: pipeline.startedAt, to: pipeline.finishedAt)

        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <title>Quality Assessment Report — \(escapeHTML(projectTitle))</title>
          <style>
        \(stylesheet)
          </style>
        </head>
        <body>
          <main class="container">
        \(renderHeaderSection(
            projectTitle: projectTitle,
            projectID: projectID,
            repoPath: repoPath,
            branch: branch,
            commitSHA: commitSHA,
            shortCommit: shortCommit,
            depthTitle: depthTitle,
            depthSubtitle: depthSubtitle,
            runStartedText: runStartedText,
            runDurationText: runDurationText,
            snapshot: snapshot,
            pipeline: pipeline
        ))
        \(renderVerdictSection(snapshot: snapshot, pipeline: pipeline))
        \(renderPipelineSection(pipeline: pipeline))
        \(renderDimensionsSection(snapshot: snapshot))
        \(renderQualityChecksSection(snapshot: snapshot))
        \(renderFindingsSection(snapshot: snapshot))
        \(renderMethodologySection(snapshot: snapshot, pipeline: pipeline))
          </main>
        </body>
        </html>
        """
    }

    // MARK: - Section Renderers

    private static func renderHeaderSection(
        projectTitle: String,
        projectID: String,
        repoPath: String,
        branch: String,
        commitSHA: String,
        shortCommit: String,
        depthTitle: String,
        depthSubtitle: String,
        runStartedText: String,
        runDurationText: String,
        snapshot: OutcomeQualityCommandCenterSnapshot,
        pipeline: QualityPipelineRun
    ) -> String {
        let depthClass = pipeline.depth == .full ? "pill-passed" : "pill-neutral"
        let runID = !pipeline.runID.isEmpty ? pipeline.runID : snapshot.provenance.auditRunID
        return """
            <header class="card report-header" id="header">
              <div class="header-top">
                <div>
                  <div class="eyebrow">Fleet Quality Assessment Report</div>
                  <h1>\(escapeHTML(projectTitle))</h1>
                  <p class="subtitle"><code>\(escapeHTML(repoPath))</code></p>
                </div>
                <div class="header-badges">
                  <span class="pill \(depthClass)" title="\(escapeHTML(depthSubtitle))">Depth: \(escapeHTML(depthTitle))</span>
                  <span class="pill pill-neutral">Mode: \(escapeHTML(snapshot.executionMode.rawValue))</span>
                </div>
              </div>
              <dl class="meta-grid">
                <div class="meta-item">
                  <dt>Project ID</dt>
                  <dd><code>\(escapeHTML(projectID))</code></dd>
                </div>
                <div class="meta-item">
                  <dt>Branch &amp; Commit</dt>
                  <dd><code>\(escapeHTML(branch))</code> @ <code title="\(escapeHTML(commitSHA))">\(escapeHTML(shortCommit))</code></dd>
                </div>
                <div class="meta-item">
                  <dt>Run Time</dt>
                  <dd>\(escapeHTML(runStartedText)) (\(escapeHTML(runDurationText)))</dd>
                </div>
                <div class="meta-item">
                  <dt>Assessment Depth</dt>
                  <dd><strong>\(escapeHTML(depthTitle))</strong> — \(escapeHTML(depthSubtitle))</dd>
                </div>
                <div class="meta-item">
                  <dt>Scope &amp; Files</dt>
                  <dd>\(escapeHTML(snapshot.executionScope.summaryLabel)) · \(snapshot.inspectedFilesCount) inspected, \(snapshot.excludedFilesCount) excluded</dd>
                </div>
                <div class="meta-item">
                  <dt>Profile &amp; Run ID</dt>
                  <dd>\(escapeHTML(snapshot.profile.title)) (<code>\(escapeHTML(runID))</code>)</dd>
                </div>
              </dl>
            </header>
        """
    }

    private static func renderVerdictSection(
        snapshot: OutcomeQualityCommandCenterSnapshot,
        pipeline: QualityPipelineRun
    ) -> String {
        let readiness = snapshot.readinessDisplayCard.status
        let readinessClass = pillClass(forReleaseReadiness: readiness)
        let measuredDims = snapshot.dimensionRows.filter { $0.currentVerifiedScore != nil }
        let totalDims = snapshot.dimensionRows.count
        let unmeasuredCount = max(0, totalDims - measuredDims.count)

        let scoreHeading: String
        let scoreDetail: String
        if let score = snapshot.overallQualityCard.currentVerifiedScore, !measuredDims.isEmpty {
            scoreHeading = String(format: "%.1f / 100", score)
            let targetStr = String(format: "%.1f", snapshot.overallQualityCard.targetScore)
            let baselinePart: String
            if let base = snapshot.overallQualityCard.baselineScore {
                baselinePart = String(format: " · Baseline %.1f", base)
            } else {
                baselinePart = ""
            }
            scoreDetail = "Target \(targetStr)\(baselinePart) · Measured across \(measuredDims.count) of \(totalDims) dimension(s) (\(unmeasuredCount) Not measured)"
        } else {
            scoreHeading = "Not enough measured evidence"
            scoreDetail = "Overall score is Not measured (\(measuredDims.count) of \(totalDims) dimensions measured). Unmeasured dimensions are excluded and never counted as a pass."
        }

        let passedGates = snapshot.qualityChecks.filter { $0.outcome == .passed }.count
        let failedGates = snapshot.qualityChecks.filter { $0.outcome == .failed }.count
        let unverifiedGates = snapshot.qualityChecks.filter { $0.outcome == .unverified }.count

        let blockingListHTML: String
        if snapshot.criticalBlockersCard.releaseBlockingConditions.isEmpty && snapshot.readinessDisplayCard.blockingGateNames.isEmpty {
            blockingListHTML = ""
        } else {
            let items = !snapshot.criticalBlockersCard.releaseBlockingConditions.isEmpty
                ? snapshot.criticalBlockersCard.releaseBlockingConditions
                : snapshot.readinessDisplayCard.blockingGateNames
            let listItems = items.map { "<li>\(escapeHTML($0))</li>" }.joined(separator: "\n")
            blockingListHTML = """
              <div class="alert-box alert-failed">
                <strong>Release Blocking Conditions</strong>
                <ul>
            \(listItems)
                </ul>
              </div>
            """
        }

        return """
            <section class="card verdict-section" id="verdict" aria-labelledby="verdict-heading">
              <div class="section-header">
                <h2 id="verdict-heading">Executive Verdict</h2>
                <span class="pill \(readinessClass)">Release Readiness: \(escapeHTML(readiness.rawValue))</span>
              </div>
              <div class="verdict-grid">
                <div class="verdict-primary">
                  <div class="metric-label">Overall Verified Quality Score</div>
                  <div class="verdict-score">\(escapeHTML(scoreHeading))</div>
                  <p class="metric-sub">\(escapeHTML(scoreDetail))</p>
                </div>
                <div class="verdict-stats">
                  <div class="stat-box">
                    <div class="metric-label">Release Readiness</div>
                    <div class="stat-value">\(escapeHTML(readiness.rawValue))</div>
                    <div class="metric-sub">\(passedGates) passed · \(failedGates) failed · \(unverifiedGates) unverified</div>
                  </div>
                  <div class="stat-box">
                    <div class="metric-label">Evidence Coverage</div>
                    <div class="stat-value">\(String(format: "%.1f%%", snapshot.overallQualityCard.evidenceCoveragePercent))</div>
                    <div class="metric-sub">\(measuredDims.count)/\(totalDims) dimensions measured</div>
                  </div>
                  <div class="stat-box">
                    <div class="metric-label">Active Blockers</div>
                    <div class="stat-value">\(snapshot.criticalBlockersCard.unresolvedP0Count) P0 · \(snapshot.criticalBlockersCard.unresolvedP1Count) P1</div>
                    <div class="metric-sub">\(snapshot.findings.filter { $0.status.isOpenOrActive }.count) open finding(s) total</div>
                  </div>
                  <div class="stat-box">
                    <div class="metric-label">Pipeline Stages</div>
                    <div class="stat-value">\(pipeline.completedCount)/\(pipeline.stages.count)</div>
                    <div class="metric-sub">\(pipeline.stages.filter { $0.status.producedEvidence }.count) produced direct evidence</div>
                  </div>
                </div>
              </div>
        \(blockingListHTML)
            </section>
        """
    }

    private static func renderPipelineSection(pipeline: QualityPipelineRun) -> String {
        var stageCards: [String] = []
        for stage in pipeline.stages {
            let statusLabel = stageStatusLabel(stage.status)
            let pillClass = pillClass(forStageStatus: stage.status)
            let durationText = formatStageDuration(stage)
            let detailText = stage.detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? (stage.status == .notMeasured ? "Not measured." : "No stage detail recorded.")
                : stage.detail

            let evidenceHTML: String
            if stage.evidence.isEmpty {
                evidenceHTML = """
                  <div class="stage-evidence empty-note">No evidence artifacts recorded for this stage.</div>
                """
            } else {
                let items = stage.evidence.map { "<li><code>\(escapeHTML($0))</code></li>" }.joined(separator: "\n")
                evidenceHTML = """
                  <div class="stage-evidence">
                    <div class="sub-label">Evidence (\(stage.evidence.count))</div>
                    <ul class="evidence-list">
                \(items)
                    </ul>
                  </div>
                """
            }

            let logCount = stage.logTail.count
            let logBody = stage.logTail.isEmpty
                ? "No console log output captured for this stage."
                : stage.logTail.map { escapeHTML($0) }.joined(separator: "\n")
            let logHTML = """
              <details class="log-details">
                <summary>Log tail (\(logCount) line\(logCount == 1 ? "" : "s"))</summary>
                <pre class="log-pre"><code>\(logBody)</code></pre>
              </details>
            """

            stageCards.append("""
                <article class="stage-card" data-stage-id="\(escapeHTML(stage.id.rawValue))" data-stage-status="\(escapeHTML(stage.status.rawValue))">
                  <div class="stage-top">
                    <div class="stage-title-group">
                      <span class="pill \(pillClass)">\(escapeHTML(statusLabel))</span>
                      <h3>\(escapeHTML(stage.id.title))</h3>
                    </div>
                    <span class="stage-duration" title="Stage duration">\(escapeHTML(durationText))</span>
                  </div>
                  <p class="stage-detail">\(escapeHTML(detailText))</p>
            \(evidenceHTML)
            \(logHTML)
                </article>
            """)
        }

        return """
            <section class="card" id="pipeline" aria-labelledby="pipeline-heading">
              <div class="section-header">
                <h2 id="pipeline-heading">Execution Pipeline</h2>
                <span class="section-meta">\(pipeline.stages.count) stages · Depth: \(escapeHTML(pipeline.depth == .full ? "Full" : "Quick"))</span>
              </div>
              <div class="pipeline-list">
        \(stageCards.joined(separator: "\n"))
              </div>
            </section>
        """
    }

    private static func renderDimensionsSection(snapshot: OutcomeQualityCommandCenterSnapshot) -> String {
        if snapshot.dimensionRows.isEmpty {
            return """
            <section class="card" id="dimensions" aria-labelledby="dimensions-heading">
              <div class="section-header">
                <h2 id="dimensions-heading">Quality Dimensions</h2>
              </div>
              <p class="empty-note">Not measured — no dimension evaluations recorded.</p>
            </section>
            """
        }

        var rowsHTML: [String] = []
        for row in snapshot.dimensionRows {
            let scoreCell: String
            let rowPillClass: String
            let statusText: String
            if let score = row.currentVerifiedScore {
                scoreCell = "<strong>\(String(format: "%.1f", score))</strong> <span class=\"muted\">/ \(String(format: "%.0f", row.targetScore))</span>"
                rowPillClass = pillClass(forDimensionStatus: row.status)
                statusText = row.status.rawValue
            } else {
                scoreCell = "<span class=\"not-measured\">Not measured</span>"
                rowPillClass = "pill-neutral"
                statusText = row.status == .notApplicable ? "Not Applicable" : "Not measured"
            }

            let coverageCell: String
            if row.currentVerifiedScore != nil || row.evidenceCoveragePercent > 0 {
                coverageCell = String(format: "%.1f%%", row.evidenceCoveragePercent)
            } else {
                coverageCell = "0.0% (Not measured)"
            }

            let criteriaHTML: String
            if row.criteria.isEmpty {
                let reason = row.nonApplicableReason ?? row.recommendedNextAction
                criteriaHTML = """
                  <div class="criteria-empty">Not measured — \(escapeHTML(reason.isEmpty ? "no verification check executed for this dimension." : reason))</div>
                """
            } else {
                let items = row.criteria.map { crit -> String in
                    let critClass = pillClass(forCriterionStatus: crit.verificationStatus)
                    return """
                      <li class="criterion-item">
                        <div class="criterion-header">
                          <span class="pill \(critClass)">\(escapeHTML(crit.verificationStatus.rawValue))</span>
                          <strong>\(escapeHTML(crit.title))</strong>
                          <code>\(escapeHTML(crit.id))</code>
                        </div>
                        <div class="criterion-meta">
                          <span>Observed: <code>\(escapeHTML(crit.observedResult))</code></span> ·
                          <span>Expected: <code>\(escapeHTML(crit.expectedResult))</code></span> ·
                          <span>Method: <code>\(escapeHTML(crit.measurementMethod))</code></span> ·
                          <span>Evidence: <code>\(escapeHTML(crit.evidenceReference))</code></span>
                        </div>
                      </li>
                    """
                }.joined(separator: "\n")
                criteriaHTML = """
                  <ul class="criteria-list">
                \(items)
                  </ul>
                """
            }

            rowsHTML.append("""
                  <tr>
                    <td data-label="Dimension">
                      <div class="dim-name"><strong>\(escapeHTML(row.dimension.displayName))</strong></div>
                      <div class="muted">Weight: \(row.weightPercent)% · Open findings: \(row.openTotalFindingsCount) (\(row.openCriticalFindingsCount) P0)</div>
                    </td>
                    <td data-label="Score">
                      <div>\(scoreCell)</div>
                      <div class="mt-xs"><span class="pill \(rowPillClass)">\(escapeHTML(statusText))</span></div>
                    </td>
                    <td data-label="Evidence Coverage">\(escapeHTML(coverageCell))</td>
                    <td data-label="Criteria &amp; Evidence">
            \(criteriaHTML)
                    </td>
                  </tr>
            """)
        }

        let measuredCount = snapshot.dimensionRows.filter { $0.currentVerifiedScore != nil }.count
        return """
            <section class="card" id="dimensions" aria-labelledby="dimensions-heading">
              <div class="section-header">
                <h2 id="dimensions-heading">Quality Dimensions</h2>
                <span class="section-meta">\(measuredCount) measured · \(max(0, snapshot.dimensionRows.count - measuredCount)) Not measured</span>
              </div>
              <div class="table-wrapper">
                <table class="report-table">
                  <thead>
                    <tr>
                      <th>Dimension</th>
                      <th>Verified Score</th>
                      <th>Evidence Coverage</th>
                      <th>Verification Criteria</th>
                    </tr>
                  </thead>
                  <tbody>
        \(rowsHTML.joined(separator: "\n"))
                  </tbody>
                </table>
              </div>
            </section>
        """
    }

    private static func renderQualityChecksSection(snapshot: OutcomeQualityCommandCenterSnapshot) -> String {
        if snapshot.qualityChecks.isEmpty {
            return """
            <section class="card" id="release-gates" aria-labelledby="gates-heading">
              <div class="section-header">
                <h2 id="gates-heading">Quality Checks</h2>
              </div>
              <p class="empty-note">No quality checks evaluated (Unverified).</p>
            </section>
            """
        }

        let rows = snapshot.qualityChecks.map { gate -> String in
            let outcomeClass = pillClass(forGateOutcome: gate.outcome)
            let blockingLabel = gate.blocking ? "Blocking" : "Advisory"
            return """
                  <tr>
                    <td data-label="Check">
                      <strong>\(escapeHTML(gate.kind.rawValue))</strong>
                      <div class="muted">\(escapeHTML(blockingLabel))</div>
                    </td>
                    <td data-label="Outcome">
                      <span class="pill \(outcomeClass)">\(escapeHTML(gate.outcome.rawValue))</span>
                    </td>
                    <td data-label="Detail">\(escapeHTML(gate.detail))</td>
                    <td data-label="Evidence"><code>\(escapeHTML(gate.evidenceReference))</code></td>
                  </tr>
            """
        }.joined(separator: "\n")

        let passed = snapshot.qualityChecks.filter { $0.outcome == .passed }.count
        let failed = snapshot.qualityChecks.filter { $0.outcome == .failed }.count
        let unverified = snapshot.qualityChecks.filter { $0.outcome == .unverified }.count

        return """
            <section class="card" id="release-gates" aria-labelledby="gates-heading">
              <div class="section-header">
                <h2 id="gates-heading">Quality Checks</h2>
                <span class="section-meta">\(passed) Passed · \(failed) Failed · \(unverified) Unverified</span>
              </div>
              <div class="table-wrapper">
                <table class="report-table">
                  <thead>
                    <tr>
                      <th>Quality Check</th>
                      <th>Outcome</th>
                      <th>Verification Detail</th>
                      <th>Evidence Reference</th>
                    </tr>
                  </thead>
                  <tbody>
        \(rows)
                  </tbody>
                </table>
              </div>
            </section>
        """
    }

    private static func renderFindingsSection(snapshot: OutcomeQualityCommandCenterSnapshot) -> String {
        if snapshot.findings.isEmpty {
            return """
            <section class="card" id="findings" aria-labelledby="findings-heading">
              <div class="section-header">
                <h2 id="findings-heading">Findings</h2>
                <span class="section-meta">0 findings</span>
              </div>
              <p class="empty-note">No findings recorded in the measured scope.</p>
            </section>
            """
        }

        let cards = snapshot.findings.map { finding -> String in
            let sevClass = pillClass(forSeverity: finding.severity)
            let location: String
            if finding.lineRange.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                location = finding.filePath
            } else {
                location = "\(finding.filePath):\(finding.lineRange)"
            }
            let blockerTag = finding.blocksRelease
                ? "<span class=\"pill pill-failed\">Blocks Release</span>"
                : ""
            let evidenceSnippets: String
            let nonEmptyEvidence = finding.evidenceReferences.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            if nonEmptyEvidence.isEmpty {
                evidenceSnippets = ""
            } else {
                let joined = nonEmptyEvidence.map { escapeHTML($0) }.joined(separator: "\n")
                evidenceSnippets = """
                  <details class="log-details">
                    <summary>Evidence snippet (\(nonEmptyEvidence.count))</summary>
                    <pre class="log-pre"><code>\(joined)</code></pre>
                  </details>
                """
            }

            return """
                <article class="finding-card">
                  <div class="finding-top">
                    <div class="finding-badges">
                      <span class="pill \(sevClass)">\(escapeHTML(finding.severity.rawValue))</span>
                      \(blockerTag)
                      <span class="pill pill-neutral">\(escapeHTML(finding.primaryDimension.displayName))</span>
                      <span class="pill pill-neutral">\(escapeHTML(finding.status.rawValue))</span>
                    </div>
                    <code class="finding-id">\(escapeHTML(finding.canonicalFindingID))</code>
                  </div>
                  <h3>\(escapeHTML(finding.title))</h3>
                  <div class="finding-location">Location: <code>\(escapeHTML(location))</code></div>
                  <p class="finding-explanation">\(escapeHTML(finding.explanation))</p>
                  <div class="finding-fix">
                    <strong>Recommended Fix:</strong> \(escapeHTML(finding.recommendedFix))
                  </div>
            \(evidenceSnippets)
                </article>
            """
        }.joined(separator: "\n")

        let openCount = snapshot.findings.filter { $0.status.isOpenOrActive }.count
        return """
            <section class="card" id="findings" aria-labelledby="findings-heading">
              <div class="section-header">
                <h2 id="findings-heading">Findings</h2>
                <span class="section-meta">\(openCount) active · \(snapshot.findings.count) total</span>
              </div>
              <div class="findings-list">
        \(cards)
              </div>
            </section>
        """
    }

    private static func renderMethodologySection(
        snapshot: OutcomeQualityCommandCenterSnapshot,
        pipeline: QualityPipelineRun
    ) -> String {
        let uninspectedHTML: String
        if snapshot.uninspectedAreas.isEmpty {
            uninspectedHTML = "<li>None recorded.</li>"
        } else {
            uninspectedHTML = snapshot.uninspectedAreas.map { "<li>\(escapeHTML($0))</li>" }.joined(separator: "\n")
        }

        let integrityHTML: String
        if snapshot.scoreIntegrity.valid && snapshot.scoreIntegrity.violations.isEmpty {
            integrityHTML = "<p><strong>Score Integrity Guard:</strong> Valid (0 scope or rubric violations detected).</p>"
        } else {
            let vItems = snapshot.scoreIntegrity.violations.map { "<li>\(escapeHTML($0))</li>" }.joined(separator: "\n")
            integrityHTML = """
              <div class="alert-box alert-warning">
                <strong>Score Integrity Violations Detected</strong>
                <ul>
            \(vItems)
                </ul>
              </div>
            """
        }

        return """
            <section class="card" id="methodology" aria-labelledby="methodology-heading">
              <div class="section-header">
                <h2 id="methodology-heading">Assessment Methodology</h2>
                <span class="section-meta">Honest Evidence Contract</span>
              </div>
              <div class="methodology-body">
                <p><strong>Only measured values are scored.</strong> Every number in this report comes from a concrete measurement executed against the target repository. Any dimension, criterion, or release gate that did not run or lacks a real verification check is marked <em>Not measured</em> (or <em>Unverified</em>), is excluded from aggregate quality scores, and never counts as a pass.</p>
                <div class="methodology-grid">
                  <div class="method-box">
                    <h3>Quick Assessment (<code>quick</code>)</h3>
                    <p>Executes deterministic static repository scans: project identity resolution, file inventory, secret &amp; privacy exposure scan, runtime trap &amp; code quality scan, documentation check, and feature maturity inspection. Build and test execution stages are marked <strong>Skipped</strong>, and build/test release gates remain <strong>Unverified</strong>.</p>
                  </div>
                  <div class="method-box">
                    <h3>Full Assessment (<code>full</code>)</h3>
                    <p>Executes all deterministic static repository scans <strong>plus</strong> runs the project&#39;s real build command and automated test suite via <code>ProcessRunner</code>. Build and test release gates pass only when the underlying command exits with code 0 and test output is verified.</p>
                  </div>
                </div>
                <div class="scope-box">
                  <h3>Inspection Coverage &amp; Uninspected Areas</h3>
                  <p>Inspected <strong>\(snapshot.inspectedFilesCount)</strong> authored source file(s); excluded <strong>\(snapshot.excludedFilesCount)</strong> file(s) outside active scope. Current run depth: <strong>\(escapeHTML(pipeline.depth == .full ? "Full" : "Quick"))</strong>.</p>
                  <ul>
        \(uninspectedHTML)
                  </ul>
                </div>
        \(integrityHTML)
              </div>
            </section>
        """
    }

    // MARK: - Escaping & Path Sanitization

    /// Escapes HTML special characters (`&`, `<`, `>`, `"`, `'`) to prevent markup injection.
    public static func escapeHTML(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.utf8.count)
        for ch in text {
            switch ch {
            case "&": result.append("&amp;")
            case "<": result.append("&lt;")
            case ">": result.append("&gt;")
            case "\"": result.append("&quot;")
            case "'": result.append("&#39;")
            default: result.append(ch)
            }
        }
        return result
    }

    /// Sanitizes an arbitrary project ID into a safe single directory component.
    public static func sanitizeProjectID(_ raw: String, fallback: String = "project") -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var sanitized = ""
        var lastWasDash = false
        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            let isAlphaNum = (v >= 48 && v <= 57) || (v >= 65 && v <= 90) || (v >= 97 && v <= 122)
            let isSafeSymbol = v == 45 || v == 95 || v == 46 // '-', '_', '.'
            if isAlphaNum || isSafeSymbol {
                sanitized.unicodeScalars.append(scalar)
                lastWasDash = false
            } else if !lastWasDash && !sanitized.isEmpty {
                sanitized.append("-")
                lastWasDash = true
            }
        }
        while sanitized.hasPrefix(".") || sanitized.hasPrefix("-") {
            sanitized.removeFirst()
        }
        while sanitized.hasSuffix(".") || sanitized.hasSuffix("-") {
            sanitized.removeLast()
        }
        if sanitized.isEmpty || sanitized == "." || sanitized == ".." {
            return fallback.isEmpty ? "project" : fallback
        }
        return sanitized
    }

    private static func sanitizeShortSHA(_ raw: String) -> String {
        let cleaned = sanitizeProjectID(raw, fallback: "unknown")
        let prefix = String(cleaned.prefix(8))
        return prefix.isEmpty ? "unknown" : prefix
    }

    private static func formatDirectoryTimestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return formatter.string(from: date)
    }

    private static func formatDisplayTimestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss 'UTC'"
        return formatter.string(from: date)
    }

    private static func formatRunDuration(from start: Date, to end: Date?) -> String {
        guard let end else { return "In progress" }
        let seconds = max(0, end.timeIntervalSince(start))
        return String(format: "%.2fs", seconds)
    }

    private static func formatStageDuration(_ stage: QualityPipelineStage) -> String {
        guard let startedAt = stage.startedAt else {
            return "—"
        }
        if let finishedAt = stage.finishedAt {
            let seconds = max(0, finishedAt.timeIntervalSince(startedAt))
            return String(format: "%.2fs", seconds)
        }
        if stage.status == .running, let dur = stage.duration {
            return String(format: "%.2fs", max(0, dur))
        }
        return "—"
    }

    private static func stageStatusLabel(_ status: QualityPipelineStageStatus) -> String {
        switch status {
        case .pending: "Pending"
        case .running: "Running"
        case .passed: "Passed"
        case .warning: "Warning"
        case .failed: "Failed"
        case .skipped: "Skipped"
        case .notMeasured: "Not measured"
        }
    }

    private static func pillClass(forStageStatus status: QualityPipelineStageStatus) -> String {
        switch status {
        case .passed: "pill-passed"
        case .warning: "pill-warning"
        case .failed: "pill-failed"
        case .running: "pill-running"
        case .pending, .skipped, .notMeasured: "pill-neutral"
        }
    }

    private static func pillClass(forReleaseReadiness status: QualityReadinessDisplayStatus) -> String {
        switch status {
        case .ready: "pill-passed"
        case .conditional: "pill-warning"
        case .blocked: "pill-failed"
        case .unverified: "pill-neutral"
        }
    }

    private static func pillClass(forDimensionStatus status: DimensionSemanticStatus) -> String {
        switch status {
        case .targetAchieved: "pill-passed"
        case .belowTarget: "pill-warning"
        case .criticalFailureOrRegression: "pill-failed"
        case .executing: "pill-running"
        case .insufficientEvidence, .notApplicable: "pill-neutral"
        }
    }

    private static func pillClass(forCriterionStatus status: CriterionVerificationStatus) -> String {
        switch status {
        case .verifiedPass: "pill-passed"
        case .partiallyVerified: "pill-warning"
        case .verifiedFailure: "pill-failed"
        case .unverified, .notApplicable: "pill-neutral"
        }
    }

    private static func pillClass(forGateOutcome outcome: GateCheckOutcome) -> String {
        switch outcome {
        case .passed: "pill-passed"
        case .failed: "pill-failed"
        case .unverified: "pill-neutral"
        }
    }

    private static func pillClass(forSeverity severity: OutcomeFindingSeverity) -> String {
        switch severity {
        case .p0, .p1: "pill-failed"
        case .p2: "pill-warning"
        case .p3: "pill-neutral"
        }
    }

    // MARK: - Inline Stylesheet

    private static let stylesheet: String = """
        :root {
          color-scheme: light dark;
          --bg: #f6f8fa;
          --surface: #ffffff;
          --surface-subtle: #f1f5f9;
          --border: #d0d7de;
          --text: #0f172a;
          --text-muted: #475569;
          --accent: #0969da;
          --ok-fg: #1a7f37;
          --ok-bg: #dafbe1;
          --warn-fg: #9a6700;
          --warn-bg: #fff8c5;
          --fail-fg: #cf222e;
          --fail-bg: #ffebe9;
          --run-fg: #0969da;
          --run-bg: #ddf4ff;
          --neutral-fg: #475569;
          --neutral-bg: #e2e8f0;
          --code-bg: #f1f5f9;
        }
        @media (prefers-color-scheme: dark) {
          :root {
            --bg: #0d1117;
            --surface: #161b22;
            --surface-subtle: #21262d;
            --border: #30363d;
            --text: #e6edf3;
            --text-muted: #8b949e;
            --accent: #58a6ff;
            --ok-fg: #3fb950;
            --ok-bg: rgba(46, 160, 67, 0.18);
            --warn-fg: #d29922;
            --warn-bg: rgba(187, 128, 9, 0.18);
            --fail-fg: #f85149;
            --fail-bg: rgba(248, 81, 73, 0.18);
            --run-fg: #58a6ff;
            --run-bg: rgba(56, 139, 253, 0.18);
            --neutral-fg: #8b949e;
            --neutral-bg: rgba(110, 118, 129, 0.22);
            --code-bg: #0d1117;
          }
        }
        * {
          box-sizing: border-box;
        }
        body {
          margin: 0;
          padding: 0;
          background: var(--bg);
          color: var(--text);
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
          font-size: 15px;
          line-height: 1.5;
        }
        .container {
          max-width: 1120px;
          margin: 0 auto;
          padding: 24px 16px 48px;
          display: flex;
          flex-direction: column;
          gap: 20px;
        }
        .card {
          background: var(--surface);
          border: 1px solid var(--border);
          border-radius: 12px;
          padding: 20px;
        }
        h1, h2, h3 {
          margin: 0;
          font-weight: 600;
        }
        h1 {
          font-size: 1.65rem;
          margin-top: 4px;
        }
        h2 {
          font-size: 1.2rem;
        }
        h3 {
          font-size: 1rem;
        }
        p {
          margin: 0;
        }
        code, pre {
          font-family: "SF Mono", ui-monospace, Menlo, Consolas, monospace;
          font-size: 0.88em;
        }
        code {
          background: var(--code-bg);
          padding: 2px 6px;
          border-radius: 5px;
          word-break: break-word;
        }
        .eyebrow {
          font-size: 0.78rem;
          text-transform: uppercase;
          letter-spacing: 0.05em;
          color: var(--text-muted);
          font-weight: 600;
        }
        .subtitle {
          margin-top: 6px;
          color: var(--text-muted);
        }
        .header-top, .section-header {
          display: flex;
          justify-content: space-between;
          align-items: flex-start;
          gap: 12px;
          flex-wrap: wrap;
        }
        .section-header {
          margin-bottom: 16px;
          padding-bottom: 10px;
          border-bottom: 1px solid var(--border);
          align-items: center;
        }
        .section-meta, .muted {
          color: var(--text-muted);
          font-size: 0.88rem;
        }
        .header-badges {
          display: flex;
          gap: 8px;
          flex-wrap: wrap;
        }
        .meta-grid {
          display: grid;
          grid-template-columns: repeat(auto-fit, minmax(240px, 1fr));
          gap: 12px;
          margin: 16px 0 0;
          padding-top: 14px;
          border-top: 1px solid var(--border);
        }
        .meta-item dt {
          font-size: 0.78rem;
          color: var(--text-muted);
          text-transform: uppercase;
          letter-spacing: 0.03em;
        }
        .meta-item dd {
          margin: 2px 0 0;
          font-size: 0.92rem;
        }
        .pill {
          display: inline-flex;
          align-items: center;
          padding: 3px 10px;
          border-radius: 999px;
          font-size: 0.78rem;
          font-weight: 600;
          white-space: nowrap;
        }
        .pill-passed {
          color: var(--ok-fg);
          background: var(--ok-bg);
        }
        .pill-warning {
          color: var(--warn-fg);
          background: var(--warn-bg);
        }
        .pill-failed {
          color: var(--fail-fg);
          background: var(--fail-bg);
        }
        .pill-running {
          color: var(--run-fg);
          background: var(--run-bg);
        }
        .pill-neutral {
          color: var(--neutral-fg);
          background: var(--neutral-bg);
        }
        .verdict-grid {
          display: grid;
          grid-template-columns: 1.1fr 1.9fr;
          gap: 16px;
        }
        .verdict-primary {
          background: var(--surface-subtle);
          border: 1px solid var(--border);
          border-radius: 10px;
          padding: 16px;
          display: flex;
          flex-direction: column;
          justify-content: center;
          gap: 6px;
        }
        .verdict-score {
          font-size: 1.8rem;
          font-weight: 700;
        }
        .verdict-stats {
          display: grid;
          grid-template-columns: repeat(auto-fit, minmax(180px, 1fr));
          gap: 12px;
        }
        .stat-box {
          background: var(--surface-subtle);
          border: 1px solid var(--border);
          border-radius: 10px;
          padding: 12px 14px;
        }
        .metric-label {
          font-size: 0.78rem;
          text-transform: uppercase;
          letter-spacing: 0.03em;
          color: var(--text-muted);
        }
        .stat-value {
          font-size: 1.15rem;
          font-weight: 700;
          margin: 4px 0 2px;
        }
        .metric-sub {
          font-size: 0.84rem;
          color: var(--text-muted);
        }
        .alert-box {
          margin-top: 14px;
          padding: 12px 14px;
          border-radius: 8px;
          border: 1px solid var(--border);
        }
        .alert-failed {
          background: var(--fail-bg);
          color: var(--fail-fg);
        }
        .alert-warning {
          background: var(--warn-bg);
          color: var(--warn-fg);
        }
        .alert-box ul {
          margin: 6px 0 0;
          padding-left: 20px;
        }
        .pipeline-list, .findings-list {
          display: flex;
          flex-direction: column;
          gap: 12px;
        }
        .stage-card, .finding-card {
          border: 1px solid var(--border);
          border-radius: 10px;
          padding: 14px;
          background: var(--surface-subtle);
          display: flex;
          flex-direction: column;
          gap: 8px;
        }
        .stage-top, .finding-top {
          display: flex;
          justify-content: space-between;
          align-items: center;
          gap: 10px;
          flex-wrap: wrap;
        }
        .stage-title-group, .finding-badges {
          display: flex;
          align-items: center;
          gap: 8px;
          flex-wrap: wrap;
        }
        .stage-duration {
          font-family: "SF Mono", ui-monospace, Menlo, Consolas, monospace;
          font-size: 0.84rem;
          color: var(--text-muted);
        }
        .stage-detail, .finding-explanation {
          font-size: 0.94rem;
        }
        .sub-label {
          font-size: 0.8rem;
          font-weight: 600;
          color: var(--text-muted);
          margin-bottom: 4px;
        }
        .evidence-list, .criteria-list {
          margin: 0;
          padding-left: 18px;
          display: flex;
          flex-direction: column;
          gap: 4px;
        }
        .log-details {
          margin-top: 4px;
        }
        .log-details summary {
          cursor: pointer;
          font-size: 0.84rem;
          font-weight: 600;
          color: var(--accent);
          user-select: none;
        }
        .log-pre {
          margin: 8px 0 0;
          padding: 10px;
          background: var(--code-bg);
          border: 1px solid var(--border);
          border-radius: 6px;
          overflow-x: auto;
          max-height: 260px;
          white-space: pre-wrap;
          word-break: break-word;
        }
        .table-wrapper {
          overflow-x: auto;
        }
        .report-table {
          width: 100%;
          border-collapse: collapse;
          text-align: left;
          font-size: 0.92rem;
        }
        .report-table th, .report-table td {
          padding: 12px 10px;
          border-bottom: 1px solid var(--border);
          vertical-align: top;
        }
        .report-table th {
          font-size: 0.78rem;
          text-transform: uppercase;
          letter-spacing: 0.03em;
          color: var(--text-muted);
          background: var(--surface-subtle);
        }
        .not-measured {
          color: var(--text-muted);
          font-style: italic;
          font-weight: 600;
        }
        .mt-xs {
          margin-top: 4px;
        }
        .criterion-item {
          margin-bottom: 6px;
        }
        .criterion-header {
          display: flex;
          align-items: center;
          gap: 6px;
          flex-wrap: wrap;
        }
        .criterion-meta {
          font-size: 0.82rem;
          color: var(--text-muted);
          margin-top: 2px;
        }
        .finding-location, .finding-fix {
          font-size: 0.88rem;
        }
        .empty-note, .criteria-empty {
          color: var(--text-muted);
          font-style: italic;
          font-size: 0.88rem;
        }
        .methodology-body {
          display: flex;
          flex-direction: column;
          gap: 14px;
        }
        .methodology-grid {
          display: grid;
          grid-template-columns: repeat(auto-fit, minmax(260px, 1fr));
          gap: 12px;
        }
        .method-box, .scope-box {
          background: var(--surface-subtle);
          border: 1px solid var(--border);
          border-radius: 10px;
          padding: 14px;
        }
        .method-box p, .scope-box p {
          margin-top: 6px;
          font-size: 0.9rem;
        }
        .scope-box ul {
          margin: 8px 0 0;
          padding-left: 20px;
          font-size: 0.88rem;
        }
        @media (max-width: 680px) {
          .container {
            padding: 12px 10px 32px;
          }
          .card {
            padding: 14px;
          }
          .verdict-grid {
            grid-template-columns: 1fr;
          }
          .report-table thead {
            display: none;
          }
          .report-table, .report-table tbody, .report-table tr, .report-table td {
            display: block;
            width: 100%;
          }
          .report-table tr {
            border: 1px solid var(--border);
            border-radius: 8px;
            margin-bottom: 12px;
            padding: 8px;
            background: var(--surface-subtle);
          }
          .report-table td {
            border-bottom: none;
            padding: 6px 4px;
          }
          .report-table td::before {
            content: attr(data-label);
            display: block;
            font-size: 0.74rem;
            text-transform: uppercase;
            color: var(--text-muted);
            font-weight: 600;
            margin-bottom: 2px;
          }
        }
    """
}
