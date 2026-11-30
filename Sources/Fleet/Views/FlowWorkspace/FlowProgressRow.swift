import FleetCore
import SwiftUI

// MARK: - Stage bar

/// Prompt → Break down → Review → Run → Assemble → Result. Shows where execution is, never whether it succeeded:
/// passed stages get a neutral check, and validation/objective/acceptance live in `RunStatusStrip`.
struct StageBar: View {
    enum Stage: Int, CaseIterable {
        case prompt, plan, review, run, assemble, result
        var label: String {
            switch self {
            case .prompt: "Prompt"
            case .plan: "Break down"
            case .review: "Review"
            case .run: "Run in parallel"
            case .assemble: "Assemble"
            case .result: "Result"
            }
        }
    }

    var stage: Stage
    var isRunning: Bool = false
    var elapsedSeconds: Double = 0
    /// Compact: icons for every stage, a label for the current one only.
    var compact: Bool = false

    var body: some View {
        HStack(spacing: FleetTheme.Spacing.xs) {
            ForEach(Stage.allCases, id: \.self) { s in
                let passed = s.rawValue < stage.rawValue || (s == .result && stage == .result && !isRunning)
                let current = s == stage
                HStack(spacing: FleetTheme.Spacing.xs) {
                    if current && isRunning && !passed {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: passed ? "checkmark.circle" : (current ? "smallcircle.filled.circle" : "circle"))
                            .foregroundStyle(current ? FleetTheme.Status.running.color : .secondary)
                    }
                    if !compact || current {
                        Text(s.label)
                            .workspaceFont(current ? .bodyEmphasis : .secondary)
                            .foregroundStyle(current ? .primary : .secondary)
                            .lineLimit(1)
                    }
                }
                .help("\(s.label): \(passed ? "passed" : (current ? "current stage" : "not reached"))")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(s.label), \(passed ? "passed" : (current ? "current stage" : "not reached"))")
                if s != .result {
                    Rectangle()
                        .fill(FleetTheme.Surface.border)
                        .frame(width: compact ? 8 : 18, height: 1)
                        .accessibilityHidden(true)
                }
            }
            if elapsedSeconds > 0 {
                Label(String(format: "%.1fs", elapsedSeconds), systemImage: "timer")
                    .workspaceFont(.numeric)
                    .foregroundStyle(.secondary)
                    .padding(.leading, FleetTheme.Spacing.s)
                    .help(isRunning ? "Elapsed time" : "Run duration")
                    .accessibilityLabel("Elapsed \(String(format: "%.1f", elapsedSeconds)) seconds")
            }
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Run stages")
    }
}

// MARK: - Progress row

/// One row: execution stage pipeline, canonical run status and the objective-loop summary toggle.
/// Degrades to compact stage icons and a compact status strip instead of wrapping onto a second row.
struct FlowProgressRow<Trailing: View>: View {
    var stage: StageBar.Stage?
    var isRunning: Bool
    var elapsedSeconds: Double
    var summary: RunStatusSummary
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(compactStages: false, compactStrip: false)
            row(compactStages: true, compactStrip: false)
            row(compactStages: true, compactStrip: true)
        }
        .padding(.horizontal, FleetTheme.Spacing.m)
        .frame(height: FleetTheme.Metrics.statusStripHeight + FleetTheme.Spacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FleetTheme.Surface.panel)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func row(compactStages: Bool, compactStrip: Bool) -> some View {
        HStack(spacing: FleetTheme.Spacing.m) {
            if let stage {
                StageBar(stage: stage, isRunning: isRunning, elapsedSeconds: elapsedSeconds, compact: compactStages)
                Divider().frame(height: 14)
            }
            RunStatusStrip(summary: summary, compact: compactStrip)
                .layoutPriority(1)
            Spacer(minLength: FleetTheme.Spacing.s)
            trailing()
        }
    }
}
