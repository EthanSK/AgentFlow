// The switch that lends Magic Wand's fire to a recording. Synthetic messages only: no
// microphone, no distributed notification, no other app looked up or opened. — Claude Opus 5.6
import Foundation
import Testing
@testable import VoiceInkPlusPlus

@Suite(.serialized)
@MainActor
struct WandRecordingFireTests {
    /// Everything outside the class: its saved choice, its messages and Wand Receiver.
    private final class World {
        let suite = "WandRecordingFire-\(UUID().uuidString)"
        let defaults: UserDefaults
        var sent: [Notification] = []
        var running = true
        var installed = true
        init() { defaults = UserDefaults(suiteName: suite)! }
        deinit { defaults.removePersistentDomain(forName: suite) }

        @MainActor func fire(patience: @escaping () async -> Void = { try? await Task.sleep(for: .seconds(60)) }) -> WandRecordingFire {
            WandRecordingFire(defaults: defaults, send: { [weak self] in self?.sent.append($0) },
                              isRunning: { [weak self] in self?.running == true },
                              location: { [weak self] in self?.installed == true ? URL(fileURLWithPath: "/Wand Receiver.app") : nil },
                              isReceiver: { $0 == 71 }, patience: patience)
        }
        func turn(_ on: Bool) { defaults.set(on, forKey: WandRecordingFirePreference.key) }
        var last: [AnyHashable: Any] { sent.last?.userInfo ?? [:] }
        func says(_ enabled: Bool, _ capturing: Bool, asks: Bool = false) -> Bool {
            last["enabled"] as? Bool == enabled && last["capturing"] as? Bool == capturing && last["asks"] as? Bool == asks
        }
    }

    private func reply(_ status: String, asks: Bool = false, pid: Any = 71, version: Any = 1) -> Notification {
        Notification(name: WandRecordingFire.receiverState, object: nil,
                     userInfo: ["version": version, "pid": pid, "status": status, "asks": asks])
    }

    @Test func previewsLastOnlyForOneLiveCapture() {
        let world = World(), fire = world.fire()
        world.turn(true)
        fire.start(center: NotificationCenter())
        var info = reply("ready").userInfo!
        info["trailPreview"] = true
        let note = Notification(name:WandRecordingFire.receiverState,object:nil,userInfo:info)
        fire.receive(note)
        #expect(!fire.canPreview)
        fire.captureChanged(true)
        fire.receive(note)
        for look in WandRecordingFire.Look.allCases {
            fire.choose(look)
            #expect(world.last["appearance"] as? String == look.rawValue)
            #expect(world.says(true,true))
            fire.choose(look)
            #expect(world.last["appearance"] == nil)
        }
        fire.choose(.nature)
        fire.captureChanged(false)
        #expect(fire.look == nil && !fire.canPreview && world.last["appearance"] == nil)
        fire.captureChanged(true)
        fire.receive(reply("ready"))
        #expect(!fire.canPreview)
    }

    @Test func staysQuietUntilTheSwitchIsOn() {
        #expect(WandRecordingFirePreference.defaultValue == false)
        let world = World(), fire = world.fire()
        fire.start(center: NotificationCenter())
        fire.captureChanged(true)
        fire.captureChanged(false)
        fire.preferenceChanged()
        fire.check()
        #expect(world.sent.isEmpty)
    }

    @Test func followsTheMicrophoneAndNothingElse() throws {
        let world = World()
        world.turn(true)
        let fire = world.fire()
        fire.start(center: NotificationCenter())
        #expect(world.sent.count == 1 && world.says(true, false))
        // Start, a repeated report, pause, resume and stop.
        fire.captureChanged(true)
        fire.captureChanged(true)
        #expect(world.sent.count == 2 && world.says(true, true, asks: true))
        fire.captureChanged(false)
        #expect(world.sent.count == 3 && world.says(true, false))
        fire.captureChanged(true)
        fire.captureChanged(false)
        #expect(world.sent.count == 5 && world.says(true, false))
        for note in world.sent {
            #expect(note.name.rawValue == "com.ethansk.agentflow.recordingFire.v1" && note.object == nil)
            let info = try #require(note.userInfo as? [String: Any])
            #expect(Set(info.keys) == ["version", "pid", "enabled", "capturing", "asks"])
            #expect(info["version"] as? Int == 1)
            #expect(info["pid"] as? Int == Int(ProcessInfo.processInfo.processIdentifier))
        }
    }

    @Test func switchingDuringARecordingTakesEffectAtOnce() {
        let world = World(), fire = world.fire()
        fire.captureChanged(true)
        #expect(world.sent.isEmpty)
        world.turn(true)
        fire.preferenceChanged()
        fire.preferenceChanged()
        #expect(world.sent.count == 1 && world.says(true, true, asks: true))
        world.turn(false)
        fire.preferenceChanged()
        // The microphone is nobody's business once the switch is off.
        #expect(world.sent.count == 2 && world.says(false, false))
        fire.captureChanged(false)
        #expect(world.sent.count == 2)
    }

    @Test func answersTheReceiverOnceWithTheWholeState() {
        let world = World(), fire = world.fire()
        // Off is an answer too. Without it, a Receiver that missed the switch keeps burning.
        fire.captureChanged(true)
        fire.receive(reply("ready", asks: true))
        #expect(world.sent.count == 1 && world.says(false, false))
        world.turn(true)
        fire.receive(reply("ready", asks: true))
        #expect(world.sent.count == 2 && world.says(true, true))
        // An answer ends the exchange. Other senders and shapes get none.
        fire.receive(reply("ready"))
        fire.receive(reply("ready", asks: true, pid: 72))
        fire.receive(reply("ready", asks: true, pid: "71"))
        fire.receive(reply("ready", asks: true, pid: Int.max))
        fire.receive(reply("ready", asks: true, version: 2))
        fire.receive(Notification(name: WandRecordingFire.receiverState))
        #expect(world.sent.count == 2)
    }

    @Test func settingsExplainsWhatIsMissing() async {
        let world = World()
        world.turn(true)
        world.running = false
        world.installed = false
        let fire = world.fire()
        fire.check()
        #expect(fire.receiver == .missing)
        world.installed = true
        fire.check()
        // Being closed is not a reason to ask, or to open anything.
        #expect(fire.receiver == .closed && world.sent.isEmpty)
        world.running = true
        fire.check()
        #expect(fire.receiver == .checking && world.sent.count == 1 && world.says(true, false, asks: true))
        for (status, expected) in [("trailOff", WandRecordingFire.Receiver.trailOff), ("fireOff", .fireOff),
                                   ("paused", .paused), ("ready", .ready), ("something newer", .ready)] {
            fire.receive(reply(status))
            #expect(fire.receiver == expected)
        }
        world.turn(false)
        fire.check()
        #expect(fire.receiver == .checking && world.sent.count == 1)
    }

    @Test func anEarlierReceiverIsRecognisedByItsSilence() async {
        let world = World()
        world.turn(true)
        let fire = world.fire(patience: {})
        fire.check()
        for _ in 0..<1000 where fire.receiver != .outdated { await Task.yield() }
        #expect(fire.receiver == .outdated)
        // One that was only slow to start speaks for itself.
        fire.receive(reply("ready", asks: true))
        #expect(fire.receiver == .ready && world.says(true, false))
        let prompt = world.fire()
        prompt.check()
        prompt.receive(reply("paused"))
        for _ in 0..<50 { await Task.yield() }
        #expect(prompt.receiver == .paused)
    }

    @Test func backupsCarryTheSwitchAndOlderOnesLeaveItAlone() throws {
        let decoder = JSONDecoder()
        let old = try decoder.decode(GeneralBackup.self, from: Data("{}".utf8))
        #expect(old.wandRecordingFireEnabled == nil)
        let on = try decoder.decode(GeneralBackup.self, from: Data(#"{"wandRecordingFireEnabled":true}"#.utf8))
        #expect(try decoder.decode(GeneralBackup.self, from: JSONEncoder().encode(on)).wandRecordingFireEnabled == true)
    }

    // The microphone itself can't run here, so hold its edges in place by position.
    @Test func onlyRealMicrophoneEdgesAreReported() throws {
        let core = try source("VoiceInk/CoreAudioRecorder.swift")
        let start = try section(core, from: "    func startRecording(toOutputFile", to: "    func pauseRecording()")
        #expect(try offset(of: "initiallyPaused {", in: start) < offset(of: "reportCapture(true)", in: start))
        #expect(try offset(of: "captureStartConfirmation.waitForAudio()", in: start) < offset(of: "reportCapture(true)", in: start))
        let pause = try section(core, from: "    func pauseRecording()", to: "    func resumeRecording()")
        #expect(try offset(of: "failedToStop", in: pause) < offset(of: "reportCapture(false)", in: pause))
        let resume = try section(core, from: "    func resumeRecording()", to: "    func stopRecording()")
        #expect(try offset(of: "captureStartConfirmation.waitForAudio()", in: resume) < offset(of: "reportCapture(true)", in: resume))
        let stop = try section(core, from: "    func stopRecording()", to: "    func teardown()")
        #expect(try offset(of: "reportCapture(false)", in: stop) < offset(of: "AudioOutputUnitStop", in: stop))
        let change = try section(core, from: "    func switchDevice(", to: "    private func createAudioUnit()")
        #expect(change.contains("defer { if !wasPaused { reportCapture(isRunning) } }"))
        #expect(change.components(separatedBy: "isRunning = ").count == 4)

        let recorder = try source("VoiceInk/Recorder.swift")
        #expect(recorder.components(separatedBy: "WandRecordingFire").count == 2)
        #expect(recorder.contains("DispatchQueue.main.async { WandRecordingFire.shared.captureChanged(capturing) }"))
        // The browser and Spotify pause stays independent of all this.
        #expect(!(try source("VoiceInk/Notifications/RecordingActivityNotifier.swift")).contains("recordingFire"))
    }

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }
    private func section(_ text: String, from start: String, to end: String) throws -> String {
        let first = try #require(text.range(of: start))
        let last = try #require(text.range(of: end, range: first.upperBound..<text.endIndex))
        return String(text[first.lowerBound..<last.lowerBound])
    }
    private func offset(of needle: String, in text: String) throws -> Int {
        let found = try #require(text.range(of: needle))
        return text.distance(from: text.startIndex, to: found.lowerBound)
    }
}
