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
