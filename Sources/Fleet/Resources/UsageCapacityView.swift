import Charts
import FleetCore
import SwiftUI

struct UsageCapacityView: View {
    @Environment(FleetStore.self) private var store

    @State private var granularity: UsageGranularity = .daily

    private var center: ResourceCenter { store.resources }
    private var snapshot: ResourceInventorySnapshot { center.snapshot }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerBar

                if snapshot.usage.isEmpty && !hasAnyHistory && subscriptionRows.isEmpty {
                    emptyUsageState
                } else {
                    if snapshot.usage.isEmpty {
                        usageEmptyCard
                    } else {
                        usageChartsGrid
                    }

                    capacityChartsSection

                    if !subscriptionRows.isEmpty {
                        subscriptionUsageSection
                    }
                }
            }
            .padding(20)
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Usage & Capacity")
                    .font(.title3.weight(.semibold))
                HStack(spacing: 8) {
                    Text("Window: \(granularity.windowDescription)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Text("Gaps = no observations")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Picker("Granularity", selection: $granularity) {
                ForEach(UsageGranularity.allCases) { g in
                    Text(g.label).tag(g)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 300)
            .accessibilityLabel("Chart time granularity")

            Button {
                Task { await center.refreshAll() }
            } label: {
                if center.isRefreshing {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
            }
            .disabled(center.isRefreshing)
            .help("Refresh usage and hardware capacity metrics")
        }
    }

    // MARK: - Empty States

    private var emptyUsageState: some View {
        ContentUnavailableView {
            Label("No Usage Recorded Yet", systemImage: "chart.xyaxis.line")
        } description: {
            Text("Usage, token volume, API spend, and concurrency charts appear here once Fleet executes requests against your connected resources.")
        } actions: {
            Button("Refresh Resources") {
                Task { await center.refreshAll() }
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, minHeight: 320)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    private var usageEmptyCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "chart.bar.xaxis")
                .font(.title2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("No execution usage yet")
                    .font(.headline)
                Text("Requests, tokens, API spend, and error charts will populate automatically after Fleet runs tasks. Gaps always indicate no observations, never zero.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Usage Charts Grid

    private var usageChartsGrid: some View {
        let buckets = timeBuckets
        let domain = bucketDomain(for: buckets)

        return LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 420), spacing: 16)],
            spacing: 16
        ) {
            requestsByProviderCard(buckets: buckets, domain: domain)
            tokensByProviderCard(buckets: buckets, domain: domain)
            apiSpendCard(buckets: buckets, domain: domain)
            rateLimitErrorsCard(buckets: buckets, domain: domain)
        }
    }

    private func requestsByProviderCard(buckets: [Date], domain: ClosedRange<Date>) -> some View {
        let seriesPoints = buildProviderCountSeries(buckets: buckets)
        let nonNilPoints = seriesPoints.compactMap { pt -> PlottableBucketPoint? in
            guard let v = pt.value else { return nil }
            return PlottableBucketPoint(id: pt.id, at: pt.at, series: pt.series, value: v)
        }

        return chartCard(
            title: "Requests by Provider",
            subtitle: "Gaps = no observations",
            provenance: .fleetCalculated,
            isEmpty: nonNilPoints.isEmpty,
            emptyMessage: "No requests recorded in this window."
        ) {
            Chart(nonNilPoints) { pt in
                BarMark(
                    x: .value("Time", pt.at, unit: granularity.calendarComponent),
                    y: .value("Requests", pt.value)
                )
                .foregroundStyle(by: .value("Provider", pt.series))
            }
            .chartXScale(domain: domain)
            .chartLegend(position: .bottom, spacing: 8)
            .frame(height: 200)
        }
    }

    private func tokensByProviderCard(buckets: [Date], domain: ClosedRange<Date>) -> some View {
        let seriesPoints = buildProviderTokenSeries(buckets: buckets)
        let nonNilPoints = seriesPoints.compactMap { pt -> PlottableBucketPoint? in
            guard let v = pt.value else { return nil }
            return PlottableBucketPoint(id: pt.id, at: pt.at, series: pt.series, value: v)
        }

        return chartCard(
            title: "Tokens (Input + Output) by Provider",
            subtitle: "Gaps = no observations",
            provenance: .fleetCalculated,
            isEmpty: nonNilPoints.isEmpty,
            emptyMessage: "No token counts recorded in this window."
        ) {
            Chart(nonNilPoints) { pt in
                BarMark(
                    x: .value("Time", pt.at, unit: granularity.calendarComponent),
                    y: .value("Tokens", pt.value)
                )
                .foregroundStyle(by: .value("Provider", pt.series))
            }
            .chartXScale(domain: domain)
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text(ResourceFormat.count(v))
                        }
                    }
                }
            }
            .chartLegend(position: .bottom, spacing: 8)
            .frame(height: 200)
        }
    }

    private func apiSpendCard(buckets: [Date], domain: ClosedRange<Date>) -> some View {
        let spendData = buildSpendSeries(buckets: buckets)
        let nonNilPoints = spendData.points.compactMap { pt -> PlottableBucketPoint? in
            guard let v = pt.value else { return nil }
            return PlottableBucketPoint(id: pt.id, at: pt.at, series: pt.series, value: v)
        }

        return chartCard(
            title: "API Spend (USD)",
            subtitle: spendData.legendNote,
            provenance: spendData.primaryProvenance,
            isEmpty: nonNilPoints.isEmpty,
            emptyMessage: "No billed or estimated API cost recorded in this window."
        ) {
            Chart(nonNilPoints) { pt in
                BarMark(
                    x: .value("Time", pt.at, unit: granularity.calendarComponent),
                    y: .value("USD", pt.value)
                )
                .foregroundStyle(by: .value("Cost Source", pt.series))
            }
            .chartXScale(domain: domain)
            .chartForegroundStyleScale([
                "Billed (Provider-reported)": Color.blue,
                "Estimated": Color.orange,
                "Fleet-calculated": Color.purple,
            ])
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text(ResourceFormat.usd(v))
                        }
                    }
                }
            }
            .chartLegend(position: .bottom, spacing: 8)
            .frame(height: 200)
        }
    }

    private func rateLimitErrorsCard(buckets: [Date], domain: ClosedRange<Date>) -> some View {
        let errorPoints = buildErrorSeries(buckets: buckets)
        let nonNilPoints = errorPoints.compactMap { pt -> PlottableBucketPoint? in
            guard let v = pt.value else { return nil }
            return PlottableBucketPoint(id: pt.id, at: pt.at, series: pt.series, value: v)
        }

        return chartCard(
            title: "Rate-Limit & Errors",
            subtitle: "Gaps = no observations",
            provenance: .fleetCalculated,
            isEmpty: nonNilPoints.isEmpty,
            emptyMessage: "No rate-limit events or errors recorded in this window."
        ) {
            Chart(nonNilPoints) { pt in
                BarMark(
                    x: .value("Time", pt.at, unit: granularity.calendarComponent),
                    y: .value("Errors", pt.value)
                )
                .foregroundStyle(by: .value("Category", pt.series))
            }
            .chartXScale(domain: domain)
            .chartForegroundStyleScale([
                "Rate-limited": Color.orange,
                "Other errors": Color.red,
            ])
            .chartLegend(position: .bottom, spacing: 8)
            .frame(height: 200)
        }
    }

    // MARK: - Capacity & Hardware Charts

    private var capacityChartsSection: some View {
        let buckets = timeBuckets
        let domain = bucketDomain(for: buckets)
        let queuePoints = snapshot.history["fleet|queue"] ?? []

        return VStack(alignment: .leading, spacing: 12) {
            Text("Execution & Hardware Capacity")
                .font(.headline)

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 420), spacing: 16)],
                spacing: 16
            ) {
                concurrentExecutionCard(buckets: buckets, domain: domain)
                gpuUtilizationCard(domain: domain)
                if !queuePoints.isEmpty {
                    queueDepthCard(points: queuePoints, domain: domain)
                }
            }
        }
    }

    private func concurrentExecutionCard(buckets: [Date], domain: ClosedRange<Date>) -> some View {
        let activeHistoryKeys = snapshot.history.keys.filter { $0.hasSuffix("|active") }.sorted()
        let usingHistory = activeHistoryKeys.contains { !(snapshot.history[$0]?.isEmpty ?? true) }

        let segments: [LineSegmentPoint]
        let provenance: MetricProvenance
        let subtitle: String

        if usingHistory {
            var allSegments: [LineSegmentPoint] = []
            for key in activeHistoryKeys {
                let resourceID = String(key.dropLast("|active".count))
                let label = displayLabel(forResourceID: resourceID)
                let pts = (snapshot.history[key] ?? []).filter { domain.contains($0.at) }
                allSegments.append(contentsOf: Self.segmentLineSeries(series: label, points: pts))
            }
            segments = allSegments
            provenance = .locallyMeasured
            subtitle = "From active reservation history · Gaps = no observations"
        } else {
            let derived = buildDerivedConcurrencySeries(buckets: buckets)
            let pts = derived.map { ResourceSeriesPoint(at: $0.at, value: $0.value) }
            segments = Self.segmentLineSeries(series: "Overlapping runs", points: pts)
            provenance = .fleetCalculated
            subtitle = "Derived from overlapping usage durations · Gaps = no observations"
        }

        return chartCard(
            title: "Concurrent Execution",
            subtitle: subtitle,
            provenance: provenance,
            isEmpty: segments.isEmpty,
            emptyMessage: "No concurrency observations in this window."
        ) {
            Chart(segments) { pt in
                LineMark(
                    x: .value("Time", pt.at),
                    y: .value("Concurrent", pt.value),
                    series: .value("Segment", pt.segmentKey)
                )
                .foregroundStyle(by: .value("Resource", pt.series))
                .interpolationMethod(.linear)

                PointMark(
                    x: .value("Time", pt.at),
                    y: .value("Concurrent", pt.value)
                )
                .foregroundStyle(by: .value("Resource", pt.series))
                .symbolSize(16)
            }
            .chartXScale(domain: domain)
            .chartLegend(position: .bottom, spacing: 8)
            .frame(height: 200)
        }
    }

    private func gpuUtilizationCard(domain: ClosedRange<Date>) -> some View {
        var allSegments: [LineSegmentPoint] = []
        var machineNamesByID: [String: String] = [:]
        for machine in snapshot.machines {
            machineNamesByID[machine.id] = machine.name
        }

        let gpuSuffix = "|\(ResourceMetricName.gpuUtilization)"
        let gpuKeys = snapshot.history.keys.filter { $0.hasSuffix(gpuSuffix) }.sorted()

        for key in gpuKeys {
            let machineID = String(key.dropLast(gpuSuffix.count))
            let label = machineNamesByID[machineID] ?? machineID
            let pts = (snapshot.history[key] ?? [])
                .filter { domain.contains($0.at) }
                .map { ResourceSeriesPoint(at: $0.at, value: $0.value.map { $0 * 100.0 }) }
            allSegments.append(contentsOf: Self.segmentLineSeries(series: label, points: pts))
        }

        return chartCard(
            title: "GPU Utilization per Machine",
            subtitle: "Gaps = no observations",
            provenance: .locallyMeasured,
            isEmpty: allSegments.isEmpty,
            emptyMessage: "Not exposed or no GPU utilization samples in this window."
        ) {
            Chart(allSegments) { pt in
                LineMark(
                    x: .value("Time", pt.at),
                    y: .value("GPU %", pt.value),
                    series: .value("Segment", pt.segmentKey)
                )
                .foregroundStyle(by: .value("Machine", pt.series))
                .interpolationMethod(.linear)

                PointMark(
                    x: .value("Time", pt.at),
                    y: .value("GPU %", pt.value)
                )
                .foregroundStyle(by: .value("Machine", pt.series))
                .symbolSize(14)
            }
            .chartXScale(domain: domain)
            .chartYScale(domain: 0...100)
            .chartYAxis {
                AxisMarks(values: [0, 25, 50, 75, 100]) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text("\(Int(v))%")
                        }
                    }
                }
            }
            .chartLegend(position: .bottom, spacing: 8)
            .frame(height: 200)
        }
    }

    private func queueDepthCard(points: [ResourceSeriesPoint], domain: ClosedRange<Date>) -> some View {
        let filtered = points.filter { domain.contains($0.at) }
        let segments = Self.segmentLineSeries(series: "Queued tasks", points: filtered)

        return chartCard(
            title: "Queue Depth",
            subtitle: "Gaps = no observations",
            provenance: .locallyMeasured,
            isEmpty: segments.isEmpty,
            emptyMessage: "No queue depth observations in this window."
        ) {
            Chart(segments) { pt in
                LineMark(
                    x: .value("Time", pt.at),
                    y: .value("Queue", pt.value),
                    series: .value("Segment", pt.segmentKey)
                )
                .foregroundStyle(.purple)
                .interpolationMethod(.linear)

                PointMark(
                    x: .value("Time", pt.at),
                    y: .value("Queue", pt.value)
                )
                .foregroundStyle(.purple)
                .symbolSize(16)
            }
            .chartXScale(domain: domain)
            .frame(height: 200)
        }
    }

    // MARK: - Subscription Usage Section

    private var subscriptionRows: [SubscriptionUsageRow] {
        let now = snapshot.generatedAt
        var rows: [SubscriptionUsageRow] = []

        for profileState in snapshot.profiles {
            let provider = snapshot.provider(for: profileState)
            let isCodingCLI = provider?.category == .codingAgent
            let usageMonth = profileState.observation(ResourceMetricName.usageThisMonth)
            let creditsRemaining = profileState.observation(ResourceMetricName.creditsRemaining)
            let creditsTotal = profileState.observation(ResourceMetricName.creditsTotal)
            let fleetTokensMonth = profileState.observation(ResourceMetricName.fleetTokensMonth)
            let subscriptionPlan = profileState.observation(ResourceMetricName.subscriptionPlan)

            let hasBillingMetrics = [usageMonth, creditsRemaining, creditsTotal].contains { obs in
                guard let obs else { return false }
                return obs.provenance != .unsupported || obs.value != nil
            }

            if isCodingCLI || hasBillingMetrics {
                rows.append(
                    SubscriptionUsageRow(
                        id: profileState.id,
                        profileName: profileState.profile.displayName,
                        providerName: provider?.displayName ?? profileState.providerID,
                        status: profileState.effectiveStatus(now: now),
                        isCodingAgentCLI: isCodingCLI,
                        planText: subscriptionPlan?.text,
                        usageThisMonth: usageMonth,
                        creditsRemaining: creditsRemaining,
                        creditsTotal: creditsTotal,
                        fleetTokensMonth: fleetTokensMonth
                    )
                )
            }
        }
        return rows
    }

    private var subscriptionUsageSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Subscription & Credit Usage")
                    .font(.headline)
                Text("Shown separately per account. Subscription prices are never treated as remaining credit or summed into API budgets.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 340), spacing: 14)],
                spacing: 14
            ) {
                ForEach(subscriptionRows) { row in
                    subscriptionCard(row)
                }
            }
        }
    }

    private func subscriptionCard(_ row: SubscriptionUsageRow) -> some View {
        let now = snapshot.generatedAt

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.profileName)
                        .font(.subheadline.weight(.semibold))
                    HStack(spacing: 6) {
                        Text(row.providerName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let plan = row.planText, !plan.isEmpty {
                            Chip(text: plan, color: .secondary)
                        }
                    }
                }
                Spacer()
                ResourceStatusBadge(status: row.status)
            }

            Divider()

            if row.isCodingAgentCLI {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text("Plan limits are not exposed by the provider")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    ProvenanceTag(provenance: .unsupported)
                }

                if let tokensObs = row.fleetTokensMonth {
                    observationRow(
                        label: "Fleet tokens this month",
                        observation: tokensObs,
                        formattedValue: tokensObs.value.map { ResourceFormat.count($0) },
                        now: now
                    )
                }
            } else {
                if let usageObs = row.usageThisMonth {
                    observationRow(
                        label: "Usage this month",
                        observation: usageObs,
                        formattedValue: usageObs.value.map { ResourceFormat.usd($0) },
                        now: now
                    )
                }
                if let remainingObs = row.creditsRemaining {
                    observationRow(
                        label: "Credits remaining",
                        observation: remainingObs,
                        formattedValue: remainingObs.value.map { ResourceFormat.usd($0) },
                        now: now
                    )
                }
                if let totalObs = row.creditsTotal {
                    observationRow(
                        label: "Credits total",
                        observation: totalObs,
                        formattedValue: totalObs.value.map { ResourceFormat.usd($0) },
                        now: now
                    )
                }
                if let tokensObs = row.fleetTokensMonth {
                    observationRow(
                        label: "Fleet tokens this month",
                        observation: tokensObs,
                        formattedValue: tokensObs.value.map { ResourceFormat.count($0) },
                        now: now
                    )
                }
            }
        }
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    private func observationRow(
        label: String,
        observation: ResourceObservation,
        formattedValue: String?,
        now: Date
    ) -> some View {
        let isUnsupported = observation.provenance == .unsupported || observation.value == nil
        let isStale = observation.isStale(at: now)

        return HStack(spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            if isUnsupported {
                Text("Not exposed")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let formattedValue {
                Text(formattedValue)
                    .font(.callout.weight(.medium).monospacedDigit())
            } else {
                Text("—")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ProvenanceTag(provenance: observation.provenance)
            if isStale && !isUnsupported {
                Image(systemName: ResourceStatus.stale.symbol)
                    .font(.caption2)
                    .foregroundStyle(ResourceStatus.stale.color)
                    .accessibilityLabel("Stale observation")
                    .help("Observed \(Format.relative(observation.observedAt, now: now)) — stale")
            }
        }
    }

    // MARK: - Chart Card Shell

    private func chartCard<Content: View>(
        title: String,
        subtitle: String,
        provenance: MetricProvenance,
        isEmpty: Bool,
        emptyMessage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                ProvenanceTag(provenance: provenance)
            }

            if isEmpty {
                HStack {
                    Spacer()
                    Text(emptyMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(height: 200)
            } else {
                content()
            }
        }
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Bucketing & Aggregation

    private var hasAnyHistory: Bool {
        snapshot.history.values.contains { !$0.isEmpty }
    }

    private var timeBuckets: [Date] {
        granularity.buckets(endingAt: snapshot.generatedAt, calendar: Calendar.current)
    }

    private func bucketDomain(for buckets: [Date]) -> ClosedRange<Date> {
        guard let first = buckets.first, let last = buckets.last else {
            let now = snapshot.generatedAt
            return now.addingTimeInterval(-3600)...now
        }
        let end = granularity.advance(last, by: 1, calendar: Calendar.current)
        return first...end
    }

    private var providerDisplayNames: [String: String] {
        var map: [String: String] = [:]
        for p in snapshot.providers { map[p.id] = p.displayName }
        return map
    }

    private func displayLabel(forResourceID resourceID: String) -> String {
        if let profile = snapshot.profiles.first(where: { $0.id == resourceID }) {
            return profile.profile.displayName
        }
        if let machine = snapshot.machines.first(where: { $0.id == resourceID }) {
            return machine.name
        }
        return resourceID
    }

    private func bucketedUsage(buckets: [Date]) -> [Date: [ResourceUsageRecord]] {
        let cal = Calendar.current
        guard let start = buckets.first else { return [:] }
        var grouped: [Date: [ResourceUsageRecord]] = [:]
        for record in snapshot.usage where record.at >= start {
            let key = granularity.bucketStart(for: record.at, calendar: cal)
            grouped[key, default: []].append(record)
        }
        return grouped
    }

    private func buildProviderCountSeries(buckets: [Date]) -> [BucketPoint] {
        let grouped = bucketedUsage(buckets: buckets)
        let names = providerDisplayNames
        var providersPresent: Set<String> = []
        for records in grouped.values {
            for r in records { providersPresent.insert(names[r.providerID] ?? r.providerID) }
        }
        let sortedProviders = providersPresent.sorted()
        var out: [BucketPoint] = []
        for bucket in buckets {
            let records = grouped[bucket] ?? []
            for prov in sortedProviders {
                let count = records.filter { (names[$0.providerID] ?? $0.providerID) == prov }.count
                out.append(BucketPoint(at: bucket, series: prov, value: count > 0 ? Double(count) : nil))
            }
        }
        return out
    }

    private func buildProviderTokenSeries(buckets: [Date]) -> [BucketPoint] {
        let grouped = bucketedUsage(buckets: buckets)
        let names = providerDisplayNames
        var providersPresent: Set<String> = []
        for records in grouped.values {
            for r in records where r.inputTokens != nil || r.outputTokens != nil {
                providersPresent.insert(names[r.providerID] ?? r.providerID)
            }
        }
        let sortedProviders = providersPresent.sorted()
        var out: [BucketPoint] = []
        for bucket in buckets {
            let records = grouped[bucket] ?? []
            for prov in sortedProviders {
                let matching = records.filter {
                    (names[$0.providerID] ?? $0.providerID) == prov && ($0.inputTokens != nil || $0.outputTokens != nil)
                }
                if matching.isEmpty {
                    out.append(BucketPoint(at: bucket, series: prov, value: nil))
                } else {
                    let sum = matching.reduce(0) { $0 + ($1.inputTokens ?? 0) + ($1.outputTokens ?? 0) }
                    out.append(BucketPoint(at: bucket, series: prov, value: Double(sum)))
                }
            }
        }
        return out
    }

    private func buildSpendSeries(buckets: [Date]) -> (points: [BucketPoint], primaryProvenance: MetricProvenance, legendNote: String) {
        let grouped = bucketedUsage(buckets: buckets)
        let categories = ["Billed (Provider-reported)", "Estimated", "Fleet-calculated"]
        var hasEstimated = false
        var hasBilled = false
        var out: [BucketPoint] = []

        for bucket in buckets {
            let records = (grouped[bucket] ?? []).filter { $0.costUSD != nil }
            var sums: [String: Double] = [:]
            for r in records {
                guard let cost = r.costUSD else { continue }
                let key: String
                switch r.costProvenance {
                case .providerReported:
                    key = "Billed (Provider-reported)"
                    hasBilled = true
                case .estimated, .none:
                    key = "Estimated"
                    hasEstimated = true
                default:
                    key = "Fleet-calculated"
                }
                sums[key, default: 0] += cost
            }
            for cat in categories {
                out.append(BucketPoint(at: bucket, series: cat, value: sums[cat]))
            }
        }

        let primary: MetricProvenance = hasEstimated ? .estimated : (hasBilled ? .providerReported : .fleetCalculated)
        let note: String
        if hasEstimated && hasBilled {
            note = "Includes both billed and estimated costs · Gaps = no observations"
        } else if hasEstimated {
            note = "Estimated from token usage · Gaps = no observations"
        } else if hasBilled {
            note = "Provider-reported billed spend · Gaps = no observations"
        } else {
            note = "Gaps = no observations"
        }
        return (out, primary, note)
    }

    private func buildErrorSeries(buckets: [Date]) -> [BucketPoint] {
        let grouped = bucketedUsage(buckets: buckets)
        var out: [BucketPoint] = []
        for bucket in buckets {
            let records = grouped[bucket] ?? []
            let rateLimited = records.filter { $0.errorKind == .rateLimited }.count
            let otherErrors = records.filter { !$0.success && $0.errorKind != .rateLimited }.count
            out.append(BucketPoint(at: bucket, series: "Rate-limited", value: rateLimited > 0 ? Double(rateLimited) : nil))
            out.append(BucketPoint(at: bucket, series: "Other errors", value: otherErrors > 0 ? Double(otherErrors) : nil))
        }
        return out
    }

    private func buildDerivedConcurrencySeries(buckets: [Date]) -> [BucketPoint] {
        let cal = Calendar.current
        guard let windowStart = buckets.first else { return [] }
        let intervals: [(start: Date, end: Date)] = snapshot.usage.compactMap { rec in
            guard rec.at >= windowStart, let ms = rec.durationMS, ms > 0 else { return nil }
            return (rec.at, rec.at.addingTimeInterval(ms / 1000.0))
        }

        return buckets.map { bucketStart in
            let bucketEnd = granularity.advance(bucketStart, by: 1, calendar: cal)
            let overlapping = intervals.filter { $0.start < bucketEnd && $0.end > bucketStart }
            guard !overlapping.isEmpty else {
                return BucketPoint(at: bucketStart, series: "Overlapping runs", value: nil)
            }
            // Sweep-line peak concurrency inside this bucket
            var events: [(Date, Int)] = []
            for iv in overlapping {
                events.append((max(iv.start, bucketStart), 1))
                events.append((min(iv.end, bucketEnd), -1))
            }
            events.sort { a, b in
                if a.0 != b.0 { return a.0 < b.0 }
                return a.1 < b.1
            }
            var current = 0
            var peak = 0
            for (_, delta) in events {
                current += delta
                if current > peak { peak = current }
            }
            return BucketPoint(at: bucketStart, series: "Overlapping runs", value: Double(peak))
        }
    }

    /// Breaks a time series into contiguous line segments separated wherever `value == nil`.
    private static func segmentLineSeries(series: String, points: [ResourceSeriesPoint]) -> [LineSegmentPoint] {
        let sorted = points.sorted { $0.at < $1.at }
        var segments: [LineSegmentPoint] = []
        var segmentIndex = 0
        var inSegment = false

        for pt in sorted {
            if let v = pt.value {
                if !inSegment {
                    segmentIndex += 1
                    inSegment = true
                }
                segments.append(
                    LineSegmentPoint(
                        id: "\(series)#\(segmentIndex)#\(pt.at.timeIntervalSince1970)",
                        at: pt.at,
                        series: series,
                        segmentKey: "\(series)#\(segmentIndex)",
                        value: v
                    )
                )
            } else {
                inSegment = false
            }
        }
        return segments
    }
}

// MARK: - Supporting Types

private enum UsageGranularity: String, CaseIterable, Identifiable {
    case hourly, daily, weekly, monthly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .hourly: "Hourly"
        case .daily: "Daily"
        case .weekly: "Weekly"
        case .monthly: "Monthly"
        }
    }

    var windowDescription: String {
        switch self {
        case .hourly: "Last 48 hours"
        case .daily: "Last 30 days"
        case .weekly: "Last 12 weeks"
        case .monthly: "Last 12 months"
        }
    }

    var bucketCount: Int {
        switch self {
        case .hourly: 48
        case .daily: 30
        case .weekly: 12
        case .monthly: 12
        }
    }

    var calendarComponent: Calendar.Component {
        switch self {
        case .hourly: .hour
        case .daily: .day
        case .weekly: .weekOfYear
        case .monthly: .month
        }
    }

    func bucketStart(for date: Date, calendar: Calendar) -> Date {
        switch self {
        case .hourly:
            let comps = calendar.dateComponents([.year, .month, .day, .hour], from: date)
            return calendar.date(from: comps) ?? date
        case .daily:
            return calendar.startOfDay(for: date)
        case .weekly:
            let comps = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
            return calendar.date(from: comps) ?? calendar.startOfDay(for: date)
        case .monthly:
            let comps = calendar.dateComponents([.year, .month], from: date)
            return calendar.date(from: comps) ?? calendar.startOfDay(for: date)
        }
    }

    func advance(_ date: Date, by offset: Int, calendar: Calendar) -> Date {
        calendar.date(byAdding: calendarComponent, value: offset, to: date) ?? date
    }

    func buckets(endingAt now: Date, calendar: Calendar) -> [Date] {
        let currentBucket = bucketStart(for: now, calendar: calendar)
        return (0..<bucketCount).reversed().map { back in
            advance(currentBucket, by: -back, calendar: calendar)
        }
    }
}

private struct BucketPoint: Identifiable {
    var id: String { "\(series)|\(at.timeIntervalSince1970)" }
    var at: Date
    var series: String
    var value: Double?
}

private struct PlottableBucketPoint: Identifiable {
    var id: String
    var at: Date
    var series: String
    var value: Double
}

private struct LineSegmentPoint: Identifiable {
    var id: String
    var at: Date
    var series: String
    var segmentKey: String
    var value: Double
}

private struct SubscriptionUsageRow: Identifiable {
    var id: String
    var profileName: String
    var providerName: String
    var status: ResourceStatus
    var isCodingAgentCLI: Bool
    var planText: String?
    var usageThisMonth: ResourceObservation?
    var creditsRemaining: ResourceObservation?
    var creditsTotal: ResourceObservation?
    var fleetTokensMonth: ResourceObservation?
}
