import AppKit
import QuartzCore

// Ethan’s “the waves at the very bottom and very top are … not believable”. A
// line of one width all the way along an edge is what gave them away: real water
// glows where light comes through a thin crest, goes dark in the trough, and only
// catches a highlight in broken lengths that keep moving. — Claude Opus 5.6

/// The edge of a wave as points that each know which way the water lies.
struct SurfEdge {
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
        guard let next = points.firstIndex(where: { $0.x > x }), next > 0 else { return points[0].y }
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
/// the long ones faster, as they do at sea. Their sum has crests of different
/// heights and spacing, never a row of matching scallops.
struct SurfSwell {
    let baseline: CGFloat
    let height: CGFloat
    /// Shrinks the wavelengths towards the horizon.
    let stretch: CGFloat
    let period: Double
    let crest: CGFloat
    let step: CGFloat
    let seed: Int

    static let frames = 72

    /// Whole turns per loop keep the speeds in proportion to √(1/length), and let
    /// the last frame meet the first. The shortest runs back off the beach.
    private static let trains: [(length: CGFloat, turns: CGFloat, share: CGFloat)] = [
        (760, 2, 0.46), (410, 3, 0.30), (233, 4, 0.16), (131, -5, 0.08)
    ]

    /// Height of the water, up, roughly −0.8 to 1.2. Crests are narrower than troughs.
    func level(_ x: CGFloat, _ phase: CGFloat) -> CGFloat {
        var lift: CGFloat = 0
        for (i, train) in Self.trains.enumerated() {
            let turns = x / (train.length * stretch) + train.turns * phase + surfNoise(seed + i, 151)
            let swing = 2 * CGFloat.pi * turns
            lift += train.share * (cos(swing) + 0.24 * cos(2 * swing))
        }
        return lift
    }

    /// The water below the line, and the light on the crests alone.
    func paths(_ phase: CGFloat, base: CGFloat) -> (face: CGPath, crest: CGPath) {
        let columns = Int((1090 / step).rounded(.up))
        var top: [CGPoint] = [], under: [CGPoint] = []
        for i in -1...(columns + 1) {
            let x = -70 + CGFloat(i) * step
            let lift = level(x, phase)
            let y = baseline - height * lift
            let light = crest * pow(surfEase(lift, 0.16, 1.05), 1.3)
            top.append(CGPoint(x: x, y: y))
            under.append(CGPoint(x: x, y: y + light))
        }
        let face = CGMutablePath()
        face.move(to: top[1])
        Self.sweep(face, top)
        face.addLine(to: CGPoint(x: face.currentPoint.x, y: base))
        face.addLine(to: CGPoint(x: top[1].x, y: base))
        face.closeSubpath()

        let shine = CGMutablePath()
        shine.move(to: top[1])
        Self.sweep(shine, top)
        let back = Array(under.reversed())
        shine.addLine(to: back[1])
        Self.sweep(shine, back)
        shine.closeSubpath()
        return (face, shine)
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
