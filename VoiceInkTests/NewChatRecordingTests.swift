import Testing
import Foundation
@testable import VoiceInkPlusPlus

@MainActor
private final class NewChatRecordingTestGate {
    private var opened = false
    private var continuation: CheckedContinuation<Void, Never>?
    func wait() async {
        if opened { return }
        await withCheckedContinuation { continuation = $0 }
    }
    func open() { opened = true; continuation?.resume(); continuation = nil }
}

@Suite(.serialized)
@MainActor
struct NewChatRecordingTests {
    @MainActor
    private final class Fixture {
        var time: TimeInterval = 100
        var target: NewChatRecordingHarness? = .codex
        var state: NewChatRecordingCapture = .idle
        var allowed = true
        var launched: [(UUID, NewChatRecordingHarness)] = []
        var canceled: [UUID] = []
        var statuses: [NewChatRecordingStatus] = []
        var completions: [UUID: (Bool) -> Void] = [:]
        var starts = 0
        var intents = [CodexSendIntent]()
        var canPin = true
        var hasCompletedLaunchReset = true
        var stopControl = RecordingStopControl()
        var finished = [UUID]()
        var audioReady = false
        @discardableResult
        func reserve() -> UUID {
            let id = UUID()
            state = .voice(id)
            stopControl.begin(id, at: time)
            return id
        }
        func stop(_ id: UUID, at sentAt: TimeInterval) -> Bool {
            guard state == .voice(id) else { return false }
            switch stopControl.request(id, sentAt: sentAt, ready: audioReady) {
            case .refused: return false
            case .alreadyRequested, .waitForAudio: return true
            case .finish: finished.append(id); return true
            }
        }
        func command(_ action: NewChatRecordingRequest.Action, sentAt: TimeInterval? = nil) -> NewChatRecordingRequest {
            .init(id: UUID(), sentAt: sentAt ?? time, action: action, expiresAt: (sentAt ?? time) + 2)
        }
        var startSucceeds = true
        var startGate: NewChatRecordingTestGate?
        let startEntered = NewChatRecordingTestGate()
        var timeout: UInt64 = 10_000_000_000
        lazy var coordinator = NewChatRecordingCoordinator(
            selectedHarness: { [unowned self] in target },
            capture: { [unowned self] in state },
            inputAllowed: { [unowned self] in allowed },
            launch: { [unowned self] id, target, completion in
                launched.append((id, target)); completions[id] = completion
            },
            cancelLaunch: { [unowned self] in canceled.append($0) },
            reserveIfReady: { [unowned self] in hasCompletedLaunchReset ? reserve() : nil },
            reserveCodexSend: { [unowned self] intent, expiry in
                guard canPin, time < expiry, state == .idle else { return nil }
                intents.append(intent)
                return reserve()
            },
            ownsCodexSend: { [unowned self] in !intents.isEmpty && state != .idle },
            start: { [unowned self] reservation, isCurrent, didReserve in
                starts += 1
                guard isCurrent(), startSucceeds else {
                    if let reservation, state == .voice(reservation) {
                        state = .idle
                        stopControl.end(reservation)
                    }
                    startEntered.open()
                    return false
                }
                if reservation == nil { didReserve(reserve()) }
                startEntered.open()
                await startGate?.wait()
                return isCurrent()
            },
            stop: { [unowned self] id, sentAt in stop(id, at: sentAt) },
            hasRequestedStop: { [unowned self] in
                guard case .voice(let id) = state else { return false }
                return stopControl.isStopping(id)
            },
            lastStopAt: { [unowned self] in stopControl.lastStopAt },
            publish: { [unowned self] in statuses.append($0) },
            now: { [unowned self] in time },
            timeoutNanoseconds: timeout
        )
        func request(_ id: UUID = UUID()) -> NewChatRecordingRequest { .init(id: id, sentAt: time) }
        func finish(_ id: UUID, success: Bool = true) { completions[id]?(success) }
    }

    @Test func sendAgentFlowProtocolRequiresDeadlineAndRejectsCallerTargets() throws {
        let f = Fixture()
        f.coordinator.receive(.init(id: UUID(), sentAt: f.time, action: .recordingStatus))
        let status = try #require(f.statuses.last)
        let fields = status.replyFields(providerPID: 99, recording: false, starting: false)
        #expect(fields["recordingCodexSendProtocol"] as? Int == 1)
        #expect(f.intents.isEmpty && f.launched.isEmpty && f.starts == 0)
        for action in ["sendToCurrentCodexChat", "sendToNewCodexChat"] {
            let id = UUID().uuidString
            var request: [AnyHashable: Any] = ["version": 1, "sentAt": 100.0, "action": action]
            #expect(NewChatRecordingRequest.decode(object: id, userInfo: request) == nil)
            request["expiresAt"] = 101.0
            let decoded = try #require(NewChatRecordingRequest.decode(object: id, userInfo: request))
            #expect(decoded.action.rawValue == action)
            for extra in ["threadId", "prompt", "cwd", "target"] {
                var bad = request
                bad[extra] = "untrusted"
                #expect(NewChatRecordingRequest.decode(object: id, userInfo: bad) == nil)
            }
        }
    }

    @Test func sendAgentFlowReservesOnlyFreshVoiceAndNeverLaunchesOrAdopts() async throws {
        for action in [NewChatRecordingRequest.Action.sendToCurrentCodexChat, .sendToNewCodexChat] {
            let f = Fixture()
            f.target = .claudeCode
            let request = f.command(action)
            f.coordinator.receive(request)
            let owner = f.state
            #expect(owner != .idle)
            #expect(f.intents == [action.codexSend!])
            f.coordinator.receive(request)
            await f.startEntered.wait()
            for _ in 0..<20 where f.coordinator.isCreatingChat { await Task.yield() }
            f.coordinator.receive(request)
            #expect(f.statuses.last?.phase == .ready)
            #expect(f.statuses.last?.action == action)
            #expect(f.statuses.last?.target == nil)
            f.coordinator.receive(f.request())
            #expect(f.statuses.last?.reason == .busy)
            f.coordinator.receive(f.command(.sendToNewCodexChat))
            #expect(f.statuses.last?.reason == .busy)
            #expect(f.state == owner && f.starts == 1 && f.intents.count == 1 && f.launched.isEmpty)
            f.audioReady = true
            f.coordinator.receive(f.command(.stopRecording))
            #expect(f.finished.count == 1)
        }
    }

    @Test func sendAgentFlowCannotInheritBusyExpiredOrUnpinnedDestination() async {
        for state in [NewChatRecordingCapture.voice(UUID()), .unavailable, .idle] {
            let f = Fixture()
            f.state = state
            f.canPin = false
            let old = f.command(.sendToCurrentCodexChat)
            f.coordinator.receive(old)
            #expect(f.statuses.last?.phase == .failed)
            #expect(f.state == state)
            f.state = .idle
            f.canPin = true
            f.coordinator.receive(old)
            #expect(f.statuses.last?.phase == .failed)
            f.coordinator.receive(f.command(.stopRecording))
            f.coordinator.receive(f.command(.sendToNewCodexChat, sentAt: 99.9))
            #expect(f.statuses.last?.reason == .stale)
            f.coordinator.receive(f.command(.sendToCurrentCodexChat, sentAt: 90))
            #expect(f.statuses.last?.reason == .stale)
            await Task.yield()
            #expect(f.starts == 0 && f.state == .idle && f.launched.isEmpty && f.intents.isEmpty)
        }
    }

    @Test func wireRequestRejectsMalformedExpandedAndBooleanFields() {
        let id = UUID()
        let fields: [AnyHashable: Any] = ["version": 1, "action": "start", "sentAt": 100.0]
        #expect(NewChatRecordingRequest.decode(object: id.uuidString, userInfo: fields) == .init(id: id, sentAt: 100))
        for (key, value) in [("version", true as Any), ("version", 2), ("action", "toggle"), ("sentAt", true), ("sentAt", Double.infinity)] {
            var bad = fields; bad[key] = value
            #expect(NewChatRecordingRequest.decode(object: id.uuidString, userInfo: bad) == nil)
        }
        var expanded = fields; expanded["target"] = "codex"
        #expect(NewChatRecordingRequest.decode(object: id.uuidString, userInfo: expanded) == nil)
        #expect(NewChatRecordingRequest.decode(object: "bad", userInfo: fields) == nil)
        #expect(NewChatRecordingRequest.decode(object: id.uuidString, userInfo: nil) == nil)
    }

    @Test func oneCanonicalPreferenceDefaultsToCodexAndRejectsUnknownExplicitTarget() {
        let name = "NewChatRecordingTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(NewChatRecordingHarness.selected(in: defaults) == .codex)
        for target in NewChatRecordingHarness.allCases {
            defaults.set(target.rawValue, forKey: NewChatRecordingHarness.preferenceKey)
            #expect(NewChatRecordingHarness.selected(in: defaults) == target)
        }
        defaults.set("claudeDesktop", forKey: NewChatRecordingHarness.preferenceKey)
        #expect(NewChatRecordingHarness.selected(in: defaults) == nil)
        #expect(defaults.string(forKey: NewChatRecordingHarness.preferenceKey) == "claudeDesktop")
    }

    @Test func existingVoiceStartIsAdoptedAndRetriesCreateOnlyOneChat() {
        let f = Fixture(); let captureID = UUID(); f.state = .voice(captureID)
        let request = f.request()
        f.coordinator.receive(request); f.coordinator.receive(request)
        #expect(f.launched.count == 1)
        f.finish(request.id)
        f.coordinator.receive(request); f.finish(request.id)
        #expect(f.launched.count == 1)
        #expect(f.starts == 0)
        #expect(f.state == .voice(captureID))
        #expect(f.statuses.last?.phase == .ready)
        f.coordinator.cancel()
    }

    @Test func idleRequestWaitsForReadyThenReservesOneStartDespiteDuplicateAck() async {
        let f = Fixture(); let gate = NewChatRecordingTestGate(); f.startGate = gate
        let request = f.request(); f.coordinator.receive(request)
        #expect(f.starts == 0)
        f.finish(request.id)
        await f.startEntered.wait()
        f.finish(request.id); f.coordinator.receive(request)
        #expect(f.starts == 1)
        #expect(f.statuses.last?.phase == .creating)
        gate.open()
        for _ in 0..<20 where f.statuses.last?.phase != .ready { await Task.yield() }
        #expect(f.statuses.last?.phase == .ready)
        #expect(f.launched.count == 1)
        f.coordinator.cancel()
    }

    @Test func separateRequestCannotReplaceInFlightChatAndBusyRetryStaysRejected() {
        let f = Fixture(); f.state = .voice(UUID())
        let first = f.request(); let second = f.request()
        f.coordinator.receive(first); f.coordinator.receive(second)
        #expect(f.statuses.last?.reason == .busy)
        #expect(f.coordinator.isCreatingChat)
        f.finish(first.id); f.coordinator.receive(second)
        #expect(f.launched.count == 1)
        #expect(f.statuses.last?.reason == .busy)
        #expect(!f.coordinator.isCreatingChat)
        f.coordinator.cancel()
    }

    @Test func targetIsFrozenOnceBeforeAsyncLaunch() {
        let f = Fixture(); f.state = .voice(UUID()); f.target = .claudeCode
        let request = f.request(); f.coordinator.receive(request)
        f.target = .codex
        f.finish(request.id)
        #expect(f.launched.first?.1 == .claudeCode)
        #expect(f.statuses.last?.target == .claudeCode)
        f.coordinator.cancel()
    }

    @Test func staleFutureLockedUnavailableAndUnknownTargetsHaveNoEffects() {
        for scenario in 0..<5 {
            let f = Fixture()
            var request = f.request()
            switch scenario {
            case 0: request = .init(id: request.id, sentAt: 94)
            case 1: request = .init(id: request.id, sentAt: 102)
            case 2: f.allowed = false
            case 3: f.state = .unavailable
            default: f.target = nil
            }
            f.coordinator.receive(request)
            #expect(f.launched.isEmpty)
            #expect(f.starts == 0)
            #expect(f.statuses.last?.phase == .failed)
            f.coordinator.cancel()
        }
    }

    @Test func lockCancelsPendingLaunchAndLateCompletionCannotStartAudio() {
        let f = Fixture(); let request = f.request(); f.coordinator.receive(request)
        f.allowed = false; f.coordinator.captureDidChange(); f.finish(request.id)
        #expect(f.canceled == [request.id])
        #expect(f.starts == 0)
        #expect(f.statuses.last?.reason == .locked)
        f.coordinator.cancel()
    }

    @Test func endingOrReplacingOriginalCaptureCancelsLaunchWithoutTouchingNewCapture() {
        for replacement in [NewChatRecordingCapture.idle, .voice(UUID()), .unavailable] {
            let f = Fixture(); f.state = .voice(UUID()); let request = f.request()
            f.coordinator.receive(request)
            f.state = replacement; f.coordinator.captureDidChange(); f.finish(request.id)
            #expect(f.canceled == [request.id])
            #expect(f.starts == 0)
            #expect(f.state == replacement)
            #expect(f.statuses.last?.reason == .captureChanged)
            f.coordinator.cancel()
        }
    }

    @Test func nativeFailurePreservesExistingVoiceAndNeverRetriesCreate() {
        let f = Fixture(); f.state = .voice(UUID()); let before = f.state
        let request = f.request(); f.coordinator.receive(request); f.finish(request.id, success: false)
        f.coordinator.receive(request)
        #expect(f.state == before)
        #expect(f.starts == 0)
        #expect(f.launched.count == 1)
        #expect(f.statuses.last?.reason == .launcherFailed)
        f.coordinator.cancel()
    }

    @Test func deadlineCancelsOnlyLauncherAndIgnoresLateReady() async throws {
        let f = Fixture(); f.timeout = 1_000_000; f.state = .voice(UUID()); let before = f.state
        let request = f.request(); f.coordinator.receive(request)
        try await Task.sleep(nanoseconds: 20_000_000)
        f.finish(request.id)
        #expect(f.canceled == [request.id])
        #expect(f.state == before)
        #expect(f.starts == 0)
        #expect(f.statuses.last?.reason == .timedOut)
        f.coordinator.cancel()
    }

    @Test func failedIdleCaptureNeverReportsReady() async {
        let f = Fixture(); f.startSucceeds = false
        let request = f.request(); f.coordinator.receive(request); f.finish(request.id)
        await f.startEntered.wait()
        for _ in 0..<20 where f.statuses.last?.phase != .failed { await Task.yield() }
        #expect(f.statuses.last?.reason == .captureFailed)
        #expect(f.starts == 1)
        f.coordinator.cancel()
    }

    @Test func replayBudgetRejectsFloodRatherThanEvictingFreshTombstones() {
        let f = Fixture(); f.state = .voice(UUID())
        let first = f.request()
        f.coordinator.receive(first); f.finish(first.id)
        for _ in 1..<NewChatRecordingCoordinator.maximumEntries {
            let request = f.request(); f.coordinator.receive(request); f.finish(request.id)
        }
        f.coordinator.receive(f.request())
        #expect(f.launched.count == NewChatRecordingCoordinator.maximumEntries)
        #expect(f.statuses.last?.reason == .overloaded)
        f.coordinator.receive(first)
        #expect(f.launched.count == NewChatRecordingCoordinator.maximumEntries)
        f.time += NewChatRecordingCoordinator.retention + 1
        f.coordinator.receive(first)
        #expect(f.statuses.last?.reason == .stale)
        f.coordinator.cancel()
    }

    @Test func pendingChatCreationParticipatesInCooperativeQuitVeto() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let appDelegate = try String(contentsOf: root.appendingPathComponent("VoiceInk/AppDelegate.swift"), encoding: .utf8)
        #expect(appDelegate.contains("newChatRecordingService?.isCreatingChat == true"))
        #expect(AppDelegate.shouldBlockTermination(hasInFlightSessions: false, hasPendingRecordingStart: true))
    }
    @Test func hchatRecordingWireUsesOnlyExplicitDirectionalActions() {
        for action in [NewChatRecordingRequest.Action.startRecording, .stopRecording, .recordingStatus] {
            let id = UUID()
            var fields: [AnyHashable: Any] = ["version": 1, "action": action.rawValue, "sentAt": 100.0]
            if action != .recordingStatus { fields["expiresAt"] = 101.0 }
            let result = NewChatRecordingRequest.decode(object: id.uuidString, userInfo: fields)
            #expect(result == .init(id: id, sentAt: 100, action: action, expiresAt: action != .recordingStatus ? 101 : nil))
        }
    }

    @Test func hchatStatusDoesNotLaunchStartOrChangeCapture() {
        let f = Fixture(); f.target = nil; f.allowed = false
        let before = UUID(); f.state = .voice(before)
        f.coordinator.receive(.init(id: UUID(), sentAt: f.time, action: .recordingStatus))
        #expect(f.launched.isEmpty && f.starts == 0 && f.canceled.isEmpty)
        #expect(f.state == .voice(before) && !f.coordinator.isCreatingChat)
        #expect(f.statuses.last?.action == .recordingStatus && f.statuses.last?.phase == .ready)
    }

    @Test func hchatRecordingStartsOnceWithoutCreatingOrSelectingAChat() async {
        let f = Fixture(); f.target = nil
        let request = NewChatRecordingRequest(id: UUID(), sentAt: f.time, action: .startRecording, expiresAt: f.time + 5)
        f.coordinator.receive(request); f.coordinator.receive(request)
        await f.startEntered.wait()
        for _ in 0..<20 where f.statuses.last?.phase != .ready { await Task.yield() }
        f.coordinator.receive(request)
        #expect(f.starts == 1 && f.launched.isEmpty && f.canceled.isEmpty)
        #expect(f.statuses.last?.phase == .ready && f.statuses.last?.action == .startRecording)
        #expect(f.statuses.last?.target == nil)
        f.coordinator.cancel()
    }

    @Test func hchatRepeatedStartAdoptsExistingCaptureWithoutAToggle() {
        let f = Fixture(); let before = UUID(); f.state = .voice(before)
        for _ in 0..<3 {
            f.coordinator.receive(.init(id: UUID(), sentAt: f.time, action: .startRecording, expiresAt: f.time + 5))
            #expect(f.statuses.last?.phase == .ready)
        }
        #expect(f.starts == 0 && f.launched.isEmpty && f.canceled.isEmpty)
        #expect(f.state == .voice(before))
    }

    @Test func hchatLateOrLockedStartDoesNotTouchCaptureOrLaunch() async {
        for locked in [false, true] {
            let f = Fixture(); f.allowed = !locked
            f.coordinator.receive(.init(id: UUID(), sentAt: f.time, action: .startRecording, expiresAt: f.time + 0.05))
            f.time += 1
            for _ in 0..<20 { await Task.yield() }
            #expect(f.state == .idle && f.launched.isEmpty && f.canceled.isEmpty)
            #expect(f.statuses.last?.phase == .failed)
            f.coordinator.cancel()
        }
    }

    @Test func hchatStatusCannotStealAnExistingCreationOrRecordingReservation() {
        let f = Fixture(); let first = f.request(); f.coordinator.receive(first)
        f.coordinator.receive(.init(id: UUID(), sentAt: f.time, action: .recordingStatus))
        #expect(f.coordinator.isCreatingChat && f.launched.count == 1 && f.starts == 0)
        f.finish(first.id, success: false)
        #expect(f.statuses.last?.id == first.id && f.statuses.last?.reason == .launcherFailed)
        f.coordinator.cancel()
    }

    @Test func hchatOriginalExpiryIsRequiredAndCannotBeRemintedAtDispatch() {
        let id = UUID()
        let fields: [AnyHashable: Any] = ["version": 1, "action": "startRecording", "sentAt": 100.0, "expiresAt": 100.1]
        let r = NewChatRecordingRequest.decode(object: id.uuidString, userInfo: fields)!
        #expect(r.isFresh(at: 100.05)); #expect(!r.isFresh(at: 100.2))
        for value in [true as Any, 100.0, 106.0, Double.infinity] {
            var bad = fields; bad["expiresAt"] = value
            #expect(NewChatRecordingRequest.decode(object: id.uuidString, userInfo: bad) == nil)
        }
        var missing = fields; missing["expiresAt"] = nil
        #expect(NewChatRecordingRequest.decode(object: id.uuidString, userInfo: missing) == nil)
    }

    @Test func onlyStatusReportsPauseAndOnlyOnAPausedSession() throws {
        let f = Fixture()
        f.coordinator.receive(.init(id: UUID(), sentAt: f.time, action: .recordingStatus))
        var status = try #require(f.statuses.last)
        let session = RecordingSession()
        session.microphoneOff = true
        for state in [RecordingState.recording, .paused, .recording] {
            session.liveRecordingState = state
            let reply = status.replyFields(providerPID: 42, recording: false, starting: false,
                                           paused: session.liveRecordingState == .paused)
            #expect(reply["paused"] as? Bool == (state == .paused))
            #expect(reply["recording"] as? Bool == false)
            #expect(reply["stopping"] as? Bool == false)
        }
        for action in [NewChatRecordingRequest.Action.start, .startRecording, .stopRecording,
                       .sendToCurrentCodexChat, .sendToNewCodexChat] {
            status.action = action
            #expect(status.replyFields(providerPID: 42, recording: false, starting: false, paused: true)["paused"] == nil)
        }
        #expect(f.starts == 0 && f.launched.isEmpty && f.intents.isEmpty)
    }

    @Test func pauseSignalSurvivesImmediateResumeAndOnlyFiresOnEntry() {
        let session = RecordingSession()
        var names: [String] = []
        var payloads: [[String: Int]] = []
        let token = NewChatRecordingService.observePause(session.$liveRecordingState) { name, fields in
            names.append(name.rawValue)
            payloads.append(fields)
        }
        defer { token.cancel() }
        session.microphoneOff = true
        session.liveRecordingState = .recording
        #expect(names.isEmpty)
        session.liveRecordingState = .paused
        session.liveRecordingState = .paused
        session.liveRecordingState = .recording
        #expect(names.count == 1)
        session.liveRecordingState = .paused
        session.liveRecordingState = .idle
        #expect(names == Array(repeating: "com.ethansk.agentflow.recordingPaused.v1", count: 2))
        #expect(payloads == Array(repeating: ["version": 1, "providerPid": Int(getpid())], count: 2))
    }

    @Test func hchatStateReplyPreservesLegacySchemaAndNeverContradictsRecording() {
        let old = NewChatRecordingStatus(id: UUID(), target: .codex, phase: .ready, reason: .none)
        let fields = old.replyFields(providerPID: 42, recording: true, starting: true)
        #expect(Set(fields.keys) == Set(["version", "phase", "reason", "target"]))
        #expect(fields["target"] as? String == "codex")
        var status = old
        status.action = .recordingStatus
        let state = status.replyFields(providerPID: 42, recording: true, starting: true)
        #expect(state["recording"] as? Bool == true)
        #expect(state["starting"] as? Bool == false)
        #expect(state["recordingStartOnlyProtocol"] as? Int == 1)
        #expect(state["action"] as? String == "recordingStatus")
        #expect(state["providerPid"] as? Int == 42)
    }


    @Test func hchatStopNeedsOriginalDeadlineAndNoToggleOrDestination() {
        let id = UUID().uuidString
        var fields: [AnyHashable: Any] = ["version": 1, "action": "stopRecording", "sentAt": 100.0]
        #expect(NewChatRecordingRequest.decode(object: id, userInfo: fields) == nil)
        for expiry in [true as Any, 100.0, 105.001, Double.infinity] {
            fields["expiresAt"] = expiry
            #expect(NewChatRecordingRequest.decode(object: id, userInfo: fields) == nil)
        }
        fields["expiresAt"] = 101.0
        #expect(NewChatRecordingRequest.decode(object: id, userInfo: fields)?.isFresh(at: 101) == false)
        fields["target"] = "codex"
        #expect(NewChatRecordingRequest.decode(object: id, userInfo: fields) == nil)
    }

    @Test func hchatStartAndPhysicalStopShareReservationBeforeFirstAwait() async throws {
        let f = Fixture()
        f.coordinator.receive(f.command(.startRecording))
        guard case .voice(let id) = f.state else { Issue.record("Start did not reserve synchronously"); return }
        f.coordinator.receive(f.command(.startRecording))
        #expect(f.statuses.last?.phase == .ready)
        #expect(f.stop(id, at: f.time))
        f.coordinator.receive(f.command(.stopRecording))
        await f.startEntered.wait()
        #expect(f.starts == 1 && f.finished.isEmpty)
        #expect(f.state == .voice(id) && f.stopControl.isStopping(id))
        #expect(f.stopControl.request(id, sentAt: f.time, ready: true) == .alreadyRequested)
        #expect(f.launched.isEmpty && f.canceled.isEmpty)
    }

    @Test func physicalStartAndVoiceStopNeverToggleAndCoalesceDuringTail() {
        let f = Fixture()
        let id = f.reserve()
        f.audioReady = true
        let stop = f.command(.stopRecording)
        f.coordinator.receive(stop)
        f.coordinator.receive(stop)
        f.coordinator.receive(f.command(.stopRecording))
        #expect(f.statuses.last?.phase == .ready)
        f.time += 0.01
        f.coordinator.receive(f.command(.startRecording))
        #expect(f.statuses.last?.reason == .busy)
        #expect(f.finished == [id] && f.starts == 0 && f.launched.isEmpty)
        let receipt = f.statuses[0].replyFields(providerPID: 42, recording: true, starting: true, stopping: true)
        #expect(receipt["recordingStopProtocol"] as? Int == 1)
        #expect(receipt["recordingStartOnlyProtocol"] as? Int == 1)
        #expect(receipt["action"] as? String == "stopRecording")
        #expect(receipt["stopping"] as? Bool == true)
        #expect(receipt["recording"] as? Bool == false && receipt["starting"] as? Bool == false)
    }

    @Test func repeatedIdleStopAndLateStartCannotCreateVoiceOrChat() {
        let f = Fixture()
        f.coordinator.receive(f.command(.stopRecording))
        f.coordinator.receive(f.command(.stopRecording))
        #expect(f.statuses.last?.phase == .ready && f.launched.isEmpty)
        f.coordinator.receive(f.command(.startRecording, sentAt: 99.99))
        #expect(f.statuses.last?.reason == .stale && f.state == .idle && f.starts == 0)
    }

    @Test func canceledOrReplacedStartCannotDonateItsEarlyStop() {
        let f = Fixture()
        let a = f.reserve()
        let old = f.command(.stopRecording)
        f.coordinator.receive(old)
        #expect(f.stopControl.isStopping(a))
        f.time += 0.4
        let b = f.reserve()
        f.stopControl.end(a)
        f.audioReady = true
        f.coordinator.receive(old)
        f.coordinator.receive(f.command(.stopRecording, sentAt: 100.1))
        #expect(f.statuses.last?.reason == .captureChanged)
        #expect(f.finished.isEmpty && !f.stopControl.isStopping(b))
        f.coordinator.receive(f.command(.stopRecording))
        #expect(f.finished == [b])
    }

    @Test func voiceStopDuringLaunchCleanupPreventsLateReservation() async {
        let f = Fixture()
        f.hasCompletedLaunchReset = false
        f.coordinator.receive(f.command(.startRecording))
        f.coordinator.receive(f.command(.stopRecording))
        await f.startEntered.wait()
        #expect(f.state == .idle && f.finished.isEmpty && f.launched.isEmpty)
        #expect(f.statuses.last?.action == .stopRecording && f.statuses.last?.phase == .ready)
    }

    @Test func unavailableTypingLockedExpiredStopCannotAct() {
        let f = Fixture()
        let id = f.reserve()
        f.audioReady = true
        f.allowed = false
        f.coordinator.receive(f.command(.stopRecording))
        #expect(f.statuses.last?.reason == .locked)
        f.allowed = true
        f.coordinator.receive(f.command(.stopRecording, sentAt: 98))
        #expect(f.statuses.last?.reason == .stale)
        f.state = .unavailable
        f.coordinator.receive(f.command(.stopRecording))
        #expect(f.statuses.last?.reason == .busy)
        #expect(!f.stopControl.isStopping(id) && f.finished.isEmpty && f.launched.isEmpty)
    }

    @Test func mouseAndKeyboardToggleAfterVoiceReservationFinishSameStart() async throws {
        for fromMouse in [true, false] {
            let f = Fixture()
            f.coordinator.receive(f.command(.startRecording))
            guard case .voice(let id) = f.state else { Issue.record("Missing voice owner"); return }
            let handler = RecordingShortcutModeHandler(
                canHandleShortcutAction: { true }, isRecorderVisible: { false },
                recordingState: { .starting },
                toggleRecorderPanel: { _, route in
                    #expect(route == .primaryCurrentInput)
                    #expect(f.stop(id, at: f.time))
                },
                cancelRecording: { Issue.record("Stop canceled speech") },
                startReservedRecording: { _, _ in Issue.record("Second start") }
            )
            if fromMouse {
                await handler.handlePrimaryMouseActivation(eventTime: 10)
            } else {
                await handler.handleKeyDown(action: .primaryRecording, eventTime: 10, mode: .toggle)
            }
            await f.startEntered.wait()
            #expect(f.stopControl.isStopping(id))
            #expect(f.starts == 1 && f.state == .voice(id))
            handler.reset()
        }
    }

    @Test func physicalStopWhileStartingAcceptsOnlyCommittedOwner() {
        var control = RecordingStopControl()
        let id = UUID()
        #expect(control.request(id, sentAt: 100, ready: false) == .refused)
        control.begin(id, at: 100)
        #expect(control.request(id, sentAt: 100, ready: false) == .waitForAudio)
        control.begin(id, at: 101)
        #expect(control.isStopping(id))
        #expect(control.request(id, sentAt: 102, ready: true) == .alreadyRequested)
        control.end(id)
        #expect(!control.isStopping(id) && control.lastStopAt == 100)
    }
}
