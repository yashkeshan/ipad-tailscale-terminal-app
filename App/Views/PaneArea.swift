import TotominalKit
import SwiftUI
import UIKit

/// The panes of the selected tab. In a narrow window, on iPhone and while a pane is
/// enlarged only one is shown.
struct PaneArea: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    let window: WindowState
    let tab: WorkspaceTab
    let chromeTheme: AppTheme

    private var isCompact: Bool {
        sizeClass == .compact || UIDevice.current.userInterfaceIdiom == .phone
    }

    var body: some View {
        GeometryReader { proxy in
            let panes = tab.root.panes
            let area = PaneRect(x: 0, y: 0, width: proxy.size.width, height: proxy.size.height)
            let only = isCompact ? tab.focusedPane : tab.zoomedPane
            let layout = tab.root.layout(in: area, gap: PaneNode.dividerWidth)
            ZStack(alignment: .topLeading) {
                ForEach(only.map { id in panes.filter { $0.id == id } } ?? panes) { pane in
                    let frame = only == nil
                        ? layout.panes[pane.id] ?? PaneRect(x: 0, y: 0, width: 0, height: 0)
                        : area
                    PaneView(
                        window: window, pane: pane, session: model.session(for: pane),
                        theme: model.theme(for: pane.target, systemScheme: colorScheme),
                        isFocused: pane.id == tab.focusedPane,
                        number: panes.firstIndex { $0.id == pane.id } ?? 0, width: frame.width,
                        showsHeader: !isCompact && panes.count > 1, isEnlarged: tab.zoomedPane == pane.id)
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.x, y: frame.y)
                }
                if only == nil {
                    ForEach(layout.dividers) { divider in
                        PaneDividerView(window: window, divider: divider, theme: chromeTheme)
                    }
                }
            }
            .coordinateSpace(name: "panes")
            // For refusing splits that can't fit.
            .onChange(of: area, initial: true) { window.paneArea = area }
            .onChange(of: isCompact, initial: true) { window.isCompact = isCompact }
        }
    }
}
