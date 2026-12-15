// Native layer and input behaviour for Ethan’s “wave surfing, as you're clicking
// around”. The window never appears on a user's desktop. — GPT-6.3 Astra
import AppKit
import Testing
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
}
