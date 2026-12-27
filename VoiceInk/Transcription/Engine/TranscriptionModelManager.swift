import Foundation
import SwiftUI
import os

@MainActor
class TranscriptionModelManager: ObservableObject {
    @Published var currentTranscriptionModel: (any TranscriptionModel)?
    @Published var allAvailableModels: [any TranscriptionModel] = TranscriptionModelRegistry.models

    private weak var whisperModelManager: WhisperModelManager?
    private weak var fluidAudioModelManager: FluidAudioModelManager?

    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "TranscriptionModelManager")

    init(whisperModelManager: WhisperModelManager, fluidAudioModelManager: FluidAudioModelManager) {
        self.whisperModelManager = whisperModelManager
        self.fluidAudioModelManager = fluidAudioModelManager

        // Wire up deletion callbacks so each manager notifies this manager.
        whisperModelManager.onModelDeleted = { [weak self] modelName in
            self?.handleModelDeleted(modelName)
        }
        fluidAudioModelManager.onModelDeleted = { [weak self] modelName in
            self?.handleModelDeleted(modelName)
        }

        // Wire up "models changed" callbacks so this manager rebuilds allAvailableModels.
        whisperModelManager.onModelsChanged = { [weak self] in
            self?.refreshAllAvailableModels()
        }
        fluidAudioModelManager.onModelsChanged = { [weak self] in
            self?.refreshAllAvailableModels()
        }
    }

    // MARK: - Computed: usable models

    var usableModels: [any TranscriptionModel] {
        allAvailableModels.filter { isUsable($0) }
    }

    func isUsable(_ model: any TranscriptionModel) -> Bool {
        switch model.provider {
        case .whisper:
            return whisperModelManager?.availableModels.contains { $0.name == model.name } ?? false
        case .fluidAudio:
            return fluidAudioModelManager?.isFluidAudioModelDownloaded(named: model.name) ?? false
        case .nativeApple:
            if #available(macOS 26, *) { return true } else { return false }
        case .custom:
            return true
        default:
            if let cloudProvider = CloudProviderRegistry.provider(for: model.provider) {
                return APIKeyManager.shared.hasAPIKey(forProvider: cloudProvider.providerKey)
            }
            return false
        }
    }

    func isUsable(named name: String) -> Bool {
        guard let model = allAvailableModels.first(where: { $0.name == name }) else { return false }
        return isUsable(model)
    }

    /// Setup only moves on once the actual global choice can transcribe. A highlighted
    /// card or an AI-actions key is not enough. — Claude Opus 5.6
    var isCurrentModelUsable: Bool {
        guard let model = currentTranscriptionModel else { return false }
        return isUsable(model)
    }

    /// A new key changes which models work, never the list, the global choice or a loaded
    /// local model. Don't call refreshAllAvailableModels here. It can unload Whisper while
    /// an older recording still needs it. — Claude Opus 5.6
    func transcriptionKeyDidChange() {
        objectWillChange.send()
        NotificationCenter.default.post(name: .aiProviderKeyChanged, object: nil)
    }

    func isAvailableOnCurrentOS(_ model: any TranscriptionModel) -> Bool {
        switch model.provider {
        case .nativeApple:
            if #available(macOS 26, *) { return true } else { return false }
        default:
            return true
        }
    }

    // Ethan's transcription model is global. The recorder and Model Catalog
    // both change the next recording without touching a live model or any Mode.
    @discardableResult
    func selectTranscriptionModel(named name: String) -> Bool {
        guard let model = usableModels.first(where: { $0.name == name }) else { return false }
        setDefaultTranscriptionModel(model, preservesLoadedModel: true)
        return true
    }

    func modelForNextRecording(in available: [any TranscriptionModel]) -> (any TranscriptionModel)? {
        if let name = currentTranscriptionModel?.name,
           let chosen = available.first(where: { $0.name == name }) {
            return chosen
        }
        // Retain the availability fallback without saving it over the user's choice, but
        // only for models that keep speech on this Mac. A key added for AI actions must
        // never quietly send a recording to a provider nobody picked. — Claude Opus 5.6
        return available.first { !$0.provider.sendsAudioOffDevice }
    }

    // MARK: - Model loading from UserDefaults

    nonisolated static var savedModelName: String? {
        UserDefaults.standard.string(forKey: "CurrentTranscriptionModel")
    }

    // Only older installations without a global choice need a seed. Never
    // consult the foreground app, including when a user later deletes a model.
    static func migrateLegacySelection(defaults: UserDefaults, modes: [ModeConfig]) {
        let migrated = "global-transcription-model-migrated"
        guard !defaults.bool(forKey: migrated) else { return }
        if defaults.string(forKey: "CurrentTranscriptionModel") == nil,
           let name = modes.first(where: { $0.isEnabled && $0.isDefault })?.selectedTranscriptionModelName,
           !name.isEmpty {
            defaults.set(name, forKey: "CurrentTranscriptionModel")
        }
        defaults.set(true, forKey: migrated)
    }

    func loadCurrentTranscriptionModel() {
        if let savedModelName = Self.savedModelName,
           let savedModel = allAvailableModels.first(where: { $0.name == savedModelName }) {
            guard isAvailableOnCurrentOS(savedModel) else {
                UserDefaults.standard.removeObject(forKey: "CurrentTranscriptionModel")
                currentTranscriptionModel = nil
                return
            }

            currentTranscriptionModel = savedModel
            ensureSelectedLanguageIsSupported(by: savedModel)
        }
    }

    // MARK: - Set default model

    func setDefaultTranscriptionModel(_ model: any TranscriptionModel, preservesLoadedModel: Bool = false) {
        guard isAvailableOnCurrentOS(model) else {
            NotificationManager.shared.showNotification(
                title: String(format: String(localized: "%@ requires macOS 26 or later"), model.displayName),
                type: .error
            )
            return
        }

        self.currentTranscriptionModel = model
        UserDefaults.standard.set(model.name, forKey: "CurrentTranscriptionModel")
        ensureSelectedLanguageIsSupported(by: model)

        // The recorder chooser changes future captures, including while an older
        // local session still uses the loaded model. — GPT-6.1 Sol
        if !preservesLoadedModel && model.provider != .whisper {
            whisperModelManager?.loadedWhisperModel = nil
            whisperModelManager?.isModelLoaded = true
        }

        NotificationCenter.default.post(name: .didChangeModel, object: nil, userInfo: ["modelName": model.name])
        NotificationCenter.default.post(name: .AppSettingsDidChange, object: nil)
    }

    private func ensureSelectedLanguageIsSupported(by model: any TranscriptionModel) {
        let currentLanguage = UserDefaults.standard.string(forKey: "SelectedLanguage")
        let compatibleLanguage = TranscriptionLanguageSupport.validLanguageOrFallback(currentLanguage, for: model)

        if currentLanguage != compatibleLanguage {
            UserDefaults.standard.set(compatibleLanguage, forKey: "SelectedLanguage")
            NotificationCenter.default.post(name: .languageDidChange, object: nil)
        }
    }

    // MARK: - Refresh all available models

    func refreshAllAvailableModels() {
        let currentModelName = currentTranscriptionModel?.name
        var models = TranscriptionModelRegistry.models

        for whisperModel in whisperModelManager?.availableModels ?? [] {
            if !models.contains(where: { $0.name == whisperModel.name }) {
                let importedModel = ImportedWhisperModel(fileBaseName: whisperModel.name)
                models.append(importedModel)
            }
        }

        allAvailableModels = models

        if let currentName = currentModelName,
           let updatedModel = allAvailableModels.first(where: { $0.name == currentName }) {
            setDefaultTranscriptionModel(updatedModel)
        }
    }

    // MARK: - Clear current model

    func clearCurrentTranscriptionModel() {
        currentTranscriptionModel = nil
        UserDefaults.standard.removeObject(forKey: "CurrentTranscriptionModel")
    }

    // MARK: - Handle model deletion callback

    /// Called by WhisperModelManager.onModelDeleted or FluidAudioModelManager.onModelDeleted.
    func handleModelDeleted(_ modelName: String) {
        if currentTranscriptionModel?.name == modelName {
            currentTranscriptionModel = nil
            UserDefaults.standard.removeObject(forKey: "CurrentTranscriptionModel")
            whisperModelManager?.loadedWhisperModel = nil
            whisperModelManager?.isModelLoaded = false
            UserDefaults.standard.removeObject(forKey: "CurrentModel")
        }
        refreshAllAvailableModels()
    }
}
