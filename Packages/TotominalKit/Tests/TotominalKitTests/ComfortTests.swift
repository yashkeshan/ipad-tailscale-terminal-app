import Foundation
import Testing
@testable import TotominalKit

private let utc = TimeZone(identifier: "UTC")!

private func zone(_ name: String) -> TimeZone {
    TimeZone(identifier: name)!
}

/// A moment on the clock in one zone.
private func moment(_ zone: TimeZone, _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

private let manyZones = [
    "Europe/London", "Asia/Kolkata", "Australia/Sydney", "America/Los_Angeles", "America/New_York",
    "America/Sao_Paulo", "America/Santiago", "America/Havana", "America/Anchorage", "Atlantic/Reykjavik",
    "Europe/Madrid", "Africa/Nairobi", "Asia/Tokyo", "Asia/Urumqi", "Asia/Kathmandu", "Pacific/Auckland",
    "Pacific/Apia", "Pacific/Kiritimati", "Pacific/Honolulu", "Arctic/Longyearbyen", "Antarctica/McMurdo", "GMT",
]

/// Midsummer, midwinter and both kinds of daylight-saving change, north and south.
private let manyDays = [(3, 8), (3, 29), (4, 5), (6, 21), (9, 27), (10, 25), (11, 1), (12, 21)]

@Suite struct SunTimesTests {
    /// Local times from the sunrise equation, a different calculation from the app's.
    @Test(arguments: [
        ("Europe/London", 6, 21, "04:43", "21:22"), ("Europe/London", 12, 21, "08:04", "15:54"),
        ("Asia/Kolkata", 6, 21, "04:53", "18:24"), ("Asia/Kolkata", 12, 21, "06:12", "16:58"),
        ("Australia/Sydney", 6, 21, "07:00", "16:54"), ("Australia/Sydney", 12, 21, "05:41", "20:06"),
        ("America/Los_Angeles", 6, 21, "05:43", "20:08"), ("Pacific/Apia", 6, 21, "06:50", "18:09"),
    ])
    func matchesKnownTimes(name: String, month: Int, day: Int, rises: String, sets: String) throws {
        let timeZone = zone(name)
        let sun = try #require(SunTimes.on(moment(timeZone, 2026, month, day), timeZone: timeZone))
        for (found, expected) in [(sun.sunrise, rises), (sun.sunset, sets)] {
            let parts = expected.split(separator: ":").map { Int($0)! }
            let wanted = moment(timeZone, 2026, month, day, parts[0], parts[1])
            #expect(abs(found.timeIntervalSince(wanted)) <= 300, "\(name) \(month)/\(day) \(expected): \(found)")
        }
    }

    @Test func anyMomentOfALocalDayGivesThatDay() throws {
        for name in ["Pacific/Apia", "Pacific/Auckland", "America/Los_Angeles", "Asia/Kolkata"] {
            let timeZone = zone(name)
            let early = try #require(SunTimes.on(moment(timeZone, 2026, 6, 21, 0, 1), timeZone: timeZone))
            let late = try #require(SunTimes.on(moment(timeZone, 2026, 6, 21, 23, 59), timeZone: timeZone))
            #expect(early == late, "\(name)")
            #expect(early.sunrise < early.sunset)
            #expect(early.sunrise > moment(timeZone, 2026, 6, 21, 0, 0))
            #expect(early.sunset < moment(timeZone, 2026, 6, 21, 23, 59))
        }
    }

    @Test func polarDayAndNightHaveNoTimes() {
        let north = zone("Arctic/Longyearbyen")
        #expect(SunTimes.on(moment(north, 2026, 6, 21), timeZone: north) == nil)
        #expect(SunTimes.on(moment(north, 2026, 12, 21), timeZone: north) == nil)
        #expect(SunTimes.on(moment(north, 2026, 3, 21), timeZone: north) != nil)
        let south = zone("Antarctica/McMurdo")
        #expect(SunTimes.on(moment(south, 2026, 6, 21), timeZone: south) == nil)
        #expect(SunTimes.on(moment(south, 2026, 12, 21), timeZone: south) == nil)
    }

    @Test func zonesWithoutACityHaveNoTimes() {
        for timeZone in [utc, zone("GMT"), TimeZone(secondsFromGMT: 19_800)!] {
            #expect(SunTimes.on(moment(timeZone, 2026, 6, 21), timeZone: timeZone) == nil)
        }
    }

    @Test func oldNamesAndFoldedCitiesAreListed() {
        let cities = SunTimes.cities
        #expect(cities.count > 400)
        #expect(cities["Asia/Calcutta"] == cities["Asia/Kolkata"])
        #expect(cities["US/Pacific"] == cities["America/Los_Angeles"])
        #expect(cities["Asia/Saigon"] == cities["Asia/Ho_Chi_Minh"])
        #expect(cities["Europe/Oslo"] != cities["Europe/Berlin"])
        for name in manyZones where name != "GMT" { #expect(cities[name] != nil, "\(name)") }
    }

    @Test func daylightSavingMovesTheClockTimeByAnHour() throws {
        let london = zone("Europe/London")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = london
        func sunsetMinutes(_ day: Int) throws -> Int {
            let sun = try #require(SunTimes.on(moment(london, 2026, 3, day), timeZone: london))
            let parts = calendar.dateComponents([.hour, .minute], from: sun.sunset)
            return parts.hour! * 60 + parts.minute!
        }
        // The clocks go forward on 29 March 2026.
        #expect((58...65).contains(try sunsetMinutes(29) - sunsetMinutes(28)))
    }
}

@Suite struct ComfortScheduleTests {
    @Test func isZeroAtNoonAndFullLateAtNight() {
        for name in manyZones {
            let timeZone = zone(name)
            for (month, day) in manyDays {
                #expect(ComfortSchedule.amount(at: moment(timeZone, 2026, month, day), timeZone: timeZone) == 0, "\(name) \(month)")
                for (hour, minute) in [(23, 30), (0, 30), (3, 0)] {
                    let late = moment(timeZone, 2026, month, day, hour, minute)
                    #expect(ComfortSchedule.amount(at: late, timeZone: timeZone) == 1, "\(name) \(month) \(hour)")
                }
            }
        }
    }

    @Test func risesAndFallsOnceWithoutJumps() {
        for name in manyZones {
            let timeZone = zone(name)
            for (month, day) in manyDays {
                // From before midnight to after the next one.
                let start = moment(timeZone, 2026, month, day).addingTimeInterval(-13 * 3600)
                var last = ComfortSchedule.amount(at: start, timeZone: timeZone)
                var falling = 0.0, rising = 0.0
                for tick in 1...(26 * 30) {
                    let date = start.addingTimeInterval(Double(tick) * 120)
                    let now = ComfortSchedule.amount(at: date, timeZone: timeZone)
                    #expect((0...1).contains(now))
                    falling = max(falling, last - now)
                    rising = max(rising, now - last)
                    last = now
                }
                // Smoothstep is steepest half way: 1.5 times the average, over 150 and 90 minutes.
                #expect(rising <= 0.02 + 1e-9, "\(name) \(month)/\(day) rises \(rising)")
                #expect(falling <= 1.5 * 120 / ComfortSchedule.fall + 1e-9, "\(name) \(month)/\(day) falls \(falling)")
            }
        }
    }

    @Test func eachSideOfTheDayGoesOneWay() {
        for name in manyZones {
            let timeZone = zone(name)
            for (month, day) in manyDays {
                let morning = (0...360).map {
                    ComfortSchedule.amount(at: moment(timeZone, 2026, month, day, 4).addingTimeInterval(Double($0) * 60), timeZone: timeZone)
                }
                #expect(zip(morning, morning.dropFirst()).allSatisfy { $0 >= $1 }, "\(name) \(month) morning")
                let evening = (0...420).map {
                    ComfortSchedule.amount(at: moment(timeZone, 2026, month, day, 16).addingTimeInterval(Double($0) * 60), timeZone: timeZone)
                }
                #expect(zip(evening, evening.dropFirst()).allSatisfy { $0 <= $1 }, "\(name) \(month) evening")
            }
        }
    }

    /// Without a city the sun is taken to rise at 07:00 and set at 18:30.
    @Test func unknownZonesUseFixedTimes() {
        func at(_ hour: Int, _ minute: Int) -> Double {
            ComfortSchedule.amount(at: moment(utc, 2026, 6, 21, hour, minute), timeZone: utc)
        }
        #expect(at(6, 30) == 1)
        #expect(abs(at(7, 15) - 0.5) < 1e-9)
        #expect(at(8, 0) == 0)
        #expect(at(18, 0) == 0)
        #expect(abs(at(19, 15) - 0.5) < 1e-9)
        #expect(at(20, 30) == 1)
    }

    @Test func theClockLimitsHoldInFarNorthernSeasons() {
        let timeZone = zone("Atlantic/Reykjavik")
        func at(_ month: Int, _ hour: Int, _ minute: Int) -> Double {
            ComfortSchedule.amount(at: moment(timeZone, 2026, month, 21, hour, minute), timeZone: timeZone)
        }
        // Winter: the sun sets mid-afternoon and rises near noon.
        #expect(at(12, 16, 59) == 0)
        #expect(at(12, 17, 30) > 0)
        #expect(at(12, 8, 59) > 0)
        #expect(at(12, 9, 0) == 0)
        // Summer: it sets around midnight and rises before three.
        #expect(at(6, 6, 59) > 0)
        #expect(at(6, 7, 0) == 0)
        #expect(at(6, 20, 30) == 0)
        #expect(at(6, 21, 0) > 0)
        #expect(at(6, 23, 0) == 1)
    }

    @Test func settingsAndContrastDecide() {
        var settings = AppSettings()
        let night = moment(utc, 2026, 6, 21, 23)
        let noon = moment(utc, 2026, 6, 21)
        func amount(_ date: Date, contrast: Bool = false) -> Double {
            ComfortSchedule.amount(settings: settings, at: date, timeZone: utc, increaseContrast: contrast)
        }
        settings.warmth = 0.6
        #expect(amount(night) == 0.6)
        #expect(amount(noon) == 0)
        #expect(amount(night, contrast: true) == 0)
        settings.comfort = .always
        #expect(amount(noon) == 0.6)
        #expect(amount(noon, contrast: true) == 0)
        settings.comfort = .off
        #expect(amount(night) == 0)
        settings.comfort = .always
        settings.warmth = 7
        #expect(amount(noon) == 1)
    }

    @Test func quantisesToFiftySteps() {
        #expect(ComfortSchedule.quantised(0.009) == 0)
        #expect(ComfortSchedule.quantised(0.011) == 0.02)
        #expect(ComfortSchedule.quantised(0.6) == 0.6)
        #expect(ComfortSchedule.quantised(1.2) == 1)
        #expect(ComfortSchedule.quantised(-1) == 0)
    }
}

@Suite struct ComfortColourTests {
    private static func rgb(_ hex: String) -> RGB { RGB(hex: hex)! }

    private static func own(
        _ name: String, dark: Bool, bg: String, fg: String, acc: String, sel: String, ansi: String
    ) -> AppTheme {
        AppTheme(
            id: "test-\(name)", name: name, isDark: dark, ansi: ansi.split(separator: " ").map { rgb("#\($0)") },
            background: rgb(bg), foreground: rgb(fg), cursor: rgb(acc), cursorText: rgb(bg),
            selectionBackground: rgb(sel), selectionForeground: rgb(fg))
    }

    private static let dawn = own(
        "dawn", dark: false, bg: "#fbf4e7", fg: "#2e4358", acc: "#9d571e", sel: "#f1dbba",
        ansi: "2e4358 984b42 1f764d 825e03 2c689d 894c7c 047378 576574 657383 af594f 298a5b 976e05 377ab6 9f5a91 06868c 1c2f44")
    private static let dusk = own(
        "dusk", dark: true, bg: "#122231", fg: "#e5dbc9", acc: "#ecb166", sel: "#243f59",
        ansi: "253749 e6988e 79c299 ceaa67 7eb5e9 d699c8 5cc2c7 d2cab9 7e8e9e f6b0a6 95d5af e0bf84 98caf9 e7b0da 7dd5da f2eadd")

    private static func close(_ a: RGB, _ b: RGB, _ what: String) {
        let off = max(abs(Int(a.r) - Int(b.r)), abs(Int(a.g) - Int(b.g)), abs(Int(a.b) - Int(b.b)))
        #expect(off <= 1, "\(what): \(a) is not \(b)")
    }

    /// The expected values are what comfort-palettes.py prints for `warmed(theme, 1)`. The script
    /// also raises colours that began below 4.5:1. Section 8 only asks that they get no worse,
    /// so those are left out (some of Dawn's bright ones, none of Dusk's).
    @Test(arguments: [
        (dawn, "#f6e7d1", "#504034", "#9a541a", "#f1d7b3", "#cfc0aa", "#c6b49d",
         "333f4c 994432 2e713e 7f5a01 356590 8a476f 1f6f6b 5b6167 696f76 a74e3c 2f7140 855f02 3a6a98 98517d 1e6e6c 212c39"),
        (dusk, "#221a15", "#e1d0b7", "#e5ab60", "#49352a", "#394f65", "#54473f",
         "27313b e58f7c 7eba87 cea151 82aed8 d591b7 63bbb6 d3c2a7 80878e f6a794 99cd9d e0b66f 9bc3e8 e7a8c9 82cec9 f3e2ca"),
    ])
    func matchesTheScript(theme: AppTheme, bg: String, fg: String, acc: String, sel: String, sep: String,
                          warmSep: String, ansi: String) {
        let warm = theme.warmed(by: 1)
        Self.close(warm.background, Self.rgb(bg), "background")
        Self.close(warm.foreground, Self.rgb(fg), "foreground")
        Self.close(warm.cursor, Self.rgb(acc), "cursor")
        Self.close(warm.cursorText, Self.rgb(bg), "cursor text")
        Self.close(warm.selectionBackground, Self.rgb(sel), "selection")
        Self.close(warm.selectionForeground, Self.rgb(fg), "selected text")
        Self.close(Warming(theme, by: 1).separator(Self.rgb(sep)), Self.rgb(warmSep), "separator")
        Self.close(Warming(theme, by: 1).accent(theme.cursor), Self.rgb(acc), "accent")
        for (index, hex) in ansi.split(separator: " ").enumerated()
        where index == 0 || index == 8 || theme.ansi[index].contrast(with: theme.background) >= 4.5 {
            Self.close(warm.ansi[index], Self.rgb("#\(hex)"), "colour \(index)")
        }
    }

    @Test func noWarmthChangesNothing() {
        for theme in Themes.all {
            #expect(theme.warmed(by: 0) == theme)
            #expect(theme.warmed(by: -1) == theme)
            #expect(theme.warmed(by: 0.004) == theme)
        }
    }

    @Test(arguments: [0.0, 0.3, 0.6, 1.0])
    func everyThemeStaysReadable(w: Double) {
        for theme in Themes.all + [Self.dawn, Self.dusk] {
            let warm = theme.warmed(by: w)
            let name = "\(theme.name) at \(w)"
            #expect(warm.id == theme.id && warm.isDark == theme.isDark)
            func keeps(_ new: (RGB, RGB), _ old: (RGB, RGB), _ floor: Double, _ what: String) {
                let found = new.0.contrast(with: new.1)
                #expect(found >= min(floor, old.0.contrast(with: old.1)), "\(name) \(what) \(found)")
            }
            keeps((warm.foreground, warm.background), (theme.foreground, theme.background), 7, "text")
            keeps((warm.cursor, warm.background), (theme.cursor, theme.background), 4.5, "cursor")
            keeps((warm.cursorText, warm.cursor), (theme.cursorText, theme.cursor), 4.5, "cursor text")
            keeps((warm.selectionForeground, warm.selectionBackground),
                  (theme.selectionForeground, theme.selectionBackground), 4.5, "selected text")
            // As in the script: black has no floor, and bright black a lower one.
            for index in 1..<16 {
                keeps((warm.ansi[index], warm.background), (theme.ansi[index], theme.background),
                      index == 8 ? 4 : 4.5, "colour \(index)")
            }

            // The roles derived for the chrome, as ModelTests checks them.
            #expect(warm.text.contrast(with: warm.surface) >= 7, "\(name) chrome text")
            for colour in 2...6 {
                let tile = warm.tile(colour)
                #expect(tile.ink.contrast(with: tile.fill) >= 4.5, "\(name) icon \(colour)")
            }
            for (role, colour) in [("secondary", warm.secondaryText), ("accent", warm.accent),
                                   ("warning", warm.warning), ("danger", warm.danger), ("success", warm.success)] {
                #expect(colour.contrast(with: warm.surface) >= 4.5, "\(name) \(role)")
            }
            #expect(warm.ghost.contrast(with: warm.background) >= 3, "\(name) ghost")
            #expect(warm.onAccent.contrast(with: warm.accent) >= 4.5, "\(name) button text")

            func closest(_ theme: AppTheme) -> Double {
                let six = theme.ansi[1...6].map(OKLab.init)
                var found = Double.infinity
                for (i, a) in six.enumerated() {
                    for b in six[(i + 1)...] {
                        let distance = sqrt(pow(a.l - b.l, 2) + pow(a.a - b.a, 2) + pow(a.b - b.b, 2))
                        found = min(found, distance)
                    }
                }
                return found
            }
            #expect(closest(warm) >= 0.8 * closest(theme), "\(name) colours \(closest(warm)) of \(closest(theme))")
        }
    }

    @Test func coloursSurviveOKLab() {
        let levels: [UInt8] = [0, 1, 8, 51, 102, 128, 153, 204, 247, 254, 255]
        for r in levels {
            for g in levels {
                for b in levels {
                    Self.close(OKLab(RGB(r, g, b)).rgb, RGB(r, g, b), "round trip")
                }
            }
        }
    }

    @Test func cachedAnswersAreTheSame() {
        var theme = Self.dusk
        let first = theme.warmed(by: 0.6)
        #expect(theme.warmed(by: 0.6) == first)
        #expect(theme.warmed(by: 0.601) == first, "the same step")
        #expect(first == Warming(theme, by: 0.6).result)
        // Another theme with the same id mustn't get this one's colours.
        theme.background = RGB(0, 0, 40)
        #expect(theme.warmed(by: 0.6) == Warming(theme, by: 0.6).result)
        #expect(theme.warmed(by: 0.6).background != first.background)
    }
}
