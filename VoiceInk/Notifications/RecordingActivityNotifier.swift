import AppKit
import Combine
import Foundation

/// Ethan's Stop/Enter handoff to Model Bar. Capture end alone is ambiguous
/// (Cancel and device failure also end capture). Send no text, key codes,
/// selection, app or destination. A newer gesture during the real microphone
/// tail supersedes the request. The observer can never hold up delivery.
struct PrimaryFinishActivity {
    static let name = Notification.Name("com.ethansk.agentflow.primaryFinishing.v1")
    private let keys: UInt32
    private let presses: UInt32

    private static var keyCount: UInt32 {
        CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
    }
    private static var pressCount: UInt32 {
        [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown].reduce(UInt32(0)) {
            $0 &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: $1)
        }
    }

    @MainActor
    init?(session: RecordingSession, destination: RecordingPasteDestination) {
        guard destination == .primaryCurrentInput, session.completionDisposition == .normalDelivery,
              session.liveRecordingState == .recording, session.useCase == .newSession,
              !session.shouldCancel, !session.skipPostProcessing,
              session.codexSendCapture == nil, session.codexRoute == nil else { return nil }
        keys = Self.keyCount
        presses = Self.pressCount
    }

    func notification(now: TimeInterval) -> Notification {
        Notification(name: Self.name, object: nil, userInfo: [
            "version": 1, "providerPid": Int(ProcessInfo.processInfo.processIdentifier),
            "uptime": now, "keys": Int(keys), "presses": Int(presses)
        ])
    }

    func publish() {
        guard keys == Self.keyCount, presses == Self.pressCount else { return }
        let note = notification(now: ProcessInfo.processInfo.systemUptime)
        DistributedNotificationCenter.default().postNotificationName(
            note.name, object: nil, userInfo: note.userInfo, deliverImmediately: true)
    }
}

/// Publishes the existing YouTube bridge notifications at the accepted Start/Stop.
/// The names are shared with the companion's VoiceInkRecordingNotification.
/// The focus helper ignores browser-only edges and uses the separate capture
/// edges to protect the real microphone tail. Microphone pause/resume changes neither.
@MainActor
final class RecordingActivityNotifier {
    private var owner: UUID?
    private let post: (Notification.Name, String?) -> Void
    private static let browserPlaybackObject = "agent-flow-browser-playback"
    private static let preservePlaybackObject = "preserve-playback"

    init(post: @escaping (Notification.Name, String?) -> Void = { name, object in
        DistributedNotificationCenter.default().postNotificationName(
            name, object: object, userInfo: nil, deliverImmediately: true
        )
    }) {
        self.post = post
    }

    func beginVideoPause(for owner: UUID) {
        let needsPause = self.owner == nil
        self.owner = owner
        // A new recording can inherit an outstanding pause without increasing
        // the bridge's dictation depth. The retired owner can no longer release it.
        if needsPause {
            post(Notification.Name("com.ethansk.voiceink.recordingStarted"), Self.browserPlaybackObject)
        }
    }

    func finishVideoPause(for owner: UUID, disposition: RecordingStopPlaybackDisposition = .restoreOwnedPlayback) {
        guard self.owner == owner else { return }
        self.owner = nil
        switch disposition {
        case .restoreOwnedPlayback:
            post(Notification.Name("com.ethansk.voiceink.recordingStopped"), Self.browserPlaybackObject)
        case .preserveCurrentPlayback:
            // Preserve playback by clearing the pause without playing the tab.
            post(Notification.Name("com.ethansk.voiceink.recordingStoppedPreservingPlayback"), Self.browserPlaybackObject)
        }
    }

    func captureStarted() {
        post(Notification.Name("com.ethansk.voiceink.recordingCaptureStarted.v1"), nil)
    }

    func captureStopped(disposition: RecordingStopPlaybackDisposition) {
        post(
            Notification.Name("com.ethansk.voiceink.recordingCaptureStopped.v1"),
            disposition == .preserveCurrentPlayback ? Self.preservePlaybackObject : nil
        )
    }
}

/// Ethan's Magic Wand red pulse follows the recording rainbow. One clock
/// belongs to the engine, independent of how many displays mirror its card.
/// This local signal contains only the visible rate. It can't start or stop
/// anything, identify a session or expose audio, text or individual edits.
@MainActor
final class RecorderOutlineSpeedRelay {
    static let name = Notification.Name("com.ethansk.voiceink.recordingOutlineSpeed.v1")
    static let interval: TimeInterval = 0.25

    private let defaults: UserDefaults
    private let ticks: AnyPublisher<Date, Never>
    private let reduceMotion: () -> Bool
    private let send: (Notification) -> Void
    private weak var current: RecordingSession?
    private var subscription: AnyCancellable?

    init(defaults: UserDefaults = .standard, ticks: AnyPublisher<Date, Never>? = nil,
         reduceMotion: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
         send: @escaping (Notification) -> Void = { note in
             DistributedNotificationCenter.default().postNotificationName(
                 note.name, object: nil, userInfo: note.userInfo, deliverImmediately: true)
         }) {
        self.defaults = defaults
        self.reduceMotion = reduceMotion
        // A cold publisher. No active subscription, no timer or wakeups.
        self.ticks = ticks ?? Timer.publish(every: Self.interval, on: .main, in: .common)
            .autoconnect().eraseToAnyPublisher()
        self.send = send
    }

    private func eligible(_ session: RecordingSession) -> Bool {
        session.phase == .recording && session.liveRecordingState == .recording
            && !session.microphoneOff && !session.captureFinishRequested && !session.shouldCancel
    }

    func follow(_ session: RecordingSession?) {
        guard let session, eligible(session) else {
            subscription = nil
            current = nil
            return
        }
        guard current !== session else { return }
        subscription = nil
        current = session
        subscription = ticks.sink { [weak self, weak session] date in
            guard let self, self.current === session else { return }
            // Stop can be accepted before the microphone tail ends and before
            // the next derived-state update. Never send a processing speed.
            guard let session, self.eligible(session) else {
                self.follow(nil)
                return
            }
            // Reduce Motion freezes the visible phase. Let the receiver use
            // its ordinary fallback rather than conveying a moving outline.
            guard let activity = session.outlineActivity, !self.reduceMotion(),
                  self.defaults.bool(forKey: RecorderCaptureOutlinePreference.preferenceKey) else { return }
            let crazy = self.defaults.bool(forKey: RecorderOutlineCrazyModePreference.key)
            let rate = activity.lapsPerSecond(at: date, crazyModeEnabled: crazy)
            guard rate.isFinite, rate > 0 else { return }
            self.send(Notification(name: Self.name, object: nil,
                                   userInfo: ["lapsPerSecond": NSNumber(value: rate)]))
        }
    }
}

/// Ethan’s Wand brightness follows speech volume. Only send the meter scale,
/// locally, while the Receiver is running. A distributed notification is visible
/// to other observers in this login session. Never include samples or IDs.
/// — GPT-6.3 Astra
@MainActor
final class WandRecordingLevelRelay {
    static let name = Notification.Name("com.ethansk.voiceink.recordingLevel.v1")
    private weak var session: RecordingSession?
    private var nextSend: TimeInterval?
    private var receiver: NSRunningApplication?
    private var nextLookup: TimeInterval = 0
    private let receiverAvailable: (() -> Bool)?
    private let send: (Notification) -> Void

    init(receiverAvailable: (() -> Bool)? = nil,
         send: @escaping (Notification) -> Void = { note in
             DistributedNotificationCenter.default().postNotificationName(
                 note.name, object: nil, userInfo: note.userInfo, deliverImmediately: true)
         }) {
        self.receiverAvailable = receiverAvailable
        self.send = send
    }

    func follow(_ active: RecordingSession?) {
        if session !== active { nextSend = nil }
        session = active
    }

    private func receiverIsRunning(at now: TimeInterval) -> Bool {
        if let receiverAvailable { return receiverAvailable() }
        if let receiver, !receiver.isTerminated { return true }
        guard now >= nextLookup else { return false }
        nextLookup = now + 1
        receiver = NSRunningApplication.runningApplications(withBundleIdentifier: "com.ethansk.wand-receiver")
            .first { !$0.isTerminated }
        return receiver != nil
    }

    /// Consume only a fresh measurement, before the display drops identical frames.
    /// Keep the cadence across 33 ms ticks, skipping missed slots after a stall.
    func observe(_ window: MicrophoneLevelWindow, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard let session, session.phase == .recording, session.liveRecordingState == .recording,
              !session.microphoneOff, !session.microphoneTransitionPending,
              !session.captureFinishRequested, !session.shouldCancel,
              window.duration > 0, window.duration.isFinite, window.rmsDecibels.isFinite,
              now.isFinite, now >= (nextSend ?? now) else { return }
        nextSend = max((nextSend ?? now) + 0.1, now + 0.08)
        guard receiverIsRunning(at: now) else { return }
        let level = MicrophoneLevelScale.displayLevel(forDecibels: window.rmsDecibels)
        send(Notification(name: Self.name, object: nil, userInfo: ["level": NSNumber(value: level)]))
    }
}
