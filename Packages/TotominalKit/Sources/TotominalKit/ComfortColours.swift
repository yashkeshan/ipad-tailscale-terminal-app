import Foundation
import Synchronization

/// A colour in OKLab, where lightness can stay put while the tint moves.
struct OKLab: Equatable, Sendable {
    var l, a, b: Double

    init(l: Double, a: Double, b: Double) {
        self.l = l
        self.a = a
        self.b = b
    }

    /// A tint of chroma `c` at hue `h` degrees, to drift towards.
    static func tint(_ c: Double, _ h: Double) -> (a: Double, b: Double) {
        (c * cos(h * .pi / 180), c * sin(h * .pi / 180))
    }

    init(_ rgb: RGB) {
        func linear(_ c: UInt8) -> Double {
            let s = Double(c) / 255
            return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        let r = linear(rgb.r), g = linear(rgb.g), blue = linear(rgb.b)
        let long = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * blue)
        let medium = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * blue)
        let short = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * blue)
        l = 0.2104542553 * long + 0.793617785 * medium - 0.0040720468 * short
        a = 1.9779984951 * long - 2.428592205 * medium + 0.4505937099 * short
        b = 0.0259040371 * long + 0.7827717662 * medium - 0.808675766 * short
    }

    /// The nearest colour a screen can show, giving up strength before hue or lightness.
    var rgb: RGB {
        var chroma = hypot(a, b)
        let hue = atan2(b, a)
        while true {
            let x = chroma * cos(hue), y = chroma * sin(hue)
            let long = pow(l + 0.3963377774 * x + 0.2158037573 * y, 3)
            let medium = pow(l - 0.1055613458 * x - 0.0638541728 * y, 3)
            let short = pow(l - 0.0894841775 * x - 1.291485548 * y, 3)
            let linear = [
                4.0767416621 * long - 3.3077115913 * medium + 0.2309699292 * short,
                -1.2684380046 * long + 2.6097574011 * medium - 0.3413193965 * short,
                -0.0041960863 * long - 0.7034186147 * medium + 1.707614701 * short,
            ]
            if linear.allSatisfy({ (-1e-4...1.0001).contains($0) }) || chroma <= 0 {
                let c = linear.map { value -> UInt8 in
                    let v = min(1, max(0, value))
                    let encoded = v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055
                    return UInt8((255 * encoded).rounded())
                }
                return RGB(c[0], c[1], c[2])
            }
            chroma -= 0.002
        }
    }
}

/// How each role of one theme moves at one strength. The numbers are those of `warmed()` in
/// docs/design/comfort-palettes.py.
struct Warming {
    let theme: AppTheme
    let w: Double
    let background: RGB

    init(_ theme: AppTheme, by w: Double) {
        self.theme = theme
        self.w = w
        let ground = theme.isDark ? OKLab.tint(0.016, 55) : OKLab.tint(0.034, 78)
        background = Self.drift(theme.background, w, darker: theme.isDark ? 0.018 : 0.035, towards: ground)
    }

    /// Mixes a colour's tint towards a warm one, keeping its lightness but for a small drop.
    static func drift(
        _ colour: RGB, _ w: Double, darker: Double, towards: (a: Double, b: Double)? = nil,
        adding: (a: Double, b: Double) = (0, 0)
    ) -> RGB {
        var lab = OKLab(colour)
        if let towards {
            lab.a += (towards.a - lab.a) * w
            lab.b += (towards.b - lab.b) * w
        }
        lab.l -= darker * w
        lab.a += adding.a * w
        lab.b += adding.b * w
        return lab.rgb
    }

    /// Keeps `colour` at `ratio` against `ground`, or at what it `began` with if that was
    /// less. It moves away on the side of the background it started on.
    func held(_ colour: RGB, began: (colour: RGB, ground: RGB), on ground: RGB, ratio: Double) -> RGB {
        let floor = min(ratio, began.colour.contrast(with: began.ground))
        if colour.contrast(with: ground) >= floor { return colour }
        let end = began.colour.luminance >= began.ground.luminance ? RGB(255, 255, 255) : RGB(0, 0, 0)
        for step in 1...20 {
            let candidate = colour.mixed(with: end, amount: Double(step) / 20)
            if candidate.contrast(with: ground) >= floor { return candidate }
        }
        return colour.readable(on: ground, ratio: floor)
    }

    private func held(_ colour: RGB, from original: RGB, ratio: Double) -> RGB {
        held(colour, began: (original, theme.background), on: background, ratio: ratio)
    }

    func foreground(_ colour: RGB) -> RGB {
        let tint = theme.isDark ? OKLab.tint(0.038, 78) : OKLab.tint(0.03, 60)
        return held(
            Self.drift(colour, w, darker: theme.isDark ? 0.03 : -0.01, towards: tint), from: colour, ratio: 7)
    }

    func selection(_ colour: RGB) -> RGB {
        let tint = theme.isDark ? OKLab.tint(0.035, 50) : OKLab.tint(0.055, 75)
        return Self.drift(colour, w, darker: 0.01, towards: tint)
    }

    /// For the lines between panes and bars.
    func separator(_ colour: RGB) -> RGB {
        let tint = theme.isDark ? OKLab.tint(0.022, 55) : OKLab.tint(0.038, 75)
        return Self.drift(colour, w, darker: theme.isDark ? 0.01 : 0.035, towards: tint)
    }

    /// For the accent and the cursor, which are the same thing to the eye.
    func accent(_ colour: RGB) -> RGB {
        held(Self.drift(colour, w, darker: theme.isDark ? 0.02 : 0.01), from: colour, ratio: 4.5)
    }

    func ansi(_ index: Int) -> RGB {
        let colour = theme.ansi[index]
        // Black is a background as much as a text colour, and bright black is meant to be quiet.
        let ratio = index == 0 ? 1 : index == 8 ? 4 : 4.5
        let moved = Self.drift(colour, w, darker: theme.isDark ? 0.02 : 0.012, adding: (0.006, 0.016))
        return held(moved, from: colour, ratio: ratio)
    }

    var result: AppTheme {
        var warm = theme
        warm.background = background
        warm.foreground = foreground(theme.foreground)
        warm.ansi = theme.ansi.indices.map(ansi)
        warm.cursor = accent(theme.cursor)
        // The text under a block cursor is usually the background's colour.
        let under = theme.cursorText == theme.background ? background : accent(theme.cursorText)
        warm.cursorText = held(under, began: (theme.cursorText, theme.cursor), on: warm.cursor, ratio: 4.5)
        warm.selectionBackground = selection(theme.selectionBackground)
        let selected = theme.selectionForeground == theme.foreground
            ? warm.foreground : foreground(theme.selectionForeground)
        warm.selectionForeground = held(
            selected, began: (theme.selectionForeground, theme.selectionBackground),
            on: warm.selectionBackground, ratio: 4.5)
        warm.accentOverride = theme.accentOverride.map(accent)
        warm.separatorOverride = theme.separatorOverride.map(separator)
        return warm
    }
}

extension AppTheme {
    private struct WarmKey: Hashable {
        var id: String
        var step: Int
    }

    /// Views ask on every redraw, so each answer is worked out once. The original is kept
    /// too, in case two themes ever share an id.
    private static let warmCache = Mutex<[WarmKey: (from: AppTheme, to: AppTheme)]>([:])

    /// The theme drifted towards warm, from 0 (as designed) to 1. Text stays as readable as
    /// section 8 of docs/REDESIGN.md asks.
    public func warmed(by w: Double) -> AppTheme {
        let step = ComfortSchedule.step(w)
        guard step > 0 else { return self }
        let key = WarmKey(id: id, step: step)
        if let cached = Self.warmCache.withLock({ $0[key] }), cached.from == self { return cached.to }
        let warm = Warming(self, by: Double(step) / Double(ComfortSchedule.steps)).result
        Self.warmCache.withLock { $0[key] = (self, warm) }
        return warm
    }
}
