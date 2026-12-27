// Recording engine: start/stop lifecycle, immutable job enqueue, serial pipeline
// dispatch, FIFO Primary auto-send policy and per-session cleanup.
import Foundation
import SwiftUI
import AVFoundation
import SwiftData
import AppKit
import os
import Combine

/// Runtime payload for one registry-approved queue identity. Audio, transcription
/// configuration, streaming session, and SwiftData record are captured once when the
/// mic has stopped. The mutable RecordingSession remains only for the deliberately
/// late-bound destination/Mode retarget and per-session UI/cancellation state.
private struct QueuedTranscriptionJob {
    let identity: TranscriptionJobIdentity
    let recordingSession: RecordingSession
    let transcription: Transcription
    let audioURL: URL
    let transcriptionConfiguration: TranscriptionRuntimeConfiguration
    let transcriptionSession: TranscriptionSession?
}

/// One explicit retry of a pre-delivery transcription failure. Retain capture and
/// delivery snapshots, never the failed provider, queue task, or live context jobs.
/// The Retry click supplies a fresh, frozen speech-model configuration.
/// This is not a fourth destination route: Primary still owns neither input nor
/// Mode, while each Next route keeps its original atomic input/Mode decision.
@MainActor
final class FailedTranscriptionRetry {
    let generation: UInt64
    let originalTranscriptionID: UUID
    let originalAudioURL: URL
    let duration: TimeInterval
    let inputDevice: RecordingInputDeviceSnapshot?
    let realtimeDraft: String
    let liveContextReferences: [LiveSelectionReference]
    let pasteTarget: RecordingPasteTarget
    private let codexSendCapture: CodexRecordingCapture?
    let skipPostProcessing: Bool
    let autoSendDisposition: RecordingAutoSendDisposition
    let completionDisposition: RecordingCompletionDisposition
    private(set) var wasClaimed = false

    init?(
        generation: UInt64,
        session: RecordingSession,
        transcription: Transcription
    ) {
        guard Self.isEligible(
            status: transcription.transcriptionStatus,
            canceled: session.shouldCancel,
            completion: session.completionDisposition,
            isAssistantFollowUp: session.useCase.isAssistantFollowUp
        ), session.transcriptionConfiguration != nil,
           let audioURL = session.audioURL?.standardizedFileURL,
           transcription.audioFileURL == audioURL.absoluteString else { return nil }
        self.generation = generation
        originalTranscriptionID = transcription.id
        originalAudioURL = audioURL
        duration = transcription.duration
        inputDevice = session.recordingInputDevice
        realtimeDraft = transcription.recoverableRealtimeDraftText
            ?? session.recoverablePartialTranscript
        // Retry keeps the original capture timing, never the later retry clock.
        liveContextReferences = session.liveSelectionReferencesForDelivery
        pasteTarget = session.pasteTarget
        codexSendCapture = session.codexSendCapture
        skipPostProcessing = session.skipPostProcessing
        // Mixed-input failure may already have pasted a reviewable typed draft.
        // Explicit retry retains the original context, but must not submit a
        // duplicate/recombined request automatically after that partial delivery.
        autoSendDisposition = liveContextReferences.contains(where: \.isTypedText)
            ? .suppressOnce : session.autoSendDisposition
        completionDisposition = liveContextReferences.contains(where: \.isTypedText)
            ? .clipboardOnly : .normalDelivery
    }

    static func isEligible(
        status: String?,
        canceled: Bool,
        completion: RecordingCompletionDisposition,
        isAssistantFollowUp: Bool
    ) -> Bool {
        // Do not retry delivery/Return failures (their transcription is completed),
        // deliberate no-delivery exits, or a follow-up into a later assistant turn.
        status == TranscriptionStatus.failed.rawValue && !canceled
            && completion == .normalDelivery && !isAssistantFollowUp
    }

    func claim(currentGeneration: UInt64) -> Bool {
        guard !wasClaimed else { return false }
        wasClaimed = true
        return generation == currentGeneration
    }

    func makeSession(audioURL: URL, using configuration: TranscriptionRuntimeConfiguration) -> RecordingSession {
        let session = RecordingSession(phase: .transcribing)
        session.liveRecordingState = .transcribing
        session.audioURL = audioURL.standardizedFileURL
        session.transcriptionConfiguration = configuration
        session.recordingInputDevice = inputDevice
        session.recoverablePartialTranscript = realtimeDraft
        session.restoreLiveContextForRetry(liveContextReferences)
        session.pasteTarget = pasteTarget
        // A failed transcription may be retried with a different model, but
        // the original one-use destination travels with the saved recording.
        session.bindCodexCapture(codexSendCapture)
        session.skipPostProcessing = skipPostProcessing
        session.autoSendDisposition = autoSendDisposition
        session.completionDisposition = completionDisposition
        // No microphone, provider/socket reuse, new context capture, tentative
        // start target, or media lifecycle ownership belongs to a saved-file retry.
        return session
    }
}

private struct TranscriptionFailureNotice {
    let title: String
    let copyText: String?
    let retry: FailedTranscriptionRetry?
}

// ═══════════════════════════════════════════════════════════════════════════════
// VoiceInkEngine — MULTI-SESSION refactor (record-while-transcribing, 2026-06-28)
// ═══════════════════════════════════════════════════════════════════════════════
//
// WHAT CHANGED vs the old single-flight engine:
//   OLD: one `currentSession`/`recordedFile`/`shouldCancelRecording`/`partialTranscript`
//        set, and STOP awaited `runPipeline` INLINE before the mic could be reused.
//   NEW: a COLLECTION of RecordingSession objects (`sessions`). At most one is
//        `.recording` (owns the mic); the rest are transcribing/delivering in the
//        background. STOP no longer awaits the pipeline — it ENQUEUES the pipeline on
//        a SERIAL FIFO queue and returns immediately, freeing the mic for a new record.
//
// See RecordingSession.swift for the per-session state machine + the one-active invariant.
//
// ── CONCURRENCY: SERIAL FIFO transcription queue (NOT concurrent) ──────────────
// Transcription jobs run one-at-a-time on a chained-Task serial queue. This is a
// DELIBERATE correctness decision, not a perf compromise:
//   • WhisperTranscriptionService reuses a single mutable `whisperContext`, and
//     `whisperModelManager.whisperContext` is a SHARED singleton actor. setLanguage /
//     setPrompt then fullTranscribe are sequential stateful mutations on ONE shared
//     context — running two whisper jobs concurrently would interleave language/prompt
//     state and corrupt output.
//   • `whisperModelManager.cleanupResources()` / `serviceRegistry.cleanup()` release the
//     SHARED model — concurrent jobs would tear each other's model down mid-transcribe.
//   • FluidAudio also loads a single shared model.
//   • The cloud/Deepgram path COULD be concurrency-safe, but the provider is chosen
//     per-job and we can't assume it, so a single serial queue is the only universally
//     safe choice.
//   • The UX goal is STILL met: the new RECORDING starts immediately (mic frees the
//     instant the prior session stops); only the transcription WORK queues behind
//     earlier jobs. Serial = simplest race-free correctness.
//
// ── DELIVERY ORDERING: FIFO for free ───────────────────────────────────────────
// We deliver/paste results in RECORDING (FIFO) order so pasted text stays in the order
// the user spoke. Because transcription itself is serial FIFO, completion order already
// EQUALS recording order — so the serial transcription queue gives FIFO delivery for
// free with NO separate delivery reorder buffer required.
// NOTE: RecorderStateProvider conformance is declared in VoiceInkEngine+Protocols.swift
// (extension VoiceInkEngine: RecorderStateProvider {}). We intentionally do NOT repeat it
// here — the engine already exposes `recordingState` + `partialTranscript` (the protocol
// requirements) as @Published members below, so the extension's conformance is satisfied.
@MainActor
class VoiceInkEngine: NSObject, ObservableObject {
    enum PendingPasteRetargetResult {
        case noPendingTranscription
        case noFocusedInput
        case retargeted
    }


    // ── Session collection (drives the UI stack) ──
    // Ordered oldest→newest (creation order). The base/active recording card renders from
    // the .recording session; transcribing cards stack above it. @Published so the stack
    // container redraws on add/remove.
    @Published var sessions: [RecordingSession] = []
    // One tiny, non-interactive visual receipt, never a real session. Latest action
    // wins, so cancellation cannot grow a feedback queue or retain transcripts.
    // No capture, idle/readiness or delivery predicate counts this value. — GPT-6.1 Sol
    @Published private(set) var noPasteOutlineFeedback: RecorderNoPasteFeedback?
    private var noPasteOutlineFeedbackExpiry: Task<Void, Never>?
    private var noPasteOutlineFeedbackNotBefore: Date = .distantPast

    // ── DERIVED compat state ──
    // Existing single-card UI (the active MiniRecorderView/NotchRecorderView via the
    // window managers) + RecorderUIManager + the shortcut gate all read `recordingState`
    // and `partialTranscript` off the engine. We KEEP those as DERIVED values so nothing
    // downstream has to change to keep compiling.
    //
    // IMPORTANT DESIGN CHOICE (shortcut-gate safety): `recordingState` reflects ONLY the
    // ACTIVE recording session's state, else `.idle` — it does NOT report `.transcribing`
    // when there is no active recording. Rationale: RecordingShortcutManager.canHandleShort
    // cutAction() BLOCKS a record toggle whenever recordingState is .transcribing/.enhancing/
    // .busy. If the derived state reported `.transcribing` while a background job ran, the
    // user could NOT start a new recording — which would defeat this entire feature. The
    // stacked-card UI shows the "transcribing…" cards directly off each session.phase, so
    // the derived engine state never needs to surface .transcribing for the stack to render.
    // (Per-card status spinners read the session's own liveRecordingState, not this.)
    @Published var recordingState: RecordingState = .idle

    // Live partial of the ACTIVE recording session (only the recording session streams partials).
    // REALTIME CONTRACT: this is recorder-HUD presentation state, never a provisional draft in
    // another app. Destination mutation happens exactly once with the provider's final text through
    // TranscriptionPipeline after stop; do not add paste, range ownership, or draft cleanup here.
    @Published var partialTranscript: String = ""

    var pasteDestinationIndicatorTarget: FocusLockService.Target? {
        activeRecordingSession?.pasteDestinationIndicatorTarget
    }

    // RecorderStateProvider fallback used only by the assistant-only card. Real
    // recording UI observes RecordingSession, which owns the per-action pulse.
    var iconActionPulse: RecorderIconActionPulse? { nil }

    // ── Pipeline cancel-poisoning ──
    // Set of Transcription ids whose pipeline result must be DISCARDED (per-session cancel).
    // Keyed by RecordingSession.pipelineTranscriptionID so cancelling one session can never
    // discard another's finished 200. (The old global shouldCancelRecording flag is gone;
    // cancel is now per-session via RecordingSession.shouldCancel + this set.)
    private var canceledPipelineTranscriptionIDs = Set<UUID>()

    // ── Serial transcription queue + immutable lineage registry ──
    // Each enqueue appends to a MainActor Task chain: the new job awaits the previous
    // tail before running. The registry binds one session id, SwiftData transcription id,
    // exact audio URL, and monotonic sequence before that wait begins. This guarantees:
    //   (a) FIFO order — jobs run in the order they were enqueued (= recording order), and
    //   (b) full serialization — each pipeline fully finishes (transcribe→enhance→deliver)
    //       before the next begins, so they never share the whisper/fluidaudio model.
    // Waiting tasks revalidate membership after `previous.value`: cancellation of a
    // Task<Void, Never> wait does not throw. A reset invalidates the generation and
    // cancels every retained task, not only the newest tail.
    private let transcriptionJobQueue = SerialTranscriptionJobQueue()
    private var transcriptionJobRegistry = TranscriptionJobRegistry()
    private var primaryQueuedAutoSendTracker = PrimaryQueuedAutoSendTracker()
    private let activeRecordingDeliveryBarrier = ActiveRecordingDeliveryBarrier()

    // Whisper/FluidAudio managers are shared even though jobs are per-session. A
    // cleanup task is therefore a resource barrier: a new recording waits for it,
    // and one session may never clean or preload through another live session.
    private var resourceCleanupTask: Task<Void, Never>?
    private var isResettingRecordingSession = false

    private struct PreparedRecordingStart {
        let requestID: UUID
        let activationTime: Date
        let codexCapture: CodexRecordingCapture?
        let activationUptime: TimeInterval
        let focusedInput: FocusLockService.Target?
    }

    // Reservation across requestRecordPermission → startNewSession scheduling. Without
    // this synchronous token, two rapid Primary start events can both observe no active
    // session before either scheduled MainActor task appends one, creating two mic owners.
    @Published private var recordingStartReservation = RecordingStartReservation()
    private var preparedRecordingStart: PreparedRecordingStart?
    private var reservedCodexSendID: UUID?

    var ownsCodexSend: Bool {
        if let id = recordingStartReservation.pendingID, reservedCodexSendID == id { return true }
        return sessions.contains { $0.codexSendCapture != nil }
    }

    func reserveCodexSend(_ intent: CodexSendIntent, expiresAt: TimeInterval) -> UUID? {
        guard newChatRecordingCapture == .idle, sessions.isEmpty, HistoryAudioRetryState.shared.activeIDs.isEmpty,
              let capture = CodexRecordingCapture.forSend(intent),
              Date().timeIntervalSince1970 < expiresAt,
              PrimaryMouseSessionGate.shared.readiness.isReady,
              sessions.isEmpty, newChatRecordingCapture == .idle else { return nil }
        return reserveRecordingStart(committedVoice: true, codexSend: capture)
    }
    private var typingFocusStartID: UUID?
    private var voiceStop = RecordingStopControl()
    private(set) var primaryStartHandoff: RecordingStartHandoff?

    var lastRecordingStopAt: TimeInterval? { voiceStop.lastStopAt }
    var hasRequestedRecordingStop: Bool {
        guard let id = primaryMouseCaptureStartID else { return false }
        return voiceStop.isStopping(id) || activeRecordingSession?.pendingStopDelay != nil
    }

    // The published state still reflects actual microphone readiness. A button
    // pressed during the committed reservation must not run the idle-start path.
    var recordingControlState: RecordingState {
        if let id = recordingStartReservation.pendingID, voiceStop.owns(id), typingFocusStartID != id {
            return .starting
        }
        return recordingState
    }

    // Each mirrored HUD control belongs to the recording shown on its card.
    // An old click after a handoff cannot toggle a new recording or start one.
    func finishFromRecorderButton(_ session: RecordingSession) {
        guard activeRecordingSession === session else { return }
        if session.liveRecordingState == .starting {
            requestVoiceStop(startID: session.startID, sentAt: Date().timeIntervalSince1970)
            return
        }
        Task { @MainActor [weak self, weak session] in
            guard let self, let session, self.activeRecordingSession === session,
                  session.liveRecordingState.isRecordingOrPaused else { return }
            await self.toggleRecord()
        }
    }

    @discardableResult
    func requestVoiceStop(startID: UUID, sentAt: TimeInterval) -> Bool {
        guard newChatRecordingCapture == .voice(startID) else { return false }
        let ready = activeRecordingSession?.liveRecordingState.isRecordingOrPaused == true
        switch voiceStop.request(startID, sentAt: sentAt, ready: ready) {
        case .refused: return false
        case .alreadyRequested: return true
        case .waitForAudio:
            activeRecordingSession?.acknowledgeCaptureFinish()
            vippLog.notice("Shared recording Stop queued for microphone startup")
        case .finish:
            Task { @MainActor [weak self] in await self?.finishRequestedVoiceStop(startID) }
        }
        return true
    }

    private func finishRequestedVoiceStop(_ id: UUID) async {
        guard voiceStop.isStopping(id), let active = activeRecordingSession,
              active.startID == id, !active.shouldCancel,
              active.liveRecordingState.isRecordingOrPaused else { return }
        await toggleRecord(finishingStartID: id)
    }


    // HUD acknowledgement is deliberately independent of recordingState and the
    // reservation/barrier. It cannot own audio, a destination, Mode or delivery.
    @Published private(set) var startupPresentation = RecorderStartupPresentation()

    @discardableResult
    func commitRecordingStartPresentation(_ requestID: UUID) -> Bool {
        guard canCommitRecordingStartReservation(requestID),
              let preparedRecordingStart else { return false }
        if startupPresentation.requestID != requestID {
            // Ethan wants the video paused on accepted Start, ahead of HUD
            // rendering, Mode selection and opening the microphone. A raw press
            // that can still become a completion gesture owns no browser action.
            if typingFocusStartID != requestID {
                voiceStop.begin(requestID, at: preparedRecordingStart.activationTime.timeIntervalSince1970)
                recorder.recordingActivity.beginVideoPause(for: requestID)
            }
            startupPresentation.commit(requestID, activationUptime: preparedRecordingStart.activationUptime)
        }
        return true
    }

    func recordStartupPlaceholderDraw(requestID: UUID, uptime: TimeInterval) {
        guard let milliseconds = startupPresentation.firstDraw(requestID, uptime: uptime) else { return }
        // Counts/timing only. A drawn shell proves acknowledgement, not PCM or
        // provider health, and the compositor's physical display remains separate.
        vippLog.info("record start: HUD placeholder drawn sinceReservationMs=\(milliseconds, privacy: .public) requestID=\(requestID.uuidString, privacy: .public)")
    }

    /// Typing intent is keyed to an already-owned start; it cannot retarget or
    /// focus a newer session. A late Command in the same chord closes capture
    /// if the immediate Primary start has already passed the hardware boundary.
    func requestTypingFocus(forStart requestID: UUID) {
        guard !voiceStop.isStopping(requestID) else { return }
        if let session = activeRecordingSession, session.startID == requestID {
            if session.canTypeInHUD {
                session.typingFocus.requestInitialFocus()
                if !session.microphoneOff {
                    Task { @MainActor [weak self, weak session] in
                        guard let self, let session, self.activeRecordingSession === session,
                              session.startID == requestID, !session.microphoneOff else { return }
                        await self.toggleSessionMicrophone(session)
                    }
                }
            } else if session.liveRecordingState == .starting {
                typingFocusStartID = nil
                session.microphoneOff = true
                session.hasCapturedAudio = false
                session.typingFocus.requestInitialFocus()
            }
        } else if recordingStartReservation.pendingID == requestID {
            typingFocusStartID = requestID
            // A late typing modifier can claim an accepted request before the
            // session exists. Balance only that request's already-posted pause.
            recorder.recordingActivity.finishVideoPause(for: requestID)
        }
    }

    /// A microphone button is independent of the Primary multi-click classifier.
    /// Keyboard-only composing still uses normal Primary finish while its mic is off.
    func toggleSessionMicrophone(_ session: RecordingSession) async {
        guard !voiceStop.isStopping(session.startID) else { return }
        guard activeRecordingSession === session, session.canTypeInHUD,
              session.liveRecordingState.isRecordingOrPaused,
              !session.microphoneTransitionPending, session.pendingStopDelay == nil else { return }
        session.microphoneTransitionPending = true
        defer { session.finishMicrophoneTransition() }
        do {
            if session.microphoneOff || session.liveRecordingState == .paused {
                // Typing may coexist with a reminder, but actual capture may not.
                // Revoke our admitted child before the hardware-start await.
                CodexSpeechPlaybackReceiver.shared.silenceBeforeRecording()
                try await recorder.enableMicrophoneCapture()
                // Stop can publish .transcribing while waiting for this transition.
                // Retain the fact that AUHAL captured audio before the live-UI guard,
                // otherwise that same session would wrongly take typing-only finish.
                session.hasCapturedAudio = true
                guard activeRecordingSession === session, session.phase == .recording else { return }
                session.microphoneOff = false
                session.liveRecordingState = .recording
                let prepare = session.prepareMicrophoneTranscription
                session.prepareMicrophoneTranscription = nil
                // Realtime setup cannot throw: a provider failure keeps this enabled
                // capture on its completed-WAV fallback, so derived state below is always
                // recomputed instead of reporting a false microphone failure.
                await prepare?()
            } else {
                try await recorder.pauseRecording()
                guard activeRecordingSession === session, session.phase == .recording else { return }
                session.microphoneOff = true
                session.flushSpeechTiming()
            }
            recomputeDerivedState()
        } catch {
            NotificationManager.shared.showNotification(
                title: String(localized: "Microphone could not change state"), type: .error
            )
        }
    }

    /// Recorder-panel visibility must include the synchronous start lifecycle, not
    /// only materialized session cards. An older pipeline may finish while this token
    /// is waiting on permission, cleanup, or a delivery lease.
    var hasPendingRecordingStart: Bool {
        recordingStartReservation.pendingID != nil
    }

    /// Status edges only: no transcript/waveform subscription or idle timer. A
    /// canceled startup with no session card must also release a deferred quit.
    var terminationActivityChanges: AnyPublisher<Void, Never> {
        Publishers.Merge(
            $sessions.map { _ in () },
            $recordingStartReservation.map { _ in () }
        ).eraseToAnyPublisher()
    }

    /// One stable identity across reservation and microphone startup, used only
    /// to prevent a delayed physical mouse release from acting on a new capture.
    var primaryMouseCaptureStartID: UUID? {
        activeRecordingSession?.startID ?? recordingStartReservation.pendingID
    }

    /// Double Top may create a chat for the voice start already requested by its
    /// first press. This is passive lifecycle identity, never a saved destination.
    var newChatRecordingCapture: NewChatRecordingCapture {
        if let session = activeRecordingSession {
            guard !session.microphoneOff, !session.shouldCancel,
                  session.liveRecordingState == .starting || session.liveRecordingState.isRecordingOrPaused else {
                return .unavailable
            }
            return .voice(session.startID)
        }
        if let id = recordingStartReservation.pendingID {
            return typingFocusStartID == id || !voiceStop.owns(id) ? .unavailable : .voice(id)
        }
        guard !hasActiveCaptureOwner, !assistantSession.isVisible, !isResettingRecordingSession else {
            return .unavailable
        }
        return .idle
    }

    /// Includes both a start reservation and a materialized recording session. This
    /// closes the tiny consumed-reservation-to-session-card boundary for UI decisions.
    var hasActiveCaptureOwner: Bool {
        activeRecordingDeliveryBarrier.isDeliveryBlocked
    }

    var blocksSpokenReminders: Bool {
        let session = activeRecordingSession
        return CodexSpeechCapturePolicy.blocksReminder(
            hasCaptureOwner: hasActiveCaptureOwner,
            pendingStart: hasPendingRecordingStart,
            pendingTypingStart: recordingStartReservation.pendingID != nil
                && typingFocusStartID == recordingStartReservation.pendingID,
            liveState: session?.liveRecordingState,
            microphoneOff: session?.microphoneOff == true,
            beganMicrophoneOff: session?.beganMicrophoneOff == true,
            microphoneTransitionPending: session?.microphoneTransitionPending == true
        )
    }

    let recorder = Recorder()
    private let outlineSpeedRelay = RecorderOutlineSpeedRelay()
    let recordingsDirectory: URL

    // Injected managers
    let whisperModelManager: WhisperModelManager
    let transcriptionModelManager: TranscriptionModelManager
    weak var recorderUIManager: RecorderPanelPresenting?

    let modelContext: ModelContext
    internal let serviceRegistry: TranscriptionServiceRegistry
    let enhancementService: AIEnhancementService?
    let assistantSession = AssistantSession()
    let assistantChat: AssistantChatService?
    private let pipeline: TranscriptionPipeline
    private let recoveryJournalStore: RecordingRecoveryJournalStore

    let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "VoiceInkEngine")
    // VIPPDebug: see RecorderUIManager for the filter predicate. Tracks the stop→
    // transcribe state transition and every cancellation request so we can attribute
    // who/when poisons an in-flight pipeline.
    let vippLog = Logger(subsystem: "com.ethansk.VoiceInkPlusPlus", category: "VIPPDebug")

    init(
        modelContext: ModelContext,
        whisperModelManager: WhisperModelManager,
        transcriptionModelManager: TranscriptionModelManager,
        enhancementService: AIEnhancementService? = nil,
        recoveryJournalStore: RecordingRecoveryJournalStore = RecordingRecoveryJournalStore()
    ) {
        self.modelContext = modelContext
        self.whisperModelManager = whisperModelManager
        self.transcriptionModelManager = transcriptionModelManager
        self.enhancementService = enhancementService
        self.recoveryJournalStore = recoveryJournalStore
        if let aiService = enhancementService?.getAIService() {
            self.assistantChat = AssistantChatService(
                modelContext: modelContext,
                aiService: aiService
            )
        } else {
            self.assistantChat = nil
        }

        // Standalone-fork identity: Recordings live under the new bundle id's App Support folder.
        // Must stay in sync with the same path string in VoiceInk.swift + the other Recordings sites.
        let appSupportDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.ethansk.VoiceInkPlusPlus")
        self.recordingsDirectory = appSupportDirectory.appendingPathComponent("Recordings")

        self.serviceRegistry = TranscriptionServiceRegistry(
            modelProvider: whisperModelManager,
            modelsDirectory: whisperModelManager.modelsDirectory,
            modelContext: modelContext
        )
        self.pipeline = TranscriptionPipeline(
            modelContext: modelContext,
            serviceRegistry: serviceRegistry,
            enhancementService: enhancementService
        )

        super.init()

        setupNotifications()
        createRecordingsDirectoryIfNeeded()
    }

    private func createRecordingsDirectoryIfNeeded() {
        do {
            try FileManager.default.createDirectory(at: recordingsDirectory, withIntermediateDirectories: true, attributes: nil)
        } catch {
            logger.error("❌ Error creating recordings directory: \(error, privacy: .public)")
        }
    }

    /// Keep the last safely shown HUD text with the audio lineage, never with an
    /// external destination. A later crash can therefore restore local History without
    /// guessing at focus or delivering into an app the user may no longer be using.
    private func persistRecoveryJournal(
        for session: RecordingSession,
        realtimeDraftText: String?
    ) {
        guard var entry = session.recoveryJournalEntry else { return }
        entry.update(
            realtimeDraftText: realtimeDraftText,
            inputDevice: session.recordingInputDevice
        )
        do {
            try recoveryJournalStore.persist(entry)
            session.recoveryJournalEntry = entry
        } catch {
            // Preserve the previous complete atomic snapshot. It remains enough to
            // recover the WAV; this best-effort update must not interrupt capture.
            logger.error("Could not update active recording recovery journal id=\(entry.id.uuidString, privacy: .public) error=\(String(describing: error), privacy: .public)")
        }
    }

    /// A journal is only disposable once the History row referencing the same WAV has
    /// been saved. If removal itself fails, launch recovery recognizes the existing URL
    /// and clears the stale marker without creating a second History entry.
    private func clearRecoveryJournal(for session: RecordingSession) {
        guard let entry = session.recoveryJournalEntry else { return }
        do {
            try recoveryJournalStore.remove(entry)
            session.recoveryJournalEntry = nil
        } catch {
            logger.error("Could not remove recording recovery journal id=\(entry.id.uuidString, privacy: .public) error=\(String(describing: error), privacy: .public)")
        }
    }

    /// Startup failures normally own no useful audio, but never assume a failed delete
    /// made that true. If the file survives, retaining its journal lets the next launch
    /// repair and surface every frame that did reach disk instead of losing it silently.
    private func discardUnusableRecordingAndJournal(for session: RecordingSession) {
        guard let audioURL = session.audioURL else {
            clearRecoveryJournal(for: session)
            return
        }
        do {
            try FileManager.default.removeItem(at: audioURL)
            session.audioURL = nil
            clearRecoveryJournal(for: session)
        } catch {
            logger.error("Could not remove failed-start audio; retaining crash recovery journal id=\(session.recoveryJournalEntry?.id.uuidString ?? "unknown", privacy: .public) error=\(String(describing: error), privacy: .public)")
        }
    }

    func getEnhancementService() -> AIEnhancementService? {
        return enhancementService
    }

    // MARK: - Session Accessors

    /// The one session currently capturing audio (mic owner), if any. By the one-active
    /// invariant there is at most one. nil ⇒ no recording in progress (idle OR only
    /// background transcriptions running).
    var activeRecordingSession: RecordingSession? {
        sessions.first { $0.phase == .recording }
    }

    /// The most-recent in-flight transcribing/delivering session (the "top card"). Used as
    /// the cancel target when no session is actively recording.
    private var topInFlightSession: RecordingSession? {
        sessions.last { $0.phase == .transcribing || $0.phase == .delivering }
    }

    var recorderCancelTargetID: UUID? {
        (activeRecordingSession ?? topInFlightSession)?.id
    }

    /// Identifies only the newest pending result when Primary begins an idle gesture.
    var pendingClipboardOnlySessionID: UUID? {
        guard activeRecordingSession == nil,
              let session = topInFlightSession,
              session.acceptsCompletionDispositionChanges,
              !session.shouldCancel else { return nil }
        return session.id
    }

    var pendingTypingClipboardOnlySessionID: UUID? {
        guard activeRecordingSession == nil,
              let session = topInFlightSession,
              session.acceptsTypingClipboardOnlyCompletion else { return nil }
        return session.id
    }

    func armTypingClipboardOnlyCompletion(sessionID: UUID) {
        guard let session = activeRecordingSession, session.id == sessionID else { return }
        session.armTypingClipboardOnlyCompletion()
    }

    func selectTypingClipboardOnlyCompletion(sessionID: UUID) -> Bool {
        guard pendingTypingClipboardOnlySessionID == sessionID,
              let session = topInFlightSession else { return false }
        return session.selectTypingClipboardOnlyCompletion()
    }

    /// Applies Won't paste to the first click's result, never an older replacement.
    @discardableResult
    func selectPendingClipboardOnlyCompletion(sessionID: UUID) -> Bool {
        guard pendingClipboardOnlySessionID == sessionID,
              let session = topInFlightSession else { return false }
        return session.selectPendingClipboardOnlyCompletion() // Capture already stopped and restored its owned playback; do not send another media/YouTube toggle here.
    }

    /// Keeps every pending-transcription Primary click bound to the result that was
    /// newest at click one. The session owns the bounded freeze hold, so an async
    /// provider result cannot commit the intermediate Won't paste state before a
    /// still-valid fourth click changes it to paste-without-auto-send.
    @discardableResult
    func applyPendingPrimaryCompletionGesture(
        sessionID: UUID,
        action: PendingPrimaryCompletionGestureAction
    ) -> Bool {
        guard let session = sessions.first(where: { $0.id == sessionID }) else {
            return false
        }
        if action != .endUnchanged,
           pendingClipboardOnlySessionID != sessionID {
            session.endPendingPrimaryCompletionGesture()
            return false
        }
        return session.applyPendingPrimaryCompletionGesture(action)
    }

    func retargetMostRecentPendingTranscriptionToFocusedInput() -> PendingPasteRetargetResult {
        guard let session = sessions.last(where: {
            ($0.phase == .transcribing || $0.phase == .delivering) && $0.acceptsPasteRetargeting
        }) else {
            vippLog.info("paste retarget: no pending transcription still accepts destination changes")
            return .noPendingTranscription
        }

        guard let focusedInput = FocusLockService.shared.captureFocusedInput() else {
            FocusLockService.shared.showPendingPasteInputUnavailable()
            vippLog.info("paste retarget: pending session \(session.id.uuidString, privacy: .public) kept existing destination because no editable input is focused")
            return .noFocusedInput
        }

        let didRetarget = session.retargetPaste(
            to: RecordingPasteTarget(
                destination: .focusedDuringTranscription,
                focusedInput: focusedInput,
                mode: ModeRuntimeResolver.modeSnapshot(
                    forPasteTargetBundleIdentifier: focusedInput.bundleIdentifier
                )
            )
        )
        guard didRetarget else {
            vippLog.info("paste retarget: pending session \(session.id.uuidString, privacy: .public) reached delivery before its destination could change")
            return .noPendingTranscription
        }

        // Success is communicated by the published per-session destination icon
        // switching in place. Keep text reserved for failures; a toast here made the
        // compact recorder noisy and duplicated the much clearer icon transition.
        vippLog.info("paste retarget: pending session \(session.id.uuidString, privacy: .public) destination=focusedDuringTranscription targetCaptured=true")
        beginTerminalPasteTargetEnrichment(
            for: session,
            captured: focusedInput
        )
        return .retargeted
    }

    private func beginTerminalPasteTargetEnrichment(
        for session: RecordingSession,
        captured: FocusLockService.Target
    ) {
        guard FocusLockService.shared.requiresNativeTerminalSessionBinding(
            for: captured
        ) else {
            return
        }
        let task = Task { @MainActor in
            await FocusLockService.shared
                .completingTerminalAutomationTarget(for: captured)
        }
        // This enriches the already accepted exact Next decision; it never recaptures
        // whichever app or Terminal tab happens to be focused when the task finishes.
        session.beginPasteTargetEnrichment(
            captured: captured,
            task: task
        )
    }

    /// Recompute the DERIVED compat `recordingState` + `partialTranscript` from the active
    /// recording session. See the big comment on `recordingState` for why we deliberately
    /// fall back to `.idle` (NOT a transcribing session's state) when nothing is recording.
    private func recomputeDerivedState() {
        let active = activeRecordingSession
        outlineSpeedRelay.follow(active)
        recorder.wandLevelRelay.follow(active)
        if let active {
            recordingState = active.liveRecordingState
            partialTranscript = active.partialTranscript
        } else {
            // No active recording. Background jobs may still be transcribing, but we report
            // .idle so the record shortcut stays usable (can start a new dictation).
            recordingState = .idle
            partialTranscript = ""
        }
    }

    /// Remove a finished/aborted session from the collection + recompute derived state.
    /// SwiftUI animates the card out (transition on the `sessions` array).
    private func removeSession(_ session: RecordingSession) {
        let feedback = sessions.contains(where: { $0.id == session.id })
            ? session.noPasteFeedbackForRetirement() : nil
        startupPresentation.clear(session.startID)
        voiceStop.end(session.startID)
        session.phase = .done
        session.endLiveSelectionCapture()
        session.clearContext()
        sessions.removeAll { $0.id == session.id }
        if let feedback { retainNoPasteOutlineFeedback(feedback) }
        recomputeDerivedState()
    }

    /// Finish only the already-started red animation after the real card leaves.
    /// The original deadline is retained; this never waits in removeSession or
    /// changes the session collection, microphone, pipeline or paste decision.
    /// — GPT-6.1 Sol
    private func retainNoPasteOutlineFeedback(_ feedback: RecorderNoPasteFeedback) {
        let enabled = UserDefaults.standard.object(forKey: RecorderCaptureOutlinePreference.preferenceKey)
            .map { _ in UserDefaults.standard.bool(forKey: RecorderCaptureOutlinePreference.preferenceKey) }
            ?? RecorderCaptureOutlinePreference.defaultValue
        guard enabled, !isResettingRecordingSession,
              recorderUIManager?.isRecorderPanelVisible == true,
              feedback.pulse.startedAt >= noPasteOutlineFeedbackNotBefore,
              noPasteOutlineFeedback.map({ $0.pulse.startedAt <= feedback.pulse.startedAt }) ?? true,
              let remaining = feedback.remaining(at: Date(),
                  reducedMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) else { return }
        noPasteOutlineFeedbackExpiry?.cancel()
        noPasteOutlineFeedback = feedback
        noPasteOutlineFeedbackExpiry = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled, let self,
                  self.noPasteOutlineFeedback?.id == feedback.id,
                  self.noPasteOutlineFeedback?.pulse.id == feedback.pulse.id else { return }
            self.noPasteOutlineFeedback = nil
            self.noPasteOutlineFeedbackExpiry = nil
            // A newer capture/assistant owns visibility independently. Re-run its
            // existing guard instead of blindly hiding a window. — GPT-6.1 Sol
            await self.recorderUIManager?.dismissRecorderPanel()
        }
    }

    /// A new start takes priority over an older decorative receipt. Remember its
    /// boundary too, so an old pipeline cannot replay red after the new start.
    /// — GPT-6.1 Sol
    private func clearNoPasteOutlineFeedback(suppressBefore date: Date) {
        noPasteOutlineFeedbackNotBefore = date
        noPasteOutlineFeedbackExpiry?.cancel()
        noPasteOutlineFeedbackExpiry = nil
        if noPasteOutlineFeedback != nil { noPasteOutlineFeedback = nil }
    }

    var onHUDPauseRequested: (() -> Void)?

    func toggleRecordingPauseFromHUD(_ session: RecordingSession) async {
        guard activeRecordingSession === session, session.phase == .recording,
              session.liveRecordingState.isRecordingOrPaused,
              !session.microphoneTransitionPending, !session.shouldCancel else { return }
        // An explicit UI pause supersedes an undecided Primary click sequence.
        // Otherwise its delayed stop could finalize the session just paused here.
        // Do not put this cancellation inside the gesture's own pause path.
        onHUDPauseRequested?()
        await toggleRecordingPause()
    }

    /// Toggles capture for the existing mic-owning session without finalizing its
    /// audio or changing its paste destination. Pause/resume is deliberately not a
    /// fourth delivery route: only the later single Primary stop or Next stop chooses
    /// how this same session is delivered.
    @discardableResult
    func toggleRecordingPause() async -> Bool {
        guard let session = activeRecordingSession else {
            vippLog.info("recording pause toggle ignored because no active session owns the mic")
            return false
        }

        guard !session.microphoneTransitionPending, session.pendingStopDelay == nil else { return false }
        session.microphoneTransitionPending = true
        defer { session.finishMicrophoneTransition() }
        let previousState = session.liveRecordingState
        do {
            switch previousState {
            case .recording:
                if !session.microphoneOff { try await recorder.pauseRecording() }
                guard activeRecordingSession === session,
                      session.phase == .recording,
                      session.liveRecordingState == previousState,
                      !session.shouldCancel else {
                    return false
                }
                session.liveRecordingState = .paused
                session.microphoneOff = true
                session.flushSpeechTiming()
                vippLog.info("recording pause toggle: session \(session.id.uuidString, privacy: .public) capture=paused playback=unchanged")

            case .paused:
                CodexSpeechPlaybackReceiver.shared.silenceBeforeRecording()
                try await recorder.enableMicrophoneCapture()
                // The stop path waits for this transition; it still owns the audio
                // even if it has already moved this session out of recording.
                session.hasCapturedAudio = true
                guard activeRecordingSession === session,
                      session.phase == .recording,
                      session.liveRecordingState == previousState,
                      !session.shouldCancel else {
                    return false
                }
                session.liveRecordingState = .recording
                session.microphoneOff = false
                let prepare = session.prepareMicrophoneTranscription
                session.prepareMicrophoneTranscription = nil
                // Non-throwing realtime setup: resume must not report failure, or leave the
                // engine's derived state paused, after capture has already restarted.
                await prepare?()
                vippLog.info("recording pause toggle: session \(session.id.uuidString, privacy: .public) capture=resumed playback=unchanged")

            default:
                vippLog.info("recording pause toggle ignored for liveState=\(String(describing: previousState), privacy: .public)")
                return false
            }
            recomputeDerivedState()
            return true
        } catch {
            logger.error("Recording pause toggle failed state=\(String(describing: previousState), privacy: .public) error=\(error, privacy: .public)")
            NotificationManager.shared.showNotification(
                title: previousState == .paused
                    ? String(localized: "Recording could not resume")
                    : String(localized: "Recording could not pause"),
                type: .error
            )
            return false
        }
    }

    /// Updates the active session's provisional or committed completion policy.
    ///
    /// Click two selects clipboard-only immediately so every mirrored HUD can confirm
    /// that no paste will occur. Click three and alternate-stop/reset boundaries restore
    /// normal delivery before they continue, while a committed double-click keeps the
    /// same value through transcription.
    @discardableResult
    func setActiveRecordingCompletionDisposition(
        _ disposition: RecordingCompletionDisposition
    ) -> Bool {
        guard let active = activeRecordingSession,
              active.liveRecordingState.isRecordingOrPaused,
              !active.shouldCancel,
              active.pendingStopDelay == nil else {
            return false
        }
        active.completionDisposition = disposition
        return true
    }

    @discardableResult
    func setActiveRecordingAutoSendDisposition(
        _ disposition: RecordingAutoSendDisposition
    ) -> Bool {
        guard let active = activeRecordingSession,
              active.liveRecordingState.isRecordingOrPaused,
              !active.shouldCancel,
              active.pendingStopDelay == nil else {
            return false
        }
        active.autoSendDisposition = disposition
        return true
    }

    /// Finalizes the active recording as a one-shot clipboard result. This is the
    /// genuine Primary double-click route: it is neither cancel/discard nor any of
    /// the three paste destinations. The session still transcribes normally, while
    /// the pipeline's completion disposition guarantees no paste or auto-send. Its
    /// final stop restores only playback that this recording actually paused, so
    /// Won't paste does not leave the paired YouTube video paused.
    @discardableResult
    func finishActiveRecordingToClipboard(modeId: UUID? = nil) async -> Bool {
        guard let active = activeRecordingSession,
              active.liveRecordingState.isRecordingOrPaused,
              !active.shouldCancel,
              active.pendingStopDelay == nil else {
            vippLog.info("clipboard-only finish ignored because capture cannot accept another Stop")
            return false
        }

        return await toggleRecord(
            modeId: modeId,
            stopPasteDestination: .primaryCurrentInput,
            completionDisposition: .clipboardOnly,
            stopPlaybackDisposition: .restoreOwnedPlayback
        )
    }

    /// Genuine Primary quadruple-click: finish the same capture through ordinary
    /// Primary base-current-input delivery, but suppress this session's configured
    /// Return/Enter exactly once. It is not an exact-input destination or raw-mode path.
    @discardableResult
    func finishActiveRecordingWithoutAutoSend(modeId: UUID? = nil) async -> Bool {
        guard let active = activeRecordingSession,
              active.liveRecordingState.isRecordingOrPaused,
              !active.shouldCancel,
              active.pendingStopDelay == nil else {
            vippLog.info("no-auto-send finish ignored because capture cannot accept another Stop")
            return false
        }

        return await toggleRecord(
            modeId: modeId,
            stopPasteDestination: .primaryCurrentInput,
            completionDisposition: .normalDelivery,
            autoSendDisposition: .suppressOnce,
            stopPlaybackDisposition: .restoreOwnedPlayback
        )
    }

    /// The focused HUD editor keeps both finishes on existing session routes:
    /// Command+Enter uses Primary with one-shot send/steer; Esc uses clipboard-only
    /// recovery. Neither captures a composer, changes Mode or bypasses the barrier.
    private func finishTypedInput(_ session: RecordingSession, withoutPasting: Bool = false) async {
        guard activeRecordingSession === session,
              session.liveRecordingState.isRecordingOrPaused,
              !session.shouldCancel else { return }
        await toggleRecord(
            stopPasteDestination: .primaryCurrentInput,
            // Esc reuses clipboard/History finalization, including recovery and
            // normal formatting. It must never become Cancel or paste-only Return.
            completionDisposition: withoutPasting ? .clipboardOnly : .normalDelivery,
            autoSendDisposition: withoutPasting ? .configured : .commandEnterOnce,
            stopPlaybackDisposition: .restoreOwnedPlayback
        )
    }

    // MARK: - Toggle Record

    /// Reserve one prospective recording before the idle-only Primary debounce yields.
    /// The delivery barrier must begin at the physical single-press candidate, not
    /// 0.45 seconds later, so an older FIFO transcript cannot press Return underneath
    /// the user's new capture intent. Original-input capture is now unused/off;
    /// reserve lifecycle ownership without reading or saving the current composer.
    /// A matching second click cancels this token without showing UI, touching audio,
    /// pausing media, or posting the YouTube recording-start notification.
    func reserveRecordingStart(microphoneOff: Bool = false, committedVoice: Bool = false,
                               codexSend: CodexRecordingCapture? = nil) -> UUID? {
        assert(activeRecordingSession == nil, "one-active-recording invariant violated")
        guard !isResettingRecordingSession else {
            vippLog.notice("record start reservation ignored while a full recording reset is draining old jobs")
            return nil
        }
        guard let requestID = recordingStartReservation.reserve() else {
            vippLog.notice("duplicate START ignored while an earlier start request is pending")
            return nil
        }

        // Another accepted Start during hardware teardown wins permanently,
        // even if that reservation is subsequently cancelled.
        primaryStartHandoff = nil
        reservedCodexSendID = codexSend == nil ? nil : requestID
        // The four-key typing chord reserves delivery, not microphone capture.
        // Bind its intent before this boundary so starting typing neither kills
        // admitted speech nor makes the receiver mistake it for a voice start.
        if microphoneOff { typingFocusStartID = requestID }
        else { CodexSpeechPlaybackReceiver.shared.silenceBeforeRecording() }
        activeRecordingDeliveryBarrier.beginCapture(owner: requestID)
        let activationTime = Date()
        if committedVoice && !microphoneOff { voiceStop.begin(requestID, at: activationTime.timeIntervalSince1970) }
        clearNoPasteOutlineFeedback(suppressBefore: activationTime)
        let captureStartedAt = ProcessInfo.processInfo.systemUptime
        let focusedInput: FocusLockService.Target?
        if FocusLockService.recordingStartInputCaptureEnabled {
            focusedInput = FocusLockService.shared.captureRecordingStartInputSnapshot()
        } else {
            // Primary deliberately follows keyboard focus at final delivery. The
            // unused Next-start feature must not pay for an original-input scan.
            focusedInput = nil
        }
        let captureMilliseconds = Int(
            (ProcessInfo.processInfo.systemUptime - captureStartedAt) * 1_000
        )
        vippLog.info("record start reservation: passive Next capture durationMs=\(captureMilliseconds, privacy: .public) requestID=\(requestID.uuidString, privacy: .public) targetCaptured=\(focusedInput != nil, privacy: .public)")
        preparedRecordingStart = PreparedRecordingStart(
            requestID: requestID,
            activationTime: activationTime,
            codexCapture: codexSend ?? CodexRecordingCapture.atStart(),
            activationUptime: captureStartedAt,
            focusedInput: focusedInput
        )
        return requestID
    }

    func cancelRecordingStartReservation(_ requestID: UUID) {
        startupPresentation.clear(requestID)
        if typingFocusStartID == requestID { typingFocusStartID = nil }
        guard recordingStartReservation.pendingID == requestID else { return }
        recorder.recordingActivity.finishVideoPause(for: requestID)
        if preparedRecordingStart?.requestID == requestID {
            preparedRecordingStart = nil
        }
        voiceStop.end(requestID)
        recordingStartReservation.cancel(requestID)
        activeRecordingDeliveryBarrier.endCapture(owner: requestID)
        reportUnresolvedPrimaryAutoSendIfQueueDrained()
    }

    func canCommitRecordingStartReservation(_ requestID: UUID) -> Bool {
        recordingStartReservation.pendingID == requestID
            && preparedRecordingStart?.requestID == requestID
            && activeRecordingSession == nil
            && !isResettingRecordingSession
    }

    // The single entry point for the record shortcut / record button. Behaviour:
    //   • A session is actively RECORDING → STOP it (move to .transcribing + enqueue its
    //     pipeline on the serial queue, after any configured recording stop delay).
    //   • Voice is starting → finish once audio is ready. Escape remains explicit cancel.
    //   • Otherwise (idle OR only background transcriptions running) → START a fresh
    //     active session.
    @discardableResult
    func toggleRecord(
        modeId: UUID? = nil,
        isAssistantFollowUp: Bool = false,
        stopPasteDestination: RecordingPasteDestination = .primaryCurrentInput,
        completionDisposition: RecordingCompletionDisposition = .normalDelivery,
        autoSendDisposition: RecordingAutoSendDisposition = .configured,
        stopPlaybackDisposition: RecordingStopPlaybackDisposition = .restoreOwnedPlayback,
        reservedStartRequestID: UUID? = nil,
        finishingStartID: UUID? = nil
    ) async -> Bool {
        if let finishingStartID {
            // A delayed Stop must never fall through to Start or a replacement owner.
            guard activeRecordingSession?.startID == finishingStartID,
                  voiceStop.isStopping(finishingStartID) else { return false }
        } else if reservedStartRequestID == nil, hasRequestedRecordingStop {
            return false
        }
        if let reservedStartRequestID,
           activeRecordingSession != nil {
            // A delayed idle start may only create a new capture. If another route
            // acquired the microphone while its timer yielded, cancel the stale
            // token rather than turning it into a stop of that unrelated session.
            cancelRecordingStartReservation(reservedStartRequestID)
            vippLog.notice("toggleRecord: reserved START refused because another session owns capture requestID=\(reservedStartRequestID.uuidString, privacy: .public)")
            return false
        }

        if reservedStartRequestID == nil, recordingControlState == .starting,
           case .voice(let id) = newChatRecordingCapture {
            return requestVoiceStop(startID: id, sentAt: Date().timeIntervalSince1970)
        }
        // Preserve the separate keyboard-only startup cancellation contract.
        if let active = activeRecordingSession, active.liveRecordingState == .starting {
            await cancelSession(active)
            return true
        }

        if let active = activeRecordingSession {
            guard !active.shouldCancel, active.pendingStopDelay == nil else { return false }
            _ = voiceStop.request(active.startID, sentAt: Date().timeIntervalSince1970, ready: true)
            // The accepted Stop owns the full tail and its original destination.
            // A fresh physical press may request the next mic, never edit this job.
            let handoff = active.liveRecordingState == .recording && !active.microphoneOff
                ? RecordingStartHandoff(sessionID: active.id, beganAt: ProcessInfo.processInfo.systemUptime)
                : nil
            primaryStartHandoff = handoff
            defer {
                if primaryStartHandoff === handoff { primaryStartHandoff = nil }
            }
            recorder.requestVoiceRestoration()
            // Release the exact browser video at the accepted Stop. AUHAL and
            // realtime still capture the full configured tail independently.
            recorder.recordingActivity.finishVideoPause(for: active.startID, disposition: stopPlaybackDisposition)
            // Flush composition before the editor collapses, without sealing its
            // run before the final captured words. This is presentation only:
            // the existing real 600 ms tail and its capture owner remain intact.
            RecorderTypingTextView.releaseKeyboardBeforeFinish()
            // Accept Ethan's selected Stop delivery before the microphone tail.
            // The live capture stays open, but later clicks cannot rewrite this choice.
            active.completionDisposition = completionDisposition
            active.autoSendDisposition = autoSendDisposition
            active.acknowledgeCaptureFinish()
            let primaryFinish = PrimaryFinishActivity(session: active, destination: stopPasteDestination)
            let stopDelay = RecordingStopDelay.duration(
                milliseconds: UserDefaults.standard.integer(forKey: RecordingStopDelay.preferenceKey),
                state: active.liveRecordingState,
                microphoneOff: active.microphoneOff
            )
            if stopDelay > .zero, !active.microphoneTransitionPending {
                // Keep the existing audio writer and realtime stream live through the delay.
                // The first accepted Stop owns this session's finish and its delivery route.
                let delay = Task { try await Task.sleep(for: stopDelay) }
                active.pendingStopDelay = delay
                defer { active.pendingStopDelay = nil }
                do {
                    try await delay.value
                } catch {
                    return false
                }
                guard activeRecordingSession === active,
                      !active.shouldCancel, !isResettingRecordingSession else { return false }
            }

            // A completed older normal Primary job may paste while this capture is live,
            // but its Return is suppressed so the two recordings remain one FIFO cohort.
            // Every other side effect remains blocked. Release capture ownership only
            // after this stop path freezes/enqueues the active session's immutable job
            // (or safely cancels), so a tail Return can never overtake this recording.
            defer {
                activeRecordingDeliveryBarrier.endCapture(owner: active.id)
                reportUnresolvedPrimaryAutoSendIfQueueDrained()
            }

            // ── STOP branch ──────────────────────────────────────────────────────────
            // The mic owner stops. We flip its phase .recording→.transcribing, release the
            // mic (recorder.stopRecording), build its Transcription record, and ENQUEUE the
            // pipeline on the serial queue. CRITICAL: we do NOT await the pipeline here —
            // that inline await is exactly what blocked the next start in the old engine.
            // The function returns as soon as the mic is free, so a record press right after
            // can immediately START a new session.
            switch stopPasteDestination {
            case .recordingStart:
                let focusedInput = active.recordingStartFocusedInput
                active.pasteTarget = RecordingPasteTarget(
                    destination: .recordingStart,
                    focusedInput: focusedInput,
                    // Native Terminal identity enrichment updates this same atomic
                    // target while recording; keep its already frozen Mode.
                    mode: active.pasteTarget.mode
                )
            case .primaryCurrentInput:
                // PRIMARY IS BASE VOICEINK. Do not capture a Telegram/OpenAI/Terminal
                // wrapper here and do not snapshot an app-specific Mode. The eventual
                // system Cmd-V and generic Return follow whichever keyboard input and
                // Mode are current at delivery. Only a later physical Next press may
                // replace this with an exact focusedDuringTranscription target.
                active.discardPasteTargetEnrichment()
                active.pasteTarget = RecordingPasteTarget(
                    destination: .primaryCurrentInput,
                    focusedInput: nil
                )
            case .focusedDuringTranscription:
                preconditionFailure("A transcription-time target can only be selected after recording has stopped")
            }

            // Publish the feedback token only after the selected route has owned
            // its per-session target. All mirrored recorder windows observe this
            // same session and therefore pulse in sync without re-reading focus.
            if completionDisposition == .normalDelivery {
                active.signalDestinationAction(stopPasteDestination)
            }

            vippLog.info("toggleRecord: STOP session \(active.id.uuidString, privacy: .public) → .transcribing destination=\(String(describing: stopPasteDestination), privacy: .public) targetCaptured=\(active.pasteTarget.focusedInput != nil, privacy: .public) deliveryPolicy=\(stopPasteDestination.usesBaseCurrentInputDelivery ? "baseCurrentInput" : "exactNextLatch", privacy: .public) autoSendDisposition=\(String(describing: autoSendDisposition), privacy: .public) shouldCancel=\(active.shouldCancel, privacy: .public)")

            RecorderTypingTextView.releaseKeyboardBeforeFinish()
            // Stop-stage stamps are numeric receipts only; see the log below.
            let stopStagesStarted = ContinuousClock.now
            active.phase = .transcribing
            active.liveRecordingState = .transcribing
            active.endLiveSelectionCapture()
            // Only now may a focus change collapse the selection. Do not wait
            // for transcription, ask for a target or delay the paste pipeline.
            if active.completionDisposition == .normalDelivery && !active.shouldCancel {
                primaryFinish?.publish()
            }
            // Realtime remains HUD-only while capture is live. At the irreversible
            // stop boundary, however, persist the last HUD text beside the original
            // WAV before starting asynchronous finalization. This is local recovery
            // state only: it never creates or mutates a destination-app draft. A
            // genuine Primary double-click therefore leaves a reopenable draft even
            // if the provider or app exits before the final clipboard result arrives.
            // Freeze value snapshots before yielding. Building full recovery XML
            // can include large selections; it must not block the first loading
            // frame or recalculate from a newer recording's state. The single
            // existing pipeline still owns final delivery, after recovery saves.
            let stoppedReferences = active.liveSelectionReferencesForDelivery
            let stoppedTranscript = active.partialTranscript
            let recoveryDraft = Task.detached(priority: .userInitiated) {
                LiveSelectionReference.interleaving(
                    stoppedReferences, with: stoppedTranscript, includeTiming: true
                )
            }
            active.partialTranscript = ""
            active.startID = UUID() // invalidate the start handshake token (it has fully started)
            recomputeDerivedState()

            // Finish is still owned by this session. Let an in-flight mic enable
            // settle before closing its WAV or releasing the shared recorder.
            let stopPreparedAt = ContinuousClock.now
            await active.waitForMicrophoneTransition()
            let microphoneSettledAt = ContinuousClock.now
            await recorder.stopRecording(
                playbackDisposition: stopPlaybackDisposition
            )
            let hardwareStoppedAt = ContinuousClock.now
            active.recoverablePartialTranscript = await recoveryDraft.value
            let recoveryJoinedAt = ContinuousClock.now
            // ── RAPID-SESSION MEDIA OWNERSHIP ──
            // System-output unmute and playback restoration are intentionally separate.
            // PlaybackController retains the exact paused source under recording-scoped
            // leases: an immediate built-in-speaker session B transfers that ownership
            // without an intermediate play/pause pair, while an external-output B does
            // not cancel A's earned resume. The delayed source is never cleared before
            // its explicit play completes, so a rapid start cannot strand paused media.

            if let audioURL = active.audioURL {
                if !active.shouldCancel {
                    // Build and save the recoverable record before enqueueing the
                    // asynchronous pipeline. `.recoverableDraft` distinguishes a
                    // durable audio/HUD snapshot from an empty legacy pending row;
                    // normal completion will replace it with `.completed`.
                    let hasRealtimeDraft = !active.recoverablePartialTranscript
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .isEmpty
                    let transcription = makeRecordingTranscription(
                        for: audioURL,
                        text: "",
                        duration: 0,
                        transcriptionConfiguration: active.transcriptionConfiguration,
                        recordingInputDevice: active.recordingInputDevice,
                        realtimeDraftText: active.recoverablePartialTranscript,
                        preservesOriginalAudioForRecovery: completionDisposition == .clipboardOnly,
                        transcriptionStatus: completionDisposition == .clipboardOnly || hasRealtimeDraft
                            ? .recoverableDraft
                            : .pending
                    )
                    modelContext.insert(transcription)
                    var savedRecordingDraft = false
                    do {
                        try modelContext.save()
                        savedRecordingDraft = true
                    } catch {
                        logger.error("Failed to persist stopped recording draft before transcription: \(error, privacy: .public)")
                    }
                    if savedRecordingDraft {
                        // The persisted History row now owns this exact WAV. Do not
                        // remove its crash journal before that save boundary succeeds.
                        clearRecoveryJournal(for: active)
                        NotificationCenter.default.post(name: .transcriptionCreated, object: transcription)
                    }
                    let historySavedAt = ContinuousClock.now

                    active.pipelineTranscriptionID = transcription.id
                    enqueueTranscription(for: active, transcription: transcription)
                    // The WAV is closed and the previous job owns its FIFO place.
                    // Reserve synchronously BEFORE ending its delivery barrier, so
                    // Return cannot slip between these two dictations. No wait for text.
                    if let handoff, primaryStartHandoff === handoff {
                        primaryStartHandoff = nil
                        handoff.finish(at: ProcessInfo.processInfo.systemUptime) {
                            vippLog.notice("Primary restart expired during microphone shutdown")
                            if PrimaryMouseSessionGate.shared.readiness.isReady {
                                NotificationManager.shared.showBlockedStartHint(String(
                                    localized: "The previous recording took too long to finish. Press again to start recording."
                                ))
                            }
                        }
                    }
                    // Numeric stop-stage receipt (milliseconds plus session ID only).
                    // stopPrepMs: synchronous state flips, snapshot freeze and derived-
                    // state publish; micTransitionMs: the in-flight mic enable settling;
                    // hardwareStopMs: AUHAL stop and WAV close on the audio queue;
                    // recoveryJoinMs: remaining wait for the worker's recovery draft;
                    // historySaveMs: row build/insert/save, journal removal and the
                    // synchronous .transcriptionCreated observers; enqueueMs: registry
                    // binding, eager provider finalization start and queue task
                    // creation. Together they separate the measured stop→enqueue
                    // interval; the later queue wait is reported at `pipeline run START`.
                    vippLog.info("toggleRecord: stop stages stopPrepMs=\(PipelineStageTimings.milliseconds(from: stopStagesStarted, to: stopPreparedAt), format: .fixed(precision: 1), privacy: .public) micTransitionMs=\(PipelineStageTimings.milliseconds(from: stopPreparedAt, to: microphoneSettledAt), format: .fixed(precision: 1), privacy: .public) hardwareStopMs=\(PipelineStageTimings.milliseconds(from: microphoneSettledAt, to: hardwareStoppedAt), format: .fixed(precision: 1), privacy: .public) recoveryJoinMs=\(PipelineStageTimings.milliseconds(from: hardwareStoppedAt, to: recoveryJoinedAt), format: .fixed(precision: 1), privacy: .public) historySaveMs=\(PipelineStageTimings.milliseconds(from: recoveryJoinedAt, to: historySavedAt), format: .fixed(precision: 1), privacy: .public) enqueueMs=\(PipelineStageTimings.milliseconds(from: historySavedAt, to: ContinuousClock.now), format: .fixed(precision: 1), privacy: .public) session=\(active.id.uuidString, privacy: .public)")
                    return true
                } else {
                    // Cancelled while recording → save a canceled record, no pipeline.
                    await finishCanceledRecording(active)
                    removeSession(active)
                }
            } else {
                // No file captured (e.g. start failed). Just tear the session down.
                if !active.shouldCancel {
                    logger.error("❌ No recorded file found after stopping recording")
                    NotificationManager.shared.showNotification(
                        title: String(localized: "Recording failed: no audio file was captured"),
                        type: .error
                    )
                }
                active.transcriptionSession?.cancel()
                removeSession(active)
                await cleanupResourcesIfUnused(
                    retiringOwnerIsCurrent: true,
                    reason: "recording stopped without an audio file"
                )
            }
            return false
        } else {
            // ── START branch ─────────────────────────────────────────────────────────
            // Primary idle debounce may already own a synchronous reservation. Other
            // start routes reserve here and commit immediately. Either way the exact
            // prepared token is consumed once; a stale timer can never create capture.
            let startRequestID: UUID
            if let reservedStartRequestID {
                startRequestID = reservedStartRequestID
            } else if let requestID = reserveRecordingStart() {
                startRequestID = requestID
            } else {
                return false
            }
            guard recordingStartReservation.pendingID == startRequestID,
                  let preparedRecordingStart,
                  preparedRecordingStart.requestID == startRequestID else {
                cancelRecordingStartReservation(startRequestID)
                vippLog.notice("toggleRecord: stale reserved START refused requestID=\(startRequestID.uuidString, privacy: .public)")
                return false
            }
            // Commit only after the pending-result gesture decision has accepted
            // Start. Render acknowledgement before costly setup, without faking
            // .starting. Unused original-input capture remains disabled.
            guard commitRecordingStartPresentation(startRequestID) else {
                cancelRecordingStartReservation(startRequestID)
                return false
            }
            await recorderUIManager?.flushStartupPresentation(requestID: startRequestID)
            // Rendering yields: reset, a disabled mouse gate or a stale callback
            // must not resurrect a canceled request or consume a newer one.
            guard canCommitRecordingStartReservation(startRequestID) else {
                cancelRecordingStartReservation(startRequestID)
                await recorderUIManager?.dismissRecorderPanel()
                return false
            }
            self.preparedRecordingStart = nil

            let canContinueAssistantSession = preparedRecordingStart.codexCapture?.send == nil
                && isAssistantFollowUp && assistantSession.canSendFollowUp
            let useCase: RecordingSession.UseCase = canContinueAssistantSession ? .assistantFollowUp : .newSession

            if !useCase.isAssistantFollowUp {
                assistantSession.reset()
            }

            // This is nil while original-input capture is unused/off. Primary
            // continues to own no saved input or destination Mode; it follows the
            // current system-focused input when the final paste is issued.
            let recordingStartFocusedInput = preparedRecordingStart.focusedInput
            let activationTime = preparedRecordingStart.activationTime
            let recordingStartIdentityTask: Task<
                FocusLockService.Target,
                Never
            >?
            if let recordingStartFocusedInput,
               FocusLockService.shared.requiresNativeTerminalSessionBinding(
                   for: recordingStartFocusedInput
               ) {
                // Begin beside microphone startup, never in front of it. Delivery
                // awaits this same bounded decision-token task if Next is pressed
                // before Terminal finishes returning its exact window/TTY pair.
                recordingStartIdentityTask = Task { @MainActor in
                    await FocusLockService.shared
                        .completingTerminalAutomationTarget(
                            for: recordingStartFocusedInput
                        )
                }
            } else {
                recordingStartIdentityTask = nil
            }

            requestRecordPermission { [weak self] granted in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if granted {
                        await self.startNewSession(
                            startRequestID: startRequestID,
                            activationTime: activationTime,
                            codexCapture: preparedRecordingStart.codexCapture,
                            modeId: modeId,
                            useCase: useCase,
                            recordingStartFocusedInput:
                                recordingStartFocusedInput,
                            recordingStartIdentityTask:
                                recordingStartIdentityTask
                        )
                    } else {
                        recordingStartIdentityTask?.cancel()
                        self.cancelRecordingStartReservation(startRequestID)
                        await self.recorderUIManager?.dismissRecorderPanel()
                        self.logger.error("Recording permission denied")
                    }
                }
            }
            return true
        }
    }

    // MARK: - Start a fresh session

    // Creates a brand-new RecordingSession, drives the same start handshake the old engine
    // used (permission already granted, recorder.startRecording, mode config apply, streaming
    // session prepare, model preload), and appends it to `sessions` with phase .recording.
    private func startNewSession(
        startRequestID: UUID,
        activationTime: Date,
        codexCapture: CodexRecordingCapture?,
        modeId: UUID?,
        useCase: RecordingSession.UseCase,
        recordingStartFocusedInput: FocusLockService.Target?,
        recordingStartIdentityTask: Task<FocusLockService.Target, Never>?
    ) async {
        let startWaitBeganAt = Date()
        let startWasDeferred = activeRecordingDeliveryBarrier.isCaptureStartBlocked
        if startWasDeferred {
            vippLog.info("record start: DEFERRED while an older delivery lease completes requestID=\(startRequestID.uuidString, privacy: .public)")
        }
        let captureMayStart = await activeRecordingDeliveryBarrier
            .waitUntilCaptureMayStart {
                self.recordingStartReservation.pendingID == startRequestID
                    && !self.isResettingRecordingSession
            }
        if startWasDeferred {
            let elapsedMilliseconds = Int(
                Date().timeIntervalSince(startWaitBeganAt) * 1_000
            )
            vippLog.info("record start: RESUMED captureMayStart=\(captureMayStart, privacy: .public) waitMs=\(elapsedMilliseconds, privacy: .public) requestID=\(startRequestID.uuidString, privacy: .public)")
        }
        guard captureMayStart else {
            recordingStartIdentityTask?.cancel()
            cancelRecordingStartReservation(startRequestID)
            vippLog.notice("startNewSession: START reservation canceled while waiting for an older delivery requestID=\(startRequestID.uuidString, privacy: .public)")
            return
        }

        // Cleanup yields while shared model managers release memory. Keep the start
        // reservation owned across that wait so no second start can overtake it, then
        // revalidate the token before creating a session or touching shared resources.
        if let resourceCleanupTask {
            let cleanupWaitStarted = ProcessInfo.processInfo.systemUptime
            await resourceCleanupTask.value
            let cleanupWaitMs = Int((ProcessInfo.processInfo.systemUptime - cleanupWaitStarted) * 1_000)
            vippLog.info("record start: cleanup wait completed durationMs=\(cleanupWaitMs, privacy: .public) requestID=\(startRequestID.uuidString, privacy: .public)")
        }

        // Consume the exact reservation before creating the session. MainActor isolation
        // makes this an atomic handoff: stale permission callbacks and duplicate start
        // events cannot append another mic owner.
        guard recordingStartReservation.consume(startRequestID),
              activeRecordingSession == nil else {
            if activeRecordingSession?.startID != startRequestID {
                recorder.recordingActivity.finishVideoPause(for: startRequestID)
            }
            startupPresentation.clear(startRequestID)
            recordingStartIdentityTask?.cancel()
            activeRecordingDeliveryBarrier.endCapture(owner: startRequestID)
            reportUnresolvedPrimaryAutoSendIfQueueDrained()
            vippLog.notice("startNewSession: stale or duplicate START refused requestID=\(startRequestID.uuidString, privacy: .public)")
            return
        }

        let startID = startRequestID
        let session = RecordingSession(
            phase: .recording,
            useCase: useCase,
            startID: startID,
            recordingStartFocusedInput: recordingStartFocusedInput
        )
        if !useCase.isAssistantFollowUp { session.bindCodexCapture(codexCapture) }
        guard activeRecordingDeliveryBarrier.transferCapture(
            from: startRequestID,
            to: session.id
        ) else {
            recorder.recordingActivity.finishVideoPause(for: startRequestID)
            startupPresentation.clear(startRequestID)
            recordingStartIdentityTask?.cancel()
            // Normally a failed transfer means reset already removed the reservation.
            // Defensively release it anyway: a duplicate destination owner must not
            // strand the start token and block every later delivery forever.
            activeRecordingDeliveryBarrier.endCapture(owner: startRequestID)
            reportUnresolvedPrimaryAutoSendIfQueueDrained()
            vippLog.fault("startNewSession: capture ownership transfer refused requestID=\(startRequestID.uuidString, privacy: .public) sessionID=\(session.id.uuidString, privacy: .public)")
            return
        }
        // Born .recording but we drive it through .starting → .recording during the handshake.
        session.liveRecordingState = .starting
        if voiceStop.isStopping(startID) { session.acknowledgeCaptureFinish() }
        session.microphoneOff = typingFocusStartID == startID
        session.beganMicrophoneOff = session.microphoneOff
        session.hasCapturedAudio = !session.microphoneOff
        if !session.microphoneOff { recorder.beginVoiceMuteCapture() }
        session.onTypingSubmit = { [weak self, weak session] in
            guard let self, let session else { return }
            Task { @MainActor in await self.finishTypedInput(session) }
        }
        session.onTypingFinishWithoutPasting = { [weak self, weak session] in
            guard let self, let session else { return }
            Task { @MainActor in await self.finishTypedInput(session, withoutPasting: true) }
        }
        session.onMicrophoneToggle = { [weak self, weak session] in
            guard let self, let session else { return }
            Task { @MainActor in await self.toggleSessionMicrophone(session) }
        }
        session.onPauseToggle = { [weak self, weak session] in
            guard let self, let session else { return }
            Task { @MainActor in await self.toggleRecordingPauseFromHUD(session) }
        }

        // Append to the collection so the card appears immediately (shows the .starting state).
        // One synchronous handoff: the real card replaces acknowledgement without
        // a fake session, empty frame or second entrance animation.
        startupPresentation.handoff(startRequestID)
        sessions.append(session)
        recomputeDerivedState()
        // The user's composing session starts now, not after the microphone
        // handshake. Catch first highlights during startup and before explicit
        // typing focus moves into our panel. removeSession owns cancellation.
        session.beginLiveSelectionCapture(activationTime: activationTime)
        if session.microphoneOff {
            // The explicit keyboard chord owns focus as soon as its editor
            // mounts, not after the microphone/WAV handshake. Capture the
            // pre-existing selection first; never focus a different session.
            typingFocusStartID = nil
            session.typingFocus.requestInitialFocus()
        }

        if let recordingStartIdentityTask,
           let recordingStartFocusedInput {
            session.beginPasteTargetEnrichment(
                captured: recordingStartFocusedInput,
                task: recordingStartIdentityTask
            )
        }

        // Create a recording-owned lazy cache. This performs no SwiftData work unless a
        // provisional or URL-resolved Mode actually selects OpenAI; on first OpenAI use it
        // freezes prompt, the OpenAI-only Vocabulary shortlist, and (only when opted in)
        // bounded active-Codex excerpts. With excerpts off, no Codex session files are read
        // on this latency-sensitive recording-start path.
        // Both Mode resolutions then reuse that one value.
        let requestInputSnapshotCache = TranscriptionRequestInputSnapshotCache(
            staticPrompt: UserDefaults.standard.string(forKey: "TranscriptionPrompt"),
            modelContext: self.modelContext
        )

        let sendMode = session.codexSendCapture?.mode
        let activeModeTask: Task<Void, Never>
        if sendMode != nil {
            // Never switch the global Mode or consult a different foreground app
            // for this recording-only destination.
            activeModeTask = Task {}
        } else {
            activeModeTask = ActiveWindowService.shared.beginApplyingConfiguration(modeId: modeId) { [weak self, weak session] in
                guard let self, let session else { return false }
                // Only keep applying config while THIS session is still the live start.
                return session.startID == startID && !session.shouldCancel && self.sessions.contains(where: { $0.id == session.id })
            }
        }

        // The app/default Mode is applied synchronously before beginApplyingConfiguration
        // returns; capture that provisional transcription configuration immediately.
        // If the user stops during an asynchronous browser-URL lookup, this session still
        // owns its own model/language/prompt rather than falling back later to session B's
        // globally current Mode.
        session.transcriptionConfiguration = ModeRuntimeResolver.transcriptionConfiguration(
            mode: sendMode, transcriptionModelManager: self.transcriptionModelManager,
            requestInputSnapshotCache: requestInputSnapshotCache
        )
        session.showsRealtimeTranscriptHUD =
            session.transcriptionConfiguration?.isRealtimeEnabled == true

        do {
            let fileName = "\(UUID().uuidString).wav"
            let permanentURL = self.recordingsDirectory.appendingPathComponent(fileName)
            session.audioURL = permanentURL

            // The Core Audio writer finalizes RIFF/data lengths only on close. Create
            // durable lineage before AUHAL can write a frame, otherwise a force-quit
            // could leave usable PCM with neither a valid header nor a History row.
            // A missing journal is a recovery guarantee failure, so do not start capture.
            session.recoveryJournalEntry = try recoveryJournalStore.begin(audioURL: permanentURL)

            // Keep one callback across the startup-to-streaming handoff. Replacing a
            // pending closure and draining its array separately lets a retained old
            // closure append too late or a newer live chunk overtake buffered PCM.
            // The bounded router serializes that transition and forces complete-WAV
            // fallback instead of silently dropping startup audio if setup wedges.
            let startupAudioRouter = RecordingStartupAudioRouter()
            session.startupAudioRouter = startupAudioRouter
            self.recorder.onAudioChunk = startupAudioRouter.receive

            // The synchronous handoff above already published this exact starting
            // session. Republishing here repeats HUD/annotation/service work before
            // capture without changing state. Keep the first handoff and all Mode,
            // selection, journal and router setup intact.
            // Found by GPT-6.2 Astra. Fixed by GPT-6.1 Sol.
            let startedWithMicrophoneOff = session.microphoneOff
            session.recordingInputDevice = try await self.recorder.startRecording(
                toOutputFile: permanentURL, initiallyPaused: startedWithMicrophoneOff, startRequestID: startID
            )
            if session.microphoneOff && !startedWithMicrophoneOff {
                // Command can arrive after the base chord began immediate startup.
                // Close that same capture before publishing a typing-ready HUD.
                try await self.recorder.pauseRecording()
            }
            persistRecoveryJournal(for: session, realtimeDraftText: nil)

            // A panel going away is not a Stop. Re-present it without
            // activating the app, only for the owner of this exact start.
            if RecorderPanelLifecyclePolicy.shouldReportUnexpectedStartupAbort(
                startTokenIsCurrent: session.startID == startID,
                sessionStillOwnsMic: self.activeRecordingSession === session,
                panelIsVisible: self.recorderUIManager?.isRecorderPanelVisible == true,
                canceled: session.shouldCancel
            ) {
                _ = self.recorderUIManager?.restoreRecordingPanel()
            }
            // Presentation can synchronously cause other lifecycle work.
            // A superseded start never closes the shared microphone.
            guard session.startID == startID, self.activeRecordingSession === session else {
                activeModeTask.cancel()
                return
            }
            guard !session.shouldCancel, self.recorderUIManager?.isRecorderPanelVisible == true else {
                activeModeTask.cancel()
                if !session.shouldCancel {
                    vippLog.fault("startNewSession: recorder panel recovery failed; retaining captured audio in History")
                }
                // No invisible capture. A successful recorder start can already
                // contain speech. Finalize and retain it as for the explicit X.
                await self.cancelSession(session)
                await self.recorderUIManager?.dismissRecorderPanel()
                return
            }

            session.liveRecordingState = .recording
            session.phase = .recording
            recomputeDerivedState()
            if voiceStop.isStopping(startID), !session.microphoneOff {
                // Only after successful audio startup. Keep the real tail, normal
                // queue, delivery policy and exactly one owned Voice restoration.
                await finishRequestedVoiceStop(startID)
                return
            }
            session.dispatchPendingTypingSubmit()
            if typingFocusStartID == startID {
                typingFocusStartID = nil
                session.typingFocus.requestInitialFocus()
            }
            // Do not silently revive unused original-input capture after audio
            // starts. That retry otherwise scans the chat again (or even the HUD)
            // despite deliberately skipping the shortcut/reservation reads.
            if FocusLockService.recordingStartInputCaptureEnabled,
               session.recordingStartFocusedInput == nil {
                let retryTarget = FocusLockService.shared
                    .captureFocusedInputSnapshot(
                        allowApplicationFallback: true
                    )
                session.recordingStartFocusedInput = retryTarget
                session.pasteTarget = RecordingPasteTarget(
                    destination: .recordingStart,
                    focusedInput: retryTarget,
                    mode: ModeRuntimeResolver.modeSnapshot(
                        forPasteTargetBundleIdentifier:
                            retryTarget?.bundleIdentifier
                    )
                )
                if let retryTarget {
                    beginTerminalPasteTargetEnrichment(
                        for: session,
                        captured: retryTarget
                    )
                }
            }
            FocusLockService.shared.showRecordingStartInput(session.recordingStartFocusedInput) // Show the saved destination only after microphone recording really started, never when post-recording transcription begins.

            await activeModeTask.value

            guard session.liveRecordingState.isRecordingOrPaused,
                  self.activeRecordingSession === session,
                  session.startID == startID,
                  !session.shouldCancel else {
                return
            }

            // The recording-start cleanup still retires stale paste-target work.
            // Never sample the window, general clipboard or focused text for AI
            // here. Deliberate highlights use the separate live selection path.
            if sendMode == nil { session.clearContext() }

            // Final per-recording freeze. Still ahead of `streamingSession.prepare`, so the
            // provider socket is opened with this snapshot and never with a later one.
            guard let transcriptionConfiguration = ModeRuntimeResolver.transcriptionConfiguration(
                mode: sendMode, transcriptionModelManager: self.transcriptionModelManager,
                recordingModel: session.transcriptionConfiguration?.model,
                requestInputSnapshotCache: requestInputSnapshotCache
            ) else {
                NotificationManager.shared.showNotification(title: String(localized: "No AI Model Selected"), type: .error)
                await self.recorder.stopRecording()
                discardUnusableRecordingAndJournal(for: session)
                self.removeSession(session)
                self.activeRecordingDeliveryBarrier.endCapture(owner: session.id)
                self.reportUnresolvedPrimaryAutoSendIfQueueDrained()
                await self.cleanupResourcesIfUnused(
                    retiringOwnerIsCurrent: true,
                    reason: "recording had no selected model"
                )
                await self.recorderUIManager?.dismissRecorderPanel()
                return
            }

            session.transcriptionConfiguration = transcriptionConfiguration
            session.showsRealtimeTranscriptHUD =
                self.serviceRegistry.shouldUseRealtimeTranscription(
                    for: transcriptionConfiguration
                )

            session.prepareMicrophoneTranscription = { [weak self, weak session] in
                guard let self, let session, self.activeRecordingSession === session,
                      session.startID == startID, !session.shouldCancel else { return }
            if self.serviceRegistry.shouldUseRealtimeTranscription(for: transcriptionConfiguration) {
                let streamingSession = self.serviceRegistry.createSession(
                    for: transcriptionConfiguration,
                    onPartialTranscript: { [weak self, weak session] partial in
                        Task { @MainActor in
                            guard let self, let session,
                                  session.startID == startID,
                                  session.liveRecordingState == .recording,
                                  !session.microphoneOff else {
                                return
                            }
                            // Streaming callbacks only repaint the black recorder HUD. Writing
                            // partials into a destination creates a second mutable draft, races
                            // Ethan's edits/focus, and duplicates the single final delivery below.
                            session.recordSpeechActivity(partial)
                            session.partialTranscript = partial
                            if let entry = session.recoveryJournalEntry {
                                self.recoveryJournalStore.persistLiveDraft(
                                    entry,
                                    transcript: partial,
                                    references: session.liveSelectionReferencesForRecovery,
                                    inputDevice: session.recordingInputDevice
                                )
                            }
                            // Mirror to the engine's derived partial only while this is the
                            // active recording session (it always is here, but be explicit).
                            if self.activeRecordingSession?.id == session.id {
                                self.partialTranscript = partial
                            }
                        }
                    },
                    onRealtimeSilenceSleepChange: { [weak session] sleeping, generation in
                        // Presentation only: the optional GPT Live silence sleep reports
                        // that this session's network stream is resting. The microphone,
                        // WAV, destination, Mode and delivery are untouched. Generations
                        // discard a stale update that arrives out of order.
                        Task { @MainActor in
                            session?.applyRealtimeStreamSleeping(sleeping, generation: generation)
                        }
                    },
                    onRealtimeStartupFailure: { [weak self, weak session] in
                        // A's delayed connect failure must never repaint or warn over B.
                        // Keep A's WAV, Stop controls, recovery and delivery unchanged.
                        // Found by Claude Opus 5.5. Fixed by GPT-6.1 Sol.
                        guard let self, let session else { return }
                        let outcome = RealtimeTranscriptionStartup.backgroundProviderFailure(
                            session: session,
                            ownsLiveCapture: {
                                self.activeRecordingSession === session && session.startID == startID
                            }
                        )
                        self.applyRealtimeStartupOutcome(outcome, sessionID: session.id)
                    }
                )
                session.transcriptionSession = streamingSession
                // Realtime is an optional accelerator on top of capture that is already
                // live (WAV open, microphone capturing). Resolve every provider outcome
                // without throwing: connect, keep this still-live recording on its
                // complete-WAV fallback, or release a superseded attempt. A thrown
                // preparation must never reach the hardware-start catch below, which stops
                // the shared Recorder, deletes the WAV/journal and dismisses the HUD.
                // Ownership is re-evaluated after the await, so A's late result can never
                // install a callback into, or detach, B's Recorder.
                let outcome = await RealtimeTranscriptionStartup.prepare(
                    streamingSession: streamingSession,
                    configuration: transcriptionConfiguration,
                    session: session,
                    startupAudioRouter: startupAudioRouter,
                    ownsLiveCapture: { [weak self, weak session] in
                        guard let self, let session else { return false }
                        return session.liveRecordingState.isRecordingOrPaused
                            && self.activeRecordingSession === session
                            && session.startID == startID
                            && !session.shouldCancel
                    },
                    detachRecorderAudio: { [weak self] in
                        self?.recorder.onAudioChunk = nil
                    }
                )
                self.applyRealtimeStartupOutcome(outcome, sessionID: session.id)
            } else {
                session.transcriptionSession = nil
                startupAudioRouter.close()
                self.recorder.onAudioChunk = nil
            }
            }
            // A keyboard-only session has no provider socket, fallback request or
            // speculative model load. Explicit microphone enable consumes this
            // one session-bound preparation closure exactly once.
            if session.microphoneOff { return }
            let prepare = session.prepareMicrophoneTranscription
            session.prepareMicrophoneTranscription = nil
            await prepare?()

            // Best-effort model preload so the eventual transcribe is fast. Use this
            // recording's frozen model; rereading the global Mode here lets a newer
            // overlapping recording choose which model an older session preloads. The
            // model managers are shared, so never preload B through A's running/queued
            // pipeline. B will load on demand once the serial queue reaches it.
            let modelForPreload = transcriptionConfiguration.model
            Task { @MainActor [weak self, weak session] in
                guard let self, let session,
                      self.activeRecordingSession === session,
                      SharedTranscriptionResourcePolicy.allowsSpeculativePreload(
                          liveSessionCount: self.sessions.count
                      ) else {
                    self?.vippLog.info("pipeline preload SKIPPED because another recording/transcription session owns shared resources")
                    return
                }

                if modelForPreload.provider == .whisper {
                    let model = modelForPreload
                    if let localWhisperModel = self.whisperModelManager.availableModels.first(where: { $0.name == model.name }),
                       self.whisperModelManager.whisperContext == nil {
                        do {
                            try await self.whisperModelManager.loadModel(localWhisperModel)
                        } catch {
                            self.logger.error("❌ Model loading failed: \(error, privacy: .public)")
                        }
                    }
                } else if let fluidAudioModel = modelForPreload as? FluidAudioModel {
                    try? await self.serviceRegistry.fluidAudioTranscriptionService.loadModel(for: fluidAudioModel)
                }
            }

        } catch {
            activeModeTask.cancel()
            // A recorder-start failure may tear down shared capture only while this same
            // start still owns its session. Cancel, an overlapping normal stop and reset
            // replace the token or remove the session and already own teardown; repeating
            // it here could stop a newer session's Recorder, release its media/mute
            // leases, delete audio an enqueued pipeline owns, or claim a failed start.
            guard RecorderPanelLifecyclePolicy.startFailureOwnsCaptureTeardown(
                startTokenIsCurrent: session.startID == startID,
                sessionIsRegistered: self.sessions.contains(where: { $0 === session }),
                sessionStillOwnsMic: self.activeRecordingSession === session
            ) else {
                vippLog.info("startNewSession: start failure arrived after its lifecycle was superseded; shared Recorder, audio, History and HUD left to their owner sessionID=\(session.id.uuidString, privacy: .public)")
                return
            }
            self.logger.error("Recording failed to start: \(error, privacy: .public)")
            recorder.recordingActivity.finishVideoPause(for: startID)
            await self.recorder.stopRecording()
            session.transcriptionSession?.cancel()
            // Keyboard input can now precede the audio handshake. A failed
            // microphone start must not discard prose already authored here.
            // Preserve it locally; never paste or submit from an error path.
            // The recovery view includes a still-editable, uncommitted run.
            if !session.shouldCancel,
               session.liveSelectionReferencesForRecovery.contains(where: \.isTypedText) {
                RecorderTypingTextView.releaseKeyboardBeforeFinish()
                session.endLiveSelectionCapture()
                let draft = LiveSelectionReference.interleaving(
                    session.liveSelectionReferencesForDelivery, with: session.partialTranscript,
                    includeTiming: true
                )
                let record = Transcription(text: draft, duration: 0,
                    realtimeDraftText: draft, preservesOriginalAudioForRecovery: true,
                    transcriptionStatus: .recoverableDraft)
                modelContext.insert(record)
                do {
                    try modelContext.save()
                    discardUnusableRecordingAndJournal(for: session)
                    NotificationCenter.default.post(name: .transcriptionCreated, object: record)
                } catch {
                    persistRecoveryJournal(for: session, realtimeDraftText: draft)
                    logger.error("Could not save typing after startup failure: \(error, privacy: .public)")
                }
            } else if !session.shouldCancel {
                discardUnusableRecordingAndJournal(for: session)
            }
            self.removeSession(session)
            self.activeRecordingDeliveryBarrier.endCapture(owner: session.id)
            self.reportUnresolvedPrimaryAutoSendIfQueueDrained()
            await self.cleanupResourcesIfUnused(
                retiringOwnerIsCurrent: true,
                reason: "recording failed to start"
            )
            // An accepted AUHAL start with no PCM is a local microphone failure, not an API
            // rejection. Tell Ethan that the next start rebuilds capture without changing his
            // shared audio device or asking him to restart the whole application.
            if let hint = Self.blockedCaptureHint(
                permission: AVCaptureDevice.authorizationStatus(for: .audio),
                error: error as? CoreAudioRecorderError
            ) {
                NotificationManager.shared.showBlockedStartHint(hint)
            } else {
                let failureTitle: String
                if let captureError = error as? CoreAudioRecorderError,
                   case .noAudioReceived = captureError {
                    failureTitle = captureError.localizedDescription
                } else {
                    failureTitle = String(localized: "Recording failed to start")
                }
                NotificationManager.shared.showNotification(title: failureTitle, type: .error)
            }
            await self.recorderUIManager?.dismissRecorderPanel()
        }
    }

    // Report a known reason at the existing failure boundary. Never change
    // the selected device or prompt for permission as a side effect of a hint.
    static func blockedCaptureHint(permission: AVAuthorizationStatus, error: CoreAudioRecorderError?) -> String? {
        switch permission {
        case .denied:
            return String(localized: "Allow Agent Flow to use the microphone in System Settings → Privacy & Security → Microphone.")
        case .restricted:
            return String(localized: "Microphone access is restricted on this Mac. Contact your administrator.")
        default:
            guard case .deviceNotAvailable? = error else { return nil }
            return String(localized: "Microphone unavailable. Connect a microphone or select another input in Agent Flow.")
        }
    }

    private func requestRecordPermission(response: @escaping (Bool) -> Void) {
        response(true)
    }

    /// Present one realtime startup decision. RealtimeTranscriptionStartup has already
    /// changed only this session's optional realtime state. A superseded result must not
    /// notify or recompute on behalf of a newer recording.
    private func applyRealtimeStartupOutcome(
        _ outcome: RealtimeTranscriptionStartup.Outcome,
        sessionID: UUID
    ) {
        switch outcome {
        case .connected(let replayedChunks, let replayedBytes):
            vippLog.info("streaming startup audio connected replayedChunks=\(replayedChunks, privacy: .public) replayedBytes=\(replayedBytes, privacy: .public)")
        case .completedFileFallback(let reason):
            recomputeDerivedState()
            switch reason {
            case .startupAudioOverflow(let droppedChunks, let droppedBytes):
                vippLog.warning("streaming startup audio exceeded its bound; using complete WAV fallback droppedChunks=\(droppedChunks, privacy: .public) droppedBytes=\(droppedBytes, privacy: .public)")
                NotificationManager.shared.showNotification(
                    title: String(localized: "Realtime startup took too long; this recording will transcribe after stop"),
                    type: .warning
                )
            case .providerPreparationFailed:
                vippLog.warning("streaming provider preparation failed; capture continues with complete WAV fallback session=\(sessionID.uuidString, privacy: .public)")
                NotificationManager.shared.showNotification(
                    title: String(localized: "Realtime unavailable — recording continues"),
                    type: .warning
                )
            case .startupRouterClosed, .noLiveAudioCallback:
                vippLog.info("streaming startup has no live audio route reason=\(String(describing: reason), privacy: .public); capture continues with complete WAV fallback session=\(sessionID.uuidString, privacy: .public)")
            }
        case .supersededAttemptReleased:
            vippLog.info("streaming startup superseded after its recording stopped or was canceled; newer capture, audio and HUD untouched session=\(sessionID.uuidString, privacy: .public)")
        }
    }

    // MARK: - Serial Transcription Queue

    // Enqueue this session's pipeline onto the serial FIFO queue. The registry rejects
    // duplicate session/transcription/audio ownership before any Task is created. The
    // actual job captures audio, model/request configuration, and streaming session now;
    // runPipeline never reconstructs them from later global or recorder state.
    private func enqueueTranscription(for session: RecordingSession, transcription: Transcription) {
        guard let audioURL = session.audioURL?.standardizedFileURL,
              transcription.audioFileURL == audioURL.absoluteString,
              let transcriptionConfiguration = session.transcriptionConfiguration,
              let identity = transcriptionJobRegistry.register(
                  recordingSessionID: session.id,
                  transcriptionID: transcription.id,
                  audioURL: audioURL
              ) else {
            let reason = "A stopped recording could not be bound to one unique audio/transcription job"
            transcription.text = String(format: String(localized: "Transcription Failed: %@"), reason)
            transcription.transcriptionStatus = TranscriptionStatus.failed.rawValue
            try? modelContext.save()
            NotificationManager.shared.showNotification(
                title: String(localized: "Transcription failed: recording session identity was inconsistent"),
                type: .error
            )
            vippLog.fault("pipeline enqueue REFUSED session=\(session.id.uuidString, privacy: .public) transcriptionID=\(transcription.id.uuidString, privacy: .public) audioFile=\(session.audioURL?.lastPathComponent ?? "nil", privacy: .public) hasConfiguration=\(session.transcriptionConfiguration != nil, privacy: .public)")
            removeSession(session)
            return
        }

        let job = QueuedTranscriptionJob(
            identity: identity,
            recordingSession: session,
            transcription: transcription,
            audioURL: audioURL,
            transcriptionConfiguration: transcriptionConfiguration,
            transcriptionSession: session.transcriptionSession
        )
        // Realtime provider finalization and user-visible delivery have different
        // ordering requirements. AssemblyAI should commit/close this stopped
        // recording's socket immediately so recording B can connect without building
        // up stale sessions; the serial queue still awaits this exact one-shot result
        // and delivers A, then B, using their immutable job identities.
        let hasCapturedContext = session.useCase != .newSession
            || session.liveSelectionReferencesForDelivery.contains { !$0.hasSpeechTiming }
        job.transcriptionSession?.beginFinalization(audioURL: audioURL, hasCapturedContext: hasCapturedContext)
        vippLog.info("pipeline enqueue \(identity.logDescription, privacy: .public) model=\(transcriptionConfiguration.model.displayName, privacy: .public)")

        let isCurrent: @MainActor (TranscriptionJobIdentity) -> Bool = { [weak self, weak session, weak transcription] queuedIdentity in
            guard let self, let session, let transcription else { return false }
            return self.transcriptionJobRegistry.contains(queuedIdentity)
                && session.id == queuedIdentity.recordingSessionID
                && session.pipelineTranscriptionID == queuedIdentity.transcriptionID
                && session.audioURL?.standardizedFileURL == queuedIdentity.audioURL
                && transcription.id == queuedIdentity.transcriptionID
                && transcription.audioFileURL == queuedIdentity.audioURL.absoluteString
                && self.sessions.contains(where: { $0 === session })
        }
        if session.hasCapturedAudio && !session.shouldCancel {
            // The same job keeps its queue position, original recording and destination.
            // No new capture, replay of Stop, second History row or second delivery.
            session.transcriptionAttempts = RecordingTranscriptionAttempts(
                audioURL: audioURL, configuration: transcriptionConfiguration,
                original: job.transcriptionSession,
                isCurrent: { [weak session] in
                    isCurrent(identity) && session?.shouldCancel == false
                        && session?.liveRecordingState == .transcribing
                        && FileManager.default.fileExists(atPath: audioURL.path)
                },
                didChange: { [weak session] in session?.objectWillChange.send() },
                fileRequest: { [serviceRegistry] url, choice in
                    try await serviceRegistry.transcribe(audioURL: url, model: choice.model, context: choice.requestContext)
                }
            )
        }
        let enqueuedAt = ContinuousClock.now
        transcriptionJobQueue.enqueue(
            identity,
            isCurrent: isCurrent,
            onDiscard: { [weak self] discardedIdentity in
                guard let self else { return }
                self.transcriptionJobRegistry.remove(discardedIdentity)
                self.reportUnresolvedPrimaryAutoSendIfQueueDrained()
                self.vippLog.notice("pipeline queue DISCARD before run \(discardedIdentity.logDescription, privacy: .public) taskCancelled=\(Task.isCancelled, privacy: .public)")
            },
            operation: { [weak self] _ in
                guard let self else { return }
                // Elapsed queue residence until this job can run. This includes
                // both MainActor scheduling and the intentional previous-job/reset
                // drain barrier in SerialTranscriptionJobQueue. It cannot alone
                // attribute a wait to UI contention or CPU work. Eager provider
                // finalization can already overlap this interval.
                let queueWaitMs = PipelineStageTimings.milliseconds(from: enqueuedAt, to: ContinuousClock.now)
                let failureNotice = await self.runPipeline(for: job, queueWaitMs: queueWaitMs)
                self.transcriptionJobRegistry.remove(identity)
                self.reportUnresolvedPrimaryAutoSendIfQueueDrained()
                self.vippLog.info("pipeline remove \(identity.logDescription, privacy: .public)")
                if let failureNotice,
                   identity.generation == self.transcriptionJobRegistry.generation,
                   !job.recordingSession.shouldCancel {
                    self.showTranscriptionFailure(failureNotice)
                }
            }
        )
    }

    private func showTranscriptionFailure(_ notice: TranscriptionFailureNotice) {
        NotificationManager.shared.showNotification(
            title: notice.title,
            type: .error,
            duration: 12,
            actionButton: notice.retry.map { retry in
                (label: String(localized: "Try again"), action: { [weak self] in
                    guard let self else { return }
                    Task { @MainActor in await self.retryFailedTranscription(retry) }
                })
            },
            preservesErrorCopyAction: true,
            copyText: notice.copyText
        )
    }

    private func retryOriginalStillExists(_ retry: FailedTranscriptionRetry) throws -> Bool {
        guard retry.generation == transcriptionJobRegistry.generation,
              !isResettingRecordingSession else { return false }
        let originalID = retry.originalTranscriptionID
        let originals = try modelContext.fetch(FetchDescriptor<Transcription>(
            predicate: #Predicate { $0.id == originalID }
        ))
        return originals.contains {
            $0.transcriptionStatus == TranscriptionStatus.failed.rawValue
                && $0.audioFileURL == retry.originalAudioURL.absoluteString
        } && FileManager.default.fileExists(atPath: retry.originalAudioURL.path)
    }

    private func retryFailedTranscription(_ retry: FailedTranscriptionRetry) async {
        // Claim before the first suspension: double-clicks and stale panel callbacks
        // can never enqueue the same retry twice. The original row/WAV stay intact.
        guard !retry.wasClaimed else { return }
        // Ethan wants Retry to use the model selected NOW, so switching away
        // from a failing provider must take effect here too (2026-12-11).
        // Resolve before the first await, then keep that value through copying
        // and queueing. Original audio/context and each Next target's own Mode
        // remain in the separate retry snapshot; never retarget or reread later.
        guard let configuration = ModeRuntimeResolver.transcriptionConfiguration(
            transcriptionModelManager: transcriptionModelManager
        ) else {
            NotificationManager.shared.showNotification(
                title: String(localized: "No transcription model selected"), type: .error
            )
            return
        }
        guard retry.claim(currentGeneration: transcriptionJobRegistry.generation) else {
            NotificationManager.shared.showNotification(
                title: String(localized: "This retry is no longer available."), type: .error
            )
            return
        }
        let retryAudioURL = recordingsDirectory.appendingPathComponent("retry_\(UUID().uuidString).wav")
        var retryTranscription: Transcription?
        do {
            guard try retryOriginalStillExists(retry) else {
                NotificationManager.shared.showNotification(
                    title: String(localized: "This retry is no longer available."), type: .error
                )
                return
            }
            let sourceURL = retry.originalAudioURL
            // File copying can be substantial. Keep it off the hotkey/UI actor;
            // unique copy ownership also prevents retry retention cleanup deleting
            // the original failed recording's recovery WAV.
            try await Task.detached(priority: .userInitiated) {
                try FileManager.default.copyItem(at: sourceURL, to: retryAudioURL)
            }.value
            if let resourceCleanupTask { await resourceCleanupTask.value }
            guard !Task.isCancelled, try retryOriginalStillExists(retry) else {
                try? FileManager.default.removeItem(at: retryAudioURL)
                NotificationManager.shared.showNotification(
                    title: String(localized: "This retry is no longer available."), type: .error
                )
                return
            }
            let session = retry.makeSession(audioURL: retryAudioURL, using: configuration)
            let transcription = makeRecordingTranscription(
                for: retryAudioURL,
                text: "",
                duration: retry.duration,
                transcriptionConfiguration: configuration,
                recordingInputDevice: retry.inputDevice,
                realtimeDraftText: retry.realtimeDraft,
                // Only the failed original is permanently pinned. This independent
                // retry copy follows normal retention after success; failure/cancel
                // will pin it through the existing pipeline recovery policy.
                preservesOriginalAudioForRecovery: false,
                transcriptionStatus: .pending
            )
            retryTranscription = transcription
            modelContext.insert(transcription)
            try modelContext.save()
            session.pipelineTranscriptionID = transcription.id
            sessions.append(session)
            recomputeDerivedState()
            recorderUIManager?.showTranscriptionRetryPanel()
            vippLog.info("pipeline retry originalTranscriptionID=\(retry.originalTranscriptionID.uuidString, privacy: .public) transcriptionID=\(transcription.id.uuidString, privacy: .public) audioFile=\(retryAudioURL.lastPathComponent, privacy: .public) generation=\(retry.generation, privacy: .public) destination=\(String(describing: retry.pasteTarget.destination), privacy: .public) microphone=false")
            // Use the same serial queue, immutable identity checks, current-generation
            // delivery lease and Primary/Next gates as an ordinary stopped recording.
            enqueueTranscription(for: session, transcription: transcription)
        } catch {
            // Only this never-enqueued retry copy/row may be discarded. Never roll
            // back the shared ModelContext or touch the original recovery record.
            if let retryTranscription { modelContext.delete(retryTranscription) }
            try? FileManager.default.removeItem(at: retryAudioURL)
            NotificationManager.shared.showNotification(
                title: String(format: String(localized: "Couldn't start transcription again: %@"), error.localizedDescription),
                type: .error
            )
        }
    }

    /// Resolve whether this normal Primary paste owns the cohort's one auto-send.
    ///
    /// The serial queue already guarantees paste order. This policy inspects every
    /// retained successor identity at the delivery lease—not merely the queue's tail—
    /// and suppresses Return only when the immediately following jobs are still live,
    /// ordinary Primary paste deliveries. Any exact Next route or other side-effect
    /// policy breaks the cohort. A successor that fails after this boundary may leave
    /// the earlier text pasted but unsent; deliberately never compensate with a late
    /// Return because Primary owns no exact input to verify by then.
    private func queuedPrimaryAutoSendResolution(
        for job: QueuedTranscriptionJob,
        originalKey: AutoSendKey,
        outputMode: ModeOutputMode,
        destination: RecordingPasteDestination
    ) -> PrimaryQueuedAutoSendResolution {
        let currentWasCanceled = job.recordingSession.shouldCancel
            || canceledPipelineTranscriptionIDs.contains(
                job.identity.transcriptionID
            )
        if destination == .primaryCurrentInput,
           outputMode == .paste,
           currentWasCanceled {
            // Cancellation can arrive during the 100 ms paste-settle interval after
            // the pipeline's earlier cancel gates. The paste already posted, but the
            // irreversible Return still has a safe last boundary and must be skipped.
            return .canceledCurrent(originalKey)
        }

        let currentIsEligible = destination == .primaryCurrentInput
            && outputMode == .paste
            && job.recordingSession.completionDisposition == .normalDelivery
            && !job.recordingSession.skipPostProcessing
            && !job.recordingSession.useCase.isAssistantFollowUp
            && !currentWasCanceled

        let newerCandidates = transcriptionJobRegistry
            .newerIdentities(after: job.identity)
            .map { identity in
                PrimaryQueuedAutoSendCandidate(
                    enqueueSequence: identity.enqueueSequence,
                    isEligiblePrimaryPaste: isEligiblePrimaryQueueSuccessor(
                        identity
                    )
                )
            }

        let resolution = PrimaryQueuedAutoSendPolicy.resolve(
            originalKey: originalKey,
            currentIsEligiblePrimaryPaste: currentIsEligible,
            newerCandidates: newerCandidates,
            // Any newer capture owner is continuation intent before Return-down. In
            // the narrow opposite-lease race this is still only a start reservation;
            // after startup it is the actual recording session. Both mean Ethan has
            // begun adding to the current Primary cohort, so the older Return waits.
            newerRecordingStartPending: activeRecordingDeliveryBarrier
                .isDeliveryBlocked
        )
        if currentIsEligible {
            // The resolver is called only after this Primary Command-V succeeded.
            // Tracking therefore never warns for a paste that fell back to clipboard.
            primaryQueuedAutoSendTracker.observeSuccessfulPrimaryPaste(
                sequence: job.identity.enqueueSequence,
                resolution: resolution
            )
        }
        return resolution
    }

    private func isEligiblePrimaryQueueSuccessor(
        _ identity: TranscriptionJobIdentity
    ) -> Bool {
        guard transcriptionJobRegistry.contains(identity),
              let session = sessions.first(where: {
                  $0.id == identity.recordingSessionID
              }),
              session.pipelineTranscriptionID == identity.transcriptionID,
              session.audioURL?.standardizedFileURL == identity.audioURL,
              session.phase == .transcribing || session.phase == .delivering,
              session.pasteTarget.destination == .primaryCurrentInput,
              session.completionDisposition == .normalDelivery,
              !session.skipPostProcessing,
              !session.useCase.isAssistantFollowUp,
              !session.shouldCancel,
              !canceledPipelineTranscriptionIDs.contains(
                  identity.transcriptionID
              ) else {
            return false
        }

        // A custom command/response is an independent action, not another paste that
        // the cohort's final Return could submit. Primary still resolves its Mode live;
        // this snapshot is used only to decide whether the queued job currently joins
        // the consecutive paste cohort, never to freeze or replace its later Mode.
        return ModeRuntimeResolver.pasteTargetOutputConfiguration(
            mode: session.postProcessingMode
        ).outputMode == .paste
    }

    private func reportUnresolvedPrimaryAutoSendIfQueueDrained() {
        let unresolved = primaryQueuedAutoSendTracker
            .takeUnresolvedIfQueueDrained(
                hasOutstandingSuccessor: !transcriptionJobRegistry.isEmpty
                    || activeRecordingDeliveryBarrier.isDeliveryBlocked
            )
        guard !unresolved.isEmpty else { return }

        let sequences = unresolved.map { String($0) }.joined(separator: ",")
        vippLog.notice("paste: queued Primary auto-send remained unsent after queue drained suppressedSequences=\(sequences, privacy: .public) compensatingReturn=false")
        NotificationManager.shared.showNotification(
            title: String(localized: "Queued transcription was pasted but left unsent because the final queued recording didn’t complete a normal Primary paste"),
            type: .warning,
            duration: 8.0,
            playSound: false
        )
    }

    // MARK: - Pipeline Dispatch

    // Run the full transcribe→enhance→deliver pipeline for ONE immutable job. Only
    // destination/Mode retarget state remains intentionally late-bound on the owning
    // RecordingSession. Audio/config/transcription identity can never be read from B.
    private func runPipeline(for job: QueuedTranscriptionJob, queueWaitMs: Double) async -> TranscriptionFailureNotice? {
        let session = job.recordingSession
        let transcription = job.transcription
        let transcriptionID = job.identity.transcriptionID
        session.phase = .delivering // pipeline is running; mark past pure-transcribing
        session.liveRecordingState = .transcribing
        var failureTitle: String?
        var failureCopyText: String?

        let jobIsCurrent: @MainActor () -> Bool = { [weak self, weak session, weak transcription] in
            guard let self, let session, let transcription else { return false }
            return !Task.isCancelled
                && self.transcriptionJobRegistry.contains(job.identity)
                && session.pipelineTranscriptionID == job.identity.transcriptionID
                && session.audioURL?.standardizedFileURL == job.audioURL
                && transcription.id == job.identity.transcriptionID
                && transcription.audioFileURL == job.audioURL.absoluteString
                && self.sessions.contains(where: { $0 === session })
        }
        let jobShouldCancel: @MainActor () -> Bool = { [weak self, weak session] in
            guard let self else { return false }
            return self.canceledPipelineTranscriptionIDs.contains(transcriptionID)
                || (session?.shouldCancel ?? false)
        }

        vippLog.info("pipeline run START queueWaitMs=\(queueWaitMs, format: .fixed(precision: 1), privacy: .public) \(job.identity.logDescription, privacy: .public)")

        await pipeline.run(
            transcription: transcription,
            audioURL: job.audioURL,
            transcriptionConfiguration: job.transcriptionConfiguration,
            jobIdentity: job.identity,
            formattingConfiguration: { [weak session] in
                ModeRuntimeResolver.pasteTargetTranscriptionFormattingConfiguration(
                    mode: session?.postProcessingMode
                )
            },
            session: job.transcriptionSession,
            attempts: session.transcriptionAttempts,
            hasCapturedAudio: session.hasCapturedAudio,
            triggerWordModeSelection: { [weak self, weak session] text in
                guard let selection = self?.selectTriggerWordModeIfNeeded(for: text) else {
                    return nil
                }
                session?.applyTriggerWordModeOverride(selection.mode)
                return selection.processedText
            },
            enhancementConfiguration: { [weak self, weak session] in
                guard let self else { return nil }
                // ── VIPP (skip-mode-processing feature) — BYPASS POINT #1: AI enhancement ──
                // If THIS session is flagged one-shot raw, return nil so the pipeline's
                // enhancement branch (which is gated on a non-nil config) is skipped
                // entirely — no LLM round-trip, no rewrite. The raw transcript flows
                // straight to delivery. The flag is read HERE, at pipeline-run time (after
                // STOP), so toggling the button any time before this is honored.
                if session?.skipPostProcessing == true {
                    self.vippLog.info("pipeline: skipPostProcessing ON → AI enhancement BYPASSED (raw transcript)")
                    return nil
                }
                guard let enhancementService = self.enhancementService,
                      let aiService = enhancementService.getAIService() else {
                    return nil
                }
                return ModeRuntimeResolver.pasteTargetEnhancementConfiguration(
                    mode: session?.postProcessingMode,
                    enhancementService: enhancementService,
                    aiService: aiService
                )
            },
            liveSelectionReferences: { [weak session] in
                session?.liveSelectionReferencesForDelivery ?? []
            },
            pasteTarget: { [weak session] in
                guard let session else {
                    preconditionFailure("The recording session must exist until its delivery target is resolved")
                }
                return await session.resolvePasteTargetForDelivery()
            },
            codexRoute: { [weak session] in await session?.resolvedCodexRoute() },
            explicitCodexSend: session.codexSendCapture?.send,
            outputConfiguration: { [weak session] in
                let resolved = ModeRuntimeResolver.pasteTargetOutputConfiguration(
                    mode: session?.postProcessingMode
                )
                // ── VIPP (skip-mode-processing feature) — BYPASS POINT #2: mode script ──
                // If THIS session is flagged one-shot raw, rewrite the output config to a
                // plain `.paste` with the customCommand stripped. That forces
                // TranscriptionDelivery down its raw-paste branch instead of
                // deliverCustomCommand (the Mode's script) or deliverResponse (`.respond`).
                // We keep the same `mode` (for metadata/name) but drop BOTH the post-processing
                // action AND the auto-send: autoSendKey is forced to `.none` so the mode's
                // Enter-after-paste does NOT fire under skip. Result: the raw verbatim transcript
                // is pasted with NO mode custom-command/script AND NO auto-send Enter.
                if session?.skipPostProcessing == true {
                    return OutputRuntimeConfiguration(
                        mode: resolved.mode,
                        outputMode: .paste,
                        autoSendKey: .none,
                        customCommand: nil
                    )
                }
                return resolved
            },
            // ── VIPP (skip-mode-processing feature) — AUTHORITATIVE bypass flag ──
            // Resolve the owning session's one-shot flag at pipeline-run time and hand it to
            // the pipeline as a plain Bool. This is the LOAD-BEARING signal: the pipeline uses
            // it to force a raw `.paste` for delivery AND to skip enhancement, independent of
            // the closures above. Root-cause note for the "script still ran" bug: relying on
            // the outputConfiguration closure's rewrite alone was fragile; this explicit flag
            // makes the bypass deterministic from resolve → pipeline → delivery. Read here
            // (weak session) at run time so a button toggle any time before STOP is honored.
            skipPostProcessing: { [weak session] in
                session?.skipPostProcessing == true
            },
            onPersonalNoteDetected: { [weak session] in
                // The spoken note joins the existing per-session raw/skip policy.
                // Queue-tail eligibility must see it too: a personal note is not
                // an ordinary Primary successor that may eventually press Return.
                // Never mutate the global Mode or the next recording's defaults.
                session?.skipPostProcessing = true
            },
            completionPolicy: { [weak session] in
                await session?.freezeCompletionPolicy() ?? .normal
            },
            pendingTypingClipboardOnly: { [weak session] in
                session?.typingClipboardOnlySelected == true
            },
            commitTypingCompletion: { [weak session] in
                await session?.commitTypingCompletion() == true
            },
            recoverablePartialTranscript: { [weak session] in
                session?.recoverablePartialTranscript ?? ""
            },
            // Per-session UI state: drive this session's card spinner (.enhancing etc.).
            onStateChange: { [weak self, weak session] state in
                guard let session else { return }
                session.liveRecordingState = state
                // Keep the engine's derived state fresh ONLY if this session is the active
                // recording one (it never is during the pipeline, but be defensive).
                self?.recomputeDerivedState()
            },
            // Per-session cancel: poisoned id OR this session's own cancel flag.
            shouldCancel: jobShouldCancel,
            isDeliveryAuthorized: jobIsCurrent,
            acquireDeliveryLease: { [weak self] policy in
                guard let self else { return false }
                let wasBlocked = self.activeRecordingDeliveryBarrier.isDeliveryBlocked
                    && policy == .exclusive
                if wasBlocked {
                    self.vippLog.info("pipeline: delivery DEFERRED while newer recording is active \(job.identity.logDescription, privacy: .public)")
                }
                let acquired = await self.activeRecordingDeliveryBarrier.acquireDelivery(
                    owner: job.identity.transcriptionID,
                    policy: policy
                ) {
                    jobIsCurrent() && !jobShouldCancel()
                }
                if wasBlocked || !acquired
                    || (policy == .primaryPasteDuringCapture
                        && self.activeRecordingDeliveryBarrier.isDeliveryBlocked) {
                    self.vippLog.info("pipeline: delivery lease resolved policy=\(String(describing: policy), privacy: .public) activeRecording=\(self.activeRecordingDeliveryBarrier.isDeliveryBlocked, privacy: .public) acquired=\(acquired, privacy: .public) authorized=\(jobIsCurrent(), privacy: .public) canceled=\(jobShouldCancel(), privacy: .public) \(job.identity.logDescription, privacy: .public)")
                }
                return acquired
            },
            releaseDeliveryLease: { [weak self] in
                self?.activeRecordingDeliveryBarrier.releaseDelivery(
                    owner: job.identity.transcriptionID
                )
            },
            resolveQueuedPrimaryAutoSend: { [weak self] key, outputMode, destination in
                guard let self else { return .unchanged(key) }
                return self.queuedPrimaryAutoSendResolution(
                    for: job,
                    originalKey: key,
                    outputMode: outputMode,
                    destination: destination
                )
            },
            onQueuedPrimaryAutoSendIssued: { [weak self] in
                self?.primaryQueuedAutoSendTracker.observePrimaryAutoSendIssued(
                    sequence: job.identity.enqueueSequence
                )
            },
            onCancel: { [weak self, streamingSession = job.transcriptionSession] in
                guard let self else { return }
                self.cancelPipelineSession(transcriptionID: transcriptionID, session: streamingSession)
            },
            onDismiss: { [weak self, weak session] in
                guard let self, let session else { return }
                // Only the pipeline owning the TOP/most-recent card should be allowed to
                // dismiss the whole panel; but in practice each pipeline's onDismiss fires
                // at its own completion. We dismiss the panel only when removing the LAST
                // session leaves the collection empty (handled in removeSession + the
                // RecorderUIManager visibility logic). Here we just no-op the per-pipeline
                // dismiss; final hide is decided after removal below.
                _ = session
            },
            assistant: TranscriptionPipeline.AssistantHooks(
                isFollowUp: session.useCase.isAssistantFollowUp,
                sendFollowUp: { [weak self] text, transcription in
                    guard let self else { return }
                    await self.sendAssistantFollowUp(text, transcription: transcription)
                },
                startResponse: { [weak self] transcript, configuration in
                    guard let self else { return }
                    self.assistantSession.beginInitialResponse(
                        transcript: transcript,
                        provider: configuration.provider,
                        modelName: configuration.modelName ?? configuration.provider?.defaultModel,
                        modeName: configuration.mode?.name,
                        modeEmoji: configuration.mode?.icon.value,
                        promptName: configuration.prompt?.title
                    )
                },
                showResponse: { [weak self] response, systemPrompt in
                    guard let self else { return }
                    await self.completeAssistantResponse(response, systemPrompt: systemPrompt)
                },
                failResponse: { [weak self] message in
                    guard let self else { return }
                    self.assistantSession.fail(message)
                }
            ),
            onTranscriptionFailure: { failureTitle = $0 },
            onFailureCopyText: { failureCopyText = $0 }
        )

        vippLog.info("pipeline run END \(job.identity.logDescription, privacy: .public) status=\(transcription.transcriptionStatus ?? "nil", privacy: .public) finalChars=\(transcription.text.count, privacy: .public) finalDigest=\(TranscriptionLineageDigest.make(transcription.enhancedText ?? transcription.text), privacy: .public)")

        // Pipeline finished (delivered, failed, or canceled). Capture the result, release
        // shared model resources, drop the poison key, and remove the session from the stack.
        let shouldPresentFailure = jobIsCurrent() && !jobShouldCancel()
            && transcription.transcriptionStatus == TranscriptionStatus.failed.rawValue
            && session.completionDisposition == .normalDelivery
        let failureNotice = (shouldPresentFailure ? failureTitle : nil).map {
            TranscriptionFailureNotice(
                title: $0,
                copyText: failureCopyText,
                retry: FailedTranscriptionRetry(generation: job.identity.generation, session: session, transcription: transcription)
            )
        }
        session.transcript = transcription.text
        canceledPipelineTranscriptionIDs.remove(transcriptionID)
        session.transcriptionSession = nil

        // Release shared model resources only when this lineage still owns retirement
        // and no recording or queued pipeline remains. A newer session may already be
        // recording while this older pipeline finishes; cleaning here used to unload or
        // cancel the resources that newer session had just prepared.
        let retiringOwnerIsCurrent = !Task.isCancelled
            && transcriptionJobRegistry.contains(job.identity)
        removeSession(session)
        await cleanupResourcesIfUnused(
            retiringOwnerIsCurrent: retiringOwnerIsCurrent,
            reason: "pipeline finished"
        )

        // If the panel is now empty (no sessions + no assistant response), let the UI manager
        // hide it. We trigger a generic dismiss; RecorderUIManager only actually hides when
        // there is nothing left to show.
        if sessions.isEmpty {
            await recorderUIManager?.dismissRecorderPanel()
        }
        return failureNotice
    }

    private func selectTriggerWordModeIfNeeded(
        for text: String
    ) -> (mode: ModeConfig, processedText: String)? {
        guard let (triggeredMode, processedText) = ModeManager.shared.getConfigurationForTriggerWord(text) else {
            return nil
        }

        ModeManager.shared.setActiveConfiguration(triggeredMode)
        return (triggeredMode, processedText)
    }

    // MARK: - Cancellation

    // Public cancel from the RecorderUIManager / shortcuts. Targets:
    //   • the ACTIVE recording session if one is recording, else
    //   • the most-recent in-flight transcribing/delivering session (top card).
    // This preserves the old "cancel button aborts what's live" UX in the multi-session world.
    func cancelRecording() async {
        if let active = activeRecordingSession {
            await cancelSession(active)
        } else if let top = topInFlightSession {
            await cancelSession(top)
        } else {
            // Nothing to cancel — just recompute derived state.
            recomputeDerivedState()
        }
    }

    // Per-card cancel entry point wired to the per-session "X" (engine.cancelSession(id:)).
    func cancelSession(id: UUID) async {
        guard let session = sessions.first(where: { $0.id == id }), !session.shouldCancel else { return }
        await cancelSession(session)
    }

    // Cancel a SPECIFIC session. Behaviour depends on its phase:
    //   • .recording / .starting → stop the mic, save a "canceled" record, remove the card.
    //   • .transcribing / .delivering → poison its pipeline id so normal delivery is
    //     forbidden. The pipeline retains any finished result or saved realtime HUD partial
    //     in history + clipboard, but never pastes or auto-sends it. An empty cancellation
    //     remains a distinct ordinary canceled record. The card is removed when the pipeline
    //     unwinds; here we just flag + mark it cancelling.
    func cancelSession(_ session: RecordingSession) async {
        if primaryStartHandoff?.sessionID == session.id { primaryStartHandoff = nil }
        if session.phase == .recording {
            // A re-press while Start is still opening the mic is an accepted
            // Cancel. Revoke its pending Voice changes before capture cleanup.
            if activeRecordingSession === session { recorder.requestVoiceRestoration() }
            recorder.recordingActivity.finishVideoPause(for: session.startID)
        }
        // VIPPDebug: poison point. For a recording session this is a clean discard; for an
        // in-flight one it inserts into canceledPipelineTranscriptionIDs which the pipeline's
        // shouldCancel() gate reads to prevent delivery and retain any recoverable result.
        vippLog.info("cancelSession: \(session.id.uuidString, privacy: .public) phase=\(String(describing: session.phase), privacy: .public) liveState=\(String(describing: session.liveRecordingState), privacy: .public)")

        session.shouldCancel = true
        session.pendingStopDelay?.cancel()
        session.endPendingPrimaryCompletionGesture()
        // A replacement uses the file request, not the retired live session.
        // Keep the original provider's cancel-and-retain policy otherwise.
        if let attempts = session.transcriptionAttempts, attempts.revision > 0 {
            attempts.cancel()
        } else {
            session.transcriptionSession?.cancel()
        }
        // A pipeline waiting behind another active recording must wake immediately
        // to observe this session-local cancellation instead of lingering until the
        // unrelated capture ends.
        activeRecordingDeliveryBarrier.notifyStateChange()

        switch session.phase {
        case .recording:
            // Mic owner. Leaving the active UI is not permanent deletion. Snapshot
            // any realtime HUD words, finalize the WAV, and persist both in History;
            // the user can replay/retranscribe there and only History's explicit
            // delete action removes the file.
            session.startID = UUID() // invalidate start handshake
            RecorderTypingTextView.releaseKeyboardBeforeFinish()
            session.endLiveSelectionCapture()
            session.recoverablePartialTranscript = LiveSelectionReference.interleaving(
                session.liveSelectionReferencesForDelivery, with: session.partialTranscript,
                includeTiming: true
            )
            session.partialTranscript = ""
            session.clearContext()
            await session.waitForMicrophoneTransition()
            await recorder.stopRecording()
            await finishCanceledRecording(session)
            removeSession(session)
            activeRecordingDeliveryBarrier.endCapture(owner: session.id)
            reportUnresolvedPrimaryAutoSendIfQueueDrained()
            await cleanupResourcesIfUnused(
                retiringOwnerIsCurrent: true,
                reason: "active recording was canceled"
            )

        case .transcribing, .delivering:
            // In-flight job. Poison its pipeline id; the running pipeline will pick this up
            // at its next shouldCancel() gate. The card stays until the pipeline unwinds and
            // removeSession() fires in runPipeline's tail (or here if there's no live pipeline).
            if let pipelineID = session.pipelineTranscriptionID {
                vippLog.info("cancelSession: POISONING pipeline id \(pipelineID.uuidString, privacy: .public)")
                canceledPipelineTranscriptionIDs.insert(pipelineID)
            } else {
                // No pipeline started yet (queued but not running) → just drop the card.
                removeSession(session)
            }
            session.liveRecordingState = .idle
            recomputeDerivedState()

        case .done:
            removeSession(session)
        }
    }

    // Full reset (launch / hard reset): cancel everything, clear the queue, drop all sessions.
    func resetRecordingSession() async {
        guard !isResettingRecordingSession else {
            vippLog.notice("resetRecordingSession: duplicate reset ignored while the first reset is draining")
            return
        }
        clearNoPasteOutlineFeedback(suppressBefore: Date())
        primaryStartHandoff = nil
        isResettingRecordingSession = true
        defer { isResettingRecordingSession = false }

        // A reset is a hard lineage boundary. Invalidate membership first, then cancel
        // every retained queue task (running and waiting). Waiting Task<Void, Never>
        // jobs still recheck generation after their previous tail returns, and a running
        // pipeline must pass isDeliveryAuthorized before it can paste completed text.
        preparedRecordingStart = nil
        startupPresentation = RecorderStartupPresentation()
        if let pendingStart = recordingStartReservation.pendingID {
            recorder.recordingActivity.finishVideoPause(for: pendingStart)
        }
        if let activeRecordingSession {
            recorder.recordingActivity.finishVideoPause(for: activeRecordingSession.startID)
        }
        voiceStop = RecordingStopControl()
        recordingStartReservation.invalidate()
        activeRecordingDeliveryBarrier.reset()
        primaryQueuedAutoSendTracker.reset()
        transcriptionJobRegistry.invalidateAll()
        transcriptionJobQueue.cancelAll()

        for session in sessions {
            session.shouldCancel = true
            session.pendingStopDelay?.cancel()
            if let attempts = session.transcriptionAttempts { attempts.cancel() }
            else { session.transcriptionSession?.cancel() }
            session.endLiveSelectionCapture()
            session.clearContext()
            await session.waitForMicrophoneTransition()
        }
        sessions.removeAll()
        canceledPipelineTranscriptionIDs.removeAll()
        partialTranscript = ""
        assistantSession.reset()
        recordingState = .idle
        await recorder.stopRecording()
        // Cancellation is cooperative. Do not tear down shared managers while an old
        // provider/model call is still unwinding; the queue's reset barrier also keeps
        // any future generation behind this same boundary.
        await transcriptionJobQueue.waitUntilIdle()
        await cleanupResources()
    }

    // Persist a no-delivery recording exit. The red X leaves the active UI but does not
    // delete captured work: original audio and any realtime HUD draft remain in History.
    // Permanent deletion is the separate, confirmed History action.
    private func finishCanceledRecording(_ session: RecordingSession) async {
        guard let audioURL = session.audioURL,
              FileManager.default.fileExists(atPath: audioURL.path)
        else { return }

        let duration = await AudioFileMetadata.duration(for: audioURL)
        let draft = session.recoverablePartialTranscript
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let transcription = makeRecordingTranscription(
            for: audioURL,
            text: draft.isEmpty ? Transcription.canceledTranscriptionText : draft,
            duration: duration,
            transcriptionConfiguration: session.transcriptionConfiguration,
            recordingInputDevice: session.recordingInputDevice,
            realtimeDraftText: draft,
            preservesOriginalAudioForRecovery: true,
            transcriptionStatus: draft.isEmpty ? .canceled : .canceledWithResult
        )

        modelContext.insert(transcription)

        do {
            try modelContext.save()
            clearRecoveryJournal(for: session)
            NotificationCenter.default.post(name: .transcriptionCreated, object: transcription)
        } catch {
            logger.error("Failed to save canceled recording: \(error, privacy: .public)")
        }
    }

    private func makeRecordingTranscription(
        for audioURL: URL,
        text: String,
        duration: TimeInterval,
        transcriptionConfiguration: TranscriptionRuntimeConfiguration? = nil,
        recordingInputDevice: RecordingInputDeviceSnapshot? = nil,
        realtimeDraftText: String? = nil,
        preservesOriginalAudioForRecovery: Bool = false,
        transcriptionStatus: TranscriptionStatus
    ) -> Transcription {
        let modeMetadata: (id: UUID?, name: String?, emoji: String?)
        if let mode = transcriptionConfiguration?.mode, mode.isEnabled {
            modeMetadata = (mode.id, mode.name, mode.icon.value)
        } else if transcriptionConfiguration != nil {
            // A frozen configuration with no enabled Mode is a real no-scope decision.
            // Never fall through to a later globally current Mode merely for History.
            modeMetadata = (nil, nil, nil)
        } else {
            let current = currentModeMetadata()
            let mode = ModeManager.shared.currentEffectiveConfiguration
            modeMetadata = (
                mode?.isEnabled == true ? mode?.id : nil,
                current.name,
                current.emoji
            )
        }

        return Transcription(
            text: text,
            duration: duration,
            audioFileURL: audioURL.absoluteString,
            recordingInputDevice: recordingInputDevice,
            transcriptionModelName: transcriptionConfiguration?.model.displayName
                ?? ModeRuntimeResolver.transcriptionConfiguration(
                    transcriptionModelManager: transcriptionModelManager
                )?.model.displayName,
            modeName: modeMetadata.name,
            modeID: modeMetadata.id,
            modeEmoji: modeMetadata.emoji,
            realtimeDraftText: realtimeDraftText,
            preservesOriginalAudioForRecovery: preservesOriginalAudioForRecovery,
            transcriptionStatus: transcriptionStatus
        )
    }

    private func currentModeMetadata() -> (name: String?, emoji: String?) {
        guard let mode = ModeManager.shared.currentEffectiveConfiguration,
              mode.isEnabled else {
            return (nil, nil)
        }

        return (mode.name, mode.icon.value)
    }

    // MARK: - Resource Cleanup

    private func cancelPipelineSession(transcriptionID: UUID, session: TranscriptionSession?) {
        session?.cancel()
    }

    private func cleanupResourcesIfUnused(
        retiringOwnerIsCurrent: Bool,
        reason: String
    ) async {
        let liveSessionCount = sessions.count
        guard SharedTranscriptionResourcePolicy.allowsCleanup(
            liveSessionCount: liveSessionCount,
            retiringOwnerIsCurrent: retiringOwnerIsCurrent
        ) else {
            vippLog.info("cleanupResources: DEFERRED reason=\(reason, privacy: .public) liveSessions=\(liveSessionCount, privacy: .public) retiringOwnerIsCurrent=\(retiringOwnerIsCurrent, privacy: .public)")
            return
        }
        await cleanupResources()
    }

    func cleanupResources() async {
        if let resourceCleanupTask {
            await resourceCleanupTask.value
            return
        }

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            self.logger.notice("cleanupResources: releasing model resources")
            await self.whisperModelManager.cleanupResources()
            await self.serviceRegistry.cleanup()
            self.logger.notice("cleanupResources: completed")
        }
        resourceCleanupTask = task
        await task.value
        resourceCleanupTask = nil
    }

    // MARK: - Notification Handling

    func setupNotifications() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePromptChange),
            name: .promptDidChange,
            object: nil
        )
    }

    @objc func handlePromptChange() {
        Task {
            let currentPrompt = UserDefaults.standard.string(forKey: "TranscriptionPrompt")
                ?? whisperModelManager.whisperPrompt.transcriptionPrompt
            if let context = whisperModelManager.whisperContext {
                await context.setPrompt(currentPrompt)
            }
        }
    }
}

enum AudioFileMetadata {
    static func duration(for url: URL) async -> TimeInterval {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration) else { return 0 }
        let seconds = CMTimeGetSeconds(duration)
        return seconds.isFinite ? seconds : 0
    }
}
