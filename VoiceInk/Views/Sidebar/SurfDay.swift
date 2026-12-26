import CoreGraphics
import Foundation
import QuartzCore

// Ethan’s “loads of different states … dynamically programmed instead of
// hardcoded … different every day”. A day is dealt from its own number, so the
// same evening looks the same every time the window opens, the next one is new,
// and nothing about either is ever stored. — Claude Opus 5.6

/// A small repeatable dice (SplitMix64). Swift's own generators are seeded
/// afresh at launch, which would change tonight's sky with every restart.
struct SurfChance {
    enum Subject: UInt64 { case evening = 0x5EA5, morning, cloud, flock, boat, meteor, wisps }

    private var state: UInt64

    init(_ subject: Subject, _ index: Int) {
        let mark = subject.rawValue &* 0xA24BAED4963EE407
        state = (UInt64(bitPattern: Int64(index)) &* 0xD1B54A32D192ED03) ^ mark
        _ = roll()
    }

    private mutating func roll() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    /// 0 up to, but never, 1.
    mutating func unit() -> CGFloat { CGFloat(roll() >> 11) / 9007199254740992 }

    mutating func within(_ range: ClosedRange<CGFloat>) -> CGFloat {
        range.lowerBound + (range.upperBound - range.lowerBound) * unit()
    }

    mutating func count(_ range: ClosedRange<Int>) -> Int {
        range.lowerBound + Int(roll() % UInt64(range.count))
    }

    mutating func happens(_ odds: CGFloat) -> Bool { unit() < odds }
}

/// Smooth, unrepeating noise from 0 to 1, for edges and slow changes that must
/// not look regular.
func surfDrift(_ x: CGFloat, _ channel: Int) -> CGFloat {
    let cell = floor(x)
    let u = x - cell
    let ease = u * u * (3 - 2 * u)
    let here = surfNoise(Int(cell), channel), next = surfNoise(Int(cell) + 1, channel)
    return here + (next - here) * ease
}

// MARK: Colour

/// The colour one particular evening or morning leans towards, at one height of
/// the sun. The hand-painted hours still set the brightness and the timing.
struct SurfMood {
    let tints: [SurfTone]   // glow overhead, middle sky, low sky, horizon
    let strength: CGFloat
    let rise: CGFloat       // how much further up the colour climbs

    private static func ring(_ palettes: [[UInt32]]) -> [[SurfTone]] {
        palettes.map { palette in palette.map { SurfTone($0) } }
    }

    /// Neighbours blend well, and the last leads back to the first. The first is
    /// the sunset Ethan already loved.
    private static let evenings = ring([
        [0x502278, 0xCB3378, 0xFF7041, 0xFFEF82],
        [0x5E1F5C, 0xCF2F55, 0xFF5B33, 0xFFC65E],
        [0x55407A, 0xC96A62, 0xFF9A3C, 0xFFE98C],
        [0x3D5A8C, 0xB98A9A, 0xF9B777, 0xFBF3B4],
        [0x5A4F90, 0xD67F8E, 0xFF9E80, 0xFFDDB0],
        [0x643A92, 0xDB5A9A, 0xFF8296, 0xFFD0B4],
        [0x4A2C94, 0xA943AE, 0xEE5F8C, 0xFFB58C]
    ])

    private static let mornings = ring([
        [0x6B7FBE, 0xB98FC0, 0xF7A3A6, 0xFFDDB0],
        [0x6E88B8, 0xD6A3A8, 0xFFAE82, 0xFFE7A4],
        [0x6FA3C4, 0xA9C0CE, 0xE8CFC0, 0xFFF2C8],
        [0x6A70C0, 0xA88AD2, 0xE69CC6, 0xFFD0C4],
        [0x6478B4, 0xCC88B0, 0xFF9488, 0xFFD79A]
    ])

    /// Every evening starts somewhere new on the ring and travels along it as the
    /// sun goes down, so gold can burn out through scarlet one night and fade
    /// through peach to rose the next. No strength at noon or deep night.
    static func evening(_ day: Int, at elevation: CGFloat) -> SurfMood {
        var dice = SurfChance(.evening, day)
        let turn: CGFloat = dice.happens(0.5) ? 1 : -1
        let journey = turn * dice.within(0.5...1.7)
        let rise = dice.within(-0.03...0.11)
        let strength = 0.8 * surfEase(elevation, 11, 1.5) * surfEase(elevation, -12, -5)
        return blend(evenings, start(day, of: evenings.count) + journey * surfEase(elevation, 8, -4.5),
                     strength: strength, rise: rise)
    }

    static func morning(_ day: Int, at elevation: CGFloat) -> SurfMood {
        var dice = SurfChance(.morning, day)
        let turn: CGFloat = dice.happens(0.5) ? 1 : -1
        let journey = turn * dice.within(0.4...1.2)
        let rise = dice.within(-0.03...0.07)
        let strength = 0.7 * surfEase(elevation, 11, 1.5) * surfEase(elevation, -12, -5)
        // Anchor the day's colour at sunrise. Otherwise neighbouring dawns
        // can converge just as the sun clears the horizon. Ease into that
        // colour through first light and out again as the sun climbs.
        let travel = 0.7 * surfEase(elevation, 0, 8) - 0.3 * surfEase(elevation, 0, -4.5)
        return blend(mornings, start(day, of: mornings.count) + journey * travel,
                     strength: strength, rise: rise)
    }

    /// Steps of the golden ratio never land in the same place, and always put two
    /// neighbouring days well apart.
    private static func start(_ day: Int, of count: Int) -> CGFloat {
        let turns = Double(day) * 0.6180339887498949
        return CGFloat(turns - floor(turns)) * CGFloat(count)
    }

    private static func blend(_ ring: [[SurfTone]], _ position: CGFloat, strength: CGFloat,
                              rise: CGFloat) -> SurfMood {
        let size = CGFloat(ring.count)
        let place = position - size * floor(position / size)
        let index = min(ring.count - 1, Int(place))
        let next = ring[(index + 1) % ring.count]
        let tints = zip(ring[index], next).map { $0.mixed($1, place - CGFloat(index)) }
        return SurfMood(tints: tints, strength: strength, rise: rise * strength)
    }
}

extension SurfTone {
    /// This tone in another's colour. It may brighten towards a brighter tint but
    /// never darkens, so black titles stay readable on a pale evening.
    func dyed(_ tint: SurfTone, _ amount: CGFloat, lift: CGFloat = 0.7) -> SurfTone {
        let goal = max(level, level + (tint.level - level) * lift)
        let own = tint.level
        if goal > own {
            let white = SurfTone(r: 1, g: 1, b: 1)
            return mixed(tint.mixed(white, (goal - own) / max(0.001, 1 - own)), amount)
        }
        let dim = goal / max(0.001, own)
        return mixed(SurfTone(r: tint.r * dim, g: tint.g * dim, b: tint.b * dim), amount)
    }

    /// For painting with a colour that was mixed rather than picked.
    var rgb: UInt32 {
        func byte(_ value: CGFloat) -> UInt32 { UInt32((min(1, max(0, value)) * 255).rounded()) }
        return byte(r) << 16 | byte(g) << 8 | byte(b)
    }
}

extension SurfHour {
    /// Sky, sea, land and foam take the day's colour together. The zenith hardly
    /// moves: the app's title sits on it.
    func touched(by mood: SurfMood) -> SurfHour {
        let w = mood.strength
        guard w > 0 else { return self }
        let high = mood.tints[0], middle = mood.tints[1], low = mood.tints[2], rim = mood.tints[3]
        func sky(_ stops: [SurfTone]) -> [SurfTone] {
            [stops[0], stops[1].dyed(high, 0.16 * w), stops[2].dyed(high, 0.78 * w),
             stops[3].dyed(middle, w), stops[4].dyed(low, w), stops[5].dyed(rim, 0.9 * w)]
        }
        let water: [SurfTone] = [
            sea[0].dyed(rim.mixed(low, 0.4), 0.8 * w), sea[1].dyed(low.mixed(middle, 0.5), 0.8 * w),
            sea[2].dyed(middle.mixed(high, 0.5), 0.6 * w), sea[3].dyed(high, 0.16 * w), sea[4]
        ]
        let hills: [SurfTone] = [land[0].dyed(middle.mixed(high, 0.5), 0.5 * w, lift: 0),
                                 land[1].dyed(high, 0.3 * w, lift: 0)]
        let lamps: [SurfTone] = [lamp[0].dyed(rim, 0.25 * w), lamp[1].dyed(low, 0.6 * w), lamp[2].dyed(rim, 0.4 * w)]
        let spray = SurfCast(tone: foam.tone.mixed(rim, 0.8 * w), amount: foam.amount + 0.08 * w)
        let haze = SurfCast(tone: mist.tone.mixed(low, 0.5 * w), amount: mist.amount)
        return SurfHour(elevation: elevation, dark: sky(dark), light: sky(light), sea: water, land: hills,
                        lamp: lamps, water: self.water, foam: spray, mist: haze, rise: mood.rise)
    }
}

// MARK: Comings and goings

/// Pairs the time of day with the clock Core Animation plays on. A cloud or a
/// boat is placed by the time, so changing page or hiding the window for an hour
/// finds it where it would have been, never back at the start of a loop.
struct SurfClock {
    private var moment: Double
    private var media: CFTimeInterval

    init(_ moment: Double) {
        self.moment = moment
        media = CACurrentMediaTime()
    }

    var now: Double { moment + CACurrentMediaTime() - media }

    func time(of moment: Double) -> CFTimeInterval { media + moment - self.moment }

    /// Take a new reading. True when it doesn't follow on from the last: the
    /// window was away, the Mac slept, or somebody changed the clock. The usual
    /// minute update is not a jump, so a still scene stays exactly as it was.
    mutating func read(_ moment: Double) -> Bool {
        let gap = moment - self.moment
        let jumped = gap < -5 || gap > 150 || abs(moment - now) > 90
        self = SurfClock(moment)
        return jumped
    }
}

/// Things that pass through now and then: a flock, a boat, a shooting star.
/// Each slot of the clock holds at most one, over before the slot ends. The
/// scene can then prepare this slot and the next from its existing one-minute
/// update, without a timer and without ever replacing something still in view.
struct SurfVisits {
    struct Visit {
        let index: Int
        let start: Double
        let stay: Double
        /// Continues the visit's own throw, so its details are repeatable too.
        var dice: SurfChance

        var end: Double { start + stay }
    }

    let subject: SurfChance.Subject
    let period: Double
    let wait: ClosedRange<CGFloat>
    let stay: ClosedRange<CGFloat>
    let odds: CGFloat

    /// Gulls about half the time.
    static let flocks = SurfVisits(subject: .flock, period: 104, wait: 0...30, stay: 46...70, odds: 1)
    /// “maybe a boat can appear every now and again in the background”. About one
    /// look in five finds one out, so it stays a small surprise.
    static let boats = SurfVisits(subject: .boat, period: 1380, wait: 20...900, stay: 290...450, odds: 0.7)
    static let meteors = SurfVisits(subject: .meteor, period: 88, wait: 3...80, stay: 0.8...1.4, odds: 0.75)

    func slot(at moment: Double) -> Int { Int((moment / period).rounded(.down)) }

    func visit(_ index: Int) -> Visit? {
        var dice = SurfChance(subject, index)
        guard dice.happens(odds) else { return nil }
        let start = Double(index) * period + Double(dice.within(wait))
        let length = Double(dice.within(stay))
        return Visit(index: index, start: start, stay: length, dice: dice)
    }
}
