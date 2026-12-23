import Foundation

/// Sunrise and sunset, worked out from the time zone's own city and the date, so that the
/// app never has to ask where the user is.
public struct SunTimes: Equatable, Sendable {
    public var sunrise: Date
    public var sunset: Date

    public init(sunrise: Date, sunset: Date) {
        self.sunrise = sunrise
        self.sunset = sunset
    }

    /// Latitude and longitude in degrees, north and east positive, by time zone name.
    static let cities: [String: [Double]] = {
        guard let url = Bundle.module.url(forResource: "suntimes", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let cities = try? JSONDecoder().decode([String: [Double]].self, from: data)
        else { return [:] }
        return cities
    }()

    /// - Returns: the times for the day `date` falls on in `timeZone`, or nil for a zone
    ///   without a city, such as GMT, and on days when the sun doesn't rise or set.
    public static func on(_ date: Date, timeZone: TimeZone) -> SunTimes? {
        guard let city = cities[timeZone.identifier], city.count == 2 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return on(localNoon: ComfortSchedule.clock(12, 0, on: date, calendar), latitude: city[0], longitude: city[1])
    }

    /// The NOAA solar calculator's formulas.
    static func on(localNoon: Date, latitude: Double, longitude: Double) -> SunTimes? {
        let day = 86_400.0
        let midnight = (localNoon.timeIntervalSince1970 / day).rounded(.down) * day
        var noon = midnight + (720 - 4 * longitude - Sun(midnight + day / 2).equationOfTime) * 60
        // Far from Greenwich the UTC date isn't the local one, so take the nearest noon.
        while noon - localNoon.timeIntervalSince1970 > day / 2 { noon -= day }
        while localNoon.timeIntervalSince1970 - noon > day / 2 { noon += day }
        let noonDay = noon + Sun(noon).equationOfTime * 60 - (720 - 4 * longitude) * 60

        /// The moment the upper edge of the sun crosses the horizon, before or after noon.
        func crossing(_ side: Double) -> Date? {
            var time = noon
            // The sun moves a little during the day, so look again at the time just found.
            for _ in 0..<3 {
                let sun = Sun(time)
                let phi = latitude * .pi / 180
                let cosine = cos(90.833 * .pi / 180) / (cos(phi) * cos(sun.declination))
                    - tan(phi) * tan(sun.declination)
                guard (-1...1).contains(cosine) else { return nil }
                let minutes = 720 - 4 * longitude - sun.equationOfTime + side * 4 * acos(cosine) * 180 / .pi
                time = noonDay + minutes * 60
            }
            return Date(timeIntervalSince1970: time)
        }

        guard let sunrise = crossing(-1), let sunset = crossing(1) else { return nil }
        return SunTimes(sunrise: sunrise, sunset: sunset)
    }

    /// Where the sun is at one moment.
    private struct Sun {
        /// In radians.
        let declination: Double
        /// In minutes: how far a sundial is ahead of a clock.
        let equationOfTime: Double

        init(_ unixTime: Double) {
            let radians = Double.pi / 180
            let t = (unixTime / 86_400 + 2_440_587.5 - 2_451_545) / 36_525
            let longitude = (280.46646 + t * (36_000.76983 + t * 0.0003032)).truncatingRemainder(dividingBy: 360) * radians
            let anomaly = (357.52911 + t * (35_999.05029 - 0.0001537 * t)) * radians
            let eccentricity = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
            let centre = sin(anomaly) * (1.914602 - t * (0.004817 + 0.000014 * t))
                + sin(2 * anomaly) * (0.019993 - 0.000101 * t) + sin(3 * anomaly) * 0.000289
            let node = (125.04 - 1934.136 * t) * radians
            let apparent = longitude + (centre - 0.00569 - 0.00478 * sin(node)) * radians
            let meanTilt = 23 + (26 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60) / 60
            let tilt = (meanTilt + 0.00256 * cos(node)) * radians
            declination = asin(sin(tilt) * sin(apparent))
            let y = tan(tilt / 2) * tan(tilt / 2)
            var equation = y * sin(2 * longitude) - 2 * eccentricity * sin(anomaly)
            equation += 4 * eccentricity * y * sin(anomaly) * cos(2 * longitude)
            equation -= 0.5 * y * y * sin(4 * longitude) + 1.25 * eccentricity * eccentricity * sin(2 * anomaly)
            equationOfTime = 4 * equation / radians
        }
    }
}

/// How far the evening has come: 0 by day, 1 late at night.
public enum ComfortSchedule {
    /// The warmth rises over this long, from 30 minutes before sunset.
    static let rise: TimeInterval = 150 * 60
    /// And falls over this long, until an hour after sunrise.
    static let fall: TimeInterval = 90 * 60

    public static func amount(at date: Date, timeZone: TimeZone) -> Double {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let sun = SunTimes.on(date, timeZone: timeZone)
            ?? SunTimes(sunrise: clock(7, 0, on: date, calendar), sunset: clock(18, 30, on: date, calendar))
        // Kept to the clock, so that a far northern summer or winter still has an evening.
        let fallEnd = min(
            max(sun.sunrise.addingTimeInterval(60 * 60), clock(7, 0, on: date, calendar)), clock(9, 0, on: date, calendar))
        let riseStart = min(
            max(sun.sunset.addingTimeInterval(-30 * 60), clock(17, 0, on: date, calendar)),
            clock(20, 30, on: date, calendar))
        // Both slopes end well inside the day, so midnight is 1 on either side.
        if date < fallEnd {
            return 1 - smooth(date.timeIntervalSince(fallEnd) / fall + 1)
        }
        return smooth(date.timeIntervalSince(riseStart) / rise)
    }

    /// What to warm the theme by, from the settings and the time.
    public static func amount(
        settings: AppSettings, at date: Date, timeZone: TimeZone, increaseContrast: Bool
    ) -> Double {
        amount(
            settings: settings, evening: settings.comfort == .evening ? amount(at: date, timeZone: timeZone) : 0,
            increaseContrast: increaseContrast)
    }

    /// The same, for a caller that already knows how far the evening has come.
    public static func amount(settings: AppSettings, evening: Double, increaseContrast: Bool) -> Double {
        // Someone who asked for more contrast gets the theme as designed.
        guard !increaseContrast else { return 0 }
        let strength = min(1, max(0, settings.warmth))
        return switch settings.comfort {
        case .off: 0
        case .always: strength
        case .evening: strength * min(1, max(0, evening))
        }
    }

    /// Rounded to steps too small to see, so that the colours change seldom and quietly.
    public static func quantised(_ amount: Double) -> Double {
        Double(step(amount)) / Double(steps)
    }

    static let steps = 50

    static func step(_ amount: Double) -> Int {
        Int((min(1, max(0, amount)) * Double(steps)).rounded())
    }

    /// A time on the clock of the day `date` falls on.
    static func clock(_ hour: Int, _ minute: Int, on date: Date, _ calendar: Calendar) -> Date {
        var parts = calendar.dateComponents([.era, .year, .month, .day], from: date)
        parts.hour = hour
        parts.minute = minute
        return calendar.date(from: parts) ?? date
    }

    /// Smoothstep: starts and ends without a corner.
    private static func smooth(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }
}
