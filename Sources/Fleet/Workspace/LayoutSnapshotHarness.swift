import AppKit
import FleetCore
import ObjectiveC
import SwiftUI

/// Reproducible layout captures for `reports/ux-audit`. Inactive unless launched with these arguments:
///   --window-size=1280x800      main window frame in logical points (may exceed the display; rendering is offscreen-safe)
///   --select=flow               sidebar destination (overview, flow, quality, learning, git, resources, activity, recovery,
///                               studio, livestats, releasenotes)
///   --snapshot=/abs/path.png    render the window in-process to PNG (no Screen Recording permission needed)
///   --snapshot-delay=6          seconds to wait before rendering (default 6)
///   --quit-after-snapshot       terminate after writing the PNG and its .json measurement sidecar
enum LayoutSnapshotHarness {
    private static func value(_ name: String) -> String? {
        CommandLine.arguments.first { $0.hasPrefix("--\(name)=") }.map { String($0.dropFirst(name.count + 3)) }
    }

    static var isActive: Bool { value("window-size") != nil || value("snapshot") != nil || value("select") != nil }

    @MainActor
    static func run(store: FleetStore) async {
        guard isActive else { return }
        if let sel = value("select"), let item = sidebarItem(sel) { store.selection = item }
        var window: NSWindow?
        for _ in 0..<60 {
            window = NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
            if window != nil { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        guard let window else { return }
        if let sizeArg = value("window-size") {
            let p = sizeArg.split(separator: "x").compactMap { Double($0) }
            if p.count == 2, p[0] >= 600, p[1] >= 400 {
                allowFramesLargerThanScreen(window)
                window.setFrame(NSRect(x: 0, y: 0, width: p[0], height: p[1]), display: true)
            }
        }
        guard let path = value("snapshot") else { return }
        let delay = value("snapshot-delay").flatMap(Double.init) ?? 6
        try? await Task.sleep(for: .seconds(delay))
        writeSnapshot(window: window, store: store, to: URL(fileURLWithPath: path))
        if CommandLine.arguments.contains("--quit-after-snapshot") { NSApp.terminate(nil) }
    }

    /// Capture-only: titled windows are clamped to the visible screen, so the acceptance sizes larger than this
    /// display (e.g. 3440×1440 on a laptop) could not otherwise be rendered. Applied only in harness processes.
    @MainActor
    private static func allowFramesLargerThanScreen(_ window: NSWindow) {
        let cls: AnyClass = type(of: window)
        let sel = #selector(NSWindow.constrainFrameRect(_:to:))
        guard let method = class_getInstanceMethod(cls, sel) else { return }
        let passthrough: @convention(block) (NSWindow, NSRect, NSScreen?) -> NSRect = { _, rect, _ in rect }
        class_replaceMethod(cls, sel, imp_implementationWithBlock(passthrough), method_getTypeEncoding(method))
    }

    @MainActor
    private static func writeSnapshot(window: NSWindow, store: FleetStore, to url: URL) {
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        var info: [String: Any] = [
            "windowFrame": ["width": window.frame.width, "height": window.frame.height],
            "pixelSize": ["width": rep.pixelsWide, "height": rep.pixelsHigh],
            "capturedAt": ISO8601DateFormatter().string(from: Date()),
        ]
        info.merge(measurements(store: store)) { a, _ in a }
        if let data = try? JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: url.deletingPathExtension().appendingPathExtension("json"))
        }
    }

    @MainActor
    private static func measurements(store: FleetStore) -> [String: Any] {
        let ws = store.workspace
        let layout = ws.layout
        let canvas = WorkspaceLayoutPolicy.canvasWidth(windowWidth: Double(ws.windowSize.width), layout: layout,
                                                       sidebarVisible: ws.isSidebarVisible, sidebarWidth: Double(ws.sidebarWidth),
                                                       inspectorVisible: ws.isInspectorVisible, inspectorWidth: Double(ws.inspectorWidth))
        return [
            "contentSize": ["width": ws.windowSize.width, "height": ws.windowSize.height],
            "profile": layout.profile.rawValue, "mode": ws.preferences.layoutMode.rawValue,
            "navigation": layout.navigation.rawValue, "inspectorPresentation": layout.inspectorPresentation.rawValue,
            "sidebarVisible": ws.isSidebarVisible, "inspectorVisible": ws.isInspectorVisible,
            "bottomState": ws.preferences.bottomState.rawValue, "bottomHeight": ws.bottomHeight,
            "policyCanvasWidth": canvas,
            "policyCanvasFraction": ws.windowSize.width > 0 ? canvas / Double(ws.windowSize.width) : 0,
        ]
    }

    private static func sidebarItem(_ s: String) -> SidebarItem? {
        switch s.lowercased() {
        case "overview", "home": .overview
        case "flow": .flow
        case "quality": .workspace(.qualityCenter)
        case "learning": .workspace(.learningCenter)
        case "git": .gitOperations
        case "resources", "cloud": .cloudServices
        case "activity": .activity
        case "recovery": .recovery
        case "studio": .studio
        case "livestats": .liveStats
        case "releasenotes": .releaseNotes
        default: nil
        }
    }
}
