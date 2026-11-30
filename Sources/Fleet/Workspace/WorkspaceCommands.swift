import FleetCore
import SwiftUI

/// View-menu commands for the adaptive workspace. Shortcuts were chosen to avoid existing ones:
/// ⌘R refresh, ⌘K command bar, ⌘P prompt studio, ⌘N / ⇧⌘N new, ⌘1–⌘5 Simple destinations, ⌥⌘W interface,
/// ⌃⌘F system full screen, ⌘S settings save.
struct WorkspaceCommands: Commands {
    let store: FleetStore

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button("Toggle Navigation") { store.workspace.toggleSidebar() }
                .keyboardShortcut("s", modifiers: [.command, .control])
            Button("Toggle Inspector") { store.workspace.toggleInspector() }
                .keyboardShortcut("i", modifiers: [.command, .option])
            Button("Toggle Bottom Panel") { store.workspace.toggleBottomWorkspace() }
                .keyboardShortcut("y", modifiers: [.command, .shift])
            Button(store.workspace.isFocusMode ? "Exit Focus Mode" : "Enter Focus Mode") { store.workspace.toggleFocusMode() }
                .keyboardShortcut("f", modifiers: [.command, .option])
            Divider()
            Button("Fit Canvas to Window") { store.workspace.requestFitCanvas() }
                .keyboardShortcut("0", modifiers: [.command, .option])
            Button("Zoom to Selection") { store.workspace.requestZoomToSelection() }
                .keyboardShortcut("0", modifiers: [.command, .option, .shift])
            Button(store.workspace.isCanvasFullScreen ? "Exit Full-Screen Canvas" : "Full-Screen Canvas") {
                store.workspace.isCanvasFullScreen.toggle()
            }
            .keyboardShortcut(.return, modifiers: [.command, .option])
            Divider()
            Button("Reset Workspace Layout") { store.workspace.resetLayout() }
        }
    }
}
