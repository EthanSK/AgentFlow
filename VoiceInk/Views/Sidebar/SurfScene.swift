import AppKit
import QuartzCore
import SwiftUI

/// Ethan’s “wave surfing, as you’re clicking around” follows the actual destination,
/// including keyboard and programmatic navigation. It owns no input. — GPT-6.3 Astra
struct SurfScene: NSViewRepresentable {
    let selection: ViewType
    @Environment(\.colorScheme) private var appearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> SurfSceneView { SurfSceneView(frame: .zero) }

    func updateNSView(_ view: SurfSceneView, context: Context) {
        view.configure(selection: selection, dark: appearance == .dark, reduceMotion: reduceMotion)
    }
}

/// Compositor-only motion. The swell carries the rider, the board banks independently,
/// and a navigation turn can interrupt the previous one without queuing work. — GPT-6.3 Astra
@MainActor
final class SurfSceneView: NSView {
    private var destination: ViewType?
    private var night = false
    private var reduced = false
    private var windowVisibility: NSKeyValueObservation?
    private let art = CALayer()
    private let light = CAGradientLayer()
    private let reflection = CALayer()
    private let swell = CALayer()
    private let ride = CALayer()
    private let board = CALayer()
    private let spray = CAShapeLayer()
    private let foam = CAShapeLayer()

    var isAnimating: Bool { swell.animation(forKey: "tide") != nil }
    var isCarving: Bool { ride.animation(forKey: "carve") != nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(art)
        art.bounds = CGRect(x: 0, y: 0, width: 220, height: 324)
        art.anchorPoint = .zero
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(selection: ViewType, dark: Bool, reduceMotion: Bool) {
        let previous = destination
        destination = selection
        reduced = reduceMotion
        if previous == nil {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            drawSunset()
            drawWave()
            drawSurfer()
            CATransaction.commit()
        }
        if previous == nil || dark != night {
            night = dark
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            light.colors = skyColors
            light.removeAnimation(forKey: "sunset")
            CATransaction.commit()
        }
        updateMotion()
        if let previous, previous != selection, isAnimating {
            carve()
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        art.setAffineTransform(CGAffineTransform(scaleX: bounds.width / art.bounds.width,
                                                 y: bounds.height / art.bounds.height))
        CATransaction.commit()
        updateMotion()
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

        if light.animation(forKey: "sunset") == nil {
            let evening: [CGColor] = [
                pigment(0x644D9C, 0), pigment(night ? 0x4F3880 : 0xFF6695, night ? 0.93 : 0.59),
                pigment(0xFC557D), pigment(0xFF9563)
            ]
            animate(light, key: "sunset", path: "colors", values: [skyColors, evening, skyColors], duration: 21)
        }
        guard !isAnimating else { return }
        animate(swell, key: "tide", path: "position",
                values: positions([(0, 0), (-3, -4), (-6, 2), (1, 4), (5, -1), (0, 0)]), duration: 9.2)
        animate(board, key: "trim", path: "transform.rotation.z",
                values: [0, -0.08, 0.02, 0.06, -0.01, 0], duration: 6.4)
        animate(foam, key: "wash", path: "position.x", values: [0, -10, 2, 9, 0], duration: 7.6)
        animate(reflection, key: "glint", path: "opacity", values: [1, 0.48, 0.95, 0.6, 1], duration: 5.3)
        animate(spray, key: "drift", path: "transform.scale", values: [1, 0.76, 1.08, 0.83, 1], duration: 3.8)
    }

    private func carve() {
        let interrupted = isCarving ? ride.presentation() : nil
        let start = interrupted?.position ?? ride.position
        animate(ride, key: "carve", path: "position",
                values: positions([(start.x, start.y), (-17, -7), (6, 1), (15, 3), (0, 0)]),
                duration: 0.84, repeats: false)
        let bank = interrupted?.affineTransform() ?? .identity
        animate(ride, key: "bank", path: "transform.rotation.z",
                values: [atan2(bank.b, bank.a), -0.22, 0.06, 0.09, 0], duration: 0.84, repeats: false)
        animate(spray, key: "breaking", path: "opacity", values: [0.65, 1, 0.9, 0.65],
                duration: 0.84, repeats: false)
    }

    private func stopMotion() {
        for layer in [light, swell, board, reflection, foam, spray, ride] {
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
        [pigment(0xFF658B, 0), pigment(night ? 0x874A8F : 0xFF7598, night ? 0.95 : 0.43),
         pigment(0xFF825D), pigment(0xFFCA6A)]
    }

    private func drawSunset() {
        light.frame = CGRect(x: 0, y: 0, width: 220, height: 168)
        light.locations = [0, 0.42, 0.74, 1]
        art.addSublayer(light)
        for (radius, alpha) in [(57.0, 0.09), (46, 0.15), (35, 1)] {
            let disk = CGRect(x: 157 - radius, y: 138 - radius, width: 2 * radius, height: 2 * radius)
            shape(art, CGPath(ellipseIn: disk, transform: nil), pigment(0xFFF2B0, alpha))
        }
        let clouds = Path { p in
            p.move(to: .init(x: -8, y: 98))
            p.addCurve(to: .init(x: 89, y: 96), control1: .init(x: 19, y: 80), control2: .init(x: 30, y: 101))
            p.closeSubpath()
            p.move(to: .init(x: 115, y: 131))
            p.addQuadCurve(to: .init(x: 224, y: 122), control: .init(x: 185, y: 128))
            p.addLine(to: .init(x: 224, y: 131))
        }
        shape(art, clouds.cgPath, pigment(0xFFF2CB, 0.5))
        let birds = Path { p in
            for (x, y, span): (CGFloat, CGFloat, CGFloat) in [(66, 117, 7), (84, 104, 5), (100, 114, 3)] {
                p.move(to: .init(x: x - span, y: y - 2))
                p.addQuadCurve(to: .init(x: x, y: y), control: .init(x: x - 1, y: y - 2))
                p.addQuadCurve(to: .init(x: x + span, y: y - 3), control: .init(x: x + 1, y: y - 3))
            }
        }
        shape(art, birds.cgPath, pigment(0x421F53, 0.7), stroke: 1.35)
        let headland = Path { p in
            p.move(to: .init(x: 162, y: 165))
            p.addCurve(to: .init(x: 228, y: 128), control1: .init(x: 202, y: 156), control2: .init(x: 189, y: 142))
            p.addLine(to: .init(x: 228, y: 165))
        }
        shape(art, headland.cgPath, pigment(0x753867, 0.55))
        let sea = CAGradientLayer()
        sea.frame = CGRect(x: 0, y: 164, width: 220, height: 104)
        sea.colors = [pigment(0x5FE8D8), pigment(0x0F86BF), pigment(0x0A2F6B)]
        art.addSublayer(sea)
        art.addSublayer(reflection)
        let glitter = Path { p in
            for (y, width): (CGFloat, CGFloat) in [(164, 31), (167, 23), (171, 9), (178, 16), (184, 6), (189, 12)] {
                p.move(to: .init(x: 155 - width, y: y))
                p.addLine(to: .init(x: 155 + width, y: y))
            }
        }
        shape(reflection, glitter.cgPath, pigment(0xFFF6C7, 0.91), stroke: 1.8)
    }

    private func drawWave() {
        art.addSublayer(swell)
        let crest = Path { p in
            p.move(to: .init(x: -20, y: 150))
            p.addCurve(to: .init(x: 79, y: 192), control1: .init(x: 32, y: 122), control2: .init(x: 42, y: 155))
            p.addCurve(to: .init(x: 236, y: 202), control1: .init(x: 125, y: 234), control2: .init(x: 190, y: 219))
            p.addLine(to: .init(x: 236, y: 350))
            p.addLine(to: .init(x: -20, y: 350))
            p.closeSubpath()
        }
        let face = CAGradientLayer()
        face.frame = CGRect(x: -20, y: 0, width: 256, height: 350)
        face.colors = [pigment(0x9FFFEA), pigment(0x19C6C4), pigment(0x0877AF), pigment(0x0A376D), pigment(0x101B40)]
        face.locations = [0.42, 0.52, 0.66, 0.81, 1]
        let mask = CAShapeLayer()
        mask.frame = face.bounds.offsetBy(dx: 20, dy: 0)
        mask.path = crest.cgPath
        face.mask = mask
        swell.addSublayer(face)
        shape(swell, crest.cgPath, pigment(0xF3FFFB), stroke: 3)
        let breaker = Path { p in
            p.move(to: .init(x: -12, y: 162))
            p.addCurve(to: .init(x: 67, y: 184), control1: .init(x: 47, y: 132), control2: .init(x: 16, y: 182))
            p.addCurve(to: .init(x: -12, y: 202), control1: .init(x: 14, y: 164), control2: .init(x: 32, y: 186))
        }
        shape(swell, breaker.cgPath, pigment(0xE6FFFA, 0.42))
        swell.addSublayer(foam)
        let streaks = Path { p in
            p.move(to: .init(x: -22, y: 177))
            p.addCurve(to: .init(x: 120, y: 233), control1: .init(x: 33, y: 158), control2: .init(x: 56, y: 232))
            p.move(to: .init(x: 24, y: 214))
            p.addQuadCurve(to: .init(x: 89, y: 238), control: .init(x: 56, y: 233))
            p.move(to: .init(x: 72, y: 246))
            p.addQuadCurve(to: .init(x: 247, y: 235), control: .init(x: 148, y: 267))
            p.move(to: .init(x: 171, y: 227))
            p.addLine(to: .init(x: 211, y: 221))
        }
        line(foam, streaks.cgPath, pigment(0x99FFF3, 0.43), 2.4)
    }

    private func drawSurfer() {
        let pivot = CALayer()
        pivot.position = CGPoint(x: 119, y: 220)
        swell.addSublayer(pivot)
        pivot.addSublayer(ride)
        ride.addSublayer(board)
        // The icon's planted stance drawn in a deeper crouch, with room for a turn.
        let ink = pigment(0x151A40)
        let silhouette = Path { p in
            p.move(to: .init(x: -13, y: -6))
            p.addLine(to: .init(x: -3, y: -14))
            p.addLine(to: .init(x: 2, y: -26))
            p.addLine(to: .init(x: 16, y: -16))
            p.addLine(to: .init(x: 19, y: 0))
            p.move(to: .init(x: 2, y: -26))
            p.addLine(to: .init(x: 10, y: -41))
        }
        shape(board, silhouette.cgPath, ink, stroke: 10)
        let arms = Path { p in
            p.move(to: .init(x: -16, y: -48))
            p.addLine(to: .init(x: -7, y: -41))
            p.addLine(to: .init(x: 8, y: -38))
            p.addLine(to: .init(x: 20, y: -32))
            p.addLine(to: .init(x: 28, y: -25))
        }
        shape(board, arms.cgPath, ink, stroke: 6)
        let head = Path { p in
            p.addEllipse(in: CGRect(x: 7, y: -52, width: 13, height: 13))
            p.move(to: .init(x: 11, y: -49))
            p.addQuadCurve(to: .init(x: -1, y: -47), control: .init(x: 4, y: -53))
            p.addQuadCurve(to: .init(x: 10, y: -44), control: .init(x: 5, y: -49))
        }
        shape(board, head.cgPath, ink)
        board.addSublayer(spray)
        spray.position = CGPoint(x: -30, y: -5)
        spray.opacity = 0.65
        let wake = Path { p in
            p.move(to: .init(x: 6, y: 1))
            p.addQuadCurve(to: .init(x: -37, y: -22), control: .init(x: -28, y: 0))
            p.addQuadCurve(to: .init(x: -10, y: -10), control: .init(x: -22, y: -10))
            p.addLine(to: .init(x: -19, y: -28))
            p.addQuadCurve(to: .init(x: 6, y: 1), control: .init(x: -5, y: -10))
            p.addEllipse(in: CGRect(x: -32, y: -30, width: 4, height: 4))
            p.addEllipse(in: CGRect(x: -40, y: -15, width: 2, height: 2))
        }
        spray.path = wake.cgPath
        spray.fillColor = pigment(0xEDFFF9)
        let wash = Path { p in
            p.move(to: .init(x: -47, y: -8))
            p.addQuadCurve(to: .init(x: 29, y: 6), control: .init(x: -22, y: -1))
            p.addQuadCurve(to: .init(x: -47, y: -8), control: .init(x: -18, y: 6))
        }
        shape(board, wash.cgPath, pigment(0xE6FFFA, 0.86))
        let deck = Path { p in
            p.move(to: .init(x: -32, y: -9))
            p.addCurve(to: .init(x: 41, y: 4), control1: .init(x: 23, y: -2), control2: .init(x: 31, y: 2))
            p.addCurve(to: .init(x: -33, y: -2), control1: .init(x: 27, y: 9), control2: .init(x: -3, y: 2))
            p.addQuadCurve(to: .init(x: -32, y: -9), control: .init(x: -40, y: -7))
        }
        shape(board, deck.cgPath, pigment(0xFFCF45))
        shape(board, Path { p in
            p.move(to: .init(x: -31, y: -6))
            p.addLine(to: .init(x: 33, y: 4))
        }.cgPath, pigment(0xFF526F), stroke: 1.9)
    }

    private func shape(_ owner: CALayer, _ path: CGPath, _ color: CGColor, stroke: CGFloat = 0) {
        let layer = CAShapeLayer()
        if stroke > 0 {
            line(layer, path, color, stroke)
        } else {
            layer.path = path
            layer.fillColor = color
        }
        owner.addSublayer(layer)
    }

    private func line(_ layer: CAShapeLayer, _ path: CGPath, _ color: CGColor, _ width: CGFloat) {
        layer.path = path
        layer.lineCap = .round
        layer.lineJoin = .round
        layer.strokeColor = color
        layer.fillColor = nil
        layer.lineWidth = width
    }

    private func pigment(_ rgb: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: alpha)
    }
}
