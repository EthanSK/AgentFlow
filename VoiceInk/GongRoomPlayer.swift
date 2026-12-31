import Foundation
@preconcurrency import AVFoundation
import os

/// Rings gongs on SoundPlaybackEngine's own queue, so finding, reading and
/// decoding one never holds up the microphone or the main thread. — Claude Opus 5.6
final class GongRoomPlayer: @unchecked Sendable {
    enum Outcome: Equatable {
        case struck(String)
        /// Every star is cleared. Ethan chose silence, so don't play another sound. — Claude Opus 5.6
        case silent
        /// Gong Room is missing or broken. The usual sound should play. — Claude Opus 5.6
        case unavailable
    }

    /// Gongs ring for up to ten seconds, but Agent Flow limits its own start and stop
    /// sounds to three so they don't sit under your voice. Hold the start gong to the
    /// same three seconds. A stop gong has nothing to talk over and rings out. — Claude Opus 5.6
    static let startRing: TimeInterval = 2
    static let startFade: TimeInterval = 1
    static let startLimit = startRing + startFade

    /// A start gong fitted to your recordings already ends in time. This is for one that
    /// rings in full, because matching is off or its sound couldn't be fitted. — Claude Opus 5.6
    static func needsStartFade(_ player: AVAudioPlayer, length: SoundLength?) -> Bool {
        // A lower pitch makes a fitted gong a little longer.
        length == nil || player.duration > startLimit + 0.1
    }

    private struct Loaded {
        let library: GongRoomLibrary
        let gong: GongRoomLibrary.Gong
        let url: URL
        let strike: GongStrike
        let player: AVAudioPlayer
    }

    private let queue: DispatchQueue
    private let ring: (AVAudioPlayer) -> Bool
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "GongRoomPlayer")
    private var striker = GongStriker()
    var varyPitch = false
    private var loaded: Loaded?
    private(set) var ringing: AVAudioPlayer?
    var ringingDuration: TimeInterval? { ringing?.duration }

    init(queue: DispatchQueue, ring: @escaping (AVAudioPlayer) -> Bool) {
        self.queue = queue
        self.ring = ring
    }

    /// Strikes a gong that is starred right now. A gong loaded earlier only counts if
    /// it still has its star. — Claude Opus 5.6
    func strike(from library: GongRoomLibrary, beforeSpeech: Bool, id: String? = nil,
                length: SoundLength? = nil) -> Outcome {
        dispatchPrecondition(condition: .onQueue(queue))
        do {
            let selection = try library.selection(all: id != nil)
            let eligible = selection.gongs.filter { id == nil || $0.id == id }
            guard !eligible.isEmpty else {
                loaded = nil
                return .silent
            }
            var next = loaded
            loaded = nil
            if next?.library != library || !eligible.contains(where: { $0 == next?.gong }) {
                next = nil
            }
            if let old = next, old.url != library.playbackURL(for: old.gong.strikes[old.strike.hit]) {
                next = nil
            }
            let gong = try next ?? load(from: library, gongs: eligible)
            // Fit the strike that was already chosen. If that fails, ring it in full rather
            // than lose the gong. — Claude Opus 5.6
            let player = length.flatMap { fitted(gong, beforeSpeech: beforeSpeech, length: $0) } ?? gong.player
            player.volume = selection.volume
            guard ring(player) else { throw CocoaError(.fileReadUnknown) }
            // A refused strike must not cut off the previous one.
            if let ringing { fade(ringing, over: 0.25) }
            ringing = player
            striker.played(gong.strike)
            logger.info("Gong struck id=\(gong.strike.gong, privacy: .public) hit=\(gong.strike.hit, privacy: .public) cents=\(gong.strike.cents, privacy: .public)")
            if beforeSpeech, Self.needsStartFade(player, length: length) { endBeforeSpeech(player) }
            queue.async { [weak self] in self?.prepare(from: library) }
            return .struck(gong.gong.name)
        } catch {
            logger.error("Gong unavailable, using the usual sound: \(error, privacy: .public)")
            return .unavailable
        }
    }

    /// Loads the next gong ahead of time so pressing record rings it straight away. — Claude Opus 5.6
    func prepare(from library: GongRoomLibrary?) {
        dispatchPrecondition(condition: .onQueue(queue))
        loaded = nil
        guard let library, let gongs = try? library.selection().gongs, !gongs.isEmpty else { return }
        loaded = try? load(from: library, gongs: gongs)
    }

    private func load(from library: GongRoomLibrary, gongs: [GongRoomLibrary.Gong]) throws -> Loaded {
        var generator = SystemRandomNumberGenerator()
        guard var strike = striker.next(from: gongs, varyPitch: varyPitch, using: &generator),
              let gong = gongs.first(where: { $0.id == strike.gong }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let url = library.playbackURL(for: gong.strikes[strike.hit])
        if GongPitch.isMatched(url) {
            strike = GongStrike(gong: strike.gong, hit: strike.hit, cents: 0)
        }
        let wav = try Data(contentsOf: url)
        // An unusual WAV still rings, just at its recorded pitch.
        let player = try AVAudioPlayer(data: GongTuning.retuned(wav, cents: strike.cents) ?? wav)
        player.prepareToPlay()
        return Loaded(library: library, gong: gong, url: url, strike: strike, player: player)
    }

    private func fitted(_ gong: Loaded, beforeSpeech: Bool,
                        length: SoundLength) -> AVAudioPlayer? {
        let url = gong.url
        guard let wav = try? SoundShaper.wav(from: url, as: .gong(most: beforeSpeech ? Self.startLimit : .infinity),
                                             for: length) else { return nil }
        return try? AVAudioPlayer(data: GongTuning.retuned(wav, cents: gong.strike.cents) ?? wav)
    }

    private func endBeforeSpeech(_ player: AVAudioPlayer) {
        queue.asyncAfter(deadline: .now() + Self.startRing) { [weak self] in
            guard let self, self.ringing === player else { return }
            self.fade(player, over: Self.startFade)
        }
    }

    func fadeForReplay() {
        if let ringing, ringing.isPlaying { fade(ringing, over: 0.25) }
    }

    private func fade(_ player: AVAudioPlayer, over seconds: TimeInterval) {
        if ringing === player { ringing = nil }
        player.setVolume(0, fadeDuration: seconds)
        queue.asyncAfter(deadline: .now() + seconds + 0.02) { player.stop() }
    }
}
