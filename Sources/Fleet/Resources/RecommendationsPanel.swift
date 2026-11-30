import FleetCore
import SwiftUI

/// Displays evidence-backed resource recommendations. Hidden when there are no visible recommendations.
struct RecommendationsPanel: View {
    @Environment(FleetStore.self) private var store
    @State private var pendingApply: ResourceRecommendation?

    var body: some View {
        let recommendations = store.resources.visibleRecommendations
        if !recommendations.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "lightbulb.max.fill")
                        .foregroundStyle(.orange)
                        .accessibilityLabel("Recommendations")
                    Text("Recommendations")
                        .font(.headline)
                    Chip(text: "\(recommendations.count)", color: .orange)
                    Spacer()
                }

                VStack(spacing: 10) {
                    ForEach(recommendations) { rec in
                        recommendationCard(rec)
                    }
                }
            }
            .confirmationDialog(
                "Apply recommendation?",
                isPresented: Binding(
                    get: { pendingApply != nil },
                    set: { if !$0 { pendingApply = nil } }
                ),
                titleVisibility: .visible,
                presenting: pendingApply
            ) { rec in
                Button("Apply Change") {
                    store.resources.applyRecommendation(rec)
                    pendingApply = nil
                }
                Button("Cancel", role: .cancel) {
                    pendingApply = nil
                }
            } message: { rec in
                Text("\(rec.proposedChange)\n\nRisks: \(rec.risks)")
            }
        }
    }

    private func recommendationCard(_ rec: ResourceRecommendation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: symbol(for: rec.kind))
                    .foregroundStyle(.orange)
                    .frame(width: 20)
                    .accessibilityLabel(rec.kind.rawValue)

                VStack(alignment: .leading, spacing: 3) {
                    Text(rec.title)
                        .font(.subheadline.weight(.semibold))
                    Text(rec.problem)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    if let savings = rec.estimatedSavingsUSD {
                        HStack(spacing: 4) {
                            Text("Est. save \(ResourceFormat.usd(savings))")
                                .font(.caption.weight(.medium).monospacedDigit())
                                .foregroundStyle(.green)
                            ProvenanceTag(provenance: .estimated)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.1), in: Capsule())
                    }

                    Text("\(ResourceFormat.percent(rec.confidence)) conf.")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .help("Source: \(MetricProvenance.estimated.label) confidence score")

                    Text("n=\(rec.sampleSize)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .help("Source: \(MetricProvenance.fleetCalculated.label) sample size (\(rec.sampleSize) observations)")
                }
            }

            if !rec.evidence.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Evidence")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(Array(rec.evidence.enumerated()), id: \.offset) { _, bullet in
                        HStack(alignment: .top, spacing: 6) {
                            Text("•")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(bullet)
                                .font(.caption)
                                .foregroundStyle(.primary)
                        }
                    }
                }
                .padding(.leading, 28)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 6) {
                    Text("Proposed:")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(rec.proposedChange)
                        .font(.caption)
                }
                HStack(alignment: .top, spacing: 6) {
                    Text("Impact:")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(rec.expectedImpact)
                        .font(.caption)
                }
                HStack(alignment: .top, spacing: 6) {
                    Text("Risks:")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.orange)
                    Text(rec.risks)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, 28)

            HStack {
                Spacer()
                Button("Dismiss") {
                    store.resources.dismissRecommendation(rec.id)
                }
                .buttonStyle(.borderless)
                .controlSize(.small)

                if rec.applyAction != nil {
                    Button {
                        pendingApply = rec
                    } label: {
                        Label("Apply", systemImage: "checkmark.circle")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    private func symbol(for kind: ResourceRecommendation.Kind) -> String {
        switch kind {
        case .idleResource: "moon.zzz"
        case .failingProvider: "exclamationmark.triangle"
        case .recurringRateLimits: "hourglass"
        case .cheaperAlternative: "dollarsign.arrow.circlepath"
        case .localAlternative: "desktopcomputer"
        case .memoryPressure: "memorychip"
        case .authFailures: "key.slash"
        case .queueBottleneck: "tray.full"
        case .unusedSubscription: "creditcard"
        case .duplicateModels: "square.on.square"
        case .highConcurrency: "gauge.with.dots.needle.100percent"
        }
    }
}
