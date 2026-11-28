import AppKit
import FleetCore
import SwiftUI

struct CloudServicesView: View {
    @Environment(FleetStore.self) private var store

    var body: some View {
        WorkspacePage(
            title: "Cloud Services & Budgets",
            subtitle: "Frontier provider authentication, monthly budgets, spend limits, and discovered models.",
            systemImage: "cloud"
        ) {
            summaryHeader
            ForEach(store.orderedCloudServices, id: \.0.id) { cfg, snap in
                CloudServiceCard(config: cfg, snapshot: snap)
            }
        }
    }

    private var summaryHeader: some View {
        let snaps = store.orderedCloudServices.compactMap(\.1)
        let totalPlan = store.config.cloudServices.reduce(0.0) { $0 + $1.monthlyPlanBudgetUSD }
        let totalExtra = store.config.cloudServices.reduce(0.0) { $0 + $1.additionalSpendLimitUSD }
        let totalFrontier = store.allFrontierCloudModels.count
        let totalTokens = snaps.reduce(Int64(0)) { $0 + $1.totalInputTokens + $1.totalOutputTokens }

        return AdaptiveGrid(minColumnWidth: 190, maxColumns: 4) {
            MetricTile(title: "Monthly Plans", value: "$\(Int(totalPlan))", status: .neutral, systemImage: "creditcard")
            MetricTile(title: "Extra Limit", value: "+$\(Int(totalExtra))", status: .neutral, systemImage: "plus.circle")
            MetricTile(title: "Frontier Models", value: "\(totalFrontier)", status: totalFrontier > 0 ? .ok : .neutral, systemImage: "sparkles")
            MetricTile(title: "Tokens Tracked", value: formatTokens(totalTokens), status: .neutral, systemImage: "gauge.with.dots.needle.67percent")
        }
    }

    private func formatTokens(_ n: Int64) -> String {
        if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
        if n >= 1_000 { return String(format: "%.1fk", Double(n) / 1_000) }
        return "\(n)"
    }
}

struct CloudServiceCard: View {
    @Environment(FleetStore.self) private var store
    var config: CloudServicePlanConfig
    var snapshot: CloudServiceSnapshot?

    @State private var planDraft: Double = 0
    @State private var extraDraft: Double = 0
    @State private var initialized = false

    private var isAuthenticated: Bool { snapshot?.isAuthenticated ?? false }

    var body: some View {
        SectionCard(
            title: config.displayName,
            subtitle: "\(config.planName) · \(snapshot?.authSourceDescription ?? "Checking…")",
            systemImage: "cloud.fill",
            statusBadge: (isAuthenticated ? "Authenticated" : "Sign-in needed", isAuthenticated ? .ok : .warning)
        ) {
            StatusBadge(
                "$\(Int(config.monthlyPlanBudgetUSD)) plan" + (config.additionalSpendLimitUSD > 0 ? " + $\(Int(config.additionalSpendLimitUSD)) limit" : ""),
                status: .attention,
                systemImage: "creditcard"
            )
        } content: {
            AdaptiveActionRow {
                Button { store.openCloudWebLogin(config) } label: {
                    Label("Sign In via Weblink", systemImage: "safari")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .help("Open web sign-in page for \(config.displayName)")
                .accessibilityLabel("Sign in to \(config.displayName) via weblink")

                Button { store.openCloudBillingPortal(config) } label: {
                    Label("Billing & Spend", systemImage: "dollarsign.circle")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Open billing and spend portal for \(config.displayName)")
                .accessibilityLabel("Open billing portal for \(config.displayName)")

                Button { store.revealCloudConfigFile(config) } label: {
                    Label("Open Config File", systemImage: "doc.text")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Reveal local config file for \(config.displayName)")
                .accessibilityLabel("Open config file for \(config.displayName)")

                HStack(spacing: FleetTheme.Spacing.xs) {
                    Text("Plan $").workspaceFont(.secondary).foregroundStyle(.secondary)
                    TextField("Plan", value: $planDraft, format: .number)
                        .frame(minWidth: 52, maxWidth: 72)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("\(config.displayName) monthly plan budget in USD")
                    Text("Extra $").workspaceFont(.secondary).foregroundStyle(.secondary)
                    TextField("Extra", value: $extraDraft, format: .number)
                        .frame(minWidth: 52, maxWidth: 72)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("\(config.displayName) additional spend limit in USD")
                    Button("Save") {
                        store.updateCloudBudget(id: config.id, monthlyPlanUSD: planDraft, additionalLimitUSD: extraDraft)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Save budget limits for \(config.displayName)")
                    .accessibilityLabel("Save budget for \(config.displayName)")
                }
            }

            if let snap = snapshot {
                AdaptiveSplit(narrowBehavior: .stack(minSideBySideWidth: 620), spacing: FleetTheme.Spacing.m) {
                    MeterBar(
                        label: "Budget Ceiling ($\(String(format: "%.0f", snap.totalBudgetCeilingUSD)))",
                        fraction: snap.budgetUtilizationFraction,
                        detail: String(format: "$%.2f used · $%.2f left", snap.estimatedPlanSpendUSD + snap.estimatedExtraSpendUSD, snap.remainingBudgetUSD)
                    )
                } secondary: {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        Text("Token Spend").workspaceFont(.secondary).foregroundStyle(.secondary)
                        Text("In: \(snap.totalInputTokens.formatted()) · Out: \(snap.totalOutputTokens.formatted()) · Cache: \(snap.totalCachedTokens.formatted())")
                            .workspaceFont(.numeric)
                    }
                }

                if !snap.discoveredModels.isEmpty {
                    DisclosureGroup("Available Frontier Models (\(snap.discoveredModels.count))") {
                        AdaptiveGrid(minColumnWidth: 220, spacing: FleetTheme.Spacing.s) {
                            ForEach(snap.discoveredModels) { m in
                                HStack(spacing: FleetTheme.Spacing.s) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(m.displayName)
                                            .workspaceFont(.monoSmall)
                                            .lineLimit(1)
                                        if m.inputTokensUsed + m.outputTokensUsed > 0 {
                                            Text("In \(m.inputTokensUsed.formatted()) · Out \(m.outputTokensUsed.formatted())")
                                                .workspaceFont(.metadata)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    if m.isActiveDefault {
                                        StatusBadge("Default", status: .ok)
                                    }
                                }
                                .padding(FleetTheme.Spacing.s)
                                .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                            }
                        }
                        .padding(.top, FleetTheme.Spacing.s)
                    }
                    .workspaceFont(.bodyEmphasis)
                }
            }
        }
        .onAppear {
            if !initialized {
                planDraft = config.monthlyPlanBudgetUSD
                extraDraft = config.additionalSpendLimitUSD
                initialized = true
            }
        }
    }
}
