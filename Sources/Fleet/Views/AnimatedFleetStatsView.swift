import FleetCore
import SwiftUI

/// Animated telemetry stats tab and detachable window pane driven by `TimelineView(.animation)`.
/// Displays radial tachometers, a reticulating constellation radar, a loop convergence oscilloscope,
/// and animated liquid host harmonic cards.
struct AnimatedFleetStatsView: View {
    @Environment(FleetStore.self) private var store
    var activeRunTokens: Int = 0
    var activeLoopIteration: Int = 1
    var maxLoopIterations: Int = 3
    var activePatternName: String = "Parallel Fan-Out"
    var isEmbeddedInSidebar: Bool = false
    var isRunActive: Bool = false

    private var telemetryActive: Bool {
        isRunActive || !store.state.runningOperations.isEmpty
    }

    var body: some View {
        TimelineView(.animation) { tl in
            let clock = tl.date.timeIntervalSinceReferenceDate
            ScrollView {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
                    headerBanner
                    radialTachometersGrid(clock: clock)
                    reticulatingConstellationRadar(clock: clock)
                    loopOscilloscope(clock: clock)
                    hostHarmonicCards(clock: clock)
                }
                .padding(isEmbeddedInSidebar ? FleetTheme.Spacing.m : FleetTheme.Spacing.l)
            }
        }
        .background(FleetTheme.Surface.canvas)
        .environment(\.colorScheme, .dark)
    }

    private var headerBanner: some View {
        HStack(alignment: .firstTextBaseline, spacing: FleetTheme.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: FleetTheme.Spacing.s) {
                    Text("Live Fleet Telemetry")
                        .workspaceFont(isEmbeddedInSidebar ? .headline : .title)
                    StatusBadge(
                        telemetryActive ? "Active" : "Standby",
                        status: telemetryActive ? .running : .neutral
                    )
                }
                Text("Pattern: \(activePatternName) · Loop \(activeLoopIteration)/\(maxLoopIterations)")
                    .workspaceFont(.monoSmall)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: FleetTheme.Spacing.s)
            if !isEmbeddedInSidebar {
                Button("Close") { store.showDetachedStatsWindow = false }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Close live telemetry window")
                    .accessibilityLabel("Close live fleet telemetry")
            }
        }
    }

    // MARK: - Animated Radial Tachometers

    private func radialTachometersGrid(clock: Double) -> some View {
        let onlineHosts = store.orderedHosts.filter { $0.1.reachability.isOnline }
        let totalHosts = max(1, store.orderedHosts.count)
        let hostRatio = Double(onlineHosts.count) / Double(totalHosts)

        let totalLoaded = store.orderedHosts.reduce(0) { $0 + $1.1.loadedCount }
        let totalModels = max(1, store.orderedHosts.reduce(0) { $0 + $1.1.modelCount })
        let loadedRatio = min(1.0, Double(totalLoaded) / Double(totalModels))

        let memFractions = onlineHosts.compactMap { $0.1.metrics?.memoryUsedFraction }
        let avgMem = memFractions.isEmpty ? 0.25 : memFractions.reduce(0, +) / Double(memFractions.count)

        let loopRatio = min(1.0, Double(activeLoopIteration) / Double(max(1, maxLoopIterations)))

        return AdaptiveGrid(
            minColumnWidth: isEmbeddedInSidebar ? 120 : 175,
            maxColumns: isEmbeddedInSidebar ? 2 : 4,
            spacing: FleetTheme.Spacing.s
        ) {
            tachometerCard(
                title: "Online Fleet",
                valueText: "\(onlineHosts.count)/\(totalHosts)",
                fraction: hostRatio,
                status: onlineHosts.isEmpty ? .failure : .ok,
                clock: clock,
                phase: 0.0
            )
            tachometerCard(
                title: "Loaded Models",
                valueText: "\(totalLoaded)",
                fraction: max(0.08, loadedRatio),
                status: .running,
                clock: clock,
                phase: 1.3
            )
            tachometerCard(
                title: "Loop Pass",
                valueText: "\(activeLoopIteration)/\(maxLoopIterations)",
                fraction: loopRatio,
                status: .simulated,
                clock: clock,
                phase: 2.4
            )
            tachometerCard(
                title: "Avg Memory",
                valueText: "\(Int(avgMem * 100))%",
                fraction: avgMem,
                status: avgMem > 0.8 ? .warning : .attention,
                clock: clock,
                phase: 3.7
            )
        }
    }

    private func tachometerCard(
        title: String,
        valueText: String,
        fraction: Double,
        status: FleetTheme.Status,
        clock: Double,
        phase: Double
    ) -> some View {
        let color = status.color
        return VStack(spacing: FleetTheme.Spacing.xs) {
            Canvas { ctx, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2 + 4)
                let radius = min(size.width, size.height) * 0.38
                let startAngle = Angle.degrees(140)
                let sweep = 260.0
                let wobble = telemetryActive ? 0.025 * sin(clock * 2.8 + phase) : 0
                let clamped = min(1.0, max(0.04, fraction + wobble))

                var track = Path()
                track.addArc(
                    center: center,
                    radius: radius,
                    startAngle: startAngle,
                    endAngle: Angle.degrees(140 + sweep),
                    clockwise: false
                )
                ctx.stroke(track, with: .color(FleetTheme.Surface.border), style: StrokeStyle(lineWidth: 6, lineCap: .round))

                var arc = Path()
                arc.addArc(
                    center: center,
                    radius: radius,
                    startAngle: startAngle,
                    endAngle: Angle.degrees(140 + sweep * clamped),
                    clockwise: false
                )
                ctx.drawLayer { l in
                    l.addFilter(.blur(radius: 4))
                    l.stroke(arc, with: .color(color.opacity(0.6)), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                }
                ctx.stroke(arc, with: .color(color), style: StrokeStyle(lineWidth: 6, lineCap: .round))
            }
            .frame(height: 68)
            .overlay {
                Text(valueText)
                    .workspaceFont(.mono)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .offset(y: 4)
            }
            Label(title, systemImage: status.systemImage)
                .workspaceFont(.secondary)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(FleetTheme.Spacing.s)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: FleetTheme.Radius.card).fill(FleetTheme.Surface.raised))
        .overlay(RoundedRectangle(cornerRadius: FleetTheme.Radius.card).stroke(color.opacity(0.3), lineWidth: FleetTheme.Border.regular))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(valueText)")
    }

    // MARK: - Reticulating Constellation Radar

    private func reticulatingConstellationRadar(clock: Double) -> some View {
        let hosts = store.orderedHosts
        let active = telemetryActive
        let labelFont = FleetTheme.TextRole.metadata.font(scale: store.workspace.textScale)
        return VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            HStack {
                Text("Sub-Agent Reticulation Radar").workspaceFont(.headline)
                Spacer()
                Text("\(activeRunTokens.formatted()) tok")
                    .workspaceFont(.numeric)
                    .foregroundStyle(.secondary)
            }
            Canvas { ctx, size in
                drawConstellationRadar(ctx: &ctx, size: size, hosts: hosts, active: active, clock: clock, labelFont: labelFont)
            }
            .frame(height: isEmbeddedInSidebar ? 165 : 220)
            .background(RoundedRectangle(cornerRadius: FleetTheme.Radius.card).fill(FleetTheme.Surface.panel))
            .overlay(RoundedRectangle(cornerRadius: FleetTheme.Radius.card).stroke(FleetTheme.Surface.border, lineWidth: FleetTheme.Border.hairline))
            .accessibilityLabel("Sub-Agent Reticulation Radar showing \(hosts.count) fleet hosts")
        }
    }

    private func drawConstellationRadar(
        ctx: inout GraphicsContext,
        size: CGSize,
        hosts: [(HostConfig, HostState)],
        active: Bool,
        clock: Double,
        labelFont: Font
    ) {
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let maxR = min(size.width, size.height) * 0.42

                for ring in [0.35, 0.68, 1.0] {
                    let r = maxR * ring
                    ctx.stroke(
                        Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                        with: .color(FleetTheme.Surface.border.opacity(0.6)),
                        lineWidth: 1
                    )
                }

                let sweepAngle: Double = active ? (clock * 1.1) : -0.6
                var beam = Path()
                beam.move(to: center)
                beam.addLine(to: CGPoint(x: center.x + Foundation.cos(sweepAngle) * maxR, y: center.y + Foundation.sin(sweepAngle) * maxR))
                ctx.stroke(beam, with: .color(FlowStatus.running.color.opacity(active ? 0.35 : 0.15)), lineWidth: 1.5)

                ctx.fill(
                    Path(ellipseIn: CGRect(x: center.x - 8, y: center.y - 8, width: 16, height: 16)),
                    with: .color(FlowStatus.running.color)
                )

                let count = max(1, hosts.count)
                for (i, pair) in hosts.enumerated() {
                    let (cfg, hs) = pair
                    let angle = (Double(i) / Double(count)) * (.pi * 2) + (active ? clock * 0.12 : 0)
                    let orbitR = maxR * (hs.reachability.isOnline ? 0.72 : 0.92)
                    let hx = center.x + cos(angle) * orbitR
                    let hy = center.y + sin(angle) * orbitR
                    let hPt = CGPoint(x: hx, y: hy)
                    let col = hs.reachability.isOnline ? MachinePalette.color(for: cfg.id) : FleetTheme.Status.neutral.color.opacity(0.55)

                    var spoke = Path()
                    spoke.move(to: center)
                    spoke.addLine(to: hPt)
                    ctx.stroke(
                        spoke,
                        with: .color(col.opacity(hs.reachability.isOnline ? 0.35 : 0.12)),
                        style: StrokeStyle(lineWidth: 1, dash: [3, 4], dashPhase: active ? CGFloat(-clock * 20) : 0)
                    )

                    let satCount = hs.reachability.isOnline ? max(2, min(4, hs.loadedCount + 1)) : 1
                    for s in 0..<satCount {
                        let satSpeed = active ? (hs.reachability.isOnline ? 2.1 : 0.4) : 0.0
                        let sa = clock * satSpeed + Double(s) * (.pi * 2 / Double(satCount))
                        let sp = CGPoint(x: hx + cos(sa) * 12, y: hy + sin(sa) * 12)
                        var fil = Path()
                        fil.move(to: hPt)
                        fil.addLine(to: sp)
                        ctx.stroke(fil, with: .color(col.opacity(0.45)), lineWidth: 0.8)
                        ctx.fill(Path(ellipseIn: CGRect(x: sp.x - 2.2, y: sp.y - 2.2, width: 4.4, height: 4.4)), with: .color(col))
                    }

                    ctx.fill(Path(ellipseIn: CGRect(x: hx - 5, y: hy - 5, width: 10, height: 10)), with: .color(col))
                    ctx.draw(
                        Text(cfg.id).font(labelFont).foregroundColor(.white.opacity(0.75)),
                        at: CGPoint(x: hx, y: hy + 14)
                    )
                }
    }

    // MARK: - Loop & Throughput Oscilloscope

    private func loopOscilloscope(clock: Double) -> some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            Text("Harmonic Throughput & Loop Wave").workspaceFont(.headline)
            Canvas { ctx, size in
                let midY = size.height / 2
                let waves: [(Color, Double, Double, Double)] = [
                    (FleetTheme.Status.running.color, 1.0, 2.8, 0.0),
                    (FleetTheme.Status.simulated.color, 0.72, 4.1, 1.4),
                    (FleetTheme.Status.ok.color, 0.48, 5.6, 2.6),
                ]
                for (col, ampScale, speed, phase) in waves {
                    var path = Path()
                    let amp = (size.height * 0.34) * ampScale
                    for x in stride(from: 0.0, through: Double(size.width), by: 4.0) {
                        let nx = x / max(1.0, Double(size.width))
                        let env = sin(nx * .pi)
                        let y = midY + sin(nx * 10.0 - clock * speed + phase) * amp * env
                        if x == 0 { path.move(to: CGPoint(x: x, y: y)) }
                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                    }
                    ctx.stroke(path, with: .color(col.opacity(0.85)), lineWidth: 1.8)
                }
            }
            .frame(height: 74)
            .background(RoundedRectangle(cornerRadius: FleetTheme.Radius.card).fill(FleetTheme.Surface.panel))
            .overlay(RoundedRectangle(cornerRadius: FleetTheme.Radius.card).stroke(FleetTheme.Surface.border, lineWidth: FleetTheme.Border.hairline))
            .accessibilityLabel("Harmonic throughput and loop wave visualization")
        }
    }

    // MARK: - Host Harmonic Cards

    private func hostHarmonicCards(clock: Double) -> some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            Text("Host Harmonics").workspaceFont(.headline)
            AdaptiveGrid(minColumnWidth: isEmbeddedInSidebar ? 220 : 280, spacing: FleetTheme.Spacing.s) {
                ForEach(store.orderedHosts, id: \.0.id) { cfg, hs in
                    let col = MachinePalette.color(for: cfg.id)
                    let mem = hs.metrics?.memoryUsedFraction ?? 0
                    let gpu = hs.metrics?.gpus.first?.utilizationPercent.map { $0 / 100 } ?? 0
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        HStack(spacing: FleetTheme.Spacing.s) {
                            Text(cfg.name).workspaceFont(.bodyEmphasis).lineLimit(1)
                            Spacer()
                            StatusBadge(hs.reachability.isOnline ? "Online" : "Offline", status: hs.reachability.themeStatus)
                            Text("\(hs.loadedCount)/\(hs.modelCount) loaded")
                                .workspaceFont(.numeric)
                                .foregroundStyle(.secondary)
                        }
                        GeometryReader { g in
                            let w = g.size.width * CGFloat(min(1.0, max(0.03, mem + (hs.reachability.isOnline && telemetryActive ? 0.02 * sin(clock * 3) : 0))))
                            ZStack(alignment: .leading) {
                                Capsule().fill(FleetTheme.Surface.border)
                                Capsule().fill(col.opacity(0.85)).frame(width: w)
                            }
                        }
                        .frame(height: 6)
                        if gpu > 0 {
                            Text("GPU \(Int(gpu * 100))% · Mem \(Int(mem * 100))%")
                                .workspaceFont(.numeric)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(FleetTheme.Spacing.s)
                    .background(RoundedRectangle(cornerRadius: FleetTheme.Radius.control).fill(FleetTheme.Surface.raised))
                    .overlay(RoundedRectangle(cornerRadius: FleetTheme.Radius.control).stroke(FleetTheme.Surface.border, lineWidth: FleetTheme.Border.hairline))
                }
            }
        }
    }
}
