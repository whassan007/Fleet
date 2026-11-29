import FleetCore
import SwiftUI

/// Main Fleet Resources workspace: unified inventory overview, topology, models, usage, and diagnostics.
struct ResourcesDashboardView: View {
    @Environment(FleetStore.self) private var store

    enum DashboardTab: String, CaseIterable, Identifiable {
        case overview = "Overview"
        case topology = "Topology"
        case models = "Models"
        case usage = "Usage"
        case budgets = "Budgets"
        case diagnostics = "Diagnostics"

        var id: String { rawValue }
    }

    @State private var selectedTab: DashboardTab = .overview
    @State private var showAddResource = false
    @State private var selected: String?
    @State private var filterNeedsAttention = false

    // Empty-state discovery
    @State private var discoveredCandidates: [ConnectionProfile] = []
    @State private var isDiscovering = false
    @State private var hasDiscoveredOnce = false
    @State private var addingCandidateIDs: Set<String> = []
    @State private var discoveryError: String?

    var body: some View {
        let snapshot = store.resources.snapshot

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerSection(snapshot: snapshot)
                overviewTilesSection(snapshot: snapshot)
                tabBarSection

                switch selectedTab {
                case .overview:
                    overviewContent(snapshot: snapshot)
                case .topology:
                    VStack(alignment: .leading, spacing: 10) {
                        if let selectedID = selected {
                            selectedResourceBanner(id: selectedID, snapshot: snapshot)
                        }
                        ResourceTopologyView(onSelect: { id in selected = id })
                    }
                case .models:
                    ModelInventoryView()
                case .usage:
                    UsageCapacityView()
                case .budgets:
                    UsageCapacityView()
                case .diagnostics:
                    diagnosticsSection(snapshot: snapshot)
                }
            }
            .padding(16)
        }
        .sheet(isPresented: $showAddResource) {
            AddResourceWizard()
        }
    }

    // MARK: - 1. Header

    private func headerSection(snapshot: ResourceInventorySnapshot) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text("Resources")
                .font(.title.weight(.bold))

            Spacer(minLength: 8)

            Picker(
                "Strategy",
                selection: Binding(
                    get: { store.resources.strategy },
                    set: { store.resources.strategy = $0 }
                )
            ) {
                ForEach(SchedulingStrategy.allCases, id: \.self) { strategy in
                    Text(strategy.label).tag(strategy)
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: 190)
            .accessibilityLabel("Scheduling strategy")

            Toggle(
                isOn: Binding(
                    get: { snapshot.autoRefreshPaused },
                    set: { store.resources.setAutoRefreshPaused($0) }
                )
            ) {
                Label("Pause auto-refresh", systemImage: snapshot.autoRefreshPaused ? "pause.circle.fill" : "pause.circle")
                    .font(.caption)
            }
            .toggleStyle(.button)
            .controlSize(.small)

            Button {
                Task { await store.resources.refreshAll() }
            } label: {
                HStack(spacing: 5) {
                    if store.resources.isRefreshing {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityLabel("Refreshing all resources")
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .accessibilityLabel("Refresh all")
                    }
                    Text("Refresh All")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(store.resources.isRefreshing)

            Button {
                showAddResource = true
            } label: {
                Label("Add Resource", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
    }

    // MARK: - 2. Overview Tiles

    private func overviewTilesSection(snapshot: ResourceInventorySnapshot) -> some View {
        let now = snapshot.generatedAt
        let totalProfiles = snapshot.profiles.count
        let onlineProfiles = snapshot.onlineProfiles.count
        let connectedPlatforms = Set(snapshot.profiles.map(\.providerID)).count
        let allModels = snapshot.allModels
        let verifiedModels = allModels.filter { $0.availability == .executionVerified }.count
        let rateLimitedCount = snapshot.profiles.filter { $0.effectiveStatus(now: now) == .rateLimited }.count
        let failuresCount = snapshot.profiles.filter {
            let s = $0.effectiveStatus(now: now)
            return s == .offline || s == .degraded || s == .authRequired
        }.count
        let attentionCount = snapshot.attention.count

        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: now)
        let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? startOfDay
        let spendToday = snapshot.knownSpend(since: startOfDay)
        let spendMonth = snapshot.knownSpend(since: startOfMonth)

        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 155, maximum: 220), spacing: 10)], spacing: 10) {
            overviewTile(
                title: "Online / Total",
                value: "\(onlineProfiles) / \(totalProfiles)",
                symbol: "checkmark.circle.fill",
                tint: onlineProfiles > 0 ? .green : .secondary,
                provenance: .fleetCalculated
            )

            overviewTile(
                title: "Connected Platforms",
                value: "\(connectedPlatforms)",
                symbol: "square.grid.2x2",
                tint: .blue,
                provenance: .fleetCalculated
            )

            overviewTile(
                title: "Models Available",
                value: "\(allModels.count)",
                subtitle: "\(verifiedModels) verified",
                symbol: "cube.fill",
                tint: .indigo,
                provenance: .providerReported
            )

            overviewTile(
                title: "Running",
                value: "\(snapshot.runningCount)",
                symbol: "play.circle.fill",
                tint: snapshot.runningCount > 0 ? .blue : .secondary,
                provenance: .locallyMeasured
            )

            overviewTile(
                title: "Queued",
                value: "\(snapshot.queuedTasks)",
                symbol: "tray.full.fill",
                tint: snapshot.queuedTasks > 0 ? .orange : .secondary,
                provenance: .locallyMeasured
            )

            overviewTile(
                title: "Rate-Limited",
                value: "\(rateLimitedCount)",
                symbol: "hourglass",
                tint: rateLimitedCount > 0 ? .orange : .secondary,
                provenance: .providerReported
            )

            overviewTile(
                title: "Failures",
                value: "\(failuresCount)",
                symbol: "exclamationmark.triangle.fill",
                tint: failuresCount > 0 ? .red : .secondary,
                provenance: .locallyMeasured
            )

            spendTile(today: spendToday, month: spendMonth)

            Button {
                filterNeedsAttention.toggle()
                if filterNeedsAttention && selectedTab != .overview {
                    selectedTab = .overview
                }
            } label: {
                overviewTile(
                    title: filterNeedsAttention ? "Needs Attention (Filtered)" : "Needs Attention",
                    value: "\(attentionCount)",
                    subtitle: attentionCount > 0 ? (filterNeedsAttention ? "Tap to show all" : "Tap to filter") : "All clear",
                    symbol: "bell.badge.fill",
                    tint: attentionCount > 0 ? .orange : .green,
                    provenance: .fleetCalculated,
                    highlighted: filterNeedsAttention
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Needs attention: \(attentionCount). Tap to filter list.")
        }
    }

    private func overviewTile(
        title: String,
        value: String,
        subtitle: String? = nil,
        symbol: String,
        tint: Color,
        provenance: MetricProvenance,
        highlighted: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: symbol)
                    .foregroundStyle(tint)
                    .accessibilityLabel(title)
                Spacer()
                ProvenanceTag(provenance: provenance)
            }
            Text(value)
                .font(.title2.weight(.semibold).monospacedDigit())
                .lineLimit(1)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(highlighted ? Color.orange : Color.clear, lineWidth: 1.5)
        )
    }

    private func spendTile(
        today: (amount: Double, includesEstimates: Bool)?,
        month: (amount: Double, includesEstimates: Bool)?
    ) -> some View {
        let includesEstimates = (today?.includesEstimates ?? false) || (month?.includesEstimates ?? false)
        let hasData = today != nil || month != nil
        let provenance: MetricProvenance = !hasData ? .unsupported : (includesEstimates ? .estimated : .fleetCalculated)

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "dollarsign.circle.fill")
                    .foregroundStyle(hasData ? .green : .secondary)
                    .accessibilityLabel("Known spend")
                Spacer()
                ProvenanceTag(provenance: provenance)
            }

            if !hasData {
                Text("No billed data")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text("\(ResourceFormat.usd(today?.amount)) / \(ResourceFormat.usd(month?.amount))")
                    .font(.headline.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            HStack(spacing: 4) {
                Text("Known spend (day / mo)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if includesEstimates {
                    Chip(text: "incl. estimates", color: .orange)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 3. Segmented Tabs

    private var tabBarSection: some View {
        Picker("View", selection: $selectedTab) {
            ForEach(DashboardTab.allCases) { tab in
                Text(tab.rawValue).tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 520)
    }

    // MARK: - 4. Overview Content & 5. Empty State

    @ViewBuilder
    private func overviewContent(snapshot: ResourceInventorySnapshot) -> some View {
        if snapshot.profiles.isEmpty {
            emptyStateSection(snapshot: snapshot)
        } else {
            VStack(alignment: .leading, spacing: 18) {
                needsAttentionStrip(snapshot: snapshot)

                if filterNeedsAttention {
                    HStack(spacing: 8) {
                        Image(systemName: "line.3.horizontal.decrease.circle.fill")
                            .foregroundStyle(.orange)
                            .accessibilityLabel("Filtered")
                        Text("Filtering to \(snapshot.attention.count) resources needing attention")
                            .font(.caption.weight(.medium))
                        Spacer()
                        Button("Show All") {
                            filterNeedsAttention = false
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(10)
                    .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                }

                RecommendationsPanel()

                if !snapshot.machines.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Machines")
                                .font(.headline)
                            Chip(text: "\(snapshot.machines.count)", color: .secondary)
                            Spacer()
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12)], spacing: 12) {
                            ForEach(snapshot.machines) { machine in
                                HardwareCardView(machine: machine)
                            }
                        }
                    }
                }

                providersGroupedSection(snapshot: snapshot)
            }
        }
    }

    @ViewBuilder
    private func needsAttentionStrip(snapshot: ResourceInventorySnapshot) -> some View {
        let attentionProfiles = snapshot.attention
        if !attentionProfiles.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityLabel("Needs attention")
                    Text("Needs attention (\(attentionProfiles.count))")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button(filterNeedsAttention ? "Show all" : "Filter list") {
                        filterNeedsAttention.toggle()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(attentionProfiles) { profile in
                            let eff = profile.effectiveStatus(now: snapshot.generatedAt)
                            HStack(spacing: 6) {
                                ResourceStatusBadge(status: eff, compact: true)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(profile.profile.displayName)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                    Text(profile.lastError?.message ?? eff.label)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
            }
            .padding(12)
            .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func providersGroupedSection(snapshot: ResourceInventorySnapshot) -> some View {
        let now = snapshot.generatedAt
        let sourceProfiles = filterNeedsAttention
            ? snapshot.profiles.filter { $0.effectiveStatus(now: now).needsAttention }
            : snapshot.profiles

        let grouped: [(ProviderCategory, [ResourceProfileState])] = ProviderCategory.allCases.compactMap { category in
            let matches = sourceProfiles.filter { profile in
                let resolvedCategory = snapshot.provider(for: profile)?.category ?? .custom
                return resolvedCategory == category
            }
            return matches.isEmpty ? nil : (category, matches)
        }

        return VStack(alignment: .leading, spacing: 16) {
            if grouped.isEmpty {
                Text(filterNeedsAttention ? "No resources currently need attention." : "No provider profiles configured.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
            } else {
                ForEach(grouped, id: \.0) { category, profiles in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Text(category.label)
                                .font(.headline)
                            Chip(text: "\(profiles.count)", color: .secondary)
                            Spacer()
                        }

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 12)], spacing: 12) {
                            ForEach(profiles) { profile in
                                ProviderCardView(state: profile)
                            }
                        }
                    }
                }
            }
        }
    }

    private func emptyStateSection(snapshot: ResourceInventorySnapshot) -> some View {
        VStack(spacing: 16) {
            VStack(spacing: 10) {
                Image(systemName: "server.rack")
                    .font(.system(size: 48))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("No resources configured")

                Text("No AI Resources Connected Yet")
                    .font(.title3.weight(.semibold))

                Text("Connect cloud APIs, local inference servers (Ollama, LM Studio, MLX), coding CLIs, or remote machines so Fleet can verify models, monitor health, and schedule workloads.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 520)

                HStack(spacing: 12) {
                    Button {
                        runCandidateDiscovery()
                    } label: {
                        HStack(spacing: 6) {
                            if isDiscovering {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "magnifyingglass")
                            }
                            Text("Discover Resources")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isDiscovering)

                    Button {
                        showAddResource = true
                    } label: {
                        Label("Add Resource", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.top, 4)
            }
            .padding(28)
            .frame(maxWidth: .infinity)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))

            if let discoveryError {
                Text(discoveryError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            if hasDiscoveredOnce {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Discovered Candidates")
                            .font(.headline)
                        Chip(text: "\(discoveredCandidates.count)", color: .blue)
                        Spacer()
                    }

                    if discoveredCandidates.isEmpty {
                        Text("No local servers or installed CLIs were detected. Use \"Add Resource\" to connect a cloud provider or custom endpoint.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
                    } else {
                        VStack(spacing: 8) {
                            ForEach(discoveredCandidates) { candidate in
                                let provider = snapshot.providers.first { $0.id == candidate.providerID }
                                let isAdding = addingCandidateIDs.contains(candidate.id)
                                HStack(spacing: 10) {
                                    Image(systemName: provider?.symbol ?? "server.rack")
                                        .foregroundStyle(.secondary)
                                        .frame(width: 22)
                                        .accessibilityLabel(provider?.displayName ?? candidate.providerID)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(candidate.displayName)
                                            .font(.subheadline.weight(.medium))
                                        Text(candidate.baseURL ?? candidate.executablePath ?? candidate.providerID)
                                            .font(.caption.monospaced())
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    Button {
                                        addDiscoveredCandidate(candidate)
                                    } label: {
                                        if isAdding {
                                            ProgressView().controlSize(.small)
                                        } else {
                                            Text("Add")
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                    .disabled(isAdding)
                                }
                                .padding(12)
                                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }
                }
            }
        }
    }

    private func selectedResourceBanner(id: String, snapshot: ResourceInventorySnapshot) -> some View {
        let name = snapshot.profiles.first(where: { $0.id == id })?.profile.displayName
            ?? snapshot.machines.first(where: { $0.id == id })?.name
            ?? id

        return HStack(spacing: 8) {
            Image(systemName: "scope")
                .foregroundStyle(Color.accentColor)
                .accessibilityLabel("Selected resource")
            Text("Selected: \(name)")
                .font(.caption.weight(.medium))
            Spacer()
            Button("Clear") {
                selected = nil
            }
            .buttonStyle(.borderless)
            .font(.caption)
        }
        .padding(10)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Diagnostics Tab

    private func diagnosticsSection(snapshot: ResourceInventorySnapshot) -> some View {
        let now = snapshot.generatedAt
        let recentDecisions = Array(snapshot.decisions.suffix(30).reversed())
        let recentEvents = Array(snapshot.events.reversed())

        return VStack(alignment: .leading, spacing: 20) {
            // Profiles diagnostics
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Profile Diagnostics")
                        .font(.headline)
                    Chip(text: "\(snapshot.profiles.count)", color: .secondary)
                    Spacer()
                }

                if snapshot.profiles.isEmpty {
                    Text("No profiles configured.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
                } else {
                    ForEach(snapshot.profiles) { state in
                        profileDiagnosticCard(state: state, provider: snapshot.provider(for: state), now: now)
                    }
                }
            }

            // Recent scheduling decisions (last 30)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Recent Scheduling Decisions (last 30)")
                        .font(.headline)
                    Chip(text: "\(recentDecisions.count)", color: .secondary)
                    Spacer()
                }

                if recentDecisions.isEmpty {
                    Text("No scheduling decisions recorded yet.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
                } else {
                    ForEach(recentDecisions) { decision in
                        decisionDiagnosticCard(decision)
                    }
                }
            }

            // Health events
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Health Events")
                        .font(.headline)
                    Chip(text: "\(recentEvents.count)", color: .secondary)
                    Spacer()
                }

                if recentEvents.isEmpty {
                    Text("No status transition events recorded yet.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
                } else {
                    VStack(spacing: 6) {
                        ForEach(recentEvents) { event in
                            HStack(spacing: 8) {
                                RelativeTime(date: event.at)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 72, alignment: .leading)
                                Text(event.resourceID)
                                    .font(.caption.monospaced())
                                    .lineLimit(1)
                                ResourceStatusBadge(status: event.from, compact: true)
                                Image(systemName: "arrow.right")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .accessibilityLabel("changed to")
                                ResourceStatusBadge(status: event.to, compact: true)
                                Text(event.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                Spacer()
                            }
                            .padding(8)
                            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
            }
        }
    }

    private func profileDiagnosticCard(
        state: ResourceProfileState,
        provider: ProviderDescriptor?,
        now: Date
    ) -> some View {
        let supportedCaps = AdapterCapability.allCases.filter { provider?.capabilities.contains($0) == true }
        let unsupportedCaps = AdapterCapability.allCases.filter { provider?.capabilities.contains($0) != true }
        let sortedDiag = state.diagnostics.sorted { $0.key < $1.key }

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.profile.displayName)
                        .font(.subheadline.weight(.semibold))
                    Text("id: \(state.id) · adapter: \(provider?.adapterID ?? "—")")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Spacer()
                ResourceStatusBadge(status: state.effectiveStatus(now: now))
            }

            HStack(spacing: 14) {
                Text("Consecutive failures: \(state.consecutiveFailures)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(state.consecutiveFailures > 0 ? .red : .secondary)
                    .help("Source: \(MetricProvenance.locallyMeasured.label)")
                HStack(spacing: 4) {
                    Text("Last refresh:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    RelativeTime(date: state.lastRefresh)
                        .font(.caption.monospacedDigit())
                }
                HStack(spacing: 4) {
                    Text("Next refresh:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    RelativeTime(date: state.nextRefresh)
                        .font(.caption.monospacedDigit())
                }
                Spacer()
            }

            if let err = state.lastError {
                HStack(alignment: .top, spacing: 6) {
                    Text("Last error [\(err.kind.rawValue)]:")
                        .font(.caption.monospaced().weight(.semibold))
                        .foregroundStyle(.red)
                    Text(err.message)
                        .font(.caption.monospaced())
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Adapter Capabilities")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("Supported: \(supportedCaps.isEmpty ? "none" : supportedCaps.map(\.rawValue).joined(separator: ", "))")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.green)
                    .textSelection(.enabled)
                Text("Unsupported: \(unsupportedCaps.isEmpty ? "none" : unsupportedCaps.map(\.rawValue).joined(separator: ", "))")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            if !sortedDiag.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Diagnostics")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(sortedDiag, id: \.key) { key, value in
                            HStack(alignment: .top, spacing: 8) {
                                Text(key)
                                    .font(.caption2.monospaced().weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 110, alignment: .leading)
                                Text(value)
                                    .font(.caption2.monospaced())
                                    .textSelection(.enabled)
                                Spacer()
                            }
                        }
                    }
                    .padding(8)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    private func decisionDiagnosticCard(_ decision: SchedulingDecision) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(decision.taskID)
                    .font(.caption.monospaced().weight(.semibold))
                Chip(text: decision.role.label, color: .blue)
                Chip(text: decision.strategy.label, color: .purple)
                Spacer()
                RelativeTime(date: decision.at)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if let profileID = decision.chosenProfileID, let modelID = decision.chosenModelID {
                Text("Chosen: \(profileID) → \(modelID)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.green)
                    .textSelection(.enabled)
            } else {
                Text("Chosen: none")
                    .font(.caption.monospaced())
                    .foregroundStyle(.orange)
            }

            Text(decision.explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

            if !decision.candidates.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(decision.candidates.enumerated()), id: \.offset) { _, cand in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(cand.profileID)::\(cand.modelID)")
                                .font(.caption2.monospaced())
                                .lineLimit(1)
                            if let reason = cand.rejectedReason {
                                Text("REJECTED: \(reason)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.red)
                            } else {
                                Text(String(format: "score %.2f", cand.score))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.primary)
                                    .help("Source: \(MetricProvenance.fleetCalculated.label)")
                                if !cand.factors.isEmpty {
                                    let factorText = cand.factors
                                        .sorted { $0.key < $1.key }
                                        .map { "\($0.key)=\(String(format: "%.2f", $0.value))" }
                                        .joined(separator: " ")
                                    Text(factorText)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                        }
                    }
                }
                .padding(8)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Discovery Actions

    private func runCandidateDiscovery() {
        isDiscovering = true
        discoveryError = nil
        Task {
            let candidates = await store.resources.discoverCandidates()
            discoveredCandidates = candidates
            hasDiscoveredOnce = true
            isDiscovering = false
        }
    }

    private func addDiscoveredCandidate(_ candidate: ConnectionProfile) {
        addingCandidateIDs.insert(candidate.id)
        discoveryError = nil
        Task {
            let result = await store.resources.activate(candidate, secret: nil)
            addingCandidateIDs.remove(candidate.id)
            switch result {
            case .success:
                discoveredCandidates.removeAll { $0.id == candidate.id }
            case .failure(let err):
                discoveryError = err.message
            }
        }
    }
}
