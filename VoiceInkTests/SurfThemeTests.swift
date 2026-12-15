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

    @Test func changingArtistRetiresThePreviousRideWithoutReplacingTheWindow() throws {
        try withScene { window, view in
            let stage = try #require(view.layer?.sublayers?.first)
            let original = try #require(stage.sublayers?.first)
            #expect(view.style == .astra)
            view.configure(selection: .models, dark: true, reduceMotion: false)
            #expect(view.isCarving)
            view.configure(selection: .models, dark: true, reduceMotion: false, style: .fable)
            #expect(view.style == .fable)
            #expect(view.window === window)
            #expect(view.isAnimating && !view.isCarving)
            #expect(original.superlayer == nil)
            #expect(!hasMotion(original))
            let current = try #require(stage.sublayers?.first)
            view.configure(selection: .models, dark: false, reduceMotion: false, style: .fable)
            #expect(stage.sublayers?.first === current)
            #expect(!view.isCarving)
            view.configure(selection: .history, dark: true, reduceMotion: false, style: .fable)
            #expect(view.isCarving)
            window.setExposed(false)
            #expect(!hasMotion(current))
            view.configure(selection: .history, dark: true, reduceMotion: false, style: .astra)
            #expect(!hasMotion(stage))
            window.setExposed(true)
            #expect(view.isAnimating && !view.isCarving)
            #expect(current.superlayer == nil)
        }
    }

    @Test func bothStylesRespectReduceMotionDuringPreviewAndSetup() throws {
        try withScene { _, view in
            let stage = try #require(view.layer?.sublayers?.first)
            for style in SurfStyle.allCases {
                view.configure(location: .workspace(.audio), dark: false, reduceMotion: false,
                               highContrast: true, style: style, unobstructed: true)
                #expect(view.isAnimating && hasMotion(stage))
                #expect(stage.sublayers?.last?.isHidden == true)
                #expect(view.hitTest(CGPoint(x: 65, y: 12)) == nil)
                view.configure(location: .workspace(.audio), dark: true, reduceMotion: true,
                               highContrast: true, style: style)
                #expect(stage.sublayers?.last?.isHidden == false)
                #expect(!view.isAnimating && !hasMotion(stage))
                for step in OnboardingStage.allCases {
                    view.configure(location: .onboarding(step), dark: false, reduceMotion: true,
                                   highContrast: false, style: style)
                    #expect(view.style == style)
                    #expect(!hasMotion(stage))
                }
            }
        }
    }

    @Test func artistAndReadingLightDissolvesCancelWhenMotionIsSuppressed() throws {
        try withScene { window, view in
            let stage = try #require(view.layer?.sublayers?.first)
            view.configure(location: .workspace(.history), dark: false, reduceMotion: false,
                           highContrast: false, unobstructed: true)
            let light = try #require(stage.sublayers?.last)
            #expect(light.animation(forKey: kCATransition) is CATransition)
            for style in [SurfStyle.fable, .astra, .fable] {
                view.configure(selection: .history, dark: false, reduceMotion: false, style: style)
                #expect(stage.sublayers?.count == 2)
                #expect(stage.animation(forKey: kCATransition) is CATransition)
            }
            view.configure(selection: .audio, dark: true, reduceMotion: true, style: .astra)
            #expect(!hasMotion(stage))
            view.configure(selection: .audio, dark: false, reduceMotion: false)
            view.configure(selection: .settings, dark: false, reduceMotion: false, style: .fable)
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

    @Test func fableHeaderStopsWhileHiddenAndBoardCancelsAnInterruptedGlide() throws {
        try withScene { window, scene in
            let header = FableSwellView(frame: NSRect(x: 0, y: 0, width: 190, height: 10))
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
            let board = FableBoardView(frame: NSRect(x: 0, y: 0, width: 200, height: 640))
            scene.addSubview(board)
            let row = NSRect(x: 8, y: 8, width: 184, height: 40)
            board.move(to: row, animated: true)
            board.move(to: row.offsetBy(dx: 0, dy: 90), animated: true)
            board.move(to: row, animated: true)
            let panel = try #require(board.layer)
            #expect(hasMotion(panel))
            board.move(to: row, animated: false)
            #expect(!hasMotion(panel))
            #expect(panel.sublayers?.first?.position.y == row.midY)
        }
    }

    @Test func surfSelectionSurvivesBackupAndOldBackupsHaveNoSelection() throws {
        let decoder = JSONDecoder()
        let old = try decoder.decode(GeneralBackup.self, from: Data("{}".utf8))
        #expect(old.surfStyle == nil)
        for style in SurfStyle.allCases {
            let json = try JSONEncoder().encode(["surfStyle": style.rawValue])
            let backup = try decoder.decode(GeneralBackup.self, from: json)
            let restored = try decoder.decode(GeneralBackup.self, from: JSONEncoder().encode(backup))
            #expect(restored.surfStyle.flatMap(SurfStyle.init(rawValue:)) == style)
        }
    }

    private func hasMotion(_ layer: CALayer) -> Bool {
        !(layer.animationKeys() ?? []).isEmpty || (layer.sublayers ?? []).contains { hasMotion($0) }
    }
}
