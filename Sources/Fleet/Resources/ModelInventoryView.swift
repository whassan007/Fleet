import AppKit
import FleetCore
import SwiftUI

struct ModelInventoryView: View {
    @Environment(FleetStore.self) private var store

    @State private var searchText = ""
    @State private var availabilityFilter: AvailabilityFilter = .all
    @State private var selectedCapability: ModelCapability?
    @State private var selectedProviderID: String?
    @State private var hideUnavailable = false
    @State private var sortOrder: [KeyPathComparator<ModelInventoryRow>] = [
        KeyPathComparator(\.sortAvailabilityRank, order: .reverse),
        KeyPathComparator(\.displayName, order: .forward),
    ]
    @State private var selection: ModelInventoryRow.ID?

    @State private var pendingCloudVerify: ModelInventoryRow?
    @State private var verifyingRowIDs: Set<String> = []
    @State private var verificationResults: [String: ExecutionVerification] = [:]

    private var center: ResourceCenter { store.resources }
    private var snapshot: ResourceInventorySnapshot { center.snapshot }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            filterBar
            Divider()
            if let banner = latestVerificationBanner {
                verificationBannerView(banner.row, banner.result)
                Divider()
            }
            contentView
        }
        .confirmationDialog(
            "Verify cloud model execution?",
            isPresented: Binding(
                get: { pendingCloudVerify != nil },
                set: { if !$0 { pendingCloudVerify = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let row = pendingCloudVerify {
                Button("Run 1-token verification") {
                    pendingCloudVerify = nil
                    runVerification(for: row)
                }
            }
            Button("Cancel", role: .cancel) {
                pendingCloudVerify = nil
            }
        } message: {
            if let row = pendingCloudVerify {
                Text("This sends a minimal 1-token request to \(row.providerName) for \(row.displayName) (\(row.modelID)) and may incur a small API charge.")
            }
        }
    }

    // MARK: - Header & Filters

    private var headerBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Model Inventory")
                    .font(.title3.weight(.semibold))
                Text("Advertised capabilities come from provider metadata or heuristics; throughput, TTFT, reliability, and spend are measured from Fleet runs.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 10) {
                legendPill(title: "Advertised", provenance: .providerReported)
                legendPill(title: "Estimated", provenance: .estimated)
                legendPill(title: "Measured", provenance: .locallyMeasured)
                legendPill(title: "Fleet-calculated", provenance: .fleetCalculated)
            }
            .help("Provenance legend: Advertised columns reflect provider metadata or name heuristics; Measured columns reflect actual Fleet executions.")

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
            .help("Refresh all connected providers and model lists")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func legendPill(title: String, provenance: MetricProvenance) -> some View {
        HStack(spacing: 4) {
            Image(systemName: provenance.symbol)
                .imageScale(.small)
                .accessibilityHidden(true)
            Text(title)
        }
        .font(.caption2)
        .foregroundStyle(provenance.color)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(provenance.color.opacity(0.1), in: Capsule())
    }

    private var filterBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search models, providers, machines, roles…", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
            .frame(minWidth: 200, maxWidth: 300)

            Picker("Availability", selection: $availabilityFilter) {
                ForEach(AvailabilityFilter.allCases) { filter in
                    Text(filter.label).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 280)
            .accessibilityLabel("Filter by availability")

            Menu {
                Button("All capabilities") { selectedCapability = nil }
                Divider()
                ForEach(ModelCapability.allCases, id: \.self) { cap in
                    Button {
                        selectedCapability = cap
                    } label: {
                        if selectedCapability == cap {
                            Label(cap.shortLabel, systemImage: "checkmark")
                        } else {
                            Text(cap.shortLabel)
                        }
                    }
                }
            } label: {
                Label(
                    selectedCapability.map { "Capability: \($0.shortLabel)" } ?? "Capability: All",
                    systemImage: "sparkles"
                )
                .font(.callout)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Menu {
                Button("All providers") { selectedProviderID = nil }
                Divider()
                ForEach(providerOptions, id: \.id) { option in
                    Button {
                        selectedProviderID = option.id
                    } label: {
                        if selectedProviderID == option.id {
                            Label(option.name, systemImage: "checkmark")
                        } else {
                            Text(option.name)
                        }
                    }
                }
            } label: {
                Label(
                    selectedProviderID.flatMap { id in providerOptions.first(where: { $0.id == id })?.name }
                        .map { "Provider: \($0)" } ?? "Provider: All",
                    systemImage: "server.rack"
                )
                .font(.callout)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Toggle("Hide unavailable", isOn: $hideUnavailable)
                .toggleStyle(.checkbox)
                .font(.callout)

            Spacer()

            Text("\(filteredRows.count) of \(allRows.count)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - Content

    @ViewBuilder
    private var contentView: some View {
        if allRows.isEmpty {
            ContentUnavailableView {
                Label("No Models Discovered", systemImage: "cube.transparent")
            } description: {
                Text("Connect a local inference server, cloud API, or coding CLI to populate your model inventory.")
            } actions: {
                Button("Refresh Resources") {
                    Task { await center.refreshAll() }
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if filteredRows.isEmpty {
            ContentUnavailableView {
                Label("No Matching Models", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text("No models match the current search and filter settings.")
            } actions: {
                Button("Clear Filters") {
                    searchText = ""
                    availabilityFilter = .all
                    selectedCapability = nil
                    selectedProviderID = nil
                    hideUnavailable = false
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            modelsTable
        }
    }

    private var modelsTable: some View {
        Table(filteredRows, selection: $selection, sortOrder: $sortOrder) {
            Group {
                TableColumn("Model", value: \.displayName) { row in
                    modelCell(row)
                }
                .width(min: 170, ideal: 220)

                TableColumn("Provider", value: \.providerName) { row in
                    providerCell(row)
                }
                .width(min: 110, ideal: 140)

                TableColumn("Machine", value: \.machineLabel) { row in
                    machineCell(row)
                }
                .width(min: 90, ideal: 115)

                TableColumn("Capabilities") { row in
                    capabilitiesCell(row)
                }
                .width(min: 130, ideal: 180)

                TableColumn("Context", value: \.sortContextWindow) { row in
                    contextCell(row)
                }
                .width(min: 70, ideal: 85)

                TableColumn("Availability", value: \.sortAvailabilityRank) { row in
                    availabilityCell(row)
                }
                .width(min: 95, ideal: 115)
            }

            Group {
                TableColumn("Tokens/s", value: \.sortTokensPerSecond) { row in
                    tokensPerSecondCell(row)
                }
                .width(min: 95, ideal: 115)

                TableColumn("TTFT", value: \.sortTTFTMS) { row in
                    ttftCell(row)
                }
                .width(min: 90, ideal: 110)

                TableColumn("Success rate", value: \.sortSuccessRate) { row in
                    successRateCell(row)
                }
                .width(min: 95, ideal: 110)

                TableColumn("Failures", value: \.sortFailures) { row in
                    failuresCell(row)
                }
                .width(min: 65, ideal: 75)

                TableColumn("Est. cost", value: \.sortCostUSD) { row in
                    costCell(row)
                }
                .width(min: 85, ideal: 105)

                TableColumn("Role", value: \.rolesLabel) { row in
                    roleCell(row)
                }
                .width(min: 95, ideal: 130)

                TableColumn("Last success", value: \.sortLastSuccess) { row in
                    lastSuccessCell(row)
                }
                .width(min: 95, ideal: 115)
            }
        }
        .contextMenu(forSelectionType: ModelInventoryRow.ID.self) { selectedIDs in
            if let id = selectedIDs.first, let row = filteredRows.first(where: { $0.id == id }) {
                Button {
                    requestVerification(for: row)
                } label: {
                    Label("Verify execution", systemImage: "checkmark.shield")
                }
                .disabled(verifyingRowIDs.contains(row.id))

                Button {
                    copyModelID(row.modelID)
                } label: {
                    Label("Copy model ID", systemImage: "doc.on.doc")
                }
            }
        }
    }

    // MARK: - Cells

    private func modelCell(_ row: ModelInventoryRow) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(row.displayName)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                if verifyingRowIDs.contains(row.id) {
                    ProgressView()
                        .controlSize(.mini)
                        .accessibilityLabel("Verifying execution")
                } else if let result = verificationResults[row.id] {
                    Image(systemName: result.success ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(result.success ? .green : .red)
                        .imageScale(.small)
                        .accessibilityLabel(result.success ? "Verification succeeded" : "Verification failed")
                        .help(verificationTooltip(result))
                }
            }
            Text(row.modelID)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 2)
        .help("Model: \(row.displayName)\nID: \(row.modelID)")
    }

    private func providerCell(_ row: ModelInventoryRow) -> some View {
        HStack(spacing: 6) {
            ResourceStatusBadge(status: row.profileStatus, compact: true)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.providerName)
                    .lineLimit(1)
                if row.profileName != row.providerName {
                    Text(row.profileName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .help(providerTooltip(row))
    }

    private func machineCell(_ row: ModelInventoryRow) -> some View {
        HStack(spacing: 4) {
            Image(systemName: row.isCloud ? "cloud" : "desktopcomputer")
                .imageScale(.small)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(row.machineLabel)
                .lineLimit(1)
        }
        .foregroundStyle(row.isCloud ? .secondary : .primary)
    }

    private func capabilitiesCell(_ row: ModelInventoryRow) -> some View {
        let caps = row.sortedCapabilities
        return HStack(spacing: 4) {
            if caps.isEmpty {
                Text("—")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(caps.prefix(3), id: \.self) { cap in
                    Chip(text: cap.shortLabel, color: row.capabilityProvenance == .estimated ? .orange : .blue)
                }
                if caps.count > 3 {
                    Text("+\(caps.count - 3)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if row.capabilityProvenance == .estimated {
                    Text("est.")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.orange)
                }
            }
        }
        .help("Advertised capabilities (\(row.capabilityProvenance.label)): \(caps.map(\.shortLabel).joined(separator: ", "))")
    }

    private func contextCell(_ row: ModelInventoryRow) -> some View {
        Group {
            if let ctx = row.contextWindow {
                Text(ResourceFormat.count(Double(ctx)))
                    .monospacedDigit()
            } else {
                Text("—")
                    .foregroundStyle(.secondary)
            }
        }
        .help("Advertised context window — Source: \(row.capabilityProvenance.label)")
    }

    private func availabilityCell(_ row: ModelInventoryRow) -> some View {
        HStack(spacing: 5) {
            Chip(text: row.availability.label, color: row.availability.badgeColor)
            if row.profileStatus == .stale {
                Image(systemName: ResourceStatus.stale.symbol)
                    .font(.caption)
                    .foregroundStyle(ResourceStatus.stale.color)
                    .accessibilityLabel("Stale profile data")
                    .help("Profile state is stale; refresh to confirm current availability.")
            }
        }
        .help(availabilityTooltip(row))
    }

    private func tokensPerSecondCell(_ row: ModelInventoryRow) -> some View {
        Group {
            if let tps = row.medianTokensPerSecond {
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(format: "%.1f tok/s", tps))
                        .monospacedDigit()
                    Text("measured · n=\(row.tokensPerSecondSampleCount)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("—")
                    .foregroundStyle(.secondary)
            }
        }
        .help("Measured median output throughput across successful Fleet executions (Source: \(MetricProvenance.locallyMeasured.label))")
    }

    private func ttftCell(_ row: ModelInventoryRow) -> some View {
        Group {
            if let ttft = row.medianTTFTMS {
                VStack(alignment: .leading, spacing: 1) {
                    Text(formatMilliseconds(ttft))
                        .monospacedDigit()
                    Text("measured · n=\(row.ttftSampleCount)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("—")
                    .foregroundStyle(.secondary)
            }
        }
        .help("Measured median time to first token across successful Fleet executions (Source: \(MetricProvenance.locallyMeasured.label))")
    }

    private func successRateCell(_ row: ModelInventoryRow) -> some View {
        Group {
            if let rate = row.successRate {
                VStack(alignment: .leading, spacing: 1) {
                    Text(ResourceFormat.percent(rate))
                        .monospacedDigit()
                        .foregroundStyle(rate >= 0.95 ? .green : rate >= 0.8 ? .orange : .red)
                    Text("n=\(row.totalUsageCount)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("—")
                    .foregroundStyle(.secondary)
            }
        }
        .help("Measured success rate from Fleet execution records (Source: \(MetricProvenance.fleetCalculated.label))")
    }

    private func failuresCell(_ row: ModelInventoryRow) -> some View {
        Group {
            if row.totalUsageCount > 0 {
                Text("\(row.failureCount)")
                    .monospacedDigit()
                    .foregroundStyle(row.failureCount > 0 ? .red : .secondary)
            } else {
                Text("—")
                    .foregroundStyle(.secondary)
            }
        }
        .help("Measured failed executions recorded by Fleet (Source: \(MetricProvenance.fleetCalculated.label))")
    }

    private func costCell(_ row: ModelInventoryRow) -> some View {
        Group {
            if let cost = row.totalCostUSD, let prov = row.costProvenance {
                VStack(alignment: .leading, spacing: 1) {
                    Text(ResourceFormat.usd(cost))
                        .monospacedDigit()
                    ProvenanceTag(provenance: prov)
                }
            } else {
                Text("—")
                    .foregroundStyle(.secondary)
            }
        }
        .help("Measured cumulative spend from Fleet usage records with known cost (Source: \(row.costProvenance?.label ?? MetricProvenance.unsupported.label))")
    }

    private func roleCell(_ row: ModelInventoryRow) -> some View {
        Group {
            if row.rolesLabel.isEmpty {
                Text("—")
                    .foregroundStyle(.secondary)
            } else {
                Text(row.rolesLabel)
                    .lineLimit(2)
                    .font(.caption)
            }
        }
        .help("Configured workload roles on profile policy (Source: \(MetricProvenance.userConfigured.label))")
    }

    private func lastSuccessCell(_ row: ModelInventoryRow) -> some View {
        Group {
            if let date = row.lastSuccessAt {
                RelativeTime(date: date)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("—")
                    .foregroundStyle(.secondary)
            }
        }
        .help("Most recent successful Fleet execution (Source: \(MetricProvenance.fleetCalculated.label))")
    }

    // MARK: - Verification Banner

    private var latestVerificationBanner: (row: ModelInventoryRow, result: ExecutionVerification)? {
        guard let latest = verificationResults.max(by: { $0.value.verifiedAt < $1.value.verifiedAt }),
              let row = allRows.first(where: { $0.id == latest.key })
        else { return nil }
        return (row, latest.value)
    }

    private func verificationBannerView(_ row: ModelInventoryRow, _ result: ExecutionVerification) -> some View {
        HStack(spacing: 10) {
            Image(systemName: result.success ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .foregroundStyle(result.success ? .green : .red)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(result.success
                     ? "Verified \(row.displayName) on \(row.providerName)"
                     : "Verification failed for \(row.displayName) on \(row.providerName)")
                    .font(.callout.weight(.medium))
                HStack(spacing: 10) {
                    if let ttft = result.timeToFirstTokenMS {
                        Text("TTFT: \(formatMilliseconds(ttft))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    if let total = result.totalMS {
                        Text("Total: \(formatMilliseconds(total))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    if let error = result.error {
                        Text(error.message)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    ProvenanceTag(provenance: .locallyMeasured)
                }
            }
            Spacer()
            Button {
                verificationResults.removeValue(forKey: row.id)
            } label: {
                Image(systemName: "xmark")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss verification result")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background((result.success ? Color.green : Color.red).opacity(0.08))
    }

    // MARK: - Actions

    private func requestVerification(for row: ModelInventoryRow) {
        if row.isCloudProvider {
            pendingCloudVerify = row
        } else {
            runVerification(for: row)
        }
    }

    private func runVerification(for row: ModelInventoryRow) {
        verifyingRowIDs.insert(row.id)
        Task {
            let result = await center.verify(profileID: row.profileID, modelID: row.modelID)
            verificationResults[row.id] = result
            verifyingRowIDs.remove(row.id)
        }
    }

    private func copyModelID(_ modelID: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(modelID, forType: .string)
    }

    // MARK: - Data Preparation

    private var allRows: [ModelInventoryRow] {
        var profileByID: [String: ResourceProfileState] = [:]
        for p in snapshot.profiles { profileByID[p.id] = p }

        var providerByID: [String: ProviderDescriptor] = [:]
        for prov in snapshot.providers { providerByID[prov.id] = prov }

        var machineByID: [String: MachineResourceState] = [:]
        for m in snapshot.machines { machineByID[m.id] = m }

        var usageByKey: [String: [ResourceUsageRecord]] = [:]
        for record in snapshot.usage {
            let key = "\(record.profileID)::\(record.modelID)"
            usageByKey[key, default: []].append(record)
        }

        let now = snapshot.generatedAt

        return snapshot.allModels.map { model in
            let profileState = profileByID[model.profileID]
            let provider = profileState.flatMap { providerByID[$0.providerID] }
            let machineID = model.machineID ?? profileState?.profile.machineID
            let machine = machineID.flatMap { machineByID[$0] }
            let usage = usageByKey[model.id] ?? []

            let successful = usage.filter(\.success)
            let tpsSamples: [Double] = successful.compactMap { rec in
                guard let out = rec.outputTokens, let ms = rec.durationMS, ms > 0 else { return nil }
                return Double(out) / (ms / 1000.0)
            }
            let ttftSamples: [Double] = successful.compactMap(\.timeToFirstTokenMS)

            let costRecords = usage.filter { $0.costUSD != nil }
            let totalCostUSD: Double? = costRecords.isEmpty
                ? nil
                : costRecords.reduce(0.0) { $0 + ($1.costUSD ?? 0) }
            let costProvenance: MetricProvenance? = {
                guard !costRecords.isEmpty else { return nil }
                if costRecords.contains(where: { $0.costProvenance == .estimated }) {
                    return .estimated
                }
                if costRecords.allSatisfy({ $0.costProvenance == .providerReported }) {
                    return .providerReported
                }
                return .fleetCalculated
            }()

            let profileStatus = profileState?.effectiveStatus(now: now) ?? .unknown
            let roles = profileState?.profile.policy.roles ?? []
            let providerID = profileState?.providerID ?? "unknown"
            let providerName = provider?.displayName ?? providerID
            let profileName = profileState?.profile.displayName ?? model.profileID

            return ModelInventoryRow(
                id: model.id,
                profileID: model.profileID,
                modelID: model.modelID,
                displayName: model.displayName,
                providerID: providerID,
                providerName: providerName,
                profileName: profileName,
                profileStatus: profileStatus,
                isCloudProvider: provider?.category == .cloudAPI,
                machineID: machineID,
                machineLabel: machine?.name ?? machineID ?? "Cloud",
                isCloud: machineID == nil,
                capabilities: model.capabilities,
                capabilityProvenance: model.capabilityProvenance,
                contextWindow: model.contextWindow,
                availability: model.availability,
                medianTokensPerSecond: Self.median(tpsSamples),
                tokensPerSecondSampleCount: tpsSamples.count,
                medianTTFTMS: Self.median(ttftSamples),
                ttftSampleCount: ttftSamples.count,
                totalUsageCount: usage.count,
                successCount: successful.count,
                failureCount: usage.count - successful.count,
                totalCostUSD: totalCostUSD,
                costProvenance: costProvenance,
                rolesLabel: roles.map(\.label).joined(separator: ", "),
                lastSuccessAt: successful.map(\.at).max()
            )
        }
    }

    private var providerOptions: [(id: String, name: String)] {
        var seen: [String: String] = [:]
        for row in allRows {
            seen[row.providerID] = row.providerName
        }
        return seen.map { (id: $0.key, name: $0.value) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var filteredRows: [ModelInventoryRow] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allRows
            .filter { row in
                if hideUnavailable && (row.availability == .unavailable || row.availability == .incompatible) {
                    return false
                }
                if !availabilityFilter.matches(row.availability) {
                    return false
                }
                if let cap = selectedCapability, !row.capabilities.contains(cap) {
                    return false
                }
                if let provID = selectedProviderID, row.providerID != provID {
                    return false
                }
                if !query.isEmpty {
                    let haystack = [
                        row.displayName,
                        row.modelID,
                        row.providerName,
                        row.profileName,
                        row.machineLabel,
                        row.rolesLabel,
                        row.availability.label,
                        row.sortedCapabilities.map(\.shortLabel).joined(separator: " "),
                    ].joined(separator: " ").lowercased()
                    return haystack.contains(query)
                }
                return true
            }
            .sorted(using: sortOrder)
    }

    // MARK: - Helpers

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[mid - 1] + sorted[mid]) / 2.0
        }
        return sorted[mid]
    }

    private func formatMilliseconds(_ ms: Double) -> String {
        if ms >= 1000 {
            return String(format: "%.2f s", ms / 1000.0)
        }
        return String(format: "%.0f ms", ms)
    }

    private func providerTooltip(_ row: ModelInventoryRow) -> String {
        var text = "\(row.providerName) (\(row.profileName)) — Status: \(row.profileStatus.label)"
        if row.profileStatus == .stale {
            text += " (data is stale)"
        }
        return text
    }

    private func availabilityTooltip(_ row: ModelInventoryRow) -> String {
        var text = "Availability: \(row.availability.label)"
        if row.profileStatus == .stale {
            text += " · Profile is stale"
        }
        return text
    }

    private func verificationTooltip(_ result: ExecutionVerification) -> String {
        if result.success {
            let ttft = result.timeToFirstTokenMS.map { formatMilliseconds($0) } ?? "—"
            let total = result.totalMS.map { formatMilliseconds($0) } ?? "—"
            return "Verified (TTFT: \(ttft), Total: \(total))"
        }
        return "Verification failed: \(result.error?.message ?? "Unknown error")"
    }
}

// MARK: - Supporting Types

private enum AvailabilityFilter: String, CaseIterable, Identifiable {
    case all, verified, loaded, listed

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: "All"
        case .verified: "Verified"
        case .loaded: "Loaded"
        case .listed: "Listed"
        }
    }

    func matches(_ availability: ModelAvailability) -> Bool {
        switch self {
        case .all: true
        case .verified: availability == .executionVerified
        case .loaded: availability == .loaded
        case .listed: availability == .reachable || availability == .authenticated || availability == .installed
        }
    }
}

struct ModelInventoryRow: Identifiable, Hashable {
    var id: String
    var profileID: String
    var modelID: String
    var displayName: String
    var providerID: String
    var providerName: String
    var profileName: String
    var profileStatus: ResourceStatus
    var isCloudProvider: Bool
    var machineID: String?
    var machineLabel: String
    var isCloud: Bool
    var capabilities: Set<ModelCapability>
    var capabilityProvenance: MetricProvenance
    var contextWindow: Int?
    var availability: ModelAvailability
    var medianTokensPerSecond: Double?
    var tokensPerSecondSampleCount: Int
    var medianTTFTMS: Double?
    var ttftSampleCount: Int
    var totalUsageCount: Int
    var successCount: Int
    var failureCount: Int
    var totalCostUSD: Double?
    var costProvenance: MetricProvenance?
    var rolesLabel: String
    var lastSuccessAt: Date?

    var successRate: Double? {
        guard totalUsageCount > 0 else { return nil }
        return Double(successCount) / Double(totalUsageCount)
    }

    var sortedCapabilities: [ModelCapability] {
        ModelCapability.allCases.filter { capabilities.contains($0) }
    }

    // Non-optional sort keys for SwiftUI Table KeyPathComparator
    var sortContextWindow: Int { contextWindow ?? -1 }
    var sortTokensPerSecond: Double { medianTokensPerSecond ?? -1 }
    var sortTTFTMS: Double { medianTTFTMS ?? -1 }
    var sortSuccessRate: Double { successRate ?? -1 }
    var sortFailures: Int { totalUsageCount > 0 ? failureCount : -1 }
    var sortCostUSD: Double { totalCostUSD ?? -1 }
    var sortLastSuccess: Date { lastSuccessAt ?? .distantPast }

    var sortAvailabilityRank: Int {
        switch availability {
        case .unavailable: 0
        case .incompatible: 1
        case .installed: 2
        case .reachable: 3
        case .authenticated: 4
        case .loaded: 5
        case .executionVerified: 6
        }
    }
}

private extension ModelAvailability {
    var badgeColor: Color {
        switch self {
        case .executionVerified: .green
        case .loaded: .blue
        case .installed, .reachable, .authenticated: .secondary
        case .unavailable, .incompatible: .red
        }
    }
}

private extension ModelCapability {
    var shortLabel: String {
        switch self {
        case .generalChat: "Chat"
        case .coding: "Coding"
        case .reasoning: "Reasoning"
        case .toolCalling: "Tools"
        case .structuredOutput: "JSON"
        case .vision: "Vision"
        case .embedding: "Embed"
        }
    }
}
