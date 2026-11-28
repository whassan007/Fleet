import AppKit
import FleetCore
import SwiftUI

struct PromptComposerView: View {
    @Environment(FleetStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    enum SourceTab: String, CaseIterable {
        case cloud = "Frontier Cloud"
        case local = "Local Fleet ($0)"
        case instant = "Instant (<0.1s)"
    }

    @State private var sourceTab: SourceTab = .cloud
    @State private var selectedSourceID: String = ""
    @State private var style: PromptTemplateStyle = .engineeringGoal
    @State private var includeRepoContext = true
    @State private var roughIdea = ""
    @State private var generatedPrompt = ""
    @State private var isGenerating = false
    @State private var generationPhase: PromptGenerationPhase = .idle
    @State private var elapsedSeconds: Double = 0
    @State private var lastCraftDuration: Double?
    @State private var acceptanceGates: [PromptAcceptanceGate] = []
    @State private var isPromptAccepted = false
    @State private var copiedFeedback = false
    @State private var generationTask: Task<Void, Never>?
    @State private var timerTask: Task<Void, Never>?

    private let cardBG = Color(red: 0.065, green: 0.075, blue: 0.105)
    private let elevatedBG = Color(red: 0.09, green: 0.105, blue: 0.145)

    private var localSources: [PromptGeneratorSource] {
        var out: [PromptGeneratorSource] = []
        for (cfg, hs) in store.orderedHosts where hs.reachability.isOnline {
            for (kind, m) in hs.allModels {
                guard let rt = cfg.enabledRuntimes.first(where: { $0.kind == kind }),
                      let base = Endpoint.baseURL(host: cfg, runtime: rt, state: hs) else { continue }
                out.append(.localModel(hostID: cfg.id, hostName: cfg.name, model: m.name,
                                       runtime: kind, baseURL: base, isLoaded: m.isLoaded))
            }
        }
        return out.sorted { a, b in
            let l0: Bool = { if case .localModel(_, _, _, _, _, let l) = a { return l }; return false }()
            let l1: Bool = { if case .localModel(_, _, _, _, _, let l) = b { return l }; return false }()
            return l0 && !l1
        }
    }

    private var cloudSources: [PromptGeneratorSource] {
        var out: [PromptGeneratorSource] = []
        let snaps = store.state.cloudSnapshots.isEmpty
            ? Dictionary(uniqueKeysWithValues: CloudServiceBudgetEngine().discoverAll(configs: store.config.cloudServices).map { ($0.id, $0) })
            : store.state.cloudSnapshots
        for cfg in store.config.cloudServices {
            let models = snaps[cfg.id]?.discoveredModels ?? []
            for m in models {
                out.append(.cloudModel(providerID: cfg.id, providerName: cfg.displayName,
                                       modelID: m.id, executablePath: cfg.executablePath))
            }
        }
        return PromptArchitectEngine().rankSources(out)
    }

    private var currentSources: [PromptGeneratorSource] {
        switch sourceTab {
        case .cloud: cloudSources
        case .local: localSources
        case .instant: []
        }
    }

    private var activeSource: PromptGeneratorSource? {
        guard sourceTab != .instant else { return nil }
        return currentSources.first { $0.id == selectedSourceID } ?? currentSources.first
    }

    private var executionEstimate: PromptExecutionEstimate {
        let activeProgress: Double? = isGenerating ? min(0.92, max(0.08, elapsedSeconds / style.expectedCraftSeconds)) : nil
        return PromptArchitectEngine().estimateExecution(
            for: generatedPrompt.isEmpty ? roughIdea : generatedPrompt,
            style: style,
            activeProgress: activeProgress ?? 0,
            elapsedSeconds: elapsedSeconds,
            isCompleted: !isGenerating && !generatedPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        )
    }

    private var acceptedGatesCount: Int {
        acceptanceGates.filter(\.isAccepted).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            studioHeader
            controlsAndStylesBar
            telemetryAndPhaseBar
            workbenchSplit
            acceptanceFooter
        }
        .padding(18)
        .background(FlowTheme.background)
        .environment(\.colorScheme, .dark)
        .onAppear {
            if selectedSourceID.isEmpty {
                selectedSourceID = PromptArchitectEngine().selectPrimarySource(
                    cloudSources: cloudSources,
                    localSources: localSources
                )?.id ?? currentSources.first?.id ?? ""
            }
            if roughIdea.isEmpty && !store.activePromptText.isEmpty {
                roughIdea = store.activePromptText
            }
            if generatedPrompt.isEmpty {
                generatedPrompt = store.activePromptText
            }
            refreshAcceptanceGates()
        }
        .onDisappear {
            timerTask?.cancel()
            generationTask?.cancel()
        }
        .onChange(of: sourceTab) { _, _ in
            selectedSourceID = currentSources.first?.id ?? ""
        }
        .onChange(of: generatedPrompt) { _, _ in
            if !isGenerating {
                refreshAcceptanceGates()
            }
        }
    }

    // MARK: - Header

    private var studioHeader: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [FlowStatus.running.color.opacity(0.35), Color.purple.opacity(0.3)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 40, height: 40)
                Image(systemName: "sparkles")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(FlowStatus.running.color)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("AI Prompt Architect Studio")
                        .font(.title3.weight(.semibold))
                    if sourceTab == .instant {
                        Chip(text: "Instant Architect (<0.1s)", color: .teal, systemImage: "bolt.fill")
                    } else if activeSource?.isCodex == true {
                        Chip(text: "Codex Primary Architect", color: .green, systemImage: "checkmark.seal.fill")
                    } else if sourceTab == .local {
                        Chip(text: "Local Fleet · $0", color: .cyan, systemImage: "desktopcomputer")
                    }
                }
                Text("Craft structured, acceptance-gated prompts with live duration & progress telemetry.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            statusDurationPill

            let repoName = URL(fileURLWithPath: store.projectFolderPath).lastPathComponent
            Chip(text: "\(repoName) · \(store.projectContext?.gitBranch ?? store.selectedTargetBranch)",
                 color: .blue, systemImage: "folder.fill")
            Button("Folder…") { store.promptForProjectFolder() }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }

    private var statusDurationPill: some View {
        let (label, color, icon): (String, Color, String) = {
            if isGenerating {
                return (
                    String(format: "Crafting · %@ · %.1fs", executionEstimate.quantification.detailedFormatted, elapsedSeconds),
                    FlowStatus.running.color,
                    "waveform"
                )
            } else if isPromptAccepted {
                let dur = lastCraftDuration.map { String(format: " · %.1fs", $0) } ?? ""
                return ("Accepted\(dur)", FlowStatus.done.color, "checkmark.seal.fill")
            } else if let dur = lastCraftDuration {
                return (String(format: "Crafted in %.1fs", dur), FlowStatus.done.color, "clock.badge.checkmark")
            } else {
                return ("Ready", .secondary, "circle.dashed")
            }
        }()
        return Chip(text: label, color: color, systemImage: icon)
    }

    // MARK: - Controls & Style Cards

    private var controlsAndStylesBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Picker("Source", selection: $sourceTab) {
                    ForEach(SourceTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 340)

                if sourceTab != .instant {
                    Picker("Model", selection: $selectedSourceID) {
                        if currentSources.isEmpty {
                            Text("No models online (using Instant fallback)").tag("")
                        } else {
                            ForEach(currentSources) { src in
                                Text(src.displayName).tag(src.id)
                            }
                        }
                    }
                    .frame(minWidth: 240, maxWidth: 340)
                }

                Spacer()

                Toggle(isOn: $includeRepoContext) {
                    HStack(spacing: 4) {
                        Text("Repo Context")
                        if let ctx = store.projectContext {
                            Text("(\(ctx.trackedFiles.count) files · \(ctx.detectedBuildSystem.rawValue))")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.caption)
                }
                .toggleStyle(.checkbox)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PromptTemplateStyle.allCases) { s in
                        let selected = style == s
                        Button {
                            style = s
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 5) {
                                    Image(systemName: s.symbol)
                                        .font(.caption)
                                        .foregroundStyle(selected ? FlowStatus.running.color : .secondary)
                                    Text(s.shortTitle)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.primary)
                                }
                                Text(s.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .frame(width: 196, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(selected ? FlowStatus.running.color.opacity(0.16) : cardBG)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(selected ? FlowStatus.running.color.opacity(0.75) : .white.opacity(0.08), lineWidth: selected ? 1.5 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Live Telemetry & Phase Stepper

    private var telemetryAndPhaseBar: some View {
        let est = executionEstimate
        let phaseSteps: [(Int, String)] = [
            (1, "Context & Model"),
            (2, "Synthesize Prompt"),
            (3, "Acceptance Gates"),
            (4, isPromptAccepted ? "Accepted" : "Ready"),
        ]
        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                ForEach(phaseSteps, id: \.0) { idx, title in
                    let done = generationPhase.stepIndex > idx || (idx == 4 && (generationPhase == .completed || generationPhase == .accepted))
                    let active = isGenerating && generationPhase.stepIndex == idx
                    HStack(spacing: 5) {
                        if done {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(FlowStatus.done.color)
                        } else if active {
                            ProgressView().controlSize(.mini)
                        } else {
                            Circle()
                                .fill(Color.white.opacity(0.2))
                                .frame(width: 7, height: 7)
                        }
                        Text(title)
                            .font(.caption.weight(active || done ? .semibold : .regular))
                            .foregroundStyle(done ? FlowStatus.done.color : (active ? .white : .secondary))
                    }
                    if idx < 4 {
                        Rectangle()
                            .fill(done ? FlowStatus.done.color.opacity(0.5) : .white.opacity(0.1))
                            .frame(height: 1.5)
                            .frame(maxWidth: 36)
                    }
                }

                Spacer()

                HStack(spacing: 12) {
                    Label(String(format: "%.1fs", elapsedSeconds), systemImage: "timer")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(isGenerating ? FlowStatus.running.color : .secondary)

                    Text("Est. Flow: ~\(max(1, Int((est.estimatedDurationSeconds / 60.0).rounded())))m · \(est.estimatedSubtasks) subtasks")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if isGenerating || !generatedPrompt.isEmpty {
                HStack(spacing: 10) {
                    ProgressView(value: isGenerating ? est.quantification.fractionComplete : 1.0)
                        .tint(isGenerating ? FlowStatus.running.color : FlowStatus.done.color)
                    Text(isGenerating ? "\(generationPhase.rawValue) · \(est.quantification.detailedFormatted)" : "100%- 0Min · \(acceptedGatesCount)/\(acceptanceGates.count) gates accepted")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(isGenerating ? FlowStatus.running.color : FlowStatus.done.color)
                        .fixedSize()
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(cardBG))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(.white.opacity(0.09)))
    }

    // MARK: - Split Workbench

    private var workbenchSplit: some View {
        HStack(alignment: .top, spacing: 12) {
            // Left: Input + Acceptance Gates
            VStack(alignment: .leading, spacing: 12) {
                roughIdeaCard
                acceptanceGatesCard
            }
            .frame(minWidth: 360, maxWidth: .infinity)

            // Right: Crafted Output
            craftedOutputCard
                .frame(minWidth: 420, maxWidth: .infinity)
        }
        .frame(maxHeight: .infinity)
    }

    private var roughIdeaCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Rough Idea or Goal", systemImage: "text.bubble")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                let words = roughIdea.split(whereSeparator: \.isWhitespace).count
                Text("\(words) words")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            ZStack(alignment: .topLeading) {
                if roughIdea.isEmpty {
                    Text("Describe the feature, bug fix, or UX/UI improvement you want Fleet to orchestrate…")
                        .font(.callout)
                        .foregroundStyle(.secondary.opacity(0.6))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $roughIdea)
                    .font(.callout)
                    .scrollContentBackground(.hidden)
                    .padding(6)
            }
            .frame(minHeight: 108, maxHeight: 130)
            .background(elevatedBG, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(.white.opacity(0.1)))

            // Scope enhancers
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    enhancerChip("+ Acceptance Gates", addition: "Include strict, testable acceptance criteria.")
                    enhancerChip("+ Duration & Progress", addition: "Show live execution progress, elapsed duration, and completion state.")
                    enhancerChip("+ Automated Tests", addition: "Add unit tests and verify full test suite passes.")
                    enhancerChip("+ Parallel Waves", addition: "Decompose into independent parallel work waves.")
                }
            }

            HStack(spacing: 8) {
                Button {
                    generate(instantOnly: sourceTab == .instant)
                } label: {
                    HStack(spacing: 6) {
                        if isGenerating {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "wand.and.stars")
                        }
                        Text(isGenerating ? "Crafting…" : (sourceTab == .instant ? "Synthesize Prompt" : "Craft with AI"))
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(roughIdea.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isGenerating)

                if sourceTab != .instant {
                    Button {
                        generate(instantOnly: true)
                    } label: {
                        Label("Instant Draft", systemImage: "bolt.fill")
                    }
                    .buttonStyle(.bordered)
                    .disabled(roughIdea.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isGenerating)
                }

                if isGenerating {
                    Button("Stop", role: .destructive) {
                        stopGeneration()
                    }
                    .buttonStyle(.bordered)
                }

                Spacer()
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(cardBG))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.white.opacity(0.09)))
    }

    private func enhancerChip(_ label: String, addition: String) -> some View {
        Button {
            let trimmed = roughIdea.trimmingCharacters(in: .whitespacesAndNewlines)
            roughIdea = trimmed.isEmpty ? addition : "\(trimmed)\n- \(addition)"
        } label: {
            Text(label)
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(.white.opacity(0.07)))
                .overlay(Capsule().stroke(.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }

    private var acceptanceGatesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Acceptance Criteria (\(acceptedGatesCount)/\(acceptanceGates.count))", systemImage: "checklist")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(acceptedGatesCount == acceptanceGates.count && !acceptanceGates.isEmpty ? "All Accepted" : "Accept All") {
                    for i in acceptanceGates.indices {
                        acceptanceGates[i].isAccepted = true
                    }
                }
                .buttonStyle(.borderless)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(FlowStatus.done.color)
                .disabled(acceptanceGates.isEmpty)
            }

            if acceptanceGates.isEmpty {
                Text("Craft or paste a prompt to extract verifiable acceptance gates.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach($acceptanceGates) { $gate in
                            Button {
                                gate.isAccepted.toggle()
                            } label: {
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: gate.isAccepted ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(gate.isAccepted ? FlowStatus.done.color : .secondary)
                                        .font(.caption)
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(gate.title)
                                            .font(.caption)
                                            .foregroundStyle(.primary)
                                            .multilineTextAlignment(.leading)
                                        if let cmd = gate.verificationCommand {
                                            Text(cmd)
                                                .font(.caption2.monospaced())
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.07)))
                                                .foregroundStyle(FlowStatus.running.color)
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(7)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(gate.isAccepted ? FlowStatus.done.color.opacity(0.08) : elevatedBG)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(cardBG))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.white.opacity(0.09)))
    }

    private var craftedOutputCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Generated Prompt Specification (Editable)", systemImage: "doc.text.magnifyingglass")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                let words = generatedPrompt.split(whereSeparator: \.isWhitespace).count
                let estTokens = Int(Double(words) * 1.35)
                Text("\(words) words · ~\(estTokens) tok")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(generatedPrompt, forType: .string)
                    copiedFeedback = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copiedFeedback = false
                    }
                } label: {
                    Label(copiedFeedback ? "Copied!" : "Copy", systemImage: copiedFeedback ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(generatedPrompt.isEmpty)
            }

            ZStack(alignment: .topLeading) {
                if generatedPrompt.isEmpty && !isGenerating {
                    Text("Your structured prompt will stream here with Objective, Implementation Waves, Acceptance Criteria, and Verification targets.")
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary.opacity(0.55))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 10)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $generatedPrompt)
                    .font(.system(size: 12.5, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(elevatedBG, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(isGenerating ? FlowStatus.running.color.opacity(0.5) : .white.opacity(0.1)))
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(cardBG))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.white.opacity(0.09)))
    }

    // MARK: - Footer

    private var acceptanceFooter: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: isPromptAccepted ? "checkmark.seal.fill" : "shield.checkered")
                    .foregroundStyle(isPromptAccepted ? FlowStatus.done.color : .secondary)
                Text(isPromptAccepted
                     ? "Prompt accepted for branch `\(store.selectedTargetBranch)`"
                     : "Review & accept prompt to apply to `\(store.selectedTargetBranch)`")
                    .font(.caption)
                    .foregroundStyle(isPromptAccepted ? FlowStatus.done.color : .secondary)
            }

            Spacer()

            Button("Cancel") {
                stopGeneration()
                dismiss()
            }

            Button("Accept Prompt") {
                acceptPrompt(openFlow: false, executeNow: false)
            }
            .buttonStyle(.bordered)
            .disabled(generatedPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isGenerating)

            Button("Accept & Open in Flow") {
                acceptPrompt(openFlow: true, executeNow: false)
            }
            .buttonStyle(.bordered)
            .disabled(generatedPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isGenerating)

            Button {
                acceptPrompt(openFlow: true, executeNow: true)
            } label: {
                Label("Accept & Run in Flow Now", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(FlowStatus.done.color)
            .disabled(generatedPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isGenerating)
        }
    }

    // MARK: - Actions

    private func generate(instantOnly: Bool) {
        generationTask?.cancel()
        timerTask?.cancel()

        let engine = PromptArchitectEngine()
        let ctx = includeRepoContext ? store.projectContext : nil
        let began = Date()

        isPromptAccepted = false
        elapsedSeconds = 0
        lastCraftDuration = nil

        if instantOnly || activeSource == nil {
            generationPhase = .preparingContext
            let fallback = engine.synthesizeStructuredFallbackPrompt(roughIdea: roughIdea, style: style, repoContext: ctx)
            generatedPrompt = fallback
            let dur = max(0.05, Date().timeIntervalSince(began))
            elapsedSeconds = dur
            lastCraftDuration = dur
            generationPhase = .completed
            refreshAcceptanceGates()
            return
        }

        guard let src = activeSource else { return }
        isGenerating = true
        generationPhase = .connectingModel
        generatedPrompt = ""

        timerTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                await MainActor.run {
                    if isGenerating {
                        elapsedSeconds = Date().timeIntervalSince(began)
                    }
                }
            }
        }

        generationTask = Task {
            do {
                for try await text in engine.generatePrompt(roughIdea: roughIdea, style: style, source: src, repoContext: ctx) {
                    if Task.isCancelled { break }
                    await MainActor.run {
                        generationPhase = .streamingDraft
                        generatedPrompt = text
                    }
                }
            } catch {
                await MainActor.run {
                    generatedPrompt = engine.synthesizeStructuredFallbackPrompt(roughIdea: roughIdea, style: style, repoContext: ctx)
                }
            }

            await MainActor.run {
                timerTask?.cancel()
                let total = Date().timeIntervalSince(began)
                elapsedSeconds = total
                lastCraftDuration = total
                isGenerating = false
                generationPhase = .verifyingGates
                refreshAcceptanceGates()
                generationPhase = .completed
            }
        }
    }

    private func stopGeneration() {
        generationTask?.cancel()
        timerTask?.cancel()
        isGenerating = false
        if generatedPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            generationPhase = .idle
        } else {
            generationPhase = .completed
            refreshAcceptanceGates()
        }
    }

    private func refreshAcceptanceGates() {
        let engine = PromptArchitectEngine()
        let trimmed = generatedPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            acceptanceGates = []
            return
        }
        let existingAccepted = Dictionary(uniqueKeysWithValues: acceptanceGates.map { ($0.title, $0.isAccepted) })
        var next = engine.extractAcceptanceGates(from: trimmed, repoContext: includeRepoContext ? store.projectContext : nil)
        for i in next.indices {
            if let wasAccepted = existingAccepted[next[i].title] {
                next[i].isAccepted = wasAccepted
            }
        }
        acceptanceGates = next
    }

    private func acceptPrompt(openFlow: Bool, executeNow: Bool) {
        for i in acceptanceGates.indices {
            acceptanceGates[i].isAccepted = true
        }
        isPromptAccepted = true
        generationPhase = .accepted
        store.activePromptText = generatedPrompt
        store.isPromptAccepted = true
        store.lastAcceptedPromptDuration = lastCraftDuration ?? elapsedSeconds
        store.recordPromptOnBranch(
            prompt: generatedPrompt,
            branch: store.selectedTargetBranch,
            status: executeNow ? "Running" : "Accepted"
        )
        if executeNow {
            store.triggerFlowRunOnAppear = true
        }
        if openFlow {
            store.selection = .flow
        }
        dismiss()
    }
}
