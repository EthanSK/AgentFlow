import AppKit
import QuartzCore
import SwiftUI

/// Ethan’s “wave surfing, as you’re clicking around” follows the actual destination,
/// including keyboard and programmatic navigation. It owns no input. — GPT-6.3 Astra
struct SurfScene: NSViewRepresentable {
    enum Location: Equatable {
        case workspace(ViewType)
        case onboarding(OnboardingStage)
    }

    private let location: Location

    init(selection: ViewType) {
        location = .workspace(selection)
    }

    init(onboarding: OnboardingStage) {
        location = .onboarding(onboarding)
    }

    @Environment(\.colorScheme) private var appearance
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> SurfSceneView { SurfSceneView(frame: .zero) }

    func updateNSView(_ view: SurfSceneView, context: Context) {
        view.configure(location: location, dark: appearance == .dark, reduceMotion: reduceMotion,
                       highContrast: contrast == .increased || reduceTransparency)
    }
}

/// Compositor-only motion. The swell carries the rider, the board banks independently,
/// and a navigation turn can interrupt the previous one without queuing work. — GPT-6.3 Astra
@MainActor
final class SurfSceneView: NSView {
    private var destination: SurfScene.Location?
    private var night = false
    private var reduced = false
    private var windowVisibility: NSKeyValueObservation?
    private let art = CALayer()
    private let sky = CAGradientLayer()
    private let starlight = CALayer()
    private let readingLight = CAGradientLayer()
    private let silver = CALayer()
    private let reflection = CALayer()
    private let swell = CALayer()
    private let ride = CALayer()
    private let board = CALayer()
    private let spray = CALayer()
    private let lace = CALayer()
    private let shoreBreak = CALayer()
    private let gulls = CALayer()

    var isAnimating: Bool { swell.animation(forKey: "tide") != nil }
    var isCarving: Bool { ride.animation(forKey: "carve") != nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(art)
        art.bounds = CGRect(x: 0, y: 0, width: 950, height: 768)
        art.anchorPoint = .zero
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(selection: ViewType, dark: Bool, reduceMotion: Bool, highContrast: Bool = false) {
        configure(location: .workspace(selection), dark: dark, reduceMotion: reduceMotion, highContrast: highContrast)
    }

    func configure(location: SurfScene.Location, dark: Bool, reduceMotion: Bool, highContrast: Bool) {
        let previous = destination
        destination = location
        reduced = reduceMotion
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if previous == nil {
            drawSunset()
            drawWave()
            drawSurfer()
            drawShoreBreak()
            art.addSublayer(readingLight)
            fitHorizon()
        }
        if previous == nil || dark != night {
            night = dark
            sky.colors = skyColors
            sky.removeAnimation(forKey: "sunset")
        }

        // A continuous penumbra protects native translucent Form controls.
        // Keep the bright barrel and the rider free of the text scrim. — GPT-6.3 Astra
        let paper: UInt32 = dark ? 0x0E1831 : 0xF4FAFF
        readingLight.startPoint = CGPoint(x: 0, y: 0.5)
        readingLight.endPoint = CGPoint(x: 1, y: 0.5)
        switch location {
        case .workspace(let selection):
            let dense = selection == .audio || selection == .settings
            let shade: CGFloat = highContrast ? 0.98 : (dense ? 0.72 : 0)
            let center: CGFloat = highContrast ? shade : shade * 0.86
            readingLight.locations = [0, 0.216, 0.264, 0.43, 0.61, 0.9, 1]
            readingLight.colors = [0, 0, shade, center, center, shade, shade * 0.83].map { pigment(paper, $0) }
        case .onboarding(let stage):
            let shade: CGFloat = highContrast ? 0.96 : (stage == .permissions ? 0.38 : 0.8)
            readingLight.locations = [0, 0.173, 0.26, 0.74, 0.895, 1]
            readingLight.colors = [0, 0, shade, shade, 0, 0].map { pigment(paper, $0) }
        }
        CATransaction.commit()
        updateMotion()
        if let previous, previous != location, isAnimating {
            carve()
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fitHorizon()
        CATransaction.commit()
        updateMotion()
    }

    private func fitHorizon() {
        // A taller window reveals more sky. Keep the surfer’s proportions
        // and the board’s clearance above Settings independent of height. — GPT-6.3 Astra
        guard !bounds.isEmpty else { return }
        let scale = bounds.width / art.bounds.width
        art.position = CGPoint(x: 0, y: bounds.height - art.bounds.height * scale)
        art.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        let extra = max(0, art.position.y / scale)
        sky.frame = CGRect(x: 0, y: -extra, width: art.bounds.width, height: 580 + extra)
        starlight.frame.origin.y = -extra
        readingLight.frame = CGRect(x: 0, y: -extra, width: art.bounds.width, height: art.bounds.height + extra)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        let occlusion = NSWindow.didChangeOcclusionStateNotification
        center.removeObserver(self, name: occlusion, object: nil)
        windowVisibility?.invalidate()
        windowVisibility = nil
        if let window {
            center.addObserver(self, selector: #selector(occlusionChanged(_:)), name: occlusion, object: window)
            // AppKit can order the window out without reporting an occlusion change.
            // Observe actual ordering too, only while attached. — GPT-6.3 Astra
            windowVisibility = window.observe(\.isVisible, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.updateMotion() }
            }
        }
        updateMotion()
    }

    override func viewDidHide() {
        super.viewDidHide()
        stopMotion()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        updateMotion()
    }

    @objc private func occlusionChanged(_ notification: Notification) {
        updateMotion()
    }

    private func updateMotion() {
        guard destination != nil, !reduced, !isHiddenOrHasHiddenAncestor, !bounds.isEmpty,
              let window, window.isVisible, window.occlusionState.contains(.visible) else {
            stopMotion()
            return
        }

        if sky.animation(forKey: "sunset") == nil {
            let afterglow: [UInt32] = night
                ? [0x121937, 0x2B2754, 0x46315F, 0xBD4886, 0xFF7569, 0xFFBF6D]
                : [0xC5EFFB, 0xE1EAFF, 0xF9D3E8, 0xFFA796, 0xFF995D, 0xFFDB89]
            animate(sky, key: "sunset", path: "colors",
                    values: [skyColors, afterglow.map { pigment($0) }, skyColors], duration: 17)
        }
        guard !isAnimating else { return }
        animate(swell, key: "tide", path: "position",
                values: positions([(0, 0), (-9, -8), (-14, 1), (1, 7), (9, -3), (0, 0)]), duration: 9.2)
        animate(board, key: "trim", path: "transform.rotation.z",
                values: [0, -0.11, 0.02, 0.09, -0.03, 0], duration: 5.4)
        animate(shoreBreak, key: "wash", path: "position",
                values: positions([(0, 0), (-20, -7), (2, -3), (17, 6), (0, 0)]), duration: 7.6)
        animate(lace, key: "plume", path: "transform.translation.x",
                values: [0, 6, -3, -8, 0], duration: 4.6)
        animate(reflection, key: "glint", path: "opacity", values: [1, 0.41, 0.96, 0.53, 1], duration: 4.3)
        animate(silver, key: "phosphor", path: "opacity", values: [1, 0.36, 0.83, 0.54, 1], duration: 7.1)
        animate(spray, key: "drift", path: "transform.scale", values: [1, 0.75, 1.1, 0.83, 1], duration: 3.8)
        animate(gulls, key: "soar", path: "position",
                values: positions([(0, 0), (36, -13), (54, 2), (-13, 10), (-32, 5), (0, 0)]), duration: 27)
    }

    private func carve() {
        let interrupted = isCarving ? ride.presentation() : nil
        let start = interrupted?.position ?? ride.position
        animate(ride, key: "carve", path: "position",
                values: positions([(start.x, start.y), (-30, -17), (-6, -3), (38, 5), (0, 0)]),
                duration: 0.94, repeats: false)
        let bank = interrupted?.affineTransform() ?? .identity
        animate(ride, key: "bank", path: "transform.rotation.z",
                values: [atan2(bank.b, bank.a), -0.30, 0.04, 0.15, 0], duration: 0.94, repeats: false)
        animate(spray, key: "breaking", path: "opacity", values: [0.65, 1, 0.9, 0.65],
                duration: 0.94, repeats: false)
    }

    private func stopMotion() {
        for layer in [sky, swell, board, reflection, silver, shoreBreak, spray, lace, ride, gulls] {
            layer.removeAllAnimations()
        }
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
            ? [0x081B38, 0x153559, 0x342952, 0x964887, 0xFF7A79, 0xFFDB83]
            : [0xB0E8F5, 0xD9F6FB, 0xFFE6E6, 0xFFB6BC, 0xFF825F, 0xFFFFAD]
        return stops.map { pigment($0) }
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
            p.disk(447, 560, radius: 56, 0xFFFFCA)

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

    private func drawWave() {
        art.addSublayer(swell)
        let rim = curve(-56, 555, (31, 402, 160, 365, 252, 444),
                        (297, 484, 277, 523, 255, 534), (260, 490, 217, 467, 182, 478),
                        (101, 503, 84, 596, 168, 626), (320, 681, 444, 605, 584, 621),
                        (718, 637, 861, 526, 1001, 535))
        paint(swell, in: CGRect(x: -46, y: 362, width: 1042, height: 435)) { p in
            p.context.saveGState()
            p.clip(rim, base: 798)
            p.gradient(390, 801, [0xEBFFFF, 0x4DE4DA, 0x149FC2, 0x0879BC, 0x0D4290, 0x132F6B, 0x101A42])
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

    private func drawSurfer() {
        let pivot = CALayer()
        pivot.position = CGPoint(x: 157, y: 629)
        swell.addSublayer(pivot)
        pivot.addSublayer(ride)
        ride.addSublayer(board)
        board.addSublayer(spray)
        spray.position = CGPoint(x: -49, y: -8)
        spray.opacity = 0.65
        paint(spray, in: CGRect(x: -117, y: -72, width: 151, height: 101)) { p in
            for i in 1...60 {
                let x = -30 - noise(i, 6)*80
                let y = -noise(i, 1)*54
                p.disk(x, y, radius: noise(i, 3)*2.9, 0xF3FFF4, 0.91)
                if i.isMultiple(of: 4) {
                    p.fill(curve(14, 6, (-31, -3, x * 0.7, y + 15, x, y), (x*0.5, y+22, -41, 16, 14, 6)), 0xF0FFED)
                }
            }
        }
        paint(board, in: CGRect(x: -92, y: -118, width: 183, height: 159)) { p in
            let ink: UInt32 = 0x141939
            // A honey-coloured rail, coral stripe and ponytail echo the app icon.
            p.fill(curve(-87, -11, (-45, -5, 19, 10, 72, 6), (45, 22, -26, 12, -87, -11)), 0xDFFFF4)
            p.fill(curve(-66, -14, (-43, -15, 34, 9, 77, 3), (72, 13, 15, 14, -65, -3),
                         (-69, -6, -71, -11, -66, -14)), 0xFFB925)
            p.stroke(curve(-64, -13, (-32, -12, 24, 6, 75, 4)), 0xFFFBBA, 1, 3.2)
            p.stroke(curve(-60, -8, (-20, -3, 34, 11, 63, 7)), 0xFF486A, 1, 3.6)
            // Rear knee flexed toward the rail, forward knee over a planted foot.
            p.fill(curve(-8, -57, (-17, -47, -12, -37, -20, -29),
                         (-28, -20, -30, -14, -41, -12), (-43, -6, -27, -7, -24, -9),
                         (-16, -14, -8, -22, -4, -28), (3, -40, 4, -43, 9, -51)), ink)
            p.fill(curve(-11, -51, (-11, -32, 15, -36, 23, -25), (26, -20, 23, -6, 28, 0),
                         (31, 3, 45, 5, 45, 2), (43, -1, 36, -1, 36, -6),
                         (33, -18, 41, -33, 28, -39), (22, -44, 14, -49, 9, -53)), ink)
            p.fill(curve(-11, -45, (-7, -69, 4, -80, 11, -85), (21, -88, 33, -75, 24, -65),
                         (20, -58, 13, -52, 11, -41)), ink)
            p.fill(curve(11, -84, (-8, -79, -29, -91, -46, -100), (-49, -101, -52, -96, -45, -93),
                         (-29, -82, -20, -72, 10, -70)), ink)
            p.fill(curve(24, -77, (35, -71, 55, -60, 63, -51), (66, -47, 64, -44, 59, -46),
                         (43, -54, 34, -57, 18, -65)), ink)
            p.disk(26, -88, radius: 11.5, ink)
            p.fill(curve(19, -97, (3, -110, -7, -95, -22, -103), (-9, -88, 5, -100, 18, -89)), ink)
            p.stroke(curve(9, -46, (11, -56, 16, -53, 22, -66)), 0x5466AA, 0.84, 2.1)
            p.stroke(curve(13, -44, (21, -40, 29, -37, 32, -32)), 0x6CD6E9, 0.65, 1.6)
            p.stroke(curve(25, -99, (32, -99, 37, -95, 38, -89)), 0xFFDC7F, 0.9, 1.6)
        }
    }

    private func drawShoreBreak() {
        art.addSublayer(shoreBreak)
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
        context.setFillColor(pigment(color, opacity))
        context.addPath(path)
        if let base {
            context.addLine(to: CGPoint(x: path.currentPoint.x, y: base))
            context.addLine(to: CGPoint(x: path.boundingBoxOfPath.minX, y: base))
        }
        context.fillPath()
    }

    func stroke(_ path: CGPath, _ color: UInt32, _ opacity: CGFloat, _ width: CGFloat) {
        context.setStrokeColor(pigment(color, opacity))
        context.setLineWidth(width)
        context.addPath(path)
        context.strokePath()
    }

    func disk(_ x: CGFloat, _ y: CGFloat, radius: CGFloat, _ color: UInt32, _ opacity: CGFloat = 1) {
        context.setFillColor(pigment(color, opacity))
        context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius*2, height: radius*2))
    }

    func gradient(_ top: CGFloat, _ bottom: CGFloat, _ colors: [UInt32]) {
        guard let gradient = CGGradient(colorsSpace: nil, colors: colors.map { pigment($0) } as CFArray,
                                        locations: nil) else { return }
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom),
                                   options: [.drawsAfterEndLocation])
    }

    func glow(_ x: CGFloat, _ y: CGFloat, radius: CGFloat, tint: UInt32, opacity: CGFloat) {
        let center = CGPoint(x: x, y: y)
        let colors = [pigment(tint, opacity), pigment(tint, 0)]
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

private func pigment(_ rgb: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

/// Stable per-brush samples keep foam and sky detail identical on every visit. — GPT-6.3 Astra
private func noise(_ index: Int, _ channel: Int) -> CGFloat {
    let sample = sin(Double(index * 31 + channel * 137) * 12.9898) * 43758.5453
    return CGFloat(sample - floor(sample))
}
