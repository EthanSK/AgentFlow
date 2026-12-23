import AppKit
import QuartzCore

// Ethan’s “match the time of day … moonlight throughout the night, like cycles
// of the day … like video games”. The sun’s height picks the hour; every colour
// in the scene, from zenith to foam, is mixed from that one hour. — Claude Opus 5.6

/// Pigment as numbers, so two hours can be mixed before they become a CGColor.
struct SurfTone {
    let r: CGFloat
    let g: CGFloat
    let b: CGFloat

    func mixed(_ other: SurfTone, _ t: CGFloat) -> SurfTone {
        SurfTone(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }

    func under(_ cast: SurfCast) -> SurfTone { mixed(cast.tone, cast.amount) }

    func ink(_ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}

extension SurfTone {
    init(_ rgb: UInt32) {
        self.init(r: CGFloat(rgb >> 16) / 255, g: CGFloat((rgb >> 8) & 255) / 255, b: CGFloat(rgb & 255) / 255)
    }
}

/// Coloured light falling on something: its hue and how much of it there is.
struct SurfCast {
    let tone: SurfTone
    let amount: CGFloat

    func mixed(_ other: SurfCast, _ t: CGFloat) -> SurfCast {
        SurfCast(tone: tone.mixed(other.tone, t), amount: amount + (other.amount - amount) * t)
    }
}

/// Smooth ramp from 0 at `from` to 1 at `to`. The bounds may run downhill.
func surfEase(_ value: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat {
    let t = min(1, max(0, (value - from) / (to - from)))
    return t * t * (3 - 2 * t)
}

/// One keyframe of the day. `dark` and `light` are the two macOS appearances of
/// the *same* hour: noon stays blue in Dark Mode, night stays night in Light Mode.
struct SurfHour {
    enum Role { case water, foam, neon, kit, key }

    let elevation: CGFloat
    let dark: [SurfTone]   // six stops, zenith to horizon
    let light: [SurfTone]
    let sea: [SurfTone]    // five stops, horizon to shore
    let land: [SurfTone]   // distant ridge, near hill
    let lamp: [SurfTone]   // light on edges, the sun's halo, the sun's core
    let water: SurfCast
    let foam: SurfCast
    let mist: SurfCast

    var key: SurfTone { lamp[0] }
    var halo: SurfTone { lamp[1] }
    var core: SurfTone { lamp[2] }

    func cast(_ role: Role) -> SurfCast {
        switch role {
        case .water: water
        case .foam: foam
        // Water stirred by the board keeps a phosphorescent glow after dark.
        case .neon: SurfCast(tone: water.tone, amount: water.amount * 0.3)
        // The surfer must stay easy to find. Dim her board far less than the sea.
        case .kit: SurfCast(tone: water.tone, amount: water.amount * 0.26)
        case .key: SurfCast(tone: key, amount: 1)
        }
    }

    func mixed(_ other: SurfHour, _ t: CGFloat) -> SurfHour {
        func blend(_ a: [SurfTone], _ b: [SurfTone]) -> [SurfTone] { zip(a, b).map { $0.mixed($1, t) } }
        return SurfHour(elevation: elevation + (other.elevation - elevation) * t,
                        dark: blend(dark, other.dark), light: blend(light, other.light),
                        sea: blend(sea, other.sea), land: blend(land, other.land), lamp: blend(lamp, other.lamp),
                        water: water.mixed(other.water, t), foam: foam.mixed(other.foam, t),
                        mist: mist.mixed(other.mist, t))
    }

    static func at(_ daylight: SurfDaylight) -> SurfHour {
        let elevation = daylight.solarElevation
        return sample(evenings, elevation).mixed(sample(mornings, elevation), morning(daylight))
    }

    /// 1 around dawn, 0 around dusk. Ease between them through noon and midnight:
    /// a northern noon or summer midnight sits between two keyframes, so switching
    /// on `isMorning` there would visibly change the colours in one step.
    static func morning(_ daylight: SurfDaylight) -> CGFloat {
        surfEase(-sin(daylight.hourAngle), -0.44, 0.44)
    }

    private static func sample(_ hours: [SurfHour], _ elevation: CGFloat) -> SurfHour {
        guard let next = hours.firstIndex(where: { $0.elevation > elevation }) else { return hours[hours.count - 1] }
        guard next > 0 else { return hours[0] }
        let a = hours[next - 1], b = hours[next]
        return a.mixed(b, (elevation - a.elevation) / (b.elevation - a.elevation))
    }
}

extension SurfHour {
    private init(_ elevation: CGFloat, dark: [UInt32], light: [UInt32], sea: [UInt32], land: [UInt32],
                 lamp: [UInt32], water: (UInt32, CGFloat), foam: (UInt32, CGFloat), mist: (UInt32, CGFloat)) {
        func tones(_ stops: [UInt32]) -> [SurfTone] { stops.map { SurfTone($0) } }
        func cast(_ light: (UInt32, CGFloat)) -> SurfCast { SurfCast(tone: SurfTone(light.0), amount: light.1) }
        self.init(elevation: elevation, dark: tones(dark), light: tones(light), sea: tones(sea), land: tones(land),
                  lamp: tones(lamp), water: cast(water), foam: cast(foam), mist: cast(mist))
    }

    static let evenings = [midnight, blueHour, afterglow, sunset, golden, daytime, noon]
    static let mornings = [midnight, firstLight, dawn, sunrise, dew, daytime, noon]

    private static let midnight = SurfHour(
        -14,
        dark: [0x030716, 0x071330, 0x0C2049, 0x15325F, 0x204873, 0x326585],
        light: [0x121F52, 0x20387C, 0x38549F, 0x5A74B9, 0x7F97CF, 0xA9BDE2],
        sea: [0x4F7BA3, 0x2C527F, 0x1B3A6C, 0x10264F, 0x0A1B3E],
        land: [0x0E1F47, 0x060F2A], lamp: [0xDDEBFF, 0xA8527E, 0xD98A8A],
        water: (0x0A1A4C, 0.54), foam: (0x86A9DE, 0.46), mist: (0x5E86B8, 0.20))

    // MARK: Dusk

    private static let blueHour = SurfHour(
        -7,
        dark: [0x060C26, 0x0E1F4E, 0x232F70, 0x4B3C84, 0x854E88, 0xC06C80],
        light: [0x2C4286, 0x5166AE, 0x8782C4, 0xBC96CA, 0xE9ABBE, 0xFFCAB0],
        sea: [0xB87C93, 0x7E5F90, 0x4A4580, 0x243869, 0x12305C],
        land: [0x3B2A60, 0x1C1B45], lamp: [0xE6D3F2, 0xB8567C, 0xE59A8C],
        water: (0x251F5C, 0.34), foam: (0xA79BD6, 0.28), mist: (0xB98AB0, 0.18))

    private static let afterglow = SurfHour(
        -2.5,
        dark: [0x06102F, 0x14295C, 0x432874, 0xA4367F, 0xEA5E62, 0xFFB066],
        light: [0x7DAEDA, 0xADC8EA, 0xE2C4E3, 0xFFA5BA, 0xFF8A78, 0xFFD28C],
        sea: [0xF7A177, 0xC96C80, 0x7F4A8C, 0x2E4079, 0x0D4470],
        land: [0x6B2A62, 0x2F2355], lamp: [0xFFD9B4, 0xFF6F58, 0xFFBB80],
        water: (0x5B2867, 0.16), foam: (0xFFB7B4, 0.16), mist: (0xFF9A7A, 0.16))

    /// Agent Flow’s signature sunset. Its casts are zero on purpose: the painted
    /// waves were mixed for this light and show here exactly as they were drawn.
    private static let sunset = SurfHour(
        1.5,
        dark: [0x040E29, 0x112F5F, 0x502278, 0xCB3378, 0xFF7041, 0xFFEF82],
        light: [0xB0E8F5, 0xD9F6FB, 0xFFE6E6, 0xFFB6BC, 0xFF825F, 0xFFFFAD],
        sea: [0xFFC376, 0xFA8774, 0xA8579A, 0x324C84, 0x095783],
        land: [0x902F64, 0x412962], lamp: [0xFFFFAC, 0xFF934E, 0xFFE694],
        water: (0x5B2867, 0), foam: (0xFFD9A8, 0), mist: (0xFFD08A, 0.08))

    private static let golden = SurfHour(
        6.5,
        dark: [0x0C2C60, 0x285A94, 0x7277AE, 0xD7909C, 0xFFB06F, 0xFFECA2],
        light: [0x9CDCF4, 0xC4EAF8, 0xEEEFEB, 0xFFDFBE, 0xFFC384, 0xFFF4B4],
        sea: [0xFFDFA0, 0xE9AE94, 0x8E86AE, 0x35699C, 0x0A6A95],
        land: [0x8C5A78, 0x4A4568], lamp: [0xFFF6C2, 0xFFC277, 0xFFF3C0],
        water: (0x2F7FA8, 0.05), foam: (0xFFEFC8, 0.05), mist: (0xFFE2AE, 0.14))

    // MARK: Day

    private static let daytime = SurfHour(
        14,
        dark: [0x0B4B98, 0x1F75C4, 0x4CA1DE, 0x88C8EB, 0xBCE4F0, 0xEAF6E6],
        light: [0x5DBCF0, 0x8DD3F6, 0xB4E5FA, 0xD4F1FB, 0xEAF9F7, 0xFFFBE4],
        sea: [0xCDEFF0, 0x7CD0E0, 0x2FA5CB, 0x1479B4, 0x0B5C9C],
        land: [0x3F86A8, 0x1E6C6A], lamp: [0xFFFFE8, 0xFFF3C8, 0xFFFDEB],
        water: (0x1AA6CF, 0.16), foam: (0xFFFFFF, 0.10), mist: (0xFFFFFF, 0.26))

    private static let noon = SurfHour(
        40,
        dark: [0x0950A8, 0x1B7FD4, 0x43ABEA, 0x80CFF4, 0xB3E7F8, 0xDDF7F4],
        light: [0x4AB0EE, 0x7ACAF5, 0xA4DFFA, 0xC8EEFC, 0xE1F8FA, 0xF6FDF2],
        sea: [0xC4F3F2, 0x66D3E2, 0x1FA9D2, 0x0F7CBD, 0x0A5FA6],
        land: [0x3D93B5, 0x1B7A6C], lamp: [0xFFFFFA, 0xFFFBE2, 0xFFFFFF],
        water: (0x19B4DA, 0.22), foam: (0xFFFFFF, 0.20), mist: (0xFFFFFF, 0.20))

    // MARK: Dawn — clearer, cooler air than the evening: rose, peach and lavender

    private static let firstLight = SurfHour(
        -7,
        dark: [0x050E28, 0x0C2450, 0x1C3F75, 0x3F5C93, 0x7A7BA6, 0xB79AAC],
        light: [0x33508F, 0x5E7DB8, 0x93A5D6, 0xC3B7DF, 0xEBC5D6, 0xFFDCCB],
        sea: [0xB5A3B8, 0x7C86AE, 0x46669A, 0x234A7C, 0x123A66],
        land: [0x32407A, 0x1D2A58], lamp: [0xE2E4FA, 0xC98AA4, 0xF0B9A8],
        water: (0x1B2E66, 0.34), foam: (0xA9B4DE, 0.28), mist: (0xB9B6DA, 0.30))

    private static let dawn = SurfHour(
        -2.5,
        dark: [0x0B1F47, 0x1F4479, 0x4D6BA3, 0x9A82B4, 0xE59BA8, 0xFFC9A0],
        light: [0x86B9E4, 0xB0D2F2, 0xD3D5F2, 0xF5C6DE, 0xFFBFB9, 0xFFE0B5],
        sea: [0xFFCBAE, 0xD29FB0, 0x7F86B4, 0x34649A, 0x12517F],
        land: [0x6F5A90, 0x3B4274], lamp: [0xFFE6D6, 0xFFA38C, 0xFFD6AE],
        water: (0x5A5A96, 0.18), foam: (0xFFCFCB, 0.16), mist: (0xFFD7D2, 0.42))

    private static let sunrise = SurfHour(
        1.5,
        dark: [0x10305F, 0x2A5F98, 0x6B8DC0, 0xC79CBF, 0xFFA995, 0xFFE3A6],
        light: [0x9BD8F2, 0xC4EBF7, 0xE3E6F7, 0xFFCFDD, 0xFFB69E, 0xFFF1BE],
        sea: [0xFFDDA8, 0xF5B0A0, 0x9A93BE, 0x3B70A8, 0x0E6190],
        land: [0x9A6A92, 0x4B4A7C], lamp: [0xFFF1CC, 0xFFB080, 0xFFEBB2],
        water: (0x7A74B0, 0.10), foam: (0xFFE0CF, 0.12), mist: (0xFFE3C8, 0.38))

    private static let dew = SurfHour(
        6.5,
        dark: [0x0F3F80, 0x2B6DB3, 0x6FA0D2, 0xB9BFD8, 0xFFD0B0, 0xFFF0C4],
        light: [0x86D2F3, 0xB2E4F8, 0xDCF0F5, 0xFFE6DA, 0xFFD9B2, 0xFFF7D6],
        sea: [0xFFF0C8, 0xBFD6D4, 0x6BB3CF, 0x2480B4, 0x0B6299],
        land: [0x5E86A8, 0x2F6478], lamp: [0xFFFAE0, 0xFFE0AA, 0xFFF9DC],
        water: (0x3C97C0, 0.12), foam: (0xFFFFFF, 0.08), mist: (0xFFF3E4, 0.32))
}

/// Everything behind the breaking waves, plus the light they carry. The art is
/// painted once. The hour only moves layers and changes their colour or opacity.
@MainActor
final class SurfSky {
    let backdrop = CALayer()
    /// Sun and moonlight lying on the big waves. AstraSurf hangs this in the
    /// swell so it rises and falls with the water beneath it.
    let glade = CALayer()
    /// Clouds, rain, snow and fog. Its far layers belong to this backdrop, and
    /// AstraSurf places the near ones around the waves and the surfer.
    let weather = SurfAtmosphere()

    private static let horizon: CGFloat = 578
    private static let sunRadius: CGFloat = 59
    private static let moonRadius: CGFloat = 38

    private var light: SurfDaylight
    private var top: CGFloat = 0

    private let sky = CAGradientLayer()
    private let afterglow = CAGradientLayer()
    private let duskGlow = CALayer()
    private let starlight = CALayer()
    private let meteorSky = CALayer()
    private let meteor = CAShapeLayer()
    private var stars: [CAShapeLayer] = []

    private let sun = CALayer()
    private let shine = CALayer()
    private let bloom = CAGradientLayer()
    private let halo = CAGradientLayer()
    private let glare = CAGradientLayer()
    private let corona = CAShapeLayer()
    private let aureole = CAShapeLayer()
    private let disk = CAShapeLayer()

    private let moon = CALayer()
    private let moonshine = CALayer()
    private let amber = CAShapeLayer()

    private let nightClouds = CALayer()
    private let duskClouds = CALayer()
    private let dawnClouds = CALayer()
    private let dayClouds = CALayer()
    private let wisps = CALayer()
    private let headerMist = CAGradientLayer()

    private let ridge = CAShapeLayer()
    private let hill = CAShapeLayer()
    private let ridgeEdge = CAShapeLayer()
    private let hillEdge = CAShapeLayer()
    private let tower = CAShapeLayer()
    private let shoreLights = CALayer()
    private let beacon = CAGradientLayer()
    private let haze = CAGradientLayer()

    private let sea = CAGradientLayer()
    private let ripples = CAShapeLayer()
    private let furrows = CAShapeLayer()
    private let sunGlint = CALayer()
    private let moonGlint = CALayer()
    private let sunGlade = CALayer()
    private let moonGlade = CALayer()
    private var glints: [CAShapeLayer] = []
    private let gulls = CAShapeLayer()

    init(light: SurfDaylight) {
        self.light = light
        drawHeavens()
        drawSun()
        drawMoon()
        drawClouds()
        drawCoast()
        drawSea()
        drawGulls()
    }

    // MARK: Following the hour

    /// `top` is where the window begins in the art: positive when a wide window
    /// crops the sky, negative when a tall one reveals more. The sun and moon
    /// scale their arcs to it, so neither passes out of view at its highest.
    func fit(top: CGFloat) {
        self.top = top
        let zenith = min(0, top)
        sky.frame = CGRect(x: 0, y: zenith, width: 950, height: 580 - zenith)
        afterglow.frame = sky.frame
        // The field already covers 620 points of extra sky. Lift it for more.
        starlight.position.y = min(0, top + 620)
        meteorSky.position.y = top - starlight.position.y
        headerMist.frame = CGRect(x: -490, y: top - 360, width: 980, height: 720)
        weather.fit(top: top)
        place()
    }

    private var moonHeight: CGFloat { pow(max(0, sin(.pi * light.nightProgress)), 0.75) }

    /// Both arcs rise from the headland and set over the open sea, in the gap
    /// between the hills and the breaking lip. That keeps the signature sunset
    /// where it always was, and lets the moon rise opposite it at dusk.
    private func place() {
        let apex = top + max(84, (Self.horizon - top) * 0.2)
        let elevation = light.solarElevation
        // Elevation zero is the moment the last edge of the disc disappears.
        // Low sun moves quickly here; a winter noon still sits below a summer one.
        let sunrise = Self.horizon + Self.sunRadius + 4
        let climb = 1 - exp(-max(0, elevation) / 14)
        let size = 1 - 0.42 * surfEase(elevation, 3, 30)
        // In a polar summer the sun is still visible as the solar day
        // wraps. Carry it back across the horizon instead of teleporting.
        let wrap = surfEase(abs(light.hourAngle), .pi * 0.86, .pi)
        let across = pow(light.dayProgress, 1.9)
        let travel = across + (0.5 - across) * wrap
        sun.position = CGPoint(x: 655 - 219 * travel, y: sunrise - climb * (sunrise - apex))
        sun.transform = CATransform3DMakeScale(size, size, 1)

        let height = moonHeight
        let moonrise = Self.horizon + Self.moonRadius * 1.2 + 4
        let swell = 1.2 - 0.2 * height
        moon.position = CGPoint(x: 742 - 318 * pow(light.nightProgress, 1.25),
                                y: moonrise - height * (moonrise - apex - 12))
        moon.transform = CATransform3DMakeScale(swell, swell, 1)

        // A high sun scatters across the water. A low one leaves a narrow road.
        let spread = 1 + surfEase(elevation, 8, 40)
        for layer in [sunGlint, sunGlade] {
            layer.position.x = sun.position.x
            layer.transform = CATransform3DMakeScale(spread, 1, 1)
        }
        for layer in [moonGlint, moonGlade] { layer.position.x = moon.position.x }
    }

    /// Runs inside the caller's transaction, which decides whether it animates.
    /// `hour` already carries the weather's colour. `air` only decides how much
    /// light gets through, and without a forecast every factor from it is 1.
    func relight(_ daylight: SurfDaylight, hour: SurfHour, dark: Bool, air: SurfAir) {
        light = daylight
        place()
        let elevation = daylight.solarElevation
        let night = surfEase(elevation, -2, -11)
        let day = surfEase(elevation, 3, 14)
        let high = surfEase(elevation, 8, 40)
        let low = surfEase(elevation, 14, 5) * surfEase(elevation, -11, -3)
        let morning = SurfHour.morning(daylight)

        let tones = dark ? hour.dark : hour.light
        sky.colors = tones.map { $0.ink() }
        // The breathing layer carries the horizon's colour one stop higher.
        afterglow.colors = tones.indices.map { tones[$0].mixed(tones[min($0 + 1, 5)], 0.45).ink() }
        let clearing: CGFloat = 1 - 0.86 * air.closed
        let dusk: CGFloat = surfEase(elevation, 9, 2) * (1 - 0.65 * night)
        duskGlow.opacity = Float(dusk * clearing)
        starlight.opacity = Float(surfEase(elevation, 4, -9) * air.starlight)

        sun.opacity = Float(surfEase(elevation, -8, -0.5) * air.sunlight)
        shed(bloom, hour.halo, 0.19 + 0.13 * high)
        shed(halo, hour.halo, 0.78 - 0.24 * high)
        shed(glare, hour.core, 0.72)
        corona.fillColor = hour.core.mixed(SurfTone(0xFFF6C0), 0.4).ink(0.15)
        aureole.fillColor = hour.core.ink(0.34)
        disk.fillColor = hour.core.mixed(SurfTone(0xFFFFE4), 0.72).ink()

        // An amber moon turns silver as it climbs out of the thick air.
        let moonlit = surfEase(elevation, 1, -7)
        let height = moonHeight
        let lowMoon = pow(1 - height, 2)
        moon.opacity = Float(moonlit * air.sunlight)
        amber.opacity = Float(0.58 * lowMoon)

        // The hour's own clouds thin out on a clear day and give way to the deck.
        let lowClouds: CGFloat = low * air.fair
        let fine: CGFloat = max(low, 0.34 * day, 0.08)
        let thinning: CGFloat = 1 - 0.7 * air.closed
        nightClouds.opacity = Float(0.6 * night * air.fair)
        duskClouds.opacity = Float(lowClouds * (1 - morning) * (dark ? 0.8 : 0.62))
        dawnClouds.opacity = Float(lowClouds * morning * (dark ? 0.76 : 0.66))
        dayClouds.opacity = Float(day * air.fair * (dark ? 0.84 : 0.96))
        wisps.opacity = Float(fine * thinning)

        // The app title and Back/Forward sit directly on this corner of the sky
        // and take their ink from the macOS appearance, not the hour. Put a low
        // cloud there only when the two disagree. Sunset keeps a clear corner.
        let hourly: CGFloat = dark ? 0.52 * surfEase(elevation, 4, 14) : 0.9 * surfEase(elevation, -1.5, -6)
        // Weather can disagree too: pale fog behind white text, or a noon storm
        // behind black. Judge it by the sky that is really there.
        let behind = tones[1].level
        let cloudy: CGFloat = dark ? 0.66 * surfEase(behind, 0.26, 0.52) : 0.9 * surfEase(behind, 0.7, 0.44)
        let veil: CGFloat = max(hourly, cloudy * air.closed)
        let grey = air.tint(dark ? 0.15 : 0.92)
        let vapour = SurfTone(dark ? 0x0B2756 : 0xE2E9FA).mixed(grey, 0.7 * air.closed)
        headerMist.colors = [vapour.ink(veil), vapour.ink(veil * 0.87), vapour.ink(veil * 0.24), vapour.ink(0)]

        // Mix the land from the sky behind it instead of using translucent fills.
        // It keeps the aerial depth, but the sun and moon rise from behind it.
        let far = tones[4].mixed(hour.land[0], 0.45 + 0.2 * night)
        let near = far.mixed(hour.land[1], 0.73 + 0.13 * night)
        ridge.fillColor = far.ink()
        hill.fillColor = near.ink()
        // No sun, no lit edge, except where snow has settled along the top.
        let rim: CGFloat = 1 - 0.7 * air.closed * (1 - air.snow)
        ridgeEdge.strokeColor = hour.key.ink(0.34 * rim)
        hillEdge.strokeColor = hour.key.ink(0.42 * rim)
        tower.fillColor = near.mixed(SurfTone(0xFFF8EC), 0.16 + 0.6 * surfEase(elevation, -4, 8)).ink()
        // The lighthouse is lit at night, and by day whenever ships would need it.
        let falling: CGFloat = 0.6 * max(air.rain, air.snow)
        let lamps: CGFloat = max(0.95 * air.fog, 0.9 * air.storm, falling)
        shoreLights.opacity = Float(max(surfEase(elevation, 0.5, -5), lamps))
        haze.colors = [hour.mist.tone.ink(0), hour.mist.tone.ink(hour.mist.amount),
                       hour.mist.tone.ink(hour.mist.amount * 0.5)]

        sea.colors = hour.sea.map { $0.ink() }
        let sparkle: CGFloat = 0.32 * (1 - 0.5 * air.closed)
        ripples.fillColor = hour.key.mixed(hour.core, 0.5 * (1 - night)).ink(sparkle)
        furrows.fillColor = hour.sea[3].mixed(SurfTone(0x1B1A45), 0.5).ink(0.32)

        let gold = hour.core.mixed(SurfTone(0xFFFFE0), 0.72).ink(0.95)
        let silver = SurfTone(0xE4F0FF).mixed(SurfTone(0xFFC98C), 0.7 * lowMoon).ink(0.95)
        for (index, layer) in glints.enumerated() { layer.fillColor = index % 4 < 2 ? gold : silver }
        // The path fades as its light leaves the water, never at a hard edge.
        // Fog still shows a pale disc, but scatters its reflection.
        let road: CGFloat = air.sunlight * (1 - 0.7 * air.fog)
        let risen: CGFloat = moonlit * surfEase(height, 0.03, 0.24) * road
        let gilded: CGFloat = surfEase(elevation, -4, 1.2) * (1 - 0.3 * high)
        sunGlint.opacity = Float(gilded * road)
        sunGlade.opacity = Float(0.32 * surfEase(elevation, -2, 2) * road)
        moonGlint.opacity = Float(risen)
        moonGlade.opacity = Float(0.74 * risen)

        // The gulls roost once the light has gone, and sit out bad weather.
        gulls.fillColor = hour.land[1].mixed(SurfTone(0x120F3C), 0.42).ink(0.86)
        gulls.opacity = Float(surfEase(elevation, -7, -2) * (1 - air.roost))

        weather.relight(air, hour: hour, sky: tones, night: night)
    }

    // MARK: Motion

    /// Each loop animates a child or a property that `relight` leaves alone.
    /// Changing the hour therefore never restarts or fights one. AstraSurf
    /// clears the whole tree when the window hides or motion is reduced.
    func start() {
        afterglow.surfLoop("breathe", "opacity", [0, 0.72, 0], 17)
        shine.surfLoop("shine", "opacity", [1, 0.87, 0.97, 0.84, 1], 9.4)
        moonshine.surfLoop("moonbeam", "opacity", [1, 0.7, 0.93, 0.64, 1], 11.6)
        for (index, layer) in stars.enumerated() {
            layer.surfLoop("twinkle", "opacity", [1, 0.58, 0.94, 0.42, 1], 4.3 + 2.7 * Double(index))
        }
        // Interleaved halves trade brightness, so light runs along the water
        // instead of the whole reflection blinking at once.
        for (index, layer) in glints.enumerated() {
            let beat: [CGFloat] = index.isMultiple(of: 2) ? [1, 0.34, 0.92, 0.46, 1] : [0.44, 1, 0.38, 0.9, 0.44]
            layer.surfLoop("shimmer", "opacity", beat, 3.9 + 0.43 * Double(index))
        }
        for (layer, reach, period): (CALayer, CGFloat, Double) in [
            (nightClouds, 46, 118), (duskClouds, 28, 142), (dawnClouds, -26, 134), (dayClouds, 42, 164), (wisps, 15, 73)
        ] {
            layer.surfWander("drift", [(0, 0), (reach, -3), (reach * 0.2, -5), (-reach, 2), (0, 0)], period)
        }
        gulls.surfWander("soar", [(0, 0), (36, -13), (54, 2), (-13, 10), (-32, 5), (0, 0)], 27)
        beacon.surfLoop("beacon", "opacity", [0.2, 1, 0.26, 0.14, 0.2], 6.2)

        // One brief shooting star, well after the window opens and then rarely.
        let fall = CAKeyframeAnimation(keyPath: "position")
        let origin = CGPoint(x: 838, y: 74), end = CGPoint(x: 590, y: 162)
        fall.values = [origin, origin, end, end].map { NSValue(point: $0) }
        fall.keyTimes = [0, 0.38, 0.41, 1]
        let flash = CAKeyframeAnimation(keyPath: "opacity")
        flash.values = [0, 0, 0.9, 0, 0]
        flash.keyTimes = [0, 0.38, 0.39, 0.41, 1]
        let pass = CAAnimationGroup()
        pass.animations = [fall, flash]
        pass.duration = 31
        pass.repeatCount = .infinity
        meteor.add(pass, forKey: "meteor")
        weather.begin()
    }

    // MARK: Painting

    /// Names are stable so rendering checks can find a layer without its index.
    private func add(_ layer: CALayer, _ name: String, to parent: CALayer) {
        layer.name = "surf." + name
        parent.addSublayer(layer)
    }

    private func spread(_ layer: CAGradientLayer, radius: CGFloat) {
        layer.type = .radial
        layer.startPoint = CGPoint(x: 0.5, y: 0.5)
        layer.endPoint = CGPoint(x: 1, y: 1)
        layer.locations = [0, 0.5, 1]
        layer.frame = CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius)
    }

    private func shed(_ layer: CAGradientLayer, _ tone: SurfTone, _ alpha: CGFloat) {
        layer.colors = [tone.ink(alpha), tone.ink(alpha * 0.46), tone.ink(0)]
    }

    private func circle(_ layer: CAShapeLayer, radius: CGFloat) {
        layer.path = CGPath(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius),
                            transform: nil)
    }

    private func drawHeavens() {
        sky.locations = [0, 0.37, 0.70, 0.82, 0.92, 1]
        afterglow.locations = sky.locations
        afterglow.opacity = 0
        add(sky, "sky", to: backdrop)
        add(afterglow, "afterglow", to: backdrop)
        SurfPaint.render(duskGlow, in: CGRect(x: 0, y: -310, width: 950, height: 790), scale: 0.5) { p in
            p.glow(742, 88, radius: 390, tint: 0xED65B8, opacity: 0.19)
            p.glow(70, 104, radius: 295, tint: 0x4DFFF1, opacity: 0.13)
        }
        add(duskGlow, "duskglow", to: backdrop)

        add(starlight, "stars", to: backdrop)
        let galaxy = CALayer()
        SurfPaint.render(galaxy, in: CGRect(x: 0, y: -160, width: 950, height: 660), scale: 0.5) { p in
            for i in 0..<34 {
                let t = CGFloat(i) / 33
                let x = 985 - 700 * t + 74 * (surfNoise(i, 61) - 0.5)
                let y = -40 + 440 * t + 66 * (surfNoise(i, 62) - 0.5)
                let tint: UInt32 = [0x8FA8FF, 0xC79BE8, 0x7FD0E8][i % 3]
                // Taper both ends so the painted plane never shows an edge.
                p.glow(x, y, radius: 58 + 62 * surfNoise(i, 63), tint: tint, opacity: 0.075 * sin(.pi * t))
            }
        }
        add(galaxy, "galaxy", to: starlight)
        for (tier, count, size, alpha): (Int, Int, CGFloat, CGFloat) in [
            (0, 270, 0.62, 0.56), (1, 170, 0.88, 0.78), (2, 46, 1.25, 0.96)
        ] {
            let field = CGMutablePath()
            for i in 0..<count {
                let seed = i + tier * 400
                let x = surfNoise(seed, 64) * 1000 - 25
                let y = surfNoise(seed, 65) * 1075 - 620
                let r = size * (0.5 + 0.7 * surfNoise(seed, 66))
                field.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
                if tier == 2 && i.isMultiple(of: 6) { field.addSparkle(x, y, 5.4) }
            }
            let layer = CAShapeLayer()
            layer.path = field
            layer.fillColor = surfPigment(tier == 1 ? 0xFFF1DE : 0xE9FCFF, alpha)
            starlight.addSublayer(layer)
            stars.append(layer)
        }
        let streak = CGMutablePath()
        streak.move(to: CGPoint(x: 0, y: -1.2))
        streak.addLine(to: CGPoint(x: 112, y: -39.7))
        streak.addLine(to: CGPoint(x: 0.6, y: 1.2))
        streak.addQuadCurve(to: CGPoint(x: 0, y: -1.2), control: CGPoint(x: -2.4, y: 0.8))
        streak.closeSubpath()
        meteor.path = streak
        meteor.fillColor = surfPigment(0xF4FBFF)
        meteor.opacity = 0
        meteorSky.addSublayer(meteor)
        starlight.addSublayer(meteorSky)
    }

    private func drawSun() {
        for (layer, radius): (CAGradientLayer, CGFloat) in [(bloom, 430), (halo, 204), (glare, 121)] {
            spread(layer, radius: radius)
            shine.addSublayer(layer)
        }
        circle(corona, radius: 82)
        circle(aureole, radius: 67)
        circle(disk, radius: Self.sunRadius)
        shine.addSublayer(corona)
        shine.addSublayer(aureole)
        sun.addSublayer(shine)
        add(disk, "sun.disk", to: sun)
        add(sun, "sun", to: backdrop)
    }

    private func drawMoon() {
        for (radius, alpha): (CGFloat, CGFloat) in [(330, 0.25), (112, 0.52)] {
            let glow = CAGradientLayer()
            spread(glow, radius: radius)
            shed(glow, SurfTone(0xB9D2FF), alpha)
            moonshine.addSublayer(glow)
        }
        moon.addSublayer(moonshine)
        let face = CALayer()
        let radius = Self.moonRadius
        SurfPaint.render(face, in: CGRect(x: -42, y: -42, width: 84, height: 84), scale: 3) { p in
            p.disk(0, 0, radius: radius, 0xE9EDF2)
            p.context.saveGState()
            p.context.addEllipse(in: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius))
            p.context.clip()
            p.glow(-11, -13, radius: 60, tint: 0xFFFEF4, opacity: 0.85)
            // The familiar seas, soft enough to read as a moon and not a pattern.
            for (x, y, r): (CGFloat, CGFloat, CGFloat) in [(-14, -9, 15), (-3, -17, 11), (9, -13, 11), (16, -3, 10),
                                                            (-19, 4, 12), (-8, 9, 9), (6, 3, 8), (22, -11, 6)] {
                p.glow(x, y, radius: r * 1.25, tint: 0x7F90B4, opacity: 0.5)
            }
            for (x, y, r): (CGFloat, CGFloat, CGFloat) in [(6, 23, 10), (-20, -2, 5), (-6, 1, 4), (17, 15, 5)] {
                p.glow(x, y, radius: r, tint: 0xFFFFFF, opacity: 0.72)
            }
            // Shade the far limb a little so the disc is round.
            if let limb = CGGradient(colorsSpace: nil,
                                     colors: [surfPigment(0x4E6299, 0), surfPigment(0x4E6299, 0.46)] as CFArray,
                                     locations: nil) {
                p.context.drawRadialGradient(limb, startCenter: CGPoint(x: -9, y: -10), startRadius: 27,
                                             endCenter: .zero, endRadius: 50, options: [])
            }
            p.context.restoreGState()
        }
        add(face, "moon.disk", to: moon)
        circle(amber, radius: radius)
        amber.fillColor = surfPigment(0xFFA95E)
        moon.addSublayer(amber)
        add(moon, "moon", to: backdrop)
    }

    private func drawClouds() {
        // Soft shapes need no Retina plane. Paint past both sides of the window
        // so drifting never brings an edge into view.
        let field = CGRect(x: -60, y: 40, width: 1070, height: 460)
        SurfPaint.render(nightClouds, in: field, scale: 1) { p in
            streaks(p, seed: 900, count: 11, band: 140...345, body: 0x22376A, under: 0x6D8DC4, crest: 0xD3E2FB)
        }
        SurfPaint.render(duskClouds, in: field, scale: 1) { p in
            streaks(p, seed: 500, count: 16, band: 235...448, body: 0x7A3A86, under: 0xFF7E5E, crest: 0xFFD9A0)
        }
        SurfPaint.render(dawnClouds, in: field, scale: 1) { p in
            streaks(p, seed: 700, count: 14, band: 215...440, body: 0x9C8CC8, under: 0xFFB0B4, crest: 0xFFF0D8)
        }
        SurfPaint.render(dayClouds, in: field, scale: 1) { p in
            // Leave the middle clear for the sun's climb.
            let banks: [(x: CGFloat, y: CGFloat, width: CGFloat)] = [
                (474, 481, 124), (793, 443, 224), (989, 398, 190), (281, 359, 222),
                (840, 238, 340), (108, 212, 385)
            ]
            for (index, bank) in banks.enumerated() {
                cumulus(p, x: bank.x, y: bank.y, width: bank.width, seed: 1100 + index * 40)
            }
        }
        add(nightClouds, "clouds.night", to: backdrop)
        add(duskClouds, "clouds.dusk", to: backdrop)
        add(dawnClouds, "clouds.dawn", to: backdrop)
        add(dayClouds, "clouds.day", to: backdrop)

        // The original fine cloud over the horizon.
        SurfPaint.render(wisps, in: CGRect(x: -20, y: 436, width: 990, height: 142)) { p in
            for i in 0..<26 {
                let x = surfNoise(i, 4) * 1040 - 120
                let y = 453 + surfNoise(i, 5) * 109
                let w = 29 + surfNoise(i, 6) * 174
                let h = 2 + surfNoise(i, 7) * 9
                let over: SurfCubic = (x + w * 0.27, y - h, x + w * 0.32, y + h, x + w, y - h)
                let back: SurfCubic = (x + w * 0.67, y, x + w * 0.5, y + h * 0.25, x, y)
                p.fill(surfCurve(x, y, [over, back]), 0xFFF6C8, 0.12 + surfNoise(i, 23) * 0.3)
            }
        }
        add(wisps, "wisps", to: backdrop)
        backdrop.addSublayer(weather.heavens)

        headerMist.type = .radial
        headerMist.startPoint = CGPoint(x: 0.5, y: 0.5)
        headerMist.endPoint = CGPoint(x: 1, y: 1)
        headerMist.locations = [0, 0.32, 0.65, 1]
        add(headerMist, "headermist", to: backdrop)
    }

    /// Long evening cloud: a dim body, lit from beneath by a sun near the horizon.
    private func streaks(_ p: SurfPaint, seed: Int, count: Int, band: ClosedRange<CGFloat>,
                         body: UInt32, under: UInt32, crest: UInt32) {
        for i in seed..<(seed + count) {
            let depth = surfNoise(i, 51)
            let x = surfNoise(i, 52) * 1080 - 130
            let y = band.lowerBound + depth * (band.upperBound - band.lowerBound)
            // Perspective: shorter and flatter bars closer to the horizon.
            let w = (90 + 250 * surfNoise(i, 53)) * (1.12 - 0.5 * depth)
            let h = w * (0.035 + 0.04 * surfNoise(i, 54))
            p.smear(x + w * 0.5, y, w * 0.62, h * 1.9, tint: body, opacity: 0.5)
            p.smear(x + w * 0.3, y - h * 0.5, w * 0.36, h * 1.4, tint: body, opacity: 0.34)
            p.smear(x + w * 0.56, y + h * 0.6, w * 0.5, h, tint: under, opacity: 0.62)
            let belly: SurfCubic = (x + w * 0.27, y + h * 1.2, x + w * 0.6, y + h * 1.1, x + w, y - h * 0.1)
            let back: SurfCubic = (x + w * 0.66, y + h * 0.62, x + w * 0.3, y + h * 0.72, x, y + h * 0.4)
            p.fill(surfCurve(x, y + h * 0.4, [belly, back]), crest, 0.3)
        }
    }

    /// Long, flat undersides and uneven towers on the windward side. The
    /// smaller, distant banks flatten as they meet the horizon. — GPT-6.3 Astra
    private func cumulus(_ p: SurfPaint, x: CGFloat, y: CGFloat, width: CGFloat, seed: Int) {
        let height = width * (0.12 + 0.13 * surfNoise(seed, 39))
        let peak = 0.24 + 0.5 * surfNoise(seed, 40)
        p.smear(x, y, width * 0.61, height * 0.31, tint: 0xA2C6E6, opacity: 0.48)
        p.smear(x + width * 0.1, y - height * 0.09, width * 0.66, height * 0.17, tint: 0xF6FDFF, opacity: 0.84)
        for i in 0..<42 {
            let u = (CGFloat(i) + surfNoise(seed + i, 41)) / 42
            let rise = exp(-34 * pow(u - peak, 2)) + 0.46 * exp(-65 * pow(u - (1 - peak), 2))
            let lift = (0.11 + 0.5 * rise) * (0.66 + surfNoise(seed + i / 4, 42) * 0.5)
            let cx = x + (u - 0.5) * width
            let radius = height * (0.06 + 0.23 * lift + 0.1 * surfNoise(seed + i, 43))
            let cy = y - lift * height
            p.smear(cx, y - lift * height * 0.54, radius * 1.9, radius + lift * height * 0.57,
                    tint: 0xE1F1FF, opacity: 0.62)
            p.puff(cx, cy, radius: radius, tint: 0xFFFFFF, opacity: 0.54)
        }
        p.smear(x, y + 2, width * 0.54, height * 0.26, tint: 0x90B8DD, opacity: 0.55)
    }

    private func drawCoast() {
        let far = surfCurve(540, 576, [(590, 572, 574, 549, 647, 548), (691, 547, 696, 514, 760, 517),
                                       (814, 516, 790, 499, 891, 481), (905, 478, 936, 464, 980, 452)])
        let near = surfCurve(681, 580, [(771, 578, 770, 538, 830, 536), (858, 535, 911, 468, 970, 485)])
        ridge.path = surfFace(far, base: 588)
        hill.path = surfFace(near, base: 590)
        for (layer, path) in [(ridgeEdge, far), (hillEdge, near)] {
            layer.path = path
            layer.fillColor = nil
            layer.lineWidth = 1.3
            layer.lineCap = .round
        }
        // A small lighthouse for the shore: white by day, a slow lamp by night.
        let light = CGMutablePath()
        light.addLines(between: [CGPoint(x: 895.2, y: 506), CGPoint(x: 896.9, y: 482), CGPoint(x: 901.1, y: 482),
                                 CGPoint(x: 902.8, y: 506)])
        light.closeSubpath()
        light.addLines(between: [CGPoint(x: 895.8, y: 481.4), CGPoint(x: 899, y: 475), CGPoint(x: 902.2, y: 481.4)])
        light.closeSubpath()
        tower.path = light
        add(ridge, "ridge", to: backdrop)
        backdrop.addSublayer(ridgeEdge)
        add(tower, "lighthouse", to: backdrop)
        add(hill, "hill", to: backdrop)
        backdrop.addSublayer(hillEdge)
        // Fog swallows the hills before their lamps.
        backdrop.addSublayer(weather.murk)

        let windows = CGMutablePath()
        let homes: [CGPoint] = [
            .init(x: 803, y: 553), .init(x: 822, y: 548), .init(x: 866, y: 532), .init(x: 884, y: 524),
            .init(x: 889, y: 538), .init(x: 907, y: 517), .init(x: 921, y: 530), .init(x: 928, y: 511),
            .init(x: 943, y: 522)
        ]
        for (i, home) in homes.enumerated() {
            let r = 0.9 + 0.6 * surfNoise(i, 71)
            windows.addEllipse(in: CGRect(x: home.x - r, y: home.y - r, width: 2 * r, height: 2 * r))
        }
        let village = CAShapeLayer()
        village.path = windows
        village.fillColor = surfPigment(0xFFD48A, 0.92)
        shoreLights.addSublayer(village)
        spread(beacon, radius: 34)
        beacon.position = CGPoint(x: 899, y: 480)
        shed(beacon, SurfTone(0xFFE9B4), 0.95)
        shoreLights.addSublayer(beacon)
        add(shoreLights, "shorelights", to: backdrop)

        haze.frame = CGRect(x: 0, y: 478, width: 950, height: 102)
        haze.locations = [0, 0.82, 1]
        add(haze, "haze", to: backdrop)
    }

    private func drawSea() {
        // Opaque from the horizon down: this is what the sun and moon sink into.
        sea.frame = CGRect(x: 0, y: Self.horizon, width: 950, height: 97)
        add(sea, "sea", to: backdrop)
        let bright = CGMutablePath(), dim = CGMutablePath()
        for i in 0..<190 {
            let y = Self.horizon + surfNoise(i, 9) * 84
            let reach = (5 + surfNoise(i, 10) * 66) / 2
            let path = i.isMultiple(of: 3) ? bright : dim
            path.addRipple(surfNoise(i, 8) * 950 + reach, y, reach, 0.3 + surfNoise(i, 11))
        }
        ripples.path = bright
        furrows.path = dim
        backdrop.addSublayer(furrows)
        backdrop.addSublayer(ripples)

        // Pairs in this order: sun and moon on the open sea, then on the waves.
        // `relight` colours each group of four as two gold and two silver.
        scatter(sunGlint, seed: 0, count: 61, from: 579, depth: 73, spread: (65, 100))
        scatter(moonGlint, seed: 210, count: 74, from: 579, depth: 73, spread: (42, 92))
        scatter(sunGlade, seed: 420, count: 52, from: 652, depth: 116, spread: (58, 128))
        scatter(moonGlade, seed: 630, count: 78, from: 650, depth: 118, spread: (52, 146))
        add(sunGlint, "sunlight.sea", to: backdrop)
        add(moonGlint, "moonlight.sea", to: backdrop)
        add(sunGlade, "sunlight.waves", to: glade)
        add(moonGlade, "moonlight.waves", to: glade)
    }

    private func scatter(_ parent: CALayer, seed: Int, count: Int, from surface: CGFloat, depth: CGFloat,
                         spread: (near: CGFloat, far: CGFloat)) {
        for half in 0..<2 {
            let path = CGMutablePath()
            for i in stride(from: seed + half, to: seed + count, by: 2) {
                let d = surfNoise(i, 12)
                let x = (surfNoise(i, 13) - 0.5) * (spread.near + d * spread.far)
                let reach = 5 + surfNoise(i, 14) * 33
                path.addRipple(x, surface + d * depth, reach, 0.6 + d * 1.1)
            }
            let layer = CAShapeLayer()
            layer.path = path
            parent.addSublayer(layer)
            glints.append(layer)
        }
    }

    private func drawGulls() {
        let flock = CGMutablePath()
        for (x, y, w): (CGFloat, CGFloat, CGFloat) in [(520, 512, 12), (567, 491, 17), (577, 520, 8),
                                                        (596, 507, 5), (620, 484, 10), (661, 469, 6)] {
            let left: SurfCubic = (x-w*0.55, y-w*0.4, x-w*0.15, y-w*0.33, x, y)
            let right: SurfCubic = (x+w*0.19, y-w*0.46, x+w*0.5, y-w*0.42, x+w, y-w*0.55)
            let rightEdge: SurfCubic = (x+w*0.47, y-w*0.34, x+w*0.28, y-w*0.32, x, y+w*0.23)
            let leftEdge: SurfCubic = (x-w*0.22, y-w*0.09, x-w*0.45, y-w*0.26, x-w, y-w*0.35)
            flock.addPath(surfCurve(x-w, y-w*0.35, [left, right, rightEdge, leftEdge]))
        }
        gulls.path = flock
        add(gulls, "gulls", to: backdrop)
        backdrop.addSublayer(weather.distance)
    }
}

private extension CGMutablePath {
    /// A glint tapered at both ends, centred on `x`.
    func addRipple(_ x: CGFloat, _ y: CGFloat, _ reach: CGFloat, _ thickness: CGFloat) {
        let end = CGPoint(x: x + reach, y: y), start = CGPoint(x: x - reach, y: y)
        move(to: start)
        addQuadCurve(to: end, control: CGPoint(x: x, y: y - 2 * thickness))
        addQuadCurve(to: start, control: CGPoint(x: x, y: y + 2 * thickness))
        closeSubpath()
    }

    func addSparkle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        let waist = r * 0.09
        move(to: CGPoint(x: x, y: y - r))
        addQuadCurve(to: CGPoint(x: x + r, y: y), control: CGPoint(x: x + waist, y: y - waist))
        addQuadCurve(to: CGPoint(x: x, y: y + r), control: CGPoint(x: x + waist, y: y + waist))
        addQuadCurve(to: CGPoint(x: x - r, y: y), control: CGPoint(x: x - waist, y: y + waist))
        addQuadCurve(to: CGPoint(x: x, y: y - r), control: CGPoint(x: x - waist, y: y - waist))
        closeSubpath()
    }
}

extension CALayer {
    func surfLoop(_ key: String, _ path: String, _ values: [Any], _ duration: CFTimeInterval) {
        let clip = CAKeyframeAnimation(keyPath: path)
        clip.values = values
        clip.duration = duration
        clip.repeatCount = .infinity
        let ease = CAMediaTimingFunction(name: .easeInEaseOut)
        if path == "position" {
            clip.calculationMode = .cubic
            clip.timingFunction = ease
        } else {
            clip.timingFunctions = Array(repeating: ease, count: values.count - 1)
        }
        add(clip, forKey: key)
    }

    /// A closed, unhurried path around wherever the layer already sits.
    func surfWander(_ key: String, _ steps: [(CGFloat, CGFloat)], _ duration: CFTimeInterval) {
        let home = position
        surfLoop(key, "position",
                 steps.map { NSValue(point: NSPoint(x: home.x + $0.0, y: home.y + $0.1)) }, duration)
    }

    func surfStill() {
        removeAllAnimations()
        for child in sublayers ?? [] { child.surfStill() }
    }
}
