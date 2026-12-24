import Foundation
import SwiftUI

@MainActor
class SoundManager: ObservableObject {
    static let shared = SoundManager()

    private let playbackEngine = SoundPlaybackEngine(gongStruck: { name in
        Task { @MainActor in GongRoomExtension.shared.struck(name) }
    })

    private init() {
        setupSounds()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(reloadCustomSounds),
            name: NSNotification.Name("CustomSoundsChanged"),
            object: nil
        )
    }

    private func setupSounds() {
        let customSoundManager = CustomSoundManager.shared
        RecordingSoundLibrary.shared.refreshRoomIfNeeded()
        playbackEngine.setup(
            defaultStartURL: customSoundManager.builtInSoundURL(for: .start),
            defaultStopURL: customSoundManager.builtInSoundURL(for: .stop),
            defaultEscURL: CustomSoundManager.BuiltInSound.sound7.bundleURL,
            customStartURL: customSoundManager.getCustomSoundURL(for: .start),
            customStopURL: customSoundManager.getCustomSoundURL(for: .stop),
            gongRoom: GongRoomExtension.shared.activeLibrary,
            recordingSounds: RecordingSoundLibrary.shared.plan
        )
    }

    func previewRecordingSound(_ url: URL, selection: RecordingSoundSelection, gongCents: Int?) {
        playbackEngine.previewRecordingSound(url, selection: selection, gongCents: gongCents)
    }

    @objc private func reloadCustomSounds() {
        setupSounds()
    }

    // Gong Room only changes which start or stop sound plays. None still means none,
    // and the error sound below never becomes a gong.
    func playStartSound() {
        guard CustomSoundManager.shared.isSoundEnabled(for: .start) else { return }
        playbackEngine.playStartSound(gongRoom: GongRoomExtension.shared.activeLibrary)
    }

    func playStopSound(hasCapturedAudio: Bool = true) {
        // Ethan's "speech end sends" keep their feedback; a typing-only finish is
        // silent. Use this finished job's capture history, never the next live mic.
        guard hasCapturedAudio, CustomSoundManager.shared.isSoundEnabled(for: .stop) else { return }
        playbackEngine.playStopSound(gongRoom: GongRoomExtension.shared.activeLibrary)
    }

    func playEscSound() {
        guard CustomSoundManager.shared.hasAnyRecordingSoundEnabled else { return }
        playbackEngine.playEscSound()
    }

    /// Lets someone hear a gong in Extensions before turning Gong Room on. — Claude Opus 5.6
    func strikeGong(id: String? = nil) {
        guard let library = GongRoomExtension.shared.library else { return }
        playbackEngine.strikeGong(from: library, id: id)
    }
}
