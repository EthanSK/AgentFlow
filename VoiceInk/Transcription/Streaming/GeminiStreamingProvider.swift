import Foundation
import SwiftData

/// One manual Gemini speech turn per recording. Only acknowledged final text leaves
/// this adapter as a commit; interim literal commands stay in the recorder HUD. — GPT-6.1 Sol
final class GeminiStreamingProvider: ContextualStreamingTranscriptionProvider {
    private var socket: URLSessionWebSocketTask?
    private var session: URLSession?
    private var receiver: Task<Void, Never>?
    private let modelContext: ModelContext
    private let stateLock = NSLock()
    private var didCommit = false
    private var didFinish = false
    private var accumulator = GeminiTranscriptAccumulator(style: .verbatim)
    private let continuation: AsyncStream<StreamingTranscriptionEvent>.Continuation
    let transcriptionEvents: AsyncStream<StreamingTranscriptionEvent>
    var acceptsEmptyFinalTranscript: Bool { true }

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
        (transcriptionEvents, continuation) = AsyncStream.makeStream(of: StreamingTranscriptionEvent.self)
    }

    deinit {
        receiver?.cancel()
        socket?.cancel(with: .normalClosure, reason: nil)
        session?.invalidateAndCancel()
        continuation.finish()
    }

    func connect(model: any TranscriptionModel, language: String?, context: TranscriptionRequestContext) async throws {
        guard GeminiTranscribeConfiguration.isLive(model.name),
              let style = GeminiTranscribeConfiguration.style(for: model.name) else {
            throw StreamingTranscriptionError.notConnected
        }
        guard let key = APIKeyManager.shared.getAPIKey(forProvider: "Gemini"), !key.isEmpty else {
            throw StreamingTranscriptionError.missingAPIKey
        }
        accumulator = GeminiTranscriptAccumulator(style: style)
        // A header keeps the user's saved key out of URL/error descriptions and logs.
        var request = URLRequest(url: URL(string: "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent")!)
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        request.timeoutInterval = 15
        let session = URLSession(configuration: .ephemeral)
        let socket = session.webSocketTask(with: request)
        self.session = session
        self.socket = socket
        socket.resume()
        do {
            try await send(GeminiTranscribeConfiguration.setup(
                style: style, language: language,
                vocabulary: context.customVocabulary(orLiveFetch: vocabulary)
            ))
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    while true {
                        let message = try await Self.receive(from: socket)
                        if message["error"] != nil { throw StreamingTranscriptionError.serverError("Gemini rejected transcription setup") }
                        if message["setupComplete"] != nil { return }
                    }
                }
                group.addTask {
                    try await Task.sleep(for: .seconds(15))
                    socket.cancel(with: .goingAway, reason: nil)
                    throw StreamingTranscriptionError.timeout
                }
                defer { group.cancelAll() }
                _ = try await group.next()
            }
            try await send(["realtimeInput": ["activityStart": [:]]])
            continuation.yield(.sessionStarted)
            receiver = Task { [weak self] in await self?.receiveLoop(socket) }
        } catch {
            await disconnect()
            throw error
        }
    }

    func sendAudioChunk(_ data: Data) async throws {
        // Recorder PCM already matches Gemini's 16 kHz mono PCM16 format.
        try await send(["realtimeInput": ["audio": [
            "data": data.base64EncodedString(), "mimeType": "audio/pcm;rate=16000"
        ]]])
    }

    func commit() async throws {
        stateLock.withLock { didCommit = true }
        try await send(["realtimeInput": ["activityEnd": [:]]])
    }

    func disconnect() async {
        receiver?.cancel()
        receiver = nil
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        session?.invalidateAndCancel()
        session = nil
        continuation.finish()
    }

    private func receiveLoop(_ socket: URLSessionWebSocketTask) async {
        do {
            while !Task.isCancelled {
                let message = try await Self.receive(from: socket)
                if message["error"] != nil || message["goAway"] != nil {
                    throw StreamingTranscriptionError.serverError("Gemini transcription session ended before its final result")
                }
                guard let content = message["serverContent"] as? [String: Any] else { continue }
                if let preview = accumulator.receive(content) { continuation.yield(.partial(text: preview)) }
                if let final = accumulator.completedText(in: content),
                   stateLock.withLock({ didCommit && !didFinish }) {
                    stateLock.withLock { didFinish = true }
                    continuation.yield(.committed(text: final))
                    return
                }
                if content["generationComplete"] as? Bool == true || content["turnComplete"] as? Bool == true {
                    // A completion marker without an authoritative transcript is not a
                    // deletion. Refuse it so the saved WAV takes the same-style fallback.
                    throw StreamingTranscriptionError.serverError("Gemini completed without a transcript")
                }
            }
        } catch {
            guard !Task.isCancelled else { return }
            continuation.yield(.error(StreamingTranscriptionError.connectionFailed("Gemini transcription connection ended")))
        }
    }

    private func send(_ object: [String: Any]) async throws {
        guard let socket else { throw StreamingTranscriptionError.notConnected }
        let data = try JSONSerialization.data(withJSONObject: object)
        try await socket.send(.string(String(decoding: data, as: UTF8.self)))
    }

    private static func receive(from socket: URLSessionWebSocketTask) async throws -> [String: Any] {
        let message = try await socket.receive()
        let data: Data
        switch message {
        case .data(let bytes): data = bytes
        case .string(let string): data = Data(string.utf8)
        @unknown default: throw CloudTranscriptionError.noTranscriptionReturned
        }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CloudTranscriptionError.noTranscriptionReturned
        }
        return object
    }

    private func vocabulary() -> [String] {
        let words = (try? modelContext.fetch(FetchDescriptor<VocabularyWord>(sortBy: [SortDescriptor(\.word)]))) ?? []
        return GeminiTranscribeConfiguration.vocabulary(words.map(\.word))
    }
}
