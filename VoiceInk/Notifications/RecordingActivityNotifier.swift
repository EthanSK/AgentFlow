import Foundation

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
