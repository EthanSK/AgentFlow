import Foundation
import Testing
@testable import VoiceInkPlusPlus

/// Real offline install, including a second setup with a missing strike, in a
/// disposable home. No test may change the user's stars or play audio. — GPT-6.3 Astra
@MainActor @Suite(.serialized)
struct GongRoomSetupTests {
    @Test func pitchMatchMovesTheRingWithoutSlowingOrCombiningChannels() throws {
        let pitch = try #require(GongPitch.bundled)
        let notes = pitch.strikes.values.map(\.sourceHz).sorted()
        let middle = (notes[(notes.count - 1) / 2] + notes[notes.count / 2]) / 2
        #expect(abs(pitch.targetHz - middle) < 0.006)
        #expect(pitch.strikes.count >= 136)
        let rate = 48000, frames = 48000
        let recipe = GongPitch.Recipe(frames: frames, sourceHz: 275, widthHz: 16,
                                      balance: 1, originalDb: -3, tunedDb: -3)
        var wav = Data("RIFF".utf8)
        func append(_ value: some FixedWidthInteger) {
            withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) }
        }
        append(UInt32(36 + 4 * frames))
        wav.append(Data("WAVEfmt ".utf8))
        append(UInt32(16)); append(UInt16(1)); append(UInt16(2))
        append(UInt32(rate)); append(UInt32(4 * rate)); append(UInt16(4)); append(UInt16(16))
        wav.append(Data("data".utf8)); append(UInt32(4 * frames))
        for i in 0..<frames {
            let t = 2 * Double.pi * Double(i) / Double(rate)
            append(Int16(9000 * sin(275 * t)))
            append(Int16(5000 * sin(740 * t)))
        }
        let moved = try #require(pitch.render(wav, recipe: recipe, matchedAmount: 100))
        let original = GongPitch.Recipe(frames: frames, sourceHz: pitch.targetHz, widthHz: 16,
                                        balance: 1, originalDb: 1, tunedDb: 1)
        #expect(pitch.render(wav, recipe: original, matchedAmount: 100) == wav)
        #expect(wav.count == moved.count)
        #expect(wav.prefix(44 + 288 * 4) == moved.prefix(44 + 288 * 4))
        // Count positive crossings for half a second, independent of the detector.
        let crossings: [Int] = moved.withUnsafeBytes { bytes in
            let words = bytes.bindMemory(to: Int16.self)
            return [0,1].map { channel in
                var count = 0
                for i in 12000..<36000 {
                    let offset = 22 + 2 * i + channel
                    if words[offset - 2] <= 0 && words[offset] > 0 { count += 1 }
                }
                return count
            }
        }
        #expect(abs(Double(crossings[0] * 2) - pitch.targetHz) <= 2)
        #expect(abs(crossings[1] * 2 - 740) <= 2)
        #expect(pitch.render(Data(wav.dropLast()), recipe: recipe, matchedAmount: 100) == nil)
        #expect(pitch.render(wav, recipe: recipe, matchedAmount: 101) == nil)
    }

    @Test func matchGongPitchIsReversibleAcrossRelaunchAndLoudnessChanges() async throws {
        let id = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: id))
        let home = FileManager.default.temporaryDirectory.appending(path: id)
        defer {
            defaults.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: home)
        }
        let pack = GongRoomPack(home: home, resources: try #require(Bundle.main.resourceURL))
        let room = try await Task.detached { try pack.install() }.value
        let gongs = try room.selection(all: true).gongs
        let first = try #require(gongs.first)
        let urls = gongs.flatMap(\.strikes).map { room.sound(for: $0) }
        let raw = urls[0]
        let before = try Data(contentsOf: raw)
        let pitch = try #require(GongPitch.bundled)
        #expect(GongPitch.readSetting(room.pitchSetting))
        #expect(room.playbackURL(for: first.strikes[0]) == raw)
        let ready = await Task.detached { pitch.prepare(urls, in: room.sounds) }.value
        #expect(ready)
        #expect(urls.allSatisfy { GongPitch.isMatched(pitch.playback($0)) })
        let matched = pitch.playback(raw)
        #expect(try Data(contentsOf: matched) != before)
        #expect(try Data(contentsOf: raw) == before)
        func library() -> RecordingSoundLibrary {
            RecordingSoundLibrary(folder: home, defaults: defaults, gongSource: { room }) {}
        }
        let sounds = library()
        var choices = sounds.selection
        choices.start = ["gong_" + first.id + ":A"]
        choices.stop = ["gong_" + first.id + ":B"]
        choices.varyPitch = true
        #expect(sounds.apply(choices))
        #expect(sounds.plan.start == [matched])
        #expect(sounds.plan.stop == [pitch.playback(urls[1])])
        try sounds.setMatchGongPitch(false)
        #expect(sounds.plan.start == [raw])
        #expect(sounds.plan.stop == [urls[1]])
        #expect(!library().matchGongPitch)
        #expect(room.playbackURL(for: first.strikes[0]) == raw)
        try sounds.setMatchGongPitch(true)
        #expect(sounds.plan.start == [matched])
        #expect(sounds.selection == choices)
        #expect(try !room.selection().hasStars)
        try before.write(to: raw, options: .atomic)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 2)], ofItemAtPath: raw.path)
        #expect(pitch.playback(raw) == raw)
        try Data("broken".utf8).write(to: room.pitchSetting, options: .atomic)
        #expect(!GongPitch.readSetting(room.pitchSetting))
    }

    @Test func freshUsersGetGongsAndTurningThemOffSurvivesRelaunch() throws {
        let domain = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let home = FileManager.default.temporaryDirectory.appending(path: domain)
        let room = GongRoomExtension(defaults: defaults, home: home, soundsChanged: {})
        #expect(room.enabled)
        room.setEnabled(false)
        let reopened = GongRoomExtension(defaults: defaults, home: home, soundsChanged: {})
        reopened.setupIfNeeded()
        #expect(!reopened.enabled)
        #expect(!reopened.installing)
        #expect(reopened.activeLibrary == nil)
        #expect(!FileManager.default.fileExists(atPath: home.path))
    }

    @Test func explicitSetupAfterLegacyOptOutKeepsRecordingAndSendChoices() throws {
        let domain = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        let home = FileManager.default.temporaryDirectory.appending(path: domain)
        defer {
            defaults.removePersistentDomain(forName: domain)
            try? FileManager.default.removeItem(at: home)
        }
        defaults.set(false, forKey: GongRoomExtension.enabledKey)
        defaults.set(false, forKey: "AgentFlowUsePicksAndGongs")
        let room = GongRoomExtension(defaults: defaults, home: home, soundsChanged: {})
        let bank = home.appending(path: ".codex/skills/gong-room/assets")
        let sounds = home.appending(path: ".codex/hooks/send-gongs")
        try FileManager.default.createDirectory(at: bank, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sounds, withIntermediateDirectories: true)
        let catalogue = #"{"volume":0.35,"tracks":[{"id":"A","name":"Bell","cents":10,"strikes":[{"file":"first"},{"file":"second"}]}]}"#
        try Data(catalogue.utf8).write(to: bank.appending(path: "rotation.json"))
        for id in ["first", "second"] { try Data(count: 44).write(to: sounds.appending(path: id + ".wav")) }
        let mode = sounds.appending(path: ".send-mode.json")
        try Data(#""off""#.utf8).write(to: mode)
        room.setUpGongs()
        #expect(room.isReady && room.enabled && !room.installing)
        #expect(!defaults.bool(forKey: "AgentFlowUsePicksAndGongs"))
        #expect(try Data(contentsOf: mode) == Data(#""off""#.utf8))
    }

    @Test func bundledSetupPreservesStarsAndRepairsMissingAudio() async throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        let resources = try #require(Bundle.main.resourceURL)
        let pack = GongRoomPack(home: home, resources: resources)
        let library = try await Task.detached { try pack.install() }.value
        let initial = try library.selection()
        #expect(!initial.hasStars)
        #expect(!initial.gongs.isEmpty)
        let all = try library.selection(all: true)
        #expect(all.gongs.count == initial.total)
        let gong = try #require(all.gongs.last)
        let queue = DispatchQueue(label: "test.recordingGongs")
        let player = GongRoomPlayer(queue: queue, ring: { _ in true })
        queue.sync { player.prepare(from: library) }
        try library.setStar(gong.id, to: true)
        let start = queue.sync { player.strike(from: library, beforeSpeech: true) }
        #expect(start == .struck(gong.name))
        let stop = queue.sync { player.strike(from: library, beforeSpeech: false) }
        #expect(stop == .struck(gong.name))
        queue.sync {}
        #expect(try library.selection().gongs == [gong])
        try fm.removeItem(at: library.sound(for: gong.strikes[0]))
        let repaired = try await Task.detached { try pack.install() }.value
        #expect(try repaired.selection().gongs == [gong])
        #expect(fm.fileExists(atPath: repaired.sound(for: gong.strikes[0]).path))
        try repaired.setStar(gong.id, to: false)
        #expect(try repaired.selection().gongs.isEmpty)
        let silent = queue.sync { player.strike(from: library, beforeSpeech: false) }
        #expect(silent == .silent)
        #expect(!fm.fileExists(atPath: home.appending(path: ".codex").path))
    }
}
