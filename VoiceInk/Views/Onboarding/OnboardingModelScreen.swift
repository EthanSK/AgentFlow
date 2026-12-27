import SwiftUI

/// Pick one voice model and get it ready in the same place. A cloud model asks for its own
/// key, offline asks for its download, and neither waits for the other. — Claude Opus 5.6
struct OnboardingModelScreen: View {
    @EnvironmentObject private var models: TranscriptionModelManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // Held, not observed. Only the key field redraws while someone types, so each keystroke
    // doesn't check Keychain again for every row.
    @State private var keySetup = TranscriptionKeySetup()

    let contentMaxWidth: CGFloat
    let options: [String]
    let selectedName: String
    let offlineModel: FluidAudioModel?
    let isDownloading: Bool
    let downloadStatus: FluidAudioDownloadStatus?
    let onSelect: (String) -> Void
    let onDownload: (FluidAudioModel) -> Void
    let onBack: () -> Void
    let onContinue: () -> Void

    var body: some View {
        let isReady = models.isUsable(named: selectedName)

        OnboardingStepScreen(
            stage: .model,
            contentMaxWidth: contentMaxWidth
        ) {
            VStack(spacing: 6) {
                ForEach(options, id: \.self) { name in
                    optionRow(name)
                }

                nextStep(isReady: isReady)
                    .padding(.top, 2)
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: selectedName)
            .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: isReady)
        } bottomBar: {
            OnboardingBottomBar(
                leadingTitle: "Back",
                primaryTitle: "Continue",
                isPrimaryEnabled: isReady,
                onLeading: onBack,
                onPrimary: onContinue
            )
        }
        // A key typed or being checked for one provider must not follow them to another.
        .onChange(of: selectedName) { _, _ in keySetup.reset() }
        .onDisappear { keySetup.reset() }
    }

    @ViewBuilder
    private func optionRow(_ name: String) -> some View {
        if let choice = recommendation(name) {
            row(
                name,
                title: choice.model.displayName,
                detail: choice.pitch,
                isRecommended: name == RecommendedVoiceModel.primaryName
            ) {
                ProviderBrandIcon(
                    descriptor: choice.descriptor,
                    fallbackSystemImage: "captions.bubble.fill",
                    isSelected: false,
                    size: 32,
                    iconSize: 16
                )
            }
        } else if let offlineModel, name == offlineModel.name {
            row(name, title: String(localized: "Offline"), detail: offlineDetail(offlineModel)) {
                symbol("laptopcomputer")
            }
        } else if let current = models.allAvailableModels.first(where: { $0.name == name }) {
            row(
                name,
                title: current.displayName,
                detail: String(localized: "Your current model.")
            ) {
                symbol("captions.bubble.fill")
            }
        }
    }

    private func row<Icon: View>(
        _ name: String,
        title: String,
        detail: String,
        isRecommended: Bool = false,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        let isSelected = name == selectedName

        return Button {
            if name != selectedName { keySetup.reset() }
            onSelect(name)
        } label: {
            HStack(spacing: 12) {
                icon()

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppTheme.Text.primary)
                            .lineLimit(1)
                        if isRecommended { RecommendedModelPill() }
                    }
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isSelected ? AppTheme.Surf.lagoon : AppTheme.Text.secondary.opacity(0.5))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(AppMaterialCardBackground(isSelected: isSelected, cornerRadius: 10))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(SurfActionStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func nextStep(isReady: Bool) -> some View {
        if let choice = recommendation(selectedName) {
            if isReady {
                readyLine(String(
                    format: String(localized: "%@ API key saved on this Mac."), choice.provider.providerKey
                ))
            } else {
                TranscriptionKeyEntry(setup: keySetup, choice: choice, saveTitle: "Save key") {
                    models.transcriptionKeyDidChange()
                }
                .padding(12)
                .background(AppMaterialCardBackground(cornerRadius: 10))
                .overlay { KeyAttentionEdge(cornerRadius: 10) }
                .id(choice.id)
                .transition(.opacity)
            }
        } else if let offlineModel, selectedName == offlineModel.name {
            if isReady {
                readyLine(String(localized: "Downloaded. This works without internet or a key."))
            } else {
                TranscriptionModelDownloadCard(
                    model: offlineModel,
                    isDownloaded: isReady,
                    isDownloading: isDownloading,
                    status: downloadStatus,
                    onDownload: { onDownload(offlineModel) }
                )
                .transition(.opacity)
            }
        } else if isReady {
            readyLine(String(localized: "Nothing to set up. Agent Flow keeps using it."))
        } else {
            Text("This one isn't ready right now. Pick another, or fix it later in Model Catalog.")
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.Text.secondary)
                .surfCaption(compact: true)
        }
    }

    private func readyLine(_ text: String) -> some View {
        Label {
            Text(text).foregroundStyle(AppTheme.Text.primary)
        } icon: {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(AppTheme.Status.positive)
        }
        .font(.system(size: 13, weight: .medium))
        .surfCaption(compact: true)
        .transition(.opacity)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(AppTheme.Text.secondary)
            .frame(width: 32, height: 32)
            .background(RoundedRectangle(cornerRadius: 8).fill(AppTheme.Surface.controlActive))
            .accessibilityHidden(true)
    }

    private func recommendation(_ name: String) -> RecommendedVoiceModel? {
        RecommendedVoiceModel.all.first { $0.id == name }
    }

    private func offlineDetail(_ model: FluidAudioModel) -> String {
        if SystemArchitecture.isIntelMac {
            return String(localized: "Audio stays on this Mac. No key, but it can be unreliable on Intel Macs.")
        }
        return String(
            format: String(localized: "Audio stays on this Mac. No key, just a %@ download."), model.size
        )
    }
}
