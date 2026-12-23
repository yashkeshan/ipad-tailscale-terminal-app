import TotominalKit
import SwiftUI

/// The toolbar's one button for splitting and arranging.
struct SplitMenu: View {
    @Environment(AppModel.self) private var model
    let window: WindowState

    var body: some View {
        let right = window.canSplit(.horizontal)
        let down = window.canSplit(.vertical)
        let current = window.workspace.focusedPane?.target
        let several = (window.workspace.selected?.root.panes.count ?? 0) > 1
        Menu("Split", systemImage: "rectangle.split.2x1") {
            Button("Split Right", systemImage: "rectangle.split.2x1") { window.split(.horizontal) }
                .disabled(!right)
                .accessibilityIdentifier("split-right")
            Button("Split Down", systemImage: "rectangle.split.1x2") { window.split(.vertical) }
                .disabled(!down)
                .accessibilityIdentifier("split-down")
            Menu("Open in Split") {
                if let current {
                    Button("Same Computer") { openBeside(current) }
                }
                ForEach(model.hosts.filter { PaneTarget.host($0.id) != current }) { host in
                    Button(host.displayName) { openBeside(.host(host.id)) }
                }
                if current != .practice {
                    Button("Practice Shell", systemImage: "graduationcap") { openBeside(.practice) }
                }
            }
            .disabled(!right && !down)
            Menu("Arrange") {
                arrange("Side by Side", "rectangle.split.3x1", .sideBySide)
                arrange("Stacked", "rectangle.split.1x2", .stacked)
                arrange("Grid", "rectangle.split.2x2", .grid)
                arrange("One Large", "rectangle.leadinghalf.inset.filled", .oneLarge)
                Button("Even Sizes", systemImage: "equal.square") { window.equalize(split: nil) }
            }
            .disabled(!several)
        }
        .disabled(window.workspace.selected == nil)
        .accessibilityIdentifier("split")
    }

    /// To the right where there is room, below otherwise.
    private func openBeside(_ target: PaneTarget) {
        window.split(window.canSplit(.horizontal) ? .horizontal : .vertical, target: target)
    }

    private func arrange(_ title: String, _ symbol: String, _ arrangement: PaneArrangement) -> some View {
        Button(title, systemImage: symbol) { window.arrange(arrangement) }
            .disabled(!window.canArrange(arrangement))
    }
}
