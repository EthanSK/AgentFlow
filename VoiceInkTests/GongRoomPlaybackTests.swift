import AVFoundation
import Foundation
import Testing
@testable import VoiceInkPlusPlus

/// Checks which sound would play without using the speaker. Gongs play from memory,
/// so they have no URL. The usual sounds do. — Claude Opus 5.6
@Suite(.serialized)
struct GongRoomPlaybackTests {
    @Test func aGongNeverRepeatsTheSameStrike() throws {
        let room = try Room(cents: 12)
        defer { room.remove() }
        let gongs = try room.library.selection(all: true).gongs
        var generator = SystemRandomNumberGenerator()
        var striker = GongStriker()
        var last: GongStrike?
        var lastOnGong: [String: GongStrike] = [:]
        for _ in 0..<300 {
            let strike = try #require(striker.next(from: gongs, using: &generator))
            #expect(strike.gong != last?.gong)
            #expect((2...12).contains(abs(strike.cents)))
            if let previous = lastOnGong[strike.gong] {
                #expect(strike.hit == 1 - previous.hit)
                #expect(abs(strike.cents - previous.cents) >= 6)
            }
            striker.played(strike)
            last = strike
            lastOnGong[strike.gong] = strike
        }

        // One star still alternates its two recordings.
        let only = Array(gongs.prefix(1))
        let first = try #require(striker.next(from: only, using: &generator))
        striker.played(first)
        #expect(striker.next(from: only, using: &generator)?.hit == 1 - first.hit)
    }

    @Test func retuningChangesThePitchAndKeepsTheRecording() throws {
        let wav = Room.wav()
        for cents in [-30, -2, 0, 7, 30] {
            let tuned = try #require(GongTuning.retuned(wav, cents: cents))
            #expect(tuned.count == wav.count)
            #expect(tuned.dropFirst(44) == wav.dropFirst(44))
            let expected = 0.1 / pow(2, Double(cents) / 1200)
            let duration = try AVAudioPlayer(data: tuned).duration
            #expect(abs(duration - expected) < 0.001)
        }
        #expect(GongTuning.retuned(wav, cents: 31) == nil)
        #expect(GongTuning.retuned(wav.prefix(20), cents: 5) == nil)
        #expect(GongTuning.retuned(Data("not a gong".utf8), cents: 5) == nil)
    }

    @Test func startsAndStopsRingButTheErrorSoundStaysTheSame() throws {
        let room = try Room()
        defer { room.remove() }
        let speaker = Speaker(room)
        speaker.engine.playStartSound(gongRoom: room.library)
        speaker.engine.playStopSound(gongRoom: room.library)
        speaker.engine.playEscSound()
        let played = speaker.settle()
        #expect(played.sounds == [nil, nil, "escape.wav"])
        #expect(played.volumes.prefix(2) == [0.35, 0.35])
        #expect(played.gongs.count == 2)
        #expect(played.gongs.first != played.gongs.last)
    }

    @Test func turningGongRoomOffBringsBackTheChosenSounds() throws {
        let room = try Room()
        defer { room.remove() }
        let speaker = Speaker(room, customStart: room.custom)
        speaker.engine.playStartSound()
        speaker.engine.playStopSound()
        let played = speaker.settle()
        #expect(played.sounds == ["custom.wav", "usual.wav"])
        #expect(played.gongs.isEmpty)
    }

    /// The next gong loads early, so a star removed after that must still count. — Claude Opus 5.6
    @Test func starChangesReachTheVeryNextSound() throws {
        let room = try Room()
        defer { room.remove() }
        try room.star(["A"])
        let speaker = Speaker(room)
        _ = speaker.settle()
        try room.star(["B"])
        speaker.engine.playStartSound(gongRoom: room.library)
        #expect(speaker.settle().gongs == ["Gong B"])
    }

    @Test func clearingEveryStarIsSilent() throws {
        for stars in [[], ["a gong that went away"]] {
            let room = try Room()
            defer { room.remove() }
            try room.star(stars)
            let speaker = Speaker(room)
            speaker.engine.playStartSound(gongRoom: room.library)
            speaker.engine.playStopSound(gongRoom: room.library)
            #expect(speaker.settle().sounds.isEmpty)
        }
    }

    @Test func aBrokenGongRoomPlaysTheUsualSounds() throws {
        for damaged in ["assets/stars.json", "assets/rotation.json", "sounds"] {
            let room = try Room()
            defer { room.remove() }
            let speaker = Speaker(room)
            _ = speaker.settle()
            let path = room.library.folder.appending(path: damaged)
            try? FileManager.default.removeItem(at: path)
            try Data("{".utf8).write(to: path)
            // The first strike may already be in memory. The one after can't be.
            speaker.engine.playStartSound(gongRoom: room.library)
            _ = speaker.settle()
            speaker.engine.playStopSound(gongRoom: room.library)
            #expect(speaker.settle().sounds.last == "usual.wav", "\(damaged)")
        }
    }

    @Test func previewsPlayTheRequestedGongAndNothingElse() throws {
        let room = try Room()
        defer { room.remove() }
        try room.star(["A"])
        let speaker = Speaker(room)
        speaker.engine.strikeGong(from: room.library, id: "C")
        #expect(speaker.settle().gongs == ["Gong C"])
        try FileManager.default.removeItem(at: room.library.sounds)
        speaker.engine.strikeGong(from: room.library, id: "B")
        #expect(speaker.settle().sounds == [nil])
    }

    /// None, typing-only finishes and the error sound keep their rules. — Claude Opus 5.6
    @Test func gongsKeepEveryExistingSoundCheck() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .deletingLastPathComponent().appending(path: "VoiceInk/SoundManager.swift"),
            encoding: .utf8)
        let start = try #require(source.range(of: "func playStartSound()"))
        let stop = try #require(source.range(of: "func playStopSound("))
        let escape = try #require(source.range(of: "func playEscSound()"))
        #expect(source[start.lowerBound..<stop.lowerBound]
            .contains("guard CustomSoundManager.shared.isSoundEnabled(for: .start) else { return }"))
        #expect(source[stop.lowerBound..<escape.lowerBound]
            .contains("guard hasCapturedAudio, CustomSoundManager.shared.isSoundEnabled(for: .stop) else { return }"))
        #expect(source[escape.lowerBound...].contains("playbackEngine.playEscSound()"))
    }

    @Test func extensionsComesLastInTheSidebar() {
        #expect(ViewType.primaryItems.last == .extensions)
        #expect(!ViewType.secondaryItems.contains(.extensions))
    }
}

/// Records each sound on the engine's own queue. — Claude Opus 5.6
private final class Speaker: @unchecked Sendable {
    struct Played {
        var sounds: [String?] = []
        var volumes: [Float] = []
        var gongs: [String] = []
    }

    private let queue = DispatchQueue(label: "GongRoomPlaybackTests")
    private var played = Played()
    private(set) var engine: SoundPlaybackEngine!

    init(_ room: Room, customStart: URL? = nil) {
        engine = SoundPlaybackEngine(
            queue: queue,
            ring: { [unowned self] player in
                played.sounds.append(player.url?.lastPathComponent)
                played.volumes.append(player.volume)
                return true
            },
            gongStruck: { [unowned self] name in played.gongs.append(name) }
        )
        engine.setup(defaultStartURL: room.usual, defaultStopURL: room.usual, defaultEscURL: room.escape,
                     customStartURL: customStart, customStopURL: nil, gongRoom: room.library)
    }

    /// Waits for the sounds already asked for, then for the gong loaded after them. — Claude Opus 5.6
    func settle() -> Played {
        queue.sync {}
        return queue.sync { played }
    }
}

/// A throwaway Gong Room with three tiny gongs. — Claude Opus 5.6
private struct Room {
    let library: GongRoomLibrary
    var usual: URL { library.folder.appending(path: "usual.wav") }
    var custom: URL { library.folder.appending(path: "custom.wav") }
    var escape: URL { library.folder.appending(path: "escape.wav") }

    init(cents: Int = 10) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GongRoom-" + UUID().uuidString)
        library = GongRoomLibrary(folder: folder, sounds: folder.appending(path: "sounds"))
        let files = FileManager.default
        try files.createDirectory(at: folder.appending(path: "assets"), withIntermediateDirectories: true)
        try files.createDirectory(at: library.sounds, withIntermediateDirectories: true)
        let ids = ["A", "B", "C"]
        let tracks: [[String: Any]] = ids.map { id in
            ["id": id, "name": "Gong " + id, "cents": cents,
             "strikes": [["file": id + "-1"], ["file": id + "-2"]]]
        }
        try JSONSerialization.data(withJSONObject: ["volume": 0.35, "defaults": ids, "tracks": tracks])
            .write(to: folder.appending(path: "assets/rotation.json"))
        for id in ids {
            for hit in ["-1", "-2"] {
                try Self.wav().write(to: library.sounds.appending(path: id + hit + ".wav"))
            }
        }
        for sound in [usual, custom, escape] { try Self.wav().write(to: sound) }
    }

    func star(_ ids: [String]) throws {
        try JSONEncoder().encode(ids).write(to: library.folder.appending(path: "assets/stars.json"))
    }

    func remove() { try? FileManager.default.removeItem(at: library.folder) }

    /// A tenth of a second in the packs' own format: 48 kHz, 16-bit stereo. — Claude Opus 5.6
    static func wav() -> Data {
        let audio = Data((0..<19_200).map { UInt8(truncatingIfNeeded: $0 / 4) })
        func bytes(_ value: UInt32, _ count: Int = 4) -> Data {
            Data((0..<count).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) })
        }
        let parts: [Data] = [
            Data("RIFF".utf8), bytes(UInt32(36 + audio.count)), Data("WAVEfmt ".utf8), bytes(16),
            bytes(1, 2), bytes(2, 2), bytes(48_000), bytes(192_000), bytes(4, 2), bytes(16, 2),
            Data("data".utf8), bytes(UInt32(audio.count)), audio
        ]
        return parts.reduce(into: Data()) { $0.append($1) }
    }
}
