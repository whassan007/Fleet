import FleetCore
import SwiftUI

/// Consistent page scaffold for Wired workspaces: title/subtitle header using design tokens,
/// wrapping toolbar actions that never clip at 1024 pt, spacing from `FleetTheme.Spacing`,
/// and optional vertical scrolling.
struct WorkspacePage<Toolbar: View, Content: View>: View {
    @Environment(FleetStore.self) private var store

    var title: String
    var subtitle: String? = nil
    var systemImage: String? = nil
    var scrollable: Bool = true
    @ViewBuilder var toolbar: () -> Toolbar
    @ViewBuilder var content: () -> Content

    private var hasToolbar: Bool { Toolbar.self != EmptyView.self }

    private var horizontalPadding: CGFloat {
        store.workspace.layout.profile >= .desktop ? FleetTheme.Spacing.page : FleetTheme.Spacing.l
    }

    private var verticalPadding: CGFloat {
        store.workspace.layout.isHeightConstrained ? FleetTheme.Spacing.m : FleetTheme.Spacing.l
    }

    var body: some View {
        if scrollable {
            ScrollView {
                pageBody
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            pageBody
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var pageBody: some View {
        VStack(alignment: .leading, spacing: FleetTheme.Spacing.l) {
            pageHeader
            content()
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var pageHeader: some View {
        let isNarrow = store.workspace.layout.profile <= .laptop
        return VStack(alignment: .leading, spacing: FleetTheme.Spacing.s) {
            if isNarrow {
                titleBlock
                if hasToolbar {
                    AdaptiveActionRow {
                        toolbar()
                    }
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: FleetTheme.Spacing.m) {
                    titleBlock
                    Spacer(minLength: FleetTheme.Spacing.s)
                    if hasToolbar {
                        AdaptiveActionRow {
                            toolbar()
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var titleBlock: some View {
        HStack(alignment: .firstTextBaseline, spacing: FleetTheme.Spacing.s) {
            if let systemImage {
                Image(systemName: systemImage)
                    .workspaceFont(.title)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: FleetTheme.Spacing.xs) {
                Text(title)
                    .workspaceFont(.title)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .workspaceFont(.secondary)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

extension WorkspacePage where Toolbar == EmptyView {
    init(
        title: String,
        subtitle: String? = nil,
        systemImage: String? = nil,
        scrollable: Bool = true,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(
            title: title,
            subtitle: subtitle,
            systemImage: systemImage,
            scrollable: scrollable,
            toolbar: { EmptyView() },
            content: content
        )
    }
}
