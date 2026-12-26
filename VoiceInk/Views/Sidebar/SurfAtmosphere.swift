import AppKit
import QuartzCore

// Ethan’s “if it's raining or cloudy, it mimics it … snowing, sunny, etc.”
// Weather re-mixes the hour that is already there instead of covering it with a
// filter: noon rain, a wet sunset and snow by moonlight each keep their own
// light, and the sea, land, foam and rider all change with the sky. — Claude Opus 5.6

/// What the forecast means for the picture. Without one every value is neutral,
/// and the daylight scene draws exactly as it does on its own.
struct SurfAir {
    var present = false
    var cover: CGFloat = 0   // how far the cloud deck has closed
    var gloom: CGFloat = 0   // light lost through it
    var fog: CGFloat = 0
    var rain: CGFloat = 0
    var snow: CGFloat = 0
    var storm: CGFloat = 0
    var wind: CGFloat = 0
    var fair: CGFloat = 1    // the hour's own fine-weather clouds

    var closed: CGFloat { surfEase(cover, 0.3, 1) }
    var starlight: CGFloat { 1 - surfEase(cover, 0.2, 0.8) }
    /// Sun and moon reaching the water. Solid cloud leaves a faint brightness
    /// where they are, fog a pale disc, and only a storm nearly hides them.
    var sunlight: CGFloat {
        let blocked: CGFloat = (0.86 + 0.1 * storm) * surfEase(cover, 0.42, 0.95)
        return max(1 - blocked, 0.5 * fog)
    }
    /// How much distance swallows the horizon and the headlands.
    var murk: CGFloat { max(0.94 * fog, 0.5 * rain + 0.14 * storm, 0.62 * snow) }
    var roost: CGFloat { max(rain, snow, storm, 0.8 * fog) }

    /// Grey with a temperature: blue under rain, bruised in a storm, almost
    /// neutral in fog and snow.
    func tint(_ value: CGFloat) -> SurfTone {
        let pale = max(snow, fog)
        let red = 0.93 - 0.08 * storm + 0.04 * pale
        let green = 1 - 0.02 * storm
        let blue = 1.09 + 0.04 * storm - 0.04 * pale
        return SurfTone(r: min(1, value * red), g: min(1, value * green), b: min(1, value * blue))
    }
}

extension SurfAir {
    /// The kind sets the character and the measurements shade it. A forecast can
    /// report rain under half a sky, so each kind also has a believable minimum.
    init(_ weather: SurfWeather?) {
        self.init()
        guard let weather else { return }
        func unit(_ value: CGFloat) -> CGFloat { min(1, max(0, value)) }
        let cloud = unit(weather.cloudCover)
        let fall = unit(weather.intensity)
        present = true
        wind = unit(weather.wind)
        switch weather.kind {
        case .clear:
            cover = 0.3 * cloud
            fair = 0.3 + 0.7 * surfEase(cloud, 0, 0.4)
        case .cloudy:
            cover = 0.4 + 0.6 * cloud
            gloom = 0.42 * surfEase(cover, 0.5, 1)
        case .fog:
            cover = 0.92
            gloom = 0.1
            fog = 1
        case .rain:
            cover = max(0.88, cloud)
            gloom = 0.46 + 0.26 * fall
            rain = 0.4 + 0.6 * fall
        case .snow:
            cover = max(0.86, cloud)
            gloom = 0.22 + 0.1 * fall
            snow = 0.45 + 0.55 * fall
        case .storm:
            cover = 1
            gloom = 1
            rain = 0.72 + 0.28 * fall
            storm = 1
            wind = max(0.58, wind)
        }
        // White fair-weather cumulus has no place under a solid deck.
        fair *= 1 - 0.92 * surfEase(cover, 0.62, 0.98)
    }
}

extension SurfTone {
    /// Perceived brightness, close enough to compare against the title's ink.
    var level: CGFloat { 0.3 * r + 0.59 * g + 0.11 * b }
}

extension SurfHour {
    /// The same hour under this air. Brightness comes from the hour, so an
    /// overcast midnight stays dark and an overcast noon stays day.
    func under(_ air: SurfAir, night: CGFloat) -> SurfHour {
        guard air.present else { return self }
        let closed = air.closed
        let dim = 1 - air.gloom * (0.44 - 0.2 * night)

        func deck(_ stops: [SurfTone]) -> [SurfTone] {
            var total: CGFloat = 0
            for stop in stops { total += stop.level }
            let mean = total / CGFloat(stops.count)
            return stops.indices.map { (index: Int) -> SurfTone in
                let depth = CGFloat(index) / CGFloat(stops.count - 1)
                let own = stops[index].level * 0.38 + mean * 0.62
                // Heaviest overhead. A little of the hour smoulders beneath the
                // deck, so sunset still belongs to sunset.
                let grey = air.tint(own * (0.86 + 0.2 * depth) * dim)
                return stops[index].mixed(grey, closed * (0.95 - 0.2 * depth))
            }
        }
        func dull(_ tone: SurfTone, by amount: CGFloat, value: CGFloat = 1) -> SurfTone {
            tone.mixed(air.tint(tone.level * value), amount * closed)
        }
        // Deepen a cast that is too thin for this weather, never thin one that
        // the night already made stronger.
        func press(_ cast: SurfCast, _ tone: SurfTone, _ hold: CGFloat, to least: CGFloat) -> SurfCast {
            SurfCast(tone: cast.tone.mixed(tone, hold * closed),
                     amount: cast.amount + max(0, least - cast.amount) * closed)
        }

        let slate = air.tint(0.3 - 0.17 * night)
        let pale = air.tint(0.78 - 0.5 * night)
        let chalk = air.tint(0.9 - 0.34 * night)
        let snowfield = air.tint(0.94 - 0.54 * night)
        let seaDim = 1 - 0.34 * air.gloom * (1 - 0.4 * night)
        let swell = slate.mixed(pale, 0.8 * air.fog + 0.2 * air.snow)
        let settled = 0.66 * air.snow
        let greySea: [SurfTone] = sea.map { dull($0, by: 0.74, value: seaDim) }
        let greyLand: [SurfTone] = land.map { dull($0, by: 0.5, value: 0.9).mixed(snowfield, settled) }
        let greyLamp: [SurfTone] = [dull(lamp[0], by: 0.6), dull(lamp[1], by: 0.7), dull(lamp[2], by: 0.7)]
        return SurfHour(elevation: elevation, dark: deck(dark), light: deck(light),
                        sea: greySea, land: greyLand, lamp: greyLamp,
                        water: press(water, swell, 0.86, to: 0.3 + 0.2 * air.gloom),
                        foam: press(foam, chalk, 0.8, to: 0.26 + 0.12 * air.gloom),
                        mist: press(mist, pale, 0.8, to: 0.34), rise: rise)
    }
}

/// Clouds, fog, precipitation and what they do to the water, arranged at the
/// depths they belong to. SurfSky and AstraSurf slot each group into the art.
@MainActor
final class SurfAtmosphere {
    /// Behind the headlands: the cloud deck, falling curtains and lightning.
    let heavens = CALayer()
    /// Between the hills and their lights, so the lamps still carry through fog.
    let murk = CAGradientLayer()
    /// Over the coast and open sea, behind the breaking waves.
    let distance = CALayer()
    /// On the water itself, moving with the swell.
    let surface = CALayer()
    /// In front of the waves but behind the surfer.
    let middle = CALayer()
    /// The few drops and flakes nearest the viewer. Sparse, so she stays clear.
    let front = CALayer()

    private static let floor: CGFloat = 768
    private static let steepest: CGFloat = 0.42

    private let clouds: SurfPlane
    private let scud: SurfPlane
    private let farFog: SurfPlane
    private let nearFog: SurfPlane
    private let rain: [SurfPlane]
    private let snow: [SurfPlane]
    private let curtains = CALayer()
    private let lightning = CALayer()
    private let seaFlash = CALayer()
    private let rings = CALayer()
    private let whitecaps = CALayer()

    /// A repeating motion and the layer whose opacity says whether it is needed.
    private struct Loop {
        let gate: CALayer
        let clock: CALayer
        let key: String
        let begin: @MainActor () -> Void
    }
    private var loops: [Loop] = []

    init() {
        clouds = SurfPlane(.across, tile: CGSize(width: 1300, height: 520), scale: 0.75, speed: 9) {
            SurfAtmosphere.deck($0)
        }
        scud = SurfPlane(.across, tile: CGSize(width: 1240, height: 300), scale: 0.5, speed: 31) {
            SurfAtmosphere.scraps($0)
        }
        farFog = SurfPlane(.across, tile: CGSize(width: 1180, height: 210), scale: 0.5, speed: 8) {
            SurfAtmosphere.bank($0, seed: 1500)
        }
        nearFog = SurfPlane(.across, tile: CGSize(width: 1320, height: 210), scale: 0.5, speed: 17) {
            SurfAtmosphere.bank($0, seed: 1600)
        }
        // Far to near: finer, denser and slower, then longer, sparser and faster.
        func shower(_ tile: CGSize, scale: CGFloat, speed: CGFloat, seed: Int, count: Int,
                    length: ClosedRange<CGFloat>, width: CGFloat, light: CGFloat, slate: CGFloat) -> SurfPlane {
            SurfPlane(.falling, tile: tile, scale: scale, speed: speed) {
                SurfAtmosphere.shower($0, seed: seed, count: count, in: tile, length: length,
                                      width: width, light: light, slate: slate)
            }
        }
        func flurry(_ tile: CGSize, scale: CGFloat, speed: CGFloat, sway: CGFloat, seed: Int, count: Int,
                    radius: ClosedRange<CGFloat>, light: CGFloat) -> SurfPlane {
            SurfPlane(.falling, tile: tile, scale: scale, speed: speed, sway: sway) {
                SurfAtmosphere.flurry($0, seed: seed, count: count, in: tile, radius: radius, light: light)
            }
        }
        rain = [
            shower(CGSize(width: 300, height: 320), scale: 2, speed: 560, seed: 2000, count: 118,
                   length: 9...20, width: 0.8, light: 0.5, slate: 0.3),
            shower(CGSize(width: 420, height: 460), scale: 2, speed: 860, seed: 2200, count: 78,
                   length: 22...48, width: 1.15, light: 0.56, slate: 0.34),
            shower(CGSize(width: 640, height: 720), scale: 1.25, speed: 1240, seed: 2400, count: 25,
                   length: 62...118, width: 1.8, light: 0.42, slate: 0.2)
        ]
        snow = [
            flurry(CGSize(width: 320, height: 320), scale: 2, speed: 34, sway: 9, seed: 3000, count: 92,
                   radius: 0.8...1.6, light: 0.86),
            flurry(CGSize(width: 440, height: 480), scale: 2, speed: 57, sway: 17, seed: 3200, count: 50,
                   radius: 1.7...3.2, light: 0.94),
            flurry(CGSize(width: 680, height: 760), scale: 1, speed: 94, sway: 27, seed: 3400, count: 15,
                   radius: 4...7.4, light: 0.74)
        ]
        assemble()
    }

    private func assemble() {
        func place(_ layer: CALayer, _ name: String, in parent: CALayer) {
            layer.name = "surf.weather." + name
            layer.opacity = 0
            // Tiles sit side by side, so fading them one by one looks the same
            // and spares a window-sized offscreen pass for every sheet.
            layer.allowsGroupOpacity = false
            parent.addSublayer(layer)
        }
        func follow(_ plane: SurfPlane) {
            loops.append(Loop(gate: plane.body, clock: plane.clock, key: SurfPlane.key) { plane.run() })
        }
        place(clouds.body, "clouds", in: heavens)
        place(lightning, "lightning", in: heavens)
        place(curtains, "curtains", in: heavens)
        place(scud.body, "scud", in: heavens)
        place(farFog.body, "fog.far", in: distance)
        place(rain[0].body, "rain.far", in: distance)
        place(snow[0].body, "snow.far", in: distance)
        place(seaFlash, "seaflash", in: distance)
        place(whitecaps, "whitecaps", in: surface)
        place(rings, "rings", in: surface)
        place(nearFog.body, "fog.near", in: middle)
        place(rain[1].body, "rain.mid", in: middle)
        place(snow[1].body, "snow.mid", in: middle)
        place(rain[2].body, "rain.near", in: front)
        place(snow[2].body, "snow.near", in: front)
        for plane in [clouds, scud, farFog, nearFog] + rain + snow { follow(plane) }

        murk.name = "surf.weather.murk"
        murk.frame = CGRect(x: 0, y: 330, width: 950, height: 270)
        murk.locations = [0, 0.45, 0.84, 1]
        drawLightning()
        drawRings()
        drawWhitecaps()
    }

    // MARK: Following the weather

    func fit(top: CGFloat) {
        // The relief is soft enough to stretch over a tall window's extra sky.
        let roof = min(0, top) - 30
        clouds.cover(CGRect(x: 0, y: roof, width: 950, height: 500 - roof))
        let ceiling = top + (500 - top) * 0.2
        scud.cover(CGRect(x: 0, y: ceiling, width: 950, height: 440 - ceiling))
        farFog.cover(CGRect(x: 0, y: 420, width: 950, height: 215))
        nearFog.cover(CGRect(x: 0, y: 520, width: 950, height: 235))

        // Rain and snow lean about the middle of the window. Cover the corners
        // at the steepest lean once, so a gust never uncovers an edge.
        let half = (Self.floor - top) / 2
        let lean = sin(Self.steepest)
        let reach = CGSize(width: 475 + lean * half + 30, height: half + lean * 475)
        for plane in rain + snow {
            plane.body.position = CGPoint(x: 475, y: top + half)
            plane.cover(CGRect(x: -reach.width, y: -reach.height, width: 2 * reach.width, height: 2 * reach.height))
        }
    }

    /// Runs inside the caller's transaction, like the rest of the hour. Opacity,
    /// lean and colour are all this touches: a new reading of the same weather
    /// eases them and leaves every drop on its own clock.
    func relight(_ air: SurfAir, hour: SurfHour, sky tones: [SurfTone], night: CGFloat) {
        let shut = surfEase(air.cover, 0.32, 0.8)
        let gust = max(air.storm, 0.8 * air.wind)
        // Moonlight picks out less of the relief than the day does.
        let relief: CGFloat = (0.8 + 0.2 * air.gloom) * (1 - 0.34 * night)
        let torn: CGFloat = (0.2 + 0.5 * gust) * (1 - air.fog)
        show(clouds.body, shut * relief * (1 - 0.78 * air.fog))
        show(scud.body, torn * surfEase(air.cover, 0.6, 1))
        show(curtains, 0.9 * surfEase(air.rain, 0.25, 1))
        show(lightning, air.storm)
        show(seaFlash, air.storm)

        let far = tones[5].mixed(tones[4], 0.35)
        murk.colors = [far.ink(0), far.ink(0.34 * air.murk), far.ink(air.murk), far.ink(0.92 * air.murk)]
        show(farFog.body, max(air.fog * (0.86 - 0.46 * night), 0.24 * air.rain))
        show(nearFog.body, air.fog * (0.6 - 0.32 * night))

        // Light rain is fine drizzle. Only heavy rain brings the near streaks.
        let drops: [CGFloat] = [0.82 * air.rain, 0.88 * air.rain, 0.62 * surfEase(air.rain, 0.5, 1)]
        let flakes: [CGFloat] = [0.9 * air.snow, 0.96 * air.snow, 0.76 * surfEase(air.snow, 0.4, 1)]
        let driven: CGFloat = 0.05 + (Self.steepest - 0.05) * air.wind
        let blown: CGFloat = 0.1 + (Self.steepest - 0.1) * air.wind
        for (plane, amount) in zip(rain, drops) {
            show(plane.body, amount)
            plane.body.transform = CATransform3DMakeRotation(driven, 0, 0, 1)
        }
        for (plane, amount) in zip(snow, flakes) {
            show(plane.body, amount)
            plane.body.transform = CATransform3DMakeRotation(blown, 0, 0, 1)
        }

        let chop: CGFloat = max(0.9 * air.storm, surfEase(air.wind, 0.4, 0.95))
        show(rings, 0.86 * air.rain)
        show(whitecaps, 0.8 * chop)
        let froth = SurfTone(0xFFFFFA).under(hour.foam)
        for case let layer as CAShapeLayer in rings.sublayers ?? [] { layer.strokeColor = froth.ink(0.82) }
        for case let layer as CAShapeLayer in whitecaps.sublayers ?? [] { layer.fillColor = froth.ink(0.76) }

        prepare()
    }

    private func show(_ layer: CALayer, _ amount: CGFloat) { layer.opacity = Float(amount) }

    /// Paint a condition the first time it arrives. Most sessions never see all
    /// of them, and the art must not ease in from an empty frame.
    private func prepare() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for plane in [clouds, scud, farFog, nearFog] + rain + snow where plane.body.opacity > 0 { plane.paint() }
        if curtains.opacity > 0, curtains.contents == nil {
            SurfPaint.render(curtains, in: CGRect(x: 200, y: 270, width: 760, height: 316), scale: 0.5) { p in
                Self.squalls(p)
            }
        }
        CATransaction.commit()
    }

    /// Start whatever the weather now needs. Anything already moving is left
    /// alone, so repeated updates never send the rain back to its first frame.
    func begin() {
        for loop in loops where loop.gate.opacity > 0 && loop.clock.animation(forKey: loop.key) == nil {
            loop.begin()
        }
    }

    /// Rest what has finished fading. A newer change may still be easing the same
    /// layer; its own completion comes back here once that is done.
    func settle() {
        for loop in loops where loop.gate.opacity == 0 && loop.clock.animation(forKey: loop.key) != nil {
            let fading = loop.gate.animation(forKey: "opacity") != nil
            if fading, let shown = loop.gate.presentation(), shown.opacity > 0 { continue }
            for child in loop.gate.sublayers ?? [] { child.surfStill() }
        }
    }

    // MARK: On the water

    /// The wave face below the ride, matching the line AstraSurf steers along.
    private static func waterline(_ x: CGFloat) -> CGFloat {
        let slope = (x - 450) / 474
        return 682 - 107 * slope * slope - 20 * slope
    }

    private func drawRings() {
        for group in 0..<3 {
            func path(_ growth: CGFloat) -> CGPath {
                let path = CGMutablePath()
                for i in 0..<24 {
                    let seed = 4000 + group * 100 + i
                    let distant = i < 7
                    let along = surfNoise(seed, 91), down = surfNoise(seed, 92)
                    let x: CGFloat = distant ? 330 + 380 * along : 292 + 640 * along
                    let near: CGFloat = Self.waterline(x) + 4 + 88 * down
                    let y: CGFloat = distant ? 589 + 24 * down : min(758, near)
                    let size: CGFloat = distant ? 2.6 : 4.4 + 5.4 * surfNoise(seed, 93)
                    let r = size * growth
                    path.addEllipse(in: CGRect(x: x - r, y: y - 0.32 * r, width: 2 * r, height: 0.64 * r))
                }
                return path
            }
            let layer = CAShapeLayer()
            layer.path = path(0.72)
            layer.fillColor = nil
            layer.lineWidth = 0.95
            rings.addSublayer(layer)

            let small = path(0.12), wide = path(1)
            let period = 0.94 + 0.27 * Double(group)
            loops.append(Loop(gate: rings, clock: layer, key: "splash") {
                let grow = CABasicAnimation(keyPath: "path")
                grow.fromValue = small
                grow.toValue = wide
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = [0, 1, 0.55, 0]
                fade.keyTimes = [0, 0.12, 0.5, 1]
                grow.duration = period
                fade.duration = period
                let splash = CAAnimationGroup()
                splash.animations = [grow, fade]
                splash.duration = period
                splash.repeatCount = .infinity
                layer.add(splash, forKey: "splash")
                // Move between impacts, while the rings are invisible.
                let hop = CAKeyframeAnimation(keyPath: "position")
                let steps: [(CGFloat, CGFloat)] = [(0, 0), (37, 4), (-23, 7), (15, -5), (-41, 2)]
                hop.values = steps.map { NSValue(point: NSPoint(x: $0.0, y: $0.1)) }
                hop.calculationMode = .discrete
                hop.duration = period * Double(steps.count)
                hop.repeatCount = .infinity
                layer.add(hop, forKey: "hop")
            })
        }
    }

    private func drawWhitecaps() {
        for half in 0..<2 {
            let path = CGMutablePath()
            for i in 0..<30 {
                let seed = 4500 + half * 60 + i
                let distant = i < 13
                let along = surfNoise(seed, 94), down = surfNoise(seed, 95), size = surfNoise(seed, 96)
                let x: CGFloat = distant ? 318 + 560 * along : 310 + 620 * along
                let near: CGFloat = Self.waterline(x) + 8 + 72 * down
                let y: CGFloat = distant ? 586 + 30 * down : min(752, near)
                let reach: CGFloat = distant ? 5 + 9 * size : 9 + 21 * size
                let crest: CGFloat = distant ? 1.2 : 2.6
                path.move(to: CGPoint(x: x - reach, y: y + 1))
                path.addQuadCurve(to: CGPoint(x: x + reach, y: y), control: CGPoint(x: x - reach * 0.3, y: y - 2 * crest))
                path.addQuadCurve(to: CGPoint(x: x - reach, y: y + 1), control: CGPoint(x: x, y: y + crest * 0.4))
                path.closeSubpath()
            }
            let layer = CAShapeLayer()
            layer.path = path
            whitecaps.addSublayer(layer)
            // They break and dissolve in turn, never as one flicker.
            let beat: [CGFloat] = half == 0 ? [1, 0.28, 0.82, 0.4, 1] : [0.3, 1, 0.36, 0.9, 0.3]
            loops.append(Loop(gate: whitecaps, clock: layer, key: "break") {
                layer.surfLoop("break", "opacity", beat, 5.3 + 1.6 * Double(half))
            })
        }
    }

    // MARK: Lightning

    /// Far away and inside the cloud. One slow swell with a softer echo every
    /// twenty seconds or more: weather in the distance, never a strobe.
    private func drawLightning() {
        func flare(_ center: CGPoint, _ radius: CGSize, _ alpha: CGFloat, in parent: CALayer) -> CALayer {
            let layer = CAGradientLayer()
            layer.type = .radial
            layer.startPoint = CGPoint(x: 0.5, y: 0.5)
            layer.endPoint = CGPoint(x: 1, y: 1)
            layer.locations = [0, 0.45, 1]
            layer.frame = CGRect(x: center.x - radius.width, y: center.y - radius.height,
                                 width: 2 * radius.width, height: 2 * radius.height)
            layer.colors = [1, 0.4, 0].map { surfPigment(0xDDE8FF, alpha * $0) }
            layer.opacity = 0
            parent.addSublayer(layer)
            return layer
        }
        func strike(_ layer: CALayer, every period: Double, after wait: Double, peak: CGFloat, in gate: CALayer) {
            loops.append(Loop(gate: gate, clock: layer, key: "strike") {
                let clip = CAKeyframeAnimation(keyPath: "opacity")
                let levels: [CGFloat] = [0, 0, peak, peak * 0.36, peak * 0.6, 0, 0]
                let moments: [Double] = [0, wait, wait + 0.16, wait + 0.46, wait + 0.7, wait + 2.1, period]
                clip.values = levels
                clip.keyTimes = moments.map { NSNumber(value: $0 / period) }
                clip.duration = period
                clip.repeatCount = .infinity
                layer.add(clip, forKey: "strike")
            })
        }

        // It meets the sea in the gap where the sun sets.
        let fork = CGMutablePath()
        var joints: [CGPoint] = []
        for i in 0...13 {
            let t = CGFloat(i) / 13
            let bend: CGFloat = sin(CGFloat.pi * min(1, t + 0.12))
            let jag: CGFloat = (surfNoise(i, 97) - 0.5) * 34 * bend
            joints.append(CGPoint(x: 516 - 34 * t + jag, y: 262 + 316 * t))
        }
        fork.addLines(between: joints)
        fork.move(to: joints[5])
        for i in 1...5 {
            let t = CGFloat(i) / 5
            let jag = (surfNoise(i, 98) - 0.5) * 18
            fork.addLine(to: CGPoint(x: joints[5].x + 62 * t + jag, y: joints[5].y + 88 * t))
        }
        let bolt = CALayer()
        bolt.opacity = 0
        for (width, alpha): (CGFloat, CGFloat) in [(7, 0.2), (1.6, 0.95)] {
            let stroke = CAShapeLayer()
            stroke.path = fork
            stroke.fillColor = nil
            stroke.strokeColor = surfPigment(0xEEF4FF, alpha)
            stroke.lineWidth = width
            stroke.lineJoin = .round
            stroke.lineCap = .round
            bolt.addSublayer(stroke)
        }
        let glow = flare(CGPoint(x: 512, y: 300), CGSize(width: 330, height: 220), 0.62, in: lightning)
        let inner = flare(CGPoint(x: 806, y: 200), CGSize(width: 350, height: 190), 0.56, in: lightning)
        let water = flare(CGPoint(x: 490, y: 592), CGSize(width: 250, height: 34), 0.6, in: seaFlash)
        lightning.addSublayer(bolt)
        strike(glow, every: 23, after: 5.2, peak: 0.86, in: lightning)
        strike(bolt, every: 23, after: 5.2, peak: 0.9, in: lightning)
        strike(water, every: 23, after: 5.2, peak: 0.8, in: seaFlash)
        strike(inner, every: 31, after: 15.4, peak: 0.74, in: lightning)
    }

    // MARK: Painting

    /// Relief only: shaded bellies and lit shoulders with clear gaps. The sky's
    /// own colour shows through, so one painting serves noon, dusk and midnight.
    private static func deck(_ p: SurfPaint) {
        for i in 0..<58 {
            let depth = (CGFloat(i) + surfNoise(i, 101)) / 58
            let x = 1300 * surfNoise(i, 102)
            let y = 26 + 446 * pow(depth, 0.84)
            // Broad overhead, narrow bars at the horizon.
            let w = (350 - 262 * depth) * (0.66 + 0.6 * surfNoise(i, 103))
            let h = w * (0.21 - 0.09 * depth)
            p.smear(x, y, w * 0.6, h * 0.62, tint: 0x8D9AAB, opacity: 0.24)
            p.smear(x + w * 0.05, y + h * 0.42, w * 0.58, h * 0.52, tint: 0x141E2E, opacity: 0.3)
            p.smear(x - w * 0.09, y - h * 0.42, w * 0.5, h * 0.4, tint: 0xFFFFFF, opacity: 0.3)
            for j in 0..<5 {
                let u = CGFloat(j) / 4 - 0.5 + 0.12 * surfNoise(i * 7 + j, 104)
                let radius = h * (0.2 + 0.2 * surfNoise(i * 7 + j, 105))
                p.puff(x + u * w * 0.8, y - h * (0.34 - 0.7 * u * u), radius: radius, tint: 0xFFFFFF, opacity: 0.13)
            }
        }
    }

    /// Low torn cloud racing under the deck.
    private static func scraps(_ p: SurfPaint) {
        for i in 0..<18 {
            let seed = i + 1400
            let x = 1240 * surfNoise(seed, 106)
            let y = 62 + 176 * surfNoise(seed, 107)
            let w = 74 + 120 * surfNoise(seed, 108)
            let h = 11 + 21 * surfNoise(seed, 109)
            p.smear(x - w * 0.12, y - h * 0.5, w * 0.7, h * 0.7, tint: 0xE8F0F7, opacity: 0.2)
            p.smear(x, y, w, h, tint: 0x26334A, opacity: 0.5)
            p.smear(x + w * 0.5, y + h * 0.4, w * 0.6, h * 0.6, tint: 0x26334A, opacity: 0.4)
        }
    }

    private static func bank(_ p: SurfPaint, seed: Int) {
        for i in seed..<(seed + 30) {
            let x = 1320 * surfNoise(i, 110)
            let y = 74 + 68 * surfNoise(i, 111)
            let w = 120 + 190 * surfNoise(i, 112)
            let h = 17 + 45 * surfNoise(i, 113)
            p.smear(x, y, w, h, tint: 0xF3F7FA, opacity: 0.2 + 0.2 * surfNoise(i, 114))
        }
    }

    /// Distant showers hanging from the cloud, leaning the way the rain falls.
    private static func squalls(_ p: SurfPaint) {
        for i in 0..<9 {
            let x = 262 + 640 * (CGFloat(i) + surfNoise(i, 115)) / 9
            let bright = i.isMultiple(of: 3)
            p.context.saveGState()
            p.context.translateBy(x: x, y: 428)
            p.context.rotate(by: 0.16)
            p.smear(0, 0, 22 + 40 * surfNoise(i, 116), 148, tint: bright ? 0xD6E2EC : 0x2B3C52,
                    opacity: bright ? 0.2 : 0.34)
            p.context.restoreGState()
        }
    }

    /// Each drop is a pale line with a slate edge. One shows against the dark
    /// waves and night, the other against a bright overcast sky.
    private static func shower(_ p: SurfPaint, seed: Int, count: Int, in tile: CGSize, length: ClosedRange<CGFloat>,
                               width: CGFloat, light: CGFloat, slate: CGFloat) {
        for i in seed..<(seed + count) {
            let x = 5 + (tile.width - 10) * surfNoise(i, 117)
            let y = tile.height * surfNoise(i, 118)
            let long = length.lowerBound + (length.upperBound - length.lowerBound) * surfNoise(i, 119)
            let depth = 0.55 + 0.45 * surfNoise(i, 120)
            p.drop(x + width * 0.9, y, long, width, 0x3A5573, slate * depth)
            p.drop(x, y, long, width, 0xEDF7FF, light * depth)
        }
    }

    /// A cool shadow around each flake keeps snow visible on a pale day.
    private static func flurry(_ p: SurfPaint, seed: Int, count: Int, in tile: CGSize,
                               radius: ClosedRange<CGFloat>, light: CGFloat) {
        for i in seed..<(seed + count) {
            let r = radius.lowerBound + (radius.upperBound - radius.lowerBound) * surfNoise(i, 121)
            let x = 2 * r + (tile.width - 4 * r) * surfNoise(i, 122)
            let y = tile.height * surfNoise(i, 123)
            p.puff(x, y + r * 0.3, radius: r * 1.6, tint: 0x5F7A9E, opacity: 0.3)
            p.puff(x, y, radius: r * 1.2, tint: 0xFFFFFF, opacity: light * (0.7 + 0.3 * surfNoise(i, 124)))
        }
    }
}

/// An endless sheet of one painted tile. The compositor slides it by exactly one
/// tile and repeats, so nothing is drawn after the first frame, a resize only
/// adds or removes copies, and with motion reduced it is simply a still picture.
@MainActor
private final class SurfPlane {
    enum Course { case falling, across }

    static let key = "course"

    /// Carries the weather's opacity and lean.
    let body = CALayer()
    var clock: CALayer { sheet }

    private let drift = CALayer()
    private let sheet = CALayer()
    private let course: Course
    private let tile: CGSize
    private let scale: CGFloat
    private let speed: CGFloat
    private let sway: CGFloat
    private let draw: @MainActor (SurfPaint) -> Void
    private var area = CGRect.zero
    private var picture: Any?
    private var copies: [CALayer] = []

    init(_ course: Course, tile: CGSize, scale: CGFloat, speed: CGFloat, sway: CGFloat = 0,
         draw: @escaping @MainActor (SurfPaint) -> Void) {
        self.course = course
        self.tile = tile
        self.scale = scale
        self.speed = speed
        self.sway = sway
        self.draw = draw
        body.addSublayer(drift)
        drift.addSublayer(sheet)
    }

    func cover(_ area: CGRect) {
        guard area != self.area else { return }
        self.area = area
        lay()
    }

    func paint() {
        guard picture == nil else { return }
        let canvas = CALayer()
        SurfPaint.render(canvas, in: CGRect(origin: .zero, size: tile), scale: scale) { p in
            // Repeat what crosses the leading or trailing edge on the other side.
            for turn: CGFloat in [-1, 0, 1] {
                p.context.saveGState()
                p.context.translateBy(x: course == .across ? turn * tile.width : 0,
                                      y: course == .falling ? turn * tile.height : 0)
                draw(p)
                p.context.restoreGState()
            }
        }
        picture = canvas.contents
        lay()
    }

    private func lay() {
        guard let picture, !area.isEmpty else { return }
        let falling = course == .falling
        let size = falling ? tile : CGSize(width: tile.width, height: area.height)
        // Keep enough spare on the trailing side for one full tile of travel.
        let columns = Int((area.width / size.width).rounded(.up)) + (falling ? 0 : 1)
        let rows = falling ? Int((area.height / size.height).rounded(.up)) + 2 : 1
        while copies.count > columns * rows { copies.removeLast().removeFromSuperlayer() }
        while copies.count < columns * rows {
            let copy = CALayer()
            copy.contents = picture
            copy.contentsScale = scale
            // Neighbours must share an edge exactly, without a soft seam.
            copy.edgeAntialiasingMask = []
            sheet.addSublayer(copy)
            copies.append(copy)
        }
        for (index, copy) in copies.enumerated() {
            let column = CGFloat(index / rows), row = CGFloat(index % rows)
            // Nothing painted touches a falling tile's sides, so columns can
            // start at different heights and the repeat is hard to spot.
            let phase = falling ? (column * 0.618).truncatingRemainder(dividingBy: 1) - 2 : 0
            copy.frame = CGRect(x: area.minX + column * size.width, y: area.minY + (row + phase) * size.height,
                                width: size.width, height: size.height)
        }
    }

    func run() {
        let falling = course == .falling
        let slide = CABasicAnimation(keyPath: falling ? "position.y" : "position.x")
        // Clouds cross right to left, with the wind that already lifts the lip's spray.
        let travel = falling ? tile.height : -tile.width
        slide.fromValue = CGFloat.zero
        slide.toValue = travel
        slide.duration = Double(abs(travel) / speed)
        slide.repeatCount = .infinity
        slide.timingFunction = CAMediaTimingFunction(name: .linear)
        sheet.add(slide, forKey: Self.key)
        if sway > 0 {
            drift.surfWander("sway", [(0, 0), (sway, 2), (-sway * 0.4, -3), (-sway, 1), (0, 0)], 5 + Double(sway) * 0.24)
        }
    }
}

private extension SurfPaint {
    /// A streak that thickens towards the falling end and brightens over its last half.
    func drop(_ x: CGFloat, _ y: CGFloat, _ length: CGFloat, _ width: CGFloat, _ color: UInt32, _ opacity: CGFloat) {
        for (start, alpha): (CGFloat, CGFloat) in [(0, 0.62), (0.48, 0.5)] {
            let end = y + length
            let half = width / 2
            let path = CGMutablePath()
            path.move(to: CGPoint(x: x, y: y + length * start))
            path.addLine(to: CGPoint(x: x + half, y: end))
            path.addQuadCurve(to: CGPoint(x: x - half, y: end), control: CGPoint(x: x, y: end + width))
            path.closeSubpath()
            fill(path, color, opacity * alpha)
        }
    }
}
