import AppKit
import QuartzCore

/// Ethan’s “cutting the waves” is a continuous run, even between clicks.
/// The board, rider and water all sample one periodic track. The compositor
/// plays the idle loop without any timers or per-frame SwiftUI updates. — GPT-6.3 Astra
@MainActor
final class AstraSurf {
    let root = CALayer()
    private let camera = CALayer()
    private let art = CALayer()
    private var dark = false
    private var light: SurfDaylight
    private var weather: SurfWeather?
    private var air = SurfAir()
    private let horizon: SurfSky
    private let silver = CALayer()
    private let swell = CALayer()
    private let ride = CALayer()
    private let shoreBreak = CALayer()

    // Water, foam and the board are vector shapes, so the hour can re-dye them
    // from the colour they were designed with. The two painted waves can't be;
    // each carries a flat veil with its own silhouette in the same light.
    private var dyes: [(layer: CAShapeLayer, tone: SurfTone, alpha: CGFloat, role: SurfHour.Role, stroked: Bool)] = []
    private var veils: [(shade: CAShapeLayer, crest: CAShapeLayer)] = []

    private static let lap = 4.65
    // Ethan's mouse marks the centre of a carve, never a fixed frame.
    // The compositor keeps running the entire cutback, pose and spray cycle
    // when the pointer comes to rest. — GPT-6.3 Astra
    private let heave = CALayer()
    private let run = CALayer()
    private var epoch: CFTimeInterval = 0
    private var track: [CGPoint] = []
    private var cut: [(across: CGFloat, lift: CGFloat)] = []
    private var sprayOrigins: [(anchor: CALayer, sample: Int, lifetime: CGFloat)] = []
    private var aim = Glide()
    private var influence = Glide()

    // Ethan wants the surfer to build speed into a turn. Pass the mouse
    // through three damped stages so a new target changes neither velocity
    // nor acceleration instantaneously, even on a mid-carve reversal.
    private struct Glide {
        var target: CGFloat
        private var lead: CGFloat
        private var follow: CGFloat
        private(set) var value: CGFloat

        init(at start: CGFloat = 0) {
            target = start
            lead = start
            follow = start
            value = start
        }

        // Exact solution of three cascaded first-order lags. Peak speed
        // comes about 0.30 s into a sweep, independent of display refresh.
        mutating func step(_ elapsed: CFTimeInterval) -> Bool {
            let t = CGFloat(elapsed) * 6.75
            let decay = exp(-t)
            let first = lead - target
            let second = follow - target
            value = target + (value - target + t * (second + 0.5 * t * first)) * decay
            follow = target + (second + t * first) * decay
            lead = target + first * decay
            if max(abs(value - target), abs(follow - target), abs(lead - target)) < 0.0003 {
                self = Glide(at: target)
                return false
            }
            return true
        }
    }

    private let rider = CALayer()
    private var sequence: [(CALayer, String, CAKeyframeAnimation)] = []

    var isAnimating: Bool { rider.animation(forKey: "line") != nil }
    var isCarving: Bool { camera.animation(forKey: "cut") != nil }

    init() {
        let now = SurfDaylight.current
        light = now
        // Build without implicit actions: a scene that opens under Reduce Motion
        // never reaches `stop`, so nothing may start animating here.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        horizon = SurfSky(light: now)
        root.addSublayer(camera)
        camera.position = CGPoint(x: 475, y: 580)
        camera.addSublayer(art)
        art.position = CGPoint(x: -475, y: -580)
        art.addSublayer(horizon.backdrop)
        drawSets()
        layout(extraSky: 0)
        relight()
        CATransaction.commit()
    }

    /// `visibleTop` is the art's y at the top edge of the window: positive when
    /// a wide window crops the sky, negative when a tall one shows more of it.
    func layout(extraSky: CGFloat, visibleTop: CGFloat = 0) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        horizon.fit(top: extraSky > 0 ? -extraSky : max(0, visibleTop))
        CATransaction.commit()
    }

    /// The macOS appearance chooses the contrast of the scene, never its hour.
    func setDark(_ dark: Bool) {
        guard dark != self.dark else { return }
        self.dark = dark
        relight()
    }

    /// Glide to the new hour instead of stepping. The host asks about once a
    /// minute, so three seconds settles well before the next change. A still or
    /// hidden ocean takes the new light at once and adds no animation.
    func setLighting(_ light: SurfDaylight, animated: Bool) {
        guard light != self.light else { return }
        self.light = light
        relight(over: animated && isAnimating ? 3 : 0)
    }

    /// Weather rolls in over the hour that is already showing. `nil` is no
    /// forecast: the plain daylight scene. The waves and the ride never restart.
    func setWeather(_ weather: SurfWeather?, animated: Bool) {
        guard weather != self.weather else { return }
        self.weather = weather
        air = SurfAir(weather)
        relight(over: animated && isAnimating ? 5 : 0)
    }

    private func relight(over duration: CFTimeInterval = 0) {
        let moonlit = surfEase(light.solarElevation, -2, -11)
        let hour = SurfHour.at(light).under(air, night: moonlit)
        CATransaction.begin()
        // Set this both ways. The host's own transaction has actions disabled.
        CATransaction.setDisableActions(duration == 0)
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        if duration > 0 {
            // Core Animation reports back on the main thread. Rain keeps falling
            // while it fades, then its clocks stop.
            CATransaction.setCompletionBlock { [weak self] in
                MainActor.assumeIsolated { self?.horizon.weather.settle() }
            }
        }
        horizon.relight(light, hour: hour, dark: dark, air: air)
        for dye in dyes {
            let ink = dye.tone.under(hour.cast(dye.role)).ink(dye.alpha)
            if dye.stroked { dye.layer.strokeColor = ink } else { dye.layer.fillColor = ink }
        }
        // Dim the painted faces at night, then let the moon draw their crests.
        // Under cloud a fainter line still separates the waves in the dark.
        let crestLight = 0.74 * moonlit * (1 - 0.5 * air.closed)
        for (shade, crest) in veils {
            shade.fillColor = hour.water.tone.ink(hour.water.amount)
            crest.strokeColor = hour.key.ink(crestLight)
        }
        CATransaction.commit()
        // Begin new loops outside that transaction. They never end, so inside it
        // they would hold back its completion for good.
        if isAnimating { horizon.weather.begin() }
        if duration == 0 { horizon.weather.settle() }
    }

    func start() {
        guard !isAnimating else { return }
        horizon.start()
        // Carry the board and the two faces on the same tide. Overlapping
        // sets roll through their peaks without a pause at every keyframe.
        // Only the smaller shore ripple runs against that current. — GPT-6.3 Astra
        let tide = (0...96).map { index -> NSValue in
            let a = CGFloat(index % 96) * .pi / 48
            let height = 1.03 + 0.067 * sin(2*a) + 0.026 * sin(3*a + 0.6)
            let shift = 11 * sin(2*a - 0.9) + 7 * sin(3*a)
            let t = CGAffineTransform(translationX: shift, y: 720 * (1 - height))
            return NSValue(caTransform3D: CATransform3DMakeAffineTransform(t.scaledBy(x: 1, y: height)))
        }
        for (layer, key) in [(ride, "sets"), (heave, "heave")] {
            let clip = CAKeyframeAnimation(keyPath: "transform")
            clip.values = tide
            clip.duration = 13.6
            clip.repeatCount = .infinity
            layer.add(clip, forKey: key)
        }
        shoreBreak.surfWander("wash", [(0, 0), (-12, -5), (-5, -3), (9, 4), (0, 0)], 4.8)
        silver.surfLoop("phosphor", "opacity", [1, 0.36, 0.83, 0.54, 1], 7.1)
        epoch = CACurrentMediaTime()
        for (layer, key, clip) in sequence {
            clip.beginTime = layer.convertTime(epoch, from: nil)
            layer.add(clip, forKey: key)
        }
    }

    func steer(to fraction: CGFloat) {
        guard isAnimating, fraction.isFinite else { return }
        let target = min(1, max(0, fraction))
        if influence.value == 0 {
            // On entry the blend carries the board from the open wave.
            aim = Glide(at: target)
        } else {
            aim.target = target
        }
        influence.target = 1
    }

    func resumeRide() {
        influence.target = 0
    }

    // Reuse the timing of the original bottom turns and aerial. The outward
    // and return passes take different lines through the same stretch of wave.
    // Ease the turn inward near the window edges without a dead strip.
    private func carvePath() -> [CGPoint] {
        let side = 2 * aim.value - 1
        let edge = side * side * side * side
        let center = root.bounds.width * (0.5 + side * (0.5 - 0.091 * edge))
        let radius = 137 - 79 * edge
        let mix = influence.value
        return track.enumerated().map { index, point in
            let (across, lift) = cut[index]
            let x = center + radius * across
            let slope = (x - 450) / 474
            let water = 682 - 107 * slope * slope - 20 * slope
            let y = water + lift
            return CGPoint(x: point.x + mix * (x - point.x), y: point.y + mix * (y - point.y))
        }
    }

    @discardableResult
    func advanceSteering(by elapsed: CFTimeInterval) -> Bool {
        guard isAnimating else { return false }
        let following = aim.step(elapsed)
        let reshaping = influence.step(elapsed)
        let points = carvePath()
        let path = CAKeyframeAnimation(keyPath: "position")
        path.beginTime = epoch
        path.duration = Self.lap
        path.repeatCount = .infinity
        path.values = points.map { NSValue(point: $0) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Keep the board, yaw and impact clocks continuous as the tighter
        // local turns pick up speed. No display link runs for a settled loop.
        let rate = Float(1 + 0.48 * influence.value)
        if run.speed != rate {
            let now = CACurrentMediaTime()
            let local = run.convertTime(now, from: nil)
            run.beginTime = heave.convertTime(now, from: nil)
            run.timeOffset = local
            run.speed = rate
        }
        rider.add(path, forKey: "line")
        let localTime = run.convertTime(CACurrentMediaTime(), from: nil)
        for (anchor, index, lifetime) in sprayOrigins {
            // Once the board releases a splash, leave that water behind.
            // While it's visible, hold its launch point for this lap only.
            // The next lap uses the latest route even if steering has slept.
            let launch = Self.lap * CGFloat(index) / CGFloat(track.count - 1)
            let age = (localTime - epoch + Self.lap - launch).truncatingRemainder(dividingBy: Self.lap)
            if age < lifetime, anchor.animation(forKey: "released") == nil {
                let pin = CABasicAnimation(keyPath: "position")
                pin.fromValue = anchor.position
                pin.toValue = anchor.position
                pin.beginTime = localTime
                pin.duration = lifetime - age
                anchor.add(pin, forKey: "released")
            }
            anchor.position = CGPoint(x: points[index].x - track[index].x, y: points[index].y - track[index].y)
        }
        CATransaction.commit()
        return reshaping || (influence.target > 0 && following)
    }

    func carve() {
        // Push in on the moving board. Repeated navigation starts at the
        // current lens and never changes the phase of the ride. — GPT-6.3 Astra
        let x = rider.presentation()?.position.x ?? rider.position.x
        let start = camera.presentation()?.transform ?? camera.transform
        let push = CATransform3DMakeTranslation((475 - x) * 0.039, 0, 0)
        let zoom = CATransform3DScale(push, 1.055, 1.055, 1)
        let swing = CATransform3DRotate(zoom, x > 475 ? 0.009 : -0.009, 0, 0, 1)
        let clip = CAKeyframeAnimation(keyPath: "transform")
        clip.keyTimes = [0, 0.41, 1]
        clip.values = [start, swing, CATransform3DIdentity].map { NSValue(caTransform3D: $0) }
        clip.timingFunctions = [.init(name: .easeInEaseOut), .init(name: .easeInEaseOut)]
        clip.duration = 0.76
        camera.add(clip, forKey: "cut")
    }

    func stop() {
        guard isAnimating || isCarving else { return }
        aim = Glide()
        influence = Glide()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        run.speed = 1
        run.timeOffset = 0
        run.beginTime = 0
        for (anchor, _, _) in sprayOrigins {
            anchor.removeAnimation(forKey: "released")
            anchor.position = .zero
        }
        CATransaction.commit()
        // A change of hour can still be easing through any layer in the scene,
        // so clear the whole tree rather than a list of the looping ones.
        root.surfStill()
    }

    private func dye(_ layer: CAShapeLayer, _ color: UInt32, _ alpha: CGFloat = 1, as role: SurfHour.Role,
                     stroked: Bool = false) {
        if stroked { layer.fillColor = nil }
        dyes.append((layer, SurfTone(color), alpha, role, stroked))
    }

    private func veil(_ wave: CALayer, along edge: CGPath, base: CGFloat) {
        let shade = CAShapeLayer()
        shade.path = surfFace(edge, base: base)
        let crest = CAShapeLayer()
        crest.path = edge
        crest.fillColor = nil
        crest.lineWidth = 2.2
        crest.lineCap = .round
        wave.addSublayer(shade)
        wave.addSublayer(crest)
        veils.append((shade, crest))
    }

    // Ethan’s “waves ... move along and change over time”. Carry the rider,
    // spray and breaking faces together. The two longer swells travel *through*
    // the water at different speeds, independent of each turn. — GPT-6.3 Astra
    private func drawSets() {
        // Each path has the same cubic topology. Match values AND velocities
        // across the join by sampling only whole cycles of the three components.
        func train(_ layer: CALayer, baseline: CGFloat, height: CGFloat,
                   period: CFTimeInterval, spacing: CGFloat, color: UInt32) {
            let y0 = baseline
            let frames = 96
            var faces = [CGPath]()
            var tips = [CGPath]()
            var trails = [CGPath]()
            for frame in 0...frames {
                let angle = 2 * CGFloat.pi * CGFloat(frame % frames) / CGFloat(frames)
                func sea(_ x: CGFloat) -> CGFloat {
                    let wave = x / spacing * 2 * .pi
                    let phase = wave + angle * 3 + 0.42 * sin(0.61 * wave + angle)
                    let energy = 0.79 + 0.21 * cos(0.37 * wave + angle * 2)
                    let roll = sin(phase) + 0.28 * cos(phase * 2 + 0.55)
                    return y0 + height * (energy * roll + 0.25 * sin(wave * 1.46 + angle * 4))
                }
                let lip = CGMutablePath()
                let width = CGFloat(14)
                lip.move(to: CGPoint(x: -70, y: sea(-70)))
                for i in -5..<73 {
                    let x = CGFloat(i) * width
                    let y = lip.currentPoint.y
                    let next = sea(x + width)
                    let before = sea(x - width)
                    let after = sea(x + width * 2)
                    lip.addCurve(to: CGPoint(x: x + width, y: next),
                                 control1: CGPoint(x: x + width / 3, y: y + (next - before) / 6),
                                 control2: CGPoint(x: x + width * 2 / 3, y: next - (after - y) / 6))
                }
                tips.append(lip.copy()!)
                let wake = CGMutablePath()
                for i in 0..<7 {
                    let x = CGFloat(i) * spacing * 0.54 - 37 + 21 * sin(angle + CGFloat(i))
                    let y = sea(x) + height * 0.32 + 2
                    wake.move(to: CGPoint(x: x, y: y))
                    wake.addQuadCurve(to: CGPoint(x: x + 72, y: sea(x + 72) + 6),
                                      control: CGPoint(x: x + 26, y: sea(x + 26) + 5))
                }
                trails.append(wake)
                lip.addLine(to: CGPoint(x: lip.currentPoint.x, y: 810))
                lip.addLine(to: CGPoint(x: -70, y: 810))
                lip.closeSubpath()
                faces.append(lip)
            }
            func band(_ paths: [CGPath], _ ink: UInt32, _ alpha: CGFloat, as role: SurfHour.Role,
                      stroke: CGFloat = 0) {
                let shape = CAShapeLayer()
                shape.path = paths.first
                dye(shape, ink, alpha, as: role, stroked: stroke > 0)
                shape.lineWidth = stroke
                shape.lineCap = .round
                layer.addSublayer(shape)
                let animation = CAKeyframeAnimation(keyPath: "path")
                animation.values = paths
                animation.duration = period
                animation.repeatCount = .infinity
                sequence.append((shape, "rollingWave", animation))
            }
            band(faces, color, 0.57, as: .water)
            band(tips, 0x8AFFEC, 0.45, as: .water, stroke: height * 0.33)
            band(tips, 0xFDFFEF, 0.84, as: .foam, stroke: 1.5)
            band(trails, 0xB0FFEC, 0.62, as: .foam, stroke: 1.2)
        }
        train(art, baseline: 613, height: 16, period: 13.7, spacing: 286, color: 0x1758A0)
        art.addSublayer(ride)
        drawWave()
        drawShoreBreak()
        drawBreaker()
        // Sun and moonlight lie on the wave faces, behind the nearest swell and
        // the surfer. They share the tide, so they never float off the water.
        ride.addSublayer(horizon.glade)
        ride.addSublayer(horizon.weather.surface)
        train(ride, baseline: 767, height: 23, period: 9.1, spacing: 382, color: 0x081B67)
        // Most of the weather falls behind the surfer, so she stays easy to
        // follow. Only a few close drops and flakes cross in front of her.
        art.addSublayer(horizon.weather.middle)
        drawRun()
        art.addSublayer(horizon.weather.front)
    }

    private func drawWave() {
        ride.addSublayer(swell)
        let rim = curve(-56, 555, (31, 402, 160, 365, 252, 444),
                        (297, 484, 277, 523, 255, 534), (260, 490, 217, 467, 182, 478),
                        (101, 503, 84, 596, 168, 626), (320, 681, 444, 605, 584, 621),
                        (718, 637, 861, 526, 1001, 535))
        paint(swell, in: CGRect(x: -46, y: 362, width: 1042, height: 435)) { p in
            p.context.saveGState()
            p.clip(rim, base: 798)
            p.gradient(390, 801, [0xEBFFFF, 0x4DE4DA, 0x149FC2, 0x0760BA, 0x112291, 0x17185E, 0x101A42])
            p.glow(180, 472, radius: 153, tint: 0xB9FFF2, opacity: 0.91)
            p.glow(52, 581, radius: 196, tint: 0x032979, opacity: 0.95)
            p.glow(756, 589, radius: 183, tint: 0x97F3E0, opacity: 0.68)
            p.fill(curve(-57, 583, (71, 399, 220, 371, 272, 515), (173, 354, 2, 570, -53, 694)),
                   0x076BA9, 0.40)
            p.fill(curve(247, 446, (141, 381, -33, 670, 359, 650), (101, 707, -6, 583, 101, 476),
                         (145, 431, 211, 420, 247, 446)), 0xBFFFF1, 0.21)
            for i in 1...32 {
                let t = CGFloat(i) / 32
                let bevel = 12 * surfNoise(i, 29)
                let blue: UInt32 = i.isMultiple(of: 3) ? 0x043875 : 0xAFFFF4
                p.stroke(curve(-55, 516 + 168*t, (25 + t*37, 467 + 46*t, 148, 325 + 116*t, 262, 453 + 12*t)),
                         blue, 0.14, 1 + bevel * 0.2)
                // Each streak rounds the barrel and runs on into the opposing swell.
                // Its two halves share a tangent, so the eye can follow it through the trough. — GPT-6.3 Astra
                let joinY = 648 + t * 113
                let reach = 698 + 318 * surfNoise(i, 7)
                p.stroke(curve(199 - 73*t, 446 + bevel,
                               (59 - t*143, 492, 23 - t*173, joinY + 23, 338, joinY),
                               (653 + t*173, joinY - 23, 708, 559 + t*74, reach, 549 + t*93)),
                         blue, 0.22, 1 + bevel * 0.21)
            }
            // The hollow is translucent at the crest and deep indigo at the foot.
            p.fill(curve(225, 437, (91, 418, -22, 665, 334, 685), (59, 625, 130, 490, 293, 496)),
                   0x27FFEB, 0.31)
            p.fill(curve(125, 574, (150, 695, 469, 570, 726, 620), (468, 556, 298, 725, 125, 574)),
                   0xFFF9CE, 0.77)
            p.fill(curve(95, 579, (151, 747, 569, 569, 956, 568), (597, 632, 218, 775, 95, 579)),
                   0x39DDDA, 0.76)
            for i in 1...12 {
                let d = CGFloat(i) * 10
                p.stroke(curve(-42, 578 + d, (42, 546 + d, 32, 663 + d, 270 + surfNoise(i, 7)*142, 685 + d)),
                         0x63ECFF, 0.20, 0.6 + surfNoise(i, 22)*1.7)
            }
            p.context.restoreGState()
            p.stroke(rim, 0x73FFEF, 0.62, 9)
            p.stroke(rim, 0xF4FFEC, 0.99, 2.6)
        }
        veil(swell, along: rim, base: 798)
    }

    /// The lip rolls over the hollow. Water accelerates on the way down
    /// while wind carries the fine spray back off the top. — GPT-6.3 Astra
    private func drawBreaker() {
        let count = BreakerFrame.samples
        let frames = (0...count).map { BreakerFrame(phase: CGFloat($0 % count) / CGFloat(count)) }
        func stream(_ parent: CALayer, _ key: KeyPath<BreakerFrame, CGMutablePath>,
                    _ color: UInt32, _ alpha: Float, as role: SurfHour.Role) {
            let shape = CAShapeLayer()
            shape.path = frames[0][keyPath: key]
            dye(shape, color, as: role)
            shape.opacity = alpha
            parent.addSublayer(shape)
            let clip = CAKeyframeAnimation(keyPath: "path")
            clip.values = frames.map { $0[keyPath: key] }
            clip.duration = 5.4
            clip.repeatCount = .infinity
            sequence.append((shape, "breaker", clip))
        }
        stream(swell, \.sheet, 0x91FFF2, 0.95, as: .water)
        stream(swell, \.foam, 0xFFFEF0, 0.98, as: .foam)
        stream(swell, \.streaks, 0xB1FFF7, 0.71, as: .neon)
        stream(swell, \.spray, 0xFFFFFA, 0.91, as: .foam)
        stream(shoreBreak, \.wash, 0xF0FFFA, 0.79, as: .foam)
    }

    private func drawShoreBreak() {
        ride.addSublayer(shoreBreak)
        let lip = curve(-57, 678, (127, 718, 296, 757, 507, 697),
                        (685, 647, 758, 535, 900, 560), (944, 567, 962, 549, 1010, 538))
        paint(shoreBreak, in: CGRect(x: -46, y: 493, width: 1042, height: 311)) { p in
            p.context.saveGState()
            p.clip(lip, base: 813)
            p.gradient(545, 803, [0xDEFFF0, 0x28DDCA, 0x119CB9, 0x1164A8, 0x142F74, 0x0A133D])
            p.glow(671, 654, radius: 194, tint: 0x42FFDF, opacity: 0.48)
            p.fill(curve(501, 741, (672, 672, 796, 508, 981, 589),
                         (817, 564, 789, 687, 501, 741)), 0x032972, 0.29)
            p.fill(curve(318, 777, (603, 731, 644, 648, 822, 609), (703, 645, 552, 798, 318, 777)),
                   0x02215F, 0.34)
            p.fill(curve(192, 786, (480, 845, 628, 666, 1014, 641), (841, 664, 864, 766, 192, 786)),
                   0x6EEBD8, 0.24)
            for i in 0..<33 {
                let t = CGFloat(i)*6
                let x = 82 + surfNoise(i, 6)*523
                p.stroke(curve(x, 706+t*0.4, (603, 786 + t*0.4, 792, 487 + t, 986, 564+t)),
                         i.isMultiple(of: 4) ? 0x041956 : 0xC4FFFF, 0.19, 0.6 + surfNoise(i, 7)*2.9)
            }
            p.context.restoreGState()
            p.stroke(lip, 0x7EFFF0, 0.69, 13)
            p.stroke(lip, 0xFFFEDF, 0.96, 3.8)
            p.fill(curve(614, 657, (756, 590, 793, 505, 988, 563),
                         (955, 559, 937, 583, 890, 567), (910, 577, 910, 592, 907, 603),
                         (888, 562, 817, 580, 766, 595), (777, 582, 805, 575, 826, 567),
                         (769, 575, 710, 629, 614, 657)), 0xB9FFF0, 0.92)
            p.fill(curve(639, 639, (783, 560, 804, 502, 995, 559), (917, 550, 909, 571, 857, 561),
                         (874, 559, 890, 559, 901, 551), (809, 535, 779, 596, 639, 639)), 0xFFFFF1)
            for i in 0..<177 {
                let x = 682 + surfNoise(i, 12)*270
                let depth = (x - 871)/160
                let y = 548 + 62*depth*depth + surfNoise(i, 15)*20 - 11
                p.disk(x, y, radius: surfNoise(i, 13)*5.7, 0xEFFFF7, 0.79)
            }
        }
        // The painted foam stands above the lip. Follow its upper edge so
        // none of it stays in daylight while the wave below it darkens.
        veil(shoreBreak, along: curve(-57, 678, (127, 718, 296, 757, 507, 697), (547, 686, 583, 672, 614, 655),
                                      (756, 588, 793, 503, 990, 561)), base: 813)
        paint(shoreBreak, in: CGRect(x: 0, y: 466, width: 1000, height: 330), layer: silver) { p in
            for i in 0..<52 {
                let x = 103 + surfNoise(i, 12)*863
                let y = 741 - 120*pow(x/941, 3) + surfNoise(i, 14)*74
                let w = surfNoise(i, 13)*42
                p.stroke(curve(x, y, (x + w*0.3, y, x + w*0.6, y - 5, x + w, y - 7)), 0xAFFFF5, 0.75, 1.4)
            }
        }
    }

    private func cycle(_ layer: CALayer, _ key: String, _ property: String, _ values: [Any]) {
        let clip = CAKeyframeAnimation(keyPath: property)
        clip.values = values
        clip.duration = Self.lap
        clip.repeatCount = .infinity
        sequence.append((layer, key, clip))
    }

    private func drawRun() {
        // Keep the poster composed inside the tube under Reduce Motion.
        // For motion the same pose starts and ends the repeating clip.
        let count = RideFrame.knotCount * 6
        let frames = (0...count).map { RideFrame(CGFloat($0) / CGFloat(count)) }
        let poster = frames[0]
        track = frames.map(\.center)
        let xs = track.map(\.x)
        let left = xs.min() ?? 0, right = xs.max() ?? 0
        let span = max(1, right - left)
        cut = track.indices.map { index in
            let across = 2 * (xs[index] - left) / span - 1
            let angle = 2 * CGFloat.pi * (CGFloat(index % count) / CGFloat(count) + 0.09)
            let lift = 32 * sin(angle) - 48 * across * across + 8 * sin(2 * angle)
            return (across, lift)
        }
        art.addSublayer(heave)
        heave.addSublayer(run)
        run.addSublayer(rider)
        rider.position = poster.center
        cycle(rider, "line", "position", frames.map { NSValue(point: $0.center) })

        func ink(_ parent: CALayer, _ key: KeyPath<RideFrame, CGMutablePath>,
                 _ tint: UInt32, _ opacity: Float = 1, as role: SurfHour.Role? = nil, stroke: CGFloat = 0) {
            let plate = CAShapeLayer()
            plate.path = poster[keyPath: key]
            plate.opacity = opacity
            if let role {
                dye(plate, tint, as: role, stroked: stroke > 0)
            } else {
                plate.fillColor = surfPigment(tint)
            }
            if stroke > 0 {
                plate.lineWidth = stroke
                plate.lineCap = .round
            }
            parent.addSublayer(plate)
            cycle(plate, "shape", "path", frames.map { $0[keyPath: key] })
        }
        let wash = CALayer()
        rider.addSublayer(wash)
        wash.opacity = Float(poster.wet)
        cycle(wash, "wet", "opacity", frames.map { $0.wet })
        ink(wash, \.wake, 0x52FFE5, 0.56, as: .neon)
        ink(wash, \.froth, 0xFFFFF0, 0.87, as: .foam)
        let athlete = CALayer()
        athlete.setAffineTransform(.init(scaleX: poster.depth, y: poster.depth))
        rider.addSublayer(athlete)
        cycle(athlete, "depth", "transform.scale", frames.map { $0.depth })
        let tail = CALayer()
        wash.addSublayer(tail)
        tail.position = poster.tail
        cycle(tail, "contact", "position", frames.map { NSValue(point: $0.tail) })
        ink(tail, \.spray.water, 0x67F6ED, 0.72, as: .neon)
        ink(tail, \.spray.foam, 0xE8FFFE, 0.86, as: .foam)
        ink(tail, \.spray.drops, 0xFFFFF4, as: .foam)
        ink(athlete, \.rail, 0xFF215A, as: .kit)
        ink(athlete, \.deck, 0xFFB41A, as: .kit)
        // Always a silhouette. The hour only recolours the light on her edge.
        ink(athlete, \.body, 0x090D32)
        ink(athlete, \.rim, 0xFFFFAC, 0.96, as: .key, stroke: 1.75)

        for impact in SurfImpact.ride {
            let sample = impact.knot * count / RideFrame.knotCount
            let frame = frames[sample]
            let anchor = CALayer()
            run.insertSublayer(anchor, below: rider)
            let flights = impact.flights()
            let lifetime = (flights.map { $0.delay + $0.duration }.max() ?? 0) + SurfSpray.settle
            sprayOrigins.append((anchor, sample, lifetime))
            // Reuse dry paths between impacts. Modulo time carries the last
            // turn's falling drops continuously into the next lap.
            let dry = SurfSpray(flights: flights, age: 0)
            let jet = (0...count).map { i -> SurfSpray in
                let age = Self.lap * CGFloat((i + count - sample) % count) / CGFloat(count)
                return age >= lifetime ? dry : SurfSpray(flights: flights, age: age)
            }
            func add(_ key: KeyPath<SurfSpray, CGMutablePath>, color: UInt32, alpha: CGFloat,
                     as role: SurfHour.Role) {
                let layer = CAShapeLayer()
                layer.position = CGPoint(x: frame.center.x + frame.tail.x,
                                         y: frame.center.y + max(0, frame.tail.y))
                dye(layer, color, alpha, as: role)
                anchor.addSublayer(layer)
                cycle(layer, "breaking", "path", jet.map { $0[keyPath: key] })
            }
            add(\.water, color: 0x7AFFEA, alpha: 0.68, as: .neon)
            add(\.foam, color: 0xCCFFFB, alpha: 0.89, as: .foam)
            add(\.drops, color: 0xFFFFF4, alpha: 0.97, as: .foam)
        }
    }

    private func paint(_ parent: CALayer, in rect: CGRect, layer: CALayer = CALayer(),
                       draw: (SurfPaint) -> Void) {
        SurfPaint.render(layer, in: rect, draw: draw)
        parent.addSublayer(layer)
    }
}

struct SurfPaint {
    let context: CGContext

    /// Batch the hand-drawn textures into small, transparent planes once.
    /// Only their transforms, colours and opacity change during playback. — GPT-6.3 Astra
    @MainActor
    static func render(_ layer: CALayer, in rect: CGRect, scale: CGFloat = 2, draw: (SurfPaint) -> Void) {
        guard let context = CGContext(data: nil, width: Int(rect.width * scale), height: Int(rect.height * scale),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: -rect.minX, y: -rect.maxY)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        draw(SurfPaint(context: context))
        layer.frame = rect
        layer.contentsScale = scale
        layer.contents = context.makeImage()
    }

    func clip(_ path: CGPath, base: CGFloat) {
        context.addPath(path)
        context.addLine(to: CGPoint(x: path.currentPoint.x, y: base))
        context.addLine(to: CGPoint(x: path.boundingBoxOfPath.minX, y: base))
        context.closePath()
        context.clip()
    }

    func fill(_ path: CGPath, _ color: UInt32, _ opacity: CGFloat = 1, base: CGFloat? = nil) {
        context.setFillColor(surfPigment(color, opacity))
        context.addPath(path)
        if let base {
            context.addLine(to: CGPoint(x: path.currentPoint.x, y: base))
            context.addLine(to: CGPoint(x: path.boundingBoxOfPath.minX, y: base))
        }
        context.fillPath()
    }

    func stroke(_ path: CGPath, _ color: UInt32, _ opacity: CGFloat, _ width: CGFloat) {
        context.setStrokeColor(surfPigment(color, opacity))
        context.setLineWidth(width)
        context.addPath(path)
        context.strokePath()
    }

    func disk(_ x: CGFloat, _ y: CGFloat, radius: CGFloat, _ color: UInt32, _ opacity: CGFloat = 1) {
        context.setFillColor(surfPigment(color, opacity))
        context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius*2, height: radius*2))
    }

    func gradient(_ top: CGFloat, _ bottom: CGFloat, _ colors: [UInt32]) {
        guard let gradient = CGGradient(colorsSpace: nil, colors: colors.map { surfPigment($0) } as CFArray,
                                        locations: nil) else { return }
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom),
                                   options: [.drawsAfterEndLocation])
    }

    func glow(_ x: CGFloat, _ y: CGFloat, radius: CGFloat, tint: UInt32, opacity: CGFloat) {
        let center = CGPoint(x: x, y: y)
        let colors = [surfPigment(tint, opacity), surfPigment(tint, 0)]
        guard let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil) else { return }
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                                   endRadius: radius, options: [])
    }

    /// A glow with a solid middle, so overlapping puffs build up a cloud's body.
    func puff(_ x: CGFloat, _ y: CGFloat, radius: CGFloat, tint: UInt32, opacity: CGFloat) {
        let center = CGPoint(x: x, y: y)
        let colors = [surfPigment(tint, opacity), surfPigment(tint, opacity * 0.86), surfPigment(tint, 0)]
        guard let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray,
                                        locations: [0, 0.46, 1]) else { return }
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                                   endRadius: radius, options: [])
    }

    /// The same glow stretched along the wind.
    func smear(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, tint: UInt32, opacity: CGFloat) {
        context.saveGState()
        context.translateBy(x: x, y: y)
        context.scaleBy(x: width / height, y: 1)
        glow(0, 0, radius: height, tint: tint, opacity: opacity)
        context.restoreGState()
    }
}

typealias SurfCubic = (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)

private func curve(_ x: CGFloat, _ y: CGFloat, _ sections: SurfCubic...) -> CGPath { surfCurve(x, y, sections) }

/// Close an open crest or ridge line down to a flat base, as `clip` and `fill` do.
func surfFace(_ edge: CGPath, base: CGFloat) -> CGPath {
    let face = CGMutablePath()
    face.addPath(edge)
    face.addLine(to: CGPoint(x: edge.currentPoint.x, y: base))
    face.addLine(to: CGPoint(x: edge.boundingBoxOfPath.minX, y: base))
    face.closeSubpath()
    return face
}

func surfCurve(_ x: CGFloat, _ y: CGFloat, _ sections: [SurfCubic]) -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: x, y: y))
    for (ax, ay, bx, by, cx, cy) in sections {
        path.addCurve(to: CGPoint(x: cx, y: cy), control1: CGPoint(x: ax, y: ay), control2: CGPoint(x: bx, y: by))
    }
    return path
}

/// Stable per-brush samples keep foam and sky detail identical on every visit. — GPT-6.3 Astra
func surfNoise(_ index: Int, _ channel: Int) -> CGFloat {
    let sample = sin(Double(index * 31 + channel * 137) * 12.9898) * 43758.5453
    return CGFloat(sample - floor(sample))
}

/// Positions are board contact points in the illustrated 950 × 768 wave.
/// The upper right loop leaves the lip, the lower left hooks back inside
/// the barrel. A cyclic spline joins the velocities across the cut. — GPT-6.3 Astra
private struct RideFrame {
    private static let line: [CGPoint] = [
        .init(x: 150, y: 614), .init(x: 228, y: 653), .init(x: 354, y: 696),
        .init(x: 488, y: 687), .init(x: 597, y: 651), .init(x: 694, y: 604),
        .init(x: 771, y: 557), .init(x: 823, y: 510), .init(x: 844, y: 494),
        .init(x: 825, y: 514), .init(x: 765, y: 578), .init(x: 675, y: 625),
        .init(x: 556, y: 654), .init(x: 422, y: 670), .init(x: 304, y: 660),
        .init(x: 206, y: 631), .init(x: 138, y: 590), .init(x: 113, y: 549),
        .init(x: 120, y: 552)
    ]

    static var knotCount: Int { line.count }

    static func position(_ phase: CGFloat) -> CGPoint {
        let count = line.count
        let t = (phase - floor(phase)) * CGFloat(count)
        let i = Int(t)
        let u = t - CGFloat(i)
        func axis(_ key: KeyPath<CGPoint, CGFloat>) -> CGFloat {
            let a = line[(i+count-1) % count][keyPath: key]
            let b = line[i % count][keyPath: key]
            let c = line[(i+1) % count][keyPath: key]
            let d = line[(i+2) % count][keyPath: key]
            let leading = (c-a) * 0.5
            let trailing = (d-b) * 0.5
            let delta = c-b
            return b + u * (leading + u * (3*delta - 2*leading - trailing + u * (leading + trailing - 2*delta)))
        }
        return CGPoint(x: axis(\.x), y: axis(\.y))
    }

    let center: CGPoint
    let depth: CGFloat
    let rail = CGMutablePath()
    let deck = CGMutablePath()
    let body = CGMutablePath()
    let rim = CGMutablePath()
    let wake = CGMutablePath()
    let froth = CGMutablePath()
    let wet: CGFloat
    let tail: CGPoint
    let spray: SurfSpray

    init(_ phase: CGFloat) {
        let t = (phase - floor(phase)) * CGFloat(Self.line.count)
        let contact = Self.position(phase)
        center = contact
        let scale = 0.84 + 0.31 * (contact.y - 470) / 220
        depth = scale
        func step(_ x: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
            let f = min(1, max(0, (x - a)/(b - a)))
            return f*f*(3-2*f)
        }
        func bump(_ offset: CGFloat, _ width: CGFloat) -> CGFloat {
            exp(-offset*offset / (width*width))
        }
        let air = bump(t-7.93, 1.13)
        let hook = bump(t-17.42, 1.00)
        let landing = bump(t-10.08, 0.86)
        let yaw = CGFloat.pi * (step(t, 6.8, 9.03) + step(t, 16.16, 18.65))
        let face = cos(yaw)
        let turn = sin(yaw)
        let before = Self.position(phase-0.005)
        let after = Self.position(phase+0.005)
        // At the apex both velocity components approach zero. Carry the
        // deck through the turn instead of pitching up on a tiny delta.
        let dx = after.x - before.x
        let slope = atan2(after.y-before.y, hypot(dx, 5.5))
        let trim = slope * face * 0.74 - 0.1*face - 0.52*air + 0.43*hook
        wet = 1 - step(t, 6, 6.49) + step(t, 9.86, 10.2)
        let load = 0.76 + 1.6 * landing + 0.95 * hook + 0.6 * bump(t-2, 1.1) + 0.95 * bump(t-6, 0.65)
        spray = SurfSpray.rail(phase: phase, direction: face, slope: 0.18 * sin(trim), load: load)
        let compress = 0.64*landing + 0.66*hook + 0.44*air + 0.33*bump(t-2.2, 1.12)
        let lean = -13*air + 20*hook - 6*landing
        let c = cos(trim), s = sin(trim)

        // Yaw projects the board end-on for a moment at each change of
        // direction. The rider turns her head first and flexes into impact.
        func deckPoint(_ x: CGFloat, _ z: CGFloat, _ height: CGFloat) -> CGPoint {
            let a = x*face - z*turn
            let b = (x*turn + z*face) * 0.34 + height
            return CGPoint(x: a*c - b*s, y: a*s + b*c)
        }
        func point(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat = 0) -> CGPoint {
            let vertical = y * (1 - compress*0.35)
            let bank = trim * max(0.1, 1 + y / 95)
            let side = x*face - turn*z
            let fall = vertical + (x*turn + z*face) * 0.3
            return CGPoint(x: side*cos(bank) - fall*sin(bank) - lean*y/65,
                           y: side*sin(bank) + fall*cos(bank))
        }
        func board(_ shape: CGMutablePath, _ lift: CGFloat) {
            shape.move(to: deckPoint(-66, 0, lift-4))
            shape.addCurve(to: deckPoint(87, 0, lift-15), control1: deckPoint(-54, -29, lift),
                           control2: deckPoint(54, -26, lift+4))
            shape.addCurve(to: deckPoint(-66, 0, lift-4), control1: deckPoint(56, 24, lift+9),
                           control2: deckPoint(-45, 23, lift))
            shape.closeSubpath()
        }
        let contactPoint = deckPoint(-39, 0, 4)
        tail = CGPoint(x: contactPoint.x * scale, y: contactPoint.y * scale)
        board(rail, 3)
        board(deck, -2)
        // Rounded tapered strokes keep the silhouette continuous as joints
        // rotate. The two feet retain the same board-space anchors.
        func link(_ p: CGPoint, _ q: CGPoint, _ r: CGFloat, _ w: CGFloat) {
            let length = max(0.01, hypot(q.x-p.x,q.y-p.y))
            let dx = (q.x-p.x)/length, dy = (q.y-p.y)/length
            func offset(_ origin: CGPoint, _ along: CGFloat, _ normal: CGFloat) -> CGPoint {
                CGPoint(x: origin.x + dx*along - dy*normal, y: origin.y + dy*along + dx*normal)
            }
            body.move(to: offset(p, 0, r))
            body.addLine(to: offset(q, 0, w))
            body.addCurve(to: offset(q, 0, -w), control1: offset(q, 1.34*w, w), control2: offset(q, 1.34*w, -w))
            body.addLine(to: offset(p, 0, -r))
            body.addCurve(to: offset(p, 0, r), control1: offset(p, -1.34*r, -r), control2: offset(p, -1.34*r, r))
            body.closeSubpath()
        }
        let hip = point(-7-6*compress, -44)
        let rear = point(-14+17*compress, -26, 12)
        let knee = point(31+6*compress, -31, -12)
        let shoulder = point(9+8*compress, -77, turn*12)
        let head = point(20+8*compress, -90, 13*abs(turn))
        let back = deckPoint(-34, 4, -5)
        let front = deckPoint(32, -3, -6)
        link(hip, rear, 10.2, 5.9)
        link(rear, back, 6.1, 3.4)
        link(back, deckPoint(-24, 6, -4), 4.1, 2.7)
        link(hip, knee, 10, 6.5)
        link(knee, front, 6.2, 3.6)
        link(front, deckPoint(43, -2, -5), 4, 2.5)
        link(hip, point(-1, -58), 10.8, 9)
        link(point(-1,-58), shoulder, 9, 11.3)
        link(shoulder, head, 6.1, 5)
        link(head, CGPoint(x: head.x + face * 3, y: head.y + 2), 10.6, 9.1)
        link(head, CGPoint(x: head.x + face * 10.8, y: head.y + 3.1), 5, 1.5)
        let elbow = point(-19, -74-17*air + 9*hook, 16)
        let wrist = point(-47, -81 - 21*air + 29*hook + 9*sin(2 * .pi * phase), 24)
        link(shoulder, elbow, 6.5, 4.3)
        link(elbow, wrist, 4.5, 2.9)
        link(wrist, point(-55, -85 - 20*air + 34*hook, 27), 3.1, 1.4)
        let reach = point(34, -65 + 19*landing - 11*hook, -21)
        let hand = point(58-14*landing, -55+26*landing-25*hook, -35)
        link(shoulder, reach, 6, 4.2)
        link(reach, hand, 4.5, 2.7)
        link(hand, point(65-15*landing, -48+26*landing-33*hook, -37), 2.8, 1.5)
        let hair = point(-2, -105+4*sin(phase*6 * .pi), 11)
        let tip = point(-28, -99+6*sin(phase*10 * .pi), 14)
        body.move(to: CGPoint(x: head.x, y: head.y-9))
        body.addQuadCurve(to: tip, control: CGPoint(x: hair.x, y: hair.y-12))
        body.addCurve(to: head, control1: CGPoint(x: tip.x+10*face, y: tip.y+13), control2: hair)
        body.closeSubpath()
        rim.move(to: CGPoint(x: head.x-6, y: head.y-8))
        rim.addQuadCurve(to: CGPoint(x: head.x+10, y: head.y-2), control: CGPoint(x: head.x+5, y: head.y-14))
        rim.move(to: point(1, -47))
        rim.addQuadCurve(to: point(17+6*compress, -70), control: point(14, -61))
        rim.move(to: point(8, -42))
        rim.addLine(to: point(27,-34,-10))
        rim.move(to: deckPoint(-57, 0, -5))
        rim.addQuadCurve(to: deckPoint(82, 0, -15), control: deckPoint(30,0,7))

        // Water only traces wet rail. Grow a fresh wake from the landing
        // instead of drawing a streak back through the air. — GPT-6.3 Astra
        func trail(_ d: CGFloat) -> CGPoint {
            let wetTime = t >= 9 ? max(0, t - 10) / CGFloat(Self.knotCount) : d
            let v = Self.position(phase - min(d, wetTime))
            return CGPoint(x: v.x-contact.x, y: v.y-contact.y)
        }
        wake.move(to: trail(0))
        froth.move(to: trail(0))
        for i in 1...22 {
            let u = CGFloat(i) / 22
            let p = trail(u*0.078)
            let crest = sin(u * .pi) * (8 + 4*cos(13*u + phase*24 * .pi))
            wake.addLine(to: CGPoint(x: p.x, y: p.y-crest))
            froth.addLine(to: CGPoint(x: p.x, y: p.y-crest*0.51))
        }
        for i in (0..<22).reversed() {
            let u = CGFloat(i) / 22
            let p = trail(u*0.078)
            wake.addLine(to: CGPoint(x: p.x, y: p.y+5*sin(u * .pi)))
            froth.addLine(to: CGPoint(x: p.x, y: p.y-2*sin(u * .pi)))
        }
        wake.closeSubpath()
        froth.closeSubpath()
    }
}
