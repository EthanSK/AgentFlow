import Foundation
import Testing
@testable import VoiceInkPlusPlus

/// Real offline install, including a second setup with a missing strike, in a
/// disposable home. No test may change the user's stars or play audio. — GPT-6.3 Astra
@MainActor @Suite(.serialized)
struct GongRoomSetupTests {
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
