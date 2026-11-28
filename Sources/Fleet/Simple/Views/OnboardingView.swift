import FleetCore
import Foundation
import SwiftUI

/// First-run onboarding sheet for the Simple interface.
/// Guides a solo operator through picking a project, meeting their local and cloud team,
/// choosing the global Safety Mode, and optionally starting a guided rehearsal mission.
struct OnboardingView: View {
    enum Step: Int, CaseIterable, Identifiable {
        case project = 0
        case team = 1
        case safety = 2

        var id: Int { rawValue }

        var stepNumber: Int { rawValue + 1 }

        var shortLabel: String {
            switch self {
            case .project: "Project"
            case .team: "Team"
            case .safety: "Safety"
            }
        }

        var title: String {
            switch self {
            case .project: "Pick your project"
            case .team: "Meet your team"
            case .safety: "Choose how careful Fleet should be"
            }
        }

        var subtitle: String {
            switch self {
            case .project:
                "Open the repository folder you want your AI engineering team to work on."
            case .team:
                "Local machines run models on your hardware for free, while cloud services use your paid plans."
            case .safety:
                "One global safety mode controls whether Fleet rehearses or runs live across the entire app."
            }
        }

        var previous: Step? {
            Step(rawValue: rawValue - 1)
        }

        var next: Step? {
            Step(rawValue: rawValue + 1)
        }
    }

    @Environment(FleetStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("fleet.simple.onboardingComplete") private var onboardingComplete = false

    @State private var currentStep: Step = .project
    @State private var didEnsureInitialSafetyMode = false

    var body: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.l) {
            progressHeader

            SimplePageHeader(title: currentStep.title, subtitle: currentStep.subtitle) {
                stepHeaderTrailing
            }

            if let errorText = activeErrorMessage {
                errorBanner(message: errorText)
            }

            Divider()

            stepContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()

            footerBar
        }
        .padding(FleetTheme.Spacing.page)
        .frame(maxWidth: 900)
        .frame(
            minWidth: 640,
            idealWidth: 720,
            maxWidth: 900,
            minHeight: 500,
            idealHeight: 540,
            maxHeight: 680
        )
        .onAppear {
            if !didEnsureInitialSafetyMode {
                didEnsureInitialSafetyMode = true
                if !onboardingComplete {
                    store.setSafetyMode(.rehearse)
                }
            }
        }
    }

    // MARK: - Header & Progress

    private var progressHeader: some View {
        HStack(spacing: FleetTheme.Spacing.m) {
            HStack(spacing: FleetTheme.Spacing.s) {
                ForEach(Step.allCases) { step in
                    stepPill(for: step)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Onboarding steps, step \(currentStep.stepNumber) of \(Step.allCases.count)")

            Spacer()

            Button("Skip", role: .cancel) {
                completeOnboarding()
            }
            .buttonStyle(.plain)
            .font(FleetTheme.Typography.content)
            .foregroundStyle(.secondary)
            .keyboardShortcut(.cancelAction)
            .help("Skip onboarding (Esc)")
            .accessibilityLabel("Skip onboarding")
            .accessibilityHint("Closes the welcome guide and opens Fleet.")
        }
    }

    private func stepPill(for step: Step) -> some View {
        let isCurrent = step == currentStep
        let isCompleted = step.rawValue < currentStep.rawValue
        let status: FleetTheme.Status = isCurrent ? .attention : (isCompleted ? .ok : .neutral)
        let stateDescription = isCurrent ? "current step" : (isCompleted ? "completed" : "upcoming")

        return Button {
            currentStep = step
        } label: {
            HStack(spacing: FleetTheme.Spacing.xs) {
                Image(systemName: isCompleted ? "checkmark.circle.fill" : "\(step.stepNumber).circle.fill")
                    .foregroundStyle(status.color)
                    .accessibilityHidden(true)
                Text(step.shortLabel)
                    .font(FleetTheme.Typography.meta.weight(isCurrent ? .semibold : .regular))
                    .foregroundStyle(isCurrent ? .primary : .secondary)
            }
            .padding(.horizontal, FleetTheme.Spacing.s)
            .padding(.vertical, FleetTheme.Spacing.xs)
            .background(
                status.color.opacity(isCurrent ? 0.14 : 0.06),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Step \(step.stepNumber): \(step.title), \(stateDescription)")
        .accessibilityHint("Switches to step \(step.stepNumber).")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    @ViewBuilder
    private var stepHeaderTrailing: some View {
        switch currentStep {
        case .project:
            StatusBadge(
                projectFolderExists ? "Project Ready" : "Folder Missing",
                status: projectFolderExists ? .ok : .warning,
                systemImage: projectFolderExists ? "folder.fill" : "exclamationmark.triangle.fill"
            )
        case .team:
            HStack(spacing: FleetTheme.Spacing.s) {
                if store.isRefreshing {
                    StatusBadge("Scanning…", status: .running)
                }
                Button {
                    Task { await store.refreshAll() }
                } label: {
                    Label(store.isRefreshing ? "Refreshing…" : "Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(store.isRefreshing)
                .accessibilityLabel(store.isRefreshing ? "Refreshing team status" : "Refresh Team")
                .accessibilityHint("Scans your local machines and signed-in cloud services.")
            }
        case .safety:
            StatusBadge(
                store.safetyMode.title,
                status: store.safetyMode.themeStatus,
                systemImage: store.safetyMode.systemImage
            )
        }
    }

    // MARK: - Error Banner

    private var activeErrorMessage: String? {
        if let configError = store.configError, !configError.isEmpty {
            return configError
        }
        if let msg = store.commandMessage, msg.kind == .error, !msg.text.isEmpty {
            return msg.text
        }
        return nil
    }

    private func errorBanner(message: String) -> some View {
        FleetCard(padding: FleetTheme.Spacing.m) {
            HStack(alignment: .center, spacing: FleetTheme.Spacing.m) {
                StatusBadge("Needs Attention", status: .failure)
                Text(message)
                    .font(FleetTheme.Typography.content)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if store.configError != nil {
                    Button("Reload Settings") {
                        store.loadConfig()
                    }
                    .controlSize(.small)
                    .accessibilityLabel("Reload configuration settings")
                } else if store.commandMessage != nil {
                    Button("Dismiss") {
                        store.commandMessage = nil
                    }
                    .controlSize(.small)
                    .accessibilityLabel("Dismiss error message")
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: - Step Content

    @ViewBuilder
    private var stepContent: some View {
        switch currentStep {
        case .project:
            projectStepView
        case .team:
            teamStepView
        case .safety:
            safetyStepView
        }
    }

    // MARK: Step 1 — Pick your project

    private var projectStepView: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            FleetCard {
                HStack(alignment: .center, spacing: FleetTheme.Spacing.m) {
                    Image(systemName: projectFolderExists ? "folder.fill" : "folder.badge.questionmark")
                        .font(.title2)
                        .foregroundStyle(projectFolderExists ? Color.accentColor : FleetTheme.Status.warning.color)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        HStack(spacing: FleetTheme.Spacing.s) {
                            Text(store.activeProjectName)
                                .font(FleetTheme.Typography.cardTitle)
                            StatusBadge(
                                projectFolderExists ? "Active Project" : "Folder Not Found",
                                status: projectFolderExists ? .ok : .warning
                            )
                            if projectFolderExists, !activeBranchName.isEmpty {
                                Text(activeBranchName)
                                    .font(FleetTheme.Typography.meta.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if projectFolderExists {
                            Text(store.projectFolderPath)
                                .font(FleetTheme.Typography.meta.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } else {
                            Text("The selected project folder could not be found. Open another folder on your Mac.")
                                .font(FleetTheme.Typography.content)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .help(store.projectFolderPath)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(
                        projectFolderExists
                            ? "Active project \(store.activeProjectName), branch \(activeBranchName), path \(store.projectFolderPath)"
                            : "Active project \(store.activeProjectName), folder not found at \(store.projectFolderPath)"
                    )

                    Spacer()

                    Button {
                        store.promptForProjectFolder()
                    } label: {
                        Label("Open Folder…", systemImage: "folder.badge.plus")
                    }
                    .accessibilityLabel("Open project folder")
                    .accessibilityHint("Opens a folder picker to choose your repository.")
                }
            }
            .accessibilityElement(children: .contain)

            Text("Projects in your Code folder")
                .font(FleetTheme.Typography.sectionTitle)

            if store.discoveredCodeProjects.isEmpty {
                ContentUnavailableView {
                    Label("No projects found in your Code folder", systemImage: "folder")
                } description: {
                    Text("Open any repository folder on your Mac so Fleet knows which project to work on.")
                } actions: {
                    Button("Open Folder…") {
                        store.promptForProjectFolder()
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel("Open project folder")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                        ForEach(store.discoveredCodeProjects, id: \.self) { path in
                            discoveredProjectRow(path: path)
                        }
                    }
                    .padding(.vertical, FleetTheme.Spacing.xs)
                }
            }
        }
    }

    private func discoveredProjectRow(path: String) -> some View {
        let projectName = Self.projectDisplayName(for: path)
        let isSelected = Self.normalizedPath(path) == Self.normalizedPath(store.projectFolderPath)

        return Button {
            store.loadProjectFolder(path: path)
        } label: {
            FleetCard(padding: FleetTheme.Spacing.m) {
                HStack(spacing: FleetTheme.Spacing.m) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "folder")
                        .font(.title3)
                        .foregroundStyle(isSelected ? FleetTheme.Status.ok.color : .secondary)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        Text(projectName)
                            .font(FleetTheme.Typography.content.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(path)
                            .font(FleetTheme.Typography.meta.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer()

                    if isSelected {
                        StatusBadge("Selected", status: .ok)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .help(path)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(projectName), \(path)\(isSelected ? ", currently selected" : "")")
        .accessibilityHint(isSelected ? "Current active project." : "Selects \(projectName) as your active project.")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Step 2 — Meet your team

    private var teamStepView: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
            if store.orderedHosts.isEmpty && store.orderedCloudServices.isEmpty {
                if store.isRefreshing {
                    VStack(spacing: FleetTheme.Spacing.m) {
                        ProgressView()
                            .controlSize(.regular)
                        Text("Scanning your local machines and cloud services…")
                            .font(FleetTheme.Typography.content)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Scanning your local machines and cloud services")
                } else {
                    ContentUnavailableView {
                        Label("No team members detected yet", systemImage: "person.3")
                    } description: {
                        Text("Refresh to scan your local machines and signed-in cloud services.")
                    } actions: {
                        Button("Refresh") {
                            Task { await store.refreshAll() }
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityLabel("Refresh team members")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.l) {
                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                            HStack(spacing: FleetTheme.Spacing.s) {
                                Text("Local Machines")
                                    .font(FleetTheme.Typography.sectionTitle)
                                StatusBadge("Free", status: .ok, systemImage: "cpu")
                            }

                            if store.orderedHosts.isEmpty {
                                FleetCard(padding: FleetTheme.Spacing.m) {
                                    Text("No local machines configured.")
                                        .font(FleetTheme.Typography.content)
                                        .foregroundStyle(.secondary)
                                }
                            } else {
                                ForEach(store.orderedHosts, id: \.0.id) { host, hostState in
                                    hostRow(host: host, state: hostState)
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                            HStack(spacing: FleetTheme.Spacing.s) {
                                Text("Cloud Services")
                                    .font(FleetTheme.Typography.sectionTitle)
                                StatusBadge("Paid plan or usage", status: .attention, systemImage: "cloud")
                            }

                            if store.orderedCloudServices.isEmpty {
                                FleetCard(padding: FleetTheme.Spacing.m) {
                                    Text("No cloud services configured.")
                                        .font(FleetTheme.Typography.content)
                                        .foregroundStyle(.secondary)
                                }
                            } else {
                                ForEach(store.orderedCloudServices, id: \.0.id) { service, snapshot in
                                    cloudServiceRow(service: service, snapshot: snapshot)
                                }
                            }
                        }
                    }
                    .padding(.vertical, FleetTheme.Spacing.xs)
                }
            }
        }
    }

    private func hostRow(host: HostConfig, state: HostState) -> some View {
        let isOnline = state.reachability.isOnline
        let badgeText: String
        let badgeStatus: FleetTheme.Status
        if isOnline {
            badgeText = "Online"
            badgeStatus = .ok
        } else if state.isProbing {
            badgeText = "Checking…"
            badgeStatus = .running
        } else {
            badgeText = "Offline"
            badgeStatus = .neutral
        }

        let detail = hostSubtitle(for: host, state: state)
        let offlineReason: String? = {
            if case .offline(let reason) = state.reachability, !reason.isEmpty {
                return reason
            }
            return nil
        }()

        return FleetCard(padding: FleetTheme.Spacing.m) {
            HStack(spacing: FleetTheme.Spacing.m) {
                Image(systemName: host.isLocal ? "laptopcomputer" : "desktopcomputer")
                    .font(.title3)
                    .foregroundStyle(isOnline ? FleetTheme.Status.ok.color : .secondary)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    Text(host.name)
                        .font(FleetTheme.Typography.content.weight(.semibold))
                    if let detail {
                        Text(detail)
                            .font(FleetTheme.Typography.meta)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                StatusBadge(badgeText, status: badgeStatus)
            }
        }
        .help(offlineReason ?? detail ?? host.name)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(host.name), \(detail ?? "local machine"), \(badgeText)")
    }

    private func hostSubtitle(for host: HostConfig, state: HostState) -> String? {
        var parts: [String] = []
        if let hardware = host.hardware, !hardware.isEmpty {
            parts.append(hardware)
        } else if let role = host.role, !role.isEmpty {
            parts.append(role)
        }
        if state.modelCount > 0 {
            parts.append("\(state.modelCount) \(state.modelCount == 1 ? "model" : "models") available")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func cloudServiceRow(service: CloudServicePlanConfig, snapshot: CloudServiceSnapshot?) -> some View {
        let isSignedIn = snapshot?.isAuthenticated == true
        let badgeText: String
        let badgeStatus: FleetTheme.Status
        if !service.enabled {
            badgeText = "Disabled"
            badgeStatus = .neutral
        } else if isSignedIn {
            badgeText = "Signed in"
            badgeStatus = .ok
        } else {
            badgeText = "Not signed in"
            badgeStatus = .neutral
        }

        let canOpenSignIn = service.enabled && !isSignedIn && !service.webLoginURL.isEmpty

        return FleetCard(padding: FleetTheme.Spacing.m) {
            HStack(spacing: FleetTheme.Spacing.m) {
                Image(systemName: "cloud.fill")
                    .font(.title3)
                    .foregroundStyle(isSignedIn ? FleetTheme.Status.ok.color : .secondary)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    Text(service.displayName)
                        .font(FleetTheme.Typography.content.weight(.semibold))
                    Text(service.planName)
                        .font(FleetTheme.Typography.meta)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(service.displayName), \(service.planName), \(badgeText)")

                Spacer()

                if canOpenSignIn {
                    Button("Open Sign-In") {
                        store.openCloudWebLogin(service)
                    }
                    .controlSize(.small)
                    .accessibilityLabel("Open sign-in page for \(service.displayName)")
                }

                StatusBadge(badgeText, status: badgeStatus)
            }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: Step 3 — Choose how careful Fleet should be

    private var safetyStepView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.m) {
                if store.safetyModeIsInconsistent {
                    FleetCard(padding: FleetTheme.Spacing.m) {
                        HStack(alignment: .center, spacing: FleetTheme.Spacing.m) {
                            StatusBadge("Settings Disagree", status: .warning)
                            Text("Some underlying settings disagree. Pick a safety mode below to align them.")
                                .font(FleetTheme.Typography.content)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Align Settings") {
                                store.setSafetyMode(store.safetyMode)
                            }
                            .controlSize(.small)
                            .accessibilityLabel("Align settings to \(store.safetyMode.title)")
                        }
                    }
                }

                ForEach(SafetyMode.allCases) { mode in
                    safetyModeCard(mode: mode)
                }

                guidedRehearsalCard
            }
            .padding(.vertical, FleetTheme.Spacing.xs)
        }
    }

    private func safetyModeCard(mode: SafetyMode) -> some View {
        let isSelected = store.safetyMode == mode
        let status = mode.themeStatus

        return Button {
            store.setSafetyMode(mode)
        } label: {
            HStack(alignment: .top, spacing: FleetTheme.Spacing.m) {
                Image(systemName: mode.systemImage)
                    .font(.title2)
                    .foregroundStyle(status.color)
                    .frame(width: 32, height: 32)
                    .background(status.color.opacity(0.14), in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    HStack(spacing: FleetTheme.Spacing.s) {
                        Text(mode.title)
                            .font(FleetTheme.Typography.cardTitle)
                            .foregroundStyle(.primary)

                        if mode == .rehearse {
                            StatusBadge("Recommended for first run", status: .simulated)
                        }
                    }

                    Text(mode.explanation)
                        .font(FleetTheme.Typography.content)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                if isSelected {
                    StatusBadge("Selected", status: status)
                }
            }
            .padding(FleetTheme.Spacing.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? status.color.opacity(0.08) : Color.clear,
                in: RoundedRectangle(cornerRadius: FleetTheme.Radius.card)
            )
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.card))
            .overlay(
                RoundedRectangle(cornerRadius: FleetTheme.Radius.card)
                    .strokeBorder(isSelected ? status.color : Color.secondary.opacity(0.25), lineWidth: isSelected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(mode.title). \(mode.explanation)\(mode == .rehearse ? ". Recommended for first run." : "")\(isSelected ? ". Currently selected." : "")")
        .accessibilityHint("Sets the global safety mode to \(mode.title).")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var guidedRehearsalCard: some View {
        FleetCard(padding: FleetTheme.Spacing.m) {
            HStack(alignment: .center, spacing: FleetTheme.Spacing.m) {
                Image(systemName: "theatermasks.fill")
                    .font(.title3)
                    .foregroundStyle(FleetTheme.Status.simulated.color)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    Text("Want to see how a mission works first?")
                        .font(FleetTheme.Typography.cardTitle)
                    Text("Start a guided rehearsal mission on \(store.activeProjectName). Nothing is changed on disk or sent to cloud providers.")
                        .font(FleetTheme.Typography.content)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)

                Spacer()

                Button("Start Rehearsal Mission") {
                    startGuidedRehearsalMission()
                }
                .accessibilityLabel("Start Rehearsal Mission")
                .accessibilityHint("Switches to Rehearse mode, starts a sample mission on \(store.activeProjectName), and closes onboarding.")
            }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: - Footer

    private var footerBar: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            HStack {
                if let previousStep = currentStep.previous {
                    Button("Back") {
                        currentStep = previousStep
                    }
                    .accessibilityLabel("Back to \(previousStep.title)")
                }

                Spacer()

                if let nextStep = currentStep.next {
                    Button("Continue") {
                        currentStep = nextStep
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .accessibilityLabel("Continue to \(nextStep.title)")
                    .accessibilityHint("Advances to the next onboarding step.")
                } else {
                    Button("Start Using Fleet") {
                        completeOnboarding()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .accessibilityLabel("Start Using Fleet")
                    .accessibilityHint("Finishes onboarding and opens the Simple interface.")
                }
            }

            HStack {
                Text("Prefer the full control plane? Switch to Wired in View ▸ Interface.")
                    .font(FleetTheme.Typography.meta)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
    }

    // MARK: - Helpers & Actions

    private var projectFolderExists: Bool {
        let trimmed = store.projectFolderPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: trimmed, isDirectory: &isDir) && isDir.boolValue
    }

    private var activeBranchName: String {
        let branch = store.selectedTargetBranch.trimmingCharacters(in: .whitespacesAndNewlines)
        if !branch.isEmpty { return branch }
        if let gitBranch = store.projectContext?.gitBranch.trimmingCharacters(in: .whitespacesAndNewlines),
           !gitBranch.isEmpty {
            return gitBranch
        }
        return ""
    }

    private func startGuidedRehearsalMission() {
        store.setSafetyMode(.rehearse)
        let mission = store.createMission(
            goal: "Summarize the project structure and suggest the top readiness improvements for \(store.activeProjectName).",
            title: "First rehearsal on \(store.activeProjectName)",
            acceptanceCriteria: [
                "Outline the main targets and entry points",
                "Highlight any immediate build or test risks"
            ]
        )
        store.startMission(mission.id)
        completeOnboarding()
    }

    private func completeOnboarding() {
        onboardingComplete = true
        dismiss()
    }

    private static func projectDisplayName(for path: String) -> String {
        let name = URL(fileURLWithPath: path).lastPathComponent
        return name.isEmpty ? path : name
    }

    private static func normalizedPath(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
    }
}
