import FleetCore
import SwiftUI

/// Metric tile built with design tokens. Status is always icon + text, never color alone.
struct MetricTile: View {
    var title: String
    var value: String
    var subtitle: String? = nil
    var detail: String? = nil
    var status: FleetTheme.Status = .neutral
    var systemImage: String? = nil
    var statusLabel: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: FleetTheme.Spacing.xs) {
                Image(systemName: systemImage ?? status.systemImage)
                    .workspaceFont(.secondary)
                    .foregroundStyle(status.color)
                    .accessibilityHidden(true)
                Text(title)
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: FleetTheme.Spacing.xs)
                if let statusLabel {
                    StatusBadge(statusLabel, status: status)
                }
            }
            Text(value)
                .workspaceFont(.title)
                .monospacedDigit()
                .foregroundStyle(status == .neutral ? .primary : status.color)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            if let detail, !detail.isEmpty {
                Text(detail)
                    .workspaceFont(.metadata)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(FleetTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.card))
        .overlay(
            RoundedRectangle(cornerRadius: FleetTheme.Radius.card)
                .strokeBorder(.separator.opacity(0.45), lineWidth: FleetTheme.Border.hairline)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        [title, value, statusLabel, subtitle, detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// Consistent card container with optional status badge, trailing controls, and automatic
/// DisclosureGroup collapse on compact/laptop profiles for secondary sections.
struct SectionCard<HeaderTrailing: View, Content: View>: View {
    @Environment(FleetStore.self) private var store

    var title: String
    var subtitle: String? = nil
    var systemImage: String? = nil
    var statusBadge: (text: String, status: FleetTheme.Status)? = nil
    var collapsibleOnCompact: Bool = false
    @ViewBuilder var headerTrailing: () -> HeaderTrailing
    @ViewBuilder var content: () -> Content

    @State private var isExpanded: Bool = true
    @State private var didSyncProfile: Bool = false

    private var shouldUseDisclosure: Bool {
        collapsibleOnCompact && store.workspace.layout.profile <= .laptop
    }

    var body: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            if shouldUseDisclosure {
                DisclosureGroup(isExpanded: $isExpanded) {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
                        if HeaderTrailing.self != EmptyView.self {
                            AdaptiveActionRow {
                                headerTrailing()
                            }
                        }
                        content()
                    }
                    .padding(.top, FleetTheme.Spacing.s)
                } label: {
                    headerLabel
                }
            } else {
                headerRow
                content()
            }
        }
        .padding(FleetTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.card))
        .overlay(
            RoundedRectangle(cornerRadius: FleetTheme.Radius.card)
                .strokeBorder(.separator.opacity(0.45), lineWidth: FleetTheme.Border.hairline)
        )
        .onAppear {
            if !didSyncProfile {
                isExpanded = !shouldUseDisclosure
                didSyncProfile = true
            }
        }
        .onChange(of: store.workspace.layout.profile) { _, next in
            if collapsibleOnCompact {
                isExpanded = next > .laptop
            }
        }
    }

    private var headerRow: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: FleetTheme.Spacing.s) {
                headerLabel
                Spacer(minLength: FleetTheme.Spacing.s)
                if HeaderTrailing.self != EmptyView.self {
                    AdaptiveActionRow {
                        headerTrailing()
                    }
                }
            }
        }
    }

    private var headerLabel: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
            HStack(spacing: FleetTheme.Spacing.s) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .workspaceFont(.headline)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .workspaceFont(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                if let statusBadge {
                    StatusBadge(statusBadge.text, status: statusBadge.status)
                }
            }
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension SectionCard where HeaderTrailing == EmptyView {
    init(
        title: String,
        subtitle: String? = nil,
        systemImage: String? = nil,
        statusBadge: (text: String, status: FleetTheme.Status)? = nil,
        collapsibleOnCompact: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(
            title: title,
            subtitle: subtitle,
            systemImage: systemImage,
            statusBadge: statusBadge,
            collapsibleOnCompact: collapsibleOnCompact,
            headerTrailing: { EmptyView() },
            content: content
        )
    }
}

// MARK: - Canonical RunStatusSummary & Verification Helpers

extension RunStatusSummary {
    /// Derives a canonical `RunStatusSummary` for a fleet operation record.
    /// Execution completion alone never reports objective achievement without verification.
    static func from(operation op: OperationRecord) -> RunStatusSummary {
        let total = op.plan.steps.count
        var completed = 0
        var failed = 0
        var blockers: [String] = []
        for step in op.plan.steps {
            switch op.steps[step.id] ?? .pending {
            case .succeeded, .skipped:
                completed += 1
            case .failed(let message):
                failed += 1
                blockers.append("\(step.title): \(message)")
            case .pending, .running:
                break
            }
        }

        let outcome: IntegrityOutcome?
        switch op.phase {
        case .running:
            outcome = .running
        case .succeeded:
            // Operation execution finished without an independent objective verifier.
            outcome = nil
        case .failed(let reason):
            outcome = .failed
            if !reason.isEmpty { blockers.insert(reason, at: 0) }
        case .cancelled:
            outcome = .cancelled
        }

        return RunStatusSummary.derive(
            stagesTotal: total,
            stagesCompleted: completed,
            stagesFailed: failed,
            isExecuting: op.phase == .running,
            outcome: outcome,
            verification: nil,
            accepted: false,
            releaseChecksPassed: nil,
            blockers: blockers
        )
    }
}

extension RunExecutionVerificationStatus {
    /// Maps execution verification state to semantic status. Execution completion is never `.ok`.
    var themeStatus: FleetTheme.Status {
        switch self {
        case .verifiedSuccess:
            return .ok
        case .executionBlocked:
            return .failure
        case .awaitingHumanAcceptance:
            return .attention
        case .verificationPending, .planningComplete, .executionComplete:
            return .warning
        }
    }
}
