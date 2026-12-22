import TotominalKit
import Foundation
import Observation

/// The tabs, splits and transient panels of one window.
@MainActor
@Observable
final class WindowState {
    var workspace = Workspace()
    var showingSettings = false
    var showingHelp = false
    var showingKeys = false
    var showingFind = false
    var editingHost: HostProfile?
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
}
