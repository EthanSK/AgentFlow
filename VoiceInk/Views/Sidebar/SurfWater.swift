import AppKit
import QuartzCore

// Ethan’s “the waves at the very bottom and very top are … not believable”. A
// line of one width all the way along an edge is what gave them away: real water
// glows where light comes through a thin crest, goes dark in the trough, and only
// catches a highlight in broken lengths that keep moving. — Claude Opus 5.6

/// The edge of a wave as points that each know which way the water lies.
struct SurfEdge {
    /// The near wave, from its trough at the left to the shoulder that breaks.
    static let shore = SurfEdge(-57, 678, [
        (127, 718, 296, 757, 507, 697), (547, 686, 583, 672, 614, 655), (756, 588, 793, 503, 990, 561)
    ], chop: { place in
        let rough: CGFloat = surfDrift(place * 8, 173) + 0.5 * surfDrift(place * 21, 174) - 0.75
        return 3.6 * rough
    })

    let points: [CGPoint]
    let normals: [CGPoint]   // unit length, into the water
    let runs: [CGFloat]      // distance along the edge
    /// The number of the curve plus the way along it, to name parts of the wave.
    let places: [CGFloat]
    private let steps: Int

    init(_ x: CGFloat, _ y: CGFloat, _ sections: [SurfCubic], steps: Int = 32,
         chop: (CGFloat) -> CGFloat = { _ in 0 }) {
        var spots = [CGPoint(x: x, y: y)]
        var marks: [CGFloat] = [0]
        var from = CGPoint(x: x, y: y)
        for (index, section) in sections.enumerated() {
            let (ax, ay, bx, by, cx, cy) = section
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps)
                let s = 1 - t
                let w0 = s * s * s, w1 = 3 * s * s * t, w2 = 3 * s * t * t, w3 = t * t * t
                let px: CGFloat = w0 * from.x + w1 * ax + w2 * bx + w3 * cx
                let py: CGFloat = w0 * from.y + w1 * ay + w2 * by + w3 * cy
                spots.append(CGPoint(x: px, y: py))
                marks.append(CGFloat(index) + t)
            }
            from = CGPoint(x: cx, y: cy)
        }
        let facing = SurfEdge.facing(spots)
        for i in spots.indices {
            let d = chop(marks[i])
            spots[i].x += facing[i].x * d
            spots[i].y += facing[i].y * d
        }
        var run: CGFloat = 0
        var lengths: [CGFloat] = [0]
        for i in spots.indices.dropFirst() {
            run += hypot(spots[i].x - spots[i - 1].x, spots[i].y - spots[i - 1].y)
            lengths.append(run)
        }
        points = spots
        normals = SurfEdge.facing(spots)
        runs = lengths
        places = marks
        self.steps = steps
    }

    private static func facing(_ spots: [CGPoint]) -> [CGPoint] {
        spots.indices.map { i in
            let a = spots[max(0, i - 1)], b = spots[min(spots.count - 1, i + 1)]
            let dx = b.x - a.x, dy = b.y - a.y
            let length = max(0.001, hypot(dx, dy))
            return CGPoint(x: -dy / length, y: dx / length)
        }
    }

    var line: CGPath {
        let path = CGMutablePath()
        path.move(to: points[0])
        SurfEdge.round(path, points)
        return path
    }

    /// Between the points and the edge itself, for things that sit on the wave.
    func spot(_ place: CGFloat) -> (point: CGPoint, normal: CGPoint) {
        let last = CGFloat(points.count - 1)
        let at = min(last - 0.001, max(0, place * CGFloat(steps)))
        let i = Int(at)
        let t = at - CGFloat(i)
        func mix(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
        return (mix(points[i], points[i + 1]), mix(normals[i], normals[i + 1]))
    }

    /// The surface below `x`, for an edge that never folds over itself.
    func level(at x: CGFloat) -> CGFloat {
        guard let next = points.firstIndex(where: { $0.x > x }) else { return points[points.count - 1].y }
        guard next > 0 else { return points[0].y }
        let a = points[next - 1], b = points[next]
        return a.y + (b.y - a.y) * (x - a.x) / max(0.001, b.x - a.x)
    }

    /// A band of changing width. Both distances run into the water, and where
    /// they meet the band is not there at all.
    func ribbon(_ outer: (Int) -> CGFloat, _ inner: (Int) -> CGFloat) -> CGPath {
        func shifted(_ i: Int, _ d: CGFloat) -> CGPoint {
            CGPoint(x: points[i].x + normals[i].x * d, y: points[i].y + normals[i].y * d)
        }
        let top = points.indices.map { shifted($0, outer($0)) }
        let bottom = points.indices.reversed().map { shifted($0, inner($0)) }
        let path = CGMutablePath()
        path.move(to: top[0])
        SurfEdge.round(path, top)
        path.addLine(to: bottom[0])
        SurfEdge.round(path, bottom)
        path.closeSubpath()
        return path
    }

    /// Carry on through these points without a corner at any of them.
    private static func round(_ path: CGMutablePath, _ spots: [CGPoint]) {
        for i in 1..<(spots.count - 1) {
            let a = spots[i], b = spots[i + 1]
            path.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
        }
        path.addLine(to: spots[spots.count - 1])
    }

    /// Light running along the crest in broken lengths. It loops only when every
    /// glint has moved a whole number of its own spacings, so there is no seam.
    func glimmer(_ phase: CGFloat, seed: Int, reach: @escaping (Int) -> CGFloat) -> CGPath {
        let turn = 2 * CGFloat.pi
        func width(_ i: Int) -> CGFloat {
            let run = runs[i]
            let slow = sin(turn * (run / 263 + phase + surfNoise(seed, 161)))
            let quick = sin(turn * (run / 97 + 2 * phase + surfNoise(seed, 162)))
            let back = sin(turn * (run / 151 - phase + surfNoise(seed, 163)))
            let light = 0.5 + 0.24 * slow + 0.17 * quick + 0.13 * back
            return reach(i) * surfEase(light, 0.28, 0.92)
        }
        return ribbon({ -0.3 * width($0) }, { 0.7 * width($0) })
    }
}

/// A line of swell seen from the beach. Several wave trains cross the same water,
/// so its crests differ in height and spacing and are never a row of matching
/// scallops.
///
/// Ethan’s “now there's like no animation. It's just still. I still want it as some
/// of my waves, like at the very bottom of the screen or at the far end”. Each long
/// wave used to take about fifteen seconds to pass and lifted the water by a few
/// points, which reads as a still picture. A set now passes every six to eight
/// seconds. Part of it runs back against the rest, as water does off a beach, so
/// crests surge, stall and sink instead of sliding along like a paper cut-out.
/// — Claude Opus 5.6
struct SurfSwell {
    /// `turns` counts the waves that pass in one loop. Whole numbers let the last
    /// frame meet the first. They run left, towards the barrel, and a negative
    /// count runs back the other way.
    private struct Train {
        let length: CGFloat
        let turns: CGFloat
        let share: CGFloat
        let start: CGFloat

        func swing(_ x: CGFloat, _ phase: CGFloat) -> CGFloat {
            2 * CGFloat.pi * (x / length + turns * phase + start)
        }
    }

    /// One moment of the water: all of it, the light passing through the top of a
    /// crest, and the glint along it. Only the rows that ask for light have any. The
    /// glow is a deep layer under a shallow one, so it fades instead of ending in a line.
    struct Frame {
        let face: CGPath
        let glow: [CGPath]
        let crest: CGPath?
    }

    let baseline: CGFloat
    let height: CGFloat
    let period: Double
    let seed: Int
    private let crest: CGFloat
    private let glow: CGFloat
    private enum Motion {
        case crossing([Train])
        case rolling(spacing: CGFloat)
    }
    private let motion: Motion
    private let banking: CGFloat
    /// The light on a crest is thicker in some places than others.
    private let columns: [(x: CGFloat, torn: CGFloat)]

    /// Close enough together that the shortest train still turns smoothly.
    static let frames = 108
    /// Every moment of one loop. The last is the first again.
    static let phases: [CGFloat] = (0...frames).map { CGFloat($0 % frames) / CGFloat(frames) }

    /// `stretch` shrinks the waves towards the horizon. They keep nearly the same
    /// rhythm there, so distant ones also cross more slowly. `span` is the water that
    /// can be seen; nothing is worth drawing behind the breaking waves.
    init(baseline: CGFloat, height: CGFloat, stretch: CGFloat, period: Double, crest: CGFloat = 0,
         glow: CGFloat = 0, step: CGFloat, seed: Int, banking: CGFloat = 0,
         rollingSpacing: CGFloat? = nil, span: ClosedRange<CGFloat> = -70...1020) {
        self.baseline = baseline
        self.height = height
        self.period = period
        self.seed = seed
        self.crest = crest
        self.glow = glow
        self.banking = banking
        let sets: [(length: CGFloat, turns: CGFloat, share: CGFloat)] = [
            (620, 5, 0.42), (365, 7, 0.22), (480, -6, 0.22), (205, 9, 0.14)
        ]
        if let rollingSpacing {
            motion = .rolling(spacing: rollingSpacing)
        } else {
            motion = .crossing(sets.enumerated().map { index, set in
                Train(length: set.length * stretch, turns: set.turns, share: set.share,
                      start: surfNoise(seed + index, 151))
            })
        }
        let count = Int(((span.upperBound - span.lowerBound) / step).rounded(.up))
        columns = (-1...(count + 1)).map { index in
            let x: CGFloat = span.lowerBound + CGFloat(index) * step
            return (x, 0.55 + 0.8 * surfDrift(x / (64 * stretch), 183))
        }
    }

    // Ethan’s “old waves at the front and back”. Use the original rolling
    // profile from a9b17c80 with today's bank, foam and light. The small
    // crossing wave overtakes the larger one once per loop. — GPT-6.3 Astra
    private func roll(_ x: CGFloat, _ phase: CGFloat, spacing: CGFloat) -> (lift: CGFloat, pull: CGFloat) {
        let wave = x / spacing * 2 * .pi
        let angle = 2 * CGFloat.pi * phase
        let turn = wave + angle * 3 + 0.42 * sin(0.61 * wave + angle)
        let energy = 0.79 + 0.21 * cos(0.37 * wave + angle * 2)
        let ripple = wave * 1.46 + angle * 4
        let shape = sin(turn) + 0.28 * cos(2 * turn + 0.55)
        return (-(energy * shape + 0.25 * sin(ripple)),
                -(energy * cos(turn) + 0.25 * cos(ripple)) / 1.25)
    }

    /// Upward displacement in units of wave height.
    func level(_ x: CGFloat, _ phase: CGFloat) -> CGFloat {
        let trains: [Train]
        switch motion {
        case .rolling(let spacing): return roll(x, phase, spacing: spacing).lift
        case .crossing(let set): trains = set
        }
        var lift: CGFloat = 0
        for train in trains {
            let swing = train.swing(x, phase)
            lift += train.share * (cos(swing) + 0.24 * cos(2 * swing))
        }
        return lift
    }

    /// How far the water here has been pulled to one side, from −1 to 1. It goes
    /// round rather than along: forward with each crest and back with the trough.
    func pull(_ x: CGFloat, _ phase: CGFloat) -> CGFloat {
        let trains: [Train]
        switch motion {
        case .rolling(let spacing): return roll(x, phase, spacing: spacing).pull
        case .crossing(let set): trains = set
        }
        var shift: CGFloat = 0
        for train in trains { shift -= train.share * sin(train.swing(x, phase)) }
        return shift
    }

    /// Real water moves as far sideways as it does up. A little more than that is
    /// what makes the back and forth easy to see.
    private static let surge: CGFloat = 1.8

    // At the foot of the wave the swell banks up the same wall as the
    // painted currents. Far out it stays level. Use one surface for both
    // the moving edge and the direction and height of the foam it carries.
    func restHeight(_ x: CGFloat) -> CGFloat {
        guard banking > 0 else { return baseline }
        let shore = SurfEdge.shore
        let edge = shore.level(at: x)
        return baseline + banking * (edge - 724)
    }

    /// Where something floating `depth` below the edge has been carried, leaning with
    /// the slope beneath it.
    func carry(_ x: CGFloat, depth: CGFloat, _ phase: CGFloat) -> CATransform3D {
        let place: CGFloat = x + Self.surge * height * pull(x, phase)
        func surface(_ x: CGFloat) -> CGFloat { restHeight(x) - height * level(x, phase) }
        let y = surface(place) + depth
        let slope = (surface(place + 9) - surface(place - 9)) / 18
        return CATransform3DRotate(CATransform3DMakeTranslation(place, y, 0), atan(slope), 0, 0, 1)
    }

    /// The same pull on light lying flat on the sea. It is only ever sideways, so no
    /// glint is lifted over the horizon.
    func sway(at x: CGFloat) -> CAKeyframeAnimation {
        let clip = CAKeyframeAnimation(keyPath: "position.x")
        clip.values = Self.phases.map { Self.surge * height * pull(x, $0) }
        clip.duration = period
        clip.repeatCount = .infinity
        return clip
    }

    func paths(_ phase: CGFloat, base: CGFloat) -> Frame {
        let lifts = columns.map { level($0.x, phase) }
        let top = columns.indices.map { CGPoint(x: columns[$0].x, y: restHeight(columns[$0].x) - height * lifts[$0]) }
        /// Light hanging from the edge: none in a trough, deepest under the highest water.
        func lit(_ reach: CGFloat, from trough: CGFloat, to peak: CGFloat) -> CGPath {
            let under = columns.indices.map { i -> CGPoint in
                let depth: CGFloat = reach * columns[i].torn * pow(surfEase(lifts[i], trough, peak), 1.3)
                return CGPoint(x: top[i].x, y: top[i].y + depth)
            }
            return Self.band(top, under)
        }
        let face = CGMutablePath()
        face.move(to: top[1])
        Self.sweep(face, top)
        face.addLine(to: CGPoint(x: face.currentPoint.x, y: base))
        face.addLine(to: CGPoint(x: top[1].x, y: base))
        face.closeSubpath()
        if case .rolling = motion {
            // A slim continuous lip and a few short wakes, as on the original
            // wave. Taper them around the bank without another animation clock.
            let lip = top.indices.map { i in
                let width = crest * (0.35 + 0.65 * surfEase(lifts[i], -0.6, 0.85))
                return CGPoint(x: top[i].x, y: top[i].y + width)
            }
            let foam = CGMutablePath()
            foam.addPath(Self.band(top, lip))
            let wake = top.indices.map { i in
                CGPoint(x: top[i].x, y: top[i].y + height * 0.32 + 2)
            }
            let trail = wake.indices.map { i in
                let sparkle = surfEase(lifts[i] * columns[i].torn, 0.42, 1.28)
                return CGPoint(x: wake[i].x, y: wake[i].y + 1.2 * sparkle)
            }
            foam.addPath(Self.band(wake, trail))
            return Frame(face: face, glow: [lit(glow, from: -0.6, to: 0.9)], crest: foam)
        }
        // Broken, receding reflections follow the *same* moving surface.
        // Several small ribbons can share a layer and its existing path clock.
        func brokenLight() -> CGPath {
            let path = CGMutablePath()
            path.addPath(lit(crest, from: 0.12, to: 0.9))
            for row in 1...2 {
                let drift = CGFloat(row) * 13
                let above = top.indices.map { i -> CGPoint in
                    let spread = surfDrift(columns[i].x / (height * 3) + drift, 208)
                    let y = top[i].y + height * (CGFloat(row) * 0.42 + spread * 0.38)
                    return CGPoint(x: top[i].x, y: y)
                }
                let below = top.indices.map { i -> CGPoint in
                    let grain = surfDrift(columns[i].x / (height * 1.9) + drift, 207)
                    let energy = surfEase(lifts[i] + grain, 0.55, 1.36)
                    return CGPoint(x: top[i].x, y: above[i].y + 0.45 * crest * energy)
                }
                path.addPath(Self.band(above, below))
            }
            return path
        }
        let tiers: [CGFloat] = glow > 0 ? [glow, 0.42 * glow] : []
        return Frame(face: face, glow: tiers.map { lit($0, from: -0.45, to: 0.85) },
                     crest: crest > 0 ? brokenLight() : nil)
    }

    private static func band(_ top: [CGPoint], _ under: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.move(to: top[1])
        sweep(path, top)
        let back = Array(under.reversed())
        path.addLine(to: back[1])
        sweep(path, back)
        path.closeSubpath()
        return path
    }

    /// A smooth curve through every point but the first and last, which only aim it.
    private static func sweep(_ path: CGMutablePath, _ p: [CGPoint]) {
        for i in 1..<(p.count - 2) {
            let a = p[i - 1], b = p[i], c = p[i + 1], d = p[i + 2]
            path.addCurve(to: c, control1: CGPoint(x: b.x + (c.x - a.x) / 6, y: b.y + (c.y - a.y) / 6),
                          control2: CGPoint(x: c.x - (d.x - b.x) / 6, y: c.y - (d.y - b.y) / 6))
        }
    }
}

/// The two edges of the sea, furthest first. Waves are longer and cross faster the
/// nearer they are. No two loops are the same length, so the rows never line up the
/// same way twice in a sitting.
extension SurfSwell {
    /// Sets still far out. They only just break the line of the horizon.
    static let horizon = SurfSwell(baseline: 580.5, height: 4, stretch: 0.2, period: 41, step: 6, seed: 11,
                                   span: offshore)
    /// Low enough that no crest climbs behind the hull of a boat further out.
    static let outside = SurfSwell(baseline: 593, height: 5.6, stretch: 0.33, period: 38, crest: 1.7, step: 8,
                                   seed: 21, span: offshore)
    /// Keep the roll of “the one further back” lower and smaller. Its foam follows
    /// this same surface, independently of the wave up front. — GPT-6.3 Astra
    static let inside = SurfSwell(baseline: 617, height: 8.5, stretch: 0.52, period: 13.7, crest: 1.35, glow: 3.4,
                                  step: 10, seed: 31, rollingSpacing: 286, span: offshore)
    /// Across the bottom of the window. Its deepest trough stays just in view, so there
    /// is always an edge there to watch.
    static let near = SurfSwell(baseline: 744, height: 18, stretch: 1, period: 32, crest: 2.6, glow: 22, step: 14,
                                seed: 40, banking: 0.26)
    /// Closest of all. Only its crests rise into the window.
    static let nearest = SurfSwell(baseline: 761, height: 23, stretch: 1.3, period: 9.1, crest: 2, glow: 7.6,
                                   step: 14, seed: 50, banking: 0.12, rollingSpacing: 382)

    static let all = [horizon, outside, inside, near, nearest]

    /// Open sea shows between the barrel and the far shoulder. The rest is behind them.
    private static let offshore: ClosedRange<CGFloat> = 70...890
}

extension SurfPaint {
    /// A thread that thins to nothing at both ends.
    func sliver(_ a: CGPoint, _ bend: CGPoint, _ b: CGPoint, _ width: CGFloat, _ color: UInt32, _ opacity: CGFloat) {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = max(0.001, hypot(dx, dy))
        let nx = -dy / length * width, ny = dx / length * width
        let path = CGMutablePath()
        path.move(to: a)
        path.addQuadCurve(to: b, control: CGPoint(x: bend.x + nx, y: bend.y + ny))
        path.addQuadCurve(to: a, control: CGPoint(x: bend.x - nx, y: bend.y - ny))
        path.closeSubpath()
        fill(path, color, opacity)
    }

    /// Water drawn along a curve: it swells, thins and ends in a point.
    func flow(_ x: CGFloat, _ y: CGFloat, _ sections: SurfCubic..., tint: UInt32, opacity: CGFloat,
              width: CGFloat, seed: Int) {
        let edge = SurfEdge(x, y, sections, steps: 18)
        let last = CGFloat(edge.points.count - 1)
        func half(_ i: Int) -> CGFloat {
            let t = CGFloat(i) / last
            let swell = 0.3 + 1.15 * surfDrift(edge.runs[i] / 64 + CGFloat(seed) * 3.7, 152)
            return 0.5 * width * swell * pow(max(0, sin(CGFloat.pi * t)), 0.6)
        }
        fill(edge.ribbon({ -half($0) }, half), tint, opacity)
    }

    /// Foam sliding down a breaking shoulder: a torn white crest, tongues of
    /// different lengths running back into the face, and gaps where it opens.
    /// `amount` says how much of the edge is breaking at each x.
    func whitewater(_ edge: SurfEdge, from start: CGFloat, to end: CGFloat,
                    amount: @escaping (CGFloat) -> CGFloat) {
        func share(_ i: Int) -> CGFloat { amount(edge.points[i].x) }
        // Its own shadow first, to give it some thickness.
        fill(edge.ribbon({ _ in 0 }, { 36 * share($0) * (0.5 + 0.9 * surfDrift(edge.runs[$0] / 41, 155)) }),
             0x0B6E96, 0.26)
        fill(edge.ribbon({ _ in 0 }, { 23 * share($0) * (0.4 + 1.1 * surfDrift(edge.runs[$0] / 29, 156)) }),
             0xB9FFF0, 0.5)
        fill(edge.ribbon({ _ in 0 }, { 12 * share($0) * (0.25 + 1.4 * surfDrift(edge.runs[$0] / 17, 157)) }),
             0xF6FFFB, 0.92)

        /// Down the face, leaning back the way the wave has come.
        func along(_ spot: (point: CGPoint, normal: CGPoint), down: CGFloat, back: CGFloat) -> CGPoint {
            CGPoint(x: spot.point.x + spot.normal.x * down - spot.normal.y * back,
                    y: spot.point.y + spot.normal.y * down + spot.normal.x * back)
        }
        for i in 0..<70 {
            let spot = edge.spot(start + (end - start) * surfNoise(i, 158))
            let weight = amount(spot.point.x)
            guard weight > 0.04 else { continue }
            // Rounded eddies stretch out in the direction of the current.
            // Shorter streaks of the same foam linger behind their tips.
            let length = (6 + 31 * pow(surfNoise(i, 159), 1.8)) * weight
            let half = (2.6 + 7.2 * surfNoise(i, 160)) * (0.4 + 0.6 * weight)
            let lean = length * (0.62 + 1.02 * surfNoise(i, 164))
            let tongue = CGMutablePath()
            tongue.move(to: along(spot, down: 0.5, back: half))
            tongue.addCurve(to: along(spot, down: length, back: lean),
                            control1: along(spot, down: length * 0.58, back: half + lean * 0.24),
                            control2: along(spot, down: length * 1.06, back: lean + half))
            tongue.addCurve(to: along(spot, down: 0.5, back: -half),
                            control1: along(spot, down: length * 0.9, back: lean - half),
                            control2: along(spot, down: length * 0.46, back: lean * 0.18 - half))
            tongue.closeSubpath()
            fill(tongue, 0xF3FFFB, 0.28 + 0.36 * surfNoise(i, 165))
            let end = along(spot, down: length + 1.7, back: lean + half * 0.7)
            smear(end.x, end.y, half * 1.65, half * 0.6, tint: 0xDEFFF4, opacity: 0.44)
        }
        for i in 0..<46 {
            let spot = edge.spot(start + (end - start) * surfNoise(i, 166))
            let weight = amount(spot.point.x)
            guard weight > 0.3 else { continue }
            let down = (3 + 24 * surfNoise(i, 167)) * weight, long = 2.4 + 8 * surfNoise(i, 168)
            sliver(along(spot, down: down, back: down * 0.5 - long * 0.4),
                   along(spot, down: down + long * 0.35, back: down * 0.5 + long * 0.3),
                   along(spot, down: down + long * 0.8, back: down * 0.5 + long),
                   0.6 + 1.5 * surfNoise(i, 169), 0x3FC3CE, 0.36)
        }
        // A little fine spray over the top. Most of it hugs the crest.
        for i in 0..<64 {
            let spot = edge.spot(start + (end - start) * surfNoise(i, 170))
            let weight = amount(spot.point.x)
            guard weight > 0.2 else { continue }
            let away = 0.5 + 15 * pow(surfNoise(i, 171), 2.6)
            let mist = along(spot, down: -away, back: away * 0.8)
            disk(mist.x, mist.y, radius: 0.3 + 1.05 * pow(surfNoise(i, 172), 2), 0xF6FFFC,
                 (0.8 - 0.03 * away) * weight)
        }
    }
}

extension CGMutablePath {
    /// A loose patch of foam around the origin: a few thin threads, no outline.
    static func surfFoam(seed: Int, size: CGFloat) -> CGPath {
        let patch = CGMutablePath()
        for i in 0..<7 {
            let thread = seed * 7 + i
            let x: CGFloat = 62 * (surfNoise(thread, 184) - 0.5)
            let y: CGFloat = 8 * (surfNoise(thread, 185) - 0.5)
            let reach: CGFloat = 4 + 15 * pow(surfNoise(thread, 186), 2)
            let thickness: CGFloat = 0.5 + 0.9 * surfNoise(thread, 187)
            patch.addRipple(x * size, y * size, reach * size, thickness * size)
        }
        return patch
    }

    /// A glint tapered at both ends, centred on `x`.
    func addRipple(_ x: CGFloat, _ y: CGFloat, _ reach: CGFloat, _ thickness: CGFloat, slope: CGFloat = 0) {
        let rise = reach * slope
        let end = CGPoint(x: x + reach, y: y + rise), start = CGPoint(x: x - reach, y: y - rise)
        move(to: start)
        addQuadCurve(to: end, control: CGPoint(x: x, y: y - 2 * thickness))
        addQuadCurve(to: start, control: CGPoint(x: x, y: y + 2 * thickness))
        closeSubpath()
    }
}

extension CALayer {
    /// Play a clip that belongs to a moment of the day. One that has already
    /// begun is joined where it would be by now.
    func surfPlay(_ clip: CAAnimation, _ key: String, _ clock: SurfClock, at moment: Double) {
        clip.beginTime = convertTime(clock.time(of: moment), from: nil)
        add(clip, forKey: key)
    }

    /// End a change of hour that is still easing. A glide lasts until the next
    /// minute, and would otherwise hide an immediate change underneath it. These
    /// are Core Animation's own keys, so every loop in the scene carries on.
    func surfArrive() {
        for key in ["position", "transform", "opacity", "colors", "locations", "fillColor", "strokeColor"] {
            removeAnimation(forKey: key)
        }
        for child in sublayers ?? [] { child.surfArrive() }
    }
}
