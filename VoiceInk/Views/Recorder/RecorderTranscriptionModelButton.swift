import SwiftUI

// Ethan's third recorder icon is the speech model, immediately before Mode and
// current app. Reuse the provider assets and the Mode's actual settings owner;
// this control owns no microphone, stream, focus or delivery state. — GPT-6.1 Sol
struct RecorderTranscriptionModelButton: View {
    @ObservedObject var modelManager: TranscriptionModelManager
    let recordingModel: (any TranscriptionModel)?
    let buttonSize: CGFloat
    var attempts: RecordingTranscriptionAttempts? = nil
    @ObservedObject private var modeManager = ModeManager.shared
    private struct Selection: Identifiable {
        let id = UUID()
        let modeID: UUID?
        let modeName: String
        let models: [any TranscriptionModel]
    }
    @State private var selection: Selection?
    @State private var hasSelectionError = false
    @State private var hasSavedSelection = false
    @State private var retryUnavailable = false

    private var displayedModel: (any TranscriptionModel)? {
        if let recordingModel { return recordingModel }
        let name = modeManager.currentEffectiveConfiguration?.selectedTranscriptionModelName
            ?? modelManager.currentTranscriptionModel?.name
        return modelManager.allAvailableModels.first { $0.name == name }
    }

    private var modelHelp: String {
        guard let displayedModel else { return String(localized: "Model unavailable") }
        if attempts?.isOpen == true {
            return String(format: String(localized: "Model: %@. Choose another model to re-transcribe this recording."), displayedModel.displayName)
        }
        return String(format: String(localized: "Model: %@. Click to change for next recording."), displayedModel.displayName)
    }

    var body: some View {
        Button {
            guard selection == nil else { selection = nil; return }
            let mode = modeManager.currentEffectiveConfiguration
            // Enumerate connected/downloaded models once per opening, not on
            // microphone/UI refreshes. The settings owner revalidates each click.
            // Unlike the Mode editor cache, this works before Settings is opened.
            hasSelectionError = false
            retryUnavailable = false
            hasSavedSelection = false
            // Item presentation delivers one coherent payload on the first click;
            // separate State writes can leave SwiftUI's first popover stale.
            selection = Selection(modeID: mode?.id, modeName: mode?.name ?? "",
                                  models: TranscriptionModelRegistry.modelsForSelection(modelManager.usableModels))
        } label: {
            modelIcon(displayedModel, size: buttonSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(SurfActionStyle())
        .accessibilityLabel(modelHelp)
        .accessibilityIdentifier("recorder.transcriptionModel")
        .help(modelHelp)
        .popover(item: $selection, arrowEdge: .bottom) { target in
            VStack(alignment: .leading, spacing: 10) {
                if let recordingModel {
                    HStack(spacing: 8) {
                        modelIcon(recordingModel, size: 24)
                        Text(recordingModel.displayName).font(.headline)
                    }
                }
                HStack {
                    Text("Select Model").font(.headline)
                    Spacer()
                    Text(target.modeName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(target.models, id: \.name) { model in
                            Button {
                                let previousName = selectedModelName(for: target.modeID)
                                hasSavedSelection = false
                                retryUnavailable = false
                                if modeManager.selectTranscriptionModel(named: model.name,
                                    forModeID: target.modeID, modelManager: modelManager) {
                                    hasSelectionError = false
                                    // Picking a model alone never spends another request.
                                    // Keep an already-selected alternative available too
                                    // when the focused Mode differs from the recording.
                                    if previousName == model.name, attempts?.isOpen != true { selection = nil }
                                    else { hasSavedSelection = true }
                                } else {
                                    hasSelectionError = true
                                }
                            } label: {
                                HStack(spacing: 9) {
                                    modelIcon(model, size: 26)
                                    Text(model.displayName).lineLimit(2)
                                    Spacer(minLength: 8)
                                    if selectedModelName(for: target.modeID) == model.name {
                                        Image(systemName: "checkmark").foregroundStyle(AppTheme.Accent.primary)
                                    }
                                }
                                .padding(.horizontal, 7).padding(.vertical, 5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(SurfActionStyle())
                            .accessibilityIdentifier("recorder.transcriptionModel." + model.name)
                        }
                    }
                }
                .frame(height: min(CGFloat(target.models.count) * 38, 304))
                Text(hasSavedSelection
                    ? String(localized: "Model will change next recording")
                    : target.modeID == nil
                    ? String(localized: "Saved as default for next recording")
                    : String(format: String(localized: "Saved to %@ mode for next recording"), target.modeName))
                    .font(.caption).fontWeight(hasSavedSelection ? .semibold : .regular)
                    .foregroundStyle(hasSavedSelection ? Color.primary : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("recorder.transcriptionModel.timing")
                if let attempts, attempts.isOpen, !hasSelectionError,
                   let choice = target.models.first(where: { $0.name == selectedModelName(for: target.modeID) }),
                   choice.name != attempts.configuration.model.name {
                    let revision = attempts.revision
                    Button {
                        guard let configuration = ModeRuntimeResolver.retranscriptionConfiguration(
                            selectedName: choice.name, modeID: target.modeID, modelManager: modelManager
                        ), attempts.replace(with: configuration, expectedGeneration: revision) else {
                            retryUnavailable = true
                            return
                        }
                        selection = nil
                    } label: {
                        Label(String(format: String(localized: "Re-transcribe with %@"), choice.displayName),
                              systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("recorder.transcriptionModel.retranscribe")
                    .help("Stop waiting for the previous model and use the same audio. The previous request may still be billed.")
                }
                if retryUnavailable {
                    Text("Couldn’t re-transcribe this recording. Check History for the original audio.")
                        .font(.caption).fixedSize(horizontal: false, vertical: true)
                }
                if hasSelectionError {
                    Text(target.modeID.map { modeManager.getConfiguration(with: $0)?.isEnabled != true } ?? false
                         ? String(localized: "Mode unavailable — model not changed") : String(localized: "Model unavailable"))
                        .font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                } else if target.models.isEmpty {
                    Text("No transcription models available. Please connect to a cloud service or download a local model in the AI Models tab.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14).frame(width: 300)
            .background(SurfBackdrop())
        }
    }

    private func selectedModelName(for modeID: UUID?) -> String? {
        if let modeID { return modeManager.getConfiguration(with: modeID)?.selectedTranscriptionModelName }
        return modelManager.currentTranscriptionModel?.name
    }

    private func modelIcon(_ model: (any TranscriptionModel)?, size: CGFloat) -> some View {
        let provider = model.flatMap { CloudProviderRegistry.provider(for: $0.provider) }
        let descriptor = ProviderDescriptor(displayName: model?.provider.rawValue ?? "",
            providerKey: provider?.providerKey ?? "", aiProvider: nil, cloudProvider: provider)
        return ProviderBrandIcon(descriptor: descriptor,
            fallbackSystemImage: model?.provider == .nativeApple ? "apple.logo" : "waveform",
            isSelected: false, size: size, iconSize: size * 0.55)
    }
}
