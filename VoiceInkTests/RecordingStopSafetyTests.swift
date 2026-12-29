import Foundation
import AppKit
import SwiftUI
import SwiftData
import os
import Testing
import Combine
@testable import VoiceInkPlusPlus

/// Ethan reported recordings that stopped without any Primary, Next or Cancel action.
/// These fixtures pin the bounded repair: optional realtime startup can never end
/// live capture, a superseded result can never touch the newer session that owns the
/// shared Recorder, and a cooperative quit waits for a start that has no card yet.
@Suite(.serialized)
struct RecordingStopSafetyTests {
    @Test @MainActor func normalStopAndTypingSubmitPublishOnlyAnActivityEdge() throws {
        let session = RecordingSession(phase: .recording)
        session.liveRecordingState = .recording
        for choice in [RecordingAutoSendDisposition.configured, .commandEnterOnce] {
            session.autoSendDisposition = choice
            let finish = try #require(PrimaryFinishActivity(session: session, destination: .primaryCurrentInput))
            let note = finish.notification(now: 3.0)
            #expect(note.name.rawValue == "com.ethansk.agentflow.primaryFinishing.v1")
            #expect(note.object == nil)
            let info = try #require(note.userInfo)
            #expect(Set(info.keys) == Set<AnyHashable>(["version", "providerPid", "uptime", "keys", "presses"]))
            #expect(info["version"] as? Int == 1)
            #expect(info["providerPid"] as? Int == Int(ProcessInfo.processInfo.processIdentifier))
            #expect(info["uptime"] as? Double == 3)
            #expect(info["keys"] is Int && info["presses"] is Int)
        }
        let engine = try source("VoiceInk/Transcription/Engine/VoiceInkEngine.swift")
        let accepted = try #require(engine.range(of: "let primaryFinish = PrimaryFinishActivity("))
        let sealed = try #require(engine.range(of: "active.endLiveSelectionCapture()", range: accepted.upperBound..<engine.endIndex))
        let sent = try #require(engine.range(of: "primaryFinish?.publish()"))
        #expect(sealed.upperBound < sent.lowerBound)
        #expect(engine.components(separatedBy: "primaryFinish?.publish()").count == 2)
    }

    @Test @MainActor func unrelatedOrCancelledStopsDoNotSignalPrimaryFinish() {
        let session = RecordingSession(phase: .recording)
        session.liveRecordingState = .recording
        func allowed(_ destination: RecordingPasteDestination = .primaryCurrentInput) -> Bool {
            PrimaryFinishActivity(session: session, destination: destination) != nil
        }
        #expect(!allowed(.recordingStart))
        #expect(!allowed(.focusedDuringTranscription))
        session.completionDisposition = .clipboardOnly
        #expect(!allowed())
        session.completionDisposition = .normalDelivery
        session.useCase = .assistantFollowUp
        #expect(!allowed())
        session.useCase = .newSession
        session.liveRecordingState = .paused
        #expect(!allowed())
        session.liveRecordingState = .recording
        session.skipPostProcessing = true
        #expect(!allowed())
        session.skipPostProcessing = false
        #expect(allowed())
        session.shouldCancel = true
        #expect(!allowed())
    }

    @Test @MainActor func oldCardCancellationNeverTargetsTheLiveRecording() async throws {
        let schema = Schema([Transcription.self])
        let container = try ModelContainer(for: schema, configurations:
            ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let models = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let whisper = WhisperModelManager(modelsDirectory: models)
        let engine = VoiceInkEngine(modelContext: ModelContext(container), whisperModelManager: whisper,
            transcriptionModelManager: TranscriptionModelManager(whisperModelManager: whisper,
                fluidAudioModelManager: FluidAudioModelManager()))
        for state in [RecordingState.starting, .recording, .paused] {
            let older = RecordingSession(phase: .transcribing)
            let live = RecordingSession(phase: .recording)
            live.liveRecordingState = state
            let token = live.startID
            engine.sessions = [older]
            let target = try #require(engine.recorderCancelTargetID)
            engine.sessions.append(live)
            #expect(engine.recorderCancelTargetID == live.id)
            await engine.cancelSession(id: target)
            await engine.cancelSession(id: older.id) // delayed second mirror
            await engine.cancelSession(id: UUID())  // already retired paste
            #expect(older.shouldCancel)
            #expect(engine.activeRecordingSession === live)
            #expect(engine.sessions.count == 1)
            #expect(live.startID == token && !live.shouldCancel)
            #expect(live.liveRecordingState == state)
        }
        engine.sessions = []
    }

    @Test func dismissAndCancelUseSeparateRoutesInBothLayoutsAndShortcuts() throws {
        let stack = try source("VoiceInk/Views/Recorder/RecorderStackView.swift")
        #expect(stack.contains("onCancelTapped: { onCancelSession(session.id) }"))
        #expect(stack.contains("onCancelTapped: { onCancelSession(pillSession.id) }"))
        let ui = try source("VoiceInk/Transcription/Engine/RecorderUIManager.swift")
        #expect(ui.components(separatedBy: "await self?.cancelRecorderCard(id: id)").count == 3)
        let dismiss = try #require(ui.range(of: "func handleDismissRecorderPanelNotification()"))
        let loss = try #require(ui.range(of: "func handleStopRecorderForAudioDeviceLossNotification()"))
        let body = ui[dismiss.upperBound..<loss.lowerBound]
        #expect(body.contains("await dismissRecorderPanel()"))
        #expect(!body.contains("cancelRecording()"))
        #expect(ui[loss.upperBound...].contains("engine.activeRecordingSession === session"))
        #expect(ui[loss.upperBound...].contains("session.startID == startID"))
        let shortcuts = try source("VoiceInk/AppIntents/AppShortcuts.swift")
        for verb in ["Start", "Stop", "Cancel"] {
            let phrase = try #require(shortcuts.range(of: "\"" + verb + " "))
            let intent = try #require(shortcuts[..<phrase.lowerBound].range(of: "intent: ", options: .backwards))
            #expect(shortcuts[intent.upperBound...].hasPrefix(verb + "AgentFlowRecordingIntent()"))
        }
        let intents = try source("VoiceInk/AppIntents/DismissMiniRecorderIntent.swift")
        let cancel = try #require(intents.range(of: "struct CancelAgentFlowRecordingIntent"))
        #expect(intents[..<cancel.lowerBound].contains("await recorder.dismissRecorderPanel()"))
        #expect(!intents[..<cancel.lowerBound].contains("cancelRecording"))
    }

    @Test func startupPanelRecoveryRequiresOnlyTheUncanceledMicrophoneOwner() {
        for flags in 0..<16 {
            let recover = RecorderPanelLifecyclePolicy.shouldReportUnexpectedStartupAbort(
                startTokenIsCurrent: flags & 1 != 0, sessionStillOwnsMic: flags & 2 != 0,
                panelIsVisible: flags & 4 != 0, canceled: flags & 8 != 0)
            #expect(recover == (flags == 3))
        }
    }

    @Test func recorderQueuesVoiceRestoreBeforeHardwareAndMeasuresTheRealCutoff() throws {
        let recorder = try source("VoiceInk/Recorder.swift")
        let stop = try #require(recorder.range(of: "    func stopRecording(\n"))
        let end = try #require(recorder.range(of: "    private func muteSystemAudio()", range: stop.upperBound..<recorder.endIndex))
        let body = recorder[stop.upperBound..<end.lowerBound]
        let hardwareStop = try #require(body.range(of: "currentRecorder?.stopRecording()"))
        let mediaJoin = try #require(body.range(of: "await pendingMediaPause?.value"))
        let finishPlayback = try #require(body.range(of: "playbackController.finishRecordingPause("))
        let finishYouTube = try #require(body.range(
            of: "recordingActivity.finishVideoPause(for: videoPlaybackCaptureOwner, disposition: playbackDisposition)"
        ))
        let finishCapture = try #require(body.range(of: "recordingActivity.captureStopped("))
        let stopVoice = try #require(body.range(of: "await ChatGPTVoiceCaptureMuteCoordinator.shared.captureStopped("))
        let restoreVoice = try #require(body.range(of: "requestVoiceRestoration()"))

        #expect(finishYouTube.lowerBound < hardwareStop.lowerBound)
        #expect(hardwareStop.lowerBound < mediaJoin.lowerBound)
        #expect(mediaJoin.lowerBound < finishPlayback.lowerBound)
        #expect(finishPlayback.lowerBound < finishCapture.lowerBound)
        #expect(restoreVoice.lowerBound < finishYouTube.lowerBound)
        #expect(hardwareStop.lowerBound < stopVoice.lowerBound)
        #expect(stopVoice.lowerBound < mediaJoin.lowerBound)
        #expect(body.components(separatedBy: "recordingActivity.finishVideoPause(").count == 2)
        #expect(body.contains("at: stoppedAt, reason: \"stopped\""))
    }

    @Test @MainActor func youtubePlaybackDispatchIsImmediateAndBelongsToTheExactStart() {
        var events: [String] = []
        var objects: [String?] = []
        let playback = RecordingActivityNotifier { name, object in
            events.append(name.rawValue)
            objects.append(object)
        }
        let first = UUID()
        let replacement = UUID()
        let next = UUID()
        let started = "com.ethansk.voiceink.recordingStarted"
        let stopped = "com.ethansk.voiceink.recordingStopped"
        let preserved = "com.ethansk.voiceink.recordingStoppedPreservingPlayback"
        let captureStarted = "com.ethansk.voiceink.recordingCaptureStarted.v1"
        let captureStopped = "com.ethansk.voiceink.recordingCaptureStopped.v1"
        let browser = "agent-flow-browser-playback"

        playback.finishVideoPause(for: first) // Typing without a microphone.
        #expect(events.isEmpty)
        playback.beginVideoPause(for: first)
        #expect(events == [started])
        playback.beginVideoPause(for: first)
        playback.beginVideoPause(for: replacement)
        playback.finishVideoPause(for: first) // Late hardware teardown is stale.
        #expect(events == [started])
        playback.finishVideoPause(for: replacement, disposition: .preserveCurrentPlayback)
        playback.finishVideoPause(for: replacement)
        #expect(events == [started, preserved])
        playback.beginVideoPause(for: next)
        playback.captureStarted()
        playback.finishVideoPause(for: next) // The microphone tail is still open.
        #expect(events == [started, preserved, started, captureStarted, stopped])
        playback.finishVideoPause(for: next)
        playback.captureStopped(disposition: .restoreOwnedPlayback)
        #expect(events == [started, preserved, started, captureStarted, stopped, captureStopped])
        #expect(objects == [browser, browser, browser, nil, browser, nil])
    }

    @Test func acceptedStartDispatchesYouTubeBeforeHUDAndHardwareWork() throws {
        let engine = try source("VoiceInk/Transcription/Engine/VoiceInkEngine.swift")
        let commit = try #require(engine.range(of: "    func commitRecordingStartPresentation("))
        let end = try #require(engine.range(of: "    func recordStartupPlaceholderDraw("))
        let body = engine[commit.upperBound..<end.lowerBound]
        let accept = try #require(body.range(of: "guard canCommitRecordingStartReservation(requestID)"))
        let voiceGuard = try #require(body.range(of: "if typingFocusStartID != requestID {"))
        let pause = try #require(body.range(of: "recorder.recordingActivity.beginVideoPause(for: requestID)"))
        #expect(voiceGuard.lowerBound < pause.lowerBound)
        #expect(!body[voiceGuard.upperBound..<pause.lowerBound].contains("}"))
        let render = try #require(body.range(of: "startupPresentation.commit("))
        #expect(accept.lowerBound < pause.lowerBound)
        #expect(pause.lowerBound < render.lowerBound)
        let start = try #require(engine.range(of: "guard commitRecordingStartPresentation(startRequestID)"))
        let flush = try #require(engine.range(of: "await recorderUIManager?.flushStartupPresentation("))
        let hardware = try #require(engine.range(of: "try await self.recorder.startRecording("))
        #expect(start.lowerBound < flush.lowerBound)
        #expect(flush.lowerBound < hardware.lowerBound)
        let recorder = try source("VoiceInk/Recorder.swift")
        let enable = try #require(recorder.range(of: "    func enableMicrophoneCapture()"))
        let pauseCapture = try #require(recorder.range(of: "    func pauseRecording()"))
        let enableBody = recorder[enable.upperBound..<pauseCapture.lowerBound]
        let typingGuard = try #require(enableBody.range(of: "guard let url = keyboardStartAwaitingCapture"))
        let firstEnable = try #require(enableBody.range(of: "recordingActivity.beginVideoPause("))
        let otherMedia = try #require(enableBody.range(of: "playbackController.beginRecordingPause()"))
        #expect(typingGuard.lowerBound < firstEnable.lowerBound)
        #expect(firstEnable.lowerBound < otherMedia.lowerBound)
        #expect(enableBody.contains("recordingActivity.finishVideoPause(for: videoPlaybackOwner)"))
    }

    @Test func recordingStopDelayAppliesOnlyToLiveMicrophoneCapture() {
        #expect(RecordingStopDelay.duration(milliseconds: 600, state: .recording, microphoneOff: false)
                == .milliseconds(600))
        #expect(RecordingStopDelay.duration(milliseconds: 600, state: .recording, microphoneOff: true)
                == .zero)
        #expect(RecordingStopDelay.duration(milliseconds: 600, state: .paused, microphoneOff: true)
                == .zero)
        #expect(RecordingStopDelay.duration(milliseconds: 0, state: .recording, microphoneOff: false)
                == .zero)
        #expect(RecordingStopDelay.clampedMilliseconds(-1) == 0)
        #expect(RecordingStopDelay.clampedMilliseconds(Int.max) == RecordingStopDelay.maximumMilliseconds)
    }

    @Test func chainedStartUsesTheCompletedStopsQueueBoundaryAndNeverAToggle() throws {
        let engine = try source("VoiceInk/Transcription/Engine/VoiceInkEngine.swift")
        let begin = try #require(engine.range(of: "primaryStartHandoff = handoff"))
        let wait = try #require(engine.range(of: "try await delay.value"))
        let close = try #require(engine.range(of: "await recorder.stopRecording(", range: begin.upperBound..<engine.endIndex))
        let enqueue = try #require(engine.range(of: "enqueueTranscription(for: active, transcription: transcription)"))
        let finish = try #require(engine.range(of: "handoff.finish(at:"))
        #expect(begin.lowerBound < wait.lowerBound && wait.lowerBound < close.lowerBound)
        #expect(close.lowerBound < enqueue.lowerBound && enqueue.lowerBound < finish.lowerBound)
        let shortcuts = try source("VoiceInk/Shortcuts/RecordingShortcutManager.swift")
        let request = try #require(shortcuts.range(of: "private func requestChainedStart("))
        let end = try #require(shortcuts.range(of: "private func receivePrimaryMouseEvent("))
        let start = shortcuts[request.lowerBound..<end.lowerBound]
        #expect(start.contains("reserveRecordingStart(committedVoice: true)"))
        #expect(start.contains("toggleRecorderPanel(reservedStartRequestID: id)"))
        #expect(start.contains("primaryMouseReceiver.isCurrent"))
        #expect(start.contains("PrimaryMouseSessionGate.shared.readiness.isReady"))
        #expect(shortcuts.contains("requestChainedStart(eventTime: eventTime, mouse: nil)"))
        #expect(shortcuts.contains("requestChainedStart(eventTime: event.receivedAt, mouse: event)"))
    }

    @Test func recordingStopDelayPrecedesStreamAndAudioFinalizationAndCanBeCanceled() throws {
        let engine = try source("VoiceInk/Transcription/Engine/VoiceInkEngine.swift")
        let toggle = try #require(engine.range(of: "    func toggleRecord("))
        let stopBody = engine[toggle.upperBound...]
        let duplicateGuard = try #require(stopBody.range(of: "active.pendingStopDelay == nil"))
        let finishYouTube = try #require(stopBody.range(
            of: "recordingActivity.finishVideoPause(for: active.startID, disposition: stopPlaybackDisposition)"
        ))
        let completion = try #require(stopBody.range(of: "active.completionDisposition = completionDisposition"))
        let autoSend = try #require(stopBody.range(of: "active.autoSendDisposition = autoSendDisposition"))
        let acknowledge = try #require(stopBody.range(of: "active.acknowledgeCaptureFinish()"))
        let wait = try #require(stopBody.range(of: "try await delay.value"))
        let sameSession = try #require(stopBody.range(of: "guard activeRecordingSession === active"))
        let transcribing = try #require(stopBody.range(of: "active.phase = .transcribing"))
        let releaseAudio = try #require(stopBody.range(of: "await recorder.stopRecording("))
        let restoreVoice = try #require(stopBody.range(of: "recorder.requestVoiceRestoration()"))
        #expect(duplicateGuard.lowerBound < restoreVoice.lowerBound)
        #expect(restoreVoice.lowerBound < finishYouTube.lowerBound)
        #expect(finishYouTube.lowerBound < completion.lowerBound)
        #expect(completion.lowerBound < acknowledge.lowerBound)
        #expect(autoSend.lowerBound < acknowledge.lowerBound)
        #expect(acknowledge.lowerBound < wait.lowerBound)
        #expect(wait.lowerBound < sameSession.lowerBound)
        #expect(sameSession.lowerBound < transcribing.lowerBound)
        #expect(transcribing.lowerBound < releaseAudio.lowerBound)

        let cancel = try #require(engine.range(of: "    func cancelSession(_ session: RecordingSession)"))
        let reset = try #require(engine.range(of: "    func resetRecordingSession()"))
        let cancelBody = engine[cancel.upperBound..<reset.lowerBound]
        let cancelRestoresVoice = try #require(cancelBody.range(
            of: "if activeRecordingSession === session { recorder.requestVoiceRestoration() }"
        ))
        let cancelStopsMedia = try #require(cancelBody.range(of: "recorder.recordingActivity.finishVideoPause("))
        #expect(cancelRestoresVoice.lowerBound < cancelStopsMedia.lowerBound)
        #expect(cancelBody.contains("session.pendingStopDelay?.cancel()"))
        #expect(engine[reset.upperBound...].contains("session.pendingStopDelay?.cancel()"))
    }

    @MainActor private func nextMainTurn() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }
    @Test @MainActor func deferredQuitFollowsActualIdleStateWithoutButtonOrPolling() async {
        let changes = PassthroughSubject<Void, Never>()
        var recording = true
        var retrying = true
        var starting = true
        var quits = 0
        let coordinator = DeferredTerminationCoordinator(
            isBlocked: { recording || retrying || starting }, retry: { quits += 1 }
        )
        coordinator.waitForIdle(changes: changes.eraseToAnyPublisher())
        await nextMainTurn()
        #expect(quits == 0)
        // Model @Published's will-change ordering, not just post-change sends.
        changes.send(); recording = false
        await nextMainTurn()
        #expect(quits == 0)
        changes.send(); retrying = false
        await nextMainTurn()
        #expect(quits == 0)
        changes.send(); starting = false
        await nextMainTurn()
        #expect(quits == 1)
        changes.send()
        await nextMainTurn()
        #expect(quits == 1)
    }

    @Test @MainActor func deferredQuitRechecksNewWorkBeforeRetryAndCancelInvalidatesQueuedRead() async {
        let changes = PassthroughSubject<Void, Never>()
        var busy = true
        var quits = 0
        let coordinator = DeferredTerminationCoordinator(isBlocked: { busy }, retry: { quits += 1 })
        coordinator.waitForIdle(changes: changes.eraseToAnyPublisher())
        busy = false; changes.send()
        // A new start in this same transition must win over the pending read.
        busy = true
        await nextMainTurn()
        #expect(quits == 0)
        busy = false; changes.send(); coordinator.cancel()
        await nextMainTurn()
        #expect(quits == 0)
        coordinator.waitForIdle(changes: changes.eraseToAnyPublisher())
        await nextMainTurn()
        #expect(quits == 1)
    }

    @Test func deferredQuitObservesEveryOwningWorkSource() throws {
        let engine = try source("VoiceInk/Transcription/Engine/VoiceInkEngine.swift")
        #expect(engine.contains("@Published private var recordingStartReservation"))
        #expect(engine.contains("$sessions.map { _ in () }"))
        #expect(engine.contains("$recordingStartReservation.map { _ in () }"))
        let delegate = try source("VoiceInk/AppDelegate.swift")
        #expect(delegate.contains("voiceInkEngine.terminationActivityChanges"))
        #expect(delegate.contains("HistoryAudioRetryState.shared.$activeIDs"))
        #expect(delegate.contains("newChatRecordingService.$isCreatingChat"))
    }
    private enum ScriptedRealtimeError: Error {
        case providerRejected
    }

    private final class ChunkLog: @unchecked Sendable {
        private let storage = OSAllocatedUnfairLock<[UInt8]>(initialState: [])

        func append(_ data: Data) {
            storage.withLock { $0.append(contentsOf: data) }
        }

        func read() -> [UInt8] {
            storage.withLock { $0 }
        }
    }

    /// A provider attempt whose preparation result and timing are scripted. Holding
    /// reproduces a late result that arrives after the recording changed owner.
    @MainActor
    private final class ScriptedRealtimeSession: TranscriptionSession {
        enum Result {
            case failure
            case liveCallback
            case noCallback
        }

        let result: Result
        let holdsUntilReleased: Bool
        let chunks = ChunkLog()
        private var gate: CheckedContinuation<Void, Never>?
        private(set) var isHeld = false
        private(set) var cancelCount = 0

        init(result: Result, holdsUntilReleased: Bool = false) {
            self.result = result
            self.holdsUntilReleased = holdsUntilReleased
        }

        func prepare(
            configuration: TranscriptionRuntimeConfiguration
        ) async throws -> ((Data) -> Void)? {
            if holdsUntilReleased {
                isHeld = true
                await withCheckedContinuation { gate = $0 }
                isHeld = false
            }
            switch result {
            case .failure:
                throw ScriptedRealtimeError.providerRejected
            case .liveCallback:
                let chunks = chunks
                return { chunks.append($0) }
            case .noCallback:
                return nil
            }
        }

        func release() {
            let pending = gate
            gate = nil
            pending?.resume()
        }

        func transcribe(audioURL: URL) async throws -> String { "" }

        func cancel() {
            cancelCount += 1
        }
    }

    /// Stands in for the engine's single shared-Recorder owner.
    @MainActor
    private final class CaptureOwner {
        var session: RecordingSession?
        var detachedRecorderAudio = 0

        init(_ session: RecordingSession?) {
            self.session = session
        }

        func owns(_ candidate: RecordingSession) -> Bool {
            session === candidate
                && candidate.liveRecordingState.isRecordingOrPaused
                && !candidate.shouldCancel
        }
    }

    @MainActor
    private func frozenRealtimeConfiguration() -> TranscriptionRuntimeConfiguration {
        let model = CloudModel(
            name: "realtime-stop-fixture", displayName: "Realtime stop fixture",
            description: "Offline test only", provider: .openAI,
            speed: 1, accuracy: 1, isMultilingual: true,
            supportsStreaming: true, supportedLanguages: ["en": "English"]
        )
        return TranscriptionRuntimeConfiguration(
            mode: nil, model: model, language: "en", isRealtimeEnabled: true,
            requestContext: TranscriptionRequestContext(
                language: "en", prompt: "frozen vocabulary"
            )
        )
    }

    @MainActor
    private func liveRealtimeSession(
        configuration: TranscriptionRuntimeConfiguration,
        provider: ScriptedRealtimeSession
    ) -> RecordingSession {
        let session = RecordingSession(phase: .recording)
        session.liveRecordingState = .recording
        session.audioURL = URL(
            fileURLWithPath: "/private/tmp/realtime-stop-\(UUID().uuidString).wav"
        )
        session.transcriptionConfiguration = configuration
        session.showsRealtimeTranscriptHUD = true
        // Production attaches the attempt before preparing, so a stop during
        // preparation freezes it into that recording's own pipeline job.
        session.transcriptionSession = provider
        return session
    }

    @MainActor
    private func waitUntilHeld(_ provider: ScriptedRealtimeSession) async throws {
        var turns = 0
        while !provider.isHeld && turns < 1_000 {
            await Task.yield()
            turns += 1
        }
        try #require(provider.isHeld)
    }

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test @MainActor func activeRealtimePrepareFailureKeepsRecordingOnFrozenCompletedWAVFallback() async {
        let configuration = frozenRealtimeConfiguration()
        let provider = ScriptedRealtimeSession(result: .failure)
        let session = liveRealtimeSession(configuration: configuration, provider: provider)
        let audioURL = session.audioURL
        let router = RecordingStartupAudioRouter()
        router.receive(Data([1, 2, 3]))
        let owner = CaptureOwner(session)

        let outcome = await RealtimeTranscriptionStartup.prepare(
            streamingSession: provider,
            configuration: configuration,
            session: session,
            startupAudioRouter: router,
            ownsLiveCapture: { owner.owns(session) },
            detachRecorderAudio: { owner.detachedRecorderAudio += 1 }
        )

        #expect(outcome == .completedFileFallback(.providerPreparationFailed))
        // Capture continues: no stop, cancel, removal or change to its audio file.
        #expect(session.phase == .recording)
        #expect(session.liveRecordingState == .recording)
        #expect(!session.shouldCancel)
        #expect(session.audioURL == audioURL)
        #expect(owner.session === session)
        // Only realtime is abandoned. With no streaming session the pipeline sends the
        // complete WAV through the provider file service with this frozen request.
        #expect(session.transcriptionSession == nil)
        #expect(session.transcriptionConfiguration?.model.id == configuration.model.id)
        #expect(session.transcriptionConfiguration?.requestContext.openAITranscriptionPrompt == "frozen vocabulary")
        #expect(!session.showsRealtimeTranscriptHUD)
        #expect(provider.cancelCount == 1)
        #expect(owner.detachedRecorderAudio == 1)
        // The startup buffer is released and cannot later revive a partial stream.
        #expect(router.activate { _ in } == .closed)
    }

    @Test @MainActor func delayedPrepareFailureAfterAStoppedCannotTouchNewerSessionB() async throws {
        let configuration = frozenRealtimeConfiguration()
        let providerA = ScriptedRealtimeSession(result: .failure, holdsUntilReleased: true)
        let sessionA = liveRealtimeSession(configuration: configuration, provider: providerA)
        let routerA = RecordingStartupAudioRouter()
        let owner = CaptureOwner(sessionA)

        let preparation = Task { @MainActor in
            await RealtimeTranscriptionStartup.prepare(
                streamingSession: providerA,
                configuration: configuration,
                session: sessionA,
                startupAudioRouter: routerA,
                ownsLiveCapture: { owner.owns(sessionA) },
                detachRecorderAudio: { owner.detachedRecorderAudio += 1 }
            )
        }
        try await waitUntilHeld(providerA)

        // Primary stops A while its provider is still preparing, so A's immutable
        // pipeline job holds providerA. B then starts and owns the shared Recorder.
        sessionA.phase = .transcribing
        sessionA.liveRecordingState = .transcribing
        let providerB = ScriptedRealtimeSession(result: .liveCallback)
        let sessionB = liveRealtimeSession(configuration: configuration, provider: providerB)
        let routerB = RecordingStartupAudioRouter()
        routerB.receive(Data([7]))
        owner.session = sessionB

        providerA.release()
        let outcome = await preparation.value

        #expect(outcome == .supersededAttemptReleased)
        // B is untouched: still recording with its realtime HUD, its Recorder callback
        // never detached and its own startup audio still deliverable.
        #expect(owner.detachedRecorderAudio == 0)
        #expect(sessionB.phase == .recording)
        #expect(sessionB.liveRecordingState == .recording)
        #expect(!sessionB.shouldCancel)
        #expect(sessionB.showsRealtimeTranscriptHUD)
        #expect(sessionB.transcriptionSession === providerB)
        #expect(providerB.cancelCount == 0)
        #expect(routerB.activate { _ in } == .connected(replayedChunks: 1, replayedBytes: 1))
        // A's stopped pipeline keeps its attempt and chooses the complete-WAV fallback
        // itself; cancelling it here could turn A's transcript into a cancellation.
        #expect(sessionA.phase == .transcribing)
        #expect(sessionA.transcriptionSession === providerA)
        #expect(providerA.cancelCount == 0)
        #expect(routerA.activate { _ in } == .closed)
    }

    @Test @MainActor func delayedPrepareSuccessAfterAStoppedNeverRoutesAudioIntoA() async throws {
        let configuration = frozenRealtimeConfiguration()
        let providerA = ScriptedRealtimeSession(result: .liveCallback, holdsUntilReleased: true)
        let sessionA = liveRealtimeSession(configuration: configuration, provider: providerA)
        let routerA = RecordingStartupAudioRouter()
        routerA.receive(Data([1]))
        let owner = CaptureOwner(sessionA)

        let preparation = Task { @MainActor in
            await RealtimeTranscriptionStartup.prepare(
                streamingSession: providerA,
                configuration: configuration,
                session: sessionA,
                startupAudioRouter: routerA,
                ownsLiveCapture: { owner.owns(sessionA) },
                detachRecorderAudio: { owner.detachedRecorderAudio += 1 }
            )
        }
        try await waitUntilHeld(providerA)
        sessionA.phase = .transcribing
        sessionA.liveRecordingState = .transcribing
        owner.session = nil

        providerA.release()
        let outcome = await preparation.value

        #expect(outcome == .supersededAttemptReleased)
        routerA.receive(Data([2]))
        #expect(providerA.chunks.read().isEmpty)
        #expect(owner.detachedRecorderAudio == 0)
        #expect(providerA.cancelCount == 0)
    }

    @Test @MainActor func delayedPrepareFailureAfterCancelReleasesOnlyThatAttempt() async throws {
        let configuration = frozenRealtimeConfiguration()
        let providerA = ScriptedRealtimeSession(result: .failure, holdsUntilReleased: true)
        let sessionA = liveRealtimeSession(configuration: configuration, provider: providerA)
        let routerA = RecordingStartupAudioRouter()
        let owner = CaptureOwner(sessionA)

        let preparation = Task { @MainActor in
            await RealtimeTranscriptionStartup.prepare(
                streamingSession: providerA,
                configuration: configuration,
                session: sessionA,
                startupAudioRouter: routerA,
                ownsLiveCapture: { owner.owns(sessionA) },
                detachRecorderAudio: { owner.detachedRecorderAudio += 1 }
            )
        }
        try await waitUntilHeld(providerA)
        // Explicit cancel already owns teardown and History retention.
        sessionA.shouldCancel = true
        owner.session = nil

        providerA.release()
        let outcome = await preparation.value

        #expect(outcome == .supersededAttemptReleased)
        #expect(providerA.cancelCount == 1)
        #expect(owner.detachedRecorderAudio == 0)
        #expect(routerA.activate { _ in } == .closed)
    }

    @Test @MainActor func liveOwnerConnectsAndReplaysStartupAudioBeforeLiveChunks() async {
        let configuration = frozenRealtimeConfiguration()
        let provider = ScriptedRealtimeSession(result: .liveCallback)
        let session = liveRealtimeSession(configuration: configuration, provider: provider)
        let router = RecordingStartupAudioRouter()
        router.receive(Data([1]))
        router.receive(Data([2]))
        let owner = CaptureOwner(session)

        let outcome = await RealtimeTranscriptionStartup.prepare(
            streamingSession: provider,
            configuration: configuration,
            session: session,
            startupAudioRouter: router,
            ownsLiveCapture: { owner.owns(session) },
            detachRecorderAudio: { owner.detachedRecorderAudio += 1 }
        )
        router.receive(Data([3]))

        #expect(outcome == .connected(replayedChunks: 2, replayedBytes: 2))
        #expect(provider.chunks.read() == [1, 2, 3])
        #expect(session.showsRealtimeTranscriptHUD)
        #expect(session.transcriptionSession === provider)
        #expect(provider.cancelCount == 0)
        #expect(owner.detachedRecorderAudio == 0)
    }

    @Test @MainActor func startupOverflowAndMissingCallbackKeepCaptureOnCompletedWAV() async {
        let configuration = frozenRealtimeConfiguration()

        let overflowProvider = ScriptedRealtimeSession(result: .liveCallback)
        let overflowSession = liveRealtimeSession(configuration: configuration, provider: overflowProvider)
        let overflowRouter = RecordingStartupAudioRouter(maximumBufferedBytes: 2)
        overflowRouter.receive(Data([1, 2, 3]))
        let overflowOwner = CaptureOwner(overflowSession)
        let overflow = await RealtimeTranscriptionStartup.prepare(
            streamingSession: overflowProvider,
            configuration: configuration,
            session: overflowSession,
            startupAudioRouter: overflowRouter,
            ownsLiveCapture: { overflowOwner.owns(overflowSession) },
            detachRecorderAudio: { overflowOwner.detachedRecorderAudio += 1 }
        )
        #expect(overflow == .completedFileFallback(.startupAudioOverflow(droppedChunks: 1, droppedBytes: 3)))
        #expect(overflowProvider.chunks.read().isEmpty)
        #expect(overflowSession.phase == .recording)
        #expect(overflowSession.transcriptionSession == nil)
        #expect(!overflowSession.showsRealtimeTranscriptHUD)
        #expect(overflowProvider.cancelCount == 1)
        #expect(overflowOwner.detachedRecorderAudio == 1)

        // A paused owner is still the live capture: fallback must not turn Pause into Stop.
        let silentProvider = ScriptedRealtimeSession(result: .noCallback)
        let pausedSession = liveRealtimeSession(configuration: configuration, provider: silentProvider)
        pausedSession.liveRecordingState = .paused
        let silentRouter = RecordingStartupAudioRouter()
        let pausedOwner = CaptureOwner(pausedSession)
        let silent = await RealtimeTranscriptionStartup.prepare(
            streamingSession: silentProvider,
            configuration: configuration,
            session: pausedSession,
            startupAudioRouter: silentRouter,
            ownsLiveCapture: { pausedOwner.owns(pausedSession) },
            detachRecorderAudio: { pausedOwner.detachedRecorderAudio += 1 }
        )
        #expect(silent == .completedFileFallback(.noLiveAudioCallback))
        #expect(pausedSession.phase == .recording)
        #expect(pausedSession.liveRecordingState == .paused)
        #expect(pausedSession.transcriptionSession == nil)
        #expect(!pausedSession.showsRealtimeTranscriptHUD)
        #expect(silentProvider.cancelCount == 1)
        #expect(pausedOwner.detachedRecorderAudio == 1)
        #expect(silentRouter.activate { _ in } == .closed)
    }

    @Test func supersededStartFailureLeavesSharedCaptureToItsOwner() throws {
        for tokenIsCurrent in [false, true] {
            for registered in [false, true] {
                for ownsMic in [false, true] {
                    #expect(RecorderPanelLifecyclePolicy.startFailureOwnsCaptureTeardown(
                        startTokenIsCurrent: tokenIsCurrent,
                        sessionIsRegistered: registered,
                        sessionStillOwnsMic: ownsMic
                    ) == (tokenIsCurrent && registered && ownsMic))
                }
            }
        }

        // The hardware-start handler consults ownership before it stops the shared
        // Recorder or discards audio, and provider preparation can no longer reach it.
        let engine = try source("VoiceInk/Transcription/Engine/VoiceInkEngine.swift")
        let ownership = try #require(engine.range(
            of: "RecorderPanelLifecyclePolicy.startFailureOwnsCaptureTeardown("
        ))
        let failureLog = try #require(engine.range(
            of: "self.logger.error(\"Recording failed to start:",
            range: ownership.upperBound..<engine.endIndex
        ))
        let sharedStop = try #require(engine.range(
            of: "await self.recorder.stopRecording()",
            range: ownership.upperBound..<engine.endIndex
        ))
        let discard = try #require(engine.range(
            of: "discardUnusableRecordingAndJournal(for: session)",
            range: ownership.upperBound..<engine.endIndex
        ))
        #expect(failureLog.lowerBound < sharedStop.lowerBound)
        #expect(sharedStop.lowerBound < discard.lowerBound)
        #expect(!engine.contains("try await streamingSession.prepare("))
        #expect(!engine.contains("try await prepare?()"))
        // Explicit mic enable and voice startup live in the engine. Only
        // a real voice Resume consumes the third preparation in the session.
        #expect(engine.components(separatedBy: "await prepare?()").count - 1 == 2)
        let session = try source("VoiceInk/Transcription/Engine/RecordingSession.swift")
        #expect(session.contains("var prepareMicrophoneTranscription: (() async -> Void)?"))
        #expect(!session.contains("try await prepare?()"))
        #expect(session.components(separatedBy: "await prepare?()").count - 1 == 1)
        let enable = try #require(session.range(of: "try await resumeMicrophone()"))
        let owned = try #require(session.range(of: "guard canCommit()", range: enable.upperBound..<session.endIndex))
        let prepare = try #require(session.range(of: "await prepare?()"))
        #expect(owned.upperBound < prepare.lowerBound)
        #expect(engine.contains("sessionStillOwnsMic: self.activeRecordingSession === session"))
    }

    @Test func recorderStartFailureHasNoSecondUnownedGlobalShutdown() throws {
        let recorder = try source("VoiceInk/Recorder.swift")
        let start = try #require(recorder.range(of: "func startRecording(toOutputFile"))
        let end = try #require(recorder.range(of: "func enableMicrophoneCapture()", range: start.upperBound..<recorder.endIndex))
        let body = recorder[start.lowerBound..<end.lowerBound]
        #expect(body.contains("throw error"))
        #expect(!body.contains("await stopRecording()"))
        // The serial hardware layer still closes unusable AUHAL/WAV capture;
        // only the engine may retire shared media/session state after revalidation.
        let core = try source("VoiceInk/CoreAudioRecorder.swift")
        let localStart = try #require(core.range(of: "func startRecording(toOutputFile"))
        let pause = try #require(core.range(of: "func pauseRecording()", range: localStart.upperBound..<core.endIndex))
        #expect(core[localStart.lowerBound..<pause.lowerBound].contains("teardownPreparedAudioUnit()"))
    }

    @Test @MainActor func cooperativeQuitWaitsForAStartThatHasNoSessionCardYet() throws {
        #expect(AppDelegate.shouldBlockTermination(
            hasInFlightSessions: false, hasPendingRecordingStart: true
        ))
        #expect(!AppDelegate.shouldBlockTermination(
            hasInFlightSessions: false, hasPendingRecordingStart: false
        ))
        #expect(AppDelegate.shouldBlockTermination(
            hasInFlightSessions: true, hasPendingRecordingStart: false
        ))
        let delegate = try source("VoiceInk/AppDelegate.swift")
        #expect(delegate.contains(
            "let hasPendingRecordingStart = voiceInkEngine?.hasPendingRecordingStart == true"
        ))
        #expect(delegate.contains("hasPendingRecordingStart: hasPendingRecordingStart"))
    }

    @Test @MainActor func finishedButtonRetriesNormalQuitWithoutEndingCapture() throws {
        var retries = 0
        let button = AppDelegate.makeTerminationRetryAction { retries += 1 }
        #expect(button.label == "I've finished")
        #expect(retries == 0)
        button.action()
        #expect(retries == 1)
        #expect(AppDelegate.shouldBlockTermination(hasInFlightSessions: true))
        #expect(AppDelegate.shouldBlockTermination(hasInFlightSessions: false, hasHistoryRetries: true))
        #expect(AppDelegate.shouldBlockTermination(hasInFlightSessions: false, hasPendingRecordingStart: true))
        #expect(!AppDelegate.shouldBlockTermination(hasInFlightSessions: false))
        let delegate = try source("VoiceInk/AppDelegate.swift")
        let start = try #require(delegate.range(of: "func applicationShouldTerminate(_ sender:"))
        let end = try #require(delegate.range(of: "// Stash URL", range: start.upperBound..<delegate.endIndex))
        let body = delegate[start.lowerBound..<end.lowerBound]
        #expect(body.contains("Self.makeTerminationRetryAction { sender.terminate(nil) }"))
        #expect(body.contains("return .terminateCancel"))
        #expect(!body.contains("stopRecording") && !body.contains("cancelRecording"))
    }

    @Test @MainActor func deferredQuitWarningHasNoDismissOrProgressTimer() throws {
        let view = AppNotificationView(title: "Test", type: .warning, duration: 0.01,
            onClose: {}, onTap: nil, dismissesAutomatically: false)
        #expect(!view.dismissesAutomatically)
        #expect(!view.countdown.isRunning)
        let delegate = try source("VoiceInk/AppDelegate.swift")
        #expect(delegate.contains("dismissesAutomatically: false"))
        let manager = try source("VoiceInk/Notifications/NotificationManager.swift")
        #expect(manager.contains("if dismissesAutomatically {\n            countdown.start()"))
        let notification = try source("VoiceInk/Notifications/AppNotificationView.swift")
        #expect(!notification.contains("Timer.scheduledTimer"))
    }

    @Test @MainActor func finishedButtonRendersAndAcceptsAHostedClick() throws {
        var retries = 0
        var closes = 0
        let view = AppNotificationView(
            title: "Agent Flow is still recording or transcribing — finish or cancel it before quitting",
            type: .error, duration: 0.01, onClose: { closes += 1 }, onTap: nil,
            actionButton: AppDelegate.makeTerminationRetryAction { retries += 1 },
            dismissesAutomatically: false)
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 650, height: 64),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: view.frame(width: 650, height: 64).preferredColorScheme(.dark))
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil); window.close() }
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        #expect(window.isVisible && retries == 0 && closes == 0)
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        let artifact = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentFlow-finished-warning-\(UUID().uuidString).png")
        try png.write(to: artifact, options: .atomic)
        print("QUIT_WARNING_FIXTURE=\(artifact.path)")
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 570, y: 32),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1,
                clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
        }
        let up = try event(.leftMouseUp)
        NSApp.postEvent(up, atStart: false)
        NSApp.sendEvent(try event(.leftMouseDown))
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        NSApp.sendEvent(up)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        #expect(retries == 1 && closes == 1)
    }
}
