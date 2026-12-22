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

public indirect enum PaneNode: Codable, Hashable, Sendable {
    case leaf(Pane)
    case split(id: UUID, axis: SplitAxis, ratio: Double, first: PaneNode, second: PaneNode)

    public var panes: [Pane] {
        switch self {
        case .leaf(let pane): [pane]
        case .split(_, _, _, let first, let second): first.panes + second.panes
        }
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
        return .split(
            id: id, axis: axis, ratio: id == target ? min(0.85, max(0.15, value)) : ratio,
            first: first.settingRatio(value, split: target), second: second.settingRatio(value, split: target))
    }
}

public struct WorkspaceTab: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var root: PaneNode
    public var focusedPane: UUID

    public init(id: UUID = UUID(), pane: Pane) {
        self.id = id
        root = .leaf(pane)
        focusedPane = pane.id
    }

    public var focused: Pane? { root.panes.first { $0.id == focusedPane } }
}

/// The tabs and splits of one window. Codable so a window can be restored.
public struct Workspace: Codable, Equatable, Sendable {
    public static let maximumPanesPerTab = 8

    public private(set) var tabs: [WorkspaceTab] = []
    public private(set) var selectedTab: UUID?

    public init() {}

    /// A tab that can't be understood is left out; the others come back.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tabs = c.value(.tabs, or: Entries<WorkspaceTab>([])).elements
        selectedTab = c.value(.selectedTab, or: UUID?.none)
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
        return pane
    }

    public mutating func closePane(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.root.panes.contains { $0.id == id } }) else { return }
        let panes = tabs[index].root.panes
        guard let root = tabs[index].root.removing(id) else {
            closeTab(tabs[index].id)
            return
        }
        tabs[index].root = root
        if tabs[index].focusedPane == id, let position = panes.firstIndex(where: { $0.id == id }) {
            let remaining = root.panes
            tabs[index].focusedPane = remaining[min(max(0, position - 1), remaining.count - 1)].id
        }
    }

    public mutating func closeFocusedPane() {
        if let pane = focusedPane { closePane(pane.id) }
    }

    public mutating func closeTab(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs.remove(at: index)
        if selectedTab == id {
            selectedTab = tabs.isEmpty ? nil : tabs[min(index, tabs.count - 1)].id
        }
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
        tabs[index].focusedPane = id
        selectedTab = tabs[index].id
    }

    public mutating func cyclePane(by step: Int) {
        guard let index = selectedIndex else { return }
        let panes = tabs[index].root.panes
        guard let position = panes.firstIndex(where: { $0.id == tabs[index].focusedPane }) else { return }
        tabs[index].focusedPane = panes[((position + step) % panes.count + panes.count) % panes.count].id
    }

    /// Moves focus to the neighbouring pane in a direction. Does nothing at the edge.
    public mutating func moveFocus(_ direction: PaneDirection) {
        guard let index = selectedIndex else { return }
        let frames = tabs[index].root.layout(in: PaneRect(x: 0, y: 0, width: 1000, height: 1000), gap: 10).panes
        let order = tabs[index].root.panes.map(\.id)
        if let next = PaneDirection.neighbor(of: tabs[index].focusedPane, direction, frames: frames, order: order) {
            tabs[index].focusedPane = next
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

    /// Drops panes whose host no longer exists.
    public mutating func removeHosts(notIn hosts: Set<UUID>) {
        for pane in allPanes {
            if case .host(let id) = pane.target, !hosts.contains(id) { closePane(pane.id) }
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
