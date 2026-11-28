import AppKit

/// Reproducible layout captures for `reports/ux-audit`: `--window-size=1280x800` sizes the main window's
/// content to exact logical points after launch. No effect without the argument.
enum LayoutSnapshotHarness {
    @MainActor
    static func applyLaunchArguments() {
        guard let arg = CommandLine.arguments.first(where: { $0.hasPrefix("--window-size=") }) else { return }
        let parts = arg.dropFirst("--window-size=".count).split(separator: "x").compactMap { Double($0) }
        guard parts.count == 2, parts[0] >= 600, parts[1] >= 400 else { return }
        let size = NSSize(width: parts[0], height: parts[1])
        Task { @MainActor in
            for _ in 0..<40 {
                if let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) {
                    window.setContentSize(size)
                    window.setFrameOrigin(NSPoint(x: 0, y: (window.screen?.visibleFrame.maxY ?? 1000) - window.frame.height))
                    return
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }
}
