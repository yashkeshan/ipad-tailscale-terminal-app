import TotominalKit
import SwiftUI

/// The line between two panes, which can be dragged. A double tap evens the panes out.
struct PaneDividerView: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let window: WindowState
    let divider: PaneDivider
    let theme: AppTheme
    @GestureState private var isDragging = false
    /// The ratio when the drag began.
    @State private var startRatio: Double?
    @State private var isHovered = false

    /// True for the line between panes side by side.
    private var isUpright: Bool { divider.axis == .horizontal }

    private var length: Double {
        max(1, (isUpright ? divider.container.width : divider.container.height) - PaneNode.dividerWidth)
    }

    private var ratio: Double {
        (isUpright ? divider.frame.x - divider.container.x : divider.frame.y - divider.container.y) / length
    }

    var body: some View {
        let frame = divider.frame
        let touch: CGFloat = 34
        let line = CGFloat(PaneNode.dividerWidth)
        // Under a stacked divider is the next header, so its touch area lies mostly above.
        let before: CGFloat = isUpright ? (touch - line) / 2 : 27
        let centre = before + line / 2
        let thickness: CGFloat = isDragging || isHovered ? 3 : line
        let size = CGSize(width: frame.width, height: frame.height)
        Color.clear
            .frame(width: isUpright ? touch : size.width, height: isUpright ? size.height : touch)
            .overlay {
                GeometryReader { proxy in
                    let middle = CGPoint(
                        x: isUpright ? centre : proxy.size.width / 2,
                        y: isUpright ? proxy.size.height / 2 : centre)
                    Rectangle()
                        .fill(Color(contrast == .increased ? theme.secondaryText : theme.separator))
                        .frame(
                            width: isUpright ? thickness : proxy.size.width,
                            height: isUpright ? proxy.size.height : thickness)
                        .position(middle)
                    Capsule()
                        .fill(Color(theme.secondaryText))
                        .frame(width: isUpright ? 4 : 44, height: isUpright ? 44 : 4)
                        .position(middle)
                }
                .allowsHitTesting(false)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: thickness)
            }
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("panes"))
                .updating($isDragging) { _, dragging, _ in dragging = true }
                .onChanged { value in
                    let start = startRatio ?? ratio
                    startRatio = start
                    let moved = Double(isUpright ? value.translation.width : value.translation.height)
                    set(PaneNode.snapped(ratio: start + moved / length))
                })
            .onTapGesture(count: 2) { window.equalize(split: divider.id) }
            // Also reached when the system cancels a drag.
            .onChange(of: isDragging) {
                if !isDragging { startRatio = nil }
            }
            .accessibilityElement()
            .accessibilityLabel(isUpright ? "Divider between side by side panes" : "Divider between stacked panes")
            .accessibilityValue("\(Int((ratio * 100).rounded())) percent")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: set(ratio + 0.05)
                case .decrement: set(ratio - 0.05)
                @unknown default: break
                }
            }
            .accessibilityAction(named: "Even Sizes") { window.equalize(split: divider.id) }
            .accessibilityIdentifier("pane-divider")
            .offset(x: CGFloat(frame.x) - (isUpright ? before : 0), y: CGFloat(frame.y) - (isUpright ? 0 : before))
    }

    private func set(_ value: Double) {
        let allowed = window.workspace.clamped(ratio: value, split: divider.id, in: divider.container)
        window.workspace.setRatio(allowed, split: divider.id)
    }
}
