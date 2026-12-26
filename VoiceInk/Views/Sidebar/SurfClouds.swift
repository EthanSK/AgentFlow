import AppKit
import QuartzCore

// Ethan’s “the clouds can be … dynamically generated … so it's always different
// because I like looking at it”. Every cloud is drawn once from its own throw of
// the dice, crosses the sky once, and is never seen again. — Claude Opus 5.6

struct SurfCloud {
    enum Kind { case cumulus, bars, feather, mackerel }

    let kind: Kind
    let width: CGFloat
    let rise: CGFloat
    let dice: SurfChance
}

/// One height in the sky and the clouds that take turns to cross it. Lower ones
/// are smaller and slower because they are further away, near the horizon.
struct SurfCloudLane {
    enum Level { case high, middle, low, far }

    let index: Int
    let y: CGFloat
    let width: ClosedRange<CGFloat>
    let speed: Double
    /// How much of a tall window's extra sky it spreads into.
    let stretch: CGFloat
    let level: Level

    static let all: [SurfCloudLane] = [
        .init(index: 0, y: 112, width: 300...470, speed: 1.45, stretch: 0.85, level: .high),
        .init(index: 1, y: 168, width: 240...400, speed: 1.3, stretch: 0.7, level: .high),
        .init(index: 2, y: 226, width: 230...400, speed: 1.1, stretch: 0.5, level: .middle),
        .init(index: 3, y: 280, width: 190...330, speed: 0.92, stretch: 0.36, level: .middle),
        .init(index: 4, y: 334, width: 170...300, speed: 0.76, stretch: 0.24, level: .middle),
        .init(index: 5, y: 388, width: 170...290, speed: 0.62, stretch: 0.14, level: .low),
        .init(index: 6, y: 436, width: 120...230, speed: 0.5, stretch: 0.07, level: .low),
        .init(index: 7, y: 470, width: 90...190, speed: 0.42, stretch: 0.03, level: .low),
        .init(index: 8, y: 500, width: 80...170, speed: 0.34, stretch: 0, level: .far),
        .init(index: 9, y: 522, width: 60...130, speed: 0.28, stretch: 0, level: .far)
    ]

    /// Seconds out of sight between two clouds. The scene already updates once a
    /// minute, so the next one is always painted before anyone could see it change.
    static let rest: Double = 140

    /// Clear of the widest painted cloud at the widest it ever swells.
    private var margin: CGFloat { width.upperBound * 0.66 + 30 }
    var entrance: CGFloat { 950 + margin }
    var exit: CGFloat { -margin }
    var crossing: Double { Double(entrance - exit) / speed }
    var period: Double { crossing + Self.rest }
    private var offset: Double { Double(index) * 0.618 * period }

    /// Changes the moment a cloud has left, one full rest before the next enters.
    func pass(at moment: Double) -> Int {
        Int(((moment + offset + Self.rest / 2) / period).rounded(.down))
    }

    func start(_ pass: Int) -> Double { Double(pass) * period - offset + Self.rest / 2 }

    func x(at moment: Double, in pass: Int) -> CGFloat {
        let along = min(1, max(0, (moment - start(pass)) / crossing))
        return entrance + (exit - entrance) * CGFloat(along)
    }

    /// `nil` is a gap. Cover and texture change over a day or so, giving each day
    /// a character: bright cumulus, high feathers, or hardly a cloud.
    func cloud(_ pass: Int) -> SurfCloud? {
        var dice = SurfChance(.cloud, pass &* 16 &+ index)
        let days = CGFloat(start(pass) / 86400)
        guard dice.happens(0.56 + 0.44 * surfDrift(days * 1.7, 131)) else { return nil }
        let ripple = surfDrift(days * 1.3, 132)
        let roll = dice.unit()
        let kind: SurfCloud.Kind
        switch level {
        case .high: kind = roll < 0.2 + 0.5 * ripple ? .mackerel : .feather
        case .middle: kind = roll < 0.4 ? .bars : (roll < 0.5 + 0.35 * ripple ? .cumulus : .feather)
        case .low: kind = roll < 0.62 ? .cumulus : .bars
        case .far: kind = roll < 0.45 ? .cumulus : .bars
        }
        let size = dice.within(width)
        let rise = dice.within(-13...13)
        return SurfCloud(kind: kind, width: size, rise: rise, dice: dice)
    }
}

/// Four pigments for one kind of light.
struct SurfCloudInk {
    let body: UInt32
    let shade: UInt32
    let lit: UInt32
    let rim: UInt32
    /// A sun on the horizon lights a cloud from underneath.
    let below: Bool

    static let day = SurfCloudInk(body: 0xEDF6FF, shade: 0x8DB2DA, lit: 0xFFFFFF, rim: 0xFFFFFF, below: false)

    static func dusk(_ evening: Int) -> SurfCloudInk {
        let tint = SurfMood.evening(evening, at: 3).tints
        let white = SurfTone(0xFFFFFF)
        return SurfCloudInk(body: tint[1].mixed(SurfTone(0x6B3A86), 0.45).rgb,
                            shade: tint[0].mixed(SurfTone(0x3A2564), 0.3).rgb,
                            lit: tint[2].mixed(white, 0.12).rgb, rim: tint[3].mixed(white, 0.25).rgb, below: true)
    }

    /// After sunset only the undersides still catch the light, then not even those.
    static func ember(_ evening: Int) -> SurfCloudInk {
        let tint = SurfMood.evening(evening, at: -2.5).tints
        return SurfCloudInk(body: tint[0].mixed(SurfTone(0x2A1E55), 0.4).rgb,
                            shade: tint[0].mixed(SurfTone(0x221A4A), 0.7).rgb,
                            lit: tint[1].mixed(tint[2], 0.35).rgb, rim: tint[2].rgb, below: true)
    }

    static func dawn(_ morning: Int) -> SurfCloudInk {
        let tint = SurfMood.morning(morning, at: 1.5).tints
        return SurfCloudInk(body: tint[0].mixed(SurfTone(0xB0A6DC), 0.4).rgb, shade: tint[0].rgb,
                            lit: tint[2].rgb, rim: tint[3].mixed(SurfTone(0xFFFFFF), 0.35).rgb, below: true)
    }
}

@MainActor
final class SurfClouds {
    /// The same cloud in four lights. Fading between them lets one bank turn from
    /// white through gold to a dying red while it drifts.
    enum Light: Int, CaseIterable {
        case day, dusk, ember, dawn

        var name: String {
            switch self {
            case .day: "surf.clouds.day"
            case .dusk: "surf.clouds.dusk"
            case .ember: "surf.clouds.ember"
            case .dawn: "surf.clouds.dawn"
            }
        }
    }

    static let key = "crossing"

    @MainActor
    private final class Lane {
        let plan: SurfCloudLane
        let layer = CALayer()
        let shape = CALayer()
        let faces: [CALayer]
        var pass: Int?
        var cloud: SurfCloud?
        /// The evening or morning each face was last painted for.
        var painted: [Int?] = [nil, nil, nil, nil]

        init(_ plan: SurfCloudLane) {
            self.plan = plan
            faces = Light.allCases.map { light in
                let face = CALayer()
                face.name = light.name
                face.opacity = 0
                return face
            }
            layer.name = "surf.cloud"
            layer.addSublayer(shape)
            for face in faces { shape.addSublayer(face) }
        }
    }

    let body = CALayer()
    private let lanes: [Lane]
    private var top: CGFloat = 0
    private var amounts: [CGFloat] = [0, 0, 0, 0]
    private var evening = 0
    private var morning = 0

    init() {
        lanes = SurfCloudLane.all.map { Lane($0) }
        // Highest and nearest last, so big clouds pass in front of far ones.
        for lane in lanes.reversed() { body.addSublayer(lane.layer) }
    }

    func fit(top: CGFloat) {
        self.top = top
        for lane in lanes { lift(lane) }
    }

    private func lift(_ lane: Lane) {
        lane.layer.position.y = lane.plan.y + min(0, top) * lane.plan.stretch + (lane.cloud?.rise ?? 0)
    }

    /// Runs inside the caller's transaction. Only the lights that show are painted.
    func relight(_ amounts: [CGFloat], evening: Int, morning: Int) {
        self.amounts = amounts
        self.evening = evening
        self.morning = morning
        for lane in lanes {
            for (face, amount) in zip(lane.faces, amounts) { face.opacity = Float(amount) }
        }
        paint()
    }

    /// The still picture, and the place each cloud holds once motion stops.
    func rest(at moment: Double) {
        follow(moment)
        for lane in lanes {
            if let pass = lane.pass { lane.layer.position.x = lane.plan.x(at: moment, in: pass) }
        }
    }

    func run(_ clock: SurfClock, afresh: Bool) {
        if afresh { for lane in lanes { lane.layer.removeAnimation(forKey: Self.key) } }
        follow(clock.now)
        paint()
        for lane in lanes {
            guard let pass = lane.pass, lane.cloud != nil else { continue }
            if lane.layer.animation(forKey: Self.key) == nil {
                // It rests past the left edge, so nothing shows before or after.
                lane.layer.position.x = lane.plan.exit
                let slide = CABasicAnimation(keyPath: "position.x")
                slide.fromValue = lane.plan.entrance
                slide.toValue = lane.plan.exit
                slide.duration = lane.plan.crossing
                lane.layer.surfPlay(slide, Self.key, clock, at: lane.plan.start(pass))
            }
            if lane.shape.animation(forKey: "billow") == nil {
                let lean: [(CGFloat, CGFloat)] = [(1, 1), (1.05, 0.97), (1.02, 1.05), (0.97, 1.02), (1, 1)]
                let poses = lean.map { NSValue(caTransform3D: CATransform3DMakeScale($0.0, $0.1, 1)) }
                lane.shape.surfLoop("billow", "transform", poses, 83 + 11 * Double(lane.plan.index))
            }
        }
    }

    private func follow(_ moment: Double) {
        for lane in lanes {
            let pass = lane.plan.pass(at: moment)
            guard pass != lane.pass else { continue }
            lane.pass = pass
            lane.cloud = lane.plan.cloud(pass)
            lane.painted = [nil, nil, nil, nil]
            for face in lane.faces { face.contents = nil }
            lane.layer.removeAnimation(forKey: Self.key)
            if lane.cloud == nil { lane.shape.removeAnimation(forKey: "billow") }
            lift(lane)
        }
    }

    private func paint() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for lane in lanes {
            guard let cloud = lane.cloud else { continue }
            for light in Light.allCases where amounts[light.rawValue] > 0 {
                let day: Int
                switch light {
                case .day: day = 0
                case .dusk, .ember: day = evening
                case .dawn: day = morning
                }
                guard lane.painted[light.rawValue] != day else { continue }
                lane.painted[light.rawValue] = day
                let ink: SurfCloudInk
                switch light {
                case .day: ink = .day
                case .dusk: ink = .dusk(day)
                case .ember: ink = .ember(day)
                case .dawn: ink = .dawn(day)
                }
                Self.paint(cloud, ink, on: lane.faces[light.rawValue])
            }
        }
        CATransaction.commit()
    }

    private static func paint(_ cloud: SurfCloud, _ ink: SurfCloudInk, on face: CALayer) {
        let w = cloud.width
        // Keep the bitmap close to the painted bank. A thin streak otherwise
        // blends as much empty sky each frame as a towering cloud. The bounds
        // include the soft edges and keep the cloud's local origin unchanged.
        let vertical: ClosedRange<CGFloat>
        switch cloud.kind {
        case .cumulus: vertical = -0.52...0.04
        case .bars: vertical = -0.19...0.19
        case .feather: vertical = -0.2...0.21
        case .mackerel: vertical = -0.25...0.25
        }
        let frame = CGRect(x: -0.62 * w - 20, y: vertical.lowerBound * w - 12,
                           width: 1.24 * w + 40, height: (vertical.upperBound - vertical.lowerBound) * w + 24)
        // Soft edges hide the scale of the high cloud. Cumulus needs a little more.
        SurfPaint.render(face, in: frame.integral, scale: cloud.kind == .cumulus ? 1.5 : 1) { p in
            // The same throw for every light, so all four are one cloud.
            var dice = cloud.dice
            switch cloud.kind {
            case .cumulus: p.cumulus(w, &dice, ink)
            case .bars: p.bars(w, &dice, ink)
            case .feather: p.feather(w, &dice, ink)
            case .mackerel: p.mackerel(w, &dice, ink)
            }
        }
    }
}

// MARK: Painting

private extension SurfPaint {
    /// Piled lobes with smaller ones around their shoulders, shaded on the side
    /// away from the light, over one flat base.
    func cumulus(_ width: CGFloat, _ dice: inout SurfChance, _ ink: SurfCloudInk) {
        let tall = width * dice.within(0.11...0.27)
        let peak = dice.within(0.25...0.75)
        let apart = dice.within(0.24...0.4)
        let second = peak < 0.5 ? peak + apart : peak - apart
        let lobes = dice.count(7...10)
        var puffs: [(x: CGFloat, y: CGFloat, r: CGFloat)] = []
        for i in 0..<lobes {
            let u = (CGFloat(i) + dice.within(0.2...0.8)) / CGFloat(lobes)
            let main: CGFloat = exp(-16 * (u - peak) * (u - peak))
            let side: CGFloat = 0.6 * exp(-30 * (u - second) * (u - second))
            let rise = max(main, side)
            let r = width * (0.036 + 0.052 * rise) * dice.within(0.8...1.25)
            let x = (u - 0.5) * width * 0.84
            let y = -(r * 0.5 + tall * rise * dice.within(0.5...0.82))
            smear(x, y * 0.42, r * 1.92, max(r, -y * 0.78), tint: ink.body, opacity: 0.6)
            puffs.append((x, y, r))
            let buds = dice.count(4...7)
            for _ in 0..<buds {
                let angle = CGFloat.pi * dice.within(1.02...1.98)
                let reach = r * dice.within(0.6...1.04)
                let bud = r * dice.within(0.26...0.6)
                puffs.append((x + reach * cos(angle), y + reach * 0.84 * sin(angle), bud))
            }
        }
        let away: CGFloat = ink.below ? -1 : 1
        for q in puffs {
            puff(q.x + q.r * 0.12, q.y + away * q.r * 0.2, radius: q.r * 1.1, tint: ink.shade, opacity: 0.34)
        }
        for q in puffs { puff(q.x, q.y, radius: q.r * 1.12, tint: ink.body, opacity: 0.54) }
        for q in puffs {
            puff(q.x - q.r * 0.17, q.y - away * q.r * 0.27, radius: q.r * 0.74, tint: ink.lit, opacity: 0.34)
        }
        flatten(at: -width * 0.008, soft: width * 0.022)

        // The base is level but never a ruled line.
        for _ in 0..<5 {
            let x = width * dice.within(-0.36...0.36), reach = width * dice.within(0.07...0.2)
            let y = -width * dice.within(0.0...0.022)
            smear(x, y, reach, width * dice.within(0.011...0.024), tint: ink.below ? ink.lit : ink.shade,
                  opacity: dice.within(0.26...0.56))
        }
        for _ in 0..<4 {
            let x = width * dice.within(-0.42...0.38), reach = width * dice.within(0.04...0.1)
            sliver(CGPoint(x: x - reach, y: 0), CGPoint(x: x, y: width * dice.within(-0.016...0.012)),
                   CGPoint(x: x + reach, y: -width * 0.004), width * 0.006, ink.below ? ink.rim : ink.body, 0.42)
        }
    }

    /// Long layered cloud. Each bar is a few uneven lengths, lit in places rather
    /// than along one repeated curve.
    func bars(_ width: CGFloat, _ dice: inout SurfChance, _ ink: SurfCloudInk) {
        let rows = dice.count(4...7)
        let lit: CGFloat = ink.below ? 1 : -1
        for i in 0..<rows {
            let level = CGFloat(i) / CGFloat(rows - 1) - 0.5
            let w = width * dice.within(0.32...0.88)
            let x = (width - w) * dice.within(-0.42...0.42)
            let y = level * width * 0.17 + dice.within(-3...3)
            let h = w * dice.within(0.02...0.044)
            let lengths = dice.count(4...7)
            for _ in 0..<lengths {
                let cx = x + w * dice.within(-0.29...0.29)
                smear(cx, y + h * dice.within(-0.6...0.4), w * dice.within(0.1...0.22), h * dice.within(0.8...1.7),
                      tint: ink.body, opacity: dice.within(0.24...0.46))
            }
            smear(x + w * dice.within(-0.2...0.2), y - lit * h * 0.8, w * 0.24, h * 0.9, tint: ink.shade, opacity: 0.26)
            let glints = dice.count(2...4)
            for _ in 0..<glints {
                let reach = w * dice.within(0.06...0.19)
                let cx = x + w * dice.within(-0.3...0.3)
                let cy = y + lit * h * dice.within(0.4...0.95)
                smear(cx, cy, reach, h * dice.within(0.36...0.7), tint: ink.lit, opacity: dice.within(0.34...0.66))
                let bow = h * dice.within(-0.5...0.5)
                sliver(CGPoint(x: cx - reach * 0.8, y: cy + bow * 0.4), CGPoint(x: cx + reach * 0.2, y: cy + bow),
                       CGPoint(x: cx + reach * 0.86, y: cy), dice.within(0.7...2), ink.rim, dice.within(0.14...0.36))
            }
        }
    }

    /// High ice cloud, combed out into hooked threads by a fast wind.
    func feather(_ width: CGFloat, _ dice: inout SurfChance, _ ink: SurfCloudInk) {
        let slope = dice.within(0.06...0.3)
        let hook = dice.within(-0.16...0.2)
        for _ in 0..<6 {
            smear(width * dice.within(-0.28...0.28), width * dice.within(-0.07...0.05), width * dice.within(0.12...0.26),
                  width * dice.within(0.012...0.035), tint: ink.lit, opacity: dice.within(0.08...0.18))
        }
        let threads = dice.count(26...40)
        for i in 0..<threads {
            let x = width * dice.within(-0.44...0.16)
            let long = width * dice.within(0.12...0.4)
            let y = width * dice.within(-0.05...0.08) - x * slope * 0.3
            let end = CGPoint(x: x + long, y: y - long * slope * dice.within(0.4...1))
            let bend = CGPoint(x: x + long * dice.within(0.2...0.5), y: y + long * hook * dice.within(0.4...1))
            sliver(CGPoint(x: x, y: y), bend, end, dice.within(0.5...2.2), i.isMultiple(of: 3) ? ink.rim : ink.lit,
                   dice.within(0.07...0.27))
        }
    }

    /// Wind shears a soft bank into streaks, with gaps that run across the
    /// whole bank. Regular rows of individual dots read as lights in the sky.
    func mackerel(_ width: CGFloat, _ dice: inout SurfChance, _ ink: SurfCloudInk) {
        let folds = dice.count(4...7)
        let lean = dice.within(-0.11...0.11)
        let channel = dice.count(0...900)
        let away: CGFloat = ink.below ? -1 : 1
        for row in 0..<folds {
            let near = 1 - CGFloat(row) / CGFloat(folds - 1)
            let shift = dice.within(-0.12...0.12)
            let y = width * ((0.5 - near) * 0.135 + dice.within(-0.012...0.012))
            let arch = width * dice.within(-0.024...0.025)
            let span = width * (0.65 + 0.15 * near)
            func height(_ u: CGFloat) -> CGFloat {
                y + (u - 0.5) * span * lean + arch * sin(3.2 * u)
            }
            for _ in 0..<dice.count(7...12) {
                let u = dice.unit()
                let mass = surfDrift(u * 4 + near + CGFloat(channel), 140) * sin(.pi * u)
                guard mass > 0.08 else { continue }
                let x = (u - 0.5 + shift) * span
                let center = height(u) + dice.within(-0.007...0.007) * width
                let r = width * (0.006 + 0.017 * near) * (0.45 + mass)
                let reach = width * dice.within(0.038...0.129)
                smear(x, center + away * r * 0.6, reach * 1.5, r * 2, tint: ink.shade, opacity: 0.23)
                smear(x, center, reach, r, tint: ink.body, opacity: 0.32)
                let rim = center - away * r * 0.42
                let dy = height(u + reach / span) - height(u)
                sliver(CGPoint(x: x - reach, y: rim - dy),
                       CGPoint(x: x, y: rim - away * r * 0.85),
                       CGPoint(x: x + reach * 0.73, y: rim + dy * 0.73),
                       r * dice.within(0.28...0.72), ink.lit, 0.13 + mass * 0.31)
            }
        }
    }

    /// Clear everything under a cloud's base, softly.
    func flatten(at base: CGFloat, soft: CGFloat) {
        guard let fade = CGGradient(colorsSpace: nil, colors: [surfPigment(0, 0), surfPigment(0, 1)] as CFArray,
                                    locations: nil) else { return }
        context.saveGState()
        context.setBlendMode(.destinationOut)
        context.drawLinearGradient(fade, start: CGPoint(x: 0, y: base - soft), end: CGPoint(x: 0, y: base + soft),
                                   options: [.drawsAfterEndLocation])
        context.restoreGState()
    }
}
