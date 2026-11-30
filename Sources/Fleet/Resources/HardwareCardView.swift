import Charts
import FleetCore
import SwiftUI

/// Hardware status, telemetry meters, CPU/GPU sparkline, and hosted runtimes for a single machine.
struct HardwareCardView: View {
    @Environment(FleetStore.self) private var store
    var machine: MachineResourceState

    private struct SparklinePoint: Identifiable {
        let id: String
        let seriesName: String
        let segmentID: String
        let at: Date
        let value: Double
    }

    var body: some View {
        let snapshot = store.resources.snapshot
        let now = snapshot.generatedAt

        VStack(alignment: .leading, spacing: 10) {
            header(now: now)
            metersSection(now: now)
            sparklineSection(snapshot: snapshot)
            runtimesSection(snapshot: snapshot, now: now)
        }
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .contextMenu {
            Button {
                let ids = machine.runtimeProfileIDs
                Task {
                    for id in ids {
                        await store.resources.refresh(id)
                    }
                }
            } label: {
                Label("Refresh runtimes", systemImage: "arrow.clockwise")
            }
            .disabled(machine.runtimeProfileIDs.isEmpty)

            Button {
                for id in machine.runtimeProfileIDs {
                    store.resources.setPaused(id, true)
                }
            } label: {
                Label("Pause all runtimes", systemImage: "pause.circle")
            }
            .disabled(machine.runtimeProfileIDs.isEmpty)
        }
    }

    // MARK: - Header

    private func header(now: Date) -> some View {
        let anyStale = machine.status == .stale || machine.observations.contains { $0.isStale(at: now) && $0.provenance != .unsupported }

        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: machine.os.symbol)
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 24)
                .accessibilityLabel("Operating system: \(machine.os.rawValue)")

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(machine.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if anyStale && machine.status != .stale {
                        Chip(text: "Stale metrics", color: .orange, systemImage: "clock.badge.exclamationmark")
                    }
                }

                HStack(spacing: 6) {
                    if let hw = machine.hardware, !hw.isEmpty {
                        Text(hw)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text("·")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    Text(machine.os.rawValue.uppercased())
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    if let seen = machine.lastSeen {
                        Text("·")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                        RelativeTime(date: seen, prefix: "Seen ")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer(minLength: 6)
            ResourceStatusBadge(status: machine.status)
        }
    }

    // MARK: - Meters

    private func observation(_ metric: String) -> ResourceObservation? {
        machine.observations.first { $0.metric == metric }
    }

    private func metersSection(now: Date) -> some View {
        let cpuObs = observation(ResourceMetricName.cpuUtilization)
        let memTotalObs = observation(ResourceMetricName.memoryTotal)
        let memAvailObs = observation(ResourceMetricName.memoryAvailable)
        let gpuObs = observation(ResourceMetricName.gpuUtilization)
        let gpuMemUsedObs = observation(ResourceMetricName.gpuMemoryUsed)
        let gpuMemTotalObs = observation(ResourceMetricName.gpuMemoryTotal)
        let tempObs = observation(ResourceMetricName.temperature)
        let latencyObs = observation(ResourceMetricName.latency)

        // Memory used fraction: 1 - available/total
        let memFraction: Double?
        let memDetail: String
        let memProvenance: MetricProvenance
        let memStale: Bool
        if let totalObs = memTotalObs, let availObs = memAvailObs,
           totalObs.provenance != .unsupported, availObs.provenance != .unsupported,
           let total = totalObs.value, let avail = availObs.value, total > 0 {
            let used = max(0, total - avail)
            memFraction = min(1, max(0, 1.0 - (avail / total)))
            memDetail = "\(ResourceFormat.bytes(used)) / \(ResourceFormat.bytes(total))"
            memProvenance = availObs.provenance
            memStale = totalObs.isStale(at: now) || availObs.isStale(at: now)
        } else {
            memFraction = nil
            memDetail = "Not measured"
            memProvenance = memAvailObs?.provenance ?? memTotalObs?.provenance ?? .unsupported
            memStale = false
        }

        // GPU memory used / total
        let gpuMemFraction: Double?
        let gpuMemDetail: String
        let gpuMemProvenance: MetricProvenance
        let gpuMemStale: Bool
        if let usedObs = gpuMemUsedObs, let totalObs = gpuMemTotalObs,
           usedObs.provenance != .unsupported, totalObs.provenance != .unsupported,
           let used = usedObs.value, let total = totalObs.value, total > 0 {
            gpuMemFraction = min(1, max(0, used / total))
            gpuMemDetail = "\(ResourceFormat.bytes(used)) / \(ResourceFormat.bytes(total))"
            gpuMemProvenance = usedObs.provenance
            gpuMemStale = usedObs.isStale(at: now) || totalObs.isStale(at: now)
        } else {
            gpuMemFraction = nil
            gpuMemDetail = "Not measured"
            gpuMemProvenance = gpuMemUsedObs?.provenance ?? gpuMemTotalObs?.provenance ?? .unsupported
            gpuMemStale = false
        }

        // Temperature (°C)
        let tempFraction: Double?
        let tempDetail: String
        let tempProvenance: MetricProvenance
        let tempStale: Bool
        if let obs = tempObs, obs.provenance != .unsupported, let v = obs.value {
            tempFraction = min(1, max(0, v / 100.0))
            tempDetail = "\(Int(v.rounded()))°C"
            tempProvenance = obs.provenance
            tempStale = obs.isStale(at: now)
        } else {
            tempFraction = nil
            tempDetail = "Not measured"
            tempProvenance = tempObs?.provenance ?? .unsupported
            tempStale = false
        }

        // Latency (ms)
        let latFraction: Double?
        let latDetail: String
        let latProvenance: MetricProvenance
        let latStale: Bool
        if let obs = latencyObs, obs.provenance != .unsupported, let v = obs.value {
            latFraction = min(1, max(0, v / 500.0))
            latDetail = v < 1 ? "<1 ms" : "\(Int(v.rounded())) ms"
            latProvenance = obs.provenance
            latStale = obs.isStale(at: now)
        } else {
            latFraction = nil
            latDetail = "Not measured"
            latProvenance = latencyObs?.provenance ?? .unsupported
            latStale = false
        }

        return VStack(spacing: 8) {
            metricMeterRow(
                label: "CPU",
                observation: cpuObs,
                now: now,
                formatValue: { ResourceFormat.percent($0) },
                toFraction: { min(1, max(0, $0)) }
            )
            meterRow(
                label: "Memory",
                fraction: memFraction,
                detail: memDetail,
                provenance: memProvenance,
                isStale: memStale
            )
            metricMeterRow(
                label: "GPU",
                observation: gpuObs,
                now: now,
                formatValue: { ResourceFormat.percent($0) },
                toFraction: { min(1, max(0, $0)) }
            )
            meterRow(
                label: "GPU Memory",
                fraction: gpuMemFraction,
                detail: gpuMemDetail,
                provenance: gpuMemProvenance,
                isStale: gpuMemStale
            )
            meterRow(
                label: "Temperature",
                fraction: tempFraction,
                detail: tempDetail,
                provenance: tempProvenance,
                isStale: tempStale
            )
            meterRow(
                label: "Latency",
                fraction: latFraction,
                detail: latDetail,
                provenance: latProvenance,
                isStale: latStale
            )
        }
    }

    private func metricMeterRow(
        label: String,
        observation: ResourceObservation?,
        now: Date,
        formatValue: (Double) -> String,
        toFraction: (Double) -> Double
    ) -> some View {
        if let obs = observation, obs.provenance != .unsupported, let v = obs.value {
            return meterRow(
                label: label,
                fraction: toFraction(v),
                detail: formatValue(v),
                provenance: obs.provenance,
                isStale: obs.isStale(at: now)
            )
        } else {
            return meterRow(
                label: label,
                fraction: nil,
                detail: "Not measured",
                provenance: observation?.provenance ?? .unsupported,
                isStale: false
            )
        }
    }

    private func meterRow(
        label: String,
        fraction: Double?,
        detail: String,
        provenance: MetricProvenance,
        isStale: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            MeterBar(label: label, fraction: fraction, detail: detail)
            HStack(spacing: 6) {
                ProvenanceTag(provenance: provenance)
                if isStale {
                    Label("Stale", systemImage: "clock.badge.exclamationmark")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                Spacer()
            }
        }
    }

    // MARK: - Sparkline

    private func buildSparklinePoints(series: [ResourceSeriesPoint], seriesName: String) -> [SparklinePoint] {
        var result: [SparklinePoint] = []
        var segmentIndex = 0
        var inSegment = false

        for (idx, pt) in series.enumerated() {
            if let v = pt.value {
                if !inSegment {
                    segmentIndex += 1
                    inSegment = true
                }
                result.append(SparklinePoint(
                    id: "\(seriesName)-\(segmentIndex)-\(idx)",
                    seriesName: seriesName,
                    segmentID: "\(seriesName)-\(segmentIndex)",
                    at: pt.at,
                    value: min(1, max(0, v))
                ))
            } else {
                // nil point creates a gap (starts a new segment on the next non-nil value)
                inSegment = false
            }
        }
        return result
    }

    private func sparklineSection(snapshot: ResourceInventorySnapshot) -> some View {
        let cpuSeries = snapshot.history["\(machine.id)|\(ResourceMetricName.cpuUtilization)"] ?? []
        let gpuSeries = snapshot.history["\(machine.id)|\(ResourceMetricName.gpuUtilization)"] ?? []
        let points = buildSparklinePoints(series: cpuSeries, seriesName: "CPU")
            + buildSparklinePoints(series: gpuSeries, seriesName: "GPU")

        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("CPU / GPU History")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                ProvenanceTag(provenance: points.isEmpty ? .unsupported : .locallyMeasured)
            }

            if points.isEmpty {
                Text("No history yet")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else {
                Chart(points) { pt in
                    LineMark(
                        x: .value("Time", pt.at),
                        y: .value("Utilization", pt.value),
                        series: .value("Segment", pt.segmentID)
                    )
                    .foregroundStyle(by: .value("Metric", pt.seriesName))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
                .chartYScale(domain: 0...1)
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartForegroundStyleScale([
                    "CPU": Color.accentColor,
                    "GPU": Color.purple,
                ])
                .chartLegend(position: .bottom, spacing: 8)
                .frame(height: 54)
                .accessibilityLabel("CPU and GPU utilization sparkline")
            }
        }
        .padding(.top, 2)
    }

    // MARK: - Runtimes

    private func runtimesSection(snapshot: ResourceInventorySnapshot, now: Date) -> some View {
        let profileIDs = Set(machine.runtimeProfileIDs)
        let runtimes = snapshot.profiles.filter { profileIDs.contains($0.id) }

        return Group {
            if !runtimes.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Runtimes (\(runtimes.count))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ForEach(runtimes) { runtime in
                        let loadedModels = runtime.models.filter { $0.availability >= .loaded }
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(runtime.profile.displayName)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                Spacer()
                                ResourceStatusBadge(status: runtime.effectiveStatus(now: now), compact: true)
                            }
                            if !loadedModels.isEmpty {
                                Text("Loaded: \(loadedModels.map(\.displayName).joined(separator: ", "))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            } else {
                                Text("\(runtime.models.count) models · none loaded")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .padding(6)
                        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
    }
}
