import AppKit
import QuartzCore

// Fable's entry in Ethan's “Astra and Fable selector”: the whole-window surfing
// background for Agent Flow, drawn and animated with Core Animation only.
//
// Ethan asked for “proper intense surfing, cutting the waves, woosh woosh, back
// and forth”. So the rider here never idles on one spot. She drops down the
// face, bottom-turns, snaps off the lip, cuts back across the whole window and
// rebounds off the foam, on one seamless loop. Her speed comes from the height
// on the wave (fast at the bottom, floaty at the top), her lean comes from how
// hard she is turning, and the white wake and spray are tied to the same path.
//
// How it is used: `SurfSceneView` (SurfScene.swift, owned by the shared host)
// creates one `FableSurf`, inserts `root` under its reading scrim, and calls
// `layout`, `setDark`, `start`, `carve` and `stop`. The host owns Reduce
// Motion, window visibility, page selection, the scrim and resizing.
//
// Efficiency rules this file keeps: no timers, no display links, no per-frame
// drawing on the app's CPU. Every moving thing is a Core Animation animation
// the render server plays by itself. Nothing uses a mask.
//
// Ethan then asked: “can the waves also move along and change over time so its
// interesting and different over time”. So on top of her loop the sea itself
// never sits still or repeats: two rows of distant swells roll past behind the
// crest at different speeds, the whole ocean rises, sinks and tilts on three
// slow rhythms, a glint of light runs along the crest, the sky drifts through
// four moods over a few minutes, the sun sinks and lifts, and now and then
// birds cross. Every one of those has a different length, so the picture
// takes a very long time to line up the same way twice. — Claude Fable 5.2

/// The colours of one appearance. Kept together so `setDark` swaps the whole
/// look at once and the icon's palette (pink-to-orange sky, teal-to-blue water,
/// navy rider, yellow board with a pink stripe) stays recognisable in both.
/// — Claude Fable 5.2
private struct FableSurfPalette {
    let sky: [UInt32]
    let skyEvolved: [UInt32]
    let face: [UInt32]
    let sunGlowAlpha: CGFloat
    let starAlpha: CGFloat
    let barrel: [UInt32]
    let streakAlpha: CGFloat
    /// Two further skies the slow mood cycle passes through.
    let skyMoods: [[UInt32]]
    /// Top and bottom colour of the near and the far row of distant swells.
    let nearSwell: [UInt32]
    let farSwell: [UInt32]
    let birds: UInt32

    static let night = FableSurfPalette(
        sky: [0x0A1236, 0x231A56, 0x6B2A7C, 0xD94B7F, 0xFF7E5E, 0xFFC56B],
        skyEvolved: [0x0C1640, 0x2E1B63, 0x86307F, 0xF0597A, 0xFF9457, 0xFFD27A],
        face: [0x8CFBEA, 0x2FD6D2, 0x1AA4D2, 0x1672C4, 0x134C9E, 0x102F73],
        sunGlowAlpha: 0.62, starAlpha: 0.85,
        barrel: [0x0B2E66, 0x0F5E9C], streakAlpha: 1,
        skyMoods: [[0x0B1030, 0x1F1B5A, 0x4A2C8A, 0xB0489A, 0xFF6F7D, 0xFFB36B],
                   [0x120F33, 0x3A1850, 0x8A2A66, 0xF0506A, 0xFF9A4A, 0xFFE08A]],
        nearSwell: [0x46CFE0, 0x1B7FC4], farSwell: [0x8C7BDC, 0x4463BE], birds: 0xFFD9E2)

    static let day = FableSurfPalette(
        sky: [0xAEE6F8, 0xD6F3FB, 0xFFE9E2, 0xFFC2B4, 0xFF9E7A, 0xFFDA8E],
        skyEvolved: [0xB9E3FB, 0xE4F1FF, 0xFFE0E6, 0xFFB5BD, 0xFF9374, 0xFFE39A],
        face: [0xC9FFF3, 0x62E4DA, 0x2FBBDD, 0x2190D6, 0x1B69BC, 0x174A98],
        sunGlowAlpha: 0.5, starAlpha: 0,
        barrel: [0x12508F, 0x1D86BF], streakAlpha: 0.9,
        skyMoods: [[0xA9DDFB, 0xD3ECFF, 0xF3E6FF, 0xFFC4DA, 0xFFA28A, 0xFFE2A0],
                   [0xB6F0EE, 0xDDF7F2, 0xFFF1DC, 0xFFCFA8, 0xFF9C6E, 0xFFD27A]],
        nearSwell: [0x8DEBEA, 0x3FAEDC], farSwell: [0xC3CEF8, 0x8DBBEC], birds: 0x2B356E)
}

/// One instant of the ride, sampled evenly in time. Every animated layer reads
/// the same list, which is what keeps rider, board, wake and spray locked
/// together without any code running per frame. — Claude Fable 5.2
private struct FableSurfSample {
    var position: CGPoint
    var heading: CGPoint        // unit vector along the direction of travel
    /// `heading` as the eye sees it. We look at the wave's face at a slant,
    /// so anything pointing up or down the face looks shorter and less steep.
    /// Board, feet and spray all use this, which keeps the board from ever
    /// standing on end like a pole.
    var seenHeading: CGPoint { CGPoint(x: heading.x, y: heading.y * 0.7) }
    var speed: CGFloat          // points per second
    var lean: CGFloat           // -1...1, how hard she turns; sign = which way
    var turnInward: CGPoint     // unit vector toward the inside of the turn
    var travelled: CGFloat      // 0...1, distance along the loop
}

/// Small repeatable random source so the artwork is identical on every launch
/// and in every test render. — Claude Fable 5.2
private struct FableSurfRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> CGFloat {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return CGFloat(state % 100_000) / 100_000
    }
    mutating func range(_ low: CGFloat, _ high: CGFloat) -> CGFloat { low + (high - low) * next() }
}

@MainActor
final class FableSurf: SurfRendering {
    /// The host sizes this to 950 × 768, anchors it bottom-left of the window
    /// and never clips it. Y grows downward, and sky may extend above y = 0.
    let root = CALayer()

    var isAnimating: Bool { ride.animation(forKey: Key.loop) != nil }
    /// True only while the page-change aerial is in the air. The clock check
    /// is there because a finished animation is cleared by Core Animation a
    /// moment later (and not at all in a layer tree with no window), and the
    /// host must not see a stale “still carving”.
    var isCarving: Bool { air.animation(forKey: Key.carve) != nil && CACurrentMediaTime() < carveEnds }

    // MARK: Fixed geometry

    private static let artSize = CGSize(width: 950, height: 768)
    /// Sky gradient ends here; the wave covers everything below its crest.
    private static let skyFloor: CGFloat = 480
    /// Top of the bitmap that holds the wave body.
    private static let waveTop: CGFloat = 250
    /// The crest falls to the right at this slope, like the white line in the
    /// app icon. The sliding streaks are rotated by the same angle so they run
    /// along the wave and never cross the crest, which is why no mask is needed.
    private static let crestSlope: CGFloat = 0.145
    private static let sunCentre = CGPoint(x: 752, y: 368)
    private static let navy: UInt32 = 0x141B45
    /// The rider is drawn at icon proportions, then enlarged so she owns the
    /// lower half of a 950-point window.
    private static let riderScale: CGFloat = 1.3

    private enum Key {
        static let loop = "fable.loop"
        static let carve = "fable.carve"
        static let ambient = "fable.ambient"
    }

    /// Height of the wave's crest at a horizontal position. — Claude Fable 5.2
    private static func crestY(_ x: CGFloat) -> CGFloat {
        318 + crestSlope * x + 14 * sin(x / 170)
    }

    // MARK: Layers (back to front)

    private let sky = CAGradientLayer()
    private let stars = CALayer()
    private let sunGlow = CAGradientLayer()
    private let sunDisc = CAShapeLayer()
    private let clouds = CALayer()
    private let birds = CALayer()
    /// Distant swells that roll past behind the crest. The rig is tilted to
    /// the crest's slope, so sliding a row along x keeps it level with the wave.
    private let backSwellRig = CALayer()
    private let farSwell = CALayer()
    private let nearSwell = CALayer()
    /// Everything that belongs to the sea. The slow swell moves this one layer,
    /// so the wave, the rider, her wake and the spray rise and fall as one.
    private let ocean = CALayer()
    private let crestGlint = CALayer()
    private let waveBody = CALayer()
    private let warmSheen = CALayer()
    private let flowRig = CALayer()
    private let flowSlow = CALayer()
    private let flowFast = CALayer()
    private let whoosh = CALayer()
    private let wakeGlow = CAShapeLayer()
    private let wakeFoam = CAShapeLayer()
    private let wakeCore = CAShapeLayer()
    private let curlFoam = CALayer()
    private let ring = CAShapeLayer()
    private let ride = CALayer()
    private let air = CALayer()
    private let boardSpin = CALayer()
    private let board = CALayer()
    private let halo = CAShapeLayer()
    private let legs = CAShapeLayer()
    private let torso = CAShapeLayer()
    private let arms = CAShapeLayer()
    private let head = CAShapeLayer()
    private let pony = CAShapeLayer()
    private let stillSpray = CALayer()
    private let shoreLace = CALayer()

    // Particle layers only exist while animating. Removing them in `stop()` is
    // the one sure way to clear live particles at once, so a stopped scene
    // (Reduce Motion, hidden window) is completely still.
    private var sprayEmitter: CAEmitterLayer?
    private var lipMist: CAEmitterLayer?
    private var churn: CAEmitterLayer?

    private var dark = false
    private var builtAppearance: Bool?
    private var extraSky: CGFloat = 0
    private var carveSpinsClockwise = false
    private var carveEnds: CFTimeInterval = 0
    private let samples: [FableSurfSample]
    private let loopDuration: CFTimeInterval
    /// The sample shown when nothing is moving: mid bottom-turn, leaning hard.
    private let stillIndex: Int
    private let sprayDot: CGImage?

    init() {
        let ride = FableSurf.makeRide()
        samples = ride.samples
        loopDuration = ride.duration
        stillIndex = FableSurf.pickStillIndex(ride.samples)
        sprayDot = FableSurf.makeSprayDot()

        root.bounds = CGRect(origin: .zero, size: FableSurf.artSize)
        root.anchorPoint = .zero
        buildLayerTree()
        applyAppearance(dark: false)
        applyStillPose()
    }

    // MARK: SurfRendering

    func layout(extraSky: CGFloat) {
        let extra = max(0, extraSky)
        self.extraSky = extra
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let height = FableSurf.skyFloor + extra
        sky.frame = CGRect(x: 0, y: -extra, width: FableSurf.artSize.width, height: height)
        // The colour bands stay at the same place above the wave however tall
        // the window grows; only the top colour stretches upward.
        let bandTops: [CGFloat] = [-extra, 70, 215, 320, 395, FableSurf.skyFloor]
        sky.locations = bandTops.map { NSNumber(value: Double(($0 + extra) / height)) }
        stars.frame.origin.y = -extra
        CATransaction.commit()
    }

    func setDark(_ dark: Bool) {
        guard builtAppearance != dark else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        applyAppearance(dark: dark)
        CATransaction.commit()
        if isAnimating {
            // The sky's colour drift and the stars' twinkle were built from the
            // old appearance's values; replace them with the new ones.
            addSkyDrift()
            addStarTwinkle()
        }
    }

    func start() {
        guard !isAnimating else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        installEmitters()
        // One shared start time and phase, so the loop continues from exactly
        // the still pose and every layer stays in step from the first frame.
        let begin = root.convertTime(CACurrentMediaTime(), from: nil)
        let phase = loopDuration * Double(stillIndex) / Double(samples.count)
        addRideLoop(begin: begin, phase: phase)
        addAmbientMotion()
        CATransaction.commit()
    }

    func stop() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Walks the whole tree rather than a hand-kept list, so a layer added
        // later can never be left moving.
        var pending: [CALayer] = [root]
        while let layer = pending.popLast() {
            layer.removeAllAnimations()
            pending.append(contentsOf: layer.sublayers ?? [])
        }
        for emitter in [sprayEmitter, lipMist, churn] {
            emitter?.removeAllAnimations()
            emitter?.removeFromSuperlayer()
        }
        sprayEmitter = nil
        lipMist = nil
        churn = nil
        CATransaction.commit()
    }

    /// The page changed: she launches an aerial spin with a burst of spray, a
    /// foam ring and three fast streaks down the face. Every part starts from
    /// what is on screen now, so a second click mid-air continues smoothly
    /// instead of snapping back. Nothing here outlives its own duration.
    /// — Claude Fable 5.2
    func carve() {
        guard isAnimating else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        carveSpinsClockwise.toggle()

        let liftNow = air.presentation()?.position.y ?? 0
        let spinNow = (air.presentation()?.value(forKeyPath: "transform.rotation.z") as? CGFloat) ?? 0
        let fullTurn = CGFloat.pi * 2
        // Mid-spin, keep going the same way round to the nearest full turn.
        let spinTarget: CGFloat = abs(spinNow) > 0.2
            ? (spinNow > 0 ? fullTurn : -fullTurn)
            : (carveSpinsClockwise ? fullTurn : -fullTurn)

        let lift = CAKeyframeAnimation(keyPath: "position.y")
        lift.values = [liftNow, min(liftNow, -104), -112, 0]
        lift.keyTimes = [0, 0.34, 0.46, 1]
        lift.timingFunctions = [CAMediaTimingFunction(name: .easeOut),
                                CAMediaTimingFunction(name: .linear),
                                CAMediaTimingFunction(name: .easeIn)]
        let spin = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        spin.values = [spinNow, spinTarget]
        spin.keyTimes = [0, 0.86]
        spin.timingFunctions = [CAMediaTimingFunction(controlPoints: 0.3, 0.05, 0.3, 1)]
        let aerial = CAAnimationGroup()
        aerial.animations = [lift, spin]
        aerial.duration = 0.84
        air.add(aerial, forKey: Key.carve)
        carveEnds = CACurrentMediaTime() + aerial.duration

        if let emitter = sprayEmitter {
            let burst = CAKeyframeAnimation(keyPath: "emitterCells.burst.birthRate")
            burst.values = [1100, 1100, 0, 0, 700, 0]
            burst.keyTimes = [0, 0.16, 0.17, 0.80, 0.82, 1]
            burst.calculationMode = .discrete
            burst.duration = 1.0
            emitter.add(burst, forKey: Key.carve)
        }

        // Foam ring where she took off.
        ring.position = ride.presentation()?.position ?? ride.position
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.25
        grow.toValue = 4.6
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0.0, 0.85, 0.0]
        fade.keyTimes = [0, 0.12, 1]
        let ripple = CAAnimationGroup()
        ripple.animations = [grow, fade]
        ripple.duration = 0.8
        ripple.timingFunction = CAMediaTimingFunction(name: .easeOut)
        ring.add(ripple, forKey: Key.carve)

        // Three fast white streaks along the face: the “woosh”.
        for (index, streak) in (whoosh.sublayers ?? []).enumerated() {
            let sweep = CABasicAnimation(keyPath: "position.x")
            sweep.fromValue = 1180
            sweep.toValue = -420
            let flash = CAKeyframeAnimation(keyPath: "opacity")
            flash.values = [0, 0.95, 0.8, 0]
            flash.keyTimes = [0, 0.15, 0.7, 1]
            let pass = CAAnimationGroup()
            pass.animations = [sweep, flash]
            pass.duration = 0.5 + 0.06 * Double(index)
            pass.beginTime = whoosh.convertTime(CACurrentMediaTime(), from: nil) + 0.07 * Double(index)
            pass.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.6, 0.3, 1)
            pass.fillMode = .backwards
            streak.add(pass, forKey: Key.carve)
        }

        // The water streaks surge one whole tile. A tile later the picture is
        // identical, so the surge ends without a visible jump.
        for (layer, tile) in [(flowSlow, Self.slowTile), (flowFast, Self.fastTile)] {
            let surge = CABasicAnimation(keyPath: "position.x")
            surge.isAdditive = true
            surge.fromValue = 0
            surge.toValue = -tile
            surge.duration = 0.9
            surge.timingFunction = CAMediaTimingFunction(controlPoints: 0.1, 0.7, 0.2, 1)
            layer.add(surge, forKey: Key.carve)
        }

        let flare = CAKeyframeAnimation(keyPath: "transform.scale")
        flare.values = [1.0, 1.22, 1.0]
        flare.keyTimes = [0, 0.25, 1]
        flare.duration = 0.9
        sunGlow.add(flare, forKey: Key.carve)
        CATransaction.commit()
    }

    // MARK: Building the scene

    private func buildLayerTree() {
        let size = FableSurf.artSize

        sky.startPoint = CGPoint(x: 0.5, y: 0)
        sky.endPoint = CGPoint(x: 0.5, y: 1)
        root.addSublayer(sky)

        stars.frame = CGRect(x: 0, y: 0, width: size.width, height: 330)
        stars.contents = FableSurf.bitmap(size: stars.bounds.size) { context in
            var random = FableSurfRandom(seed: 11)
            for _ in 0..<130 {
                let x = random.range(0, size.width)
                let y = random.range(0, 320)
                let radius = random.range(0.4, 1.5)
                let alpha = random.range(0.25, 0.9) * (1 - y / 360)
                context.setFillColor(FableSurf.colour(0xEAF6FF, alpha))
                context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            }
        }
        root.addSublayer(stars)

        sunGlow.type = .radial
        sunGlow.bounds = CGRect(x: 0, y: 0, width: 620, height: 620)
        sunGlow.position = FableSurf.sunCentre
        sunGlow.startPoint = CGPoint(x: 0.5, y: 0.5)
        sunGlow.endPoint = CGPoint(x: 1, y: 1)
        sunGlow.locations = [0, 0.16, 0.42, 1]
        root.addSublayer(sunGlow)

        sunDisc.path = CGPath(ellipseIn: CGRect(x: -50, y: -50, width: 100, height: 100), transform: nil)
        sunDisc.position = FableSurf.sunCentre
        sunDisc.fillColor = FableSurf.colour(0xFFF4C8)
        sunDisc.shadowColor = FableSurf.colour(0xFFD27A)
        sunDisc.shadowOpacity = 1
        sunDisc.shadowRadius = 26
        sunDisc.shadowOffset = .zero
        // An explicit shadow path saves the compositor from tracing the shape.
        sunDisc.shadowPath = sunDisc.path
        root.addSublayer(sunDisc)

        // Three long, soft cloud bars that drift slowly behind the page content.
        let cloudBars: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [(210, 150, 300, 20), (520, 232, 380, 16), (760, 118, 240, 14)]
        for (x, y, width, height) in cloudBars {
            let bar = CAShapeLayer()
            bar.path = CGPath(ellipseIn: CGRect(x: -width / 2, y: -height / 4, width: width, height: height / 2), transform: nil)
            bar.position = CGPoint(x: x, y: y)
            clouds.addSublayer(bar)
        }
        root.addSublayer(clouds)

        // Birds: three small strokes that cross the sky once in a while.
        birds.opacity = 0
        for (index, offset) in [CGPoint(x: 0, y: 0), CGPoint(x: -34, y: 14), CGPoint(x: -22, y: -16)].enumerated() {
            let bird = CAShapeLayer()
            let wings = CGMutablePath()
            let span: CGFloat = index == 0 ? 13 : 10
            wings.move(to: CGPoint(x: -span, y: -5))
            wings.addQuadCurve(to: .zero, control: CGPoint(x: -span * 0.4, y: -7))
            wings.addQuadCurve(to: CGPoint(x: span, y: -5), control: CGPoint(x: span * 0.4, y: -7))
            bird.path = wings
            bird.fillColor = nil
            bird.lineWidth = 2.2
            bird.lineCap = .round
            bird.position = offset
            birds.addSublayer(bird)
        }
        birds.position = CGPoint(x: -80, y: 150)
        root.addSublayer(birds)

        backSwellRig.anchorPoint = .zero
        backSwellRig.position = CGPoint(x: 0, y: 318)
        backSwellRig.transform = CATransform3DMakeRotation(atan(FableSurf.crestSlope), 0, 0, 1)
        root.addSublayer(backSwellRig)
        for (layer, tile, rise) in [(farSwell, Self.farSwellTile, CGFloat(-62)), (nearSwell, Self.nearSwellTile, -46)] {
            layer.anchorPoint = .zero
            layer.bounds = CGRect(x: 0, y: 0, width: 1040 + tile, height: 96)
            layer.position = CGPoint(x: -40, y: rise)
            backSwellRig.addSublayer(layer)
        }

        ocean.anchorPoint = .zero
        ocean.bounds = CGRect(origin: .zero, size: size)
        root.addSublayer(ocean)

        // 44 points taller than the window: the swell can lift the sea without
        // ever showing a gap along the bottom edge.
        // It is also 30 points wider each side, because the tilt swings its
        // lower corners sideways.
        waveBody.frame = CGRect(x: -30, y: FableSurf.waveTop, width: size.width + 60,
                                height: size.height - FableSurf.waveTop + 44)
        ocean.addSublayer(waveBody)

        // Only as big as the pool of sunset light it holds.
        warmSheen.frame = CGRect(x: 540, y: 380, width: 410, height: 388)
        crestGlint.bounds = CGRect(x: 0, y: 0, width: 150, height: 14)
        crestGlint.contents = FableSurf.makeGlint(size: crestGlint.bounds.size)
        crestGlint.opacity = 0
        ocean.addSublayer(warmSheen)
        ocean.addSublayer(crestGlint)

        // Rotated once to the crest's slope; the tiles inside only ever slide
        // along x, which the compositor does for free.
        flowRig.anchorPoint = .zero
        flowRig.position = CGPoint(x: 0, y: 318)
        flowRig.transform = CATransform3DMakeRotation(atan(FableSurf.crestSlope), 0, 0, 1)
        ocean.addSublayer(flowRig)
        for (layer, tile, seed) in [(flowSlow, Self.slowTile, UInt64(3)), (flowFast, Self.fastTile, UInt64(8))] {
            layer.anchorPoint = .zero
            layer.bounds = CGRect(x: 0, y: 0, width: 1000 + tile, height: 470)
            layer.position = CGPoint(x: -20, y: 34)
            layer.contents = FableSurf.makeStreakTile(size: layer.bounds.size, tile: tile, seed: seed,
                                                      fast: layer === flowFast)
            flowRig.addSublayer(layer)
        }

        for (layer, width, alpha) in [(wakeGlow, CGFloat(26), CGFloat(0.20)), (wakeFoam, 11, 0.55), (wakeCore, 4.5, 0.95)] {
            layer.path = FableSurf.makeWakePath(samples)
            layer.fillColor = nil
            layer.strokeColor = FableSurf.colour(0xF4FFFF, alpha)
            layer.lineWidth = width
            layer.lineCap = .round
            layer.lineJoin = .round
            ocean.addSublayer(layer)
        }
        wakeGlow.strokeColor = FableSurf.colour(0x9FFFF0, 0.22)

        whoosh.anchorPoint = .zero
        whoosh.position = flowRig.position
        whoosh.transform = flowRig.transform
        for (row, length) in [(CGFloat(120), CGFloat(360)), (230, 520), (330, 300)] {
            let streak = CAShapeLayer()
            let shape = CGMutablePath()
            // A long teardrop: blunt at the leading (left) end, a hair at the tail.
            shape.move(to: CGPoint(x: 0, y: 0))
            shape.addQuadCurve(to: CGPoint(x: length, y: 0), control: CGPoint(x: length * 0.22, y: -11))
            shape.addQuadCurve(to: CGPoint(x: 0, y: 0), control: CGPoint(x: length * 0.22, y: 11))
            streak.path = shape
            streak.fillColor = FableSurf.colour(0xFFFFFF, 0.9)
            streak.position = CGPoint(x: 1180, y: row)
            streak.opacity = 0
            whoosh.addSublayer(streak)
        }
        ocean.addSublayer(whoosh)

        curlFoam.frame = CGRect(x: -40, y: 300, width: 400, height: 468)
        ocean.addSublayer(curlFoam)

        shoreLace.anchorPoint = .zero
        shoreLace.bounds = CGRect(x: 0, y: 0, width: size.width + Self.laceTile + 40, height: 70)
        shoreLace.position = CGPoint(x: -20, y: size.height - 40)
        shoreLace.contents = FableSurf.makeLaceTile(size: shoreLace.bounds.size, tile: Self.laceTile)
        ocean.addSublayer(shoreLace)

        ring.path = CGPath(ellipseIn: CGRect(x: -34, y: -22, width: 68, height: 44), transform: nil)
        ring.fillColor = nil
        ring.strokeColor = FableSurf.colour(0xFFFFFF)
        ring.lineWidth = 5
        ring.opacity = 0
        ocean.addSublayer(ring)

        buildRider()
        ocean.addSublayer(ride)
    }

    private static let nearSwellTile: CGFloat = 520
    private static let farSwellTile: CGFloat = 700
    private static let slowTile: CGFloat = 420
    private static let fastTile: CGFloat = 560
    private static let laceTile: CGFloat = 316

    private func buildRider() {
        ride.setAffineTransform(CGAffineTransform(scaleX: FableSurf.riderScale, y: FableSurf.riderScale))
        ride.addSublayer(air)

        // Foam the board pushes aside; it sits under everything on the rider.
        stillSpray.bounds = CGRect(x: 0, y: 0, width: 220, height: 180)
        stillSpray.contents = FableSurf.bitmap(size: stillSpray.bounds.size) { context in
            var random = FableSurfRandom(seed: 29)
            for index in 0..<64 {
                let along = random.range(0, 1)
                let angle = -CGFloat.pi * 0.5 + random.range(-0.75, 0.75)
                let reach = 20 + along * 110
                let x = 110 + cos(angle) * reach
                let y = 165 + sin(angle) * reach
                let radius = (1 - along) * random.range(2.5, 7.5) + 1
                context.setFillColor(FableSurf.colour(0xFFFFFF, index % 3 == 0 ? 0.95 : 0.6))
                context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            }
        }
        stillSpray.anchorPoint = CGPoint(x: 0.5, y: 165.0 / 180.0)
        air.addSublayer(stillSpray)

        air.addSublayer(boardSpin)
        board.bounds = CGRect(x: 0, y: 0, width: 150, height: 44)
        board.contents = FableSurf.makeBoard(size: board.bounds.size)
        boardSpin.addSublayer(board)

        halo.fillColor = nil
        halo.strokeColor = FableSurf.colour(0xFFE7C2, 0.5)
        halo.lineWidth = 19
        halo.lineCap = .round
        halo.lineJoin = .round
        air.addSublayer(halo)

        for (layer, width) in [(legs, CGFloat(12.5)), (torso, 17), (arms, 9.5), (pony, 6.5)] {
            layer.fillColor = nil
            layer.strokeColor = FableSurf.colour(FableSurf.navy)
            layer.lineWidth = width
            layer.lineCap = .round
            layer.lineJoin = .round
        }
        air.addSublayer(pony)
        air.addSublayer(legs)
        air.addSublayer(torso)
        air.addSublayer(arms)
        head.path = CGPath(ellipseIn: CGRect(x: -15, y: -15, width: 30, height: 30), transform: nil)
        head.fillColor = FableSurf.colour(FableSurf.navy)
        head.strokeColor = FableSurf.colour(0xFFE7C2, 0.5)
        head.lineWidth = 2.5
        air.addSublayer(head)
    }

    /// Model values for the motionless scene (before `start`, after `stop`,
    /// and under Reduce Motion): one good frame of the ride with its wake and
    /// a drawn fan of spray. Animations play on top and never change these.
    /// — Claude Fable 5.2
    private func applyStillPose() {
        let sample = samples[stillIndex]
        let pose = FableSurf.pose(for: sample)
        ride.position = sample.position
        let seen = sample.seenHeading
        boardSpin.setAffineTransform(CGAffineTransform(rotationAngle: atan2(seen.y, seen.x)))
        board.setAffineTransform(CGAffineTransform(scaleX: hypot(seen.x, seen.y), y: FableSurf.bank(sample)))
        halo.path = pose.halo
        legs.path = pose.legs
        torso.path = pose.torso
        arms.path = pose.arms
        pony.path = pose.pony
        head.position = pose.head
        let tail = CGPoint(x: -seen.x * 50, y: -seen.y * 50)
        stillSpray.position = tail
        stillSpray.setAffineTransform(CGAffineTransform(rotationAngle: FableSurf.sprayAngle(sample) + .pi / 2))
        stillSpray.opacity = Float(min(1, abs(sample.lean) * 1.4))
        let (start, end) = FableSurf.wakeWindow(samples, index: stillIndex, seconds: 1.6, duration: loopDuration)
        for layer in [wakeGlow, wakeFoam, wakeCore] {
            layer.strokeStart = start
            layer.strokeEnd = end
        }
    }

    private func applyAppearance(dark: Bool) {
        self.dark = dark
        builtAppearance = dark
        let palette = dark ? FableSurfPalette.night : FableSurfPalette.day
        sky.colors = palette.sky.map { FableSurf.colour($0) }
        stars.opacity = Float(palette.starAlpha)
        sunGlow.colors = [FableSurf.colour(0xFFF1B8, palette.sunGlowAlpha),
                          FableSurf.colour(0xFFB36B, palette.sunGlowAlpha * 0.62),
                          FableSurf.colour(0xFF6F7D, palette.sunGlowAlpha * 0.22),
                          FableSurf.colour(0xFF6F7D, 0)]
        for case let bar as CAShapeLayer in clouds.sublayers ?? [] {
            bar.fillColor = FableSurf.colour(dark ? 0xFF9DB0 : 0xFFFFFF, dark ? 0.13 : 0.42)
        }
        for case let bird as CAShapeLayer in birds.sublayers ?? [] {
            bird.strokeColor = FableSurf.colour(palette.birds, dark ? 0.75 : 0.6)
        }
        nearSwell.contents = FableSurf.makeBackSwell(size: nearSwell.bounds.size, tile: Self.nearSwellTile,
                                                     colours: palette.nearSwell, height: 34, alpha: 0.96)
        farSwell.contents = FableSurf.makeBackSwell(size: farSwell.bounds.size, tile: Self.farSwellTile,
                                                    colours: palette.farSwell, height: 26, alpha: 0.82)
        waveBody.contents = FableSurf.makeWaveBody(size: waveBody.bounds.size, palette: palette)
        warmSheen.contents = FableSurf.makeWarmSheen(size: warmSheen.bounds.size, origin: warmSheen.frame.origin, dark: dark)
        warmSheen.opacity = 0.75
        curlFoam.contents = FableSurf.makeCurl(size: curlFoam.bounds.size, origin: curlFoam.frame.origin, palette: palette)
        flowSlow.opacity = Float(0.9 * palette.streakAlpha)
        flowFast.opacity = Float(0.6 * palette.streakAlpha)
        layout(extraSky: extraSky)
    }

    // MARK: Motion

    /// Adds the one shared loop: position, board heading and bank, the stick
    /// figure's joints, the wake's visible stretch and the spray. — Claude Fable 5.2
    private func addRideLoop(begin: CFTimeInterval, phase: CFTimeInterval) {
        let count = samples.count
        // The first sample is repeated at the end so the loop closes exactly.
        let order = Array(0..<count) + [0]
        let poses = order.map { FableSurf.pose(for: samples[$0]) }

        func loop(_ keyPath: String, _ values: [Any]) -> CAKeyframeAnimation {
            let animation = CAKeyframeAnimation(keyPath: keyPath)
            animation.values = values
            animation.calculationMode = .linear
            animation.duration = loopDuration
            animation.repeatCount = .infinity
            animation.beginTime = begin
            animation.timeOffset = phase
            animation.isRemovedOnCompletion = false
            return animation
        }

        ride.add(loop("position", order.map { NSValue(point: samples[$0].position) }), forKey: Key.loop)

        // Unwrapped so the board turns the short way between samples and the
        // jump at the loop's end is a whole number of turns (invisible).
        var angles: [CGFloat] = []
        for index in order {
            var angle = atan2(samples[index].seenHeading.y, samples[index].seenHeading.x)
            if let last = angles.last {
                while angle - last > .pi { angle -= 2 * .pi }
                while angle - last < -.pi { angle += 2 * .pi }
            }
            angles.append(angle)
        }
        boardSpin.add(loop("transform.rotation.z", angles), forKey: Key.loop)
        board.add(loop("transform.scale.y", order.map { FableSurf.bank(samples[$0]) }), forKey: Key.loop)
        board.add(loop("transform.scale.x", order.map { index -> CGFloat in
            hypot(samples[index].seenHeading.x, samples[index].seenHeading.y)
        }), forKey: Key.loop + ".length")

        halo.add(loop("path", poses.map(\.halo)), forKey: Key.loop)
        legs.add(loop("path", poses.map(\.legs)), forKey: Key.loop)
        torso.add(loop("path", poses.map(\.torso)), forKey: Key.loop)
        arms.add(loop("path", poses.map(\.arms)), forKey: Key.loop)
        pony.add(loop("path", poses.map(\.pony)), forKey: Key.loop)
        head.add(loop("position", poses.map { NSValue(point: $0.head) }), forKey: Key.loop)

        // The drawn spray fan belongs to the still picture only.
        let hidden = CABasicAnimation(keyPath: "opacity")
        hidden.fromValue = 0
        hidden.toValue = 0
        hidden.duration = 3600
        hidden.repeatCount = .infinity
        stillSpray.add(hidden, forKey: Key.loop)

        for (layer, seconds) in [(wakeGlow, 2.3), (wakeFoam, 1.6), (wakeCore, 0.85)] {
            let windows = order.map { FableSurf.wakeWindow(samples, index: $0, seconds: seconds, duration: loopDuration) }
            // The wake path is two laps long, so the visible stretch can run
            // through the loop's seam. At the seam both ends step back exactly
            // one lap, which draws the same curve.
            var starts = windows.map(\.0)
            var ends = windows.map(\.1)
            starts[count] = starts[0] + 0.5
            ends[count] = ends[0] + 0.5
            layer.add(loop("strokeStart", starts), forKey: Key.loop + ".start")
            layer.add(loop("strokeEnd", ends), forKey: Key.loop)
        }

        if let emitter = sprayEmitter {
            let tails = order.map { index -> NSValue in
                let sample = samples[index]
                let reach = 50 * FableSurf.riderScale
                return NSValue(point: CGPoint(x: sample.position.x - sample.seenHeading.x * reach,
                                              y: sample.position.y - sample.seenHeading.y * reach))
            }
            emitter.add(loop("emitterPosition", tails), forKey: Key.loop)
            // Spray flies off the outside of each turn, harder the tighter it is.
            emitter.add(loop("emitterCells.fan.birthRate", order.map { index -> CGFloat in
                let push = max(0, abs(samples[index].lean) - 0.22)
                return push * push * 1700
            }), forKey: Key.loop + ".fan")
            var sprayAngles: [CGFloat] = []
            for index in order {
                var angle = FableSurf.sprayAngle(samples[index])
                if let last = sprayAngles.last {
                    while angle - last > .pi { angle -= 2 * .pi }
                    while angle - last < -.pi { angle += 2 * .pi }
                }
                sprayAngles.append(angle)
            }
            emitter.add(loop("emitterCells.fan.emissionLongitude", sprayAngles), forKey: Key.loop + ".fanAngle")
            emitter.add(loop("emitterCells.trail.birthRate", order.map { samples[$0].speed / 5 }), forKey: Key.loop + ".trail")
        }
    }

    /// Everything that keeps the scene alive between her turns: sliding water
    /// streaks, drifting sky colour, breathing sun, clouds and foam. — Claude Fable 5.2
    private func addAmbientMotion() {
        func slide(_ layer: CALayer, by distance: CGFloat, seconds: CFTimeInterval) {
            let animation = CABasicAnimation(keyPath: "position.x")
            animation.fromValue = layer.position.x
            animation.toValue = layer.position.x - distance
            animation.duration = seconds
            animation.repeatCount = .infinity
            animation.isRemovedOnCompletion = false
            layer.add(animation, forKey: Key.ambient)
        }
        slide(flowSlow, by: Self.slowTile, seconds: 2.4)
        slide(flowFast, by: Self.fastTile, seconds: 1.45)
        slide(shoreLace, by: Self.laceTile, seconds: 5.2)
        // Distant swells roll past at their own speeds. Their tiles differ in
        // length too, so the skyline they draw keeps changing.
        slide(nearSwell, by: Self.nearSwellTile, seconds: 21.7)
        slide(farSwell, by: Self.farSwellTile, seconds: 63.6)
        addSwell()
        addCrestGlint()
        addBirds()

        addSkyDrift()

        func breathe(_ layer: CALayer, _ keyPath: String, from: CGFloat, to: CGFloat, seconds: CFTimeInterval) {
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.fromValue = from
            animation.toValue = to
            animation.duration = seconds
            animation.autoreverses = true
            animation.repeatCount = .infinity
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animation.isRemovedOnCompletion = false
            layer.add(animation, forKey: Key.ambient + "." + keyPath)
        }
        breathe(sunGlow, "opacity", from: 0.78, to: 1, seconds: 3.1)
        breathe(sunDisc, "transform.scale", from: 1, to: 1.045, seconds: 3.1)
        // The sun slowly sinks behind the crest and lifts again.
        breathe(sunDisc, "transform.translation.y", from: -6, to: 16, seconds: 71)
        breathe(sunGlow, "transform.translation.y", from: -6, to: 16, seconds: 71)
        breathe(warmSheen, "opacity", from: 0.45, to: 1, seconds: 4.3)
        addStarTwinkle()
        breathe(curlFoam, "transform.translation.y", from: -3, to: 4, seconds: 0.9)
        breathe(shoreLace, "transform.translation.y", from: 0, to: 7, seconds: 1.7)
        for (index, bar) in (clouds.sublayers ?? []).enumerated() {
            breathe(bar, "transform.translation.x", from: -46, to: 46, seconds: 17 + 5 * Double(index))
        }
    }

    /// Separate from the other ambient motion because it depends on the
    /// appearance: stars only exist at night. — Claude Fable 5.2
    private func addStarTwinkle() {
        let twinkle = CABasicAnimation(keyPath: "opacity")
        twinkle.fromValue = stars.opacity * 0.55
        twinkle.toValue = stars.opacity
        twinkle.duration = 2.2
        twinkle.autoreverses = true
        twinkle.repeatCount = .infinity
        twinkle.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        twinkle.isRemovedOnCompletion = false
        stars.add(twinkle, forKey: Key.ambient + ".opacity")
    }

    /// The sky drifts through four moods and back over about three minutes.
    /// — Claude Fable 5.2
    private func addSkyDrift() {
        let palette = dark ? FableSurfPalette.night : FableSurfPalette.day
        let moods = [palette.sky, palette.skyEvolved] + palette.skyMoods + [palette.sky]
        let drift = CAKeyframeAnimation(keyPath: "colors")
        drift.values = moods.map { mood in mood.map { FableSurf.colour($0) } }
        drift.duration = 172
        drift.repeatCount = .infinity
        drift.timingFunction = CAMediaTimingFunction(name: .linear)
        drift.isRemovedOnCompletion = false
        sky.add(drift, forKey: Key.ambient)
    }

    /// The sea as a whole rises, sinks and tilts. Three rhythms of different
    /// lengths are added together, so the motion never settles into a beat.
    /// The rider and her wake live inside `ocean`, so they ride the swell too.
    /// — Claude Fable 5.2
    private func addSwell() {
        func sway(_ keyPath: String, _ amount: CGFloat, seconds: CFTimeInterval, key: String) {
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.fromValue = -amount
            animation.toValue = amount
            animation.duration = seconds
            animation.autoreverses = true
            animation.repeatCount = .infinity
            animation.isAdditive = true
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animation.isRemovedOnCompletion = false
            ocean.add(animation, forKey: Key.ambient + key)
        }
        sway("transform.translation.y", 7, seconds: 4.6, key: ".heave")
        sway("transform.translation.y", 4.5, seconds: 7.9, key: ".set")
        sway("transform.rotation.z", 0.0065, seconds: 11.3, key: ".tilt")
        // The distant swells answer more gently and out of step.
        let answer = CABasicAnimation(keyPath: "transform.translation.y")
        answer.fromValue = -4
        answer.toValue = 5
        answer.duration = 6.1
        answer.autoreverses = true
        answer.repeatCount = .infinity
        answer.isAdditive = true
        answer.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        answer.isRemovedOnCompletion = false
        nearSwell.add(answer, forKey: Key.ambient + ".answer")
    }

    /// A streak of light that runs the length of the crest, then rests.
    /// — Claude Fable 5.2
    private func addCrestGlint() {
        let run = CAKeyframeAnimation(keyPath: "position")
        // Right to left, the way the water streaks travel.
        let along = CGMutablePath()
        var x: CGFloat = 960
        along.move(to: CGPoint(x: x, y: FableSurf.crestY(x) + 2))
        while x >= 250 {
            along.addLine(to: CGPoint(x: x, y: FableSurf.crestY(x) + 2))
            x -= 8
        }
        run.path = along
        run.calculationMode = .paced
        run.duration = 3.4
        let shine = CAKeyframeAnimation(keyPath: "opacity")
        shine.values = [0, 0.95, 0.9, 0]
        shine.keyTimes = [0, 0.18, 0.8, 1]
        shine.duration = 3.4
        let cycle = CAAnimationGroup()
        cycle.animations = [run, shine]
        cycle.duration = 8.3
        cycle.repeatCount = .infinity
        cycle.isRemovedOnCompletion = false
        crestGlint.add(cycle, forKey: Key.ambient)
    }

    /// Birds cross the sky for 17 seconds out of every 47. — Claude Fable 5.2
    private func addBirds() {
        let cross = CAKeyframeAnimation(keyPath: "position")
        cross.values = [CGPoint(x: -80, y: 168), CGPoint(x: 330, y: 118), CGPoint(x: 700, y: 142), CGPoint(x: 1040, y: 92)]
            .map { NSValue(point: $0) }
        cross.calculationMode = .cubic
        cross.duration = 17
        let show = CAKeyframeAnimation(keyPath: "opacity")
        show.values = [0, 1, 1, 0]
        show.keyTimes = [0, 0.06, 0.94, 1]
        show.duration = 17
        let cycle = CAAnimationGroup()
        cycle.animations = [cross, show]
        cycle.duration = 47
        cycle.beginTime = birds.convertTime(CACurrentMediaTime(), from: nil) + 6
        cycle.repeatCount = .infinity
        cycle.isRemovedOnCompletion = false
        birds.add(cycle, forKey: Key.ambient)
        for (index, bird) in (birds.sublayers ?? []).enumerated() {
            let flap = CABasicAnimation(keyPath: "transform.scale.y")
            flap.fromValue = 1
            flap.toValue = -0.5
            flap.duration = 0.36 + 0.05 * Double(index)
            flap.autoreverses = true
            flap.repeatCount = .infinity
            flap.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            flap.isRemovedOnCompletion = false
            bird.add(flap, forKey: Key.ambient)
        }
    }

    /// Model birth rates are zero and the running loop raises them, so even a
    /// freshly inserted emitter adds nothing to a still scene. — Claude Fable 5.2
    private func installEmitters() {
        guard sprayEmitter == nil, let dot = sprayDot else { return }

        func droplet(_ name: String) -> CAEmitterCell {
            let cell = CAEmitterCell()
            cell.name = name
            cell.contents = dot
            cell.contentsScale = 2
            cell.color = FableSurf.colour(0xFFFFFF)
            return cell
        }

        let spray = CAEmitterLayer()
        spray.emitterShape = .point
        spray.emitterPosition = samples[stillIndex].position
        spray.renderMode = .unordered
        // Thrown sideways off the rail in every hard turn.
        let fan = droplet("fan")
        fan.birthRate = 0
        fan.lifetime = 0.72
        fan.lifetimeRange = 0.3
        fan.velocity = 390
        fan.velocityRange = 190
        fan.emissionRange = 0.5
        fan.yAcceleration = 560
        fan.scale = 0.95
        fan.scaleRange = 0.6
        fan.scaleSpeed = -0.35
        fan.alphaSpeed = -1.15
        // A steady line of foam off the tail, thicker the faster she goes.
        let trail = droplet("trail")
        trail.birthRate = 0
        trail.lifetime = 0.5
        trail.lifetimeRange = 0.2
        trail.velocity = 38
        trail.velocityRange = 30
        trail.emissionRange = .pi
        trail.scale = 0.75
        trail.scaleRange = 0.4
        trail.scaleSpeed = 0.5
        trail.alphaSpeed = -1.9
        // Only `carve()` raises this one: the explosion under an aerial.
        let burst = droplet("burst")
        burst.birthRate = 0
        burst.lifetime = 0.85
        burst.lifetimeRange = 0.35
        burst.velocity = 380
        burst.velocityRange = 230
        burst.emissionLongitude = -.pi / 2
        burst.emissionRange = 1.25
        burst.yAcceleration = 760
        burst.scale = 0.7
        burst.scaleRange = 0.5
        burst.scaleSpeed = -0.3
        burst.alphaSpeed = -1.0
        spray.emitterCells = [fan, trail, burst]
        ocean.insertSublayer(spray, below: ride)
        sprayEmitter = spray

        // Fine mist the wind lifts off the whole length of the crest.
        let from = CGPoint(x: 250, y: FableSurf.crestY(250))
        let to = CGPoint(x: 950, y: FableSurf.crestY(950))
        let mist = CAEmitterLayer()
        mist.position = CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2 - 2)
        mist.transform = CATransform3DMakeRotation(atan2(to.y - from.y, to.x - from.x), 0, 0, 1)
        mist.emitterShape = .line
        mist.emitterSize = CGSize(width: hypot(to.x - from.x, to.y - from.y), height: 1)
        mist.emitterPosition = .zero
        let feather = droplet("feather")
        feather.birthRate = 46
        feather.lifetime = 1.5
        feather.lifetimeRange = 0.6
        feather.velocity = 52
        feather.velocityRange = 34
        feather.emissionLongitude = -.pi / 2 - 0.75
        feather.emissionRange = 0.4
        feather.xAcceleration = -46
        feather.yAcceleration = 14
        feather.scale = 0.34
        feather.scaleRange = 0.22
        feather.alphaRange = 0.4
        feather.alphaSpeed = -0.62
        mist.emitterCells = [feather]
        mist.birthRate = 0
        ocean.insertSublayer(mist, below: curlFoam)
        lipMist = mist

        // Whitewater jumping where the lip lands.
        let boil = CAEmitterLayer()
        boil.emitterShape = .rectangle
        boil.emitterPosition = CGPoint(x: 140, y: 596)
        boil.emitterSize = CGSize(width: 250, height: 36)
        let chunk = droplet("chunk")
        chunk.birthRate = 70
        chunk.lifetime = 0.95
        chunk.lifetimeRange = 0.4
        chunk.velocity = 150
        chunk.velocityRange = 90
        chunk.emissionLongitude = -.pi / 2 + 0.25
        chunk.emissionRange = 0.9
        chunk.yAcceleration = 420
        chunk.scale = 0.75
        chunk.scaleRange = 0.5
        chunk.alphaSpeed = -1.0
        boil.emitterCells = [chunk]
        boil.birthRate = 0
        ocean.insertSublayer(boil, above: curlFoam)
        churn = boil

        for emitter in [mist, boil] {
            let on = CABasicAnimation(keyPath: "birthRate")
            on.fromValue = 1
            on.toValue = 1
            on.duration = 3600
            on.repeatCount = .infinity
            on.isRemovedOnCompletion = false
            emitter.add(on, forKey: Key.ambient)
        }
    }

    // MARK: The ride itself

    /// Builds the loop she surfs. The route is a closed curve over the face;
    /// her speed at each point comes from her height on the wave, like a real
    /// drop: slow and floaty under the lip, flat out at the bottom. The result
    /// is resampled evenly in time, 40 times a second. — Claude Fable 5.2
    private static func makeRide() -> (samples: [FableSurfSample], duration: CFTimeInterval) {
        func lip(_ x: CGFloat, _ below: CGFloat) -> CGPoint { CGPoint(x: x, y: crestY(x) + below) }
        let route: [CGPoint] = [
            CGPoint(x: 338, y: 522),    // leaves the foam, pointing down the line
            CGPoint(x: 405, y: 628),    // dropping
            CGPoint(x: 478, y: 684),    // bottom turn
            CGPoint(x: 556, y: 580),    // driving up the face
            lip(626, 12),               // snap off the lip
            CGPoint(x: 694, y: 548),    // falling back down
            CGPoint(x: 752, y: 668),    // second bottom turn
            CGPoint(x: 838, y: 610),
            CGPoint(x: 872, y: 524),    // furthest right: swinging round
            lip(826, 34),               // top of the roundhouse cutback
            CGPoint(x: 742, y: 540),    // now heading back left
            CGPoint(x: 628, y: 664),    // third bottom turn, travelling left
            CGPoint(x: 512, y: 590),    // fast run back toward the curl
            lip(390, 44),               // up into the whitewater
            CGPoint(x: 304, y: 462)     // rebound: thrown back down the line
        ]

        // Closed Catmull-Rom curve through the route, cut into short chords.
        var dense: [CGPoint] = []
        let stepsPerLeg = 48
        for index in 0..<route.count {
            let p0 = route[(index + route.count - 1) % route.count]
            let p1 = route[index]
            let p2 = route[(index + 1) % route.count]
            let p3 = route[(index + 2) % route.count]
            for step in 0..<stepsPerLeg {
                let t = CGFloat(step) / CGFloat(stepsPerLeg)
                let t2 = t * t
                let t3 = t2 * t
                func blend(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
                    0.5 * ((2 * b) + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (-a + 3 * b - 3 * c + d) * t3)
                }
                dense.append(CGPoint(x: blend(p0.x, p1.x, p2.x, p3.x), y: blend(p0.y, p1.y, p2.y, p3.y)))
            }
        }

        func speed(at y: CGFloat) -> CGFloat {
            let depth = min(1, max(0, (y - 420) / 270))
            let eased = depth * depth * (3 - 2 * depth)
            return 265 + 480 * eased
        }

        var time: [CGFloat] = [0]
        var distance: [CGFloat] = [0]
        for index in 0..<dense.count {
            let a = dense[index]
            let b = dense[(index + 1) % dense.count]
            let chord = hypot(b.x - a.x, b.y - a.y)
            time.append(time[index] + chord / ((speed(at: a.y) + speed(at: b.y)) / 2))
            distance.append(distance[index] + chord)
        }
        let duration = time[dense.count]
        let length = distance[dense.count]

        let count = Int((duration * 40).rounded())
        var points: [CGPoint] = []
        var travelled: [CGFloat] = []
        var cursor = 0
        for index in 0..<count {
            let target = duration * CGFloat(index) / CGFloat(count)
            while cursor + 1 < time.count - 1, time[cursor + 1] < target { cursor += 1 }
            let span = max(0.000_01, time[cursor + 1] - time[cursor])
            let mix = (target - time[cursor]) / span
            let a = dense[cursor % dense.count]
            let b = dense[(cursor + 1) % dense.count]
            points.append(CGPoint(x: a.x + (b.x - a.x) * mix, y: a.y + (b.y - a.y) * mix))
            travelled.append((distance[cursor] + (distance[cursor + 1] - distance[cursor]) * mix) / length)
        }

        let frame = duration / CGFloat(count)
        var raw: [FableSurfSample] = []
        for index in 0..<count {
            let before = points[(index + count - 1) % count]
            let here = points[index]
            let after = points[(index + 1) % count]
            let velocity = CGPoint(x: (after.x - before.x) / (2 * frame), y: (after.y - before.y) / (2 * frame))
            let pace = max(1, hypot(velocity.x, velocity.y))
            let heading = CGPoint(x: velocity.x / pace, y: velocity.y / pace)
            let push = CGPoint(x: (after.x - 2 * here.x + before.x) / (frame * frame),
                               y: (after.y - 2 * here.y + before.y) / (frame * frame))
            // Only the sideways part of the push is “turning”.
            let along = push.x * heading.x + push.y * heading.y
            let sideways = CGPoint(x: push.x - along * heading.x, y: push.y - along * heading.y)
            let side = sideways.x * -heading.y + sideways.y * heading.x
            raw.append(FableSurfSample(position: here, heading: heading, speed: pace,
                                       lean: side / 1450, turnInward: .zero, travelled: travelled[index]))
        }

        // A short rolling average, so she rolls from rail to rail instead of
        // twitching with every small bend in the route.
        var smooth = raw
        let reach = 5
        for index in 0..<count {
            var total: CGFloat = 0
            for offset in -reach...reach { total += raw[(index + offset + count) % count].lean }
            let lean = max(-1, min(1, total / CGFloat(reach * 2 + 1)))
            let heading = raw[index].heading
            let sign: CGFloat = lean >= 0 ? 1 : -1
            smooth[index].lean = lean
            smooth[index].turnInward = CGPoint(x: -heading.y * sign, y: heading.x * sign)
        }
        return (smooth, CFTimeInterval(duration))
    }

    /// The still picture should show her at her best: the hardest lean while
    /// low on the face and travelling right. — Claude Fable 5.2
    private static func pickStillIndex(_ samples: [FableSurfSample]) -> Int {
        var best = 0
        var bestScore: CGFloat = -1
        for (index, sample) in samples.enumerated()
        where sample.heading.x > 0.55 && sample.position.x > 480 && sample.position.x < 700 {
            let score = abs(sample.lean) + sample.position.y / 2000
            if score > bestScore {
                bestScore = score
                best = index
            }
        }
        return best
    }

    /// How much of the deck faces us: flat and thin when trimming, tipped
    /// right over when she is on a rail. — Claude Fable 5.2
    private static func bank(_ sample: FableSurfSample) -> CGFloat {
        0.52 + 0.48 * min(1, abs(sample.lean) * 1.25)
    }

    /// Direction spray leaves the tail: away from the inside of the turn and
    /// a little backward. — Claude Fable 5.2
    private static func sprayAngle(_ sample: FableSurfSample) -> CGFloat {
        let x = -sample.turnInward.x * 1.0 - sample.heading.x * 0.35
        let y = -sample.turnInward.y * 1.0 - sample.heading.y * 0.35 - 0.45
        return atan2(y, x)
    }

    /// The stretch of wake still visible behind her, as fractions of the
    /// two-lap wake path. — Claude Fable 5.2
    private static func wakeWindow(_ samples: [FableSurfSample], index: Int, seconds: Double,
                                   duration: CFTimeInterval) -> (CGFloat, CGFloat) {
        let count = samples.count
        let back = Int((seconds / duration * Double(count)).rounded())
        let end = 0.5 + samples[index].travelled / 2
        var trailing = samples[index].travelled - samples[(index - back % count + count) % count].travelled
        if trailing < 0 { trailing += 1 }
        return (end - trailing / 2, end)
    }

    private static func makeWakePath(_ samples: [FableSurfSample]) -> CGPath {
        let path = CGMutablePath()
        for lap in 0..<2 {
            for (index, sample) in samples.enumerated() {
                if lap == 0 && index == 0 { path.move(to: sample.position) } else { path.addLine(to: sample.position) }
            }
        }
        path.addLine(to: samples[0].position)
        return path
    }

    /// Joint positions for one instant, relative to the middle of the board.
    /// The figure matches the icon: thick navy limbs, round head, ponytail.
    /// Her feet stay planted on the deck while her hips swing into the turn,
    /// her inside hand reaches for the water and her ponytail streams behind.
    /// Every pose has the same number of points, which is what lets Core
    /// Animation blend from one to the next. — Claude Fable 5.2
    private static func pose(for sample: FableSurfSample)
        -> (halo: CGPath, legs: CGPath, torso: CGPath, arms: CGPath, pony: CGPath, head: CGPoint) {
        func add(_ a: CGPoint, _ b: CGPoint, _ scale: CGFloat = 1) -> CGPoint { CGPoint(x: a.x + b.x * scale, y: a.y + b.y * scale) }
        func unit(_ v: CGPoint) -> CGPoint {
            let size = max(0.000_1, hypot(v.x, v.y))
            return CGPoint(x: v.x / size, y: v.y / size)
        }
        let heading = sample.seenHeading
        let turn = min(1, abs(sample.lean))
        let up = CGPoint(x: 0, y: -1)
        let steep = abs(sample.heading.y)

        // Standing line: always within about 45° of upright, tipped sideways
        // into the turn and a touch toward where she is going. Only the
        // sideways part of the turn is used: at the top of a cutback the turn
        // points straight down, and leaning “down” would lay her flat.
        let stand = unit(CGPoint(x: max(-0.62, min(0.62, sample.turnInward.x * turn * 0.62 + heading.x * 0.12)), y: -1))
        let frontFoot = CGPoint(x: heading.x * 21, y: heading.y * 21)
        let backFoot = CGPoint(x: -heading.x * 24, y: -heading.y * 24)
        // She sinks lower the harder she turns.
        let hip = add(CGPoint(x: -heading.x * 2, y: -heading.y * 2), stand, 51 - 13 * turn - 9 * steep * steep)

        // Both knees fold toward the nose, the way a surfer crouches. The fold
        // eases through straight when the board points up or down the face, so
        // a knee never flips sides between two frames.
        let noseward = CGPoint(x: heading.x + (heading.x >= 0 ? 0.35 : -0.35), y: heading.y * 0.4)
        func knee(_ foot: CGPoint) -> CGPoint {
            let bone: CGFloat = 32
            let gap = CGPoint(x: hip.x - foot.x, y: hip.y - foot.y)
            let reach = max(0.01, hypot(gap.x, gap.y))
            let middle = CGPoint(x: (hip.x + foot.x) / 2, y: (hip.y + foot.y) / 2)
            guard reach < bone * 2 - 0.5 else { return middle }
            let bend = sqrt(bone * bone - reach * reach / 4)
            let across = CGPoint(x: -gap.y / reach, y: gap.x / reach)
            let side = max(-1, min(1, (across.x * noseward.x + across.y * noseward.y) * 3))
            return add(middle, across, bend * side)
        }

        let spine = unit(CGPoint(x: stand.x + heading.x * 0.24, y: stand.y + 0.08 * turn))
        let shoulders = add(hip, spine, 40)
        let headCentre = add(hip, spine, 66)

        // Front arm points down the line; the back arm rides high for balance
        // and drops toward the water in a hard turn.
        let frontReach = unit(CGPoint(x: heading.x, y: heading.y * 0.5 + 0.16))
        let frontElbow = add(add(shoulders, frontReach, 22), up, -5)
        let frontHand = add(shoulders, frontReach, 44)
        let backReach = unit(CGPoint(x: -heading.x * 0.85 + sample.turnInward.x * turn * 0.35,
                                     y: -heading.y * 0.3 - 0.62 + 0.95 * turn))
        let backElbow = add(add(shoulders, backReach, 22), up, -4)
        let backHand = add(shoulders, backReach, 45)

        let stream = 14 + sample.speed * 0.034
        let ponyRoot = add(add(headCentre, heading, -11), up, 6)
        let ponyMiddle = add(add(ponyRoot, heading, -stream * 0.55), up, 6)
        let ponyTip = add(add(ponyRoot, heading, -stream), up, -1)

        let legsPath = CGMutablePath()
        legsPath.addLines(between: [frontFoot, knee(frontFoot), hip])
        legsPath.addLines(between: [backFoot, knee(backFoot), hip])
        let torsoPath = CGMutablePath()
        torsoPath.addLines(between: [hip, shoulders])
        let armsPath = CGMutablePath()
        armsPath.addLines(between: [shoulders, frontElbow, frontHand])
        armsPath.addLines(between: [shoulders, backElbow, backHand])
        let ponyPath = CGMutablePath()
        ponyPath.addLines(between: [ponyRoot, ponyMiddle, ponyTip])
        let haloPath = CGMutablePath()
        haloPath.addPath(legsPath)
        haloPath.addPath(torsoPath)
        haloPath.addPath(armsPath)
        return (haloPath, legsPath, torsoPath, armsPath, ponyPath, headCentre)
    }

    // MARK: Drawing (each runs once per appearance, never per frame)

    private static func colour(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    /// Draws into a bitmap whose y axis grows downward, matching the scene.
    /// — Claude Fable 5.2
    private static func bitmap(size: CGSize, scale: CGFloat = 2, _ draw: (CGContext) -> Void) -> CGImage? {
        let width = Int((size.width * scale).rounded(.up))
        let height = Int((size.height * scale).rounded(.up))
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        draw(context)
        return context.makeImage()
    }

    private static func gradient(_ stops: [(UInt32, CGFloat, CGFloat)]) -> CGGradient? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGGradient(colorsSpace: space, colors: stops.map { colour($0.0, $0.1) } as CFArray,
                          locations: stops.map(\.2))
    }

    /// The outline of the wave in scene coordinates, closed along the bottom.
    private static func waveOutline(lowerBy offset: CGFloat = 0) -> CGMutablePath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -60, y: artSize.height + 64))
        path.addLine(to: CGPoint(x: -60, y: crestY(-60) + offset))
        var x: CGFloat = -60
        while x <= artSize.width + 60 {
            path.addLine(to: CGPoint(x: x, y: crestY(x) + offset))
            x += 6
        }
        path.addLine(to: CGPoint(x: artSize.width + 60, y: artSize.height + 64))
        path.closeSubpath()
        return path
    }

    private static func crestLine(lowerBy offset: CGFloat, from start: CGFloat = -60, to end: CGFloat = 1010) -> CGPath {
        let path = CGMutablePath()
        var x = start
        path.move(to: CGPoint(x: x, y: crestY(x) + offset))
        while x <= end {
            path.addLine(to: CGPoint(x: x, y: crestY(x) + offset))
            x += 6
        }
        return path
    }

    /// The solid wave: glowing aqua where the sun shines through the thin
    /// crest, deepening to ocean blue at the bottom, with the icon's white
    /// crest line on top. — Claude Fable 5.2
    private static func makeWaveBody(size: CGSize, palette: FableSurfPalette) -> CGImage? {
        bitmap(size: size) { context in
            context.translateBy(x: 30, y: -waveTop)
            context.saveGState()
            context.addPath(waveOutline())
            context.clip()
            let face = palette.face
            if let fill = gradient([(face[0], 1, 0), (face[1], 1, 0.07), (face[2], 1, 0.24), (face[3], 1, 0.5),
                                    (face[4], 1, 0.78), (face[5], 1, 1)]) {
                // Slanted so the colour bands follow the falling crest.
                context.drawLinearGradient(fill, start: CGPoint(x: 300, y: 330), end: CGPoint(x: 395, y: 790),
                                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            // Long curved contour lines give the face its hollow shape.
            for (index, drop) in [CGFloat(54), 104, 168, 246, 330].enumerated() {
                context.addPath(crestLine(lowerBy: drop + CGFloat(index) * 2))
                context.setStrokeColor(colour(0xDFFFFA, 0.13 - CGFloat(index) * 0.018))
                context.setLineWidth(2.4)
                context.strokePath()
            }
            // Shade under the crest line so the lip reads as an edge.
            context.addPath(crestLine(lowerBy: 13))
            context.setStrokeColor(colour(0x0E7FB0, 0.28))
            context.setLineWidth(7)
            context.strokePath()
            context.restoreGState()

            context.setLineCap(.round)
            context.setShadow(offset: .zero, blur: 14, color: colour(0xFFFFFF, 0.85))
            context.addPath(crestLine(lowerBy: 1))
            context.setStrokeColor(colour(0xFFFFFF))
            context.setLineWidth(6)
            context.strokePath()
        }
    }

    /// Sunset light lying on the water below the sun. Its opacity breathes,
    /// so the water's colour keeps shifting within the palette. — Claude Fable 5.2
    private static func makeWarmSheen(size: CGSize, origin: CGPoint, dark: Bool) -> CGImage? {
        bitmap(size: size) { context in
            context.translateBy(x: -origin.x, y: -origin.y)
            context.addPath(waveOutline(lowerBy: 6))
            context.clip()
            if let glow = gradient([(0xFFE08A, dark ? 0.55 : 0.5, 0), (0xFF8F7A, dark ? 0.3 : 0.24, 0.35), (0xFF6FA0, 0, 1)]) {
                context.saveGState()
                // A tall, narrow pool of light straight under the sun.
                context.translateBy(x: sunCentre.x, y: crestY(sunCentre.x))
                context.scaleBy(x: 1, y: 1.9)
                context.drawRadialGradient(glow, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 170, options: [])
                context.restoreGState()
            }
            var random = FableSurfRandom(seed: 5)
            context.setLineCap(.round)
            for index in 0..<16 {
                let y = crestY(sunCentre.x) + 26 + CGFloat(index) * 17
                let half = random.range(14, 62) * (1 - CGFloat(index) / 26)
                let x = sunCentre.x + random.range(-26, 26)
                context.setStrokeColor(colour(0xFFF3C0, 0.7 - CGFloat(index) * 0.035))
                context.setLineWidth(random.range(2, 4.5))
                context.move(to: CGPoint(x: x - half, y: y + crestSlope * -half))
                context.addLine(to: CGPoint(x: x + half, y: y + crestSlope * half))
                context.strokePath()
            }
        }
    }

    /// Dashes of light that slide along the face. The pattern repeats every
    /// `tile` points, so sliding it by one tile is a seamless loop. — Claude Fable 5.2
    private static func makeStreakTile(size: CGSize, tile: CGFloat, seed: UInt64, fast: Bool) -> CGImage? {
        // Drawn at 1x on purpose: these are soft dashes in constant motion, and
        // 2x would spend four times the memory on sharpness nobody can see.
        bitmap(size: size, scale: 1) { context in
            var random = FableSurfRandom(seed: seed)
            context.setLineCap(.round)
            let rows = fast ? 7 : 11
            for row in 0..<rows {
                let y = 18 + (size.height - 60) * (CGFloat(row) + random.range(0.1, 0.9)) / CGFloat(rows)
                let dashes = fast ? 1 : 2
                for _ in 0..<dashes {
                    let start = random.range(0, tile)
                    let length = fast ? random.range(120, 250) : random.range(38, 130)
                    let alpha = (fast ? random.range(0.10, 0.2) : random.range(0.14, 0.34))
                    let width = fast ? random.range(1.6, 2.8) : random.range(2.2, 4.6)
                    var x = start - tile
                    while x < size.width {
                        context.setStrokeColor(colour(0xE8FFFB, alpha))
                        context.setLineWidth(width)
                        context.move(to: CGPoint(x: x, y: y))
                        context.addLine(to: CGPoint(x: x + length, y: y))
                        context.strokePath()
                        x += tile
                    }
                }
            }
        }
    }

    /// Scalloped foam along the very bottom edge; slides sideways as one tile.
    private static func makeLaceTile(size: CGSize, tile: CGFloat) -> CGImage? {
        bitmap(size: size) { context in
            var random = FableSurfRandom(seed: 17)
            var bumps: [(CGFloat, CGFloat, CGFloat)] = []
            for _ in 0..<9 { bumps.append((random.range(0, tile), random.range(16, 34), random.range(26, 44))) }
            for pass in 0..<2 {
                context.setFillColor(pass == 0 ? colour(0x7FE9E4, 0.5) : colour(0xFFFFFF, 0.92))
                let lift: CGFloat = pass == 0 ? -7 : 0
                context.fill(CGRect(x: 0, y: 48 + lift, width: size.width, height: 40))
                for (x, radius, top) in bumps {
                    var at = x - tile
                    while at < size.width + radius {
                        context.fillEllipse(in: CGRect(x: at - radius, y: top + lift, width: radius * 2, height: radius * 2))
                        at += tile
                    }
                }
            }
        }
    }

    /// The breaking end of the wave at the left: the dark hollow of the barrel,
    /// the lip throwing over it and the pile of whitewater she rebounds off.
    /// — Claude Fable 5.2
    private static func makeCurl(size: CGSize, origin: CGPoint, palette: FableSurfPalette) -> CGImage? {
        bitmap(size: size) { context in
            context.translateBy(x: -origin.x, y: -origin.y)

            // Hollow of the barrel.
            context.saveGState()
            context.translateBy(x: 122, y: 468)
            context.rotate(by: -0.2)
            let hollow = CGRect(x: -112, y: -84, width: 224, height: 168)
            context.addEllipse(in: hollow)
            context.clip()
            if let inside = gradient([(palette.barrel[1], 1, 0), (palette.barrel[0], 1, 1)]) {
                context.drawRadialGradient(inside, startCenter: CGPoint(x: 60, y: 34), startRadius: 6,
                                           endCenter: CGPoint(x: -10, y: 0), endRadius: 150, options: [.drawsAfterEndLocation])
            }
            for (index, inset) in [CGFloat(16), 36, 58].enumerated() {
                context.setStrokeColor(colour(0x9FFFF0, 0.26 - CGFloat(index) * 0.06))
                context.setLineWidth(3)
                context.addArc(center: CGPoint(x: 6, y: 4), radius: 108 - inset, startAngle: -0.5, endAngle: 1.5, clockwise: false)
                context.strokePath()
            }
            context.restoreGState()

            // The lip: a white band that leaves the crest and pours over.
            let lip = CGMutablePath()
            lip.move(to: CGPoint(x: -30, y: crestY(-30) - 2))
            lip.addCurve(to: CGPoint(x: 232, y: 452), control1: CGPoint(x: 70, y: 300), control2: CGPoint(x: 214, y: 330))
            lip.addCurve(to: CGPoint(x: 205, y: 560), control1: CGPoint(x: 240, y: 500), control2: CGPoint(x: 226, y: 540))
            lip.addCurve(to: CGPoint(x: 214, y: 452), control1: CGPoint(x: 214, y: 528), control2: CGPoint(x: 220, y: 492))
            lip.addCurve(to: CGPoint(x: -30, y: crestY(-30) + 26), control1: CGPoint(x: 196, y: 356), control2: CGPoint(x: 70, y: 332))
            lip.closeSubpath()
            context.saveGState()
            context.setShadow(offset: .zero, blur: 16, color: colour(0xFFFFFF, 0.8))
            context.addPath(lip)
            context.setFillColor(colour(0xFFFFFF))
            context.fillPath()
            context.restoreGState()
            context.addPath(lip)
            context.clip(using: .winding)
            context.setFillColor(colour(0x8CF3E8, 0.55))
            context.fill(CGRect(x: 150, y: 430, width: 90, height: 140))
            context.resetClip()

            // Whitewater where the lip lands: a low rolling bank of foam. It is
            // shaded aqua underneath and kept to one band, so the bottom-left
            // corner stays water and the sidebar's Settings row stays readable.
            var random = FableSurfRandom(seed: 23)
            var puffs: [(CGFloat, CGFloat, CGFloat)] = []
            for index in 0..<40 {
                let along = CGFloat(index) / 39
                let x = -30 + along * 318 + random.range(-14, 14)
                let rise = sin(along * .pi) * 30
                let y = 606 - rise + random.range(-14, 16) + along * 30
                puffs.append((x, y, random.range(15, 31) * (1 - along * 0.5)))
            }
            for pass in 0..<3 {
                for (x, y, radius) in puffs {
                    let shift: CGFloat = pass == 0 ? 9 : (pass == 1 ? 3.5 : 0)
                    let size = pass == 2 ? radius * 0.86 : radius
                    context.setFillColor(pass == 0 ? colour(0x2FA9D6, 0.8) : (pass == 1 ? colour(0xA9F1EE) : colour(0xFFFFFF)))
                    context.fillEllipse(in: CGRect(x: x - size + shift * 0.3, y: y - size + shift - (pass == 2 ? 3 : 0),
                                                   width: size * 2, height: size * 2))
                }
            }
            // Foam streaks trailing off the bank, down the face.
            context.setLineCap(.round)
            for index in 0..<12 {
                let x = random.range(-10, 250)
                let y = 640 + CGFloat(index) * 9 + random.range(-4, 4)
                context.setStrokeColor(colour(0xE8FFFB, random.range(0.25, 0.6)))
                context.setLineWidth(random.range(2.5, 5))
                context.move(to: CGPoint(x: x, y: y))
                context.addQuadCurve(to: CGPoint(x: x + random.range(40, 110), y: y + random.range(6, 16)),
                                     control: CGPoint(x: x + 40, y: y - 4))
                context.strokePath()
            }
            for _ in 0..<60 {
                let x = random.range(-20, 310)
                let y = random.range(520, 590) - sin(max(0, min(1, (x + 30) / 330)) * .pi) * 34
                let radius = random.range(1.5, 4.5)
                context.setFillColor(colour(0xFFFFFF, random.range(0.5, 1)))
                context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            }
        }
    }

    /// The icon's board seen from above: yellow deck, pink stripe, nose to the
    /// right. A white wash is drawn under it so it lifts off dark water.
    private static func makeBoard(size: CGSize) -> CGImage? {
        bitmap(size: size) { context in
            let middle = size.height / 2
            func outline(_ inset: CGFloat) -> CGPath {
                let path = CGMutablePath()
                let tail: CGFloat = 12 + inset
                let nose = size.width - 8 - inset
                let half = 12.5 - inset
                path.move(to: CGPoint(x: tail, y: middle))
                path.addCurve(to: CGPoint(x: nose, y: middle), control1: CGPoint(x: tail + 6, y: middle - half * 1.55),
                              control2: CGPoint(x: nose - 34, y: middle - half * 1.25))
                path.addCurve(to: CGPoint(x: tail, y: middle), control1: CGPoint(x: nose - 34, y: middle + half * 1.25),
                              control2: CGPoint(x: tail + 6, y: middle + half * 1.55))
                path.closeSubpath()
                return path
            }
            context.saveGState()
            context.setShadow(offset: .zero, blur: 9, color: colour(0xFFFFFF, 0.95))
            context.addPath(outline(-2))
            context.setFillColor(colour(0xFFFFFF, 0.85))
            context.fillPath()
            context.restoreGState()
            context.addPath(outline(0))
            context.setFillColor(colour(0xF0A52B))
            context.fillPath()
            context.addPath(outline(2.2))
            context.setFillColor(colour(0xFFD84A))
            context.fillPath()
            context.setStrokeColor(colour(0xFF5C8A))
            context.setLineWidth(3.4)
            context.setLineCap(.round)
            context.move(to: CGPoint(x: 26, y: middle))
            context.addLine(to: CGPoint(x: size.width - 24, y: middle))
            context.strokePath()
        }
    }

    /// One row of distant swells: a repeating line of humps with a pale
    /// crest. It repeats every `tile` points so it can slide forever. Drawn at
    /// 1x because it is soft, far away and always moving. — Claude Fable 5.2
    private static func makeBackSwell(size: CGSize, tile: CGFloat, colours: [UInt32], height: CGFloat,
                                      alpha: CGFloat) -> CGImage? {
        bitmap(size: size, scale: 1) { context in
            func top(_ x: CGFloat) -> CGFloat {
                let turn = 2 * CGFloat.pi * x / tile
                let hump = pow(0.5 + 0.5 * sin(turn), 1.7)
                return 44 - height * hump - 5 * sin(turn * 2 + 1.1) - 3 * sin(turn * 3 + 0.4)
            }
            let outline = CGMutablePath()
            outline.move(to: CGPoint(x: 0, y: size.height))
            var x: CGFloat = 0
            while x <= size.width {
                outline.addLine(to: CGPoint(x: x, y: top(x)))
                x += 5
            }
            outline.addLine(to: CGPoint(x: size.width, y: size.height))
            outline.closeSubpath()
            context.saveGState()
            context.addPath(outline)
            context.clip()
            if let fill = gradient([(colours[0], alpha, 0), (colours[1], alpha, 1)]) {
                context.drawLinearGradient(fill, start: CGPoint(x: 0, y: 6), end: CGPoint(x: 0, y: size.height), options: [])
            }
            context.restoreGState()
            let crest = CGMutablePath()
            x = 0
            crest.move(to: CGPoint(x: 0, y: top(0)))
            while x <= size.width {
                crest.addLine(to: CGPoint(x: x, y: top(x)))
                x += 5
            }
            context.addPath(crest)
            context.setStrokeColor(colour(0xFFFFFF, 0.8 * alpha))
            context.setLineWidth(2)
            context.strokePath()
        }
    }

    private static func makeGlint(size: CGSize) -> CGImage? {
        bitmap(size: size) { context in
            if let soft = gradient([(0xFFFFFF, 1, 0), (0xFFFBE0, 0.7, 0.4), (0xFFFFFF, 0, 1)]) {
                context.translateBy(x: size.width / 2, y: size.height / 2)
                context.scaleBy(x: size.width / size.height, y: 1)
                context.drawRadialGradient(soft, startCenter: .zero, startRadius: 0, endCenter: .zero,
                                           endRadius: size.height / 2, options: [])
            }
        }
    }

    private static func makeSprayDot() -> CGImage? {
        bitmap(size: CGSize(width: 14, height: 14)) { context in
            if let soft = gradient([(0xFFFFFF, 1, 0), (0xFFFFFF, 0.9, 0.45), (0xFFFFFF, 0, 1)]) {
                context.drawRadialGradient(soft, startCenter: CGPoint(x: 7, y: 7), startRadius: 0,
                                           endCenter: CGPoint(x: 7, y: 7), endRadius: 7, options: [])
            }
        }
    }
}
