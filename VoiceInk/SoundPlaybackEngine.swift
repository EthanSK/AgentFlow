import Foundation
@preconcurrency import AVFoundation
import os

final class SoundPlaybackEngine: @unchecked Sendable {
    private enum Sound: String {
        case start
        case stop
        case esc
    }

    private let muteMarker: URL?
    private let queue: DispatchQueue
    private let ring: (AVAudioPlayer) -> Bool
    private let gongStruck: @Sendable (String) -> Void
    private let recordings: RecordingSoundPlayer
    private let gongs: GongRoomPlayer
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "SoundPlaybackEngine")

    // The serial playback queue owns this snapshot alongside its prepared players.
    private var useStartPicks = true
    private var useStopPicks = true
    private var startSound: AVAudioPlayer?
    private var stopSound: AVAudioPlayer?
    private var escSound: AVAudioPlayer?
    private var customStartSound: AVAudioPlayer?
    private var customStopSound: AVAudioPlayer?
    /// A player stops as soon as nothing holds it, so keep the one each role is playing.
    private var fitted: [Sound: AVAudioPlayer] = [:]

    /// Only the already rendered sound effect, never mic audio. A late Won't paste can
    /// belong to a different recording from the latest Start. — GPT-6.3 Astra
    private struct Opening {
        let recording: URL
        let audio: Data
        let volume: Float
        let fade: Bool
    }
    private var openings: [Opening] = []
    // A Won't paste replay yields to the next accepted sound, including a preview
    // or a fallback. A refused play must never cut it off. Only used on queue.
    // Found by Claude Opus 5.6 and Fable 5.2, fixed by GPT-6.3 Astra.
    private final class Replay {
        var player: AVAudioPlayer?
    }
    private let replay = Replay()

    private func remember(_ player: AVAudioPlayer?, for recording: URL?, fade: Bool = false) {
        guard let recording, let player, let audio = player.data, audio.count <= 4_000_000 else { return }
        openings.removeAll { $0.recording == recording }
        if openings.count == 8 { openings.removeFirst() }
        openings.append(Opening(recording: recording, audio: audio, volume: player.volume, fade: fade))
    }

    private func repeatOpening(for recording: URL) -> Bool {
        guard let index = openings.firstIndex(where: { $0.recording == recording }) else { return false }
        let opening = openings.remove(at: index)
        guard let player = try? AVAudioPlayer(data: opening.audio) else { return false }
        player.volume = opening.volume
        guard ring(player) else { return false }
        replay.player = player
        if let start = recordings.openingPlayer, start.isPlaying, start.data == opening.audio {
            start.stop()
        }
        recordings.fadeLongSound(start: false)
        gongs.fadeForReplay()
        if opening.fade {
            queue.asyncAfter(deadline: .now() + GongRoomPlayer.startRing) { [weak player] in
                player?.setVolume(0, fadeDuration: GongRoomPlayer.startFade)
            }
            queue.asyncAfter(deadline: .now() + GongRoomPlayer.startLimit) { [weak player] in player?.stop() }
        }
        logger.notice("cue start replay accepted for clipboard-only completion")
        diagnose(.start, length: nil, outcome: "opening replay accepted", seconds: player.duration)
        return true
    }

    /// Tests pass their own queue and `ring` to follow each sound without playing it. — Claude Opus 5.6
    init(
        queue: DispatchQueue = DispatchQueue(label: "com.prakashjoshipax.voiceink.soundPlayback", qos: .userInitiated),
        muteMarker: URL? = nil,
        ring: @escaping (AVAudioPlayer) -> Bool = { $0.play() },
        gongStruck: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.muteMarker = muteMarker
        self.queue = queue
        let play: (AVAudioPlayer) -> Bool = { [replay] player in
            guard ring(player) else { return false }
            replay.player?.stop()
            replay.player = nil
            return true
        }
        self.ring = play
        self.gongStruck = gongStruck
        recordings = RecordingSoundPlayer(queue: queue, ring: play)
        gongs = GongRoomPlayer(queue: queue, ring: play)
    }

    func setup(
        defaultStartURL: URL?,
        defaultStopURL: URL?,
        defaultEscURL: URL?,
        customStartURL: URL?,
        customStopURL: URL?,
        gongRoom: GongRoomLibrary? = nil,
        recordingSounds: RecordingSoundPlan? = nil,
        usePicksAndGongs: Bool = true,
        useStartPicks: Bool = true, useStopPicks: Bool = true,
        startLength: @escaping SoundLengths.Lookup = { nil }
    ) {
        queue.async { [weak self] in
            guard let self else { return }

            self.startSound = self.makePlayer(from: defaultStartURL, volume: 0.4)
            self.stopSound = self.makePlayer(from: defaultStopURL, volume: 0.4)
            self.escSound = self.makePlayer(from: defaultEscURL, volume: 0.3)
            // Keep the usual sounds loaded with Gong Room on. They step in if it goes missing.
            self.reloadCustomSoundsOnQueue(startURL: customStartURL, stopURL: customStopURL)
            // Never replay an old choice or volume after a settings change.
            self.openings.removeAll()
            self.useStartPicks = usePicksAndGongs && useStartPicks
            self.useStopPicks = usePicksAndGongs && useStopPicks
            let plan = usePicksAndGongs ? recordingSounds : nil
            self.recordings.prepare(plan, startLength: usePicksAndGongs ? startLength() : nil)
            self.gongs.varyPitch = plan?.varyPitch ?? false
            self.gongs.prepare(from: usePicksAndGongs ? gongRoom : nil)
        }
    }

    func reloadCustomSounds(startURL: URL?, stopURL: URL?) {
        queue.async { [weak self] in
            self?.reloadCustomSoundsOnQueue(startURL: startURL, stopURL: stopURL)
        }
    }

    func previewRecordingSound(_ url: URL, selection: RecordingSoundSelection, gongCents: Int?, upper: Int? = nil,
                               ended: @escaping @Sendable (Bool) -> Void = { _ in }) {
        queue.async { [weak self] in
            self?.recordings.audition(url, selection: selection, gongCents: gongCents, upper: upper, ended: ended)
        }
    }

    func stopSoundPreview() {
        queue.async { [weak self] in self?.recordings.stopPreview() }
    }

    func prepareStartSound(length: @escaping SoundLengths.Lookup) {
        queue.async { [weak self] in
            guard let self, self.useStartPicks else { return }
            self.recordings.prepareStart(length: length())
        }
    }

    func playStartSound(gongRoom: GongRoomLibrary? = nil, recording: URL? = nil, preview: Bool = false,
                        length: @escaping SoundLengths.Lookup = { nil }) {
        play(.start, gongRoom: gongRoom, opening: recording, preview: preview, length: length)
    }

    func playWontPasteSound(for recording: URL, gongRoom: GongRoomLibrary? = nil,
                            length: @escaping SoundLengths.Lookup = { nil }) {
        play(.start, gongRoom: gongRoom, replay: recording, length: length)
    }

    func playStopSound(gongRoom: GongRoomLibrary? = nil, preview: Bool = false,
                       length: @escaping SoundLengths.Lookup = { nil }) {
        play(.stop, gongRoom: gongRoom, preview: preview, length: length)
    }

    func playEscSound() {
        play(.esc)
    }

    /// Previews a gong from Extensions. It rings out in full and never falls back to
    /// another sound, because someone asked to hear a gong. — Claude Opus 5.6
    func strikeGong(from gongRoom: GongRoomLibrary, id: String? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
            self.recordings.stopPreview()
            if case .struck(let name) = self.gongs.strike(from: gongRoom, beforeSpeech: false, id: id) {
                self.gongStruck(name)
            }
        }
    }

    private func reloadCustomSoundsOnQueue(startURL: URL?, stopURL: URL?) {
        if customStartSound?.isPlaying == true {
            customStartSound?.stop()
        }
        if customStopSound?.isPlaying == true {
            customStopSound?.stop()
        }

        customStartSound = makePlayer(from: startURL, volume: 0.4)
        customStopSound = makePlayer(from: stopURL, volume: 0.4)
    }

    private func play(_ sound: Sound, gongRoom: GongRoomLibrary? = nil,
                      opening: URL? = nil, replay: URL? = nil, preview: Bool = false,
                      length lookup: @escaping SoundLengths.Lookup = { nil }) {
        queue.async { [weak self] in
            guard let self else { return }

            // Check after queueing and before every fallback, including Won’t paste.
            // Deliberate Test and picker previews stay audible. — GPT-6.3 Astra
            if !preview, let marker = self.muteMarker, FileManager.default.fileExists(atPath: marker.path) { return }

            // AVAudioPlayer can confirm accepting playback, never audibility.
            // Never log the chosen clip, file path or recording contents.
            self.recordings.stopPreview()
            // Missing or invalidated opening (including a file-based custom sound):
            // honour the current Start configuration, never substitute Stop.
            if let replay, self.repeatOpening(for: replay) { return }
            let role = sound.rawValue
            // Off plays the original Audio Settings cues at their natural length.
            // Keep explicit previews and the separate Codex send sound independent. — GPT-6.3 Astra
            let usePicks = sound == .start ? self.useStartPicks : self.useStopPicks
            let length = usePicks ? lookup() : nil
            if sound != .esc {
                switch self.recordings.play(start: sound == .start, length: length) {
                case .accepted:
                    self.remember(self.recordings.openingPlayer, for: opening,
                                  fade: self.recordings.openingNeedsFade)
                    self.logger.notice("cue \(role, privacy: .public) selection accepted")
                    self.diagnose(sound, length: length, outcome: "selection accepted",
                                  seconds: self.recordings.playingDuration(start: sound == .start))
                    return
                case .silent:
                    self.logger.info("cue \(role, privacy: .public) volume zero")
                    self.diagnose(sound, length: length, outcome: "volume zero")
                    return
                case .unavailable:
                    self.logger.error("cue \(role, privacy: .public) selection unavailable, trying fallback")
                case .unselected:
                    break
                }
            }
            if usePicks, let gongRoom {
                switch self.gongs.strike(from: gongRoom, beforeSpeech: sound == .start, length: length) {
                case .struck(let name):
                    if let opening, let player = self.gongs.ringing {
                        self.remember(player, for: opening, fade: GongRoomPlayer.needsStartFade(player, length: length))
                    }
                    self.logger.notice("cue \(role, privacy: .public) gong accepted")
                    self.gongStruck(name)
                    self.diagnose(sound, length: length, outcome: "gong accepted", seconds: self.gongs.ringingDuration)
                    return
                case .silent:
                    self.diagnose(sound, length: length, outcome: "gong silent")
                    return
                case .unavailable:
                    break
                }
            }

            let custom: AVAudioPlayer?
            let standard: AVAudioPlayer?
            switch sound {
            case .start:
                (custom, standard) = (self.customStartSound, self.startSound)
            case .stop:
                (custom, standard) = (self.customStopSound, self.stopSound)
            case .esc:
                (custom, standard) = (nil, self.escSound)
            }

            for player in [custom, standard].compactMap({ $0 }) {
                // Someone's own sound follows the same rule as a chosen one. If it can't be
                // fitted, the original plays. — Claude Opus 5.6
                let shaped = length.flatMap { self.fit(player, to: $0) }
                if shaped == nil, player.currentTime != 0 { player.currentTime = 0 }
                if self.ring(shaped ?? player) {
                    // Only a sound that was accepted may cut off the last one.
                    if shaped != nil, player.isPlaying { player.stop() }
                    self.fitted[sound] = shaped
                    self.remember(shaped, for: opening)
                    self.logger.notice("cue \(role, privacy: .public) audio setting accepted")
                    self.diagnose(sound, length: length, outcome: "audio setting accepted",
                                  seconds: (shaped ?? player).duration)
                    return
                }
                self.logger.error("cue \(role, privacy: .public) player declined")
            }
            self.logger.error("cue \(role, privacy: .public) no playback started")
            self.diagnose(sound, length: length, outcome: "unavailable")
        }
    }

    /// Optional local diagnostics follow acceptance and never block starting the sound.
    /// LogExporter owns their deadline, storage and clearing. — GPT-6.1 Sol
    private func diagnose(_ sound: Sound, length: SoundLength?, outcome: String, seconds: Double? = nil) {
        let role = sound.rawValue, place = length?.place
        Task { @MainActor in
            LogExporter.shared.recordSound(role: role, place: place, outcome: outcome, seconds: seconds)
        }
    }

    private func fit(_ player: AVAudioPlayer, to length: SoundLength) -> AVAudioPlayer? {
        guard let url = player.url, let wav = try? SoundShaper.wav(from: url, as: .cue, for: length),
              let shaped = try? AVAudioPlayer(data: wav) else { return nil }
        shaped.volume = player.volume
        return shaped
    }

    private func makePlayer(from url: URL?, volume: Float) -> AVAudioPlayer? {
        guard let url else { return nil }

        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.volume = volume
            player.prepareToPlay()
            return player
        } catch {
            logger.error("Failed to load sound, error code \((error as NSError).code, privacy: .public)")
            return nil
        }
    }
}
