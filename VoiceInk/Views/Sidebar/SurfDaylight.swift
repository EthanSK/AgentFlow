import Foundation

/// Ethan's "cycles of the day" follow the Mac's time zone, independently of
/// Light/Dark Mode. The moon makes an artistic journey from dusk to dawn.
/// No location permission, network requests or saved location. — GPT-6.3 Astra
struct SurfDaylight: Equatable {
    let solarElevation: CGFloat
    let dayProgress: CGFloat
    let nightProgress: CGFloat
    // Radians from local solar noon. Use this for continuous lighting even
    // on polar days when there is no sunrise or sunset to blend through.
    let hourAngle: CGFloat
    // The number of this solar day and the instant itself. Clouds, birds and
    // boats keep their place on that clock when the window hides and returns.
    let day: Int
    let moment: Double
    var isMorning: Bool { hourAngle < 0 }

    /// Which evening and which dawn are nearest. Each changes over a quarter-turn
    /// from midnight, exactly when the other has the whole sky. Changing both at
    /// midnight would recolour a northern summer night in one step.
    var evening: Int { hourAngle < -.pi / 2 ? day - 1 : day }
    var dawn: Int { hourAngle >= .pi / 2 ? day + 1 : day }

    static var current: Self { at(Date(), in: .autoupdatingCurrent) }

    static func at(_ date: Date, in zone: TimeZone) -> Self {
        guard let place = SurfPlace.byTimeZone[zone.identifier] else {
            // A fixed UTC offset has no latitude. Use its local clock for an
            // even day/night cycle rather than guessing the user's hemisphere.
            let local = date.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: date))
            let fraction = local / 86400 - floor(local / 86400)
            return cycle(angle: (fraction - 0.5) * 2 * .pi, halfDay: .pi / 2,
                         elevation: -60 * cos(fraction * 2 * .pi), day: Int(floor(local / 86400)), date: date)
        }
        // NOAA solar position approximation, evaluated on the UTC timeline.
        // Civil clock changes (including DST) must not move the sun an hour.
        // https://gml.noaa.gov/grad/solcalc/solareqns.PDF
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let day = utc.ordinality(of: .day, in: .year, for: date) ?? 1
        let yearLength = utc.range(of: .day, in: .year, for: date)?.count ?? 365
        let midnight = utc.startOfDay(for: date)
        let fraction = date.timeIntervalSince(midnight) / 86400
        let g = 2 * Double.pi / Double(yearLength) * (Double(day - 1) + fraction - 0.5)
        let correction = 229.18 * (0.000075 + 0.001868 * cos(g) - 0.032077 * sin(g)
                                   - 0.014615 * cos(2*g) - 0.040849 * sin(2*g))
        let declination = 0.006918 - 0.399912 * cos(g) + 0.070257 * sin(g)
            - 0.006758 * cos(2*g) + 0.000907 * sin(2*g)
            - 0.002697 * cos(3*g) + 0.00148 * sin(3*g)
        let solarDay = fraction + place.longitude / 360 + correction / 1440
        let angle = (solarDay - floor(solarDay) - 0.5) * 2 * .pi
        let latitude = place.latitude * .pi / 180
        let offset = sin(latitude) * sin(declination)
        let scale = cos(latitude) * cos(declination)
        // The upper limb first meets the visible horizon at about −0.833°.
        // Clamping the hour angle handles midnight sun and polar night.
        let horizon = -0.833 * Double.pi / 180
        let halfDay = acos(min(1, max(-1, (sin(horizon) - offset) / max(scale, 1e-12))))
        let altitude = asin(min(1, max(-1, offset + scale * cos(angle))))
        // Count solar days, not calendar ones, so the number changes with `angle`.
        let number = Int((midnight.timeIntervalSince1970 / 86400).rounded()) + Int(floor(solarDay))
        return cycle(angle: angle, halfDay: halfDay, elevation: (altitude - horizon) * 180 / .pi,
                     day: number, date: date)
    }

    static func cycle(angle: Double, halfDay: Double, elevation: Double, day number: Int, date: Date) -> Self {
        let morning = angle < 0
        let day = 0.5 + angle / (2 * max(halfDay, 1e-9))
        let sinceMidnight = morning ? angle + .pi : angle - .pi
        let night = 0.5 + sinceMidnight / (2 * max(.pi - halfDay, 1e-9))
        return Self(solarElevation: elevation, dayProgress: min(1, max(0, day)),
                    nightProgress: min(1, max(0, night)), hourAngle: angle,
                    day: number, moment: date.timeIntervalSince1970)
    }
}

/// Use the representative city supplied by macOS for each named IANA zone.
/// zone.tab keeps individual cities that share modern clock rules but have
/// very different sunsets. Preserve those rows ahead of alias links.
struct SurfPlace {
    let latitude: Double
    let longitude: Double

    static let byTimeZone: [String: Self] = {
        let root = URL(fileURLWithPath: "/usr/share/zoneinfo", isDirectory: true)
        func lines(_ name: String) -> [Substring] {
            let text = try? String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)
            return text?.split(separator: "\n") ?? []
        }
        var places: [String: Self] = [:]
        for line in lines("zone.tab") where !line.hasPrefix("#") {
            let row = line.split(separator: "\t")
            guard row.count >= 3,
                  let split = row[1].dropFirst().firstIndex(where: { $0 == "+" || $0 == "-" }),
                  let lat = degrees(row[1][..<split], digits: 2),
                  let lon = degrees(row[1][split...], digits: 3),
                  abs(lat) <= 90, abs(lon) <= 180 else { continue }
            places[String(row[2])] = Self(latitude: lat, longitude: lon)
        }
        // For example Foundation can still return Asia/Calcutta for Kolkata.
        for line in lines("tzdata.zi") where line.hasPrefix("L ") {
            let link = line.split(separator: " ")
            guard link.count >= 3, places[String(link[2])] == nil else { continue }
            places[String(link[2])] = places[String(link[1])]
        }
        return places
    }()

    // Signed ISO 6709 coordinates in this table include minutes and optional seconds.
    private static func degrees(_ text: Substring, digits: Int) -> Double? {
        let magnitude = text.dropFirst()
        guard text.first == "+" || text.first == "-",
              magnitude.count == digits + 2 || magnitude.count == digits + 4,
              let whole = Int(magnitude.prefix(digits)),
              let minutes = Int(magnitude.dropFirst(digits).prefix(2)), minutes < 60,
              let seconds = magnitude.count == digits + 2 ? 0 : Int(magnitude.suffix(2)),
              seconds < 60 else { return nil }
        let value = Double(whole) + Double(minutes) / 60 + Double(seconds) / 3600
        return text.first == "-" ? -value : value
    }
}
