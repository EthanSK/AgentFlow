import Foundation
@preconcurrency import AVFoundation
import os

final class SoundPlaybackEngine: @unchecked Sendable {
    private enum Sound {
        case start
        case stop
        case esc
    }

    private let queue: DispatchQueue
    private let ring: (AVAudioPlayer) -> Bool
    private let gongStruck: @Sendable (String) -> Void
    private let recordings: RecordingSoundPlayer
    private let gongs: GongRoomPlayer
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "SoundPlaybackEngine")

    private var startSound: AVAudioPlayer?
    private var stopSound: AVAudioPlayer?
    private var escSound: AVAudioPlayer?
    private var customStartSound: AVAudioPlayer?
    private var customStopSound: AVAudioPlayer?

    /// Tests pass their own queue and `ring` to follow each sound without playing it. — Claude Opus 5.6
    init(
        queue: DispatchQueue = DispatchQueue(label: "com.prakashjoshipax.voiceink.soundPlayback", qos: .userInitiated),
        ring: @escaping (AVAudioPlayer) -> Bool = { $0.play() },
        gongStruck: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.queue = queue
        self.ring = ring
        self.gongStruck = gongStruck
        recordings = RecordingSoundPlayer(queue: queue, ring: ring)
        gongs = GongRoomPlayer(queue: queue, ring: ring)
    }

    func setup(
        defaultStartURL: URL?,
        defaultStopURL: URL?,
        defaultEscURL: URL?,
        customStartURL: URL?,
        customStopURL: URL?,
        gongRoom: GongRoomLibrary? = nil,
        recordingSounds: RecordingSoundPlan? = nil
    ) {
        queue.async { [weak self] in
            guard let self else { return }

            self.startSound = self.makePlayer(from: defaultStartURL, volume: 0.4)
            self.stopSound = self.makePlayer(from: defaultStopURL, volume: 0.4)
            self.escSound = self.makePlayer(from: defaultEscURL, volume: 0.3)
            // Keep the usual sounds loaded with Gong Room on. They step in if it goes missing.
            self.reloadCustomSoundsOnQueue(startURL: customStartURL, stopURL: customStopURL)
            self.recordings.prepare(recordingSounds)
            self.gongs.prepare(from: gongRoom)
        }
    }

    func reloadCustomSounds(startURL: URL?, stopURL: URL?) {
        queue.async { [weak self] in
            self?.reloadCustomSoundsOnQueue(startURL: startURL, stopURL: stopURL)
        }
    }

    func previewRecordingSound(_ url: URL, selection: RecordingSoundSelection, gongCents: Int?) {
        queue.async { [weak self] in self?.recordings.audition(url, selection: selection, gongCents: gongCents) }
    }

    func playStartSound(gongRoom: GongRoomLibrary? = nil) {
        play(.start, gongRoom: gongRoom)
    }

    func playStopSound(gongRoom: GongRoomLibrary? = nil) {
        play(.stop, gongRoom: gongRoom)
    }

    func playEscSound() {
        play(.esc)
    }

    /// Previews a gong from Extensions. It rings out in full and never falls back to
    /// another sound, because someone asked to hear a gong. — Claude Opus 5.6
    func strikeGong(from gongRoom: GongRoomLibrary, id: String? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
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

    private func play(_ sound: Sound, gongRoom: GongRoomLibrary? = nil) {
        queue.async { [weak self] in
            guard let self else { return }

            // Each role independently falls back to Gong Room, then Audio settings.
            if sound != .esc, self.recordings.play(start: sound == .start) { return }
            if let gongRoom {
                switch self.gongs.strike(from: gongRoom, beforeSpeech: sound == .start) {
                case .struck(let name):
                    self.gongStruck(name)
                    return
                case .silent:
                    return
                case .unavailable:
                    break
                }
            }

            let player: AVAudioPlayer?
            switch sound {
            case .start:
                player = self.customStartSound ?? self.startSound
            case .stop:
                player = self.customStopSound ?? self.stopSound
            case .esc:
                player = self.escSound
            }

            if let player { _ = self.ring(player) }
        }
    }

    private func makePlayer(from url: URL?, volume: Float) -> AVAudioPlayer? {
        guard let url else { return nil }

        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.volume = volume
            player.prepareToPlay()
            return player
        } catch {
            logger.error("Failed to load sound: \(error, privacy: .public)")
            return nil
        }
    }
}
