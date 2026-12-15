import AppKit
import QuartzCore
import SwiftUI

enum SurfStyle: String, CaseIterable {
    case astra = "Astra"
    case fable = "Fable"

    static let key = "SurfStyle"
}

/// One stage for both entries in Ethan’s “Astra and Fable selector”. The
/// window owns visibility, size, accessibility and input in both cases. — GPT-6.3 Astra
@MainActor
protocol SurfRendering: AnyObject {
    var root: CALayer { get }
    var isAnimating: Bool { get }
    var isCarving: Bool { get }
    func layout(extraSky: CGFloat)
    func setDark(_ dark: Bool)
    func start()
    func stop()
    func carve()
}

func surfPigment(_ rgb: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

/// Ethan’s “wave surfing, as you’re clicking around” follows the actual destination,
/// including keyboard and programmatic navigation. It owns no input. — GPT-6.3 Astra
struct SurfScene: NSViewRepresentable {
    enum Location: Equatable {
        case workspace(ViewType)
        case onboarding(OnboardingStage)
    }

    @AppStorage(SurfStyle.key) private var style = SurfStyle.astra
    private let location: Location
    private let unobstructed: Bool

    init(selection: ViewType, unobstructed: Bool = false) {
        self.unobstructed = unobstructed
        location = .workspace(selection)
    }

    init(onboarding: OnboardingStage) {
        unobstructed = false
        location = .onboarding(onboarding)
    }

    @Environment(\.colorScheme) private var appearance
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> SurfSceneView { SurfSceneView(frame: .zero) }

    func updateNSView(_ view: SurfSceneView, context: Context) {
        view.configure(location: location, dark: appearance == .dark, reduceMotion: reduceMotion,
                       highContrast: contrast == .increased || reduceTransparency,
                       style: style, unobstructed: unobstructed)
    }
}

@MainActor
final class SurfSceneView: SurfMotionView {
    private var destination: SurfScene.Location?
    private var reduced = false
    private var lastDark: Bool?
    private let art = CALayer()
    private let readingLight = CAGradientLayer()
    private(set) var style: SurfStyle?
    private var renderer: (any SurfRendering)?

    var isAnimating: Bool { renderer?.isAnimating == true }
    var isCarving: Bool { renderer?.isCarving == true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(art)
        art.bounds = CGRect(x: 0, y: 0, width: 950, height: 768)
        art.anchorPoint = .zero
        art.addSublayer(readingLight)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(selection: ViewType, dark: Bool, reduceMotion: Bool,
                   highContrast: Bool = false, style: SurfStyle = .astra) {
        configure(location: .workspace(selection), dark: dark, reduceMotion: reduceMotion,
                  highContrast: highContrast, style: style)
    }

    func configure(location: SurfScene.Location, dark: Bool, reduceMotion: Bool,
                   highContrast: Bool, style: SurfStyle = .astra, unobstructed: Bool = false) {
        let previous = destination
        destination = location
        reduced = reduceMotion
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Core Animation composites the former and current frames. Never
        // keep two live oceans, page trees or editors to fade between themes.
        // Changes to the reading light leave the moving water alone. — GPT-6.3 Astra
        let switching = self.style != style || lastDark != dark
        let canTransition = previous != nil && !reduceMotion && isAnimating
        if canTransition {
            if switching {
                dissolve(art)
            } else if readingLight.isHidden != unobstructed || previous != location {
                dissolve(readingLight)
            }
        }
        lastDark = dark
        if self.style != style {
            // Discard only the artwork. Switching never reconstructs a page,
            // field editor or navigation stack. — GPT-6.3 Astra
            renderer?.stop()
            renderer?.root.removeFromSuperlayer()
            let next: any SurfRendering
            switch style {
            case .astra: next = AstraSurf()
            case .fable: next = FableSurf()
            }
            next.root.bounds = art.bounds
            next.root.anchorPoint = .zero
            next.root.position = .zero
            art.insertSublayer(next.root, below: readingLight)
            renderer = next
            self.style = style
            fitHorizon()
        }
        renderer?.setDark(dark)

        // A continuous penumbra protects native translucent Form controls.
        // Keep the bright barrel and the rider free of the text scrim. — GPT-6.3 Astra
        let paper: UInt32 = dark ? 0x0E1831 : 0xF4FAFF
        readingLight.isHidden = unobstructed
        readingLight.startPoint = CGPoint(x: 0, y: 0.5)
        readingLight.endPoint = CGPoint(x: 1, y: 0.5)
        switch location {
        case .workspace(let selection):
            let dense = selection == .audio || selection == .settings
            let shade: CGFloat = highContrast ? 0.98 : (dense ? 0.72 : 0)
            let center: CGFloat = highContrast ? shade : shade * 0.86
            readingLight.locations = [0, 0.216, 0.264, 0.43, 0.61, 0.9, 1]
            readingLight.colors = [0, 0, shade, center, center, shade, shade * 0.83].map { surfPigment(paper, $0) }
        case .onboarding(let stage):
            let shade: CGFloat = highContrast ? 0.96 : (stage == .permissions ? 0.38 : 0.8)
            readingLight.locations = [0, 0.173, 0.26, 0.74, 0.895, 1]
            readingLight.colors = [0, 0, shade, shade, 0, 0].map { surfPigment(paper, $0) }
        }
        CATransaction.commit()
        updateMotion()
        if let previous, previous != location, isAnimating {
            renderer?.carve()
        }
    }

    private func dissolve(_ layer: CALayer) {
        let fade = CATransition()
        fade.type = .fade
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        fade.duration = 0.26
        layer.add(fade, forKey: kCATransition)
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
        renderer?.layout(extraSky: extra)
        readingLight.frame = CGRect(x: 0, y: -extra, width: art.bounds.width, height: art.bounds.height + extra)
    }

    override func stopMotion() {
        art.removeAnimation(forKey: kCATransition)
        readingLight.removeAnimation(forKey: kCATransition)
        renderer?.stop()
    }

    override func updateMotion() {
        guard destination != nil, !reduced, isVisibleForMotion else {
            stopMotion()
            return
        }

        if !isAnimating { renderer?.start() }
    }
}

// The ocean and Fable’s moving title rules share a single visibility policy.
// No clocks or animation work for hidden windows or detached pages. — GPT-6.3 Astra
@MainActor
class SurfMotionView: NSView {
    private var windowVisibility: NSKeyValueObservation?

    var isVisibleForMotion: Bool {
        guard let window else { return false }
        return window.isVisible && window.occlusionState.contains(.visible)
            && !isHiddenOrHasHiddenAncestor && !bounds.isEmpty
    }

    func updateMotion() {}
    func stopMotion() {}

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
}
