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
    private var night = false
    private let sky = CAGradientLayer()
    private let starlight = CALayer()
    private let silver = CALayer()
    private let reflection = CALayer()
    private let swell = CALayer()
    private let ride = CALayer()
    private let lace = CALayer()
    private let shoreBreak = CALayer()
    private let gulls = CALayer()


    private static let lap = 4.65
    // Ethan's mouse marks the centre of a carve, never a fixed frame.
    // The compositor keeps running the entire cutback, pose and spray cycle
    // when the pointer comes to rest. — GPT-6.3 Astra
    private let heave = CALayer()
    private let run = CALayer()
    private var epoch: CFTimeInterval = 0
    private var track: [CGPoint] = []
    private var cut: [(across: CGFloat, lift: CGFloat)] = []
    private var sprayOrigins: [(CALayer, Int)] = []
    private var aim = Spring()
    private var influence = Spring()

    private struct Spring {
        var value: CGFloat = 0
        var velocity: CGFloat = 0
        var target: CGFloat = 0

        // Exact critically damped response. Retargeting preserves momentum,
        // including when crossing controls or turning back before settling.
        mutating func step(_ elapsed: CFTimeInterval) -> Bool {
            let dt = CGFloat(elapsed)
            let rate: CGFloat = 18
            let delta = value - target
            let slope = velocity + rate * delta
            let decay = exp(-rate * dt)
            value = target + (delta + slope * dt) * decay
            velocity = (velocity - rate * slope * dt) * decay
            if abs(value - target) < 0.0003 && abs(velocity) < 0.005 {
                value = target
                velocity = 0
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
        root.addSublayer(camera)
        camera.position = CGPoint(x: 475, y: 580)
        camera.addSublayer(art)
        art.position = CGPoint(x: -475, y: -580)
        sky.colors = skyColors
        drawSunset()
        drawSets()
        layout(extraSky: 0)
    }

    func layout(extraSky: CGFloat) {
        sky.frame = CGRect(x: 0, y: -extraSky, width: 950, height: 580 + extraSky)
        starlight.frame.origin.y = -extraSky
    }

    func setDark(_ dark: Bool) {
        guard dark != night else { return }
        night = dark
        sky.colors = skyColors
        sky.removeAnimation(forKey: "sunset")
        if isAnimating { shiftLight() }
    }

    private func shiftLight() {
        let afterglow: [UInt32] = night
            ? [0x121937, 0x2B2754, 0x46315F, 0xBD4886, 0xFF7569, 0xFFBF6D]
            : [0xC5EFFB, 0xE1EAFF, 0xF9D3E8, 0xFFA796, 0xFF995D, 0xFFDB89]
        animate(sky, key: "sunset", path: "colors",
                values: [skyColors, afterglow.map { surfPigment($0) }, skyColors], duration: 17)
    }

    func start() {
        guard !isAnimating else { return }
        shiftLight()
        // Scale around the waterline, not the top of the window. The
        // silhouette always extends past both edges of the viewport.
        let intervals: [(CGFloat, CGFloat, CGFloat)] = [
            (0, 1, 1), (35, 1.06, 1.09), (18, 1.05, 1.04), (-31, 1.08, 0.95),
            (-16, 1.04, 1.01), (47, 1.10, 1.14), (22, 1.06, 1.07),
            (-23, 1.03, 1.01), (0, 1, 1)
        ]
        let tide = intervals.map { x, width, height in
            let t = CGAffineTransform(translationX: x + 475 * (1 - width), y: 720 * (1 - height))
            return NSValue(caTransform3D: CATransform3DMakeAffineTransform(t.scaledBy(x: width, y: height)))
        }
        animate(ride, key: "sets", path: "transform", values: tide, duration: 12.8)
        let lift = intervals.map { _, _, height in
            let t = CGAffineTransform(translationX: 0, y: 720 * (1 - height))
            return NSValue(caTransform3D: CATransform3DMakeAffineTransform(t.scaledBy(x: 1, y: height)))
        }
        animate(heave, key: "heave", path: "transform", values: lift, duration: 12.8)
        animate(swell, key: "tide", path: "position",
                values: positions([(0, 0), (-9, -8), (-14, 1), (1, 7), (9, -3), (0, 0)]), duration: 4.3)
        animate(shoreBreak, key: "wash", path: "position",
                values: positions([(0, 0), (-20, -7), (2, -3), (17, 6), (0, 0)]), duration: 3.6)
        animate(lace, key: "plume", path: "transform.translation.x",
                values: [0, 6, -3, -8, 0], duration: 2.1)
        animate(reflection, key: "glint", path: "opacity", values: [1, 0.41, 0.96, 0.53, 1], duration: 4.3)
        animate(silver, key: "phosphor", path: "opacity", values: [1, 0.36, 0.83, 0.54, 1], duration: 7.1)
        animate(gulls, key: "soar", path: "position",
                values: positions([(0, 0), (36, -13), (54, 2), (-13, 10), (-32, 5), (0, 0)]), duration: 27)
        epoch = CACurrentMediaTime()
        for (layer, key, clip) in sequence {
            clip.beginTime = layer.convertTime(epoch, from: nil)
            layer.add(clip, forKey: key)
        }
    }

    func steer(to fraction: CGFloat) {
        guard isAnimating, fraction.isFinite else { return }
        aim.target = min(1, max(0, fraction))
        if influence.value == 0 { aim.value = aim.target }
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
        for (anchor, index) in sprayOrigins {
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
        let push = CATransform3DMakeTranslation((475 - x) * 0.105, 0, 0)
        let zoom = CATransform3DScale(push, 1.13, 1.13, 1)
        let swing = CATransform3DRotate(zoom, x > 475 ? 0.035 : -0.035, 0, 0, 1)
        let clip = CAKeyframeAnimation(keyPath: "transform")
        clip.keyTimes = [0, 0.31, 1]
        clip.values = [start, swing, CATransform3DIdentity].map { NSValue(caTransform3D: $0) }
        clip.timingFunctions = [.init(name: .easeOut), .init(name: .easeInEaseOut)]
        clip.duration = 0.76
        camera.add(clip, forKey: "cut")
    }

    func stop() {
        guard isAnimating || isCarving else { return }
        aim = Spring()
        influence = Spring()
        run.speed = 1
        run.timeOffset = 0
        run.beginTime = 0
        for (anchor, _) in sprayOrigins { anchor.position = .zero }
        for layer in [camera, sky, ride, heave, swell, reflection, silver, shoreBreak, lace, gulls] {
            layer.removeAllAnimations()
        }
        for (layer, key, _) in sequence { layer.removeAnimation(forKey: key) }
    }

    private func animate(_ target: CALayer, key: String, path: String, values: [Any],
                         duration: CFTimeInterval, repeats: Bool = true) {
        let animation = CAKeyframeAnimation(keyPath: path)
        animation.values = values
        animation.duration = duration
        animation.repeatCount = repeats ? .infinity : 0
        if path == "position" {
            animation.calculationMode = .cubic
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        } else {
            animation.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut),
                                              count: values.count - 1)
        }
        target.add(animation, forKey: key)
    }

    private func positions(_ points: [(CGFloat, CGFloat)]) -> [NSValue] {
        points.map { NSValue(point: NSPoint(x: $0.0, y: $0.1)) }
    }

    private var skyColors: [CGColor] {
        let stops: [UInt32] = night
            ? [0x040E29, 0x112F5F, 0x502278, 0xCB3378, 0xFF7041, 0xFFEF82]
            : [0xB0E8F5, 0xD9F6FB, 0xFFE6E6, 0xFFB6BC, 0xFF825F, 0xFFFFAD]
        return stops.map { surfPigment($0) }
    }

    private func drawSunset() {
        sky.locations = [0, 0.37, 0.70, 0.82, 0.92, 1]
        art.addSublayer(sky)
        paint(art, in: CGRect(x: 0, y: 0, width: 950, height: 480), layer: starlight) { p in
            p.glow(742, 88, radius: 390, tint: 0xED65B8, opacity: 0.19)
            p.glow(70, 104, radius: 295, tint: 0x4DFFF1, opacity: 0.13)
            for i in 1...96 {
                let x = noise(i, 1) * 950
                let y = noise(i, 2) * 382
                p.disk(x, y, radius: 0.3 + noise(i, 3) * 0.9, 0xE9FCFF, 0.36)
            }
        }
        paint(art, in: CGRect(x: 0, y: 355, width: 950, height: 320)) { p in
            // Sun mirrored in the gap between the headlands, behind the lip.
            p.glow(447, 560, radius: 204, tint: 0xFF934E, opacity: 0.78)
            p.glow(447, 560, radius: 121, tint: 0xFFE694, opacity: 0.72)
            p.disk(447, 560, radius: 82, 0xFFEFA8, 0.15)
            p.disk(447, 560, radius: 67, 0xFFEB91, 0.34)
            p.disk(447, 560, radius: 59, 0xFFFFCA)

            for i in 0..<26 {
                let x = noise(i, 4) * 1040 - 120
                let y = 453 + noise(i, 5) * 109
                let w = 29 + noise(i, 6) * 174
                let h = 2 + noise(i, 7) * 9
                p.fill(curve(x, y, (x + w * 0.27, y - h, x + w * 0.32, y + h, x + w, y - h),
                             (x + w * 0.67, y, x + w * 0.5, y + h * 0.25, x, y)),
                       0xFFF6C8, 0.12 + noise(i, 23) * 0.3)
            }
            p.fill(curve(540, 576, (590, 572, 574, 549, 647, 548), (691, 547, 696, 514, 760, 517),
                         (814, 516, 790, 499, 891, 481), (905, 478, 936, 464, 980, 452)),
                   0x902F64, 0.45, base: 585)
            p.fill(curve(681, 580, (771, 578, 770, 538, 830, 536), (858, 535, 911, 468, 970, 485)),
                   0x412962, 0.73, base: 590)
            p.gradient(578, 675, [0xFFC376, 0xFA8774, 0xA8579A, 0x324C84, 0x095783])
            for i in 0..<190 {
                let y = 578 + noise(i, 9) * 84
                let x = noise(i, 8) * 950
                let w = 5 + noise(i, 10) * 66
                p.stroke(curve(x, y, (x + w * 0.25, y + 2, x + w * 0.5, y - 2, x + w, y)),
                         i.isMultiple(of: 3) ? 0xFFE69D : 0x3A356D, 0.32, 0.5 + noise(i, 11) * 2)
            }
        }
        paint(art, in: CGRect(x: 321, y: 578, width: 255, height: 81), layer: reflection) { p in
            for i in 0..<61 {
                let depth = noise(i, 12)
                let y = 579 + depth * 73
                let x = 447 + (noise(i, 13) - 0.5) * (65 + depth * 100)
                let w = 5 + noise(i, 11) * 35
                p.stroke(curve(x - w, y, (x, y - 1.5, x, y + 2.5, x + w, y)), 0xFFFDC3, 0.95, 1 + depth * 2)
            }
        }
        art.addSublayer(gulls)
        paint(gulls, in: CGRect(x: 494, y: 456, width: 196, height: 81)) { p in
            for (x, y, w): (CGFloat, CGFloat, CGFloat) in [(520, 512, 12), (567, 491, 17), (577, 520, 8),
                                                        (596, 507, 5), (620, 484, 10), (661, 469, 6)] {
                p.fill(curve(x-w, y-w*0.35, (x-w*0.55, y-w*0.4, x-w*0.15, y-w*0.33, x, y),
                             (x+w*0.19, y-w*0.46, x+w*0.5, y-w*0.42, x+w, y-w*0.55),
                             (x+w*0.47, y-w*0.34, x+w*0.28, y-w*0.32, x, y+w*0.23),
                             (x-w*0.22, y-w*0.09, x-w*0.45, y-w*0.26, x-w, y-w*0.35)), 0x2A1A4B, 0.86)
            }
        }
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
            func band(_ paths: [CGPath], ink: CGColor, stroke: CGFloat = 0) {
                let shape = CAShapeLayer()
                shape.path = paths.first
                shape.fillColor = stroke > 0 ? nil : ink
                shape.strokeColor = stroke > 0 ? ink : nil
                shape.lineWidth = stroke
                shape.lineCap = .round
                layer.addSublayer(shape)
                let animation = CAKeyframeAnimation(keyPath: "path")
                animation.values = paths
                animation.duration = period
                animation.repeatCount = .infinity
                sequence.append((shape, "rollingWave", animation))
            }
            band(faces, ink: surfPigment(color, 0.57))
            band(tips, ink: surfPigment(0x8AFFEC, 0.45), stroke: height * 0.33)
            band(tips, ink: surfPigment(0xFDFFEF, 0.84), stroke: 1.5)
            band(trails, ink: surfPigment(0xB0FFEC, 0.62), stroke: 1.2)
        }
        train(art, baseline: 613, height: 16, period: 13.7, spacing: 286, color: 0x1758A0)
        art.addSublayer(ride)
        drawWave()
        drawShoreBreak()
        train(ride, baseline: 767, height: 23, period: 9.1, spacing: 382, color: 0x081B67)
        drawRun()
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
                let bevel = 12 * noise(i, 29)
                let blue: UInt32 = i.isMultiple(of: 3) ? 0x043875 : 0xAFFFF4
                p.stroke(curve(-55, 516 + 168*t, (25 + t*37, 467 + 46*t, 148, 325 + 116*t, 262, 453 + 12*t)),
                         blue, 0.14, 1 + bevel * 0.2)
                // Each streak rounds the barrel and runs on into the opposing swell.
                // Its two halves share a tangent, so the eye can follow it through the trough. — GPT-6.3 Astra
                let joinY = 648 + t * 113
                let reach = 698 + 318 * noise(i, 7)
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
                p.stroke(curve(-42, 578 + d, (42, 546 + d, 32, 663 + d, 270 + noise(i, 7)*142, 685 + d)),
                         0x63ECFF, 0.20, 0.6 + noise(i, 22)*1.7)
            }
            p.context.restoreGState()
            p.stroke(rim, 0x73FFEF, 0.62, 9)
            p.stroke(rim, 0xF4FFEC, 0.99, 2.6)

            // Three distinct overlapping fingers of broken water curl over the surfer.
            p.fill(curve(-26, 512, (34, 409, 166, 358, 251, 431),
                         (312, 473, 296, 532, 253, 551), (275, 524, 276, 498, 255, 477),
                         (273, 522, 249, 529, 238, 534), (254, 504, 235, 475, 207, 464),
                         (222, 477, 223, 492, 216, 502), (193, 422, 88, 478, 48, 515),
                         (62, 486, 71, 479, 98, 455), (53, 468, 24, 488, -26, 512)),
                   0xB2FFF3, 0.98)
            p.fill(curve(-12, 494, (69, 391, 177, 374, 253, 439), (286, 466, 297, 496, 274, 533),
                         (282, 480, 224, 426, 173, 425), (116, 424, 89, 434, 58, 456),
                         (84, 432, 95, 428, 108, 422), (68, 433, 24, 464, -12, 494)), 0xFFFDEB)
            p.fill(curve(120, 425, (200, 399, 275, 459, 262, 515), (248, 476, 231, 447, 177, 441),
                         (217, 452, 236, 473, 237, 494), (206, 444, 148, 431, 92, 449)), 0xF7FFF7)
        }

        paint(swell, in: CGRect(x: -26, y: 333, width: 410, height: 300), layer: lace) { p in
            for i in 0...158 {
                let t = noise(i, 1)
                let a = -2.4 + t*2.62
                let distance = noise(i, 4)
                let x = 157 + (124 + distance * 15) * cos(a)
                let y = 514 + (105 + distance * 17) * sin(a)
                let r = 0.5 + noise(i, 2) * 7
                p.disk(x, y, radius: r, i.isMultiple(of: 3) ? 0xAEFDEA : 0xFFFFF0, 0.92)
                let throwDistance = 6 + noise(i, 6) * (x < 207 ? 46 : 30)
                let dx = throwDistance * cos(a)
                let dy = throwDistance * sin(a)
                p.disk(x + dx, y + dy, radius: r * 0.40, 0xFFFFED, 0.89)
                if i.isMultiple(of: 9) {
                    p.stroke(curve(x, y, (x + dx*0.5, y + dy*0.56, x + dx, y + dy - 12, x + dx*1.14, y + dy)),
                             0xFFFFEC, 0.82, 1.3)
                }
            }
            for i in 0...93 {
                let a = CGFloat(i) * 0.033
                let x = 212 - 99 * sin(a)
                let y = 555 - 86 * cos(a)
                p.disk(x + noise(i, 9)*23 - 11, y + noise(i, 2)*19 - 9, radius: noise(i, 3)*3.6, 0xD6FFF5, 0.84)
            }
        }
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
                let x = 82 + noise(i, 6)*523
                p.stroke(curve(x, 706+t*0.4, (603, 786 + t*0.4, 792, 487 + t, 986, 564+t)),
                         i.isMultiple(of: 4) ? 0x041956 : 0xC4FFFF, 0.19, 0.6 + noise(i, 7)*2.9)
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
                let x = 682 + noise(i, 12)*270
                let depth = (x - 871)/160
                let y = 548 + 62*depth*depth + noise(i, 15)*20 - 11
                p.disk(x, y, radius: noise(i, 13)*5.7, 0xEFFFF7, 0.79)
            }
        }
        paint(shoreBreak, in: CGRect(x: 0, y: 466, width: 1000, height: 330), layer: silver) { p in
            for i in 0..<176 {
                let x = 692 + noise(i, 4)*294
                let d = (x - 864)/165
                let y = 550 + 63*d*d - pow(noise(i, 6), 3)*73
                p.disk(x, y, radius: 0.3 + 2.9*noise(i, 5), 0xFFFCE9, 0.92)
            }
            for i in 0..<52 {
                let x = 103 + noise(i, 12)*863
                let y = 741 - 120*pow(x/941, 3) + noise(i, 14)*74
                let w = noise(i, 13)*42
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
                 _ tint: UInt32, _ opacity: Float = 1, stroke: CGFloat = 0) {
            let plate = CAShapeLayer()
            plate.path = poster[keyPath: key]
            plate.opacity = opacity
            plate.fillColor = stroke == 0 ? surfPigment(tint) : nil
            if stroke > 0 {
                plate.strokeColor = surfPigment(tint)
                plate.lineWidth = stroke
                plate.lineCap = .round
            }
            parent.addSublayer(plate)
            cycle(plate, "shape", "path", frames.map { $0[keyPath: key] })
        }
        ink(rider, \.wake, 0x52FFE5, 0.93)
        ink(rider, \.froth, 0xFFFFF0)
        let athlete = CALayer()
        athlete.setAffineTransform(.init(scaleX: poster.depth, y: poster.depth))
        rider.addSublayer(athlete)
        cycle(athlete, "depth", "transform.scale", frames.map { $0.depth })
        let mist = CALayer()
        rider.insertSublayer(mist, below: athlete)
        mist.setAffineTransform(.init(rotationAngle: poster.wakeAngle))
        paint(mist, in: CGRect(x: -170, y: -78, width: 194, height: 97)) { p in
            for i in 0..<87 {
                let x = -20 - 139*noise(i, 5)
                let y = -pow(noise(i, 11), 2) * min(62, -x*0.54)
                p.disk(x, y, radius: 0.6 + 2.8*noise(i, 4), 0xF5FFF0)
                if i.isMultiple(of: 4) {
                    p.fill(curve(7, 1, (-28, 1, 0.7*x, y+12, x, y),
                                 (x*0.73, y+21, -43, 9, 7, 1)), 0xEDFFFF, 0.88)
                }
            }
        }
        cycle(mist, "spray", "opacity", frames.map { $0.mist })
        cycle(mist, "bank", "transform.rotation.z", frames.map { $0.wakeAngle })
        cycle(mist, "tail", "transform.scale.x", frames.map { $0.direction })
        ink(athlete, \.rail, 0xFF215A)
        ink(athlete, \.deck, 0xFFB41A)
        ink(athlete, \.body, 0x090D32)
        ink(athlete, \.rim, 0xFFFFAC, 0.96, stroke: 1.75)

        // Spray expands from the lip, peaks after the board leaves, and
        // falls under gravity. The landing blows a second fan of whitewater.
        for (i, event) in [(2, -1), (6, -1), (10, 1), (17, -1)].enumerated() {
            let impact = event.0
            let sample = impact * count / RideFrame.knotCount
            let point = track[sample]
            let origin = CALayer()
            run.insertSublayer(origin, below: rider)
            sprayOrigins.append((origin, sample))
            let dir = CGFloat(event.1)
            for plane in 0..<3 {
                let fan = CALayer()
                let anchor = CGPoint(x: point.x, y: point.y + 5)
                fan.position = anchor
                fan.opacity = 0
                origin.addSublayer(fan)
                let reach: CGFloat = impact == 2 ? 0.56 : 1
                let seed = 104*i + 67*plane
                paint(fan, in: CGRect(x: -244, y: -193, width: 488, height: 222)) { p in
                    for j in 0..<69 {
                        let n = j+seed
                        let length = 40 + 181*noise(n, 29)
                        let x = length * dir * reach
                        let y = -sqrt(length) * (2 + 10*noise(n, 5)) * reach
                        let tint: UInt32 = j.isMultiple(of: 3) ? 0xABFFEC : 0xFFFFF4
                        if plane == 0 && j.isMultiple(of: 2) {
                            p.fill(curve(0, 0, (x*0.42, y*0.24, x*0.61, y*0.86, x, y),
                                         (x*0.66, y*0.8, x*0.5, y*0.04, 0, 0)), tint, 0.91)
                        }
                        p.disk(x, y, radius: 1 + 3.4*noise(n, 12), tint, 0.96)
                        p.disk(x*0.92, y-7, radius: 1.1, 0xFFF6D7)
                    }
                }
                let delay = CGFloat(plane)*0.018
                let first = CGFloat(impact) / CGFloat(RideFrame.knotCount) - 0.012 + delay
                func age(_ j: Int) -> CGFloat {
                    let elapsed = CGFloat(j)/CGFloat(count) - first
                    return (elapsed-floor(elapsed)) / (0.13 + delay)
                }
                let ages = (0...count).map(age)
                cycle(fan, "bloom", "transform.scale", ages.map { u in
                    0.04 + (1 - pow(1 - min(1, u), 2)) * (0.78 + 0.16*CGFloat(plane))
                })
                cycle(fan, "fade", "opacity", ages.map { u in
                    u < 1 ? min(1, u*7) * (1-u*u) : 0
                })
                cycle(fan, "fall", "position", ages.map { raw in
                    let u = min(1, raw)
                    return NSValue(point: CGPoint(x: anchor.x + dir*u*58,
                                                  y: anchor.y + (175*u*u-48*u)*reach))
                })
            }
        }
    }

    /// Batch the hand-drawn textures into small, transparent 2× planes once.
    /// Only their transforms, colours and opacity change during playback. — GPT-6.3 Astra
    private func paint(_ parent: CALayer, in rect: CGRect, layer: CALayer = CALayer(),
                       draw: (SurfPaint) -> Void) {
        let scale: CGFloat = 2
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
        parent.addSublayer(layer)
    }
}

private struct SurfPaint {
    let context: CGContext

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
}

private typealias Cubic = (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)

private func curve(_ x: CGFloat, _ y: CGFloat, _ sections: Cubic...) -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: x, y: y))
    for (ax, ay, bx, by, cx, cy) in sections {
        path.addCurve(to: CGPoint(x: cx, y: cy), control1: CGPoint(x: ax, y: ay), control2: CGPoint(x: bx, y: by))
    }
    return path
}

/// Stable per-brush samples keep foam and sky detail identical on every visit. — GPT-6.3 Astra
private func noise(_ index: Int, _ channel: Int) -> CGFloat {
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
        .init(x: 771, y: 557), .init(x: 823, y: 493), .init(x: 844, y: 464),
        .init(x: 825, y: 487), .init(x: 765, y: 578), .init(x: 675, y: 625),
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
    let mist: CGFloat
    let wakeAngle: CGFloat
    let direction: CGFloat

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
        direction = face
        let before = Self.position(phase-0.005)
        let after = Self.position(phase+0.005)
        let slope = atan2(after.y-before.y, max(1, abs(after.x-before.x)))
        let trim = slope * face * 0.74 - 0.1*face - 0.52*air + 0.43*hook
        wakeAngle = trim
        mist = 1 - step(t, 6, 6.65) + step(t, 9.4, 10.0)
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

        // The wake remembers where the board actually touched water.
        // During an aerial it stays on the wave instead of following the rider.
        func trail(_ d: CGFloat) -> CGPoint {
            let v = Self.position(phase - d)
            let horizon = 551 - 18*step(v.x, 650, 800)
            return CGPoint(x: v.x-contact.x, y: max(horizon, v.y)-contact.y)
        }
        wake.move(to: trail(0))
        froth.move(to: trail(0))
        for i in 1...22 {
            let u = CGFloat(i) / 22
            let p = trail(u*0.105)
            let crest = sin(u * .pi) * (8 + 4*cos(13*u + phase*24 * .pi))
            wake.addLine(to: CGPoint(x: p.x, y: p.y-crest))
            froth.addLine(to: CGPoint(x: p.x, y: p.y-crest*0.51))
        }
        for i in (0..<22).reversed() {
            let u = CGFloat(i) / 22
            let p = trail(u*0.105)
            wake.addLine(to: CGPoint(x: p.x, y: p.y+5*sin(u * .pi)))
            froth.addLine(to: CGPoint(x: p.x, y: p.y-2*sin(u * .pi)))
        }
        wake.closeSubpath()
        froth.closeSubpath()
    }
}
