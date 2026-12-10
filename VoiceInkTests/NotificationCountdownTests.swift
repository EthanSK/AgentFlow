// Verify the floating error's remaining-time contract and actual multiline layout
// through the normal VoiceInk test target. — GPT-6.1 Sol
import AppKit
import SwiftUI
import Testing
@testable import VoiceInkPlusPlus

struct NotificationCountdownTests {
    @Test func hoverPreservesTheRemainingBudgetAcrossALongPause() {
        var clock = NotificationCountdownState(duration: 12)
        clock.start(at: 10)
        clock.setPaused(true, at: 13)
        #expect(clock.remaining == 9)
        #expect(clock.progress == 0.75)
        let expiredWhileHovered = clock.advance(to: 113)
        #expect(!expiredWhileHovered)
        #expect(clock.remaining == 9)
        clock.setPaused(false, at: 213)
        let expiredBeforeRemainder = clock.advance(to: 221)
        #expect(!expiredBeforeRemainder)
        #expect(clock.remaining == 1)
        let expiredAfterRemainder = clock.advance(to: 222)
        #expect(expiredAfterRemainder)
        #expect(clock.progress == 0)
    }

    @Test func repeatedHoverEventsDoNotResetOrSpendPausedTime() {
        var clock = NotificationCountdownState(duration: 12)
        clock.start(at: 0)
        clock.setPaused(true, at: 2)
        clock.setPaused(true, at: 20)
        clock.setPaused(false, at: 40)
        clock.setPaused(false, at: 41)
        #expect(clock.remaining == 9)
        clock.setPaused(true, at: 43)
        clock.setPaused(false, at: 90)
        let expiredBeforeRemainder = clock.advance(to: 96)
        #expect(!expiredBeforeRemainder)
        #expect(clock.remaining == 1)
        let expiredAfterRemainder = clock.advance(to: 97)
        #expect(expiredAfterRemainder)
    }

    @Test func lateHoverCannotResurrectAnExpiredNotification() {
        var clock = NotificationCountdownState(duration: 3)
        clock.start(at: 0)
        clock.setPaused(true, at: 4)
        #expect(clock.hasExpired)
        #expect(clock.remaining == 0)
        clock.start(at: 10)
        clock.setPaused(false, at: 20)
        #expect(clock.hasExpired && clock.progress == 0)
    }

    @Test @MainActor func oneOwnerExpiresOnceAfterHoverResumes() {
        var now: TimeInterval = 0
        var expires = 0
        let countdown = NotificationCountdown(duration: 12, now: { now },
            schedulesTimer: false, onExpired: { expires += 1 })
        countdown.start()
        now = 4
        countdown.setHovered(true)
        #expect(countdown.state.remaining == 8)
        now = 100
        countdown.tick()
        #expect(countdown.state.progress == 2.0 / 3.0)
        #expect(expires == 0)
        countdown.setHovered(false)
        now = 107
        countdown.tick()
        #expect(countdown.state.remaining == 1 && expires == 0)
        now = 108
        countdown.tick()
        countdown.tick()
        countdown.setHovered(true)
        countdown.start()
        #expect(expires == 1 && !countdown.isRunning)
    }

    @Test @MainActor func hoverBeforePresentationStartsKeepsTheFullBudget() {
        var now: TimeInterval = 0
        var expires = 0
        let countdown = NotificationCountdown(duration: 12, now: { now },
            schedulesTimer: false, onExpired: { expires += 1 })
        countdown.setHovered(true)
        countdown.start()
        now = 100
        countdown.tick()
        #expect(countdown.state.remaining == 12 && expires == 0)
        countdown.setHovered(false)
        now = 112
        countdown.tick()
        #expect(expires == 1)
    }

    @Test @MainActor func replacedCountdownCannotExpireOrRestart() {
        var now: TimeInterval = 0
        var oldExpires = 0
        var newExpires = 0
        let old = NotificationCountdown(duration: 3, now: { now },
            schedulesTimer: false, onExpired: { oldExpires += 1 })
        let replacement = NotificationCountdown(duration: 12, now: { now },
            schedulesTimer: false, onExpired: { newExpires += 1 })
        old.start()
        old.setHovered(true)
        old.invalidate()
        replacement.start()
        now = 100
        old.setHovered(false)
        old.start()
        old.tick()
        replacement.tick()
        #expect(oldExpires == 0 && newExpires == 1)
        #expect(!old.isRunning && !replacement.isRunning)
    }

    @Test @MainActor func persistentWarningNeverStartsACountdown() {
        let view = AppNotificationView(title: "Finish recording before quitting",
            type: .warning, duration: 0.01, onClose: {}, onTap: nil,
            dismissesAutomatically: false)
        #expect(!view.dismissesAutomatically && !view.countdown.isRunning)
        view.countdown.setHovered(true)
        #expect(!view.countdown.isRunning)
    }

    @Test @MainActor func longErrorRendersMoreThanTwoLinesWithoutTruncation() throws {
        let diagnostic = "Gemini transcription failed. The service returned HTTP 503 while recovering the saved recording. The original audio is still available in History. Try again after restoring the configured transcription model."
        let view = AppNotificationView(title: diagnostic, type: .error, duration: 12,
            onClose: {}, onTap: nil, actionButton: ("Try again", {}),
            secondaryActionButton: ("Copy", {}), dismissesAutomatically: false)
        let host = NSHostingView(rootView: view.frame(width: 380).preferredColorScheme(.dark))
        let size = host.fittingSize
        #expect(size.width == 380)
        #expect(size.height > 80)
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        let artifact = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentFlow-multiline-error-\(UUID().uuidString).png")
        try png.write(to: artifact, options: .atomic)
        print("MULTILINE_ERROR_FIXTURE=\(artifact.path)")
    }
}
