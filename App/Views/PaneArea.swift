import TotominalKit
import SwiftUI

/// The panes of the selected tab. In a narrow window only the focused pane is shown.
struct PaneArea: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    let window: WindowState
    let tab: WorkspaceTab
    let chromeTheme: AppTheme

    var body: some View {
        GeometryReader { proxy in
            let panes = tab.root.panes
            let single = sizeClass == .compact
            let layout = tab.root.layout(
                in: PaneRect(x: 0, y: 0, width: proxy.size.width, height: proxy.size.height), gap: 10)
            ZStack(alignment: .topLeading) {
                ForEach(single ? panes.filter { $0.id == tab.focusedPane } : panes) { pane in
                    let frame = single
                        ? PaneRect(x: 0, y: 0, width: proxy.size.width, height: proxy.size.height)
                        : layout.panes[pane.id] ?? PaneRect(x: 0, y: 0, width: 0, height: 0)
                    PaneView(
                        window: window, pane: pane, session: model.session(for: pane),
                        theme: model.theme(for: pane.target, systemScheme: colorScheme),
                        isFocused: pane.id == tab.focusedPane, showsFocusRing: !single && panes.count > 1)
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.x, y: frame.y)
                }
                if !single {
                    ForEach(layout.dividers) { divider in
                        DividerHandle(window: window, divider: divider, color: Color(chromeTheme.secondaryText))
                    }
                }
            }
            .coordinateSpace(name: "panes")
        }
    }
}

private struct DividerHandle: View {
    let window: WindowState
    let divider: PaneDivider
    let color: Color

    var body: some View {
        let frame = divider.frame
        let horizontal = divider.axis == .horizontal
        Capsule()
            .fill(color.opacity(0.5))
            .frame(width: horizontal ? 4 : 44, height: horizontal ? 44 : 4)
            .frame(width: frame.width, height: frame.height)
            // A wider touch area than what is drawn.
            .contentShape(Rectangle().inset(by: -17))
            .hoverEffect(.highlight)
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("panes")).onChanged { value in
                let area = divider.container
                let ratio = horizontal
                    ? (value.location.x - area.x) / max(1, area.width)
                    : (value.location.y - area.y) / max(1, area.height)
                window.workspace.setRatio(ratio, split: divider.id)
            })
            .offset(x: frame.x, y: frame.y)
            .accessibilityLabel("Resize panes")
            .accessibilityIdentifier("pane-divider")
    }
}
