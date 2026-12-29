import AVFoundation
import Foundation
import SwiftData
import Testing
@testable import VoiceInkPlusPlus

/// Checks how long each start and stop sound really lasts, by reading the audio handed to
/// the player. Nothing reaches the speaker. — Claude Opus 5.6
@Suite(.serialized)
struct SoundLengthTests {
    @Test func longerRecordingsNeverGetShorterSounds() throws {
        let policy = try Self.policy()
        let recordings = (1...200).map(Double.init)
        for natural in [0.09, 0.3, 1, 3.2, 6.8, 25] {
            let lengths = (0...400).map { SoundLength(policy: policy, seconds: Double($0), among: recordings) }
            let gongs = lengths.map { $0.gong(natural: natural)?.seconds ?? natural }
            let cues = lengths.map { $0.cue(natural: natural) }
            #expect(gongs == gongs.sorted() && cues == cues.sorted())
            #expect(gongs.allSatisfy { $0 > 0 && $0 <= natural })
            #expect(gongs.last! / gongs.first! > 2)
            #expect(cues.first! >= natural * 0.5 && cues.last! <= max(natural, 1.5))
        }
    }

    @Test func oneEnormousRecordingDoesNotFlattenTheRest() throws {
        let policy = try Self.policy()
        let usual = (1...100).map(Double.init)
        let before = SoundLength(policy: policy, seconds: 50, among: usual).place
        let after = SoundLength(policy: policy, seconds: 50, among: usual + [100_000]).place
        #expect(abs(before - after) < 0.01)
        #expect(SoundLength(policy: policy, seconds: 1e9, among: usual).place <= 1)
        // Only the newest recordings count, so the range follows how someone speaks now.
        let old = [Double](repeating: 1, count: 5000)
        let now = [Double](repeating: 500, count: policy.history)
        #expect(SoundLength(policy: policy, seconds: 100, among: old + now).place < 0.05)
    }

    @Test func aShorterGongKeepsItsStrikeAndFadesToNothing() throws {
        let files = try Files()
        defer { files.remove() }
        let length = SoundLength(policy: try Self.policy(), place: 0)
        let wav = try #require(try SoundShaper.wav(from: files.gong, as: .gong(most: .infinity), for: length))
        let (short, whole) = (try Self.samples(wav), try Self.samples(Data(contentsOf: files.gong)))
        let (seconds, fade) = try #require(length.gong(natural: 4))
        #expect(abs(Double(short.count) / 48_000 - seconds) < 0.001)
        let untouched = Int((seconds - fade) * 48_000) - 1
        #expect(zip(short[..<untouched], whole).allSatisfy { abs($0 - $1) < 0.001 })
        #expect(abs(short.last!) < 0.001)
        // No step in the fade is bigger than the wave's own.
        #expect(Self.biggestStep(short) <= Self.biggestStep(whole) * 1.05)
    }

    @Test func shortSoundsChangeLengthButKeepTheirPitchAndBothNotes() throws {
        let files = try Files()
        defer { files.remove() }
        let whole = try Self.samples(Data(contentsOf: files.chime))
        for factor in [0.55, 0.8, 1.3, 1.8] {
            let sized = try #require(SoundShaper.resized([whole], rate: 48_000, by: factor).first)
            #expect(abs(Double(sized.count) / Double(whole.count) - factor) < 0.12, "\(factor)")
            // Once per attack, never doubled or dropped.
            #expect(Self.strikes(sized) == 2, "\(factor)")
            #expect(abs(Self.crossings(sized) / Self.crossings(whole) - 1) < 0.04, "\(factor)")
            #expect(Self.biggestStep(sized) <= Self.biggestStep(whole) * 1.3, "\(factor)")
        }
        #expect(SoundShaper.resized([whole], rate: 48_000, by: 1) == [whole])
        // Opposite channels cancel out when added together. They still need a clean match.
        let wide = SoundShaper.resized([whole, whole.map { -$0 }], rate: 48_000, by: 1.6)
        #expect(wide[0] == SoundShaper.resized([whole], rate: 48_000, by: 1.6)[0])
        #expect(SoundShaper.resized([whole], rate: 100, by: 1.6) == [whole])
        let click = [Float](repeating: 0.5, count: 400)
        #expect(SoundShaper.resized([click], rate: 48_000, by: 1.8) == [click])
    }

    /// “Implement that for everything”: chosen sounds, chosen gongs, Gong Room, someone's own
    /// sound and the built-in one. — Claude Opus 5.6
    @Test func everyKindOfSoundFollowsTheRecording() throws {
        let files = try Files()
        defer { files.remove() }
        let policy = try Self.policy()
        let chosenGong = RecordingSoundPlan(start: [files.gong], stop: [files.gong], volume: 0.5, varyPitch: true,
                                            alternate: [files.gong: files.gong], cents: [files.gong: 10])
        let chosenCue = RecordingSoundPlan(start: [files.chime], stop: [files.chime], volume: 0.5, varyPitch: true)
        for (name, plan, room, custom) in [("chosen gong", chosenGong, nil, nil), ("chosen cue", chosenCue, nil, nil),
                                           ("Gong Room", nil, files.room, nil), ("own", nil, nil, files.chime),
                                           ("built-in", nil, nil, nil)]
            as [(String, RecordingSoundPlan?, GongRoomLibrary?, URL?)] {
            let speaker = Speaker(files, plan: plan, room: room, custom: custom)
            for place in [0, 0.5, 1] {
                let length: SoundLengths.Lookup = { SoundLength(policy: policy, place: place) }
                speaker.engine.playStopSound(gongRoom: room, length: length)
                speaker.engine.playStartSound(gongRoom: room, length: length)
            }
            let played = speaker.settle()
            #expect(played.count == 6, "\(name)")
            let stops = [0, 2, 4].map { played[$0].duration }, starts = [1, 3, 5].map { played[$0].duration }
            #expect(stops[0] * 1.4 < stops[1] && stops[1] * 1.2 < stops[2], "\(name) \(stops)")
            #expect(starts[0] * 1.3 < starts[2], "\(name) \(starts)")
            #expect(starts.allSatisfy { $0 < 3.1 }, "\(name) \(starts)")
            #expect(Set(played.map(\.volume)).count == 1, "\(name)")
            // The time comes from the audio itself, not a label on it.
            #expect(played.allSatisfy { abs($0.audible - $0.duration) < $0.duration * 0.35 }, "\(name)")
        }
    }

    @Test func playBothWaitsForAThenPlaysBOnceInFull() throws {
        let files = try Files()
        defer { files.remove() }
        let queue = DispatchQueue(label: "Strike preview")
        var heard: [AVAudioPlayer] = []
        var events: [GongPreviewEvent] = []
        let player = RecordingSoundPlayer(queue: queue) { heard.append($0); return true }
        queue.sync {
            player.compare(files.gong, files.chime, volume: 0.42, cents: 10) { events.append($0) }
        }
        #expect(heard.count == 1)
        let a = try #require(heard.first)
        #expect(abs(a.duration - 4) < 0.001)
        a.delegate?.audioPlayerDidFinishPlaying?(a, successfully: true)
        queue.sync {}
        #expect(heard.count == 2)
        #expect(events == [.second])
        let b = try #require(heard.last)
        #expect(abs(b.duration - 0.4) < 0.001)
        #expect(heard.allSatisfy { abs($0.volume - 0.42) < 0.001 })
        player.audioPlayerDidFinishPlaying(a, successfully: true)
        b.delegate?.audioPlayerDidFinishPlaying?(b, successfully: true)
        queue.sync {}
        #expect(heard.count == 2)
        #expect(events == [.second, .finished])
    }

    @Test func replacedStoppedAndFailedPreviewsCannotRestart() throws {
        let files = try Files()
        defer { files.remove() }
        let queue = DispatchQueue(label: "Interrupt preview")
        var heard: [AVAudioPlayer] = []
        var events: [GongPreviewEvent] = []
        let player = RecordingSoundPlayer(queue: queue) { heard.append($0); return heard.count < 4 }
        func compare() {
            player.compare(files.gong, files.chime, volume: 0.5, cents: 10) { events.append($0) }
        }
        queue.sync {
            compare()
            player.audition(files.chime, selection: .init(), gongCents: nil)
            compare()
            player.stopPreview()
            compare()
        }
        for previous in heard { player.audioPlayerDidFinishPlaying(previous, successfully: true) }
        queue.sync {}
        #expect(heard.count == 4)
        #expect(events == [.finished, .finished, .failed])
        try FileManager.default.removeItem(at: files.chime)
        queue.sync { compare() }
        #expect(heard.count == 4)
        #expect(events.last == .failed)
        #expect(events.count == 4)
    }

    @Test func turningItOffPlaysTheOriginals() throws {
        let files = try Files()
        defer { files.remove() }
        let plan = RecordingSoundPlan(start: [files.chime], stop: [files.gong], volume: 0.5, varyPitch: false,
                                      alternate: [files.gong: files.gong], cents: [files.gong: 10])
        let speaker = Speaker(files, plan: plan)
        speaker.engine.playStartSound()
        speaker.engine.playStopSound()
        speaker.engine.playEscSound()
        speaker.engine.previewRecordingSound(files.gong, selection: .init(varyPitch: false), gongCents: 10)
        speaker.engine.strikeGong(from: files.room, id: "A")
        let durations = speaker.settle().map(\.duration)
        #expect(zip(durations, [0.4, 4, 0.4, 4, 4]).allSatisfy { abs($0 - $1) < 0.05 }, "\(durations)")
    }

    @Test func aSoundThatCannotBeFittedStillPlaysOnce() throws {
        let files = try Files()
        defer { files.remove() }
        let policy = try Self.policy()
        let plan = RecordingSoundPlan(start: [files.chime], stop: [files.chime], volume: 0.5, varyPitch: false)
        let speaker = Speaker(files, plan: plan, custom: files.chime)
        _ = speaker.settle()
        // Loaded already, then gone before it can be fitted.
        try FileManager.default.removeItem(at: files.chime)
        speaker.engine.playStopSound(length: { SoundLength(policy: policy, place: 0) })
        #expect(speaker.settle().map { ($0.duration * 10).rounded() / 10 } == [0.4])
    }

    /// A refused sound may still be starting, so its original must not follow it. — Claude Opus 5.6
    @Test func aRefusedSoundIsNeverTriedAgainInFull() throws {
        let files = try Files()
        defer { files.remove() }
        let policy = try Self.policy()
        let plan = RecordingSoundPlan(start: [files.chime], stop: [files.chime], volume: 0.5, varyPitch: false)
        let speaker = Speaker(files, plan: plan, room: files.room, custom: files.chime, accepts: false)
        speaker.engine.playStopSound(gongRoom: files.room, length: { SoundLength(policy: policy, place: 0) })
        // Chosen, gong, own, built-in. Each once, and every one of them short.
        let durations = speaker.settle().map(\.duration)
        #expect(durations.count == 4 && durations.allSatisfy { $0 < 0.3 || (1.4...1.6).contains($0) }, "\(durations)")
    }

    @Test func theNextStartIsReadyAtItsNewLength() throws {
        let files = try Files()
        defer { files.remove() }
        let policy = try Self.policy()
        let long: SoundLengths.Lookup = { SoundLength(policy: policy, place: 1) }
        let plan = RecordingSoundPlan(start: [files.chime], stop: [], volume: 0.5, varyPitch: false)
        let speaker = Speaker(files, plan: plan)
        speaker.engine.prepareStartSound(length: long)
        _ = speaker.settle()
        // It must already hold the longer sound, so record never waits for the file.
        try FileManager.default.removeItem(at: files.chime)
        speaker.engine.playStartSound(length: long)
        #expect(try #require(speaker.settle().first).duration > 0.6)
    }

    /// Test in Audio Settings asks for the start sound without a length. — Claude Opus 5.6
    @Test func testingAStartPlaysTheOriginalEvenWhenAFittedOneIsReady() throws {
        let files = try Files()
        defer { files.remove() }
        let policy = try Self.policy()
        let plan = RecordingSoundPlan(start: [files.chime], stop: [], volume: 0.5, varyPitch: false)
        let speaker = Speaker(files, plan: plan)
        speaker.engine.prepareStartSound(length: { SoundLength(policy: policy, place: 1) })
        speaker.engine.playStartSound()
        #expect(abs(try #require(speaker.settle().first).duration - 0.4) < 0.01)
        let view = try String(contentsOf: Self.root.appending(path: "VoiceInk/Views/Settings/CustomSoundSettingsView.swift"),
                              encoding: .utf8)
        #expect(view.contains("playStartSound(preview: true)") && view.contains("playStopSound(preview: true)"))
    }

    @MainActor @Test func startsFollowRecentRecordingsAndStopsFollowThisOne() throws {
        let files = try Files()
        defer { files.remove() }
        let lengths = SoundLengths(folder: { files.folder }, bundled: Self.policyFile, changed: {})
        #expect(lengths.start()?.place == 0.5)
        for seconds in 1...200 { lengths.remember(Double(seconds)) }
        let policy = try Self.policy()
        #expect(try #require(lengths.start()).place > 0.8)
        for _ in 0..<policy.recent { lengths.remember(2) }
        #expect(try #require(lengths.start()).place < 0.15)
        #expect(try #require(lengths.stop(after: 1)()).place < 0.02)
        #expect(try #require(lengths.stop(after: 900)()).place == 1)
        // A failed transcription has no length and nothing to match.
        #expect(lengths.stop(after: 0)() == nil)
        let start = lengths.start()
        lengths.remember(0)
        #expect(lengths.start() == start)
    }

    @MainActor @Test func theSwitchAndTheNumbersAreGongRooms() throws {
        let files = try Files()
        defer { files.remove() }
        let choice = files.folder.appending(path: "assets/length-choice.json")
        var changes = 0
        let lengths = SoundLengths(folder: { files.folder }, bundled: Self.policyFile, changed: { changes += 1 })
        #expect(lengths.isOn)
        #expect(lengths.setOn(false))
        #expect(changes == 1 && lengths.start() == nil && lengths.stop(after: 9)() == nil)
        #expect(try JSONDecoder().decode([String: Bool].self, from: Data(contentsOf: choice)) == ["match": false])
        // Turned back on from the Gong Room page. The very next sound follows it.
        try Data(#"{"match": true}"#.utf8).write(to: choice)
        #expect(lengths.start() != nil && !lengths.isOn)
        lengths.refresh()
        #expect(lengths.isOn)
        try Data("damaged".utf8).write(to: choice)
        #expect(lengths.start() != nil)

        // An installed Gong Room's numbers win. A broken copy falls back to the app's own.
        var policy = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: Self.policyFile)) as? [String: Any])
        policy["recent"] = 3
        let installed = files.folder.appending(path: "assets/length.json")
        try JSONSerialization.data(withJSONObject: policy).write(to: installed)
        #expect(lengths.start()?.policy.recent == 3)
        policy["recent"] = -1
        for damaged in [try JSONSerialization.data(withJSONObject: policy), Data("{".utf8)] {
            try damaged.write(to: installed)
            lengths.remember(5)
            #expect(lengths.start()?.policy == (try Self.policy()))
        }
    }

    @MainActor @Test func historyLoadsTheNewestRecordingsAndNothingElse() async throws {
        let files = try Files()
        defer { files.remove() }
        let container = try ModelContainer(for: SessionMetric.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let limit = try Self.policy().history
        for index in 0..<(limit + 10) {
            container.mainContext.insert(SessionMetric(
                transcriptionId: UUID(), timestamp: Date(timeIntervalSince1970: Double(index)), wordCount: 900,
                // The oldest ten are huge. A canceled recording has no length at all.
                audioDuration: index < 10 ? 9000 : index % 50 == 0 ? 0 : 5,
                transcriptionModelName: nil, inputDeviceName: nil, inputDeviceUID: nil, transcriptionDuration: nil,
                speedFactor: nil, modeName: nil, aiEnhancementModelName: nil, enhancementDuration: nil))
        }
        try container.mainContext.save()
        var changes = 0
        let lengths = SoundLengths(folder: { files.folder }, bundled: Self.policyFile, changed: { changes += 1 })
        await lengths.load(from: container)
        #expect(changes == 1)
        #expect(try #require(lengths.stop(after: 100)()).place > 0.98)
        #expect(try #require(lengths.stop(after: 4)()).place < 0.02)
    }

    /// A stop sound that forgets its recording would silently go back to one length. — Claude Opus 5.6
    @Test func everyRecordingStopPassesItsLength() throws {
        let engine = Self.root.appending(path: "VoiceInk/Transcription/Engine")
        var stops = 0
        for name in ["TranscriptionDelivery", "TranscriptionPipeline"] {
            let source = try String(contentsOf: engine.appending(path: name + ".swift"), encoding: .utf8)
            for line in source.split(separator: "\n") where line.contains("playStopSound(") {
                stops += 1
                #expect(line.contains("seconds:"), "\(name): \(line)")
            }
        }
        // Won't paste replays the opening sample, so only normal stops fit the recording. — GPT-6.3 Astra
        #expect(stops == 6)
    }

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    private static let policyFile = root.appending(path: "VoiceInk/Resources/GongRoomLength.json")

    private static func policy() throws -> SoundLengthPolicy {
        try JSONDecoder().decode(SoundLengthPolicy.self, from: Data(contentsOf: policyFile))
    }

    fileprivate static func samples(_ wav: Data) throws -> [Float] {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try wav.write(to: url)
        let file = try AVAudioFile(forReading: url)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    private static func biggestStep(_ sound: [Float]) -> Float { zip(sound, sound.dropFirst()).map { abs($0 - $1) }.max() ?? 0 }

    /// Zero crossings a second, which follow the pitch of a plain tone.
    private static func crossings(_ sound: [Float]) -> Double {
        Double(zip(sound, sound.dropFirst()).filter { ($0 < 0) != ($1 < 0) }.count) / Double(sound.count)
    }

    private static func strikes(_ sound: [Float]) -> Int {
        let levels = stride(from: 0, to: sound.count, by: 480).map { sound[$0..<min($0 + 480, sound.count)].map(abs).max() ?? 0 }
        return zip([0] + levels, levels).filter { $1 > 0.3 && $1 > $0 * 1.8 }.count
    }
}

private final class Speaker: @unchecked Sendable {
    struct Played {
        let duration: TimeInterval
        let audible: TimeInterval
        let volume: Float
    }

    private let queue = DispatchQueue(label: "SoundLengthTests")
    private var played: [Played] = []
    private(set) var engine: SoundPlaybackEngine!

    init(_ files: Files, plan: RecordingSoundPlan? = nil, room: GongRoomLibrary? = nil, custom: URL? = nil,
         accepts: Bool = true) {
        engine = SoundPlaybackEngine(queue: queue, ring: { [unowned self] player in
            played.append(Played(duration: player.duration, audible: Self.audible(player), volume: player.volume))
            return accepts
        })
        engine.setup(defaultStartURL: files.chime, defaultStopURL: files.chime, defaultEscURL: files.chime,
                     customStartURL: custom, customStopURL: custom, gongRoom: room, recordingSounds: plan)
    }

    func settle() -> [Played] {
        queue.sync {}
        return queue.sync { played }
    }

    /// When the sound last rises above a hundredth of its peak.
    private static func audible(_ player: AVAudioPlayer) -> TimeInterval {
        guard let wav = player.data ?? player.url.flatMap({ try? Data(contentsOf: $0) }),
              let sound = try? SoundLengthTests.samples(wav), let peak = sound.map(abs).max(),
              let last = sound.lastIndex(where: { abs($0) > peak / 100 }) else { return 0 }
        return player.duration * Double(last) / Double(sound.count)
    }
}

/// A two-note chime of 0.4 s and one gong of 4 s, in a throwaway Gong Room.
private struct Files {
    let folder = FileManager.default.temporaryDirectory.appending(path: "SoundLength-" + UUID().uuidString)
    var chime: URL { folder.appending(path: "chime.wav") }
    var gong: URL { folder.appending(path: "gong.wav") }
    var room: GongRoomLibrary { GongRoomLibrary(folder: folder, sounds: folder) }

    init() throws {
        try FileManager.default.createDirectory(at: folder.appending(path: "assets"), withIntermediateDirectories: true)
        let track: [String: Any] = ["id": "A", "name": "A", "cents": 10, "strikes": [["file": "gong"], ["file": "gong"]]]
        try JSONSerialization.data(withJSONObject: ["volume": 0.35, "tracks": [track]])
            .write(to: folder.appending(path: "assets/rotation.json"))
        try Self.wav(4) { Self.note(at: $0, pitch: 220, decay: 1.3) }.write(to: gong)
        try Self.wav(0.4) { time in
            let first = Self.note(at: time, pitch: 880, decay: 0.06)
            return first + Self.note(at: time - 0.18, pitch: 880, decay: 0.06)
        }.write(to: chime)
    }

    private static func note(at time: Double, pitch: Double, decay: Double) -> Double {
        time < 0 ? 0 : 0.5 * exp(-time / decay) * sin(2 * Double.pi * pitch * time)
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }

    private static func wav(_ seconds: Double, _ level: (Double) -> Double) -> Data {
        let frames = Int(seconds * 48_000)
        var wav = Data()
        func add(_ value: some FixedWidthInteger) { withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) } }
        wav.append(contentsOf: "RIFF".utf8)
        add(UInt32(36 + frames * 4))
        wav.append(contentsOf: "WAVEfmt ".utf8)
        add(UInt32(16)); add(UInt16(1)); add(UInt16(2)); add(UInt32(48_000)); add(UInt32(192_000)); add(UInt16(4)); add(UInt16(16))
        wav.append(contentsOf: "data".utf8)
        add(UInt32(frames * 4))
        for frame in 0..<frames {
            let sample = Int16(level(Double(frame) / 48_000) * 32767)
            add(sample); add(sample)
        }
        return wav
    }
}
