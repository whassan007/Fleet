import FleetCore
import SwiftUI

/// Settings tab for the Simple interface: interface mode, global safety mode,
/// mission notifications, and onboarding reset.
struct InterfaceSettingsView: View {
    @Environment(FleetStore.self) private var store
    @AppStorage(InterfaceMode.storageKey) private var interfaceModeRaw = InterfaceMode.defaultMode.rawValue
    @AppStorage("fleet.simple.notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("fleet.simple.onboardingComplete") private var onboardingComplete = false

    private var selectedInterfaceMode: InterfaceMode {
        InterfaceMode(rawValue: interfaceModeRaw) ?? InterfaceMode.defaultMode
    }

    private var interfaceModeBinding: Binding<InterfaceMode> {
        Binding(
            get: { selectedInterfaceMode },
            set: { interfaceModeRaw = $0.rawValue }
        )
    }

    private var safetyModeBinding: Binding<SafetyMode> {
        Binding(
            get: { store.safetyMode },
            set: { store.setSafetyMode($0) }
        )
    }

    private var activeErrorText: String? {
        if let configError = store.configError, !configError.isEmpty {
            return configError
        }
        if let message = store.commandMessage, message.kind == .error, !message.text.isEmpty {
            return message.text
        }
        return nil
    }

    var body: some View {
        Form {
            if let errorText = activeErrorText {
                errorSection(errorText)
            }
            interfaceSection
            safetyModeSection
            notificationsSection
            onboardingSection
        }
        .formStyle(.grouped)
        .frame(maxWidth: 900)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func errorSection(_ message: String) -> some View {
        Section("Status") {
            HStack(alignment: .firstTextBaseline, spacing: FleetTheme.Spacing.m) {
                StatusBadge("Settings error", status: .failure)
                Text(message)
                    .font(FleetTheme.Typography.content)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, FleetTheme.Spacing.xs)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Settings error: \(message)")
        }
    }

    private var interfaceSection: some View {
        Section("Interface") {
            LabeledContent("Active Interface") {
                StatusBadge(
                    selectedInterfaceMode.title,
                    status: selectedInterfaceMode == .simple ? .ok : .attention,
                    systemImage: selectedInterfaceMode == .simple ? "sparkles" : "slider.horizontal.3"
                )
            }

            Picker("Interface", selection: interfaceModeBinding) {
                ForEach(InterfaceMode.allCases) { mode in
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        Text(mode.title)
                            .font(FleetTheme.Typography.body)
                        Text(mode.explanation)
                            .font(FleetTheme.Typography.content)
                            .foregroundStyle(.secondary)
                    }
                    .tag(mode)
                    .accessibilityLabel("Select an interface mode: \(mode.title). \(mode.explanation)")
                }
            }
            .pickerStyle(.radioGroup)
            .accessibilityLabel("Select an interface mode")
            .accessibilityHint("Choose between the Simple workspace and the Wired control plane.")

            Text("You can switch between Simple and Wired at any time (⌥⌘W) without losing missions or project settings.")
                .font(FleetTheme.Typography.content)
                .foregroundStyle(.secondary)
        }
    }

    private var safetyModeSection: some View {
        Section("Safety Mode") {
            LabeledContent("Active Mode") {
                StatusBadge(
                    store.safetyMode.title,
                    status: store.safetyMode.themeStatus,
                    systemImage: store.safetyMode.systemImage
                )
            }

            Picker("Safety Mode", selection: safetyModeBinding) {
                ForEach(SafetyMode.allCases) { mode in
                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        Label(mode.title, systemImage: mode.systemImage)
                            .font(FleetTheme.Typography.body)
                        Text(mode.explanation)
                            .font(FleetTheme.Typography.content)
                            .foregroundStyle(.secondary)
                    }
                    .tag(mode)
                    .accessibilityLabel("Select safety mode: \(mode.title). \(mode.explanation)")
                }
            }
            .pickerStyle(.radioGroup)
            .accessibilityLabel("Safety Mode")
            .accessibilityHint("Controls whether Fleet simulates work, asks before making changes, or runs automatically.")

            Text("Applies everywhere in Fleet: missions, plans, and live runs always follow this safety mode.")
                .font(FleetTheme.Typography.content)
                .foregroundStyle(.secondary)

            if store.safetyModeIsInconsistent {
                HStack(alignment: .firstTextBaseline, spacing: FleetTheme.Spacing.m) {
                    StatusBadge("Settings disagree", status: .warning)
                    Text("Plan dry-run, auto-run, and live execution settings don't match. Fleet is using \(store.safetyMode.title) to stay safe until you align them.")
                        .font(FleetTheme.Typography.content)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Align Settings") {
                        store.setSafetyMode(store.safetyMode)
                    }
                    .controlSize(.small)
                    .help("Update plan dry-run, auto-run, and live execution settings to match \(store.safetyMode.title) mode.")
                    .accessibilityLabel("Align settings to \(store.safetyMode.title)")
                    .accessibilityHint("Updates plan dry-run, auto-run, and live execution settings to match \(store.safetyMode.title) mode.")
                }
                .padding(.vertical, FleetTheme.Spacing.xs)
                .help("Plan dry-run, auto-run, and live execution switches are set to different levels. Click Align Settings to synchronize them.")
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Settings disagree with \(store.safetyMode.title) mode")
                .accessibilityHint("Use Align Settings to synchronize plan dry-run, auto-run, and live execution settings.")
            }
        }
    }

    private var notificationsSection: some View {
        Section("Notifications") {
            Toggle("Notify when missions finish or need my attention", isOn: $notificationsEnabled)
                .font(FleetTheme.Typography.body)
                .accessibilityLabel("Notify when missions finish or need my attention")
                .accessibilityHint("Sends a notification when a mission is ready to review, waiting for approval, or needs a decision.")
            Text("Send a notification when a mission is ready to review, waiting for approval, or needs a decision.")
                .font(FleetTheme.Typography.content)
                .foregroundStyle(.secondary)
        }
    }

    private var onboardingSection: some View {
        Section("Onboarding") {
            LabeledContent {
                HStack(spacing: FleetTheme.Spacing.s) {
                    StatusBadge(
                        onboardingComplete ? "Completed" : "Ready in Simple",
                        status: onboardingComplete ? .neutral : .ok
                    )
                    Button("Open Welcome Guide") {
                        interfaceModeRaw = InterfaceMode.simple.rawValue
                        onboardingComplete = false
                    }
                    .help("Switch to the Simple interface and open the 3-step welcome guide.")
                    .accessibilityLabel("Open Welcome Guide")
                    .accessibilityHint("Switches to the Simple interface and reopens the welcome guide.")
                }
            } label: {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                    Text("Welcome Guide")
                        .font(FleetTheme.Typography.body)
                    Text("Walk through choosing a project folder, checking your machines, and running a rehearsal mission.")
                        .font(FleetTheme.Typography.content)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
