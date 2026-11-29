import FleetCore
import SwiftUI

/// The one mapping from resource status to color/icon. Every screen uses it.
extension ResourceStatus {
    var color: Color {
        switch tone {
        case .good: .green
        case .info: .blue
        case .warning: .orange
        case .bad: .red
        case .neutral: .secondary
        }
    }
}

extension MetricProvenance {
    var color: Color {
        switch self {
        case .providerReported: .blue
        case .locallyMeasured: .green
        case .fleetCalculated: .purple
        case .estimated: .orange
        case .userConfigured: .teal
        case .unsupported: .secondary
        }
    }

    var symbol: String {
        switch self {
        case .providerReported: "building.columns"
        case .locallyMeasured: "ruler"
        case .fleetCalculated: "function"
        case .estimated: "wand.and.stars"
        case .userConfigured: "slider.horizontal.3"
        case .unsupported: "nosign"
        }
    }
}

/// Status pill: icon + label in the status color.
struct ResourceStatusBadge: View {
    var status: ResourceStatus
    var compact = false

    var body: some View {
        Label(compact ? "" : status.label, systemImage: status.symbol)
            .labelStyle(compact ? AnyLabelStyle(.iconOnly) : AnyLabelStyle(.titleAndIcon))
            .font(.caption.weight(.medium))
            .foregroundStyle(status.color)
            .padding(.horizontal, compact ? 4 : 7)
            .padding(.vertical, 3)
            .background(status.color.opacity(0.12), in: Capsule())
            .accessibilityLabel("Status: \(status.label)")
    }
}

/// Tiny tag showing where a number came from.
struct ProvenanceTag: View {
    var provenance: MetricProvenance
    var body: some View {
        Label(provenance.label, systemImage: provenance.symbol)
            .font(.caption2)
            .foregroundStyle(provenance.color)
            .help("Source: \(provenance.label)")
    }
}

struct AnyLabelStyle: LabelStyle {
    private let make: (Configuration) -> AnyView
    init<S: LabelStyle>(_ style: S) { make = { AnyView(style.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}

enum ResourceFormat {
    static func bytes(_ v: Double?) -> String {
        guard let v else { return "—" }
        return ByteCountFormatter.string(fromByteCount: Int64(v), countStyle: .memory)
    }

    static func percent(_ fraction: Double?) -> String {
        guard let f = fraction else { return "—" }
        return "\(Int((f * 100).rounded()))%"
    }

    static func usd(_ v: Double?) -> String {
        guard let v else { return "—" }
        return v < 1 ? String(format: "$%.3f", v) : String(format: "$%.2f", v)
    }

    static func count(_ v: Double?) -> String {
        guard let v else { return "—" }
        if v >= 1_000_000 { return String(format: "%.1fM", v / 1_000_000) }
        if v >= 1_000 { return String(format: "%.1fk", v / 1_000) }
        return "\(Int(v))"
    }
}
