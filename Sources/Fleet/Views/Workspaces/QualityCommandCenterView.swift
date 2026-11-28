import FleetCore
import SwiftUI

/// Visual, Outcome-Driven Quality Engineering Command Center
struct QualityCommandCenterView: View {
    @Environment(FleetStore.self) private var store

    enum SectionTab: String, CaseIterable, Identifiable {
        case overview = "Overview"
        case dimensions = "Quality Dimensions"
        case findings = "Findings"
        case featureMaturity = "Feature Maturity"
        case improvementLoops = "Improvement Loops"
        case releaseReadiness = "Release Readiness"
        case auditHistory = "Audit History"
        case qualityProfiles = "Quality Profiles"

        var id: String { rawValue }
    }

    @State private var activeSection: SectionTab = .overview
    @State private var showDimensionPicker = false
    @State private var inspectedDimension: QualityDimensionRowSummary?
    @State private var inspectedEvidenceFinding: OutcomeQualityFinding?
    @State private var findingsKanbanMode = true
    @State private var findingSearchText = ""
    @State private var findingDimensionFilter: QualityDimensionID? = nil
    @State private var findingSeverityFilter: OutcomeFindingSeverity? = nil
    @State private var maturityFilter: FeatureMaturityLevel? = nil
    @State private var criticalityFilter: String = "All"
    @State private var selectedTrendPoint: QualityTrendSeriesPoint?
    @State private var compareLeftLoop: Int?
    @State private var compareRightLoop: Int?
    @State private var expandedIterationIDs: Set<String> = []
    @State private var releaseAuthorizationConfirmed = false
    @State private var isPipelineCollapsedAfterCompletion = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            commandHeaderBar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let pipelineRun = activeOrFallbackPipelineRun {
                        pipelineBannerSection(pipelineRun)
                    }
                    sectionPickerBar
                    if let snap = store.outcomeQualitySnapshot {
                        switch activeSection {
                        case .overview:
                            overviewSection(snap)
                        case .dimensions:
                            dimensionsSection(snap)
                        case .findings:
                            findingsSection(snap)
                        case .featureMaturity:
                            featureMaturitySection(snap)
                        case .improvementLoops:
                            improvementLoopsSection(snap)
                        case .releaseReadiness:
                            releaseReadinessSection(snap)
                        case .auditHistory:
                            auditHistorySection(snap)
                        case .qualityProfiles:
                            qualityProfilesSection(snap)
                        }
                    } else {
                        emptyStateView
                    }
                }
                .padding(20)
            }
        }
        .onAppear {
            let path = store.projectFolderPath
            Task {
                let saved = await store.controlPlane.outcomeQualityEngine.latestSnapshot(forProjectPath: path)
                await MainActor.run {
                    if store.projectFolderPath == path {
                        store.outcomeQualitySnapshot = saved
                    }
                }
            }
        }
        .onChange(of: store.isRunningOutcomeQuality) { _, isRunning in
            if isRunning {
                isPipelineCollapsedAfterCompletion = false
            }
        }
        .onChange(of: store.qualityPipeline?.runID) { _, _ in
            isPipelineCollapsedAfterCompletion = false
        }
        .sheet(item: $inspectedDimension) { dim in
            DimensionDetailSheet(dimension: dim) {
                store.selectedQualityDimensions = [dim.dimension]
                store.selectedQualityExecutionMode = .targetedRemediation
                store.runOutcomeDrivenQualityExecution(forceFresh: true)
            }
        }
        .sheet(item: $inspectedEvidenceFinding) { finding in
            FindingEvidenceSheet(finding: finding) {
                store.verifyQualityFindingResolution(findingID: finding.canonicalFindingID)
            }
        }
    }

    // MARK: - Pipeline Section (Prominent at Top, Collapsible After Completion)

    private var activeOrFallbackPipelineRun: QualityPipelineRun? {
        if let run = store.qualityPipeline {
            return run
        }
        guard store.isRunningOutcomeQuality else { return nil }
        let projectName = store.activeProjectIdentity?.displayName ?? URL(fileURLWithPath: store.projectFolderPath).lastPathComponent
        let commitSHA = store.activeProjectIdentity?.currentCommitSHA ?? "HEAD"
        return QualityPipelineRun(
            runID: "pending",
            projectName: projectName,
            projectPath: store.projectFolderPath,
            commitSHA: commitSHA,
            depth: store.qualityAssessmentDepth
        )
    }

    @ViewBuilder
    private func pipelineBannerSection(_ run: QualityPipelineRun) -> some View {
        let isRunning = store.isRunningOutcomeQuality || !run.isFinished
        let isExpanded = isRunning || !isPipelineCollapsedAfterCompletion

        VStack(alignment: .leading, spacing: 8) {
            if !isRunning {
                HStack(spacing: 10) {
                    Label("Assessment Pipeline", systemImage: "checklist")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    Text("\(run.completedCount)/\(run.stages.count) stages completed")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    if store.qualityReportURL != nil {
                        Button {
                            store.openQualityReport()
                        } label: {
                            Label("Open Web Report", systemImage: "safari")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            isPipelineCollapsedAfterCompletion.toggle()
                        }
                    } label: {
                        Label(
                            isPipelineCollapsedAfterCompletion ? "Show Pipeline" : "Collapse Pipeline",
                            systemImage: isPipelineCollapsedAfterCompletion ? "chevron.down" : "chevron.up"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if isExpanded {
                QualityPipelineView(
                    run: run,
                    onCancel: { store.cancelQualityAssessment() },
                    onOpenReport: { store.openQualityReport() },
                    onRevealReport: { store.revealQualityReport() }
                )
            }
        }
    }

    // MARK: - Header & Independent Selectors

    private var commandHeaderBar: some View {
        @Bindable var bindableStore = store
        let projectName = store.activeProjectIdentity?.displayName ?? URL(fileURLWithPath: store.projectFolderPath).lastPathComponent
        let branch = store.activeProjectIdentity?.activeBranch ?? (store.projectContext?.gitBranch ?? store.selectedTargetBranch)
        let commitSHA = store.activeProjectIdentity?.currentCommitSHA ?? "HEAD"
        let totalDimensionsCount = QualityDimensionID.allCases.count

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text("QUALITY CENTER").font(.headline.weight(.bold))
                        Text("Project: \(projectName)").font(.subheadline.weight(.semibold)).foregroundStyle(.teal)
                    }
                    Text("Branch: \(branch) · Commit: \(commitSHA) · Path: \(store.projectFolderPath)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if let snap = store.outcomeQualitySnapshot {
                    let hasMeasuredScore = snap.overallQualityCard.currentVerifiedScore != nil && snap.overallQualityCard.evidenceCoveragePercent > 0
                    Chip(
                        text: hasMeasuredScore ? snap.overallQualityCard.verificationStatusLabel : "Not measured",
                        color: hasMeasuredScore ? .green : .gray
                    )
                    Chip(text: "Run \(snap.provenance.auditRunID.prefix(12))", color: .blue)
                } else {
                    Chip(text: "Not measured", color: .gray)
                }

                Picker("Depth", selection: $bindableStore.qualityAssessmentDepth) {
                    Text("Quick (static scans)").tag(QualityAssessmentDepth.quick)
                    Text("Full (build + tests)").tag(QualityAssessmentDepth.full)
                }
                .fixedSize()
                .help("Quick runs static scans only. Full runs the project's real build and tests.")

                Button(store.isRunningOutcomeQuality ? "Running…" : "Run") {
                    store.runOutcomeDrivenQualityExecution(forceFresh: true)
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                .disabled(store.isRunningOutcomeQuality)

                Button("Verify") {
                    store.selectedQualityExecutionMode = .preReleaseVerification
                    store.runOutcomeDrivenQualityExecution(forceFresh: true)
                }
                .buttonStyle(.bordered)
                .disabled(store.isRunningOutcomeQuality)

                if store.qualityReportURL != nil {
                    Button {
                        store.openQualityReport()
                    } label: {
                        Label("Open Web Report", systemImage: "safari")
                    }
                    .buttonStyle(.bordered)
                    .help("Open the generated HTML quality report in your browser.")
                }
            }

            // Independent Selectors: Dimensions + Execution Mode + Execution Scope
            HStack(spacing: 10) {
                Button {
                    showDimensionPicker.toggle()
                } label: {
                    Label("Dimensions (\(store.selectedQualityDimensions.count)/\(totalDimensionsCount))", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(.bordered)
                .popover(isPresented: $showDimensionPicker) {
                    dimensionSelectorPopover
                }

                Picker("Mode", selection: $bindableStore.selectedQualityExecutionMode) {
                    ForEach(QualityExecutionMode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .frame(maxWidth: 230)

                Picker("Scope", selection: $bindableStore.selectedQualityScopeKind) {
                    ForEach(QualityExecutionScopeKind.allCases) { s in
                        Text(s.rawValue).tag(s)
                    }
                }
                .frame(maxWidth: 200)

                if store.selectedQualityScopeKind != .entireRepository && store.selectedQualityScopeKind != .currentBranch {
                    TextField("Target path / IDs…", text: $bindableStore.selectedQualityScopeTarget)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 180)
                }

                Spacer()

                Picker("Profile", selection: $bindableStore.selectedQualityProfileCategory) {
                    ForEach(ProjectQualityProfileCategory.allCases) { p in
                        Text(p.rawValue).tag(p)
                    }
                }
                .frame(maxWidth: 210)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.background.secondary)
    }

    private var dimensionSelectorPopover: some View {
        let allDimensions = QualityDimensionID.allCases
        let selectedWeight = allDimensions
            .filter { store.selectedQualityDimensions.contains($0) }
            .reduce(0) { $0 + $1.defaultWeightPercent }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Select Quality Dimensions (\(store.selectedQualityDimensions.count)/\(allDimensions.count) · \(selectedWeight)% Weight)").font(.headline)
                Spacer()
                Button("All") { store.selectedQualityDimensions = Set(allDimensions) }
                    .controlSize(.small)
                Button("Clear") { store.selectedQualityDimensions = [] }
                    .controlSize(.small)
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(allDimensions) { dim in
                        Toggle(isOn: Binding(
                            get: { store.selectedQualityDimensions.contains(dim) },
                            set: { on in
                                if on { store.selectedQualityDimensions.insert(dim) }
                                else { store.selectedQualityDimensions.remove(dim) }
                            }
                        )) {
                            HStack {
                                Text(dim.displayName).font(.caption)
                                Spacer()
                                Text("\(dim.defaultWeightPercent)%").font(.caption2.monospaced()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .frame(height: 300)
        }
        .padding(14)
        .frame(width: 340)
    }

    private var sectionPickerBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(SectionTab.allCases) { tab in
                    Button {
                        activeSection = tab
                    } label: {
                        Text(tab.rawValue)
                            .font(.caption.weight(activeSection == tab ? .semibold : .regular))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(activeSection == tab ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08), in: Capsule())
                            .foregroundStyle(activeSection == tab ? Color.accentColor : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var emptyStateView: some View {
        let projectName = store.activeProjectIdentity?.displayName ?? URL(fileURLWithPath: store.projectFolderPath).lastPathComponent
        return VStack(alignment: .leading, spacing: 10) {
            Text("Not measured — No Verified Quality Measurement for \(projectName)")
                .font(.title3.weight(.semibold))
            Text("Fleet strictly isolates project quality data. Click Run to inspect \(projectName) at \(store.projectFolderPath) and compute evidence-backed scores, blockers, feature maturity, and release readiness.")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button("Run Quality Assessment") {
                    store.runOutcomeDrivenQualityExecution(forceFresh: true)
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                .disabled(store.isRunningOutcomeQuality)

                if store.qualityReportURL != nil {
                    Button {
                        store.openQualityReport()
                    } label: {
                        Label("Open Web Report", systemImage: "safari")
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 1. Overview (6 Executive Outcome Cards + Progression + Next Best Action + Goal Progress)

    private func overviewSection(_ snap: OutcomeQualityCommandCenterSnapshot) -> some View {
        @Bindable var bindableStore = store
        let hasOverallMeasurement = snap.overallQualityCard.currentVerifiedScore != nil && snap.overallQualityCard.evidenceCoveragePercent > 0
        let hasBlockersMeasurement = snap.inspectedFilesCount > 0 || !snap.findings.isEmpty
        let hasImprovementMeasurement = snap.improvementVelocityCard.iterationsCompleted > 0 && hasOverallMeasurement
        let hasFeaturesMeasurement = snap.featureReadinessCard.totalFeatures > 0
        let passedGatesCount = snap.releaseGates.filter { $0.outcome == .passed }.count
        let failedGatesCount = snap.releaseGates.filter { $0.outcome == .failed }.count
        let unverifiedGatesCount = snap.releaseGates.filter { $0.outcome != .passed && $0.outcome != .failed }.count
        let hasEfficiencyMeasurement = snap.executionEfficiencyCard.totalExecutionSeconds > 0 || !snap.iterations.isEmpty

        return VStack(alignment: .leading, spacing: 16) {
            // 6 Outcome Cards (3x2 grid)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                outcomeCard(
                    title: "QUALITY",
                    primary: hasOverallMeasurement
                        ? (snap.overallQualityCard.currentVerifiedScore.map { "\(Int($0.rounded())) / 100" } ?? "Not measured")
                        : "Not measured",
                    sub1: "Target: \(Int(snap.overallQualityCard.targetScore)) · Base: \(snap.overallQualityCard.baselineScore.map { "\(Int($0.rounded()))" } ?? "Not measured")",
                    sub2: "Evidence: \(formattedCoverage(snap.overallQualityCard.evidenceCoveragePercent, isMeasured: hasOverallMeasurement)) · \(hasOverallMeasurement ? snap.overallQualityCard.verificationStatusLabel : "Not measured")",
                    accent: hasOverallMeasurement ? scoreAccent(score: snap.overallQualityCard.currentVerifiedScore, target: snap.overallQualityCard.targetScore) : .gray
                )
                outcomeCard(
                    title: "BLOCKERS",
                    primary: hasBlockersMeasurement
                        ? "\(snap.criticalBlockersCard.unresolvedP0Count) P0 · \(snap.criticalBlockersCard.unresolvedP1Count) P1"
                        : "Not measured",
                    sub1: hasBlockersMeasurement
                        ? "\(snap.criticalBlockersCard.resolvedBlockersCount) resolved · \(snap.criticalBlockersCard.newlyIntroducedCount) new"
                        : "No source files inspected",
                    sub2: hasBlockersMeasurement
                        ? (snap.criticalBlockersCard.releaseBlockingConditions.isEmpty
                            ? (unverifiedGatesCount > 0 ? "\(unverifiedGatesCount) gate(s) not verified" : "No release blockers")
                            : "\(snap.criticalBlockersCard.releaseBlockingConditions.count) release-blocking condition(s)")
                        : "Not measured",
                    accent: !hasBlockersMeasurement
                        ? .gray
                        : (snap.criticalBlockersCard.unresolvedP0Count > 0 ? .red : (snap.criticalBlockersCard.unresolvedP1Count > 0 ? .orange : .green))
                )
                outcomeCard(
                    title: "IMPROVEMENT",
                    primary: hasImprovementMeasurement
                        ? (snap.overallQualityCard.changeSinceBaseline.map { String(format: "%+.1f pts", $0) } ?? "Not measured")
                        : "Not measured",
                    sub1: hasImprovementMeasurement
                        ? "\(snap.improvementVelocityCard.iterationsCompleted) iteration(s) · \(snap.overallQualityCard.changeSinceBaseline != nil ? String(format: "%+.1f/iter", snap.improvementVelocityCard.pointsPerIteration) : "Not measured")"
                        : "No verified iterations",
                    sub2: hasImprovementMeasurement
                        ? (snap.improvementVelocityCard.hasPlateaued
                            ? "Plateau detected · \(snap.improvementVelocityCard.recentRegressionsCount) regressions"
                            : (snap.findings.isEmpty
                                ? "Resolution: Not measured · \(snap.improvementVelocityCard.recentRegressionsCount) regressions"
                                : "Resolved \(Int(snap.improvementVelocityCard.findingResolutionRatePercent.rounded()))% · \(snap.improvementVelocityCard.recentRegressionsCount) regressions"))
                        : "Not measured",
                    accent: !hasImprovementMeasurement
                        ? .gray
                        : (snap.improvementVelocityCard.recentRegressionsCount > 0 ? .red : (snap.improvementVelocityCard.totalChangeSinceBaseline > 0 ? .green : .secondary))
                )
                outcomeCard(
                    title: "FEATURES",
                    primary: hasFeaturesMeasurement
                        ? "\(snap.featureReadinessCard.productionReadyCount + snap.featureReadinessCard.validatedCount)/\(snap.featureReadinessCard.totalFeatures) ready"
                        : "Not measured",
                    sub1: hasFeaturesMeasurement
                        ? "\(Int(snap.featureReadinessCard.readinessPercent.rounded()))% M4+ readiness"
                        : "No project features discovered",
                    sub2: hasFeaturesMeasurement
                        ? "M5:\(snap.featureReadinessCard.productionReadyCount) M4:\(snap.featureReadinessCard.validatedCount) M2-3:\(snap.featureReadinessCard.incompleteCount) M0-1:\(snap.featureReadinessCard.unverifiedOrPrototypeCount)"
                        : "Not measured",
                    accent: !hasFeaturesMeasurement ? .gray : (snap.featureReadinessCard.readinessPercent >= snap.overallQualityCard.targetScore ? .green : .orange)
                )
                outcomeCard(
                    title: "RELEASE",
                    primary: releaseReadinessDisplayTitle(snap.releaseReadinessCard.status),
                    sub1: snap.releaseGates.isEmpty
                        ? "Not verified"
                        : "\(passedGatesCount)/\(snap.releaseGates.count) passed · \(failedGatesCount) failed · \(unverifiedGatesCount) not verified",
                    sub2: releaseCardSubtitle(
                        blockingGateNames: snap.releaseReadinessCard.blockingGateNames,
                        passedGatesCount: passedGatesCount,
                        failedGatesCount: failedGatesCount,
                        unverifiedGatesCount: unverifiedGatesCount,
                        totalGatesCount: snap.releaseGates.count
                    ),
                    accent: releaseReadinessColor(snap.releaseReadinessCard.status)
                )
                outcomeCard(
                    title: "EFFICIENCY",
                    primary: hasEfficiencyMeasurement
                        ? (snap.executionEfficiencyCard.verifiedOutcomesCount > 0
                            ? String(format: "%.1f verified/hr", snap.executionEfficiencyCard.verifiedOutcomesPerHour)
                            : String(format: "%.1fs elapsed", snap.executionEfficiencyCard.totalExecutionSeconds))
                        : "Not measured",
                    sub1: hasEfficiencyMeasurement
                        ? "\(snap.executionEfficiencyCard.verifiedOutcomesCount) verified · \(snap.executionEfficiencyCard.failedExecutionsCount) failed"
                        : "No verified runs recorded",
                    sub2: hasEfficiencyMeasurement
                        ? "\(String(format: "%.1fs", snap.executionEfficiencyCard.totalExecutionSeconds)) · \(snap.executionEfficiencyCard.totalCostUSD > 0 ? String(format: "$%.2f", snap.executionEfficiencyCard.totalCostUSD) : "Cost: Not measured") · \(snap.executionEfficiencyCard.totalTokens > 0 ? "\(snap.executionEfficiencyCard.totalTokens) tok" : "Tokens: Not measured")"
                        : "Not measured",
                    accent: hasEfficiencyMeasurement ? .blue : .gray
                )
            }

            // Quality Progression Strip
            VStack(alignment: .leading, spacing: 6) {
                Text("QUALITY PROGRESSION").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if let base = snap.overallQualityCard.baselineScore, hasOverallMeasurement {
                            Chip(text: "Baseline \(Int(base.rounded()))", color: .secondary)
                        } else {
                            Chip(text: "Baseline: Not measured", color: .gray)
                        }
                        ForEach(snap.trendHistory.suffix(6)) { pt in
                            Text("→").foregroundStyle(.secondary)
                            Chip(text: "#\(pt.iterationNumber): \(Int(pt.overallScore.rounded()))", color: pt.verifiedImprovementDelta >= 0 ? .teal : .red)
                        }
                        Text("→").foregroundStyle(.secondary)
                        Chip(text: "Target \(Int(snap.overallQualityCard.targetScore))", color: .green)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))

            // Next Best Action Banner
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("NEXT BEST ACTION").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    Spacer()
                    if let top = snap.nextBestActions.first {
                        Chip(text: top.priority.rawValue, color: top.priority == .p0 ? .red : .orange)
                        Chip(text: "Impact: \(top.impactLabel)", color: .blue)
                        Chip(text: "Effort: \(top.effortLabel)", color: .secondary)
                    }
                }
                if let top = snap.nextBestActions.first {
                    Text(top.title).font(.headline)
                    Text("Expected outcome: \(top.expectedOutcome) (\(top.rationale))")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Button("Inspect Evidence") {
                            inspectedEvidenceFinding = snap.findings.first { $0.canonicalFindingID == top.findingID }
                        }
                        .buttonStyle(.bordered)
                        Button("Remediate") {
                            store.executeNextBestActionRemediation(top)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.teal)
                        Button("Verify") {
                            store.verifyQualityFindingResolution(findingID: top.findingID)
                        }
                        .buttonStyle(.bordered)
                    }
                } else if !hasOverallMeasurement {
                    Text("Not measured — run a quality assessment to discover and prioritize remediation actions.")
                        .font(.callout).foregroundStyle(.secondary)
                } else if snap.releaseReadinessCard.status != .ready {
                    Text("No open finding actions, but \(unverifiedGatesCount) release gate(s) are not verified and \(failedGatesCount) failed.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text("No open prioritized remediation actions from verified checks.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))

            // Goal Progress Panel
            VStack(alignment: .leading, spacing: 8) {
                Text("QUALITY GOAL & CONVERGENCE").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    TextField("Enter quality goal (e.g., Improve overall quality to 85%, eliminate all P0 findings)…", text: $bindableStore.qualityGoalText)
                        .textFieldStyle(.roundedBorder)
                    Button("Apply & Measure") {
                        store.runOutcomeDrivenQualityExecution(forceFresh: true)
                    }
                    .buttonStyle(.bordered)
                }
                HStack(spacing: 16) {
                    Text("Baseline: \(hasOverallMeasurement ? (snap.goalProgress.baselineScore.map { String(format: "%.1f", $0) } ?? "Not measured") : "Not measured")")
                    Text("Current: \(hasOverallMeasurement ? (snap.goalProgress.currentVerifiedMeasurement.map { String(format: "%.1f", $0) } ?? "Not measured") : "Not measured")")
                    Text("Target: \(String(format: "%.0f", snap.goalProgress.targetScore))")
                    Text("Gap: \(hasOverallMeasurement ? (snap.goalProgress.remainingGap.map { String(format: "%.1f pts", $0) } ?? "Not measured") : "Not measured")")
                    Text("Loops: \(snap.goalProgress.iterationsCompleted)/\(snap.goalProgress.goal.maxIterations)")
                }
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                if let stop = snap.goalProgress.stopReason {
                    Chip(text: "Stop/Escalate: \(stop.rawValue)", color: stop == .targetAchieved ? .green : .orange)
                }
            }
            .padding(14)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func outcomeCard(title: String, primary: String, sub1: String, sub2: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                Spacer()
                Circle().fill(accent).frame(width: 8, height: 8)
            }
            Text(primary)
                .font(.title2.weight(.bold).monospacedDigit())
                .foregroundStyle(accent == .secondary ? .primary : accent)
            Text(sub1).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(sub2).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - 2. Quality Dimensions (Horizontal Interactive Progress Bars)

    private func dimensionsSection(_ snap: OutcomeQualityCommandCenterSnapshot) -> some View {
        let totalCount = snap.dimensionRows.count
        let measuredCount = snap.dimensionRows.filter { isDimensionMeasured($0) }.count
        let notMeasuredCount = max(0, totalCount - measuredCount)

        return VStack(alignment: .leading, spacing: 10) {
            Text("\(totalCount) Configurable Quality Dimensions (\(measuredCount) measured · \(notMeasuredCount) not measured)")
                .font(.headline)
            Text("Click any dimension to inspect criteria, evidence, findings, and remediation options. Unchecked dimensions show Not measured and are excluded from aggregate scores.")
                .font(.caption).foregroundStyle(.secondary)

            ForEach(snap.dimensionRows) { row in
                let measured = isDimensionMeasured(row)
                Button {
                    inspectedDimension = row
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 12) {
                            Text(row.dimension.shortName)
                                .font(.callout.weight(.semibold))
                                .frame(width: 190, alignment: .leading)

                            GeometryReader { geo in
                                let score = measured ? row.currentVerifiedScore : nil
                                let pct = max(0, min(1, (score ?? 0) / 100.0))
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.18))
                                    if score != nil {
                                        RoundedRectangle(cornerRadius: 4).fill(semanticColor(for: row.status))
                                            .frame(width: geo.size.width * pct)
                                    }
                                }
                            }
                            .frame(height: 10)

                            Text(measured ? (row.currentVerifiedScore.map { "\(Int($0.rounded())) / \(Int(row.targetScore))" } ?? "Not measured") : "Not measured")
                                .font(.callout.monospacedDigit().weight(.semibold))
                                .foregroundStyle(measured ? .primary : .secondary)
                                .frame(minWidth: 104, alignment: .trailing)

                            if measured, let d = row.deltaFromBaseline {
                                Text(d >= 0 ? "↑ \(Int(abs(d).rounded()))" : "↓ \(Int(abs(d).rounded()))")
                                    .font(.caption.monospacedDigit().weight(.bold))
                                    .foregroundStyle(d > 0 ? .green : (d < 0 ? .red : .secondary))
                                    .frame(width: 44, alignment: .trailing)
                            } else {
                                Text("—")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 44, alignment: .trailing)
                            }

                            Chip(
                                text: dimensionStatusDisplayLabel(for: row),
                                color: measured ? semanticColor(for: row.status) : .gray
                            )
                        }

                        HStack(spacing: 14) {
                            Text("Weight \(row.weightPercent)% · Evidence: \(formattedCoverage(row.evidenceCoveragePercent, isMeasured: measured)) · Open Crit \(row.openCriticalFindingsCount) (\(row.openTotalFindingsCount) total)")
                            Spacer()
                            Text("Next: \(row.recommendedNextAction)").lineLimit(1)
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Inspect Criteria & Evidence") { inspectedDimension = row }
                    Button("Remediate This Dimension") {
                        store.selectedQualityDimensions = [row.dimension]
                        store.selectedQualityExecutionMode = .targetedRemediation
                        store.runOutcomeDrivenQualityExecution(forceFresh: true)
                    }
                }
            }
        }
    }

    // MARK: - 3. Findings Management (Kanban + Compact Table)

    private func findingsSection(_ snap: OutcomeQualityCommandCenterSnapshot) -> some View {
        let filtered = snap.findings.filter { f in
            (findingDimensionFilter == nil || f.primaryDimension == findingDimensionFilter) &&
            (findingSeverityFilter == nil || f.severity == findingSeverityFilter) &&
            (findingSearchText.isEmpty || f.title.localizedCaseInsensitiveContains(findingSearchText) || f.filePath.localizedCaseInsensitiveContains(findingSearchText))
        }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("Persistent Findings Registry (\(filtered.count)/\(snap.findings.count))").font(.headline)
                Spacer()
                TextField("Search title or file…", text: $findingSearchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
                Picker("Severity", selection: $findingSeverityFilter) {
                    Text("All Severities").tag(OutcomeFindingSeverity?.none)
                    ForEach(OutcomeFindingSeverity.allCases, id: \.self) { s in
                        Text(s.rawValue).tag(OutcomeFindingSeverity?.some(s))
                    }
                }
                .frame(width: 125)
                Picker("Dimension", selection: $findingDimensionFilter) {
                    Text("All Dimensions").tag(QualityDimensionID?.none)
                    ForEach(QualityDimensionID.allCases) { d in
                        Text(d.shortName).tag(QualityDimensionID?.some(d))
                    }
                }
                .frame(width: 155)
                Picker("Layout", selection: $findingsKanbanMode) {
                    Text("Kanban").tag(true)
                    Text("Table").tag(false)
                }
                .pickerStyle(.segmented)
                .frame(width: 140)
            }

            if findingsKanbanMode {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(OutcomeFindingLifecycleState.primaryKanbanColumns) { col in
                            let colItems = filtered.filter { $0.status == col }
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(col.rawValue).font(.caption.weight(.bold))
                                    Spacer()
                                    Chip(text: "\(colItems.count)", color: col == .verifiedResolved ? .green : .secondary)
                                }
                                ForEach(colItems.prefix(12)) { f in
                                    findingCard(f)
                                }
                                if colItems.isEmpty {
                                    Text("Empty").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .padding(10)
                            .frame(width: 220, alignment: .topLeading)
                            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            } else {
                ForEach(filtered) { f in
                    HStack(spacing: 10) {
                        Chip(text: f.severity.rawValue, color: f.severity == .p0 ? .red : (f.severity == .p1 ? .orange : .blue))
                        Chip(text: f.status.rawValue, color: f.status == .verifiedResolved ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(f.title).font(.caption.weight(.semibold))
                            Text("\(f.primaryDimension.shortName) · \(f.filePath):\(f.lineRange) · Owner: \(f.owner)")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Inspect") { inspectedEvidenceFinding = f }.controlSize(.mini)
                        if f.status != .verifiedResolved {
                            Button("Verify Close") {
                                store.verifyQualityFindingResolution(findingID: f.canonicalFindingID)
                            }.controlSize(.mini)
                        }
                    }
                    .padding(8)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private func findingCard(_ f: OutcomeQualityFinding) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Chip(text: f.severity.rawValue, color: f.severity == .p0 ? .red : (f.severity == .p1 ? .orange : .blue))
                Spacer()
                Text(f.primaryDimension.shortName).font(.caption2).foregroundStyle(.secondary)
            }
            Text(f.title).font(.caption.weight(.semibold)).lineLimit(2)
            Text("\(f.filePath):\(f.lineRange)").font(.caption2.monospaced()).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(8)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 6))
        .contextMenu {
            Button("Inspect Evidence") { inspectedEvidenceFinding = f }
            Button("Prioritize") { store.transitionQualityFinding(findingID: f.canonicalFindingID, to: .prioritized) }
            Button("Start Remediation") { store.transitionQualityFinding(findingID: f.canonicalFindingID, to: .remediationInProgress) }
            Button("Verify Resolved (Independent)") { store.verifyQualityFindingResolution(findingID: f.canonicalFindingID) }
            Button("Defer with Justification") { store.transitionQualityFinding(findingID: f.canonicalFindingID, to: .deferred, rationale: "Deferred by operator") }
        }
    }

    // MARK: - 4. Feature Maturity (Project-Specific Stacked Bar & Matrix)

    private func featureMaturitySection(_ snap: OutcomeQualityCommandCenterSnapshot) -> some View {
        let filtered = snap.features.filter { f in
            if let mf = maturityFilter, f.maturity < mf { return false }
            if criticalityFilter != "All", f.criticality.caseInsensitiveCompare(criticalityFilter) != .orderedSame { return false }
            return true
        }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Project Feature Maturity (\(filtered.count)/\(snap.features.count) · \(snap.projectDisplayName))").font(.headline)
                Spacer()
                Picker("Criticality", selection: $criticalityFilter) {
                    Text("All Criticality").tag("All")
                    Text("Critical").tag("Critical")
                    Text("High").tag("High")
                }
                .frame(width: 140)
                Picker("Min Level", selection: $maturityFilter) {
                    Text("All M0–M5").tag(FeatureMaturityLevel?.none)
                    ForEach(FeatureMaturityLevel.allCases, id: \.self) { lvl in
                        Text("≥ \(lvl.code)").tag(FeatureMaturityLevel?.some(lvl))
                    }
                }
                .frame(width: 120)
            }

            // Horizontal Stacked Bar
            if !snap.features.isEmpty {
                GeometryReader { geo in
                    let total = Double(snap.features.count)
                    HStack(spacing: 2) {
                        stackedSegment(count: snap.featureReadinessCard.productionReadyCount, total: total, width: geo.size.width, color: .green, label: "M5")
                        stackedSegment(count: snap.featureReadinessCard.validatedCount, total: total, width: geo.size.width, color: .teal, label: "M4")
                        stackedSegment(count: snap.featureReadinessCard.incompleteCount, total: total, width: geo.size.width, color: .orange, label: "M2-3")
                        stackedSegment(count: snap.featureReadinessCard.unverifiedOrPrototypeCount, total: total, width: geo.size.width, color: .gray, label: "M0-1")
                    }
                }
                .frame(height: 16)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }

            if snap.features.isEmpty {
                Text("Not measured — no project-specific features discovered.").font(.caption).foregroundStyle(.secondary)
            } else if filtered.isEmpty {
                Text("No project-specific features discovered matching current filters.").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(filtered) { f in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Chip(text: f.maturity.title, color: f.maturity >= .m4Validated ? .green : (f.maturity >= .m2Partial ? .orange : .gray))
                            Text(f.name).font(.callout.weight(.semibold))
                            Spacer()
                            Chip(text: "Required \(f.requiredMaturity.code)", color: .blue)
                            Chip(text: f.criticality, color: f.criticality == "Critical" ? .red : .secondary)
                        }
                        Text(f.descriptionAndPurpose).font(.caption).foregroundStyle(.secondary)
                        Text("Location: \(f.implementationLocation) · Commit: \(f.lastVerifiedCommit) · Tests: \(f.testCoverage.isEmpty ? "Not measured" : f.testCoverage)")
                            .font(.caption2.monospaced()).foregroundStyle(.secondary)
                        if !f.remainingAcceptanceCriteria.isEmpty {
                            Text("Remaining for next level: \(f.remainingAcceptanceCriteria.joined(separator: "; "))")
                                .font(.caption2).foregroundStyle(.orange)
                        }
                    }
                    .padding(10)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    @ViewBuilder
    private func stackedSegment(count: Int, total: Double, width: CGFloat, color: Color, label: String) -> some View {
        if count > 0 {
            Rectangle()
                .fill(color)
                .frame(width: max(8, width * (Double(count) / max(1.0, total))))
                .overlay(Text("\(label):\(count)").font(.system(size: 9, weight: .bold)).foregroundStyle(.white))
        }
    }

    // MARK: - 5. Improvement Loops (Expandable Cards + Side-by-Side Comparison)

    private func improvementLoopsSection(_ snap: OutcomeQualityCommandCenterSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Visual Improvement Loop Observatory (\(snap.iterations.count) iteration(s))").font(.headline)

            if snap.iterations.count >= 2 {
                HStack(spacing: 10) {
                    Text("Compare Iterations:").font(.caption.weight(.semibold))
                    Picker("Left", selection: $compareLeftLoop) {
                        Text("Select…").tag(Int?.none)
                        ForEach(snap.iterations) { it in
                            Text("Iter #\(it.loopNumber)").tag(Int?.some(it.loopNumber))
                        }
                    }.frame(width: 120)
                    Picker("Right", selection: $compareRightLoop) {
                        Text("Select…").tag(Int?.none)
                        ForEach(snap.iterations) { it in
                            Text("Iter #\(it.loopNumber)").tag(Int?.some(it.loopNumber))
                        }
                    }.frame(width: 120)
                    if let l = compareLeftLoop, let r = compareRightLoop,
                       let leftIt = snap.iterations.first(where: { $0.loopNumber == l }),
                       let rightIt = snap.iterations.first(where: { $0.loopNumber == r }) {
                        let scoreDeltaLabel: String = if let rScore = rightIt.newScore, let lScore = leftIt.newScore {
                            String(format: "%+.1f", rScore - lScore)
                        } else {
                            "Not measured"
                        }
                        Text("Score Δ: \(scoreDeltaLabel) · Prompt changed: \(leftIt.promptContentHash != rightIt.promptContentHash ? "Yes" : "No")")
                            .font(.caption.monospaced())
                            .foregroundStyle(.teal)
                    }
                }
                .padding(10)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
            }

            if snap.iterations.isEmpty {
                Text("Not measured — no quality improvement iterations recorded yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ForEach(snap.iterations.reversed()) { it in
                let hasScorePair = it.previousScore != nil && it.newScore != nil
                let hasTestsMeasured = it.testsPassed > 0 || it.testsFailed > 0
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(String(format: "ITERATION %03d", it.loopNumber)).font(.headline.monospaced())
                        Chip(text: it.lifecycleStage.rawValue, color: it.lifecycleStage == .improvementConfirmed ? .green : (it.lifecycleStage == .improvementRejected ? .orange : .red))
                        Spacer()
                        Text("Prompt \(it.promptVersion) · \(String(format: "%.1fs", it.executionSeconds))")
                            .font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 16) {
                        Text("Quality: \(it.previousScore.map { "\(Int($0.rounded()))" } ?? "Not measured") → \(it.newScore.map { "\(Int($0.rounded()))" } ?? "Not measured")")
                        Text("Verified Δ: \(hasScorePair ? String(format: "%+.1f", it.verifiedImprovementDelta) : "Not measured")")
                            .foregroundStyle(hasScorePair ? (it.verifiedImprovementDelta > 0 ? .green : (it.verifiedImprovementDelta < 0 ? .red : .secondary)) : .secondary)
                        Text("Resolved: \(it.findingsResolved) · New: \(it.newFindings) · Regressions: \(it.regressions)")
                        Text("Tests: \(hasTestsMeasured ? "\(it.testsPassed) pass / \(it.testsFailed) fail" : "Not measured")")
                    }
                    .font(.caption.monospaced())

                    HStack(spacing: 8) {
                        Button(expandedIterationIDs.contains(it.id) ? "Hide Details" : "Inspect [Prompt · Changes · Evidence]") {
                            if expandedIterationIDs.contains(it.id) { expandedIterationIDs.remove(it.id) }
                            else { expandedIterationIDs.insert(it.id) }
                        }
                        .controlSize(.small)
                        Button("Compare") {
                            compareRightLoop = it.loopNumber
                            compareLeftLoop = max(1, it.loopNumber - 1)
                        }
                        .controlSize(.small)
                    }

                    if expandedIterationIDs.contains(it.id) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Prompt (\(it.promptContentHash)): \(it.promptSummary)").font(.caption2)
                            Text("Model: \(it.modelUsed) @ \(it.machineUsed) · Commit: \(it.commitSHA)").font(.caption2.monospaced()).foregroundStyle(.secondary)
                            Text("Changes: \(it.changesImplemented.joined(separator: ", "))").font(.caption2).foregroundStyle(.secondary)
                            Text("Evidence: \(it.verificationEvidence.joined(separator: " | "))").font(.caption2).foregroundStyle(.teal)
                        }
                        .padding(8)
                        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                .padding(12)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    // MARK: - 6. Release Readiness & Mandatory Gates

    private func releaseReadinessSection(_ snap: OutcomeQualityCommandCenterSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("RELEASE READINESS: \(releaseReadinessDisplayTitle(snap.releaseReadinessCard.status))")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(releaseReadinessColor(snap.releaseReadinessCard.status))
                Spacer()
                Text("Aggregate quality score never overrides a failed mandatory gate.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if snap.releaseGates.isEmpty {
                Text("Not verified — no release gates have been evaluated for this project.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ForEach(snap.releaseGates) { gate in
                let isPassed = gate.outcome == .passed
                let isFailed = gate.outcome == .failed
                HStack(spacing: 10) {
                    Image(systemName: isPassed ? "checkmark.circle.fill" : (isFailed ? "xmark.octagon.fill" : "questionmark.circle"))
                        .foregroundStyle(gateOutcomeColor(gate.outcome))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(gate.kind.rawValue).font(.callout.weight(.semibold))
                        Text("\(gate.detail) · Evidence: \(gate.evidenceReference.isEmpty ? "Not measured" : gate.evidenceReference)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Chip(text: gateOutcomeLabel(gate.outcome), color: gateOutcomeColor(gate.outcome))
                    Chip(text: gate.blocking ? "Mandatory" : "Advisory", color: gate.blocking ? .red : .secondary)
                }
                .padding(10)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
            }

            HStack {
                Toggle("I authorize merge/release verification for \(snap.projectDisplayName) (\(snap.provenance.commitSHA))", isOn: $releaseAuthorizationConfirmed)
                    .font(.caption)
                Spacer()
                Button("Run Pre-Release Verification") {
                    store.selectedQualityExecutionMode = .preReleaseVerification
                    store.runOutcomeDrivenQualityExecution(forceFresh: true)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!releaseAuthorizationConfirmed)
            }
            .padding(10)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    // MARK: - 7. Audit History (Trend Charts + Scope Breakdown)

    private func auditHistorySection(_ snap: OutcomeQualityCommandCenterSnapshot) -> some View {
        let hasTrendSnapshots = !snap.trendHistory.isEmpty
        let hasFeaturesMeasured = !snap.features.isEmpty && hasTrendSnapshots
        let hasEvidenceMeasured = snap.trendHistory.contains { $0.evidenceCoveragePercent > 0 }
        let hasCostMeasured = snap.trendHistory.contains { $0.executionCostUSD > 0 }

        return VStack(alignment: .leading, spacing: 14) {
            Text("Quality Evolution & Audit History (\(snap.trendHistory.count) snapshot(s))").font(.headline)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                trendChartCard(
                    title: "1. Overall Quality vs Target",
                    values: hasTrendSnapshots ? snap.trendHistory.map(\.overallScore) : [],
                    target: snap.overallQualityCard.targetScore,
                    color: .teal
                )
                trendChartCard(
                    title: "2. Critical Findings Over Time",
                    values: hasTrendSnapshots ? snap.trendHistory.map { Double($0.criticalFindingsCount) } : [],
                    target: nil,
                    color: .red
                )
                trendChartCard(
                    title: "3. Resolved Findings Cumulative",
                    values: hasTrendSnapshots ? snap.trendHistory.map { Double($0.resolvedFindingsCount) } : [],
                    target: nil,
                    color: .green
                )
                trendChartCard(
                    title: "4. Feature Maturity M4+ (%)",
                    values: hasFeaturesMeasured ? snap.trendHistory.map(\.featureReadinessPercent) : [],
                    target: nil,
                    color: .purple
                )
                trendChartCard(
                    title: "5. Evidence Coverage (%)",
                    values: hasEvidenceMeasured ? snap.trendHistory.map(\.evidenceCoveragePercent) : [],
                    target: nil,
                    color: .blue
                )
                trendChartCard(
                    title: "6. Execution Cost ($) vs Runs",
                    values: hasCostMeasured ? snap.trendHistory.map(\.executionCostUSD) : [],
                    target: nil,
                    color: .orange
                )
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Inspected vs Excluded Repository Scope").font(.subheadline.weight(.semibold))
                Text("Inspected source files: \(snap.inspectedFilesCount) · Excluded files: \(snap.excludedFilesCount)")
                    .font(.caption.monospaced())
                if !snap.uninspectedAreas.isEmpty {
                    Text("Uninspected / non-source breakdown: \(snap.uninspectedAreas.joined(separator: " · "))")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))

            ForEach(snap.trendHistory.reversed()) { pt in
                Button {
                    selectedTrendPoint = pt
                } label: {
                    HStack {
                        Text("Iter #\(pt.iterationNumber) · \(pt.runID.prefix(12))").font(.caption.weight(.semibold))
                        Text(pt.timestamp.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        let evText = pt.evidenceCoveragePercent > 0 ? String(format: "%.0f%%", pt.evidenceCoveragePercent) : "Not measured"
                        Text("\(String(format: "%.1f%%", pt.overallScore)) · Ev \(evText) · Crit \(pt.criticalFindingsCount)")
                            .font(.caption.monospacedDigit())
                    }
                    .padding(8)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }

            if let sel = selectedTrendPoint {
                let costLabel = sel.executionCostUSD > 0 ? String(format: "$%.2f", sel.executionCostUSD) : "Not measured"
                Text("Selected Historical Point #\(sel.iterationNumber): Score \(String(format: "%.1f", sel.overallScore)) · Δ \(String(format: "%+.1f", sel.verifiedImprovementDelta)) · Cost \(costLabel)")
                    .font(.caption.monospaced())
                    .padding(8)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    private func trendChartCard(title: String, values: [Double], target: Double?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.caption.weight(.semibold))
                Spacer()
                if let last = values.last {
                    Text(String(format: "%.1f", last)).font(.caption.monospacedDigit().weight(.bold)).foregroundStyle(color)
                } else {
                    Text("Not measured").font(.caption).foregroundStyle(.secondary)
                }
            }
            GeometryReader { geo in
                let maxVal = max(target ?? 1, (values.max() ?? 100), 1)
                let minVal = min(0, values.min() ?? 0)
                let span = max(1, maxVal - minVal)
                ZStack(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.08))
                    if values.count >= 2 {
                        Path { path in
                            for (idx, v) in values.enumerated() {
                                let x = geo.size.width * CGFloat(idx) / CGFloat(max(1, values.count - 1))
                                let y = geo.size.height * (1.0 - CGFloat((v - minVal) / span))
                                if idx == 0 { path.move(to: CGPoint(x: x, y: y)) }
                                else { path.addLine(to: CGPoint(x: x, y: y)) }
                            }
                        }
                        .stroke(color, lineWidth: 2)
                    } else if let only = values.first {
                        let y = geo.size.height * (1.0 - CGFloat((only - minVal) / span))
                        Circle().fill(color).frame(width: 6, height: 6).position(x: geo.size.width / 2, y: y)
                    }
                }
            }
            .frame(height: 54)
        }
        .padding(10)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - 8. Quality Profiles & Verified Learning Outcomes

    private func qualityProfilesSection(_ snap: OutcomeQualityCommandCenterSnapshot) -> some View {
        let strategiesText = snap.learningOutcomes.topRemediationStrategies.isEmpty
            ? "Not measured"
            : snap.learningOutcomes.topRemediationStrategies.joined(separator: " · ")
        let resolutionRateText = snap.findings.isEmpty
            ? "Not measured"
            : String(format: "%.1f%%", snap.learningOutcomes.failureRateReductionPercent)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Project Quality Profiles & Learning Outcomes").font(.headline)
                Spacer()
                Chip(text: "Recommended: \(snap.recommendedProfileCategory.rawValue)", color: .blue)
            }
            Text("Auto-detection recommends a profile based on repository structure without silently activating unapproved criteria.")
                .font(.caption).foregroundStyle(.secondary)

            ForEach(VersionedProjectQualityProfile.builtInProfiles()) { prof in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(prof.title).font(.callout.weight(.semibold))
                            Chip(text: "v\(prof.version)", color: .secondary)
                            if prof.category == store.selectedQualityProfileCategory {
                                Chip(text: "ACTIVE", color: .green)
                            } else if prof.category == snap.recommendedProfileCategory {
                                Chip(text: "RECOMMENDED", color: .blue)
                            }
                        }
                        Text(prof.description).font(.caption).foregroundStyle(.secondary)
                        Text("Mandatory rules: \(prof.mandatorySafetyRules.joined(separator: " · "))")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(prof.category == store.selectedQualityProfileCategory ? "Selected" : "Activate") {
                        store.selectedQualityProfileCategory = prof.category
                        store.runOutcomeDrivenQualityExecution(forceFresh: true)
                    }
                    .controlSize(.small)
                    .disabled(prof.category == store.selectedQualityProfileCategory)
                }
                .padding(10)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Verified Learning Outcomes").font(.subheadline.weight(.semibold))
                Text("Top Strategies: \(strategiesText)")
                    .font(.caption)
                Text("Recurring Defects: \(snap.learningOutcomes.recurringDefectsCount) · User Accepted Risk: \(snap.learningOutcomes.userAcceptedCount) · Deferred/FP: \(snap.learningOutcomes.userDeferredOrRejectedCount) · Resolution Rate: \(resolutionRateText)")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    // MARK: - Honesty & Semantic Helpers

    private func isDimensionMeasured(_ row: QualityDimensionRowSummary) -> Bool {
        guard row.status != .insufficientEvidence && row.status != .notApplicable else { return false }
        guard row.currentVerifiedScore != nil && row.evidenceCoveragePercent > 0 else { return false }
        return true
    }

    private func dimensionStatusDisplayLabel(for row: QualityDimensionRowSummary) -> String {
        if row.status == .notApplicable {
            return "Not Applicable"
        }
        if row.status == .executing {
            return row.status.rawValue
        }
        guard isDimensionMeasured(row) else {
            return "Not measured"
        }
        return row.status.rawValue
    }

    private func formattedCoverage(_ percent: Double?, isMeasured: Bool = true) -> String {
        guard isMeasured, let percent, percent > 0 else {
            return "Not measured"
        }
        return "\(Int(percent.rounded()))%"
    }

    private func gateOutcomeLabel(_ outcome: GateCheckOutcome) -> String {
        switch outcome {
        case .passed:
            return "Passed"
        case .failed:
            return "Failed"
        case .unverified:
            return "Not verified"
        }
    }

    private func gateOutcomeColor(_ outcome: GateCheckOutcome) -> Color {
        switch outcome {
        case .passed:
            return .green
        case .failed:
            return .red
        case .unverified:
            return .gray
        }
    }

    private func releaseReadinessDisplayTitle(_ status: ReleaseReadinessStatus) -> String {
        switch status {
        case .ready:
            return "READY"
        case .conditional:
            return "CONDITIONAL"
        case .blocked:
            return "BLOCKED"
        case .unverified:
            return "NOT VERIFIED"
        }
    }

    private func releaseReadinessColor(_ status: ReleaseReadinessStatus) -> Color {
        switch status {
        case .ready:
            return .green
        case .conditional:
            return .orange
        case .blocked:
            return .red
        case .unverified:
            return .gray
        }
    }

    private func releaseCardSubtitle(
        blockingGateNames: [String],
        passedGatesCount: Int,
        failedGatesCount: Int,
        unverifiedGatesCount: Int,
        totalGatesCount: Int
    ) -> String {
        if let firstBlocking = blockingGateNames.first {
            return firstBlocking
        }
        if totalGatesCount == 0 {
            return "Not verified"
        }
        if failedGatesCount > 0 {
            return "\(failedGatesCount) mandatory gate(s) failed"
        }
        if unverifiedGatesCount > 0 {
            return "\(unverifiedGatesCount) gate(s) not verified"
        }
        if passedGatesCount == totalGatesCount {
            return "All mandatory gates passed"
        }
        return "Not verified"
    }

    private func semanticColor(for status: DimensionSemanticStatus) -> Color {
        switch status {
        case .targetAchieved: .green
        case .belowTarget: .orange
        case .criticalFailureOrRegression: .red
        case .insufficientEvidence, .notApplicable: .gray
        case .executing: .blue
        }
    }

    private func scoreAccent(score: Double?, target: Double) -> Color {
        guard let score else { return .gray }
        return score >= target ? .green : .orange
    }
}

private struct DimensionDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let dimension: QualityDimensionRowSummary
    let onRemediate: () -> Void

    private var isMeasured: Bool {
        dimension.status != .insufficientEvidence
            && dimension.status != .notApplicable
            && dimension.currentVerifiedScore != nil
            && dimension.evidenceCoveragePercent > 0
    }

    var body: some View {
        let scoreLabel = isMeasured
            ? (dimension.currentVerifiedScore.map { String(format: "%.1f", $0) } ?? "Not measured")
            : "Not measured"
        let coverageLabel = isMeasured
            ? "\(Int(dimension.evidenceCoveragePercent.rounded()))%"
            : "Not measured"
        let statusLabel = dimension.status == .notApplicable
            ? "Not Applicable"
            : (isMeasured ? dimension.status.rawValue : "Not measured")

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(dimension.dimension.displayName).font(.title3.weight(.semibold))
                Spacer()
                Chip(text: statusLabel, color: isMeasured ? .teal : .gray)
                Chip(text: "Weight \(dimension.weightPercent)%", color: .secondary)
            }
            Text("Verified Score: \(scoreLabel) · Target: \(Int(dimension.targetScore)) · Evidence Coverage: \(coverageLabel)")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            Text("Scored Criteria (\(dimension.criteria.count))").font(.subheadline.weight(.semibold))
            if dimension.criteria.isEmpty {
                Text("Not measured — no verification criteria ran for this dimension.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(dimension.criteria) { c in
                    let isCriterionMeasured = c.verificationStatus != .unverified && c.verificationStatus != .notApplicable
                    let statusText = c.verificationStatus == .unverified ? "Not verified" : c.verificationStatus.rawValue
                    let confidenceText = (isCriterionMeasured && c.confidence > 0)
                        ? "\(Int((c.confidence * 100).rounded()))%"
                        : "Not measured"
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(c.title).font(.caption.weight(.semibold))
                            Spacer()
                            Chip(text: "Confidence: \(confidenceText)", color: isCriterionMeasured ? .blue : .gray)
                            Chip(
                                text: statusText,
                                color: c.verificationStatus == .verifiedPass
                                    ? .green
                                    : (c.verificationStatus == .verifiedFailure ? .red : (c.verificationStatus == .partiallyVerified ? .orange : .gray))
                            )
                        }
                        Text("Observed: \(c.observedResult.isEmpty ? "Not measured" : c.observedResult) · Expected: \(c.expectedResult) · Evidence: \(c.evidenceReference.isEmpty ? "Not measured" : c.evidenceReference)")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 6))
                }
            }
            Spacer()
            HStack {
                Spacer()
                Button("Close") { dismiss() }
                Button("Run Targeted Remediation") {
                    onRemediate()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(minWidth: 520, minHeight: 360)
    }
}

private struct FindingEvidenceSheet: View {
    @Environment(\.dismiss) private var dismiss
    let finding: OutcomeQualityFinding
    let onVerifyClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Chip(text: finding.severity.rawValue, color: finding.severity == .p0 ? .red : .orange)
                Text(finding.title).font(.headline)
                Spacer()
            }
            Text("ID: \(finding.canonicalFindingID) · Dimension: \(finding.primaryDimension.displayName) · Status: \(finding.status.rawValue)")
                .font(.caption2.monospaced()).foregroundStyle(.secondary)
            Text("Location: \(finding.filePath):\(finding.lineRange)").font(.caption.monospaced())
            Text(finding.explanation).font(.callout)
            Text("Recommended Fix: \(finding.recommendedFix)").font(.caption).foregroundStyle(.teal)
            Divider()
            Text("Evidence References").font(.subheadline.weight(.semibold))
            ForEach(finding.evidenceReferences, id: \.self) { ref in
                Text("• \(ref)").font(.caption2.monospaced())
            }
            Spacer()
            HStack {
                Spacer()
                Button("Close") { dismiss() }
                if finding.status != .verifiedResolved {
                    Button("Verify Resolution") {
                        onVerifyClose()
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(18)
        .frame(minWidth: 520, minHeight: 360)
    }
}
