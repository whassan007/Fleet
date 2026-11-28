import FleetCore
import SwiftUI

/// Live status, capacity, rate-limit, usage/quota, and management card for a single ConnectionProfile.
struct ProviderCardView: View {
    @Environment(FleetStore.self) private var store
    var state: ResourceProfileState

    @State private var showCredentialsSheet = false
    @State private var secretInput = ""
    @State private var credentialError: String?
    @State private var isSavingCredential = false

    @State private var showRemoveConfirmation = false
    @State private var pendingVerifyModel: ResourceModelRecord?
    @State private var verifyingModelID: String?
    @State private var lastVerification: ExecutionVerification?

    var body: some View {
        let snapshot = store.resources.snapshot
        let now = snapshot.generatedAt
        let provider = snapshot.provider(for: state)
        let effectiveStatus = state.effectiveStatus(now: now)
        let isRefreshing = store.resources.refreshingIDs.contains(state.id)

        VStack(alignment: .leading, spacing: 10) {
            headerSection(provider: provider, effectiveStatus: effectiveStatus, now: now, isRefreshing: isRefreshing)
            modelsAndConcurrencySection
            rateLimitsSection(now: now)
            creditsUsageSection(now: now)
            quotaSection(provider: provider, now: now)
            errorAndVerificationSection
            timestampsSection
            Divider()
            actionsRow(provider: provider, isRefreshing: isRefreshing)
        }
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .contextMenu {
            actionMenuItems(provider: provider, isRefreshing: isRefreshing)
        }
        .confirmationDialog(
            "Verify \(pendingVerifyModel?.displayName ?? "model")?",
            isPresented: Binding(
                get: { pendingVerifyModel != nil },
                set: { if !$0 { pendingVerifyModel = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingVerifyModel
        ) { model in
            Button("Send 1-Token Verification") {
                runVerification(model: model)
                pendingVerifyModel = nil
            }
            Button("Cancel", role: .cancel) {
                pendingVerifyModel = nil
            }
        } message: { _ in
            Text("This sends a 1-token request and may incur a small charge.")
        }
        .confirmationDialog(
            "Remove \(state.profile.displayName)?",
            isPresented: $showRemoveConfirmation,
            titleVisibility: .visible
        ) {
            Button("Remove Resource", role: .destructive) {
                store.resources.remove(state.id)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the connection profile and its Keychain credential. Execution history and other accounts are kept.")
        }
        .sheet(isPresented: $showCredentialsSheet) {
            credentialsSheet(provider: provider)
        }
    }

    // MARK: - Header

    private func headerSection(
        provider: ProviderDescriptor?,
        effectiveStatus: ResourceStatus,
        now: Date,
        isRefreshing: Bool
    ) -> some View {
        let hasStaleData = effectiveStatus == .stale
            || state.restoredFromCache
            || state.observations.contains { $0.isStale(at: now) && $0.provenance != .unsupported }

        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: provider?.symbol ?? "server.rack")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 24)
                .accessibilityLabel(provider?.displayName ?? state.providerID)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(state.profile.displayName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if isRefreshing {
                        ProgressView()
                            .controlSize(.mini)
                            .accessibilityLabel("Refreshing")
                    }
                }

                HStack(spacing: 6) {
                    Text(provider?.displayName ?? state.providerID)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    if let account = state.accountLabel, !account.isEmpty {
                        Text("·")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                        Text(account)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: 4) {
                ResourceStatusBadge(status: effectiveStatus)
                if hasStaleData && effectiveStatus != .stale {
                    Chip(text: "Stale data", color: .orange, systemImage: "clock.badge.exclamationmark")
                } else if state.restoredFromCache {
                    Chip(text: "Cached", color: .orange, systemImage: "clock.arrow.circlepath")
                }
            }
        }
    }

    // MARK: - Models & Concurrency

    private var modelsAndConcurrencySection: some View {
        let verifiedCount = state.models.filter { $0.availability == .executionVerified }.count

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label("\(state.models.count) models", systemImage: "cube")
                    .font(.caption.monospacedDigit())
                    .help("Source: \(MetricProvenance.providerReported.label) / \(MetricProvenance.fleetCalculated.label)")

                if verifiedCount > 0 {
                    Chip(text: "\(verifiedCount) verified", color: .green, systemImage: "checkmark.seal.fill")
                        .help("Source: \(MetricProvenance.locallyMeasured.label) execution verification")
                } else {
                    Text("0 verified")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .help("Source: \(MetricProvenance.locallyMeasured.label) execution verification")
                }

                Spacer()
            }

            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Concurrency")

                if let limit = state.concurrencyLimit {
                    Text("Active: \(state.activeReservations) / \(limit)")
                        .font(.caption.monospacedDigit())
                    ProvenanceTag(provenance: state.concurrencyLimitSource ?? .userConfigured)
                } else {
                    Text("Active: \(state.activeReservations) · No limit known")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    ProvenanceTag(provenance: .unsupported)
                }

                Spacer()
            }
        }
    }

    // MARK: - Rate Limits

    @ViewBuilder
    private func rateLimitsSection(now: Date) -> some View {
        let reqRem = state.observation(ResourceMetricName.requestsRemaining)
        let reqLim = state.observation(ResourceMetricName.requestsLimit)
        let tokRem = state.observation(ResourceMetricName.tokensRemaining)
        let tokLim = state.observation(ResourceMetricName.tokensLimit)
        let resetObs = state.observation(ResourceMetricName.rateLimitReset)

        let hasAny = [reqRem, reqLim, tokRem, tokLim, resetObs].contains { obs in
            guard let obs else { return false }
            return obs.provenance != .unsupported && obs.value != nil
        }

        if hasAny {
            VStack(alignment: .leading, spacing: 4) {
                Text("Rate Limits")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

                if let rem = reqRem, rem.provenance != .unsupported, let v = rem.value {
                    HStack(spacing: 6) {
                        let limitStr = reqLim?.value.map { " / \(ResourceFormat.count($0))" } ?? ""
                        Text("Requests remaining: \(ResourceFormat.count(v))\(limitStr)")
                            .font(.caption.monospacedDigit())
                        ProvenanceTag(provenance: rem.provenance)
                        if rem.isStale(at: now) {
                            staleMiniTag
                        }
                        Spacer()
                    }
                }

                if let rem = tokRem, rem.provenance != .unsupported, let v = rem.value {
                    HStack(spacing: 6) {
                        let limitStr = tokLim?.value.map { " / \(ResourceFormat.count($0))" } ?? ""
                        Text("Tokens remaining: \(ResourceFormat.count(v))\(limitStr)")
                            .font(.caption.monospacedDigit())
                        ProvenanceTag(provenance: rem.provenance)
                        if rem.isStale(at: now) {
                            staleMiniTag
                        }
                        Spacer()
                    }
                }

                if let reset = resetObs, reset.provenance != .unsupported, let epoch = reset.value {
                    HStack(spacing: 6) {
                        RelativeTime(date: Date(timeIntervalSince1970: epoch), prefix: "Resets ")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        ProvenanceTag(provenance: reset.provenance)
                        if reset.isStale(at: now) {
                            staleMiniTag
                        }
                        Spacer()
                    }
                }
            }
            .padding(8)
            .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    // MARK: - Credits & Usage

    @ViewBuilder
    private func creditsUsageSection(now: Date) -> some View {
        let metricRows: [(label: String, metric: String, isUSD: Bool)] = [
            ("Credits remaining", ResourceMetricName.creditsRemaining, true),
            ("Credits total", ResourceMetricName.creditsTotal, true),
            ("Usage this month", ResourceMetricName.usageThisMonth, true),
            ("Fleet cost today", ResourceMetricName.fleetCostToday, true),
            ("Fleet cost month", ResourceMetricName.fleetCostMonth, true),
            ("Fleet tokens today", ResourceMetricName.fleetTokensToday, false),
            ("Fleet tokens month", ResourceMetricName.fleetTokensMonth, false),
            ("Plan", ResourceMetricName.subscriptionPlan, false),
        ]

        let present = metricRows.compactMap { row -> (String, ResourceObservation, Bool)? in
            guard let obs = state.observation(row.metric) else { return nil }
            return (row.label, obs, row.isUSD)
        }

        if !present.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Credits & Usage")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

                ForEach(present, id: \.1.id) { label, obs, isUSD in
                    HStack(spacing: 6) {
                        Text("\(label):")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(formatObservation(obs, isUSD: isUSD))
                            .font(.caption.monospacedDigit())
                        ProvenanceTag(provenance: obs.provenance)
                        if obs.provenance != .unsupported && obs.isStale(at: now) {
                            staleMiniTag
                        }
                        Spacer()
                    }
                }
            }
        }
    }

    // MARK: - Quota

    @ViewBuilder
    private func quotaSection(provider: ProviderDescriptor?, now: Date) -> some View {
        if let quotaObs = state.observation(ResourceMetricName.quota) {
            HStack(spacing: 6) {
                Image(systemName: "chart.pie")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Quota")
                if quotaObs.provenance == .unsupported {
                    Text("Provider does not expose quota")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ProvenanceTag(provenance: .unsupported)
                } else {
                    Text("Quota: \(formatObservation(quotaObs, isUSD: false))")
                        .font(.caption.monospacedDigit())
                    ProvenanceTag(provenance: quotaObs.provenance)
                    if quotaObs.isStale(at: now) {
                        staleMiniTag
                    }
                }
                Spacer()
            }
        } else if let provider, !provider.capabilities.contains(.quota) {
            HStack(spacing: 6) {
                Image(systemName: "chart.pie")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Quota")
                Text("Provider does not expose quota")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ProvenanceTag(provenance: .unsupported)
                Spacer()
            }
        }
    }

    // MARK: - Errors & Verification Feedback

    @ViewBuilder
    private var errorAndVerificationSection: some View {
        if let err = state.lastError {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityLabel("Error")
                VStack(alignment: .leading, spacing: 2) {
                    Text(err.message)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                    if let code = err.httpStatus {
                        Text("\(err.kind.rawValue) · HTTP \(code)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .padding(8)
            .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        }

        if let ver = lastVerification {
            HStack(spacing: 6) {
                Image(systemName: ver.success ? "checkmark.seal.fill" : "xmark.octagon.fill")
                    .font(.caption)
                    .foregroundStyle(ver.success ? .green : .red)
                    .accessibilityLabel(ver.success ? "Verification succeeded" : "Verification failed")
                if ver.success {
                    let ms = ver.totalMS.map { "\(Int($0.rounded())) ms" } ?? "—"
                    Text("Verified \(ver.modelID) (\(ms))")
                        .font(.caption)
                        .foregroundStyle(.green)
                    ProvenanceTag(provenance: .locallyMeasured)
                } else {
                    Text("Verify \(ver.modelID) failed: \(ver.error?.message ?? "Unknown error")")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                Spacer()
            }
        }
    }

    // MARK: - Timestamps

    private var timestampsSection: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                Text("Last OK:")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                RelativeTime(date: state.lastSuccess)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Text("·")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            HStack(spacing: 4) {
                Text("Refreshed:")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                RelativeTime(date: state.lastRefresh)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    // MARK: - Actions

    private func actionsRow(provider: ProviderDescriptor?, isRefreshing: Bool) -> some View {
        HStack(spacing: 6) {
            Button {
                Task { await store.resources.refresh(state.id) }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isRefreshing)

            if !state.models.isEmpty {
                Menu {
                    ForEach(state.models) { model in
                        Button {
                            requestVerification(model: model, provider: provider)
                        } label: {
                            HStack {
                                Text(model.displayName)
                                if model.availability == .executionVerified {
                                    Image(systemName: "checkmark.seal")
                                }
                            }
                        }
                    }
                } label: {
                    if verifyingModelID != nil {
                        Label("Verifying…", systemImage: "checkmark.seal")
                    } else {
                        Label("Verify", systemImage: "checkmark.seal")
                    }
                }
                .menuStyle(.borderlessButton)
                .controlSize(.small)
                .disabled(verifyingModelID != nil)
            }

            Spacer()

            Menu {
                actionMenuItems(provider: provider, isRefreshing: isRefreshing)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .accessibilityLabel("More actions")
            }
            .menuStyle(.borderlessButton)
            .controlSize(.small)
        }
    }

    @ViewBuilder
    private func actionMenuItems(provider: ProviderDescriptor?, isRefreshing: Bool) -> some View {
        Button {
            Task { await store.resources.refresh(state.id) }
        } label: {
            Label("Refresh", systemImage: "arrow.clockwise")
        }
        .disabled(isRefreshing)

        Button {
            Task { await store.resources.refresh(state.id) }
        } label: {
            Label("Test connection", systemImage: "network")
        }
        .disabled(isRefreshing)

        if !state.models.isEmpty {
            Menu {
                ForEach(state.models) { model in
                    Button(model.displayName) {
                        requestVerification(model: model, provider: provider)
                    }
                }
            } label: {
                Label("Verify model", systemImage: "checkmark.seal")
            }
        }

        Button {
            secretInput = ""
            credentialError = nil
            showCredentialsSheet = true
        } label: {
            Label("Manage credentials", systemImage: "key")
        }

        Divider()

        Button {
            store.resources.setPaused(state.id, !state.profile.policy.paused)
        } label: {
            Label(
                state.profile.policy.paused ? "Resume" : "Pause",
                systemImage: state.profile.policy.paused ? "play.circle" : "pause.circle"
            )
        }

        Button {
            store.resources.setEnabled(state.id, !state.profile.enabled)
        } label: {
            Label(
                state.profile.enabled ? "Disable" : "Enable",
                systemImage: state.profile.enabled ? "slash.circle" : "checkmark.circle"
            )
        }

        Divider()

        Button(role: .destructive) {
            showRemoveConfirmation = true
        } label: {
            Label("Remove", systemImage: "trash")
        }
    }

    // MARK: - Credentials Sheet

    private func credentialsSheet(provider: ProviderDescriptor?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "key.fill")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Credentials")
                Text("Manage Credentials — \(state.profile.displayName)")
                    .font(.headline)
                Spacer()
            }

            Text("Enter a new API key or token for \(provider?.displayName ?? state.providerID). It will be stored in your macOS Keychain and verified via discovery.")
                .font(.caption)
                .foregroundStyle(.secondary)

            SecureField("API Key / Bearer Token", text: $secretInput)
                .textFieldStyle(.roundedBorder)

            if let credentialError {
                Text(credentialError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    showCredentialsSheet = false
                }
                .keyboardShortcut(.cancelAction)

                Button {
                    saveSecret()
                } label: {
                    if isSavingCredential {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Save & Test")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(secretInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSavingCredential)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    // MARK: - Helpers

    private var staleMiniTag: some View {
        Label("Stale", systemImage: "clock.badge.exclamationmark")
            .font(.caption2)
            .foregroundStyle(.orange)
    }

    private func formatObservation(_ obs: ResourceObservation, isUSD: Bool) -> String {
        if obs.provenance == .unsupported {
            return "Not exposed"
        }
        if let v = obs.value {
            if isUSD {
                return ResourceFormat.usd(v)
            }
            let formatted = ResourceFormat.count(v)
            return obs.unit.isEmpty ? formatted : "\(formatted) \(obs.unit)"
        }
        if let t = obs.text, !t.isEmpty {
            return t
        }
        return "—"
    }

    private func requestVerification(model: ResourceModelRecord, provider: ProviderDescriptor?) {
        let isCloud = provider?.category == .cloudAPI || provider?.category == .custom
        if isCloud {
            pendingVerifyModel = model
        } else {
            runVerification(model: model)
        }
    }

    private func runVerification(model: ResourceModelRecord) {
        verifyingModelID = model.modelID
        let profileID = state.id
        let modelID = model.modelID
        Task {
            let result = await store.resources.verify(profileID: profileID, modelID: modelID)
            lastVerification = result
            verifyingModelID = nil
        }
    }

    private func saveSecret() {
        let secret = secretInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !secret.isEmpty else { return }
        isSavingCredential = true
        credentialError = nil
        let profileID = state.id
        Task {
            let result = await store.resources.updateSecret(profileID: profileID, secret: secret)
            isSavingCredential = false
            switch result {
            case .success:
                secretInput = ""
                showCredentialsSheet = false
            case .failure(let err):
                credentialError = err.message
            }
        }
    }
}
