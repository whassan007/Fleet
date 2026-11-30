import FleetCore
import SwiftUI

/// Settings → Appearance tab: Workspace layout mode, live display profile readout,
/// text scale slider, Focus Mode toggle, layout reset, and workspace keyboard shortcuts.
struct AppearanceSettingsView: View {
    @Environment(FleetStore.self) private var store

    private struct ShortcutItem: Identifiable {
        let id: String
        let action: String
        let keys: String
    }

    private let shortcuts: [ShortcutItem] = [
        .init(id: "nav", action: "Toggle Navigation", keys: "⌃⌘S"),
        .init(id: "inspector", action: "Toggle Inspector", keys: "⌥⌘I"),
        .init(id: "bottom", action: "Toggle Bottom Panel", keys: "⇧⌘Y"),
        .init(id: "focus", action: "Enter / Exit Focus Mode", keys: "⌥⌘F"),
        .init(id: "fit", action: "Fit Canvas to Window", keys: "⌥⌘0"),
        .init(id: "zoom-selection", action: "Zoom to Selection", keys: "⌥⇧⌘0"),
        .init(id: "fullscreen-canvas", action: "Full-Screen Canvas", keys: "⌥⌘↩"),
        .init(id: "command-bar", action: "Focus Command Bar", keys: "⌘K"),
        .init(id: "interface", action: "Switch Simple / Wired Interface", keys: "⌥⌘W"),
        .init(id: "prompt-studio", action: "AI Prompt Studio", keys: "⌘P"),
        .init(id: "refresh", action: "Refresh All Hosts", keys: "⌘R")
    ]

    private var layoutModeBinding: Binding<WorkspaceLayoutMode> {
        Binding(
            get: { store.workspace.preferences.layoutMode },
            set: { store.workspace.preferences.layoutMode = $0 }
        )
    }

    private var textScaleBinding: Binding<Double> {
        Binding(
            get: { store.workspace.preferences.textScale },
            set: { store.workspace.preferences.textScale = $0 }
        )
    }

    private var focusModeBinding: Binding<Bool> {
        Binding(
            get: { store.workspace.isFocusMode },
            set: { enabled in
                if enabled != store.workspace.isFocusMode {
                    store.workspace.toggleFocusMode()
                }
            }
        )
    }

    var body: some View {
        let ws = store.workspace
        let layout = ws.layout
        let widthPt = Int(ws.windowSize.width.rounded())
        let heightPt = Int(ws.windowSize.height.rounded())
        let scalePct = Int((ws.preferences.textScale * 100).rounded())

        Form {
            Section("Workspace Layout") {
                HStack(spacing: FleetTheme.Spacing.s) {
                    Image(systemName: "macwindow")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text("Current profile: \(layout.profile.title) (\(widthPt)×\(heightPt) pt)")
                        .workspaceFont(.bodyEmphasis)
                    Spacer()
                    StatusBadge(
                        layoutSummaryLabel(layout),
                        status: layout.isFocus ? .attention : .ok,
                        systemImage: layout.isFocus ? "viewfinder.circle.fill" : "rectangle.3.group"
                    )
                }
                .accessibilityElement(children: .combine)

                Picker("Workspace Layout", selection: layoutModeBinding) {
                    ForEach(WorkspaceLayoutMode.allCases) { mode in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(mode.title)
                                .workspaceFont(.bodyEmphasis)
                            Text(mode.explanation)
                                .workspaceFont(.secondary)
                                .foregroundStyle(.secondary)
                        }
                        .tag(mode)
                        .accessibilityLabel("\(mode.title): \(mode.explanation)")
                    }
                }
                .pickerStyle(.radioGroup)
                .help("Choose how navigation, inspector, and toolbars adapt to your window size.")
                .accessibilityLabel("Workspace Layout")

                Toggle("Focus Mode", isOn: focusModeBinding)
                    .workspaceFont(.body)
                    .help("Hide navigation and secondary chrome to focus on the canvas, objective, and validation (⌥⌘F).")
                    .accessibilityLabel("Focus Mode")

                Text("Focus Mode hides navigation and the command bar while keeping run controls, objective status, and on-demand inspector access.")
                    .workspaceFont(.secondary)
                    .foregroundStyle(.secondary)
            }

            Section("Text Size") {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    HStack(spacing: FleetTheme.Spacing.m) {
                        Text("Text scale")
                            .workspaceFont(.body)
                        Slider(
                            value: textScaleBinding,
                            in: WorkspaceAppearancePreferences.textScaleRange,
                            step: 0.05
                        )
                        .help("Adjust text size across all Wired workspaces (85% to 150%).")
                        .accessibilityLabel("Text size scale")
                        .accessibilityValue("\(scalePct) percent")

                        Text("\(scalePct)%")
                            .workspaceFont(.numeric)
                            .frame(minWidth: 44, alignment: .trailing)

                        if abs(ws.preferences.textScale - 1.0) > 0.001 {
                            Button("Default") {
                                ws.preferences.textScale = 1.0
                            }
                            .controlSize(.small)
                            .help("Reset text scale to 100%")
                            .accessibilityLabel("Reset text size to 100 percent")
                        }
                    }

                    VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                        Text("Preview — Primary body text stays readable at every window width.")
                            .workspaceFont(.body)
                        Text("Secondary metadata · 13 pt base body / 12 pt secondary scaled to \(scalePct)%.")
                            .workspaceFont(.secondary)
                            .foregroundStyle(.secondary)
                    }
                    .padding(FleetTheme.Spacing.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
                }
            }

            Section("Reset") {
                LabeledContent {
                    Button("Reset Workspace Layout") {
                        ws.resetLayout()
                    }
                    .help("Restore Automatic layout mode, default panel sizes, visibility, and 100% text scale.")
                    .accessibilityLabel("Reset Workspace Layout")
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Workspace Layout Defaults")
                            .workspaceFont(.body)
                        Text("Restores Automatic mode, default sidebar/inspector/bottom sizes, and 100% text scale. Saved project prompt drafts are preserved.")
                            .workspaceFont(.secondary)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Keyboard Shortcuts") {
                ForEach(shortcuts) { item in
                    LabeledContent {
                        Text(item.keys)
                            .workspaceFont(.monoSmall)
                            .padding(.horizontal, FleetTheme.Spacing.s)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                    } label: {
                        Text(item.action)
                            .workspaceFont(.body)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .environment(\.workspaceTextScale, ws.textScale)
    }

    private func layoutSummaryLabel(_ layout: WorkspaceLayout) -> String {
        let nav: String = switch layout.navigation {
        case .full: "Full sidebar"
        case .iconOnly: "Icon rail"
        case .hidden: "Hidden nav"
        }
        let insp: String = switch layout.inspectorPresentation {
        case .docked: "Docked inspector"
        case .overlay: "Overlay inspector"
        case .bottom: "Bottom inspector"
        case .hidden: "No inspector"
        }
        return "\(nav) · \(insp)"
    }
}
