import FleetCore
import SwiftUI

struct AddResourceWizard: View {
    @Environment(FleetStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private enum WizardStep: Int, CaseIterable, Identifiable {
        case selectPlatform = 1
        case connect = 2
        case discover = 3
        case verify = 4
        case activate = 5

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .selectPlatform: "Platform"
            case .connect: "Connect"
            case .discover: "Discover"
            case .verify: "Verify"
            case .activate: "Activate"
            }
        }
    }

    @State private var step: WizardStep = .selectPlatform

    // Step 1: Select platform
    @State private var searchText = ""
    @State private var selectedProvider: ProviderDescriptor?
    @State private var isScanningCandidates = false
    @State private var discoveredCandidates: [ConnectionProfile] = []
    @State private var hasScannedCandidates = false

    // Step 2: Connect
    @State private var profileID = ""
    @State private var profileOrigin = "user"
    @State private var displayName = ""
    @State private var baseURL = ""
    @State private var secret = ""
    @State private var executablePath = ""
    @State private var selectedMachineID: String? = nil
    @State private var quotaScope = ""
    @State private var showAdvancedConnect = false

    // Step 3: Discover
    @State private var isDiscovering = false
    @State private var discoveryResult: DiscoveryResult?

    // Step 4: Verify
    @State private var selectedVerifyModelID = ""
    @State private var showPaidVerifyConfirmation = false
    @State private var isVerifying = false
    @State private var verificationResult: ExecutionVerification?

    // Step 5: Activate / Policy
    @State private var restrictToProjects = false
    @State private var allowedProjectsText = ""
    @State private var selectedRoles: Set<WorkloadRole> = []
    @State private var monthlySpendCapText = ""
    @State private var maxConcurrencyText = ""
    @State private var fallbackRankText = ""
    @State private var localOnly = false
    @State private var isActivating = false
    @State private var activationError: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            stepContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer
        }
        .frame(width: 720, height: 560)
        .onDisappear {
            secret = ""
        }
        .confirmationDialog(
            "Run 1-token test?",
            isPresented: $showPaidVerifyConfirmation,
            titleVisibility: .visible
        ) {
            Button("Run test") {
                runExecutionVerification()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This sends one tiny request (max 1 output token) and may incur a small charge.")
        }
    }

    // MARK: - Header & Step Indicator

    private var header: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add Resource")
                        .font(.title3.weight(.semibold))
                    if let provider = selectedProvider, step != .selectPlatform {
                        Text(provider.displayName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text("Step \(step.rawValue) of \(WizardStep.allCases.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 0) {
                ForEach(WizardStep.allCases) { s in
                    let isCurrent = s == step
                    let isCompleted = s.rawValue < step.rawValue
                    HStack(spacing: 6) {
                        ZStack {
                            Circle()
                                .fill(isCurrent ? Color.accentColor : isCompleted ? Color.green : Color.secondary.opacity(0.2))
                                .frame(width: 22, height: 22)
                            if isCompleted {
                                Image(systemName: "checkmark")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .accessibilityHidden(true)
                            } else {
                                Text("\(s.rawValue)")
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(isCurrent ? .white : .secondary)
                            }
                        }
                        Text(s.title)
                            .font(.caption.weight(isCurrent ? .semibold : .regular))
                            .foregroundStyle(isCurrent ? .primary : .secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Step \(s.rawValue): \(s.title)\(isCurrent ? ", current" : isCompleted ? ", completed" : "")")

                    if s != WizardStep.allCases.last {
                        Rectangle()
                            .fill(isCompleted ? Color.green.opacity(0.6) : Color.secondary.opacity(0.2))
                            .frame(height: 1)
                            .padding(.horizontal, 8)
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - Step Router

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .selectPlatform:
            selectPlatformStep
        case .connect:
            connectStep
        case .discover:
            discoverStep
        case .verify:
            verifyStep
        case .activate:
            activateStep
        }
    }

    // MARK: - Step 1: Select Platform

    private var filteredProviders: [ProviderDescriptor] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return ProviderCatalog.builtIn }
        return ProviderCatalog.builtIn.filter { p in
            p.displayName.lowercased().contains(query)
                || p.summary.lowercased().contains(query)
                || p.id.lowercased().contains(query)
                || p.category.label.lowercased().contains(query)
        }
    }

    private var selectPlatformStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Search field
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField("Search platforms (OpenAI, Ollama, Claude Code…)", text: $searchText)
                        .textFieldStyle(.plain)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("Clear search")
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))

                // Top row: Discover automatically + Custom OpenAI-compatible
                HStack(alignment: .top, spacing: 12) {
                    discoverAutomaticallyCard
                    customOpenAICard
                }

                // Discovered candidates list
                if isScanningCandidates {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Scanning local servers and installed CLIs…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
                } else if hasScannedCandidates {
                    discoveredCandidatesSection
                }

                // Grouped provider catalog
                let categories = ProviderCategory.allCases.filter { cat in
                    filteredProviders.contains { $0.category == cat }
                }

                if categories.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text("No matching platforms")
                            .font(.headline)
                        Text("Try a different search or choose Custom OpenAI-compatible.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                } else {
                    ForEach(categories, id: \.self) { category in
                        let items = filteredProviders.filter { $0.category == category }
                        VStack(alignment: .leading, spacing: 8) {
                            Text(category.label)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 205), spacing: 10)], spacing: 10) {
                                ForEach(items) { provider in
                                    providerCard(provider)
                                }
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private var discoverAutomaticallyCard: some View {
        Button {
            runCandidateScan()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.title2)
                    .foregroundStyle(.blue)
                    .frame(width: 32)
                    .accessibilityLabel("Discover automatically")
                VStack(alignment: .leading, spacing: 3) {
                    Text("Discover automatically")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text("Scan for local servers (Ollama, LM Studio, MLX) and installed coding CLIs.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.blue.opacity(0.25), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(isScanningCandidates)
    }

    private var customOpenAICard: some View {
        Button {
            if let custom = ProviderCatalog.builtIn.first(where: { $0.id == "openai-compatible" }) {
                selectProvider(custom)
                step = .connect
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "link.badge.plus")
                    .font(.title2)
                    .foregroundStyle(.purple)
                    .frame(width: 32)
                    .accessibilityLabel("Custom OpenAI-compatible")
                VStack(alignment: .leading, spacing: 3) {
                    Text("Custom OpenAI-compatible")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text("Connect any server speaking /v1/models and /v1/chat/completions.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.purple.opacity(0.25), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var discoveredCandidatesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Discovered candidates")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                ProvenanceTag(provenance: .locallyMeasured)
            }

            if discoveredCandidates.isEmpty {
                Text("No new local servers or CLIs were found on this machine.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(discoveredCandidates) { candidate in
                    let provider = ProviderCatalog.builtIn.first { $0.id == candidate.providerID }
                    HStack(spacing: 10) {
                        Image(systemName: provider?.symbol ?? "server.rack")
                            .foregroundStyle(.blue)
                            .frame(width: 22)
                            .accessibilityLabel(provider?.displayName ?? candidate.providerID)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(candidate.displayName)
                                .font(.callout.weight(.medium))
                            Text(candidate.baseURL ?? candidate.executablePath ?? candidate.providerID)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button("Add") {
                            prefillAndJumpToVerify(candidate)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding(8)
                    .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    private func providerCard(_ provider: ProviderDescriptor) -> some View {
        let isSelected = selectedProvider?.id == provider.id
        let orderedCaps = sortedCapabilities(provider.capabilities)
        return Button {
            selectProvider(provider)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: provider.symbol)
                        .font(.title3)
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                        .frame(width: 24)
                        .accessibilityLabel(provider.displayName)
                    Text(provider.displayName)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color.accentColor)
                            .accessibilityLabel("Selected")
                    }
                }

                if !provider.summary.isEmpty {
                    Text(provider.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !orderedCaps.isEmpty {
                    WizardWrapLayout(spacing: 4) {
                        ForEach(orderedCaps, id: \.self) { cap in
                            Chip(text: capabilityShortLabel(cap), color: .secondary)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Step 2: Connect

    private var needsBaseURL: Bool {
        guard let provider = selectedProvider else { return false }
        switch provider.category {
        case .cloudAPI, .localInference, .remoteInference, .custom:
            return true
        case .codingAgent, .machine:
            return provider.defaultBaseURL != nil
        }
    }

    private var urlValidation: (isValid: Bool, errorText: String?, warningText: String?) {
        guard needsBaseURL else { return (true, nil, nil) }
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return (false, "Base URL is required.", nil)
        }
        switch ResourceHTTP.validateEndpoint(trimmed) {
        case .failure(let err):
            return (false, err.message, nil)
        case .success(let url):
            if url.scheme?.lowercased() == "http" {
                let host = url.host ?? ""
                if !ResourceHTTP.isPrivateHost(host) {
                    return (
                        false,
                        "Plain http:// is only accepted for private-network hosts (localhost, LAN, Tailscale). Use https:// for public hosts.",
                        nil
                    )
                }
                return (true, nil, "Plain http is only accepted for private-network hosts.")
            }
            return (true, nil, nil)
        }
    }

    private var connectStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let provider = selectedProvider {
                    // Display name
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Display name")
                            .font(.subheadline.weight(.medium))
                        TextField("e.g. \(provider.displayName)", text: $displayName)
                            .textFieldStyle(.roundedBorder)
                    }
                    .padding(14)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))

                    // Base URL
                    if needsBaseURL {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Base URL")
                                .font(.subheadline.weight(.medium))
                            TextField(provider.defaultBaseURL ?? "https://api.example.com", text: $baseURL)
                                .textFieldStyle(.roundedBorder)
                                .font(.body.monospaced())

                            if let err = urlValidation.errorText {
                                Label(err, systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            } else if let warn = urlValidation.warningText {
                                Label(warn, systemImage: "info.circle")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            } else {
                                Text("Plain http is only accepted for private-network hosts; public hosts require https.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(14)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
                    }

                    // Authentication
                    if provider.auth == .apiKey || provider.auth == .bearerToken {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(provider.auth == .apiKey ? "API Key" : "Bearer Token (optional)")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Label("Keychain", systemImage: "lock.shield")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            SecureField(
                                provider.auth == .apiKey ? "Paste your API key" : "Optional bearer token",
                                text: $secret
                            )
                            .textFieldStyle(.roundedBorder)
                            Text("Stored in the macOS Keychain and never written to disk or logs.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
                    } else if provider.auth == .cliLogin {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Executable path (optional)")
                                .font(.subheadline.weight(.medium))
                            TextField("Auto-detected from PATH", text: $executablePath)
                                .textFieldStyle(.roundedBorder)
                                .font(.body.monospaced())
                            Label("Uses the CLI's existing sign-in.", systemImage: "person.badge.key")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
                    }

                    // Machine picker for local / remote inference / machine / custom
                    if provider.category == .localInference
                        || provider.category == .remoteInference
                        || provider.category == .machine
                        || provider.category == .custom
                    {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Host machine")
                                .font(.subheadline.weight(.medium))
                            Picker("Host machine", selection: $selectedMachineID) {
                                Text("None / Cloud").tag(String?.none)
                                ForEach(store.config.hosts) { host in
                                    Text(host.name).tag(Optional(host.id))
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            Text("Link this endpoint to a machine in your fleet topology.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
                    }

                    // Advanced: quota scope
                    DisclosureGroup("Advanced", isExpanded: $showAdvancedConnect) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Quota scope (optional)")
                                .font(.subheadline.weight(.medium))
                            TextField("e.g. org-acme-prod", text: $quotaScope)
                                .textFieldStyle(.roundedBorder)
                            Text("Accounts in the same organization share a scope so capacity is counted once.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 8)
                    }
                    .padding(14)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(20)
        }
    }

    // MARK: - Step 3: Discover

    private var hasObservedConcurrencyLimit: Bool {
        guard let obs = discoveryResult?.observations else { return false }
        return obs.contains {
            ($0.metric == ResourceMetricName.requestsLimit || $0.metric.contains("concurrency"))
                && $0.value != nil
                && $0.provenance != .unsupported
        }
    }

    private var discoverStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Discovery")
                        .font(.headline)
                    Spacer()
                    Button {
                        runDiscovery()
                    } label: {
                        Label("Retry", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isDiscovering)
                }

                if isDiscovering {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("Connecting and discovering models and capabilities…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
                } else if let result = discoveryResult {
                    // Summary card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            ResourceStatusBadge(status: result.status)
                            if result.status == .stale {
                                Chip(text: "Stale data", color: .orange, systemImage: "clock.badge.exclamationmark")
                            }
                            if let account = result.accountLabel, !account.isEmpty {
                                Label(account, systemImage: "person.circle")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            HStack(spacing: 6) {
                                Text(String(format: "%.0f ms", result.durationMS))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                ProvenanceTag(provenance: .locallyMeasured)
                            }
                        }

                        if let error = result.error {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.red)
                                    .accessibilityLabel("Error")
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(error.kind.rawValue)
                                        .font(.caption.weight(.semibold).monospaced())
                                        .foregroundStyle(.red)
                                    Text(error.message)
                                        .font(.callout)
                                        .foregroundStyle(.primary)
                                }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .padding(14)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))

                    // Models card
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Models")
                                .font(.subheadline.weight(.semibold))
                            if result.models.isEmpty {
                                Text("—")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("\(result.models.count)")
                                    .font(.caption.monospacedDigit().weight(.medium))
                                ProvenanceTag(provenance: selectedProvider?.category == .codingAgent ? .locallyMeasured : .providerReported)
                            }
                            Spacer()
                        }

                        if result.models.isEmpty {
                            Text("No models were enumerated by this provider.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            let shown = Array(result.models.prefix(20))
                            VStack(spacing: 4) {
                                ForEach(shown) { model in
                                    HStack {
                                        Text(model.displayName)
                                            .font(.callout.monospaced())
                                            .lineLimit(1)
                                        Spacer()
                                        Chip(text: model.availability.label, color: availabilityColor(model.availability))
                                    }
                                    .padding(.vertical, 3)
                                    if model.id != shown.last?.id {
                                        Divider()
                                    }
                                }
                            }
                            if result.models.count > 20 {
                                Text("…and \(result.models.count - 20) more")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 2)
                            }
                        }
                    }
                    .padding(14)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))

                    // Observations card
                    if !result.observations.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Observations")
                                .font(.subheadline.weight(.semibold))
                            ForEach(result.observations) { obs in
                                HStack(spacing: 8) {
                                    Text(obs.metric)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    if obs.isStale() {
                                        Chip(text: "Stale", color: .orange, systemImage: "clock.badge.exclamationmark")
                                    }
                                    Text(formattedObservationValue(obs))
                                        .font(.callout.monospacedDigit())
                                        .foregroundStyle(obs.provenance == .unsupported ? .secondary : .primary)
                                    ProvenanceTag(provenance: obs.provenance)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                        .padding(14)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
                    }

                    // Manual input only for things not discovered
                    if !hasObservedConcurrencyLimit {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Max concurrent requests (optional)")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                ProvenanceTag(provenance: .userConfigured)
                            }
                            TextField("Leave empty for no Fleet-imposed limit", text: $maxConcurrencyText)
                                .textFieldStyle(.roundedBorder)
                            Text("Concurrency limit was not reported by the provider. You can optionally set one here.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
                    }
                } else {
                    Text("Click Retry to run discovery.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(20)
        }
        .onAppear {
            if discoveryResult == nil && !isDiscovering {
                runDiscovery()
            }
        }
    }

    // MARK: - Step 4: Verify

    private var isCLIProvider: Bool {
        selectedProvider?.category == .codingAgent || selectedProvider?.adapterID == "cli"
    }

    private var verifyStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Verification checklist")
                        .font(.headline)
                    Spacer()
                    if let status = discoveryResult?.status {
                        ResourceStatusBadge(status: status)
                    }
                }

                if isDiscovering {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Checking connection…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
                } else {
                    let result = discoveryResult
                    let connectivityOK = result != nil
                        && result?.status != .offline
                        && result?.status != .unknown
                        && result?.error?.kind != .unreachable
                        && result?.error?.kind != .timeout
                        && result?.error?.kind != .tlsFailure
                        && result?.error?.kind != .invalidEndpoint

                    let authOK = result != nil
                        && result?.status != .authRequired
                        && result?.error?.kind != .authFailed
                        && result?.error?.kind != .forbidden

                    let apiCompatOK = (result?.models.isEmpty == false)
                        || (isCLIProvider && connectivityOK && result?.status != .unsupported)

                    let modelCount = result?.models.count ?? 0

                    VStack(spacing: 0) {
                        checklistRow(
                            title: "Connectivity",
                            passed: connectivityOK,
                            detail: connectivityOK ? "Reachable" : (result?.error?.message ?? "Offline or unreachable")
                        )
                        Divider()
                        checklistRow(
                            title: "Authentication",
                            passed: authOK,
                            detail: authOK ? (result?.accountLabel ?? "Accepted") : (result?.error?.message ?? "Sign-in or key required")
                        )
                        Divider()
                        checklistRow(
                            title: "API compatibility",
                            passed: apiCompatOK,
                            detail: apiCompatOK ? (isCLIProvider ? "CLI detected" : "Compatible response") : "No compatible models or CLI found"
                        )
                        Divider()
                        HStack(spacing: 10) {
                            Image(systemName: modelCount > 0 ? "checkmark.circle.fill" : "minus.circle")
                                .foregroundStyle(modelCount > 0 ? .green : .secondary)
                                .accessibilityLabel(modelCount > 0 ? "Passed" : "Not available")
                            Text("Model discovery")
                                .font(.callout.weight(.medium))
                            Spacer()
                            if modelCount > 0 {
                                Text("\(modelCount) discovered")
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                ProvenanceTag(provenance: isCLIProvider ? .locallyMeasured : .providerReported)
                            } else {
                                Text("Not exposed")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                ProvenanceTag(provenance: .unsupported)
                            }
                        }
                        .padding(12)
                    }
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
                }

                // Optional execution test
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Execution (optional)")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        if isCLIProvider {
                            Chip(text: "Verified on first real task", color: .secondary, systemImage: "terminal")
                        }
                    }

                    if isCLIProvider {
                        Text("Coding CLIs are verified on their first real task rather than a 1-token API probe.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        let models = discoveryResult?.models ?? []
                        HStack(spacing: 10) {
                            if !models.isEmpty {
                                Picker("Model", selection: $selectedVerifyModelID) {
                                    ForEach(models) { m in
                                        Text(m.displayName).tag(m.modelID)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: .infinity)
                            } else {
                                TextField("Model ID to test", text: $selectedVerifyModelID)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.body.monospaced())
                            }

                            Button {
                                if selectedProvider?.category == .cloudAPI {
                                    showPaidVerifyConfirmation = true
                                } else {
                                    runExecutionVerification()
                                }
                            } label: {
                                if isVerifying {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Label("Run 1-token test", systemImage: "play.fill")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isVerifying || selectedVerifyModelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        if let v = verificationResult {
                            HStack(spacing: 10) {
                                Image(systemName: v.success ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                    .foregroundStyle(v.success ? .green : .red)
                                    .accessibilityLabel(v.success ? "Verification succeeded" : "Verification failed")
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(v.success ? "1-token test succeeded" : "1-token test failed")
                                        .font(.callout.weight(.medium))
                                    if let err = v.error {
                                        Text(err.message)
                                            .font(.caption)
                                            .foregroundStyle(.red)
                                    }
                                }
                                Spacer()
                                if let ttft = v.timeToFirstTokenMS {
                                    HStack(spacing: 4) {
                                        Text(String(format: "TTFT %.0f ms", ttft))
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                        ProvenanceTag(provenance: .locallyMeasured)
                                    }
                                } else if let total = v.totalMS {
                                    HStack(spacing: 4) {
                                        Text(String(format: "%.0f ms", total))
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                        ProvenanceTag(provenance: .locallyMeasured)
                                    }
                                }
                            }
                            .padding(10)
                            .background(
                                (v.success ? Color.green : Color.red).opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                        }
                    }
                }
                .padding(14)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(20)
        }
        .onAppear {
            if discoveryResult == nil && !isDiscovering {
                runDiscovery()
            } else if selectedVerifyModelID.isEmpty, let first = discoveryResult?.models.first {
                selectedVerifyModelID = first.modelID
            }
        }
    }

    private func checklistRow(title: String, passed: Bool, detail: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: passed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(passed ? .green : .orange)
                .accessibilityLabel(passed ? "Passed" : "Needs attention")
            Text(title)
                .font(.callout.weight(.medium))
            Spacer()
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(12)
    }

    // MARK: - Step 5: Activate

    private var activateStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let activationError {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.octagon.fill")
                            .foregroundStyle(.red)
                            .accessibilityLabel("Activation error")
                        Text(activationError)
                            .font(.callout)
                            .foregroundStyle(.red)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                }

                // Project scope
                VStack(alignment: .leading, spacing: 8) {
                    Text("Availability")
                        .font(.subheadline.weight(.semibold))
                    Picker("Project scope", selection: $restrictToProjects) {
                        Text("Enabled globally (all projects)").tag(false)
                        Text("Restricted to specific projects").tag(true)
                    }
                    .pickerStyle(.radioGroup)

                    if restrictToProjects {
                        TextField("Comma-separated project IDs or names", text: $allowedProjectsText)
                            .textFieldStyle(.roundedBorder)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))

                // Workload roles
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Workload roles")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(selectedRoles.isEmpty ? "Any role" : "\(selectedRoles.count) selected")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    WizardWrapLayout(spacing: 6) {
                        ForEach(WorkloadRole.allCases, id: \.self) { role in
                            let on = selectedRoles.contains(role)
                            Button {
                                if on { selectedRoles.remove(role) } else { selectedRoles.insert(role) }
                            } label: {
                                Text(role.label)
                                    .font(.caption.weight(on ? .semibold : .regular))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(
                                        on ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.12),
                                        in: Capsule()
                                    )
                                    .foregroundStyle(on ? Color.accentColor : .primary)
                                    .overlay(
                                        Capsule().strokeBorder(on ? Color.accentColor : Color.clear, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(14)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))

                // Guardrails: spend cap, concurrency, fallback rank, local-only
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Policy & guardrails")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        ProvenanceTag(provenance: .userConfigured)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Monthly spend cap (USD, optional)")
                            .font(.caption.weight(.medium))
                        TextField("Empty = none", text: $monthlySpendCapText)
                            .textFieldStyle(.roundedBorder)
                        Text("Fleet will stop scheduling here when known spend reaches this cap. Fleet never raises it automatically.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Max concurrency (optional)")
                                .font(.caption.weight(.medium))
                            TextField("Empty = none", text: $maxConcurrencyText)
                                .textFieldStyle(.roundedBorder)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Fallback rank (optional)")
                                .font(.caption.weight(.medium))
                            TextField("e.g. 1, 2, 3", text: $fallbackRankText)
                                .textFieldStyle(.roundedBorder)
                        }
                    }

                    Toggle("Local-only (data never leaves the local network)", isOn: $localOnly)
                        .font(.callout)
                }
                .padding(14)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(20)
        }
    }

    // MARK: - Footer Navigation

    private var isCurrentStepValid: Bool {
        switch step {
        case .selectPlatform:
            return selectedProvider != nil
        case .connect:
            guard let provider = selectedProvider else { return false }
            guard !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
            guard urlValidation.isValid else { return false }
            if provider.auth == .apiKey {
                return !secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            return true
        case .discover:
            return !isDiscovering && discoveryResult != nil
        case .verify:
            return !isDiscovering && !isVerifying
        case .activate:
            guard !isActivating else { return false }
            let capTrim = monthlySpendCapText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !capTrim.isEmpty {
                guard let v = Double(capTrim), v > 0 else { return false }
            }
            let concTrim = maxConcurrencyText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !concTrim.isEmpty {
                guard let v = Int(concTrim), v > 0 else { return false }
            }
            let rankTrim = fallbackRankText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !rankTrim.isEmpty {
                guard Int(rankTrim) != nil else { return false }
            }
            return true
        }
    }

    private var footer: some View {
        HStack {
            Button("Cancel") {
                secret = ""
                dismiss()
            }
            .keyboardShortcut(.cancelAction)

            Spacer()

            if step != .selectPlatform {
                Button("Back") {
                    if let prev = WizardStep(rawValue: step.rawValue - 1) {
                        step = prev
                    }
                }
                .disabled(isActivating)
            }

            if step == .activate {
                Button {
                    activateProfile()
                } label: {
                    if isActivating {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Activate")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!isCurrentStepValid)
                .keyboardShortcut(.defaultAction)
            } else {
                Button("Next") {
                    advanceStep()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!isCurrentStepValid)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: - Actions & Draft Building

    private func selectProvider(_ provider: ProviderDescriptor) {
        let changed = selectedProvider?.id != provider.id
        selectedProvider = provider
        if changed {
            let shortID = String(UUID().uuidString.prefix(8)).lowercased()
            profileID = "\(provider.id)-\(shortID)"
            profileOrigin = "user"
            displayName = provider.displayName
            baseURL = provider.defaultBaseURL ?? ""
            secret = ""
            executablePath = ""
            selectedMachineID = nil
            quotaScope = ""
            discoveryResult = nil
            verificationResult = nil
            selectedVerifyModelID = ""
            localOnly = provider.category == .localInference
        }
    }

    private func prefillAndJumpToVerify(_ candidate: ConnectionProfile) {
        selectedProvider = ProviderCatalog.builtIn.first { $0.id == candidate.providerID }
            ?? ProviderCatalog.builtIn.first { $0.id == "openai-compatible" }
        profileID = candidate.id
        profileOrigin = candidate.origin
        displayName = candidate.displayName
        baseURL = candidate.baseURL ?? ""
        executablePath = candidate.executablePath ?? ""
        selectedMachineID = candidate.machineID
        quotaScope = candidate.quotaScope ?? ""
        secret = ""
        discoveryResult = nil
        verificationResult = nil
        selectedVerifyModelID = ""
        localOnly = candidate.policy.localOnly
        step = .verify
        runDiscovery()
    }

    private func advanceStep() {
        guard let next = WizardStep(rawValue: step.rawValue + 1) else { return }
        if next == .discover {
            discoveryResult = nil
            verificationResult = nil
        }
        step = next
    }

    private var secretOrNil: String? {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func buildDraftProfile() -> ConnectionProfile {
        let providerID = selectedProvider?.id ?? "openai-compatible"
        let id = profileID.isEmpty ? "\(providerID)-\(String(UUID().uuidString.prefix(8)).lowercased())" : profileID
        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedExec = executablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedScope = quotaScope.trimmingCharacters(in: .whitespacesAndNewlines)

        let projects: [String] = restrictToProjects
            ? allowedProjectsText
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            : []

        let spendCap = Double(monthlySpendCapText.trimmingCharacters(in: .whitespacesAndNewlines))
        let maxConc = Int(maxConcurrencyText.trimmingCharacters(in: .whitespacesAndNewlines))
        let rank = Int(fallbackRankText.trimmingCharacters(in: .whitespacesAndNewlines))

        let policy = ResourcePolicy(
            monthlySpendCapUSD: spendCap,
            maxConcurrency: maxConc,
            allowedProjects: projects,
            roles: WorkloadRole.allCases.filter { selectedRoles.contains($0) },
            fallbackRank: rank,
            localOnly: localOnly,
            paused: false
        )

        return ConnectionProfile(
            id: id,
            providerID: providerID,
            displayName: trimmedName.isEmpty ? (selectedProvider?.displayName ?? providerID) : trimmedName,
            baseURL: needsBaseURL && !trimmedURL.isEmpty ? trimmedURL : nil,
            machineID: selectedMachineID,
            credentialRef: nil,
            executablePath: trimmedExec.isEmpty ? nil : trimmedExec,
            quotaScope: trimmedScope.isEmpty ? nil : trimmedScope,
            enabled: true,
            policy: policy,
            origin: profileOrigin
        )
    }

    private func runCandidateScan() {
        isScanningCandidates = true
        Task {
            let found = await store.resources.discoverCandidates()
            discoveredCandidates = found
            hasScannedCandidates = true
            isScanningCandidates = false
        }
    }

    private func runDiscovery() {
        let draft = buildDraftProfile()
        let key = secretOrNil
        isDiscovering = true
        Task {
            let result = await store.resources.previewDiscovery(draft, secret: key)
            discoveryResult = result
            if selectedVerifyModelID.isEmpty, let first = result.models.first {
                selectedVerifyModelID = first.modelID
            }
            isDiscovering = false
        }
    }

    private func runExecutionVerification() {
        let modelID = selectedVerifyModelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !modelID.isEmpty else { return }
        let draft = buildDraftProfile()
        let key = secretOrNil
        isVerifying = true
        Task {
            let result = await store.resources.verifyDraft(draft, secret: key, modelID: modelID)
            verificationResult = result
            isVerifying = false
        }
    }

    private func activateProfile() {
        let finalProfile = buildDraftProfile()
        let key = secretOrNil
        isActivating = true
        activationError = nil
        Task {
            let result = await store.resources.activate(finalProfile, secret: key)
            isActivating = false
            switch result {
            case .success:
                secret = ""
                dismiss()
            case .failure(let err):
                activationError = err.message
            }
        }
    }

    // MARK: - Formatting Helpers

    private func formattedObservationValue(_ obs: ResourceObservation) -> String {
        if obs.provenance == .unsupported {
            return "Not exposed"
        }
        if let text = obs.text, !text.isEmpty {
            return text
        }
        guard let v = obs.value else {
            return "—"
        }
        let unitLower = obs.unit.lowercased()
        if unitLower == "usd" || unitLower == "$" {
            return ResourceFormat.usd(v)
        }
        if unitLower == "bytes" {
            return ResourceFormat.bytes(v)
        }
        if unitLower == "fraction" || unitLower == "%" {
            return ResourceFormat.percent(v)
        }
        let formatted = abs(v.rounded() - v) < 0.001 ? ResourceFormat.count(v) : String(format: "%.2f", v)
        return obs.unit.isEmpty ? formatted : "\(formatted) \(obs.unit)"
    }

    private func availabilityColor(_ availability: ModelAvailability) -> Color {
        switch availability {
        case .executionVerified, .loaded: .green
        case .authenticated, .reachable, .installed: .blue
        case .incompatible, .unavailable: .orange
        }
    }

    private func sortedCapabilities(_ caps: Set<AdapterCapability>) -> [AdapterCapability] {
        let priority: [AdapterCapability] = [
            .modelEnumeration, .rateLimits, .quota, .usage, .billing,
            .executionVerification, .hardwareUtilization, .authValidation, .health
        ]
        return priority.filter { caps.contains($0) }
    }

    private func capabilityShortLabel(_ cap: AdapterCapability) -> String {
        switch cap {
        case .discovery: "Discovery"
        case .authValidation: "Auth"
        case .accountIdentity: "Account"
        case .subscriptionInfo: "Plan"
        case .modelEnumeration: "Models"
        case .capabilityDiscovery: "Capabilities"
        case .usage: "Usage"
        case .quota: "Quota"
        case .rateLimits: "Rate limits"
        case .billing: "Billing"
        case .hardwareUtilization: "Hardware"
        case .health: "Health"
        case .executionVerification: "Verify"
        case .cancellation: "Cancel"
        case .connectionTest: "Ping"
        }
    }
}

private struct WizardWrapLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxWidth, x), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
