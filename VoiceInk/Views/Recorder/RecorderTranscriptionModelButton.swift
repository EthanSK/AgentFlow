import SwiftUI

// Ethan's third recorder icon is the speech model, immediately before Mode and
// current app. Use the global selection for future recordings;
// this control owns no microphone, stream, focus or delivery state. — GPT-6.1 Sol
struct RecorderTranscriptionModelButton: View {
    @ObservedObject var modelManager: TranscriptionModelManager
    let recordingModel: (any TranscriptionModel)?
    let buttonSize: CGFloat
    var attempts: RecordingTranscriptionAttempts? = nil
    private struct Selection: Identifiable {
        let id = UUID()
        let models: [any TranscriptionModel]
    }
    @State private var selection: Selection?
    @State private var hasSelectionError = false
    @State private var hasSavedSelection = false
    @State private var retryUnavailable = false

    private var displayedModel: (any TranscriptionModel)? {
        recordingModel ?? modelManager.currentTranscriptionModel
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
            // Enumerate connected/downloaded models once per opening, not on
            // microphone/UI refreshes. The settings owner revalidates each click.
            // Unlike the Mode editor cache, this works before Settings is opened.
            hasSelectionError = false
            retryUnavailable = false
            hasSavedSelection = false
            // Item presentation delivers one coherent payload on the first click;
            // separate State writes can leave SwiftUI's first popover stale.
            selection = Selection(models: TranscriptionModelRegistry.modelsForSelection(
                modelManager.usableModels, currentName: modelManager.currentTranscriptionModel?.name
            ))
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
                        Text(recordingModel.displayName).font(.headline).lineLimit(2)
                        Spacer(minLength: 4)
                        Text("This recording").font(.caption).foregroundStyle(.secondary).fixedSize()
                    }
                }
                HStack {
                    Text("Default model").font(.headline)
                    Spacer()
                    Text("All apps").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(target.models, id: \.name) { model in
                            Button {
                                let previousName = modelManager.currentTranscriptionModel?.name
                                hasSavedSelection = false
                                retryUnavailable = false
                                if modelManager.selectTranscriptionModel(named: model.name) {
                                    hasSelectionError = false
                                    // Picking a model alone never spends another request.
                                    // Keep an already-selected alternative available too
                                    // when the global choice differs from the recording.
                                    if previousName == model.name, attempts?.isOpen != true { selection = nil }
                                    else { hasSavedSelection = true }
                                } else {
                                    hasSelectionError = true
                                }
                            } label: {
                                HStack(spacing: 9) {
                                    modelIcon(model, size: 26)
                                    Text(model.selectionLabel).lineLimit(2)
                                    Spacer(minLength: 8)
                                    if modelManager.currentTranscriptionModel?.name == model.name {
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
                    ? String(localized: "Saved for the next recording in all apps")
                    : String(localized: "Your choice applies to the next recording in all apps"))
                    .font(.caption).fontWeight(hasSavedSelection ? .semibold : .regular)
                    .foregroundStyle(hasSavedSelection ? Color.primary : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("recorder.transcriptionModel.timing")
                if let attempts, attempts.isOpen, !hasSelectionError,
                   let choice = target.models.first(where: { $0.name == modelManager.currentTranscriptionModel?.name }),
                   choice.name != attempts.configuration.model.name {
                    let revision = attempts.revision
                    Button {
                        guard let configuration = ModeRuntimeResolver.retranscriptionConfiguration(
                            selectedName: choice.name, recordingMode: attempts.configuration.mode, modelManager: modelManager
                        ), attempts.replace(with: configuration, expectedGeneration: revision) else {
                            retryUnavailable = true
                            return
                        }
                        selection = nil
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.clockwise")
                            Text(String(format: String(localized: "Re-transcribe with %@"), choice.displayName))
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 3)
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
                    Text("Model unavailable")
                        .font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                } else if target.models.isEmpty {
                    Text("No transcription models available. Please connect to a cloud service or download a local model in the AI Models tab.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14).frame(width: 360)
            .background(SurfBackdrop())
        }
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
