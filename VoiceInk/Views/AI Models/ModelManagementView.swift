import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Ethan wants the short Recommended list open by default. The other tabs keep every local,
/// cloud and custom option for people who go looking. — Claude Opus 5.6
enum ModelFilter: String, CaseIterable, Identifiable {
    case recommended = "Recommended"
    case local = "Local"
    case cloud = "Cloud"
    case custom = "Custom"

    static let opening: Self = .recommended

    var id: String { self.rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .recommended:
            return "Recommended"
        case .local:
            return "Local"
        case .cloud:
            return "Cloud"
        case .custom:
            return "Configured"
        }
    }
}

struct ModelManagementView: View {
    @EnvironmentObject private var aiService: AIService
    @EnvironmentObject private var whisperModelManager: WhisperModelManager
    @EnvironmentObject private var fluidAudioModelManager: FluidAudioModelManager
    @EnvironmentObject private var transcriptionModelManager: TranscriptionModelManager
    @StateObject private var customModelManager = CustomCloudModelManager.shared
    @StateObject private var customAIProviderManager = CustomAIProviderManager.shared
    @ObservedObject private var warmupCoordinator = WhisperModelWarmupCoordinator.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var modelSelectionFailed = false

    @State private var selectedFilter: ModelFilter = .opening
    @State private var activePanel: ModelManagementPanel?

    @State private var isShowingDeleteAlert = false
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var deleteActionClosure: () -> Void = {}

    private enum ModelManagementPanel {
        case settings
        case cloudProvider(ProviderDescriptor)
        case customTranscriptionModel(CustomCloudModel?)
        case customEnhancementModel(CustomAIProviderConfig?)
    }

    private var isSettingsPanelOpen: Bool {
        if case .settings? = activePanel { return true }
        return false
    }

    private var isPanelOpen: Bool {
        activePanel != nil
    }

    private var selectedCloudProviderID: String? {
        if case .cloudProvider(let descriptor)? = activePanel {
            return descriptor.id
        }
        return nil
    }

    private func closePanel() {
        activePanel = nil
    }

    private func show(_ filter: ModelFilter) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8)) {
            selectedFilter = filter
        }
        activePanel = nil
    }

    private func toggleSettingsPanel() {
        activePanel = isSettingsPanelOpen ? nil : .settings
    }

    private func openCloudProviderPanel(_ descriptor: ProviderDescriptor) {
        activePanel = .cloudProvider(descriptor)
    }

    private func openCustomTranscriptionModelPanel(_ model: CustomCloudModel? = nil) {
        activePanel = .customTranscriptionModel(model)
    }

    private func openCustomEnhancementModelPanel(_ provider: CustomAIProviderConfig? = nil) {
        activePanel = .customEnhancementModel(provider)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerSection

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if SystemArchitecture.isIntelMac && selectedFilter != .recommended {
                        intelMacWarningBanner
                    }

                    globalTranscriptionPicker
                    availableModelsSection
                }
                .padding(.horizontal, 24)
                .padding(.top, 18)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 600, minHeight: 500)
        .sidePanel(isPresented: .init(
            get: { isPanelOpen },
            set: { if !$0 { closePanel() } }
        )) {
            modelPanelContent
        }
        .alert(isPresented: $isShowingDeleteAlert) {
            Alert(
                title: Text(alertTitle),
                message: Text(alertMessage),
                primaryButton: .destructive(Text("Delete"), action: deleteActionClosure),
                secondaryButton: .cancel()
            )
        }
    }

    private var headerSection: some View {
        AppScreenHeader(title: "Model Catalog") {
            settingsButton
        }
    }

    @ViewBuilder
    private var modelPanelContent: some View {
        switch activePanel {
        case .settings:
            settingsPanelContent
        case .cloudProvider(let descriptor):
            ProviderDetailPanel(descriptor: descriptor, onClose: closePanel)
                .environmentObject(aiService)
                .environmentObject(transcriptionModelManager)
                .id(descriptor.id)
        case .customTranscriptionModel(let model):
            CustomTranscriptionModelEditorPanel(
                editingModel: model,
                customModelManager: customModelManager,
                onClose: closePanel,
                onSave: {
                    transcriptionModelManager.refreshAllAvailableModels()
                    closePanel()
                }
            )
        case .customEnhancementModel(let provider):
            CustomEnhancementModelEditorPanel(
                editingProvider: provider,
                manager: customAIProviderManager,
                onClose: closePanel,
                onSave: closePanel
            )
        case nil:
            EmptyView()
        }
    }

    private var settingsPanelContent: some View {
        VStack(spacing: 0) {
            AppPanelHeader(title: "Model Settings", onClose: closePanel)

            ModelSettingsPanel()
        }
    }

    @ViewBuilder
    private var globalTranscriptionPicker: some View {
        let available = transcriptionModelManager.usableModels
        if !available.isEmpty {
            let nextName = transcriptionModelManager.modelForNextRecording(in: available)?.name
            VStack(alignment: .leading, spacing: 6) {
                Picker("Transcription model for all apps", selection: Binding(
                    get: { nextName },
                    set: { name in
                        guard let name else { return }
                        modelSelectionFailed = !transcriptionModelManager.selectTranscriptionModel(named: name)
                    }
                )) {
                    // A saved key alone never picks a cloud model, so say what's missing.
                    if nextName == nil {
                        Text("Choose a model").tag(nil as String?)
                    }
                    ForEach(TranscriptionModelRegistry.modelsForSelection(
                        available, currentName: transcriptionModelManager.currentTranscriptionModel?.name
                    ), id: \.name) { model in
                        Text(model.selectionLabel).tag(model.name as String?)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("models.transcriptionModel")
                if modelSelectionFailed {
                    Text("Model unavailable").foregroundStyle(.secondary)
                }
            }
        }
    }

    private var availableModelsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            modelFilterPicker

            switch selectedFilter {
            case .recommended:
                RecommendedModelsSection(
                    onManageKey: openCloudModelProviderPanel,
                    onShowLocal: { show(.local) }
                )
                .environmentObject(transcriptionModelManager)
            case .local:
                localModelsSection
            case .cloud:
                CloudProviderManagementView(
                    selectedProviderID: selectedCloudProviderID,
                    onSelectProvider: openCloudProviderPanel
                )
                    .environmentObject(aiService)
                    .environmentObject(transcriptionModelManager)
            case .custom:
                CustomProviderManagementView(
                    customModelManager: customModelManager,
                    customAIProviderManager: customAIProviderManager,
                    cloudModels: configuredCloudModels,
                    selectedModelNames: selectedTranscriptionModelNames,
                    onManageCloudModel: openCloudModelProviderPanel,
                    onAddTranscriptionModel: {
                        openCustomTranscriptionModelPanel()
                    },
                    onEditTranscriptionModel: { model in
                        openCustomTranscriptionModelPanel(model)
                    },
                    onDeleteTranscriptionModel: { model in
                        confirmDeleteCustomModel(model)
                    },
                    onAddEnhancementModel: {
                        openCustomEnhancementModelPanel()
                    },
                    onEditEnhancementModel: { provider in
                        openCustomEnhancementModelPanel(provider)
                    },
                    onDeleteEnhancementModel: { provider in
                        confirmDeleteCustomEnhancementModel(provider)
                    }
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var modelFilterPicker: some View {
        HStack(spacing: 12) {
            ForEach(ModelFilter.allCases, id: \.self) { filter in
                Button(action: { show(filter) }) {
                    Text(filter.title)
                        .font(.system(size: 14, weight: selectedFilter == filter ? .semibold : .medium))
                        .foregroundColor(selectedFilter == filter ? .primary : .primary.opacity(0.7))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(
                            AppMaterialCardBackground(isSelected: selectedFilter == filter, cornerRadius: 22)
                        )
                }
                .buttonStyle(SurfActionStyle())
                .accessibilityAddTraits(selectedFilter == filter ? .isSelected : [])
                .accessibilityIdentifier("models.filter." + filter.rawValue)
            }
        }
        .padding(.bottom, 8)
    }

    private var settingsButton: some View {
        AppIconButton(
            systemName: "gearshape.fill",
            help: "Model Settings"
        ) {
            toggleSettingsPanel()
        }
    }

    private var localModelsSection: some View {
        VStack(spacing: 12) {
            ForEach(localModels, id: \.id) { model in
                let isWarming = (model as? WhisperModel).map { whisperModel in
                    warmupCoordinator.isWarming(modelNamed: whisperModel.name)
                } ?? false

                ModelCardView(
                    model: model,
                    fluidAudioModelManager: fluidAudioModelManager,
                    isDownloaded: whisperModelManager.availableModels.contains { $0.name == model.name },
                    downloadProgress: whisperModelManager.downloadProgress,
                    modelURL: whisperModelManager.availableModels.first { $0.name == model.name }?.url,
                    isWarming: isWarming,
                    deleteAction: {
                        confirmDeleteLocalModel(model)
                    },
                    downloadAction: {
                        if let whisperModel = model as? WhisperModel {
                            Task { await whisperModelManager.downloadModel(whisperModel) }
                        }
                    }
                )
            }

            importLocalModelButton

            LocalEnhancementProviderManagementView()
                .environmentObject(aiService)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var importLocalModelButton: some View {
        HStack(spacing: 8) {
            Button(action: { presentImportPanel() }) {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.arrow.down")
                    Text("Import Local Model…")
                        .font(.system(size: 12, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(16)
                .background(AppMaterialCardBackground(cornerRadius: 10))
            }
            .buttonStyle(SurfActionStyle())

            InfoTip(
                "Add a custom fine-tuned Whisper model to use with Agent Flow. Select the downloaded .bin file.",
                learnMoreURL: "https://tryvoiceink.com/docs/custom-local-whisper-models"
            )
            .help("Read more about custom local models")
        }
    }

    private var intelMacWarningBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(AppTheme.Status.warningStrong)

            Text("Local models don't work reliably on Intel Macs")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.primary.opacity(0.85))

            Spacer()

            Button(action: { show(.recommended) }) {
                HStack(spacing: 4) {
                    Text("Use Cloud")
                        .font(.system(size: 12, weight: .semibold))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundColor(AppTheme.Status.warningStrong)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(AppTheme.Status.warningStrong.opacity(0.12))
                .cornerRadius(6)
            }
            .buttonStyle(SurfActionStyle())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AppTheme.Status.warningStrong.opacity(0.08))
        .cornerRadius(8)
    }

    private var localModels: [any TranscriptionModel] {
        transcriptionModelManager.allAvailableModels.filter {
            ($0.provider == .whisper || $0.provider == .nativeApple || $0.provider == .fluidAudio)
                && transcriptionModelManager.isAvailableOnCurrentOS($0)
        }
    }

    private var selectedTranscriptionModelNames: Set<String> {
        transcriptionModelManager.currentTranscriptionModel.map { [$0.name] } ?? []
    }

    private var configuredCloudModels: [CloudModel] {
        let configuredProviderKeys = Set(
            CloudProviderRegistry.allProviders.compactMap { provider in
                APIKeyManager.shared.hasAPIKey(forProvider: provider.providerKey)
                    ? provider.providerKey
                    : nil
            }
        )

        return CustomProviderManagementView.configuredCloudModels(
            providers: CloudProviderRegistry.allProviders,
            configuredProviderKeys: configuredProviderKeys,
            selectedModelNames: selectedTranscriptionModelNames
        )
    }

    private func openCloudModelProviderPanel(_ model: CloudModel) {
        guard let provider = CloudProviderRegistry.provider(for: model.provider) else {
            return
        }

        openCloudProviderPanel(
            ProviderDescriptor(
                displayName: provider.providerKey,
                providerKey: provider.providerKey,
                aiProvider: nil,
                cloudProvider: provider
            )
        )
    }

    private func confirmDeleteLocalModel(_ model: any TranscriptionModel) {
        guard let downloadedModel = whisperModelManager.availableModels.first(where: { $0.name == model.name }) else {
            return
        }

        alertTitle = String(localized: "Delete Model")
        alertMessage = String(
            format: String(localized: "Are you sure you want to delete the model '%@'?"),
            downloadedModel.name
        )
        deleteActionClosure = {
            Task {
                await whisperModelManager.deleteModel(downloadedModel)
            }
        }
        isShowingDeleteAlert = true
    }

    private func confirmDeleteCustomModel(_ model: CustomCloudModel) {
        alertTitle = String(localized: "Delete Custom Model")
        alertMessage = String(
            format: String(localized: "Are you sure you want to delete the custom model '%@'?"),
            model.displayName
        )
        deleteActionClosure = {
            customModelManager.removeCustomModel(withId: model.id)
            transcriptionModelManager.refreshAllAvailableModels()
        }
        isShowingDeleteAlert = true
    }

    private func confirmDeleteCustomEnhancementModel(_ provider: CustomAIProviderConfig) {
        alertTitle = String(localized: "Delete Custom Enhancement Model")
        alertMessage = String(
            format: String(localized: "Are you sure you want to delete the custom enhancement model '%@'?"),
            provider.name
        )
        deleteActionClosure = {
            customAIProviderManager.deleteProvider(provider)
        }
        isShowingDeleteAlert = true
    }

    private func presentImportPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "bin")!]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.resolvesAliases = true
        panel.title = String(localized: "Select a Whisper ggml .bin model")
        if panel.runModal() == .OK, let url = panel.url {
            Task { @MainActor in
                await whisperModelManager.importWhisperModel(from: url)
            }
        }
    }
}

/// GPT Live and Gemini Smart, each with whatever it still needs right on its card.
/// — Claude Opus 5.6
struct RecommendedModelsSection: View {
    @EnvironmentObject private var models: TranscriptionModelManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // Held, not observed, so typing a key only redraws the key field.
    @State private var keySetup = TranscriptionKeySetup()
    @State private var openKeyEntry: String?
    @State private var failedSelection: String?

    let onManageKey: (CloudModel) -> Void
    let onShowLocal: () -> Void
    // Replaceable so previews and tests never read a real key.
    var hasKey: (String) -> Bool = { APIKeyManager.shared.hasAPIKey(forProvider: $0) }

    var body: some View {
        let currentName = models.currentTranscriptionModel?.name
        let urgent = RecommendedVoiceModel.needingAttention(currentName: currentName, hasKey: hasKey)
        let openID = openKeyEntry ?? urgent?.id

        VStack(alignment: .leading, spacing: 12) {
            if let urgent {
                KeyAttentionBanner(
                    choice: urgent,
                    isChosen: urgent.id == currentName,
                    standInName: models.modelForNextRecording(in: models.usableModels)?.displayName
                )
            } else {
                ProviderSectionHeader(
                    title: "Live transcription",
                    subtitle: "Choose one model for all apps. You can switch any time."
                )
                .surfCaption(compact: true)
            }

            ForEach(RecommendedVoiceModel.all) { choice in
                let state = choice.state(currentName: currentName, hasKey: hasKey)
                card(
                    choice,
                    state: state,
                    asksForKey: state == .needsKey && openID == choice.id,
                    isUrgent: urgent?.id == choice.id,
                    usesOnSave: currentName == nil
                )
            }

            Button(action: onShowLocal) {
                HStack(spacing: 5) {
                    Text("Want to stay offline? Local models need no key.")
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10, weight: .bold))
                        .accessibilityHidden(true)
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppTheme.Accent.primary)
                .surfCaption(compact: true)
                .contentShape(Rectangle())
            }
            .buttonStyle(SurfActionStyle())
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: openID)
        // A key typed or being checked for one card must not follow the user elsewhere.
        .onChange(of: openID) { _, _ in keySetup.reset() }
        .onDisappear { keySetup.reset() }
    }

    private func card(
        _ choice: RecommendedVoiceModel,
        state: RecommendedVoiceModel.State,
        asksForKey: Bool,
        isUrgent: Bool,
        usesOnSave: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                ProviderBrandIcon(
                    descriptor: choice.descriptor,
                    fallbackSystemImage: "captions.bubble.fill",
                    isSelected: false,
                    size: 36,
                    iconSize: 17
                )
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(choice.model.displayName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppTheme.Text.primary)
                            .fixedSize(horizontal: false, vertical: true)
                        if choice.id == RecommendedVoiceModel.primaryName {
                            RecommendedModelPill(title: "Start here")
                        }
                    }

                    Text(choice.pitch)
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let note = choice.note {
                        Text(note)
                            .font(.system(size: 12))
                            .foregroundStyle(AppTheme.Text.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if failedSelection == choice.id {
                        Text("Couldn't switch to this one. Check its key and try again.")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(AppTheme.Status.error)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                actions(choice, state: state, asksForKey: asksForKey, isUrgent: isUrgent)
            }

            if asksForKey {
                Divider().opacity(0.6)

                TranscriptionKeyEntry(
                    setup: keySetup,
                    choice: choice,
                    saveTitle: usesOnSave ? "Save and use" : "Save key"
                ) {
                    keySaved(for: choice)
                }
                .transition(.opacity)
            }
        }
        .padding(16)
        .background(AppMaterialCardBackground(isSelected: state == .inUse))
        .overlay {
            if isUrgent { KeyAttentionEdge() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("models.recommended." + choice.id)
    }

    @ViewBuilder
    private func actions(
        _ choice: RecommendedVoiceModel,
        state: RecommendedVoiceModel.State,
        asksForKey: Bool,
        isUrgent: Bool
    ) -> some View {
        HStack(spacing: 8) {
            switch state {
            case .inUse:
                modelStatusPill("In use", systemImage: "checkmark.circle.fill")
                manageKeyButton(choice)
            case .ready:
                Button { use(choice) } label: {
                    Text("Use this").modifier(VoiceModelActionLabel(isProminent: true))
                }
                .buttonStyle(SurfActionStyle())
                .accessibilityLabel(Text("Use \(choice.model.displayName)"))
                manageKeyButton(choice)
            case .needsKey where !asksForKey:
                Button { keySetup.reset(); openKeyEntry = choice.id } label: {
                    Text("Add key").modifier(VoiceModelActionLabel(isProminent: false))
                }
                .buttonStyle(SurfActionStyle())
                .accessibilityLabel(Text("Add key for \(choice.model.displayName)"))
            case .needsKey:
                if isUrgent {
                    Label("Needs a key", systemImage: "key.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.Status.warningStrong)
                        .fixedSize()
                } else {
                    Button { keySetup.reset(); openKeyEntry = nil } label: {
                        Text("Cancel").modifier(VoiceModelActionLabel(isProminent: false))
                    }
                    .buttonStyle(SurfActionStyle())
                }
            }
        }
    }

    private func manageKeyButton(_ choice: RecommendedVoiceModel) -> some View {
        Button { onManageKey(choice.model) } label: {
            Image(systemName: "key")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.Text.secondary)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(SurfActionStyle())
        .help(String(format: String(localized: "Manage %@"), choice.provider.providerKey))
        .accessibilityLabel(Text("Manage \(choice.provider.providerKey) key"))
    }

    private func use(_ choice: RecommendedVoiceModel) {
        failedSelection = models.selectTranscriptionModel(named: choice.id) ? nil : choice.id
    }

    /// Adding a key only picks the model when nothing was picked before, which is what
    /// "Save and use" says. Anyone with a model keeps it until they press Use this.
    private func keySaved(for choice: RecommendedVoiceModel) {
        let hadNoModel = models.currentTranscriptionModel == nil
        models.transcriptionKeyDidChange()
        openKeyEntry = nil
        if hadNoModel { use(choice) }
    }
}

/// One warm card with a single small bounce when it appears. No popups, nothing looping.
private struct KeyAttentionBanner: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared = false

    let choice: RecommendedVoiceModel
    let isChosen: Bool
    /// What records in the meantime. It only ever runs on this Mac.
    let standInName: String?

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "key.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppTheme.Status.warningStrong)
                .symbolEffect(.bounce, value: hasAppeared)
                .frame(width: 40, height: 40)
                .background(Circle().fill(AppTheme.Status.warningStrong.opacity(0.15)))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.Text.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.Text.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(AppMaterialCardBackground())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("models.keyNeeded")
        .onAppear {
            if !reduceMotion { hasAppeared = true }
        }
    }

    private var title: String {
        String(
            format: isChosen
                ? String(localized: "Your %@ API key is missing")
                : String(localized: "Add your %@ API key"),
            choice.provider.providerKey
        )
    }

    private var detail: String {
        let first = String(
            format: isChosen
                ? String(localized: "%@ is still your pick. Add a key and it works again.")
                : String(localized: "To use %@, add an API key below. You can also pick another model."),
            choice.model.displayName
        )
        guard let standInName else { return first }
        return first + " " + String(
            format: String(localized: "Until then Agent Flow uses %@ on this Mac."), standInName
        )
    }
}
