import Foundation

/// What a pane connects to.
public enum PaneTarget: Codable, Hashable, Sendable {
    case host(UUID)
    case practice
}

public struct Pane: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var target: PaneTarget

    public init(id: UUID = UUID(), target: PaneTarget) {
        self.id = id
        self.target = target
    }
}

public enum SplitAxis: String, Codable, Sendable {
    /// Panes side by side.
    case horizontal
    /// Panes stacked.
    case vertical
}

/// The ready-made layouts of the Arrange menu.
public enum PaneArrangement: String, CaseIterable, Sendable {
    case sideBySide, stacked, grid
    /// The focused pane large on the left, the others stacked beside it.
    case oneLarge
}

public indirect enum PaneNode: Codable, Hashable, Sendable {
    case leaf(Pane)
    case split(id: UUID, axis: SplitAxis, ratio: Double, first: PaneNode, second: PaneNode)

    public var panes: [Pane] {
        switch self {
        case .leaf(let pane): [pane]
        case .split(_, _, _, let first, let second): first.panes + second.panes
        }
    }

    /// The line between two panes.
    public static let dividerWidth = 1.0
    /// A pane never gets smaller than this.
    public static let minimumPaneWidth = 160.0
    public static let minimumPaneHeight = 120.0
    /// How close a dragged divider must come to a third or a half to settle there.
    static let snapDistance = 0.025

    public static func snapped(ratio: Double) -> Double {
        [1.0 / 3, 0.5, 2.0 / 3].first { abs(ratio - $0) <= snapDistance } ?? ratio
    }

    func splitting(_ target: UUID, axis: SplitAxis, new: Pane) -> PaneNode {
        switch self {
        case .leaf(let pane):
            guard pane.id == target else { return self }
            return .split(id: UUID(), axis: axis, ratio: 0.5, first: self, second: .leaf(new))
        case .split(let id, let a, let ratio, let first, let second):
            return .split(
                id: id, axis: a, ratio: ratio, first: first.splitting(target, axis: axis, new: new),
                second: second.splitting(target, axis: axis, new: new))
        }
    }

    func removing(_ target: UUID) -> PaneNode? {
        switch self {
        case .leaf(let pane):
            return pane.id == target ? nil : self
        case .split(let id, let axis, let ratio, let first, let second):
            switch (first.removing(target), second.removing(target)) {
            case (let a?, let b?): return .split(id: id, axis: axis, ratio: ratio, first: a, second: b)
            case (let a?, nil): return a
            case (nil, let b?): return b
            default: return nil
            }
        }
    }

    func settingRatio(_ value: Double, split target: UUID) -> PaneNode {
        guard case .split(let id, let axis, let ratio, let first, let second) = self else { return self }
        // Arranging can leave a ratio beyond the usual limits, so dragging must not jump.
        let clamped = min(max(0.85, ratio), max(min(0.15, ratio), value))
        return .split(
            id: id, axis: axis, ratio: id == target ? clamped : ratio,
            first: first.settingRatio(value, split: target), second: second.settingRatio(value, split: target))
    }

    func node(split target: UUID) -> PaneNode? {
        guard case .split(let id, _, _, let first, let second) = self else { return nil }
        return id == target ? self : first.node(split: target) ?? second.node(split: target)
    }

    /// The other half of the split that holds this pane, which takes its space when it goes.
    func sibling(of target: UUID) -> PaneNode? {
        guard case .split(_, _, _, let first, let second) = self else { return nil }
        if case .leaf(let pane) = first, pane.id == target { return second }
        if case .leaf(let pane) = second, pane.id == target { return first }
        return first.sibling(of: target) ?? second.sibling(of: target)
    }

    /// The least room this subtree needs along an axis, keeping its own ratios.
    func minimumLength(_ along: SplitAxis, gap: Double) -> Double {
        switch self {
        case .leaf:
            return along == .horizontal ? Self.minimumPaneWidth : Self.minimumPaneHeight
        case .split(_, let axis, let ratio, let first, let second):
            let a = first.minimumLength(along, gap: gap), b = second.minimumLength(along, gap: gap)
            guard axis == along else { return max(a, b) }
            return max(a / max(0.01, ratio), b / max(0.01, 1 - ratio)) + gap
        }
    }

    /// How many panes lie side by side along an axis. A split the other way counts as one.
    private func slots(_ along: SplitAxis) -> Double {
        guard case .split(_, let axis, _, let first, let second) = self, axis == along else { return 1 }
        return first.slots(along) + second.slots(along)
    }

    /// Gives the panes of every run along one axis equal space.
    func equalized() -> PaneNode {
        guard case .split(let id, let axis, _, let first, let second) = self else { return self }
        let a = first.slots(axis), b = second.slots(axis)
        return .split(id: id, axis: axis, ratio: a / (a + b), first: first.equalized(), second: second.equalized())
    }

    /// Evens out only the run that holds the split, as a double tap on its divider does.
    func equalizing(split target: UUID) -> PaneNode {
        guard case .split(let id, let axis, let ratio, let first, let second) = self else { return self }
        if runContains(target, axis) { return equalizedRun(axis) }
        return .split(
            id: id, axis: axis, ratio: ratio, first: first.equalizing(split: target),
            second: second.equalizing(split: target))
    }

    private func runContains(_ target: UUID, _ along: SplitAxis) -> Bool {
        guard case .split(let id, let axis, _, let first, let second) = self, axis == along else { return false }
        return id == target || first.runContains(target, along) || second.runContains(target, along)
    }

    private func equalizedRun(_ along: SplitAxis) -> PaneNode {
        guard case .split(let id, let axis, _, let first, let second) = self, axis == along else { return self }
        let a = first.slots(axis), b = second.slots(axis)
        return .split(
            id: id, axis: axis, ratio: a / (a + b), first: first.equalizedRun(along),
            second: second.equalizedRun(along))
    }

    /// The same tree with the panes replaced.
    func mappingPanes(_ change: (Pane) -> Pane) -> PaneNode {
        switch self {
        case .leaf(let pane):
            .leaf(change(pane))
        case .split(let id, let axis, let ratio, let first, let second):
            .split(
                id: id, axis: axis, ratio: ratio, first: first.mappingPanes(change),
                second: second.mappingPanes(change))
        }
    }

    /// Equal parts along one axis. `nodes` must not be empty.
    static func run(_ nodes: [PaneNode], axis: SplitAxis) -> PaneNode {
        guard nodes.count > 1 else { return nodes[0] }
        return .split(
            id: UUID(), axis: axis, ratio: 1 / Double(nodes.count), first: nodes[0],
            second: run(Array(nodes.dropFirst()), axis: axis))
    }
}

public struct WorkspaceTab: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var root: PaneNode
    public var focusedPane: UUID
    /// The pane shown over the others, if one is enlarged.
    public var zoomedPane: UUID?

    public init(id: UUID = UUID(), pane: Pane) {
        self.id = id
        root = .leaf(pane)
        focusedPane = pane.id
    }

    init(root: PaneNode, focusedPane: UUID) {
        id = UUID()
        self.root = root
        self.focusedPane = focusedPane
    }

    public var focused: Pane? { root.panes.first { $0.id == focusedPane } }

    /// Forgets an enlarged pane that is gone or has nothing left to cover.
    fileprivate mutating func dropStaleZoom() {
        let panes = root.panes
        if panes.count < 2 || !panes.contains(where: { $0.id == zoomedPane }) { zoomedPane = nil }
    }

    /// An enlarged view follows the focus, so the focused pane is never hidden.
    fileprivate mutating func focus(_ id: UUID) {
        focusedPane = id
        if zoomedPane != nil { zoomedPane = id }
    }
}

/// The tabs and splits of one window. Codable so a window can be restored.
public struct Workspace: Codable, Equatable, Sendable {
    public static let maximumPanesPerTab = 8
    public static let maximumClosedTabs = 10

    public private(set) var tabs: [WorkspaceTab] = []
    /// The layouts of closed tabs, the latest last, so that they can be reopened.
    public private(set) var closedTabs: [WorkspaceTab] = []
    public private(set) var selectedTab: UUID?

    public init() {}

    /// A tab that can't be understood is left out; the others come back.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tabs = c.value(.tabs, or: Entries<WorkspaceTab>([])).elements
        closedTabs = c.value(.closedTabs, or: Entries<WorkspaceTab>([])).elements
        selectedTab = c.value(.selectedTab, or: UUID?.none)
        for index in tabs.indices { tabs[index].dropStaleZoom() }
        if selected == nil { selectedTab = tabs.first?.id }
    }

    public var selected: WorkspaceTab? { tabs.first { $0.id == selectedTab } }
    public var focusedPane: Pane? { selected?.focused }
    public var allPanes: [Pane] { tabs.flatMap(\.root.panes) }

    private var selectedIndex: Int? { tabs.firstIndex { $0.id == selectedTab } }

    @discardableResult
    public mutating func newTab(_ target: PaneTarget) -> Pane {
        let pane = Pane(target: target)
        let tab = WorkspaceTab(pane: pane)
        tabs.insert(tab, at: selectedIndex.map { $0 + 1 } ?? tabs.count)
        selectedTab = tab.id
        return pane
    }

    /// Splits the focused pane. The new pane connects to the same place unless told otherwise.
    @discardableResult
    public mutating func split(_ axis: SplitAxis, target: PaneTarget? = nil) -> Pane? {
        guard let index = selectedIndex, let focused = tabs[index].focused,
              tabs[index].root.panes.count < Self.maximumPanesPerTab else { return nil }
        let pane = Pane(target: target ?? focused.target)
        tabs[index].root = tabs[index].root.splitting(focused.id, axis: axis, new: pane)
        tabs[index].focusedPane = pane.id
        tabs[index].zoomedPane = nil
        return pane
    }

    /// Whether the pane, or the focused one, has room to become two panes in `area`.
    public func canSplit(
        _ axis: SplitAxis, in area: PaneRect, pane: UUID? = nil, gap: Double = PaneNode.dividerWidth
    ) -> Bool {
        guard let tab = selected, tab.root.panes.count < Self.maximumPanesPerTab,
              let frame = tab.root.layout(in: area, gap: gap).panes[pane ?? tab.focusedPane] else { return false }
        return axis == .horizontal
            ? frame.width >= 2 * PaneNode.minimumPaneWidth + gap
            : frame.height >= 2 * PaneNode.minimumPaneHeight + gap
    }

    /// Lays out the selected tab's panes anew. They keep their ids, so sessions live on.
    public mutating func arrange(_ arrangement: PaneArrangement) {
        guard let index = selectedIndex else { return }
        let leaves = tabs[index].root.panes.map { PaneNode.leaf($0) }
        guard leaves.count > 1 else { return }
        switch arrangement {
        case .sideBySide:
            tabs[index].root = .run(leaves, axis: .horizontal)
        case .stacked:
            tabs[index].root = .run(leaves, axis: .vertical)
        case .grid:
            let columns = Int(Double(leaves.count).squareRoot().rounded(.up))
            let rowCount = (leaves.count + columns - 1) / columns
            var rows: [PaneNode] = []
            var next = 0
            for row in 0..<rowCount {
                // The first rows take one more when the panes don't divide evenly.
                let count = leaves.count / rowCount + (row < leaves.count % rowCount ? 1 : 0)
                rows.append(.run(Array(leaves[next..<next + count]), axis: .horizontal))
                next += count
            }
            tabs[index].root = .run(rows, axis: .vertical)
        case .oneLarge:
            guard let focused = tabs[index].focused else { return }
            let others = tabs[index].root.panes.filter { $0.id != focused.id }.map { PaneNode.leaf($0) }
            tabs[index].root = .split(
                id: UUID(), axis: .horizontal, ratio: 2.0 / 3, first: .leaf(focused),
                second: .run(others, axis: .vertical))
        }
        tabs[index].zoomedPane = nil
    }

    /// Whether every pane would stay large enough after arranging.
    public func canArrange(
        _ arrangement: PaneArrangement, in area: PaneRect, gap: Double = PaneNode.dividerWidth
    ) -> Bool {
        var copy = self
        copy.arrange(arrangement)
        guard let tab = copy.selected, tab.root.panes.count > 1 else { return false }
        return tab.root.layout(in: area, gap: gap).panes.values.allSatisfy {
            // Rounding in the divisions must not refuse an exact fit.
            $0.width >= PaneNode.minimumPaneWidth - 0.5 && $0.height >= PaneNode.minimumPaneHeight - 0.5
        }
    }

    /// Evens out the run holding `split`, or every run of the selected tab.
    public mutating func equalize(split: UUID? = nil) {
        guard let index = selectedIndex else { return }
        let root = tabs[index].root
        tabs[index].root = split.map { root.equalizing(split: $0) } ?? root.equalized()
    }

    /// Exchanges two panes of one tab. The focus stays with its pane.
    public mutating func swap(_ first: UUID, _ second: UUID) {
        guard let index = tabs.firstIndex(where: { $0.root.panes.contains { $0.id == first } }) else { return }
        let panes = tabs[index].root.panes
        guard let a = panes.first(where: { $0.id == first }), let b = panes.first(where: { $0.id == second })
        else { return }
        tabs[index].root = tabs[index].root.mappingPanes { $0.id == a.id ? b : $0.id == b.id ? a : $0 }
    }

    /// Gives a pane a tab of its own, next to the one it leaves. Its session goes with it.
    public mutating func movePaneToNewTab(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.root.panes.contains { $0.id == id } }),
              tabs[index].root.panes.count > 1,
              let pane = tabs[index].root.panes.first(where: { $0.id == id }) else { return }
        remove(pane: id, fromTab: index)
        let tab = WorkspaceTab(pane: pane)
        tabs.insert(tab, at: index + 1)
        selectedTab = tab.id
    }

    /// Shows a pane over the others of its tab, or brings them back.
    public mutating func toggleZoom(pane id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.root.panes.contains { $0.id == id } }),
              tabs[index].root.panes.count > 1 else { return }
        if tabs[index].zoomedPane == id {
            tabs[index].zoomedPane = nil
        } else {
            tabs[index].zoomedPane = id
            tabs[index].focusedPane = id
            selectedTab = tabs[index].id
        }
    }

    public mutating func closePane(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.root.panes.contains { $0.id == id } }) else { return }
        if tabs[index].root.panes.count == 1 {
            closeTab(tabs[index].id)
        } else {
            remove(pane: id, fromTab: index)
        }
    }

    /// Takes one of several panes out of a tab and moves the focus to the nearest one left.
    private mutating func remove(pane id: UUID, fromTab index: Int) {
        let old = tabs[index].root
        guard let root = old.removing(id) else { return }
        if tabs[index].focusedPane == id { tabs[index].focusedPane = Self.nearest(to: id, in: old) }
        tabs[index].root = root
        tabs[index].dropStaleZoom()
    }

    /// The pane nearest to one that goes, among those that take over its space.
    private static func nearest(to id: UUID, in root: PaneNode) -> UUID {
        let frames = root.layout(in: PaneRect(x: 0, y: 0, width: 1000, height: 1000), gap: 0).panes
        let order = root.panes.map(\.id)
        let candidates = root.sibling(of: id)?.panes.map(\.id) ?? []
        guard let from = frames[id], let position = order.firstIndex(of: id) else { return id }
        func rank(_ other: UUID) -> (Double, Double, Int) {
            guard let to = frames[other] else { return (.infinity, 0, .max) }
            let x = min(from.x + from.width, to.x + to.width) - max(from.x, to.x)
            let y = min(from.y + from.height, to.y + to.height) - max(from.y, to.y)
            // Distance between the edges, then the longer shared edge, then the order.
            let distance = (max(0, -x) + max(0, -y)).rounded()
            let steps = abs((order.firstIndex(of: other) ?? 0) - position)
            return (distance, -max(x, y).rounded(), steps)
        }
        return candidates.min { rank($0) < rank($1) } ?? id
    }

    public mutating func closeFocusedPane() {
        if let pane = focusedPane { closePane(pane.id) }
    }

    public mutating func closeTab(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        closedTabs = (closedTabs + [tabs.remove(at: index)]).suffix(Self.maximumClosedTabs)
        if selectedTab == id {
            selectedTab = tabs.isEmpty ? nil : tabs[min(index, tabs.count - 1)].id
        }
    }

    /// The computers of closed tabs, the most recently closed first.
    public var recentHosts: [UUID] {
        var seen: Set<UUID> = []
        return closedTabs.reversed().flatMap(\.root.panes).compactMap { pane in
            guard case .host(let id) = pane.target, seen.insert(id).inserted else { return nil }
            return id
        }
    }

    public var canReopenClosedTab: Bool { !closedTabs.isEmpty }

    /// Brings back the layout of the last closed tab, with new pane ids so that each pane
    /// connects afresh. Panes whose target is not allowed any more are left out.
    @discardableResult
    public mutating func reopenClosedTab(allowing: (PaneTarget) -> Bool = { _ in true }) -> [Pane] {
        while let closed = closedTabs.popLast() {
            var kept: PaneNode? = closed.root
            for pane in closed.root.panes where !allowing(pane.target) { kept = kept?.removing(pane.id) }
            guard let kept else { continue }
            let ids = Dictionary(kept.panes.map { ($0.id, UUID()) }, uniquingKeysWith: { old, _ in old })
            let root = kept.mappingPanes { Pane(id: ids[$0.id] ?? UUID(), target: $0.target) }
            let tab = WorkspaceTab(root: root, focusedPane: ids[closed.focusedPane] ?? root.panes[0].id)
            tabs.insert(tab, at: selectedIndex.map { $0 + 1 } ?? tabs.count)
            selectedTab = tab.id
            return root.panes
        }
        return []
    }

    public mutating func select(tab id: UUID) {
        if tabs.contains(where: { $0.id == id }) { selectedTab = id }
    }

    /// Cmd-1 to Cmd-9. Nine means the last tab, as on a Mac.
    public mutating func selectTab(number: Int) {
        guard !tabs.isEmpty, (1...9).contains(number) else { return }
        if number == 9 {
            selectedTab = tabs.last?.id
        } else if number <= tabs.count {
            selectedTab = tabs[number - 1].id
        }
    }

    public mutating func cycleTab(by step: Int) {
        guard let index = selectedIndex else { return }
        selectedTab = tabs[((index + step) % tabs.count + tabs.count) % tabs.count].id
    }

    public mutating func focus(pane id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.root.panes.contains { $0.id == id } }) else { return }
        tabs[index].focus(id)
        selectedTab = tabs[index].id
    }

    public mutating func cyclePane(by step: Int) {
        guard let index = selectedIndex else { return }
        let panes = tabs[index].root.panes
        guard let position = panes.firstIndex(where: { $0.id == tabs[index].focusedPane }) else { return }
        tabs[index].focus(panes[((position + step) % panes.count + panes.count) % panes.count].id)
    }

    /// Moves focus to the neighbouring pane in a direction. Does nothing at the edge.
    public mutating func moveFocus(_ direction: PaneDirection) {
        guard let index = selectedIndex else { return }
        let frames = tabs[index].root.layout(in: PaneRect(x: 0, y: 0, width: 1000, height: 1000), gap: 10).panes
        let order = tabs[index].root.panes.map(\.id)
        if let next = PaneDirection.neighbor(of: tabs[index].focusedPane, direction, frames: frames, order: order) {
            tabs[index].focus(next)
        }
    }

    /// Moves a tab to a new position, for drag reordering.
    public mutating func moveTab(_ id: UUID, to destination: Int) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let tab = tabs.remove(at: index)
        tabs.insert(tab, at: min(max(0, destination), tabs.count))
    }

    public mutating func setRatio(_ ratio: Double, split: UUID) {
        guard let index = selectedIndex else { return }
        tabs[index].root = tabs[index].root.settingRatio(ratio, split: split)
    }

    /// The ratio nearest to `ratio` that leaves every pane on both sides large enough.
    public func clamped(
        ratio: Double, split: UUID, in container: PaneRect, gap: Double = PaneNode.dividerWidth
    ) -> Double {
        guard case .split(_, let axis, _, let first, let second)? = selected?.root.node(split: split)
        else { return ratio }
        let length = (axis == .horizontal ? container.width : container.height) - gap
        guard length > 0 else { return ratio }
        let low = first.minimumLength(axis, gap: gap) / length
        let high = 1 - second.minimumLength(axis, gap: gap) / length
        // Too small for both: share the room by what each side needs.
        guard low <= high else { return low / (low + 1 - high) }
        return min(high, max(low, ratio))
    }

    /// Drops panes whose host no longer exists.
    public mutating func removeHosts(notIn hosts: Set<UUID>) {
        func gone(_ target: PaneTarget) -> Bool {
            if case .host(let id) = target { return !hosts.contains(id) }
            return false
        }
        // These panes were not closed by the user, so they can't be reopened.
        let history = closedTabs
        for pane in allPanes where gone(pane.target) { closePane(pane.id) }
        closedTabs = history.compactMap { tab in
            var tab = tab
            var root: PaneNode? = tab.root
            for pane in tab.root.panes where gone(pane.target) { root = root?.removing(pane.id) }
            guard let root else { return nil }
            tab.root = root
            tab.dropStaleZoom()
            return tab
        }
    }
}

/// A rectangle in unit or point coordinates, so layout can be tested without a UI.
public struct PaneRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public struct PaneDivider: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var axis: SplitAxis
    /// Where to draw the handle.
    public var frame: PaneRect
    /// The area the split divides, used to turn a drag position into a ratio.
    public var container: PaneRect
}

extension PaneNode {
    /// Frames for every pane and divider. Laying panes out flat, rather than as nested
    /// views, keeps each terminal's view identity when the tree changes.
    public func layout(in rect: PaneRect, gap: Double) -> (panes: [UUID: PaneRect], dividers: [PaneDivider]) {
        switch self {
        case .leaf(let pane):
            return ([pane.id: rect], [])
        case .split(let id, let axis, let ratio, let first, let second):
            var a = rect, b = rect, handle = rect
            if axis == .horizontal {
                a.width = max(0, (rect.width - gap) * ratio)
                b.x = rect.x + a.width + gap
                b.width = max(0, rect.width - a.width - gap)
                handle.x = rect.x + a.width
                handle.width = gap
            } else {
                a.height = max(0, (rect.height - gap) * ratio)
                b.y = rect.y + a.height + gap
                b.height = max(0, rect.height - a.height - gap)
                handle.y = rect.y + a.height
                handle.height = gap
            }
            let one = first.layout(in: a, gap: gap)
            let two = second.layout(in: b, gap: gap)
            return (
                one.panes.merging(two.panes) { old, _ in old },
                [PaneDivider(id: id, axis: axis, frame: handle, container: rect)] + one.dividers + two.dividers)
        }
    }
}

public enum PaneDirection: CaseIterable, Sendable {
    case left, right, up, down

    /// The pane that lies in `direction` and shares the most of the focused pane's edge
    /// among the nearest ones.
    public static func neighbor(
        of id: UUID, _ direction: PaneDirection, frames: [UUID: PaneRect], order: [UUID]
    ) -> UUID? {
        guard let from = frames[id] else { return nil }
        var best: (id: UUID, gap: Double, overlap: Double)?
        for other in order where other != id {
            guard let to = frames[other] else { continue }
            let gap: Double
            let overlap: Double
            switch direction {
            case .left, .right:
                gap = direction == .left ? from.x - (to.x + to.width) : to.x - (from.x + from.width)
                overlap = min(from.y + from.height, to.y + to.height) - max(from.y, to.y)
            case .up, .down:
                gap = direction == .up ? from.y - (to.y + to.height) : to.y - (from.y + from.height)
                overlap = min(from.x + from.width, to.x + to.width) - max(from.x, to.x)
            }
            guard gap >= -0.001, overlap > 0 else { continue }
            if let current = best, gap > current.gap || (gap == current.gap && overlap <= current.overlap) { continue }
            best = (other, gap, overlap)
        }
        return best?.id
    }
}
