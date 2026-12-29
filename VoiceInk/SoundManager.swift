import Foundation
import SwiftUI

/// The recorder bar's “sound effects” switch also covers the Codex send gong.
/// Gong Room reads this marker even when Agent Flow is closed. No sound picks,
/// stars, or system audio settings change when the switch moves. — GPT-6.3 Astra
@MainActor
final class RecorderSoundEffects: ObservableObject {
    static let shared = RecorderSoundEffects(marker: URL.applicationSupportDirectory
        .appending(path: "AgentFlow/.sound-effects-muted"))

    private static let automaticKey = "MuteSoundEffectsWhenUndocked"
    private static let lastDockKey = "SoundEffectsLastDocked"
    private let defaults: UserDefaults
    let marker: URL
    @Published private(set) var muted: Bool
    @Published private(set) var muteWhenUndocked: Bool

    init(marker: URL, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.marker = marker
        muted = FileManager.default.fileExists(atPath: marker.path)
        muteWhenUndocked = defaults.bool(forKey: Self.automaticKey)
    }

    func setMuteWhenUndocked(_ enabled: Bool, docked: Bool?) {
        guard enabled != muteWhenUndocked else { return }
        muteWhenUndocked = enabled
        defaults.set(enabled, forKey: Self.automaticKey)
        defaults.removeObject(forKey: Self.lastDockKey)
        applyDockChange(docked)
    }

    /// Only an actual transition supersedes a manual click. Waking up, switching
    /// display resolution and relaunching on the same dock keep it. — GPT-6.3 Astra
    func applyDockChange(_ docked: Bool?) {
        guard muteWhenUndocked, let docked,
              (defaults.object(forKey: Self.lastDockKey) as? Bool) != docked else { return }
        let shouldMute = !docked
        if muted != shouldMute { toggleReportingFailure() }
        if muted == shouldMute { defaults.set(docked, forKey: Self.lastDockKey) }
    }

    func toggleReportingFailure() {
        do {
            try toggle()
        } catch {
            NotificationManager.shared.showNotification(
                title: String(localized: "Couldn’t save sound effects setting"), type: .error, playSound: false)
        }
    }

    func toggle() throws {
        if muted {
            // Never recursively remove a folder that happens to occupy the marker path.
            if unlink(marker.path) != 0 && errno != ENOENT { throw CocoaError(.fileWriteUnknown) }
        } else {
            try FileManager.default.createDirectory(at: marker.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try Data().write(to: marker, options: .atomic)
        }
        muted.toggle()
    }
}

@MainActor
class SoundManager: ObservableObject {
    static let shared = SoundManager()

    private let playbackEngine = SoundPlaybackEngine(muteMarker: RecorderSoundEffects.shared.marker, gongStruck: { name in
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
        SoundLengths.shared.refresh()
        playbackEngine.setup(
            defaultStartURL: customSoundManager.builtInSoundURL(for: .start),
            defaultStopURL: customSoundManager.builtInSoundURL(for: .stop),
            defaultEscURL: CustomSoundManager.BuiltInSound.sound7.bundleURL,
            customStartURL: customSoundManager.getCustomSoundURL(for: .start),
            customStopURL: customSoundManager.getCustomSoundURL(for: .stop),
            gongRoom: GongRoomExtension.shared.activeLibrary,
            recordingSounds: RecordingSoundLibrary.shared.plan,
            usePicksAndGongs: RecordingSoundLibrary.shared.usePicksAndGongs,
            startLength: SoundLengths.shared.start
        )
    }

    func previewRecordingSound(_ url: URL, selection: RecordingSoundSelection, gongCents: Int?, upper: Int? = nil) {
        playbackEngine.previewRecordingSound(url, selection: selection, gongCents: gongCents, upper: upper)
    }

    func compareStrikes(_ first: URL, _ second: URL, volume: Double, cents: Int,
                        change: @escaping @MainActor @Sendable (GongPreviewEvent) -> Void) {
        playbackEngine.compareStrikes(first, second, volume: volume, cents: cents) { event in
            DispatchQueue.main.async { change(event) }
        }
    }

    func stopSoundPreview() { playbackEngine.stopSoundPreview() }

    @objc private func reloadCustomSounds() {
        setupSounds()
    }

    // Gong Room only changes which start or stop sound plays. None still means none,
    // and the error sound below never becomes a gong.
    /// Test in Audio Settings plays the sound in full, like the other previews. — Claude Opus 5.6
    func playStartSound(for recording: URL? = nil, preview: Bool = false) {
        guard CustomSoundManager.shared.isSoundEnabled(for: .start) else { return }
        var length: SoundLengths.Lookup = { nil }
        if !preview { length = SoundLengths.shared.start }
        playbackEngine.playStartSound(gongRoom: GongRoomExtension.shared.activeLibrary, recording: recording, preview: preview, length: length)
    }

    /// “Won't paste” repeats this recording's Start cue. Typed-only finishes stay silent. — GPT-6.3 Astra
    func playWontPasteSound(for recording: URL, hasCapturedAudio: Bool) {
        guard hasCapturedAudio, CustomSoundManager.shared.isSoundEnabled(for: .start) else { return }
        playbackEngine.playWontPasteSound(for: recording, gongRoom: GongRoomExtension.shared.activeLibrary,
                                         length: SoundLengths.shared.start)
    }

    /// `seconds` is how long this finished recording was. Leave it out to play in full. — Claude Opus 5.6
    func playStopSound(hasCapturedAudio: Bool = true, seconds: TimeInterval = 0, preview: Bool = false) {
        // Ethan's "speech end sends" keep their feedback; a typing-only finish is
        // silent. Use this finished job's capture history, never the next live mic.
        guard hasCapturedAudio, CustomSoundManager.shared.isSoundEnabled(for: .stop) else { return }
        playbackEngine.playStopSound(gongRoom: GongRoomExtension.shared.activeLibrary, preview: preview,
                                     length: SoundLengths.shared.stop(after: seconds))
    }

    /// Call once per finished recording, even when its stop sound is off or it went
    /// straight to Codex, so the next start follows how you've been speaking. — Claude Opus 5.6
    func recordingFinished(seconds: TimeInterval) {
        SoundLengths.shared.remember(seconds)
        playbackEngine.prepareStartSound(length: SoundLengths.shared.start)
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
