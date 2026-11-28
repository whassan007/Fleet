import FleetCore
import SwiftUI

/// Single-row contextual command bar (Row 2 of the Wired shell).
/// Hidden by default in Focus mode and `.minimal` toolbar density; revealed on demand via ⌘K.
struct CommandBar: View {
    @Environment(FleetStore.self) private var store
    var focusNonce: Int = 0
    var isOnDemand: Bool = false
    var onDismiss: (() -> Void)? = nil

    @FocusState private var focused: Bool
    @State private var historyOffset = 0
    @State private var showMessagePopover = false

    var body: some View {
        @Bindable var store = store
        let runningOps = store.state.runningOperations

        HStack(spacing: FleetTheme.Spacing.s) {
            HStack(spacing: FleetTheme.Spacing.xs) {
                Image(systemName: "chevron.right.square")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)

                TextField("Command (e.g. add model … · ⌘K · help)", text: $store.commandText)
                    .textFieldStyle(.plain)
                    .workspaceFont(.mono)
                    .focused($focused)
                    .accessibilityLabel("Fleet command input")
                    .onSubmit {
                        historyOffset = 0
                        store.submitCommand()
                    }
                    .onKeyPress(.upArrow) { recall(+1) }
                    .onKeyPress(.downArrow) { recall(-1) }
                    .onKeyPress(.escape) {
                        if store.commandMessage != nil {
                            store.commandMessage = nil
                        } else if isOnDemand {
                            onDismiss?()
                        } else {
                            focused = false
                        }
                        return .handled
                    }

                Button("Plan") {
                    historyOffset = 0
                    store.submitCommand()
                }
                .controlSize(.small)
                .disabled(store.commandText.trimmingCharacters(in: .whitespaces).isEmpty)
                .keyboardShortcut(.return, modifiers: .command)
                .help("Preview execution plan for command (⌘↩)")
                .accessibilityLabel("Plan command")
            }
            .padding(.horizontal, FleetTheme.Spacing.s)
            .padding(.vertical, 4)
            .background(.background, in: RoundedRectangle(cornerRadius: FleetTheme.Radius.control))
            .overlay(
                RoundedRectangle(cornerRadius: FleetTheme.Radius.control)
                    .stroke(focused ? Color.accentColor : Color.secondary.opacity(0.28), lineWidth: FleetTheme.Border.regular)
            )
            .layoutPriority(1)

            if let msg = store.commandMessage {
                commandMessagePill(msg)
            }

            if !runningOps.isEmpty {
                let count = runningOps.count
                Button {
                    store.selectedOperation = runningOps.first?.id
                    store.selection = .activity
                } label: {
                    StatusBadge(
                        "\(count) operation\(count == 1 ? "" : "s") running",
                        status: .running
                    )
                    .fixedSize()
                }
                .buttonStyle(.plain)
                .help("Open Activity to inspect running operations")
                .accessibilityLabel("\(count) operation\(count == 1 ? "" : "s") running. Open Activity.")
            }

            if isOnDemand {
                Button {
                    onDismiss?()
                } label: {
                    Image(systemName: "xmark")
                        .frame(minWidth: FleetTheme.Metrics.minimumHitTarget, minHeight: FleetTheme.Metrics.minimumHitTarget)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Hide Command Bar (Esc)")
                .accessibilityLabel("Hide Command Bar")
            }
        }
        .padding(.horizontal, FleetTheme.Spacing.m)
        .padding(.vertical, FleetTheme.Spacing.xs)
        .frame(minHeight: 35)
        .background(.bar)
        .onAppear {
            if isOnDemand || focusNonce > 0 {
                focused = true
            }
        }
        .onChange(of: focusNonce) { _, _ in
            focused = true
        }
        .onChange(of: store.commandMessage) { _, msg in
            if let msg, msg.text.contains("\n") {
                showMessagePopover = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .focusCommandBar)) { _ in
            focused = true
        }
    }

    private func commandMessagePill(_ msg: CommandMessage) -> some View {
        let firstLine = msg.text.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? msg.text
        let status: FleetTheme.Status = msg.kind == .error ? .failure : .attention

        return HStack(spacing: FleetTheme.Spacing.xs) {
            Button {
                showMessagePopover.toggle()
            } label: {
                HStack(spacing: FleetTheme.Spacing.xs) {
                    Image(systemName: msg.kind == .error ? FleetTheme.Status.failure.systemImage : "info.circle.fill")
                        .foregroundStyle(status.color)
                    Text(firstLine)
                        .workspaceFont(.secondary)
                        .foregroundStyle(msg.kind == .error ? status.color : .primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .buttonStyle(.plain)
            .help("Click to view full command output")
            .accessibilityLabel("Command output: \(firstLine)")
            .popover(isPresented: $showMessagePopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
                    HStack {
                        Label(msg.kind == .error ? "Command Error" : "Command Output", systemImage: status.systemImage)
                            .workspaceFont(.headline)
                            .foregroundStyle(status.color)
                        Spacer()
                        Button("Clear") {
                            store.commandMessage = nil
                            showMessagePopover = false
                        }
                        .controlSize(.small)
                    }
                    ScrollView {
                        Text(msg.text)
                            .workspaceFont(msg.text.contains("\n") ? .monoSmall : .body)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 260)
                }
                .padding(FleetTheme.Spacing.l)
                .frame(width: 440)
            }

            Button {
                store.commandMessage = nil
                showMessagePopover = false
            } label: {
                Image(systemName: "xmark")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Dismiss command output")
            .accessibilityLabel("Dismiss command output")
        }
        .padding(.horizontal, FleetTheme.Spacing.s)
        .padding(.vertical, 3)
        .background(status.color.opacity(0.1), in: Capsule())
        .frame(maxWidth: 280)
    }

    private func recall(_ delta: Int) -> KeyPress.Result {
        let next = historyOffset + delta
        if next <= 0 {
            historyOffset = 0
            store.commandText = ""
            return .handled
        }
        guard let entry = store.historyEntry(offset: next) else { return .ignored }
        historyOffset = next
        store.commandText = entry
        return .handled
    }
}
