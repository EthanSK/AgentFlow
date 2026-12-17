import Foundation

struct ModeConfigDraft {
    var id: UUID
    var name: String
    var icon: ModeIcon
    var appConfigs: [AppConfig]
    var websiteConfigs: [URLConfig]
    var triggerGroups: [ModeTriggerGroup]
    var triggerWords: [String]
    var isAIEnhancementEnabled: Bool
    var selectedPromptId: UUID?
    var selectedTranscriptionModelName: String?
    var isRealtimeTranscriptionEnabled: Bool
    var selectedLanguage: String?
    var isTextFormattingEnabled: Bool
    var useClipboardContext: Bool
    var useSelectedTextContext: Bool
    var useScreenCapture: Bool
    var selectedAIProvider: String?
    var selectedAIModel: String?
    var outputMode: ModeOutputMode
    var autoSendKey: AutoSendKey
    var customCommand: String
    var isStyledContextEnabled: Bool
    var isDefault: Bool
    var isTranscriptionFormattingExpanded: Bool

    private let modeManager: ModeManager
    private var sourceConfig: ModeConfig?

    init(mode: ConfigurationMode, modeManager: ModeManager) {
        self.modeManager = modeManager
        switch mode {
        case .add:
            let inheritedConfig = modeManager.currentEffectiveConfiguration

            id = UUID()
            name = ""
            icon = .defaultIcon
            appConfigs = []
            websiteConfigs = []
            triggerGroups = []
            triggerWords = []
            isAIEnhancementEnabled = false
            selectedPromptId = inheritedConfig?.selectedPrompt.flatMap { UUID(uuidString: $0) }
            selectedTranscriptionModelName = inheritedConfig?.selectedTranscriptionModelName
            isRealtimeTranscriptionEnabled = true
            selectedLanguage = inheritedConfig?.selectedLanguage
            isTextFormattingEnabled = true
            useClipboardContext = false
            useSelectedTextContext = false
            useScreenCapture = true
            selectedAIProvider = inheritedConfig?.selectedAIProvider
            selectedAIModel = inheritedConfig?.selectedAIModel
            outputMode = .paste
            autoSendKey = .none
            customCommand = inheritedConfig?.customCommand?.command ?? ""
            // Never inherited: a new Mode may target an app without math rendering.
            isStyledContextEnabled = false
            isDefault = false
            isTranscriptionFormattingExpanded = false
            sourceConfig = nil

        case .edit(let config):
            let latestConfig = modeManager.getConfiguration(with: config.id) ?? config
            id = latestConfig.id
            name = latestConfig.name
            icon = latestConfig.icon
            appConfigs = latestConfig.appConfigs ?? []
            websiteConfigs = latestConfig.urlConfigs ?? []
            triggerGroups = latestConfig.triggerGroups ?? []
            triggerWords = latestConfig.triggerWords
            isAIEnhancementEnabled = latestConfig.isAIEnhancementEnabled
            selectedPromptId = latestConfig.selectedPrompt.flatMap { UUID(uuidString: $0) }
            selectedTranscriptionModelName = latestConfig.selectedTranscriptionModelName
            isRealtimeTranscriptionEnabled = latestConfig.isRealtimeTranscriptionEnabled
            selectedLanguage = latestConfig.selectedLanguage
            isTextFormattingEnabled = latestConfig.isTextFormattingEnabled
            useClipboardContext = latestConfig.useClipboardContext
            useSelectedTextContext = latestConfig.useSelectedTextContext
            useScreenCapture = latestConfig.useScreenCapture
            selectedAIProvider = latestConfig.selectedAIProvider
            selectedAIModel = latestConfig.selectedAIModel
            outputMode = latestConfig.outputMode
            autoSendKey = latestConfig.autoSendKey
            customCommand = latestConfig.customCommand?.command ?? ""
            isStyledContextEnabled = latestConfig.isStyledContextEnabled
            isDefault = latestConfig.isDefault
            isTranscriptionFormattingExpanded = false
            sourceConfig = latestConfig
        }
    }

    var canSave: Bool {
        !name.isEmpty
    }

    mutating func applyAddModeDefaults(snapshot: ModeFormWarmupSnapshot) {
        let connectedProviders = snapshot.connectedAIProviders
        let inheritedProvider = selectedAIProvider.flatMap(AIProvider.init(rawValue:))
        let provider = inheritedProvider.flatMap { provider in
            connectedProviders.contains(provider) ? provider : nil
        } ?? connectedProviders.first

        selectedAIProvider = provider?.rawValue
        guard let provider, provider != .localCLI else {
            selectedAIModel = nil
            return
        }

        let availableModels = snapshot.availableModels(for: provider)
        if let selectedAIModel,
           !selectedAIModel.isEmpty,
           (availableModels.isEmpty || availableModels.contains(selectedAIModel)) {
            return
        }

        selectedAIModel = provider == .openAI
            ? OpenAIEnhancementAPI.automaticModelID
            : snapshot.selectedModel(for: provider)
    }

    mutating func inheritUsableTranscriptionModelSelection(from snapshot: ModeFormWarmupSnapshot) {
        if let selectedTranscriptionModelName,
           snapshot.hasUsableTranscriptionModel(named: selectedTranscriptionModelName) {
            return
        }

        selectedTranscriptionModelName = snapshot.usableTranscriptionModels.first?.name
    }

    mutating func ensureTranscriptionModelSelection(fallback: String?) {
        if selectedTranscriptionModelName == nil {
            selectedTranscriptionModelName = fallback
        }
    }

    mutating func ensurePromptSelection(firstPromptId: UUID?) {
        if isAIEnhancementEnabled && selectedPromptId == nil {
            selectedPromptId = firstPromptId
        }
    }

    // The recorder's quick chooser and the full Mode form share these selection
    // rules. Ethan's "voice model profile" is the existing Mode. — GPT-6.1 Sol
    mutating func selectTranscriptionModel(_ model: any TranscriptionModel) {
        selectedTranscriptionModelName = model.name
        isRealtimeTranscriptionEnabled = TranscriptionRealtimeSupport.isAvailable(for: model)
        if !TranscriptionLanguageSupport.supportsHints(for: model) {
            selectedLanguage = "auto"
        } else {
            useCompatibleLanguage(for: model)
        }
    }

    mutating func useCompatibleLanguage(for model: any TranscriptionModel) {
        selectedLanguage = TranscriptionLanguageSupport.validLanguageOrFallback(
            selectedLanguage ?? "en",
            for: model,
            realtimeEnabled: isRealtimeTranscriptionEnabled
        )
    }

    mutating func applyOutputRules(canRespond: Bool) {
        if outputMode == .respond && !canRespond {
            outputMode = .paste
        }

        if !outputMode.usesPasteOptions {
            autoSendKey = .none
            isDefault = false
        }
    }

    // Ethan's recorder can save a new model while this Mode is open in Settings.
    // Follow that same Mode, even if focus changed. Leave an explicit model edit
    // alone and keep language and streaming paired with the chosen model.
    mutating func refreshSavedTranscriptionSelection() {
        guard let original = sourceConfig,
              let saved = modeManager.getConfiguration(with: original.id),
              saved.selectedTranscriptionModelName != original.selectedTranscriptionModelName,
              selectedTranscriptionModelName == original.selectedTranscriptionModelName else { return }

        selectedTranscriptionModelName = saved.selectedTranscriptionModelName
        isRealtimeTranscriptionEnabled = saved.isRealtimeTranscriptionEnabled
        selectedLanguage = saved.selectedLanguage
        sourceConfig = saved
    }

    mutating func makeConfig(mode: ConfigurationMode) -> ModeConfig {
        // Also check at Save if the view has not handled the change yet.
        refreshSavedTranscriptionSelection()
        let savedAutoSendKey: AutoSendKey = outputMode.usesPasteOptions ? autoSendKey : .none
        let savedIsDefault = outputMode.usesPasteOptions ? isDefault : false
        // Styling applies only to pasted text, like the other paste options.
        let savedIsStyledContextEnabled = outputMode.usesPasteOptions && isStyledContextEnabled
        let savedCustomCommand = makeCustomCommand()

        switch mode {
        case .add:
            return ModeConfig(
                id: id,
                name: name,
                icon: icon,
                appConfigs: appConfigs.isEmpty ? nil : appConfigs,
                urlConfigs: websiteConfigs.isEmpty ? nil : websiteConfigs,
                triggerGroups: triggerGroups.isEmpty ? nil : triggerGroups,
                triggerWords: triggerWords,
                isAIEnhancementEnabled: isAIEnhancementEnabled,
                selectedPrompt: selectedPromptId?.uuidString,
                selectedTranscriptionModelName: selectedTranscriptionModelName,
                isRealtimeTranscriptionEnabled: isRealtimeTranscriptionEnabled,
                selectedLanguage: selectedLanguage,
                useClipboardContext: useClipboardContext,
                useSelectedTextContext: useSelectedTextContext,
                useScreenCapture: useScreenCapture,
                isTextFormattingEnabled: isTextFormattingEnabled,
                selectedAIProvider: selectedAIProvider,
                selectedAIModel: selectedAIModel,
                outputMode: outputMode,
                autoSendKey: savedAutoSendKey,
                customCommand: savedCustomCommand,
                isStyledContextEnabled: savedIsStyledContextEnabled,
                isDefault: savedIsDefault
            )

        case .edit(let config):
            var updatedConfig = sourceConfig ?? config
            updatedConfig.name = name
            updatedConfig.icon = icon
            updatedConfig.appConfigs = appConfigs.isEmpty ? nil : appConfigs
            updatedConfig.urlConfigs = websiteConfigs.isEmpty ? nil : websiteConfigs
            updatedConfig.triggerGroups = triggerGroups.isEmpty ? nil : triggerGroups
            updatedConfig.triggerWords = ModeConfig.normalizedTriggerWords(triggerWords)
            updatedConfig.isAIEnhancementEnabled = isAIEnhancementEnabled
            updatedConfig.selectedPrompt = selectedPromptId?.uuidString
            updatedConfig.selectedTranscriptionModelName = selectedTranscriptionModelName
            updatedConfig.isRealtimeTranscriptionEnabled = isRealtimeTranscriptionEnabled
            updatedConfig.selectedLanguage = selectedLanguage
            updatedConfig.isTextFormattingEnabled = isTextFormattingEnabled
            updatedConfig.useClipboardContext = useClipboardContext
            updatedConfig.useSelectedTextContext = useSelectedTextContext
            updatedConfig.useScreenCapture = useScreenCapture
            updatedConfig.selectedAIProvider = selectedAIProvider
            updatedConfig.selectedAIModel = selectedAIModel
            updatedConfig.outputMode = outputMode
            updatedConfig.autoSendKey = savedAutoSendKey
            updatedConfig.customCommand = savedCustomCommand
            updatedConfig.isStyledContextEnabled = savedIsStyledContextEnabled
            updatedConfig.isDefault = savedIsDefault
            return updatedConfig
        }
    }

    private func makeCustomCommand() -> ModeCustomCommand? {
        let command = ModeCustomCommand(command: customCommand)
        return command.trimmedCommand == nil ? nil : command
    }
}
