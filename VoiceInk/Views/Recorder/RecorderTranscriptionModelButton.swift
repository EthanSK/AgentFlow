import SwiftUI

// Ethan's third recorder icon is the speech model, immediately before Mode and
// current app. Reuse the provider assets and the Mode's actual settings owner;
// this control owns no microphone, stream, focus or delivery state. — GPT-6.1 Sol
struct RecorderTranscriptionModelButton: View {
    @ObservedObject var modelManager: TranscriptionModelManager
    let recordingModel: (any TranscriptionModel)?
    let buttonSize: CGFloat
    @ObservedObject private var modeManager = ModeManager.shared
    @ObservedObject private var warmupStore = ModeFormWarmupStore.shared
    @State private var isPresented = false
    @State private var targetModeID: UUID?
    @State private var targetModeName = ""
    @State private var hasSelectionError = false

    private var displayedModel: (any TranscriptionModel)? {
        recordingModel ?? ModeRuntimeResolver.resolvedModel(
            named: modeManager.currentEffectiveConfiguration?.selectedTranscriptionModelName
                ?? modelManager.currentTranscriptionModel?.name,
            transcriptionModelManager: modelManager)
    }

    private var models: [any TranscriptionModel] {
        // The existing warmup publisher refreshes provider-key/download changes;
        // availability is revalidated by the owner at the click boundary too.
        _ = warmupStore.snapshot
        return modelManager.usableModels
    }

    private var modelHelp: String {
        guard let displayedModel else { return String(localized: "Model unavailable") }
        return String(format: String(localized: "Model: %@. Click to change for next recording."), displayedModel.displayName)
    }

    var body: some View {
        Button {
            let mode = modeManager.currentEffectiveConfiguration
            targetModeID = mode?.id
            targetModeName = mode?.name ?? ""
            hasSelectionError = false
            isPresented.toggle()
        } label: {
            modelIcon(displayedModel, size: buttonSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(modelHelp)
        .accessibilityIdentifier("recorder.transcriptionModel")
        .help(modelHelp)
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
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
                    Text(targetModeName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(models, id: \.name) { model in
                            Button {
                                if modeManager.selectTranscriptionModel(named: model.name,
                                    forModeID: targetModeID, modelManager: modelManager) {
                                    isPresented = false
                                } else {
                                    hasSelectionError = true
                                }
                            } label: {
                                HStack(spacing: 9) {
                                    modelIcon(model, size: 26)
                                    Text(model.displayName).lineLimit(2)
                                    Spacer(minLength: 8)
                                    if selectedModelName == model.name {
                                        Image(systemName: "checkmark").foregroundStyle(AppTheme.Accent.primary)
                                    }
                                }
                                .padding(.horizontal, 7).padding(.vertical, 5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("recorder.transcriptionModel." + model.name)
                        }
                    }
                }
                .frame(height: min(CGFloat(models.count) * 38, 304))
                Text(targetModeID == nil
                    ? String(localized: "Saved as default for next recording")
                    : String(format: String(localized: "Saved to %@ mode for next recording"), targetModeName))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if hasSelectionError {
                    Text(targetModeID.map { modeManager.getConfiguration(with: $0)?.isEnabled != true } ?? false
                         ? String(localized: "Mode unavailable — model not changed") : String(localized: "Model unavailable"))
                        .font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                } else if models.isEmpty {
                    Text("No transcription models available. Please connect to a cloud service or download a local model in the AI Models tab.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14).frame(width: 300)
        }
    }

    private var selectedModelName: String? {
        if let targetModeID { return modeManager.getConfiguration(with: targetModeID)?.selectedTranscriptionModelName }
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
