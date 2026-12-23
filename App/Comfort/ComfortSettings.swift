import TotominalKit
import SwiftUI

/// Settings for warmer colours in the evening.
struct ComfortSettingsSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        @Bindable var model = model
        Section {
            Picker("Warmer colours", selection: $model.settings.comfort) {
                Text("Evening").tag(ComfortMode.evening)
                Text("Always").tag(ComfortMode.always)
                Text("Off").tag(ComfortMode.off)
            }
            .accessibilityIdentifier("comfort-mode")
            .themedMenu()
            if model.settings.comfort != .off {
                Slider(value: warmth, in: 0...1) {
                    Text("Warmth")
                } minimumValueLabel: {
                    Text("Cooler").font(.footnote)
                } maximumValueLabel: {
                    Text("Warmer").font(.footnote)
                }
                .accessibilityValue("\(Int((model.settings.warmth * 100).rounded())) percent")
                .accessibilityIdentifier("comfort-warmth")
                ComfortPreview(theme: previewTheme)
            }
        } header: {
            Text("Comfortable colours")
        } footer: {
            Text(footer)
        }
        .themedRows()
    }

    /// Stepped, so that dragging doesn't save and recolour for changes too small to see.
    private var warmth: Binding<Double> {
        Binding {
            model.settings.warmth
        } set: {
            model.settings.warmth = ComfortSchedule.quantised($0)
        }
    }

    /// The theme as it will look late in the evening, whatever the time is now.
    private var previewTheme: AppTheme {
        // The bundled theme, not the model's, which may already be warmed.
        let theme = Themes.theme(id: model.settings.activeThemeID(systemIsDark: colorScheme == .dark))
        return theme.warmed(by: contrast == .increased ? 0 : model.settings.warmth)
    }

    private var footer: String {
        let text = "Night Shift warms the whole screen as well. If it feels too warm, turn one of them down. "
            + "The evening follows your time zone, not your location."
        return contrast == .increased ? text + " Increase Contrast is on, so warming is paused." : text
    }
}

/// A few lines of a terminal.
private struct ComfortPreview: View {
    let theme: AppTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(Text("me@host").foregroundStyle(Color(theme.ansi[2])))\(Text(":~/project").foregroundStyle(Color(theme.ansi[4])))$ git diff")
            Text("- rate = 0.01").foregroundStyle(Color(theme.ansi[1]))
            Text("+ rate = 0.003").foregroundStyle(Color(theme.ansi[2]))
            Text("# a smaller step").foregroundStyle(Color(theme.ansi[8]))
        }
        .font(.footnote.monospaced())
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .foregroundStyle(Color(theme.foreground))
        .background(Color(theme.background), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of terminal text in the evening colours")
        .accessibilityIdentifier("comfort-preview")
    }
}
