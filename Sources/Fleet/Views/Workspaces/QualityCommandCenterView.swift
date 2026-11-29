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
        case reliability = "Reliability & Stability"

        var id: String { rawValue }
    }

    @State private var activeSection: SectionTab = .overview
    @State private var showDimensionPicker = false
    @State private var inspectedDimension: QualityDimensionRowSummary?
    @State private var inspectedEvidenceFinding: OutcomeQualityFinding?
    @State private var inspectedMetric: InspectedMetricPayload?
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

    private struct InspectedMetricPayload: Identifiable {
        let id = UUID()
        let title: String
        let summary: MeasuredMetricSummary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            commandHeaderBar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    sectionPickerBar
                    if activeSection == .reliability {
                        if let rel = store.reliabilityDashboardSnapshot {
                            reliabilitySection(rel)
                        } else {
                            ProgressView("Loading measured reliability telemetry…")
                        }
                    } else if let snap = store.outcomeQualitySnapshot {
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
                        case .reliability:
                            EmptyView()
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
            let envelope = store.makeOperationEnvelope(operationName: "qcc_on_appear_hydrate")
            guard !store.isRunningOutcomeQuality else { return }
            Task {
                let saved = await store.controlPlane.outcomeQualityEngine.latestSnapshot(forProjectPath: path)
                await MainActor.run {
                    guard !store.isRunningOutcomeQuality,
                          store.projectFolderPath == path,
                          envelope.validateAgainstActive(store.authoritativeProjectContext) else { return }
                    store.outcomeQualitySnapshot = saved
                }
                await store.refreshReliabilityDashboardSnapshot()
            }
        }
        .onChange(of: store.projectFolderPath) { _, _ in
            // Reset all project-local UI state so authorization or inspected sheets never bleed across projects.
            releaseAuthorizationConfirmed = false
            inspectedDimension = nil
            inspectedEvidenceFinding = nil
            inspectedMetric = nil
            selectedTrendPoint = nil
            compareLeftLoop = nil
            compareRightLoop = nil
            expandedIterationIDs = []
        }
        .sheet(item: $inspectedMetric) { item in
            MetricCalculationSheet(title: item.title, metric: item.summary)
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

    // MARK: - Header & Independent Selectors

    private var commandHeaderBar: some View {
        @Bindable var bindableStore = store
        let projectName = store.activeProjectIdentity?.displayName ?? URL(fileURLWithPath: store.projectFolderPath).lastPathComponent
        let branch = store.activeProjectIdentity?.activeBranch ?? (store.projectContext?.gitBranch ?? store.selectedTargetBranch)
        let commitSHA = store.activeProjectIdentity?.currentCommitSHA ?? "HEAD"

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text("QUALITY CENTER").font(.headline.weight(.bold))
                        Text("Project: \(projectName)").font(.subheadline.weight(.semibold)).foregroundStyle(.teal)
                    }
                    Text("Branch: \(branch) · Commit: \(String(commitSHA.prefix(12))) · Path: \(store.projectFolderPath)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if store.isRunningOutcomeQuality {
                    Chip(text: "Running Audit…", color: .blue)
                }
                if let snap = store.outcomeQualitySnapshot {
                    Chip(text: snap.assessmentState.rawValue, color: assessmentStateColor(snap.assessmentState))
                    Chip(text: snap.isStaleForCurrentHead ? "STALE" : "Fresh", color: snap.isStaleForCurrentHead ? .orange : .teal)
                    Chip(text: "Policy v\(snap.policyMigration.policyVersion)", color: .secondary)
                    Chip(text: "Run \(snap.provenance.auditRunID.prefix(12))", color: .blue)
                } else {
                    Chip(text: "Not Assessed", color: .gray)
                }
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
            }

            // Independent Selectors: Dimensions + Execution Mode + Execution Scope
            HStack(spacing: 10) {
                Button {
                    showDimensionPicker.toggle()
                } label: {
                    Label("Dimensions (\(store.selectedQualityDimensions.count)/15)", systemImage: "slider.horizontal.3")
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
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Select Quality Dimensions (15 · 100% Weight)").font(.headline)
                Spacer()
                Button("All") { store.selectedQualityDimensions = Set(QualityDimensionID.allCases) }
                    .controlSize(.small)
                Button("Clear") { store.selectedQualityDimensions = [] }
                    .controlSize(.small)
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(QualityDimensionID.allCases) { dim in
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
            Text("No Verified Quality Measurement for \(projectName)")
                .font(.title3.weight(.semibold))
            Text("Fleet strictly isolates project quality data. Click Run to inspect \(projectName) at \(store.projectFolderPath) and compute evidence-backed scores, blockers, feature maturity, and release readiness.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Button("Run Quality Assessment") {
                store.runOutcomeDrivenQualityExecution(forceFresh: true)
            }
            .buttonStyle(.borderedProminent)
            .tint(.teal)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 1. Overview (Separated Measurements, Warnings, Provenance, Progression & Ranked Remediation)

    private func overviewSection(_ snap: OutcomeQualityCommandCenterSnapshot) -> some View {
        @Bindable var bindableStore = store
        let m = snap.measurements
        return VStack(alignment: .leading, spacing: 16) {
            // Running vs Previous Completed Audit Banner
            if store.isRunningOutcomeQuality {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("New Quality Audit Currently Running for \(snap.projectDisplayName)")
                            .font(.callout.weight(.semibold))
                        Text("The cards below show the previous completed snapshot (\(snap.provenance.auditRunID.prefix(12)) from \(snap.provenance.completedAt.formatted(date: .abbreviated, time: .standard))) until the active audit finishes.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(10)
                .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            // Quality Consistency Warnings & Integrity Violations Banner
            if !snap.consistencyWarnings.isEmpty || snap.assessmentState == .inconsistent || snap.assessmentState == .stale || snap.assessmentState == .failed {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: snap.assessmentState == .inconsistent || snap.assessmentState == .failed ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(snap.assessmentState == .inconsistent || snap.assessmentState == .failed ? .red : .orange)
                        Text("QUALITY INTEGRITY & CONSISTENCY WARNINGS (\(snap.assessmentState.rawValue.uppercased()))")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(snap.assessmentState == .inconsistent || snap.assessmentState == .failed ? .red : .orange)
                        Spacer()
                    }
                    ForEach(Array(snap.consistencyWarnings.prefix(6).enumerated()), id: \.offset) { _, warning in
                        Text("• \(warning)").font(.caption)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background((snap.assessmentState == .inconsistent || snap.assessmentState == .failed ? Color.red : Color.orange).opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }

            // Provenance & Freshness Strip (exact timestamps, commit, model, worker, policy)
            HStack(spacing: 12) {
                Text("Snapshot: \(snap.isHistoricalSnapshot ? "Historical" : "Current") · Commit: \(String(snap.provenance.commitSHA.prefix(12))) (\(snap.provenance.branch))")
                Text("·")
                Text("Completed: \(snap.provenance.completedAt.formatted(date: .abbreviated, time: .standard))")
                Text("·")
                Text("Worker: \(snap.provenance.modelUsed) @ \(snap.provenance.executionWorker)")
                Spacer()
                Text("Click any card to inspect formula & evidence").foregroundStyle(.teal)
            }
            .font(.caption2.monospaced())
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))

            // 8 Separated Executive Cards (4x2 grid) — clicking any card exposes formula, inputs, and evidence
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                interactiveOutcomeCard(
                    title: "ENGINEERING QUALITY",
                    primary: (m?.engineeringQuality.score ?? snap.overallQualityCard.currentVerifiedScore).map { String(format: "%.1f / 100", $0) } ?? "Unverified",
                    sub1: "Target: \(Int(snap.overallQualityCard.targetScore)) · Base: \(snap.overallQualityCard.baselineScore.map { String(format: "%.1f", $0) } ?? "—")",
                    sub2: m?.engineeringQuality.summary ?? snap.overallQualityCard.verificationStatusLabel,
                    accent: scoreAccent(score: m?.engineeringQuality.score ?? snap.overallQualityCard.currentVerifiedScore, target: snap.overallQualityCard.targetScore),
                    metric: m?.engineeringQuality
                )
                interactiveOutcomeCard(
                    title: "PRODUCT COMPLETENESS",
                    primary: m?.productCompleteness.score.map { String(format: "%.1f / 100", $0) } ?? "Not Assessed",
                    sub1: "\(snap.featureReadinessCard.productionReadyCount + snap.featureReadinessCard.validatedCount)/\(snap.featureReadinessCard.totalFeatures) features M4+",
                    sub2: m?.productCompleteness.summary ?? "Combines M4+ ratio & weighted maturity",
                    accent: scoreAccent(score: m?.productCompleteness.score, target: 85),
                    metric: m?.productCompleteness
                )
                interactiveOutcomeCard(
                    title: "FEATURE MATURITY",
                    primary: m?.featureMaturity.score.map { String(format: "%.1f / 100", $0) } ?? "Not Assessed",
                    sub1: "\(Int(snap.featureReadinessCard.readinessPercent))% M4+ (\(snap.featureReadinessCard.productionReadyCount + snap.featureReadinessCard.validatedCount)/\(snap.featureReadinessCard.totalFeatures))",
                    sub2: "M5:\(snap.featureReadinessCard.productionReadyCount) M4:\(snap.featureReadinessCard.validatedCount) M2-3:\(snap.featureReadinessCard.incompleteCount) M0-1:\(snap.featureReadinessCard.unverifiedOrPrototypeCount)",
                    accent: snap.featureReadinessCard.totalFeatures == 0 ? .gray : (snap.featureReadinessCard.readinessPercent >= 80 ? .green : .orange),
                    metric: m?.featureMaturity
                )
                interactiveOutcomeCard(
                    title: "EVIDENCE COVERAGE",
                    primary: String(format: "%.1f%%", snap.overallQualityCard.evidenceCoveragePercent),
                    sub1: "Executed checks vs selected dims",
                    sub2: m?.evidenceCoverage.summary ?? "Inspected \(snap.inspectedFilesCount) files",
                    accent: snap.overallQualityCard.evidenceCoveragePercent >= 80 ? .green : (snap.overallQualityCard.evidenceCoveragePercent >= 40 ? .orange : .red),
                    metric: m?.evidenceCoverage
                )
                interactiveOutcomeCard(
                    title: "AUDIT CONFIDENCE",
                    primary: String(format: "%.1f%%", snap.auditConfidencePercent),
                    sub1: "State: \(snap.assessmentState.rawValue)",
                    sub2: m?.auditConfidence.summary ?? "Weighted criterion confidence",
                    accent: assessmentStateColor(snap.assessmentState),
                    metric: m?.auditConfidence
                )
                interactiveOutcomeCard(
                    title: "RELEASE READINESS",
                    primary: snap.releaseReadinessCard.status.rawValue.uppercased(),
                    sub1: "\(snap.releaseReadinessCard.failedGateCount) failed · \(snap.releaseReadinessCard.unverifiedGateCount) unverified",
                    sub2: snap.releaseReadinessCard.blockingGateNames.first ?? (snap.releaseReadinessCard.unverifiedGateCount > 0 ? "Unverified mandatory gates" : "All mandatory gates passed"),
                    accent: snap.releaseReadinessCard.status == .ready ? .green : (snap.releaseReadinessCard.status == .blocked ? .red : (snap.releaseReadinessCard.status == .unverified ? .gray : .orange)),
                    metric: nil
                )
                interactiveOutcomeCard(
                    title: "CRITICAL BLOCKERS",
                    primary: "\(snap.criticalBlockersCard.unresolvedP0Count) P0 · \(snap.criticalBlockersCard.unresolvedP1Count) P1",
                    sub1: "\(snap.criticalBlockersCard.resolvedBlockersCount) resolved · \(snap.criticalBlockersCard.newlyIntroducedCount) new",
                    sub2: snap.criticalBlockersCard.releaseBlockingConditions.isEmpty ? "No failed mandatory gates" : "\(snap.criticalBlockersCard.releaseBlockingConditions.count) release-blocking gate(s)",
                    accent: (!snap.criticalBlockersCard.releaseBlockingConditions.isEmpty || snap.criticalBlockersCard.unresolvedP0Count > 0) ? .red : (snap.criticalBlockersCard.unresolvedP1Count > 0 ? .orange : .green),
                    metric: nil
                )
                interactiveOutcomeCard(
                    title: "IMPROVEMENT",
                    primary: String(format: "%+.1f pts", snap.improvementVelocityCard.totalChangeSinceBaseline),
                    sub1: "\(snap.improvementVelocityCard.iterationsCompleted) loop(s) · \(m?.improvementEffectiveness.verifiedProgressIterations ?? 0) verified",
                    sub2: m?.improvementEffectiveness.effectivenessLabel ?? (snap.improvementVelocityCard.hasPlateaued ? "Stalled — replan needed" : "No regressions"),
                    accent: snap.improvementVelocityCard.recentRegressionsCount > 0 ? .red : (snap.improvementVelocityCard.hasPlateaued ? .orange : (snap.improvementVelocityCard.totalChangeSinceBaseline > 0 ? .green : .secondary)),
                    metric: nil
                )
            }

            // Quality Progression Strip
            VStack(alignment: .leading, spacing: 6) {
                Text("VERIFIED QUALITY PROGRESSION").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if let base = snap.overallQualityCard.baselineScore {
                            Chip(text: "Baseline \(String(format: "%.1f", base))", color: .secondary)
                        }
                        ForEach(snap.trendHistory.suffix(6)) { pt in
                            Text("→").foregroundStyle(.secondary)
                            Chip(text: "#\(pt.iterationNumber): \(String(format: "%.1f", pt.overallScore)) (\(String(format: "%+.1f", pt.verifiedImprovementDelta)))", color: pt.verifiedImprovementDelta > 0 ? .teal : (pt.verifiedImprovementDelta < 0 ? .red : .orange))
                        }
                        Text("→").foregroundStyle(.secondary)
                        Chip(text: "Target \(Int(snap.overallQualityCard.targetScore))", color: .green)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))

            // Ranked Remediation Actions Banner (NEVER displays "No open remediation actions" while release-blocking conditions exist!)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("RANKED REMEDIATION ACTIONS (\(snap.nextBestActions.count))").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    Spacer()
                    if let top = snap.nextBestActions.first {
                        Chip(text: top.sourceKind.rawValue, color: top.sourceKind == .releaseGate ? .red : (top.sourceKind == .featureMaturity ? .purple : .blue))
                        Chip(text: top.priority.rawValue, color: top.priority == .p0 ? .red : .orange)
                        Chip(text: "Impact: \(top.impactLabel)", color: .blue)
                        Chip(text: "Effort: \(top.effortLabel)", color: .secondary)
                    }
                }
                if let top = snap.nextBestActions.first {
                    Text(top.title).font(.headline)
                    Text("Expected outcome: \(top.expectedOutcome)")
                        .font(.caption).foregroundStyle(.primary)
                    Text("Rationale: \(top.rationale)")
                        .font(.caption2).foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        if let matchingFinding = snap.findings.first(where: { $0.canonicalFindingID == top.findingID }) {
                            Button("Inspect Evidence") {
                                inspectedEvidenceFinding = matchingFinding
                            }
                            .buttonStyle(.bordered)
                        }
                        Button("Remediate") {
                            store.executeNextBestActionRemediation(top)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.teal)
                        if top.sourceKind == .finding {
                            Button("Verify") {
                                store.verifyQualityFindingResolution(findingID: top.findingID)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    if snap.nextBestActions.count > 1 {
                        Divider()
                        ForEach(snap.nextBestActions.dropFirst().prefix(4)) { act in
                            HStack(spacing: 8) {
                                Chip(text: act.priority.rawValue, color: act.priority == .p0 ? .red : (act.priority == .p1 ? .orange : .blue))
                                Chip(text: act.sourceKind.rawValue, color: .secondary)
                                Text(act.title).font(.caption).lineLimit(1)
                                Spacer()
                                Button("Remediate") {
                                    store.executeNextBestActionRemediation(act)
                                }
                                .controlSize(.mini)
                            }
                        }
                    }
                } else if snap.releaseReadinessCard.status != .ready || snap.assessmentState != .verified {
                    Text("Release is \(snap.releaseReadinessCard.status.rawValue) (\(snap.assessmentState.rawValue)). Execute automated tests, build verification, and domain checks to resolve \(snap.releaseReadinessCard.unverifiedGateCount) unverified gate(s).")
                        .font(.callout).foregroundStyle(.orange)
                } else {
                    Text("No open prioritized remediation actions. All mandatory release gates and verified checks passed.")
                        .font(.callout).foregroundStyle(.green)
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
                    Text("Baseline: \(snap.goalProgress.baselineScore.map { String(format: "%.1f", $0) } ?? "—")")
                    Text("Current: \(snap.goalProgress.currentVerifiedMeasurement.map { String(format: "%.1f", $0) } ?? "Unverified")")
                    Text("Target: \(String(format: "%.0f", snap.goalProgress.targetScore))")
                    Text("Gap: \(snap.goalProgress.remainingGap.map { String(format: "%.1f pts", $0) } ?? "—")")
                    Text("Loops: \(snap.goalProgress.iterationsCompleted)/\(snap.goalProgress.goal.maxIterations)")
                }
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                if let stop = snap.goalProgress.stopReason {
                    Chip(text: "Stop/Replan: \(stop.rawValue)", color: stop == .targetAchieved ? .green : .orange)
                }
            }
            .padding(14)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func interactiveOutcomeCard(
        title: String,
        primary: String,
        sub1: String,
        sub2: String,
        accent: Color,
        metric: MeasuredMetricSummary?
    ) -> some View {
        Button {
            if let metric {
                inspectedMetric = InspectedMetricPayload(title: title, summary: metric)
            } else if title == "RELEASE READINESS" {
                activeSection = .releaseReadiness
            } else if title == "CRITICAL BLOCKERS" {
                activeSection = .findings
            } else if title == "IMPROVEMENT" {
                activeSection = .improvementLoops
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(title).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    Spacer()
                    Circle().fill(accent).frame(width: 8, height: 8)
                }
                Text(primary)
                    .font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(accent == .secondary ? .primary : accent)
                Text(sub1).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Text(sub2).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .help("Click to inspect calculation formula, inputs, and verification evidence")
    }

    // MARK: - 2. Quality Dimensions (15 Horizontal Interactive Progress Bars)

    private func dimensionsSection(_ snap: OutcomeQualityCommandCenterSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("15 Configurable Quality Dimensions").font(.headline)
            Text("Click any dimension to inspect criteria, evidence, findings, and remediation options. Colors reflect verified status, never unverified agent completion.")
                .font(.caption).foregroundStyle(.secondary)

            ForEach(snap.dimensionRows) { row in
                Button {
                    inspectedDimension = row
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 12) {
                            Text(row.dimension.shortName)
                                .font(.callout.weight(.semibold))
                                .frame(width: 190, alignment: .leading)

                            GeometryReader { geo in
                                let pct = max(0, min(1, (row.currentVerifiedScore ?? 0) / 100.0))
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.18))
                                    RoundedRectangle(cornerRadius: 4).fill(semanticColor(for: row.status))
                                        .frame(width: geo.size.width * pct)
                                }
                            }
                            .frame(height: 10)

                            Text(row.currentVerifiedScore.map { "\(Int($0.rounded())) / \(Int(row.targetScore))" } ?? "— / \(Int(row.targetScore))")
                                .font(.callout.monospacedDigit().weight(.semibold))
                                .frame(width: 72, alignment: .trailing)

                            let d = row.deltaFromBaseline ?? 0
                            Text(row.deltaFromBaseline == nil ? "—" : (d >= 0 ? "↑ \(Int(abs(d).rounded()))" : "↓ \(Int(abs(d).rounded()))"))
                                .font(.caption.monospacedDigit().weight(.bold))
                                .foregroundStyle(d > 0 ? .green : (d < 0 ? .red : .secondary))
                                .frame(width: 44, alignment: .trailing)

                            Chip(text: row.status.rawValue, color: semanticColor(for: row.status))
                        }

                        HStack(spacing: 14) {
                            Text("Weight \(row.weightPercent)% · Evidence \(Int(row.evidenceCoveragePercent))% · Open Crit \(row.openCriticalFindingsCount) (\(row.openTotalFindingsCount) total)")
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

            if filtered.isEmpty {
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
                        Text("Location: \(f.implementationLocation) · Commit: \(f.lastVerifiedCommit) · Tests: \(f.testCoverage)")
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
                        Text("Score Δ: \(String(format: "%+.1f", (rightIt.newScore ?? 0) - (leftIt.newScore ?? 0))) · Prompt changed: \(leftIt.promptContentHash != rightIt.promptContentHash ? "Yes" : "No")")
                            .font(.caption.monospaced())
                            .foregroundStyle(.teal)
                    }
                }
                .padding(10)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
            }

            ForEach(snap.iterations.reversed()) { it in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(String(format: "ITERATION %03d", it.loopNumber)).font(.headline.monospaced())
                        Chip(text: it.lifecycleStage.rawValue, color: it.lifecycleStage == .improvementConfirmed ? .green : (it.lifecycleStage == .improvementRejected ? .orange : .red))
                        Spacer()
                        Text("Prompt \(it.promptVersion) · \(String(format: "%.1fs", it.executionSeconds))")
                            .font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 16) {
                        Text("Quality: \(it.previousScore.map { "\(Int($0.rounded()))" } ?? "—") → \(it.newScore.map { "\(Int($0.rounded()))" } ?? "—")")
                        Text("Verified Δ: \(String(format: "%+.1f", it.verifiedImprovementDelta))")
                            .foregroundStyle(it.verifiedImprovementDelta > 0 ? .green : (it.verifiedImprovementDelta < 0 ? .red : .secondary))
                        Text("Resolved: \(it.findingsResolved) · New: \(it.newFindings) · Regressions: \(it.regressions)")
                        Text("Tests: \(it.testsPassed) pass / \(it.testsFailed) fail")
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
                Text("RELEASE READINESS: \(snap.releaseReadinessCard.status.rawValue.uppercased())")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(snap.releaseReadinessCard.status == .ready ? .green : (snap.releaseReadinessCard.status == .blocked ? .red : .orange))
                Spacer()
                Text("Aggregate quality score never overrides a failed mandatory gate.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            ForEach(snap.releaseGates) { gate in
                HStack(spacing: 10) {
                    Image(systemName: gate.outcome == .passed ? "checkmark.circle.fill" : (gate.outcome == .failed ? "xmark.octagon.fill" : "questionmark.circle.fill"))
                        .foregroundStyle(gate.outcome == .passed ? .green : (gate.outcome == .failed ? .red : .orange))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(gate.kind.rawValue).font(.callout.weight(.semibold))
                        Text("\(gate.detail) · Evidence: \(gate.evidenceReference)").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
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

    // MARK: - 7. Audit History (7 Trend Charts + Scope Breakdown)

    private func auditHistorySection(_ snap: OutcomeQualityCommandCenterSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Quality Evolution & Audit History (\(snap.trendHistory.count) snapshot(s))").font(.headline)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                trendChartCard(title: "1. Overall Quality vs Target", values: snap.trendHistory.map(\.overallScore), target: snap.overallQualityCard.targetScore, color: .teal)
                trendChartCard(title: "2. Critical Findings Over Time", values: snap.trendHistory.map { Double($0.criticalFindingsCount) }, target: 0, color: .red)
                trendChartCard(title: "3. Resolved Findings Cumulative", values: snap.trendHistory.map { Double($0.resolvedFindingsCount) }, target: nil, color: .green)
                trendChartCard(title: "4. Feature Maturity M4+ (%)", values: snap.trendHistory.map(\.featureReadinessPercent), target: 85, color: .purple)
                trendChartCard(title: "5. Evidence Coverage (%)", values: snap.trendHistory.map(\.evidenceCoveragePercent), target: 80, color: .blue)
                trendChartCard(title: "6. Execution Cost ($) vs Runs", values: snap.trendHistory.map(\.executionCostUSD), target: nil, color: .orange)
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
                        Text(String(format: "%.1f%% · Ev %.0f%% · Crit %d", pt.overallScore, pt.evidenceCoveragePercent, pt.criticalFindingsCount))
                            .font(.caption.monospacedDigit())
                    }
                    .padding(8)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }

            if let sel = selectedTrendPoint {
                Text("Selected Historical Point #\(sel.iterationNumber): Score \(String(format: "%.1f", sel.overallScore)) · Δ \(String(format: "%+.1f", sel.verifiedImprovementDelta)) · Cost $\(String(format: "%.2f", sel.executionCostUSD))")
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
        VStack(alignment: .leading, spacing: 12) {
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
                Text("Top Strategies: \(snap.learningOutcomes.topRemediationStrategies.joined(separator: " · "))")
                    .font(.caption)
                Text("Recurring Defects: \(snap.learningOutcomes.recurringDefectsCount) · User Accepted Risk: \(snap.learningOutcomes.userAcceptedCount) · Deferred/FP: \(snap.learningOutcomes.userDeferredOrRejectedCount) · Resolution Rate: \(String(format: "%.1f%%", snap.learningOutcomes.failureRateReductionPercent))")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    // MARK: - 9. Reliability & Stability Metrics (Section 11)

    private func reliabilitySection(_ rel: ApplicationReliabilityDashboardSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Reliability & Stability Telemetry (12 Measured Metrics)").font(.headline)
                Spacer()
                Button("Refresh") {
                    Task { await store.refreshReliabilityDashboardSnapshot() }
                }
                .controlSize(.small)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                ForEach(rel.allMetrics) { metric in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(metric.title).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                            Spacer()
                            Chip(text: metric.isMeasured ? "Measured" : "Not Measured", color: metric.isMeasured ? .teal : .gray)
                        }
                        Text(metric.displayValue)
                            .font(.title3.weight(.bold).monospacedDigit())
                            .foregroundStyle(metric.isMeasured ? .primary : .secondary)
                        Text("Denominator: \(metric.denominatorLabel)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                        Text("Period: \(metric.observationPeriod)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text("Source: \(metric.dataSource) · \(metric.freshness)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if !metric.breakdown.isEmpty {
                            Text(metric.breakdown.sorted(by: { $0.key < $1.key }).map { "\($0.key): \($0.value)" }.joined(separator: " · "))
                                .font(.caption2.monospaced())
                                .foregroundStyle(.teal)
                                .lineLimit(2)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Crash Fingerprints & Evidence Links (\(rel.fingerprintEvidenceLinks.count))")
                    .font(.subheadline.weight(.semibold))
                ForEach(rel.fingerprintEvidenceLinks) { link in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(link.fingerprint).font(.caption.monospaced().weight(.bold))
                            Chip(text: link.status, color: link.status == "Resolved" ? .green : .red)
                            Chip(text: "v\(link.appVersion)", color: .blue)
                            Chip(text: link.component, color: .secondary)
                            Spacer()
                            Text("\(link.occurrences) occurrence(s)").font(.caption2.monospaced())
                        }
                        Text(link.title).font(.caption.weight(.medium))
                        Text("Evidence: \(link.diagnosticEvidenceRef) · Issue: \(link.associatedIssue) · Fix: \(link.correctiveCommit) · Test: \(link.regressionTest)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    // MARK: - Color Helpers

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
        return score >= target ? .green : (score >= 60 ? .orange : .red)
    }

    private func assessmentStateColor(_ state: QualityAssessmentState) -> Color {
        switch state {
        case .verified: .green
        case .partiallyAssessed, .stale: .orange
        case .inconsistent, .failed: .red
        case .running: .blue
        case .notAssessed, .unverified: .gray
        }
    }
}

private struct MetricCalculationSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let metric: MeasuredMetricSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.title3.weight(.semibold))
                Spacer()
                Chip(text: metric.state.rawValue, color: metric.state == .verified ? .green : (metric.state == .inconsistent || metric.state == .failed ? .red : .orange))
            }
            Text("Measured Value: \(metric.score.map { String(format: "%.1f", $0) } ?? "Unverified / Not Assessed") · \(metric.summary)")
                .font(.callout)
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Text("Calculation Formula").font(.subheadline.weight(.semibold))
                Text(metric.calculation.formula).font(.caption.monospaced()).foregroundStyle(.teal)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Verification Methodology").font(.subheadline.weight(.semibold))
                Text(metric.calculation.verificationMethodology).font(.caption).foregroundStyle(.secondary)
            }
            if !metric.calculation.inputsSummary.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Inputs & Component Breakdown").font(.subheadline.weight(.semibold))
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(metric.calculation.inputsSummary.enumerated()), id: \.offset) { _, line in
                                Text("• \(line)").font(.caption2.monospaced())
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 160)
                }
            }
            if !metric.calculation.evidenceReferences.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Supporting Evidence References").font(.subheadline.weight(.semibold))
                    ForEach(metric.calculation.evidenceReferences, id: \.self) { ref in
                        Text("• \(ref)").font(.caption2.monospaced()).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(minWidth: 540, minHeight: 400)
    }
}

private struct DimensionDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let dimension: QualityDimensionRowSummary
    let onRemediate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(dimension.dimension.displayName).font(.title3.weight(.semibold))
                Spacer()
                Chip(text: dimension.status.rawValue, color: .teal)
                Chip(text: "Weight \(dimension.weightPercent)%", color: .secondary)
            }
            Text("Verified Score: \(dimension.currentVerifiedScore.map { String(format: "%.1f", $0) } ?? "Not Assessed") · Target: \(Int(dimension.targetScore)) · Evidence Coverage: \(Int(dimension.evidenceCoveragePercent))%")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            Text("Scored Criteria (\(dimension.criteria.count))").font(.subheadline.weight(.semibold))
            ForEach(dimension.criteria) { c in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(c.title).font(.caption.weight(.semibold))
                        Spacer()
                        Chip(text: c.verificationStatus.rawValue, color: c.verificationStatus == .verifiedPass ? .green : (c.verificationStatus == .verifiedFailure ? .red : .orange))
                    }
                    Text("Observed: \(c.observedResult) · Expected: \(c.expectedResult) · Evidence: \(c.evidenceReference)")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .padding(8)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 6))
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
