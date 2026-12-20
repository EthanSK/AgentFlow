// Dedicated speech request and final-result contracts; no live credentials or audio. — GPT-6.1 Sol
import Foundation
import SwiftData
import Testing
@testable import VoiceInkPlusPlus

struct GeminiTranscribeTests {
    @Test func catalogOffersOnlyLiveStylesAndGemini25() throws {
        let models = GeminiProvider().models
        let speech = models.filter { GeminiTranscribeConfiguration.style(for: $0.name) != nil }
        #expect(models.map(\.name) == [
            "gemini-transcribe-live-1-smart", "gemini-transcribe-live-1-verbatim",
            "gemini-2.5-pro", "gemini-2.5-flash"
        ])
        #expect(models.map(\.selectionLabel) == [
            "Gemini Transcribe Live 1 (Smart)", "Gemini Transcribe Live 1 (Verbatim)",
            "Gemini 2.5 Pro", "Gemini 2.5 Flash"
        ])
        #expect(speech.count == 2 && speech.allSatisfy(\.supportsStreaming))
        #expect(models.contains { $0.name == "gemini-2.5-flash" && !$0.supportsStreaming })
        for model in speech {
            #expect(model.supportedLanguages["en-GB"] == "English (UK)")
            #expect(model.supportedLanguages["auto"] != nil)
            #expect(TranscriptionLanguageSupport.supportsHints(for: model))
            #expect(TranscriptionLanguageSupport.validLanguageOrFallback("en", for: model) == "en-GB")
        }
        let legacy = try #require(models.first { $0.name == "gemini-2.5-flash" })
        #expect(!TranscriptionLanguageSupport.supportsHints(for: legacy))
        #expect(GeminiTranscribeConfiguration.style(for: "gemini-2.5-flash") == nil)
        #expect(GeminiTranscribeConfiguration.style(for: "gemini-transcribe-live-1-imaginary") == nil)
    }

    @Test func liveSetupUsesManualStopAndOnlySpeechHints() throws {
        let root = GeminiTranscribeConfiguration.setup(style: .smart, language: "en-GB", vocabulary: [" Codex ", "codex", "Agent Flow"])
        let setup = try #require(root["setup"] as? [String: Any])
        #expect(setup["model"] as? String == "models/gemini-transcribe-live-1")
        let transcription = try #require(setup["inputAudioTranscription"] as? [String: Any])
        #expect(transcription["mode"] as? String == "SMART")
        #expect(transcription["languageCodes"] as? [String] == ["en-GB"])
        #expect(transcription["customVocabulary"] as? [String] == ["Codex", "Agent Flow"])
        #expect(transcription["sourceText"] == nil && transcription["source_text"] == nil)
        #expect(setup["systemInstruction"] == nil)
        let realtime = try #require(setup["realtimeInputConfig"] as? [String: Any])
        let vad = try #require(realtime["automaticActivityDetection"] as? [String: Any])
        #expect(vad["disabled"] as? Bool == true)
    }

    @Test func fileFallbackPreservesStyleLanguageAndVocabulary() throws {
        for style in GeminiTranscribeConfiguration.Style.allCases {
            let root = GeminiTranscribeConfiguration.fileRequest(audio: Data([1, 2]), style: style, language: "en-GB", vocabulary: ["Codex"])
            #expect(root["model"] as? String == "gemini-transcribe-1")
            #expect(root["store"] as? Bool == false)
            let generation = try #require(root["generation_config"] as? [String: Any])
            let transcription = try #require(generation["transcription_config"] as? [String: Any])
            #expect(transcription["mode"] as? String == style.rawValue.lowercased())
            #expect(transcription["language_codes"] as? [String] == ["en-GB"])
            #expect(transcription["custom_vocabulary"] as? [String] == ["Codex"])
            #expect(transcription["source_text"] == nil)
        }
    }

    @Test func automaticAndLegacyLanguageHintsUsePublishedLocales() {
        #expect(GeminiTranscribeConfiguration.languageCodes("auto").isEmpty)
        #expect(GeminiTranscribeConfiguration.languageCodes(nil).isEmpty)
        #expect(GeminiTranscribeConfiguration.languageCodes("en") == ["en-GB"])
        #expect(GeminiTranscribeConfiguration.languageCodes("en-US") == ["en-US"])
        #expect(GeminiTranscribeConfiguration.languageCodes("fr") == ["fr-FR"])
        #expect(GeminiTranscribeConfiguration.languageCodes("invalid").isEmpty)
    }

    @Test func vocabularyIsDeduplicatedAndCappedAtProviderLimit() {
        let terms = [" ", "Agent Flow", "agent flow", "multi\nline"] + (0..<1_100).map { "word\($0)" }
        let selected = GeminiTranscribeConfiguration.vocabulary(terms)
        #expect(selected.count == 1_000)
        #expect(selected.first == "Agent Flow")
        #expect(!selected.contains("multi\nline"))
    }

    @Test @MainActor func geminiLiveStylesPreserveSpeechTimingAroundLateContext() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for style in GeminiTranscribeConfiguration.Style.allCases {
            let session = RecordingSession()
            var decoder = GeminiTranscriptAccumulator(style: style)
            // Replay Gemini previews through the recorder's normal callback boundary.
            // The dates are arrival times, never provider word offsets. — GPT-6.3 Astra
            for (index, text) in ["first", "first second", "first second third"].enumerated() {
                let update = decoder.receive(["interimInputTranscription": ["text": text]])
                let preview = try #require(update)
                session.recordSpeechActivity(preview, at: start.addingTimeInterval(Double(index)))
                session.partialTranscript = preview
            }
            let shot = try #require(LiveSelectionReference(screenshotURL: URL(fileURLWithPath: "/tmp/later.png")))
            let selection = try #require(LiveSelectionReference("earlier highlight"))
            session.recordLiveSelection(shot.timed(at: start.addingTimeInterval(1.5)))
            session.recordLiveSelection(selection.timed(at: start.addingTimeInterval(0.5)))
            session.endLiveSelectionCapture(at: start.addingTimeInterval(3))

            // Smart replaces the document. Verbatim appends completed segments.
            _ = decoder.receive(["inputTranscription": ["text": "first second"]])
            let last = style == .smart ? "first second third" : "third"
            _ = decoder.receive(["inputTranscription": ["text": last]])
            let final = try #require(decoder.completedText(in: ["generationComplete": true]))
            let xml = LiveSelectionReference.interleaving(session.liveSelectionReferencesForDelivery,
                                                          with: final, includeTiming: true)
            let events = AgentFlowPromptViewer.events(xml)
            #expect(events.map(\.tag) == ["speech", "codex_selection", "speech", "local_screenshot", "speech"])
            let speech = events.filter { $0.tag == "speech" }
            #expect(speech.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) } == ["first", "second", "third"])
            let times = ["1800000000.000", "1800000001.000", "1800000002.000"]
            #expect(speech.compactMap { $0.attributes["start_at"] } == times)
            #expect(speech.compactMap { $0.attributes["end_at"] } == times)
            #expect(speech.allSatisfy {
                $0.attributes["timing"] == "approximate" && $0.attributes["timing_basis"] == "transcript_updates"
            })
        }
    }

    @Test func smartFinalReplacesEarlierTextAndInterimNeverBecomesFinal() {
        var accumulator = GeminiTranscriptAccumulator(style: .smart)
        #expect(accumulator.receive(["interimInputTranscription": ["text": "delete the paragraph"]]) == "delete the paragraph")
        #expect(accumulator.completedText(in: ["generationComplete": true]) == nil)
        _ = accumulator.receive(["inputTranscription": ["text": "first paragraph\n\nsecond paragraph"]])
        _ = accumulator.receive(["inputTranscription": ["text": "first paragraph"]])
        #expect(accumulator.completedText(in: ["generationComplete": true]) == "first paragraph")
        #expect(accumulator.completedText(in: ["turnComplete": true]) == "first paragraph")
    }

    @Test func smartUnsetTextIsARealDeletionAndNewRecordingStartsEmpty() {
        var accumulator = GeminiTranscriptAccumulator(style: .smart)
        _ = accumulator.receive(["inputTranscription": ["text": "earlier words"]])
        _ = accumulator.receive(["inputTranscription": [:]])
        #expect(accumulator.completedText(in: ["generationComplete": true]) == "")
        #expect(GeminiTranscriptAccumulator(style: .smart).completedText(in: ["generationComplete": true]) == nil)
    }

    @Test func verbatimFinalsAppendAndUnacknowledgedTextStaysUnfinished() {
        var accumulator = GeminiTranscriptAccumulator(style: .verbatim)
        _ = accumulator.receive(["inputTranscription": ["text": "first"]])
        _ = accumulator.receive(["inputTranscription": ["text": "second"]])
        #expect(accumulator.completedText(in: [:]) == nil)
        #expect(accumulator.completedText(in: ["generationComplete": true]) == "first second")
    }

    @Test func acknowledgedDeletionNeverRetriesAndIncompleteAudioStillFallsBack() {
        #expect(StreamingFinalTextDisposition.resolve("", hasAuthoritativeEmptyTranscript: true) == .deliver(""))
        #expect(StreamingFinalTextDisposition.resolve("") == .useBatchFallback)
        #expect(StreamingFinalTextDisposition.resolve("", audioWasComplete: false, hasAuthoritativeEmptyTranscript: true) == .useBatchFallback)
    }

    @Test func observedCompletedResponseUsesModelOutputSteps() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/observed-gemini-transcribe-1.json")
        let fixture = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let data = try JSONSerialization.data(withJSONObject: #require(fixture["fileResponse"]))
        #expect(try GeminiCompletedAudioTranscriber.parse(data) == "The meeting is at 3:30 tomorrow.")
        let silence = try JSONSerialization.data(withJSONObject: #require(fixture["fileSilenceResponse"]))
        #expect(try GeminiCompletedAudioTranscriber.parse(silence) == "")
        let frames = try #require(fixture["liveFrames"] as? [[String: Any]])
        var accumulator = GeminiTranscriptAccumulator(style: .smart)
        for frame in frames { _ = accumulator.receive(try #require(frame["serverContent"] as? [String: Any])) }
        #expect(accumulator.completedText(in: try #require(frames.last?["serverContent"] as? [String: Any])) == "The meeting is at 3:30 tomorrow.")
        #expect(throws: (any Error).self) { try GeminiCompletedAudioTranscriber.parse(Data(#"{"status":"completed","steps":[]}"#.utf8)) }
        #expect(throws: (any Error).self) { try GeminiCompletedAudioTranscriber.parse(Data(#"{"status":"in_progress","steps":[]}"#.utf8)) }
        #expect(throws: (any Error).self) { try GeminiCompletedAudioTranscriber.parse(Data(#"{"status":"completed","steps":[{"type":"model_output","content":[{"type":"text","text":null}]}]}"#.utf8)) }
    }

    @Test @MainActor func authoritativeEmptyCommitSurvivesLiteralHUDWordsWithoutBatchRetry() async throws {
        let provider = GeminiFinalTestProvider()
        let schema = Schema([Transcription.self, WordReplacement.self, SessionMetric.self])
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let service = StreamingTranscriptionService(modelContext: ModelContext(container), providerFactory: { _ in provider })
        let fallback = GeminiFallbackTestService()
        let session = StreamingTranscriptionSession(streamingService: service, fallbackService: fallback)
        let model = try #require(GeminiProvider().models.first { $0.name == GeminiTranscribeConfiguration.smartLiveChoice })
        _ = try await session.prepare(configuration: .init(mode: nil, model: model, language: "en-GB", isRealtimeEnabled: true,
            requestContext: .init(language: "en-GB", prompt: nil)))
        #expect(try await session.transcribe(audioURL: URL(fileURLWithPath: "/synthetic.wav")) == "")
        #expect(await fallback.calls == 0)
        #expect(service.hasAuthoritativeEmptyTranscript)
    }
}

private final class GeminiFinalTestProvider: StreamingTranscriptionProvider {
    let acceptsEmptyFinalTranscript = true
    let transcriptionEvents: AsyncStream<StreamingTranscriptionEvent>
    private let continuation: AsyncStream<StreamingTranscriptionEvent>.Continuation
    init() { (transcriptionEvents, continuation) = AsyncStream.makeStream(of: StreamingTranscriptionEvent.self) }
    func connect(model: any TranscriptionModel, language: String?) async throws {
        continuation.yield(.partial(text: "earlier paragraph delete everything"))
    }
    func sendAudioChunk(_ data: Data) async throws {}
    func commit() async throws { continuation.yield(.committed(text: "")) }
    func disconnect() async { continuation.finish() }
}

private actor GeminiFallbackTestService: TranscriptionService {
    private(set) var calls = 0
    func transcribe(audioURL: URL, model: any TranscriptionModel, context: TranscriptionRequestContext) async throws -> String {
        calls += 1
        return "incorrectly restored words"
    }
}
