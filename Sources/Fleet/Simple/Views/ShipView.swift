import FleetCore
import SwiftUI

/// The Simple "Ship" destination answering "Can I deliver this to my client?".
/// Collapses quality gates, pre-commit checks, test results, and launch health into one
/// checklist with a clear verdict and real Commit / Commit & Push actions.
@MainActor
struct ShipView: View {
    @Environment(FleetStore.self) private var store
    @State private var commitMessage: String = ""
    @State private var hasEditedCommitMessage: Bool = false
    @State private var isEvidenceExpanded: Bool = false
    @State private var isPipelineExpanded: Bool = false

    private enum CheckID {
        static let changes = "changes"
        static let quality = "quality"
        static let mandatoryFailures = "mandatory-failures"
        static let tests = "tests"
        static let findings = "findings"
        static let launch = "launch"
        static let revision = "revision"
    }

    private var report: ShipReadinessReport {
        store.shipReadiness
    }

    private var hasQualitySnapshot: Bool {
        store.outcomeQualitySnapshot != nil || store.unifiedQualitySnapshot != nil
    }

    /// Guarantees Ship never reports Ready or Ready with Risks when required checks haven't run.
    private var effectiveVerdict: ShipReadinessReport.Verdict {
        if report.verdict == .blocked {
            return .blocked
        }
        let hasUnrunMandatoryCheck = report.checks.contains { $0.isMandatory && $0.status == .notRun }
        if hasNeverCheckedProject || !hasQualitySnapshot || hasUnrunMandatoryCheck {
            return .unknown
        }
        return report.verdict
    }

    private var isChecking: Bool {
        store.isRunningOutcomeQuality || store.isRunningUnifiedQuality || store.isRunningQualityAudit
    }

    private var hasActiveProject: Bool {
        !store.projectFolderPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasNeverCheckedProject: Bool {
        !hasQualitySnapshot
            && store.lastPreCommitInspection == nil
            && store.activeLaunchStatus == nil
    }

    private var activePipelineRun: QualityPipelineRun? {
        if let pipeline = store.qualityPipeline {
            return pipeline
        }
        if let snapshotPipeline = store.outcomeQualitySnapshot?.pipeline {
            return snapshotPipeline
        }
        guard store.isRunningOutcomeQuality else {
            return nil
        }
        let commitSHA = store.activeProjectIdentity?.currentCommitSHA
            ?? store.projectContext?.headCommit
            ?? ""
        return QualityPipelineRun(
            runID: "running",
            projectName: store.activeProjectName,
            projectPath: store.projectFolderPath,
            commitSHA: commitSHA,
            depth: store.qualityAssessmentDepth
        )
    }

    private var uncommittedFileCount: Int {
        if store.projectContext != nil {
            return store.changedProjectFiles.count
        }
        if let inspection = store.lastPreCommitInspection {
            return inspection.changedFiles.filter { $0 != "HANDOFF.md" }.count
        }
        return 0
    }

    private var hasChangedFiles: Bool {
        uncommittedFileCount > 0
    }

    private var resolvedCommitMessage: String {
        let trimmed = commitMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if let suggested = store.lastPreCommitInspection?.suggestedCommitMessage
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !suggested.isEmpty {
            return suggested
        }
        return ""
    }

    private var deliveryDisabledReason: String? {
        if store.safetyMode == .rehearse {
            return "Delivery is disabled while Safety Mode is set to Rehearse. Switch to Ask Me or Autopilot to commit or push changes."
        }
        if effectiveVerdict == .blocked {
            return "Delivery is blocked. Resolve the failing required checks above before committing or pushing."
        }
        if !hasChangedFiles {
            return "Nothing changed in the working copy to commit."
        }
        if resolvedCommitMessage.isEmpty {
            return "Enter a commit message or click Review Changes to suggest one before committing."
        }
        return nil
    }

    private var canDeliver: Bool {
        deliveryDisabledReason == nil && !store.isRunningGitQuickAction
    }

    private var headerSubtitle: String {
        guard hasActiveProject else {
            return "Can I deliver this to my client?"
        }
        return "Can I deliver \(store.activeProjectName) to my client?"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.l) {
                SimplePageHeader(
                    title: "Ship",
                    subtitle: headerSubtitle
                ) {
                    HStack(spacing: FleetTheme.Spacing.s) {
                        if store.qualityReportURL != nil {
                            openWebReportButton
                        }
                        checkAgainButton
                    }
                }

                if let message = store.commandMessage, message.kind == .error {
                    errorBannerCard(message: message.text)
                }

                if !hasActiveProject {
                    noProjectEmptyState
                } else {
                    verdictCard

                    if let pipelineRun = activePipelineRun {
                        pipelineSection(for: pipelineRun)
                    }

                    kpiGrid

                    if (!hasQualitySnapshot || hasNeverCheckedProject) && !isChecking {
                        uncheckedProjectCard
                    }

                    checklistSection

                    deliverSection

                    evidenceSection
                }
            }
            .frame(maxWidth: 900, alignment: .leading)
            .padding(FleetTheme.Spacing.page)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            syncSuggestedCommitMessageIfNeeded()
            loadSavedOutcomeSnapshotIfNeeded()
        }
        .onChange(of: store.lastPreCommitInspection?.suggestedCommitMessage) { _, _ in
            syncSuggestedCommitMessageIfNeeded()
        }
        .onChange(of: store.projectFolderPath) { _, _ in
            hasEditedCommitMessage = false
            isPipelineExpanded = false
            commitMessage = store.lastPreCommitInspection?.suggestedCommitMessage ?? ""
            loadSavedOutcomeSnapshotIfNeeded()
        }
        .onChange(of: store.isRunningOutcomeQuality) { _, isRunning in
            if !isRunning {
                isPipelineExpanded = false
            }
        }
    }

    // MARK: - Header Actions

    private var openWebReportButton: some View {
        Button {
            store.openQualityReport()
        } label: {
            Label("Open Web Report", systemImage: "safari")
        }
        .buttonStyle(.bordered)
        .help("Open the generated HTML quality assessment report in your default browser")
        .accessibilityLabel("Open Web Report")
        .accessibilityHint("Opens the HTML quality report for \(store.activeProjectName) in your web browser")
    }

    private var checkAgainButton: some View {
        let buttonTitle = hasNeverCheckedProject ? "Run Check" : "Check Again"
        return Button {
            runReadinessCheck()
        } label: {
            HStack(spacing: FleetTheme.Spacing.s) {
                if isChecking {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .accessibilityHidden(true)
                }
                Text(buttonTitle)
            }
        }
        .buttonStyle(.borderedProminent)
        .disabled(isChecking || !hasActiveProject)
        .keyboardShortcut(.return, modifiers: canDeliver ? [.command, .shift] : [.command])
        .help("Verify quality gates, tests, and working-copy changes")
        .accessibilityLabel(isChecking ? "Checking ship readiness" : buttonTitle)
        .accessibilityHint("Runs quality checks, tests, and pre-commit inspection for the active project")
    }

    // MARK: - Pipeline Section (Inline While Running, Collapsed Afterwards)

    @ViewBuilder
    private func pipelineSection(for run: QualityPipelineRun) -> some View {
        let isRunning = store.isRunningOutcomeQuality || !run.isFinished
        if isRunning {
            QualityPipelineView(
                run: run,
                onCancel: { store.cancelQualityAssessment() },
                onOpenReport: { store.openQualityReport() },
                onRevealReport: { store.revealQualityReport() }
            )
        } else {
            FleetCard {
                DisclosureGroup(isExpanded: $isPipelineExpanded) {
                    QualityPipelineView(
                        run: run,
                        onCancel: { store.cancelQualityAssessment() },
                        onOpenReport: { store.openQualityReport() },
                        onRevealReport: { store.revealQualityReport() }
                    )
                    .padding(.top, FleetTheme.Spacing.s)
                } label: {
                    HStack(spacing: FleetTheme.Spacing.s) {
                        StatusBadge(
                            pipelineSummaryBadgeText(for: run),
                            status: pipelineSummaryStatus(for: run)
                        )
                        Text("Quality assessment pipeline")
                            .font(FleetTheme.Typography.cardTitle)
                        Text("\(run.completedCount) of \(run.stages.count) stages")
                            .font(FleetTheme.Typography.meta)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Spacer()
                        if store.qualityReportURL != nil {
                            Button("Open Web Report") {
                                store.openQualityReport()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityLabel("Open Web Report")
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    private func pipelineSummaryStatus(for run: QualityPipelineRun) -> FleetTheme.Status {
        if run.stages.contains(where: { $0.status == .failed }) {
            return .failure
        }
        if run.stages.contains(where: { $0.status == .warning }) {
            return .warning
        }
        if run.stages.contains(where: { $0.status == .passed }) {
            return .ok
        }
        return .neutral
    }

    private func pipelineSummaryBadgeText(for run: QualityPipelineRun) -> String {
        if run.stages.contains(where: { $0.status == .failed }) {
            return "Failed"
        }
        if run.stages.contains(where: { $0.status == .warning }) {
            return "Warnings"
        }
        if run.stages.contains(where: { $0.status == .passed }) {
            return "Completed"
        }
        return "Not measured"
    }

    // MARK: - Error Banner

    private func errorBannerCard(message: String) -> some View {
        FleetCard {
            HStack(alignment: .center, spacing: FleetTheme.Spacing.m) {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    StatusBadge("Error", status: .failure)
                    Text(message)
                        .font(FleetTheme.Typography.content)
                        .foregroundStyle(.primary)
                }
                .accessibilityElement(children: .combine)

                Spacer(minLength: FleetTheme.Spacing.m)

                Button("Dismiss") {
                    store.commandMessage = nil
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel("Dismiss error")
                .accessibilityHint("Clears the current error message")
            }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: - Empty & Unchecked States

    private var noProjectEmptyState: some View {
        FleetCard(padding: FleetTheme.Spacing.xl) {
            ContentUnavailableView {
                Label("No project selected", systemImage: "folder.badge.questionmark")
            } description: {
                Text("Open a project folder so Fleet can check quality gates, automated tests, and working-copy changes before delivery.")
                    .font(FleetTheme.Typography.content)
            } actions: {
                Button("Open Project Folder…") {
                    store.promptForProjectFolder()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityLabel("Open Project Folder")
                .accessibilityHint("Opens a folder picker to choose your project repository")
            }
            .frame(maxWidth: .infinity, minHeight: 220)
        }
    }

    private var uncheckedProjectCard: some View {
        FleetCard(padding: FleetTheme.Spacing.xl) {
            ContentUnavailableView {
                Label("Fleet hasn't checked this project yet", systemImage: "shippingbox")
            } description: {
                Text("Run a readiness check to verify required quality gates, automated tests, and working-copy changes for \(store.activeProjectName).")
                    .font(FleetTheme.Typography.content)
            } actions: {
                Button {
                    runReadinessCheck()
                } label: {
                    HStack(spacing: FleetTheme.Spacing.s) {
                        if isChecking {
                            ProgressView()
                                .controlSize(.small)
                                .accessibilityHidden(true)
                        }
                        Text("Run Check")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isChecking)
                .accessibilityLabel("Run Check")
                .accessibilityHint("Runs readiness checks for \(store.activeProjectName)")
            }
            .frame(maxWidth: .infinity, minHeight: 180)
        }
    }

    // MARK: - Verdict Card

    private var verdictCard: some View {
        let verdict = effectiveVerdict
        let status = themeStatus(for: verdict)
        let word = verdictWord(for: verdict)

        return FleetCard(padding: FleetTheme.Spacing.xl) {
            HStack(alignment: .center, spacing: FleetTheme.Spacing.l) {
                Image(systemName: status.systemImage)
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(status.color)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    HStack(spacing: FleetTheme.Spacing.s) {
                        StatusBadge(word, status: status)
                        if !store.selectedTargetBranch.isEmpty {
                            Text(store.selectedTargetBranch)
                                .font(FleetTheme.Typography.meta)
                                .monospaced()
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text(word)
                        .font(FleetTheme.Typography.sectionTitle)

                    Text(report.headline)
                        .font(FleetTheme.Typography.body)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: FleetTheme.Spacing.m)

                if isChecking {
                    HStack(spacing: FleetTheme.Spacing.s) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Checking…")
                            .font(FleetTheme.Typography.content)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Checking project readiness")
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Ship verdict: \(word). \(report.headline)")
    }

    // MARK: - KPI Summary Row (Consistent across Simple views)

    private var kpiGrid: some View {
        let mandatoryChecks = report.checks.filter(\.isMandatory)
        let mandatoryPassed = mandatoryChecks.filter { $0.status == .pass }.count
        let mandatoryFailed = mandatoryChecks.filter { $0.status == .fail }.count
        let riskChecks = report.checks.filter { $0.status == .warn }.count
        let columns = Array(
            repeating: GridItem(.flexible(minimum: 150), spacing: FleetTheme.Spacing.m),
            count: 3
        )

        return LazyVGrid(columns: columns, alignment: .leading, spacing: FleetTheme.Spacing.m) {
            kpiCard(
                title: "Required checks",
                value: "\(mandatoryPassed) / \(mandatoryChecks.count)",
                detail: mandatoryFailed > 0
                    ? "\(mandatoryFailed) blocking \(mandatoryFailed == 1 ? "failure" : "failures")"
                    : (mandatoryPassed == mandatoryChecks.count && !mandatoryChecks.isEmpty
                        ? "All required checks verified"
                        : "Run a check to verify gates"),
                badge: StatusBadge(
                    mandatoryFailed > 0
                        ? "Blocked"
                        : (mandatoryPassed == mandatoryChecks.count && !mandatoryChecks.isEmpty ? "Verified" : "Pending"),
                    status: mandatoryFailed > 0
                        ? .failure
                        : (mandatoryPassed == mandatoryChecks.count && !mandatoryChecks.isEmpty ? .ok : .neutral)
                )
            )

            kpiCard(
                title: "Working copy",
                value: hasChangedFiles ? "\(uncommittedFileCount)" : "Clean",
                detail: hasChangedFiles
                    ? "\(uncommittedFileCount == 1 ? "1 file ready" : "\(uncommittedFileCount) files ready") to review and commit"
                    : "No uncommitted file changes",
                badge: StatusBadge(
                    hasChangedFiles ? "Changes pending" : "Clean",
                    status: hasChangedFiles ? .warning : .ok
                )
            )

            kpiCard(
                title: "Advisory risks",
                value: "\(riskChecks)",
                detail: riskChecks == 0
                    ? "No advisory warnings flagged"
                    : "\(riskChecks == 1 ? "1 item" : "\(riskChecks) items") to review before delivery",
                badge: StatusBadge(
                    riskChecks == 0 ? "Clear" : "Needs review",
                    status: riskChecks == 0 ? .ok : .warning
                )
            )
        }
    }

    private func kpiCard(
        title: String,
        value: String,
        detail: String,
        badge: StatusBadge
    ) -> some View {
        FleetCard {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(FleetTheme.Typography.content.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: FleetTheme.Spacing.xs)
                badge
            }

            Text(value)
                .font(.title.weight(.bold))
                .foregroundStyle(.primary)

            Text(detail)
                .font(FleetTheme.Typography.meta)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Checklist Section

    private var checklistSection: some View {
        FleetCard {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        Text("Readiness checklist")
                            .font(FleetTheme.Typography.sectionTitle)
                        Text("Individual quality gates, automated tests, launch health, and working-copy changes.")
                            .font(FleetTheme.Typography.meta)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    StatusBadge(
                        checklistSummaryText,
                        status: themeStatus(for: effectiveVerdict)
                    )
                }

                Divider()

                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    ForEach(report.checks) { check in
                        checkRowCard(for: check)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Readiness checklist, \(checklistSummaryText)")
    }

    private var checklistSummaryText: String {
        let total = report.checks.count
        let passed = report.checks.filter { $0.status == .pass }.count
        return "\(passed) of \(total) checks passing"
    }

    private func checkRowCard(for check: ShipReadinessReport.Check) -> some View {
        let status = themeStatus(for: check.status)
        let badgeText = statusLabel(for: check.status)
        let requirementText = check.isMandatory ? "Required" : "Advisory"

        return HStack(alignment: .top, spacing: FleetTheme.Spacing.m) {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                HStack(spacing: FleetTheme.Spacing.s) {
                    StatusBadge(badgeText, status: status)
                    Text(check.title)
                        .font(FleetTheme.Typography.cardTitle)
                    Text(requirementText)
                        .font(FleetTheme.Typography.meta)
                        .foregroundStyle(.secondary)
                }

                Text(check.detail)
                    .font(FleetTheme.Typography.content)
                    .foregroundStyle(.secondary)

                if let evidence = check.evidence?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !evidence.isEmpty {
                    Text(evidence)
                        .font(FleetTheme.Typography.meta)
                        .monospaced()
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(check.title), \(badgeText), \(requirementText). \(check.detail)")

            Spacer(minLength: FleetTheme.Spacing.m)

            if let action = resolvedAction(for: check) {
                Button(action.title) {
                    action.perform()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(action.isDisabled)
                .accessibilityLabel("\(action.title) for \(check.title)")
                .accessibilityHint(action.hint)
            }
        }
        .padding(FleetTheme.Spacing.m)
        .background(
            .background,
            in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control)
        )
        .overlay(
            RoundedRectangle(cornerRadius: FleetTheme.Radius.control)
                .strokeBorder(.separator.opacity(0.4))
        )
        .accessibilityElement(children: .contain)
    }

    private struct CheckAction {
        var title: String
        var hint: String
        var isDisabled: Bool = false
        var perform: () -> Void
    }

    private func normalizedActionTitle(_ rawTitle: String?, fallback: String) -> String {
        guard let raw = rawTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return fallback
        }
        switch raw.lowercased() {
        case "review changes":
            return "Review Changes"
        case "test launch":
            return "Test Launch"
        case "run check":
            return "Run Check"
        case "start fix mission…", "start fix mission...":
            return "Start Fix Mission…"
        default:
            return raw
        }
    }

    private func resolvedAction(for check: ShipReadinessReport.Check) -> CheckAction? {
        switch check.id {
        case CheckID.changes:
            if check.fixActionTitle != nil || check.status != .pass {
                return CheckAction(
                    title: normalizedActionTitle(check.fixActionTitle, fallback: "Review Changes"),
                    hint: "Inspects uncommitted files and suggests a commit message",
                    perform: {
                        store.inspectPreCommitSafety()
                        syncSuggestedCommitMessageIfNeeded(force: true)
                    }
                )
            }
            return nil

        case CheckID.launch:
            if check.status != .pass {
                return CheckAction(
                    title: normalizedActionTitle(check.fixActionTitle, fallback: "Test Launch"),
                    hint: "Launches the active project to verify it starts cleanly",
                    perform: {
                        store.launchActiveProject()
                    }
                )
            }
            return nil

        case CheckID.quality, CheckID.revision:
            if check.status != .pass {
                return CheckAction(
                    title: normalizedActionTitle(check.fixActionTitle, fallback: "Run Check"),
                    hint: "Runs a fresh readiness check on the current commit",
                    isDisabled: isChecking,
                    perform: {
                        runReadinessCheck()
                    }
                )
            }
            return nil

        case CheckID.tests:
            if check.status == .fail {
                return CheckAction(
                    title: normalizedActionTitle(check.fixActionTitle, fallback: "Start Fix Mission…"),
                    hint: "Opens a new mission pre-filled to fix failing tests",
                    perform: {
                        openFixMission(for: check)
                    }
                )
            }
            if check.status == .notRun {
                return CheckAction(
                    title: "Run Check",
                    hint: "Runs the project test suite and readiness checks",
                    isDisabled: isChecking,
                    perform: {
                        runReadinessCheck()
                    }
                )
            }
            return nil

        default:
            if check.status == .fail || check.status == .warn {
                return CheckAction(
                    title: normalizedActionTitle(check.fixActionTitle, fallback: "Start Fix Mission…"),
                    hint: "Opens a new mission pre-filled to resolve \(check.title.lowercased())",
                    perform: {
                        openFixMission(for: check)
                    }
                )
            }
            if check.status == .notRun {
                return CheckAction(
                    title: normalizedActionTitle(check.fixActionTitle, fallback: "Run Check"),
                    hint: "Runs a full readiness check to verify \(check.title.lowercased())",
                    isDisabled: isChecking,
                    perform: {
                        runReadinessCheck()
                    }
                )
            }
            return nil
        }
    }

    // MARK: - Deliver Section

    private var deliverSection: some View {
        let targetBranch = store.selectedTargetBranch.isEmpty ? "main" : store.selectedTargetBranch
        let disabledHint = deliveryDisabledReason

        return FleetCard {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        Text("Deliver")
                            .font(FleetTheme.Typography.sectionTitle)
                        Text("Commit verified changes to \(targetBranch) or push them to your remote repository.")
                            .font(FleetTheme.Typography.meta)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button("Review Changes") {
                        store.inspectPreCommitSafety()
                        syncSuggestedCommitMessageIfNeeded(force: true)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel("Review Changes")
                    .accessibilityHint("Checks changed files for secrets and suggests a commit message")
                }

                Divider()

                if let inspection = store.lastPreCommitInspection {
                    HStack(spacing: FleetTheme.Spacing.s) {
                        StatusBadge(
                            inspection.safeToCommit ? "Pre-commit check passed" : "Needs review",
                            status: inspection.potentialSecretsDetected.isEmpty
                                ? (inspection.safeToCommit ? .ok : .neutral)
                                : .failure
                        )
                        Text(inspection.summary)
                            .font(FleetTheme.Typography.content)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }

                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    Text("Commit message")
                        .font(FleetTheme.Typography.cardTitle)

                    TextField(
                        "Describe the changes you are delivering…",
                        text: Binding(
                            get: {
                                if hasEditedCommitMessage || !commitMessage.isEmpty {
                                    return commitMessage
                                }
                                return store.lastPreCommitInspection?.suggestedCommitMessage ?? ""
                            },
                            set: { newValue in
                                hasEditedCommitMessage = true
                                commitMessage = newValue
                            }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(FleetTheme.Typography.content)
                    .accessibilityLabel("Commit message")
                    .accessibilityHint("Enter a summary describing the changes you are committing")
                }

                if let reason = deliveryDisabledReason {
                    Label(reason, systemImage: store.safetyMode == .rehearse ? "theatermasks.fill" : "info.circle")
                        .font(FleetTheme.Typography.content)
                        .foregroundStyle(
                            effectiveVerdict == .blocked
                                ? FleetTheme.Status.failure.color
                                : (store.safetyMode == .rehearse ? FleetTheme.Status.simulated.color : .secondary)
                        )
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Delivery unavailable: \(reason)")
                }

                if let actionMessage = store.lastGitActionMessage?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !actionMessage.isEmpty {
                    Text(actionMessage)
                        .font(FleetTheme.Typography.content)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Last delivery result: \(actionMessage)")
                }

                HStack(spacing: FleetTheme.Spacing.m) {
                    Button {
                        let msg = resolvedCommitMessage
                        Task {
                            await store.commitProjectChanges(message: msg, push: false)
                        }
                    } label: {
                        HStack(spacing: FleetTheme.Spacing.xs) {
                            if store.isRunningGitQuickAction {
                                ProgressView()
                                    .controlSize(.small)
                                    .accessibilityHidden(true)
                            }
                            Text("Commit")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canDeliver)
                    .keyboardShortcut(.return, modifiers: canDeliver ? [.command] : [])
                    .accessibilityLabel(
                        canDeliver
                            ? "Commit project changes"
                            : "Commit project changes (unavailable)"
                    )
                    .accessibilityHint(disabledHint ?? "Commits your working copy changes to \(targetBranch)")

                    Button {
                        let msg = resolvedCommitMessage
                        Task {
                            await store.commitProjectChanges(message: msg, push: true)
                        }
                    } label: {
                        Text("Commit & Push")
                    }
                    .buttonStyle(.bordered)
                    .disabled(!canDeliver)
                    .accessibilityLabel(
                        canDeliver
                            ? "Commit and push project changes"
                            : "Commit and push project changes (unavailable)"
                    )
                    .accessibilityHint(disabledHint ?? "Commits your changes and pushes \(targetBranch) to the remote repository")
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: - Evidence Section

    private var evidenceSection: some View {
        let evidenceItems = store.shipReadinessEvidence

        return FleetCard {
            DisclosureGroup("Evidence", isExpanded: $isEvidenceExpanded) {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    if evidenceItems.isEmpty {
                        Text("No verification evidence has been recorded for \(store.activeProjectName) yet. Run a readiness check to collect evidence.")
                            .font(FleetTheme.Typography.content)
                            .foregroundStyle(.secondary)
                            .padding(.top, FleetTheme.Spacing.xs)
                    } else {
                        ForEach(Array(evidenceItems.enumerated()), id: \.offset) { _, line in
                            HStack(alignment: .firstTextBaseline, spacing: FleetTheme.Spacing.s) {
                                Image(systemName: "doc.text.magnifyingglass")
                                    .font(FleetTheme.Typography.meta)
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                                Text(line)
                                    .font(FleetTheme.Typography.content)
                                    .foregroundStyle(.primary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
                .padding(.top, FleetTheme.Spacing.s)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(FleetTheme.Typography.cardTitle)
            .accessibilityLabel("Evidence")
            .accessibilityHint("Expands or collapses detailed verification logs and commit evidence")
        }
    }

    // MARK: - Helpers

    private func runReadinessCheck() {
        store.inspectPreCommitSafety()
        syncSuggestedCommitMessageIfNeeded(force: true)
        store.qualityAssessmentDepth = .full
        store.runOutcomeDrivenQualityExecution(forceFresh: true)
    }

    private func loadSavedOutcomeSnapshotIfNeeded() {
        let path = store.projectFolderPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty, store.outcomeQualitySnapshot == nil else { return }
        Task {
            if let saved = await store.controlPlane.outcomeQualityEngine.latestSnapshot(forProjectPath: path) {
                await MainActor.run {
                    if store.projectFolderPath.trimmingCharacters(in: .whitespacesAndNewlines) == path,
                       store.outcomeQualitySnapshot == nil {
                        store.outcomeQualitySnapshot = saved
                    }
                }
            }
        }
    }

    private func syncSuggestedCommitMessageIfNeeded(force: Bool = false) {
        guard force || !hasEditedCommitMessage || commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        if let suggested = store.lastPreCommitInspection?.suggestedCommitMessage
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !suggested.isEmpty {
            commitMessage = suggested
        }
    }

    private func openFixMission(for check: ShipReadinessReport.Check) {
        store.newMissionDraftGoal = "Resolve \(check.title.lowercased()) in \(store.activeProjectName): \(check.detail)"
        store.showNewMissionSheet = true
    }

    private func themeStatus(for verdict: ShipReadinessReport.Verdict) -> FleetTheme.Status {
        switch verdict {
        case .ready: .ok
        case .readyWithRisks: .warning
        case .blocked: .failure
        case .unknown: .neutral
        }
    }

    private func verdictWord(for verdict: ShipReadinessReport.Verdict) -> String {
        switch verdict {
        case .ready: "Ready"
        case .readyWithRisks: "Ready with Risks"
        case .blocked: "Blocked"
        case .unknown: "Not Checked"
        }
    }

    private func themeStatus(for checkStatus: ShipReadinessReport.Check.Status) -> FleetTheme.Status {
        switch checkStatus {
        case .pass: .ok
        case .warn: .warning
        case .fail: .failure
        case .notRun: .neutral
        }
    }

    private func statusLabel(for checkStatus: ShipReadinessReport.Check.Status) -> String {
        switch checkStatus {
        case .pass: "Pass"
        case .warn: "Risk"
        case .fail: "Fail"
        case .notRun: "Not run"
        }
    }
}
