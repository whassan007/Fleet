import FleetCore
import SwiftUI

/// Team destination ("Who's on your team and how good are they?").
/// Shows local machines and cloud specialists with availability, discovered models,
/// cost notes, and mission track records.
@MainActor
struct TeamView: View {
    @Environment(FleetStore.self) private var store

    private let gridColumns = [
        GridItem(.adaptive(minimum: 260), spacing: FleetTheme.Spacing.m)
    ]

    private var roster: [TeamMember] {
        store.teamRoster
    }

    private var localMachines: [TeamMember] {
        sortedMembers(roster.filter { $0.kind == .localMachine })
    }

    private var cloudSpecialists: [TeamMember] {
        sortedMembers(roster.filter { $0.kind == .cloudService })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.l) {
                SimplePageHeader(
                    title: "Team",
                    subtitle: "Who's on your team and how good are they?"
                ) {
                    refreshButton
                }

                if let message = store.commandMessage, message.kind == .error {
                    errorBannerCard(message: message.text)
                }

                if roster.isEmpty {
                    emptyRosterState
                } else {
                    kpiGrid

                    teamSection(
                        title: "Your machines",
                        subtitle: "Local hardware that runs models for free on your network.",
                        members: localMachines,
                        emptyMessage: "No local machines configured yet. Add a machine in Settings to run models for free."
                    )

                    teamSection(
                        title: "Cloud specialists",
                        subtitle: "Frontier cloud models billed per use and tracked against your budgets.",
                        members: cloudSpecialists,
                        emptyMessage: "No cloud specialists configured yet. Connect a cloud service in Settings."
                    )
                }

                explainerCard
            }
            .frame(maxWidth: 900, alignment: .leading)
            .padding(FleetTheme.Spacing.page)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Header Action

    private var refreshButton: some View {
        Button {
            Task { await store.refreshAll() }
        } label: {
            HStack(spacing: FleetTheme.Spacing.s) {
                if store.isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .accessibilityHidden(true)
                }
                Text(store.isRefreshing ? "Refreshing…" : "Refresh")
            }
        }
        .buttonStyle(.borderedProminent)
        .disabled(store.isRefreshing)
        .keyboardShortcut(.return, modifiers: .command)
        .help("Scan your machines and cloud specialists for current availability and models (⌘Return)")
        .accessibilityLabel(store.isRefreshing ? "Refreshing team members" : "Refresh Team")
        .accessibilityHint("Scans your local machines and cloud specialists for current availability and models")
    }

    // MARK: - Error Banner

    private func errorBannerCard(message: String) -> some View {
        FleetCard {
            HStack(alignment: .center, spacing: FleetTheme.Spacing.m) {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    StatusBadge("Error", status: .failure)
                    Text(message)
                        .font(FleetTheme.Typography.content)
                        .foregroundStyle(.primary)
                }
                .accessibilityElement(children: .combine)

                Spacer(minLength: FleetTheme.Spacing.m)

                Button("Dismiss") {
                    store.commandMessage = nil
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel("Dismiss error")
                .accessibilityHint("Clears the current error message")
            }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: - KPI Summary Row (Consistent across Simple views)

    private var kpiGrid: some View {
        let onlineMachines = localMachines.filter(\.isAvailable).count
        let connectedCloud = cloudSpecialists.filter(\.isAvailable).count
        let totalModels = Set(roster.flatMap(\.models)).count
        let columns = Array(
            repeating: GridItem(.flexible(minimum: 150), spacing: FleetTheme.Spacing.m),
            count: 3
        )

        return LazyVGrid(columns: columns, alignment: .leading, spacing: FleetTheme.Spacing.m) {
            kpiCard(
                title: "Machines online",
                value: "\(onlineMachines) / \(localMachines.count)",
                detail: "Free local compute on your hardware",
                badge: StatusBadge(
                    onlineMachines > 0 ? "Online" : "Offline",
                    status: onlineMachines > 0 ? .ok : .neutral
                )
            )

            kpiCard(
                title: "Cloud specialists",
                value: "\(connectedCloud) / \(cloudSpecialists.count)",
                detail: "Paid per use · tracked in Business",
                badge: StatusBadge(
                    connectedCloud > 0 ? "Connected" : "Offline",
                    status: connectedCloud > 0 ? .ok : .neutral
                )
            )

            kpiCard(
                title: "Discovered models",
                value: "\(totalModels)",
                detail: "Available across your machines and cloud",
                badge: StatusBadge(
                    totalModels > 0 ? "Ready" : "None found",
                    status: totalModels > 0 ? .ok : .neutral
                )
            )
        }
    }

    private func kpiCard(
        title: String,
        value: String,
        detail: String,
        badge: StatusBadge
    ) -> some View {
        FleetCard {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(FleetTheme.Typography.content.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: FleetTheme.Spacing.xs)
                badge
            }

            Text(value)
                .font(.title.weight(.bold))
                .foregroundStyle(.primary)

            Text(detail)
                .font(FleetTheme.Typography.meta)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Sections

    private func teamSection(
        title: String,
        subtitle: String,
        members: [TeamMember],
        emptyMessage: String
    ) -> some View {
        let availableCount = members.filter(\.isAvailable).count

        return FleetCard {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
                HStack(alignment: .firstTextBaseline, spacing: FleetTheme.Spacing.s) {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        Text(title)
                            .font(FleetTheme.Typography.sectionTitle)
                        Text(subtitle)
                            .font(FleetTheme.Typography.meta)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if !members.isEmpty {
                        StatusBadge(
                            "\(availableCount) of \(members.count) available",
                            status: availableCount > 0 ? .ok : .neutral
                        )
                    }
                }

                Divider()

                if members.isEmpty {
                    Text(emptyMessage)
                        .font(FleetTheme.Typography.content)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, FleetTheme.Spacing.xs)
                } else {
                    LazyVGrid(columns: gridColumns, alignment: .leading, spacing: FleetTheme.Spacing.m) {
                        ForEach(members) { member in
                            TeamMemberCard(member: member)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: - Empty State

    private var emptyRosterState: some View {
        FleetCard(padding: FleetTheme.Spacing.xl) {
            ContentUnavailableView {
                Label("No team members configured", systemImage: "person.3")
            } description: {
                Text("Connect local machines running Ollama, LM Studio, or MLX, or sign in to cloud specialists in Settings. You can also scan now for available team members.")
                    .font(FleetTheme.Typography.content)
            } actions: {
                HStack(spacing: FleetTheme.Spacing.s) {
                    Button("Scan for Team Members") {
                        Task { await store.refreshAll() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isRefreshing)
                    .accessibilityLabel("Scan for Team Members")
                    .accessibilityHint("Probes your local network and cloud accounts for available models")

                    SettingsLink {
                        Text("Open Team Settings…")
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Open Team Settings")
                    .accessibilityHint("Opens Fleet Settings to add or configure machines and cloud specialists")
                }
            }
            .frame(maxWidth: .infinity, minHeight: 220)
        }
    }

    // MARK: - Explainer

    private var explainerCard: some View {
        FleetCard {
            HStack(alignment: .firstTextBaseline, spacing: FleetTheme.Spacing.s) {
                Image(systemName: "info.circle")
                    .font(FleetTheme.Typography.content)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)

                Text("Local machines are free to run. Cloud specialists cost money per use; Fleet tracks it in Business.")
                    .font(FleetTheme.Typography.content)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Sorting

    /// Preserves the user's configured roster order from `store.teamRoster` while floating
    /// currently available team members ahead of offline ones.
    private func sortedMembers(_ members: [TeamMember]) -> [TeamMember] {
        members.enumerated().sorted { lhs, rhs in
            if lhs.element.isAvailable != rhs.element.isAvailable {
                return lhs.element.isAvailable && !rhs.element.isAvailable
            }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }
}

// MARK: - Team Member Card

@MainActor
private struct TeamMemberCard: View {
    let member: TeamMember
    @State private var showAllModels = false

    private var availabilityBadge: StatusBadge {
        if member.isAvailable {
            StatusBadge("Available", status: .ok)
        } else {
            StatusBadge("Offline", status: .neutral)
        }
    }

    private var topModelsSummary: String {
        guard !member.models.isEmpty else {
            return "No models discovered"
        }
        let topThree = Array(member.models.prefix(3))
        let extraCount = max(0, member.models.count - topThree.count)
        let joined = topThree.joined(separator: ", ")
        if extraCount > 0 {
            return "\(joined) (+\(extraCount) more)"
        }
        return joined
    }

    private var reportCardText: String {
        guard let card = member.reportCard, card.runs > 0 else {
            return "No track record yet"
        }
        let runsLabel = "\(card.runs) \(card.runs == 1 ? "run" : "runs")"
        let acceptancePct = Int(((card.acceptanceRate ?? 0) * 100).rounded())
        let acceptedLabel = "\(acceptancePct)% accepted"
        let costLabel = "avg \(FleetFormat.usd(card.avgCostUSD))"

        var parts = [runsLabel, acceptedLabel, costLabel]
        if let duration = card.avgDurationSeconds {
            parts.append("avg \(FleetFormat.duration(duration))")
        }
        return parts.joined(separator: " · ")
    }

    private var reportCardAccessibilityText: String {
        guard let card = member.reportCard, card.runs > 0 else {
            return "Track record: no runs recorded yet"
        }
        let runsLabel = "\(card.runs) \(card.runs == 1 ? "run" : "runs")"
        let acceptancePct = Int(((card.acceptanceRate ?? 0) * 100).rounded())
        var parts = [
            "Track record: \(runsLabel)",
            "\(acceptancePct) percent accepted",
            "average cost \(FleetFormat.usd(card.avgCostUSD))"
        ]
        if let duration = card.avgDurationSeconds {
            parts.append("average duration \(FleetFormat.duration(duration))")
        }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                HStack(alignment: .firstTextBaseline, spacing: FleetTheme.Spacing.s) {
                    Image(systemName: member.kind == .localMachine ? "desktopcomputer" : "cloud")
                        .font(FleetTheme.Typography.content)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)

                    Text(member.displayName)
                        .font(FleetTheme.Typography.cardTitle)
                        .lineLimit(1)

                    Spacer(minLength: FleetTheme.Spacing.xs)

                    availabilityBadge
                }

                Text(member.costNote)
                    .font(FleetTheme.Typography.content)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(member.displayName), \(member.isAvailable ? "Available" : "Offline"). \(member.costNote)")

            HStack(alignment: .firstTextBaseline, spacing: FleetTheme.Spacing.s) {
                Text(topModelsSummary)
                    .font(FleetTheme.Typography.content)
                    .foregroundStyle(member.models.isEmpty ? .tertiary : .primary)
                    .lineLimit(2)
                    .accessibilityLabel("Discovered models: \(topModelsSummary)")

                Spacer(minLength: FleetTheme.Spacing.xs)

                if !member.models.isEmpty {
                    Button("All Models") {
                        showAllModels = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel("Show all \(member.models.count) models for \(member.displayName)")
                    .accessibilityHint("Opens a list of all discovered models for \(member.displayName)")
                    .accessibilityIdentifier("team-all-models-\(member.id)")
                    .popover(isPresented: $showAllModels, arrowEdge: .bottom) {
                        allModelsPopover
                    }
                }
            }

            Divider()

            Text(reportCardText)
                .font(FleetTheme.Typography.content)
                .foregroundStyle(member.reportCard == nil ? .secondary : .primary)
                .accessibilityLabel(reportCardAccessibilityText)
        }
        .padding(FleetTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            .background,
            in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control)
        )
        .overlay(
            RoundedRectangle(cornerRadius: FleetTheme.Radius.control)
                .strokeBorder(.separator.opacity(0.4))
        )
        .accessibilityElement(children: .contain)
    }

    private var allModelsPopover: some View {
        let countText = "\(member.models.count) \(member.models.count == 1 ? "model" : "models")"

        return VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text("All Models · \(member.displayName)")
                    .font(FleetTheme.Typography.cardTitle)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text(countText)
                    .font(FleetTheme.Typography.meta)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("\(member.models.count) discovered \(member.models.count == 1 ? "model" : "models")")
                Button("Done") {
                    showAllModels = false
                }
                .buttonStyle(.borderless)
                .font(FleetTheme.Typography.meta)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close models list")
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    ForEach(member.models, id: \.self) { modelName in
                        Text(modelName)
                            .font(FleetTheme.Typography.content.monospaced())
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 2)
                            .accessibilityLabel("Model \(modelName)")
                            .accessibilityIdentifier("team-model-\(member.id)-\(modelName)")
                    }
                }
            }
            .frame(maxHeight: 260)
        }
        .padding(FleetTheme.Spacing.l)
        .frame(minWidth: 280, idealWidth: 340, maxWidth: 420)
    }
}
