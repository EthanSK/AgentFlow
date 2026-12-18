import Foundation
import SwiftData
import LLMkit

struct GeminiProvider: CloudProvider {
    let modelProvider: ModelProvider = .gemini
    let providerKey: String = "Gemini"
    let languageCodes: [String]? = nil
    let includesAutoDetect: Bool = true

    // Ethan wants only Live dictation and the two 2.5 choices offered.
    // Keep old selections resolvable without changing their provider or
    // sending previously file-only dictation over a live stream. — GPT-6.3 Astra
    var models: [CloudModel] { Self.choices }

    private static let choices = supportedModels.filter {
        $0.supportsStreaming || $0.name.hasPrefix("gemini-2.5-")
    }

    static let supportedModels: [CloudModel] = {
        let speechModels = [true, false].flatMap { live in
            let modelID = live ? GeminiTranscribeConfiguration.liveModel : GeminiTranscribeConfiguration.fileModel
            let version = modelID.split(separator: "-").last.map(String.init) ?? ""
            return GeminiTranscribeConfiguration.Style.allCases.map { style in
                let title = style == .smart ? "Smart" : "Verbatim"
                return CloudModel(
                    name: modelID + "-" + style.rawValue.lowercased(),
                    displayName: "Gemini Transcribe \(live ? "Live " : "")\(version) (\(title))",
                    description: style == .smart
                        ? "Removes fillers, formats text and applies spoken edits to this recording. Commands intended for an agent may also be applied."
                        : "Transcribes spoken words without Smart voice edits. Includes language and Vocabulary hints.",
                    provider: .gemini, speed: live ? 0.95 : 0.8, accuracy: 0.98,
                    isMultilingual: true, supportsStreaming: live,
                    supportedLanguages: GeminiTranscribeConfiguration.languages
                )
            }
        }
        // Scores are picker metadata, not measured error rates. Preserve Google's
        // general audio-understanding models as separate existing choices.
        return speechModels + [
        CloudModel(
            name: "gemini-2.5-pro",
            displayName: "Gemini 2.5 Pro",
            description: "Google's advanced model with high-quality transcription capabilities",
            provider: .gemini,
            speed: 0.7,
            accuracy: 0.97,
            isMultilingual: true,
            supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .gemini)
        ),
        CloudModel(
            name: "gemini-2.5-flash",
            displayName: "Gemini 2.5 Flash",
            description: "Google's optimized model for low-latency transcription",
            provider: .gemini,
            speed: 0.9,
            accuracy: 0.95,
            isMultilingual: true,
            supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .gemini)
        ),
        CloudModel(
            name: "gemini-3.1-pro-preview",
            displayName: "Gemini 3.1 Pro",
            description: "Google's latest model with enhanced transcription capabilities",
            provider: .gemini,
            speed: 0.75,
            accuracy: 0.97,
            isMultilingual: true,
            supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .gemini)
        ),
        CloudModel(
            name: "gemini-3-flash-preview",
            displayName: "Gemini 3 Flash",
            description: "Google's newest fast model combining intelligence with superior speed",
            provider: .gemini,
            speed: 0.92,
            accuracy: 0.95,
            isMultilingual: true,
            supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .gemini)
        )
        ]
    }()

    func transcribe(audioData: Data, fileName: String, apiKey: String, model: String, language: String?, prompt: String?, customVocabulary: [String]) async throws -> String {
        if let style = GeminiTranscribeConfiguration.style(for: model) {
            return try await GeminiCompletedAudioTranscriber.transcribe(
                audio: audioData, apiKey: apiKey, style: style,
                language: language, vocabulary: customVocabulary
            )
        }
        return try await GeminiTranscriptionClient.transcribe(
            audioData: audioData,
            apiKey: apiKey,
            model: model
        )
    }

    func makeStreamingProvider(modelContext: ModelContext) -> (any StreamingTranscriptionProvider)? {
        GeminiStreamingProvider(modelContext: modelContext)
    }

    func verifyAPIKey(_ key: String) async -> (isValid: Bool, errorMessage: String?) {
        return await GeminiTranscriptionClient.verifyAPIKey(key)
    }
}
