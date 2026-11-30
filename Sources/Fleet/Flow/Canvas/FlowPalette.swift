import SwiftUI

/// The one place the Flow canvas declares raw colors. `FlowStatus.color` and `MachinePalette.color(for:)` read
/// from here; surfaces come from `FleetTheme.Surface`. Status is never shown by color alone: every use pairs it
/// with `FlowStatus.systemImage` and `FlowStatus.label`.
enum FlowPalette {
    enum Status {
        static let idle = Color(red: 0.55, green: 0.59, blue: 0.67)
        static let chosen = Color(red: 0.45, green: 0.67, blue: 1.00)
        static let running = Color(red: 0.30, green: 0.72, blue: 1.00)
        static let done = Color(red: 0.24, green: 0.82, blue: 0.88)
        static let evaluated = Color(red: 0.62, green: 0.56, blue: 1.00)
        static let verified = Color(red: 0.30, green: 0.90, blue: 0.56)
        static let learned = Color(red: 0.96, green: 0.78, blue: 0.30)
        static let retrying = Color(red: 1.00, green: 0.82, blue: 0.30)
        static let recovering = Color(red: 1.00, green: 0.58, blue: 0.24)
        static let replanning = Color(red: 0.72, green: 0.50, blue: 1.00)
        static let failed = Color(red: 1.00, green: 0.38, blue: 0.42)
    }

    enum Machine {
        static let gemini = Color(red: 0.52, green: 0.42, blue: 1.00)
        static let dgx = Color(red: 0.30, green: 0.92, blue: 0.45)
        static let jetson = Color(red: 0.12, green: 0.86, blue: 0.96)
        static let rtx = Color(red: 1.00, green: 0.68, blue: 0.18)
        static let laptop = Color(red: 1.00, green: 0.44, blue: 0.30)
        static let macbook = Color(red: 0.28, green: 0.65, blue: 1.00)
        static let studio = Color(red: 0.92, green: 0.38, blue: 0.82)
        static let gb10 = Color(red: 0.25, green: 0.95, blue: 0.75)
        static let codex = Color(red: 0.20, green: 0.88, blue: 0.68)
        static let claude = Color(red: 0.94, green: 0.56, blue: 0.36)
        static let other = Color(red: 0.55, green: 0.62, blue: 0.75)
    }

    /// Text on the dark canvas surfaces.
    enum Ink {
        static let primary = Color.white
        static let secondary = Color.white.opacity(0.74)
        static let tertiary = Color.white.opacity(0.58)
    }

    /// Edges, grid and decoration on the canvas.
    enum Line {
        static let track = Color.white.opacity(0.16)
        static let grid = Color.white.opacity(0.045)
        static let recovery = Status.recovering
        static let flowDash = Color.white.opacity(0.7)
        static let hover = Color.white.opacity(0.45)
        static let selection = Color.white
    }
}
