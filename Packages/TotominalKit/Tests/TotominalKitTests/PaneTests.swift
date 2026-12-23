import Foundation
import Testing
@testable import TotominalKit

@Suite struct PaneTests {
    private let area = PaneRect(x: 0, y: 0, width: 1201, height: 801)

    private func space(_ count: Int) -> (Workspace, [UUID]) {
        var space = Workspace()
        var ids = [space.newTab(.practice).id]
        for _ in 1..<max(1, count) { ids.append(space.split(.horizontal)!.id) }
        return (space, ids)
    }

    private func frames(_ space: Workspace, in area: PaneRect? = nil) -> [PaneRect] {
        let root = space.selected!.root
        let layout = root.layout(in: area ?? self.area, gap: 1).panes
        return root.panes.map { layout[$0.id]! }
    }

    private func rootSplit(_ space: Workspace) -> UUID {
        guard case .split(let id, _, _, _, _) = space.selected!.root else { return UUID() }
        return id
    }

    @Test func arrangingKeepsThePanesAndGivesEqualRoom() {
        var (space, ids) = space(3)
        space.arrange(.sideBySide)
        #expect(space.selected?.root.panes.map(\.id) == ids)
        #expect(frames(space).allSatisfy { $0.height == 801 && abs($0.width - 399.7) < 1 })
        space.arrange(.stacked)
        #expect(frames(space).allSatisfy { $0.width == 1201 && abs($0.height - 266.3) < 1 })
        #expect(space.selected?.root.panes.map(\.id) == ids)
    }

    @Test func gridFillsRows() {
        for (count, rows) in [(2, [2]), (3, [2, 1]), (4, [2, 2]), (5, [3, 2]), (7, [3, 2, 2]), (8, [3, 3, 2])] {
            var (space, ids) = space(count)
            space.arrange(.grid)
            #expect(space.selected?.root.panes.map(\.id) == ids)
            let frames = frames(space)
            let tops = frames.map(\.y)
            #expect(Set(tops).sorted().map { top in tops.filter { $0 == top }.count } == rows, "\(count) panes")
            #expect(frames.allSatisfy { abs($0.height - frames[0].height) < 2 })
        }
    }

    @Test func oneLargePutsTheFocusedPaneFirst() {
        var (space, ids) = space(3)
        space.focus(pane: ids[1])
        space.arrange(.oneLarge)
        #expect(space.selected?.root.panes.map(\.id) == [ids[1], ids[0], ids[2]])
        #expect(space.focusedPane?.id == ids[1])
        let frames = frames(space)
        #expect(frames[0].width == 800 && frames[0].height == 801)
        #expect(frames[1].width == 400 && frames[1].height == 400 && frames[2].height == 400)
    }

    @Test func equalizingGivesARunEqualSpace() {
        var (space, _) = space(4)
        #expect(frames(space).map(\.width) != [300, 300, 300, 300])
        space.equalize(split: nil)
        #expect(frames(space).allSatisfy { abs($0.width - 299.5) < 1 })
    }

    @Test func equalizingNestedSplitsCountsAPerpendicularSplitOnce() {
        // A | (B over (C | D)) | E
        var space = Workspace()
        let a = space.newTab(.practice).id
        let b = space.split(.horizontal)!.id
        let e = space.split(.horizontal)!.id
        space.focus(pane: b)
        let c = space.split(.vertical)!.id
        let d = space.split(.horizontal)!.id
        space.equalize(split: nil)
        let layout = space.selected!.root.layout(in: area, gap: 1).panes
        for id in [a, b, e] { #expect(abs(layout[id]!.width - 399.7) < 1) }
        #expect(abs(layout[c]!.width - layout[d]!.width) < 1)
        #expect(abs(layout[b]!.height - layout[c]!.height) < 1)
    }

    @Test func equalizingOneDividerLeavesOtherRunsAlone() {
        var space = Workspace()
        space.newTab(.practice)
        let right = space.split(.horizontal)!.id
        space.split(.vertical)
        let dividers = space.selected!.root.layout(in: area, gap: 1).dividers
        space.setRatio(0.3, split: dividers[0].id)
        space.setRatio(0.7, split: dividers[1].id)
        space.equalize(split: dividers[1].id)
        let layout = space.selected!.root.layout(in: area, gap: 1).panes
        #expect(layout[right]?.height == 400)
        #expect(layout[right]?.width == 840, "the side-by-side run was not asked for")
        space.equalize(split: dividers[0].id)
        #expect(space.selected!.root.layout(in: area, gap: 1).panes[right]?.width == 600)
    }

    @Test func draggingAfterArrangingDoesNotJump() {
        var (space, _) = space(8)
        space.arrange(.sideBySide)
        space.setRatio(0.12, split: rootSplit(space))
        guard case .split(_, _, let ratio, _, _) = space.selected!.root else { return }
        #expect(ratio == 0.125, "a ratio already under the usual limit stays reachable")
    }

    @Test func swapAndMoveKeepIds() {
        var (space, ids) = space(3)
        space.swap(ids[0], ids[2])
        #expect(space.selected?.root.panes.map(\.id) == [ids[2], ids[1], ids[0]])
        #expect(space.focusedPane?.id == ids[2])
        space.swap(ids[0], UUID())
        #expect(space.selected?.root.panes.map(\.id) == [ids[2], ids[1], ids[0]])
        space.movePaneToNewTab(ids[2])
        #expect(space.tabs.count == 2)
        #expect(space.focusedPane?.id == ids[2])
        #expect(space.tabs[0].root.panes.map(\.id) == [ids[1], ids[0]])
        #expect(space.tabs[0].focusedPane == ids[1])
        #expect(!space.canReopenClosedTab, "moving closes nothing")
        space.movePaneToNewTab(ids[2])
        #expect(space.tabs.count == 2, "a single pane already has its own tab")
    }

    @Test func enlargingFollowsFocusAndClearsWhenItNoLongerApplies() {
        var (space, ids) = space(3)
        space.toggleZoom(pane: ids[1])
        #expect(space.selected?.zoomedPane == ids[1] && space.focusedPane?.id == ids[1])
        space.cyclePane(by: 1)
        #expect(space.selected?.zoomedPane == ids[2])
        space.moveFocus(.left)
        #expect(space.selected?.zoomedPane == ids[1])
        space.focus(pane: ids[0])
        #expect(space.selected?.zoomedPane == ids[0])
        space.toggleZoom(pane: ids[0])
        #expect(space.selected?.zoomedPane == nil)

        space.toggleZoom(pane: ids[0])
        space.closePane(ids[2])
        #expect(space.selected?.zoomedPane == ids[0], "closing a hidden pane keeps it enlarged")
        space.closePane(ids[0])
        #expect(space.selected?.zoomedPane == nil)

        let added = space.split(.vertical)!.id
        space.toggleZoom(pane: ids[1])
        space.split(.vertical)
        #expect(space.selected?.zoomedPane == nil)
        space.toggleZoom(pane: ids[1])
        space.arrange(.grid)
        #expect(space.selected?.zoomedPane == nil)
        space.toggleZoom(pane: added)
        space.movePaneToNewTab(added)
        #expect(space.tabs.allSatisfy { $0.zoomedPane == nil })
        space.toggleZoom(pane: added)
        #expect(space.selected?.zoomedPane == nil, "nothing to cover")
    }

    @Test func closingFocusesTheNearestPane() {
        // (A over B) | C
        var space = Workspace()
        let a = space.newTab(.practice).id
        let c = space.split(.horizontal)!.id
        space.focus(pane: a)
        let b = space.split(.vertical)!.id
        space.focus(pane: c)
        space.closeFocusedPane()
        #expect(space.focusedPane?.id == b)

        // A | (B over (C | D)): the pane that takes the space gets the focus.
        space = Workspace()
        let first = space.newTab(.practice).id
        let top = space.split(.horizontal)!.id
        let low = space.split(.vertical)!.id
        let corner = space.split(.horizontal)!.id
        space.focus(pane: top)
        space.closeFocusedPane()
        #expect(space.focusedPane?.id == low, "the neighbour below, not A or the far corner")
        space.closeFocusedPane()
        #expect(space.focusedPane?.id == corner)
        space.focus(pane: first)
        space.closeFocusedPane()
        #expect(space.focusedPane?.id == corner)
    }

    @Test func closingAnotherPaneKeepsTheFocus() {
        var (space, ids) = space(3)
        space.closePane(ids[0])
        #expect(space.focusedPane?.id == ids[2])
    }

    @Test func reopensClosedTabsWithTheirLayout() {
        var (space, ids) = space(2)
        space.split(.vertical)
        space.focus(pane: ids[0])
        let before = frames(space)
        let tab = space.selectedTab!
        space.newTab(.practice)
        space.closeTab(tab)
        #expect(space.canReopenClosedTab)
        let panes = space.reopenClosedTab()
        #expect(panes.count == 3)
        #expect(Set(panes.map(\.id)).isDisjoint(with: ids), "new connections")
        #expect(frames(space) == before)
        #expect(space.focusedPane == panes[0])
        #expect(!space.canReopenClosedTab)
        #expect(space.reopenClosedTab().isEmpty)
    }

    @Test func closingTheLastPaneRemembersItsTab() {
        var (space, ids) = space(1)
        space.closePane(ids[0])
        #expect(space.tabs.isEmpty)
        #expect(space.reopenClosedTab().count == 1)
        #expect(space.tabs.count == 1)
    }

    @Test func keepsOnlyTheLastTenClosedTabs() {
        var space = Workspace()
        var hosts: [UUID] = []
        for _ in 0..<13 {
            hosts.append(UUID())
            let pane = space.newTab(.host(hosts.last!))
            space.closePane(pane.id)
        }
        #expect(space.closedTabs.count == 10)
        var reopened: [PaneTarget] = []
        while let pane = space.reopenClosedTab().first { reopened.append(pane.target) }
        #expect(reopened == hosts.suffix(10).reversed().map { PaneTarget.host($0) })
    }

    @Test func listsRecentlyClosedComputersFirst() {
        var space = Workspace()
        let a = UUID(), b = UUID()
        for host in [a, b, a] {
            let pane = space.newTab(.host(host))
            space.closePane(pane.id)
        }
        space.newTab(.practice)
        space.closeTab(space.selectedTab!)
        #expect(space.recentHosts == [a, b])
    }

    @Test func removedHostsAreNotReopened() {
        var space = Workspace()
        let gone = UUID()
        space.newTab(.host(gone))
        space.closeTab(space.selectedTab!)
        space.newTab(.practice)
        space.split(.horizontal, target: .host(gone))
        space.closeTab(space.selectedTab!)
        space.newTab(.host(gone))
        var filtered = space
        space.removeHosts(notIn: [])
        #expect(space.tabs.isEmpty)
        #expect(space.closedTabs.count == 1)
        #expect(space.closedTabs.first?.root.panes.map(\.target) == [.practice])
        // The same when the host went while the app was running.
        #expect(filtered.reopenClosedTab { $0 == .practice }.map(\.target) == [.practice])
        #expect(filtered.reopenClosedTab { $0 == .practice }.isEmpty)
    }

    @Test func refusesSplitsThatCannotFit() {
        var space = Workspace()
        space.newTab(.practice)
        let narrow = PaneRect(x: 0, y: 0, width: 320, height: 241)
        #expect(!space.canSplit(.horizontal, in: narrow))
        #expect(space.canSplit(.vertical, in: narrow))
        #expect(space.canSplit(.horizontal, in: PaneRect(x: 0, y: 0, width: 321, height: 240)))
        #expect(!space.canSplit(.vertical, in: PaneRect(x: 0, y: 0, width: 321, height: 240)))
        let first = space.focusedPane!.id
        space.split(.horizontal)
        #expect(!space.canSplit(.horizontal, in: PaneRect(x: 0, y: 0, width: 600, height: 600)))
        #expect(space.canSplit(.horizontal, in: area, pane: first))
        for _ in 0..<10 { space.split(.horizontal) }
        #expect(!space.canSplit(.vertical, in: area), "no more than the maximum")
        #expect(!Workspace().canSplit(.vertical, in: area))
    }

    @Test func refusesArrangementsThatCannotFit() {
        let many = space(8).0
        #expect(!many.canArrange(.sideBySide, in: area))
        #expect(many.canArrange(.grid, in: area))
        #expect(!many.canArrange(.stacked, in: area))
        #expect(!space(1).0.canArrange(.grid, in: area))
    }

    @Test func draggingKeepsBothSidesLargeEnough() {
        var (space, _) = space(3)
        space.arrange(.sideBySide)
        let small = PaneRect(x: 0, y: 0, width: 601, height: 400)
        let split = rootSplit(space)
        #expect(space.clamped(ratio: 0.01, split: split, in: small) == 160.0 / 600)
        space.setRatio(space.clamped(ratio: 0.99, split: split, in: small), split: split)
        #expect(frames(space, in: small).allSatisfy { $0.width >= 159.9 })
        let tiny = PaneRect(x: 0, y: 0, width: 301, height: 400)
        let shared = space.clamped(ratio: 0.5, split: split, in: tiny)
        #expect(shared > 0.2 && shared < 0.45)
        #expect(space.clamped(ratio: 0.4, split: UUID(), in: small) == 0.4)
    }

    @Test func snapsNearThirdsAndHalf() {
        #expect(PaneNode.snapped(ratio: 0.51) == 0.5)
        #expect(PaneNode.snapped(ratio: 0.32) == 1.0 / 3)
        #expect(PaneNode.snapped(ratio: 0.68) == 2.0 / 3)
        #expect(PaneNode.snapped(ratio: 0.42) == 0.42)
        #expect(PaneNode.snapped(ratio: 0.55) == 0.55)
    }

    @Test func enlargedPaneAndClosedTabsAreSaved() throws {
        var (space, ids) = space(2)
        space.toggleZoom(pane: ids[0])
        space.newTab(.practice)
        space.closeTab(space.selectedTab!)
        space.select(tab: space.tabs[0].id)
        let restored = try JSONDecoder().decode(Workspace.self, from: JSONEncoder().encode(space))
        #expect(restored == space)
        #expect(restored.selected?.zoomedPane == ids[0] && restored.closedTabs.count == 1)
    }

    @Test func loadsAWorkspaceSavedBeforeThis() throws {
        let tab = UUID(), pane = UUID()
        let old = #"{"selectedTab":"\#(tab)","tabs":[{"id":"\#(tab)","focusedPane":"\#(pane)","root":{"leaf":{"_0":{"id":"\#(pane)","target":{"practice":{}}}}}}]}"#
        let space = try JSONDecoder().decode(Workspace.self, from: Data(old.utf8))
        #expect(space.focusedPane?.id == pane)
        #expect(space.selected?.zoomedPane == nil && space.closedTabs.isEmpty)
        // An enlarged pane that doesn't exist is forgotten.
        let stale = old.replacingOccurrences(of: #""focusedPane""#, with: #""zoomedPane":"\#(UUID())","focusedPane""#)
        #expect(try JSONDecoder().decode(Workspace.self, from: Data(stale.utf8)).selected?.zoomedPane == nil)
    }
}
