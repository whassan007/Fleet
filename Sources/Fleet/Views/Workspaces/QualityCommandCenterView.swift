import FleetCore
import SwiftUI

/// Visual, Outcome-Driven Quality Engineering Command Center
struct QualityCommandCenterView: View {
    @Environment(FleetStore.self) private var store

    enum SectionTab: String, CaseIterable, Identifiable {
        case overview = "Overview"
        case dimensions = "Quality Dimensions"
        case uxLayout = "UX & Layout"
        case findings = "Findings"
        case featureMaturity = "Feature Maturity"
        case improvementLoops = "Improvement Loops"
        case releaseReadiness = "Release Readiness"
        case auditHistory = "Audit History"
        case qualityProfiles = "Quality Profiles"

        var id: String { rawValue }
    }

    private enum InspectorSelection {
        case dimension(QualityDimensionRowSummary)
        case finding(OutcomeQualityFinding)
    }

    @State private var activeSection: SectionTab = .overview
    @State private var showDimensionPicker = false
    @State private var inspectorSelection: InspectorSelection?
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
    @State private var uxLayoutReport: UXLayoutQualityReport?

    private var uxAuditURL: URL {
        URL(fileURLWithPath: store.projectFolderPath)
            .appendingPathComponent("reports/ux-audit/latest/ux-quality.json")
    }

    private var inspectorTitle: String {
        switch inspectorSelection {
        case .dimension(let dim): return dim.dimension.shortName
        case .finding: return "Finding Evidence"
        case .none: return "Quality Inspector"
        }
    }

    var body: some View {
        AdaptiveWorkspace(inspectorTitle: inspectorTitle) {
            VStack(alignment: .leading, spacing: 0) {
                commandHeaderBar
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.l) {
                        sectionPickerBar
                        if activeSection == .uxLayout {
                            uxLayoutSection
                        } else if let snap = store.outcomeQualitySnapshot {
                            switch activeSection {
                            case .overview:
                                overviewSection(snap)
                            case .dimensions:
                                dimensionsSection(snap)
                            case .uxLayout:
                                uxLayoutSection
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
                            uxLayoutSummaryCard
                        }
                    }
                    .padding(store.workspace.layout.profile >= .desktop ? FleetTheme.Spacing.page : FleetTheme.Spacing.l)
                }
            }
        } inspector: {
            qualityInspectorContent
        }
        .task(id: store.projectFolderPath) {
            await loadProjectSnapshots()
        }
        .onChange(of: store.contextGenerationID) { _, _ in
            inspectorSelection = nil
            Task { await loadProjectSnapshots() }
        }
    }

    private func loadProjectSnapshots() async {
        let path = store.projectFolderPath
        let reportURL = URL(fileURLWithPath: path).appendingPathComponent("reports/ux-audit/latest/ux-quality.json")
        let loadedUX = UXLayoutQualityReport.load(from: reportURL)
        let saved = await store.controlPlane.outcomeQualityEngine.latestSnapshot(forProjectPath: path)
        await MainActor.run {
            if store.projectFolderPath == path {
                store.outcomeQualitySnapshot = saved
                uxLayoutReport = loadedUX
            }
        }
    }

    // MARK: - Header & Independent Selectors

    private var commandHeaderBar: some View {
        @Bindable var bindableStore = store
        let projectName = store.activeProjectIdentity?.displayName ?? URL(fileURLWithPath: store.projectFolderPath).lastPathComponent
        let branch = store.activeProjectIdentity?.activeBranch ?? (store.projectContext?.gitBranch ?? store.selectedTargetBranch)
        let commitSHA = store.activeProjectIdentity?.currentCommitSHA ?? "HEAD"

        return VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            AdaptiveActionRow {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: FleetTheme.Spacing.s) {
                        Text("Quality Center").workspaceFont(.title)
                        Text(projectName).workspaceFont(.headline).foregroundStyle(Color.accentColor)
                    }
                    Text("Branch: \(branch) · Commit: \(commitSHA) · Path: \(store.projectFolderPath)")
                        .workspaceFont(.monoSmall)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                if let snap = store.outcomeQualitySnapshot {
                    StatusBadge(
                        snap.overallQualityCard.verificationStatusLabel,
                        status: snap.overallQualityCard.currentVerifiedScore == nil ? .neutral : .ok
                    )
                    StatusBadge("Run \(snap.provenance.auditRunID.prefix(12))", status: .running, systemImage: "number")
                } else {
                    StatusBadge("Not Assessed", status: .neutral, systemImage: "questionmark.circle")
                }

                Button(store.isRunningOutcomeQuality ? "Running…" : "Run") {
                    store.runOutcomeDrivenQualityExecution(forceFresh: true)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(store.isRunningOutcomeQuality)
                .help("Run outcome-driven quality assessment on the active project")

                Button("Verify") {
                    store.selectedQualityExecutionMode = .preReleaseVerification
                    store.runOutcomeDrivenQualityExecution(forceFresh: true)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.isRunningOutcomeQuality)
                .help("Run pre-release quality verification")

                Button {
                    store.workspace.toggleInspector()
                } label: {
                    Label("Inspector", systemImage: "sidebar.trailing")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Toggle quality inspector (⌥⌘I)")
                .accessibilityLabel("Toggle quality inspector")
            }

            AdaptiveActionRow {
                Button {
                    showDimensionPicker.toggle()
                } label: {
                    Label("Dimensions (\(store.selectedQualityDimensions.count)/15)", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Select which quality dimensions to evaluate")
                .popover(isPresented: $showDimensionPicker) {
                    dimensionSelectorPopover
                }

                Picker("Mode", selection: $bindableStore.selectedQualityExecutionMode) {
                    ForEach(QualityExecutionMode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .accessibilityLabel("Quality execution mode")

                Picker("Scope", selection: $bindableStore.selectedQualityScopeKind) {
                    ForEach(QualityExecutionScopeKind.allCases) { s in
                        Text(s.rawValue).tag(s)
                    }
                }
                .accessibilityLabel("Quality execution scope")

                if store.selectedQualityScopeKind != .entireRepository && store.selectedQualityScopeKind != .currentBranch {
                    TextField("Target path / IDs…", text: $bindableStore.selectedQualityScopeTarget)
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 140, maxWidth: 220)
                        .accessibilityLabel("Quality scope target")
                }

                Picker("Profile", selection: $bindableStore.selectedQualityProfileCategory) {
                    ForEach(ProjectQualityProfileCategory.allCases) { p in
                        Text(p.rawValue).tag(p)
                    }
                }
                .accessibilityLabel("Quality profile category")
            }
        }
        .padding(.horizontal, FleetTheme.Spacing.l)
        .padding(.vertical, FleetTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary)
    }

    private var dimensionSelectorPopover: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            HStack {
                Text("Select Quality Dimensions (15 · 100% Weight)").workspaceFont(.headline)
                Spacer()
                Button("All") { store.selectedQualityDimensions = Set(QualityDimensionID.allCases) }
                    .controlSize(.small)
                Button("Clear") { store.selectedQualityDimensions = [] }
                    .controlSize(.small)
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    ForEach(QualityDimensionID.allCases) { dim in
                        Toggle(isOn: Binding(
                            get: { store.selectedQualityDimensions.contains(dim) },
                            set: { on in
                                if on { store.selectedQualityDimensions.insert(dim) }
                                else { store.selectedQualityDimensions.remove(dim) }
                            }
                        )) {
                            HStack {
                                Text(dim.displayName).workspaceFont(.body)
                                Spacer()
                                Text("\(dim.defaultWeightPercent)%")
                                    .workspaceFont(.numeric)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .frame(minHeight: 240, maxHeight: 320)
        }
        .padding(FleetTheme.Spacing.m)
        .frame(minWidth: 300, idealWidth: 360)
    }

    private var sectionPickerBar: some View {
        AdaptiveActionRow(spacing: FleetTheme.Spacing.xs) {
            ForEach(SectionTab.allCases) { tab in
                let selected = activeSection == tab
                Button {
                    activeSection = tab
                } label: {
                    Text(tab.rawValue)
                        .workspaceFont(selected ? .bodyEmphasis : .secondary)
                        .padding(.horizontal, FleetTheme.Spacing.m)
                        .padding(.vertical, FleetTheme.Spacing.xs + 2)
                        .background(selected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08), in: Capsule())
                        .foregroundStyle(selected ? Color.accentColor : .primary)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private var emptyStateView: some View {
        let projectName = store.activeProjectIdentity?.displayName ?? URL(fileURLWithPath: store.projectFolderPath).lastPathComponent
        return SectionCard(
            title: "No Verified Quality Measurement for \(projectName)",
            subtitle: "Fleet strictly isolates project quality data. Click Run to inspect \(projectName) at \(store.projectFolderPath) and compute evidence-backed scores, blockers, feature maturity, and release readiness.",
            systemImage: "checkmark.seal"
        ) {
            Button("Run Quality Assessment") {
                store.runOutcomeDrivenQualityExecution(forceFresh: true)
            }
            .buttonStyle(.borderedProminent)
            .help("Run fresh quality assessment for \(projectName)")
        }
    }

    // MARK: - UX & Layout Quality Section (Evidence-Based Sub-Audit)

    private var uxLayoutSummaryCard: some View {
        SectionCard(
            title: "UX & Layout Quality",
            subtitle: "Evidence-based audit of responsive layout, hierarchy, density, typography, overlap, navigation, accessibility, state consistency, responsiveness, and persistence.",
            systemImage: "macwindow.on.rectangle",
            statusBadge: uxSummaryBadge
        ) {
            Button("Open UX & Layout") {
                activeSection = .uxLayout
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Inspect all 10 UX & Layout criteria and evidence")
        } content: {
            if let report = uxLayoutReport {
                AdaptiveGrid(minColumnWidth: 180, maxColumns: 4) {
                    MetricTile(
                        title: "Measured Score",
                        value: report.measuredScore.map { String(format: "%.1f / 100", $0) } ?? "Untested",
                        subtitle: report.measuredScore == nil ? "No criteria measured yet" : "Mean of measured criteria only",
                        status: uxScoreStatus(report),
                        systemImage: "gauge.with.dots.needle.67percent"
                    )
                    MetricTile(
                        title: "Coverage",
                        value: "\(Int((report.coverage * 100).rounded()))%",
                        subtitle: "\(report.criteria.count - report.untestedCount) / \(report.criteria.count) criteria measured",
                        status: report.coverage >= 0.8 ? .ok : (report.coverage > 0 ? .warning : .neutral),
                        systemImage: "checklist"
                    )
                    MetricTile(
                        title: "Verified Criteria",
                        value: "\(report.verifiedCount)",
                        subtitle: "Backed by passing evidence",
                        status: report.verifiedCount > 0 ? .ok : .neutral,
                        systemImage: FleetTheme.Status.ok.systemImage
                    )
                    MetricTile(
                        title: "Failed / Untested",
                        value: "\(report.failedCount) / \(report.untestedCount)",
                        subtitle: report.failedCount > 0 ? "Action required" : "No measured failures",
                        status: report.failedCount > 0 ? .failure : (report.untestedCount > 0 ? .warning : .ok),
                        systemImage: report.failedCount > 0 ? FleetTheme.Status.failure.systemImage : "questionmark.circle"
                    )
                }
            } else {
                Label("Not measured. Run scripts/ux-audit.sh", systemImage: "questionmark.circle")
                    .workspaceFont(.body)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var uxLayoutSection: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.l) {
            SectionCard(
                title: "UX & Layout Quality Audit (10 Criteria)",
                subtitle: "Source: reports/ux-audit/latest/ux-quality.json · Untested criteria never receive a score.",
                systemImage: "macwindow.on.rectangle",
                statusBadge: uxSummaryBadge
            ) {
                Button {
                    uxLayoutReport = UXLayoutQualityReport.load(from: uxAuditURL)
                } label: {
                    Label("Reload Report", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Reload reports/ux-audit/latest/ux-quality.json from the active project folder")
            } content: {
                if let report = uxLayoutReport {
                    AdaptiveGrid(minColumnWidth: 190, maxColumns: 4) {
                        MetricTile(
                            title: "Measured Score",
                            value: report.measuredScore.map { String(format: "%.1f / 100", $0) } ?? "Untested",
                            subtitle: report.measuredScore == nil ? "No measured criteria" : "Measured criteria only",
                            status: uxScoreStatus(report),
                            systemImage: "gauge.with.dots.needle.67percent"
                        )
                        MetricTile(
                            title: "Coverage",
                            value: "\(Int((report.coverage * 100).rounded()))%",
                            subtitle: "\(report.criteria.count - report.untestedCount)/\(report.criteria.count) criteria measured",
                            status: report.coverage >= 0.8 ? .ok : (report.coverage > 0 ? .warning : .neutral),
                            systemImage: "checklist"
                        )
                        MetricTile(
                            title: "Verified",
                            value: "\(report.verifiedCount)",
                            subtitle: "Generated \(report.generatedAt.formatted(date: .abbreviated, time: .shortened))",
                            status: report.verifiedCount > 0 ? .ok : .neutral,
                            systemImage: FleetTheme.Status.ok.systemImage
                        )
                        MetricTile(
                            title: "Failed / Untested",
                            value: "\(report.failedCount) / \(report.untestedCount)",
                            subtitle: "Untested criteria excluded from score",
                            status: report.failedCount > 0 ? .failure : (report.untestedCount > 0 ? .warning : .ok),
                            systemImage: report.failedCount > 0 ? FleetTheme.Status.failure.systemImage : "questionmark.circle"
                        )
                    }

                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                        ForEach(UXCriterionID.allCases) { criterionID in
                            let result = report.criteria.first(where: { $0.id == criterionID })
                            uxCriterionRow(id: criterionID, result: result)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                        Label("Not measured. Run scripts/ux-audit.sh", systemImage: "questionmark.circle")
                            .workspaceFont(.headline)
                            .foregroundStyle(.primary)
                        Text("Expected report path: \(uxAuditURL.path)")
                            .workspaceFont(.monoSmall)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                        Text("No score is displayed until evidence is recorded by the UX audit harness.")
                            .workspaceFont(.secondary)
                            .foregroundStyle(.secondary)
                    }
                    .padding(FleetTheme.Spacing.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                }
            }
        }
    }

    private func uxCriterionRow(id criterionID: UXCriterionID, result: UXCriterionResult?) -> some View {
        let status = result?.status ?? .untested
        let evidence = result?.evidence ?? []
        return VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            HStack(alignment: .firstTextBaseline, spacing: FleetTheme.Spacing.s) {
                Text(criterionID.title)
                    .workspaceFont(.bodyEmphasis)
                Spacer(minLength: FleetTheme.Spacing.s)
                if let score = result?.score {
                    Text(String(format: "%.0f / 100", score))
                        .workspaceFont(.numeric)
                        .foregroundStyle(uxCriterionStatus(status).color)
                }
                uxStatusBadge(for: status)
            }

            if evidence.isEmpty {
                Text("No evidence recorded (untested — excluded from measured score).")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    ForEach(Array(evidence.enumerated()), id: \.offset) { _, ev in
                        VStack(alignment: .leading, spacing: 2) {
                            AdaptiveActionRow(spacing: FleetTheme.Spacing.s) {
                                StatusBadge(ev.passed ? "Passed" : "Failed", status: ev.passed ? .ok : .failure)
                                StatusBadge(ev.kind.rawValue, status: .neutral, systemImage: "doc.text.magnifyingglass")
                                Text(ev.reference)
                                    .workspaceFont(.monoSmall)
                                    .textSelection(.enabled)
                            }
                            if !ev.detail.isEmpty {
                                Text(ev.detail)
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(FleetTheme.Spacing.s)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                    }
                }
            }
        }
        .padding(FleetTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
    }

    private var uxSummaryBadge: (text: String, status: FleetTheme.Status) {
        guard let report = uxLayoutReport else {
            return ("Not measured", .neutral)
        }
        if report.failedCount > 0 {
            return ("\(report.failedCount) Failed", .failure)
        }
        if report.measuredScore == nil {
            return ("Untested", .neutral)
        }
        if report.untestedCount > 0 {
            return ("Partial (\(Int((report.coverage * 100).rounded()))%)", .warning)
        }
        return ("Verified", .ok)
    }

    private func uxScoreStatus(_ report: UXLayoutQualityReport) -> FleetTheme.Status {
        guard let score = report.measuredScore else { return .neutral }
        if report.failedCount > 0 || score < 70 { return .failure }
        if report.untestedCount > 0 || score < 90 { return .warning }
        return .ok
    }

    private func uxCriterionStatus(_ status: UXCriterionStatus) -> FleetTheme.Status {
        switch status {
        case .verified: .ok
        case .failed: .failure
        case .untested: .neutral
        }
    }

    private func uxStatusBadge(for status: UXCriterionStatus) -> StatusBadge {
        switch status {
        case .verified:
            StatusBadge("Verified", status: .ok)
        case .failed:
            StatusBadge("Failed", status: .failure)
        case .untested:
            StatusBadge("Untested", status: .neutral, systemImage: "questionmark.circle")
        }
    }

    // MARK: - 1. Overview (6 Executive Outcome Cards + UX Summary + Progression + Next Best Action + Goal Progress)

    private func overviewSection(_ snap: OutcomeQualityCommandCenterSnapshot) -> some View {
        @Bindable var bindableStore = store
        return VStack(alignment: .leading, spacing: FleetTheme.Spacing.l) {
            AdaptiveGrid(minColumnWidth: 230, maxColumns: 3) {
                MetricTile(
                    title: "Quality",
                    value: snap.overallQualityCard.currentVerifiedScore.map { "\(Int($0.rounded())) / 100" } ?? "Not Assessed",
                    subtitle: "Target: \(Int(snap.overallQualityCard.targetScore)) · Base: \(snap.overallQualityCard.baselineScore.map { "\(Int($0.rounded()))" } ?? "—")",
                    detail: "Evidence: \(Int(snap.overallQualityCard.evidenceCoveragePercent))% · \(snap.overallQualityCard.verificationStatusLabel)",
                    status: scoreStatus(score: snap.overallQualityCard.currentVerifiedScore, target: snap.overallQualityCard.targetScore),
                    systemImage: "checkmark.seal.fill"
                )
                MetricTile(
                    title: "Blockers",
                    value: "\(snap.criticalBlockersCard.unresolvedP0Count) P0 · \(snap.criticalBlockersCard.unresolvedP1Count) P1",
                    subtitle: "\(snap.criticalBlockersCard.resolvedBlockersCount) resolved · \(snap.criticalBlockersCard.newlyIntroducedCount) new",
                    detail: snap.criticalBlockersCard.releaseBlockingConditions.isEmpty ? "No release blockers" : "\(snap.criticalBlockersCard.releaseBlockingConditions.count) release-blocking condition(s)",
                    status: snap.criticalBlockersCard.unresolvedP0Count > 0 ? .failure : (snap.criticalBlockersCard.unresolvedP1Count > 0 ? .warning : .ok),
                    systemImage: "exclamationmark.octagon.fill"
                )
                MetricTile(
                    title: "Improvement",
                    value: String(format: "%+.1f pts", snap.improvementVelocityCard.totalChangeSinceBaseline),
                    subtitle: "\(snap.improvementVelocityCard.iterationsCompleted) iteration(s) · \(String(format: "%+.1f", snap.improvementVelocityCard.pointsPerIteration))/iter",
                    detail: snap.improvementVelocityCard.hasPlateaued ? "Plateau detected · \(snap.improvementVelocityCard.recentRegressionsCount) regressions" : "Resolved \(Int(snap.improvementVelocityCard.findingResolutionRatePercent))% · \(snap.improvementVelocityCard.recentRegressionsCount) regressions",
                    status: snap.improvementVelocityCard.recentRegressionsCount > 0 ? .failure : (snap.improvementVelocityCard.totalChangeSinceBaseline > 0 ? .ok : .neutral),
                    systemImage: "chart.line.uptrend.xyaxis"
                )
                MetricTile(
                    title: "Features",
                    value: "\(snap.featureReadinessCard.productionReadyCount + snap.featureReadinessCard.validatedCount)/\(snap.featureReadinessCard.totalFeatures) ready",
                    subtitle: "\(Int(snap.featureReadinessCard.readinessPercent))% M4+ readiness",
                    detail: "M5:\(snap.featureReadinessCard.productionReadyCount) M4:\(snap.featureReadinessCard.validatedCount) M2-3:\(snap.featureReadinessCard.incompleteCount) M0-1:\(snap.featureReadinessCard.unverifiedOrPrototypeCount)",
                    status: snap.featureReadinessCard.totalFeatures == 0 ? .neutral : (snap.featureReadinessCard.readinessPercent >= 80 ? .ok : .warning),
                    systemImage: "square.stack.3d.up"
                )
                MetricTile(
                    title: "Release",
                    value: snap.releaseReadinessCard.status.rawValue.uppercased(),
                    subtitle: "\(snap.releaseReadinessCard.failedGateCount) failed gate(s) · \(snap.releaseReadinessCard.unverifiedGateCount) unverified",
                    detail: snap.releaseReadinessCard.blockingGateNames.first ?? "All mandatory gates satisfied",
                    status: snap.releaseReadinessCard.status == .ready ? .ok : (snap.releaseReadinessCard.status == .blocked ? .failure : (snap.releaseReadinessCard.status == .unverified ? .neutral : .warning)),
                    systemImage: "shippingbox.fill"
                )
                MetricTile(
                    title: "Efficiency",
                    value: String(format: "%.1f verified/hr", snap.executionEfficiencyCard.verifiedOutcomesPerHour),
                    subtitle: "\(snap.executionEfficiencyCard.verifiedOutcomesCount) verified · \(snap.executionEfficiencyCard.failedExecutionsCount) failed",
                    detail: String(format: "%.1fs · $%.2f · %d tok", snap.executionEfficiencyCard.totalExecutionSeconds, snap.executionEfficiencyCard.totalCostUSD, snap.executionEfficiencyCard.totalTokens),
                    status: .running,
                    systemImage: "speedometer"
                )
            }

            uxLayoutSummaryCard

            SectionCard(title: "Quality Progression", systemImage: "chart.xyaxis.line", collapsibleOnCompact: true) {
                AdaptiveActionRow(spacing: FleetTheme.Spacing.s) {
                    if let base = snap.overallQualityCard.baselineScore {
                        StatusBadge("Baseline \(Int(base.rounded()))", status: .neutral, systemImage: "flag")
                    }
                    ForEach(snap.trendHistory.suffix(6)) { pt in
                        Image(systemName: "arrow.right")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        StatusBadge("#\(pt.iterationNumber): \(Int(pt.overallScore.rounded()))", status: pt.verifiedImprovementDelta >= 0 ? .ok : .failure)
                    }
                    Image(systemName: "arrow.right")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    StatusBadge("Target \(Int(snap.overallQualityCard.targetScore))", status: .ok, systemImage: "target")
                }
            }

            SectionCard(title: "Next Best Action", systemImage: "sparkles") {
                if let top = snap.nextBestActions.first {
                    StatusBadge(top.priority.rawValue, status: top.priority == .p0 ? .failure : .warning)
                    StatusBadge("Impact: \(top.impactLabel)", status: .running, systemImage: "bolt")
                    StatusBadge("Effort: \(top.effortLabel)", status: .neutral, systemImage: "clock")
                }
            } content: {
                if let top = snap.nextBestActions.first {
                    Text(top.title).workspaceFont(.headline)
                    Text("Expected outcome: \(top.expectedOutcome) (\(top.rationale))")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                    AdaptiveActionRow {
                        Button("Inspect Evidence") {
                            if let f = snap.findings.first(where: { $0.canonicalFindingID == top.findingID }) {
                                inspectorSelection = .finding(f)
                                store.workspace.setInspector(visible: true)
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Inspect evidence for this remediation action")

                        Button("Remediate") {
                            store.executeNextBestActionRemediation(top)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .help("Run targeted remediation for this action")

                        Button("Verify") {
                            store.verifyQualityFindingResolution(findingID: top.findingID)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Independently verify finding resolution")
                    }
                } else {
                    Text("No open prioritized remediation actions. Project meets current verified quality checks.")
                        .workspaceFont(.body)
                        .foregroundStyle(.secondary)
                }
            }

            SectionCard(title: "Quality Goal & Convergence", systemImage: "target", collapsibleOnCompact: true) {
                AdaptiveActionRow {
                    TextField("Enter quality goal (e.g., Improve overall quality to 85%, eliminate all P0 findings)…", text: $bindableStore.qualityGoalText)
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 240, maxWidth: .infinity)
                        .accessibilityLabel("Quality target goal")
                    Button("Apply & Measure") {
                        store.runOutcomeDrivenQualityExecution(forceFresh: true)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Measure progress against the specified quality goal")
                }
                AdaptiveActionRow(spacing: FleetTheme.Spacing.m) {
                    Text("Baseline: \(snap.goalProgress.baselineScore.map { String(format: "%.1f", $0) } ?? "—")")
                    Text("Current: \(snap.goalProgress.currentVerifiedMeasurement.map { String(format: "%.1f", $0) } ?? "Not Assessed")")
                    Text("Target: \(String(format: "%.0f", snap.goalProgress.targetScore))")
                    Text("Gap: \(snap.goalProgress.remainingGap.map { String(format: "%.1f pts", $0) } ?? "—")")
                    Text("Loops: \(snap.goalProgress.iterationsCompleted)/\(snap.goalProgress.goal.maxIterations)")
                }
                .workspaceFont(.monoSmall)
                .foregroundStyle(.secondary)

                if let stop = snap.goalProgress.stopReason {
                    StatusBadge("Stop/Escalate: \(stop.rawValue)", status: stop == .targetAchieved ? .ok : .warning)
                }
            }
        }
    }

    // MARK: - 2. Quality Dimensions (15 Horizontal Interactive Progress Bars)

    private func dimensionsSection(_ snap: OutcomeQualityCommandCenterSnapshot) -> some View {
        SectionCard(
            title: "15 Configurable Quality Dimensions",
            subtitle: "Select any dimension to inspect criteria, evidence, findings, and remediation options. Status reflects verified evidence, never unverified agent completion.",
            systemImage: "slider.horizontal.3"
        ) {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                ForEach(snap.dimensionRows) { row in
                    let status = semanticStatus(for: row.status)
                    Button {
                        inspectorSelection = .dimension(row)
                        store.workspace.setInspector(visible: true)
                    } label: {
                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                            HStack(spacing: FleetTheme.Spacing.s) {
                                Text(row.dimension.shortName)
                                    .workspaceFont(.bodyEmphasis)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer(minLength: FleetTheme.Spacing.s)
                                Text(row.currentVerifiedScore.map { "\(Int($0.rounded())) / \(Int(row.targetScore))" } ?? "— / \(Int(row.targetScore))")
                                    .workspaceFont(.numeric)
                                    .foregroundStyle(.primary)
                                let d = row.deltaFromBaseline ?? 0
                                Text(row.deltaFromBaseline == nil ? "—" : (d >= 0 ? "↑ \(Int(abs(d).rounded()))" : "↓ \(Int(abs(d).rounded()))"))
                                    .workspaceFont(.numeric)
                                    .foregroundStyle(d > 0 ? FleetTheme.Status.ok.color : (d < 0 ? FleetTheme.Status.failure.color : .secondary))
                                StatusBadge(row.status.rawValue, status: status)
                            }

                            GeometryReader { geo in
                                let pct = max(0, min(1, (row.currentVerifiedScore ?? 0) / 100.0))
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.18))
                                    RoundedRectangle(cornerRadius: 4).fill(status.color)
                                        .frame(width: geo.size.width * pct)
                                }
                            }
                            .frame(height: 8)

                            AdaptiveActionRow(spacing: FleetTheme.Spacing.m) {
                                Text("Weight \(row.weightPercent)% · Evidence \(Int(row.evidenceCoveragePercent))% · Open Crit \(row.openCriticalFindingsCount) (\(row.openTotalFindingsCount) total)")
                                if row.dimension == .uxUiAndAccessibility, let ux = uxLayoutReport {
                                    Text("UX Audit: \(ux.measuredScore.map { String(format: "%.0f/100", $0) } ?? "Untested") (\(Int((ux.coverage * 100).rounded()))% cov)")
                                        .foregroundStyle(uxScoreStatus(ux).color)
                                }
                                Text("Next: \(row.recommendedNextAction)").lineLimit(1)
                            }
                            .workspaceFont(.secondary)
                            .foregroundStyle(.secondary)
                        }
                        .padding(FleetTheme.Spacing.m)
                        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                    }
                    .buttonStyle(.plain)
                    .help("Inspect \(row.dimension.displayName) criteria and evidence")
                    .contextMenu {
                        Button("Inspect Criteria & Evidence") {
                            inspectorSelection = .dimension(row)
                            store.workspace.setInspector(visible: true)
                        }
                        Button("Remediate This Dimension") {
                            store.selectedQualityDimensions = [row.dimension]
                            store.selectedQualityExecutionMode = .targetedRemediation
                            store.runOutcomeDrivenQualityExecution(forceFresh: true)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 3. Findings Management (Adaptive Kanban + List)

    private func findingsSection(_ snap: OutcomeQualityCommandCenterSnapshot) -> some View {
        let filtered = snap.findings.filter { f in
            (findingDimensionFilter == nil || f.primaryDimension == findingDimensionFilter) &&
            (findingSeverityFilter == nil || f.severity == findingSeverityFilter) &&
            (findingSearchText.isEmpty || f.title.localizedCaseInsensitiveContains(findingSearchText) || f.filePath.localizedCaseInsensitiveContains(findingSearchText))
        }
        return SectionCard(
            title: "Persistent Findings Registry (\(filtered.count)/\(snap.findings.count))",
            systemImage: "exclamationmark.bubble"
        ) {
            AdaptiveActionRow {
                TextField("Search title or file…", text: $findingSearchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 160, maxWidth: 220)
                    .accessibilityLabel("Search findings")

                Picker("Severity", selection: $findingSeverityFilter) {
                    Text("All Severities").tag(OutcomeFindingSeverity?.none)
                    ForEach(OutcomeFindingSeverity.allCases, id: \.self) { s in
                        Text(s.rawValue).tag(OutcomeFindingSeverity?.some(s))
                    }
                }
                .accessibilityLabel("Filter by severity")

                Picker("Dimension", selection: $findingDimensionFilter) {
                    Text("All Dimensions").tag(QualityDimensionID?.none)
                    ForEach(QualityDimensionID.allCases) { d in
                        Text(d.shortName).tag(QualityDimensionID?.some(d))
                    }
                }
                .accessibilityLabel("Filter by dimension")

                Picker("Layout", selection: $findingsKanbanMode) {
                    Text("Board").tag(true)
                    Text("List").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Findings layout mode")
            }

            if findingsKanbanMode {
                AdaptiveGrid(minColumnWidth: 220, spacing: FleetTheme.Spacing.m) {
                    ForEach(OutcomeFindingLifecycleState.primaryKanbanColumns) { col in
                        let colItems = filtered.filter { $0.status == col }
                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                            HStack {
                                Text(col.rawValue).workspaceFont(.bodyEmphasis)
                                Spacer()
                                StatusBadge("\(colItems.count)", status: col == .verifiedResolved ? .ok : .neutral)
                            }
                            ForEach(colItems.prefix(12)) { f in
                                findingCard(f)
                            }
                            if colItems.isEmpty {
                                Text("Empty").workspaceFont(.secondary).foregroundStyle(.secondary)
                            }
                        }
                        .padding(FleetTheme.Spacing.m)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    ForEach(filtered) { f in
                        AdaptiveActionRow {
                            StatusBadge(f.severity.rawValue, status: f.severity == .p0 ? .failure : (f.severity == .p1 ? .warning : .running))
                            StatusBadge(f.status.rawValue, status: f.status == .verifiedResolved ? .ok : .neutral)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.title).workspaceFont(.bodyEmphasis)
                                Text("\(f.primaryDimension.shortName) · \(f.filePath):\(f.lineRange) · Owner: \(f.owner)")
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(.secondary)
                            }
                            Button("Inspect") {
                                inspectorSelection = .finding(f)
                                store.workspace.setInspector(visible: true)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            if f.status != .verifiedResolved {
                                Button("Verify Close") {
                                    store.verifyQualityFindingResolution(findingID: f.canonicalFindingID)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                        .padding(FleetTheme.Spacing.s)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                    }
                }
            }
        }
    }

    private func findingCard(_ f: OutcomeQualityFinding) -> some View {
        Button {
            inspectorSelection = .finding(f)
            store.workspace.setInspector(visible: true)
        } label: {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                HStack {
                    StatusBadge(f.severity.rawValue, status: f.severity == .p0 ? .failure : (f.severity == .p1 ? .warning : .running))
                    Spacer()
                    Text(f.primaryDimension.shortName)
                        .workspaceFont(.metadata)
                        .foregroundStyle(.secondary)
                }
                Text(f.title)
                    .workspaceFont(.bodyEmphasis)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Text("\(f.filePath):\(f.lineRange)")
                    .workspaceFont(.monoSmall)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(FleetTheme.Spacing.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Inspect Evidence") {
                inspectorSelection = .finding(f)
                store.workspace.setInspector(visible: true)
            }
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
        return SectionCard(
            title: "Project Feature Maturity (\(filtered.count)/\(snap.features.count) · \(snap.projectDisplayName))",
            systemImage: "square.stack.3d.up"
        ) {
            Picker("Criticality", selection: $criticalityFilter) {
                Text("All Criticality").tag("All")
                Text("Critical").tag("Critical")
                Text("High").tag("High")
            }
            .accessibilityLabel("Filter by criticality")

            Picker("Min Level", selection: $maturityFilter) {
                Text("All M0–M5").tag(FeatureMaturityLevel?.none)
                ForEach(FeatureMaturityLevel.allCases, id: \.self) { lvl in
                    Text("≥ \(lvl.code)").tag(FeatureMaturityLevel?.some(lvl))
                }
            }
            .accessibilityLabel("Filter by minimum maturity level")
        } content: {
            if !snap.features.isEmpty {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    GeometryReader { geo in
                        let total = Double(snap.features.count)
                        HStack(spacing: 2) {
                            stackedSegment(count: snap.featureReadinessCard.productionReadyCount, total: total, width: geo.size.width, color: FleetTheme.Status.ok.color)
                            stackedSegment(count: snap.featureReadinessCard.validatedCount, total: total, width: geo.size.width, color: FleetTheme.Status.running.color)
                            stackedSegment(count: snap.featureReadinessCard.incompleteCount, total: total, width: geo.size.width, color: FleetTheme.Status.warning.color)
                            stackedSegment(count: snap.featureReadinessCard.unverifiedOrPrototypeCount, total: total, width: geo.size.width, color: FleetTheme.Status.neutral.color)
                        }
                    }
                    .frame(height: 12)
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                    AdaptiveActionRow(spacing: FleetTheme.Spacing.s) {
                        StatusBadge("M5: \(snap.featureReadinessCard.productionReadyCount)", status: .ok)
                        StatusBadge("M4: \(snap.featureReadinessCard.validatedCount)", status: .running)
                        StatusBadge("M2–3: \(snap.featureReadinessCard.incompleteCount)", status: .warning)
                        StatusBadge("M0–1: \(snap.featureReadinessCard.unverifiedOrPrototypeCount)", status: .neutral)
                    }
                }
            }

            if filtered.isEmpty {
                Text("No project-specific features discovered matching current filters.")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    ForEach(filtered) { f in
                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                            AdaptiveActionRow {
                                StatusBadge(f.maturity.title, status: f.maturity >= .m4Validated ? .ok : (f.maturity >= .m2Partial ? .warning : .neutral))
                                Text(f.name).workspaceFont(.bodyEmphasis)
                                StatusBadge("Required \(f.requiredMaturity.code)", status: .running)
                                StatusBadge(f.criticality, status: f.criticality == "Critical" ? .failure : .neutral)
                            }
                            Text(f.descriptionAndPurpose)
                                .workspaceFont(.secondary)
                                .foregroundStyle(.secondary)
                            Text("Location: \(f.implementationLocation) · Commit: \(f.lastVerifiedCommit) · Tests: \(f.testCoverage)")
                                .workspaceFont(.monoSmall)
                                .foregroundStyle(.secondary)
                            if !f.remainingAcceptanceCriteria.isEmpty {
                                Label("Remaining: \(f.remainingAcceptanceCriteria.joined(separator: "; "))", systemImage: FleetTheme.Status.warning.systemImage)
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(FleetTheme.Status.warning.color)
                            }
                        }
                        .padding(FleetTheme.Spacing.m)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func stackedSegment(count: Int, total: Double, width: CGFloat, color: Color) -> some View {
        if count > 0 {
            Rectangle()
                .fill(color)
                .frame(width: max(8, width * (Double(count) / max(1.0, total))))
        }
    }

    // MARK: - 5. Improvement Loops (Expandable Cards + Side-by-Side Comparison)

    private func improvementLoopsSection(_ snap: OutcomeQualityCommandCenterSnapshot) -> some View {
        SectionCard(
            title: "Visual Improvement Loop Observatory (\(snap.iterations.count) iteration(s))",
            systemImage: "arrow.triangle.2.circlepath"
        ) {
            if snap.iterations.count >= 2 {
                AdaptiveActionRow {
                    Text("Compare Iterations:").workspaceFont(.bodyEmphasis)
                    Picker("Left", selection: $compareLeftLoop) {
                        Text("Select…").tag(Int?.none)
                        ForEach(snap.iterations) { it in
                            Text("Iter #\(it.loopNumber)").tag(Int?.some(it.loopNumber))
                        }
                    }
                    .accessibilityLabel("Left iteration to compare")

                    Picker("Right", selection: $compareRightLoop) {
                        Text("Select…").tag(Int?.none)
                        ForEach(snap.iterations) { it in
                            Text("Iter #\(it.loopNumber)").tag(Int?.some(it.loopNumber))
                        }
                    }
                    .accessibilityLabel("Right iteration to compare")

                    if let l = compareLeftLoop, let r = compareRightLoop,
                       let leftIt = snap.iterations.first(where: { $0.loopNumber == l }),
                       let rightIt = snap.iterations.first(where: { $0.loopNumber == r }) {
                        Text("Score Δ: \(String(format: "%+.1f", (rightIt.newScore ?? 0) - (leftIt.newScore ?? 0))) · Prompt changed: \(leftIt.promptContentHash != rightIt.promptContentHash ? "Yes" : "No")")
                            .workspaceFont(.monoSmall)
                            .foregroundStyle(Color.accentColor)
                    }
                }
                .padding(FleetTheme.Spacing.s)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
            }

            VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                ForEach(snap.iterations.reversed()) { it in
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                        AdaptiveActionRow {
                            Text(String(format: "ITERATION %03d", it.loopNumber)).workspaceFont(.mono)
                            StatusBadge(
                                it.lifecycleStage.rawValue,
                                status: it.lifecycleStage == .improvementConfirmed ? .ok : (it.lifecycleStage == .improvementRejected ? .warning : .failure)
                            )
                            Text("Prompt \(it.promptVersion) · \(String(format: "%.1fs", it.executionSeconds))")
                                .workspaceFont(.monoSmall)
                                .foregroundStyle(.secondary)
                        }

                        AdaptiveActionRow(spacing: FleetTheme.Spacing.m) {
                            Text("Quality: \(it.previousScore.map { "\(Int($0.rounded()))" } ?? "—") → \(it.newScore.map { "\(Int($0.rounded()))" } ?? "—")")
                            Text("Verified Δ: \(String(format: "%+.1f", it.verifiedImprovementDelta))")
                                .foregroundStyle(it.verifiedImprovementDelta > 0 ? FleetTheme.Status.ok.color : (it.verifiedImprovementDelta < 0 ? FleetTheme.Status.failure.color : .secondary))
                            Text("Resolved: \(it.findingsResolved) · New: \(it.newFindings) · Regressions: \(it.regressions)")
                            Text("Tests: \(it.testsPassed) pass / \(it.testsFailed) fail")
                        }
                        .workspaceFont(.monoSmall)

                        AdaptiveActionRow {
                            Button(expandedIterationIDs.contains(it.id) ? "Hide Details" : "Inspect Prompt, Changes & Evidence") {
                                if expandedIterationIDs.contains(it.id) { expandedIterationIDs.remove(it.id) }
                                else { expandedIterationIDs.insert(it.id) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button("Compare with Previous") {
                                compareRightLoop = it.loopNumber
                                compareLeftLoop = max(1, it.loopNumber - 1)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        if expandedIterationIDs.contains(it.id) {
                            VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                                Text("Prompt (\(it.promptContentHash)): \(it.promptSummary)").workspaceFont(.secondary)
                                Text("Model: \(it.modelUsed) @ \(it.machineUsed) · Commit: \(it.commitSHA)")
                                    .workspaceFont(.monoSmall)
                                    .foregroundStyle(.secondary)
                                Text("Changes: \(it.changesImplemented.joined(separator: ", "))")
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(.secondary)
                                Text("Evidence: \(it.verificationEvidence.joined(separator: " | "))")
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(Color.accentColor)
                            }
                            .padding(FleetTheme.Spacing.s)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.background.secondary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                        }
                    }
                    .padding(FleetTheme.Spacing.m)
                    .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                }
            }
        }
    }

    // MARK: - 6. Release Readiness & Mandatory Gates

    private func releaseReadinessSection(_ snap: OutcomeQualityCommandCenterSnapshot) -> some View {
        let releaseStatus: FleetTheme.Status = snap.releaseReadinessCard.status == .ready ? .ok : (snap.releaseReadinessCard.status == .blocked ? .failure : .warning)
        return SectionCard(
            title: "Release Readiness",
            subtitle: "Aggregate quality score never overrides a failed mandatory gate.",
            systemImage: "shippingbox.fill",
            statusBadge: (snap.releaseReadinessCard.status.rawValue.uppercased(), releaseStatus)
        ) {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                ForEach(snap.releaseGates) { gate in
                    let gateStatus: FleetTheme.Status = gate.outcome == .passed ? .ok : (gate.outcome == .failed ? .failure : .warning)
                    HStack(alignment: .top, spacing: FleetTheme.Spacing.s) {
                        Image(systemName: gateStatus.systemImage)
                            .foregroundStyle(gateStatus.color)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(gate.kind.rawValue).workspaceFont(.bodyEmphasis)
                            Text("\(gate.detail) · Evidence: \(gate.evidenceReference)")
                                .workspaceFont(.secondary)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: FleetTheme.Spacing.s)
                        StatusBadge(gate.blocking ? "Mandatory" : "Advisory", status: gate.blocking ? .failure : .neutral)
                    }
                    .padding(FleetTheme.Spacing.m)
                    .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                }
            }

            AdaptiveActionRow {
                Toggle("I authorize merge/release verification for \(snap.projectDisplayName) (\(snap.provenance.commitSHA))", isOn: $releaseAuthorizationConfirmed)
                    .workspaceFont(.secondary)
                Button("Run Pre-Release Verification") {
                    store.selectedQualityExecutionMode = .preReleaseVerification
                    store.runOutcomeDrivenQualityExecution(forceFresh: true)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(!releaseAuthorizationConfirmed)
                .help("Run mandatory pre-release verification gates")
            }
            .padding(FleetTheme.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
        }
    }

    // MARK: - 7. Audit History (Trend Charts + Scope Breakdown)

    private func auditHistorySection(_ snap: OutcomeQualityCommandCenterSnapshot) -> some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.l) {
            SectionCard(
                title: "Quality Evolution & Audit History (\(snap.trendHistory.count) snapshot(s))",
                systemImage: "chart.bar.xaxis"
            ) {
                AdaptiveGrid(minColumnWidth: 260, maxColumns: 2) {
                    trendChartCard(title: "1. Overall Quality vs Target", values: snap.trendHistory.map(\.overallScore), target: snap.overallQualityCard.targetScore, color: FleetTheme.Status.attention.color)
                    trendChartCard(title: "2. Critical Findings Over Time", values: snap.trendHistory.map { Double($0.criticalFindingsCount) }, target: 0, color: FleetTheme.Status.failure.color)
                    trendChartCard(title: "3. Resolved Findings Cumulative", values: snap.trendHistory.map { Double($0.resolvedFindingsCount) }, target: nil, color: FleetTheme.Status.ok.color)
                    trendChartCard(title: "4. Feature Maturity M4+ (%)", values: snap.trendHistory.map(\.featureReadinessPercent), target: 85, color: FleetTheme.Status.simulated.color)
                    trendChartCard(title: "5. Evidence Coverage (%)", values: snap.trendHistory.map(\.evidenceCoveragePercent), target: 80, color: FleetTheme.Status.running.color)
                    trendChartCard(title: "6. Execution Cost ($) vs Runs", values: snap.trendHistory.map(\.executionCostUSD), target: nil, color: FleetTheme.Status.warning.color)
                }
            }

            SectionCard(title: "Inspected vs Excluded Repository Scope", systemImage: "folder.badge.questionmark", collapsibleOnCompact: true) {
                Text("Inspected source files: \(snap.inspectedFilesCount) · Excluded files: \(snap.excludedFilesCount)")
                    .workspaceFont(.monoSmall)
                if !snap.uninspectedAreas.isEmpty {
                    Text("Uninspected / non-source breakdown: \(snap.uninspectedAreas.joined(separator: " · "))")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                }
            }

            SectionCard(title: "Historical Snapshots", systemImage: "clock.arrow.circlepath", collapsibleOnCompact: true) {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    ForEach(snap.trendHistory.reversed()) { pt in
                        Button {
                            selectedTrendPoint = pt
                        } label: {
                            HStack {
                                Text("Iter #\(pt.iterationNumber) · \(pt.runID.prefix(12))")
                                    .workspaceFont(.bodyEmphasis)
                                    .foregroundStyle(.primary)
                                Text(pt.timestamp.formatted(date: .abbreviated, time: .shortened))
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(String(format: "%.1f%% · Ev %.0f%% · Crit %d", pt.overallScore, pt.evidenceCoveragePercent, pt.criticalFindingsCount))
                                    .workspaceFont(.numeric)
                                    .foregroundStyle(.primary)
                            }
                            .padding(FleetTheme.Spacing.s)
                            .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                        }
                        .buttonStyle(.plain)
                    }

                    if let sel = selectedTrendPoint {
                        Text("Selected Historical Point #\(sel.iterationNumber): Score \(String(format: "%.1f", sel.overallScore)) · Δ \(String(format: "%+.1f", sel.verifiedImprovementDelta)) · Cost $\(String(format: "%.2f", sel.executionCostUSD))")
                            .workspaceFont(.monoSmall)
                            .padding(FleetTheme.Spacing.s)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                    }
                }
            }
        }
    }

    private func trendChartCard(title: String, values: [Double], target: Double?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
            HStack {
                Text(title).workspaceFont(.bodyEmphasis)
                Spacer()
                if let last = values.last {
                    Text(String(format: "%.1f", last))
                        .workspaceFont(.numeric)
                        .foregroundStyle(color)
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
        .padding(FleetTheme.Spacing.m)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
    }

    // MARK: - 8. Quality Profiles & Verified Learning Outcomes

    private func qualityProfilesSection(_ snap: OutcomeQualityCommandCenterSnapshot) -> some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.l) {
            SectionCard(
                title: "Project Quality Profiles",
                subtitle: "Auto-detection recommends a profile based on repository structure without silently activating unapproved criteria.",
                systemImage: "doc.badge.gearshape",
                statusBadge: ("Recommended: \(snap.recommendedProfileCategory.rawValue)", .running)
            ) {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    ForEach(VersionedProjectQualityProfile.builtInProfiles()) { prof in
                        HStack(alignment: .top, spacing: FleetTheme.Spacing.m) {
                            VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                                AdaptiveActionRow(spacing: FleetTheme.Spacing.xs) {
                                    Text(prof.title).workspaceFont(.bodyEmphasis)
                                    StatusBadge("v\(prof.version)", status: .neutral)
                                    if prof.category == store.selectedQualityProfileCategory {
                                        StatusBadge("Active", status: .ok)
                                    } else if prof.category == snap.recommendedProfileCategory {
                                        StatusBadge("Recommended", status: .running)
                                    }
                                }
                                Text(prof.description)
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(.secondary)
                                Text("Mandatory rules: \(prof.mandatorySafetyRules.joined(separator: " · "))")
                                    .workspaceFont(.secondary)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: FleetTheme.Spacing.s)
                            Button(prof.category == store.selectedQualityProfileCategory ? "Selected" : "Activate") {
                                store.selectedQualityProfileCategory = prof.category
                                store.runOutcomeDrivenQualityExecution(forceFresh: true)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(prof.category == store.selectedQualityProfileCategory)
                            .help("Activate \(prof.title) profile")
                        }
                        .padding(FleetTheme.Spacing.m)
                        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                    }
                }
            }

            SectionCard(title: "Verified Learning Outcomes", systemImage: "brain", collapsibleOnCompact: true) {
                Text("Top Strategies: \(snap.learningOutcomes.topRemediationStrategies.joined(separator: " · "))")
                    .workspaceFont(.body)
                Text("Recurring Defects: \(snap.learningOutcomes.recurringDefectsCount) · User Accepted Risk: \(snap.learningOutcomes.userAcceptedCount) · Deferred/FP: \(snap.learningOutcomes.userDeferredOrRejectedCount) · Resolution Rate: \(String(format: "%.1f%%", snap.learningOutcomes.failureRateReductionPercent))")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Inspector Content (Dimension or Finding Detail)

    @ViewBuilder
    private var qualityInspectorContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
                switch inspectorSelection {
                case .dimension(let dim):
                    dimensionInspectorBody(dim)
                case .finding(let finding):
                    findingInspectorBody(finding)
                case .none:
                    Text("Select a quality dimension or finding to inspect scored criteria, evidence references, and remediation actions.")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(FleetTheme.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func dimensionInspectorBody(_ dimension: QualityDimensionRowSummary) -> some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            Text(dimension.dimension.displayName).workspaceFont(.headline)
            AdaptiveActionRow(spacing: FleetTheme.Spacing.xs) {
                StatusBadge(dimension.status.rawValue, status: semanticStatus(for: dimension.status))
                StatusBadge("Weight \(dimension.weightPercent)%", status: .neutral)
            }
            Text("Verified Score: \(dimension.currentVerifiedScore.map { String(format: "%.1f", $0) } ?? "Not Assessed") · Target: \(Int(dimension.targetScore)) · Evidence Coverage: \(Int(dimension.evidenceCoveragePercent))%")
                .workspaceFont(.secondary)
                .foregroundStyle(.secondary)

            Divider()
            Text("Scored Criteria (\(dimension.criteria.count))").workspaceFont(.bodyEmphasis)
            ForEach(dimension.criteria) { c in
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    HStack {
                        Text(c.title).workspaceFont(.bodyEmphasis)
                        Spacer()
                        StatusBadge(
                            c.verificationStatus.rawValue,
                            status: c.verificationStatus == .verifiedPass ? .ok : (c.verificationStatus == .verifiedFailure ? .failure : .warning)
                        )
                    }
                    Text("Observed: \(c.observedResult) · Expected: \(c.expectedResult)")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                    Text("Evidence: \(c.evidenceReference)")
                        .workspaceFont(.monoSmall)
                        .foregroundStyle(.secondary)
                }
                .padding(FleetTheme.Spacing.s)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
            }

            if dimension.dimension == .uxUiAndAccessibility {
                Divider()
                Text("UX & Layout Sub-Audit Evidence").workspaceFont(.bodyEmphasis)
                if let report = uxLayoutReport {
                    Text("Measured: \(report.measuredScore.map { String(format: "%.1f/100", $0) } ?? "Untested") · Coverage: \(Int((report.coverage * 100).rounded()))% (\(report.verifiedCount) verified, \(report.failedCount) failed, \(report.untestedCount) untested)")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                    Button("Open Full UX & Layout Section") {
                        activeSection = .uxLayout
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Text("Not measured. Run scripts/ux-audit.sh")
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                }
            }

            Button("Run Targeted Remediation") {
                store.selectedQualityDimensions = [dimension.dimension]
                store.selectedQualityExecutionMode = .targetedRemediation
                store.runOutcomeDrivenQualityExecution(forceFresh: true)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .help("Remediate issues in \(dimension.dimension.displayName)")
        }
    }

    private func findingInspectorBody(_ finding: OutcomeQualityFinding) -> some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            AdaptiveActionRow(spacing: FleetTheme.Spacing.xs) {
                StatusBadge(finding.severity.rawValue, status: finding.severity == .p0 ? .failure : .warning)
                StatusBadge(finding.status.rawValue, status: finding.status == .verifiedResolved ? .ok : .neutral)
            }
            Text(finding.title).workspaceFont(.headline)
            Text("ID: \(finding.canonicalFindingID) · \(finding.primaryDimension.displayName)")
                .workspaceFont(.monoSmall)
                .foregroundStyle(.secondary)
            Text("Location: \(finding.filePath):\(finding.lineRange)")
                .workspaceFont(.monoSmall)
                .textSelection(.enabled)
            Text(finding.explanation).workspaceFont(.body)
            Text("Recommended Fix: \(finding.recommendedFix)")
                .workspaceFont(.secondary)
                .foregroundStyle(Color.accentColor)

            Divider()
            Text("Evidence References (\(finding.evidenceReferences.count))").workspaceFont(.bodyEmphasis)
            ForEach(finding.evidenceReferences, id: \.self) { ref in
                Text("• \(ref)").workspaceFont(.monoSmall).textSelection(.enabled)
            }

            if finding.status != .verifiedResolved {
                Button("Verify Resolution") {
                    store.verifyQualityFindingResolution(findingID: finding.canonicalFindingID)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .help("Run independent verification for this finding")
            }
        }
    }

    // MARK: - Status Helpers

    private func semanticStatus(for status: DimensionSemanticStatus) -> FleetTheme.Status {
        switch status {
        case .targetAchieved: .ok
        case .belowTarget: .warning
        case .criticalFailureOrRegression: .failure
        case .insufficientEvidence, .notApplicable: .neutral
        case .executing: .running
        }
    }

    private func scoreStatus(score: Double?, target: Double) -> FleetTheme.Status {
        guard let score else { return .neutral }
        return score >= target ? .ok : (score >= 60 ? .warning : .failure)
    }
}
