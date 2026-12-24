import TotominalKit
import Foundation
import Observation
import SwiftUI
import UIKit

/// Something the user asked to close.
enum CloseRequest: Equatable {
    case pane(UUID)
    case tab(UUID)
    case window
}

/// A close that waits for the user to agree, with what to ask.
struct PendingClose: Equatable {
    let request: CloseRequest
    let title: String
    let message: String
}

/// The tabs, splits and transient panels of one window.
@MainActor
@Observable
final class WindowState {
    private let _$observationRegistrar = LateNotice()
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
    var pendingClose: PendingClose?
    /// Where the panes are drawn, for refusing splits that can't fit.
    var paneArea: PaneRect?
    /// One pane is shown at a time, so sizes don't limit splits.
    var isCompact = false
    /// On an iPhone the terminal needs the room more, also when an iPhone Duo is opened.
    var columnVisibility: NavigationSplitViewVisibility =
        UIDevice.current.userInterfaceIdiom == .phone ? .detailOnly : .automatic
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

    /// Whether something covers the terminal or has the keyboard.
    var hasModal: Bool {
        showingFind || hasSheet || pendingClose != nil
    }

    var hasSheet: Bool {
        showingSettings || showingHelp || showingKeys || showingShortcuts || showingAssistant || showingSetup
            || editingHost != nil
    }

    /// Gives the keyboard back to the terminal after a menu, dialog or close.
    func refocus() {
        Task { [weak self] in
            // The menu or alert still has the focus while it goes away.
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, !self.hasModal, self.model?.settings.hasSeenOnboarding == true,
                  let session = self.focusedSession, !session.needsPassword else { return }
            session.focus()
        }
    }

    // MARK: Opening and arranging

    func open(_ target: PaneTarget) {
        guard let model else { return }
        let pane = workspace.newTab(target)
        model.session(for: pane).connect()
    }

    func canSplit(_ axis: SplitAxis, pane: UUID? = nil) -> Bool {
        guard let tab = workspace.selected, tab.root.panes.count < Workspace.maximumPanesPerTab else { return false }
        guard !isCompact, let area = paneArea else { return true }
        return workspace.canSplit(axis, in: area, pane: pane)
    }

    /// Splits the focused pane, or `pane`. The new one connects to the same place unless
    /// told otherwise.
    func split(_ axis: SplitAxis, target: PaneTarget? = nil, from pane: UUID? = nil) {
        guard let model, canSplit(axis, pane: pane) else { return }
        if let pane { workspace.focus(pane: pane) }
        guard let new = workspace.split(axis, target: target) else { return }
        model.session(for: new).connect()
        PracticeTips.used(SplitTip())
        refocus()
    }

    func canArrange(_ arrangement: PaneArrangement) -> Bool {
        guard let area = paneArea else { return true }
        return workspace.canArrange(arrangement, in: area)
    }

    func arrange(_ arrangement: PaneArrangement) {
        workspace.arrange(arrangement)
        refocus()
    }

    func equalize(split: UUID?) {
        workspace.equalize(split: split)
        refocus()
    }

    func swapWithNext(_ id: UUID) {
        guard let panes = workspace.selected?.root.panes,
              let index = panes.firstIndex(where: { $0.id == id }) else { return }
        workspace.swap(id, panes[(index + 1) % panes.count].id)
        refocus()
    }

    func moveToNewTab(_ id: UUID) {
        workspace.movePaneToNewTab(id)
        showingFind = false
        refocus()
    }

    func toggleZoom(pane: UUID? = nil) {
        guard let id = pane ?? workspace.focusedPane?.id else { return }
        workspace.toggleZoom(pane: id)
        refocus()
    }

    private func reopenClosedTab() {
        guard let model else { return }
        let panes = workspace.reopenClosedTab { target in
            if case .host(let id) = target { return model.host(id) != nil }
            return true
        }
        for pane in panes { model.session(for: pane).connect() }
        refocus()
    }

    // MARK: Closing

    func close(pane id: UUID) {
        requestClose(.pane(id))
    }

    func close(tab id: UUID) {
        requestClose(.tab(id))
    }

    func closeFocusedPane() {
        if let pane = workspace.focusedPane { close(pane: pane.id) }
    }

    func closeSelectedTab() {
        if let id = workspace.selectedTab { close(tab: id) }
    }

    func closeWindow() {
        requestClose(.window)
    }

    /// Every way of closing comes through here, so that all of them ask alike.
    func requestClose(_ request: CloseRequest) {
        guard let model, pendingClose == nil else { return }
        let panes: [Pane] = switch request {
        case .pane(let id): workspace.allPanes.filter { $0.id == id }
        case .tab(let id): workspace.tabs.first { $0.id == id }?.root.panes ?? []
        case .window: workspace.allPanes
        }
        guard request == .window || !panes.isEmpty else { return }
        let busy = panes.filter { model.sessions[$0.id]?.controller.isBusy == true }
        let asks = switch model.settings.closeConfirmation {
        case .always: !panes.isEmpty
        case .whenBusy: !busy.isEmpty
        case .never: false
        }
        guard asks else {
            performClose(request)
            return
        }
        // The question couldn't be shown under a sheet, so nothing is closed.
        guard !hasSheet else { return }
        pendingClose = question(request, panes: panes, busy: busy)
    }

    private func question(_ request: CloseRequest, panes: [Pane], busy: [Pane]) -> PendingClose {
        guard let model else { return PendingClose(request: request, title: "Close?", message: "") }
        func keepsRunning(_ pane: Pane) -> Bool {
            if case .host(let id) = pane.target { return model.host(id)?.tmuxSession != nil }
            return false
        }
        let tmux = "Your work keeps going in tmux."
        if panes.count == 1, let pane = panes.first {
            let name = pane.target == .practice ? "the practice shell" : model.title(of: pane.target)
            let message = keepsRunning(pane) ? tmux
                : busy.isEmpty ? "Its session ends." : "A program is still running."
            return PendingClose(request: request, title: "Close \(name)?", message: message)
        }
        let title = request == .window
            ? "Close the window and its \(panes.count) sessions?" : "Close \(panes.count) sessions?"
        let inTmux = busy.filter(keepsRunning).count
        let lost = busy.count - inTmux
        var message: [String] = []
        if lost > 0 { message.append(lost == 1 ? "1 is still running a program." : "\(lost) are still running programs.") }
        if inTmux > 0 { message.append(tmux) }
        return PendingClose(
            request: request, title: title,
            message: message.isEmpty ? "Their sessions end." : message.joined(separator: " "))
    }

    /// Closes without asking. Only for `requestClose` and the question it leads to.
    func performClose(_ request: CloseRequest) {
        pendingClose = nil
        switch request {
        case .pane(let id):
            model?.end(id)
            workspace.closePane(id)
        case .tab(let id):
            guard let tab = workspace.tabs.first(where: { $0.id == id }) else { return }
            for pane in tab.root.panes { model?.end(pane.id) }
            workspace.closeTab(id)
        case .window:
            guard let scene, UIApplication.shared.supportsMultipleScenes else { return }
            for pane in workspace.allPanes { model?.end(pane.id) }
            UIApplication.shared.requestSceneSessionDestruction(scene.session, options: nil, errorHandler: nil)
            return
        }
        showingFind = false
        PracticeTips.used(CloseTip())
        refocus()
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
        case .addHost: showingSetup = true
        case .closePane:
            if workspace.focusedPane == nil { closeWindow() } else { closeFocusedPane() }
        case .closeTab: closeSelectedTab()
        case .reopenClosedTab: reopenClosedTab()
        case .enlargePane: toggleZoom()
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
