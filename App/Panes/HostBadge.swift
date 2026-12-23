import TotominalKit
import SwiftUI

/// The first letter of a computer's name on its own colour, the same wherever the computer
/// appears. The name is always beside it, so VoiceOver skips the badge.
struct HostBadge: View {
    @Environment(\.appTheme) private var theme
    let target: PaneTarget
    let title: String
    let size: CGFloat

    var body: some View {
        let colours = theme.badge(for: target)
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(Color(colours.fill))
            .frame(width: size, height: size)
            .overlay {
                Group {
                    if case .practice = target {
                        Image(systemName: "sparkles")
                    } else {
                        Text(title.trimmingCharacters(in: .whitespaces).prefix(1).uppercased())
                    }
                }
                // Sized by the badge, which the caller scales with the text size.
                .font(.system(size: size * 0.55, weight: .bold))
                .foregroundStyle(Color(colours.ink))
            }
            .accessibilityHidden(true)
    }
}
