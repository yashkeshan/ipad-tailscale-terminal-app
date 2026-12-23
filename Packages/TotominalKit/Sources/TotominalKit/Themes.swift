import Foundation

public struct RGB: Equatable, Hashable, Sendable {
    public var r: UInt8
    public var g: UInt8
    public var b: UInt8

    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    /// Parses `#rrggbb`.
    public init?(hex: String) {
        guard hex.count == 7, hex.hasPrefix("#"), let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(UInt8(value >> 16), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF))
    }

    public var luminance: Double {
        func linear(_ c: UInt8) -> Double {
            let s = Double(c) / 255
            return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// The WCAG contrast ratio, from 1 to 21.
    public func contrast(with other: RGB) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    public func mixed(with other: RGB, amount: Double) -> RGB {
        func mix(_ a: UInt8, _ b: UInt8) -> UInt8 {
            UInt8((Double(a) + (Double(b) - Double(a)) * min(1, max(0, amount))).rounded())
        }
        return RGB(mix(r, other.r), mix(g, other.g), mix(b, other.b))
    }

    /// Moves towards black or white until the ratio against `background` reaches `ratio`.
    public func readable(on background: RGB, ratio: Double = 4.5) -> RGB {
        if contrast(with: background) >= ratio { return self }
        let white = RGB(255, 255, 255), black = RGB(0, 0, 0)
        let target = white.contrast(with: background) > black.contrast(with: background) ? white : black
        for step in 1...20 {
            let candidate = mixed(with: target, amount: Double(step) / 20)
            if candidate.contrast(with: background) >= ratio { return candidate }
        }
        return target
    }
}

/// A colour scheme for the terminal and the app around it.
public struct AppTheme: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var isDark: Bool
    public var ansi: [RGB]
    public var background: RGB
    public var foreground: RGB
    public var cursor: RGB
    public var cursorText: RGB
    public var selectionBackground: RGB
    public var selectionForeground: RGB
    /// Used instead of the blue of the palette for buttons and the focused pane.
    public var accentOverride: RGB?
    /// Used instead of the derived line colour.
    public var separatorOverride: RGB?

    // Chrome roles, derived so that each is readable on `surface`.
    public var surface: RGB {
        // A mid-tone surface can't carry 7:1 text, so tint only as far as contrast allows.
        let tinted = background.mixed(with: foreground, amount: 0.07)
        let white = RGB(255, 255, 255), black = RGB(0, 0, 0)
        return max(white.contrast(with: tinted), black.contrast(with: tinted)) >= 7 ? tinted : background
    }
    public var text: RGB { foreground.readable(on: surface, ratio: 7) }
    public var secondaryText: RGB { foreground.mixed(with: surface, amount: 0.3).readable(on: surface) }
    /// The line between panes and bars: quiet, but visible on both of their colours.
    public var separator: RGB {
        if let separatorOverride { return separatorOverride }
        for step in 4...20 {
            let line = background.mixed(with: foreground, amount: Double(step) / 20)
            if line.contrast(with: background) >= 1.5 && line.contrast(with: surface) >= 1.5 { return line }
        }
        return text
    }
    /// A stored accent is kept as designed where it is readable, and moved just enough where
    /// it isn't, as with Linen on its surface.
    public var accent: RGB { (accentOverride ?? ansi[4]).readable(on: surface) }
    public var warning: RGB { ansi[3].readable(on: surface) }
    public var danger: RGB { ansi[1].readable(on: surface) }
    public var success: RGB { ansi[2].readable(on: surface) }
    /// Text on a button filled with `accent`: white or black, whichever reads better.
    public var onAccent: RGB {
        let white = RGB(255, 255, 255), black = RGB(0, 0, 0)
        return white.contrast(with: accent) >= black.contrast(with: accent) ? white : black
    }
    /// Dimmed text drawn after the cursor.
    public var ghost: RGB { foreground.mixed(with: background, amount: 0.45).readable(on: background, ratio: 3) }

    /// Blue, yellow, magenta, green and cyan: neighbours differ most. Red is left to failures.
    private static let badgeColours = [4, 3, 5, 2, 6]
    static var badgeCount: Int { badgeColours.count }

    /// The colours of the badge that tells computers apart. A computer keeps its place among
    /// the colours, and one that has none yet gets it from its id.
    public func badge(for target: PaneTarget, colour: Int? = nil) -> (fill: RGB, ink: RGB) {
        guard case .host(let id) = target else { return (secondaryText, surface) }
        let colours = Self.badgeColours
        let place = colour.flatMap { colours.indices.contains($0) ? $0 : nil }
            ?? Int(Self.stableHash(id) % UInt64(colours.count))
        return tile(colours[place])
    }

    /// One of the theme's own colours as the ground of a small symbol, and what reads on it.
    public func tile(_ colour: Int) -> (fill: RGB, ink: RGB) {
        let fill = ansi[colour]
        let white = RGB(255, 255, 255), black = RGB(0, 0, 0)
        return (fill, white.contrast(with: fill) >= black.contrast(with: fill) ? white : black)
    }

    /// FNV-1a. `Hasher` is seeded anew at every launch.
    static func stableHash(_ id: UUID) -> UInt64 {
        withUnsafeBytes(of: id.uuid) { bytes in
            bytes.reduce(0xcbf29ce484222325) { ($0 ^ UInt64($1)) &* 0x100000001b3 }
        }
    }
}

public enum Themes {
    /// Shown for a theme that no longer exists.
    static let defaultDarkID = "totominal-dusk"

    private struct Document: Decodable {
        struct Entry: Decodable {
            var id: String
            var name: String
            var isDark: Bool
            var ansi: [String]
            var background: String
            var foreground: String
            var cursor: String
            var cursorText: String
            var selectionBackground: String
            var selectionForeground: String
            var accent: String?
            var separator: String?
        }
        var themes: [Entry]
    }

    public static let all: [AppTheme] = {
        guard let url = Bundle.module.url(forResource: "themes", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let document = try? JSONDecoder().decode(Document.self, from: data)
        else { return [fallback] }
        let themes = document.themes.compactMap { e -> AppTheme? in
            let ansi = e.ansi.compactMap(RGB.init(hex:))
            guard ansi.count == 16, let background = RGB(hex: e.background), let foreground = RGB(hex: e.foreground),
                  let cursor = RGB(hex: e.cursor), let cursorText = RGB(hex: e.cursorText),
                  let selection = RGB(hex: e.selectionBackground), let selected = RGB(hex: e.selectionForeground)
            else { return nil }
            return AppTheme(
                id: e.id, name: e.name, isDark: e.isDark, ansi: ansi, background: background,
                foreground: foreground, cursor: cursor, cursorText: cursorText,
                selectionBackground: selection, selectionForeground: selected,
                accentOverride: e.accent.flatMap(RGB.init(hex:)),
                separatorOverride: e.separator.flatMap(RGB.init(hex:)))
        }
        return themes.isEmpty ? [fallback] : themes
    }()

    public static func theme(id: String) -> AppTheme {
        all.first { $0.id == id } ?? all.first { $0.id == defaultDarkID } ?? all[0]
    }

    /// Used only if the bundled file can't be read.
    private static let fallback = AppTheme(
        id: "fallback", name: "Plain", isDark: true,
        ansi: (0..<16).map { $0 == 0 ? RGB(0, 0, 0) : RGB(200, 200, 200) },
        background: RGB(0, 0, 0), foreground: RGB(230, 230, 230), cursor: RGB(230, 230, 230),
        cursorText: RGB(0, 0, 0), selectionBackground: RGB(60, 60, 60), selectionForeground: RGB(255, 255, 255))
}
