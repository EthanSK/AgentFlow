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
