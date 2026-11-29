import FleetCore
import SwiftUI

struct HuggingFaceAndUnslothView: View {
    @Environment(FleetStore.self) private var store
    @State private var selectedTab: Int = 0
    @State private var searchQuery: String = ""
    @State private var models: [HFHubModelInfo] = UnslothIntegrationEngine.curatedCatalog + HuggingFaceHubService.defaultHFHighlights
    @State private var isSearching = false
    @State private var selectedHostID: String = "dgx"
    @State private var selectedRuntime: RuntimeKind = .ollama
    @State private var selectedQuant: String = "UD-Q4_K_XL"
    @State private var hfTokenInput: String = ""
    @State private var authStatus: HuggingFaceAuthStatus = HuggingFaceHubService.discoverAuthStatus()
    @State private var cachedRepos: [String] = HuggingFaceHubService.localCachedRepos()
    @State private var trainingSpec = UnslothTrainingJobSpec()
    @State private var statusBanner: String?

    var body: some View {
        WorkspacePage(
            title: "Hugging Face & Unsloth Hub",
            subtitle: "Search HF Hub, deploy Unsloth Dynamic 2.0 GGUFs across your fleet, or generate QLoRA fine-tuning jobs.",
            systemImage: "shippingbox.and.arrow.backward.fill",
            scrollable: true
        ) {
            StatusBadge(
                authStatus.isAuthenticated ? "HF Auth: \(authStatus.maskedToken ?? "OK")" : "HF Auth: Not Set",
                status: authStatus.isAuthenticated ? .ok : .warning,
                systemImage: authStatus.isAuthenticated ? "checkmark.shield.fill" : "exclamationmark.triangle.fill"
            )
            Text("Cache: \(cachedRepos.count) repos")
                .workspaceFont(.secondary)
                .foregroundStyle(.secondary)
        } content: {
            if let statusBanner {
                Banner(kind: .info, text: statusBanner)
            }

            Picker("Section", selection: $selectedTab) {
                Text("Hugging Face Hub").tag(0)
                Text("Unsloth Dynamic 2.0 GGUF").tag(1)
                Text("Unsloth Fine-Tuning Studio").tag(2)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("Hugging Face and Unsloth section")

            switch selectedTab {
            case 0: hfHubTab
            case 1: unslothCatalogTab
            default: unslothStudioTab
            }
        }
        .navigationTitle("Hugging Face & Unsloth Hub")
    }

    private var deployTargetBar: some View {
        SectionCard(title: "Deployment Target", systemImage: "server.rack") {
            AdaptiveActionRow {
                Picker("Target Machine", selection: $selectedHostID) {
                    ForEach(store.orderedHosts, id: \.0.id) { cfg, _ in
                        Text("\(cfg.name) (\(cfg.id))").tag(cfg.id)
                    }
                }
                .accessibilityLabel("Target machine")

                Picker("Runtime", selection: $selectedRuntime) {
                    ForEach([RuntimeKind.ollama, .lmstudio, .mlx, .llamacpp], id: \.self) { rt in
                        Text(rt.displayName).tag(rt)
                    }
                }
                .accessibilityLabel("Target runtime")

                Picker("Quant", selection: $selectedQuant) {
                    ForEach(UnslothIntegrationEngine.dynamicQuants, id: \.self) { q in
                        Text(q).tag(q)
                    }
                }
                .accessibilityLabel("Quantization format")
            }
        }
    }

    private var hfHubTab: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            SectionCard(title: "Search Hugging Face Hub", systemImage: "magnifyingglass") {
                AdaptiveActionRow {
                    TextField("Search Hugging Face Hub (e.g. qwen3, unsloth, mlx-community)…", text: $searchQuery)
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 240, maxWidth: .infinity)
                        .onSubmit { runSearch() }
                        .accessibilityLabel("Search Hugging Face Hub")
                    Button(isSearching ? "Searching…" : "Search Hub") { runSearch() }
                        .buttonStyle(.borderedProminent)
                        .disabled(isSearching)
                        .help("Search Hugging Face Hub repositories")
                        .accessibilityLabel("Search Hugging Face Hub")
                }
            }

            deployTargetBar

            SectionCard(title: "Models (\(models.count))", systemImage: "cube.box") {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    ForEach(models) { model in
                        modelRow(model)
                    }
                }
            }

            SectionCard(
                title: "Hugging Face Token & Cache",
                subtitle: "Local HF Cache: \(cachedRepos.count) repos",
                systemImage: "key.fill",
                collapsibleOnCompact: true
            ) {
                AdaptiveActionRow {
                    SecureField("Paste HF_TOKEN to save to ~/.cache/huggingface/token…", text: $hfTokenInput)
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 240, maxWidth: .infinity)
                        .accessibilityLabel("Hugging Face access token")
                    Button("Save HF Token") {
                        do {
                            try HuggingFaceHubService.saveToken(hfTokenInput)
                            hfTokenInput = ""
                            authStatus = HuggingFaceHubService.discoverAuthStatus()
                            statusBanner = "Saved Hugging Face token to ~/.cache/huggingface/token"
                        } catch {
                            statusBanner = error.localizedDescription
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(hfTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("Save token to local Hugging Face cache")
                    .accessibilityLabel("Save Hugging Face token")
                }
            }
        }
    }

    private var unslothCatalogTab: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            deployTargetBar
            SectionCard(title: "Unsloth Dynamic 2.0 GGUF Catalog", systemImage: "sparkles") {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    ForEach(UnslothIntegrationEngine.curatedCatalog) { model in
                        modelRow(model)
                    }
                }
            }
        }
    }

    private func modelRow(_ model: HFHubModelInfo) -> some View {
        let hostMem = store.config.host(id: selectedHostID)?.memoryGB
        let fits = model.fitsHost(memoryGB: hostMem)
        return VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            HStack(alignment: .top, spacing: FleetTheme.Spacing.m) {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    AdaptiveActionRow(spacing: FleetTheme.Spacing.xs) {
                        Text(model.id)
                            .workspaceFont(.mono)
                            .textSelection(.enabled)
                        if model.isUnsloth {
                            StatusBadge("Unsloth", status: .ok, systemImage: "sparkles")
                        }
                        StatusBadge(
                            String(format: "~%.0f GB", model.estimatedGB),
                            status: fits ? .running : .warning,
                            systemImage: "memorychip"
                        )
                        if !fits {
                            StatusBadge("May exceed RAM", status: .failure)
                        }
                    }
                    if !model.summary.isEmpty {
                        Text(model.summary)
                            .workspaceFont(.secondary)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: FleetTheme.Spacing.s)
                Button("Auto-Deploy to \(selectedHostID)") {
                    let cmd = HuggingFaceHubService.buildDeployCommand(
                        repoID: model.id,
                        quant: selectedQuant,
                        hostID: selectedHostID,
                        runtime: selectedRuntime,
                        live: true
                    )
                    store.commandText = cmd
                    store.submitCommand()
                    statusBanner = "Dispatched: \(cmd)"
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .help("Deploy \(model.id) to \(selectedHostID) via \(selectedRuntime.displayName)")
                .accessibilityLabel("Auto-deploy \(model.id) to \(selectedHostID)")
            }
        }
        .padding(FleetTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
    }

    private var unslothStudioTab: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            SectionCard(title: "Unsloth QLoRA / LoRA Training Job", systemImage: "slider.horizontal.3") {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: FleetTheme.Spacing.m, verticalSpacing: FleetTheme.Spacing.s) {
                    studioFieldRow("Base Model") {
                        TextField("HF or Unsloth ID", text: $trainingSpec.baseModel)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Base model identifier")
                    }
                    studioFieldRow("Dataset") {
                        TextField("HF ID or local JSONL", text: $trainingSpec.datasetPathOrHFID)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Training dataset path or Hugging Face ID")
                    }
                    studioFieldRow("Target Host") {
                        Picker("Target Training Host", selection: $trainingSpec.targetHostID) {
                            ForEach(store.orderedHosts, id: \.0.id) { cfg, _ in
                                Text("\(cfg.name) (\(cfg.id))").tag(cfg.id)
                            }
                        }
                        .labelsHidden()
                        .accessibilityLabel("Target training host")
                    }
                    studioFieldRow("LoRA Rank") {
                        Stepper("Rank \(trainingSpec.loraRank)", value: $trainingSpec.loraRank, in: 8...128, step: 8)
                            .accessibilityLabel("LoRA rank \(trainingSpec.loraRank)")
                    }
                    studioFieldRow("Max Steps") {
                        Stepper("\(trainingSpec.maxSteps) steps", value: $trainingSpec.maxSteps, in: 20...2000, step: 20)
                            .accessibilityLabel("Maximum training steps \(trainingSpec.maxSteps)")
                    }
                    studioFieldRow("4-bit QLoRA") {
                        Toggle("Use 4-bit QLoRA", isOn: $trainingSpec.use4BitQLoRA)
                    }
                    studioFieldRow("GGUF Export Quant") {
                        TextField("Quant method", text: $trainingSpec.exportQuantMethod)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("GGUF export quantization method")
                    }
                    studioFieldRow("Ollama Name") {
                        TextField("Register in Ollama As", text: $trainingSpec.registerInOllamaModelName)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Ollama model registration name")
                    }
                }
                .workspaceFont(.body)

                AdaptiveActionRow {
                    Button("Save Training Script to Project Repo") {
                        do {
                            let path = try UnslothIntegrationEngine.exportScriptToProject(
                                trainingSpec, projectPath: store.projectFolderPath
                            )
                            statusBanner = "Saved Unsloth script to \(path)"
                        } catch {
                            statusBanner = "Export failed: \(error.localizedDescription)"
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .help("Export generated training script to the active project repository")
                    .accessibilityLabel("Save training script to project repository")

                    Button("Copy Script") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(
                            UnslothIntegrationEngine.generateTrainingScript(trainingSpec), forType: .string
                        )
                        statusBanner = "Copied Unsloth training script to clipboard"
                    }
                    .buttonStyle(.bordered)
                    .help("Copy generated training script to clipboard")
                    .accessibilityLabel("Copy training script")
                }
            }

            SectionCard(title: "Generated Training Script", systemImage: "doc.plaintext", collapsibleOnCompact: true) {
                Text(UnslothIntegrationEngine.generateTrainingScript(trainingSpec))
                    .workspaceFont(.monoSmall)
                    .textSelection(.enabled)
                    .padding(FleetTheme.Spacing.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.tertiary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
            }
        }
    }

    private func studioFieldRow<V: View>(_ label: String, @ViewBuilder _ control: () -> V) -> some View {
        GridRow {
            Text(label)
                .workspaceFont(.secondary)
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.trailing)
            control()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func runSearch() {
        isSearching = true
        let q = searchQuery
        Task {
            let results = await HuggingFaceHubService.searchModels(query: q)
            await MainActor.run {
                models = results
                isSearching = false
            }
        }
    }
}
