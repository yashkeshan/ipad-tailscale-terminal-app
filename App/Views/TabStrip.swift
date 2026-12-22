import TotominalKit
import SwiftUI

struct TabStrip: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    let window: WindowState
    @Namespace private var glass

    var body: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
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
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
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
        return HStack(spacing: 0) {
            Button {
                window.workspace.select(tab: tab.id)
            } label: {
                Text(tab.root.panes.count > 1 ? "\(title) (\(tab.root.panes.count))" : title)
                    .font(.subheadline.weight(selected ? .semibold : .regular))
                    .lineLimit(1)
                    .padding(.leading, 14)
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
            selected ? .regular.tint(Color(theme.accent).opacity(0.35)).interactive() : .regular.interactive(),
            in: .capsule)
        .glassEffectID(tab.id, in: glass)
        .draggable(tab.id.uuidString)
        .dropDestination(for: String.self) { items, _ in
            guard let text = items.first, let moved = UUID(uuidString: text) else { return false }
            window.workspace.moveTab(moved, to: index)
            return true
        }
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
