import CoreGraphics
import Foundation

/// In wave coordinates Y increases downwards. All the water leaving the
/// board shares gravity. Air drag shortens the travel of finer spray.
/// These trajectories are sampled once, never simulated on a timer. — GPT-6.3 Astra
struct SurfFlight {
    let delay: CGFloat
    let reach: CGFloat
    let height: CGFloat
    let radius: CGFloat
    let slope: CGFloat

    var duration: CGFloat { sqrt(8 * height / 1950) }

    func point(_ u: CGFloat) -> CGPoint {
        let drag = 0.52 / (1 + radius)
        let x = reach * u * (1 + drag * (1 - u))
        return CGPoint(x: x, y: x * slope - 4 * height * u * (1 - u))
    }
}

/// A sheet of turquoise water below the breaking white edge. Each stroke
/// keeps the same path elements even when dry so Core Animation can interpolate
/// between samples without popping or joining unrelated droplets. — GPT-6.3 Astra
struct SurfSpray {
    static let settle: CGFloat = 0.17
    let water = CGMutablePath()
    let foam = CGMutablePath()
    let drops = CGMutablePath()

    private func bead(_ point: CGPoint, _ radius: CGFloat, _ aspect: CGFloat = 1) {
        let x = radius * aspect
        let y = radius / aspect
        drops.addEllipse(in: CGRect(x: point.x - x, y: point.y - y, width: 2 * x, height: 2 * y))
    }

    // Curve both edges of the sheet through the same flight as its tip.
    // The trailing edge peels away first, leaving the beads in free flight. — GPT-6.3 Astra
    private func ribbon(_ path: CGMutablePath, _ flight: SurfFlight, from a: CGFloat, to b: CGFloat,
                        width: CGFloat) {
        let root = flight.point(a)
        let tip = flight.point(b)
        let mid = flight.point((a + b) * 0.5)
        let x = 2 * mid.x - 0.5 * (root.x + tip.x)
        let y = 2 * mid.y - 0.5 * (root.y + tip.y)
        path.move(to: root)
        path.addQuadCurve(to: tip, control: CGPoint(x: x, y: y - width))
        path.addQuadCurve(to: root, control: CGPoint(x: x, y: y + width))
        path.closeSubpath()
    }

    /// Short, continually shedding stream at the back foot. Keep the water
    /// shallow even when the board points straight up off the lip. — GPT-6.3 Astra
    static func rail(phase: CGFloat, direction: CGFloat, slope: CGFloat, load: CGFloat) -> SurfSpray {
        let spray = SurfSpray()
        for i in 0..<38 {
            let cycle = phase * 11 + surfNoise(i, 20)
            let age = cycle - floor(cycle)
            let length = (70 + 102 * surfNoise(i, 21)) * (0.75 + 0.25 * load)
            let arc = SurfFlight(delay: 0, reach: -direction * length,
                                 height: (3 + 30 * surfNoise(i, 22)) * load,
                                 radius: 0.8 + 1.5 * surfNoise(i, 23), slope: slope)
            if i < 8 {
                let tip = 0.56 + 0.26 * sin(2 * .pi * cycle)
                spray.ribbon(spray.water, arc, from: 0, to: tip, width: 4 + 6 * surfNoise(i, 4))
                spray.ribbon(spray.foam, arc, from: 0, to: tip * 0.95, width: 1 + 3 * surfNoise(i, 3))
            }
            // A dry interval straddles the wrap, avoiding a flying speck
            // between a spent drop and its successor at the board.
            let radius = arc.radius * min(1, max(0, min(age, 1 - age) * 12 - 1.6))
            spray.bead(arc.point(age), radius)
        }
        return spray
    }

    /// Staggered jets at a bottom turn, take-off, re-entry or cutback.
    /// The water spreads out along the face as it lands. — GPT-6.3 Astra
    init(flights: [SurfFlight], age: CGFloat) {
        for (i, arc) in flights.enumerated() {
            let elapsed = age - arc.delay
            let u = min(1, max(0, elapsed / arc.duration))
            let wet = u == 1 ? 0 : sin(u * .pi)
            if i < 24 {
                let peel = max(0, (u - 0.32) * 1.67)
                let start = min(u, peel)
                let fragment = max(0, min(1, (0.64 - u) * 4))
                let width = (6 + 16 * surfNoise(i, 1)) * wet * fragment
                ribbon(water, arc, from: start, to: u, width: width)
                ribbon(foam, arc, from: min(u, start + 0.04), to: u, width: width * 0.44)
            }
            let radius = arc.radius * min(1, 5 * wet)
            let tail = max(0, u - 0.053 * abs(1 - 2 * u))
            ribbon(foam, arc, from: tail, to: u, width: radius * 1.18)
            bead(arc.point(u), radius)

            if i.isMultiple(of: 3) {
                let splash = min(1, max(0, (elapsed - arc.duration) / Self.settle))
                let hit = arc.point(1)
                let ripple = splash == 1 ? 0 : sin(.pi * splash)
                bead(hit, 2.6 * ripple, 1 + 7 * splash)
                bead(CGPoint(x: hit.x + 0.07 * arc.reach * splash, y: hit.y - 9 * ripple),
                     1.45 * ripple)
            }
        }
    }

    private init() {}
}

/// The board pushes out a low skirt, a narrower high plume and a few
/// leading drops. A hard landing also throws water off the other rail. — GPT-6.3 Astra
struct SurfImpact {
    let knot: Int
    let reach: CGFloat
    let lift: CGFloat
    let slope: CGFloat
    var landing = false

    static let ride = [
        SurfImpact(knot: 2, reach: -166, lift: 78, slope: 0.10),
        SurfImpact(knot: 6, reach: -202, lift: 131, slope: -0.32),
        SurfImpact(knot: 10, reach: 184, lift: 118, slope: -0.12, landing: true),
        SurfImpact(knot: 17, reach: -148, lift: 98, slope: 0.06)
    ]

    func flights() -> [SurfFlight] {
        (0..<102).map { i in
            let seed = i + 97 * knot
            let fine = i >= 24
            let angle = surfNoise(seed, 6)
            let power = (fine ? 0.35 : 0.53) + (fine ? 0.81 : 0.39) * surfNoise(seed, 5)
            let reverse = landing && i.isMultiple(of: 5)
            let span = (1 - angle * angle * 0.49) * power
            let rise = (0.12 + 0.88 * angle) * (0.62 + 0.49 * surfNoise(seed, 29))
            return SurfFlight(delay: surfNoise(seed, 8) * (fine ? 0.19 : 0.09),
                              reach: reach * span * (reverse ? -0.54 : 1),
                              height: lift * rise * (reverse ? 0.37 : 1),
                              radius: (fine ? 0.52 : 1.7) + 1.85 * surfNoise(seed, 2), slope: slope)
        }
    }
}

/// One cross-section of Ethan’s wave. The lip pitches forward before the
/// heaviest water falls. Its inner edge trails the glassy outside. — GPT-6.3 Astra
struct BreakerFrame {
    let sheet = CGMutablePath()
    let foam = CGMutablePath()
    /// Water showing between the strands of falling foam.
    let lace = CGMutablePath()
    let streaks = CGMutablePath()
    let spray = CGMutablePath()
    let wash = CGMutablePath()

    static let samples = 108

    /// A drop drawn out along its own path. Round ones read as beads.
    private func drop(_ path: CGMutablePath, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ length: CGFloat,
                      along angle: CGFloat) {
        let turn = CGAffineTransform(translationX: x, y: y).rotated(by: angle)
        path.addEllipse(in: CGRect(x: -length, y: -width, width: 2 * length, height: 2 * width), transform: turn)
    }

    init(phase: CGFloat) {
        let a = 2 * CGFloat.pi * phase
        let push = 19 * sin(2*a) + 9 * sin(3*a + 0.7)
        let fall = 0.5 + 0.5 * sin(2*a - 1.1)
        let tip = CGPoint(x: 273 + push, y: 524 + 62 * fall * fall + 9 * sin(3*a - 0.5))
        let lip = 391 - 9 * sin(2*a + 0.6) - 4 * cos(3*a)
        let shoulder = 306 + push
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        sheet.move(to: point(-25, 514))
        sheet.addCurve(to: point(225, lip + 26), control1: point(47, lip + 5), control2: point(144, lip - 18))
        sheet.addCurve(to: tip, control1: point(shoulder, lip + 64), control2: point(shoulder, 500 + 51 * fall))
        sheet.addCurve(to: point(240, 466), control1: point(tip.x + 7, tip.y - 26), control2: point(262, 491))
        let tongue = point(227 + 0.48 * push, 522 + 24 * sin(2*a - 1.6))
        sheet.addQuadCurve(to: tongue, control: point(259 + push, 498))
        sheet.addCurve(to: point(51, 511), control1: point(237, 444), control2: point(116, 427))
        sheet.addQuadCurve(to: point(92, 450), control: point(63, 473))
        sheet.closeSubpath()

        foam.move(to: point(-22, 500))
        foam.addCurve(to: point(218, lip + 23), control1: point(47, lip), control2: point(148, lip - 15))
        foam.addCurve(to: point(tip.x + 6, tip.y - 9),
                      control1: point(shoulder + 12, lip + 66), control2: point(shoulder - 4, 504 + 47 * fall))
        foam.addCurve(to: point(60, 458), control1: point(283 + push, 442), control2: point(169, 391))
        foam.addQuadCurve(to: point(103, lip + 23), control: point(80, 432))
        foam.closeSubpath()

        // Travel around the barrel rather than sliding a single texture.
        // Each strand thins to zero for at least one sample on either
        // side of its wrap, so two successive strands never join in air.
        func progress(_ i: Int, turns: Int) -> (CGFloat, CGFloat) {
            let f = (phase * CGFloat(turns) + surfNoise(i, 78)).truncatingRemainder(dividingBy: 1)
            let width = min(1, max(0, (min(f, 1-f) - CGFloat(turns) / CGFloat(Self.samples)) * 9))
            return (f, width)
        }
        for i in 0..<26 {
            let (u, weight) = progress(i, turns: 3 + i % 3)
            let r = surfNoise(i, 36)
            let angle = -2.9 + 3.3 * u
            let radius = 126 - r * 30
            func curl(_ theta: CGFloat, _ offset: CGFloat) -> CGPoint {
                let x = 155 + (radius + offset)*cos(theta) + push * u * u
                let y = 516 + (radius + offset)*sin(theta) + (lip - 391) * (1-u) + 46 * fall * pow(u, 4)
                return point(x, y)
            }
            let ink = i.isMultiple(of: 3) ? streaks : foam
            let reach = 0.12 + 0.41 * surfNoise(i, 15)
            let start = curl(angle - reach, 0)
            ink.move(to: start)
            ink.addQuadCurve(to: curl(angle + reach, 0), control: curl(angle, radius * (1/cos(reach)-1) + 7 * weight))
            ink.addQuadCurve(to: start, control: curl(angle, radius * (1/cos(reach)-1) - 4 * weight))
            ink.closeSubpath()
            guard i < 20 else { continue }
            // Thinner than the foam strand beside it and a little behind, so the
            // white sheet opens and closes as it comes over.
            let gap = -7 - 19 * surfNoise(i, 37)
            let span = reach * 0.62
            let bow = (radius + gap) * (1 / cos(span) - 1) + gap
            let trailing = angle - 0.09
            let opening = curl(trailing - span, gap)
            let half = (0.8 + 1.9 * surfNoise(i, 38)) * weight
            lace.move(to: opening)
            lace.addQuadCurve(to: curl(trailing + span, gap), control: curl(trailing, bow + half))
            lace.addQuadCurve(to: opening, control: curl(trailing, bow - half))
            lace.closeSubpath()
        }
        for i in 0..<115 {
            let (u, weight) = progress(100 + i, turns: 5 + i % 5)
            let seed = surfNoise(i, 53)
            // Mostly mist, with a few drops heavy enough to follow.
            let radius = (0.36 + 1.9 * pow(surfNoise(i, 20), 2.2)) * weight
            if i < 44 {
                // Torn off the crest and drawn out downwind.
                let origin = 61 + 213 * seed
                let blown = 27 + 54 * surfNoise(i, 31), lift = 31 + 137 * surfNoise(i, 32)
                let x = origin - blown * u
                let y = lip + 10 + 0.004 * pow(origin - 147, 2) - lift * u * (1 - u)
                let heading = atan2(-lift * (1 - 2 * u), -blown)
                drop(spray, x, y, radius * 0.62, radius * (1.5 + 1.8 * surfNoise(i, 33)), along: heading)
            } else if i < 87 {
                // Fragments carry their release velocity down into the trough.
                let past = a - u * 2 * .pi / CGFloat(5 + i % 5)
                let x = 255 + 19 * sin(2*past) + 9 * sin(3*past + 0.7) + 37 * seed + 29 * u
                let y = 458 + 24 * seed + 41 * u + 189 * u * u
                let heading = atan2(41 + 378 * u, CGFloat(29))
                drop(spray, x, y, radius * (0.8 - 0.3 * u), radius * (1.1 + 1.7 * u), along: heading)
            } else {
                let x = 926 - 160 * seed - 96 * u
                let y = 549 + 0.0018 * pow(x - 854, 2) - (24 + 86 * seed) * u * (1-u)
                drop(wash, x, y, radius * 0.8, radius * 1.3, along: 2.8 - 0.9 * u)
            }
        }
        // The catch below the lip spreads sideways as the falling sheet
        // thickens. A little white water drifts down the opposing shoulder.
        for i in 0..<36 {
            let (u, weight) = progress(i + 300, turns: 5)
            let landing = i < 15
            let x = landing ? 286 + push + CGFloat(i - 7) * 6 + 31 * u : 930 - 246 * u
            let y = landing ? 641 + 11 * surfNoise(i, 27) : 551 + 0.003 * pow(x - 866, 2) + 18 * surfNoise(i, 31)
            let dx = (10 + surfNoise(i, 19)*31) * weight
            let dy = landing ? -2 : 0.006 * (x - 866) * dx
            let h = (2 + 5 * surfNoise(i, 14)) * weight * (landing ? 0.3 + fall : 1)
            let edge = landing ? spray : wash
            edge.move(to: point(x - dx, y - dy))
            edge.addQuadCurve(to: point(x + dx, y + dy), control: point(x, y - h))
            edge.addQuadCurve(to: point(x - dx, y - dy), control: point(x, y + h * 0.5))
            edge.closeSubpath()
        }
    }
}
