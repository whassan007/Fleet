# Adaptive Workspace (Wired interface)

Fleet's Wired interface adapts to the size of its window. It shows the information you need for the
current task and keeps everything else one click or one shortcut away. It never shrinks text to fit:
when space runs out, panels collapse instead.

## Display profiles

The layout is chosen from the window's size in logical points (not the display's pixel resolution).
It updates live when you resize the window, move it to another display, enter or leave full screen,
change display scaling or change Fleet's text size. No restart is needed.

| Profile   | Window width   | What you get |
|-----------|----------------|--------------|
| Compact   | under 1100 pt  | Icon navigation rail, inspector opens as an overlay, minimal toolbar |
| Laptop    | 1100–1499 pt   | Icon navigation rail, inspector closed until you open it (overlay) |
| Desktop   | 1500–2199 pt   | Labelled sidebar, docked inspector |
| Ultrawide | 2200 pt and up | Labelled sidebar, wide docked inspector, more workers shown before grouping |

Height is considered separately. Windows shorter than 760 pt get a shorter default bottom panel, and
machine lists collapse. Larger text behaves like a narrower window: at 125% text size, a 1600 pt window
uses the Laptop layout.

## Settings → Appearance → Workspace Layout

| Mode | Behaviour |
|------|-----------|
| Automatic | Follows the profiles above (default) |
| Focus | Canvas, objective, run controls, validation and output only |
| Comfortable | Always the Laptop layout |
| Standard | Always the Desktop layout |
| Control Room | Always the Ultrawide layout. On a small window the inspector still overlays, because it would not fit docked |

The Appearance tab also has a text size slider (85–150%), a Focus Mode switch and **Reset Workspace
Layout**, which restores all panel sizes and visibility. Your project prompt drafts are kept.

## Keyboard shortcuts

| Action | Shortcut |
|--------|----------|
| Toggle navigation | ⌃⌘S |
| Toggle inspector | ⌥⌘I |
| Toggle bottom panel | ⇧⌘Y |
| Focus Mode | ⌥⌘F |
| Fit canvas to window | ⌥⌘0 |
| Zoom to selection | ⌥⇧⌘0 |
| Full-screen canvas | ⌥⌘↩ |
| Command bar / search commands | ⌘K |
| Refresh all hosts | ⌘R |
| AI Prompt Studio | ⌘P |

These were chosen to avoid Fleet's existing shortcuts and macOS's ⌃⌘F (Enter Full Screen).

## Navigation

The sidebar groups destinations into Primary workspaces, Operations & diagnostics, Infrastructure &
resources, and Advanced. Machines appear as one summary line ("Machines: 5/7 online"). Offline machines
and warnings stay visible as badges even while the list is collapsed. Click the summary to expand the
full list. In icon-only mode, hover an icon for its name. Drag the sidebar's edge to resize it; the
width is remembered.

## Toolbar and status

At most two rows sit above the content:

1. **Workspace toolbar:** project and branch (one menu for switching projects, branches, project
   details and new instances), the current run status, the primary Run/Stop action, the inspector and
   Focus toggles, and an overflow menu for everything else (Launch, Prompt Studio, audits, stats,
   release notes, refresh, reset layout).
2. **Command bar:** one line, hidden on small windows and in Focus Mode. ⌘K brings it back.

A critical-conditions strip appears below these rows only when something blocks you: a configuration
error, a failed project switch, release blockers, failed validation gates, or offline machines during
a run.

### Run status never confuses "finished" with "succeeded"

Every run reports five separate indicators:

- **Execution:** how many stages ran ("8/8 stages completed").
- **Validation:** whether the deterministic verifier passed.
- **Objective:** whether the goal was actually achieved.
- **Acceptance:** whether you may accept the result. It is blocked unless validation passed and no stage failed.
- **Release:** whether the result may be released. This needs acceptance and passing release checks.

A run can complete every stage and still have "Validation: Failed", "Objective: Not achieved" and
"Acceptance: Blocked". When something is blocked, a one-line reason appears; click it for the
technical details.

## Flow workspace

See the "Flow canvas" and "Bottom workspace" sections, added once that work is integrated.

## Layout persistence

Appearance preferences (layout mode, text size, panel visibility and sizes, bottom tab, canvas zoom)
are stored per user in Fleet's preferences and apply to every project. Per-project state (prompt
draft, selected node, expanded worker groups) is stored separately per project, so switching projects
never shows another project's state. Corrupt or out-of-range stored values fall back to defaults on
startup.

## UX audit

`scripts/ux-audit.sh <Fleet.app> <label>` renders the Wired interface at the seven acceptance sizes
(1024×700 to 3440×1440) using the in-app snapshot harness, writing a PNG and JSON measurements for
each. `scripts/ux-audit-report.py` turns test results, measurements and manual review into
`reports/ux-audit/latest/ux-quality.json`, which the Quality Center shows under "UX & Layout".
Criteria with no evidence are shown as Untested and are never scored. Screenshots contain live fleet
data (host addresses, accounts), so they are git-ignored and stay on your machine.
