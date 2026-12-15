// Post-recording pipeline for one immutable job: provider result → completion
// policy freeze → local formatting → durable archive → exactly one delivery.
import Foundation
import AppKit
import SwiftData
import os

/// A spoken personal-note prefix selects the existing raw/skip policy, never a
/// destination. Only the start of provider speech is eligible: quoted selections,
/// typed context and a later mention must not suppress another message's Send.
enum NoteToSelfPrefix {
    static func matches(_ speech: String) -> Bool {
        let words = speech.prefix(96)
            .folding(options: [.caseInsensitive, .diacriticInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .prefix(3).map(String.init)
        guard let first = words.first else { return false }
        if ["notetoself", "note2self"].contains(first) { return true }
        guard words.count == 3 else { return false }
        // Bounded common recognizer/typing variants, not unrestricted fuzzy
        // matching: “note to seller/send” and embedded mentions remain ordinary.
        return ["note", "notes", "not", "noat"].contains(first)
            && ["to", "too", "two", "2"].contains(words[1])
            && ["self", "myself", "sell", "cell", "shelf", "sel", "slef", "sefl"].contains(words[2])
    }
}

/// Chooses whether an explicit in-flight cancellation has useful text to retain.
/// Candidates are ordered from strongest (a finished provider/enhancement result)
/// to weakest (the last realtime HUD partial). Keeping this reducer pure makes the
/// empty-versus-recoverable contract testable without a provider or paste target.
enum TranscriptionCancellationRecovery: Equatable {
    case noResult
    case recover(String)

    var text: String? {
        if case .recover(let text) = self { return text }
        return nil
    }

    static func resolve(_ candidates: [String?]) -> Self {
        for candidate in candidates {
            let trimmed = candidate?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !trimmed.isEmpty {
                return .recover(trimmed)
            }
        }
        return .noResult
    }
}

/// Separates an intentional no-delivery exit from an unexpected provider failure. A
/// normal failure retains the original audio and the strongest HUD draft, while Cancel
/// and Won't paste rely on their recorder HUD state without a second error notice.
enum TranscriptionFailureRecoveryDisposition: Equatable {
    case silentNoDeliveryFailure
    case retainAudioOnly
    case retainAudioAndText(String)

    static func resolve(
        shouldSuppressFailureNotification: Bool,
        textCandidates: [String?]
    ) -> Self {
        guard !shouldSuppressFailureNotification else {
            return .silentNoDeliveryFailure
        }
        switch TranscriptionCancellationRecovery.resolve(textCandidates) {
        case .noResult:
            return .retainAudioOnly
        case .recover(let text):
            return .retainAudioAndText(text)
        }
    }
}

/// Handles the full post-recording pipeline:
/// transcribe → filter → format → word-replace → AI enhance → deliver → save
@MainActor
class TranscriptionPipeline {
    struct AssistantHooks {
        let isFollowUp: Bool
        let sendFollowUp: (String, Transcription) async -> Void
        let startResponse: (String, EnhancementRuntimeConfiguration) async -> Void
        let showResponse: (String, String?) async -> Void
        let failResponse: (String) async -> Void

        static let inactive = AssistantHooks(
            isFollowUp: false,
            sendFollowUp: { _, _ in },
            startResponse: { _, _ in },
            showResponse: { _, _ in },
            failResponse: { _ in }
        )
    }

    private let modelContext: ModelContext
    private let serviceRegistry: TranscriptionServiceRegistry
    private let enhancementService: AIEnhancementService?
    private let delivery: any TranscriptionDelivering
    private let archivePrompt: @MainActor (String, UUID) async throws -> AgentFlowPromptArchive.SavedPrompt
    private let currentPromptRecipient: () -> AgentFlowPromptPreview.Recipient
    private let localClaudePrompt: (AgentFlowPromptPreview.Recipient, RecordingPasteTarget) async -> Bool
    private let copyCompletedText: (String) -> Bool
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "TranscriptionPipeline")
    // VIPPDebug: see RecorderUIManager for the filter predicate. Used to log the exact
    // transcription request/result + every cancel-discard decision on this path.
    private let vippLog = Logger(subsystem: "com.ethansk.VoiceInkPlusPlus", category: "VIPPDebug")

    init(
        modelContext: ModelContext,
        serviceRegistry: TranscriptionServiceRegistry,
        enhancementService: AIEnhancementService?,
        delivery: (any TranscriptionDelivering)? = nil,
        archivePrompt: @escaping @MainActor (String, UUID) async throws -> AgentFlowPromptArchive.SavedPrompt = { text, id in
            // Colour follows the app, not a chat. The archive reserves once and
            // returns that same offset for any inline view of this final output.
            try await AgentFlowPromptArchive.save(text, recordID: id)
        },
        currentPromptRecipient: (() -> AgentFlowPromptPreview.Recipient)? = nil,
        localClaudePrompt: @escaping (AgentFlowPromptPreview.Recipient, RecordingPasteTarget) async -> Bool =
            ClaudePromptEnvironment.supportsLocalPrompt,
        copyCompletedText: @escaping (String) -> Bool = ClipboardManager.copyToClipboard
    ) {
        self.modelContext = modelContext
        self.serviceRegistry = serviceRegistry
        self.enhancementService = enhancementService
        self.delivery = delivery ?? TranscriptionDelivery()
        self.archivePrompt = archivePrompt
        self.currentPromptRecipient = currentPromptRecipient ?? { .current() }
        self.localClaudePrompt = localClaudePrompt
        self.copyCompletedText = copyCompletedText
    }

    /// Run the full pipeline for a given transcription record.
    /// - Parameters:
    ///   - transcription: The pending Transcription SwiftData object to populate and save.
    ///   - audioURL: The recorded audio file.
    ///   - transcriptionConfiguration: Mode-resolved transcription engine settings for this phase.
    ///   - session: An active streaming session if one was prepared, otherwise nil.
    ///   - onStateChange: Called when the pipeline moves to a new recording state (e.g. `.enhancing`).
    ///   - shouldCancel: Returns true if the user requested cancellation.
    ///   - onCancel: Called when cancellation is detected to cancel active session state.
    ///   - onDismiss: Called when delivery should close the recorder panel.
    func run(
        transcription: Transcription,
        audioURL: URL,
        transcriptionConfiguration: TranscriptionRuntimeConfiguration,
        jobIdentity: TranscriptionJobIdentity,
        formattingConfiguration resolveFormattingConfiguration: @escaping () -> TranscriptionFormattingConfiguration,
        session: TranscriptionSession?,
        attempts: RecordingTranscriptionAttempts? = nil,
        hasCapturedAudio: Bool = true,
        triggerWordModeSelection: @escaping (String) -> String? = { _ in nil },
        enhancementConfiguration: @escaping () -> EnhancementRuntimeConfiguration?,
        recordingContextSnapshot: @escaping () async -> RecordingContextSnapshot? = { nil },
        liveSelectionReferences: @escaping () -> [LiveSelectionReference] = { [] },
        pasteTarget resolvePasteTarget: @escaping () async -> RecordingPasteTarget,
        codexRoute: @escaping () async -> CodexRecordingRoute? = { nil },
        explicitCodexSend: RecordingCodexSend? = nil,
        deliverCodex: @MainActor (CodexRecordingRoute, String, (String) -> Bool) async -> (copied: Bool, queued: Bool)
            = { await $0.deliver($1, copy: $2) },
        outputConfiguration: @escaping () -> OutputRuntimeConfiguration,
        // ── VIPP (skip-mode-processing feature) — EXPLICIT bypass flag ──
        // Resolved at pipeline-run time from the owning RecordingSession's one-shot
        // `skipPostProcessing`. We thread it as a plain Bool (NOT only via the
        // outputConfiguration closure rewrite) so the bypass is DETERMINISTIC and does
        // not depend on the closure-rewrite reaching delivery intact. When true: AI
        // enhancement is skipped AND TranscriptionDelivery is FORCED down the raw-paste
        // branch (deliverCustomCommand / deliverResponse are never taken). This is the
        // load-bearing guarantee for the "skip script" button — see the matching
        // short-circuit in TranscriptionDelivery.deliver and the resolve site in
        // VoiceInkEngine.runPipeline.
        skipPostProcessing: @escaping () -> Bool = { false },
        onPersonalNoteDetected: @escaping () -> Void = {},
        completionPolicy: @escaping () async -> RecordingCompletionPolicy = {
            .normal
        },
        pendingTypingClipboardOnly: @escaping () -> Bool = { false },
        commitTypingCompletion: @escaping () async -> Bool = { false },
        recoverablePartialTranscript: @escaping () -> String = { "" },
        onStateChange: @escaping (RecordingState) -> Void,
        shouldCancel: () -> Bool,
        // Hard lifecycle authorization is separate from the historical soft cancel
        // behavior below. A completed non-empty response may survive an accidental late
        // cancel, but it may never cross a reset/generation boundary and paste as stale
        // work after a newer recording lifecycle has begun.
        isDeliveryAuthorized: () -> Bool,
        // A newer recording may begin after this job's provider result is ready. Most
        // side effects wait until that capture stops. The only exception is an ordinary
        // Primary FIFO-cohort paste: it may appear during the newer recording, while
        // the last-safe queue decision suppresses its Return so only the final cohort
        // member submits. Exact Next routes and every non-paste action stay exclusive.
        acquireDeliveryLease: @escaping (
            TranscriptionDeliveryLeasePolicy
        ) async -> Bool = { _ in true },
        releaseDeliveryLease: @escaping () -> Void = {},
        // Rapid normal Primary recordings form one FIFO paste cohort. Thread the
        // resolver through to Primary's last pre-Return boundary; evaluating it here
        // would be stale if a queued successor cancels or retargets while Command-V
        // and clipboard settlement are still in flight.
        resolveQueuedPrimaryAutoSend: @escaping (
            AutoSendKey,
            ModeOutputMode,
            RecordingPasteDestination
        ) -> PrimaryQueuedAutoSendResolution = { key, _, _ in
            .unchanged(key)
        },
        onQueuedPrimaryAutoSendIssued: @escaping () -> Void = {},
        onCancel: @escaping () async -> Void,
        onDismiss: @escaping () async -> Void,
        assistant: AssistantHooks = .inactive,
        onTranscriptionFailure: ((String) -> Void)? = nil,
        onFailureCopyText: ((String) -> Void)? = nil
    ) async {
        var model = attempts?.configuration.model ?? transcriptionConfiguration.model
        var finalText: String?
        var finalContextAttached = false
        var compactPromptText: String?
        var archivedPrompt: AgentFlowPromptArchive.SavedPrompt?
        var archivedRainbowStartIndex = 0
        var archiveFailed = false
        var completePromptText: String?
        var didInsertSessionMetric = false
        var responseError: String?
        var recoversTypedDraft = false
        var failureCopyText: String?
        var spokenEdits: SpokenBackspace.Result?
        func referencesForEditedSpeech() -> [LiveSelectionReference] {
            let references = liveSelectionReferences()
            guard let spokenEdits else { return references }
            return references.map { $0.reanchored(after: spokenEdits) }
        }
        func reportTranscriptionFailure(_ title: String) {
            // The engine defers its retry offer until this failed record is saved
            // and its queue identity has retired. Other callers retain the ordinary
            // error notification; delivery/Return errors never reach this callback.
            if let onTranscriptionFailure {
                onTranscriptionFailure(title)
            } else {
                NotificationManager.shared.showNotification(title: title, type: .error, duration: 5.0)
            }
        }
        var outputForDelivery: OutputRuntimeConfiguration?
        var responseConfig: EnhancementRuntimeConfiguration?

        // ── VIPP (skip-mode-processing feature) — resolve the one-shot bypass ONCE ──
        // Read the owning session's flag at pipeline-run time (after STOP) so toggling
        // the button any time before this is honored. We capture it into a local Bool and
        // use it as the AUTHORITATIVE gate for both bypass points below, instead of relying
        // solely on the enhancement/output closures' internal checks. This is the fix for
        // "the script still runs when skip is engaged": even if the outputConfiguration
        // closure's rewrite were ever lost downstream, this explicit flag forces the
        // raw-paste branch at delivery.
        // The explicit button resolves once here; a recognized speech prefix can
        // additionally enable this same per-job policy before any Mode mutation.
        // It is never written to shared settings or inherited by the next job.
        var skipPostProcessingNow = skipPostProcessing()
        var completionDispositionNow = RecordingCompletionDisposition.normalDelivery
        var autoSendDispositionNow = RecordingAutoSendDisposition.configured
        var recoverablePartialTranscriptNow = recoverablePartialTranscript()
        var hasAuthoritativeEmptyGeminiResult = false
        // Numeric stage timings only (milliseconds). They separate the local
        // finish costs that earlier elapsed-interval traces could not assign.
        var stageTimings = PipelineStageTimings()
        var providerFinishedAt: ContinuousClock.Instant?
        // Start reading the finalized WAV's duration beside provider finalization
        // instead of after it. The file was closed before this job was enqueued,
        // so the read is pure value work on a worker; awaiting it only where the
        // History row needs it removes an AVFoundation asset load from the
        // post-provider critical path. Typing-only sessions keep build 470's
        // contract and never open their empty recovery WAV. The task touches no
        // session, SwiftData, AX or delivery state and can never deliver text.
        let audioDurationTask: Task<TimeInterval, Never>? = hasCapturedAudio
            ? Task.detached(priority: .userInitiated) { await AudioFileMetadata.duration(for: audioURL) }
            : nil

        func attachLiveSelectionsToFinalText(
            includeSourceContext: Bool = true,
            includeReadableOpening: Bool = true,
            presentation: LiveSelectionReference.Presentation = .plain,
            compactArchive: AgentFlowPromptArchive.SavedPrompt? = nil
        ) async {
            // Insert complete XML-escaped selections and saved screenshot paths
            // alongside the speech that preceded them in the live HUD. The
            // provider only saw a compact HUD preview, not these full texts.
            // Screenshot pixels are not sent by this path. This remains
            // one final delivery, never a streaming composer edit. Local Codex
            // always gets the editable compact preview and required durable
            // file link in ONE paste, including short and authored-only prompts;
            // the failed attachment-plus-opening mechanism is deliberately retired.
            // Keep raw/skip authored prose verbatim. Source references still do
            // not enter commands or recorder-assistant responses.
            // `.styledMath` uses a rainbow opening and fixed colours by XML type
            // for inline context. The local Codex draft remains editable plain
            // text; this never adds a paste, an attachment, or a delivery route.
            guard !assistant.isFollowUp,
                  let current = finalText else { return }
            // A recorder response is AI output, not another authored prose run.
            // Its input already contained typing; never splice that typing into
            // the answer or misattribute it to the assistant.
            guard responseConfig == nil || responseError != nil else { return }
            // Typed words are authored input, not optional source context. Raw
            // mode excludes highlights/screenshots but must retain keyboard prose.
            let references = referencesForEditedSpeech().filter {
                (includeSourceContext && !skipPostProcessingNow) || $0.isTypedText
            }
            // Reuse the archive's one reservation. Codex inline output, Claude
            // XML and the saved viewer must not advance a second colour counter.
            let rainbowStart = archivedRainbowStartIndex
            let annotated = LiveSelectionReference.interleaving(
                references,
                with: current,
                presentation: presentation,
                includeTiming: includeSourceContext && !skipPostProcessingNow,
                includeReadablePreview: includeReadableOpening && includeSourceContext && !skipPostProcessingNow,
                rainbowStartIndex: rainbowStart
            )
            if includeSourceContext && !skipPostProcessingNow {
                let authored = LiveSelectionReference.previewParts(references, with: current)
                    .compactMap { part -> String? in
                        switch part {
                        case .speech(let text), .potentialTTS(let text): return text
                        default: return nil
                        }
                    }.joined(separator: "\n\n")
                if let compactArchive {
                    var showsFullPromptLink = false
                    compactPromptText = AgentFlowPromptPreview.make(
                        authoredText: authored,
                        sections: LiveSelectionReference.compactPromptSections(references, with: current),
                        fileURL: compactArchive.url,
                        viewerURL: AgentFlowPromptArchive.viewerURL(for: compactArchive.url),
                        completePromptText: completePromptText,
                        rainbowStartIndex: rainbowStart,
                        onFullPromptLink: { showsFullPromptLink = true }
                    )
                    // Every successful Codex preview now includes this footer.
                    // Its explicit read instruction authorizes the cached copy;
                    // archive failure must still avoid claiming a valid file.
                    if showsFullPromptLink {
                        await AgentFlowPromptArchive.includeContextGuidance(in: compactArchive)
                    }
                }
            }
            finalContextAttached = true
            guard annotated != current else { return }
            finalText = annotated
            if transcription.enhancedText != nil && responseError == nil {
                transcription.enhancedText = annotated
            } else {
                transcription.text = annotated
            }
        }
        func preservePrompt(_ text: String) async {
            guard archivedPrompt == nil, !archiveFailed,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            completePromptText = text
            do {
                let saved = try await archivePrompt(text, transcription.id)
                let archiveResumedAt = DispatchTime.now().uptimeNanoseconds
                archivedPrompt = saved
                archivedRainbowStartIndex = saved.rainbowStartIndex
                if let timing = saved.handoffTiming {
                    vippLog.notice("pipeline: archive handoff \(timing.description(resumedAt: archiveResumedAt), privacy: .public) \(jobIdentity.logDescription, privacy: .public)")
                }
                vippLog.info("pipeline: complete prompt archived chars=\(text.count, privacy: .public) record=\(transcription.id.uuidString, privacy: .public)")
            } catch {
                archiveFailed = true
                // Never log content, paths, or an error description that may
                // contain them. Full Copy and History remain independent recovery.
                vippLog.error("pipeline: prompt archive failed; full result retained for recovery")
            }
        }
        if transcription.recoverableRealtimeDraftText == nil,
           !recoverablePartialTranscriptNow
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty {
            // Backstop the stop-boundary save for queued/legacy callers. This is a
            // VoiceInk-local draft snapshot only; it must never be used as permission
            // to resolve, paste into, or mutate another app while recording.
            transcription.snapshotRealtimeDraft(recoverablePartialTranscriptNow)
            do {
                try modelContext.save()
            } catch {
                logger.error("Failed to persist realtime recovery draft at pipeline start: \(error, privacy: .public)")
            }
        }
        if skipPostProcessingNow {
            vippLog.info("pipeline: skipPostProcessing RESOLVED=true → will bypass enhancement + force raw .paste (no mode script/respond) \(jobIdentity.logDescription, privacy: .public)")
        }

        func finishCanceledTranscription(recoveredText: String? = nil) async {
            await onCancel()

            // An explicit no-delivery exit retains its original recording until the
            // user separately deletes it from History. Automatic audio/zero-retention
            // sweeps must not turn a recoverable cancellation into silent data loss.
            transcription.preservesOriginalAudioForRecovery = true

            // A provider result already in hand outranks the last HUD partial. Never
            // retain a synthesized failure string: when status is `.failed`, only a
            // real finalText/override or the recording's HUD snapshot is eligible.
            let storedTextCandidate = transcription.transcriptionStatus ==
                TranscriptionStatus.failed.rawValue
                ? nil
                : transcription.text
            // Fresh provider text must not outrank and erase authored keyboard
            // prose during cancellation. The persisted HUD snapshot already
            // contains context, so never annotate that fallback a second time.
            let completedCandidates = [
                recoveredText, finalText, responseError == nil ? transcription.enhancedText : nil,
                storedTextCandidate == Transcription.canceledTranscriptionText
                    ? nil : storedTextCandidate
            ].map { candidate -> String? in
                guard let candidate else { return nil }
                return finalContextAttached ? candidate : LiveSelectionReference.interleaving(
                    referencesForEditedSpeech(), with: candidate
                )
            }
            // A failed/empty provider may produce no candidate at all. Keyboard
            // prose is independently authored: retain it even without a HUD snapshot.
            let typedOnlyRecovery = LiveSelectionReference.interleaving(
                referencesForEditedSpeech().filter(\.isTypedText), with: ""
            )
            let recovery = TranscriptionCancellationRecovery.resolve(
                hasAuthoritativeEmptyGeminiResult ? [typedOnlyRecovery]
                    : completedCandidates + [recoverablePartialTranscriptNow, typedOnlyRecovery]
            )
            let retainedText: String?
            switch recovery {
            case .noResult:
                retainedText = nil
                vippLog.info("pipeline: cancellation retained no text because provider/HUD produced no usable result")
            case .recover(let text):
                retainedText = text
                await preservePrompt(text)
                let copied = copyCompletedText(text)
                vippLog.info("pipeline: cancellation retained result chars=\(text.count, privacy: .public) digest=\(TranscriptionLineageDigest.make(text), privacy: .public) clipboard=\(copied, privacy: .public)")
                NotificationManager.shared.showNotification(
                    title: copied
                        ? String(localized: "Transcription canceled — available text copied to clipboard")
                        : String(localized: "Transcription canceled — available text was saved in history"),
                    type: copied ? .info : .error
                )
            }

            let canceledDuration: TimeInterval?
            if transcription.duration > 0 {
                canceledDuration = nil
            } else {
                // Reuse the overlapped read. A typing-only cancel keeps its
                // historical direct read so History semantics stay identical.
                let duration = if let audioDurationTask {
                    await audioDurationTask.value
                } else {
                    await AudioFileMetadata.duration(for: audioURL)
                }
                canceledDuration = duration > 0 ? duration : nil
            }

            transcription.markAsCanceledTranscription(
                preservingRecoveredText: retainedText,
                duration: canceledDuration,
                modelName: transcription.transcriptionModelName ?? model.displayName
            )

            do {
                try modelContext.save()
                if retainedText != nil {
                    NotificationCenter.default.post(
                        name: .transcriptionCompleted,
                        object: transcription
                    )
                }
            } catch {
                logger.error("Failed to save canceled transcription: \(error, privacy: .public)")
            }
        }

        if shouldCancel() {
            vippLog.info("pipeline: PRE-transcribe shouldCancel==true → finishCanceled (no network, no paste)")
            await finishCanceledTranscription()
            return
        }

        do {
            let transcriptionStart = Date()
            var text: String
            vippLog.info("pipeline: transcribe START model=\(model.displayName, privacy: .public) session=\(session != nil ? "streaming" : "file", privacy: .public) \(jobIdentity.logDescription, privacy: .public)")
            if !hasCapturedAudio {
                // Keyboard-only is a successful authored message, not a failed
                // zero-length audio request. References are attached exactly once
                // at the existing destination-policy boundary below.
                text = ""
                vippLog.info("pipeline: keyboard-only completion network=false")
            } else if let attempts {
                guard attempts.audioURL == audioURL else { throw VoiceInkEngineError.transcriptionFailed }
                // Decide the final provider before formatting, failure handling, metrics
                // or delivery. A retired request never reaches any of those stages.
                defer {
                    model = attempts.configuration.model
                    transcription.transcriptionModelName = model.displayName
                }
                text = try await attempts.result()
            } else if let session {
                text = try await session.transcribe(audioURL: audioURL)
            } else {
                text = try await serviceRegistry.transcribe(
                    audioURL: audioURL,
                    model: model,
                    context: transcriptionConfiguration.requestContext
                )
            }
            // Local finish accounting starts once the provider result is in hand.
            // The policy wait below is deliberate: while a newer Primary press owns
            // an open pending-result decision window, this freeze waits for that
            // bounded gesture, so a large value here is gesture time, not CPU.
            let providerResultAt = ContinuousClock.now
            providerFinishedAt = providerResultAt
            let completionPolicyNow = await completionPolicy() // A pending Primary sequence may still become double-click Won't paste or quadruple-click paste-without-Return. Freeze both axes together after the provider, before any Mode effect or delivery.
            stageTimings.add("completionPolicyWaitMs", since: providerResultAt)
            completionDispositionNow = completionPolicyNow.completionDisposition
            autoSendDispositionNow = completionPolicyNow.autoSendDisposition
            transcription.preservesOriginalAudioForRecovery = transcription.preservesOriginalAudioForRecovery || completionDispositionNow == .clipboardOnly
            // Ethan also sends screenshots without speaking. OpenAI's completed-
            // WAV adapter returns an empty String only after HTTP success and a
            // valid string-valued `text` field. Realtime empty/failed results still
            // take that existing WAV fallback; transport/decode errors still throw.
            // Classify BEFORE output filtering so discarded provider boilerplate
            // cannot masquerade as a successful empty recognition. Other providers
            // retain their stricter empty-result contract.
            let isGeminiTranscribe = model.provider == .gemini
                && GeminiTranscribeConfiguration.style(for: model.name) != nil
            let completedWithoutRecognizedSpeech = (model.provider == .openAI || isGeminiTranscribe)
                && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if isGeminiTranscribe && completedWithoutRecognizedSpeech {
                // Smart may deliberately delete every word. Its acknowledged final
                // outranks literal HUD commands, including in History and late Cancel.
                // Independently authored typing/screenshots still follow the normal route.
                hasAuthoritativeEmptyGeminiResult = true
                recoverablePartialTranscriptNow = ""
                transcription.snapshotRealtimeDraft(nil)
            }
            text = TranscriptionOutputFilter.filter(text)
            if hasCapturedAudio && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !completedWithoutRecognizedSpeech {
                // An unqualified empty result remains failure, preserving typed-
                // draft recovery without auto-send for other providers.
                throw VoiceInkEngineError.transcriptionFailed
            }
            if hasCapturedAudio && completedWithoutRecognizedSpeech {
                // Preserve the WAV if recognition missed real speech. This result
                // means no recognized words, not proof that the microphone was silent.
                // Context uses the ordinary final-message route below; no context and
                // no words remains a no-op before paste/Return.
                transcription.preservesOriginalAudioForRecovery = true
                vippLog.info("pipeline: provider completed with no recognized speech; retaining captured context and audio")
            }
            let transcriptionDuration = Date().timeIntervalSince(transcriptionStart)
            vippLog.info("pipeline: transcribe SUCCESS chars=\(text.count, privacy: .public) digest=\(TranscriptionLineageDigest.make(text), privacy: .public) elapsed=\(transcriptionDuration, format: .fixed(precision: 3), privacy: .public)s \(jobIdentity.logDescription, privacy: .public)")

            // ───────────────────────────────────────────────────────────────────────
            // FIX (2026-06-20, defensive guard for the same fork regression as the
            // RecorderUIManager re-entrancy fix): a cancel that raced in AFTER the
            // network round-trip already returned real text must NOT silently eat the
            // user's words. Previously ANY shouldCancel()==true here discarded a perfectly
            // good 200 transcription. Now we only treat a late cancel as "discard" when
            // the returned text is actually EMPTY; non-empty text is delivered. The
            // PRE-transcribe gate above still skips work before any network cost.
            // ───────────────────────────────────────────────────────────────────────
            if shouldCancel() {
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    vippLog.info("pipeline: POST-transcribe shouldCancel==true AND empty text → finishCanceled (no paste)")
                    await finishCanceledTranscription(); return
                } else {
                    vippLog.info("pipeline: POST-transcribe shouldCancel==true BUT text non-empty (chars=\(text.count, privacy: .public)) → retain to clipboard/history without delivery")
                    await finishCanceledTranscription(recoveredText: text)
                    return
                }
            }

            text = text.trimmingCharacters(in: .whitespacesAndNewlines)

            if hasCapturedAudio, !assistant.isFollowUp, NoteToSelfPrefix.matches(text) {
                // A note is for the input, not the agent. Preserve every spoken
                // word (including the prefix), exclude source/XML/link formatting,
                // bypass triggers/enhancement/scripts and force no Return even for
                // a Next-owned Mode or a Command-Enter completion. Reuse raw/skip
                // end-to-end so automatic paste and later clipboard copy agree.
                skipPostProcessingNow = true
                onPersonalNoteDetected()
                vippLog.info("pipeline: personal-note prefix → raw paste without auto-send")
            }

            // Spoken backspace is local dictation editing, before triggers or AI
            // can reinterpret the command. Never inspect a destination or delete
            // an existing app word; raw/skip and typed context remain verbatim.
            if hasCapturedAudio, !assistant.isFollowUp, !skipPostProcessingNow {
                let edits = SpokenBackspace.apply(text)
                spokenEdits = edits
                text = edits.text
                if edits.commandCount > 0 {
                    vippLog.info("pipeline: spoken backspace commands=\(edits.commandCount, privacy: .public) remainingChars=\(text.count, privacy: .public)")
                }
            }

            // ── VIPP (skip-mode-processing feature) — trigger-word bypass ──
            // Trigger-word mode-selection can REWRITE the text (strip the trigger word) and
            // SWITCH the active mode as a side effect (selectTriggerWordModeIfNeeded). For a
            // one-shot RAW transcript the user explicitly wants NEITHER — no mode switching,
            // no text mutation. So skip it entirely when the bypass is on. (Codex review
            // finding #2: skip must also avoid the pre-delivery text/mode mutations.)
            let triggerWordStarted = ContinuousClock.now
            if explicitCodexSend == nil, !assistant.isFollowUp,
               !skipPostProcessingNow,
               let processedText = triggerWordModeSelection(text) {
                text = processedText
            }
            stageTimings.add("triggerWordMs", since: triggerWordStarted)

            let modeResolveStarted = ContinuousClock.now
            let formattingConfiguration = resolveFormattingConfiguration()
            let resolvedEnhancementConfiguration = enhancementConfiguration()
            let resolvedOutputConfiguration = outputConfiguration()
            let modeMetadata = metadata(
                for: formattingConfiguration.mode ??
                    resolvedEnhancementConfiguration?.mode ??
                    resolvedOutputConfiguration.mode ??
                    transcriptionConfiguration.mode
            )
            stageTimings.add("modeResolveMs", since: modeResolveStarted)

            // ── VIPP (skip-mode-processing feature) — keep the transcript RAW ──
            // Paragraph formatting and word-replacement are part of the mode's
            // post-processing. The one-shot raw bypass should deliver the verbatim
            // transcription, so skip BOTH when it's engaged. (Codex review finding #2.)
            // The transcription record still stores exactly what we paste.
            let paragraphFormatStarted = ContinuousClock.now
            if !skipPostProcessingNow, formattingConfiguration.isTextFormattingEnabled {
                text = ParagraphFormatter.format(text)
            }
            stageTimings.add("paragraphFormatMs", since: paragraphFormatStarted)

            let wordReplacementStarted = ContinuousClock.now
            if !skipPostProcessingNow {
                text = WordReplacementService.shared.applyReplacements(to: text, using: modelContext)
            }
            stageTimings.add("wordReplacementMs", since: wordReplacementStarted)
            let cleanedText = text

            // The WAV duration read began beside provider finalization above, so
            // only its remaining wait (normally none) is still on this path. A
            // typing-only session started no read and keeps its zero duration.
            let metadataStarted = ContinuousClock.now
            let actualDuration = if let audioDurationTask {
                await audioDurationTask.value
            } else { TimeInterval.zero }
            stageTimings.add("audioMetadataWaitMs", since: metadataStarted)

            transcription.text = cleanedText
            transcription.duration = actualDuration
            transcription.transcriptionModelName = model.displayName
            transcription.transcriptionDuration = transcriptionDuration
            transcription.modeName = modeMetadata.name
            // History scope follows the Mode that actually finished this text: a trigger
            // word (which also becomes the active Mode), Primary's delivery-time Mode, or
            // a Next destination's frozen Mode. That same Mode produced the paragraph
            // formatting/Word Replacements and is what History displays. Matching remains
            // deliberately approximate: a later request freezes its Mode at recording
            // start because trigger/destination state is not known until after speech is
            // transcribed, and exact destination scoping is forbidden by Primary isolation.
            transcription.modeID = modeMetadata.id
            transcription.modeEmoji = modeMetadata.emoji
            finalText = cleanedText

            if !assistant.isFollowUp {
                // ── VIPP (skip-mode-processing feature) — BYPASS POINT #2 (script/respond) ──
                // When the one-shot flag is on, OVERRIDE whatever the mode resolved to with a
                // plain raw `.paste` — customCommand stripped AND autoSendKey forced to `.none`.
                // This is the deterministic guarantee: TranscriptionDelivery routes on
                // request.output.outputMode, so forcing `.paste` here means deliverCustomCommand
                // (the Mode's shell script) and deliverResponse (`.respond`) are NEVER reached;
                // and dropping autoSendKey means the mode's auto-send Enter does NOT fire either.
                // The skip toggle == "raw transcript, send nothing, do nothing else."
                // We do it HERE — at the single place that feeds `outputForDelivery` — rather
                // than depending only on the outputConfiguration closure's rewrite, so the
                // bypass cannot be silently lost on the way to delivery.
                let outputForThisDelivery: OutputRuntimeConfiguration
                if skipPostProcessingNow {
                    outputForThisDelivery = OutputRuntimeConfiguration(
                        mode: resolvedOutputConfiguration.mode,
                        outputMode: .paste,
                        autoSendKey: .none,
                        customCommand: nil
                    )
                    vippLog.info("pipeline: skip ON → output FORCED to raw .paste (was \(String(describing: resolvedOutputConfiguration.outputMode), privacy: .public))")
                } else {
                    outputForThisDelivery = resolvedOutputConfiguration
                }

                // Clipboard-only finalization must retain the actual transcript.
                // A `.respond` Mode normally turns enhancement into an assistant
                // response, so suppress that request here; returning before final
                // delivery alone would be too late because enhancement starts now.
                // Respond enhancement itself is an output effect. Seal late
                // Shift before its request, not afterward when paste is skipped.
                if outputForThisDelivery.outputMode == .respond {
                    if await commitTypingCompletion() { completionDispositionNow = .clipboardOnly }
                    guard !shouldCancel(), isDeliveryAuthorized() else {
                        await finishCanceledTranscription(recoveredText: text)
                        return
                    }
                }
                let suppressesModeResponse =
                    completionDispositionNow == .clipboardOnly &&
                    outputForThisDelivery.outputMode == .respond
                let shouldRespondInRecorder = !skipPostProcessingNow &&
                    !suppressesModeResponse &&
                    outputForThisDelivery.outputMode == .respond &&
                    resolvedEnhancementConfiguration?.isEnabled == true &&
                    resolvedEnhancementConfiguration.map { configuration in
                        enhancementService?.isConfigured(for: configuration) == true
                    } == true
                outputForDelivery = outputForThisDelivery
                responseConfig = shouldRespondInRecorder ? resolvedEnhancementConfiguration : nil

                let isSkipShortEnhancementEnabled = UserDefaults.standard.bool(forKey: "SkipShortEnhancement")
                let savedThreshold = UserDefaults.standard.integer(forKey: "ShortEnhancementWordThreshold")
                let shortEnhancementWordThreshold = savedThreshold > 0 ? savedThreshold : 3
                let shouldSkipEnhancement = !shouldRespondInRecorder &&
                    isSkipShortEnhancementEnabled &&
                    WordCounter.count(in: text) <= shortEnhancementWordThreshold

                // ── VIPP (skip-mode-processing feature) — BYPASS POINT #1 (AI enhancement) ──
                // Explicit second gate: when skip is on, never enter the enhancement branch,
                // regardless of what the enhancementConfiguration closure returned. (The closure
                // already returns nil on skip, but gating here too makes the bypass independent
                // of that and keeps both bypass points readable in one place.)
                let textForAI = shouldRespondInRecorder
                    ? LiveSelectionReference.interleaving(referencesForEditedSpeech(), with: text,
                        includeTiming: false, includeReadablePreview: false)
                    : text
                if (hasCapturedAudio || shouldRespondInRecorder),
                   !textForAI.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   !skipPostProcessingNow,
                   !suppressesModeResponse,
                   let enhancementService,
                   let resolvedEnhancementConfiguration,
                   resolvedEnhancementConfiguration.isEnabled,
                   enhancementService.isConfigured(for: resolvedEnhancementConfiguration),
                   !shouldSkipEnhancement {
                    if shouldCancel() { await finishCanceledTranscription(); return }

                    onStateChange(.enhancing)
                    if shouldRespondInRecorder {
                        transcription.text = textForAI
                        await assistant.startResponse(textForAI, resolvedEnhancementConfiguration)
                    }

                    let enhancementStarted = ContinuousClock.now
                    do {
                        let contextSnapshot = await recordingContextSnapshot()
                        let (enhancedText, enhancementDuration, promptName) = try await enhancementService.enhance(
                            textForAI,
                            configuration: resolvedEnhancementConfiguration,
                            contextSnapshot: contextSnapshot
                        )
                        guard !enhancedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            throw VoiceInkEngineError.transcriptionFailed
                        }
                        transcription.enhancedText = enhancedText
                        transcription.aiEnhancementModelName = resolvedEnhancementConfiguration.modelName ?? resolvedEnhancementConfiguration.provider?.defaultModel
                        transcription.promptName = promptName
                        transcription.enhancementDuration = enhancementDuration
                        transcription.aiRequestSystemMessage = enhancementService.lastSystemMessageSent
                        transcription.aiRequestUserMessage = enhancementService.lastUserMessageSent
                        finalText = enhancedText
                    } catch {
                        let errorDescription = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                        // Diagnostics belong to responseError/feedback, never the
                        // authored result field used by Copy, History and cancellation.
                        transcription.enhancedText = nil
                        responseError = errorDescription
                        let shortReason = String(errorDescription.prefix(80))
                        await MainActor.run {
                            NotificationManager.shared.showNotification(
                                title: String(format: String(localized: "Enhancement failed: %@"), shortReason),
                                type: .warning
                            )
                        }
                        if shouldCancel() { await finishCanceledTranscription(); return }
                    }
                    // Provider/network time for the enhancement request, kept
                    // separate so it is never mistaken for local formatting cost.
                    stageTimings.add("enhancementMs", since: enhancementStarted)
                }
            }

            transcription.transcriptionStatus = TranscriptionStatus.completed.rawValue
        } catch {
            let completionPolicyNow = await completionPolicy() // Provider errors must honor the same bounded pending gesture before choosing feedback/recovery behavior.
            completionDispositionNow = completionPolicyNow.completionDisposition
            autoSendDispositionNow = completionPolicyNow.autoSendDisposition
            if await commitTypingCompletion() { completionDispositionNow = .clipboardOnly }
            transcription.preservesOriginalAudioForRecovery = transcription.preservesOriginalAudioForRecovery || completionDispositionNow == .clipboardOnly
            let errorDescription = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            // VIPPDebug: transcription threw. A URLError(.cancelled) here means the
            // upload/finalization Task was torn down (including Swift CancellationError
            // and URL cancellation); any other error is a genuine network/decode failure.
            // Intentional cancellation may still retain a prior HUD/final result below.
            let isCancelled = error is CancellationError ||
                (error as? URLError)?.code == .cancelled
            vippLog.error("pipeline: transcribe FAILED isCancelled=\(isCancelled, privacy: .public) \(jobIdentity.logDescription, privacy: .public)")

            let typedReferences = referencesForEditedSpeech().filter(\.isTypedText)
            let typedRecovery = LiveSelectionReference.interleaving(typedReferences, with: "")
            failureCopyText = TranscriptionCancellationRecovery.resolve([
                referencesForEditedSpeech().contains(where: \.isTypedText) ? typedRecovery : nil,
                transcription.recoverableRealtimeDraftText, recoverablePartialTranscriptNow
            ]).text
            recoversTypedDraft = !assistant.isFollowUp && !isCancelled && !shouldCancel()
                && !typedRecovery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if recoversTypedDraft {
                // Voice failure is not keyboard failure. Keep `.failed` and the
                // original WAV retryable, but carry only authored typing through
                // the normal one-paste/compact-file path. Incomplete speech never
                // becomes a completed result, Return, command or recorder response.
                finalText = ""
                let output = outputConfiguration()
                outputForDelivery = .init(mode: output.mode, outputMode: .paste,
                    autoSendKey: .none, customCommand: nil)
                transcription.preservesOriginalAudioForRecovery = true
            }

            let failureRecovery = TranscriptionFailureRecoveryDisposition.resolve(
                // Won't paste can legitimately produce an empty/provider error because
                // the user has already chosen a no-delivery exit. The red recorder HUD
                // is its feedback, just like Cancel, so neither path gets a second error
                // banner or sound. Ordinary recording failures remain visible.
                shouldSuppressFailureNotification: shouldCancel()
                    || completionDispositionNow == .clipboardOnly,
                textCandidates: [
                    transcription.recoverableRealtimeDraftText,
                    recoverablePartialTranscriptNow,
                    typedRecovery
                ]
            )
            // Unexpected failures used to live only in logs/history while the bar
            // vanished; surface the reason unless the user deliberately canceled.
            switch failureRecovery {
            case .silentNoDeliveryFailure:
                // The normal no-delivery path below retains the recording without
                // surfacing a second provider error.
                break

            case .retainAudioOnly:
                // A provider/batch failure must not erase the original WAV. This is
                // Audio-only failure never pastes. Independently authored typing
                // has a separate explicit, no-Return recovery gate below.
                transcription.preservesOriginalAudioForRecovery = true
                vippLog.info("pipeline: failed transcription retained original audio but no realtime draft was available")
                let shortReason = String(errorDescription.prefix(120))
                await MainActor.run {
                    reportTranscriptionFailure(
                        String(
                            format: String(localized: "Transcription failed: %@"),
                            shortReason
                        )
                    )
                }

            case .retainAudioAndText(let text):
                if !recoversTypedDraft { await preservePrompt(text) }
                transcription.preservesOriginalAudioForRecovery = true
                transcription.snapshotRealtimeDraft(text)
                // Typed fallback owns its later clipboard/paste. Do not first
                // overwrite it with provisional speech or duplicate context.
                let copied = !recoversTypedDraft && copyCompletedText(text)
                vippLog.info("pipeline: failed transcription retained realtime draft chars=\(text.count, privacy: .public) digest=\(TranscriptionLineageDigest.make(text), privacy: .public) clipboard=\(copied, privacy: .public) audio=true")
                let shortReason = String(errorDescription.prefix(120))
                let recoverySummary = copied
                    ? String(localized: "Partial text copied to clipboard; audio saved in History")
                    : String(localized: "Partial text and audio saved in History")
                await MainActor.run {
                    reportTranscriptionFailure(
                        // Recovery must never hide the provider/network reason. The
                        // retained draft is useful context appended to the same failure.
                        "\(String(format: String(localized: "Transcription failed: %@"), shortReason)) — \(recoverySummary)"
                    )
                }
            }

            transcription.text = String(format: String(localized: "Transcription Failed: %@"), errorDescription)
            transcription.transcriptionStatus = TranscriptionStatus.failed.rawValue
        }

        func saveTranscriptionAndPostCompletion() {
            if transcription.transcriptionStatus == TranscriptionStatus.completed.rawValue {
                do {
                    didInsertSessionMetric = try SessionMetricRecorder.recordRecorderSession(
                        transcription: transcription,
                        model: model,
                        in: modelContext
                    )
                } catch {
                    logger.error("Failed to record session metric: \(error, privacy: .public)")
                }
            }

            do {
                try modelContext.save()
                if didInsertSessionMetric {
                    NotificationCenter.default.post(name: .sessionMetricsDidChange, object: nil)
                }
                NotificationCenter.default.post(name: .transcriptionCompleted, object: transcription)
            } catch {
                logger.error("Failed to save transcription: \(error, privacy: .public)")
            }
        }

        // A pure voice failure has no delivery work. Do not resolve a saved
        // editor or wait on another capture merely to discover nil finalText.
        if transcription.transcriptionStatus == TranscriptionStatus.failed.rawValue,
           !recoversTypedDraft {
            if shouldCancel() || Task.isCancelled {
                await finishCanceledTranscription()
            } else {
                // Won't paste is not Cancel. Preserve its failure status and copy
                // any saved draft, silently, without a second banner or destination.
                transcription.preservesOriginalAudioForRecovery = true
                if completionDispositionNow == .clipboardOnly, let failureCopyText {
                    _ = copyCompletedText(failureCopyText)
                }
                if let failureCopyText { onFailureCopyText?(failureCopyText) }
                saveTranscriptionAndPostCompletion()
                await onDismiss()
            }
            return
        }

        if (transcription.transcriptionStatus == TranscriptionStatus.completed.rawValue || recoversTypedDraft),
           !assistant.isFollowUp, let current = finalText {
            // Archive before any asynchronous destination/queue wait, independent
            // of the later recipient filter. The timed authored sections are the
            // canonical request: the readable opening belongs only in the chat
            // preview, not a second copy in the saved file or its viewer. Raw
            // mode keeps its explicit no-optional-context contract.
            let archiveStarted = ContinuousClock.now
            let references = referencesForEditedSpeech().filter { !skipPostProcessingNow || $0.isTypedText }
            let complete = responseConfig != nil && responseError == nil ? transcription.text : LiveSelectionReference.interleaving(references, with: current,
                includeTiming: !skipPostProcessingNow, includeReadablePreview: false)
            await preservePrompt(complete)
            // Includes the worker's one parse and durable prompt write.
            stageTimings.add("archiveMs", since: archiveStarted)
        }

        // FINAL pre-delivery cancel gate. Same defensive logic as the post-transcribe
        // gate: only discard if there is NO usable text to deliver. If we have a real
        // finalText, deliver it even if a late cancel raced in — discarding a completed
        // 200 here is the exact "nothing pasted" symptom.
        if shouldCancel() {
            let hasText = !(finalText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            if !hasText {
                vippLog.info("pipeline: PRE-delivery shouldCancel==true AND no text → finishCanceled (no paste)")
                await finishCanceledTranscription()
                return
            } else {
                vippLog.info("pipeline: PRE-delivery shouldCancel==true BUT finalText present → retain to clipboard/history without delivery")
                await finishCanceledTranscription(recoveredText: finalText)
                return
            }
        }

        // Unlike `shouldCancel`, this is not a user-intent heuristic. It proves that
        // this exact session/transcription/audio tuple still belongs to the current
        // queue generation. Reset invalidation or any identity mismatch preserves the
        // completed history record but forbids paste/command/response side effects.
        guard isDeliveryAuthorized() else {
            vippLog.notice("pipeline: DELIVERY REFUSED stale lineage finalChars=\(finalText?.count ?? -1, privacy: .public) finalDigest=\(TranscriptionLineageDigest.make(finalText ?? ""), privacy: .public) \(jobIdentity.logDescription, privacy: .public)")
            saveTranscriptionAndPostCompletion()
            return
        }

        // A genuine Primary double-click is a completion gesture, not a fourth
        // paste destination. Finish the ordinary transcription/format/enhancement
        // work, then copy once and return before resolving any Accessibility target,
        // mode output action, custom command, paste, or Return key.
        func finishClipboardOnlyCompletion() async {
            transcription.preservesOriginalAudioForRecovery = true
            // Won't paste changes the action, not the saved prompt format. There
            // is no recipient yet: the HUD or a source app may still be focused
            // when capture ends, and manual Cmd-V happens elsewhere later. Never
            // use that incidental app to downgrade the clipboard to raw text.
            // Use only the already-resolved Mode;
            // never resolve an AX input, execute the Mode's output, acquire a paste
            // lease, or monitor where a future manual Cmd-V goes. Normal automatic
            // paste first filters ordinary apps, then selects agent presentation;
            // explicit raw/skip stays verbatim.
            let usesCompactPrompt = !skipPostProcessingNow && !assistant.isFollowUp
                && outputForDelivery?.outputMode == .paste
            let presentation: LiveSelectionReference.Presentation = usesCompactPrompt
                && outputForDelivery?.mode?.isEnabled == true
                && outputForDelivery?.mode?.isStyledContextEnabled == true
                ? .styledMath : .plain
            await attachLiveSelectionsToFinalText(
                presentation: presentation,
                compactArchive: usesCompactPrompt ? archivedPrompt : nil
            )
            // A full-prompt appendix can suspend while it is written. Recheck
            // the same cancellation and job ownership before a clipboard action.
            if shouldCancel() {
                await finishCanceledTranscription(recoveredText: finalText)
                return
            }
            guard isDeliveryAuthorized() else {
                saveTranscriptionAndPostCompletion()
                return
            }
            FocusLockService.shared.clearLock()
            SoundManager.shared.playStopSound(hasCapturedAudio: hasCapturedAudio)
            // The compact copy is safe only after the complete archive exists.
            // On save/preview failure copy every original word instead of a broken
            // link or an empty clipboard; History always keeps the full result.
            let clipboardText = (usesCompactPrompt
                ? (compactPromptText ?? completePromptText ?? finalText)
                : finalText)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if recoversTypedDraft { onFailureCopyText?(clipboardText) }
            if (transcription.transcriptionStatus == TranscriptionStatus.completed.rawValue || recoversTypedDraft),
               !clipboardText.isEmpty {
                let copied = copyCompletedText(clipboardText)
                // The mirrored Won’t paste recorder state is the complete expected-route
                // feedback. The old completion banner made this deliberate gesture look
                // like an error and played the error sound if the clipboard was busy;
                // History still retains the result and genuine transcription failures
                // continue through their separate error path.
                vippLog.notice("pipeline: clipboard-only completion chars=\(clipboardText.count, privacy: .public) digest=\(TranscriptionLineageDigest.make(clipboardText), privacy: .public) clipboard=\(copied, privacy: .public) compact=\(compactPromptText != nil, privacy: .public) styled=\(presentation == .styledMath, privacy: .public) raw=\(skipPostProcessingNow, privacy: .public) paste=false autoSend=false")
            } else {
                vippLog.info("pipeline: clipboard-only completion had no completed usable text to copy")
            }
            saveTranscriptionAndPostCompletion()
        }

        // A late Shift may arrive after the Primary policy froze while archiving
        // or formatting. Already-selected clipboard results need no target/lease.
        // “Send Agent Flow” owns the only allowed delivery. All no-send
        // gestures (including a raw note) and partial failures keep the result
        // for recovery, never a fallback paste into an unrelated field.
        if explicitCodexSend != nil && (skipPostProcessingNow
            || autoSendDispositionNow == .suppressOnce || recoversTypedDraft || assistant.isFollowUp) {
            completionDispositionNow = .clipboardOnly
        }
        if completionDispositionNow == .clipboardOnly || pendingTypingClipboardOnly() {
            _ = await commitTypingCompletion()
            if shouldCancel() {
                await finishCanceledTranscription(recoveredText: finalText)
            } else if isDeliveryAuthorized() {
                await finishClipboardOnlyCompletion()
            } else {
                saveTranscriptionAndPostCompletion()
            }
            return
        }

        let pasteTargetStarted = ContinuousClock.now
        let pasteTargetForDelivery = await resolvePasteTarget()
        stageTimings.add("pasteTargetMs", since: pasteTargetStarted)
        // Re-resolve after the target is frozen so a second-chance Next-button press
        // that arrived during transcription/enhancement supplies the latest target's
        // complete Mode (output action, command, and Return), not just its input. The
        // one-shot raw path keeps the already-forced neutral output below.
        let pipelineOutput = skipPostProcessingNow
            ? (outputForDelivery ?? outputConfiguration())
            : outputConfiguration()
        let routeResolvedOutput: OutputRuntimeConfiguration
        if skipPostProcessingNow {
            // The one-shot raw/skip contract is stronger than any destination Mode:
            // it explicitly means paste only, with no Return or other action.
            routeResolvedOutput = pipelineOutput
        } else {
            // Only a physical Next-button route owns destination Mode/auto-send.
            // Primary is base VoiceInk: whichever input and Mode are current when the
            // result is delivered decide both paste and Return. Keeping this choice on
            // RecordingPasteTarget prevents Primary from inheriting exact-delivery
            // behavior while preserving the two latch routes' atomic destination Mode.
            routeResolvedOutput = OutputRuntimeConfiguration(
                mode: pipelineOutput.mode,
                outputMode: pipelineOutput.outputMode,
                autoSendKey: autoSendDispositionNow.resolvedKey(
                    destination: pasteTargetForDelivery.destination,
                    configuredKey: pasteTargetForDelivery.resolvedAutoSendKey(
                        currentInputKey: pipelineOutput.autoSendKey
                    )
                ),
                customCommand: pipelineOutput.customCommand
            )
        }

        let outputForPasteTarget = recoversTypedDraft
            ? OutputRuntimeConfiguration(mode: routeResolvedOutput.mode,
                outputMode: .paste, autoSendKey: .none, customCommand: nil)
            : routeResolvedOutput
        // Styled highlight previews are a presentation choice of the Mode this
        // route already resolved: Primary's current Mode at delivery, or a Next
        // route's frozen destination Mode. This never selects an app-specific
        // delivery mechanism, probes a target, or adds a paste. Every other case
        // keeps the plain canonical XML (subject to the recipient filter below): other
        // Modes, raw/skip, earlier cancellation, and HUD recovery drafts. Clipboard-only
        // above shares local-Codex presentation without resolving a destination. A cancel after this
        // point retains exactly the text that would have been pasted.
        let contextPresentation: LiveSelectionReference.Presentation =
            outputForPasteTarget.outputMode == .paste
                && !skipPostProcessingNow
                && outputForPasteTarget.mode?.isEnabled == true
                && outputForPasteTarget.mode?.isStyledContextEnabled == true
                ? .styledMath
                : .plain
        let deliveryLeasePolicy: TranscriptionDeliveryLeasePolicy =
            explicitCodexSend == nil && pasteTargetForDelivery.destination == .primaryCurrentInput
                && outputForPasteTarget.outputMode == .paste
                && !skipPostProcessingNow
                && !assistant.isFollowUp
                ? .primaryPasteDuringCapture
                : .exclusive

        let leaseStarted = ContinuousClock.now
        guard await acquireDeliveryLease(deliveryLeasePolicy) else {
            if shouldCancel() {
                vippLog.info("pipeline: delivery lease refused for cancellation → retain result without delivery")
                await finishCanceledTranscription(recoveredText: finalText)
            } else {
                vippLog.notice("pipeline: DELIVERY REFUSED stale lineage after recording barrier finalChars=\(finalText?.count ?? -1, privacy: .public) finalDigest=\(TranscriptionLineageDigest.make(finalText ?? ""), privacy: .public) \(jobIdentity.logDescription, privacy: .public)")
                saveTranscriptionAndPostCompletion()
            }
            return
        }
        defer { releaseDeliveryLease() }
        // A non-zero value is FIFO/capture ordering (an older job or a live newer
        // recording), never local computation.
        stageTimings.add("leaseWaitMs", since: leaseStarted)

        // Keep Shift eligible across this queue wait. Commit only after it, and
        // recheck lifecycle authorization below after the human reaction grace.
        // A selected result reuses the identical clipboard/archive path above;
        // it never reaches delivery, Return, custom commands or assistant output.
        let typingCommitStarted = ContinuousClock.now
        if await commitTypingCompletion() {
            if shouldCancel() {
                await finishCanceledTranscription(recoveredText: finalText)
            } else if isDeliveryAuthorized() {
                await finishClipboardOnlyCompletion()
            } else {
                saveTranscriptionAndPostCompletion()
            }
            return
        }
        stageTimings.add("typingCommitMs", since: typingCommitStarted)

        // The lease rechecks cancellation/reset before any paste/Return/command or
        // response. A Primary cohort paste may coexist with the current capture, but
        // its Return resolver still sees that capture owner at the final boundary.
        if shouldCancel() {
            vippLog.info("pipeline: delivery lease acquired but session was canceled → retain result without delivery")
            await finishCanceledTranscription(recoveredText: finalText)
            return
        }
        guard isDeliveryAuthorized() else {
            vippLog.notice("pipeline: DELIVERY REFUSED stale lineage after lease acquisition finalChars=\(finalText?.count ?? -1, privacy: .public) finalDigest=\(TranscriptionLineageDigest.make(finalText ?? ""), privacy: .public) \(jobIdentity.logDescription, privacy: .public)")
            saveTranscriptionAndPostCompletion()
            return
        }

        // Ordinary apps receive only authored speech/typing. Supported native
        // agent apps receive context; the local Codex hosts use compact links and
        // explicit remote-context recipients retain inline XML. Decide after the
        // queue wait: Primary uses the current app and Next its saved recipient,
        // never the source of a highlight or Primary's recording-start app.
        // This filters TEXT CONTENT only: no saved Primary input, focus, app-specific
        // paste, saved Primary destination or extra delivery. The immutable
        // archive retains the complete context; Won't paste is separate because
        // a later manual paste has no known recipient at completion time.
        let presentationStarted = ContinuousClock.now
        // Resolve only after the session's cancellation, retarget, and no-send
        // choices have settled. The Codex queue owns the final delivery exclusively.
        let directCodex: CodexRecordingRoute?
        if let explicitCodexSend {
            directCodex = explicitCodexSend.destination(await codexRoute())
        } else {
            directCodex = !skipPostProcessingNow && !assistant.isFollowUp && !recoversTypedDraft
                && outputForPasteTarget.outputMode == .paste && outputForPasteTarget.autoSendKey != .none
                && pasteTargetForDelivery.destination != .focusedDuringTranscription
                ? await codexRoute() : nil
        }
        let recipient = currentPromptRecipient()
        let includesSourceContext = directCodex != nil || outputForPasteTarget.outputMode == .paste
            && LiveContextPastePolicy.includesSourceContext(
                destination: pasteTargetForDelivery.destination,
                currentApplicationBundleIdentifier: recipient.bundleID,
                savedTargetBundleIdentifier: pasteTargetForDelivery.focusedInput?.bundleIdentifier
            )
        let presentationRecipient = explicitCodexSend != nil ? "com.openai.codex"
            : (pasteTargetForDelivery.destination.usesBaseCurrentInputDelivery
                ? recipient.bundleID : pasteTargetForDelivery.focusedInput?.bundleIdentifier)
        // Claude Chat/Cloud/SSH cannot read this Mac's archive. The bounded worker
        // reads only this pane's visible Environment card, never transcript text,
        // and grants no insertion/Send authority. No startup scan or polling.
        var claudeLocalCodeConfirmed = false
        if directCodex == nil && includesSourceContext && !skipPostProcessingNow && !assistant.isFollowUp,
           presentationRecipient == ClaudePromptEnvironment.bundleIdentifier {
            claudeLocalCodeConfirmed = await localClaudePrompt(recipient, pasteTargetForDelivery)
        }
        let usesCompactPrompt = directCodex != nil || includesSourceContext && !skipPostProcessingNow && !assistant.isFollowUp
            && AgentFlowPromptPreview.supportsLocalFilePrompt(bundleID: presentationRecipient,
                bundleURL: recipient.bundleURL, claudeLocalCodeConfirmed: claudeLocalCodeConfirmed)
        await attachLiveSelectionsToFinalText(
            includeSourceContext: includesSourceContext,
            includeReadableOpening: LiveContextPastePolicy.includesReadableOpening(
                recipientBundleIdentifier: presentationRecipient),
            presentation: contextPresentation,
            compactArchive: usesCompactPrompt ? archivedPrompt : nil
        )
        if shouldCancel() {
            await finishCanceledTranscription(recoveredText: finalText)
            return
        }
        guard isDeliveryAuthorized() else {
            saveTranscriptionAndPostCompletion()
            return
        }
        // Recipient classification plus compact/styled text assembly.
        stageTimings.add("presentationMs", since: presentationStarted)
        if recoversTypedDraft {
            onFailureCopyText?(usesCompactPrompt ? (compactPromptText ?? completePromptText ?? finalText ?? "")
                : (finalText ?? failureCopyText ?? ""))
        }
        guard let completedText = finalText,
              !completedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            // Opening and finishing an empty typing session is a no-op, not an
            // empty paste followed by an accidental Return in the current app.
            saveTranscriptionAndPostCompletion()
            return
        }
        if usesCompactPrompt && compactPromptText == nil {
            let fullText = completePromptText ?? completedText
            let copied = directCodex != nil && copyCompletedText(fullText)
            saveTranscriptionAndPostCompletion()
            await onDismiss()
            NotificationManager.shared.showNotification(
                title: copied ? "Couldn’t save the prompt file · full text copied" : "Couldn’t save the prompt file — full text saved in History",
                type: .error, copyText: fullText)
            return
        }
        if let directCodex, let compactPromptText {
            guard isDeliveryAuthorized(), !shouldCancel() else {
                await finishCanceledTranscription(recoveredText: finalText)
                return
            }
            guard explicitCodexSend?.claim() != false else {
                saveTranscriptionAndPostCompletion()
                await onDismiss()
                return
            }
            let result = await deliverCodex(directCodex, compactPromptText, copyCompletedText)
            let identified = directCodex != .unavailable && directCodex != .detecting
            vippLog.info("Codex delivery identified=\(identified, privacy: .public) queued=\(result.queued, privacy: .public) copied=\(result.copied, privacy: .public) \(jobIdentity.logDescription, privacy: .public)")
            if !result.queued {
                transcription.preservesOriginalAudioForRecovery = true
                let reason = identified ? "Couldn’t send to the Codex chat" : "Couldn’t identify the Codex chat"
                NotificationManager.shared.showNotification(
                    title: reason + (result.copied ? " · prompt copied" : " · prompt saved in History"),
                    type: .error, copyText: compactPromptText)
            } else if !result.copied {
                NotificationManager.shared.showNotification(title: "Queued in Codex · couldn’t copy the prompt",
                                                           type: .error, copyText: compactPromptText)
            }
            saveTranscriptionAndPostCompletion()
            await onDismiss()
            return
        }
        if let providerFinishedAt {
            stageTimings.add("totalMs", since: providerFinishedAt)
        }
        // Numeric local-stage receipt (milliseconds plus job lineage only). It lands
        // immediately before the delivery boundary so a trace can assign the
        // post-provider remainder to real stages instead of one opaque interval.
        vippLog.info("pipeline: local stages \(stageTimings.description, privacy: .public) \(jobIdentity.logDescription, privacy: .public)")
        vippLog.info("pipeline: captured context paste included=\(includesSourceContext, privacy: .public) destination=\(String(describing: pasteTargetForDelivery.destination), privacy: .public)")
        vippLog.info("pipeline: about to DELIVER finalChars=\(finalText?.count ?? -1, privacy: .public) finalDigest=\(TranscriptionLineageDigest.make(finalText ?? ""), privacy: .public) outputMode=\(String(describing: outputForPasteTarget.outputMode), privacy: .public) targetAutoSend=\(outputForPasteTarget.autoSendKey.rawValue, privacy: .public) autoSendDisposition=\(String(describing: autoSendDispositionNow), privacy: .public) queuedPrimaryDecision=deferredUntilReturnBoundary leasePolicy=\(String(describing: deliveryLeasePolicy), privacy: .public) destination=\(String(describing: pasteTargetForDelivery.destination), privacy: .public) skip=\(skipPostProcessingNow, privacy: .public) \(jobIdentity.logDescription, privacy: .public)")
        await delivery.deliver(
            TranscriptionDelivery.Request(
                transcription: transcription,
                text: usesCompactPrompt ? compactPromptText : finalText,
                output: outputForPasteTarget,
                responseConfig: responseConfig,
                responseError: responseError,
                isAssistantFollowUp: assistant.isFollowUp,
                pasteTarget: pasteTargetForDelivery, // Resolve at delivery, not pipeline start, so Next Track can change the pending session's destination while transcription or enhancement is still loading.
                resolveQueuedPrimaryAutoSend: { key in
                    resolveQueuedPrimaryAutoSend(
                        key,
                        outputForPasteTarget.outputMode,
                        pasteTargetForDelivery.destination
                    )
                },
                onQueuedPrimaryAutoSendIssued: onQueuedPrimaryAutoSendIssued,
                // VIPP (skip-mode-processing): pass the resolved one-shot flag so delivery
                // can make the raw-paste guarantee at the routing point itself (belt-and-
                // braces on top of the already-forced .paste output above).
                skipPostProcessing: skipPostProcessingNow,
                recoversTypedDraft: recoversTypedDraft,
                hasCapturedAudio: hasCapturedAudio
            ),
            actions: TranscriptionDelivery.Actions(
                setState: onStateChange,
                dismiss: onDismiss,
                sendFollowUp: assistant.sendFollowUp,
                showResponse: assistant.showResponse,
                failResponse: assistant.failResponse
            )
        )

        vippLog.info("pipeline: delivery RETURNED finalChars=\(finalText?.count ?? -1, privacy: .public) finalDigest=\(TranscriptionLineageDigest.make(finalText ?? ""), privacy: .public) \(jobIdentity.logDescription, privacy: .public)")

        saveTranscriptionAndPostCompletion()
    }

    private func metadata(for mode: ModeConfig?) -> (id: UUID?, name: String?, emoji: String?) {
        guard let mode, mode.isEnabled else {
            return (nil, nil, nil)
        }

        return (mode.id, mode.name, mode.icon.value)
    }
}

/// Privacy-safe numeric stage timing for one finish. Only stage names and elapsed
/// milliseconds are rendered, so the receipt can enter the allowlisted delivery
/// trace without carrying text, paths or identities beyond the job lineage the
/// caller already logs. Elapsed intervals include scheduling and awaited work;
/// they are not CPU measurements.
struct PipelineStageTimings: CustomStringConvertible {
    private(set) var stages: [(name: String, milliseconds: Double)] = []

    mutating func add(_ name: String, since start: ContinuousClock.Instant) {
        stages.append((name, Self.milliseconds(from: start, to: ContinuousClock.now)))
    }

    static func milliseconds(from start: ContinuousClock.Instant,
                             to end: ContinuousClock.Instant) -> Double {
        let elapsed = start.duration(to: end).components
        return Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15
    }

    var description: String {
        stages.map { "\($0.name)=\(String(format: "%.1f", $0.milliseconds))" }
            .joined(separator: " ")
    }
}
