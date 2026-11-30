import AppKit
import FleetCore
import SwiftUI

/// Vertical CI-style quality assessment pipeline showing live stage progress,
/// evidence lists, and monospaced log tails.
///
/// Follows the honest-measurement principle: every status is rendered with both
/// icon and text (never color alone), and unmeasured or skipped stages are
/// explicitly labelled.
@MainActor
struct QualityPipelineView: View {
    var run: QualityPipelineRun
    var onCancel: (() -> Void)?
    var onOpenReport: (() -> Void)?
    var onRevealReport: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expandedStages: Set<QualityPipelineStageID> = []
    @State private var manuallyCollapsedStages: Set<QualityPipelineStageID> = []

    init(
        run: QualityPipelineRun,
        onCancel: (() -> Void)? = nil,
        onOpenReport: (() -> Void)? = nil,
        onRevealReport: (() -> Void)? = nil
    ) {
        self.run = run
        self.onCancel = onCancel
        self.onOpenReport = onOpenReport
        self.onRevealReport = onRevealReport
    }

    var body: some View {
        TimelineView(.periodic(from: run.startedAt, by: 0.5)) { context in
            let now = context.date
            VStack(alignment: .leading, spacing: 14) {
                headerSection(now: now)
                Divider()
                pipelineStagesSection(now: now)
                if run.isFinished, run.reportPath != nil {
                    Divider()
                    footerSection
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(.separator.opacity(0.5))
            )
        }
        .onAppear {
            syncAutoExpandedStages()
        }
        .onChange(of: run.stages) { _, _ in
            syncAutoExpandedStages()
        }
    }

    // MARK: - Header

    private func headerSection(now: Date) -> some View {
        let elapsed = formattedDuration(runElapsedSeconds(now: now))
        let depthTitle = depthLabel(for: run.depth)
        let depthIcon = run.depth == .full ? "checkmark.shield" : "bolt"

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(run.projectName.isEmpty ? "Project" : run.projectName)
                            .font(.headline)
                            .foregroundStyle(.primary)

                        Label(depthTitle, systemImage: depthIcon)
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .foregroundStyle(.primary)
                            .background(Color.secondary.opacity(0.14), in: Capsule())
                            .accessibilityLabel("Assessment depth: \(depthTitle)")

                        overallRunStatusBadge
                    }

                    HStack(spacing: 8) {
                        Text("\(run.completedCount) of \(run.stages.count) stages")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()

                        if !run.commitSHA.isEmpty {
                            Text("·")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                            Text(String(run.commitSHA.prefix(12)))
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer(minLength: 12)

                HStack(spacing: 10) {
                    Label(elapsed, systemImage: "clock")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Elapsed time \(elapsed)")

                    if !run.isFinished {
                        Button(role: .cancel) {
                            onCancel?()
                        } label: {
                            Label("Cancel", systemImage: "xmark.circle")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(onCancel == nil)
                        .accessibilityLabel("Cancel quality assessment")
                    }
                }
            }

            ProgressView(value: run.progressFraction)
                .tint(overallProgressTint)
                .accessibilityLabel("Overall pipeline progress")
                .accessibilityValue("\(Int((run.progressFraction * 100).rounded())) percent")
        }
        .accessibilityElement(children: .contain)
    }

    private var overallRunStatusBadge: some View {
        let info = overallRunStatusInfo
        return Label(info.text, systemImage: info.icon)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(info.color)
            .background(info.color.opacity(0.14), in: Capsule())
            .accessibilityLabel("Pipeline status: \(info.text)")
    }

    private var overallRunStatusInfo: (text: String, icon: String, color: Color) {
        if !run.isFinished {
            return ("Running", "arrow.triangle.2.circlepath", .secondary)
        }
        if run.stages.contains(where: { $0.status == .failed }) {
            return ("Failed", "xmark.circle.fill", .red)
        }
        if run.stages.contains(where: { $0.status == .warning }) {
            return ("Completed with warnings", "exclamationmark.triangle.fill", .orange)
        }
        if run.stages.contains(where: { $0.status == .passed }) {
            return ("Completed", "checkmark.circle.fill", .green)
        }
        return ("Not measured", "circle.dashed", .secondary)
    }

    private var overallProgressTint: Color {
        if run.stages.contains(where: { $0.status == .failed }) {
            return .red
        }
        if run.stages.contains(where: { $0.status == .warning }) {
            return .orange
        }
        if run.isFinished && run.stages.contains(where: { $0.status == .passed }) {
            return .green
        }
        return .accentColor
    }

    // MARK: - Pipeline Stages

    private func pipelineStagesSection(now: Date) -> some View {
        let stages = run.stages
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(stages.enumerated()), id: \.element.id) { index, stage in
                let isLast = index == stages.count - 1
                stageRow(stage: stage, isLast: isLast, now: now)
            }
        }
    }

    private func stageRow(stage: QualityPipelineStage, isLast: Bool, now: Date) -> some View {
        let durationText = stageDurationSeconds(stage, now: now).map(formattedDuration)

        return HStack(alignment: .top, spacing: 12) {
            // Left vertical CI pipeline track: status node + connector line
            VStack(spacing: 0) {
                stageStatusIcon(for: stage.status)
                    .frame(width: 22, height: 22)

                if !isLast {
                    Rectangle()
                        .fill(connectorColor(for: stage.status))
                        .frame(width: 2)
                        .frame(minHeight: 24, maxHeight: .infinity)
                        .padding(.vertical, 2)
                }
            }
            .accessibilityHidden(true)

            // Right stage content & disclosure
            VStack(alignment: .leading, spacing: 6) {
                DisclosureGroup(isExpanded: expansionBinding(for: stage)) {
                    stageDisclosureContent(for: stage)
                        .padding(.top, 6)
                } label: {
                    stageHeaderLabel(stage: stage, durationText: durationText)
                }
            }
            .padding(.bottom, isLast ? 0 : 12)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(stageAccessibilityLabel(for: stage))
    }

    private func stageHeaderLabel(stage: QualityPipelineStage, durationText: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: stage.id.systemImage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)

                Text(stage.id.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.primary)

                stageStatusBadge(for: stage.status)

                Spacer(minLength: 8)

                if !stage.evidence.isEmpty {
                    Text("\(stage.evidence.count) evidence")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if let durationText {
                    Text(durationText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Duration \(durationText)")
                }
            }

            if !stage.detail.isEmpty {
                Text(stage.detail)
                    .font(.caption)
                    .foregroundStyle(stage.status == .failed ? .red : .secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if stage.status == .notMeasured {
                Text("Not measured")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(stageAccessibilityLabel(for: stage))
    }

    @ViewBuilder
    private func stageStatusIcon(for status: QualityPipelineStageStatus) -> some View {
        switch status {
        case .pending:
            Image(systemName: "circle")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(.secondary)
        case .running:
            if reduceMotion {
                Image(systemName: "circle.dotted")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
                    .controlSize(.small)
            }
        case .passed:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.green)
        case .warning:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.orange)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.red)
        case .skipped:
            Image(systemName: "minus.circle")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(.secondary)
        case .notMeasured:
            Image(systemName: "circle.dashed")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(.secondary)
        }
    }

    private func stageStatusBadge(for status: QualityPipelineStageStatus) -> some View {
        let label = statusDisplayLabel(for: status)
        let icon = statusSymbolName(for: status)
        let color = statusColor(for: status)

        return HStack(spacing: 4) {
            Image(systemName: icon)
                .imageScale(.small)
                .accessibilityHidden(true)
            Text(label)
        }
        .font(.caption2.weight(.medium))
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .foregroundStyle(color)
        .background(color.opacity(0.14), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    // MARK: - Stage Disclosure Content (Evidence + Monospaced Log Tail)

    private func stageDisclosureContent(for stage: QualityPipelineStage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !stage.evidence.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Evidence")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ForEach(Array(stage.evidence.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Image(systemName: "checkmark.seal")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                            Text(item)
                                .font(.caption.monospaced())
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(.separator.opacity(0.35))
                )
            }

            if !stage.logTail.isEmpty {
                stageLogTailView(for: stage)
            }

            if stage.evidence.isEmpty && stage.logTail.isEmpty {
                Text(stage.detail.isEmpty ? "No evidence or log output recorded for this stage." : stage.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 2)
            }
        }
    }

    private func stageLogTailView(for stage: QualityPipelineStage) -> some View {
        let bottomAnchorID = "log-bottom-\(stage.id.rawValue)"
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Log Output")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(stage.logTail.count) line\(stage.logTail.count == 1 ? "" : "s")")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(stage.logTail.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.caption.monospaced())
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                        Color.clear
                            .frame(height: 1)
                            .id(bottomAnchorID)
                    }
                    .padding(8)
                }
                .frame(maxHeight: 170)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(.separator.opacity(0.35))
                )
                .onAppear {
                    scrollLogToBottom(proxy: proxy, anchorID: bottomAnchorID)
                }
                .onChange(of: stage.logTail) { _, _ in
                    scrollLogToBottom(proxy: proxy, anchorID: bottomAnchorID)
                }
            }
        }
    }

    private func scrollLogToBottom(proxy: ScrollViewProxy, anchorID: String) {
        if reduceMotion {
            proxy.scrollTo(anchorID, anchor: .bottom)
        } else {
            withAnimation(.easeOut(duration: 0.15)) {
                proxy.scrollTo(anchorID, anchor: .bottom)
            }
        }
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack(spacing: 10) {
            if let reportPath = run.reportPath {
                Label(URL(fileURLWithPath: reportPath).lastPathComponent, systemImage: "doc.richtext")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                if let onRevealReport {
                    onRevealReport()
                } else if let reportPath = run.reportPath {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: reportPath)])
                }
            } label: {
                Label("Reveal in Finder", systemImage: "folder")
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Reveal in Finder")
            .accessibilityHint("Selects the generated quality report in Finder")

            Button {
                if let onOpenReport {
                    onOpenReport()
                } else if let reportPath = run.reportPath {
                    NSWorkspace.shared.open(URL(fileURLWithPath: reportPath))
                }
            } label: {
                Label("Open Web Report", systemImage: "safari")
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel("Open Web Report")
            .accessibilityHint("Opens the generated HTML quality report in your browser")
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: - Auto-Expansion & State Helpers

    private func isAutoExpandCandidate(_ stage: QualityPipelineStage) -> Bool {
        (stage.id == .build || stage.id == .tests) && stage.status == .running
    }

    private func isStageExpanded(_ stage: QualityPipelineStage) -> Bool {
        if expandedStages.contains(stage.id) {
            return true
        }
        if isAutoExpandCandidate(stage) {
            return !manuallyCollapsedStages.contains(stage.id)
        }
        return false
    }

    private func expansionBinding(for stage: QualityPipelineStage) -> Binding<Bool> {
        Binding(
            get: { isStageExpanded(stage) },
            set: { isExpanded in
                let update = {
                    if isExpanded {
                        expandedStages.insert(stage.id)
                        manuallyCollapsedStages.remove(stage.id)
                    } else {
                        expandedStages.remove(stage.id)
                        manuallyCollapsedStages.insert(stage.id)
                    }
                }
                if reduceMotion {
                    update()
                } else {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        update()
                    }
                }
            }
        )
    }

    private func syncAutoExpandedStages() {
        for stage in run.stages where isAutoExpandCandidate(stage) {
            if !manuallyCollapsedStages.contains(stage.id) {
                expandedStages.insert(stage.id)
            }
        }
    }

    // MARK: - Formatting & Semantics

    private func depthLabel(for depth: QualityAssessmentDepth) -> String {
        switch depth {
        case .quick: "Quick"
        case .full: "Full"
        }
    }

    private func statusDisplayLabel(for status: QualityPipelineStageStatus) -> String {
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

    private func statusAccessibilityWord(for status: QualityPipelineStageStatus) -> String {
        switch status {
        case .pending: "pending"
        case .running: "running"
        case .passed: "passed"
        case .warning: "warning"
        case .failed: "failed"
        case .skipped: "skipped"
        case .notMeasured: "not measured"
        }
    }

    private func statusSymbolName(for status: QualityPipelineStageStatus) -> String {
        switch status {
        case .pending: "circle"
        case .running: "circle.dotted"
        case .passed: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .failed: "xmark.circle.fill"
        case .skipped: "minus.circle"
        case .notMeasured: "circle.dashed"
        }
    }

    private func statusColor(for status: QualityPipelineStageStatus) -> Color {
        switch status {
        case .pending: .secondary
        case .running: .secondary
        case .passed: .green
        case .warning: .orange
        case .failed: .red
        case .skipped: .secondary
        case .notMeasured: .secondary
        }
    }

    private func connectorColor(for status: QualityPipelineStageStatus) -> Color {
        switch status {
        case .passed: .green.opacity(0.65)
        case .warning: .orange.opacity(0.65)
        case .failed: .red.opacity(0.65)
        case .running: .secondary.opacity(0.55)
        case .pending, .skipped, .notMeasured: .secondary.opacity(0.28)
        }
    }

    private func stageAccessibilityLabel(for stage: QualityPipelineStage) -> String {
        let statusText = statusAccessibilityWord(for: stage.status)
        let trimmedDetail = stage.detail.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedDetail.isEmpty {
            return "\(stage.id.title), \(statusText)"
        }
        return "\(stage.id.title), \(statusText), \(trimmedDetail)"
    }

    private func runElapsedSeconds(now: Date) -> TimeInterval {
        let end = run.finishedAt ?? now
        return max(0, end.timeIntervalSince(run.startedAt))
    }

    private func stageDurationSeconds(_ stage: QualityPipelineStage, now: Date) -> TimeInterval? {
        guard let startedAt = stage.startedAt else { return nil }
        let end = stage.finishedAt ?? (stage.status == .running ? now : startedAt)
        return max(0, end.timeIntervalSince(startedAt))
    }

    private func formattedDuration(_ seconds: TimeInterval) -> String {
        let clamped = max(0, seconds)
        if clamped < 10 {
            return String(format: "%.1fs", clamped)
        }
        let totalSeconds = Int(clamped.rounded())
        if totalSeconds < 60 {
            return "\(totalSeconds)s"
        }
        let minutes = totalSeconds / 60
        let remSeconds = totalSeconds % 60
        if minutes < 60 {
            return "\(minutes)m \(remSeconds)s"
        }
        let hours = minutes / 60
        let remMinutes = minutes % 60
        return "\(hours)h \(remMinutes)m"
    }
}
