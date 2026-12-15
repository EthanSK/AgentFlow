import Foundation
import os

/// Encapsulates a single recording-to-transcription lifecycle (streaming or file-based).
@MainActor
protocol TranscriptionSession: AnyObject {
    /// Prepares the session. Returns an audio chunk callback for streaming, or nil for file-based.
    func prepare(configuration: TranscriptionRuntimeConfiguration) async throws -> ((Data) -> Void)?

    /// Gives a stopped recording a chance to begin provider finalization before
    /// its serial post-processing/delivery turn. File/local sessions deliberately
    /// remain serialized; a realtime cloud session may close its own socket now
    /// while the immutable job identity preserves FIFO delivery later.
    func beginFinalization(audioURL: URL, hasCapturedContext: Bool)

    /// Called after recording stops. Returns the final transcribed text.
    func transcribe(audioURL: URL) async throws -> String

    /// Cancel the session and clean up resources.
    func cancel()

    /// This recording's own authored activity (typing, an accepted selection or
    /// screenshot). Only the optional GPT Live silence sleep listens: activity keeps its
    /// network stream awake. It is a presentation-free hint, never a delivery, commit,
    /// destination, or capture decision. Declared here so fakes can observe it.
    func noteSessionActivity()
}

extension TranscriptionSession {
    func beginFinalization(audioURL _: URL, hasCapturedContext _: Bool) {}
    func noteSessionActivity() {}
}

/// One stopped recording, one place in the delivery queue. Ethan's “Re-transcribe”
/// replaces only the speech request. An old server may still reply after cancel,
/// so only the current attempt may finish the pipeline's single await.
@MainActor
final class RecordingTranscriptionAttempts {
    typealias FileRequest = @MainActor (URL, TranscriptionRuntimeConfiguration) async throws -> String
    let id = UUID()
    let audioURL: URL
    private(set) var configuration: TranscriptionRuntimeConfiguration
    private(set) var isOpen = true
    private var original: TranscriptionSession?
    private let fileRequest: FileRequest
    private var generation = 0
    private var worker: Task<Void, Never>?
    private var usingLocalEngine = false
    private var cancellationRequested = false
    private var waiter: CheckedContinuation<String, Error>?
    private let isCurrent: @MainActor () -> Bool
    private let didChange: @MainActor () -> Void

    init(audioURL: URL, configuration: TranscriptionRuntimeConfiguration,
         original: TranscriptionSession?, isCurrent: @escaping @MainActor () -> Bool,
         didChange: @escaping @MainActor () -> Void, fileRequest: @escaping FileRequest) {
        self.audioURL = audioURL
        self.configuration = configuration
        self.original = original
        self.isCurrent = isCurrent
        self.didChange = didChange
        self.fileRequest = fileRequest
    }

    func replace(with choice: TranscriptionRuntimeConfiguration, expectedGeneration: Int) -> Bool {
        guard isOpen, !cancellationRequested, isCurrent(), expectedGeneration == generation,
              choice.model.name != configuration.model.name else { return false }
        generation += 1
        configuration = choice
        let retiring = original
        original = nil
        worker?.cancel()
        retiring?.cancel()
        // Shared local decoders must finish unwinding before reusing their resources.
        // A stalled remote provider must never hold the replacement hostage.
        if !usingLocalEngine { launchIfReady() }
        didChange()
        return true
    }

    var revision: Int { generation }

    func result() async throws -> String {
        guard isOpen, waiter == nil, !Task.isCancelled else { throw CancellationError() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiter = continuation
                launchIfReady()
            }
        } onCancel: {
            Task { @MainActor in self.cancel() }
        }
    }

    func cancel() {
        guard isOpen, !cancellationRequested else { return }
        cancellationRequested = true
        worker?.cancel()
        original?.cancel()
        // A reset drains this queue before starting another local decode. Do
        // not release that barrier while Whisper or FluidAudio is still active.
        if !usingLocalEngine { finish(.failure(CancellationError())) }
    }

    private func launchIfReady() {
        guard isOpen, waiter != nil else { return } // Queued behind another card.
        usingLocalEngine = [.whisper, .nativeApple, .fluidAudio].contains(configuration.model.provider)
        worker = Task { @MainActor [weak self, generation, configuration, original, audioURL, fileRequest, usingLocalEngine] in
            let outcome: Result<String, Error>
            do {
                try Task.checkCancellation()
                if let original {
                    outcome = .success(try await original.transcribe(audioURL: audioURL))
                } else {
                    outcome = .success(try await fileRequest(audioURL, configuration))
                }
            } catch { outcome = .failure(error) }
            guard let self, self.isOpen else { return }
            // A retired network reply may arrive while a *different* local
            // request is running. Only that local worker can release its slot.
            guard self.generation == generation || usingLocalEngine else { return }
            if self.cancellationRequested { self.finish(.failure(CancellationError())); return }
            guard self.generation == generation else { self.launchIfReady(); return }
            self.finish(outcome)
        }
    }

    private func finish(_ outcome: Result<String, Error>) {
        isOpen = false
        worker = nil
        original = nil
        let continuation = waiter
        waiter = nil
        didChange()
        continuation?.resume(with: outcome)
    }
}

/// Owns exactly one asynchronous final result for exactly one recorded file.
///
/// Rapid recording overlap is safe only when "finish provider A now" and "deliver
/// A in FIFO order later" are separate decisions. This one-shot binding lets a
/// realtime socket close promptly without allowing another recording, audio URL,
/// or later call to replace the result awaited by A's pipeline.
@MainActor
final class TranscriptionFinalizationTask {
    enum FinalizationError: Error, LocalizedError, Equatable {
        case audioIdentityMismatch(expected: String, received: String)

        var errorDescription: String? {
            switch self {
            case .audioIdentityMismatch(let expected, let received):
                return "Streaming finalization audio changed from \(expected) to \(received)."
            }
        }
    }

    typealias Operation = @MainActor (URL) async throws -> String

    private(set) var audioURL: URL?
    private(set) var task: Task<String, Error>?

    @discardableResult
    func begin(audioURL: URL, operation: @escaping Operation) -> Bool {
        let normalizedURL = audioURL.standardizedFileURL
        guard task == nil else {
            return false
        }

        self.audioURL = normalizedURL
        task = Task { @MainActor in
            try Task.checkCancellation()
            let result = try await operation(normalizedURL)
            try Task.checkCancellation()
            return result
        }
        return true
    }

    func value(audioURL: URL, operation: @escaping Operation) async throws -> String {
        let normalizedURL = audioURL.standardizedFileURL
        if task == nil {
            begin(audioURL: normalizedURL, operation: operation)
        }

        guard self.audioURL == normalizedURL, let task else {
            throw FinalizationError.audioIdentityMismatch(
                expected: self.audioURL?.lastPathComponent ?? "unbound",
                received: normalizedURL.lastPathComponent
            )
        }
        return try await task.value
    }

    func cancel() {
        task?.cancel()
    }
}

/// A streaming provider has not produced a deliverable final merely because its
/// commit request returned. In particular, Soniox can acknowledge a very short
/// or still-speaking stop with an empty committed event even though the complete
/// recording file contains speech. Treat that as a request for the existing batch
/// fallback, never as text to send through Primary or either Next-button route.
enum StreamingFinalTextDisposition: Equatable {
    case deliver(String)
    case useBatchFallback

    static func resolve(_ text: String, audioWasComplete: Bool = true, hasAuthoritativeEmptyTranscript: Bool = false) -> Self {
        guard audioWasComplete else { return .useBatchFallback }
        if hasAuthoritativeEmptyTranscript { return .deliver(text) }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? .useBatchFallback
            : .deliver(text)
    }
}

// MARK: - File-Based Session

/// File-based session: records to file, uploads after stop.
@MainActor
final class FileTranscriptionSession: TranscriptionSession {
    private let service: TranscriptionService
    private var model: (any TranscriptionModel)?
    private var context: TranscriptionRequestContext = .currentDefaults

    init(service: TranscriptionService) {
        self.service = service
    }

    func prepare(configuration: TranscriptionRuntimeConfiguration) async throws -> ((Data) -> Void)? {
        self.model = configuration.model
        self.context = configuration.requestContext
        return nil
    }

    func transcribe(audioURL: URL) async throws -> String {
        guard let model = model else {
            throw VoiceInkEngineError.transcriptionFailed
        }
        return try await service.transcribe(audioURL: audioURL, model: model, context: context)
    }

    func cancel() {
        // No-op for file-based transcription
    }
}

// MARK: - Streaming Session

/// Streaming session with automatic fallback to file-based upload on failure.
@MainActor
final class StreamingTranscriptionSession: TranscriptionSession {
    private let streamingService: StreamingTranscriptionService
    private let fallbackService: TranscriptionService
    private let finalization = TranscriptionFinalizationTask()
    private var model: (any TranscriptionModel)?
    private var context: TranscriptionRequestContext = .currentDefaults
    private var streamingFailed = false
    private var eagerlyFinalizesAfterStop = false
    private var startupTask: Task<Void, Never>?
    private var startupTaskID: UUID?
    private let onRealtimeStartupFailure: (@MainActor () -> Void)?
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "StreamingTranscriptionSession")

    init(streamingService: StreamingTranscriptionService, fallbackService: TranscriptionService,
         onRealtimeStartupFailure: (@MainActor () -> Void)? = nil) {
        self.streamingService = streamingService
        self.fallbackService = fallbackService
        self.onRealtimeStartupFailure = onRealtimeStartupFailure
    }

    func prepare(configuration: TranscriptionRuntimeConfiguration) async throws -> ((Data) -> Void)? {
        let model = configuration.model
        let context = configuration.requestContext

        self.model = model
        self.context = context
        // AssemblyAI limits concurrent realtime sockets, while OpenAI must commit the
        // exact live audio turn before a later recorder can make its own partials look
        // current. Both therefore close promptly at stop instead of waiting behind an
        // older job's formatting, enhancement, or destination delivery. The immutable
        // finalization task still preserves FIFO delivery and exact audio identity.
        eagerlyFinalizesAfterStop = model.provider == .assemblyAI || model.provider == .openAI
            || (model.provider == .gemini && GeminiTranscribeConfiguration.isLive(model.name))
        logger.notice("Streaming session prepare model=\(model.displayName, privacy: .public)")

        // Return callback immediately; WebSocket connects in background
        let service = streamingService
        let callback: (Data) -> Void = { [weak service] data in
            service?.sendAudioChunk(data)
        }

        startupTask?.cancel()
        let taskID = UUID()
        startupTaskID = taskID
        startupTask = Task { [weak self] in
            guard let self = self else { return }
            defer {
                if self.startupTaskID == taskID {
                    self.startupTask = nil
                    self.startupTaskID = nil
                }
            }
            guard !Task.isCancelled else { return }

            do {
                let start = Date()
                try await self.streamingService.startStreaming(model: model, context: context)
                guard !Task.isCancelled else {
                    self.streamingService.cancel()
                    return
                }
                self.logger.notice("Streaming session connected model=\(model.displayName, privacy: .public) elapsed=\(Date().timeIntervalSince(start), format: .fixed(precision: 3), privacy: .public)s")
            } catch is CancellationError {
                self.streamingService.cancel()
            } catch {
                guard !Task.isCancelled else { return }
                let desc = error.localizedDescription
                self.logger.error("❌ Failed to start streaming, will fall back to batch: \(desc, privacy: .public)")
                self.streamingFailed = true
                // prepare returns before the network connects. Report its later failure
                // through the same session-owned warning as synchronous preparation;
                // recording and its complete-WAV fallback must remain independent.
                // Found by Claude Opus 5.5. Fixed by GPT-6.1 Sol.
                self.onRealtimeStartupFailure?()
            }
        }

        return callback
    }

    func beginFinalization(audioURL: URL, hasCapturedContext: Bool) {
        guard eagerlyFinalizesAfterStop else { return }
        let didBegin = finalization.begin(audioURL: audioURL) { [weak self] boundAudioURL in
            guard let self else {
                throw VoiceInkEngineError.transcriptionFailed
            }
            return try await self.performTranscription(audioURL: boundAudioURL, hasCapturedContext: hasCapturedContext)
        }
        if didBegin {
            logger.notice("Streaming finalization started at recording stop file=\(audioURL.lastPathComponent, privacy: .public)")
        }
    }

    func transcribe(audioURL: URL) async throws -> String {
        try await finalization.value(audioURL: audioURL) { [weak self] boundAudioURL in
            guard let self else {
                throw VoiceInkEngineError.transcriptionFailed
            }
            return try await self.performTranscription(audioURL: boundAudioURL, hasCapturedContext: true)
        }
    }

    private func performTranscription(audioURL: URL, hasCapturedContext: Bool) async throws -> String {
        guard let model = model else {
            throw VoiceInkEngineError.transcriptionFailed
        }

        // A very short recording can stop before the background WebSocket handshake
        // finishes. Await that exact session's startup result before deciding whether
        // to commit or use its completed WAV fallback; otherwise `notConnected` races
        // a connection that was about to become usable.
        if let startupTask {
            await startupTask.value
        }
        try Task.checkCancellation()

        var useShortEmptyFallback = false
        if !streamingFailed {
            do {
                let start = Date()
                logger.notice("Streaming stop/transcribe started model=\(model.displayName, privacy: .public)")
                let text = try await streamingService.stopAndGetFinalText()
                switch StreamingFinalTextDisposition.resolve(
                    text,
                    audioWasComplete: streamingService.audioWasComplete,
                    hasAuthoritativeEmptyTranscript: streamingService.hasAuthoritativeEmptyTranscript
                ) {
                case .deliver(let finalText):
                    logger.notice("Streaming transcript received elapsed=\(Date().timeIntervalSince(start), format: .fixed(precision: 3), privacy: .public)s chars=\(finalText.count, privacy: .public)")
                    return finalText
                case .useBatchFallback:
                    // Realtime partials are HUD preview only. An empty commit must
                    // not become a blank paste or skip the user's configured Return;
                    // finish the same audio through the normal provider first.
                    useShortEmptyFallback = model.provider == .openAI
                        && model.name == OpenAITranscriptionConfiguration.liveModelName
                        && streamingService.completedEmptyWithoutPartials && !hasCapturedContext
                    logger.warning("Streaming finalized without usable text; falling back to completed-file transcription")
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                logger.error("❌ Streaming failed, falling back to batch: \(error, privacy: .public)")
                streamingService.cancel()
            }
        } else {
            streamingService.cancel()
        }

        try Task.checkCancellation()
        // This is an additional billable completed-audio request, not a prompt-quality retry.
        // Keep it bounded to the same immutable audio/context; never loop through prompts
        // until one produces plausible text. Empty speech and transport failure need separate
        // evaluation: .agents/skills/learnings/references/openai-transcription-quality.md.
        let fallbackStart = Date()
        logger.notice("Using batch fallback for \(model.displayName, privacy: .public) file=\(audioURL.lastPathComponent, privacy: .public)")
        let text: String
        if useShortEmptyFallback {
            // Give a clean empty dictation one chance to recover missed speech.
            // The OpenAI upload cooperates with task cancellation. A deadline
            // releases the queue and takes the existing History/retry error path.
            text = try await Self.finishEmptyRealtimeFallback {
                try await self.fallbackService.transcribe(audioURL: audioURL, model: model, context: self.context)
            }
        } else {
            text = try await fallbackService.transcribe(audioURL: audioURL, model: model, context: context)
        }
        try Task.checkCancellation()
        logger.notice("Batch fallback completed elapsed=\(Date().timeIntervalSince(fallbackStart), format: .fixed(precision: 3), privacy: .public)s chars=\(text.count, privacy: .public)")
        return text
    }

    static func finishEmptyRealtimeFallback(
        limit: Duration = .seconds(10),
        operation: @escaping @MainActor @Sendable () async throws -> String
    ) async throws -> String {
        try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(for: limit)
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else { throw CancellationError() }
            return result
        }
    }

    func cancel() {
        finalization.cancel()
        startupTask?.cancel()
        startupTask = nil
        startupTaskID = nil
        streamingService.cancel()
    }

    func noteSessionActivity() {
        streamingService.noteSessionActivity()
    }
}
