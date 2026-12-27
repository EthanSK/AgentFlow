import SwiftUI

/// AI actions are an optional extra after the voice model already works. They stay off until
/// someone asks for them, whichever keys are saved. — Claude Opus 5.6
struct OnboardingAPIScreen: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var aiService: AIService

    let contentMaxWidth: CGFloat
    let providerOptions: [AIProvider]
    @Binding var selectedProvider: AIProvider
    @Binding var usesAIActions: Bool
    let canContinue: Bool
    let onVerificationChanged: () -> Void
    let onBack: () -> Void
    let onContinue: () -> Void

    var body: some View {
        OnboardingStepScreen(
            stage: .api,
            contentMaxWidth: contentMaxWidth
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: $usesAIActions) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Use AI actions")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppTheme.Text.primary)
                        Text("Tidy up what you say, write emails, rewrite selected text and answer quick questions.")
                            .font(.system(size: 12))
                            .foregroundStyle(AppTheme.Text.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
                .padding(16)
                .background(AppMaterialCardBackground(isSelected: usesAIActions, cornerRadius: 10))

                if usesAIActions {
                    AIProviderVerificationCard(
                        aiService: aiService,
                        providerOptions: providerOptions,
                        selectedProvider: $selectedProvider,
                        onVerificationChanged: onVerificationChanged
                    )
                    .transition(.opacity)
                } else {
                    Text("Just want to dictate? Leave this off. You can turn it on later in Modes.")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .surfCaption(compact: true)
                }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: usesAIActions)
        } bottomBar: {
            OnboardingBottomBar(
                leadingTitle: "Back",
                primaryTitle: "Continue",
                isPrimaryEnabled: canContinue,
                onLeading: onBack,
                onPrimary: onContinue
            )
        }
    }
}
