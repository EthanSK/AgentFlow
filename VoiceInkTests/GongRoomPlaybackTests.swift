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
            let strike = try #require(striker.next(from: gongs, varyPitch: true, using: &generator))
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
        #expect(first.cents == 0)
        striker.played(first)
        #expect(striker.next(from: only, using: &generator)?.hit == 1 - first.hit)
    }

    @Test func brightStrikesNeverGoUpAndRolesPlayTheirOwnRecording() throws {
        let room = try Room()
        defer { room.remove() }
        var generator = SystemRandomNumberGenerator()
        let gong = try JSONDecoder().decode(GongRoomLibrary.Gong.self, from: Data(
            #"{"id":"A","name":"High","cents":10,"strikes":[{"file":"A-1","upCents":0},{"file":"A-2","upCents":1}]}"#.utf8))
        var striker = GongStriker()
        for _ in 0..<40 {
            let next = try #require(striker.next(from: [gong], varyPitch: true, using: &generator))
            #expect((-10 ... -2).contains(next.cents))
            striker.played(next)
        }
        var second = Room.wav()
        second[64] ^= 0x3f
        try second.write(to: room.custom)
        let plan = RecordingSoundPlan(start: [room.usual], stop: [room.custom], volume: 0.65,
                                      varyPitch: false,
                                      cents: [room.usual: 10])
        let speaker = Speaker(room, plan: plan)
        for _ in 0..<5 {
            speaker.engine.playStartSound()
            speaker.engine.playStopSound()
        }
        let samples = speaker.settle().samples
        #expect(samples.count == 10)
        for (a, b) in zip(samples, samples.dropFirst()) { #expect(a != b) }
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

    @MainActor @Test func usualSoundsKeepPicksAndStarsAcrossRelaunch() throws {
        let room = try Room()
        let suite = "RecordingPicks." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { room.remove(); defaults.removePersistentDomain(forName: suite) }
        try room.star(["C"])
        let folder = room.library.folder
        let labels = folder.appending(path: "ratings.json")
        let saved = Data(#"{"gong_A":["start"],"gong_B":["end"]}"#.utf8)
        try saved.write(to: labels)
        try Data("1\n".utf8).write(to: folder.appending(path: ".shared-picks-v1"))
        var changes = 0
        let library = RecordingSoundLibrary(folder: folder, defaults: defaults,
                                            gongSource: { room.library }) { changes += 1 }
        #expect(library.useStartPicks && library.useStopPicks && library.sharedPicks)
        #expect(library.selection.start == ["gong_A:A", "gong_A:B"] && library.selection.stop == ["gong_B:A", "gong_B:B"])
        let picks = library.selection
        library.useStartPicks = false
        library.useStartPicks = false
        #expect(changes == 1)
        library.reload()
        let reopened = RecordingSoundLibrary(folder: folder, defaults: defaults,
                                             gongSource: { room.library }) {}
        #expect(!reopened.useStartPicks && reopened.useStopPicks && reopened.selection == picks)
        #expect(reopened.activePlan.start.isEmpty && reopened.activePlan.stop.count == 2)
        #expect(try Data(contentsOf: labels) == saved)
        reopened.useStartPicks = true
        #expect(try room.library.selection().gongs.map(\.id) == ["C"])
        #expect(reopened.selection == picks && reopened.plan == library.plan)
        #expect(defaults.object(forKey: GongRoomExtension.enabledKey) == nil)
    }

    /// Exercise the real bundled sounds through the silent player. A test using one WAV
    /// for both roles cannot tell an accidental Start from the requested Stop. — GPT-6.3 Astra
    @MainActor @Test func clipboardFinishUsesOriginalStopWithAudioSettings() throws {
        let room = try Room()
        let suite = "ClipboardStop." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { room.remove(); defaults.removePersistentDomain(forName: suite) }
        let sounds = CustomSoundManager(defaults: defaults, changes: NotificationCenter())
        let folder = room.library.folder
        let library = RecordingSoundLibrary(folder: folder, defaults: defaults, recordingSounds: sounds,
                                            gongSource: { room.library }, notify: {})
        let marker = folder.appending(path: "muted")
        let speaker = Speaker(room, muteMarker: marker)
        let engine = try #require(speaker.engine)
        let start = try #require(sounds.builtInSoundURL(for: .start))
        let stop = try #require(sounds.builtInSoundURL(for: .stop))
        #expect(start.lastPathComponent == "sound5.mp3")
        #expect(stop.lastPathComponent == "sound6.mp3")
        func configure() {
            let plan = library.activePlan
            engine.setup(defaultStartURL: sounds.builtInSoundURL(for: .start),
                         defaultStopURL: sounds.builtInSoundURL(for: .stop), defaultEscURL: nil,
                         customStartURL: nil, customStopURL: nil, recordingSounds: plan,
                         useStartPicks: !plan.start.isEmpty, useStopPicks: !plan.stop.isEmpty)
        }
        func finish(audio: Bool = true) {
            library.playClipboardFinish(for: room.usual, hasCapturedAudio: audio, on: engine, startLength: { nil })
        }

        // An empty list uses Audio Settings. Compare a clipboard finish with an ordinary stop.
        configure()
        engine.playStartSound(recording: room.usual)
        finish()
        engine.playStopSound()
        #expect(speaker.settle().sounds == ["sound5.mp3", "sound6.mp3", "sound6.mp3"])

        // Even with Start picked and its opening cached, Stop can use the default.
        let picks = RecordingSoundSelection(start: ["gong_A:A"], stop: ["gong_B:B"])
        try #require(library.apply(picks))
        library.useStopPicks = false
        configure()
        engine.playStartSound(recording: room.usual)
        finish()
        #expect(Array(speaker.settle().sounds.suffix(2)) == [nil, "sound6.mp3"])
        library.startEnabled = false
        configure()
        finish()
        #expect(speaker.settle().sounds == ["sound5.mp3", "sound6.mp3", "sound6.mp3", nil, "sound6.mp3", "sound6.mp3"])
        finish(audio: false)
        #expect(speaker.settle().sounds.count == 6)
        try Data().write(to: marker)
        finish()
        #expect(speaker.settle().sounds.count == 6)
        try FileManager.default.removeItem(at: marker)
        library.startEnabled = true
        library.stopEnabled = false
        configure()
        finish()
        #expect(speaker.settle().sounds.count == 6)

        // Opting back into the saved Stop list preserves the earlier Won’t paste gesture.
        library.stopEnabled = true
        library.useStopPicks = true
        configure()
        engine.playStartSound(recording: room.usual)
        finish()
        let played = speaker.settle()
        try #require(played.samples.count == 8)
        let opening = try #require(played.samples[6])
        #expect(played.samples[7] == opening)

        // Explicitly choosing another Stop sound also keeps the original replay rule.
        library.useStopPicks = false
        sounds.selectBuiltInSound(.sound2, for: .stop)
        configure()
        engine.playStartSound(recording: room.usual)
        finish()
        let custom = speaker.settle()
        try #require(custom.samples.count == 10)
        let otherOpening = try #require(custom.samples[8])
        #expect(custom.samples[9] == otherOpening)
        #expect(library.selection == picks)
    }

    @Test func usualSoundsSkipPicksGongsAndStaleReplayUntilReenabled() throws {
        let room = try Room()
        defer { room.remove() }
        let plan = RecordingSoundPlan(start: [room.custom], stop: [], volume: 0.6, varyPitch: false)
        let speaker = Speaker(room, plan: plan)
        let engine = try #require(speaker.engine)
        let opening = room.library.folder.appending(path: "opening")
        engine.playStartSound(gongRoom: room.library, recording: opening)
        #expect(speaker.settle().sounds == [nil])
        func configure(_ enabled: Bool) {
            engine.setup(defaultStartURL: room.usual, defaultStopURL: room.usual, defaultEscURL: room.escape,
                         customStartURL: room.custom, customStopURL: nil, gongRoom: room.library,
                         recordingSounds: plan, usePicksAndGongs: enabled)
        }
        configure(false)
        engine.playWontPasteSound(for: opening, gongRoom: room.library)
        engine.playStartSound(gongRoom: room.library)
        engine.playStopSound(gongRoom: room.library)
        engine.playEscSound()
        let off = speaker.settle()
        #expect(off.sounds == [nil, "custom.wav", "custom.wav", "usual.wav", "escape.wav"])
        #expect(off.gongs.isEmpty)
        configure(true)
        engine.playStartSound(gongRoom: room.library)
        engine.playStopSound(gongRoom: room.library)
        let on = speaker.settle()
        #expect(on.sounds.count == 7 && on.gongs.count == 1)
        #expect(on.volumes.suffix(2) == [0.6, 0.35])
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

    @MainActor @Test func soundAutomationFollowsTheDockAndKeepsManualChangesUntilTheNextTransition() throws {
        for power in [false, true] {
            for display in [false, true] {
                let result = RecorderSoundDock.isDocked(onPower: power, externalDisplay: display)
                #expect(result == (power && display))
            }
        }
        let room = try Room()
        let suite = "SoundDock." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { room.remove(); defaults.removePersistentDomain(forName: suite) }
        let marker = room.library.folder.appending(path: ".sound-effects-muted")
        let first = RecorderSoundEffects(marker: marker, defaults: defaults)
        first.applyDockChange(false)
        #expect(!first.muted)
        first.setMuteWhenUndocked(true, docked: false)
        #expect(first.muted)
        try first.toggle()
        first.applyDockChange(false)
        #expect(!first.muted)
        let second = RecorderSoundEffects(marker: marker, defaults: defaults)
        second.applyDockChange(false)
        #expect(!second.muted)
        second.applyDockChange(true)
        second.applyDockChange(false)
        #expect(second.muted)
        second.applyDockChange(nil)
        #expect(second.muted)
        second.applyDockChange(true)
        #expect(!second.muted)
        second.setMuteWhenUndocked(false, docked: true)
        second.applyDockChange(false)
        #expect(!second.muted)
    }

    @MainActor @Test func barMuteSurvivesRelaunchWithoutChangingPicksOrPreviews() throws {
        let room = try Room()
        defer { room.remove() }
        try room.star(["A"])
        let marker = room.library.folder.appending(path: "AgentFlow/.sound-effects-muted")
        let effects = RecorderSoundEffects(marker: marker)
        let speaker = Speaker(room, muteMarker: marker)
        #expect(!effects.muted)
        speaker.engine.playStartSound(gongRoom: room.library, recording: room.usual)
        #expect(speaker.settle().gongs == ["Gong A"])
        try effects.toggle()
        #expect(effects.muted)
        let restored = RecorderSoundEffects(marker: marker)
        #expect(restored.muted)
        speaker.engine.playStartSound(gongRoom: room.library)
        speaker.engine.playWontPasteSound(for: room.usual)
        speaker.engine.playStopSound()
        speaker.engine.playEscSound()
        #expect(speaker.settle().sounds.count == 1)
        speaker.engine.playStartSound(preview: true)
        speaker.engine.playStopSound(preview: true)
        #expect(speaker.settle().sounds.count == 3)
        try restored.toggle()
        #expect(!RecorderSoundEffects(marker: marker).muted)
        speaker.engine.playStopSound(gongRoom: room.library)
        #expect(speaker.settle().gongs == ["Gong A", "Gong A"])
    }

    @MainActor @Test func aFailedMuteWriteKeepsThePreviousState() throws {
        let room = try Room()
        defer { room.remove() }
        let effects = RecorderSoundEffects(marker: room.usual.appending(path: "blocked"))
        #expect(throws: (any Error).self) { try effects.toggle() }
        #expect(!effects.muted)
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
        let start = try #require(source.range(of: "func playStartSound("))
        let stop = try #require(source.range(of: "func playStopSound("))
        let escape = try #require(source.range(of: "func playEscSound()"))
        #expect(source[start.lowerBound..<stop.lowerBound]
            .contains("guard CustomSoundManager.shared.isSoundEnabled(for: .start) else { return }"))
        #expect(source[stop.lowerBound..<escape.lowerBound]
            .contains("guard hasCapturedAudio, CustomSoundManager.shared.isSoundEnabled(for: .stop) else { return }"))
        #expect(source.contains("playClipboardFinish(for: recording, hasCapturedAudio: hasCapturedAudio,"))
        #expect(source[escape.lowerBound...].contains("playbackEngine.playEscSound()"))
    }

    @MainActor @Test func myPicksAreExplicitIndependentAndSurviveRelaunch() throws {
        let room = try Room()
        let suite = "RecordingSoundTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { room.remove(); defaults.removePersistentDomain(forName: suite) }
        let folder = room.library.folder
        let clips = ["usual", "custom", "escape", "../bad", "usual", "missing"].map { id in
            RecordingClip(id: id, name: id, source: "test", milliseconds: 100, favourite: true,
                          goodStart: id == "custom", goodEnd: id == "usual", isNew: false)
        }
        try JSONEncoder().encode(clips).write(to: folder.appending(path: "library.json"))
        var changes = 0
        let library = RecordingSoundLibrary(folder: folder, defaults: defaults) { changes += 1 }
        #expect(library.clips.count == 3)
        #expect(Set(library.clips.map(\.id)) == ["usual", "custom", "escape"])
        #expect(library.issue != nil)
        #expect(library.plan.start.isEmpty && library.plan.stop.isEmpty)
        var picks = library.selection
        picks.usePicks(from: library.clips)
        picks.volume = 0.4
        #expect(!picks.varyPitch)
        picks.varyPitch = true
        #expect(library.apply(picks))
        #expect(changes == 1)
        let restored = RecordingSoundLibrary(folder: folder, defaults: defaults) {}
        #expect(restored.selection == picks)
        #expect(restored.plan.start.map(\.lastPathComponent) == ["custom.wav"])
        #expect(restored.plan.stop.map(\.lastPathComponent) == ["usual.wav"])
        picks.start.removeAll()
        #expect(restored.apply(picks))
        restored.reload()
        #expect(restored.plan.start.isEmpty)
        #expect(restored.plan.stop.count == 1)
        try FileManager.default.removeItem(at: room.usual)
        restored.reload()
        #expect(restored.plan.stop.isEmpty)
        #expect(restored.selection.stop == ["usual"])
    }

    @Test func chosenSoundsOverrideOnlyTheirOwnRole() throws {
        let room = try Room()
        defer { room.remove() }
        let plan = RecordingSoundPlan(start: [room.custom], stop: [], volume: 0.5, varyPitch: true)
        let speaker = Speaker(room, plan: plan)
        speaker.engine.playStartSound(gongRoom: room.library)
        speaker.engine.playStopSound(gongRoom: room.library)
        speaker.engine.playEscSound()
        let played = speaker.settle()
        #expect(played.gongs.count == 1)
        #expect(played.volumes == [0.5, 0.35, 0.3])
        #expect(played.sounds == [nil, nil, "escape.wav"])
    }

    @Test func wontPasteRepeatsItsOwnStartEvenAfterAnotherRecording() throws {
        let room = try Room()
        defer { room.remove() }
        var other = Room.wav()
        other[64] ^= 0x3f
        try other.write(to: room.custom)
        var stop = Room.wav()
        stop[64] ^= 0x7f
        try stop.write(to: room.escape)
        let plan = RecordingSoundPlan(start: [room.usual, room.custom], stop: [room.escape],
                                      volume: 0.65, varyPitch: false)
        let speaker = Speaker(room, plan: plan)
        let first = room.library.folder.appending(path: "first.wav")
        let second = room.library.folder.appending(path: "second.wav")
        speaker.engine.playStartSound(recording: first)
        speaker.engine.playStartSound(recording: second)
        speaker.engine.playWontPasteSound(for: first)
        speaker.engine.playWontPasteSound(for: second)
        _ = speaker.settle()
        weak var replay = speaker.latestPlayer
        #expect(replay != nil)
        speaker.engine.playStopSound()
        _ = speaker.settle()
        #expect(replay == nil)
        speaker.engine.playWontPasteSound(for: first) // Consumed. Fall back to Start.
        let played = speaker.settle()
        try #require(played.samples.count == 6)
        let a = try #require(played.samples[0])
        let b = try #require(played.samples[1])
        #expect(a != b)
        #expect(played.samples[2] == a)
        #expect(played.samples[3] == b)
        #expect(played.samples[4] == stop)
        #expect(played.samples[5] == a || played.samples[5] == b)
        #expect(played.volumes.allSatisfy { $0 == 0.65 })
        speaker.engine.playStartSound(recording: second)
        speaker.engine.playWontPasteSound(for: second)
        _ = speaker.settle()
        weak var beforeRestart = speaker.latestPlayer
        #expect(beforeRestart != nil)
        speaker.engine.playStartSound(recording: first)
        _ = speaker.settle()
        #expect(beforeRestart == nil)
    }

    @Test func silentOrBrokenPicksHaveDifferentFallbacks() throws {
        let room = try Room()
        defer { room.remove() }
        let plan = RecordingSoundPlan(start: [room.custom], stop: [room.usual], volume: 0, varyPitch: true)
        let speaker = Speaker(room, plan: plan)
        speaker.engine.playStartSound(gongRoom: room.library)
        speaker.engine.playStopSound(gongRoom: room.library)
        #expect(speaker.settle().sounds.isEmpty)
        let bad = room.library.folder.appending(path: "broken.wav")
        try Data("broken".utf8).write(to: bad)
        let player = RecordingSoundPlayer { _ in true }
        player.prepare(.init(start: [bad], stop: [bad, room.custom], volume: 1, varyPitch: false))
        #expect(player.play(start: true) == .unavailable)
        #expect(player.play(start: false) == .accepted)
    }

    @Test func delayedStopAndNextStartKeepIndependentPlayers() throws {
        let room = try Room()
        defer { room.remove() }
        for firstStart in [true, false] {
            weak var first: AVAudioPlayer?
            weak var other: AVAudioPlayer?
            var attempts = 0
            let player = RecordingSoundPlayer { cue in
                attempts += 1
                if attempts == 1 { first = cue }
                if attempts == 2 { other = cue }
                return attempts != 3
            }
            player.prepare(.init(start: [room.custom], stop: [room.usual], volume: 0.65, varyPitch: false))
            #expect(player.play(start: firstStart) == .accepted)
            #expect(player.play(start: !firstStart) == .accepted)
            #expect(first != nil && other != nil && first !== other)
            #expect(player.play(start: firstStart) == .unavailable)
            #expect(first != nil && other != nil)
            #expect(player.play(start: firstStart) == .accepted)
            #expect(attempts == 4)
            withExtendedLifetime(player) { #expect(other != nil) }
        }
    }

    @Test func refusedCustomPlaybackFallsBackOnceToTheBuiltInSound() throws {
        let room = try Room()
        defer { room.remove() }
        let speaker = Speaker(room, customStart: room.custom, reject: room.custom)
        speaker.engine.playStartSound()
        #expect(speaker.settle().sounds == ["custom.wav", "usual.wav"])
        speaker.engine.playStopSound()
        #expect(speaker.settle().sounds == ["custom.wav", "usual.wav", "usual.wav"])
    }

    @MainActor @Test func soundEffectsPlaceGongsAfterCategoriesWithoutChangingSharedStars() throws {
        let room = try Room()
        let suite = "SoundEffects." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { room.remove(); defaults.removePersistentDomain(forName: suite) }
        let folder = room.library.folder
        try room.star(["B"])
        let clips = ["escape", "usual", "custom"].map { id in
            RecordingClip(id: id, name: id, source: "fixture", milliseconds: 100,
                          favourite: id != "usual", goodStart: id == "custom", goodEnd: false, isNew: false)
        }
        try JSONEncoder().encode(clips).write(to: folder.appending(path: "library.json"))
        let library = RecordingSoundLibrary(folder: folder, defaults: defaults, gongSource: { room.library }) {}
        #expect(library.clips.map(\.id) == ["custom", "gong_B:A", "gong_B:B", "gong_A:A", "gong_A:B", "gong_C:A", "gong_C:B", "usual", "escape"])
        try library.star(clips[2], on: false)
        #expect(library.clips.first?.id == "gong_B:A")
        try library.star(clips[2], on: true)
        #expect(library.clips.first?.id == "custom")
        var selection = library.selection
        selection.start.insert("custom")
        selection.stop.insert("gong_A:A")
        #expect(library.apply(selection))
        let stop = try #require(library.plan.stop.first)
        #expect(stop.lastPathComponent == "A-1.wav")
        #expect(library.plan.stop.count == 1)
        #expect(library.plan.start.map(\.lastPathComponent) == ["custom.wav"])
        #expect(try room.library.selection().gongs.map(\.id) == ["B"])
        let gong = try #require(library.clips.first { $0.id == "gong_A:A" })
        try library.star(gong, on: true)
        #expect(try room.library.selection().gongs.map(\.id) == ["B"])
        try library.setSend(gong, on: true)
        #expect(try room.library.selection().gongs.map(\.id) == ["A", "B"])
        try library.star(gong, on: false)
        library.reload()
        let unstarred = try #require(library.clips.first { $0.id == "gong_A:A" })
        #expect(!unstarred.favourite && unstarred.codexSend == true)
        try library.setSend(unstarred, on: false)
        try library.setSend(unstarred, on: true)
        let selected = try #require(library.clips.first { $0.id == "gong_A:A" })
        #expect(selected.favourite)
        try library.setSend(selected, on: false)
        #expect(library.clips.first { $0.id == "gong_A:A" }?.favourite == true)
        #expect(try room.library.selection().gongs.map(\.id) == ["B"])
        #expect(library.selection == selection)
    }

    @MainActor @Test func recordingSwitchesRestoreTheirOwnAudioSettingsAndLeaveSendAlone() throws {
        let room = try Room()
        let suite = "RoleSwitches." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { room.remove(); defaults.removePersistentDomain(forName: suite) }
        defaults.set("click.wav", forKey: CustomSoundManager.SoundType.start.filenameKey)
        defaults.set("custom", forKey: CustomSoundManager.SoundType.start.selectionKey)
        let changes = NotificationCenter()
        let manager = CustomSoundManager(defaults: defaults, changes: changes)
        manager.selectBuiltInSound(.sound2, for: .stop)
        let library = RecordingSoundLibrary(folder: room.library.folder, defaults: defaults,
                                            recordingSounds: manager, gongSource: { room.library }) {}
        try library.setSendEnabled(true)
        let saved = RecordingSoundSelection(start: ["gong_A:A"], stop: ["gong_A:B"])
        #expect(library.apply(saved))
        library.startEnabled = false
        #expect(manager.soundSelection(for: .start) == .none)
        #expect(library.stopEnabled && library.sendEnabled)
        library.stopEnabled = false
        #expect(!library.startEnabled && !library.stopEnabled && library.sendEnabled)
        let restored = CustomSoundManager(defaults: defaults, changes: changes)
        let next = RecordingSoundLibrary(folder: room.library.folder, defaults: defaults,
                                        recordingSounds: restored, gongSource: { room.library }) {}
        #expect(!next.startEnabled && !next.stopEnabled && next.sendEnabled)
        next.startEnabled = true
        #expect(restored.soundSelection(for: .start) == .custom("click.wav"))
        #expect(!next.stopEnabled)
        next.stopEnabled = true
        #expect(restored.soundSelection(for: .stop) == .builtIn(.sound2))
        #expect(next.selection == saved)
        #expect(next.plan.start.first?.lastPathComponent == "A-1.wav")
        #expect(next.plan.stop.first?.lastPathComponent == "A-2.wav")
    }

    @MainActor @Test func nativeSendSwitchAndIndependentSoundsSurviveReopening() throws {
        let room = try Room()
        let suite = "IndependentSounds." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { room.remove(); defaults.removePersistentDomain(forName: suite) }
        let folder = room.library.folder
        let mode = room.library.sounds.appending(path: ".send-mode.json")
        let cue = RecordingClip(id: "usual", name: "Tap", source: "fixture", milliseconds: 100,
                                favourite: false, goodStart: false, goodEnd: false, isNew: false)
        try JSONEncoder().encode([cue]).write(to: folder.appending(path: "library.json"))
        try room.star(["A", "C"])
        defaults.set(false, forKey: "AgentFlowUsePicksAndGongs")
        func open() -> RecordingSoundLibrary {
            RecordingSoundLibrary(folder: folder, defaults: defaults, gongSource: { room.library }) {}
        }
        let library = open()
        #expect(!library.sendEnabled && library.sendAvailable)
        #expect(!library.useStartPicks && !library.useStopPicks)
        try library.setSendEnabled(true)
        #expect(try JSONDecoder().decode(String.self, from: Data(contentsOf: mode)) == "on")
        #expect(!library.useStartPicks && !library.useStopPicks)
        let first = try #require(library.clips.first { $0.id == "gong_A:A" })
        let second = try #require(library.clips.first { $0.id == "gong_A:B" })
        #expect(second.name == first.name + " V2")
        try library.setSend(first, on: false)
        try library.setSend(cue, on: true)
        #expect(try room.library.selection().sendKeys == ["A:B", "C", "cue:usual"])
        let reopened = open()
        #expect(reopened.sendEnabled)
        #expect(reopened.clips.first { $0.id == first.id }?.codexSend == false)
        #expect(reopened.clips.first { $0.id == second.id }?.codexSend == true)
        #expect(reopened.clips.first { $0.id == cue.id }?.codexSend == true)
        try reopened.setSendEnabled(false)
        #expect(!open().sendEnabled)
        #expect(try room.library.selection().sendKeys == ["A:B", "C", "cue:usual"])
        try reopened.setSend(first, on: true)
        #expect(try room.library.selection().sendKeys == ["A", "C", "cue:usual"])
        try Data("broken".utf8).write(to: mode)
        #expect(!open().sendEnabled)
        try Data(#""follow""#.utf8).write(to: mode)
        defaults.set(true, forKey: "AgentFlowUsePicksAndGongs")
        #expect(open().sendEnabled)
        try FileManager.default.removeItem(at: mode)
        #expect(open().sendEnabled)
    }

    @MainActor @Test func standaloneSoundEffectsUseTheSharedGongsWithoutAPrivateCatalogue() throws {
        let room = try Room()
        defer { room.remove() }
        let suite = "SoundEffects." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let folder = room.library.folder
        let library = RecordingSoundLibrary(folder: folder, defaults: defaults, gongSource: { room.library }) {}
        #expect(library.clips.count == 6)
        #expect(library.plan.start.isEmpty)
        let labels = ["gong_C": ["end"]]
        try JSONEncoder().encode(labels).write(to: folder.appending(path: "ratings.json"))
        library.reload()
        var picks = library.selection
        picks.usePicks(from: library.clips)
        #expect(picks.stop == ["gong_C:A", "gong_C:B"])
        #expect(library.clips.first { $0.id == "gong_C:A" }?.favourite == true)
        #expect(library.selection.stop.isEmpty)
        #expect(try !room.library.selection().hasStars)
    }

    @MainActor @Test(.timeLimit(.minutes(1)))
    func linkedPicksFollowTwoWebEditsWithoutOpeningSettings() async throws {
        let room = try Room()
        let folder = room.library.folder
        let suite = "SharedSoundTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { room.remove(); defaults.removePersistentDomain(forName: suite) }
        let file = folder.appending(path: "ratings.json")
        let pitch = room.library.sounds.appending(path: ".send-pitch.json")
        try Data("1\n".utf8).write(to: folder.appending(path: ".shared-picks-v1"))
        try Data(#"{"gong_A":["start","star"]}"#.utf8).write(to: file)
        let (changes, continuation) = AsyncStream<Void>.makeStream()
        defer { continuation.finish() }
        let library = RecordingSoundLibrary(folder: folder, defaults: defaults, gongSource: { room.library }) {
            continuation.yield(())
        }
        #expect(library.sharedPicks)
        #expect(library.selection.start == ["gong_A:A", "gong_A:B"])
        var next = changes.makeAsyncIterator()
        try Data(#"{"gong_A":["star"],"gong_B":["end"]}"#.utf8).write(to: file, options: .atomic)
        _ = await next.next()
        #expect(library.plan.start.isEmpty)
        #expect(library.plan.stop.first?.lastPathComponent == "B-1.wav")
        try Data(#"{"gong_A":["star"],"gong_B":[]}"#.utf8).write(to: file, options: .atomic)
        _ = await next.next()
        #expect(library.plan.stop.isEmpty)
        try Data("true".utf8).write(to: pitch, options: .atomic)
        _ = await next.next()
        #expect(library.plan.varyPitch)
        try room.star(["C"])
        library.reload()
        #expect(library.clips.first { $0.id == "gong_C:A" }?.codexSend == true)
        #expect(library.selection.stop.isEmpty)
    }

    @MainActor @Test func resetWhileMatchingIsSavingUsesTheLatestAmount() async throws {
        let room = try Room()
        let folder = room.library.folder
        let suite = "SharedSoundTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { room.remove(); defaults.removePersistentDomain(forName: suite) }
        try Data("1\n".utf8).write(to: folder.appending(path: ".shared-picks-v1"))
        try Data("{}".utf8).write(to: folder.appending(path: "ratings.json"))
        let match = room.library.sounds.appending(path: ".match.json")
        var writes: [Int] = []
        let (started, signal) = AsyncStream<Void>.makeStream()
        let (release, resume) = AsyncStream<Void>.makeStream()
        let library = RecordingSoundLibrary(folder: folder, defaults: defaults, writeMatch: { amount in
            writes.append(amount)
            if amount == 30 {
                signal.yield(())
                for await _ in release { break }
            }
            try JSONEncoder().encode(["amount": amount]).write(to: match, options: .atomic)
        }, gongSource: { room.library }, notify: {})
        let first = library.setMatching(30)
        for await _ in started { break }
        #expect(library.pendingMatch == 30)
        _ = library.setMatching(60)
        let reset = library.setMatching(100)
        #expect(library.pendingMatch == 100)
        resume.yield(())
        let saved = await reset.value
        _ = await first.value
        #expect(saved && writes == [30, 100])
        #expect(library.matching == 100 && library.pendingMatch == nil)
    }

    @MainActor @Test func linkedPicksMergeOneRoleAndKeepIndependentVolume() async throws {
        let room = try Room()
        let folder = room.library.folder
        let suite = "SharedSoundTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { room.remove(); defaults.removePersistentDomain(forName: suite) }
        let file = folder.appending(path: "ratings.json")
        let pitch = room.library.sounds.appending(path: ".send-pitch.json")
        let match = room.library.sounds.appending(path: ".match.json")
        let receipt = folder.appending(path: ".matched.json")
        try Data("1\n".utf8).write(to: folder.appending(path: ".shared-picks-v1"))
        try Data(#"{"gong_A":["start","star"]}"#.utf8).write(to: file)
        try room.star(["C"])
        var changes = 0
        let library = RecordingSoundLibrary(folder: folder, defaults: defaults, writeMatch: { amount in
            if amount == 10 { throw CocoaError(.fileWriteUnknown) }
            try JSONEncoder().encode(["amount": amount]).write(to: match, options: .atomic)
            try JSONEncoder().encode(["amount": amount]).write(to: receipt, options: .atomic)
        }, gongSource: { room.library }, notify: { changes += 1 })
        var edit = library.selection
        edit.stop = ["gong_B:A"]
        try Data(#"{"gong_A":["start","star"],"gong_B":["start","custom"],"unknown":["other"]}"#.utf8)
            .write(to: file, options: .atomic)
        #expect(library.apply(edit))
        #expect(library.selection.start == ["gong_A:A", "gong_A:B", "gong_B:A", "gong_B:B"])
        #expect(library.selection.stop == ["gong_B:A"])
        let saved = try JSONDecoder().decode([String: Set<String>].self, from: Data(contentsOf: file))
        #expect(saved["unknown"] == ["other"])
        #expect(saved["gong_B:A"] == ["start", "end", "star", "custom"])
        edit = library.selection
        edit.varyPitch = true
        edit.volume = 0.37
        #expect(library.apply(edit))
        #expect(try JSONDecoder().decode(Bool.self, from: Data(contentsOf: pitch)))
        #expect(try room.library.selection().gongs.map(\.id) == ["C"])
        let before = changes
        let matched = await library.setMatching(0).value
        #expect(matched && library.matching == 0)
        #expect(changes == before + 1)
        let refused = await library.setMatching(10).value
        #expect(!refused && library.matching == 0)
        let restored = RecordingSoundLibrary(folder: folder, defaults: defaults, gongSource: { room.library }) {}
        #expect(restored.selection == edit)
        #expect(restored.matching == 0)
        try Data("{".utf8).write(to: file, options: .atomic)
        restored.reload()
        #expect(restored.selection == edit)
        edit.stop.removeAll()
        #expect(!restored.apply(edit))
        #expect(try Data(contentsOf: file) == Data("{".utf8))
    }

    @Test func extensionsIsAPrimarySidebarDestination() {
        #expect(ViewType.sidebarItems.contains(.extensions))
        #expect(ViewType.sidebarItems.filter { $0 == .extensions }.count == 1)
    }
}

/// Records each sound on the engine's own queue. — Claude Opus 5.6
private final class Speaker: @unchecked Sendable {
    struct Played {
        var sounds: [String?] = []
        var volumes: [Float] = []
        var samples: [Data?] = []
        var gongs: [String] = []
    }

    private let queue = DispatchQueue(label: "GongRoomPlaybackTests")
    private var played = Played()
    private weak var lastPlayer: AVAudioPlayer?
    var latestPlayer: AVAudioPlayer? { queue.sync { lastPlayer } }
    private(set) var engine: SoundPlaybackEngine!

    init(_ room: Room, customStart: URL? = nil, plan: RecordingSoundPlan? = nil, reject: URL? = nil, muteMarker: URL? = nil) {
        engine = SoundPlaybackEngine(
            queue: queue, muteMarker: muteMarker,
            ring: { [unowned self] player in
                lastPlayer = player
                played.sounds.append(player.url?.lastPathComponent)
                played.volumes.append(player.volume)
                played.samples.append(player.data)
                return reject == nil || player.url != reject
            },
            gongStruck: { [unowned self] name in played.gongs.append(name) }
        )
        engine.setup(defaultStartURL: room.usual, defaultStopURL: room.usual, defaultEscURL: room.escape,
                     customStartURL: customStart, customStopURL: nil, gongRoom: room.library, recordingSounds: plan)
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
        try Data().write(to: folder.appending(path: "send_sound.py"))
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
