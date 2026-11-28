import AppKit
import FleetCore
import SwiftUI

/// Compact project switcher shown at the top of the Simple sidebar.
/// Displays the active project name, target branch, and modified file count,
/// while keeping the full filesystem path in `.help`.
struct ProjectSwitcherView: View {
    @Environment(FleetStore.self) private var store

    private var activeProjectPath: String {
        store.projectFolderPath.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasActiveProjectPath: Bool {
        !activeProjectPath.isEmpty
    }

    private var branchName: String {
        let trimmed = store.selectedTargetBranch.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "main" : trimmed
    }

    private var changedCount: Int {
        store.changedProjectFiles.count
    }

    private var changedSummary: String {
        changedCount == 0 ? "No changes" : "\(changedCount) changed"
    }

    private var subtitleText: String {
        guard hasActiveProjectPath else { return "Choose a project folder" }
        return "\(branchName) · \(changedSummary)"
    }

    private var helpText: String {
        hasActiveProjectPath ? activeProjectPath : "Choose a project folder"
    }

    private var accessibilityLabelText: String {
        guard hasActiveProjectPath else {
            return "Project: No project selected"
        }
        return "Project: \(store.activeProjectName), Branch: \(branchName), \(changedSummary)"
    }

    private var recentOrDiscoveredProjects: [String] {
        var seen = Set<String>()
        var result: [String] = []

        for path in store.discoveredCodeProjects {
            let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let normalized = Self.normalizedPath(trimmed)
            if !normalized.isEmpty, seen.insert(normalized).inserted {
                result.append(trimmed)
            }
        }

        if hasActiveProjectPath {
            let normalizedCurrent = Self.normalizedPath(activeProjectPath)
            if !normalizedCurrent.isEmpty, seen.insert(normalizedCurrent).inserted {
                result.insert(activeProjectPath, at: 0)
            }
        }

        return result
    }

    var body: some View {
        let currentNormalized = Self.normalizedPath(activeProjectPath)

        Menu {
            Section("Projects") {
                if recentOrDiscoveredProjects.isEmpty {
                    Text("No recent projects")
                        .font(FleetTheme.Typography.meta)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(recentOrDiscoveredProjects, id: \.self) { path in
                        let name = Self.displayName(for: path)
                        let isCurrent = !currentNormalized.isEmpty && Self.normalizedPath(path) == currentNormalized
                        Button {
                            store.loadProjectFolder(path: path)
                        } label: {
                            Label(name, systemImage: isCurrent ? "checkmark" : "folder")
                        }
                        .help(path)
                        .accessibilityLabel(isCurrent ? "\(name), current project" : "Switch to \(name)")
                    }
                }
            }

            Divider()

            Button {
                store.promptForProjectFolder()
            } label: {
                Label("Open Project Folder…", systemImage: "folder.badge.plus")
            }
            .accessibilityLabel("Open Project Folder")
            .accessibilityHint("Choose a project folder to open in Fleet")

            Button {
                store.promptAndLaunchNewInstance()
            } label: {
                Label("Open in Separate Window…", systemImage: "plus.square.on.square")
            }
            .accessibilityLabel("Open in Separate Window")
            .accessibilityHint("Open another project folder in a separate Fleet window")

            Button {
                revealInFinder()
            } label: {
                Label("Reveal in Finder", systemImage: "folder")
            }
            .disabled(!hasActiveProjectPath)
            .accessibilityLabel(hasActiveProjectPath ? "Reveal \(store.activeProjectName) in Finder" : "Reveal in Finder")
            .accessibilityHint("Shows the active project folder in Finder")
        } label: {
            HStack(spacing: FleetTheme.Spacing.s) {
                Image(systemName: hasActiveProjectPath ? "folder.fill" : "folder.badge.questionmark")
                    .font(FleetTheme.Typography.sectionTitle)
                    .foregroundStyle(hasActiveProjectPath ? Color.accentColor : .secondary)
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(store.activeProjectName)
                        .font(FleetTheme.Typography.cardTitle)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Text(subtitleText)
                        .font(FleetTheme.Typography.meta)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: FleetTheme.Spacing.xs)

                Image(systemName: "chevron.up.chevron.down")
                    .font(FleetTheme.Typography.meta.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, FleetTheme.Spacing.m)
            .padding(.vertical, FleetTheme.Spacing.s)
            .frame(maxWidth: .infinity, minHeight: 52, idealHeight: 56, maxHeight: 56, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
            .overlay(
                RoundedRectangle(cornerRadius: FleetTheme.Radius.control)
                    .strokeBorder(.separator.opacity(0.5))
            )
            .contentShape(RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .help(helpText)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityValue(hasActiveProjectPath ? changedSummary : "No project selected")
        .accessibilityHint("Opens the project switcher menu")
    }

    private func revealInFinder() {
        let path = activeProjectPath
        guard !path.isEmpty else { return }
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
    }

    private static func displayName(for path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "No project" }
        let name = URL(fileURLWithPath: trimmed).lastPathComponent
        return name.isEmpty ? trimmed : name
    }

    private static func normalizedPath(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return URL(fileURLWithPath: trimmed).standardizedFileURL.path
    }
}
