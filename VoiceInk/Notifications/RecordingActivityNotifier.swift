import Foundation

/// Publishes the existing YouTube bridge notifications at the accepted Start/Stop.
/// The names are shared with the companion's VoiceInkRecordingNotification. They
/// represent browser playback ownership, independently of Core Audio, the real
/// microphone tail, Spotify and Codex Voice. Capture pause/resume emits neither.
@MainActor
final class RecordingActivityNotifier {
    private var owner: UUID?
    private let post: (Notification.Name) -> Void

    init(post: @escaping (Notification.Name) -> Void = { name in
        DistributedNotificationCenter.default().postNotificationName(
            name, object: nil, userInfo: nil, deliverImmediately: true
        )
    }) {
        self.post = post
    }

    func begin(for owner: UUID) {
        let needsPause = self.owner == nil
        self.owner = owner
        // A new recording can inherit an outstanding pause without increasing
        // the bridge's dictation depth. The retired owner can no longer release it.
        if needsPause {
            post(Notification.Name("com.ethansk.voiceink.recordingStarted"))
        }
    }

    func finish(for owner: UUID, disposition: RecordingStopPlaybackDisposition = .restoreOwnedPlayback) {
        guard self.owner == owner else { return }
        self.owner = nil
        switch disposition {
        case .restoreOwnedPlayback:
            post(Notification.Name("com.ethansk.voiceink.recordingStopped"))
        case .preserveCurrentPlayback:
            // Preserve playback by clearing the pause without playing the tab.
            post(Notification.Name("com.ethansk.voiceink.recordingStoppedPreservingPlayback"))
        }
    }
}
