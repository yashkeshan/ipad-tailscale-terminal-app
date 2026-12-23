import TotominalKit
import Foundation
import Observation
import SwiftUI
import UIKit

/// The tabs, splits and transient panels of one window.
@MainActor
@Observable
final class WindowState {
    var workspace = Workspace()
    var showingSettings = false
    var showingHelp = false
    var showingKeys = false
    var showingFind = false
    var showingShortcuts = false
    var showingAssistant = false
    /// The words the assistant opens with.
    var assistantQuery = ""
    /// The guided setup, on the first run or when asked for.
    var showingSetup = false
    var editingHost: HostProfile?
    var columnVisibility = NavigationSplitViewVisibility.automatic
    var compactColumn = NavigationSplitViewColumn.detail
    @ObservationIgnored weak var scene: UIWindowScene?
    @ObservationIgnored private weak var model: AppModel?

    func attach(_ model: AppModel) {
        self.model = model
    }

    var focusedSession: PaneSession? {
        guard let model, let pane = workspace.focusedPane else { return nil }
        return model.session(for: pane)
    }

    var canSplit: Bool {
        guard let tab = workspace.selected else { return false }
        return tab.root.panes.count < Workspace.maximumPanesPerTab
    }

    func open(_ target: PaneTarget) {
        guard let model else { return }
        let pane = workspace.newTab(target)
        model.session(for: pane).connect()
    }

    func split(_ axis: SplitAxis) {
        guard let model, let pane = workspace.split(axis) else { return }
        model.session(for: pane).connect()
    }

    func close(pane id: UUID) {
        model?.end(id)
        workspace.closePane(id)
        showingFind = false
    }

    func closeFocusedPane() {
        if let pane = workspace.focusedPane { close(pane: pane.id) }
    }

    func close(tab id: UUID) {
        guard let tab = workspace.tabs.first(where: { $0.id == id }) else { return }
        for pane in tab.root.panes { model?.end(pane.id) }
        workspace.closeTab(id)
        showingFind = false
    }

    func closeSelectedTab() {
        if let id = workspace.selectedTab { close(tab: id) }
    }

    func closeWindow() {
        guard let scene else { return }
        for pane in workspace.allPanes { model?.end(pane.id) }
        UIApplication.shared.requestSceneSessionDestruction(scene.session, options: nil, errorHandler: nil)
    }

    private func toggleSidebar() {
        compactColumn = compactColumn == .sidebar ? .detail : .sidebar
        let shown: Bool
        switch columnVisibility {
        case .detailOnly: shown = false
        case .automatic:
            // The system shows the sidebar beside the detail only in a wide window.
            let size = scene?.windows.first?.bounds.size ?? .zero
            shown = size.width > size.height
        default: shown = true
        }
        columnVisibility = shown ? .detailOnly : .all
    }

    /// Runs a command from the menu bar, a key or a button. Copy, Paste and Select All are
    /// handled by the terminal view itself.
    func perform(_ command: ShortcutCommand) {
        #if DEBUG
        TestLog.shared.add("shortcut \(command.rawValue)")
        #endif
        let session = focusedSession
        switch command {
        case .settings: showingSettings = true
        case .newTab: open(workspace.focusedPane?.target ?? .practice)
        case .newWindow, .copy, .paste, .selectAll: break
        case .addHost: editingHost = .empty
        case .closePane:
            if workspace.focusedPane == nil { closeWindow() } else { closeFocusedPane() }
        case .closeTab: closeSelectedTab()
        case .reopenClosedTab: break
        case .enlargePane: break
        case .assistant:
            assistantQuery = ""
            showingAssistant = true
        case .closeWindow: closeWindow()
        case .find: showingFind = session != nil
        case .findNext, .findPrevious:
            if showingFind { session?.findAgain(backwards: command == .findPrevious) } else { showingFind = session != nil }
        case .useSelectionForFind:
            guard let session else { return }
            session.useSelectionForFind()
            showingFind = true
        case .clear: session?.clear()
        case .startOfLine: session?.controller.send([0x01])
        case .endOfLine: session?.controller.send([0x05])
        case .deleteToStartOfLine: session?.controller.send([0x15])
        case .interrupt: session?.controller.send([0x03])
        case .biggerText: model?.adjustFontSize(1)
        case .smallerText: model?.adjustFontSize(-1)
        case .actualSize: model?.settings.fontSize = AppSettings.defaultFontSize
        case .toggleSidebar: toggleSidebar()
        case .pageUp: session?.view.pageUp()
        case .pageDown: session?.view.pageDown()
        case .scrollToTop: session?.view.scroll(toPosition: 0)
        case .scrollToBottom: session?.view.scroll(toPosition: 1)
        case .splitRight: split(.horizontal)
        case .splitDown: split(.vertical)
        case .nextPane: workspace.cyclePane(by: 1)
        case .previousPane: workspace.cyclePane(by: -1)
        case .focusLeft: workspace.moveFocus(.left)
        case .focusRight: workspace.moveFocus(.right)
        case .focusUp: workspace.moveFocus(.up)
        case .focusDown: workspace.moveFocus(.down)
        case .reconnect: session?.connect()
        case .disconnect: session?.controller.disconnect()
        case .nextTab: workspace.cycleTab(by: 1)
        case .previousTab: workspace.cycleTab(by: -1)
        case .tab1, .tab2, .tab3, .tab4, .tab5, .tab6, .tab7, .tab8, .lastTab:
            if let number = command.tabNumber { workspace.selectTab(number: number) }
        case .help: showingHelp = true
        case .shortcuts: showingShortcuts = true
        }
    }
}
