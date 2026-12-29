import AppKit
import Combine
import QuartzCore
import SwiftUI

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
                       unobstructed: unobstructed)
    }
}

@MainActor
final class SurfSceneView: SurfMotionView {
    private var destination: SurfScene.Location?
    private var reduced = false
    private var lastDark: Bool?
    private let art = CALayer()
    private let readingLight = CAGradientLayer()
    private let headerLight = CAGradientLayer()
    private let renderer = AstraSurf()
    private var steeringLink: CADisplayLink?
    private var daylightTimer: Timer?
    private var clockChanges: AnyCancellable?
    private var weatherUpdates: AnyCancellable?
    var weatherStore: SurfWeatherStore = .shared
    private var routineUpdates: AnyCancellable?
    var daylightSource: @MainActor () -> SurfDaylight = { SurfRoutineStore.shared.light(at: Date()) }
    var isFollowingDaylight: Bool { daylightTimer != nil }

    var isAnimating: Bool { renderer.isAnimating }
    var isCarving: Bool { renderer.isCarving }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(art)
        art.bounds = CGRect(x: 0, y: 0, width: 950, height: 768)
        art.anchorPoint = .zero
        renderer.root.bounds = art.bounds
        renderer.root.anchorPoint = .zero
        renderer.root.position = .zero
        art.addSublayer(renderer.root)
        art.addSublayer(readingLight)
        readingLight.addSublayer(headerLight)
        setAccessibilityElement(false)
        // Track the background under the controls, without intercepting their
        // clicks, text selection, scrolling or drags. — GPT-6.3 Astra
        addTrackingArea(NSTrackingArea(rect: .zero,
            options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited, .mouseMoved, .enabledDuringMouseDrag],
            owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func mouseEntered(with event: NSEvent) { follow(event) }
    override func mouseMoved(with event: NSEvent) { follow(event) }
    override func mouseExited(with event: NSEvent) { endSteering() }

    private func follow(_ event: NSEvent) {
        guard isAnimating, isVisibleForMotion, !reduced else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { endSteering(); return }
        renderer.steer(to: (point.x - bounds.minX) / bounds.width)
        startSteering()
    }

    private func startSteering() {
        guard steeringLink == nil else { return }
        let link = displayLink(target: self, selector: #selector(steerFrame(_:)))
        steeringLink = link
        link.add(to: .main, forMode: .common)
    }

    @objc private func steerFrame(_ link: CADisplayLink) {
        guard link === steeringLink else { return }
        advanceSteering(by: max(1.0 / 240, link.targetTimestamp - link.timestamp))
    }

    // Sleep at rest, including when the pointer stays inside the app.
    func advanceSteering(by elapsed: CFTimeInterval) {
        guard !renderer.advanceSteering(by: elapsed) else { return }
        steeringLink?.invalidate()
        steeringLink = nil
    }

    private func endSteering() {
        guard isAnimating, isVisibleForMotion, !reduced else { return }
        renderer.resumeRide()
        startSteering()
    }

    func configure(selection: ViewType, dark: Bool, reduceMotion: Bool,
                   highContrast: Bool = false) {
        configure(location: .workspace(selection), dark: dark, reduceMotion: reduceMotion,
                  highContrast: highContrast)
    }

    func configure(location: SurfScene.Location, dark: Bool, reduceMotion: Bool,
                   highContrast: Bool, unobstructed: Bool = false) {
        let previous = destination
        destination = location
        reduced = reduceMotion
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Dissolve the reading light independently so navigation never
        // restarts the waves or replaces the current ride. — GPT-6.3 Astra
        let switching = lastDark != dark
        let canTransition = previous != nil && !reduceMotion && isAnimating
        if canTransition {
            if switching {
                dissolve(art)
            } else if readingLight.isHidden != unobstructed || previous != location {
                dissolve(readingLight)
            }
        }
        lastDark = dark
        if previous == nil { fitHorizon() }
        renderer.setDark(dark)

        // A continuous penumbra protects native translucent Form controls.
        // Keep the bright barrel and the rider free of the text scrim. — GPT-6.3 Astra
        let paper: UInt32 = dark ? 0x0E1831 : 0xF4FAFF
        readingLight.isHidden = unobstructed
        headerLight.isHidden = true
        readingLight.startPoint = CGPoint(x: 0, y: 0.5)
        readingLight.endPoint = CGPoint(x: 1, y: 0.5)
        switch location {
        case .workspace(let selection):
            // The Model Catalog picker sits directly on the sky. Let it
            // keep the user's preferred contrast even at the opposite time
            // of day. The full-scene preview hides both reading lights.
            if selection == .models || selection == .modes || selection == .vocabulary {
                headerLight.isHidden = false
                let ink: CGFloat = dark ? 0.52 : 0.69
                headerLight.locations = [0, 0.5, 0.76, 1]
                headerLight.colors = [ink, ink, ink * 0.38, 0].map { surfPigment(paper, $0) }
            }
            // Ethan asked for no “shadow” over Settings that other pages don't have.
            // Its rows bring their own backing. Increased contrast still shades it.
            let dense = selection == .audio
            let shade: CGFloat = highContrast ? 0.98 : (dense ? 0.72 : 0)
            let center: CGFloat = highContrast ? shade : shade * 0.86
            readingLight.locations = [0, 0.216, 0.264, 0.43, 0.61, 0.9, 1]
            readingLight.colors = [0, 0, shade, center, center, shade, shade * 0.83].map { surfPigment(paper, $0) }
        case .onboarding(let stage):
            let shade: CGFloat = highContrast ? 0.96 : (stage == .permissions ? 0.66 : 0.8)
            readingLight.locations = [0, 0.173, 0.26, 0.74, 0.895, 1]
            readingLight.colors = [0, 0, shade, shade, 0, 0].map { surfPigment(paper, $0) }
        }
        CATransaction.commit()
        updateMotion()
        if let previous, previous != location, isAnimating {
            renderer.carve()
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
        let visibleTop = -art.position.y / scale
        let extra = max(0, -visibleTop)
        renderer.layout(extraSky: extra, visibleTop: visibleTop)
        readingLight.frame = CGRect(x: 0, y: -extra, width: art.bounds.width, height: art.bounds.height + extra)
        headerLight.frame = CGRect(x: 0, y: max(0, visibleTop), width: art.bounds.width, height: 276)
    }

    // The day/night cycle belongs to the visible scene, not a particular
    // page or the animation loop. Even a still ocean should show the correct
    // time after sleep, travel, or a change to the Mac’s clock. — GPT-6.3 Astra
    private func followDaylight() {
        guard daylightTimer == nil else { return }
        let sky = SurfRoutineStore.shared
        sky.refresh()
        routineUpdates = sky.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshDaylight(tick: true) }
        weatherUpdates = weatherStore.observe { [weak self] weather in
            guard let self, self.isVisibleForMotion else { return }
            self.renderer.setWeather(weather, animated: self.isAnimating && !self.reduced)
        }
        refreshDaylight()
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            MainActor.assumeIsolated { self.refreshDaylight(tick: true) }
        }
        timer.tolerance = 2
        timer.fireDate = Date().addingTimeInterval(60)
        daylightTimer = timer
        RunLoop.main.add(timer, forMode: .common)

        let changes = NotificationCenter.default
        clockChanges = changes.publisher(for: .NSSystemTimeZoneDidChange)
            .merge(with: changes.publisher(for: .NSSystemClockDidChange),
                   NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshDaylight() }
    }

    private func refreshDaylight(tick: Bool = false) {
        guard destination != nil, isVisibleForMotion else { return }
        weatherStore.refresh()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        renderer.setLighting(daylightSource(), animated: tick && !reduced && isAnimating)
        CATransaction.commit()
    }

    override func stopMotion() {
        daylightTimer?.invalidate()
        daylightTimer = nil
        clockChanges = nil
        weatherUpdates = nil
        routineUpdates = nil
        stopRide()
    }

    private func stopRide() {
        steeringLink?.invalidate()
        steeringLink = nil
        art.removeAnimation(forKey: kCATransition)
        readingLight.removeAnimation(forKey: kCATransition)
        renderer.stop()
    }

    override func updateMotion() {
        guard destination != nil, isVisibleForMotion else {
            stopMotion()
            return
        }
        followDaylight()
        if reduced {
            stopRide()
        } else if !isAnimating {
            renderer.start()
        }
    }
}

// The ocean and the moving title underlines share a single visibility policy.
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
