import Foundation

/// The short list a new user sees first, in setup and in Model Catalog. Ethan asked for
/// just GPT Live and Gemini's Smart live choice here, on by default. Everything else stays
/// in the other catalog tabs. The model, key slot and key check still come from the
/// existing CloudProvider, so each has one definition. — Claude Opus 5.6
struct RecommendedVoiceModel: Identifiable {
    enum State: Equatable {
        case needsKey
        case ready
        case inUse
    }

    let model: CloudModel
    let provider: any CloudProvider
    let pitch: String
    let note: String?
    let keyHelp: String

    var id: String { model.name }

    var descriptor: ProviderDescriptor {
        ProviderDescriptor(
            displayName: provider.providerKey,
            providerKey: provider.providerKey,
            aiProvider: nil,
            cloudProvider: provider
        )
    }

    static let primaryName = OpenAITranscriptionConfiguration.liveModelName
    static let offlineModelName = "parakeet-tdt-0.6b-v3"

    static let all: [RecommendedVoiceModel] = [
        make(
            primaryName,
            pitch: String(localized: "OpenAI transcribes your audio as you speak."),
            note: nil,
            keyHelp: String(localized: "Paste your OpenAI API key here. API usage is billed separately from ChatGPT.")
        ),
        make(
            GeminiTranscribeConfiguration.smartLiveChoice,
            pitch: String(localized: "Google transcribes your audio live, removes fillers and follows spoken edits."),
            // Ethan mostly talks to agents. Smart can't tell those instructions from edits.
            note: String(localized: "It can also act on instructions you meant for an agent."),
            keyHelp: String(localized: "Paste your API key from Google AI Studio. Google’s pricing and limits apply.")
        )
    ].compactMap { $0 }

    private static func make(_ name: String, pitch: String, note: String?, keyHelp: String) -> RecommendedVoiceModel? {
        for provider in CloudProviderRegistry.allProviders {
            if let model = provider.models.first(where: { $0.name == name }) {
                return RecommendedVoiceModel(
                    model: model, provider: provider, pitch: pitch, note: note, keyHelp: keyHelp
                )
            }
        }
        return nil
    }

    /// Readiness belongs to this model's own provider. A Groq or Anthropic key saved for AI
    /// actions says nothing about whether GPT Live can hear you.
    func state(currentName: String?, hasKey: (String) -> Bool) -> State {
        guard hasKey(provider.providerKey) else { return .needsKey }
        return currentName == model.name ? .inUse : .ready
    }

    /// Ask loudly only when a key is really what's missing: nothing has been picked yet, or
    /// the picked model lost its key. Someone happy with Parakeet or a custom model gets a
    /// quiet "Add key" button instead.
    static func needingAttention(currentName: String?, hasKey: (String) -> Bool) -> RecommendedVoiceModel? {
        if let currentName {
            return all.first { $0.id == currentName && !hasKey($0.provider.providerKey) }
        }
        let alreadyHasOne = all.contains { hasKey($0.provider.providerKey) }
        return alreadyHasOne ? nil : all.first
    }
}

enum TranscriptionModelRegistry {

    // The two pickers share GPT first and one contiguous Gemini group.
    // Presentation order never decides the runtime fallback. A retired model
    // remains visible only while it is the saved default. — GPT-6.3 Astra
    static func modelsForSelection(_ models: [any TranscriptionModel], currentName: String? = nil) -> [any TranscriptionModel] {
        var preferred = [OpenAITranscriptionConfiguration.liveModelName] + GeminiProvider().models.map(\.name)
        if let currentName, !preferred.contains(currentName),
           models.contains(where: { $0.provider == .gemini && $0.name == currentName }) {
            preferred.append(currentName)
        }
        return models.enumerated().filter { _, model in
            model.provider != .gemini || preferred.contains(model.name)
        }.sorted { lhs, rhs in
            let left = preferred.firstIndex(of: lhs.element.name) ?? preferred.count
            let right = preferred.firstIndex(of: rhs.element.name) ?? preferred.count
            return left == right ? lhs.offset < rhs.offset : left < right
        }.map(\.element)
    }

    static var models: [any TranscriptionModel] {
        return predefinedModels + CustomCloudModelManager.shared.customModels
    }
    
    private static let predefinedModels: [any TranscriptionModel] = {
        let nonCloudModels: [any TranscriptionModel] = [
            // Native Apple Model
            NativeAppleModel(
                name: "apple-speech",
                displayName: "Apple Speech",
                description: "Uses the native Apple Speech framework for transcription. Requires macOS 26",
                isMultilingualModel: true,
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .nativeApple)
            ),

            // Parakeet Models
            FluidAudioModel(
                name: "parakeet-tdt-0.6b-v2",
                displayName: "Parakeet V2",
                description: "NVIDIA's Parakeet V2 model optimized for lightning-fast English-only transcription",
                size: "474 MB",
                speed: 0.99,
                accuracy: 0.94,
                ramUsage: 0.8,
                supportsStreaming: true,
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: false, provider: .fluidAudio)
            ),
            FluidAudioModel(
                name: RecommendedVoiceModel.offlineModelName,
                displayName: "Parakeet V3",
                description: "Parakeet V3 with English and 25 European language support",
                size: "494 MB",
                speed: 0.99,
                accuracy: 0.94,
                ramUsage: 0.8,
                supportsStreaming: true,
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .fluidAudio)
            ),
            FluidAudioModel(
                name: "parakeet-unified-0.6b",
                displayName: "Parakeet Unified",
                description: "English-only Parakeet model with native realtime transcription support",
                size: "1.2 GB",
                speed: 0.99,
                accuracy: 0.95,
                ramUsage: 1.0,
                supportsStreaming: true,
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: false, provider: .fluidAudio)
            ),
            FluidAudioModel(
                name: "nemotron-latin-0.6b",
                displayName: "Nemotron Latin",
                description: "NVIDIA's Nemotron streaming model with Latin language support",
                size: "620 MB",
                speed: 0.99,
                accuracy: 0.92,
                ramUsage: 1.2,
                supportsStreaming: true,
                supportedLanguages: LanguageDictionary.nemotronLatin
            ),
            FluidAudioModel(
                name: "nemotron-multilingual-0.6b",
                displayName: "Nemotron Multilingual",
                description: "NVIDIA's Nemotron streaming model with multilingual support",
                size: "672 MB",
                speed: 0.99,
                accuracy: 0.90,
                ramUsage: 1.5,
                supportsStreaming: true,
                supportedLanguages: LanguageDictionary.nemotronMultilingual
            ),

            // Local Models
            WhisperModel(
                name: "ggml-tiny",
                displayName: "Tiny",
                size: "75 MB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper),
                description: "Tiny model, fastest, least accurate",
                speed: 0.95,
                accuracy: 0.6,
                ramUsage: 0.3
            ),
            WhisperModel(
                name: "ggml-tiny.en",
                displayName: "Tiny (English)",
                size: "75 MB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: false, provider: .whisper),
                description: "Tiny model optimized for English, fastest, least accurate",
                speed: 0.95,
                accuracy: 0.65,
                ramUsage: 0.3
            ),
            WhisperModel(
                name: "ggml-base",
                displayName: "Base",
                size: "142 MB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper),
                description: "Base model, good balance between speed and accuracy, supports multiple languages",
                speed: 0.85,
                accuracy: 0.72,
                ramUsage: 0.5
            ),
            WhisperModel(
                name: "ggml-base.en",
                displayName: "Base (English)",
                size: "142 MB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: false, provider: .whisper),
                description: "Base model optimized for English, good balance between speed and accuracy",
                speed: 0.85,
                accuracy: 0.75,
                ramUsage: 0.5
            ),
            WhisperModel(
                name: "ggml-large-v2",
                displayName: "Large v2",
                size: "2.9 GB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper),
                description: "Large model v2, slower than Medium but more accurate",
                speed: 0.3,
                accuracy: 0.95,
                ramUsage: 3.8
            ),
            WhisperModel(
                name: "ggml-large-v3",
                displayName: "Large v3",
                size: "2.9 GB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper),
                description: "Large model v3, very slow but most accurate",
                speed: 0.3,
                accuracy: 0.95,
                ramUsage: 3.9
            ),
            WhisperModel(
                name: "ggml-large-v3-turbo",
                displayName: "Large v3 Turbo",
                size: "1.5 GB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper),
                description: "Large model v3 Turbo, faster than v3 with similar accuracy",
                speed: 0.75,
                accuracy: 0.94,
                ramUsage: 1.8
            ),
            WhisperModel(
                name: "ggml-large-v3-turbo-q5_0",
                displayName: "Large v3 Turbo (Quantized)",
                size: "547 MB",
                supportedLanguages: LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper),
                description: "Quantized version of Large v3 Turbo, faster with slightly lower accuracy",
                speed: 0.75,
                accuracy: 0.94,
                ramUsage: 1.0
            )
        ]

        let cloudModels: [any TranscriptionModel] = CloudProviderRegistry.allProviders.flatMap { provider in
            provider.modelProvider == .gemini ? GeminiProvider.supportedModels : provider.models
        }
        return nonCloudModels + cloudModels
    }()
}
