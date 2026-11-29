import FleetCore
import SwiftUI

/// Concise, canonical status strip: Execution · Validation · Objective · Acceptance · Release.
/// Each indicator shows icon + text (never color alone). Technical details expand on demand.
struct RunStatusStrip: View {
    var summary: RunStatusSummary
    var compact: Bool = false
    @State private var showDetails = false

    var body: some View {
        HStack(spacing: FleetTheme.Spacing.s) {
            indicator("Execution", summary.executionLabel,
                      tone: summary.isExecuting ? .active : (summary.stagesFailed > 0 ? .failure : .neutral))
            indicator("Validation", summary.validation.rawValue, tone: RunStatusSummary.tone(summary.validation))
            indicator("Objective", summary.objective.rawValue, tone: RunStatusSummary.tone(summary.objective))
            if !compact {
                indicator("Acceptance", summary.acceptance.rawValue, tone: RunStatusSummary.tone(summary.acceptance))
                indicator("Release", summary.release.rawValue, tone: RunStatusSummary.tone(summary.release))
            }
            if let reason = summary.blockingReason {
                Button { showDetails.toggle() } label: {
                    Label(reason, systemImage: "exclamationmark.triangle.fill")
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .workspaceFont(.secondary)
                        .foregroundStyle(FleetTheme.Status.failure.color)
                }
                .buttonStyle(.plain)
                .help(reason + (summary.technicalDetails.isEmpty ? "" : " — click for details"))
                .popover(isPresented: $showDetails, arrowEdge: .bottom) { details }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Run status")
    }

    private func indicator(_ name: String, _ value: String, tone: RunStatusSummary.Tone) -> some View {
        let status = tone.themeStatus
        return HStack(spacing: 4) {
            Image(systemName: status.systemImage).foregroundStyle(status.color)
            if !compact { Text(name + ":").foregroundStyle(.secondary) }
            Text(value).foregroundStyle(tone == .neutral ? .secondary : .primary)
        }
        .workspaceFont(.secondary)
        .lineLimit(1)
        .fixedSize()
        .help("\(name): \(value)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): \(value)")
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            Text(summary.blockingReason ?? "Details").workspaceFont(.headline)
            if summary.technicalDetails.isEmpty {
                Text("No further technical details.").workspaceFont(.secondary).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(summary.technicalDetails.enumerated()), id: \.offset) { _, line in
                            Text(line).workspaceFont(.monoSmall).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxHeight: 260)
            }
        }
        .padding(FleetTheme.Spacing.l)
        .frame(width: 420)
    }
}

/// Global critical-conditions strip (quality, security, privacy, release blockers). Renders nothing when clear.
struct CriticalConditionsStrip: View {
    struct Condition: Identifiable, Equatable {
        var id: String
        var text: String
        var status: FleetTheme.Status
        var action: (() -> Void)? = nil
        static func == (a: Condition, b: Condition) -> Bool { a.id == b.id && a.text == b.text && a.status == b.status }
    }
    var conditions: [Condition]

    var body: some View {
        if !conditions.isEmpty {
            HStack(spacing: FleetTheme.Spacing.m) {
                ForEach(conditions) { c in
                    Button { c.action?() } label: {
                        Label(c.text, systemImage: c.status.systemImage)
                            .foregroundStyle(c.status.color)
                            .workspaceFont(.secondary)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .disabled(c.action == nil)
                    .help(c.text)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, FleetTheme.Spacing.m)
            .frame(height: FleetTheme.Metrics.statusStripHeight)
            .background(FleetTheme.Status.failure.color.opacity(0.08))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Critical conditions")
        }
    }
}
