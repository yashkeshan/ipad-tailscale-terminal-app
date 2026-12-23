import TotominalKit
import SwiftUI

struct TabStrip: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.appTheme) private var chrome
    let window: WindowState
    /// Sharing the navigation bar, which has its own margins.
    var isInToolbar = false
    @Namespace private var glass
    @ScaledMetric(relativeTo: .subheadline) private var badgeSize = 20.0

    private var isCompact: Bool {
        sizeClass == .compact || UIDevice.current.userInterfaceIdiom == .phone
    }

    var body: some View {
        HStack(spacing: 0) {
            if isCompact, let tab = window.workspace.selected, tab.root.panes.count > 1 {
                paneSwitcher(tab)
                    .padding(.leading, 8)
            }
            tabs
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private var tabs: some View {
        ScrollViewReader { proxy in
            scroller
                // The selected tab is never left out of sight.
                .onChange(of: window.workspace.selectedTab, initial: true) {
                    if let id = window.workspace.selectedTab { proxy.scrollTo(id) }
                }
        }
    }

    private var scroller: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(Array(window.workspace.tabs.enumerated()), id: \.element.id) { index, tab in
                        item(tab, index: index)
                    }
                    Menu {
                        NewTabMenu(window: window)
                    } label: {
                        Image(systemName: "plus").frame(width: 44, height: 44)
                    }
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .accessibilityLabel("New tab")
                    .accessibilityIdentifier("new-tab")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, isInToolbar ? 0 : 4)
            }
        }
        .scrollIndicators(.hidden)
    }

    private func item(_ tab: WorkspaceTab, index: Int) -> some View {
        let selected = tab.id == window.workspace.selectedTab
        let target = tab.focused?.target
        // A host with its own theme tints its tab, so it is easy to tell apart.
        let theme = model.theme(for: target, systemScheme: colorScheme)
        let title = target.map { model.title(of: $0) } ?? "Tab"
        let failed = !selected && tab.root.panes.contains { hasFailed($0) }
        var hasOwnTheme = false
        if case .host(let id)? = target { hasOwnTheme = model.host(id)?.themeID != nil }
        return HStack(spacing: 0) {
            Button {
                window.workspace.select(tab: tab.id)
                window.refocus()
            } label: {
                HStack(spacing: 8) {
                    if let target {
                        HostBadge(target: target, title: title, size: badgeSize)
                    }
                    Text(tab.root.panes.count > 1 ? "\(title) (\(tab.root.panes.count))" : title)
                        .font(.subheadline.weight(selected ? .semibold : .regular))
                        .lineLimit(1)
                    if failed {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(Color(theme.danger))
                            .accessibilityLabel("Failed")
                    }
                }
                .padding(.leading, 12)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("tab-\(index)")
            .accessibilityAddTraits(selected ? .isSelected : [])
            Button {
                window.close(tab: tab.id)
            } label: {
                Image(systemName: "xmark").font(.caption.bold()).frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close tab \(title)")
            .accessibilityIdentifier("close-tab-\(index)")
        }
        .buttonStyle(.plain)
        .glassEffect(
            // The accent is kept for where you are typing. A computer with its own theme
            // still shows it on its tab.
            selected
                ? .regular.tint(hasOwnTheme ? Color(theme.accent).opacity(0.35) : Color(chrome.separator).opacity(0.6))
                    .interactive()
                : .regular.interactive(),
            in: .capsule)
        .glassEffectID(tab.id, in: glass)
        .draggable(tab.id.uuidString)
        .dropDestination(for: String.self) { items, _ in
            guard let text = items.first, let moved = UUID(uuidString: text) else { return false }
            window.workspace.moveTab(moved, to: index)
            return true
        }
    }

    private func hasFailed(_ pane: Pane) -> Bool {
        guard case .disconnected(let reason)? = model.sessions[pane.id]?.controller.state else { return false }
        return PaneStatus.isFailure(reason)
    }

    /// "1 of 3", for windows that show one pane at a time.
    private func paneSwitcher(_ tab: WorkspaceTab) -> some View {
        let panes = tab.root.panes
        let position = (panes.firstIndex { $0.id == tab.focusedPane } ?? 0) + 1
        return Menu {
            ForEach(Array(panes.enumerated()), id: \.element.id) { index, pane in
                Button {
                    window.workspace.focus(pane: pane.id)
                    window.refocus()
                } label: {
                    Label(
                        "\(index + 1). \(model.title(of: pane.target))",
                        systemImage: pane.id == tab.focusedPane ? "checkmark" : "terminal")
                    Text(model.sessions[pane.id]?.controller.workingDirectory ?? "")
                }
            }
            Divider()
            Button("Close Pane", systemImage: "xmark", role: .destructive) { window.closeFocusedPane() }
        } label: {
            Text("\(position) of \(panes.count)")
                .font(.subheadline.monospacedDigit())
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityLabel("Pane \(position) of \(panes.count)")
        .accessibilityIdentifier("pane-switcher")
    }
}

/// The choices for a new tab: the practice shell or a saved host.
struct NewTabMenu: View {
    @Environment(AppModel.self) private var model
    let window: WindowState

    var body: some View {
        Button("New Practice Shell", systemImage: "sparkles") { window.open(.practice) }
        ForEach(model.hosts) { host in
            Button("Connect to \(host.displayName)", systemImage: "terminal") { window.open(.host(host.id)) }
        }
    }
}
