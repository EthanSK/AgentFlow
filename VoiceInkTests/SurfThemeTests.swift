// Native layer and input behaviour for Ethan’s “wave surfing, as you're clicking
// around”. The window never appears on a user's desktop. — GPT-6.3 Astra
import AppKit
import Testing
import SwiftUI
@testable import VoiceInkPlusPlus

// Report visibility independently of the test machine's screen lock and other
// windows. The production view still gets real AppKit lifecycle notifications.
@MainActor private final class SurfTestWindow: NSWindow {
    var exposed = true
    override var isVisible: Bool { true }
    override var occlusionState: NSWindow.OcclusionState { exposed ? [.visible] : [] }

    func setExposed(_ visible: Bool) {
        exposed = visible
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: self)
    }
}

@MainActor @Suite(.serialized)
struct SurfThemeTests {
    private func withScene(_ check: (SurfTestWindow, SurfSceneView) throws -> Void) rethrows {
        let frame = NSRect(x: 0, y: 0, width: 950, height: 768)
        let window = SurfTestWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = SurfSceneView(frame: frame)
        let container = NSView(frame: frame)
        container.addSubview(view)
        window.contentView = container
        defer {
            view.removeFromSuperview()
            window.close()
        }
        view.configure(selection: .history, dark: false, reduceMotion: false)
        try check(window, view)
    }

    private func sky(_ moment: String, _ city: String = "Europe/London") throws -> SurfDaylight {
        let date = try #require(ISO8601DateFormatter().date(from: moment))
        return SurfDaylight.at(date, in: try #require(TimeZone(identifier: city)))
    }

    @Test func surfDaylightFollowsTheSeasonAndZoneInsteadOfAppearance() throws {
        let before = try sky("2026-12-22T08:00:00Z")
        let after = try sky("2026-12-22T08:09:00Z")
        let winterNoon = try sky("2026-12-22T12:00:00Z")
        let summerNoon = try sky("2026-06-21T12:00:00Z")
        let evening = try sky("2026-12-22T15:50:00Z")
        let twilight = try sky("2026-12-22T16:00:00Z")
        #expect(before.solarElevation < 0 && after.solarElevation > 0)
        #expect(before.isMorning && after.dayProgress < 0.03)
        #expect(evening.solarElevation > 0 && twilight.solarElevation < 0)
        #expect(!twilight.isMorning && twilight.nightProgress < 0.03)
        #expect((14...17).contains(winterNoon.solarElevation))
        #expect((60...64).contains(summerNoon.solarElevation))
        #expect(abs(winterNoon.dayProgress - 0.5) < 0.01)
        // Same instant, three different skies. Test a southern summer too.
        let london = try sky("2026-12-22T17:00:00Z")
        let newYork = try sky("2026-12-22T17:00:00Z", "America/New_York")
        let sydney = try sky("2026-12-22T02:00:00Z", "Australia/Sydney")
        #expect(london.solarElevation < -6 && newYork.solarElevation > 20)
        #expect(sydney.solarElevation > 75)
        let summerEvening = try sky("2026-06-21T20:15:00Z")
        let summerNight = try sky("2026-06-21T20:30:00Z")
        #expect(summerEvening.solarElevation > 0 && summerNight.solarElevation < 0)
    }

    @Test func moonCrossesMidnightAndClockChangesWithoutJumping() throws {
        let midnight = try sky("2026-12-22T00:00:00Z")
        #expect(abs(midnight.nightProgress - 0.5) < 0.02)
        for (a, b) in [("2026-12-21T23:59:59Z","2026-12-22T00:00:00Z"),
                       ("2026-03-29T00:59:59Z","2026-03-29T01:00:00Z"),
                       ("2026-10-25T00:59:59Z","2026-10-25T01:00:00Z")] {
            let earlier = try sky(a), later = try sky(b)
            #expect(later.nightProgress > earlier.nightProgress)
            #expect(later.nightProgress - earlier.nightProgress < 0.0001)
            #expect(abs(earlier.solarElevation - later.solarElevation) < 0.005)
        }
    }

    @Test func surfClockHandlesPolarSeasonsAliasesAndFixedOffsets() throws {
        let day = try sky("2026-06-21T23:00:00Z", "Arctic/Longyearbyen")
        let night = try sky("2026-12-22T11:00:00Z", "Arctic/Longyearbyen")
        #expect(day.solarElevation > 8 && night.solarElevation < -8)
        for value in [day, night] {
            #expect((0...1).contains(value.dayProgress))
            #expect((0...1).contains(value.nightProgress))
        }
        let noon = "2026-12-22T12:00:00Z"
        let kolkata = try sky(noon, "Asia/Kolkata")
        let alias = try sky(noon, "Asia/Calcutta")
        #expect(kolkata == alias && kolkata.solarElevation < 0)
        let date = try #require(ISO8601DateFormatter().date(from: "2026-12-22T06:15:00Z"))
        let offset = try #require(TimeZone(secondsFromGMT: 5 * 3600 + 45 * 60))
        let localNoon = SurfDaylight.at(date, in: offset)
        #expect(abs(localNoon.dayProgress - 0.5) < 0.0001)
    }

    @Test func weatherFollowsVisibilityAndSurvivesReducedMotion() async throws {
        let frame = NSRect(x: 0, y: 0, width: 950, height: 768)
        let window = SurfTestWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let view = SurfSceneView(frame: frame)
        defer {
            window.contentView = nil
            window.close()
            defaults.removePersistentDomain(forName: suite)
        }
        var calls = 0
        var now = Date()
        let city = SurfWeatherCity(name: "Oslo", latitude: 59.91, longitude: 10.75)
        let snow = SurfWeather(kind: .snow, cloudCover: 0.87, intensity: 0.7, wind: 0.2)
        let store = SurfWeatherStore(defaults: defaults, now: { now }, automaticCity: { city }) { _ in
            calls += 1
            return SurfWeatherReport(weather: snow, observedAt: now)
        }
        view.weatherStore = store
        store.setEnabled(true)
        view.configure(selection: .history, dark: false, reduceMotion: true)
        #expect(store.request == nil)
        window.contentView = view
        await store.request?.value
        func findSnow(_ layer: CALayer) -> CALayer? {
            if layer.name == "surf.weather.snow.mid" { return layer }
            return (layer.sublayers ?? []).compactMap(findSnow).first
        }
        let layer = try #require(view.layer)
        let flakes = try #require(findSnow(layer))
        #expect(calls == 1 && flakes.opacity > 0 && !hasMotion(flakes))
        view.configure(selection: .settings, dark: true, reduceMotion: false)
        #expect(hasMotion(flakes))
        window.setExposed(false)
        now.addTimeInterval(1500)
        store.refresh()
        #expect(!hasMotion(flakes) && store.request == nil)
        window.setExposed(true)
        await store.request?.value
        #expect(calls == 2 && hasMotion(flakes))
        store.setEnabled(false)
        #expect(flakes.opacity == 0)
    }

    @Test func personalSkyReachesTheWholeSceneUnderReduceMotion() throws {
        let hours = QuietHoursSnapshot(enabled: true, bedtime: "02:00", wakeUp: "11:00",
            timeZone: "Europe/London", silenceCompletionSound: false, configured: true, quietNow: false)
        let routine = try #require(SurfRoutine(hours))
        let origin = try #require(ISO8601DateFormatter().date(from: "2026-12-26T11:00:00Z"))
        let cycle = try #require(routine.cycle(containing: origin, estimate: nil))
        try withScene { window, view in
            view.configure(location: .workspace(.history), dark: true, reduceMotion: true,
                           highContrast: false, unobstructed: true)
            let layer = try #require(view.layer)
            var images = Set<Data>()
            for (name, minutes) in [("dawn",0),("day",335),("evening",638),("sunset",702),("twilight",720),("moon",900)] {
                let date = origin.addingTimeInterval(TimeInterval(minutes * 60))
                window.setExposed(false)
                view.daylightSource = { cycle.light(at: date) }
                window.setExposed(true)
                #expect(!view.isAnimating && view.isFollowingDaylight)
                let image = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 950, pixelsHigh: 768,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
                let context = try #require(NSGraphicsContext(bitmapImageRep: image))
                context.cgContext.translateBy(x: 0, y: 768)
                context.cgContext.scaleBy(x: 1, y: -1)
                layer.render(in: context.cgContext)
                let data = try #require(image.representation(using: .png, properties: [:]))
                images.insert(data)
                if let dir = ProcessInfo.processInfo.environment["AGENTFLOW_SURF_FRAMES"] {
                    try data.write(to: URL(fileURLWithPath: dir).appendingPathComponent("surf-\(name).png"))
                }
            }
            #expect(images.count == 6)
        }
    }

    @Test func daylightRefreshesOnRevealAndSleepsWhileHidden() throws {
        let midnight = try sky("2026-12-22T00:00:00Z")
        let noon = try sky("2026-12-22T12:00:00Z")
        try withScene { window, view in
            let layer = try #require(view.layer)
            var samples = 0
            view.daylightSource = { samples += 1; return samples == 1 ? midnight : noon }
            #expect(view.isFollowingDaylight)
            window.setExposed(false)
            #expect(!view.isFollowingDaylight)
            view.configure(selection: .settings, dark: true, reduceMotion: true)
            #expect(samples == 0)
            window.setExposed(true)
            #expect(samples == 1 && view.isFollowingDaylight)
            #expect(!hasMotion(layer))
            view.configure(selection: .history, dark: false, reduceMotion: true)
            #expect(samples == 1 && !hasMotion(layer))
            view.isHidden = true
            #expect(!view.isFollowingDaylight)
            view.isHidden = false
            #expect(samples == 2 && !hasMotion(layer))
            view.removeFromSuperview()
            #expect(!view.isFollowingDaylight)
        }
    }

    @Test func surfSunAndMoonShareTheTimeOfDayInBothAppearances() throws {
        let renderer = AstraSurf()
        func named(_ name: String, in layer: CALayer) -> CALayer? {
            if layer.name == "surf." + name { return layer }
            for child in layer.sublayers ?? [] {
                if let found = named(name, in: child) { return found }
            }
            return nil
        }
        let sun = try #require(named("sun", in: renderer.root))
        let moon = try #require(named("moon", in: renderer.root))
        let stars = try #require(named("stars", in: renderer.root))
        let sunlight = try #require(named("sunlight.sea", in: renderer.root))
        let moonlight = try #require(named("moonlight.waves", in: renderer.root))
        let evening = try sky("2026-12-22T18:00:00Z")
        let midnight = try sky("2026-12-23T00:00:00Z")
        let morning = try sky("2026-12-23T08:30:00Z")
        let noon = try sky("2026-12-23T12:00:00Z")

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for dark in [false, true] {
            renderer.setDark(dark)
            renderer.layout(extraSky: 0, visibleTop: 300)
            renderer.setLighting(evening, animated: false)
            let earlyMoon = moon.position
            renderer.setLighting(midnight, animated: false)
            #expect(moon.opacity == 1 && stars.opacity == 1 && sun.opacity == 0)
            #expect(moon.position.x != earlyMoon.x && moon.position.y < earlyMoon.y)
            #expect(moon.position.y > 300 && moonlight.position.x == moon.position.x)
            #expect(moonlight.opacity > 0 && sunlight.opacity == 0)

            renderer.setLighting(morning, animated: false)
            let earlySun = sun.position
            renderer.setLighting(noon, animated: false)
            #expect(moon.opacity == 0 && stars.opacity == 0 && sun.opacity == 1)
            #expect(sun.position.x != earlySun.x && sun.position.y < earlySun.y)
            #expect(sun.position.y > 300 && sunlight.position.x == sun.position.x)
            #expect(sunlight.opacity > 0 && moonlight.opacity == 0)
            #expect(!hasMotion(renderer.root))
        }

        // Around solar midnight in Svalbard the sun remains visible. Both
        // its position and the colour balance must cross midnight smoothly.
        let place = "Arctic/Longyearbyen"
        let before = try sky("2026-06-21T22:55:00Z", place)
        let after = try sky("2026-06-21T23:00:00Z", place)
        #expect(before.dayProgress > 0.99 && after.dayProgress < 0.01)
        renderer.setLighting(before, animated: false)
        let lastX = sun.position.x
        renderer.setLighting(after, animated: false)
        #expect(abs(sun.position.x - lastX) < 1)
        #expect(abs(SurfHour.morning(before) - SurfHour.morning(after)) < 0.08)
        renderer.start()
        renderer.setLighting(evening, animated: true)
        #expect(hasMotion(renderer.root))
        renderer.stop()
        #expect(!hasMotion(renderer.root))
    }

    private func ridingLayer(_ layer: CALayer) -> CALayer? {
        if layer.animation(forKey: "line") != nil { return layer }
        for child in layer.sublayers ?? [] {
            if let match = ridingLayer(child) { return match }
        }
        return nil
    }

    @Test func surferBuildsSpeedAndCarriesMomentumThroughReversals() throws {
        let renderer = AstraSurf()
        renderer.root.bounds = CGRect(x: 0, y: 0, width: 950, height: 768)
        renderer.start()
        defer { renderer.stop() }
        let rider = try #require(ridingLayer(renderer.root))
        // Measure the moving centre of the carve, independent of where the
        // board happens to be in its repeating run along the wave.
        func center() throws -> CGFloat {
            let line = try #require(rider.animation(forKey: "line") as? CAKeyframeAnimation)
            let points = try #require(line.values as? [NSValue])
            let xs = points.map { $0.pointValue.x }
            let low = try #require(xs.min())
            let high = try #require(xs.max())
            return (low + high) / 2
        }

        var baseline: [CGFloat]?
        for hz in [30, 60, 120] {
            renderer.steer(to: 0.25)
            #expect(!renderer.advanceSteering(by: 2))
            let left = try center()
            renderer.steer(to: 0.75)
            var samples: [CGFloat] = []
            for frame in 1...hz {
                renderer.advanceSteering(by: 1.0 / Double(hz))
                if frame.isMultiple(of: hz / 10) { samples.append(try center()) }
            }
            #expect(!renderer.advanceSteering(by: 1))
            let right = try center()
            #expect(right - left > 450)
            let progress = samples.map { ($0 - left) / (right - left) }
            #expect((0.01...0.06).contains(progress[0]))
            #expect((0.25...0.42).contains(progress[2]))
            #expect((0.85...0.96).contains(progress[7]))
            #expect(progress[9] > 0.95 && progress[9] <= 1)
            if let baseline {
                for (x, y) in zip(samples, baseline) { #expect(abs(x - y) < 0.01) }
            } else {
                baseline = samples
            }
        }
        renderer.steer(to: 0.25)
        renderer.advanceSteering(by: 0.30)
        let beforeTurn = try center()
        renderer.steer(to: 0.75)
        renderer.advanceSteering(by: 0.05)
        let coasting = try center()
        #expect(coasting < beforeTurn)
        renderer.advanceSteering(by: 0.5)
        let returning = try center()
        #expect(returning > beforeTurn)
        #expect(!renderer.advanceSteering(by: 2))
    }

    @Test func surferTracksHorizontalMouseAndKeepsTheWaveRunning() throws {
        try withScene { window, view in
            let root = try #require(view.layer)
            let rider = try #require(ridingLayer(root))
            let run = try #require(rider.superlayer)
            func motion() throws -> [CGPoint] {
                let clip = try #require(rider.animation(forKey: "line") as? CAKeyframeAnimation)
                let path = try #require(clip.values as? [NSValue])
                return path.map { $0.pointValue }
            }
            let original = try motion()
            let initialTime = rider.animation(forKey: "line")?.beginTime
            #expect(view.trackingAreas.contains { $0.options.contains([.mouseMoved, .inVisibleRect]) })
            var lastMove: NSEvent?
            var priorCenter: CGFloat?
            for (fraction, y) in [(0.8, 55.0), (0.5, 610), (0.2, 50), (0.2, 700), (0.7, 40), (0.01, 75), (0.99, 400)] {
                let point = NSPoint(x: view.bounds.width * fraction, y: y)
                let event = try #require(NSEvent.mouseEvent(with: .mouseMoved,
                    location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
                lastMove = event
                let before = try motion()
                view.mouseMoved(with: event)
                view.advanceSteering(by: 1.0 / 60)
                let firstStep = try motion()
                #expect(abs(firstStep[0].x - before[0].x) < 36)
                view.advanceSteering(by: 2)
                let path = try motion()
                let xs = path.map(\.x), ys = path.map(\.y)
                let low = try #require(xs.min()), high = try #require(xs.max())
                let center = (low + high) / 2
                #expect(low > 0 && high < 950)
                #expect(high - low > 110)
                #expect((ys.max() ?? 0) - (ys.min() ?? 0) > 50)
                #expect(path.first == path.last)
                #expect(abs(center - 950 * fraction) < (fraction > 0.9 || fraction < 0.1 ? 90 : 15))
                if y == 700 { #expect(priorCenter == center) }
                priorCenter = center
                #expect(run.speed > 1)
                #expect(rider.animation(forKey: "line")?.beginTime == initialTime)
                #expect(run.superlayer?.animation(forKey: "heave") != nil)
                #expect(view.hitTest(point) == nil)
                view.setFrameSize(NSSize(width: 1280, height: 800))
            }
            view.mouseExited(with: try #require(lastMove))
            view.advanceSteering(by: 1.0 / 60)
            #expect(run.speed > 1)
            view.advanceSteering(by: 2)
            #expect(run.speed == 1)
            let resumed = try motion()
            #expect(resumed == original)
            let event = try #require(lastMove)
            view.mouseMoved(with: event)
            view.advanceSteering(by: 0.016)
            #expect(run.speed > 1)
            window.setExposed(false)
            #expect(run.speed == 1)
            #expect(!hasMotion(root))
            window.setExposed(true)
            view.configure(selection: .history, dark: true, reduceMotion: true)
            view.mouseMoved(with: event)
            view.advanceSteering(by: 1)
            #expect(!hasMotion(root))
            #expect(run.speed == 1)
        }
    }

    @Test func surfWindowResizingRetainsOneSceneAndPassesClicksThrough() {
        withScene { _, view in
            let initialLayer = view.layer
            for size in [NSSize(width: 850, height: 660), NSSize(width: 1280, height: 800),
                         NSSize(width: 1600, height: 1060)] {
                view.setFrameSize(size)
                view.layoutSubtreeIfNeeded()
                #expect(view.layer === initialLayer)
                #expect(view.layer?.bounds.size == size)
                #expect(view.isAnimating)
                #expect(view.hitTest(.init(x: size.width * 0.8, y: size.height / 2)) == nil)
            }
        }
    }

    @Test func surfNavigationRespondsToChangesWithoutCapturingInput() {
        withScene { _, view in
            #expect(view.isAnimating)
            #expect(!view.isCarving)
            #expect(!view.acceptsFirstResponder)
            #expect(view.hitTest(.init(x: 90, y: 145)) == nil)
            view.configure(selection: .history, dark: true, reduceMotion: false)
            #expect(view.isAnimating)
            #expect(!view.isCarving)
            for page in ViewType.allCases {
                view.configure(selection: page, dark: true, reduceMotion: false)
                #expect(view.isCarving)
            }
        }
    }

    @Test func surfReducedMotionStopsMidTurnAndNeverReplaysOldClicks() {
        withScene { _, view in
            view.configure(selection: .models, dark: true, reduceMotion: false)
            #expect(view.isCarving)
            for page in ViewType.allCases {
                view.configure(selection: page, dark: page == .history, reduceMotion: true)
                #expect(!view.isAnimating)
                #expect(!view.isCarving)
            }
            view.configure(selection: .settings, dark: true, reduceMotion: false)
            #expect(view.isAnimating)
            #expect(!view.isCarving)
        }
    }

    @Test func onboardingUsesTheSameSceneAndHonoursReducedMotion() {
        withScene { _, view in
            for stage in OnboardingStage.allCases {
                view.configure(location: .onboarding(stage), dark: true, reduceMotion: false, highContrast: false)
                #expect(view.isAnimating)
                #expect(view.isCarving)
                view.configure(location: .onboarding(stage), dark: false, reduceMotion: true, highContrast: true)
                #expect(!view.isAnimating)
                #expect(!view.isCarving)
            }
        }
    }

    @Test func surfHiddenOrDetachedViewsNeverQueueMovement() {
        withScene { window, view in
            view.configure(selection: .dashboard, dark: true, reduceMotion: false)
            #expect(view.isCarving)
            window.setExposed(false)
            #expect(!view.isAnimating)
            #expect(!view.isCarving)
            view.configure(selection: .history, dark: false, reduceMotion: false)
            #expect(!view.isAnimating)
            window.setExposed(true)
            #expect(view.isAnimating)
            #expect(!view.isCarving)
            view.isHidden = true
            #expect(!view.isAnimating)
            view.isHidden = false
            #expect(view.isAnimating)
            view.removeFromSuperview()
            window.setExposed(true)
            #expect(!view.isAnimating)
        }
    }

    @Test func appearanceAndPreviewKeepOneRideInTheOriginalWindow() throws {
        try withScene { window, view in
            let stage = try #require(view.layer?.sublayers?.first)
            let original = try #require(stage.sublayers?.first)
            for night in [true, false, true] {
                view.configure(location: .workspace(.models), dark: night, reduceMotion: false,
                               highContrast: false, unobstructed: night)
                #expect(view.window === window)
                #expect(stage.sublayers?.count == 2)
                #expect(stage.sublayers?.first === original)
                #expect(view.isAnimating)
            }
            window.setExposed(false)
            #expect(!hasMotion(stage))
            window.setExposed(true)
            #expect(view.isAnimating && !view.isCarving)
            #expect(stage.sublayers?.first === original)
        }
    }

    @Test func surfRespectsReduceMotionDuringPreviewAndSetup() throws {
        try withScene { _, view in
            let stage = try #require(view.layer?.sublayers?.first)
            view.configure(location: .workspace(.audio), dark: false, reduceMotion: false,
                           highContrast: true, unobstructed: true)
            #expect(view.isAnimating && hasMotion(stage))
            #expect(stage.sublayers?.last?.isHidden == true)
            #expect(view.hitTest(CGPoint(x: 65, y: 12)) == nil)
            view.configure(location: .workspace(.audio), dark: true, reduceMotion: true,
                           highContrast: true)
            #expect(stage.sublayers?.last?.isHidden == false)
            #expect(!view.isAnimating && !hasMotion(stage))
            for step in OnboardingStage.allCases {
                view.configure(location: .onboarding(step), dark: false, reduceMotion: true,
                               highContrast: false)
                #expect(!hasMotion(stage))
            }
        }
    }

    @Test func appearanceAndReadingLightDissolvesCancelWhenMotionIsSuppressed() throws {
        try withScene { window, view in
            let stage = try #require(view.layer?.sublayers?.first)
            view.configure(location: .workspace(.history), dark: false, reduceMotion: false,
                           highContrast: false, unobstructed: true)
            let light = try #require(stage.sublayers?.last)
            #expect(light.animation(forKey: kCATransition) is CATransition)
            for night in [true, false, true] {
                view.configure(selection: .history, dark: night, reduceMotion: false)
                #expect(stage.sublayers?.count == 2)
                #expect(stage.animation(forKey: kCATransition) is CATransition)
            }
            view.configure(selection: .audio, dark: true, reduceMotion: true)
            #expect(!hasMotion(stage))
            view.configure(selection: .audio, dark: false, reduceMotion: false)
            view.configure(selection: .settings, dark: false, reduceMotion: false)
            window.setExposed(false)
            #expect(!hasMotion(stage))
        }
    }

    // Ethan saw a “shadow” in Settings that other pages don't have. Check the colours
    // really drawn. Audio and increased contrast must keep their own reading light.
    @Test func settingsKeepsTheOceanAsClearAsOtherPages() throws {
        try withScene { _, view in
            let stage = try #require(view.layer?.sublayers?.first)
            let light = try #require(stage.sublayers?.last as? CAGradientLayer)
            @MainActor func shade(_ page: ViewType, dark: Bool, highContrast: Bool = false) throws -> CGFloat {
                view.configure(selection: page, dark: dark, reduceMotion: true, highContrast: highContrast)
                let colors = try #require(light.colors as? [CGColor])
                return try #require(colors.map { $0.alpha }.max())
            }
            for dark in [false, true] {
                let settings = try shade(.settings, dark: dark), history = try shade(.history, dark: dark)
                let audio = try shade(.audio, dark: dark)
                let contrast = try shade(.settings, dark: dark, highContrast: true)
                #expect(settings == 0 && history == 0)
                #expect(audio > 0.7 && contrast > 0.9)
            }
        }
    }

    @Test func astraWavesKeepTheirPhaseDuringNavigationAndStopWhenHidden() throws {
        func waveClips(_ layer: CALayer) -> [CAKeyframeAnimation] {
            let here = (layer.animation(forKey: "rollingWave") as? CAKeyframeAnimation).map { [$0] } ?? []
            return here + (layer.sublayers ?? []).flatMap(waveClips)
        }
        try withScene { window, view in
            let stage = try #require(view.layer?.sublayers?.first)
            let sets = waveClips(stage)
            #expect(Set(sets.map(\.duration)).count >= 2)
            #expect(sets.allSatisfy { ($0.values?.count ?? 0) > 30 })
            view.configure(selection: .dashboard, dark: false, reduceMotion: false)
            #expect(sets.map(\.beginTime) == waveClips(stage).map(\.beginTime))
            window.setExposed(false)
            #expect(waveClips(stage).isEmpty)
            window.setExposed(true)
            #expect(waveClips(stage).count == sets.count)
        }
    }

    private func moving(_ layer: CALayer, _ key: String) -> [(layer: CALayer, clip: CAKeyframeAnimation)] {
        let here = (layer.animation(forKey: key) as? CAKeyframeAnimation).map { [(layer: layer, clip: $0)] } ?? []
        return here + (layer.sublayers ?? []).flatMap { moving($0, key) }
    }

    // Ethan’s “at the very bottom of the screen or at the far end of the waves”. Judge the
    // finished picture: clips that run behind something else, or in the colour of the water
    // around them, would still look still. Only the swells are advanced, so the tide, surfer
    // and spray can't pass this for them.
    @Test func theBottomAndFarEdgesLookDifferentTwoSecondsLater() throws {
        let noon = try sky("2026-06-21T12:00:00Z")
        try withScene { window, view in
            window.setExposed(false)
            view.daylightSource = { noon }
            view.configure(location: .workspace(.history), dark: true, reduceMotion: false,
                           highContrast: false, unobstructed: true)
            window.setExposed(true)
            let scene = try #require(view.layer)
            let waves = moving(scene, "rollingWave"), foam = moving(scene, "afloat")

            func picture(after seconds: Double) throws -> NSBitmapImageRep {
                func frame(_ clip: CAKeyframeAnimation) -> Int {
                    Int(seconds / clip.duration * Double(SurfSwell.frames))
                }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                defer { CATransaction.commit() }
                for (layer, clip) in waves {
                    let paths = try #require(clip.values as? [CGPath])
                    (layer as? CAShapeLayer)?.path = paths[frame(clip)]
                }
                for (layer, clip) in foam {
                    let places = try #require(clip.values as? [NSValue])
                    layer.transform = places[frame(clip)].caTransform3DValue
                }
                let image = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 950, pixelsHigh: 768,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
                let context = try #require(NSGraphicsContext(bitmapImageRep: image))
                context.cgContext.translateBy(x: 0, y: 768)
                context.cgContext.scaleBy(x: 1, y: -1)
                scene.render(in: context.cgContext)
                if let dir = ProcessInfo.processInfo.environment["AGENTFLOW_SURF_FRAMES"] {
                    let data = try #require(image.representation(using: .png, properties: [:]))
                    let name = "surf-edges-\(Int(seconds)).png"
                    try data.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
                }
                return image
            }

            let first = try picture(after: 0), later = try picture(after: 2)
            /// The share of a strip whose colour has clearly changed.
            func changed(_ rows: Range<Int>, _ columns: Range<Int>) throws -> Double {
                let before = try #require(first.bitmapData), after = try #require(later.bitmapData)
                var count = 0
                for y in rows {
                    for x in columns {
                        let pixel = y * first.bytesPerRow + x * 4
                        for channel in pixel..<(pixel + 3) where abs(Int(before[channel]) - Int(after[channel])) > 12 {
                            count += 1
                            break
                        }
                    }
                }
                return Double(count) / Double(rows.count * columns.count)
            }
            let far = try changed(578..<620, 330..<600), bottom = try changed(730..<768, 0..<950)
            let above = try changed(0..<560, 0..<950)
            #expect(far > 0.06)
            #expect(bottom > 0.03)
            // The title, the sky and the wave behind them are left alone.
            #expect(above == 0)
        }
    }

    @Test func theNearShoulderBreaksAndDrawsBackWithoutSlidingTheTrough() throws {
        try withScene { window, view in
            let scene = try #require(view.layer)
            let wash = try #require(moving(scene, "wash").first?.clip)
            let values = try #require(wash.values as? [NSValue])
            let frames = values.map { CATransform3DGetAffineTransform($0.caTransform3DValue) }
            #expect(wash.duration == SurfSwell.near.period)
            #expect(frames.first == frames.last)
            let trough = CGPoint(x: 290, y: 732)
            let lip = CGPoint(x: 820, y: 545)
            let crest = frames.map { lip.applying($0) }
            #expect(crest.contains { $0.x < lip.x - 9 })
            #expect(crest.contains { $0.x > lip.x + 9 })
            #expect(crest.contains { $0.y < lip.y - 7 })
            #expect(frames.allSatisfy { abs(trough.applying($0).x - trough.x) < 0.01 })
            #expect(frames.allSatisfy { abs(trough.applying($0).y - trough.y) < 0.01 })
            window.setExposed(false)
            #expect(moving(scene, "wash").isEmpty)
        }
    }

    @Test func theNearSwellKeepsItsEdgeInsideEveryWindow() throws {
        try withScene { _, view in
            let scene = try #require(view.layer)
            let art = try #require(scene.sublayers?.first)
            let tide = try #require(moving(scene, "sets").first?.clip.values as? [NSValue])
            // Crests reach 1.24 of a swell's height and troughs 0.76.
            let near = SurfSwell.near
            // The near edge follows the bank. Check its lowest point, even at high tide.
            let bank = try #require((0...950).map { near.restHeight(CGFloat($0)) }.max())
            let trough = bank + 0.76 * near.height
            let lows = tide.map { value -> CGFloat in
                let lift = value.caTransform3DValue
                return lift.m42 + lift.m22 * trough
            }
            let lowest = try #require(lows.max())
            for size in [NSSize(width: 760, height: 584), NSSize(width: 950, height: 730),
                         NSSize(width: 1800, height: 700), NSSize(width: 900, height: 1300)] {
                view.setFrameSize(size)
                view.needsLayout = true
                view.layoutSubtreeIfNeeded()
                let top = art.position.y, scale = art.affineTransform().d
                #expect(top + scale * lowest < size.height)
                #expect(top + scale * SurfSwell.horizon.baseline > size.height * 0.2)
            }
        }
    }

    @Test func sprayDropsReturnToTheWaterAtDifferentTimes() throws {
        let impact = SurfImpact.ride.first(where: \.landing)
        let jets = try #require(impact).flights()
        #expect(jets.contains { $0.reach < 0 } && jets.contains { $0.reach > 0 })
        let times = jets.map { $0.delay + $0.duration }
        #expect((times.max() ?? 0) - (times.min() ?? 0) > 0.25)
        for jet in jets {
            let crest = jet.point(0.5)
            let landing = jet.point(1)
            #expect(jet.point(0) == .zero)
            #expect(abs(crest.y - crest.x * jet.slope + jet.height) < 0.001)
            #expect(abs(landing.y - landing.x * jet.slope) < 0.001)
            #expect(abs(landing.x - jet.reach) < 0.001)
            #expect(abs(crest.x) > abs(landing.x) / 2)
        }
    }

    @Test func splashPathsInterpolateThroughTakeoffLandingAndTheLapSeam() throws {
        func elements(_ path: CGPath) -> [CGPathElementType] {
            var result = [CGPathElementType]()
            path.applyWithBlock { result.append($0.pointee.type) }
            return result
        }
        func clips(_ layer: CALayer, _ key: String) -> [CAKeyframeAnimation] {
            let here = (layer.animation(forKey: key) as? CAKeyframeAnimation).map { [$0] } ?? []
            return here + (layer.sublayers ?? []).flatMap { clips($0, key) }
        }
        try withScene { window, view in
            let scene = try #require(view.layer)
            let rider = try #require(clips(scene, "line").first)
            let jets = clips(scene, "breaking")
            #expect(jets.count == 3 * SurfImpact.ride.count)
            let wet = try #require(clips(scene, "wet").first?.values as? [NSNumber])
            #expect(wet.contains(0) && wet.contains(1))
            for jet in jets {
                #expect(jet.duration == rider.duration && jet.beginTime == rider.beginTime)
                let paths = try #require(jet.values as? [CGPath])
                let first = try #require(paths.first)
                #expect(first == paths.last)
                let pattern = elements(first)
                let continuous = paths.allSatisfy { elements($0) == pattern }
                #expect(!pattern.isEmpty && continuous)
                #expect(paths.contains { $0.boundingBoxOfPath.height > 20 })
            }
            view.configure(selection: .settings, dark: true, reduceMotion: false)
            #expect(clips(scene, "breaking").map(\.beginTime) == jets.map(\.beginTime))
            window.setExposed(false)
            #expect(!hasMotion(scene))
            window.setExposed(true)
            #expect(clips(scene, "breaking").count == jets.count)
            view.configure(selection: .history, dark: false, reduceMotion: true)
            #expect(!hasMotion(scene))
        }
    }

    @Test func breakingWaveLoopsWithoutChangingItsPathTopology() throws {
        let frames = (0...BreakerFrame.samples).map {
            BreakerFrame(phase: CGFloat($0 % BreakerFrame.samples) / CGFloat(BreakerFrame.samples))
        }
        func elements(_ path: CGPath) -> [CGPathElementType] {
            var result: [CGPathElementType] = []
            path.applyWithBlock { result.append($0.pointee.type) }
            return result
        }
        for key in [\BreakerFrame.sheet, \.foam, \.lace, \.spray, \.streaks, \.wash] {
            let first = frames[0][keyPath: key]
            let expected = elements(first)
            #expect(first == frames[BreakerFrame.samples][keyPath: key])
            #expect(first != frames[41][keyPath: key])
            #expect(!expected.isEmpty)
            #expect(frames.allSatisfy { elements($0[keyPath: key]) == expected })
        }
        let heights = frames.map { $0.sheet.boundingBoxOfPath.maxY }
        #expect((heights.max() ?? 0) - (heights.min() ?? 0) > 45)
    }

    @Test func loadingDotsRollInSequenceAndRestWhenHiddenOrReduced() throws {
        try withScene { window, view in
            let dots = ProcessingDotsView(frame: CGRect(x: 5, y: 5, width: 23, height: 3))
            view.addSubview(dots)
            dots.configure(tint: NSColor.white.cgColor, interval: 0.18)
            let layers = try #require(dots.layer?.sublayers)
            let phases = layers.compactMap { $0.animation(forKey: "progress")?.beginTime }
            #expect(phases.count == 5)
            for (a, b) in zip(phases, phases.dropFirst()) { #expect(abs(b - a - 0.18) < 0.001) }
            window.setExposed(false)
            #expect(layers.allSatisfy { $0.animation(forKey: "progress") == nil })
            window.setExposed(true)
            #expect(layers.allSatisfy { $0.animation(forKey: "progress") != nil })
            dots.configure(tint: NSColor.white.cgColor, interval: nil)
            #expect(layers.allSatisfy { $0.animation(forKey: "progress") == nil && $0.opacity > 0 })
            #expect(dots.hitTest(.zero) == nil)
        }
    }

    @Test func playbackWaveFollowsOnlyNearbyBars() {
        let pitch: CGFloat = 4
        for index in [0, 44, 139, 199] {
            let x = 3.75 + CGFloat(index) * pitch
            #expect(WaveformBar.lift(at: index, pitch: pitch, hoverX: x) == 1)
            #expect(WaveformBar.lift(at: index, pitch: pitch, hoverX: x + 11) == 0.5)
            #expect(WaveformBar.lift(at: index, pitch: pitch, hoverX: x - 22) == 0)
            #expect(WaveformBar.lift(at: index, pitch: pitch, hoverX: nil) == 0)
        }
    }

    @Test func titleAndAppIconFitBesideThePreviewButton() {
        let host = NSHostingView(rootView: AstraWordmark())
        let size = host.fittingSize
        // At the design scale the icon is 40pt with an 8pt gap. Keep the
        // full name and the 30pt preview button inside the 220pt sidebar.
        #expect(size.width > 40 + 8 + 90)
        #expect(size.width + 9 + 30 <= 220)
        #expect(size.height <= AppSidebar.headerHeight)
    }

    @Test func titleWavesStopWhileHiddenAndWhenMotionIsReduced() throws {
        try withScene { window, scene in
            let header = TitleSwellView(frame: NSRect(x: 0, y: 0, width: 190, height: 10))
            scene.addSubview(header)
            header.configure(strong: true, moving: true)
            header.layoutSubtreeIfNeeded()
            let layer = try #require(header.layer)
            #expect(hasMotion(layer))
            window.setExposed(false)
            #expect(!hasMotion(layer))
            window.setExposed(true)
            #expect(hasMotion(layer))
            header.configure(strong: true, moving: false)
            #expect(!hasMotion(layer))
            header.configure(strong: false, moving: true)
            header.layoutSubtreeIfNeeded()
            let lines = try #require(layer.sublayers)
            let speeds = lines.compactMap { $0.animation(forKey: "title.swell")?.duration }
            #expect(Set(speeds).count == 2)
        }
    }

    @Test func olderBackupWithRetiredAppearanceDecodesWithoutRestoringIt() throws {
        for json in ["{}", #"{"surfStyle":"Fable"}"#] {
            let backup = try JSONDecoder().decode(GeneralBackup.self, from: Data(json.utf8))
            let encoded = try JSONEncoder().encode(backup)
            let fields = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            #expect(fields["surfStyle"] == nil)
        }
    }

    private func hasMotion(_ layer: CALayer) -> Bool {
        !(layer.animationKeys() ?? []).isEmpty || (layer.sublayers ?? []).contains { hasMotion($0) }
    }
}
