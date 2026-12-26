import AppKit
import QuartzCore

// Ethan’s “so can the birds … maybe a boat can appear every now and again in the
// background”. Each arrives, crosses and leaves on its own terms. The routes are
// worked out once and handed to the compositor. — Claude Opus 5.6

/// A few gulls on their way somewhere. The leader draws one wandering line; the
/// others follow it a little late and off to one side, so a turn runs back
/// through the flock instead of moving it like one stamp.
struct SurfFlock {
    struct Bird {
        let lag: CGFloat
        let side: CGFloat
        let size: CGFloat
        let phase: CGFloat
    }

    let birds: [Bird]
    private let from: CGFloat
    private let to: CGFloat
    private let height: CGFloat
    private let climb: CGFloat
    private let rolls: [CGFloat]

    init(_ dice: inout SurfChance) {
        let eastward = dice.happens(0.5)
        from = eastward ? -120 : 1070
        to = eastward ? 1090 : -140
        height = dice.within(236...448)
        climb = dice.within(-64...38)
        rolls = [dice.within(9...30), dice.unit(), dice.within(3...11), dice.unit()]
        let count = dice.happens(0.3) ? dice.count(2...3) : dice.count(4...11)
        // Lower flocks are further out, over the horizon.
        let scale = 1.12 - 0.42 * (height - 236) / 212
        let formation = dice.unit()
        var flock: [Bird] = []
        for i in 0..<count {
            let rank = CGFloat((i + 1) / 2)
            let wing: CGFloat = i.isMultiple(of: 2) ? 1 : -1
            let loose = dice.within(-3.4...3.4)
            let lag: CGFloat, side: CGFloat
            if formation < 0.45 {
                // A ragged V, longer on one arm.
                lag = rank * 0.0072 + dice.within(0...0.0026)
                side = wing * rank * 6.6 + loose
            } else if formation < 0.75 {
                lag = CGFloat(i) * 0.0056 + dice.within(0...0.003)
                side = CGFloat(i) * -2.7 + loose
            } else {
                lag = dice.within(0...0.052)
                side = dice.within(-25...25)
            }
            let size = scale * dice.within(5.2...9.6)
            flock.append(Bird(lag: lag, side: side * scale, size: size, phase: dice.unit()))
        }
        birds = flock
    }

    /// `progress` runs from 0, out of sight, to 1, out of sight on the other side.
    func place(_ bird: Bird, _ progress: CGFloat) -> CGPoint {
        let u = progress - bird.lag
        let turn = 2 * CGFloat.pi
        let x = from + (to - from) * u + 14 * sin(turn * (1.3 * u + rolls[3]))
        let slow = rolls[0] * sin(turn * (1.15 * u + rolls[1]))
        let quick = rolls[2] * sin(turn * (2.9 * u + rolls[3]))
        let sway = 4.4 * sin(turn * (3 * progress + bird.phase))
        let spacing = bird.side * (1 + 0.24 * sin(turn * (1.7 * progress + rolls[1])))
        return CGPoint(x: x + 0.6 * sway, y: height + climb * (u - 0.5) + slow + quick + spacing + sway)
    }
}

/// One small boat, far out where the open sea shows between the breaking waves.
struct SurfBoat {
    enum Rig: CaseIterable { case sloop, ketch, trawler }

    let rig: Rig
    let eastward: Bool
    let y: CGFloat
    let scale: CGFloat

    init(_ dice: inout SurfChance) {
        rig = Rig.allCases[dice.count(0...2)]
        eastward = dice.happens(0.5)
        let near = dice.unit()
        y = 583.5 + 4 * near
        scale = 0.72 + 0.3 * near
    }

    /// Both ends are behind water: the barrel on the left, the shoulder on the right.
    func x(_ progress: CGFloat) -> CGFloat {
        eastward ? 46 + 858 * progress : 904 - 858 * progress
    }
}

@MainActor
final class SurfLife {
    let gulls = CALayer()
    let boats = CALayer()
    let meteors = CALayer()

    private enum Part: String {
        case gull = "surf.gull", hull = "surf.boat.hull", sail = "surf.boat.sail", shade = "surf.boat.shade"
        case echo = "surf.boat.echo", wake = "surf.boat.wake", lamp = "surf.boat.lamp"
    }

    private let flocks = SurfBerths(.flocks)
    private let harbour = SurfBerths(.boats)
    private let showers = SurfBerths(.meteors)
    private var colours: [Part: CGColor] = [:]
    private var lamplight: Float = 0

    init() {
        gulls.addSublayer(flocks.layer)
        boats.addSublayer(harbour.layer)
        meteors.addSublayer(showers.layer)
        for layer in [gulls, boats, meteors] { layer.allowsGroupOpacity = false }
    }

    // MARK: Following the clock

    func run(_ clock: SurfClock, afresh: Bool) {
        if afresh { for berths in [flocks, harbour, showers] { berths.clear() } }
        flocks.prepare(clock) { self.fly($0, in: $1, clock) }
        harbour.prepare(clock) { self.sail($0, in: $1, clock) }
        showers.prepare(clock) { self.fall($0, in: $1, clock) }
    }

    /// Without motion: the flock in mid-flight, and a boat only if one is out.
    func rest(at moment: Double) {
        showers.clear()
        flocks.hold(moment, always: true) { self.fly($0, in: $1, nil) }
        harbour.hold(moment, always: false) { self.sail($0, in: $1, nil, at: moment) }
    }

    /// Runs inside the caller's transaction, like the rest of the hour.
    func relight(_ hour: SurfHour, sky tones: [SurfTone], air: SurfAir) {
        let elevation = hour.elevation
        let distance = tones[5].mixed(tones[4], 0.4)
        let hull = hour.land[1].mixed(SurfTone(0x120F33), 0.42).mixed(distance, 0.1)
        let cloth = SurfTone(0xFFF8EA).mixed(hour.key, 0.35).under(hour.water).mixed(distance, 0.1)
        colours = [
            .gull: hour.land[1].mixed(SurfTone(0x120F3C), 0.42).ink(0.86),
            .hull: hull.ink(), .sail: cloth.ink(0.97), .shade: cloth.mixed(hour.land[0], 0.36).ink(0.97),
            .echo: hull.mixed(cloth, 0.3).ink(0.34), .wake: SurfTone(0xFFFFFA).under(hour.foam).ink(0.5)
        ]
        lamplight = Float(max(surfEase(elevation, 0.5, -5), 0.8 * air.rain))
        // The gulls roost once the light has gone, and sit out bad weather.
        gulls.opacity = Float(surfEase(elevation, -7, -2) * (1 - air.roost))
        // Nobody is out sailing in a storm, and fog hides whoever is.
        boats.opacity = Float((1 - surfEase(max(air.storm, air.fog), 0.2, 0.7)) * (1 - 0.6 * air.murk))
        tint(gulls)
        tint(boats)
    }

    private func tint(_ layer: CALayer) {
        if let name = layer.name, let part = Part(rawValue: name) {
            if part == .lamp { layer.opacity = lamplight }
            if let shape = layer as? CAShapeLayer, let colour = colours[part] { shape.fillColor = colour }
        }
        for child in layer.sublayers ?? [] { tint(child) }
    }

    private func shape(_ part: Part, _ path: CGPath, in parent: CALayer) -> CAShapeLayer {
        let layer = CAShapeLayer()
        layer.name = part.rawValue
        layer.path = path
        layer.fillColor = colours[part]
        parent.addSublayer(layer)
        return layer
    }

    // MARK: Birds

    /// `lift` is 1 with the wings raised and about −0.5 at the bottom of a beat.
    private static func gull(_ w: CGFloat, _ lift: CGFloat) -> CGPath {
        let tip = -0.52 * w * lift
        let elbow = -w * (0.16 + 0.3 * lift)
        let inner = elbow * 0.62 - w * 0.04
        let left: SurfCubic = (-0.6 * w, elbow, -0.2 * w, inner, 0, 0)
        let right: SurfCubic = (0.2 * w, inner, 0.6 * w, elbow, w, tip)
        let rightEdge: SurfCubic = (0.58 * w, elbow + 0.13 * w, 0.24 * w, inner + 0.19 * w, 0, 0.2 * w)
        let leftEdge: SurfCubic = (-0.24 * w, inner + 0.19 * w, -0.58 * w, elbow + 0.13 * w, -w, tip)
        return surfCurve(-w, tip, [left, right, rightEdge, leftEdge])
    }

    private func fly(_ visit: SurfVisits.Visit, in berth: CALayer, _ clock: SurfClock?) {
        var dice = visit.dice
        let flock = SurfFlock(&dice)
        for bird in flock.birds {
            let layer = shape(.gull, Self.gull(bird.size, 0.62), in: berth)
            layer.position = flock.place(bird, 0.44)
            guard let clock else { continue }
            layer.opacity = 0
            let steps = 84
            let route = CAKeyframeAnimation(keyPath: "position")
            route.values = (0...steps).map { NSValue(point: flock.place(bird, CGFloat($0) / CGFloat(steps))) }
            route.calculationMode = .cubic
            route.duration = visit.stay
            layer.surfPlay(route, "route", clock, at: visit.start)
            layer.surfPlay(Self.present(visit.stay), "present", clock, at: visit.start)

            // A few beats, then a glide with the wings held. No two keep time.
            let beats = dice.count(3...7), beat = Double(dice.within(0.29...0.42)), glide = Double(dice.within(0.9...4.4))
            let total = Double(beats) * beat + glide
            var lifts: [CGFloat] = [0.6], times: [Double] = [0]
            for i in 0..<beats {
                lifts += [1, -0.42]
                times += [(Double(i) + 0.42) * beat, (Double(i) + 0.86) * beat]
            }
            lifts += [0.56, 0.66, 0.6]
            times += [Double(beats) * beat + 0.12, Double(beats) * beat + glide * 0.6, total]
            let flap = CAKeyframeAnimation(keyPath: "path")
            flap.values = lifts.map { Self.gull(bird.size, $0) }
            flap.keyTimes = times.map { NSNumber(value: min(1, $0 / total)) }
            flap.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: lifts.count - 1)
            flap.duration = total
            flap.repeatCount = .infinity
            flap.timeOffset = Double(bird.phase) * total
            layer.add(flap, forKey: "flap")
        }
    }

    /// Fades at both ends as well, in case a gust of the tide uncovers one.
    private static func present(_ stay: Double) -> CAKeyframeAnimation {
        let clip = CAKeyframeAnimation(keyPath: "opacity")
        let shown: [CGFloat] = [0, 1, 1, 0]
        clip.values = shown
        clip.keyTimes = [0, 0.02, 0.98, 1]
        clip.duration = stay
        return clip
    }

    // MARK: A boat

    private func sail(_ visit: SurfVisits.Visit, in berth: CALayer, _ clock: SurfClock?, at moment: Double = 0) {
        var dice = visit.dice
        let boat = SurfBoat(&dice)
        let vessel = CALayer()
        vessel.name = "surf.boat"
        let along: CGFloat = clock == nil ? CGFloat((moment - visit.start) / visit.stay) : 1
        vessel.position = CGPoint(x: boat.x(along), y: boat.y)
        let size = boat.scale
        vessel.transform = CATransform3DMakeScale(boat.eastward ? size : -size, size, 1)
        vessel.allowsGroupOpacity = false
        berth.addSublayer(vessel)

        // Its broken reflection stays level while the boat rocks above it.
        let echo = CGMutablePath()
        for (x, y, reach): (CGFloat, CGFloat, CGFloat) in [(0, 1.6, 10), (1.4, 3.3, 7.2), (-1, 5.1, 5), (0.8, 7.2, 3.2)] {
            echo.addRipple(x, y, reach, 0.55)
        }
        let mirror = shape(.echo, echo, in: vessel)
        let trail = CGMutablePath()
        trail.addRipple(-16, 1, 8, 0.4)
        trail.addRipple(-25, 1.7, 5, 0.3)
        trail.addRipple(12.6, 0.8, 2.6, 0.45)
        _ = shape(.wake, trail, in: vessel)

        let hull = CALayer()
        hull.allowsGroupOpacity = false
        vessel.addSublayer(hull)
        let masthead = rig(boat.rig, in: hull)
        lamp(at: masthead, in: hull)

        guard let clock else { return }
        vessel.opacity = 0
        let course = CABasicAnimation(keyPath: "position.x")
        course.fromValue = boat.x(0)
        course.toValue = boat.x(1)
        course.duration = visit.stay
        vessel.surfPlay(course, "course", clock, at: visit.start)
        vessel.surfPlay(Self.present(visit.stay), "present", clock, at: visit.start)
        hull.surfLoop("rock", "transform.rotation.z", [0, 0.026, -0.011, 0.014, -0.022, 0], 9.7)
        hull.surfLoop("bob", "position.y", [0, -0.7, 0.3, -0.4, 0.4, 0], 7.3)
        mirror.surfLoop("shimmer", "opacity", [1, 0.55, 0.9, 0.45, 1], 4.9)
    }

    /// Drawn heading right, waterline at zero. Returns the top of the mast.
    private func rig(_ rig: SurfBoat.Rig, in hull: CALayer) -> CGPoint {
        let body = CGMutablePath(), cloth = CGMutablePath(), lee = CGMutablePath()
        func spar(_ x: CGFloat, _ top: CGFloat) { body.addRect(CGRect(x: x - 0.32, y: -top, width: 0.64, height: top - 2)) }
        switch rig {
        case .sloop, .ketch:
            body.move(to: CGPoint(x: -10.6, y: -3.1))
            body.addQuadCurve(to: CGPoint(x: 12, y: -4), control: CGPoint(x: 1, y: -2.3))
            body.addQuadCurve(to: CGPoint(x: 7, y: 0.7), control: CGPoint(x: 10.4, y: -0.4))
            body.addLine(to: CGPoint(x: -8.8, y: 0.7))
            body.closeSubpath()
        case .trawler:
            body.move(to: CGPoint(x: -11.5, y: -3.4))
            body.addLine(to: CGPoint(x: 3.4, y: -3.4))
            body.addQuadCurve(to: CGPoint(x: 12.6, y: -6.6), control: CGPoint(x: 8.6, y: -4))
            body.addQuadCurve(to: CGPoint(x: 8.4, y: 0.8), control: CGPoint(x: 11.4, y: -1.2))
            body.addLine(to: CGPoint(x: -10.6, y: 0.8))
            body.closeSubpath()
        }
        // Triangular sails with a little wind in them.
        func sail(_ path: CGMutablePath, luff x: CGFloat, foot: CGFloat, head: CGFloat, clew: CGFloat, belly: CGFloat) {
            path.move(to: CGPoint(x: x, y: -foot))
            path.addLine(to: CGPoint(x: x, y: -head))
            path.addQuadCurve(to: CGPoint(x: clew, y: -foot - 0.5),
                              control: CGPoint(x: x + (clew - x) * belly, y: -foot - (head - foot) * 0.52))
            path.closeSubpath()
        }
        let top: CGPoint
        switch rig {
        case .sloop:
            spar(1, 26.5)
            sail(cloth, luff: 0.4, foot: 5, head: 25.6, clew: -9.4, belly: 0.62)
            sail(lee, luff: 1.9, foot: 5.2, head: 22.6, clew: 11, belly: 0.4)
            top = CGPoint(x: 1, y: -27)
        case .ketch:
            spar(3, 24)
            spar(-6, 16)
            sail(cloth, luff: 2.5, foot: 5, head: 23.2, clew: -4.6, belly: 0.66)
            sail(cloth, luff: -6.5, foot: 4.8, head: 15.4, clew: -12, belly: 0.66)
            sail(lee, luff: 3.8, foot: 5.2, head: 20.4, clew: 11.6, belly: 0.4)
            top = CGPoint(x: 3, y: -24.6)
        case .trawler:
            spar(-5.4, 15)
            spar(4.4, 13)
            cloth.addRect(CGRect(x: -1.4, y: -9.6, width: 5.6, height: 6.2))
            lee.addRect(CGRect(x: -2, y: -10.4, width: 6.9, height: 1))
            lee.addRect(CGRect(x: 1.7, y: -8.4, width: 1.7, height: 1.7))
            top = CGPoint(x: 4.4, y: -13.6)
        }
        _ = shape(.hull, body, in: hull)
        _ = shape(.sail, cloth, in: hull)
        _ = shape(.shade, lee, in: hull)
        return top
    }

    private func lamp(at point: CGPoint, in hull: CALayer) {
        let lamp = CALayer()
        lamp.name = Part.lamp.rawValue
        lamp.opacity = lamplight
        lamp.position = point
        let glow = CAGradientLayer()
        glow.type = .radial
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 1)
        glow.colors = [surfPigment(0xFFE2A6, 0.7), surfPigment(0xFFD48A, 0.2), surfPigment(0xFFD48A, 0)]
        glow.locations = [0, 0.3, 1]
        glow.frame = CGRect(x: -10, y: -10, width: 20, height: 20)
        let bulb = CAShapeLayer()
        bulb.path = CGPath(ellipseIn: CGRect(x: -0.9, y: -0.9, width: 1.8, height: 1.8), transform: nil)
        bulb.fillColor = surfPigment(0xFFF4D2)
        // And its light on the water below.
        let path = CGMutablePath()
        for (y, reach): (CGFloat, CGFloat) in [(1.8, 3), (4, 2.1), (6.6, 1.5)] {
            path.addRipple(0, y - point.y, reach, 0.5)
        }
        let gleam = CAShapeLayer()
        gleam.path = path
        gleam.fillColor = surfPigment(0xFFD794, 0.6)
        for layer in [glow, gleam, bulb] { lamp.addSublayer(layer) }
        hull.addSublayer(lamp)
    }

    // MARK: Shooting stars

    private func fall(_ visit: SurfVisits.Visit, in berth: CALayer, _ clock: SurfClock) {
        var dice = visit.dice
        let start = CGPoint(x: dice.within(210...900), y: dice.within(18...190))
        let slope = dice.within(0.16...0.6)
        let angle: CGFloat = dice.happens(0.66) ? .pi - slope : slope
        let reach = dice.within(150...290), tail = dice.within(62...126)
        let streak = CGMutablePath()
        // The head leads along +x and the tail thins out behind it.
        streak.move(to: CGPoint(x: 0, y: -1.1))
        streak.addLine(to: CGPoint(x: -tail, y: 0))
        streak.addLine(to: CGPoint(x: 0, y: 1.1))
        streak.addQuadCurve(to: CGPoint(x: 0, y: -1.1), control: CGPoint(x: 2.2, y: 0))
        streak.closeSubpath()
        let meteor = CAShapeLayer()
        meteor.path = streak
        meteor.fillColor = surfPigment(0xF4FBFF)
        meteor.opacity = 0
        meteor.transform = CATransform3DMakeRotation(angle, 0, 0, 1)
        berth.addSublayer(meteor)

        let end = CGPoint(x: start.x + reach * cos(angle), y: start.y + reach * sin(angle))
        let flight = CABasicAnimation(keyPath: "position")
        flight.fromValue = NSValue(point: start)
        flight.toValue = NSValue(point: end)
        flight.duration = visit.stay
        let flash = CAKeyframeAnimation(keyPath: "opacity")
        let light: [CGFloat] = [0, 0.95, 0.7, 0]
        flash.values = light
        flash.keyTimes = [0, 0.18, 0.55, 1]
        flash.duration = visit.stay
        meteor.surfPlay(flight, "flight", clock, at: visit.start)
        meteor.surfPlay(flash, "flash", clock, at: visit.start)
    }
}

/// Two berths take turns, so the next arrival is ready while the last one leaves.
@MainActor
private final class SurfBerths {
    let layer = CALayer()
    private let visits: SurfVisits
    private let berths = [CALayer(), CALayer()]
    private var loaded: [Int?] = [nil, nil]

    init(_ visits: SurfVisits) {
        self.visits = visits
        for berth in berths {
            berth.allowsGroupOpacity = false
            layer.addSublayer(berth)
        }
    }

    func clear() {
        loaded = [nil, nil]
        for berth in berths { empty(berth) }
    }

    private func empty(_ berth: CALayer) {
        for child in berth.sublayers ?? [] { child.removeFromSuperlayer() }
    }

    func prepare(_ clock: SurfClock, _ arrive: (SurfVisits.Visit, CALayer) -> Void) {
        let slot = visits.slot(at: clock.now)
        for index in [slot, slot + 1] {
            let turn = abs(index % 2)
            guard loaded[turn] != index else { continue }
            loaded[turn] = index
            empty(berths[turn])
            if let visit = visits.visit(index), visit.end > clock.now { arrive(visit, berths[turn]) }
        }
    }

    func hold(_ moment: Double, always: Bool, _ arrive: (SurfVisits.Visit, CALayer) -> Void) {
        clear()
        guard let visit = visits.visit(visits.slot(at: moment)) else { return }
        if always || (visit.start...visit.end).contains(moment) { arrive(visit, berths[0]) }
    }
}
