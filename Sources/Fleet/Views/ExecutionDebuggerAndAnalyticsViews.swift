import AppKit
import FleetCore
import SwiftUI

struct ExecutionDebuggerSheetView: View {
    @Environment(FleetStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let report: ExecutionDiagnosticReport

    @State private var selectedSection: DebuggerSection = .overview
    @State private var showUploadPreview = false
    @State private var statusBanner: String?

    enum DebuggerSection: String, CaseIterable, Identifiable {
        case overview = "Report"
        case contextCompare = "Expected vs Actual"
        case timeline = "Timeline"
        case workers = "Workers"
        case evidence = "Evidence"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            rootCauseBanner
            actionToolbar
            if let statusBanner {
                Text(statusBanner)
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            }
            Picker("Section", selection: $selectedSection) {
                ForEach(DebuggerSection.allCases) { s in Text(s.rawValue).tag(s) }
            }
            .pickerStyle(.segmented)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    switch selectedSection {
                    case .overview:
                        overviewSections
                    case .contextCompare:
                        expectedVsActualSection
                    case .timeline:
                        timelineSection
                    case .workers:
                        workersSection
                    case .evidence:
                        evidenceSection
                    }
                    if showUploadPreview {
                        uploadPreviewSection
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(18)
        .frame(minWidth: 820, minHeight: 620)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Execution Debugger · \(report.reportID) · \(report.versionIdentity.versionIdentifier)")
                    .workspaceFont(.headline)
                Text("Trigger: \(report.trigger.rawValue) · State: \(report.unifiedState.rawValue) · Meta: \(report.versionIdentity.metaHarnessAuthority) · Harness: \(report.versionIdentity.agentHarnessRuntime)")
                    .workspaceFont(.metadata)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Close") { dismiss() }
        }
    }

    private var rootCauseBanner: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: report.projectContext.isContextValid ? "exclamationmark.triangle.fill" : "xmark.shield.fill")
                    .foregroundStyle(report.projectContext.isContextValid ? .orange : .red)
                Text("Failing Component: \(report.failureAnalysis.failingComponent) · \(report.stampedCrashCode)")
                    .workspaceFont(.bodyEmphasis)
                    .textSelection(.enabled)
                Spacer()
                StatusBadge(report.unifiedState.rawValue, status: report.unifiedState == .completed ? .ok : .failure)
            }
            Text(report.failureAnalysis.probableCauseHypothesis)
                .workspaceFont(.secondary)
                .textSelection(.enabled)
            Text("Remediation: \(report.failureAnalysis.remediationGuidance)")
                .workspaceFont(.metadata)
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    private var actionToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button("View Report") { selectedSection = .overview }
                Button("Copy JSON") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(report.toJSONString(), forType: .string)
                    statusBanner = "Copied diagnostic JSON to clipboard."
                }
                Button("Copy Markdown Report") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(report.toHumanReadableMarkdown(), forType: .string)
                    statusBanner = "Copied Markdown diagnostic report to clipboard."
                }
                Button("Export Report") { exportReport() }
                Button(showUploadPreview ? "Hide Upload Preview" : "Preview Upload") {
                    showUploadPreview.toggle()
                }
                Button("Upload to Master DB") {
                    store.uploadDiagnosticReport(report, authorizeExplicitly: true)
                    statusBanner = "Queued sanitized diagnostic payload for Master DB delivery."
                }
                Button("Retry Upload") {
                    store.uploadDiagnosticReport(report, authorizeExplicitly: true)
                    statusBanner = "Retrying Master DB upload."
                }
                Button("Recover Context") {
                    store.recoverCurrentExecutionContext()
                    statusBanner = "Triggered context recovery & preflight re-validation."
                }
                Button("Retry Failed Gate") {
                    store.retryFailedGateForCurrentRun()
                    statusBanner = "Retried failed gate using validated upstream context."
                }
                Button("Resume Run") {
                    store.resumeCurrentRun()
                    statusBanner = "Requested resume from last valid checkpoint."
                }
                Button("Reset Run", role: .destructive) {
                    store.showResetConfirmationDialog = true
                    dismiss()
                }
                Button("Restart Run", role: .destructive) {
                    Task {
                        await store.restartCurrentRun()
                        statusBanner = "Clean restart prepared at loop 1 using original prompt."
                    }
                }
                if store.latestResetDiagnosticReport != nil {
                    Button("Copy Reset Report") {
                        store.copyLatestResetDiagnosticReport()
                        statusBanner = "Copied Reset Diagnostic Report to clipboard."
                    }
                }
                Button("Open Execution Timeline") { selectedSection = .timeline }
                Button("Compare Expected and Actual Context") { selectedSection = .contextCompare }
                Button("View Affected Workers") { selectedSection = .workers }
                Button("View Verification Evidence") { selectedSection = .evidence }
            }
            .controlSize(.small)
        }
    }

    @ViewBuilder private var overviewSections: some View {
        DisclosureGroup("Application Environment", isExpanded: .constant(true)) {
            VStack(alignment: .leading, spacing: 3) {
                mono("Fleet \(report.applicationEnvironment.fleetVersion) (\(report.applicationEnvironment.buildNumber)) · \(report.applicationEnvironment.architecture)")
                mono("OS: \(report.applicationEnvironment.operatingSystem) · Session: \(report.applicationEnvironment.applicationSessionID)")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        DisclosureGroup("Failure Analysis", isExpanded: .constant(true)) {
            VStack(alignment: .leading, spacing: 3) {
                mono("Code: \(report.failureAnalysis.errorCode) · Category: \(report.failureAnalysis.errorCategory) · Severity: \(report.failureAnalysis.severity)")
                mono("Invariant: \(report.failureAnalysis.failedInvariant)")
                mono("Recovery: \(report.failureAnalysis.recoveryAction) → \(report.failureAnalysis.recoveryOutcome)")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        DisclosureGroup("User Interaction Context") {
            VStack(alignment: .leading, spacing: 3) {
                mono("Active Screen: \(report.userInteractionContext.activeScreen)")
                mono("Feature Usage: \(report.userInteractionContext.relevantFeatureUsage.joined(separator: ", "))")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var expectedVsActualSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Project Context Comparison").workspaceFont(.bodyEmphasis)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    Text("Field").foregroundStyle(.secondary)
                    Text("Expected").foregroundStyle(.secondary)
                    Text("Actual").foregroundStyle(.secondary)
                }
                GridRow {
                    Text("Project Name")
                    mono(report.projectContext.expectedProjectName)
                    mono(report.projectContext.actualProjectName)
                }
                GridRow {
                    Text("Project UUID")
                    mono(report.projectContext.expectedProjectUUID)
                    mono(report.projectContext.actualProjectUUID)
                }
                GridRow {
                    Text("Repository Path")
                    mono(report.projectContext.expectedRepositoryPath)
                    mono(report.projectContext.actualRepositoryPath)
                }
                GridRow {
                    Text("Context Hash")
                    mono(String(report.projectContext.expectedContextHash.prefix(16)))
                    mono(String(report.projectContext.actualContextHash.prefix(16)))
                }
            }
            .workspaceFont(.secondary)
            if !report.projectContext.contextPropagationFailures.isEmpty {
                Text("Propagation Failures").workspaceFont(.bodyEmphasis)
                ForEach(report.projectContext.contextPropagationFailures, id: \.self) { f in
                    mono("• \(f)").foregroundStyle(.red)
                }
            }
        }
    }

    private var timelineSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            mono("Execution: \(report.executionTimeline.executionID) · Loop #\(report.executionTimeline.loopNumber) · Attempt #\(report.executionTimeline.attemptNumber)")
            mono("Started: \(report.executionTimeline.startedAtUTC) · Duration: \(String(format: "%.2fs", report.executionTimeline.durationSeconds))")
            ForEach(report.executionTimeline.stageTransitions) { ev in
                HStack {
                    mono(ev.localTimestampWithTimezone)
                    Text(ev.stage).workspaceFont(.monoSmall)
                    Text(ev.event).workspaceFont(.secondary)
                    Text(ev.detail).workspaceFont(.secondary).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            if !report.executionTimeline.recoveryEvents.isEmpty {
                Text("Recovery Events").workspaceFont(.bodyEmphasis)
                ForEach(report.executionTimeline.recoveryEvents, id: \.self) { r in mono("• \(r)") }
            }
        }
    }

    private var workersSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            mono("Total Tokens: \(report.modelAndResourceDiagnostics.totalTokens) · Retries: \(report.modelAndResourceDiagnostics.totalRetries) · Fallbacks: \(report.modelAndResourceDiagnostics.fallbackCount)")
            if report.modelAndResourceDiagnostics.workers.isEmpty {
                Text("No worker dispatches recorded (blocked before dispatch).").workspaceFont(.secondary).foregroundStyle(.secondary)
            } else {
                ForEach(report.modelAndResourceDiagnostics.workers) { w in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(w.stageID): \(w.model) @ \(w.workerID) [\(w.capabilityClass)]")
                            .workspaceFont(.bodyEmphasis)
                        mono("Routing: \(w.routingDecision) (\(w.routingRationale)) · \(Int(w.latencyMs))ms · \(w.tokensUsed) tok · attempt \(w.attempt)")
                    }
                    .padding(6)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
    }

    private var evidenceSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            mono("Finding Count: Synthesized \(report.evidenceIntegrity.expectedFindingCount) vs Verified \(report.evidenceIntegrity.actualFindingCount)")
            mono("Inspected Files (\(report.evidenceIntegrity.evidenceFingerprints.count)): \(report.evidenceIntegrity.evidenceFingerprints.prefix(12).joined(separator: ", "))")
            if !report.evidenceIntegrity.repositoryMismatches.isEmpty {
                Text("Repository Mismatches: \(report.evidenceIntegrity.repositoryMismatches.joined(separator: ", "))")
                    .foregroundStyle(.red)
            }
            if !report.evidenceIntegrity.verificationContradictions.isEmpty {
                Text("Contradictions: \(report.evidenceIntegrity.verificationContradictions.joined(separator: "; "))")
                    .foregroundStyle(.orange)
            }
        }
    }

    private var uploadPreviewSection: some View {
        let sanitized = report.toSanitizedUploadPayload(installationPseudonymID: "preview-install")
        let enc = JSONEncoder()
        let _ = { enc.outputFormatting = [.prettyPrinted, .sortedKeys] }()
        let json = (try? enc.encode(sanitized)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return DisclosureGroup("Sanitized Master DB Upload Preview (Redacted)", isExpanded: .constant(true)) {
            Text(json)
                .workspaceFont(.monoSmall)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    private func exportReport() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(report.reportID).json"
        if panel.runModal() == .OK, let url = panel.url {
            try? report.toJSONString().write(to: url, atomically: true, encoding: .utf8)
            statusBanner = "Exported diagnostic report to \(url.lastPathComponent)."
        }
    }

    private func mono(_ text: String) -> some View {
        Text(text).workspaceFont(.monoSmall).textSelection(.enabled)
    }
}

struct DeveloperAnalyticsDashboardView: View {
    @Environment(FleetStore.self) private var store
    @State private var records: [MasterTelemetryRecord] = []
    @State private var filterVersion: String = ""
    @State private var filterFeature: String = ""
    @State private var filterError: String = ""

    var body: some View {
        let filter = DeveloperAnalyticsFilter(
            applicationVersion: filterVersion.isEmpty ? nil : filterVersion,
            featureID: filterFeature.isEmpty ? nil : filterFeature,
            errorCategory: filterError.isEmpty ? nil : filterError
        )
        let summary = DeveloperAnalyticsDashboardEngine.summarize(records: records, filter: filter)
        let signals = ProductLearningSignalGenerator.generate(from: records)

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Developer Execution Analytics & Product Learning Signals", systemImage: "chart.bar.doc.horizontal")
                    .font(.headline)
                Spacer()
                Button("Refresh") { Task { await reload() } }
                    .controlSize(.small)
            }

            HStack(spacing: 8) {
                TextField("App version", text: $filterVersion).textFieldStyle(.roundedBorder).frame(width: 120)
                TextField("Feature ID", text: $filterFeature).textFieldStyle(.roundedBorder).frame(width: 140)
                TextField("Error category", text: $filterError).textFieldStyle(.roundedBorder).frame(width: 150)
            }

            if let notice = summary.insufficientDataNotice {
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 8)], spacing: 8) {
                    metricCard("Matching Events", "\(summary.totalMatchingRecords)")
                    metricCard("Top Failing Feature", summary.failingFeatures.first.map { "\($0.name) (\($0.count))" } ?? "None")
                    metricCard("Context Issues", "\(summary.contextSwitchingIssueProjects.reduce(0) { $0 + $1.count })")
                    metricCard("Top Defect", summary.topPrioritizedDefects.first ?? "None")
                }
            }

            if !signals.isEmpty {
                Text("Closed-Loop Product Learning Signals (\(signals.count))")
                    .font(.subheadline.weight(.semibold))
                ForEach(signals.prefix(6)) { sig in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(sig.title).font(.caption.weight(.semibold))
                            Spacer()
                            Text("n=\(sig.sampleSize) · \(Int(sig.confidence * 100))% conf")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Text("Action (advisory): \(sig.proposedCorrectiveAction)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(6)
                    .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
        .task { await reload() }
    }

    private func metricCard(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.semibold)).lineLimit(1)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 6))
    }

    private func reload() async {
        let pending = await store.controlPlane.masterTelemetryEngine.pendingRecords()
        let uploaded = await store.controlPlane.masterTelemetryEngine.allUploadedRecords()
        records = pending + uploaded
    }
}
