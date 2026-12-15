import SwiftUI
import QuartzCore

/// A thin wave that keeps travelling under a title. Core Animation slides a
/// drawn line by exactly one wavelength, forever, with no work in the app.
/// With Reduce Motion it is the same line, standing still. — Claude Fable 5.2
struct TitleSwell: NSViewRepresentable {
    var strong = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> TitleSwellView { TitleSwellView() }
    func updateNSView(_ view: TitleSwellView, context: Context) {
        view.configure(strong: strong, moving: !reduceMotion)
    }
}

@MainActor
final class TitleSwellView: SurfMotionView {
    private let front = CAShapeLayer()
    private let back = CAShapeLayer()
    private var moving = false
    private var drawnSize = CGSize.zero
    private static let wavelength: CGFloat = 46

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        for line in [back, front] {
            line.fillColor = nil
            line.lineCap = .round
            line.anchorPoint = .zero
            layer?.addSublayer(line)
        }
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(strong: Bool, moving: Bool) {
        front.strokeColor = surfPigment(0x4FE3D6, strong ? 1 : 0.85)
        back.strokeColor = surfPigment(0xFF6F91, strong ? 0.8 : 0.55)
        front.lineWidth = strong ? 2.6 : 2
        back.lineWidth = strong ? 2.2 : 1.6
        self.moving = moving
        if !moving { stopMotion() }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard bounds.width > 0 else { return }
        if drawnSize != bounds.size {
            drawnSize = bounds.size
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            front.path = Self.wave(width: bounds.width, height: bounds.height, phase: 0)
            back.path = Self.wave(width: bounds.width, height: bounds.height, phase: .pi * 0.9)
            CATransaction.commit()
        }
        updateMotion()
    }

    override func stopMotion() {
        front.removeAllAnimations()
        back.removeAllAnimations()
    }

    override func updateMotion() {
        guard moving && isVisibleForMotion else {
            stopMotion()
            return
        }
        guard front.animation(forKey: "title.swell") == nil else { return }
        for (line, seconds) in [(front, 2.6), (back, 4.1)] {
            let slide = CABasicAnimation(keyPath: "position.x")
            slide.fromValue = 0
            slide.toValue = -Self.wavelength
            slide.duration = seconds
            slide.repeatCount = .infinity
            slide.isRemovedOnCompletion = false
            line.add(slide, forKey: "title.swell")
        }
    }

    /// One wavelength wider than the view, so the slide never shows an end.
    private static func wave(width: CGFloat, height: CGFloat, phase: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let middle = height / 2
        let reach = max(1, height / 2 - 1.5)
        var x: CGFloat = 0
        path.move(to: CGPoint(x: 0, y: middle + sin(phase) * reach))
        while x <= width + wavelength + 4 {
            path.addLine(to: CGPoint(x: x, y: middle + sin(phase + x / wavelength * 2 * .pi) * reach))
            x += 2
        }
        return path
    }
}

struct SurfHeaderRule: View {
    var height: CGFloat = 8

    var body: some View {
        TitleSwell()
            .frame(height: height)
            .opacity(0.7)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
